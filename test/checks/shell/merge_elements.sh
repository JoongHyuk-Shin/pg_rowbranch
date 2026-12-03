#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/../../.."
make -s install >/dev/null
D=.burn/merge_elements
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
  shape=$(run f "EXPLAIN (COSTS OFF) $2" | grep -o -m 1 -E "^(Insert on|Update on|Delete on|Merge on) [a-z_]+" | sed 's/_[0-9]*$//')
  if [ "$shape" == "$1" ]; then echo "plan $1: $2"; else failures=$((failures + 1)); echo "PLAN '$shape', expected '$1': $2"; fi
}

setup="CREATE TABLE {t} (id int PRIMARY KEY, val text NOT NULL, n int, grp int, tags text[] DEFAULT '{a,b}', pr pair);
INSERT INTO {t} (id, val, n, grp, pr) SELECT k, 'v' || k, k, 1, ROW(k, 'p' || k)::pair FROM generate_series(1, 60) k;"
$P -c "CREATE EXTENSION pg_rowbranch" -c "CREATE TYPE pair AS (a int, b text)" \
  -c "${setup//\{t\}/items}" -c "${setup//\{t\}/items_f}" -c "${setup//\{t\}/items_m}" \
  -c "CREATE TABLE picks (id int PRIMARY KEY)" -c "INSERT INTO picks SELECT generate_series(1, 60)" \
  -c "CREATE TABLE pairs (id int, tag text)" -c "INSERT INTO pairs SELECT k, t FROM generate_series(1, 60) k, unnest(ARRAY['a', 'b']) t" \
  -c "CREATE TABLE groups (grp int PRIMARY KEY, label text)" -c "INSERT INTO groups VALUES (3, 'three'), (1, 'one'), (2, 'two')" \
  -c "SELECT rowbranch.enable('items')" -c "SELECT rowbranch.create_branch('f')" \
  -c "CREATE ROLE rb_cols" -c "GRANT SELECT (id, val, tags), UPDATE (val, tags) ON items, items_f, items_m TO rb_cols" >/dev/null
own="UPDATE {t} SET val = 'own' || id WHERE id BETWEEN 11 AND 20 OR id BETWEEN 41 AND 50;"
run f "${own//\{t\}/items}" >/dev/null
run main "${own//\{t\}/items_f}" >/dev/null

compare "UPDATE {t} SET tags[1] = tags[1] || '+e', tags[3] = val WHERE id IN (2, 12) RETURNING val, tags;"
compare "UPDATE {t} SET tags[1:2] = '{p,q}', n = n + 1 WHERE id IN (3, 13) RETURNING *;"
compare "UPDATE {t} SET (tags[2], val) = ('z', val || '+m') WHERE id IN (4, 14) RETURNING val, tags;"
compare "UPDATE {t} SET pr.b = val, pr.a = id * 2 WHERE id IN (5, 15) RETURNING pr;"
compare "UPDATE {t} SET tags[1] = DEFAULT WHERE id IN (6, 16) RETURNING tags;"
compare "UPDATE {t} t SET tags[2] = g.label FROM groups g WHERE t.grp = g.grp AND t.id IN (7, 17) RETURNING t.tags, g.label;"
compare "UPDATE {t} SET tags[1] = 'x', tags = '{y}' WHERE id IN (8, 18);"
compare "MERGE INTO {t} t USING picks p ON t.id = p.id AND p.id IN (9, 19, 21, 41) WHEN MATCHED AND t.n > 15 THEN UPDATE SET val = t.val || '+m' RETURNING t.id, t.val, p.id;"
compare "MERGE INTO {t} t USING (VALUES (10), (20), (99)) s(id) ON t.id = s.id WHEN MATCHED THEN DELETE RETURNING t.*, s.id;"
compare "MERGE INTO {t} t USING pairs p ON t.id = p.id AND p.id IN (22, 42) WHEN MATCHED THEN UPDATE SET val = p.tag;"
compare "MERGE INTO {t} t USING pairs p ON t.id = p.id AND p.id IN (22, 42) WHEN MATCHED THEN DELETE;"
compare "MERGE INTO {t} t USING (VALUES (23), (43)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = 'x' RETURNING merge_action(), t.val;"
compare "MERGE INTO {t} t USING (VALUES (24), (44), (99)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = 'y' WHEN NOT MATCHED THEN INSERT (id, val) VALUES (s.id + 100, 'new') RETURNING t.id, t.val;"
compare "MERGE INTO {t} t USING groups g ON t.grp = g.grp AND t.id IN (25, 45) WHEN MATCHED THEN UPDATE SET val = g.label, tags[2] = t.val RETURNING t.val, t.tags, g.label, g.*;"
compare "PREPARE m(int) AS MERGE INTO {t} t USING (VALUES (\$1)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = t.val || '+p' RETURNING t.val; EXECUTE m(26); EXECUTE m(46);"
compare "SET ROLE rb_cols; MERGE INTO {t} t USING (VALUES (27), (47)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = t.val || '+r', tags[1] = 'r' RETURNING t.val, t.tags;"
compare "SET ROLE rb_cols; MERGE INTO {t} t USING (VALUES (28), (48)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET n = 0;"
compare "SET ROLE rb_cols; UPDATE {t} SET tags[2] = val WHERE id IN (28, 48) RETURNING tags;"
compare "WITH s AS (SELECT 29 AS id UNION ALL SELECT 49) MERGE INTO {t} t USING s ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = DEFAULT RETURNING t.val;"
compare "DO \$\$ DECLARE k int; BEGIN FOREACH k IN ARRAY ARRAY[37, 49] LOOP MERGE INTO {t} t USING (VALUES (k)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = t.val || k, tags[1] = k::text; UPDATE {t} SET tags[2] = val || k WHERE id = k; END LOOP; END \$\$; SELECT val, tags FROM {t} WHERE id IN (37, 49);"
compare "SELECT * FROM {t} ORDER BY id;"
compare_tag "MERGE INTO {t} t USING (VALUES (30), (50)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = val || '+t';"
compare_tag "MERGE INTO {t} t USING (VALUES (30), (99)) s(id) ON t.id = s.id WHEN MATCHED THEN DELETE;"
compare_tag "UPDATE {t} SET tags[1] = 't' WHERE id IN (1, 51);"

