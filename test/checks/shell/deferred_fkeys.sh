#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_deferred" -c "DROP DATABASE IF EXISTS rb_deferred_copy" \
  -c "DROP ROLE IF EXISTS rb_df_bob" -c "CREATE ROLE rb_df_bob LOGIN" -c "CREATE DATABASE rb_deferred" -c "CREATE DATABASE rb_deferred_copy"
export PGDATABASE=rb_deferred
q() { psql -X -q -At "$@" 2>&1; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }
run() {
  local who=$1 branch=$2 script=$3 verbosity=${4:-sqlstate}
  psql -X -q -At -U "$who" -v ON_ERROR_STOP=1 -v VERBOSITY="$verbosity" -c "SET rowbranch.branch = '$branch'" -f - <<<"$script" 2>&1 | tr '\n' ' '
}
same_text() {
  local label=$1 script=$2
  local plain enabled
  plain=$(run postgres main "${script//\{s\}/_p}" terse)
  enabled=$(run postgres f "${script//\{s\}/}" terse)
  check "$label (plain tables: $plain)" "$enabled" "${plain//_p/}"
}
same() {
  local label=$1 who=$2 script=$3
  local plain enabled
  plain=$(run "$who" main "${script//\{s\}/_p}")
  enabled=$(run "$who" f "${script//\{s\}/}")
  check "$label (plain tables: $plain)" "$enabled" "$plain"
}

TABLES="CREATE TABLE authors{s} (id int PRIMARY KEY, name text);
CREATE TABLE books{s} (id int PRIMARY KEY, author_id int CONSTRAINT books{s}_author_fk REFERENCES authors{s} (id)
  ON DELETE RESTRICT DEFERRABLE INITIALLY DEFERRED);
INSERT INTO authors{s} VALUES (1, 'a1'), (2, 'a2');
INSERT INTO books{s} VALUES (1, 1), (2, 2);
GRANT ALL ON authors{s}, books{s} TO rb_df_bob;
CREATE TABLE shelves{s} (id int PRIMARY KEY);
CREATE TABLE slots{s} (id int PRIMARY KEY, shelf_id int CONSTRAINT slots{s}_shelf_fk REFERENCES shelves{s} DEFERRABLE INITIALLY DEFERRED);"
q -c "CREATE EXTENSION pg_rowbranch" -c "${TABLES//\{s\}/}" -c "${TABLES//\{s\}/_p}" \
  -c "SELECT rowbranch.enable('authors')" -c "SELECT rowbranch.enable('books')" \
  -c "SELECT rowbranch.enable('shelves')" -c "SELECT rowbranch.enable('slots')" \
  -c "CREATE TABLE p2 (id int PRIMARY KEY)" -c "CREATE TABLE c2 (id int PRIMARY KEY, p int CONSTRAINT c2_p_fk REFERENCES p2 DEFERRABLE)" \
  -c "SELECT rowbranch.enable('p2')" -c "SELECT rowbranch.enable('c2')" \
  -c "CREATE TABLE p3 (id int PRIMARY KEY)" \
  -c "CREATE TABLE c3 (id int PRIMARY KEY, p int CONSTRAINT c3_p_fk REFERENCES p3 DEFERRABLE INITIALLY DEFERRED)" \
  -c "SELECT rowbranch.enable('c3')" -c "SELECT rowbranch.enable('p3')" -c "SELECT rowbranch.create_branch('f')" >/dev/null
check "all eight tables are enabled" "$(q -c "SELECT count(*) FROM rowbranch.enabled")" "8"

check "ON DELETE RESTRICT of a deferrable key refuses the delete at once (plain tables: 23001, as for every RESTRICT key)" \
  "$(run postgres f "BEGIN; DELETE FROM authors WHERE id = 1; SELECT 'not reached'; COMMIT;")" "psql:<stdin>:1: ERROR:  23001 "
same "ON UPDATE NO ACTION of the same key waits for COMMIT" postgres \
  "BEGIN; UPDATE authors{s} SET id = 10 WHERE id = 1; SELECT 'changed'; UPDATE books{s} SET author_id = 10 WHERE author_id = 1; COMMIT;
   SELECT string_agg(id || ':' || author_id, ' ' ORDER BY id) FROM books{s};"
