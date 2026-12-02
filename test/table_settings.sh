#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
place=$(mktemp -d)
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_table_settings" -c "DROP TABLESPACE IF EXISTS rb_ts_side" -c "DROP ROLE IF EXISTS rb_ts_owner" \
  -c "CREATE DATABASE rb_table_settings" -c "CREATE ROLE rb_ts_owner LOGIN" -c "CREATE TABLESPACE rb_ts_side LOCATION '$place'"
export PGDATABASE=rb_table_settings
q() { psql -X -q -At "$@" 2>&1; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }
as_owner() { q -v VERBOSITY=sqlstate -c "SET ROLE rb_ts_owner" -c "$1" | tr '\n' ' '; }
compare() { check "$1" "$(as_owner "${1//@/_e}")" "$(as_owner "${1//@/_p}")"; }
storage() { q -c "SELECT string_agg($1, ',' ORDER BY c.oid = e.base_rel) FROM pg_class c JOIN rowbranch.enabled e ON c.oid IN (e.data_rel, e.base_rel) $2 WHERE e.user_rel = '$3'::regclass"; }

q -v ON_ERROR_STOP=1 -c "CREATE EXTENSION pg_rowbranch" -c "GRANT CREATE ON SCHEMA public TO rb_ts_owner" -c "SET ROLE rb_ts_owner" \
  -c "CREATE TABLE a_e (id int PRIMARY KEY, v text, u int UNIQUE)" -c "CREATE TABLE b_e (id int PRIMARY KEY, a_id int REFERENCES a_e (id), v text)" \
  -c "CREATE TABLE a_p (id int PRIMARY KEY, v text, u int UNIQUE)" -c "CREATE TABLE b_p (id int PRIMARY KEY, a_id int REFERENCES a_p (id), v text)" \
  -c "INSERT INTO a_e SELECT k, 'v' || k, k FROM generate_series(1, 5) k" -c "INSERT INTO a_p SELECT k, 'v' || k, k FROM generate_series(1, 5) k" \
  -c "INSERT INTO b_e VALUES (1, 1, 'x')" -c "INSERT INTO b_p VALUES (1, 1, 'x')" -c "RESET ROLE" \
  -c "SELECT rowbranch.enable('a_e'), rowbranch.enable('b_e')" -c "SELECT rowbranch.create_branch('f')" >/dev/null || { echo "FAIL setup"; exit 1; }

compare "ALTER TABLE a@ SET UNLOGGED"
compare "ALTER TABLE b@ SET UNLOGGED"
compare "ALTER TABLE a@ SET UNLOGGED"
check "SET UNLOGGED makes the data table and the base table unlogged" "$(storage c.relpersistence "" a_e)" "u,u"
compare "ALTER TABLE b@ SET LOGGED"
compare "ALTER TABLE a@ SET LOGGED"
compare "ALTER TABLE b@ ALTER COLUMN v SET STORAGE EXTERNAL, SET LOGGED"
check "SET LOGGED next to SET STORAGE" "$(storage "c.relpersistence::text || a.attstorage::text" "JOIN pg_attribute a ON a.attrelid = c.oid AND a.attname = 'v'" b_e)" "pe,pe"
compare "ALTER TABLE a@ ALTER COLUMN rb_seq SET STORAGE PLAIN"
compare "ALTER TABLE a@ ALTER COLUMN rb_branch SET COMPRESSION pglz"
compare "ALTER TABLE a@ ALTER COLUMN rb_dead SET (n_distinct = 2)"
compare "ALTER TABLE a@ SET TABLESPACE rb_ts_side"
q -c "GRANT CREATE ON TABLESPACE rb_ts_side TO rb_ts_owner" >/dev/null
compare "ALTER TABLE a@ SET TABLESPACE rb_ts_side"
check "SET TABLESPACE moves the data table and the base table" "$(storage "coalesce(t.spcname, '-')" "LEFT JOIN pg_tablespace t ON t.oid = c.reltablespace" a_e)" "rb_ts_side,rb_ts_side"
compare "ALTER TABLE a@ ADD COLUMN w text, ALTER COLUMN w SET STORAGE EXTERNAL, ALTER COLUMN w SET COMPRESSION pglz"
check "a column added and given storage and compression in one statement" \
  "$(storage "a.attstorage::text || a.attcompression::text" "JOIN pg_attribute a ON a.attrelid = c.oid AND a.attname = 'w'" a_e)" "ep,ep"
compare "ALTER TABLE a@ REPLICA IDENTITY FULL"
check "REPLICA IDENTITY is set on the data table" "$(storage c.relreplident "" a_e)" "f,d"
compare "ALTER TABLE a@ CLUSTER ON a@_pkey"
compare "ALTER TABLE a@ SET TABLESPACE pg_default, SET ACCESS METHOD heap"
check "rows of f and main after the settings, written and merged" \
  "$(q -c "SET rowbranch.branch = 'f'" -c "INSERT INTO a_e VALUES (10, 'ten', 10)" -c "INSERT INTO b_e VALUES (2, 10, 'y')" -c "RESET rowbranch.branch" \
       -c "DO \$\$ BEGIN PERFORM rowbranch.merge('f'); END \$\$" -c "CLUSTER a_e" -c "SELECT count(*), sum(id) FROM a_e" -c "SELECT string_agg(id || ':' || a_id, ',' ORDER BY id) FROM b_e" | tr '\n' ' ')" \
  "6|25 1:1,2:10 "

psql -X -q -d postgres -c "DROP DATABASE rb_table_settings" -c "DROP TABLESPACE rb_ts_side" -c "DROP ROLE rb_ts_owner"
exit $status
