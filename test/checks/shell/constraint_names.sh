#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_connames" -c "CREATE DATABASE rb_connames"
export PGDATABASE=rb_connames
q() { psql -X -q -At "$@" 2>&1; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }
code() {
  local branch=$1 script=$2
  psql -X -q -At -v ON_ERROR_STOP=1 -v VERBOSITY=sqlstate -c "SET rowbranch.branch = '$branch'" -f - <<<"$script" 2>&1 | tr '\n' ' '
}
message() {
  local branch=$1 script=$2
  psql -X -q -At -v ON_ERROR_STOP=1 -v VERBOSITY=terse -c "SET rowbranch.branch = '$branch'" -f - <<<"$script" 2>&1 | sed 's/^psql:<stdin>:[0-9]*: //' | tr '\n' ' '
}

q -c "CREATE EXTENSION pg_rowbranch" \
  -c "CREATE TABLE towns (id int PRIMARY KEY, name text)" \
  -c "INSERT INTO towns VALUES (1, 'one'), (2, 'two')" \
  -c "CREATE TABLE teams (id int PRIMARY KEY, during int4range, CONSTRAINT teams_during_excl EXCLUDE USING gist (during WITH &&))" \
  -c "INSERT INTO teams VALUES (1, '[10,15)'), (2, '[20,25)')" \
  -c "CREATE TABLE members (id int PRIMARY KEY, team_id int CONSTRAINT members_team_fk REFERENCES teams, town_id int CONSTRAINT members_town_fk REFERENCES towns, nick text, CONSTRAINT members_id_pos CHECK (id > 0))" \
  -c "INSERT INTO members VALUES (10, 1, 1, 'a'), (20, 2, 2, 'b')" \
  -c "SELECT rowbranch.enable('teams')" -c "SELECT rowbranch.enable('members')" -c "SELECT rowbranch.create_branch('f')" >/dev/null
check "both tables are enabled" "$(q -c "SELECT count(*) FROM rowbranch.enabled")" "2"

check "a key made before enable() to a table that is not branched is renamed" "$(code main "ALTER TABLE members RENAME CONSTRAINT members_town_fk TO members_town_key;")" ""
check "deleting a town that a row of f refers to names the new name" \
  "$(message main "DELETE FROM towns WHERE id = 2;")" \
  "ERROR:  update or delete on table \"towns\" violates foreign key constraint \"members_town_key\" on table \"members\" "
check "a row of f with an unknown town names the new name" \
  "$(message f "INSERT INTO members VALUES (30, 1, 9, 'c');")" \
  "ERROR:  insert or update on table \"members\" violates foreign key constraint \"members_town_key\" "
check "the old name of that key is gone (42704)" "$(code main "ALTER TABLE members RENAME CONSTRAINT members_town_fk TO members_town_x;")" "psql:<stdin>:1: ERROR:  42704 "
check "that key cannot be made deferrable (0A000), and NOT DEFERRABLE changes nothing" \
  "$(code main "ALTER TABLE members ALTER CONSTRAINT members_town_key DEFERRABLE;"; code main "ALTER TABLE members ALTER CONSTRAINT members_town_key NOT DEFERRABLE;")" \
  "psql:<stdin>:1: ERROR:  0A000 "

q -c "CREATE TABLE regions (id int PRIMARY KEY)" -c "INSERT INTO regions VALUES (1), (2)" -c "ALTER TABLE members ADD COLUMN region int" \
  -c "ALTER TABLE members ADD CONSTRAINT members_region_fk FOREIGN KEY (region) REFERENCES regions" >/dev/null
check "a key made after enable() to a table that is not branched is renamed" \
  "$(code main "ALTER TABLE members RENAME CONSTRAINT members_region_fk TO members_region_key;"; code f "UPDATE members SET region = 2 WHERE id = 20 RETURNING region;")" "2 "
check "deleting a region that a row of f refers to names the new name" \
  "$(message main "DELETE FROM regions WHERE id = 2;")" \
  "ERROR:  update or delete on table \"regions\" violates foreign key constraint \"members_region_key\" on table \"members\" "
check "a row of f with an unknown region names the new name" \
  "$(message f "UPDATE members SET region = 9 WHERE id = 20;")" \
  "ERROR:  insert or update on table \"members\" violates foreign key constraint \"members_region_key\" "