same "an orphan deleted before COMMIT" postgres \
  "BEGIN; INSERT INTO books{s} VALUES (3, 9); DELETE FROM books{s} WHERE id = 3; COMMIT; SELECT count(*) FROM books{s};"
same "an orphan given an existing author before COMMIT" postgres \
  "BEGIN; INSERT INTO books{s} VALUES (3, 9); UPDATE books{s} SET author_id = 2 WHERE id = 3; COMMIT; DELETE FROM books{s} WHERE id = 3 RETURNING id;"
same "SET CONSTRAINTS ALL IMMEDIATE raises a pending violation" postgres \
  "BEGIN; INSERT INTO books{s} VALUES (3, 9) RETURNING id; SET CONSTRAINTS ALL IMMEDIATE; SELECT 'not reached'; COMMIT;"
same "a schema-qualified name in SET CONSTRAINTS" postgres \
  "BEGIN; INSERT INTO books{s} VALUES (3, 9) RETURNING id; SET CONSTRAINTS public.books{s}_author_fk IMMEDIATE; SELECT 'not reached'; COMMIT;"
same "SET CONSTRAINTS of a name no constraint has" postgres "BEGIN; SET CONSTRAINTS no_such_key{s} IMMEDIATE; COMMIT;"
same "SET CONSTRAINTS taken back by a savepoint" postgres \
  "BEGIN; SAVEPOINT s; SET CONSTRAINTS books{s}_author_fk IMMEDIATE; ROLLBACK TO s; INSERT INTO books{s} VALUES (3, 9) RETURNING id; ROLLBACK;"
same "a role that is not a superuser, at COMMIT" rb_df_bob "BEGIN; INSERT INTO books{s} VALUES (3, 9) RETURNING id; COMMIT;"
same "a role that is not a superuser, at SET CONSTRAINTS" rb_df_bob \
  "BEGIN; INSERT INTO books{s} VALUES (3, 9) RETURNING id; SET CONSTRAINTS books{s}_author_fk IMMEDIATE; COMMIT;"

pg_dump -d rb_deferred 2>/dev/null | psql -X -q -d rb_deferred_copy -f - >/dev/null 2>&1
check "restored copy: an orphan at COMMIT" \
  "$(PGDATABASE=rb_deferred_copy run postgres f "BEGIN; INSERT INTO books VALUES (3, 9) RETURNING id; COMMIT;")" "3 psql:<stdin>:1: ERROR:  23503 "
check "restored copy: SET CONSTRAINTS by the key's name" \
  "$(PGDATABASE=rb_deferred_copy run postgres f "BEGIN; INSERT INTO books VALUES (3, 9); SET CONSTRAINTS books_author_fk IMMEDIATE; COMMIT;")" \
  "psql:<stdin>:1: ERROR:  23503 "

same_text "RENAME CONSTRAINT with a check of the referenced side pending: COMMIT names the new name" \
  "BEGIN; UPDATE authors{s} SET id = 11 WHERE id = 10; ALTER TABLE books{s} RENAME CONSTRAINT books{s}_author_fk TO books{s}_author_ref; COMMIT;"
same_text "the transaction that failed so left the old name" "BEGIN; SET CONSTRAINTS books{s}_author_fk IMMEDIATE; COMMIT; SELECT 'kept';"
same_text "a rename taken back by a savepoint keeps the pending check under the old name" \
  "BEGIN; INSERT INTO books{s} VALUES (3, 9); SAVEPOINT s; ALTER TABLE books{s} RENAME CONSTRAINT books{s}_author_fk TO books{s}_author_ref;
   ROLLBACK TO s; SET CONSTRAINTS books{s}_author_fk IMMEDIATE; SELECT 'not reached'; COMMIT;"
same_text "a check queued before a rename and one after it run by the new name" \
  "BEGIN; INSERT INTO books{s} VALUES (3, 9); ALTER TABLE books{s} RENAME CONSTRAINT books{s}_author_fk TO books{s}_author_ref;
   INSERT INTO books{s} VALUES (4, 8); INSERT INTO authors{s} VALUES (9, 'late'); SET CONSTRAINTS books{s}_author_ref IMMEDIATE;
   SELECT 'not reached'; COMMIT;"
