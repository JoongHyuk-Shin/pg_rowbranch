#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/../../.."
make -s install >/dev/null
D=.burn/key_set_waits_$$
initdb -D $D -A trust -U postgres --no-sync >/dev/null
printf "port = %s\nunix_socket_directories = ''\nlisten_addresses = '127.0.0.1'\n" "$PGPORT" >> $D/postgresql.conf
cat rowbranch.conf >> $D/postgresql.conf
pg_ctl -D $D -l $D.log -w start >/dev/null
P="psql -X -q -A -t -h 127.0.0.1 -p $PGPORT -U postgres -d postgres"
run() { $P -c "SET rowbranch.branch = '$1'" -c "\set VERBOSITY sqlstate" -c "$2" 2>&1 | sed 's/\btw/shop/g' | sort; }
failures=0
report() {
  if [ "$2" == "$3" ]; then
    echo "same: $1"
  else
    failures=$((failures + 1))
    echo "DIFF: $1"
    echo "  plain:   $(echo "$2" | tr '\n' ' ')"
    echo "  enabled: $(echo "$3" | tr '\n' ' ')"
  fi
}
compare() {
  local branch=$1 sql=$2 read=$3
  report "$sql on $branch, then $read" \
    "$(run main "${sql//\{t\}/tw}"; run main "${read//\{t\}/tw}")" \
    "$(run "$branch" "${sql//\{t\}/shop}"; run "$branch" "${read//\{t\}/shop}")"
}
raced() {
  local branch=$1 first=$2 second=$3 read=$4 pid out early=no tries=0
  $P -c "SET application_name = 'key_set_first'" -c "SET rowbranch.branch = '$branch'" -c "BEGIN" -c "$first" \
    -c "SELECT pg_sleep(3)" -c "COMMIT" >/dev/null 2>&1 &
  pid=$!
  until [ "$($P -c "SELECT count(*) FROM pg_stat_activity WHERE application_name = 'key_set_first' AND query LIKE '%pg_sleep%'")" == "1" ] \
      || [ $tries -ge 200 ]; do
    tries=$((tries + 1))
    sleep 0.05
  done
  out=$(run "$branch" "$second")
  kill -0 $pid 2>/dev/null && early=yes
  wait $pid
  echo "ended early [$early] returned [$(echo "$out" | tr '\n' ' ')] afterwards [$(run "$branch" "$read" | tr '\n' ' ')]"
}
race() {
  local branch=$1 first=$2 second=$3 read=$4
  report "$first, then $second on $branch, then $read" \
    "$(raced main "${first//\{t\}/tw}" "${second//\{t\}/tw}" "${read//\{t\}/tw}")" \
    "$(raced "$branch" "${first//\{t\}/shop}" "${second//\{t\}/shop}" "${read//\{t\}/shop}")"
}
race_results() {
  local branch=$1 first=$2 second=$3 read=$4
  report "$first, then $second on $branch, then $read (results only)" \
    "$(raced main "${first//\{t\}/tw}" "${second//\{t\}/tw}" "${read//\{t\}/tw}" | sed 's/^ended early \[[a-z]*\] //')" \
    "$(raced "$branch" "${first//\{t\}/shop}" "${second//\{t\}/shop}" "${read//\{t\}/shop}" | sed 's/^ended early \[[a-z]*\] //')"
}
plan() {
  local shape
  shape=$(run f "EXPLAIN (COSTS OFF) $2" | grep -o -E "(Insert on|Update on|Delete on) data_" | head -1 | sed 's/_$//')
  if [ "$shape" == "$1" ]; then echo "plan $1: $2"; else failures=$((failures + 1)); echo "PLAN '$shape', expected '$1': $2"; fi
}

setup="CREATE TABLE {t} (id int PRIMARY KEY, qty int, note text);
INSERT INTO {t} SELECT k, 5, 'n' FROM generate_series(1, 120) k;
CREATE TABLE {t}_kids (id int PRIMARY KEY, pid int REFERENCES {t});
INSERT INTO {t}_kids SELECT k, k FROM generate_series(101, 120) k;
CREATE TABLE {t}_up (id int PRIMARY KEY, note text);
INSERT INTO {t}_up SELECT k, 'u' FROM generate_series(1, 9) k;
CREATE TABLE {t}_upk (id int PRIMARY KEY, pid int REFERENCES {t}_up ON UPDATE CASCADE ON DELETE CASCADE);
INSERT INTO {t}_upk SELECT k, k FROM generate_series(1, 9) k;
CREATE TABLE {t}_res (id int PRIMARY KEY, note text);
INSERT INTO {t}_res SELECT k, 'r' FROM generate_series(1, 9) k;
CREATE TABLE {t}_resk (id int PRIMARY KEY, pid int REFERENCES {t}_res ON UPDATE RESTRICT);
INSERT INTO {t}_resk SELECT k, k FROM generate_series(1, 9) k;
CREATE TABLE {t}_tree (id int PRIMARY KEY, up int REFERENCES {t}_tree, note text);
INSERT INTO {t}_tree VALUES (1, NULL, 'a'), (2, 1, 'b'), (3, NULL, 'c'), (4, 3, 'd'), (5, NULL, 'e'), (6, NULL, 'f');
CREATE TABLE {t}_pp (id int PRIMARY KEY, note text);
INSERT INTO {t}_pp SELECT k, 'p' FROM generate_series(1, 9) k;
CREATE TABLE {t}_plain (id int PRIMARY KEY, pid int REFERENCES {t}_pp);
INSERT INTO {t}_plain VALUES (1, 1), (2, 2);"
$P -c "CREATE EXTENSION pg_rowbranch" -c "${setup//\{t\}/shop}" -c "${setup//\{t\}/tw}" >/dev/null
for table in shop shop_kids shop_up shop_upk shop_res shop_resk shop_tree shop_pp; do
  $P -c "SELECT rowbranch.enable('$table')" >/dev/null
done
$P -c "SELECT rowbranch.create_branch('f')" >/dev/null
run f "UPDATE shop SET qty = qty WHERE id BETWEEN 41 AND 60" >/dev/null

plan "Insert on data" "UPDATE shop SET id = id, note = note || 'B' WHERE id = 1"
plan "Insert on data" "UPDATE shop SET (id, note) = (id, note || 'B') WHERE id = 1"
plan "Insert on data" "UPDATE shop SET (id, note) = (SELECT id, note FROM shop WHERE id = 2) WHERE id = 1"
plan "Insert on data" "UPDATE shop_up SET id = id + 100 WHERE id = 1"

first="UPDATE {t} SET qty = qty + 2, note = note || 'A' WHERE id = {k};"
read="SELECT id, qty, note FROM {t} WHERE id IN ({k}, {k} + 200, {k} + 300) ORDER BY id;"
for group in "main 0" "f 20" "f 40"; do
  set -- $group
  branch=$1 base=$2
  i=0
  for late in \
    "UPDATE {t} SET id = id, qty = qty * 3, note = note || 'B' WHERE id = {k} RETURNING id, qty, note;" \
    "UPDATE {t} SET id = id, note = note || 'B' WHERE id = {k} AND qty = 5 RETURNING id;" \
    "UPDATE {t} SET (id, note) = (id, note || 'B') WHERE id = {k} RETURNING note;" \
    "UPDATE {t} SET id = {k}, qty = qty * 3 WHERE id = {k} AND note = 'nA' RETURNING qty;" \
    "UPDATE {t} SET id = id + 200, note = note || 'B' WHERE id = {k} RETURNING id, qty, note;" \
    "UPDATE {t} SET id = id + 200 WHERE id = {k} AND qty = 5 RETURNING id;" \
    "UPDATE {t} SET (id, note) = (SELECT {k} + 200, 'sub') WHERE id = {k} RETURNING id, qty, note;"; do
    i=$((i + 1))
    k=$((base + i))
    race "$branch" "${first//\{k\}/$k}" "${late//\{k\}/$k}" "${read//\{k\}/$k}"
  done
  k=$((base + 8))
  race "$branch" "DELETE FROM {t} WHERE id = $k;" "UPDATE {t} SET id = id + 200, note = note || 'B' WHERE id = $k RETURNING id;" "${read//\{k\}/$k}"
  k=$((base + 9))
  race "$branch" "UPDATE {t} SET id = id + 300 WHERE id = $k;" "UPDATE {t} SET id = id + 200 WHERE id = $k RETURNING id;" "${read//\{k\}/$k}"
  k=$((base + 10))
  race "$branch" "UPDATE {t} SET id = id + 200 WHERE id = $k;" "INSERT INTO {t}_kids VALUES ($((k + 1000)), $k);" \
    "SELECT count(*) FROM {t}_kids WHERE id = $((k + 1000));"
  k=$((base + 11))
  race "$branch" "INSERT INTO {t}_kids VALUES ($((k + 1000)), $k);" "UPDATE {t} SET id = id + 200 WHERE id = $k RETURNING id;" \
    "SELECT id, pid::text FROM {t}_kids WHERE id = $((k + 1000)) UNION ALL SELECT id, note FROM {t} WHERE id IN ($k, $k + 200);"
  k=$((base + 12))
  race_results "$branch" "INSERT INTO {t}_kids VALUES ($((k + 1000)), $k);" "UPDATE {t} SET id = id, note = note || 'B' WHERE id = $k RETURNING id, note;" \
    "SELECT id, pid::text FROM {t}_kids WHERE id = $((k + 1000)) UNION ALL SELECT id, note FROM {t} WHERE id IN ($k, $k + 200);"
done

k=101
race main "UPDATE {t} SET qty = qty + 2 WHERE id = $k;" "UPDATE {t} SET id = id + 200 WHERE id = $k RETURNING id;" "${read//\{k\}/$k}"
race main "UPDATE {t} SET qty = qty + 2 WHERE id = 102;" "UPDATE {t} SET id = id, qty = qty * 3 WHERE id = 102 RETURNING id, qty;" "${read//\{k\}/102}"
race f "UPDATE {t} SET qty = qty + 2 WHERE id = 104;" "UPDATE {t} SET id = id + 200 WHERE id = 104 RETURNING id;" "${read//\{k\}/104}"

kids="SELECT 'kid', id, pid FROM {t}_kids WHERE id BETWEEN 105 AND 110 ORDER BY id;"
compare main "UPDATE {t} SET id = id + 200 WHERE id = 105 RETURNING id;" "$kids"
compare f "UPDATE {t} SET id = id + 200 WHERE id = 106 RETURNING id;" "$kids"
compare main "UPDATE {t} SET id = id, note = 'same' WHERE id = 107 RETURNING id, note;" "$kids"
compare f "UPDATE {t} SET id = id WHERE id = 108 RETURNING id;" "$kids"
compare f "DELETE FROM {t}_kids WHERE pid = 106;" "$kids"
compare f "UPDATE {t} SET id = id + 200 WHERE id = 106 RETURNING id;" "SELECT id FROM {t} WHERE id IN (106, 306);"

upk="SELECT 'kid', id, pid FROM {t}_upk WHERE id <> 1 ORDER BY id;"
up="SELECT id, note FROM {t}_up WHERE id NOT IN (1, 101) ORDER BY id;"
compare main "UPDATE {t}_up SET id = id + 100 WHERE id = 1 RETURNING id;" "SELECT 'kid', id, pid FROM {t}_upk WHERE id = 1;"
compare f "UPDATE {t}_up SET id = id + 200 WHERE id IN (2, 3) RETURNING id;" "$upk"
compare f "UPDATE {t}_up SET id = id, note = 'x' WHERE id = 4 RETURNING id, note;" "$upk"
compare f "$up" "$upk"

resk="SELECT 'kid', id, pid FROM {t}_resk ORDER BY id;"
compare main "UPDATE {t}_res SET id = id + 100 WHERE id = 1 RETURNING id;" "$resk"
compare f "UPDATE {t}_res SET id = id + 100 WHERE id = 2 RETURNING id;" "$resk"
compare f "UPDATE {t}_res SET id = id, note = 'x' WHERE id = 3 RETURNING id, note;" "SELECT id, note FROM {t}_res WHERE id = 3;"
compare main "UPDATE {t}_res SET (id, note) = (id, 'y') WHERE id = 4 RETURNING id, note;" "SELECT id, note FROM {t}_res WHERE id = 4;"

tree="SELECT id, up, note FROM {t}_tree WHERE id IN (3, 4, 5, 103, 105) ORDER BY id;"
compare main "UPDATE {t}_tree SET id = id + 100 WHERE id = 1 RETURNING id;" "SELECT id, up, note FROM {t}_tree WHERE id IN (1, 2, 101) ORDER BY id;"
compare f "UPDATE {t}_tree SET id = id + 100 WHERE id = 3 RETURNING id;" "$tree"
compare f "UPDATE {t}_tree SET id = id, note = 'x' WHERE id = 3 RETURNING id, note;" "$tree"
compare f "UPDATE {t}_tree SET id = id + 100, up = id + 100 WHERE id = 5 RETURNING id, up;" "$tree"
compare main "UPDATE {t}_tree SET id = 9, up = 6 WHERE id = 6 RETURNING id, up;" "SELECT id, up, note FROM {t}_tree WHERE id IN (6, 9) ORDER BY id;"

plain="SELECT 'plain', id, pid FROM {t}_plain ORDER BY id;"
compare main "UPDATE {t}_pp SET id = id + 100 WHERE id = 1 RETURNING id;" "$plain"
compare f "UPDATE {t}_pp SET id = id + 100 WHERE id = 2 RETURNING id;" "$plain"
compare f "UPDATE {t}_pp SET id = id, note = 'x' WHERE id = 1 RETURNING id, note;" "$plain"
compare f "UPDATE {t}_pp SET id = id + 100 WHERE id = 3 RETURNING id;" "$plain"

echo "differences: $failures"
pg_ctl -D $D -m fast stop >/dev/null
[ "$failures" -eq 0 ]