check "that key cannot be made deferrable (0A000), NOT DEFERRABLE changes nothing, and DROP CONSTRAINT takes the new name" \
  "$(code main "ALTER TABLE members ALTER CONSTRAINT members_region_key DEFERRABLE INITIALLY DEFERRED;"; code main "ALTER TABLE members ALTER CONSTRAINT members_region_key NOT DEFERRABLE;"; code main "ALTER TABLE members DROP CONSTRAINT members_region_fk;"; code main "ALTER TABLE members DROP CONSTRAINT members_region_key;"; code main "DELETE FROM regions WHERE id = 2 RETURNING id;")" \
  "psql:<stdin>:1: ERROR:  0A000 psql:<stdin>:1: ERROR:  42704 2 "

check "a key between branched tables is renamed and made deferrable" \
  "$(code main "ALTER TABLE members RENAME CONSTRAINT members_team_fk TO members_team_key;
ALTER TABLE members ALTER CONSTRAINT members_team_key DEFERRABLE INITIALLY DEFERRED;")" ""
check "an orphan of f is refused at COMMIT under the new name" \
  "$(message f "BEGIN; INSERT INTO members VALUES (31, 7, 1, 'c'); SELECT 'inserted'; COMMIT;")" \
  "inserted ERROR:  insert or update on table \"members\" violates foreign key constraint \"members_team_key\" "
check "SET CONSTRAINTS takes the new name and not the old one" \
  "$(code f "BEGIN; SET CONSTRAINTS members_team_key IMMEDIATE; SELECT 'set'; SET CONSTRAINTS members_team_fk IMMEDIATE; COMMIT;")" \
  "set psql:<stdin>:1: ERROR:  42704 "
check "deleting a team that a row refers to waits for COMMIT, and a new row of the same key there lets it through" \
  "$(code f "BEGIN; DELETE FROM teams WHERE id = 1; SELECT 'deleted'; INSERT INTO teams VALUES (1, '[10,15)'); COMMIT; SELECT count(*) FROM members WHERE team_id = 1;")" "deleted 1 "
check "after INITIALLY IMMEDIATE an orphan is refused at the end of its statement" \
  "$(code f "ALTER TABLE members ALTER CONSTRAINT members_team_key DEFERRABLE INITIALLY IMMEDIATE;" ; code f "BEGIN; INSERT INTO members VALUES (32, 7, 1, 'c'); SELECT 'not reached'; COMMIT;")" \
  "psql:<stdin>:1: ERROR:  23503 "
check "ALTER CONSTRAINT of a CHECK, the primary key or an exclusion constraint gives 42809" \
  "$(code main "ALTER TABLE members ALTER CONSTRAINT members_id_pos DEFERRABLE;"; code main "ALTER TABLE members ALTER CONSTRAINT members_pkey NOT DEFERRABLE;"; code main "ALTER TABLE teams ALTER CONSTRAINT teams_during_excl DEFERRABLE;")" \
  "psql:<stdin>:1: ERROR:  42809 psql:<stdin>:1: ERROR:  42809 psql:<stdin>:1: ERROR:  42809 "
check "ALTER CONSTRAINT ... NOT ENFORCED of a key stays refused (0A000)" \
  "$(code main "ALTER TABLE members ALTER CONSTRAINT members_team_key NOT ENFORCED;")" "psql:<stdin>:1: ERROR:  0A000 "
check "a NOT NULL of a column branches keep beside the table's own is not one of the table's constraints (42704)" \
  "$(code main "ALTER TABLE members RENAME CONSTRAINT members_rb_seq_not_null TO members_seq_nn;"; code main "ALTER TABLE members ALTER CONSTRAINT members_rb_dead_not_null NO INHERIT;")" \
  "psql:<stdin>:1: ERROR:  42704 psql:<stdin>:1: ERROR:  42704 "

check "a NOT NULL added after enable() is renamed, and its old name is free for a CHECK" \
  "$(code main "ALTER TABLE members ADD CONSTRAINT members_nick_nn NOT NULL nick;
