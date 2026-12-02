#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_dropped_functions" -c "DROP DATABASE IF EXISTS rb_dropped_functions_copy" \
  -c "DROP ROLE IF EXISTS rb_df_other" -c "CREATE DATABASE rb_dropped_functions" -c "CREATE DATABASE rb_dropped_functions_copy" \
  -c "CREATE ROLE rb_df_other LOGIN"
export PGDATABASE=rb_dropped_functions
q() { psql -X -q -At -v VERBOSITY=terse "$@" 2>&1 | grep -v 'drop cascades to'; }
on() { local branch=$1; shift; q -c "SET rowbranch.branch = '$branch'" "$@"; }
code() { on "$@" -v VERBOSITY=sqlstate | grep -o 'ERROR: *[0-9A-Z]\{5\}' | grep -o '[0-9A-Z]\{5\}$' | head -1; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }
setup() { psql -X -q -At -v ON_ERROR_STOP=1 "$@" >/dev/null 2>&1 || { echo "FAIL setup: $*"; exit 1; }; }
kept() { q -c "SELECT array_to_string(triggers, ' ') FROM rowbranch.enabled WHERE user_rel = 'shop'::regclass"; }
function_body="BEGIN INSERT INTO public.seen VALUES (TG_NAME); RETURN NEW; END"
make() { setup -c "CREATE FUNCTION $1() RETURNS trigger LANGUAGE plpgsql AS \$\$ $function_body \$\$"; }
fired() { on "$1" -c "TRUNCATE seen" -c "INSERT INTO shop (id, note) VALUES (100, 'n')" -c "DELETE FROM shop WHERE id = 100" \
            -c "SELECT string_agg(what, ' ' ORDER BY what) FROM seen"; }

setup -c "CREATE EXTENSION pg_rowbranch" -c "CREATE TABLE seen (what text)" -c "GRANT ALL ON seen TO PUBLIC" -c "CREATE SCHEMA side"
make gone; make stays; make side.away
setup -c "CREATE TABLE shop (id int PRIMARY KEY, note text, qty int)" -c "INSERT INTO shop VALUES (1, 'a', 1), (2, 'b', 2)" \
  -c "CREATE TRIGGER a_gone BEFORE INSERT ON shop FOR EACH ROW EXECUTE FUNCTION gone()" \
  -c "CREATE TRIGGER b_stays BEFORE INSERT ON shop FOR EACH ROW EXECUTE FUNCTION stays()" \
  -c "CREATE TRIGGER c_side AFTER INSERT ON shop FOR EACH STATEMENT EXECUTE FUNCTION side.away()" \
  -c "CREATE CONSTRAINT TRIGGER d_gone AFTER INSERT ON shop DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION gone()" \
  -c "CREATE TABLE other (id int PRIMARY KEY)" \
  -c "SELECT rowbranch.enable('shop')" -c "SELECT rowbranch.enable('other')" -c "SELECT rowbranch.create_branch('f')" -c "ALTER TABLE shop DISABLE TRIGGER c_side"
check "the triggers fire" "$(fired f)" "a_gone b_stays d_gone"
check "without CASCADE the function stays" "$(code main -c "DROP FUNCTION gone()") $(kept)" "2BP01 Oa_gone Ob_stays Dc_side Od_gone"
check "a rolled back DROP changes nothing" \
  "$(on f -c "BEGIN" -c "DROP FUNCTION gone() CASCADE" -c "INSERT INTO shop VALUES (3, 'c', 3)" -c "ROLLBACK") $(kept)" " Oa_gone Ob_stays Dc_side Od_gone"
check "one undone inside a block changes nothing" \
  "$(on f -c "DO \$\$ BEGIN DROP FUNCTION gone() CASCADE; INSERT INTO shop VALUES (3, 'c', 3); RAISE EXCEPTION 'undo'; EXCEPTION WHEN raise_exception THEN NULL; END \$\$") $(kept)" \
  " Oa_gone Ob_stays Dc_side Od_gone"
check "DROP FUNCTION ... CASCADE drops the triggers, with events of theirs pending, and the same transaction can write" \
  "$(on main -c "BEGIN" -c "INSERT INTO shop VALUES (4, 'd', 4)" -c "DROP FUNCTION gone() CASCADE" -c "INSERT INTO shop VALUES (5, 'e', 5) RETURNING id" -c "COMMIT") $(kept)" \
  "5 Ob_stays Dc_side"
