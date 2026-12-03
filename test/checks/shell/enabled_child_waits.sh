#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_enabled_child_waits" -c "CREATE DATABASE rb_enabled_child_waits" >/dev/null
export PGDATABASE=rb_enabled_child_waits
q() { psql -X -q -At "$@" 2>&1; }
status=0
check() {
  if [ -n "$3" ] && [ "$2" = "$3" ] && [[ "$3" != *rror* ]]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi
}

setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
setup -c "CREATE EXTENSION pg_rowbranch"
declare -A ACTIONS=([na]="" [r]=" ON DELETE RESTRICT ON UPDATE RESTRICT" [c]=" ON DELETE CASCADE ON UPDATE CASCADE" [n]=" ON DELETE SET NULL ON UPDATE SET NULL")
for kind in na r c n; do
  for t in "s_$kind" "p_$kind"; do
    setup -c "CREATE TABLE $t (id int PRIMARY KEY, qty int, note text)" -c "INSERT INTO $t SELECT k, 5, 'n' FROM generate_series(1, 100) k" \
      -c "CREATE TABLE ${t}_kids (id int PRIMARY KEY, pid int REFERENCES $t${ACTIONS[$kind]})" \
      -c "INSERT INTO ${t}_kids SELECT k, k FROM generate_series(1, 100) k"
  done
  setup -c "SELECT rowbranch.enable('s_$kind')" -c "SELECT rowbranch.enable('s_${kind}_kids')"
done
setup -c "SELECT rowbranch.create_branch('f')"
for kind in na r c n; do
  setup -c "SET rowbranch.branch = 'f'" -c "UPDATE s_$kind SET qty = qty WHERE id BETWEEN 41 AND 80" \
    -c "UPDATE s_${kind}_kids SET pid = pid WHERE id BETWEEN 61 AND 80" -c "DELETE FROM s_${kind}_kids WHERE id BETWEEN 86 AND 89"
  setup -c "DELETE FROM s_${kind}_kids WHERE id BETWEEN 81 AND 84"
done
check "the s_ tables and their kids are enabled, the p_ twins stay plain" \
  "$(q -c "SELECT string_agg(e.user_rel::regclass::text, ',' ORDER BY e.user_rel::regclass::text) FROM rowbranch.enabled e")" \
  "s_c,s_c_kids,s_n,s_n_kids,s_na,s_na_kids,s_r,s_r_kids"

