#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/../../.."
make -s install >/dev/null
D=.burn/typed_literals
pg_ctl -D $D -m immediate stop >/dev/null 2>&1
rm -rf $D
initdb -D $D -A trust -U postgres --no-sync >/dev/null
printf "port = %s\nunix_socket_directories = ''\nlisten_addresses = '127.0.0.1'\n" "$PGPORT" >> $D/postgresql.conf
cat rowbranch.conf >> $D/postgresql.conf
pg_ctl -D $D -l $D.log -w start >/dev/null
P="psql -X -q -A -t -h 127.0.0.1 -p $PGPORT -U postgres -d postgres"
run() { $P -c "SET rowbranch.branch = '$1'" -c "\set VERBOSITY sqlstate" -c "$2" 2>&1 | sed 's/lit_[fm]/lit/g' | sort; }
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
  for pair in "f lit_f" "main lit_m"; do
    set -- $pair
    report "$1" "$sql" "$(run main "${sql//\{t\}/$2}")" "$(run "$1" "${sql//\{t\}/lit}")"
  done
}
raced() {
  local branch=$1 table=$2 first=$3 second=$4 key=$5 out
  $P -c "SET rowbranch.branch = '$branch'" -c "BEGIN" -c "$first" -c "SELECT pg_sleep(1.5)" -c "COMMIT" >/dev/null 2>&1 &
  sleep 0.5
  out=$(run "$branch" "$second")
  wait
  echo "returned [$out] afterwards [$(run "$branch" "SELECT id, d, num FROM $table WHERE id IN ($key, $key + 100) ORDER BY id")]"
}
race() {
  local first_shape=$2 second_shape=$3 first second
  for case in "f lit_f $1" "f lit_f $(($1 + 10))" "main lit_m $1"; do
    set -- $case
    first=${first_shape//\{k\}/$3}
    second=${second_shape//\{k\}/$3}
    report "$1, key $3" "$first then $second" \
      "$(raced main "$2" "${first//\{t\}/$2}" "${second//\{t\}/$2}" "$3")" \
      "$(raced "$1" lit "${first//\{t\}/lit}" "${second//\{t\}/lit}" "$3")"
  done
}
plan() {
  local shape
  shape=$(run f "EXPLAIN (COSTS OFF) $2" | grep -o -m 1 -E "^(Insert on|Update on|Delete on|Merge on) [a-z_]+" | sed 's/_[0-9]*$//')
  if [ "$shape" == "$1" ]; then echo "plan $1: $2"; else failures=$((failures + 1)); echo "PLAN '$shape', expected '$1': $2"; fi
}

setup="CREATE TABLE {t} (id int PRIMARY KEY, d date, r int4range, num numeric(6,2), n int, s small, v short, c char(3), p pair,
  ok boolean, t text);
INSERT INTO {t} SELECT k, DATE '2026-01-01' + k, int4range(k, k + 3), k + 0.25, k, k, 'v' || k, 'abc', ROW('p', k)::pair, true, 'row ' || k
  FROM generate_series(1, 60) k;"
$P -c "CREATE EXTENSION pg_rowbranch" \
  -c "CREATE TYPE pair AS (t text, n int)" -c "CREATE DOMAIN short AS varchar(5)" -c "CREATE DOMAIN small AS int CHECK (VALUE < 1000)" \
  -c "${setup//\{t\}/lit}" -c "${setup//\{t\}/lit_f}" -c "${setup//\{t\}/lit_m}" \
  -c "SELECT rowbranch.enable('lit')" -c "SELECT rowbranch.create_branch('f')" >/dev/null
own="UPDATE {t} SET t = 'own ' || id WHERE id BETWEEN 11 AND 20 OR id BETWEEN 41 AND 60;"
run f "${own//\{t\}/lit}" >/dev/null
run main "${own//\{t\}/lit_f}" >/dev/null

compare "UPDATE {t} SET id = id + 100, d = '2027-02-03', r = '[5,12)' WHERE id IN (1, 11) RETURNING id, d, r;"
compare "UPDATE {t} SET id = id + 100, num = '1.005', d = d + 1 WHERE id IN (2, 12) RETURNING id, num, d;"
compare "UPDATE {t} SET id = 104, s = '5000' WHERE id = 4 RETURNING id, s;"
compare "UPDATE {t} SET id = 105, v = 'too long' WHERE id = 5 RETURNING id, v;"
compare "UPDATE {t} SET id = id + 100, p = ROW('a', 1) WHERE id IN (8, 18) RETURNING id, p;"
compare "UPDATE {t} x SET id = x.id + 100, t = x::text, ok = 'off' WHERE x.id IN (22, 13) RETURNING x.id, x.t, x.ok;"
compare "DO \$\$ DECLARE k int := 23; BEGIN UPDATE {t} SET id = k + 100, d = '2027-04-05', s = '7' WHERE id = k; END \$\$;
SELECT id, d, s FROM {t} WHERE id IN (23, 123);"
compare "SELECT to_jsonb(x) FROM {t} x ORDER BY id;"

race 31 "UPDATE {t} SET num = num + 1000 WHERE id = {k};" "UPDATE {t} SET id = id + 100, d = '2027-07-08' WHERE id = {k} RETURNING id, d, num;"

plan "Insert on lit" "UPDATE lit SET id = id + 100, d = '2027-02-03', r = '[5,12)' WHERE id = 30 RETURNING id;"

echo "differences: $failures"
pg_ctl -D $D -m fast stop >/dev/null
[ "$failures" -eq 0 ]