same_text "a key renamed with a check pending, the check made immediate, the key renamed back and a new check at COMMIT" \
  "BEGIN; INSERT INTO books{s} VALUES (3, 9); ALTER TABLE books{s} RENAME CONSTRAINT books{s}_author_fk TO books{s}_author_ref;
   INSERT INTO authors{s} VALUES (9, 'late'); SET CONSTRAINTS books{s}_author_ref IMMEDIATE;
   ALTER TABLE books{s} RENAME CONSTRAINT books{s}_author_ref TO books{s}_author_fk; INSERT INTO books{s} VALUES (4, 7); COMMIT;"
same "a key renamed back with a check pending, then the rows" postgres \
  "BEGIN; INSERT INTO books{s} VALUES (3, 9); ALTER TABLE books{s} RENAME CONSTRAINT books{s}_author_fk TO books{s}_author_ref;
   ALTER TABLE books{s} RENAME CONSTRAINT books{s}_author_ref TO books{s}_author_fk; INSERT INTO authors{s} VALUES (9, 'late'); COMMIT;
   SELECT string_agg(id || ':' || author_id, ' ' ORDER BY id) FROM books{s}; DELETE FROM books{s} WHERE id = 3 RETURNING id;
   DELETE FROM authors{s} WHERE id = 9 RETURNING id;"
same "ALTER CONSTRAINT of a key while only a check of another table is pending" postgres \
  "BEGIN; INSERT INTO books{s} VALUES (3, 9); ALTER TABLE slots{s} ALTER CONSTRAINT slots{s}_shelf_fk NOT DEFERRABLE;
   INSERT INTO authors{s} VALUES (9, 'late'); COMMIT; DELETE FROM books{s} WHERE id = 3 RETURNING id; DELETE FROM authors{s} WHERE id = 9 RETURNING id;
   BEGIN; INSERT INTO slots{s} VALUES (9, 99); SELECT 'not reached'; COMMIT;"
same "the key made deferrable again defers its check" postgres \
  "ALTER TABLE slots{s} ALTER CONSTRAINT slots{s}_shelf_fk DEFERRABLE INITIALLY DEFERRED;
   BEGIN; INSERT INTO slots{s} VALUES (1, 5); INSERT INTO shelves{s} VALUES (5); COMMIT; SELECT count(*) FROM slots{s};"
same "ALTER CONSTRAINT of a key while a check of its own table is pending" postgres \
  "BEGIN; INSERT INTO slots{s} VALUES (2, 6) RETURNING id; ALTER TABLE slots{s} ALTER CONSTRAINT slots{s}_shelf_fk DEFERRABLE INITIALLY IMMEDIATE; COMMIT;"
same_text "ALTER CONSTRAINT to INITIALLY IMMEDIATE with only a check of the referenced side pending leaves that check to COMMIT" \
  "BEGIN; DELETE FROM shelves{s} WHERE id = 5; ALTER TABLE slots{s} ALTER CONSTRAINT slots{s}_shelf_fk DEFERRABLE INITIALLY IMMEDIATE;
   SELECT 'altered'; COMMIT;"
same "the same with the referencing row deleted before COMMIT: the key is immediate in that transaction and after it" postgres \
  "BEGIN; DELETE FROM shelves{s} WHERE id = 5; ALTER TABLE slots{s} ALTER CONSTRAINT slots{s}_shelf_fk DEFERRABLE INITIALLY IMMEDIATE;
   DO \$\$ BEGIN INSERT INTO slots{s} VALUES (2, 6); EXCEPTION WHEN foreign_key_violation THEN RAISE NOTICE 'refused at once'; END \$\$;
   DELETE FROM slots{s} WHERE id = 1; COMMIT; SELECT (SELECT count(*) FROM shelves{s}), (SELECT count(*) FROM slots{s});
   BEGIN; INSERT INTO slots{s} VALUES (2, 6); SELECT 'not reached'; COMMIT;"
same "ALTER CONSTRAINT to INITIALLY DEFERRED with only a check of the referenced side pending, and the key deferred after it" postgres \
  "INSERT INTO shelves{s} VALUES (5); INSERT INTO slots{s} VALUES (1, 5);
   BEGIN; SET CONSTRAINTS slots{s}_shelf_fk DEFERRED; DELETE FROM shelves{s} WHERE id = 5;
   ALTER TABLE slots{s} ALTER CONSTRAINT slots{s}_shelf_fk DEFERRABLE INITIALLY DEFERRED; INSERT INTO shelves{s} VALUES (5); COMMIT;
   BEGIN; INSERT INTO slots{s} VALUES (2, 6); SELECT 'deferred'; ROLLBACK;"
