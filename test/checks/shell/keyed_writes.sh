#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/../../.."
make -s install >/dev/null
D=.burn/keyed_writes
pg_ctl -D $D -m immediate stop >/dev/null 2>&1
rm -rf $D
initdb -D $D -A trust -U postgres --no-sync >/dev/null
printf "port = %s\nunix_socket_directories = ''\nlisten_addresses = '127.0.0.1'\n" "$PGPORT" >> $D/postgresql.conf
cat rowbranch.conf >> $D/postgresql.conf
pg_ctl -D $D -l $D.log -w start >/dev/null
P="psql -X -q -A -t -h 127.0.0.1 -p $PGPORT -U postgres -d postgres"
T="psql -X -A -t -h 127.0.0.1 -p $PGPORT -U postgres -d postgres"
run() { $P -c "SET rowbranch.branch = '$1'" -c "\set VERBOSITY sqlstate" -c "$2" 2>&1 | sed 's/items_[fm]/items/g' | sort; }
tag() { $T -c "SET rowbranch.branch = '$1'" -c "$2" 2>&1 | tail -1; }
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
  local sql=$1
  for pair in "f items_f" "main items_m"; do
    set -- $pair
    report "$1" "$sql" "$(run main "${sql//\{t\}/$2}")" "$(run "$1" "${sql//\{t\}/items}")"
  done
}
compare_tag() {
  local sql=$1
  for pair in "f items_f" "main items_m"; do
    set -- $pair
    report "$1" "tag of $sql" "$(tag main "${sql//\{t\}/$2}")" "$(tag "$1" "${sql//\{t\}/items}")"
  done
}
raced() {
  local branch=$1 table=$2 first=$3 second=$4 key=$5 out
  $P -c "SET rowbranch.branch = '$branch'" -c "BEGIN" -c "$first" -c "SELECT pg_sleep(1.5)" -c "COMMIT" >/dev/null 2>&1 &
  sleep 0.5
  out=$(run "$branch" "$second")
  wait
  echo "returned [$out] afterwards [$(run "$branch" "SELECT * FROM $table WHERE id IN ($key, $key + 100, $key + 200) ORDER BY id")]"
}
race() {
  local first_shape=$1 second_shape=$2 i=$3 first second
  for case in "f items_f $((30 + i))" "f items_f $((40 + i))" "main items_m $((50 + i))"; do
    set -- $case
    first=${first_shape//\{k\}/$3}
    second=${second_shape//\{k\}/$3}
    report "$1, key $3" "$first then $second" \
      "$(raced main "$2" "${first//\{t\}/$2}" "${second//\{t\}/$2}" "$3")" \
      "$(raced "$1" items "${first//\{t\}/items}" "${second//\{t\}/items}" "$3")"
  done
}
plan() {
  local shape
  shape=$(run f "EXPLAIN (COSTS OFF) $2" | grep -o -m 1 -E "^(Insert on|Update on|Delete on|Merge on) [a-z_]+" | sed 's/_[0-9]*$//')
  if [ "$shape" == "$1" ]; then echo "plan $1: $2"; else failures=$((failures + 1)); echo "PLAN '$shape', expected '$1': $2"; fi
}

setup="CREATE TABLE {t} (id int PRIMARY KEY, val text NOT NULL, n int, code text UNIQUE, tags text[] DEFAULT '{a,b}');
INSERT INTO {t} (id, val, n, code) SELECT k, 'v' || k, k, 'code' || k FROM generate_series(1, 70) k;"
$P -c "CREATE EXTENSION pg_rowbranch" \
  -c "${setup//\{t\}/items}" -c "${setup//\{t\}/items_f}" -c "${setup//\{t\}/items_m}" \
  -c "SELECT rowbranch.enable('items')" -c "SELECT rowbranch.create_branch('f')" \
  -c "CREATE ROLE rb_keys" -c "GRANT SELECT (id, val), UPDATE (id) ON items, items_f, items_m TO rb_keys" \
  -c "CREATE ROLE rb_vals" -c "GRANT SELECT (id, val), UPDATE (val) ON items, items_f, items_m TO rb_vals" >/dev/null
own="UPDATE {t} SET val = 'own' || id WHERE id BETWEEN 11 AND 20 OR id BETWEEN 41 AND 50 OR id BETWEEN 61 AND 70;"
run f "${own//\{t\}/items}" >/dev/null
run main "${own//\{t\}/items_f}" >/dev/null

compare "UPDATE {t} SET id = id + 100 WHERE id IN (1, 11) RETURNING id, val, code;"
compare "UPDATE {t} SET id = id, val = val || '+s' WHERE id IN (2, 12) RETURNING *;"
compare "UPDATE {t} SET id = 4 WHERE id = 3 RETURNING id;"
compare "UPDATE {t} AS x SET id = x.id + 200, code = 'c' || x.id WHERE x.id IN (5, 15) RETURNING x.id, x.code;"
compare "UPDATE {t} SET id = id + 300 WHERE val = 'none' RETURNING id;"
compare "UPDATE {t} SET id = (SELECT max(id) FROM {t} WHERE id < 100) + 1 WHERE id = 6 RETURNING id, val;"
compare "WITH w AS (SELECT 7 AS k UNION ALL SELECT 17) UPDATE {t} SET id = id + 400 WHERE id IN (SELECT k FROM w) RETURNING id;"
compare "UPDATE {t} SET id = id + 500, code = 'code9' WHERE id = 8 RETURNING id;"
compare "DELETE FROM {t} WHERE id = 9 RETURNING id;"
compare "UPDATE {t} SET id = 9 WHERE id = 10 RETURNING id, val, code;"
compare "UPDATE {t} SET id = id + 600 WHERE id IN (13, 14) RETURNING id;"
compare_tag "UPDATE {t} SET id = id + 700 WHERE id IN (16, 18);"
compare "PREPARE p(int) AS UPDATE {t} SET id = id + 800 WHERE id = \$1 RETURNING id, val; EXECUTE p(19);"
compare "SET ROLE rb_keys; UPDATE {t} SET id = id + 900 WHERE id = 20 RETURNING id, val;"
compare "SET ROLE rb_vals; UPDATE {t} SET id = id + 900 WHERE id = 4 RETURNING id;"
compare "WITH next AS (SELECT id FROM {t} WHERE id = 21 FOR UPDATE) UPDATE {t} t SET val = t.val || '+L' FROM next WHERE t.id = next.id RETURNING t.val;"
compare "UPDATE {t} SET val = val || '+L' WHERE id IN (SELECT id FROM {t} WHERE id IN (22, 62) FOR UPDATE) RETURNING val;"
compare "UPDATE {t} SET val = val || '+L' WHERE id = 23 AND EXISTS (SELECT 1 FROM {t} s WHERE s.id = 24 FOR UPDATE) RETURNING val;"
compare "DELETE FROM {t} WHERE id IN (SELECT id FROM {t} WHERE id = 25 FOR UPDATE) RETURNING id;"
compare "UPDATE {t} SET id = id + 800 WHERE id IN (SELECT id FROM {t} WHERE id IN (26, 66) FOR UPDATE) RETURNING id, val;"
compare "SELECT id, val, code FROM {t} WHERE id < 30 OR id > 100 ORDER BY id;"

before=$($P -c "SELECT rowbranch.create_branch('g', 'f')" >/dev/null; run g "SELECT * FROM items WHERE id IN (27, 50, 1027, 1050) ORDER BY id")
run f "UPDATE items SET id = id + 1000, val = val || '+f' WHERE id IN (27, 50)" >/dev/null
report g "rows of g after f moved two of the rows g forked with" "$before" "$(run g "SELECT * FROM items WHERE id IN (27, 50, 1027, 1050) ORDER BY id")"
report f "rows of f after it moved them" "1027|v27+f|27|code27|{a,b} 1050|own50+f|50|code50|{a,b}" \
  "$(run f "SELECT * FROM items WHERE id IN (27, 50, 1027, 1050) ORDER BY id" | tr '\n' ' ' | sed 's/ $//')"

race "UPDATE {t} SET val = val || '+A' WHERE id = {k};" "UPDATE {t} SET id = id + 100 WHERE id = {k} RETURNING id, val;" 1
race "UPDATE {t} SET val = val || '+A' WHERE id = {k};" \
  "UPDATE {t} SET id = id + 100, val = val || '+B' WHERE id = {k} AND val NOT LIKE '%+A' RETURNING id, val;" 2
race "DELETE FROM {t} WHERE id = {k};" "UPDATE {t} SET id = id + 100 WHERE id = {k} RETURNING id;" 3
race "UPDATE {t} SET id = id + 100 WHERE id = {k};" "UPDATE {t} SET val = val || '+B' WHERE id = {k} RETURNING val;" 4
race "UPDATE {t} SET id = id + 100 WHERE id = {k};" "UPDATE {t} SET id = id + 200 WHERE id = {k} RETURNING id;" 5
race "INSERT INTO {t} (id, val) VALUES ({k} + 100, 'new');" "UPDATE {t} SET id = id + 100 WHERE id = {k} RETURNING id;" 6
race "UPDATE {t} SET val = val || '+A' WHERE id = {k};" \
  "WITH next AS (SELECT id FROM {t} WHERE id = {k} FOR UPDATE) UPDATE {t} t SET val = t.val || '+B' FROM next WHERE t.id = next.id RETURNING t.val;" 7
race "SELECT id FROM {t} WHERE id = {k} FOR UPDATE;" "UPDATE {t} SET val = val || '+B' WHERE id = {k} RETURNING val;" 8
race "UPDATE {t} SET val = val || '+A' WHERE id = {k};" \
  "UPDATE {t} SET id = id + 100 WHERE id IN (SELECT id FROM {t} WHERE id = {k} FOR UPDATE) RETURNING id, val;" 9

plan "Insert on items" "UPDATE items SET id = id + 100 WHERE id = 30 RETURNING id;"
plan "Insert on data" "UPDATE items SET val = val WHERE id IN (SELECT id FROM items WHERE id = 30 FOR UPDATE);"
plan "Insert on data" "WITH l AS (SELECT id FROM items WHERE id = 30 FOR UPDATE) UPDATE items SET val = val WHERE id = 30;"
plan "Insert on items" "UPDATE items SET id = id + 100 FROM (VALUES (30)) s(k) WHERE id = s.k;"

echo "differences: $failures"
pg_ctl -D $D -m fast stop >/dev/null
[ "$failures" -eq 0 ]
