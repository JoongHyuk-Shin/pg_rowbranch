#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/../../.."
make -s install >/dev/null
D=.burn/qualified_names_$$
initdb -D $D -A trust -U postgres --no-sync >/dev/null
printf "port = %s\nunix_socket_directories = ''\nlisten_addresses = '127.0.0.1'\n" "$PGPORT" >> $D/postgresql.conf
cat rowbranch.conf >> $D/postgresql.conf
pg_ctl -D $D -l $D.log -w start >/dev/null
DB=postgres
P="psql -X -q -A -t -h 127.0.0.1 -p $PGPORT -U postgres -d $DB"
run() {
  $P -c "SET rowbranch.branch = '$1'" -c "\set VERBOSITY sqlstate" -c "$2" 2>&1 | sort
  $P -c "SET rowbranch.branch = '$1'" -c "SELECT * FROM $3 ORDER BY 1" 2>&1
}
failures=0
report() {
  if [ "$3" == "$4" ]; then
    echo "same on $1: $2"
    [ -z "${VERBOSE:-}" ] || echo "  both:    $(echo "$3" | tr '\n' ' ')"
  else
    failures=$((failures + 1))
    echo "DIFF on $1: $2"
    echo "  plain:   $(echo "$3" | tr '\n' ' ')"
    echo "  enabled: $(echo "$4" | tr '\n' ' ')"
  fi
}
compare() {
  local sql=${1//\{db\}/$DB} twin
  for branch in f main; do
    [ "$branch" == f ] && twin=$QF || twin=$QM
    report "$branch" "${sql//\{q\}/$Q}" "$(run main "${sql//\{q\}/$twin}" "$twin")" "$(run "$branch" "${sql//\{q\}/$Q}" "$Q")"
  done
}
plan() {
  local shape
  shape=$($P -c "SET rowbranch.branch = '$1'" -c "EXPLAIN (COSTS OFF) ${3//\{q\}/$Q}" 2>&1 |
    grep -o -m 1 -E "^(Insert on|Update on|Delete on) [a-z_]+" | sed 's/_[0-9]*$//')
  if [ "$shape" == "$2" ]; then echo "plan $2 on $1: ${3//\{q\}/$Q}"; else failures=$((failures + 1)); echo "PLAN '$shape', expected '$2' on $1: ${3//\{q\}/$Q}"; fi
}

setup="(id int PRIMARY KEY, val text, n int);"
fill="SELECT k, 'v' || k, k FROM generate_series(1, 60) k;"
$P -c "CREATE EXTENSION pg_rowbranch" -c "CREATE SCHEMA other" -c "CREATE SCHEMA shelf" -c "CREATE SCHEMA \"Odd Schema\"" \
  -c "ALTER DATABASE $DB SET search_path = public, shelf" \
  -c "CREATE TABLE picks (id int PRIMARY KEY)" -c "INSERT INTO picks SELECT generate_series(1, 60)" \
  -c "CREATE TABLE other.items (id int PRIMARY KEY)" -c "INSERT INTO other.items SELECT generate_series(1, 60)" >/dev/null
for table in public.items public.items_m public.items_f other.goods other.goods_m other.goods_f shelf.boxes shelf.boxes_m \
  shelf.boxes_f '"Odd Schema"."Odd Items"' '"Odd Schema"."Odd Items_m"' '"Odd Schema"."Odd Items_f"'; do
  $P -c "CREATE TABLE $table $setup" -c "INSERT INTO $table $fill" >/dev/null
done
$P -c "CREATE VIEW iv AS SELECT * FROM items" -c "CREATE VIEW iv_m AS SELECT * FROM items_m" -c "CREATE VIEW iv_f AS SELECT * FROM items_f" >/dev/null
$P -c "SELECT rowbranch.enable('public.items')" -c "SELECT rowbranch.enable('other.goods')" -c "SELECT rowbranch.enable('shelf.boxes')" \
  -c "SELECT rowbranch.enable('\"Odd Schema\".\"Odd Items\"')" -c "SELECT rowbranch.create_branch('f')" >/dev/null

Q=public.items QM=public.items_m QF=public.items_f
compare "UPDATE {q} SET val = {q}.val || 'a', n = {q}.n * 10 WHERE {q}.id IN (1, 2) OR {q}.n = 41;"
compare "UPDATE {q} SET val = {db}.{q}.val || 'b' WHERE {db}.{q}.id IN (3, 42);"
compare "UPDATE {q} SET val = {q}.val || 'c' WHERE {q}.id = 4;"
compare "UPDATE {q} SET n = {q}.n + 1 WHERE {q}.id = 5 RETURNING {q}.id, {q}.n, {db}.{q}.val, {q}.*;"
compare "UPDATE {q} SET n = {q}.n + 2 WHERE {q}.id IN (6, 43) RETURNING {q}.val;"
compare "UPDATE {q} SET n = p.id * 100 FROM picks p JOIN picks r ON r.id = p.id WHERE {q}.id = p.id AND p.id IN (7, 44);"
compare "UPDATE {q} SET n = (SELECT count(*) FROM picks p WHERE p.id < {q}.id) WHERE EXISTS (SELECT 1 FROM picks p WHERE p.id = {q}.id AND p.id IN (8, 45));"
compare "UPDATE {q} SET val = {q}.val || 'd' WHERE {q}.id IN (SELECT p.id FROM picks p WHERE p.id = {q}.n AND p.id IN (9, 46)) RETURNING {q}.id;"
compare "DELETE FROM {q} WHERE {q}.id IN (SELECT p.id FROM picks p WHERE p.id = {q}.id AND p.id = 10) RETURNING {q}.val, {db}.{q}.n;"
compare "DELETE FROM {q} USING picks p WHERE p.id = {q}.id AND p.id IN (11, 47);"
compare "DELETE FROM {q} WHERE {db}.{q}.id = 12;"
compare "INSERT INTO {q} VALUES (13, 'x', 5), (14, 'y', 5), (80, 'z', 5) ON CONFLICT (id) DO UPDATE SET n = {q}.n + EXCLUDED.n, val = {q}.val || EXCLUDED.val WHERE {q}.id <> 14 RETURNING {q}.id, {q}.n, {q}.val;"
compare "INSERT INTO {q} VALUES (15, 'w', 1) ON CONFLICT (id) DO UPDATE SET n = {db}.{q}.n + 1 RETURNING n;"
compare "INSERT INTO {q} VALUES (16, 'w', 1) ON CONFLICT (id) DO UPDATE SET n = (SELECT max(p.id) FROM picks p WHERE p.id < {q}.id);"
compare "WITH u AS (INSERT INTO {q} VALUES (17, 'w', 1) ON CONFLICT (id) DO UPDATE SET n = {q}.n + 100 RETURNING {q}.n) SELECT n FROM u;"
compare "WITH u AS (UPDATE {q} SET n = {q}.n + 1 WHERE {q}.id = 18 RETURNING {q}.n) SELECT n FROM u;"
compare "MERGE INTO {q} USING (VALUES (19, 1), (20, 2), (48, 3)) v(k, x) ON {q}.id = v.k WHEN MATCHED AND {q}.n <> 20 THEN UPDATE SET n = {q}.n + v.x, val = {q}.val || 'm';"
compare "MERGE INTO {q} USING (VALUES (21), (49)) v(k) ON {q}.id = v.k WHEN MATCHED AND {q}.val <> '' THEN DELETE;"
compare "MERGE INTO {q} USING (VALUES (22, 3)) v(k, x) ON {q}.id = v.k WHEN MATCHED THEN UPDATE SET n = {db}.{q}.n * v.x RETURNING {q}.id, {q}.n;"
compare "MERGE INTO {q} USING (VALUES (23, 1)) v(k, x) ON {q}.id = v.k AND {q}.n < (SELECT max(p.id) FROM picks p WHERE p.id > {q}.id) WHEN MATCHED THEN UPDATE SET n = {q}.n + v.x;"
compare "MERGE INTO {q} USING (VALUES (24, 1), (81, 2)) v(k, x) ON {q}.id = v.k WHEN MATCHED THEN UPDATE SET n = {q}.n + v.x WHEN NOT MATCHED THEN INSERT VALUES (v.k, 'new', v.x);"
compare "UPDATE {q} SET n = (SELECT count(*) FROM other.items WHERE other.items.id < {q}.id) WHERE {q}.id IN (25, 50);"
compare "DELETE FROM {q} WHERE EXISTS (SELECT 1 FROM other.items WHERE other.items.id = {q}.id AND other.items.id = 26) RETURNING {q}.id;"
compare "UPDATE {q} AS t SET n = t.n + 1 WHERE t.id = 27 RETURNING t.n;"
compare "UPDATE {q} AS t SET n = {q}.n + 1 WHERE t.id = 28;"
compare "UPDATE {q} SET n = n + 1 WHERE id = 29 RETURNING n;"
compare "UPDATE {q} SET n = 0 FROM other.items WHERE other.items.id = {q}.id AND other.items.id IN (30, 51) RETURNING {q}.n;"
compare "MERGE INTO {q} USING (VALUES (31, 1)) v(k, x) ON {q}.id = v.k AND EXISTS (SELECT 1 FROM other.items WHERE other.items.id = {q}.id) WHEN MATCHED THEN UPDATE SET n = {q}.n + v.x;"
compare "INSERT INTO {q} AS t VALUES (32, 'x', 5) ON CONFLICT (id) DO UPDATE SET n = t.n + EXCLUDED.n RETURNING t.n;"
compare "INSERT INTO {q} AS t VALUES (32, 'x', 5) ON CONFLICT (id) DO UPDATE SET n = {q}.n + 1;"
compare "MERGE INTO {q} AS t USING (VALUES (33, 1)) v(k, x) ON t.id = v.k WHEN MATCHED THEN UPDATE SET n = t.n + v.x;"
compare "UPDATE {q} SET n = n + 1 WHERE id = 34 RETURNING old.n, new.n, {q}.n;"
plan main "Update on data" "UPDATE {q} SET val = {q}.val || 'a' WHERE {q}.id IN (1, 2) OR {q}.n = 41"
plan f "Insert on data" "UPDATE {q} SET val = {q}.val || 'a' WHERE {q}.id IN (1, 2) OR {q}.n = 41"
plan main "Insert on data" "UPDATE {q} SET val = {q}.val || 'c' WHERE {q}.id = 4"
plan main "Insert on data" "UPDATE {q} SET n = {q}.n + 2 WHERE {q}.id IN (6, 43) RETURNING {q}.val"
plan f "Insert on data" "MERGE INTO {q} USING (VALUES (19, 1)) v(k, x) ON {q}.id = v.k WHEN MATCHED THEN UPDATE SET n = {q}.n + v.x"
plan main "Update on items" "UPDATE {q} SET n = (SELECT count(*) FROM other.items WHERE other.items.id < {q}.id) WHERE {q}.id IN (25, 50)"

Q=public.iv QM=public.iv_m QF=public.iv_f
compare "INSERT INTO {q} VALUES (35, 'x', 5) ON CONFLICT (id) DO UPDATE SET n = {q}.n + EXCLUDED.n WHERE {q}.id > 0 RETURNING {q}.n;"
compare "UPDATE {q} SET n = {q}.n + 1 WHERE {q}.id IN (36, 52) RETURNING {q}.n;"
compare "MERGE INTO {q} USING (VALUES (37, 1)) v(k, x) ON {q}.id = v.k WHEN MATCHED THEN UPDATE SET n = {q}.n + v.x;"

for target in "other.goods other.goods_m other.goods_f" "shelf.boxes shelf.boxes_m shelf.boxes_f" \
  "\"Odd@Schema\".\"Odd@Items\" \"Odd@Schema\".\"Odd@Items_m\" \"Odd@Schema\".\"Odd@Items_f\""; do
  set -- $target
  Q=${1//@/ } QM=${2//@/ } QF=${3//@/ }
  compare "UPDATE {q} SET val = {q}.val || 'a' WHERE {q}.id IN (1, 2) OR {q}.n = 41;"
  compare "UPDATE {q} SET n = {db}.{q}.n + 1 WHERE {q}.id = 3 RETURNING {q}.id, {q}.n;"
  compare "UPDATE {q} SET n = p.id FROM picks p WHERE {q}.id = p.id AND p.id IN (4, 42) RETURNING {q}.n;"
  compare "DELETE FROM {q} WHERE {q}.id IN (5, 43) RETURNING {q}.val;"
  compare "INSERT INTO {q} VALUES (6, 'x', 9) ON CONFLICT (id) DO UPDATE SET n = {q}.n + EXCLUDED.n WHERE {q}.id > 0 RETURNING {q}.n;"
  compare "MERGE INTO {q} USING (VALUES (7, 1), (44, 2)) v(k, x) ON {q}.id = v.k WHEN MATCHED THEN UPDATE SET n = {q}.n + v.x;"
  compare "MERGE INTO {q} USING (VALUES (8)) v(k) ON {db}.{q}.id = v.k WHEN MATCHED THEN DELETE;"
  plan main "Update on data" "UPDATE {q} SET val = {q}.val || 'a' WHERE {q}.id IN (1, 2) OR {q}.n = 41"
done
echo "differences: $failures"
pg_ctl -D $D -m fast stop >/dev/null
[ "$failures" -eq 0 ]
