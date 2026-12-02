#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_plain_side_snapshot" -c "CREATE DATABASE rb_plain_side_snapshot"
export PGDATABASE=rb_plain_side_snapshot
q() { psql -X -q -At "$@" 2>&1; }
status=0
check() {
  if [ -n "$3" ] && [ "$2" = "$3" ] && [[ "$3" != *rror* ]]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi
}

setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
setup -c "CREATE EXTENSION pg_rowbranch"
for t in shop shop_p; do
  setup -c "CREATE TABLE $t (id int PRIMARY KEY, note text)" \
    -c "INSERT INTO $t SELECT v * 10000 + b * 1000 + n * 10 + d, 'p' FROM generate_series(0, 5) v, generate_series(1, 2) b, generate_series(0, 5) n, (VALUES (0), (5)) x(d)" \
    -c "CREATE TABLE ${t}_kids (id int PRIMARY KEY, pid int REFERENCES $t, note text)" \
    -c "INSERT INTO ${t}_kids SELECT v * 10000 + b * 1000 + n * 10 + 1, v * 10000 + b * 1000 + n * 10 + 5, 'pre' FROM generate_series(0, 5) v, generate_series(1, 2) b, generate_series(2, 3) n"
  setup -c "CREATE TABLE ${t/shop/w} (\"Shop Id\" int, code text COLLATE \"C\", arr int[], PRIMARY KEY (\"Shop Id\", code), UNIQUE (arr))" \
    -c "INSERT INTO ${t/shop/w} SELECT k, 'c' || k, ARRAY[k, k + 1] FROM generate_series(1, 20) k" \
    -c "CREATE TABLE ${t/shop/w}_kids (id int PRIMARY KEY, \"Pid\" int, \"Code\" text, arr int[],
          FOREIGN KEY (\"Pid\", \"Code\") REFERENCES ${t/shop/w} MATCH FULL, FOREIGN KEY (arr) REFERENCES ${t/shop/w} (arr))"
done
setup -c "SELECT rowbranch.enable('shop')" -c "SELECT rowbranch.enable('w')" -c "SELECT rowbranch.create_branch('f')"
check "shop and w are enabled, shop_kids and w_kids stay plain tables" \
  "$(q -c "SELECT string_agg(e.user_rel::regclass::text, ',' ORDER BY e.user_rel::regclass::text) FROM rowbranch.enabled e")" "shop,w"

uptime_ms() { local up; read -r up _ < /proc/uptime; echo $((10#${up/./} * 10)); }

race() {
  local branch=$1 table=$2 first_level=$3 second_level=$4 early=$5 first=$6 second=$7 started finished code returned
  local hold="SELECT pg_sleep(1.5)" pause=0.4 snapshot="SELECT count(*) FROM $table WHERE false"
  if [ "$early" = yes ]; then hold="SELECT 1"; pause=0.8; fi
  if [ "$early" = yes ]; then
    started=$(uptime_ms)
    q -c "SET rowbranch.branch = '$branch'" -c "SELECT pg_sleep(0.4)" -c "BEGIN ISOLATION LEVEL $first_level" -c "${first//\{t\}/$table}" \
      -c "$hold" -c "COMMIT" >/dev/null &
  else
    q -c "SET rowbranch.branch = '$branch'" -c "BEGIN ISOLATION LEVEL $first_level" -c "${first//\{t\}/$table}" -c "$hold" -c "COMMIT" >/dev/null &
    sleep $pause
    started=$(uptime_ms)
  fi
  returned=$(q -v VERBOSITY=sqlstate -c "SET rowbranch.branch = '$branch'" -c "BEGIN ISOLATION LEVEL $second_level" -c "$snapshot" \
    -c "$([ "$early" = yes ] && echo "SELECT pg_sleep($pause)" || echo "SELECT 1")" -c "${second//\{t\}/$table}" -c "COMMIT")
  finished=$(uptime_ms)
  wait
  code=$(echo "$returned" | grep -o 'ERROR: *[0-9A-Z]\{5\}' | grep -o '[0-9A-Z]\{5\}$' | tail -1)
  if [ "$early" != yes ] && [ $((finished - started)) -ge 700 ]; then echo -n "waited "; else echo -n "at once "; fi
  echo -n "${code:-ok}"
  if [ -z "$code" ]; then echo -n " returned $(echo "$returned" | grep -v '^\(0\|1\|\)$' | paste -sd,)"; fi
  echo
}
rows() {
  q -c "SET rowbranch.branch = '$1'" -c "SELECT coalesce(string_agg(id::text, ',' ORDER BY id), '') FROM $2 WHERE id BETWEEN $3 AND $(($3 + 9))" \
    -c "SELECT coalesce(string_agg(id || '>' || pid, ',' ORDER BY id), '') FROM $2_kids WHERE id BETWEEN $3 AND $(($3 + 9))" | paste -sd' '
}
pairs() {
  local setting=$1 variant=$2 first_level=$3 second_level=$4 early=$5 branch B n firsts seconds i first second
  for branch in main f; do
    B=$((variant * 10000 + $([ $branch = main ] && echo 1000 || echo 2000)))
    firsts=("INSERT INTO {t}_kids VALUES ($((B + 1)), $B, 'first')"
            "DELETE FROM {t} WHERE id = $((B + 10))"
            "UPDATE {t}_kids SET pid = $((B + 20)) WHERE id = $((B + 21))"
            "DELETE FROM {t} WHERE id = $((B + 30))"
            "INSERT INTO {t}_kids VALUES ($((B + 41)), $((B + 40)), 'first')"
            "UPDATE {t} SET id = $((B + 59)) WHERE id = $((B + 50))")
    seconds=("DELETE FROM {t} WHERE id = $B RETURNING id"
             "INSERT INTO {t}_kids VALUES ($((B + 11)), $((B + 10)), 'second') RETURNING id"
             "DELETE FROM {t} WHERE id = $((B + 20)) RETURNING id"
             "UPDATE {t}_kids SET pid = $((B + 30)) WHERE id = $((B + 31)) RETURNING id"
             "UPDATE {t} SET id = $((B + 49)) WHERE id = $((B + 40)) RETURNING id"
             "INSERT INTO {t}_kids VALUES ($((B + 51)), $((B + 50)), 'second') RETURNING id")
    for i in 0 1 2 3 4 5; do
      first=${firsts[$i]}
      second=${seconds[$i]}
      check "$setting, first \`${first//\{t\}/shop}\`, then \`${second//\{t\}/shop}\` on $branch: as on plain tables" \
        "$(race "$branch" shop "$first_level" "$second_level" "$early" "$first" "$second") $(rows "$branch" shop $((B + i * 10)))" \
        "$(race main shop_p "$first_level" "$second_level" "$early" "$first" "$second") $(rows main shop_p $((B + i * 10)))"
    done
  done
}

pairs "second session at REPEATABLE READ" 0 "READ COMMITTED" "REPEATABLE READ" no
pairs "second session at SERIALIZABLE" 1 "READ COMMITTED" "SERIALIZABLE" no
pairs "first session at REPEATABLE READ" 2 "REPEATABLE READ" "READ COMMITTED" no
pairs "both sessions at REPEATABLE READ" 3 "REPEATABLE READ" "REPEATABLE READ" no
pairs "second session at REPEATABLE READ, its snapshot taken before the first session began and its statement after the first committed" 4 \
  "READ COMMITTED" "REPEATABLE READ" yes
pairs "second session at SERIALIZABLE, its snapshot taken before the first session began and its statement after the first committed" 5 \
  "READ COMMITTED" "SERIALIZABLE" yes

for branch in main f; do
  for statement in "INSERT INTO {t}_kids VALUES (1, 1, 'c1', ARRAY[1, 2]), (2, 2, 'c2', NULL), (3, NULL, NULL, ARRAY[3, 4])" \
                   "INSERT INTO {t}_kids VALUES (4, 4, 'c5', NULL)" "INSERT INTO {t}_kids VALUES (5, NULL, NULL, ARRAY[5, 5])" \
                   "INSERT INTO {t}_kids VALUES (1, 1, 'c1', NULL); UPDATE {t}_kids SET \"Pid\" = 9, \"Code\" = 'c9' WHERE id = 1"; do
    check "two keys of a plain table, one of two quoted columns with MATCH FULL and one on an array, \`${statement//\{t\}/w}\` at REPEATABLE READ on $branch" \
      "$(q -v VERBOSITY=sqlstate -c "SET rowbranch.branch = '$branch'" -c "BEGIN ISOLATION LEVEL REPEATABLE READ" -c "${statement//\{t\}/w}" \
           -c "SELECT string_agg(id || ':' || coalesce(\"Pid\"::text, '-'), ',' ORDER BY id) FROM w_kids" -c "ROLLBACK" | paste -sd' ')" \
      "$(q -v VERBOSITY=sqlstate -c "BEGIN ISOLATION LEVEL REPEATABLE READ" -c "${statement//\{t\}/w_p}" \
           -c "SELECT string_agg(id || ':' || coalesce(\"Pid\"::text, '-'), ',' ORDER BY id) FROM w_p_kids" -c "ROLLBACK" | paste -sd' ')"
  done
done

for branch in main f; do
  check "no row of shop_kids is left without its row on $branch" \
    "$(q -c "SET rowbranch.branch = '$branch'" -c "SELECT count(*) FROM shop_kids k WHERE NOT EXISTS (SELECT 1 FROM shop s WHERE s.id = k.pid)")" "0"
done
exit $status