same "SET CONSTRAINTS holds across ALTER CONSTRAINT" postgres \
  "BEGIN; SET CONSTRAINTS slots{s}_shelf_fk DEFERRED; ALTER TABLE slots{s} ALTER CONSTRAINT slots{s}_shelf_fk DEFERRABLE INITIALLY IMMEDIATE;
   INSERT INTO slots{s} VALUES (2, 6); SELECT 'deferred'; ROLLBACK;"
check "ALTER CONSTRAINT to NOT DEFERRABLE with only a check of the referenced side pending is refused rather than losing that check (a table allows it)" \
  "$(run postgres f "BEGIN; DELETE FROM shelves WHERE id = 5; ALTER TABLE slots ALTER CONSTRAINT slots_shelf_fk NOT DEFERRABLE; COMMIT;")" \
  "psql:<stdin>:1: ERROR:  55006 "
same "a check rolled back to a savepoint does not hold back ALTER CONSTRAINT" postgres \
  "BEGIN; SAVEPOINT s; INSERT INTO slots{s} VALUES (2, 6); ROLLBACK TO s;
   ALTER TABLE slots{s} ALTER CONSTRAINT slots{s}_shelf_fk DEFERRABLE INITIALLY IMMEDIATE; COMMIT;
   BEGIN; INSERT INTO slots{s} VALUES (2, 6); SELECT 'not reached'; COMMIT;"
same "a check that SET CONSTRAINTS ran does not hold back ALTER CONSTRAINT" postgres \
  "BEGIN; SET CONSTRAINTS slots{s}_shelf_fk DEFERRED; INSERT INTO slots{s} VALUES (2, 6); INSERT INTO shelves{s} VALUES (6);
   SET CONSTRAINTS slots{s}_shelf_fk IMMEDIATE; ALTER TABLE slots{s} ALTER CONSTRAINT slots{s}_shelf_fk DEFERRABLE INITIALLY DEFERRED; COMMIT;
   SELECT count(*) FROM slots{s};"
same "a check that SET CONSTRAINTS ran inside a savepoint rolled back is pending again" postgres \
  "BEGIN; INSERT INTO slots{s} VALUES (3, 7); SAVEPOINT s; INSERT INTO shelves{s} VALUES (7); SET CONSTRAINTS slots{s}_shelf_fk IMMEDIATE;
   ROLLBACK TO s; ALTER TABLE slots{s} ALTER CONSTRAINT slots{s}_shelf_fk DEFERRABLE INITIALLY IMMEDIATE; COMMIT;"
same "DROP CONSTRAINT of a key while only a check of another table is pending" postgres \
  "BEGIN; INSERT INTO books{s} VALUES (3, 9); ALTER TABLE slots{s} DROP CONSTRAINT slots{s}_shelf_fk; SELECT 'dropped'; ROLLBACK;"
same_text "DROP CONSTRAINT of a key while a check of its referenced table is pending" \
  "BEGIN; DELETE FROM shelves{s} WHERE id = 5; ALTER TABLE slots{s} DROP CONSTRAINT slots{s}_shelf_fk; COMMIT;"
same "dropping the key while it has a pending check" postgres \
  "BEGIN; INSERT INTO books{s} VALUES (3, 9) RETURNING id; ALTER TABLE books{s} DROP CONSTRAINT books{s}_author_fk; COMMIT;"
same "SET CONSTRAINTS after the key is dropped" postgres \
  "ALTER TABLE books{s} DROP CONSTRAINT books{s}_author_fk; BEGIN; SET CONSTRAINTS books{s}_author_fk IMMEDIATE; COMMIT;"
check "nothing of the dropped key is left, the keys of c2, c3 and slots stay" \
  "$(q -c "SELECT string_agg(conname, ' ' ORDER BY conname) FROM pg_constraint WHERE contype = 't'" \
       -c "SELECT count(*) FROM pg_trigger WHERE tgrelid = 'rowbranch.deferred_checks'::regclass")" "c2_p_fk c3_p_fk slots_shelf_fk