check "writes go on on both branches" "$(fired main) $(fired f)" "b_stays b_stays"
check "its constraint is gone" "$(code main -c "BEGIN" -c "SET CONSTRAINTS d_gone IMMEDIATE") $(q -c "SELECT count(*) FROM pg_constraint WHERE conname = 'd_gone'")" "42704 0"
check "DROP SCHEMA ... CASCADE drops a disabled one" "$(code main -c "DROP SCHEMA side") $(q -c "DROP SCHEMA side CASCADE") $(kept)" "2BP01  Ob_stays"
check "its name cannot be enabled" "$(code main -c "ALTER TABLE shop ENABLE TRIGGER c_side")" "42704"
make gone
check "a trigger of the name can be made again" \
  "$(q -c "CREATE TRIGGER a_gone BEFORE INSERT ON shop FOR EACH ROW EXECUTE FUNCTION gone()" \
       -c "CREATE CONSTRAINT TRIGGER d_gone AFTER INSERT ON shop DEFERRABLE FOR EACH ROW EXECUTE FUNCTION gone()") $(fired f)" " a_gone b_stays d_gone"
setup -c "ALTER FUNCTION gone() OWNER TO rb_df_other"
check "DROP OWNED by a role that does not own the table" "$(code main -U rb_df_other -c "DROP OWNED BY rb_df_other") $(q -U rb_df_other -c "DROP OWNED BY rb_df_other CASCADE") $(fired f)" \
  "2BP01  b_stays"

extensions=$(mktemp -d)
mkdir "$extensions/extension"
printf "default_version = '1'\n" >"$extensions/extension/rb_df_ext.control"
printf "CREATE FUNCTION ext_fn() RETURNS trigger LANGUAGE plpgsql AS \$\$ %s \$\$;\n" "$function_body" >"$extensions/extension/rb_df_ext--1.sql"
chmod -R a+rX "$extensions"
setup -c "SET extension_control_path = '$extensions:\$system'" -c "CREATE EXTENSION rb_df_ext" \
  -c "CREATE TRIGGER e_ext BEFORE INSERT ON shop FOR EACH ROW EXECUTE FUNCTION ext_fn()"
check "DROP EXTENSION ... CASCADE of the extension that owns the function" \
  "$(fired f) $(code main -c "DROP EXTENSION rb_df_ext") $(q -c "DROP EXTENSION rb_df_ext CASCADE") $(fired f)" "b_stays e_ext 2BP01  b_stays"
rm "$extensions/extension/rb_df_ext.control" "$extensions/extension/rb_df_ext--1.sql"
rmdir "$extensions/extension" "$extensions"

make gone
setup -c "CREATE FUNCTION is_wanted(int) RETURNS boolean LANGUAGE sql IMMUTABLE AS 'SELECT true'" \
  -c "CREATE TRIGGER f_when BEFORE INSERT ON shop FOR EACH ROW WHEN (is_wanted(NEW.id)) EXECUTE FUNCTION gone()" \
  -c "CREATE TRIGGER g_column BEFORE UPDATE OF qty ON shop FOR EACH ROW EXECUTE FUNCTION gone()"
check "a function of its WHEN and a column of its UPDATE OF take a trigger with them" \
  "$(code main -c "ALTER TABLE shop DROP COLUMN qty") $(fired f) $(q -c "DROP FUNCTION is_wanted(int) CASCADE" -c "ALTER TABLE shop DROP COLUMN qty CASCADE") $(kept) $(fired f)" \
  "2BP01 b_stays f_when  Ob_stays b_stays"
setup -c "CREATE TRIGGER a_gone BEFORE INSERT ON shop FOR EACH ROW EXECUTE FUNCTION gone()"
q -c "BEGIN" -c "DROP FUNCTION gone() CASCADE" -c "SELECT pg_sleep(1)" -c "COMMIT" >/dev/null &
sleep 0.4
check "a writer waits for the DROP and fires what is left" "$(fired f)" "b_stays"
wait
make gone
setup -c "CREATE TRIGGER a_gone BEFORE INSERT ON other FOR EACH ROW EXECUTE FUNCTION gone()" \
  -c "CREATE TRIGGER a_gone BEFORE INSERT ON shop FOR EACH ROW EXECUTE FUNCTION gone()"
