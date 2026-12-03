#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/../../.."
make -s install >/dev/null
mkdir -p .burn
D=$(mktemp -d .burn/code_set_excluded_XXXXXX)
initdb -D $D -A trust -U postgres --no-sync >/dev/null || exit 1
printf "port = %s\nunix_socket_directories = ''\nlisten_addresses = '127.0.0.1'\n" "$PGPORT" >> $D/postgresql.conf
cat rowbranch.conf >> $D/postgresql.conf
pg_ctl -D $D -l $D.log -w start >/dev/null || exit 1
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

setup="CREATE TABLE {t} (id int PRIMARY KEY, code int UNIQUE, qty int, note text, EXCLUDE USING btree (code WITH =));
INSERT INTO {t} SELECT k, k + 1000, 5, 'n' FROM generate_series(1, 60) k;
CREATE TABLE {t}_kids (id int PRIMARY KEY, pcode int REFERENCES {t} (code));
INSERT INTO {t}_kids SELECT k, k + 1000 FROM generate_series(1, 60) k;
CREATE TABLE {t}_ex (id int PRIMARY KEY, code int, qty int, note text, EXCLUDE USING btree (code WITH =));
INSERT INTO {t}_ex SELECT k, k + 1000, 5, 'n' FROM generate_series(1, 60) k;
CREATE TABLE {t}_rng (id int PRIMARY KEY, slot int4range, span int4range, qty int, note text, EXCLUDE USING gist (slot WITH &&, span WITH &&));
INSERT INTO {t}_rng SELECT k, int4range(k * 10, k * 10 + 5), int4range(0, 100), 5, 'n' FROM generate_series(1, 60) k;
CREATE FUNCTION {t}_slot(k int, slot int4range) RETURNS int LANGUAGE plpgsql AS \$f\$
#variable_conflict use_variable
BEGIN UPDATE {t}_rng SET slot = slot WHERE id = k; RETURN k; END \$f\$;"
$P -c "CREATE EXTENSION pg_rowbranch" -c "${setup//\{t\}/shop}" -c "${setup//\{t\}/tw}" >/dev/null
for table in shop shop_kids shop_ex shop_rng; do
  $P -c "SELECT rowbranch.enable('$table')" >/dev/null
done
enabled=$($P -c "SELECT count(*) FROM rowbranch.enabled")
checks=$((checks + 1))
if [ "$enabled" == "4" ]; then echo "same: 4 tables enabled"; else failures=$((failures + 1)); echo "DIFF: enabled tables [$enabled], expected [4]"; fi
$P -c "SELECT rowbranch.create_branch('f')" >/dev/null
for table in shop shop_ex shop_rng; do
  run f "UPDATE $table SET qty = qty WHERE id BETWEEN 41 AND 60" >/dev/null
done

first="UPDATE {t} SET qty = qty + 2, note = note || 'A' WHERE id = {k};"
for group in "main 0" "f 20" "f 40"; do
  set -- $group
  branch=$1 base=$2
  for late in \
    "#UPDATE {t} SET code = code, qty = qty * 3 WHERE id = {k} RETURNING qty;#SELECT id, code, qty, note FROM {t} WHERE id = {k};" \
    "#UPDATE {t} SET (code, note) = (code, note || 'B') WHERE id = {k} AND qty = 5 RETURNING id;#SELECT id, code, qty, note FROM {t} WHERE id = {k};" \
    "_ex#UPDATE {t} SET code = code, qty = qty * 3, note = note || 'B' WHERE id = {k} RETURNING id, qty, note;#SELECT id, code, qty, note FROM {t} WHERE id = {k};" \
    "_rng#UPDATE {t} SET slot = slot, qty = qty * 3, note = note || 'B' WHERE id = {k} RETURNING id, qty, note;#SELECT id, slot, span, qty, note FROM {t} WHERE id = {k};"; do
    IFS='#' read -r suffix second read <<< "$late"
    case "$second" in *"qty = 5"*) k=$((base + 2)) ;; *) k=$((base + 1)) ;; esac
    named="{t}$suffix"
    first_k=${first//\{k\}/$k} second_k=${second//\{k\}/$k} read_k=${read//\{k\}/$k}
    race "$branch" "${first_k//\{t\}/$named}" "${second_k//\{t\}/$named}" "${read_k//\{t\}/$named}"
  done
done

compare f "UPDATE {t}_rng SET span = span, slot = int4range(30, 35) WHERE id = 31 RETURNING id;" "SELECT id, slot FROM {t}_rng WHERE id IN (3, 31) ORDER BY id;"
compare f "SELECT {t}_slot(32, int4range(40, 45));" "SELECT id, slot FROM {t}_rng WHERE id IN (4, 32) ORDER BY id;"

echo "checks: $checks, differences: $failures"
pg_ctl -D $D -m fast stop >/dev/null
[ "$failures" -eq 0 ]
