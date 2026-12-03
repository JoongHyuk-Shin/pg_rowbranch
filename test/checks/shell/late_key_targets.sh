#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_late_key_targets" -c "CREATE DATABASE rb_late_key_targets"
export PGDATABASE=rb_late_key_targets
q() { psql -X -q -At "$@" 2>&1; }
on() { local branch=$1; shift; q -c "SET rowbranch.branch = '$branch'" "$@"; }
code() { on "$@" -v VERBOSITY=sqlstate | grep -o 'ERROR: *[0-9A-Z]\{5\}' | grep -o '[0-9A-Z]\{5\}$' | tail -1; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }
watchers() { q -c "SELECT count(*) FROM pg_trigger t WHERE t.tgrelid = '$1'::regclass AND t.tgfoid IN ('rowbranch.check_plain_parent_rows'::regproc, 'rowbranch.refuse_plain_parent_truncate'::regproc)"; }

setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
setup -c "CREATE EXTENSION pg_rowbranch" \
  -c "CREATE TABLE kinds (id int PRIMARY KEY, label text NOT NULL)" \
  -c "CREATE TABLE owners (id int PRIMARY KEY, code text NOT NULL UNIQUE)" \
  -c "CREATE TABLE pets (id int PRIMARY KEY, owner_code text, kind_id int, name text NOT NULL)" \
  -c "INSERT INTO kinds VALUES (1, 'cat'), (2, 'dog'), (3, 'bird'), (4, 'fish'), (5, 'frog')" \
  -c "INSERT INTO owners VALUES (1, 'o1'), (2, 'o2'), (3, 'o3')" \
  -c "INSERT INTO pets VALUES (1, 'o1', 1, 'p1'), (2, 'o2', 2, 'p2'), (3, NULL, 3, 'p3')" \
  -c "SELECT rowbranch.enable('owners')" -c "SELECT rowbranch.enable('pets')" \
  -c "SELECT rowbranch.create_branch('f')" -c "SELECT rowbranch.create_branch('g')"

check "a key to a plain table and a key to a unique constraint are made" \
  "$(on main -c "ALTER TABLE pets ADD CONSTRAINT pets_kind_fk FOREIGN KEY (kind_id) REFERENCES kinds" \
       -c "ALTER TABLE pets ADD CONSTRAINT pets_owner_code_fk FOREIGN KEY (owner_code) REFERENCES owners (code)" -c "SELECT 'made'"; watchers kinds)" \
  "made
3"
check "a key to a column list that no unique constraint covers" "$(code main -c "ALTER TABLE pets ADD FOREIGN KEY (kind_id, name) REFERENCES kinds (id, label)")" "42830"
check "a plain table without a primary key, with a deferrable one, with only a deferrable or an invalid unique index" \
  "$(on main -c "CREATE TABLE no_pk (id int, code text UNIQUE DEFERRABLE)" -c "CREATE TABLE late_pk (id int PRIMARY KEY DEFERRABLE)" \
       -c "CREATE TABLE half_uq (code text)" -c "INSERT INTO half_uq VALUES ('a'), ('a')" >/dev/null
     on main -c "CREATE UNIQUE INDEX CONCURRENTLY half_uq_code ON half_uq (code)" >/dev/null
     code main -c "ALTER TABLE pets ADD FOREIGN KEY (kind_id) REFERENCES no_pk"
     code main -c "ALTER TABLE pets ADD FOREIGN KEY (kind_id) REFERENCES late_pk"
     code main -c "ALTER TABLE pets ADD FOREIGN KEY (owner_code) REFERENCES no_pk (code)"
     code main -c "ALTER TABLE pets ADD FOREIGN KEY (owner_code) REFERENCES half_uq (code)")" \
  "42704
55000
55000
42830"
check "a key to a plain table with ON DELETE CASCADE" "$(code main -c "ALTER TABLE pets ADD FOREIGN KEY (kind_id) REFERENCES kinds ON DELETE CASCADE")" "0A000"
check "a deferrable key to a plain table" "$(code main -c "ALTER TABLE pets ADD FOREIGN KEY (kind_id) REFERENCES kinds DEFERRABLE")" "0A000"
check "a key to a view" "$(code main -c "CREATE VIEW kind_view AS SELECT * FROM kinds" -c "ALTER TABLE pets ADD FOREIGN KEY (kind_id) REFERENCES kind_view")" "42809"

