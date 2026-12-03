#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_constraint_triggers" -c "DROP DATABASE IF EXISTS rb_constraint_triggers_copy" \
  -c "DROP ROLE IF EXISTS rb_ct_writer" -c "CREATE DATABASE rb_constraint_triggers" -c "CREATE DATABASE rb_constraint_triggers_copy" \
  -c "CREATE ROLE rb_ct_writer LOGIN"
export PGDATABASE=rb_constraint_triggers
q() { psql -X -q -At -v VERBOSITY=terse "$@" 2>&1; }
on() { local branch=$1; shift; q -c "SET rowbranch.branch = '$branch'" "$@"; }
code() { on "$@" -v VERBOSITY=sqlstate | grep -o 'ERROR: *[0-9A-Z]\{5\}' | grep -o '[0-9A-Z]\{5\}$' | head -1; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }
setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }

setup -c "CREATE EXTENSION pg_rowbranch" \
  -c "CREATE TABLE owners (id int PRIMARY KEY)" -c "INSERT INTO owners VALUES (1), (2)" \
  -c "CREATE TABLE items (id int PRIMARY KEY, qty int NOT NULL, note text, owner int REFERENCES owners ON DELETE CASCADE)" \
  -c "INSERT INTO items VALUES (1, 1, 'a', 1), (2, 2, 'b', 2)" \
  -c "CREATE FUNCTION tell() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN RAISE NOTICE '% % % % old=% new=% sum=% args=% depth=% role=%', TG_NAME, TG_OP, TG_WHEN, TG_LEVEL, CASE WHEN TG_OP <> 'INSERT' THEN OLD.id || '/' || OLD.qty || '/' || length(OLD.note) END, CASE WHEN TG_OP <> 'DELETE' THEN NEW.id || '/' || NEW.qty || '/' || length(NEW.note) END, (SELECT sum(qty) FROM public.items), TG_ARGV, pg_trigger_depth(), current_user; IF TG_OP <> 'DELETE' AND NEW.qty > 100 THEN RAISE EXCEPTION 'too many' USING ERRCODE = 'P0001'; END IF; RETURN NULL; END \$\$" \
  -c "CREATE CONSTRAINT TRIGGER early AFTER INSERT OR UPDATE OR DELETE ON items DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION tell('x')" \
  -c "SELECT rowbranch.enable(t) FROM unnest(ARRAY['owners', 'items']::regclass[]) t" \
  -c "SELECT rowbranch.create_branch('f')" -c "GRANT ALL ON owners, items TO rb_ct_writer"

check "a deferred trigger gets the rows at COMMIT, large values included, with the branch's table" \
  "$(on f -c "BEGIN" -c "INSERT INTO items VALUES (3, 3, repeat('x', 300000), 1)" -c "UPDATE items SET qty = 4 WHERE id = 3" -c "SELECT 'open'" -c "COMMIT")" \
  "open
NOTICE:  early INSERT AFTER ROW old=<NULL> new=3/3/300000 sum=7 args=[0:0]={x} depth=1 role=postgres
NOTICE:  early UPDATE AFTER ROW old=3/3/300000 new=3/4/300000 sum=7 args=[0:0]={x} depth=1 role=postgres"
check "it fails the COMMIT" "$(code f -c "BEGIN" -c "INSERT INTO items VALUES (4, 400, 'd', 1)" -c "COMMIT") $(on f -c "SELECT count(*) FROM items WHERE id = 4")" "P0001 0"
check "ROLLBACK TO SAVEPOINT drops its events, SET CONSTRAINTS IMMEDIATE fires the others" \
  "$(on f -c "BEGIN" -c "INSERT INTO items VALUES (5, 5, 'e', 1)" -c "SAVEPOINT s" -c "INSERT INTO items VALUES (6, 600, 'f', 1)" -c "ROLLBACK TO s" \
       -c "SET CONSTRAINTS early IMMEDIATE" -c "SELECT 'before COMMIT'" -c "COMMIT")" \
  "NOTICE:  early INSERT AFTER ROW old=<NULL> new=5/5/1 sum=12 args=[0:0]={x} depth=1 role=postgres
before COMMIT"
check "an event of f fires on f when the session is on main at COMMIT, and leaves the session on main" \
  "$(on f -c "BEGIN" -c "DELETE FROM items WHERE id = 5" -c "SET rowbranch.branch = ''" -c "COMMIT" -c "SELECT current_setting('rowbranch.branch') || '/' || count(*) FROM items")" \
  "NOTICE:  early DELETE AFTER ROW old=5/5/1 new=<NULL> sum=7 args=[0:0]={x} depth=1 role=postgres
