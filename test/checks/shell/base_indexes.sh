#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_base_indexes" -c "CREATE DATABASE rb_base_indexes" \
  -c "DROP DATABASE IF EXISTS rb_base_indexes_copy" -c "CREATE DATABASE rb_base_indexes_copy"
export PGDATABASE=rb_base_indexes
q() { psql -X -q -At "$@" 2>&1; }
on() { local branch=$1; shift; q -c "SET rowbranch.branch = '$branch'" "$@"; }
code() { on "$@" -v VERBOSITY=sqlstate | grep -o 'ERROR: *[0-9A-Z]\{5\}' | grep -o '[0-9A-Z]\{5\}$' | tail -1; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }
setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }

bodies() {
  q "$@" -c "SELECT coalesce(string_agg(u.kind || ' ' || u.body, ' | ' ORDER BY u.kind, u.body), '-')
               FROM (SELECT CASE WHEN i.indrelid = e.data_rel THEN 'data' ELSE 'base' END AS kind,
                            CASE WHEN i.indisunique THEN 'unique ' ELSE '' END || rowbranch.index_body(i.indexrelid) AS body
                       FROM rowbranch.enabled e
                       JOIN pg_index i ON i.indrelid IN (e.data_rel, e.base_rel) AND NOT i.indisprimary
                      WHERE e.user_rel = 'items'::regclass AND (i.indrelid = e.data_rel AND i.indisunique OR i.indrelid = e.base_rel)) u"
}

setup -c "CREATE EXTENSION pg_rowbranch" \
  -c "CREATE TABLE items (id int PRIMARY KEY, sku text NOT NULL UNIQUE, email text, slot int, gone boolean NOT NULL DEFAULT false, n int)" \
  -c "CREATE UNIQUE INDEX items_email ON items (lower(email)) NULLS NOT DISTINCT" \
  -c "CREATE UNIQUE INDEX items_slot ON items (slot) WHERE NOT gone" -c "CREATE INDEX items_n ON items (n)" \
  -c "INSERT INTO items SELECT k, 's' || k, 'E' || k || '@x', k, false, k FROM generate_series(1, 50) k" \
  -c "SELECT rowbranch.enable('items')" -c "SELECT rowbranch.create_branch('f')"

check "enable() gives base_<n> one index that is not unique for each unique index, and keeps the copy of the other index" "$(bodies)" \
  "base USING btree (n) | base USING btree (rb_branch, lower(email)) NULLS NOT DISTINCT WHERE (NOT rb_dead) | base USING btree (rb_branch, sku) WHERE (NOT rb_dead) | base USING btree (rb_branch, slot) WHERE ((NOT rb_dead) AND (NOT gone)) | data unique USING btree (rb_branch, lower(email)) NULLS NOT DISTINCT WHERE (NOT rb_dead) | data unique USING btree (rb_branch, sku) WHERE (NOT rb_dead) | data unique USING btree (rb_branch, slot) WHERE ((NOT rb_dead) AND (NOT gone))"

setup -c "UPDATE items SET sku = 'moved' || id, email = 'M' || id || '@x', slot = slot + 1000 WHERE id <= 10"
check "base_<n> holds the versions main replaced after f was made" \
  "$(q -c "SELECT format('SELECT count(*) FROM %s', base_rel) FROM rowbranch.enabled" | q)" "10"
check "f: a value main replaced, which f still sees in base_<n>" "$(code f -c "INSERT INTO items (id, sku) VALUES (100, 's3')")" "23505"
check "f: an address main replaced, by the expression" "$(code f -c "INSERT INTO items (id, sku, email) VALUES (101, 'free1', 'e4@X')")" "23505"
check "f: a slot main replaced, inside the WHERE" "$(code f -c "INSERT INTO items (id, sku, slot) VALUES (102, 'free2', 5)")" "23505"
check "f: the same slot outside the WHERE" "$(on f -c "INSERT INTO items (id, sku, slot, gone, n) VALUES (103, 'free3', 5, true, 103) RETURNING id")" "103"
check "f: the values main gave rows after f was made" \
  "$(on f -c "INSERT INTO items VALUES (104, 'moved3', 'M3@x', 1003, false, 104) RETURNING id")" "104"

setup -c "CREATE UNIQUE INDEX items_late ON items (n) INCLUDE (gone)" -c "ALTER TABLE items ADD CONSTRAINT items_pair UNIQUE (slot, n)" \
  -c "ALTER TABLE items ADD COLUMN code int UNIQUE"
