#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_late_triggers" -c "DROP ROLE IF EXISTS rb_lt_other" \
  -c "CREATE DATABASE rb_late_triggers" -c "CREATE ROLE rb_lt_other LOGIN"
export PGDATABASE=rb_late_triggers
q() { psql -X -q -At "$@" 2>&1; }
on() { local branch=$1; shift; q -c "SET rowbranch.branch = '$branch'" "$@"; }
code() { on "$@" -v VERBOSITY=sqlstate | grep -o 'ERROR: *[0-9A-Z]\{5\}' | grep -o '[0-9A-Z]\{5\}$' | tail -1; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
setup -c "CREATE EXTENSION pg_rowbranch" \
  -c "CREATE TABLE seen (what text)" -c "GRANT ALL ON seen TO PUBLIC" \
  -c "CREATE FUNCTION note() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN INSERT INTO public.seen VALUES (TG_NAME || ' ' || TG_LEVEL || ' ' || TG_OP); IF TG_LEVEL = 'ROW' AND TG_OP = 'DELETE' THEN RETURN OLD; END IF; RETURN NEW; END \$\$" \
  -c "CREATE FUNCTION tag() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN NEW.val := NEW.val || TG_ARGV[0]; RETURN NEW; END \$\$" \
  -c "CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL, n int)" \
  -c "INSERT INTO items VALUES (1, 'a', 1), (2, 'b', 2), (3, 'c', 3)" \
  -c "CREATE TABLE plain (id int PRIMARY KEY, val text NOT NULL, n int)" \
  -c "INSERT INTO plain VALUES (1, 'a', 1), (2, 'b', 2), (3, 'c', 3)" \
  -c "CREATE TRIGGER sleeper BEFORE INSERT ON items FOR EACH ROW EXECUTE FUNCTION tag('-z')" \
  -c "ALTER TABLE items DISABLE TRIGGER sleeper" \
  -c "CREATE TABLE kinds (id int PRIMARY KEY)" -c "INSERT INTO kinds VALUES (1)" \
  -c "CREATE TABLE owners (id int PRIMARY KEY)" -c "INSERT INTO owners VALUES (1), (2)" \
  -c "CREATE TABLE pets (id int PRIMARY KEY, owner int REFERENCES owners, kind int REFERENCES kinds, n int)" \
  -c "INSERT INTO pets VALUES (1, 1, 1, 0), (7, 2, 1, 0)" \
  -c "CREATE TRIGGER pet_note AFTER INSERT ON pets FOR EACH ROW EXECUTE FUNCTION note()" -c "ALTER TABLE pets DISABLE TRIGGER pet_note" \
  -c "CREATE TABLE tags (id int PRIMARY KEY, owner int REFERENCES owners)" -c "INSERT INTO tags VALUES (1, 1)" \
  -c "CREATE TABLE collars (id int PRIMARY KEY, owner int REFERENCES owners ON DELETE CASCADE)" -c "INSERT INTO collars VALUES (1, 1)" \
  -c "SELECT rowbranch.enable(t) FROM unnest(ARRAY['items', 'owners', 'pets', 'collars']::regclass[]) t" \
  -c "SELECT rowbranch.create_branch('f')" \
  -c "GRANT ALL ON items TO rb_lt_other" -c "CREATE VIEW owners_v AS SELECT * FROM owners"
seen() { q -c "WITH gone AS (DELETE FROM seen RETURNING what) SELECT string_agg(what, ',' ORDER BY what) FROM gone"; }
statement="EXECUTE FUNCTION note()"

check "a statement trigger made after enable()" "$(q -c "CREATE TRIGGER st_after AFTER UPDATE ON items FOR EACH STATEMENT $statement" \
  -c "CREATE TRIGGER st_after AFTER UPDATE ON plain FOR EACH STATEMENT $statement" && echo made)" "made"
check "it fires once for an UPDATE of two rows on f, as on a plain table" \
  "$(on f -c "UPDATE items SET n = n + 1 WHERE id IN (1, 2)" && seen && q -c "UPDATE plain SET n = n + 1 WHERE id IN (1, 2)" && seen)" \
  "st_after STATEMENT UPDATE
st_after STATEMENT UPDATE"
check "it fires once for an UPDATE of no rows" "$(on f -c "UPDATE items SET n = 0 WHERE id = 99" && seen)" "st_after STATEMENT UPDATE"
check "it is on the storage table, not the view" \
  "$(q -c "SELECT count(*) FROM pg_trigger WHERE tgname = 'st_after' AND tgrelid = 'items'::regclass" \
       -c "SELECT tgenabled FROM pg_trigger WHERE tgname = 'st_after' AND tgrelid = (SELECT data_rel FROM rowbranch.enabled WHERE user_rel = 'items'::regclass)" \
       -c "SELECT triggers FROM rowbranch.enabled WHERE user_rel = 'items'::regclass")" "0
D
{Ost_after}"
check "DROP TRIGGER of the statement trigger" "$(q -c "DROP TRIGGER st_after ON items" -c "DROP TRIGGER st_after ON plain" \
  && on f -c "UPDATE items SET n = n + 1 WHERE id = 1" && seen)" ""

check "a constraint trigger fires and can be dropped" "$(q -c "CREATE CONSTRAINT TRIGGER w AFTER UPDATE ON items DEFERRABLE INITIALLY DEFERRED FOR EACH ROW $statement" \
  && on f -c "UPDATE items SET n = n + 1 WHERE id = 1" && seen && q -c "DROP TRIGGER w ON items")" "w ROW UPDATE"
check "INSTEAD OF gives what a plain table gives" \
  "$(code main -c "CREATE TRIGGER w INSTEAD OF UPDATE ON items FOR EACH ROW $statement") $(code main -c "CREATE TRIGGER w INSTEAD OF UPDATE ON plain FOR EACH ROW $statement")" \
  "42809 42809"
check "nothing was made by the refused statements" \
  "$(q -c "SELECT count(*) FROM pg_trigger WHERE tgname = 'w'" -c "SELECT triggers FROM rowbranch.enabled WHERE user_rel = 'items'::regclass")" "0
{}"

check "CREATE TRIGGER with a name of a trigger disabled before enable()" \
  "$(q -c "CREATE TRIGGER sleeper BEFORE UPDATE ON items FOR EACH ROW $statement" | grep -o 'ERROR: .*')" \
  'ERROR:  trigger "sleeper" for relation "items" already exists'
check "ENABLE TRIGGER of a trigger disabled before enable()" \
  "$(q -c "ALTER TABLE items ENABLE TRIGGER sleeper" && on f -c "INSERT INTO items VALUES (10, 'x', 0) RETURNING val")" "x-z"
check "DISABLE TRIGGER ALL stops it on main, on f and on a branch made afterwards" \
  "$(q -c "ALTER TABLE items DISABLE TRIGGER ALL" -c "SELECT rowbranch.create_branch('h')" >/dev/null \
     && on main -c "INSERT INTO items VALUES (20, 'p', 0) RETURNING val" && on f -c "INSERT INTO items VALUES (21, 'q', 0) RETURNING val" \
     && on h -c "INSERT INTO items VALUES (22, 'r', 0) RETURNING val")" "p
q
r"
check "ENABLE TRIGGER USER turns it on again" "$(q -c "ALTER TABLE items ENABLE TRIGGER USER" && on h -c "INSERT INTO items VALUES (23, 's', 0) RETURNING val")" "s-z"
check "DISABLE TRIGGER USER stops it" "$(q -c "ALTER TABLE items DISABLE TRIGGER USER" && on f -c "INSERT INTO items VALUES (24, 't', 0) RETURNING val")" "t"
check "ENABLE TRIGGER ALL turns it on again" "$(q -c "ALTER TABLE items ENABLE TRIGGER ALL" && on f -c "INSERT INTO items VALUES (25, 'u', 0) RETURNING val")" "u-z"
check "ENABLE REPLICA TRIGGER: it does not fire in an ordinary session" \
  "$(q -c "ALTER TABLE items ENABLE REPLICA TRIGGER sleeper" && on f -c "INSERT INTO items VALUES (26, 'v', 0) RETURNING val" \
     && q -c "SELECT triggers FROM rowbranch.enabled WHERE user_rel = 'items'::regclass")" "v
{Rsleeper}"
check "ENABLE ALWAYS TRIGGER: it fires" \
  "$(q -c "ALTER TABLE items ENABLE ALWAYS TRIGGER sleeper" && on f -c "INSERT INTO items VALUES (27, 'w', 0) RETURNING val" \
     && q -c "SELECT triggers FROM rowbranch.enabled WHERE user_rel = 'items'::regclass")" "w-z
{Asleeper}"
check "DISABLE TRIGGER with an action outside the list in one statement is refused" "$(code main -c "ALTER TABLE items DISABLE TRIGGER sleeper, ENABLE ROW LEVEL SECURITY")" "0A000"
check "DISABLE TRIGGER of an unknown trigger" "$(code main -c "ALTER TABLE items DISABLE TRIGGER nope")" "42704"
check "DISABLE TRIGGER of the extension's own trigger" "$(code main -c "ALTER TABLE items DISABLE TRIGGER rowbranch_write")" "42704"
check "DISABLE TRIGGER by a role that does not own the table" "$(code main -U rb_lt_other -c "ALTER TABLE items DISABLE TRIGGER sleeper")" "42501"
check "DROP TRIGGER by a role that does not own the table" "$(code main -U rb_lt_other -c "DROP TRIGGER sleeper ON items")" "42501"
check "ALTER TRIGGER ... RENAME: it fires under the new name, with its firing mode" \
  "$(q -c "ALTER TRIGGER sleeper ON items RENAME TO awake" && on f -c "INSERT INTO items VALUES (28, 'x', 0) RETURNING val" \
     && q -c "SELECT triggers FROM rowbranch.enabled WHERE user_rel = 'items'::regclass")" "x-z
{Aawake}"
check "the old name is unknown after RENAME" \
  "$(code main -c "ALTER TABLE items DISABLE TRIGGER sleeper") $(code main -c "DROP TRIGGER sleeper ON items")" "42704 42704"
check "TG_NAME is the new name" \
  "$(q -c "CREATE TRIGGER namer AFTER INSERT ON items FOR EACH ROW $statement" -c "ALTER TRIGGER namer ON items RENAME TO renamed" \
     && on f -c "INSERT INTO items VALUES (29, 'y', 0)" && seen)" "renamed ROW INSERT"
check "RENAME to a name the table has gives what a plain table gives" \
  "$(q -c "ALTER TRIGGER renamed ON items RENAME TO awake" | grep -o 'ERROR: .*') $(code main -c "ALTER TRIGGER renamed ON items RENAME TO awake") $(setup \
     -c "CREATE TRIGGER p1 AFTER INSERT ON plain FOR EACH ROW $statement" -c "CREATE TRIGGER p2 AFTER INSERT ON plain FOR EACH ROW $statement" \
     && code main -c "ALTER TRIGGER p1 ON plain RENAME TO p2")" 'ERROR:  trigger "awake" for relation "items" already exists 42710 42710'
check "RENAME of an unknown trigger gives what a plain table gives" \
  "$(code main -c "ALTER TRIGGER nope ON items RENAME TO x") $(code main -c "ALTER TRIGGER nope ON plain RENAME TO x")" "42704 42704"
check "RENAME by a role that does not own the table" "$(code main -U rb_lt_other -c "ALTER TRIGGER awake ON items RENAME TO other")" "42501"
check "RENAME to a name the extension keeps for itself" "$(code main -c "ALTER TRIGGER awake ON items RENAME TO rowbranch_x")" "42939"
check "the trigger fires under its first name again after RENAME back and ENABLE TRIGGER" \
  "$(q -c "DROP TRIGGER renamed ON items" -c "DROP TRIGGER p1 ON plain" -c "DROP TRIGGER p2 ON plain" \
       -c "ALTER TRIGGER awake ON items RENAME TO sleeper" -c "ALTER TABLE items ENABLE TRIGGER sleeper" \
     && on f -c "INSERT INTO items VALUES (11, 'y', 0) RETURNING val" && q -c "SELECT triggers FROM rowbranch.enabled WHERE user_rel = 'items'::regclass")" "y-z
{Osleeper}"

check "CREATE OR REPLACE TRIGGER replaces it and leaves it enabled" \
  "$(q -c "ALTER TABLE items DISABLE TRIGGER sleeper" -c "CREATE OR REPLACE TRIGGER sleeper BEFORE INSERT ON items FOR EACH ROW EXECUTE FUNCTION tag('-r')" \
     && on f -c "INSERT INTO items VALUES (12, 'w', 0) RETURNING val")" "w-r"
check "ADD COLUMN keeps the trigger firing" \
  "$(q -c "ALTER TABLE items ADD COLUMN extra int" && on f -c "INSERT INTO items (id, val) VALUES (13, 'v') RETURNING val")" "v-r"
check "a disabled trigger stays disabled after ADD COLUMN" \
  "$(q -c "ALTER TABLE items DISABLE TRIGGER sleeper" -c "ALTER TABLE items DROP COLUMN extra" && on f -c "INSERT INTO items (id, val) VALUES (14, 'u') RETURNING val")" "u"
check "ALTER COLUMN TYPE keeps the trigger firing" \
  "$(q -c "ALTER TABLE items ENABLE TRIGGER sleeper" -c "ALTER TABLE items ALTER COLUMN n TYPE bigint" && on f -c "INSERT INTO items (id, val) VALUES (15, 't') RETURNING val")" "t-r"
check "DROP TRIGGER of the trigger made before enable()" \
  "$(q -c "DROP TRIGGER sleeper ON items" && on f -c "INSERT INTO items (id, val) VALUES (16, 's') RETURNING val" \
     && q -c "SELECT count(*) FROM pg_trigger WHERE tgname = 'sleeper'" -c "SELECT triggers FROM rowbranch.enabled WHERE user_rel = 'items'::regclass" \
     -c "SELECT count(*) FROM pg_trigger WHERE tgname IN ('rowbranch_before', 'rowbranch_rows_before', 'rowbranch_rows_after', 'rowbranch_rows_begin', 'rowbranch_rows_end')")" "s
0
{}
0"
check "DROP TRIGGER IF EXISTS of a dropped trigger" "$(code main -c "DROP TRIGGER IF EXISTS sleeper ON items")" ""

check "DISABLE TRIGGER ALL on the referencing table: its writes are not checked against a key to an enabled or a plain table" \
  "$(q -c "ALTER TABLE pets DISABLE TRIGGER ALL" && on f -c "INSERT INTO pets VALUES (2, 9, 1, 0) RETURNING id" \
     && on main -c "INSERT INTO pets VALUES (3, 1, 8, 0) RETURNING id")" "2
3"
check "ENABLE TRIGGER ALL checks later writes against both keys again" \
  "$(q -c "ALTER TABLE pets ENABLE TRIGGER ALL" && code f -c "INSERT INTO pets VALUES (4, 9, 1, 0)") $(code main -c "INSERT INTO pets VALUES (5, 1, 8, 0)")" \
  "23503 23503"
check "an UPDATE of another column of a row that breaks a key goes through" \
  "$(on f -c "UPDATE pets SET n = 1 WHERE id = 2 RETURNING id" && on main -c "UPDATE pets SET n = 1 WHERE id = 3 RETURNING id")" "2
3"
check "DISABLE TRIGGER USER leaves the keys checked" \
  "$(q -c "ALTER TABLE pets DISABLE TRIGGER USER" && code f -c "INSERT INTO pets VALUES (6, 9, 1, 0)") $(code main -c "INSERT INTO pets VALUES (6, 1, 8, 0)")" \
  "23503 23503"
check "ALL and USER also switch a trigger disabled before enable() and never named since" \
  "$(q -c "ALTER TABLE pets ENABLE TRIGGER USER" && on f -c "INSERT INTO pets VALUES (8, 1, 1, 0)" && seen)" "pet_note ROW INSERT"
check "deleting a referenced row is refused, and goes through without the key's action after DISABLE TRIGGER ALL on the referenced table" \
  "$(code main -c "DELETE FROM owners WHERE id = 1") $(code f -c "DELETE FROM owners_v WHERE id = 1") $(q -c "ALTER TABLE owners DISABLE TRIGGER ALL" \
     && on main -c "DELETE FROM owners WHERE id = 1 RETURNING id" && on f -c "DELETE FROM owners_v WHERE id = 1 RETURNING id" \
     && on main -c "SELECT count(*) FROM collars" && on f -c "SELECT count(*) FROM collars")" "23503 23503 1
1
1
1"
check "ENABLE TRIGGER ALL on the referenced table refuses it again" \
  "$(q -c "ALTER TABLE owners ENABLE TRIGGER ALL" && code main -c "DELETE FROM owners WHERE id = 2") $(code f -c "DELETE FROM owners_v WHERE id = 2")" "23503 23503"
check "DROP TABLE of a table that had triggers made after enable()" \
  "$(q -c "CREATE TRIGGER late BEFORE INSERT ON items FOR EACH ROW EXECUTE FUNCTION tag('!')" -c "DROP TABLE items" -c "SELECT count(*) FROM rowbranch.enabled WHERE user_rel::text = 'items'")" "0"
exit $status