uptime_ms() { local up; read -r up _ < /proc/uptime; echo $((10#${up/./} * 10)); }

race() {
  local first_branch=$1 branch=$2 table=$3 level=$4 ending=$5 first=$6 second=$7 started finished code returned
  PGAPPNAME=first-$$ q -c "SET rowbranch.branch = '$first_branch'" -c "BEGIN" -c "${first//\{t\}/$table}" -c "SELECT pg_sleep(1.5)" -c "$ending" >/dev/null &
  for _ in $(seq 200); do
    [ "$(q -c "SELECT count(*) FROM pg_stat_activity WHERE application_name = 'first-$$' AND query LIKE 'SELECT pg_sleep%'")" = 1 ] && break
  done
  started=$(uptime_ms)
  returned=$(q -v VERBOSITY=sqlstate -c "SET rowbranch.branch = '$branch'" -c "BEGIN ISOLATION LEVEL $level" -c "${second//\{t\}/$table}" -c "COMMIT")
  finished=$(uptime_ms)
  wait
  code=$(echo "$returned" | grep -o 'ERROR: *[0-9A-Z]\{5\}' | grep -o '[0-9A-Z]\{5\}$' | tail -1)
  if [ $((finished - started)) -ge 700 ]; then echo -n "waited "; else echo -n "at once "; fi
  echo -n "${code:-ok}"
  if [ -z "$code" ]; then echo -n " returned $(echo "$returned" | grep -v '^\(COMMIT\|ROLLBACK\|\)$' | paste -sd,)"; fi
}
rows() {
  q -c "SET rowbranch.branch = '$1'" -c "SELECT coalesce(string_agg(id::text, ',' ORDER BY id), '-') FROM $2 WHERE id IN ($3, $3 + 1000)" \
    -c "SELECT coalesce(string_agg(id || '>' || coalesce(pid::text, 'null'), ',' ORDER BY id), '-') FROM $2_kids WHERE id IN ($3, $3 + 500)" | paste -sd' '
}

FIRSTS=("DELETE FROM {t}_kids WHERE id = {k}" "DELETE FROM {t}_kids WHERE id = {k}"
        "UPDATE {t}_kids SET pid = pid + 1 WHERE id = {k}" "UPDATE {t}_kids SET id = id + 500 WHERE id = {k}")
SECONDS_=("DELETE FROM {t} WHERE id = {k} RETURNING id" "UPDATE {t} SET id = id + 1000 WHERE id = {k} RETURNING id"
          "DELETE FROM {t} WHERE id = {k} RETURNING id" "DELETE FROM {t} WHERE id = {k} RETURNING id")
ROW_GROUPS=("main 0 a row of main" "f 20 a row f reads from main" "f 40 a row f wrote (its kid f reads from main)" "f 60 a row f wrote and its kid f wrote")

for kind in na r c n; do
  pairs=4
  groups=4
  [ "$kind" != na ] && pairs=2 && groups=2
  for g in $(seq 0 $((groups - 1))); do
    read -r branch base what <<< "${ROW_GROUPS[$g]}"
    for p in $(seq 0 $((pairs - 1))); do
      for e in 0 1; do
        ending=$([ $e = 0 ] && echo COMMIT || echo ROLLBACK)
        for l in 0 1; do
          level=$([ $l = 0 ] && echo "READ COMMITTED" || echo "REPEATABLE READ")
          k=$((base + 1 + p * 4 + e * 2 + l))
          first=${FIRSTS[$p]//\{k\}/$k}
          second=${SECONDS_[$p]//\{k\}/$k}
          name="key s_$kind${ACTIONS[$kind]:- (NO ACTION)}, first \`${first//\{t\}/s_$kind}\` then $ending, second \`${second//\{t\}/s_$kind}\` at $level, $what ($branch)"
          actual="$(race "$branch" "$branch" "s_$kind" "$level" "$ending" "$first" "$second") $(rows "$branch" "s_$kind" "$k")"
          expected="$(race main main "p_$kind" "$level" "$ending" "$first" "$second") $(rows main "p_$kind" "$k")"
          check "$name: as on plain tables" "$actual" "$expected"
        done
      done
    done
  done
done

declare -A STILL_REFERENCED=([na]="23503 {k} {k}>{k}" [r]="23001 {k} {k}>{k}" [c]="ok returned {k} - -" [n]="ok returned {k} - {k}>null")
CROSS=("f main 81 no" "main f 86 no" "f main 91 yes" "main f 95 yes")
for kind in na r c n; do
  for c in "${CROSS[@]}"; do
    read -r first_branch branch base referenced <<< "$c"
    for e in 0 1; do
      ending=$([ $e = 0 ] && echo COMMIT || echo ROLLBACK)
      for l in 0 1; do
        level=$([ $l = 0 ] && echo "READ COMMITTED" || echo "REPEATABLE READ")
        k=$((base + e * 2 + l))
        outcome="ok returned {k} - -"
        [ "$referenced" = yes ] && outcome=${STILL_REFERENCED[$kind]}
        expected="at once ${outcome//\{k\}/$k}"
        name="key s_$kind${ACTIONS[$kind]:- (NO ACTION)}, first \`DELETE FROM s_${kind}_kids WHERE id = $k\` on $first_branch then $ending, second \`DELETE FROM s_$kind WHERE id = $k RETURNING id\` on $branch at $level, the kid $([ "$referenced" = yes ] && echo "still on $branch" || echo "already deleted on $branch")"
        check "$name: does not wait for another branch" \
          "$(race "$first_branch" "$branch" "s_$kind" "$level" "$ending" "DELETE FROM {t}_kids WHERE id = $k" "DELETE FROM {t} WHERE id = $k RETURNING id") $(rows "$branch" "s_$kind" "$k")" \
          "$expected"
      done
    done
  done
done

for kind in na r c n; do
  for branch in main f; do
    check "no row of s_${kind}_kids is left without its row on $branch" \
      "$(q -c "SET rowbranch.branch = '$branch'" -c "SELECT count(*) FROM s_${kind}_kids k WHERE k.pid IS NOT NULL AND NOT EXISTS (SELECT 1 FROM s_$kind s WHERE s.id = k.pid)")" "0"
  done
done
exit $status