check "CREATE UNIQUE INDEX, ADD CONSTRAINT ... UNIQUE and ADD COLUMN ... UNIQUE give base_<n> their copies" \
  "$(bodies | tr '|' '\n' | grep -c '^ *base USING btree (rb_branch, \(n) INCLUDE (gone)\|slot, n)\|code)\) WHERE (NOT rb_dead) *$')" "3"
setup -c "UPDATE items SET n = 5000 + id WHERE id = 20"
check "f: a value of the late index that f sees only in base_<n>" "$(code f -c "INSERT INTO items (id, sku, n) VALUES (105, 'free5', 20)")" "23505"

setup -c "ALTER TABLE items RENAME COLUMN sku TO label"
check "RENAME COLUMN: the copy follows the column" "$(bodies | tr '|' '\n' | grep -c 'base USING btree (rb_branch, label) WHERE (NOT rb_dead)')" "1"
check "ALTER COLUMN ... TYPE of a column of a unique index keeps the copy" \
  "$(code main -c "ALTER TABLE items ALTER COLUMN code TYPE bigint")|$(bodies | tr '|' '\n' | grep -c 'base USING btree (rb_branch, code)')" "|1"

setup -c "DROP INDEX items_late" -c "ALTER TABLE items DROP CONSTRAINT items_pair" -c "ALTER TABLE items DROP COLUMN code" -c "ALTER TABLE items DROP COLUMN email"
check "DROP INDEX, DROP CONSTRAINT and DROP COLUMN take the copies with them" "$(bodies)" \
  "base USING btree (n) | base USING btree (rb_branch, label) WHERE (NOT rb_dead) | base USING btree (rb_branch, slot) WHERE ((NOT rb_dead) AND (NOT gone)) | data unique USING btree (rb_branch, label) WHERE (NOT rb_dead) | data unique USING btree (rb_branch, slot) WHERE ((NOT rb_dead) AND (NOT gone))"
check "a rolled back DROP INDEX keeps the copy" "$(q -c "BEGIN" -c "DROP INDEX items_slot" -c "ROLLBACK" >/dev/null; bodies | tr '|' '\n' | grep -c 'base USING btree (rb_branch, slot)')" "1"
psql -X -q -c "DROP INDEX CONCURRENTLY items_slot" >/dev/null 2>&1
check "DROP INDEX CONCURRENTLY of a unique index takes its copy" "$(bodies | tr '|' '\n' | grep -c 'rb_branch, slot')" "0"
setup -c "CREATE UNIQUE INDEX items_slot ON items (slot) WHERE NOT gone"

pg_dump -d rb_base_indexes | q -d rb_base_indexes_copy -f - >/dev/null
check "a restored copy has the same indexes" "$(bodies -d rb_base_indexes_copy)" "$(bodies)"
check "the restored copy refuses on f a value f sees only in base_<n>" "$(code f -d rb_base_indexes_copy -c "INSERT INTO items (id, label) VALUES (106, 's4')")" "23505"
setup -d rb_base_indexes_copy -c "DROP INDEX items_slot"
check "DROP INDEX in the restored copy takes the copy" "$(bodies -d rb_base_indexes_copy | tr '|' '\n' | grep -c 'rb_branch, slot')" "0"

setup -c "SELECT rowbranch.drop_branch('f')" -c "SELECT rowbranch.disable('items')"
check "disable() leaves no base table and gives the unique indexes back" \
  "$(q -c "SELECT count(*) FROM pg_class WHERE relnamespace = 'rowbranch'::regnamespace AND relname LIKE 'base\_%'")|$(q -c "SELECT string_agg(indexrelid::regclass::text, ' ' ORDER BY 1) FROM pg_index WHERE indrelid = 'items'::regclass AND indisunique AND NOT indisprimary")" \
  "0|items_sku_key items_slot"
setup -c "SELECT rowbranch.enable('items')"
check "enable() after disable() makes the copies again" "$(bodies | tr '|' '\n' | grep -c '^ *base USING btree (rb_branch, ')" "2"
setup -c "DROP TABLE items"
check "DROP TABLE leaves no index in schema rowbranch" \
  "$(q -c "SELECT count(*) FROM pg_class WHERE relnamespace = 'rowbranch'::regnamespace AND relkind = 'i' AND relname LIKE 'base\_%'")" "0"

exit $status