/2"
check "it runs as the role that wrote, not as the role at COMMIT" \
  "$(on f -c "BEGIN" -c "SET ROLE rb_ct_writer" -c "UPDATE items SET qty = 5 WHERE id = 3" -c "RESET ROLE" -c "COMMIT")" \
  "NOTICE:  early UPDATE AFTER ROW old=3/4/300000 new=3/5/300000 sum=8 args=[0:0]={x} depth=1 role=rb_ct_writer"
check "a foreign key's action does not run it as the role that made the extension" \
  "$(on f -U rb_ct_writer -c "DELETE FROM owners WHERE id = 2")" \
  "NOTICE:  early DELETE AFTER ROW old=2/2/1 new=<NULL> sum=6 args=[0:0]={x} depth=1 role=rb_ct_writer"

setup -c "CREATE CONSTRAINT TRIGGER late AFTER UPDATE OF qty ON items DEFERRABLE FOR EACH ROW WHEN (OLD.qty < NEW.qty) EXECUTE FUNCTION tell()" \
  -c "CREATE CONSTRAINT TRIGGER never AFTER INSERT ON items FOR EACH ROW EXECUTE FUNCTION tell()" -c "ALTER TABLE items DISABLE TRIGGER early"
check "an immediate one fires at the end of the statement, once per row, under its WHEN and UPDATE OF" \
  "$(on main -c "BEGIN" -c "UPDATE items SET qty = qty + 1" -c "UPDATE items SET qty = qty - 1" -c "UPDATE items SET note = 'n'" -c "SELECT 'open'" -c "COMMIT")" \
  "NOTICE:  late UPDATE AFTER ROW old=1/1/1 new=1/2/1 sum=5 args=<NULL> depth=1 role=postgres
NOTICE:  late UPDATE AFTER ROW old=2/2/1 new=2/3/1 sum=5 args=<NULL> depth=1 role=postgres
open"
check "SET CONSTRAINTS DEFERRED moves it to COMMIT" \
  "$(on main -c "BEGIN" -c "SET CONSTRAINTS late DEFERRED" -c "UPDATE items SET qty = 200 WHERE id = 1" -c "UPDATE items SET qty = 1 WHERE id = 1" -c "SELECT 'open'" -c "COMMIT" | grep -v CONTEXT)" \
  "open
NOTICE:  late UPDATE AFTER ROW old=1/1/1 new=1/200/1 sum=3 args=<NULL> depth=1 role=postgres
ERROR:  too many"
check "SET CONSTRAINTS of one that is not deferrable, of an unknown one" \
  "$(code main -c "BEGIN" -c "SET CONSTRAINTS never DEFERRED") $(code main -c "BEGIN" -c "SET CONSTRAINTS nope DEFERRED")" "42809 42704"
check "a name a constraint of the table has" \
  "$(code main -c "CREATE CONSTRAINT TRIGGER items_pkey AFTER INSERT ON items FOR EACH ROW EXECUTE FUNCTION tell()") $(code main \
     -c "CREATE CONSTRAINT TRIGGER late AFTER INSERT ON items FOR EACH ROW EXECUTE FUNCTION tell()") $(code main -c "ALTER TABLE items ADD CONSTRAINT late CHECK (qty > 0)")" \
  "23505 42710 42710"
setup -c "ALTER TABLE items ENABLE TRIGGER early"
check "statements that change the table while an event is pending" \
  "$(for statement in "ALTER TABLE items ADD COLUMN extra int" "TRUNCATE items" "DROP TABLE items" "ALTER TABLE items DISABLE TRIGGER early" "SELECT rowbranch.disable('items')"; do
       code main -c "BEGIN" -c "UPDATE items SET note = 'p' WHERE id = 1" -c "$statement" -c "COMMIT"; done | tr '\n' ' ')" "55006 55006 55006 55006 RB400 "
check "DROP TRIGGER while an event is pending, as on a table: the event is dropped with it" \
  "$(on main -c "BEGIN" -c "UPDATE items SET note = 'q' WHERE id = 1" -c "DROP TRIGGER early ON items" -c "SELECT note FROM items WHERE id = 1" -c "ROLLBACK" -c "SELECT note FROM items WHERE id = 1")" "q