3"
check "the key of c2 can be set before its referenced table is dropped" \
  "$(run postgres main "BEGIN; SET CONSTRAINTS c2_p_fk IMMEDIATE; COMMIT;")" ""
q -c "DROP TABLE p2 CASCADE" >/dev/null
check "DROP TABLE of the referenced table ends the key's deferral" \
  "$(run postgres main "BEGIN; SET CONSTRAINTS c2_p_fk IMMEDIATE; COMMIT;")" "psql:<stdin>:1: ERROR:  42704 "
check "the referencing table enabled first: a child before its parent" \
  "$(run postgres f "BEGIN; INSERT INTO c3 VALUES (1, 1); INSERT INTO p3 VALUES (1); COMMIT; SELECT count(*) FROM c3;")" "1 "
check "the referencing table enabled first: an orphan at COMMIT" \
  "$(run postgres f "BEGIN; INSERT INTO c3 VALUES (2, 2) RETURNING id; COMMIT;")" "2 psql:<stdin>:1: ERROR:  23503 "

HELD="CREATE TABLE teams{s} (id int PRIMARY KEY, rank int, CONSTRAINT teams{s}_rank_key UNIQUE (rank) DEFERRABLE INITIALLY DEFERRED);
CREATE TABLE players{s} (id int PRIMARY KEY, team_id int CONSTRAINT players{s}_team_fk REFERENCES teams{s} DEFERRABLE INITIALLY DEFERRED,
  note text);
CREATE TABLE shifts{s} (id int PRIMARY KEY, during int4range,
  CONSTRAINT shifts{s}_apart EXCLUDE USING gist (during WITH &&) DEFERRABLE INITIALLY DEFERRED);
CREATE SCHEMA depot{s};
CREATE TABLE depot{s}.codes (id int PRIMARY KEY, n int CONSTRAINT codes_n_key UNIQUE DEFERRABLE INITIALLY DEFERRED);
INSERT INTO teams{s} VALUES (1, 1), (2, 2);
INSERT INTO players{s} VALUES (10, 1), (20, 2);
INSERT INTO shifts{s} VALUES (1, '[1,5)');
INSERT INTO depot{s}.codes VALUES (1, 1), (2, 2);
GRANT ALL ON teams{s}, players{s}, shifts{s} TO rb_df_bob;"
q -c "SELECT rowbranch.drop_branch('f')" -c "${HELD//\{s\}/}" -c "${HELD//\{s\}/_p}" \
  -c "SELECT rowbranch.enable('teams')" -c "SELECT rowbranch.enable('players')" -c "SELECT rowbranch.enable('shifts')" \
  -c "SELECT rowbranch.enable('depot.codes')" -c "SELECT rowbranch.create_branch('f')" >/dev/null
check "four more tables are enabled" "$(q -c "SELECT count(*) FROM rowbranch.enabled WHERE user_rel::text IN ('teams', 'players', 'shifts', 'depot.codes')")" "4"
ORPHAN="BEGIN; INSERT INTO players{s} VALUES (30, 99);"
UNREFERENCED="BEGIN; DELETE FROM teams{s} WHERE id = 2;"
TWICE="BEGIN; UPDATE teams{s} SET rank = 2 WHERE id = 1;"
OVERLAP="BEGIN; INSERT INTO shifts{s} VALUES (2, '[2,3)');"
same_text "ALTER TABLE while a check of a key's referencing side is pending" "$ORPHAN ALTER TABLE players{s} ADD COLUMN e int; COMMIT;"
same_text "ALTER TABLE while a check of the referenced side is pending" "$UNREFERENCED ALTER TABLE teams{s} DROP COLUMN rank, ADD COLUMN e int; COMMIT;"
same_text "ALTER TABLE while a check of a unique constraint is pending" "$TWICE ALTER TABLE teams{s} OWNER TO rb_df_bob; COMMIT;"
same_text "ALTER TABLE while a check of an exclusion constraint is pending" "$OVERLAP ALTER TABLE shifts{s} ENABLE ROW LEVEL SECURITY; COMMIT;"
same_text "ALTER TABLE of the other table of the key, and of a table without a pending check" \
  "$ORPHAN ALTER TABLE teams{s} ADD COLUMN e int; ALTER TABLE shifts{s} ADD COLUMN e int; SELECT 'altered'; ROLLBACK;"
