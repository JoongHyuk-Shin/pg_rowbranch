#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/../../.."
make -s install >/dev/null
mkdir -p .burn
D=$(mktemp -d "$PWD/.burn/deferred_child_waits_XXXXXX")
initdb -D $D -A trust -U postgres --no-sync >/dev/null || exit 1
printf "port = %s\nunix_socket_directories = ''\nlisten_addresses = '127.0.0.1'\n" "$PGPORT" >> $D/postgresql.conf
cat rowbranch.conf >> $D/postgresql.conf
pg_ctl -D $D -l $D.log -w start >/dev/null || { echo "FAIL the server did not start"; exit 1; }
trap 'pg_ctl -D $D -m fast stop >/dev/null' EXIT
export PGHOST=127.0.0.1 PGPORT PGUSER=postgres PGDATABASE=postgres
q() { psql -X -q -At "$@" 2>&1; }
status=0
check() {
  if [ -n "$3" ] && [ "$2" = "$3" ] && [[ "$3" != *rror* ]]; then echo "ok   $1: $3"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi
}

setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
setup -c "CREATE EXTENSION pg_rowbranch"
for t in s p; do
  setup -c "CREATE TABLE $t (id int PRIMARY KEY, qty int, note text)" -c "INSERT INTO $t SELECT k, 5, 'n' FROM generate_series(1, 200) k" \
    -c "CREATE TABLE ${t}_kids (id int PRIMARY KEY, pid int REFERENCES $t DEFERRABLE INITIALLY DEFERRED)" \
    -c "INSERT INTO ${t}_kids SELECT k, k FROM generate_series(1, 200) k"
done
setup -c "SELECT rowbranch.enable('s')" -c "SELECT rowbranch.enable('s_kids')"
setup -c "SELECT rowbranch.create_branch('f')"
setup -c "SET rowbranch.branch = 'f'" -c "UPDATE s SET qty = qty WHERE id BETWEEN 41 AND 80" \
  -c "UPDATE s_kids SET pid = pid WHERE id BETWEEN 61 AND 80"
check "s and s_kids are enabled, the twins p and p_kids stay plain" \
  "$(q -c "SELECT string_agg(e.user_rel::regclass::text, ',' ORDER BY e.user_rel::regclass::text) FROM rowbranch.enabled e")" "s,s_kids"
check "every key is DEFERRABLE INITIALLY DEFERRED" \
  "$(q -c "SELECT string_agg(r || ':' || d, ',' ORDER BY r) FROM (SELECT rowbranch.user_name(k.child), k.deferral::text FROM rowbranch.foreign_keys k
                                                                  UNION ALL SELECT c.conrelid::regclass::text, CASE WHEN c.condeferred THEN 'd' END
                                                                    FROM pg_constraint c WHERE c.contype = 'f' AND c.connamespace = 'public'::regnamespace) x(r, d)")" \
  "p_kids:d,s_kids:d"

uptime_ms() { local up; read -r up _ < /proc/uptime; echo $((10#${up/./} * 10)); }

race() {
  local first_branch=$1 branch=$2 table=$3 level=$4 ending=$5 form=$6 first=$7 second=$8 tag=$9 started finished code returned
  local -a run
  PGAPPNAME=first-$tag q -c "SET rowbranch.branch = '$first_branch'" -c "BEGIN" -c "${first//\{t\}/$table}" -c "SELECT pg_sleep(1.5)" -c "$ending" >/dev/null &
  for _ in $(seq 300); do
    [ "$(q -c "SELECT count(*) FROM pg_stat_activity WHERE application_name = 'first-$tag' AND query LIKE 'SELECT pg_sleep%'")" = 1 ] && break
  done
  case $form in
    alone) run=(-c "SET default_transaction_isolation = '$level'" -c "${second//\{t\}/$table}") ;;
    block) run=(-c "BEGIN ISOLATION LEVEL $level" -c "${second//\{t\}/$table}" -c "COMMIT") ;;
    immediate) run=(-c "BEGIN ISOLATION LEVEL $level" -c "${second//\{t\}/$table}" -c "SET CONSTRAINTS ALL IMMEDIATE" -c "COMMIT") ;;
  esac
  started=$(uptime_ms)
  returned=$(q -v VERBOSITY=sqlstate -c "SET rowbranch.branch = '$branch'" "${run[@]}")
  finished=$(uptime_ms)
  wait
  code=$(echo "$returned" | grep -o 'ERROR: *[0-9A-Z]\{5\}' | grep -o '[0-9A-Z]\{5\}$' | head -1)
  if [ $((finished - started)) -ge 700 ]; then echo -n "waited "; else echo -n "at once "; fi
  echo -n "${code:-ok}"
  if [ -z "$code" ]; then echo -n " returned $(echo "$returned" | grep -v '^\(COMMIT\|ROLLBACK\|SET CONSTRAINTS\|\)$' | paste -sd,)"; fi
}
rows() {
  q -c "SET rowbranch.branch = '$1'" -c "SELECT coalesce(string_agg(id::text, ',' ORDER BY id), '-') FROM $2 WHERE id IN ($3, $3 + 1000)" \
    -c "SELECT coalesce(string_agg(id || '>' || coalesce(pid::text, 'null'), ',' ORDER BY id), '-') FROM $2_kids WHERE id IN ($3, $3 + 500)" | paste -sd' '
}
both() {
  local branch=$1 table=$2 twin=$3 level=$4 ending=$5 form=$6 first=$7 second=$8 k=$9 out
  out=$(mktemp -d "$D.pair_XXXXXX")
  race "$branch" "$branch" "$table" "$level" "$ending" "$form" "$first" "$second" "e$$" > "$out/enabled" &
  race main main "$twin" "$level" "$ending" "$form" "$first" "$second" "p$$" > "$out/plain" &
  wait
  actual="$(cat "$out/enabled") $(rows "$branch" "$table" "$k")"
  expected="$(cat "$out/plain") $(rows main "$twin" "$k")"
}