ALTER TABLE members RENAME CONSTRAINT members_nick_nn TO members_nick_required;
ALTER TABLE members ADD CONSTRAINT members_nick_nn CHECK (nick <> '');")" ""
check "NULL is refused on f, and the empty string by the CHECK of the old name" \
  "$(code f "INSERT INTO members VALUES (33, 1, 1, NULL);"; message f "INSERT INTO members VALUES (34, 1, 1, '');")" \
  "psql:<stdin>:1: ERROR:  23502 ERROR:  new row for relation \"members\" violates check constraint \"members_nick_nn\" "
check "DROP CONSTRAINT by the new name ends the NOT NULL on every branch" \
  "$(code main "ALTER TABLE members DROP CONSTRAINT members_nick_required;"; code f "INSERT INTO members VALUES (35, 1, 1, NULL) RETURNING id;")" "35 "

check "an exclusion constraint is renamed; a relation's name is refused (42P07)" \
  "$(code main "ALTER TABLE teams RENAME CONSTRAINT teams_during_excl TO teams_no_overlap;"; code main "ALTER TABLE teams RENAME CONSTRAINT teams_no_overlap TO towns;")" \
  "psql:<stdin>:1: ERROR:  42P07 "
q -c "SELECT rowbranch.create_branch('h')" >/dev/null
check "a branch made after the rename refuses an overlap under the new name" \
  "$(message h "INSERT INTO teams VALUES (5, '[12,13)');")" \
  "ERROR:  conflicting key value violates exclusion constraint \"teams_no_overlap\" "
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_connames_copy" -c "CREATE DATABASE rb_connames_copy"
pg_dump -d rb_connames | q -d rb_connames_copy -f - >/dev/null
copied() {
  local branch=$1 script=$2
  psql -X -q -At -d rb_connames_copy -v ON_ERROR_STOP=1 -v VERBOSITY=terse -c "SET rowbranch.branch = '$branch'" -f - <<<"$script" 2>&1 | sed 's/^psql:<stdin>:[0-9]*: //' | tr '\n' ' '
}
check "a restored dump refuses an overlap on h under the new name" \
  "$(copied h "INSERT INTO teams VALUES (5, '[12,13)');")" \
  "ERROR:  conflicting key value violates exclusion constraint \"teams_no_overlap\" "
check "a restored dump keeps the renamed key DEFERRABLE INITIALLY IMMEDIATE" \
  "$(copied f "INSERT INTO members VALUES (36, 7, 1, 'c');"; copied f "BEGIN; SET CONSTRAINTS members_team_key DEFERRED; INSERT INTO members VALUES (36, 7, 1, 'c'); SELECT 'inserted'; COMMIT;")" \
  "ERROR:  insert or update on table \"members\" violates foreign key constraint \"members_team_key\" inserted ERROR:  insert or update on table \"members\" violates foreign key constraint \"members_team_key\" "
check "a restored dump names the renamed key to a table that is not branched" \
  "$(copied main "DELETE FROM towns WHERE id = 2;")" \
  "ERROR:  update or delete on table \"towns\" violates foreign key constraint \"members_town_key\" on table \"members\" "

check "the renamed key made before enable() to a table that is not branched is dropped by its new name" \
  "$(code main "ALTER TABLE members DROP CONSTRAINT members_town_key;")" ""
check "afterwards f and main write rows with unknown towns, and a town a row refers to can be deleted" \
  "$(code f "INSERT INTO members VALUES (37, 1, 9, 'c') RETURNING id;"; code main "INSERT INTO members VALUES (38, 1, 8, 'c') RETURNING id;"; code main "DELETE FROM towns WHERE id = 2 RETURNING id;")" \
  "37 38 2 "
check "a second DROP CONSTRAINT gives 42704, and IF EXISTS gives PostgreSQL's notice" \
  "$(code main "ALTER TABLE members DROP CONSTRAINT members_town_key;"; message main "ALTER TABLE members DROP CONSTRAINT IF EXISTS members_town_key;")" \
  "psql:<stdin>:1: ERROR:  42704 NOTICE:  constraint \"members_town_key\" of relation \"members\" does not exist, skipping "
q -c "SELECT rowbranch.create_branch('k')" >/dev/null
check "a branch made after the drop writes a row with an unknown town, and merge brings it to main" \
  "$(code k "INSERT INTO members VALUES (39, 1, 7, 'c') RETURNING id;"; code main "SELECT rowbranch.merge('k') > 0; SELECT rowbranch.drop_branch('k');"; code main "SELECT id FROM members WHERE town_id IN (7, 8, 9) ORDER BY id;")" \
  "39 t  38 39 "

