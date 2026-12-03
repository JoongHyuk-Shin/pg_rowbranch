#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/../../.."
make -s install >/dev/null
D=.burn/joined_returning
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
  -c "CREATE TABLE seen_keys (k int)" -c "CREATE TABLE marks (id int PRIMARY KEY, hits int)" \
  -c "CREATE VIEW items_before AS SELECT * FROM items" \
  -c "SELECT rowbranch.enable('items')" -c "SELECT rowbranch.enable('marks')" -c "SELECT rowbranch.create_branch('f')" \
  -c "CREATE ROLE rb_cols" -c "GRANT SELECT (val, grp), UPDATE (val) ON items, items_f, items_m TO rb_cols" \
  -c "GRANT SELECT ON groups TO rb_cols" >/dev/null
own="UPDATE {t} SET val = 'own' || id WHERE id BETWEEN 11 AND 20 OR id BETWEEN 41 AND 50;"
run f "${own//\{t\}/items}" >/dev/null
run main "${own//\{t\}/items_f}" >/dev/null

compare "UPDATE {t} t SET val = t.val || '+r' FROM groups g WHERE t.grp = g.grp AND t.id IN (2, 12) RETURNING t.id, t.val, g.label, label, g;"
compare "UPDATE {t} t SET n = n + 1 FROM groups g WHERE t.grp = g.grp AND t.id IN (3, 13) RETURNING *;"
compare "DELETE FROM {t} t USING groups g WHERE t.grp = g.grp AND t.id IN (4, 14) RETURNING *;"
compare "UPDATE {t} t SET grp = 2 FROM groups g WHERE t.grp = g.grp AND t.id IN (5, 15) RETURNING g.label, g.*, t.grp, length(g.label) + t.id;"
compare "UPDATE {t} SET (val, n) = (SELECT g.label, g.grp * 100 FROM groups g WHERE g.grp = {t}.grp) WHERE id IN (6, 16) RETURNING val, n;"
compare "UPDATE {t} t SET (val, n) = (SELECT p.tag || '!', length(p.tag)), grp = 3 FROM pairs p WHERE t.id = p.id AND p.tag = 'b' AND t.id IN (7, 17) RETURNING t.val, t.n, t.grp, p.tag;"
compare "UPDATE {t} SET (n, grp) = (SELECT id, id FROM picks WHERE id < 0) WHERE id IN (8, 18) RETURNING val, n, grp;"
compare "UPDATE {t} SET (n, grp) = (SELECT id, id FROM picks WHERE id < 3) WHERE id IN (9, 19) RETURNING val;"
compare "WITH noted AS (INSERT INTO seen_keys VALUES (10) RETURNING k) UPDATE {t} SET val = val || '+w' WHERE id IN (10, 20) RETURNING val, (SELECT count(*) FROM noted);"
compare "SET ROLE rb_cols; UPDATE {t} t SET val = t.val || '+r' FROM groups g WHERE t.grp = g.grp AND t.val IN ('v22', 'own48') RETURNING t.val, g.label;"
compare "SET ROLE rb_cols; UPDATE {t} t SET val = t.val || '+s' FROM groups g WHERE t.grp = g.grp AND t.val IN ('v23', 'own49') RETURNING *;"
compare "SELECT * FROM {t} ORDER BY id;"
compare_tag "WITH noted AS (INSERT INTO seen_keys VALUES (24)) UPDATE {t} SET val = val || '+t' WHERE id IN (24, 46);"
compare_tag "WITH noted AS (INSERT INTO seen_keys VALUES (25)) DELETE FROM {t} WHERE id IN (25, 47, 99);"
compare "WITH m AS (INSERT INTO marks VALUES (26, 1) ON CONFLICT (id) DO UPDATE SET hits = marks.hits + 1 RETURNING id) UPDATE {t} SET val = val || '+m' WHERE id IN (26, 56) RETURNING val, (SELECT count(*) FROM m);"
compare_tag "WITH m AS (INSERT INTO marks VALUES (27, 1) ON CONFLICT (id) DO UPDATE SET hits = marks.hits + 1) UPDATE {t} SET val = val || '+m' WHERE id IN (27, 57);"

race "UPDATE {t} SET val = val || '+A' WHERE id = {k};" \
  "UPDATE {t} t SET grp = 3 FROM groups g WHERE t.grp = g.grp AND t.id = {k} RETURNING t.val, t.grp, g.label;" 1
race "UPDATE {t} SET val = val || '+A' WHERE id = {k};" \
  "DELETE FROM {t} t USING groups g WHERE t.grp = g.grp AND t.id = {k} RETURNING *;" 2
race "UPDATE {t} SET grp = 2 WHERE id = {k};" \
  "UPDATE {t} t SET val = t.val || '+B' FROM groups g WHERE t.grp = g.grp AND t.id = {k} RETURNING t.val, g.label;" 3
race "UPDATE {t} SET val = val || '+A', n = n + 1000 WHERE id = {k};" \
  "UPDATE {t} t SET (val, n) = (SELECT t.val || p.tag, t.n + 1) FROM pairs p WHERE t.id = p.id AND p.tag = 'a' AND t.id = {k} RETURNING t.val, t.n, p.tag;" 4
race "UPDATE {t} SET val = val || '+A' WHERE id = {k};" \
  "WITH noted AS (INSERT INTO seen_keys VALUES ({k}) RETURNING k) UPDATE {t} t SET val = t.val || '+B' FROM picks p WHERE t.id = p.id AND t.id = {k} RETURNING t.val, p.id, (SELECT max(k) FROM noted);" 5

plan "Insert on data" "UPDATE items t SET val = 'a' FROM groups g WHERE t.grp = g.grp RETURNING g.label, label"
plan "Insert on data" "UPDATE items t SET val = 'a' FROM groups g WHERE t.grp = g.grp RETURNING *"
plan "Insert on data" "DELETE FROM items t USING groups g WHERE t.grp = g.grp RETURNING g.*"
plan "Insert on data" "WITH noted AS (INSERT INTO seen_keys VALUES (1)) UPDATE items SET val = 'a' WHERE id = 1"
plan "Insert on data" "UPDATE items SET (val, n) = (SELECT 'a', 1) WHERE id = 1"
plan "Update on items" "WITH d AS (DELETE FROM items WHERE id = 99 RETURNING id) UPDATE items SET val = 'a' WHERE id = 1"
plan "Update on items" "WITH d AS (UPDATE items_before SET val = 'x' WHERE id = 99 RETURNING id) UPDATE items SET val = 'a' WHERE id = 1"
plan "Insert on data" "WITH m AS (INSERT INTO marks VALUES (1, 1) ON CONFLICT (id) DO UPDATE SET hits = 2) UPDATE items SET val = 'a' WHERE id = 1"
plan "Update on items" "UPDATE items t SET val = 'a' FROM groups g WHERE t.grp = g.grp RETURNING (SELECT g.label)"
plan "Update on items" "UPDATE items t SET val = 'a' FROM items rowbranch_before WHERE t.id = rowbranch_before.id AND t.id = 1"
echo "differences: $failures"
pg_ctl -D $D -m fast stop >/dev/null
[ "$failures" -eq 0 ]
