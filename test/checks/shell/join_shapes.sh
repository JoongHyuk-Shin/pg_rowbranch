#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/../../.."
make -s install >/dev/null
D=.burn/join_shapes
pg_ctl -D $D -m immediate stop >/dev/null 2>&1
rm -rf $D
initdb -D $D -A trust -U postgres --no-sync >/dev/null
printf "port = %s\nunix_socket_directories = ''\nlisten_addresses = '127.0.0.1'\n" "$PGPORT" >> $D/postgresql.conf
cat rowbranch.conf >> $D/postgresql.conf
pg_ctl -D $D -l $D.log -w start >/dev/null
P="psql -X -q -A -t -h 127.0.0.1 -p $PGPORT -U postgres -d postgres"
run() { $P -c "SET rowbranch.branch = '$1'" -c "\set VERBOSITY sqlstate" -c "$2" 2>&1 | sed 's/items_[fm]/items/g' | sort; }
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
raced() {
  local branch=$1 table=$2 first=$3 second=$4 key=$5 out
  $P -c "SET rowbranch.branch = '$branch'" -c "BEGIN" -c "$first" -c "SELECT pg_sleep(1.5)" -c "COMMIT" >/dev/null 2>&1 &
  sleep 0.5
  out=$(run "$branch" "$second")
  wait
  echo "returned [$out] afterwards [$(run "$branch" "SELECT * FROM $table WHERE id = $key")]"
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
  shape=$(run f "EXPLAIN (COSTS OFF) $2" | grep -o -m 1 -E "^(Insert on|Update on|Delete on) [a-z_]+" | sed 's/_[0-9]*$//')
  if [ "$shape" == "$1" ]; then echo "plan $1: $2"; else failures=$((failures + 1)); echo "PLAN '$shape', expected '$1': $2"; fi
}

setup="CREATE TABLE {t} (id int PRIMARY KEY, val text NOT NULL, n int, grp int);
INSERT INTO {t} SELECT k, 'v' || k, k, 1 FROM generate_series(1, 60) k;"
$P -c "CREATE EXTENSION pg_rowbranch" -c "${setup//\{t\}/items}" -c "${setup//\{t\}/items_f}" -c "${setup//\{t\}/items_m}" \
  -c "CREATE TABLE picks (id int PRIMARY KEY)" -c "INSERT INTO picks SELECT generate_series(1, 60)" \
  -c "CREATE TABLE pairs (id int, tag text)" -c "INSERT INTO pairs SELECT k, t FROM generate_series(1, 60) k, unnest(ARRAY['a', 'b']) t" \
  -c "CREATE TABLE groups (grp int PRIMARY KEY, label text)" -c "INSERT INTO groups VALUES (3, 'three'), (1, 'one'), (2, 'two')" \
  -c "SELECT rowbranch.enable('items')" -c "SELECT rowbranch.create_branch('f')" \
  -c "CREATE ROLE rb_cols" -c "GRANT SELECT (val, grp), UPDATE (val) ON items, items_f, items_m TO rb_cols" \
  -c "GRANT SELECT ON groups TO rb_cols" >/dev/null
own="UPDATE {t} SET val = 'own' || id WHERE id BETWEEN 11 AND 20 OR id BETWEEN 41 AND 50;"
run f "${own//\{t\}/items}" >/dev/null
run main "${own//\{t\}/items_f}" >/dev/null

