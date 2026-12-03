#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/../../.."
make -s install >/dev/null
mkdir -p .burn
D=$(mktemp -d .burn/code_set_waits_XXXXXX)
initdb -D $D -A trust -U postgres --no-sync >/dev/null || exit 1
printf "port = %s\nunix_socket_directories = ''\nlisten_addresses = '127.0.0.1'\n" "$PGPORT" >> $D/postgresql.conf
cat rowbranch.conf >> $D/postgresql.conf
pg_ctl -D $D -l $D.log -w start >/dev/null
P="psql -X -q -A -t -h 127.0.0.1 -p $PGPORT -U postgres -d postgres"
run() { $P -c "SET rowbranch.branch = '$1'" -c "\set VERBOSITY sqlstate" -c "$2" 2>&1 | sed 's/\btw/shop/g' | sort; }
failures=0
checks=0
report() {
  checks=$((checks + 1))
  if [ -z "$2" ] || echo "$2" | grep -q "could not connect\|connection to server"; then
    failures=$((failures + 1))
    echo "DIFF: $1 (no answer from the plain table)"
  elif [ "$2" == "$3" ]; then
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
  $P -c "SET application_name = 'code_set_first'" -c "SET rowbranch.branch = '$branch'" -c "BEGIN" -c "$first" \
    -c "SELECT pg_sleep(3)" -c "COMMIT" >/dev/null 2>&1 &
  pid=$!
  until [ "$($P -c "SELECT count(*) FROM pg_stat_activity WHERE application_name = 'code_set_first' AND query LIKE '%pg_sleep%'")" == "1" ] \
      || [ $tries -ge 200 ]; do
    tries=$((tries + 1))
    sleep 0.05
  done
  out=$(run "$branch" "$second")
  [ "$($P -c "SELECT count(*) FROM pg_stat_activity WHERE application_name = 'code_set_first' AND state = 'active' AND query LIKE '%pg_sleep%'")" == "1" ] && early=yes
  wait $pid
  echo "ended early [$early] returned [$(echo "$out" | tr '\n' ' ')] afterwards [$(run "$branch" "$read" | tr '\n' ' ')]"
}
race() {
  local branch=$1 first=$2 second=$3 read=$4
  report "$first, then $second on $branch, then $read" \
    "$(raced main "${first//\{t\}/tw}" "${second//\{t\}/tw}" "${read//\{t\}/tw}")" \
    "$(raced "$branch" "${first//\{t\}/shop}" "${second//\{t\}/shop}" "${read//\{t\}/shop}")"
}
plan() {
  local shape
  checks=$((checks + 1))
  shape=$(run "$2" "EXPLAIN (COSTS OFF) $3" | grep -o -E "(Insert on|Update on|Delete on|Merge on) (data_|shop)" | head -1 | sed 's/_$//')
  if [ "$shape" == "$1" ]; then echo "plan $1: $3 on $2"; else failures=$((failures + 1)); echo "PLAN '$shape', expected '$1': $3 on $2"; fi
}

setup="CREATE TABLE {t} (id int PRIMARY KEY, code int UNIQUE, qty int, note text);
INSERT INTO {t} SELECT k, k + 1000, 5, 'n' FROM generate_series(1, 120) k;
CREATE TABLE {t}_kids (id int PRIMARY KEY, pcode int REFERENCES {t} (code));
INSERT INTO {t}_kids SELECT k, k + 1000 FROM generate_series(1, 120) k WHERE k % 20 IN (7, 9) OR k > 100;
CREATE TABLE {t}_two (id int PRIMARY KEY, a int, b int, qty int, note text, UNIQUE (a, b));
INSERT INTO {t}_two SELECT k, k, k + 1000, 5, 'n' FROM generate_series(1, 60) k;
CREATE TABLE {t}_twok (id int PRIMARY KEY, pa int, pb int, FOREIGN KEY (pa, pb) REFERENCES {t}_two (a, b));
INSERT INTO {t}_twok SELECT k, k, k + 1000 FROM generate_series(1, 60) k WHERE k % 20 = 7 OR k > 50;
CREATE TABLE {t}_up (id int PRIMARY KEY, code int UNIQUE, note text);
INSERT INTO {t}_up SELECT k, k + 1000, 'u' FROM generate_series(1, 9) k;
CREATE TABLE {t}_upk (id int PRIMARY KEY, pcode int REFERENCES {t}_up (code) ON UPDATE CASCADE);
INSERT INTO {t}_upk SELECT k, k + 1000 FROM generate_series(1, 9) k;
CREATE TABLE {t}_res (id int PRIMARY KEY, code int UNIQUE, note text);
INSERT INTO {t}_res SELECT k, k + 1000, 'r' FROM generate_series(1, 9) k;
CREATE TABLE {t}_resk (id int PRIMARY KEY, pcode int REFERENCES {t}_res (code) ON UPDATE RESTRICT);
INSERT INTO {t}_resk SELECT k, k + 1000 FROM generate_series(1, 9) k;
CREATE TABLE {t}_nul (id int PRIMARY KEY, code int UNIQUE, note text);
INSERT INTO {t}_nul SELECT k, k + 1000, 's' FROM generate_series(1, 9) k;
CREATE TABLE {t}_nulk (id int PRIMARY KEY, pcode int REFERENCES {t}_nul (code) ON UPDATE SET NULL);
INSERT INTO {t}_nulk SELECT k, k + 1000 FROM generate_series(1, 9) k;
CREATE TABLE {t}_pp (id int PRIMARY KEY, code int UNIQUE, note text);
INSERT INTO {t}_pp SELECT k, k + 1000, 'p' FROM generate_series(1, 9) k;
CREATE TABLE {t}_plain (id int PRIMARY KEY, pcode int REFERENCES {t}_pp (code));
INSERT INTO {t}_plain VALUES (1, 1001), (2, 1002);
CREATE FUNCTION {t}_set(k int, code int) RETURNS int LANGUAGE plpgsql AS \$f\$
#variable_conflict use_variable
BEGIN UPDATE {t} SET code = code WHERE id = k; RETURN k; END \$f\$;"
$P -c "CREATE EXTENSION pg_rowbranch" -c "${setup//\{t\}/shop}" -c "${setup//\{t\}/tw}" >/dev/null
for table in shop shop_kids shop_two shop_twok shop_up shop_upk shop_res shop_resk shop_nul shop_nulk shop_pp; do
  $P -c "SELECT rowbranch.enable('$table')" >/dev/null
done
enabled=$($P -c "SELECT count(*) FROM rowbranch.enabled")
checks=$((checks + 1))
if [ "$enabled" == "11" ]; then echo "same: 11 tables enabled"; else failures=$((failures + 1)); echo "DIFF: enabled tables [$enabled], expected [11]"; fi
$P -c "SELECT rowbranch.create_branch('f')" >/dev/null
run f "UPDATE shop SET qty = qty WHERE id BETWEEN 41 AND 60" >/dev/null
run f "UPDATE shop_two SET qty = qty WHERE id BETWEEN 41 AND 60" >/dev/null

for branch in main f; do
  plan "Insert on data" $branch "UPDATE shop SET code = code, note = note || 'B' WHERE id = 1"
  plan "Insert on data" $branch "UPDATE shop SET (code, note) = (code, note || 'B') WHERE id = 1"
  plan "Insert on data" $branch "UPDATE shop SET code = code + 500 WHERE id = 1"
  plan "Insert on data" $branch "UPDATE shop_two SET (a, b) = (a, b), qty = qty * 3 WHERE id = 1"
done

first="UPDATE {t} SET qty = qty + 2, note = note || 'A' WHERE id = {k};"
read="SELECT id, code, qty, note FROM {t} WHERE id = {k};"
kids="SELECT 'kid', id, pcode FROM {t}_kids WHERE id = {k} OR id = {k} + 1000 UNION ALL SELECT 'row', id, code FROM {t} WHERE id = {k};"
for group in "main 0" "f 20" "f 40"; do
  set -- $group
  branch=$1 base=$2
  i=0
  for late in \
    "UPDATE {t} SET code = code, qty = qty * 3, note = note || 'B' WHERE id = {k} RETURNING id, qty, note;" \
    "UPDATE {t} SET code = code, note = note || 'B' WHERE id = {k} AND qty = 5 RETURNING id;" \
    "UPDATE {t} SET (code, note) = (code, note || 'B') WHERE id = {k} RETURNING note;" \
    "UPDATE {t} SET code = {k} + 1000, qty = qty * 3 WHERE id = {k} AND note = 'nA' RETURNING qty;" \
    "UPDATE {t} SET code = code + 500, note = note || 'B' WHERE id = {k} RETURNING id, code, qty, note;" \
    "UPDATE {t} SET code = code + 500 WHERE id = {k} AND qty = 5 RETURNING id;"; do
    i=$((i + 1))
    k=$((base + i))
    race "$branch" "${first//\{k\}/$k}" "${late//\{k\}/$k}" "${read//\{k\}/$k}"
  done
  k=$((base + 7))
  race "$branch" "${first//\{k\}/$k}" "UPDATE {t} SET code = code + 500 WHERE id = $k RETURNING id;" "${read//\{k\}/$k}"
  k=$((base + 8))
  race "$branch" "UPDATE {t} SET code = code + 500 WHERE id = $k;" "INSERT INTO {t}_kids VALUES ($((k + 1000)), $((k + 1000)));" "${kids//\{k\}/$k}"
  k=$((base + 10))
  race "$branch" "INSERT INTO {t}_kids VALUES ($((k + 1000)), $((k + 1000)));" "UPDATE {t} SET code = code + 500 WHERE id = $k RETURNING id;" "${kids//\{k\}/$k}"
  k=$((base + 11))
  race "$branch" "INSERT INTO {t}_kids VALUES ($((k + 1000)), $((k + 1000)));" \
    "UPDATE {t} SET code = code, note = note || 'B' WHERE id = $k RETURNING id, note;" "${kids//\{k\}/$k} SELECT id, note FROM {t} WHERE id = $k;"
  k=$((base + 12))
  race "$branch" "UPDATE {t} SET code = code, note = note || 'A' WHERE id = $k;" "INSERT INTO {t}_kids VALUES ($((k + 1000)), $((k + 1000)));" "${kids//\{k\}/$k}"
  k=$((base + 1))
  race "$branch" "UPDATE {t}_two SET qty = qty + 2, note = note || 'A' WHERE id = $k;" \
    "UPDATE {t}_two SET a = a, qty = qty * 3, note = note || 'B' WHERE id = $k RETURNING id, qty, note;" "SELECT id, a, b, qty, note FROM {t}_two WHERE id = $k;"
  k=$((base + 2))
  race "$branch" "UPDATE {t}_two SET qty = qty + 2, note = note || 'A' WHERE id = $k;" \
    "UPDATE {t}_two SET (a, b) = (a, b), note = note || 'B' WHERE id = $k AND qty = 5 RETURNING id;" "SELECT id, a, b, qty, note FROM {t}_two WHERE id = $k;"
  k=$((base + 7))
  race "$branch" "UPDATE {t}_two SET qty = qty + 2, note = note || 'A' WHERE id = $k;" \
    "UPDATE {t}_two SET b = b + 500 WHERE id = $k RETURNING id;" "SELECT id, a, b, qty, note FROM {t}_two WHERE id = $k;"
done

row() { echo "SELECT 'row', id, code FROM {t} WHERE id IN ($1) UNION ALL SELECT 'kid', id, pcode FROM {t}_kids WHERE id IN ($1) ORDER BY 1, 2;"; }
compare main "UPDATE {t} SET code = code + 500 WHERE id = 101 RETURNING id;" "$(row 101)"
compare f "UPDATE {t} SET code = code + 500 WHERE id = 102 RETURNING id;" "$(row 102)"
compare main "UPDATE {t} SET code = code, note = 'same' WHERE id = 103 RETURNING id, note;" "$(row 103)"
compare f "UPDATE {t} SET (code, note) = (code, 'same') WHERE id = 104 RETURNING id, note;" "$(row 104)"
compare f "DELETE FROM {t}_kids WHERE pcode = 1105;" "$(row 105)"
compare f "UPDATE {t} SET code = code + 500 WHERE id = 105 RETURNING id, code;" "$(row 105)"
compare f "UPDATE {t} SET code = 1106, note = 'x' WHERE id = 106 RETURNING id, code, note;" "$(row 106)"
compare main "UPDATE {t} SET code = 2213 - code WHERE id IN (106, 107) RETURNING id, code;" "$(row '106, 107')"
compare f "MERGE INTO {t} USING (VALUES (108)) v(k) ON id = v.k WHEN MATCHED THEN UPDATE SET code = code, note = 'merged';" \
  "SELECT id, code, note FROM {t} WHERE id = 108;"
compare main "MERGE INTO {t} USING (VALUES (109)) v(k) ON id = v.k WHEN MATCHED THEN UPDATE SET code = code + 500;" "$(row 109)"
compare f "MERGE INTO {t} USING (VALUES (110)) v(k) ON id = v.k WHEN MATCHED THEN UPDATE SET code = code + 500;" "$(row 110)"
compare main "SELECT {t}_set(113, 1613);" "$(row 113)"
compare f "SELECT {t}_set(114, 1614);" "$(row 114)"
compare f "SELECT {t}_set(60, 1660);" "$(row 60)"
compare main "DELETE FROM {t}_kids WHERE pcode = 1112;" "$(row 112)"
compare main "UPDATE {t} SET code = code + 500 WHERE id = 112 RETURNING id, code;" "$(row 112)"

two() { echo "SELECT 'two', id, a, b FROM {t}_two WHERE id IN ($1) UNION ALL SELECT 'kid', id, pb FROM {t}_twok WHERE id IN ($1) ORDER BY 1, 2;"; }
compare main "UPDATE {t}_two SET b = b + 500 WHERE id = 51 RETURNING id;" "$(two 51)"
compare f "UPDATE {t}_two SET a = a + 500 WHERE id = 52 RETURNING id;" "$(two 52)"
compare f "UPDATE {t}_two SET (a, b) = (a, b), note = 'x' WHERE id = 53 RETURNING id, note;" "$(two 53)"
compare f "DELETE FROM {t}_twok WHERE id = 54;" "$(two 54)"
compare f "UPDATE {t}_two SET b = b + 500 WHERE id = 54 RETURNING id, b;" "$(two 54)"
compare main "UPDATE {t}_two SET b = b + 500 WHERE id = 3 RETURNING id, b;" "$(two 3)"

compare main "UPDATE {t}_up SET code = code + 100 WHERE id = 1 RETURNING id, code;" "SELECT 'kid', id, pcode FROM {t}_upk WHERE id = 1;"
compare f "UPDATE {t}_up SET code = code + 200 WHERE id IN (2, 3) RETURNING id, code;" "SELECT 'kid', id, pcode FROM {t}_upk WHERE id IN (2, 3, 4) ORDER BY id;"
compare f "UPDATE {t}_up SET code = code, note = 'x' WHERE id = 4 RETURNING id, note;" "SELECT 'kid', id, pcode FROM {t}_upk WHERE id IN (2, 3, 4) ORDER BY id;"

compare main "UPDATE {t}_res SET code = code + 100 WHERE id = 1 RETURNING id;" "SELECT 'kid', id, pcode FROM {t}_resk WHERE id = 1;"
compare f "UPDATE {t}_res SET code = code + 100 WHERE id = 2 RETURNING id;" "SELECT 'kid', id, pcode FROM {t}_resk WHERE id = 2;"
compare f "UPDATE {t}_res SET code = code, note = 'x' WHERE id = 3 RETURNING id, note;" "SELECT id, code, note FROM {t}_res WHERE id = 3;"

compare main "UPDATE {t}_nul SET code = code + 100 WHERE id = 1 RETURNING id;" "SELECT 'kid', id, pcode FROM {t}_nulk WHERE id = 1;"
compare f "UPDATE {t}_nul SET code = code + 100 WHERE id = 2 RETURNING id;" "SELECT 'kid', id, pcode FROM {t}_nulk WHERE id IN (2, 3) ORDER BY id;"
compare f "UPDATE {t}_nul SET (code, note) = (code, 'x') WHERE id = 3 RETURNING id, note;" "SELECT 'kid', id, pcode FROM {t}_nulk WHERE id IN (2, 3) ORDER BY id;"

pp() { echo "SELECT 'pp', id, code FROM {t}_pp WHERE id IN ($1) UNION ALL SELECT 'plain', id, pcode FROM {t}_plain WHERE id IN ($1) ORDER BY 1, 2;"; }
compare main "UPDATE {t}_pp SET code = code + 100 WHERE id = 1 RETURNING id;" "$(pp 1)"
compare f "UPDATE {t}_pp SET code = code + 100 WHERE id = 2 RETURNING id;" "$(pp 2)"
compare f "UPDATE {t}_pp SET code = code, note = 'x' WHERE id = 1 RETURNING id, note;" "$(pp 1)"
compare f "UPDATE {t}_pp SET code = code + 100 WHERE id = 3 RETURNING id, code;" "$(pp 3)"
compare main "UPDATE {t}_pp SET code = code + 100 WHERE id = 4 RETURNING id, code;" "$(pp 4)"

echo "checks: $checks, differences: $failures"
pg_ctl -D $D -m fast stop >/dev/null
[ "$failures" -eq 0 ]
