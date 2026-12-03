#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/../../.."
make -s install >/dev/null
D=.burn/maintenance
pg_ctl -D $D -m immediate stop >/dev/null 2>&1
rm -rf $D
initdb -D $D -A trust -U postgres --no-sync >/dev/null
printf "port = %s\nunix_socket_directories = ''\nlisten_addresses = '127.0.0.1'\n" "$PGPORT" >> $D/postgresql.conf
cat rowbranch.conf >> $D/postgresql.conf
pg_ctl -D $D -l $D.log -w start >/dev/null || { tail -3 $D.log; exit 1; }
P="psql -X -q -A -t -h 127.0.0.1 -p $PGPORT -U postgres -d postgres"
run() { $P -c "SET rowbranch.branch = '$1'" -c "SET ROLE $2" -c "$3" 2>&1 | sed 's/items_p/items/g'; }
failures=0
check() {
  if [ "$2" == "$3" ]; then echo "ok   $1"; else failures=$((failures + 1)); echo "FAIL $1: expected [$3], got [$2]"; fi
}
compare() {
  local role=$1 sql=$2 plain enabled
  for branch in main f; do
    plain=$(run main "$role" "${sql//\{t\}/items_p}")
    enabled=$(run $branch "$role" "${sql//\{t\}/items}")
    check "as $role on $branch: $sql" "$enabled" "$plain"
  done
}
counted() {
  $P -c "SELECT string_agg(format('%s=%s', regexp_replace(relname, '_[0-9]+$', ''), $1), ' ' ORDER BY relname)
           FROM pg_stat_all_tables WHERE schemaname = 'rowbranch' AND relname ~ '^(data|base)_'"
}

setup="CREATE TABLE {t} (id int PRIMARY KEY, val text NOT NULL, n int);
INSERT INTO {t} SELECT k, 'common', k FROM generate_series(1, 2000) k;
ALTER TABLE {t} OWNER TO alice;"
$P -c "CREATE EXTENSION pg_rowbranch" -c "CREATE ROLE alice" -c "CREATE ROLE bob" -c "CREATE ROLE dave IN ROLE alice" \
  -c "CREATE ROLE dbo" -c "ALTER DATABASE postgres OWNER TO dbo" -c "${setup//\{t\}/items}" -c "${setup//\{t\}/items_p}" \
  -c "SELECT rowbranch.enable('items')" -c "SELECT rowbranch.create_branch('f')" -c "GRANT SELECT ON items, items_p TO bob" >/dev/null

check "no table of items has been analyzed before" "$(counted analyze_count)" "base=0 data=0"
compare postgres "ANALYZE {t};"
check "ANALYZE items analyzes both tables that hold its rows" "$(counted analyze_count)" "base=2 data=2"
compare postgres "VACUUM {t};"
check "VACUUM items vacuums both tables that hold its rows" "$(counted vacuum_count)" "base=2 data=2"
compare postgres "ANALYZE public.{t} (val, n);"
compare postgres "VACUUM (ANALYZE, SKIP_LOCKED) {t}, pg_class;"
compare postgres "BEGIN; ANALYZE {t} (val); COMMIT;"
compare postgres "BEGIN; VACUUM {t}; COMMIT;"
compare postgres "ANALYZE {t} (nope);"
compare postgres "ANALYZE {t} (rb_branch);"
compare postgres "ANALYZE {t} (val, n, val);"
compare postgres "VACUUM {t} (val);"
compare postgres "VACUUM {t} (nope);"
compare postgres "VACUUM (ANALYZE false) {t} (val);"
compare postgres "VACUUM (ANALYZE) {t} (nope);"
compare alice "ANALYZE {t};"
compare alice "VACUUM (ANALYZE) {t} (val);"
compare dave "VACUUM {t};"
compare dbo "ANALYZE {t};"
compare bob "ANALYZE {t};"
compare bob "VACUUM {t};"
compare bob "VACUUM (ANALYZE) {t};"
check "the statistics of val are on the table that holds the rows" \
  "$($P -c "SELECT count(*) FROM pg_stats WHERE schemaname = 'rowbranch' AND tablename ~ '^data_' AND attname = 'val'")" "1"

compare alice "COMMENT ON TABLE {t} IS 'the items'; SELECT obj_description('{t}'::regclass, 'pg_class');"
compare postgres "ALTER TABLE {t} ALTER COLUMN n TYPE bigint; SELECT obj_description('{t}'::regclass, 'pg_class');"
compare bob "COMMENT ON TABLE {t} IS 'mine';"
compare bob "SELECT obj_description('{t}'::regclass, 'pg_class');"
compare dave "COMMENT ON TABLE {t} IS NULL; SELECT coalesce(obj_description('{t}'::regclass, 'pg_class'), '-');"
compare postgres "COMMENT ON TABLE {t} IS 'again'; COMMENT ON COLUMN {t}.val IS 'a value'; SELECT obj_description('{t}'::regclass, 'pg_class'), col_description('{t}'::regclass, 2);"
compare postgres "COMMENT ON TABLE {t}_nope IS 'x';"
echo "failures: $failures"
pg_ctl -D $D -m fast stop >/dev/null
[ "$failures" -eq 0 ]
