#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_deferrable" -c "CREATE DATABASE rb_deferrable"
export PGDATABASE=rb_deferrable
q() { psql -X -q -At "$@" 2>&1; }
on() { local branch=$1; shift; q -c "SET rowbranch.branch = '$branch'" "$@"; }
code() { on "$@" -v VERBOSITY=sqlstate | grep -o 'ERROR: *[0-9A-Z]\{5\}' | grep -o '[0-9A-Z]\{5\}$' | tail -1; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
setup -c "CREATE EXTENSION pg_rowbranch" \
  -c "CREATE TABLE seats (id int PRIMARY KEY, pos int NOT NULL, a int, b int)" \
  -c "INSERT INTO seats SELECT k, k, k, NULL FROM generate_series(1, 4) k" \
  -c "SELECT rowbranch.enable('seats')" \
  -c "ALTER TABLE seats ADD CONSTRAINT seats_pos_key UNIQUE (pos) DEFERRABLE INITIALLY DEFERRED" \
  -c "ALTER TABLE seats ADD CONSTRAINT seats_ab_key UNIQUE NULLS NOT DISTINCT (a, b) DEFERRABLE" \
  -c "SELECT rowbranch.create_branch('f')"

on f -c "UPDATE seats SET pos = 40 WHERE id = 4" >/dev/null
setup -c "SELECT rowbranch.create_branch('ff', 'f')"
check "a grandchild may take the value its parent gave up" "$(on ff -c "UPDATE seats SET pos = 4 WHERE id = 1 RETURNING pos")" "4"
check "a grandchild may not take a value its parent holds, at COMMIT" \
  "$(code ff -c "BEGIN" -c "UPDATE seats SET pos = 2 WHERE id = 3" -c "SELECT 'still open'" -c "COMMIT")" "23505"
check "a grandchild's pending duplicate raises at SET CONSTRAINTS by name" \
  "$(on ff -c "BEGIN" -c "UPDATE seats SET pos = 2 WHERE id = 3" -c "SET CONSTRAINTS seats_pos_key IMMEDIATE" -v VERBOSITY=sqlstate 2>&1 | grep -o '[0-9A-Z]\{5\}$' | head -1)" "23505"
check "a duplicate rolled back to a savepoint raises nothing" \
  "$(on ff -c "BEGIN" -c "SAVEPOINT s" -c "UPDATE seats SET pos = 2 WHERE id = 3" -c "ROLLBACK TO s" -c "COMMIT" -c "SELECT pos FROM seats WHERE id = 3")" "3"

check "NULLS NOT DISTINCT: a second (1, NULL) is refused at the end of the statement" "$(code f -c "UPDATE seats SET a = 1 WHERE id = 2")" "23505"
check "NULLS NOT DISTINCT: one UPDATE may swap two pairs" \
  "$(on f -c "UPDATE seats SET a = CASE id WHEN 1 THEN 2 ELSE 1 END WHERE id IN (1, 2)" -c "SELECT a FROM seats WHERE id IN (1, 2) ORDER BY id" | tr '\n' ' ')" "2 1 "

on main -c "UPDATE seats SET pos = 30 WHERE id = 3" >/dev/null
on f -c "INSERT INTO seats VALUES (5, 30, 5, NULL)" >/dev/null
check "merge refuses a result that holds a value twice" "$(code main -c "SELECT rowbranch.merge('f')")" "23505"
check "and changes nothing on main" "$(on main -c "SELECT count(*) FROM seats WHERE pos = 30")" "1"
on f -c "UPDATE seats SET pos = 50 WHERE id = 5" >/dev/null
check "merge goes through once the value is free" "$(on main -c "SELECT rowbranch.merge('f') > 0" -c "SELECT count(*) FROM seats")" "t
5"

check "RENAME CONSTRAINT: SET CONSTRAINTS takes the new name" \
  "$(on main -c "ALTER TABLE seats RENAME CONSTRAINT seats_pos_key TO seats_place_key" -c "BEGIN" -c "UPDATE seats SET pos = 2 WHERE id = 1" -c "SET CONSTRAINTS seats_place_key IMMEDIATE" -v VERBOSITY=sqlstate 2>&1 | grep -o '[0-9A-Z]\{5\}$' | head -1)" "23505"
check "RENAME CONSTRAINT with a check of it pending: a swap goes through" \
  "$(on main -c "BEGIN" -c "UPDATE seats SET pos = 2 WHERE id = 1" -c "ALTER TABLE seats RENAME CONSTRAINT seats_place_key TO seats_seat_key" \
       -c "UPDATE seats SET pos = 1 WHERE id = 2" -c "COMMIT" -c "SELECT string_agg(id || ':' || pos, ' ' ORDER BY id) FROM seats WHERE id IN (1, 2)")" "1:2 2:1"
check "ALTER INDEX ... RENAME with a check of it pending: the swap back goes through" \
  "$(on main -c "BEGIN" -c "UPDATE seats SET pos = 1 WHERE id = 1" -c "ALTER INDEX seats_seat_key RENAME TO seats_place_key" \
       -c "UPDATE seats SET pos = 2 WHERE id = 2" -c "COMMIT" -c "SELECT string_agg(id || ':' || pos, ' ' ORDER BY id) FROM seats WHERE id IN (1, 2)")" "1:1 2:2"
check "RENAME CONSTRAINT with a duplicate pending: COMMIT names the new name and takes the rename back" \
  "$(on main -c "BEGIN" -c "UPDATE seats SET pos = 2 WHERE id = 1" -c "ALTER TABLE seats RENAME CONSTRAINT seats_place_key TO seats_seat_key" -c "COMMIT" 2>&1 | grep -o 'unique constraint "[a-z_]*"')|$(code main -c "SET CONSTRAINTS seats_seat_key IMMEDIATE")" \
  'unique constraint "seats_seat_key"|42704'
check "DROP CONSTRAINT with a check of it pending raises what a table raises" \
  "$(on main -c "BEGIN" -c "UPDATE seats SET pos = 2 WHERE id = 1" -c "ALTER TABLE seats DROP CONSTRAINT seats_place_key" 2>&1 | grep -o 'ERROR: .*')" \
  'ERROR:  cannot ALTER TABLE "seats" because it has pending trigger events'
check "DROP CONSTRAINT of another deferrable constraint while a check of the table is pending" \
  "$(code main -c "BEGIN" -c "UPDATE seats SET pos = 2 WHERE id = 1" -c "ALTER TABLE seats DROP CONSTRAINT seats_ab_key")" "55006"
check "ON CONFLICT with a deferrable arbiter" "$(code main -c "INSERT INTO seats VALUES (9, 2, 9, NULL) ON CONFLICT (pos) DO NOTHING")" "55000"
check "ON CONFLICT ON CONSTRAINT of a deferrable unique constraint" \
  "$(code main -c "INSERT INTO seats VALUES (9, 2, 9, NULL) ON CONFLICT ON CONSTRAINT seats_place_key DO NOTHING")" "55000"
check "a foreign key to the columns of a deferrable unique constraint" \
  "$(code main -c "CREATE TABLE refs (id int PRIMARY KEY, p int)" -c "SELECT rowbranch.enable('refs')" -c "ALTER TABLE refs ADD FOREIGN KEY (p) REFERENCES seats (pos)")" "55000"
check "disable() keeps both constraints deferrable as they were" \
  "$(on main -c "SELECT rowbranch.drop_branch('ff')" -c "SELECT rowbranch.drop_branch('f')" -c "SELECT rowbranch.disable('seats')" -c "SELECT conname || ':' || condeferrable || condeferred FROM pg_constraint WHERE conrelid = 'seats'::regclass AND contype = 'u' ORDER BY 1" | tr '\n' ' ')" \
  "   seats_ab_key:truefalse seats_place_key:truetrue "
check "after disable() the table defers as a table does" \
  "$(code main -c "BEGIN" -c "UPDATE seats SET pos = 2 WHERE id = 1" -c "SELECT 'open'" -c "COMMIT")" "23505"
setup -c "SELECT rowbranch.enable('seats')" -c "SELECT rowbranch.create_branch('g')"
check "enable() keeps an INITIALLY DEFERRED constraint deferred, checked at COMMIT" \
  "$(code g -c "BEGIN" -c "UPDATE seats SET pos = 2 WHERE id = 1" -c "SELECT 'still open'" -c "COMMIT")" "23505"
check "and an INITIALLY IMMEDIATE one checked at the end of the statement, NULLS NOT DISTINCT kept" \
  "$(code g -c "BEGIN" -c "UPDATE seats SET a = 2, b = NULL WHERE id = 3" -c "ROLLBACK")" "23505"
check "SET CONSTRAINTS takes the name the constraint had before enable()" \
  "$(on g -c "BEGIN" -c "UPDATE seats SET pos = 2 WHERE id = 1" -c "SET CONSTRAINTS seats_place_key IMMEDIATE" -v VERBOSITY=sqlstate 2>&1 | grep -o '[0-9A-Z]\{5\}$' | head -1)" "23505"
check "the value is taken per branch" "$(on g -c "UPDATE seats SET pos = 60 WHERE id = 1" -c "SELECT pos FROM seats WHERE id = 1")|$(on main -c "UPDATE seats SET pos = 61 WHERE id = 1 RETURNING pos")" "60|61"
setup -c "SELECT rowbranch.drop_branch('g')" -c "ALTER TABLE seats DROP CONSTRAINT seats_place_key" -c "ALTER TABLE seats DROP CONSTRAINT seats_ab_key" \
  -c "ALTER TABLE seats ADD CONSTRAINT seats_pos_key UNIQUE (pos) DEFERRABLE"
check "DROP CONSTRAINT frees the value and the name" \
  "$(on main -c "ALTER TABLE seats DROP CONSTRAINT seats_pos_key" -c "UPDATE seats SET pos = 2 WHERE id = 1 RETURNING pos")|$(code main -c "SET CONSTRAINTS seats_pos_key IMMEDIATE")" "2|42704"

copies() { q -c "SELECT count(*) FROM rowbranch.enabled e JOIN pg_index i ON i.indrelid = e.base_rel
                  WHERE e.user_rel = 'stalls'::regclass AND pg_get_indexdef(i.indexrelid) LIKE '% (rb_branch, $1) WHERE (NOT rb_dead)'"; }
setup -c "CREATE TABLE stalls (id int PRIMARY KEY, shop text, label text, pos int, CONSTRAINT stalls_key UNIQUE (shop, label) DEFERRABLE)" \
  -c "INSERT INTO stalls SELECT k, 's,' || k, '{' || k || '}', k FROM generate_series(1, 300) k" \
  -c "SELECT rowbranch.enable('stalls')" \
  -c "ALTER TABLE stalls ADD CONSTRAINT stalls_pos_key UNIQUE (pos) DEFERRABLE INITIALLY DEFERRED" \
  -c "SELECT rowbranch.create_branch('h')"
check "base_<n> has a copy of the index of a deferrable unique constraint, made by enable() and by ADD CONSTRAINT" \
  "$(copies 'shop, label')|$(copies 'pos')" "1|1"
setup -c "UPDATE stalls SET shop = 'm' || id, label = 'm', pos = pos + 1000 WHERE id <= 10"
check "h: a pair main replaced, which h still sees only in base_<n>" "$(code h -c "INSERT INTO stalls VALUES (401, 's,3', '{3}', 401)")" "23505"
check "h: a value main replaced, deferred to COMMIT" "$(code h -c "BEGIN" -c "INSERT INTO stalls VALUES (401, 's,401', '{401}', 3)" -c "SELECT 'open'" -c "COMMIT")" "23505"
check "h: a pair main gave a row after h was made" "$(on h -c "INSERT INTO stalls VALUES (402, 'm3', 'm', 1003) RETURNING id")" "402"
check "one UPDATE of 299 rows whose last one takes another row's pair raises" \
  "$(code main -c "UPDATE stalls SET shop = CASE id WHEN 300 THEN 's,50' ELSE shop || '!' END, label = CASE id WHEN 300 THEN '{50}' ELSE label END WHERE id <> 50")" "23505"
check "one UPDATE that changes every pair and repeats none goes through, on main and on h" \
  "$(on main -c "UPDATE stalls SET shop = label, label = shop" -c "SELECT count(DISTINCT (shop, label)) FROM stalls")|$(on h -c "UPDATE stalls SET shop = label, label = shop" -c "SELECT count(DISTINCT (shop, label)) FROM stalls")" "300|301"
check "a NULL in one column keeps two pairs apart" "$(on main -c "UPDATE stalls SET shop = NULL, label = 'x' WHERE id <= 5" -c "SELECT count(*) FROM stalls WHERE label = 'x'")" "5"
setup -c "ALTER TABLE stalls DROP CONSTRAINT stalls_pos_key" -c "ALTER TABLE stalls RENAME COLUMN label TO sign"
check "DROP CONSTRAINT takes its copy, RENAME COLUMN renames the other's column" "$(copies 'pos')|$(copies 'shop, sign')" "0|1"

exit $status
