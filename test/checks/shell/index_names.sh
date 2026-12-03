#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/../../.."
make -s install >/dev/null
D=.burn/index_names
pg_ctl -D $D -m immediate stop >/dev/null 2>&1
rm -rf $D $D.ts
mkdir -p $D.ts
initdb -D $D -A trust -U postgres --no-sync >/dev/null
printf "port = %s\nunix_socket_directories = ''\nlisten_addresses = '127.0.0.1'\n" "$PGPORT" >> $D/postgresql.conf
cat rowbranch.conf >> $D/postgresql.conf
pg_ctl -D $D -l $D.log -w start >/dev/null || { tail -3 $D.log; exit 1; }
P="psql -X -q -A -t -h 127.0.0.1 -p $PGPORT -U postgres -d postgres"
run() { $P -c "SET rowbranch.branch = '$1'" -c "SET ROLE $2" -c "$3" 2>&1 | sed -E 's/items_p\b/items/g; s/items_p_/items_/g; /^(CONTEXT|LINE)|^ *\^$/d'; }
failures=0
check() {
  if [ "$2" == "$3" ]; then echo "ok   $1"; else failures=$((failures + 1)); echo "FAIL $1: expected [$3], got [$2]"; fi
}
compare() {
  local role=$1 branch=$2 sql=$3 plain enabled
  plain=$(run main "$role" "${sql//\{t\}/items_p}")
  enabled=$(run "$branch" "$role" "${sql//\{t\}/items}")
  check "as $role on $branch: $sql" "$enabled" "$plain"
}

setup="CREATE TABLE {t} (id int PRIMARY KEY, val text NOT NULL, n int);
CREATE UNIQUE INDEX {t}_lower_u ON {t} ((lower(val)));
CREATE INDEX {t}_n ON {t} (n);
INSERT INTO {t} SELECT k, 'v' || k, k FROM generate_series(1, 20) k;
ALTER TABLE {t} OWNER TO alice;"
$P -c "CREATE EXTENSION pg_rowbranch" -c "CREATE ROLE alice" -c "CREATE ROLE bob" -c "${setup//\{t\}/items}" -c "${setup//\{t\}/items_p}" \
  -c "SELECT rowbranch.enable('items')" -c "SELECT rowbranch.create_branch('f')" >/dev/null

by_comment="SELECT c.reloptions, a.attname, a.attstattarget FROM pg_class c
  JOIN pg_description d ON d.objoid = c.oid AND d.classoid = 'pg_class'::regclass AND d.objsubid = 0
  LEFT JOIN pg_attribute a ON a.attrelid = c.oid AND a.attstattarget IS NOT NULL WHERE d.description = 'lower of {t}';"
compare alice f "COMMENT ON INDEX {t}_lower_u IS 'lower of {t}';"
compare alice main "ALTER INDEX public.{t}_lower_u SET (fillfactor = 70);"
compare alice f "ALTER INDEX {t}_lower_u ALTER COLUMN 1 SET STATISTICS 50;"
compare alice f "$by_comment"
compare alice f "ALTER INDEX {t}_lower_u ALTER COLUMN 2 SET STATISTICS 50;"
compare alice f "ALTER INDEX {t}_lower_u ALTER COLUMN rb_branch SET STATISTICS 50;"
compare alice f "ALTER INDEX {t}_lower_u ALTER COLUMN 2 SET STATISTICS -5;"
compare alice f "ALTER INDEX {t}_pkey ALTER COLUMN 1 SET STATISTICS 50;"
compare alice f "ALTER INDEX {t}_lower_u ALTER COLUMN expr SET (n_distinct = 5);"
compare alice f "BEGIN READ ONLY; COMMENT ON INDEX {t}_lower_u IS 'read only';"
compare alice f "BEGIN READ ONLY; ALTER INDEX {t}_lower_u RESET (fillfactor);"
compare bob f "COMMENT ON INDEX public.{t}_lower_u IS 'not mine';"
compare bob f "ALTER INDEX {t}_lower_u OWNER TO bob;"
compare alice f "$by_comment"
waited=()
for t in items_p items; do
  $P -c "BEGIN" -c "DROP INDEX ${t}_n" -c "SELECT pg_sleep(2)" -c "COMMIT" >/dev/null &
  sleep 1
  waited[${#waited[@]}]=$(run main alice "COMMENT ON INDEX ${t}_n IS 'dropped meanwhile';")
  wait
done
check "a comment that waited for DROP INDEX" "${waited[1]}" "${waited[0]}"
check "no comment is left for a dropped index" "$($P -c "SELECT count(*) FROM pg_description WHERE description = 'dropped meanwhile'")" "0"

$P -c "CREATE TABLESPACE side LOCATION '$PWD/$D.ts'" -c "GRANT CREATE ON TABLESPACE side TO alice" >/dev/null
compare alice main "COMMENT ON INDEX {t}_pkey IS 'key of {t}'; ALTER INDEX {t}_pkey SET (fillfactor = 80);
  ALTER INDEX {t}_pkey SET TABLESPACE side; ALTER INDEX {t}_lower_u SET TABLESPACE side;"
$P -c "SELECT rowbranch.drop_branch('f')" -c "SELECT rowbranch.disable('items')" >/dev/null
compare alice main "SELECT c.relname, obj_description(c.oid, 'pg_class'), c.reloptions, t.spcname,
  (SELECT string_agg(a.attname || '=' || a.attstattarget, ',') FROM pg_attribute a WHERE a.attrelid = c.oid AND a.attstattarget IS NOT NULL)
  FROM pg_index i JOIN pg_class c ON c.oid = i.indexrelid LEFT JOIN pg_tablespace t ON t.oid = c.reltablespace
  WHERE i.indrelid = '{t}'::regclass ORDER BY 1;"

pg_ctl -D $D -m immediate stop >/dev/null
echo "$failures failures"
[ $failures -eq 0 ]
