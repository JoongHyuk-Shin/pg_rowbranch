#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres} PGOPTIONS="-c work_mem=64kB"
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_spilled_writes" -c "CREATE DATABASE rb_spilled_writes"
export PGDATABASE=rb_spilled_writes
q() { psql -X -q -At -v VERBOSITY=sqlstate "$@" 2>&1; }
setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }
twin() {
  local label=$1 branch=$2 script=$3
  local plain enabled
  plain=$(echo "${script//@/twin}" | q -f - | sed 's/^psql:[^ ]* //')
  enabled=$(printf "SET rowbranch.branch = '%s';\n%s\n" "$branch" "${script//@/shop}" | q -f - | sed 's/^psql:[^ ]* //')
  check "$label on $branch" "$enabled" "$plain"
}

setup -c "CREATE EXTENSION pg_rowbranch" \
  -c "CREATE FUNCTION count_rows() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN RAISE NOTICE USING ERRCODE = 'P' || lpad((SELECT count(*) / 1000 FROM new_rows)::text, 4, '0'); RETURN NULL; END \$\$" \
  -c "CREATE FUNCTION keep_row() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN RETURN NULL; END \$\$"
for t in shop twin; do
  setup -c "CREATE TABLE $t (id int PRIMARY KEY, note text)" -c "INSERT INTO $t SELECT k, 'n' || k FROM generate_series(1, 30000) k" \
    -c "CREATE TABLE ${t}_log (id int PRIMARY KEY, note text)" -c "INSERT INTO ${t}_log SELECT k, 'n' || k FROM generate_series(1, 20000) k" \
    -c "CREATE TRIGGER r AFTER INSERT OR UPDATE ON ${t}_log FOR EACH ROW EXECUTE FUNCTION keep_row()" \
    -c "CREATE TRIGGER s_ins AFTER INSERT ON ${t}_log REFERENCING NEW TABLE AS new_rows FOR EACH STATEMENT EXECUTE FUNCTION count_rows()" \
    -c "CREATE TRIGGER s_upd AFTER UPDATE ON ${t}_log REFERENCING NEW TABLE AS new_rows FOR EACH STATEMENT EXECUTE FUNCTION count_rows()"
done
setup -c "SELECT rowbranch.enable('shop')" -c "SELECT rowbranch.enable('shop_log')" -c "SELECT rowbranch.create_branch('f')"

twin "INSERT of 20,000 rows" main "INSERT INTO @ SELECT k, 'm' || k FROM generate_series(100001, 120000) k;"
twin "INSERT of 20,000 rows" f "INSERT INTO @ SELECT k, 'f' || k FROM generate_series(200001, 220000) k;"
twin "INSERT of 20,000 rows, rolled back" main "BEGIN; INSERT INTO @ SELECT k, 'r' || k FROM generate_series(400001, 420000) k; ROLLBACK;"
twin "COPY FROM of 100,000 rows" f "COPY @ FROM PROGRAM 'seq 1000001 1100000 | sed \"s/\$/,c/\"' (FORMAT csv);"
twin "COPY FROM of 20,000 rows" main "COPY @ FROM PROGRAM 'seq 120001 140000 | sed \"s/\$/,c/\"' (FORMAT csv);"
twin "COPY FROM whose last row fails" main "COPY @ FROM PROGRAM 'seq 420001 440000 | sed \"s/\$/,c/\"; echo 1,taken' (FORMAT csv);"
twin "UPDATE of 10,000 rows" main "UPDATE @ SET note = note || '+' WHERE id <= 10000;"
twin "UPDATE of 10,000 rows" f "UPDATE @ SET note = note || '-' WHERE id > 20000 AND id <= 30000;"
twin "UPDATE of the key of 10,000 rows" f "UPDATE @ SET id = id + 10000000 WHERE id > 1000000 AND id <= 1010000;"
twin "DELETE of 10,000 rows" main "DELETE FROM @ WHERE id > 100000 AND id <= 110000;"
twin "DELETE of 10,000 rows" f "DELETE FROM @ WHERE id > 200000 AND id <= 210000;"
twin "upsert of 80,000 rows" f "INSERT INTO @ SELECT k, 'u' || k FROM generate_series(1060001, 1140000) k ON CONFLICT (id) DO UPDATE SET note = EXCLUDED.note || @.note;"
twin "upsert of 20,000 rows" main "INSERT INTO @ SELECT k, 'u' || k FROM generate_series(130001, 150000) k ON CONFLICT DO NOTHING;"
twin "INSERT ... RETURNING of 10,000 rows inside WITH" f "WITH i AS (INSERT INTO @ SELECT k, 'w' FROM generate_series(500001, 510000) k RETURNING id) SELECT count(*) FROM i;"
twin "bulk INSERT failing inside a savepoint, then one that succeeds" main "BEGIN; SAVEPOINT s;
  INSERT INTO @ SELECT k, 'x' FROM generate_series(150001, 170000) k UNION ALL SELECT 1, 'taken'; ROLLBACK TO s;
  INSERT INTO @ SELECT k, 'y' FROM generate_series(150001, 170000) k; RELEASE s; COMMIT;"
