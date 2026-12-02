#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_index_collations" -c "CREATE DATABASE rb_index_collations"
export PGDATABASE=rb_index_collations
q() { psql -X -q -At "$@" 2>&1; }
on() { local branch=$1; shift; q -c "SET rowbranch.branch = '$branch'" "$@"; }
code() { on "$@" -v VERBOSITY=sqlstate | grep -o 'ERROR: *[0-9A-Z]\{5\}' | grep -o '[0-9A-Z]\{5\}$' | tail -1; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
setup -c "CREATE EXTENSION pg_rowbranch" \
  -c "CREATE COLLATION ci (provider = icu, locale = 'und-u-ks-level2', deterministic = false)" \
  -c "CREATE TABLE shop (id int PRIMARY KEY, c text, d text)" -c "INSERT INTO shop VALUES (1, 'x', 'p'), (2, 'y', 'q')" \
  -c "CREATE UNIQUE INDEX shop_c_ci ON shop (c COLLATE ci)" -c "CREATE UNIQUE INDEX shop_d_ci ON shop ((d || '') COLLATE ci)" \
  -c "CREATE TABLE tag (id int PRIMARY KEY, c text)" -c "INSERT INTO tag VALUES (1, 'x')" \
  -c "CREATE TABLE slot (id int PRIMARY KEY, c text)" -c "INSERT INTO slot VALUES (1, 'x')" \
  -c "ALTER TABLE slot ADD CONSTRAINT slot_c_x EXCLUDE USING btree (c COLLATE ci WITH =)" \
  -c "SELECT rowbranch.enable(t) FROM unnest(ARRAY['shop', 'tag', 'slot']::regclass[]) t" \
  -c "SELECT rowbranch.create_branch('f')"

check "a column key compares under its index's collation" "$(code f -c "INSERT INTO shop VALUES (1001, 'X', 'f1')")" "23505"
check "an expression key compares under its index's collation" "$(code f -c "INSERT INTO shop VALUES (1002, 'f2', 'P')")" "23505"

setup -c "SET rowbranch.branch = 'f'" -c "INSERT INTO shop VALUES (1003, 'z', 'r')"
check "ALTER COLUMN ... TYPE: a value on f that main's row duplicates under the collation" \
  "$(code main -c "ALTER TABLE shop ALTER COLUMN c TYPE varchar(10) USING CASE id WHEN 1003 THEN 'Y' ELSE c END")" "23505"

setup -c "SET rowbranch.branch = 'f'" -c "INSERT INTO tag VALUES (1001, 'X')"
check "CREATE UNIQUE INDEX: a value on f that main's row duplicates under the collation" \
  "$(code main -c "CREATE UNIQUE INDEX tag_c_ci ON tag (c COLLATE ci)")" "23505"

check "an exclusion constraint compares under its key's collation" "$(code f -c "INSERT INTO slot VALUES (1001, 'X')")" "23P01"

exit $status
