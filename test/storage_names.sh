#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_storage_names" -c "CREATE DATABASE rb_storage_names"
export PGDATABASE=rb_storage_names
q() { psql -X -q -At "$@" 2>&1; }
code() { q -v VERBOSITY=sqlstate "$@" | grep -o 'ERROR: *[0-9A-Z]\{5\}' | grep -o '[0-9A-Z]\{5\}$' | tail -1; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

q -v ON_ERROR_STOP=1 -c "CREATE EXTENSION pg_rowbranch" \
  -c "CREATE TABLE shop (id int PRIMARY KEY, n int)" -c "INSERT INTO shop SELECT k, k FROM generate_series(1, 5) k" \
  -c "CREATE TABLE early (id int PRIMARY KEY, n int, CONSTRAINT early_rb_seq_not_null CHECK (n > 0))" \
  -c "CREATE TABLE stock (id int PRIMARY KEY, n int)" -c "INSERT INTO stock SELECT k, k FROM generate_series(1, 5) k" \
  -c "CREATE TABLE stock_kids (id int PRIMARY KEY, pid int)" -c "INSERT INTO stock_kids VALUES (10, 1)" \
  -c "SELECT rowbranch.enable('shop')" -c "SELECT rowbranch.enable('early')" \
  -c "SELECT rowbranch.enable('stock')" -c "SELECT rowbranch.enable('stock_kids')" -c "SELECT rowbranch.create_branch('f')" \
  >/dev/null || { echo "FAIL setup"; exit 1; }

check "an exclusion constraint takes a storage NOT NULL name and holds on f" \
  "$(q -c "ALTER TABLE shop ADD CONSTRAINT shop_rb_seq_not_null EXCLUDE USING btree (n WITH =)" >/dev/null
     code -c "SET rowbranch.branch = 'f'" -c "INSERT INTO shop VALUES (100, 2)")" "23P01"
check "the exclusion constraint is renamed to another storage NOT NULL name and still holds" \
  "$(q -c "ALTER TABLE shop RENAME CONSTRAINT shop_rb_seq_not_null TO shop_rb_dead_not_null" >/dev/null
     code -c "INSERT INTO shop VALUES (101, 3)")" "23P01"
check "DROP CONSTRAINT ends the exclusion constraint under its new name" \
  "$(q -c "ALTER TABLE shop DROP CONSTRAINT shop_rb_dead_not_null" -c "INSERT INTO shop VALUES (101, 3) RETURNING id")" "101"
check "a CHECK renamed to a storage NOT NULL name holds on main and on f" \
  "$(q -c "ALTER TABLE shop ADD CONSTRAINT shop_small CHECK (n < 1000)" >/dev/null
     q -c "ALTER TABLE shop RENAME CONSTRAINT shop_small TO shop_rb_branch_not_null"; code -c "INSERT INTO shop VALUES (102, 5000)")$(code -c "SET rowbranch.branch = 'f'" -c "INSERT INTO shop VALUES (103, 5000)")" "2351423514"
check "DROP CONSTRAINT ends that CHECK, then the name is gone" \
  "$(q -c "ALTER TABLE shop DROP CONSTRAINT shop_rb_branch_not_null" -c "INSERT INTO shop VALUES (104, 5000) RETURNING id")$(code -c "ALTER TABLE shop DROP CONSTRAINT shop_rb_branch_not_null")" "10442704"
check "a CHECK made before enable() under a storage NOT NULL name keeps it" \
  "$(code -c "INSERT INTO early VALUES (1, 0)")$(code -c "SET rowbranch.branch = 'f'" -c "INSERT INTO early VALUES (2, 0)")" "2351423514"
check "the storage NOT NULL of such a table took another name, which the table does not have" \
  "$(code -c "ALTER TABLE early DROP CONSTRAINT early_rb_seq_not_null1")" "42704"
check "VALIDATE CONSTRAINT and DROP CONSTRAINT of the early CHECK" \
  "$(q -c "ALTER TABLE early VALIDATE CONSTRAINT early_rb_seq_not_null" -c "ALTER TABLE early DROP CONSTRAINT early_rb_seq_not_null" -c "INSERT INTO early VALUES (3, 0) RETURNING id")" "3"
check "a foreign key between enabled tables takes a storage NOT NULL name and holds on f, and a new column's CHECK cannot take it" \
  "$(q -c "ALTER TABLE stock_kids ADD CONSTRAINT stock_kids_rb_seq_not_null FOREIGN KEY (pid) REFERENCES stock" >/dev/null
     code -c "SET rowbranch.branch = 'f'" -c "INSERT INTO stock_kids VALUES (11, 99)")$(code -c "ALTER TABLE stock_kids ADD COLUMN w int CONSTRAINT stock_kids_rb_seq_not_null CHECK (w > 0)")" "2350342710"
check "DROP CONSTRAINT ends that foreign key by its name" \
  "$(q -c "ALTER TABLE stock_kids DROP CONSTRAINT stock_kids_rb_seq_not_null" -c "SET rowbranch.branch = 'f'" -c "INSERT INTO stock_kids VALUES (12, 99) RETURNING id")" "12"
check "a new column's CHECK and NOT NULL take storage NOT NULL names and hold on main and on f" \
  "$(q -c "ALTER TABLE stock ADD COLUMN x int CONSTRAINT stock_rb_branch_not_null CHECK (x > 0)" \
       -c "ALTER TABLE stock ADD COLUMN y int CONSTRAINT stock_rb_dead_not_null NOT NULL DEFAULT 7" >/dev/null
     code -c "INSERT INTO stock (id, n, x) VALUES (100, 1, 0)")$(code -c "SET rowbranch.branch = 'f'" -c "INSERT INTO stock (id, n, x, y) VALUES (101, 1, 1, NULL)")" "2351423502"
check "DROP CONSTRAINT ends that CHECK and DROP NOT NULL that NOT NULL" \
  "$(q -c "ALTER TABLE stock DROP CONSTRAINT stock_rb_branch_not_null" -c "ALTER TABLE stock ALTER COLUMN y DROP NOT NULL" \
       -c "SET rowbranch.branch = 'f'" -c "INSERT INTO stock (id, n, x, y) VALUES (102, 1, 0, NULL) RETURNING id")" "102"
check "every storage column of the tables and of their bases is still NOT NULL" \
  "$(q -c "SELECT count(*) FILTER (WHERE a.attnotnull), count(*) FROM rowbranch.enabled e, pg_attribute a
            WHERE a.attrelid IN (e.data_rel, e.base_rel) AND a.attname IN ('rb_branch', 'rb_seq', 'rb_dead', 'rb_until')")" "28|28"
exit $status