twin "bulk INSERT failing inside an EXCEPTION block, then one that succeeds" f "DO \$\$ BEGIN
  BEGIN INSERT INTO @ SELECT k, 'x' FROM generate_series(520001, 540000) k UNION ALL SELECT 1, 'taken'; EXCEPTION WHEN unique_violation THEN NULL; END;
  INSERT INTO @ SELECT k, 'z' FROM generate_series(520001, 540000) k; END \$\$;"
twin "bulk UPDATE failing inside an EXCEPTION block" f "DO \$\$ BEGIN UPDATE @ SET note = (1 / (id - 29999))::text WHERE id > 20000 AND id <= 30000;
  EXCEPTION WHEN division_by_zero THEN NULL; END \$\$;"
twin "FOR loop over INSERT ... RETURNING left after one row" f "DO \$\$ DECLARE r record; BEGIN
  FOR r IN INSERT INTO @ SELECT k, 'l' FROM generate_series(550001, 570000) k RETURNING id LOOP EXIT; END LOOP; END \$\$;"
twin "cursor closed after one row" f "BEGIN; DECLARE c CURSOR FOR SELECT id FROM @ WHERE id > 500000 AND id <= 510000 ORDER BY note, id; FETCH 1 FROM c; CLOSE c; COMMIT;"
twin "cursor FOR UPDATE closed after one row" f "BEGIN; DECLARE c CURSOR FOR SELECT count(*) OVER () FROM (SELECT id FROM @ WHERE id > 500000 AND id <= 510000 FOR UPDATE) s; FETCH 1 FROM c; CLOSE c; COMMIT;"

ends="set_config('session_replication_role', CASE %s WHEN 20000 THEN 'replica' ELSE 'origin' END, true)"
for branch in main f; do
  twin "INSERT whose AFTER statement triggers never fire" $branch "BEGIN; INSERT INTO @ SELECT k + 600000, ${ends/\%s/k} FROM generate_series(1, 20000) k; ROLLBACK;"
done
twin "UPDATE whose AFTER statement triggers never fire" main "BEGIN; UPDATE @_log SET note = ${ends/\%s/id} WHERE id <= 20000; ROLLBACK;"

twin "INSERT of 12,000 rows under transition tables" main "INSERT INTO @_log SELECT k, 'm' FROM generate_series(100001, 112000) k;"
twin "UPDATE of 9,000 rows under transition tables" f "UPDATE @_log SET note = note || '+' WHERE id <= 9000;"
twin "upsert of 9,000 rows under transition tables" f "INSERT INTO @_log SELECT k, 'u' FROM generate_series(5001, 14000) k ON CONFLICT (id) DO UPDATE SET note = EXCLUDED.note;"

rows="SELECT count(*), sum(id::bigint), md5(string_agg(note, ',' ORDER BY id)) FROM @"
check "rowbranch.merge of more than 80,000 changed rows" "$(q -c "SELECT rowbranch.merge('f') > 80000")" "t"
check "rows on main after the merge" "$(q -c "${rows//@/shop}")" "$(q -c "${rows//@/twin}")"
check "rows of the table with triggers after the merge" "$(q -c "${rows//@/shop_log}")" "$(q -c "${rows//@/twin_log}")"
exit $status