check "deleting a plain row that main references" "$(code main -c "DELETE FROM kinds WHERE id = 1")" "23503"
check "deleting a plain row that only an inherited row on g references, after main and f deleted theirs" \
  "$(on main -c "DELETE FROM pets WHERE id = 3"; on f -c "DELETE FROM pets WHERE id = 3"; code main -c "DELETE FROM kinds WHERE id = 3")" "23503"
check "deleting it once no branch sees such a row" \
  "$(on g -c "UPDATE pets SET kind_id = 1 WHERE id = 3"; on main -c "DELETE FROM kinds WHERE id = 3 RETURNING id")" "3"
check "deleting a plain row that only a row f wrote references" \
  "$(on f -c "INSERT INTO pets VALUES (10, NULL, 4, 'f fish')"; code main -c "DELETE FROM kinds WHERE id = 4")" "23503"
check "changing the key of a plain row that f references" "$(code main -c "UPDATE kinds SET id = 40 WHERE id = 4")" "23503"
check "changing another column of a referenced plain row" "$(on main -c "UPDATE kinds SET label = 'goldfish' WHERE id = 4 RETURNING label")" "goldfish"
check "TRUNCATE of the plain table, also with the referencing table" "$(code main -c "TRUNCATE kinds"; code main -c "TRUNCATE kinds, pets")" "0A000
0A000"
check "a write on g with a kind the plain table lacks" "$(code g -c "INSERT INTO pets VALUES (20, NULL, 3, 'gone kind')")" "23503"
check "a branch made later inherits the key" "$(on main -c "SELECT rowbranch.create_branch('h')" >/dev/null; code h -c "UPDATE pets SET kind_id = 77 WHERE id = 1")" "23503"

check "merge applies rows that hold the key" \
  "$(on f -c "UPDATE pets SET kind_id = 5 WHERE id = 2"; on main -c "SELECT rowbranch.merge('f')"; on main -c "SELECT kind_id FROM pets WHERE id = 2")" "3
5"
check "merge checks rows written while the key was switched off" \
  "$(on main -c "SELECT rowbranch.create_branch('m')" -c "ALTER TABLE pets DISABLE TRIGGER ALL" >/dev/null; on m -c "INSERT INTO pets VALUES (21, NULL, 66, 'unchecked')"; on main -c "ALTER TABLE pets ENABLE TRIGGER ALL" >/dev/null; code main -c "SELECT rowbranch.merge('m')")" "23503"

check "deleting an owner that only g references through the unique column" \
  "$(on g -c "INSERT INTO owners VALUES (9, 'o9')" -c "INSERT INTO pets VALUES (22, 'o9', 1, 'g pet')"; code g -c "DELETE FROM owners WHERE id = 9"; on main -c "SELECT count(*) FROM owners WHERE code = 'o9'")" "23503
0"

check "a new column's REFERENCES to a unique constraint of a branched table" \
  "$(on main -c "ALTER TABLE pets ADD COLUMN sitter text REFERENCES owners (code)" -c "SELECT count(*) FROM rowbranch.foreign_keys WHERE name = 'pets_sitter_fkey'"
     code g -c "UPDATE pets SET sitter = 'o404' WHERE id = 1"; on g -c "UPDATE pets SET sitter = 'o9' WHERE id = 1 RETURNING sitter"; code main -c "UPDATE pets SET sitter = 'o9' WHERE id = 1")" \
  "1
23503
o9
23503"
check "the key follows a renamed plain table" \
  "$(on main -c "ALTER TABLE kinds RENAME TO species"; code f -c "INSERT INTO pets VALUES (30, NULL, 88, 'renamed')"; code main -c "DELETE FROM species WHERE id = 1")" "23503
23503"
check "the key follows a renamed column of the plain table" \
  "$(on main -c "ALTER TABLE species RENAME COLUMN id TO species_id"; code f -c "INSERT INTO pets VALUES (31, NULL, 89, 'renamed column')"
     on f -c "INSERT INTO pets VALUES (32, NULL, 2, 'fine') RETURNING id"; code main -c "DELETE FROM species WHERE species_id = 1")" \
  "23503
32
23503"

