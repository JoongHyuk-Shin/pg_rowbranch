#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/../../.."
make -s install >/dev/null
mkdir -p .burn
D=$(mktemp -d .burn/exclusion_column_late_XXXXXX)
initdb -D $D -A trust -U postgres --no-sync >/dev/null || exit 1
printf "port = %s\nunix_socket_directories = ''\nlisten_addresses = '127.0.0.1'\n" "$PGPORT" >> $D/postgresql.conf
cat rowbranch.conf >> $D/postgresql.conf
pg_ctl -D $D -l $D.log -w start >/dev/null || exit 1
P="psql -X -q -A -t -h 127.0.0.1 -p $PGPORT -U postgres -d postgres"
run() { $P -c "SET rowbranch.branch = '$1'" -c "\set VERBOSITY sqlstate" -c "$2" 2>&1 | sed 's/\btw/shop/g'; }
failures=0
checks=0
report() {
  checks=$((checks + 1))
  if [ -z "$2" ] || echo "$2" | grep -q "could not connect\|connection to server"; then
    failures=$((failures + 1))
    echo "DIFF: $1 (no answer from the plain table)"
  elif [ "$2" == "$3" ]; then
    echo "same: $1 => $(echo "$2" | tr '\n' ' ')"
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
  $P -c "SET application_name = 'exclusion_late_first'" -c "SET rowbranch.branch = '$branch'" -c "BEGIN" -c "$first" \
    -c "SELECT pg_sleep(3)" -c "COMMIT" >/dev/null 2>&1 &
  pid=$!
  until [ "$($P -c "SELECT count(*) FROM pg_stat_activity WHERE application_name = 'exclusion_late_first' AND query LIKE '%pg_sleep%'")" == "1" ] \
      || [ $tries -ge 200 ]; do
    tries=$((tries + 1))
    sleep 0.05
  done
  out=$(run "$branch" "$second")
  [ "$($P -c "SELECT count(*) FROM pg_stat_activity WHERE application_name = 'exclusion_late_first' AND state = 'active' AND query LIKE '%pg_sleep%'")" == "1" ] && early=yes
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

setup="CREATE TABLE {t} (id int PRIMARY KEY, code int, slot int4range, span int4range, gone bool, pcode int, qty int, note text,
  EXCLUDE USING btree (code WITH =),
  EXCLUDE USING gist (slot WITH &&, span WITH &&),
  EXCLUDE USING btree (pcode WITH =) WHERE (NOT gone));
INSERT INTO {t} SELECT k, 10 * k + 1000, int4range(10 * k, 10 * k + 5), int4range(0, 100), k % 2 = 0, 10 * k + 2000, 5, 'n'
  FROM generate_series(1, 60) k;
CREATE TABLE {t}_d (id int PRIMARY KEY, code int, qty int, note text, EXCLUDE USING btree (code WITH =) DEFERRABLE INITIALLY DEFERRED);
INSERT INTO {t}_d SELECT k, 10 * k + 1000, 5, 'n' FROM generate_series(1, 60) k;"
$P -c "CREATE EXTENSION pg_rowbranch" -c "${setup//\{t\}/shop}" -c "${setup//\{t\}/tw}" >/dev/null
for table in shop shop_d; do
  $P -c "SELECT rowbranch.enable('$table')" >/dev/null
done
enabled=$($P -c "SELECT count(*) FROM rowbranch.enabled")
checks=$((checks + 1))
if [ "$enabled" == "2" ]; then echo "same: 2 tables enabled"; else failures=$((failures + 1)); echo "DIFF: enabled tables [$enabled], expected [2]"; fi
$P -c "SELECT rowbranch.create_branch('f')" >/dev/null
for table in shop shop_d; do
  run f "UPDATE $table SET qty = qty WHERE id BETWEEN 41 AND 60" >/dev/null
done

for branch in main f; do
  plan "Insert on data" $branch "UPDATE shop SET code = code + 3 WHERE id = 1"
  plan "Insert on data" $branch "UPDATE shop SET slot = int4range(lower(slot) + 1, upper(slot)) WHERE id = 1"
  plan "Insert on data" $branch "UPDATE shop SET gone = NOT gone WHERE id = 1"
  plan "Insert on data" $branch "UPDATE shop_d SET code = code + 3 WHERE id = 1"
done