n"
check "ADD COLUMN, DROP COLUMN and ALTER TYPE keep the trigger and its deferral" \
  "$(q -c "ALTER TABLE items ADD COLUMN extra text DEFAULT 'e'" -c "ALTER TABLE items ALTER COLUMN note TYPE varchar" -c "ALTER TABLE items DROP COLUMN extra" \
     && on f -c "BEGIN" -c "UPDATE items SET note = 'zz' WHERE id = 1" -c "SELECT 'open'" -c "COMMIT")" \
  "open
NOTICE:  early UPDATE AFTER ROW old=1/1/1 new=1/1/2 sum=6 args=[0:0]={x} depth=1 role=postgres"
check "RENAME of the trigger keeps the constraint's name, RENAME CONSTRAINT the trigger's" \
  "$(q -c "ALTER TRIGGER early ON items RENAME TO first" -c "ALTER TABLE items RENAME CONSTRAINT late TO late_check" \
     && on main -c "BEGIN" -c "SET CONSTRAINTS early IMMEDIATE" -c "SET CONSTRAINTS late_check DEFERRED" -c "UPDATE items SET qty = 2 WHERE id = 1" -c "SELECT 'open'" -c "COMMIT")" \
  "NOTICE:  first UPDATE AFTER ROW old=1/1/1 new=1/2/1 sum=4 args=[0:0]={x} depth=1 role=postgres
open
NOTICE:  late UPDATE AFTER ROW old=1/1/1 new=1/2/1 sum=4 args=<NULL> depth=1 role=postgres"
check "the queue keeps no row" "$(q -c "SELECT count(*) FROM rowbranch.deferred_triggers")" "0"
check "nobody else may call the queue's function" \
  "$(q -c "SELECT has_function_privilege('rb_ct_writer', 'rowbranch.fire_deferred_trigger()', 'EXECUTE')" \
       -c "CREATE TABLE fake (LIKE rowbranch.deferred_triggers)" -c "CREATE TRIGGER x AFTER INSERT ON fake FOR EACH ROW EXECUTE FUNCTION rowbranch.fire_deferred_trigger()" \
       -c "INSERT INTO fake VALUES (1, 1, 1, 1, '', NULL, NULL)" -c "DROP TABLE fake")" \
  "f
ERROR:  rowbranch_fire_queued must be the trigger of rowbranch.deferred_triggers"

pg_dump -d rb_constraint_triggers 2>/dev/null | psql -X -q -d rb_constraint_triggers_copy -v ON_ERROR_STOP=1 -f - >/dev/null || check "the dump restores" "failed" "restored"
check "a restored dump has the triggers with their deferral" \
  "$(PGDATABASE=rb_constraint_triggers_copy on f -c "BEGIN" -c "UPDATE items SET qty = 7 WHERE id = 1" -c "SELECT 'open'" -c "COMMIT")" \
  "NOTICE:  late UPDATE AFTER ROW old=1/1/2 new=1/7/2 sum=12 args=<NULL> depth=1 role=postgres
open
NOTICE:  first UPDATE AFTER ROW old=1/1/2 new=1/7/2 sum=12 args=[0:0]={x} depth=1 role=postgres"

check "DROP TRIGGER" "$(q -c "DROP TRIGGER late ON items" -c "DROP TRIGGER never ON items" && on f -c "UPDATE items SET qty = 9 WHERE id = 1" | grep -c NOTICE) $(code main \
  -c "BEGIN" -c "SET CONSTRAINTS late_check DEFERRED")" "1 42704"
check "disable() with an event pending" \
  "$(q -c "SELECT rowbranch.drop_branch('f')" -c "ALTER TABLE items DROP CONSTRAINT items_owner_fkey" >/dev/null; code main -c "BEGIN" -c "UPDATE items SET note = 'p' WHERE id = 1" -c "SELECT rowbranch.disable('items')" -c "COMMIT")" "55006"
check "disable() gives the trigger back" \
  "$(q -c "SELECT rowbranch.disable('items')" >/dev/null; q -c "BEGIN" -c "UPDATE items SET note = 'p' WHERE id = 2" -c "SELECT 'open'" -c "COMMIT" \
       -c "SELECT tgname, tgenabled, tgdeferrable, tginitdeferred FROM pg_trigger WHERE tgrelid = 'items'::regclass AND NOT tgisinternal" \
       -c "SELECT count(*) FROM pg_trigger WHERE tgrelid = 'rowbranch.deferred_triggers'::regclass" -c "SELECT count(*) FROM pg_constraint WHERE contype = 't'")" \
  "open
NOTICE:  first UPDATE AFTER ROW old=2/2/1 new=2/2/1 sum=4 args=[0:0]={x} depth=1 role=postgres
first|O|t|t
0
1"
exit $status