compare "UPDATE {t} SET val = val || '!' WHERE id IN (SELECT id FROM picks WHERE id IN (2, 12)) RETURNING id, val;"
compare "UPDATE {t} SET val = val || '?' WHERE EXISTS (SELECT 1 FROM picks WHERE picks.id = n) AND id IN (3, 13) RETURNING id, val;"
compare "UPDATE {t} SET val = val || (SELECT '+s') WHERE id IN (4, 14) RETURNING val;"
compare "UPDATE {t} t SET val = t.val || '+m' FROM pairs p WHERE t.id = p.id AND t.id IN (5, 15) RETURNING t.id, t.val;"
compare "WITH w AS (SELECT 6 AS id UNION ALL SELECT 16) UPDATE {t} t SET val = 'w' FROM w WHERE t.id = w.id RETURNING t.*;"
compare "DELETE FROM {t} t USING pairs p WHERE t.id = p.id AND p.id IN (7, 17) RETURNING t.*;"
compare "UPDATE {t} t SET val = g.label FROM groups g WHERE t.grp = g.grp AND t.id IN (8, 18) RETURNING t.val;"
compare "UPDATE {t} t SET n = n + 100 FROM groups g WHERE t.grp = g.grp AND t.id IN (9, 19) RETURNING t.id, t.n, g.label;"
compare "SET ROLE rb_cols; UPDATE {t} t SET val = t.val || '+r' FROM groups g WHERE t.grp = g.grp AND t.val IN ('v10', 'own20') RETURNING t.val;"
compare "SET ROLE rb_cols; UPDATE {t} t SET val = t.val || '+r' FROM groups g WHERE t.grp = g.grp AND t.val = 'v10+r' RETURNING t.n;"
compare "UPDATE {t} t SET (val, n) = (g.label, t.n + length(g.label)), grp = DEFAULT FROM groups g WHERE t.grp = g.grp AND t.id IN (1, 11) RETURNING t.*;"
compare "SELECT * FROM {t} ORDER BY id;"

race "UPDATE {t} SET grp = 2 WHERE id = {k};" \
  "UPDATE {t} t SET val = t.val || '+B' FROM groups g WHERE t.grp = g.grp AND t.id = {k} RETURNING t.val;" 1
race "UPDATE {t} SET n = n + 1000 WHERE id = {k};" \
  "UPDATE {t} SET val = val || '+B' WHERE id = {k} AND EXISTS (SELECT 1 FROM picks WHERE picks.id = n) RETURNING val, n;" 2
race "UPDATE {t} SET grp = 2 WHERE id = {k};" \
  "DELETE FROM {t} t USING groups g WHERE t.grp = g.grp AND g.grp = 1 AND t.id = {k} RETURNING t.val;" 3
race "UPDATE {t} SET val = val || '+A' WHERE id = {k};" \
  "UPDATE {t} t SET val = t.val || '+B' FROM pairs p WHERE t.id = p.id AND t.id = {k} RETURNING t.val;" 4
race "UPDATE {t} SET val = val || '+A' WHERE id = {k};" \
  "UPDATE {t} SET val = val || '+B' WHERE id = {k} AND n = (SELECT max(id) FROM picks WHERE id <= n) RETURNING val;" 5
race "UPDATE {t} SET val = val || '+A' WHERE id = {k};" \
  "UPDATE {t} t SET val = t.val || g.label FROM groups g WHERE t.grp = g.grp AND t.id = {k} RETURNING t.val;" 6
race "UPDATE {t} SET grp = 2 WHERE id = {k};" \
  "UPDATE {t} t SET val = g.label FROM groups g WHERE g.grp + 0 BETWEEN t.grp AND t.grp + 1 AND t.id = {k} RETURNING t.val;" 7

plan "Insert on data" "UPDATE items SET val = 'a' WHERE id = (SELECT id FROM picks WHERE id = 1)"
plan "Insert on data" "UPDATE items SET val = (SELECT 'a') WHERE id = 1"
plan "Insert on data" "UPDATE items t SET val = 'a' FROM picks p WHERE t.id = p.id RETURNING t.val"
plan "Insert on data" "WITH w AS (SELECT 1 AS id) UPDATE items t SET val = 'a' FROM w WHERE t.id = w.id"
plan "Insert on data" "DELETE FROM items t USING picks p WHERE t.id = p.id RETURNING t.*"
plan "Insert on data" "UPDATE items t SET val = g.label FROM groups g WHERE t.grp = g.grp"
plan "Insert on data" "UPDATE items t SET val = 'a' FROM groups g WHERE t.grp = g.grp RETURNING g.label"
plan "Insert on data" "UPDATE items t SET val = 'a' FROM groups g WHERE t.grp = g.grp RETURNING *"
plan "Insert on data" "DELETE FROM items t USING groups g WHERE t.grp = g.grp RETURNING g.label"
plan "Insert on data" "WITH d AS (DELETE FROM picks WHERE id = 99 RETURNING id) UPDATE items SET val = 'a' WHERE id IN (SELECT id FROM d)"
echo "differences: $failures"
pg_ctl -D $D -m fast stop >/dev/null
[ "$failures" -eq 0 ]