read="SELECT id, code, slot, gone, pcode, qty, note FROM {t} WHERE id IN ({k}, {k} + 1) ORDER BY id;"
read_d="SELECT id, code, qty, note FROM {t}_d WHERE id IN ({k}, {k} + 1) ORDER BY id;"
for group in "main 0" "f 20" "f 40"; do
  set -- $group
  branch=$1 base=$2
  for late in \
    "1#UPDATE {t} SET qty = qty + 2, note = note || 'A' WHERE id = {k};#UPDATE {t} SET code = code + 3, note = note || 'B' WHERE id = {k} RETURNING id, code, qty, note;#$read" \
    "2#UPDATE {t} SET qty = qty + 2, note = note || 'A' WHERE id = {k};#UPDATE {t} SET slot = int4range(lower(slot) + 1, upper(slot)), qty = qty * 3 WHERE id = {k} RETURNING id, slot, qty;#$read" \
    "3#UPDATE {t} SET qty = qty + 2, note = note || 'A' WHERE id = {k};#UPDATE {t} SET gone = NOT gone, qty = qty * 3 WHERE id = {k} RETURNING id, gone, qty;#$read" \
    "4#UPDATE {t} SET code = code + 5 WHERE id = {k};#UPDATE {t} SET code = code + 5, qty = qty * 3 WHERE id = {k} RETURNING id, code;#$read" \
    "6#UPDATE {t} SET code = code + 5 WHERE id = {k};#UPDATE {t} SET code = code + 10, qty = qty * 3 WHERE id = {k} RETURNING id, code;#$read" \
    "8#UPDATE {t} SET slot = int4range(lower(slot) + 3, upper(slot) + 3) WHERE id = {k};#UPDATE {t} SET slot = int4range(lower(slot), upper(slot) + 5) WHERE id = {k} RETURNING id, slot;#$read" \
    "10#UPDATE {t} SET pcode = pcode + 10 WHERE id = {k};#UPDATE {t} SET gone = NOT gone WHERE id = {k} RETURNING id, gone, pcode;#$read" \
    "12#UPDATE {t} SET code = 9000 + {k} WHERE id = {k} + 1;#UPDATE {t} SET code = 9000 + {k} WHERE id = {k} RETURNING id, code;#$read" \
    "14#UPDATE {t}_d SET code = code + 5 WHERE id = {k};#BEGIN; UPDATE {t}_d SET code = code + 5 WHERE id = {k} RETURNING id, code; COMMIT;#$read_d" \
    "16#UPDATE {t}_d SET code = code + 5 WHERE id = {k};#BEGIN; UPDATE {t}_d SET code = code + 5 WHERE id = {k} RETURNING id, code; UPDATE {t}_d SET code = code + 1 WHERE id = {k} RETURNING id, code; COMMIT;#$read_d"; do
    IFS='#' read -r offset first second read_k <<< "$late"
    k=$((base + offset))
    race "$branch" "${first//\{k\}/$k}" "${second//\{k\}/$k}" "${read_k//\{k\}/$k}"
  done
done

compare f "UPDATE {t} SET code = 1190 WHERE id = 18 RETURNING id;" "SELECT id, code FROM {t} WHERE id IN (18, 19) ORDER BY id;"
compare f "UPDATE {t} SET slot = int4range(382, 392) WHERE id = 38 RETURNING id;" "SELECT id, slot FROM {t} WHERE id IN (38, 39) ORDER BY id;"
compare f "UPDATE {t} SET slot = int4range(382, 389) WHERE id = 38 RETURNING id, slot;" "SELECT id, slot FROM {t} WHERE id IN (38, 39) ORDER BY id;"
compare f "UPDATE {t} SET gone = false, pcode = pcode + 10 WHERE id = 18 RETURNING id;" "SELECT id, gone, pcode FROM {t} WHERE id IN (18, 19) ORDER BY id;"
compare f "UPDATE {t} SET gone = false WHERE id = 20 RETURNING id, gone;" "SELECT id, gone, pcode FROM {t} WHERE id = 20;"
compare f "MERGE INTO {t} USING (VALUES (39)) v(k) ON {t}.id = v.k WHEN MATCHED THEN UPDATE SET code = 1400;" "SELECT id, code FROM {t} WHERE id IN (39, 40) ORDER BY id;"
compare f "UPDATE {t} SET code = 1590 WHERE id = 58 RETURNING id;" "SELECT id, code FROM {t} WHERE id IN (58, 59) ORDER BY id;"
compare f "UPDATE {t} SET code = 1180 WHERE id = 58 RETURNING id;" "SELECT id, code FROM {t} WHERE id IN (18, 58) ORDER BY id;"
compare f "UPDATE {t} SET code = code + 1 WHERE id = 59 RETURNING id, code;" "SELECT id, code FROM {t} WHERE id = 59;"
compare f "BEGIN; UPDATE {t}_d SET code = 1090 WHERE id = 8 RETURNING id; COMMIT;" "SELECT id, code FROM {t}_d WHERE id IN (8, 9) ORDER BY id;"
compare f "BEGIN; UPDATE {t}_d SET code = 1100 WHERE id = 9 RETURNING id; UPDATE {t}_d SET code = 1101 WHERE id = 9 RETURNING id; COMMIT;" "SELECT id, code FROM {t}_d WHERE id IN (9, 10) ORDER BY id;"
compare f "BEGIN; SET CONSTRAINTS ALL IMMEDIATE; UPDATE {t}_d SET code = 1120 WHERE id = 11 RETURNING id; COMMIT;" "SELECT id, code FROM {t}_d WHERE id IN (11, 12) ORDER BY id;"
compare f "BEGIN; UPDATE {t}_d SET code = 1480 WHERE id = 47 RETURNING id; COMMIT;" "SELECT id, code FROM {t}_d WHERE id IN (47, 48) ORDER BY id;"
compare main "UPDATE {t} SET code = 1190 WHERE id = 18 RETURNING id;" "SELECT id, code FROM {t} WHERE id IN (18, 19) ORDER BY id;"
compare main "BEGIN; UPDATE {t}_d SET code = 1030 WHERE id = 2 RETURNING id; COMMIT;" "SELECT id, code FROM {t}_d WHERE id IN (2, 3) ORDER BY id;"

echo "checks: $checks, differences: $failures"
pg_ctl -D $D -m fast stop >/dev/null
[ "$failures" -eq 0 ]