race "UPDATE {t} SET val = val || '+A' WHERE id = {k};" \
  "UPDATE {t} SET tags[2] = val, pr.b = val WHERE id = {k} RETURNING val, tags, pr;" 1
race "UPDATE {t} SET val = val || '+A' WHERE id = {k};" \
  "MERGE INTO {t} t USING (VALUES ({k})) s(id) ON t.id = s.id WHEN MATCHED AND t.val NOT LIKE '%+A' THEN UPDATE SET val = t.val || '+B' RETURNING t.val;" 2
race "UPDATE {t} SET val = val || '+A' WHERE id = {k};" \
  "MERGE INTO {t} t USING (VALUES ({k})) s(id) ON t.id = s.id WHEN MATCHED AND t.n = {k} THEN DELETE RETURNING t.val, t.n;" 3
race "UPDATE {t} SET n = n + 1000 WHERE id = {k};" \
  "MERGE INTO {t} t USING picks p ON t.n = p.id AND t.id = {k} WHEN MATCHED THEN UPDATE SET val = t.val || '+B' RETURNING t.val, p.id;" 4
race "UPDATE {t} SET grp = 2 WHERE id = {k};" \
  "MERGE INTO {t} t USING groups g ON t.grp = g.grp AND t.id = {k} WHEN MATCHED THEN UPDATE SET val = t.val || g.label RETURNING t.val, g.label;" 5
race "DELETE FROM {t} WHERE id = {k};" \
  "MERGE INTO {t} t USING (VALUES ({k})) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = t.val || '+B' RETURNING t.val;" 6

plan "Insert on data" "MERGE INTO items t USING (VALUES (1)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = 'a'"
plan "Insert on data" "MERGE INTO items t USING picks p ON t.id = p.id WHEN MATCHED AND p.id > 3 THEN DELETE"
plan "Insert on data" "UPDATE items SET tags[1] = 'a', pr.a = 1 WHERE id = 1"
plan "Merge on items" "MERGE INTO items t USING picks p ON t.id = p.id WHEN MATCHED AND p.id > 3 THEN DELETE WHEN MATCHED THEN UPDATE SET val = 'a'"
plan "Merge on items" "MERGE INTO items t USING picks p ON t.id = p.id WHEN MATCHED THEN UPDATE SET val = 'a' RETURNING merge_action()"
echo "differences: $failures"
pg_ctl -D $D -m fast stop >/dev/null
[ "$failures" -eq 0 ]