same_text "ALTER TABLE once SET CONSTRAINTS ran the table's check, with a check of another table still pending" \
  "$OVERLAP INSERT INTO players{s} VALUES (30, 99); INSERT INTO teams{s} VALUES (99, 99); SET CONSTRAINTS players{s}_team_fk IMMEDIATE;
   ALTER TABLE players{s} ADD COLUMN e int; SELECT 'altered'; ROLLBACK;"
same_text "ALTER TABLE, TRUNCATE and DROP TABLE after writes under a unique constraint that make no duplicate" \
  "BEGIN; INSERT INTO depot{s}.codes VALUES (3, 3); UPDATE depot{s}.codes SET n = n + 10; ALTER TABLE depot{s}.codes ADD COLUMN e int;
   TRUNCATE depot{s}.codes; DROP TABLE depot{s}.codes; SELECT 'dropped'; ROLLBACK;"
psql -X -q -c "SET rowbranch.branch = 'f'" -c "BEGIN" -c "UPDATE depot.codes SET n = 77 WHERE id = 1" -c "SELECT pg_sleep(2)" -c "ROLLBACK" >/dev/null 2>&1 &
other=$!
sleep 1
check "ALTER TABLE after an immediate check that waited for another session and passed" \
  "$(run postgres f "BEGIN; SET CONSTRAINTS ALL IMMEDIATE; UPDATE depot.codes SET n = 77 WHERE id = 2; ALTER TABLE depot.codes ADD COLUMN e int; SELECT 'altered'; ROLLBACK;")" \
  "altered "
wait $other
same "ALTER TABLE by a role that does not own the table" rb_df_bob "$ORPHAN ALTER TABLE players{s} ADD COLUMN e int; COMMIT;"
same "ALTER TABLE in a transaction that is read-only by then" postgres \
  "$ORPHAN SET TRANSACTION READ ONLY; ALTER TABLE players{s} ADD COLUMN e int; COMMIT;"
same_text "CREATE INDEX while a check of the table is pending, also of a name that is taken" \
  "$UNREFERENCED CREATE INDEX IF NOT EXISTS teams{s}_rank_key ON teams{s} (id); COMMIT;"
same "CREATE INDEX on an expression that does not parse" postgres "$ORPHAN CREATE INDEX ON players{s} ((nosuch + 1)); COMMIT;"
same_text "CREATE INDEX on the other table of the key" "$ORPHAN CREATE INDEX ON teams{s} (id); SELECT 'made'; ROLLBACK;"
same_text "an INSERT whose CREATE INDEX was caught twice in a function, with the row deleted before COMMIT" \
  "$ORPHAN DO \$\$ BEGIN FOR i IN 1..2 LOOP BEGIN CREATE INDEX players{s}_e ON players{s} ((team_id + 1));
   EXCEPTION WHEN object_in_use THEN RAISE NOTICE '%', SQLERRM; DELETE FROM players{s} WHERE id = 29 + i; SET CONSTRAINTS ALL IMMEDIATE; END;
   END LOOP; END \$\$; COMMIT; DROP INDEX players{s}_e; SELECT count(*) FROM players{s};"
same_text "TRUNCATE while a check of the table is pending" "$TWICE TRUNCATE teams{s}, players{s}; COMMIT;"
same "TRUNCATE of a list that starts with a name no table has" postgres "$ORPHAN TRUNCATE nosuch, players{s}; COMMIT;"
same "TRUNCATE in a transaction that is read-only by then" postgres "$ORPHAN SET TRANSACTION READ ONLY; TRUNCATE players{s}; COMMIT;"
same_text "TRUNCATE of a table while only a check of another is pending" "$UNREFERENCED TRUNCATE players{s}; SELECT count(*) FROM players{s}; ROLLBACK;"
same_text "DROP TABLE while a check of the table is pending" "$OVERLAP DROP TABLE shifts{s}; COMMIT;"
same "DROP TABLE of a list with a name no table has" postgres "$OVERLAP DROP TABLE shifts{s}, nosuch; COMMIT;"
same_text "DROP TABLE of the referencing table while a check of the referenced side is pending" \
  "$UNREFERENCED DROP TABLE players{s}; SELECT 'dropped'; ROLLBACK;"