q -c "BEGIN" -c "INSERT INTO other VALUES (1)" -c "SELECT pg_sleep(2)" -c "COMMIT" >/dev/null &
sleep 0.4
drop_output=$(mktemp)
q -c "DROP FUNCTION gone() CASCADE" >"$drop_output" &
sleep 0.4
written=$(q -c "INSERT INTO shop VALUES (7, 'g') RETURNING id")
wait
check "a DROP that waits for its second table and a writer of the first do not deadlock" "$written$(cat "$drop_output")" "7"
rm "$drop_output"

setup -c "CREATE CONSTRAINT TRIGGER h_late AFTER INSERT ON shop DEFERRABLE FOR EACH ROW EXECUTE FUNCTION stays()" \
  -c "CREATE VIEW comments AS SELECT d.description, d.classoid::regclass AS kind FROM pg_description d WHERE d.description LIKE 'df %'"
check "COMMENT ON TRIGGER" "$(q -c "COMMENT ON TRIGGER b_stays ON shop IS 'df one'" -c "COMMENT ON TRIGGER h_late ON public.shop IS 'df two'" -c "SELECT * FROM comments ORDER BY 1")" \
  "df one|pg_trigger
df two|pg_trigger"
check "COMMENT ON CONSTRAINT of a constraint trigger" \
  "$(q -c "COMMENT ON CONSTRAINT h_late ON shop IS 'df three'" -c "SELECT obj_description(oid, 'pg_constraint') FROM pg_constraint WHERE conrelid = 'shop'::regclass AND conname = 'h_late'")" "df three"
check "refusals: an unknown trigger, one of the extension's, another role's table, a read only transaction, ALTER CONSTRAINT of the constraint" \
  "$(code main -c "COMMENT ON TRIGGER nope ON shop IS 'x'") $(code main -c "COMMENT ON TRIGGER rowbranch_begin ON shop IS 'x'") $(code main -U rb_df_other -c "COMMENT ON TRIGGER b_stays ON shop IS 'x'") $(code main \
     -c "BEGIN READ ONLY" -c "COMMENT ON TRIGGER b_stays ON shop IS 'x'") $(code main -c "ALTER TABLE shop ALTER CONSTRAINT h_late NOT DEFERRABLE")" "42704 42704 42501 25006 42809"
check "a comment stays through RENAME, ADD COLUMN and a dump" \
  "$(q -c "ALTER TRIGGER b_stays ON shop RENAME TO b_kept" -c "ALTER TABLE shop ADD COLUMN extra int"; pg_dump rb_dropped_functions 2>/dev/null | PGDATABASE=rb_dropped_functions_copy q -v ON_ERROR_STOP=1 >/dev/null
     PGDATABASE=rb_dropped_functions_copy q -c "SELECT description FROM comments WHERE kind = 'pg_trigger'::regclass ORDER BY 1" | tr '\n' ' '; PGDATABASE=rb_dropped_functions_copy fired f)" \
  "df one df two b_kept h_late"
check "DROP FUNCTION ... CASCADE on the restored copy" \
  "$(export PGDATABASE=rb_dropped_functions_copy; q -c "DROP FUNCTION stays() CASCADE"; q -c "SELECT count(*) FROM comments"; fired f)" "0"
check "COMMENT IS NULL takes it away" "$(q -c "COMMENT ON TRIGGER b_kept ON shop IS NULL" -c "SELECT count(*) FROM comments WHERE description = 'df one'")" "0"
check "disable() keeps the comments, enable() too" \
  "$(q -c "SELECT rowbranch.drop_branch('f')" -c "SELECT rowbranch.disable('shop')" -c "SELECT * FROM comments ORDER BY 1" -c "SELECT rowbranch.enable('shop')" \
       -c "SELECT obj_description(oid, 'pg_constraint') FROM pg_constraint WHERE conrelid = 'shop'::regclass AND conname = 'h_late'" \
       -c "SELECT count(*) FROM comments WHERE kind = 'pg_trigger'::regclass" | grep .)" \
  "df three|pg_constraint
df two|pg_trigger
df three
1"
check "DROP TABLE, and DROP SCHEMA rowbranch, with such triggers" \
  "$(q -c "BEGIN" -c "DROP TABLE shop" -c "ROLLBACK" -c "BEGIN" -c "DROP SCHEMA public CASCADE" -c "ROLLBACK" -c "DROP EXTENSION pg_rowbranch CASCADE" -c "DROP FUNCTION stays() CASCADE" -c "SELECT 'done'")" "done"
exit $status