check "merge is refused under the new name when f and main add overlapping rows" \
  "$(code f "INSERT INTO teams VALUES (6, '[60,65)');"; code main "INSERT INTO teams VALUES (7, '[61,62)');"; message main "SELECT rowbranch.merge('f');")" \
  "ERROR:  conflicting key value violates exclusion constraint \"teams_no_overlap\" "
check "disable() gives the table its exclusion constraint under the new name" \
  "$(code main "DELETE FROM teams WHERE id = 7;"; q -c "SELECT rowbranch.drop_branch('h')" -c "SELECT rowbranch.merge('f')" -c "SELECT rowbranch.drop_branch('f')" \
       -c "ALTER TABLE members DROP CONSTRAINT members_team_key" -c "SELECT rowbranch.disable('teams')" >/dev/null;
     q -c "SELECT conname, contype FROM pg_constraint WHERE conrelid = 'teams'::regclass AND contype = 'x'")" "teams_no_overlap|x"
check "the row f wrote with an unknown town after the drop is on main after merging f" \
  "$(code main "SELECT id FROM members WHERE id = 37;")" "37 "

city_key() { q -c "SELECT conname, convalidated, obj_description(oid, 'pg_constraint') FROM pg_constraint WHERE conrelid = 'people'::regclass AND contype = 'f'"; }
q -c "CREATE TABLE cities (id int PRIMARY KEY)" -c "INSERT INTO cities VALUES (1), (2)" \
  -c "CREATE TABLE people (id int PRIMARY KEY, city_id int, name text)" \
  -c "ALTER TABLE people ADD CONSTRAINT people_city_fk FOREIGN KEY (city_id) REFERENCES cities NOT VALID" \
  -c "COMMENT ON CONSTRAINT people_city_fk ON people IS 'the city'" \
  -c "SET session_replication_role = replica" -c "INSERT INTO people VALUES (1, 1, 'a'), (2, 2, 'b'), (3, 99, 'stray'), (4, 98, 'stray')" \
  -c "SET session_replication_role = origin" -c "SELECT rowbranch.enable('people')" -c "SELECT rowbranch.disable('people')" >/dev/null
check "disable() gives back a NOT VALID key made before enable() to a plain table, NOT VALID and with its comment" "$(city_key)" "people_city_fk|f|the city"
q -c "SELECT rowbranch.enable('people')" -c "SELECT rowbranch.create_branch('p')" >/dev/null
check "VALIDATE of that key is refused with 23503 while p sees a row that breaks it, after main deleted and repointed its own" \
  "$(code main "DELETE FROM people WHERE id = 3; UPDATE people SET city_id = 1 WHERE id = 4;"; code main "ALTER TABLE people VALIDATE CONSTRAINT people_city_fk;")" \
  "psql:<stdin>:1: ERROR:  23503 "
check "on p an UPDATE of another column of a row that breaks the key, and a DELETE of such rows, go through" \
  "$(code p "UPDATE people SET name = 'still stray' WHERE id = 3 RETURNING id; DELETE FROM people WHERE id IN (3, 4) RETURNING id;")" "3 3 4 "
check "VALIDATE goes through once no branch sees such a row, and a second VALIDATE too" \
  "$(code main "ALTER TABLE people VALIDATE CONSTRAINT people_city_fk; ALTER TABLE people VALIDATE CONSTRAINT people_city_fk;")" ""
q -c "SELECT rowbranch.create_branch('q')" >/dev/null
check "afterwards p and a branch made later refuse a row that breaks the key" \
  "$(code p "INSERT INTO people VALUES (5, 97, 'x');"; code q "INSERT INTO people VALUES (6, 96, 'x');")" \
  "psql:<stdin>:1: ERROR:  23503 psql:<stdin>:1: ERROR:  23503 "
q -c "SELECT rowbranch.merge('p')" -c "SELECT rowbranch.drop_branch('p')" -c "SELECT rowbranch.drop_branch('q')" -c "SELECT rowbranch.disable('people')" >/dev/null
check "disable() gives back the validated key, validated and with its comment" "$(city_key)" "people_city_fk|t|the city"

exit $status