FIRSTS=("DELETE FROM {t}_kids WHERE id = {k}" "DELETE FROM {t}_kids WHERE id = {k}"
        "UPDATE {t}_kids SET pid = pid + 1 WHERE id = {k}" "UPDATE {t}_kids SET id = id + 500 WHERE id = {k}")
SECONDS_=("DELETE FROM {t} WHERE id = {k} RETURNING id" "UPDATE {t} SET id = id + 1000 WHERE id = {k} RETURNING id"
          "DELETE FROM {t} WHERE id = {k} RETURNING id" "DELETE FROM {t} WHERE id = {k} RETURNING id")
declare -A FORM_NAMES=([alone]="as a statement of its own" [block]="inside BEGIN ... COMMIT"
                       [immediate]="inside BEGIN, then SET CONSTRAINTS ALL IMMEDIATE, then COMMIT")

pairs() {
  local table=$1 twin=$2 form=$3 npairs=$4 offset=$5 what=$6; shift 6
  local group branch base where p e l ending level k first second
  for group in "$@"; do
    read -r branch base where <<< "$group"
    for p in $(seq 0 $((npairs - 1))); do
      for e in 0 1; do
        ending=$([ $e = 0 ] && echo COMMIT || echo ROLLBACK)
        for l in 0 1; do
          level=$([ $l = 0 ] && echo "READ COMMITTED" || echo "REPEATABLE READ")
          k=$((base + offset + 1 + p * 4 + e * 2 + l))
          first=${FIRSTS[$p]//\{k\}/$k}
          second=${SECONDS_[$p]//\{k\}/$k}
          both "$branch" "$table" "$twin" "$level" "$ending" "$form" "$first" "$second" "$k"
          check "$what, first \`${first//\{t\}/$table}\` then $ending, second \`${second//\{t\}/$table}\` ${FORM_NAMES[$form]} at $level, $where ($branch): as on plain tables" \
            "$actual" "$expected"
        done
      done
    done
  done
}

S_GROUPS=("main 0 a row of main" "f 20 a row f reads from main" "f 40 a row f wrote (its kid f reads from main)" "f 60 a row f wrote and its kid f wrote")
pairs s p alone 4 0 "enabled s_kids to enabled s" "${S_GROUPS[@]}"
pairs s p block 1 100 "enabled s_kids to enabled s" "main 0 a row of main" "f 20 a row f reads from main"
pairs s p immediate 1 104 "enabled s_kids to enabled s" "main 0 a row of main" "f 20 a row f reads from main"

CROSS=("f main 181" "main f 186")
for c in "${CROSS[@]}"; do
  read -r first_branch branch base <<< "$c"
  for e in 0 1; do
    ending=$([ $e = 0 ] && echo COMMIT || echo ROLLBACK)
    for l in 0 1; do
      level=$([ $l = 0 ] && echo "READ COMMITTED" || echo "REPEATABLE READ")
      k=$((base + e * 2 + l))
      check "first \`DELETE FROM s_kids WHERE id = $k\` on $first_branch then $ending, second \`DELETE FROM s WHERE id = $k RETURNING id\` as a statement of its own on $branch at $level, whose rows still have the kid: does not wait for another branch" \
        "$(race "$first_branch" "$branch" s "$level" "$ending" alone "DELETE FROM {t}_kids WHERE id = $k" "DELETE FROM {t} WHERE id = $k RETURNING id" "x$$") $(rows "$branch" s "$k")" \
        "at once 23503 $k $k>$k"
    done
  done
done

for branch in main f; do
  check "no row of s_kids is left without its row on $branch" \
    "$(q -c "SET rowbranch.branch = '$branch'" -c "SELECT count(*) FROM s_kids k WHERE k.pid IS NOT NULL AND NOT EXISTS (SELECT 1 FROM s WHERE s.id = k.pid)")" "0"
done
if grep -q "terminated by signal\|PANIC" $D.log; then echo "FAIL the server log has a crash line"; status=1; fi
exit $status