check "RESTRICT refuses a delete, and a key change even when another row takes the value; NOT VALID skips the rows already there" \
  "$(on main -c "CREATE TABLE colors (id int PRIMARY KEY)" -c "INSERT INTO colors VALUES (1), (2)" -c "ALTER TABLE pets ADD COLUMN color int" >/dev/null
     on f -c "UPDATE pets SET color = 9 WHERE id = 1" >/dev/null
     on main -c "UPDATE pets SET color = 1 WHERE id = 2" >/dev/null
     on main -c "ALTER TABLE pets ADD CONSTRAINT pets_color_fk FOREIGN KEY (color) REFERENCES colors ON DELETE RESTRICT ON UPDATE RESTRICT NOT VALID" -c "SELECT 'added'"
     code main -c "DELETE FROM colors WHERE id = 1"
     code main -c "UPDATE colors SET id = CASE id WHEN 1 THEN 3 ELSE 1 END WHERE id IN (1, 2)"
     on main -c "UPDATE colors SET id = id WHERE id = 1 RETURNING id"
     code main -c "ALTER TABLE pets VALIDATE CONSTRAINT pets_color_fk"
     on f -c "UPDATE pets SET color = 2 WHERE id = 1" >/dev/null
     on main -c "ALTER TABLE pets VALIDATE CONSTRAINT pets_color_fk" -c "SELECT 'validated'")" \
  "added
23001
23001
1
23503
validated"

check "DROP TABLE of the plain table without CASCADE" "$(code main -c "DROP TABLE colors")" "2BP01"
check "DROP TABLE ... CASCADE drops the key" \
  "$(on main -c "DROP TABLE colors CASCADE" 2>&1 | grep -c "drop cascades to constraint pets_color_fk"; on f -c "UPDATE pets SET color = 404 WHERE id = 1 RETURNING color"; q -c "SELECT count(*) FROM rowbranch.foreign_keys WHERE name = 'pets_color_fk'")" \
  "1
404
0"
check "DROP CONSTRAINT ends the key and drops the plain table's triggers" \
  "$(on main -c "ALTER TABLE pets DROP CONSTRAINT pets_kind_fk"; on g -c "INSERT INTO pets VALUES (40, NULL, 404, 'free') RETURNING kind_id"; watchers species)" \
  "404
0"
check "DROP TABLE of the referencing table drops the plain table's triggers" \
  "$(q -c "SELECT rowbranch.drop_branch(n) FROM unnest(ARRAY['f', 'g', 'h', 'm']) n" >/dev/null
     on main -c "CREATE TABLE tags (id int PRIMARY KEY)" -c "CREATE TABLE notes (id int PRIMARY KEY, tag int)" -c "SELECT rowbranch.enable('notes')" >/dev/null
     on main -c "ALTER TABLE notes ADD FOREIGN KEY (tag) REFERENCES tags"; watchers tags
     on main -c "DROP TABLE notes"; watchers tags; on main -c "DELETE FROM tags" -c "TRUNCATE tags" -c "SELECT 'free'")" \
  "3
0
free"
check "enable() of the plain table turns the key into one between branched tables" \
  "$(on main -c "CREATE TABLE marks (id int PRIMARY KEY)" -c "CREATE TABLE marked (id int PRIMARY KEY, mark int)" -c "INSERT INTO marks VALUES (1), (2)" \
       -c "SELECT rowbranch.enable('marked')" -c "ALTER TABLE marked ADD CONSTRAINT marked_mark_fk FOREIGN KEY (mark) REFERENCES marks" >/dev/null
     on main -c "INSERT INTO marked VALUES (1, 1)" -c "SELECT rowbranch.enable('marks')" -c "SELECT rowbranch.create_branch('k')" >/dev/null
     q -c "SELECT count(*) FROM pg_trigger t WHERE t.tgfoid IN ('rowbranch.check_plain_parent_rows'::regproc, 'rowbranch.refuse_plain_parent_truncate'::regproc)"
     on k -c "DELETE FROM marks WHERE id = 2 RETURNING id"; code k -c "DELETE FROM marks WHERE id = 1"; code k -c "INSERT INTO marked VALUES (2, 2)")" \
  "0
2
23503
23503"
check "disable() refuses a table with a key to a plain table until the key is dropped" \
  "$(q -c "SELECT rowbranch.drop_branch('k')" >/dev/null
     on main -c "CREATE TABLE sizes (id int PRIMARY KEY)" -c "CREATE TABLE boxes (id int PRIMARY KEY, size int)" -c "SELECT rowbranch.enable('boxes')" \
       -c "ALTER TABLE boxes ADD CONSTRAINT boxes_size_fk FOREIGN KEY (size) REFERENCES sizes" >/dev/null
     code main -c "SELECT rowbranch.disable('boxes')"
     on main -c "ALTER TABLE boxes DROP CONSTRAINT boxes_size_fk" -c "SELECT 'disabled' FROM rowbranch.disable('boxes')"; watchers sizes)" \
  "RB400
disabled
0"

exit $status