same_text "DROP TABLE ... CASCADE of the referenced table while a check of the referencing side is pending" \
  "$ORPHAN DROP TABLE teams{s} CASCADE; SELECT 'dropped'; ROLLBACK;"
same "DROP SCHEMA ... CASCADE while a check of a table in it is pending" postgres \
  "BEGIN; UPDATE depot{s}.codes SET n = 1; DROP SCHEMA depot{s} CASCADE; COMMIT;"
same "the tables hold what they held, and DROP SCHEMA without a pending check drops" postgres \
  "SELECT (SELECT count(*) FROM teams{s}), (SELECT count(*) FROM players{s}), (SELECT count(*) FROM shifts{s}), (SELECT count(*) FROM depot{s}.codes);
   DROP SCHEMA depot{s} CASCADE; SELECT 'dropped';"

RETYPED="ALTER TABLE players{s} ALTER COLUMN note TYPE varchar(40);"
same_text "a check of the referenced side runs at COMMIT after ALTER COLUMN TYPE on the referencing table" "$UNREFERENCED $RETYPED COMMIT;"
same_text "the same after DROP COLUMN" "$UNREFERENCED ALTER TABLE players{s} DROP COLUMN note; COMMIT;"
same "the same after a type change of the key's own column (a table raises 23503 at the ALTER)" postgres \
  "$UNREFERENCED ALTER TABLE players{s} ALTER COLUMN team_id TYPE bigint; COMMIT;"
same_text "the same after a type change taken back by a savepoint and another one kept" \
  "$UNREFERENCED SAVEPOINT s; $RETYPED ROLLBACK TO s; ALTER TABLE players{s} DROP COLUMN note; COMMIT;"
same_text "the check passes when the referencing row is deleted after the type change" \
  "$UNREFERENCED $RETYPED DELETE FROM players{s} WHERE id = 20; SET CONSTRAINTS ALL IMMEDIATE; SELECT 'passed'; ROLLBACK;"
same_text "SET CONSTRAINTS holds across a type change" \
  "BEGIN; SET CONSTRAINTS players{s}_team_fk IMMEDIATE; $RETYPED INSERT INTO players{s} VALUES (30, 99); SELECT 'not reached'; COMMIT;"
same_text "ALTER TABLE of the referenced table after the type change still sees the pending check" \
  "$UNREFERENCED $RETYPED ALTER TABLE teams{s} ADD COLUMN e int; COMMIT;"
check "an event trigger that adds a key of the same name to another table and remakes that table's view during the type change" \
  "$(run postgres f "BEGIN; COMMENT ON CONSTRAINT players_team_fk ON players IS 'of players';
     CREATE FUNCTION same_name() RETURNS event_trigger LANGUAGE plpgsql AS \$\$ BEGIN
       IF EXISTS (SELECT 1 FROM pg_class WHERE relname LIKE 'rowbranch_old_%')
          AND (SELECT count(*) FROM pg_constraint WHERE contype = 't' AND conname = 'players_team_fk') = 1 THEN
         ALTER TABLE public.shifts ADD CONSTRAINT players_team_fk FOREIGN KEY (id) REFERENCES public.teams DEFERRABLE INITIALLY DEFERRED;
         ALTER TABLE public.shifts ADD COLUMN e int;
         ALTER TABLE public.shifts DROP COLUMN e;
       END IF; END \$\$;
     CREATE EVENT TRIGGER same_name ON ddl_command_end WHEN TAG IN ('CREATE VIEW') EXECUTE FUNCTION same_name();
     DELETE FROM teams WHERE id = 2; ALTER TABLE players ALTER COLUMN note TYPE varchar(40); DROP EVENT TRIGGER same_name;
     SELECT string_agg(conrelid::regclass || ' ' || coalesce(obj_description(oid, 'pg_constraint'), '-'), ', ' ORDER BY conrelid::regclass::text)
       FROM pg_constraint WHERE contype = 't' AND conname = 'players_team_fk';
     COMMIT;")" "players of players, shifts - psql:<stdin>:13: ERROR:  23503 "
exit $status
