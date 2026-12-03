#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_locks_through_view" -c "DROP ROLE IF EXISTS rb_view_locker" \
  -c "CREATE DATABASE rb_locks_through_view" -c "CREATE ROLE rb_view_locker" >/dev/null
export PGDATABASE=rb_locks_through_view
q() { psql -X -q -At -F' ' -v VERBOSITY=sqlstate "$@" 2>&1; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

views() {
  echo "CREATE VIEW $1_view AS SELECT id, qty, note FROM $1;
CREATE VIEW $1_vv AS SELECT * FROM $1_view;
CREATE VIEW $1_sb WITH (security_barrier) AS SELECT id, qty, note FROM $1 WHERE id % 2 = 0;
CREATE VIEW $1_join AS SELECT s.id, s.qty, o.x FROM $1 s JOIN other o ON o.id = s.id;
CREATE VIEW $1_left AS SELECT o.id, s.qty FROM other o LEFT JOIN $1 s ON s.id = o.id;
CREATE VIEW $1_agg AS SELECT qty, count(*) FROM $1 GROUP BY qty;
CREATE VIEW $1_limit AS SELECT id, qty FROM $1 ORDER BY id LIMIT 3;
CREATE VIEW $1_union AS SELECT id FROM $1 UNION ALL SELECT id FROM other;"
}
q -c "CREATE EXTENSION pg_rowbranch" -c "CREATE TABLE other (id int PRIMARY KEY, x text)" \
  -c "INSERT INTO other SELECT k, 'x' FROM generate_series(1, 900) k" >/dev/null
for t in shop twin; do
  q -c "CREATE TABLE $t (id int PRIMARY KEY, qty int, note text)" -c "INSERT INTO $t SELECT k, 5, 'n' FROM generate_series(1, 900) k" >/dev/null
done
q -c "$(views shop)" -c "SELECT rowbranch.enable('shop')" -c "SELECT rowbranch.create_branch('f')" \
  -c "SET rowbranch.branch = 'f'" -c "UPDATE shop SET qty = qty WHERE id > 600" >/dev/null
q -c "$(views twin)" -c "CREATE VIEW shop_after AS SELECT id, qty * 2 AS dbl, note FROM shop WHERE qty > 0" \
  -c "CREATE VIEW twin_after AS SELECT id, qty * 2 AS dbl, note FROM twin WHERE qty > 0" >/dev/null

race() {
  local branch=$1 first=$2 second=$3 key=$4 t=$5 out
  q -c "SET rowbranch.branch = '$branch'" -c "BEGIN" -c "${first//\{t\}/$t}" -c "SELECT pg_sleep(1)" -c "COMMIT" >/dev/null &
  sleep 0.4
  out=$(q -c "SET rowbranch.branch = '$branch'" -c "${second//\{t\}/$t}" | tr '\n' ' ')
  wait
  echo "$out| $(q -c "SET rowbranch.branch = '$branch'" -c "SELECT qty || note FROM $t WHERE id = $key")"
}

key=0
compare() {
  local first=$1 second=$2 base branch kind
  key=$((key + 1))
  for group in "main 0 a row of main" "f 300 a row f inherits" "f 600 a row f wrote"; do
    read -r branch base kind <<<"$group"
    local k=$((base + key)) f s
    f=${first//\{k\}/$k}
    s=${second//\{k\}/$k}
    check "$kind: ${s//\{t\}/shop}" "$(race "$branch" "$f" "$s" "$k" shop)" "$(race main "$f" "$s" "$k" twin)"
  done
}

held="UPDATE {t} SET qty = qty + 2, note = note || 'A' WHERE id = {k}"
for clause in "FOR UPDATE" "FOR NO KEY UPDATE" "FOR SHARE" "FOR UPDATE NOWAIT" "FOR SHARE NOWAIT" "FOR UPDATE SKIP LOCKED" \
              "FOR KEY SHARE" "FOR KEY SHARE SKIP LOCKED"; do
  compare "$held" "SELECT id, qty FROM {t}_view WHERE id = {k} $clause"
  compare "$held" "SELECT id, dbl FROM {t}_after WHERE id = {k} $clause"
done
for view in vv sb join limit union; do
  compare "$held" "SELECT * FROM {t}_$view WHERE id = {k} FOR UPDATE"
  compare "$held" "SELECT * FROM {t}_$view WHERE id = {k} FOR UPDATE NOWAIT"
done
compare "$held" "SELECT * FROM {t}_view WHERE id IN ({k}, {k} + 1) ORDER BY id FOR UPDATE SKIP LOCKED"
compare "$held" "SELECT v.id, v.qty FROM {t}_view v JOIN other o ON o.id = v.id WHERE v.id = {k} FOR UPDATE OF v"
compare "$held" "SELECT v.id, v.qty FROM {t}_view v JOIN other o ON o.id = v.id WHERE v.id = {k} FOR UPDATE OF o"
compare "$held" "SELECT v.id, v.qty FROM {t}_view v JOIN other o ON o.id = v.id WHERE v.id = {k} FOR UPDATE OF v NOWAIT"
compare "$held" "SELECT s.id FROM (SELECT id FROM {t}_vv WHERE id = {k} FOR UPDATE) s"
compare "$held" "WITH c AS (SELECT id FROM {t}_view WHERE id = {k} FOR UPDATE) SELECT id FROM c"
compare "$held" "SELECT * FROM {t}_view WHERE id + 1 = {k} + 1 FOR UPDATE"
compare "$held" "SELECT * FROM {t}_view WHERE id = {k} AND random() >= 0 FOR UPDATE"
compare "UPDATE other SET x = x || 'A' WHERE id = {k}" "SELECT * FROM {t}_join WHERE id = {k} FOR UPDATE NOWAIT"
compare "UPDATE other SET x = x || 'A' WHERE id = {k}" "SELECT id, qty FROM {t}_join WHERE id = {k} FOR UPDATE"
compare "$held" "SELECT * FROM {t}_left WHERE id = {k} FOR UPDATE"
compare "$held" "SELECT * FROM {t}_agg FOR UPDATE"

for s in "SELECT o.id, t.qty FROM other o LEFT JOIN {t} t ON t.id = o.id WHERE t.id = 3 FOR UPDATE" \
         "SELECT o.id, t.qty FROM other o LEFT JOIN {t} t ON t.id = o.id WHERE o.id = 3 FOR UPDATE" \
         "SELECT o.id, t.qty FROM other o LEFT JOIN {t} t ON t.id = o.id WHERE o.id = 3 FOR UPDATE OF o" \
         "SELECT o.id, v.qty FROM other o LEFT JOIN {t}_view v ON v.id = o.id WHERE v.qty > 0 AND o.id = 3 FOR UPDATE" \
         "SELECT o.id, v.qty FROM other o LEFT JOIN {t}_view v ON v.id = o.id WHERE o.id = 3 FOR UPDATE" \
         "SELECT o.id, v.qty FROM other o LEFT JOIN (SELECT * FROM {t}) v ON v.id = o.id WHERE o.id = 3 FOR UPDATE" \
         "SELECT p.id, t.qty FROM other p JOIN (other o LEFT JOIN {t} t ON t.id = o.id) ON t.id = p.id WHERE p.id = 3 FOR UPDATE"; do
  check "an outer join answers as on a plain table: ${s//\{t\}/shop}" "$(q -c "${s//\{t\}/shop}" | tr '\n' ' ')" "$(q -c "${s//\{t\}/twin}" | tr '\n' ' ')"
done

check "a lock through a view leaves a row its WHERE excludes unlocked" \
  "$(race main "${held//\{k\}/290}" "SELECT id FROM {t}_view WHERE id = 291 FOR UPDATE NOWAIT" 290 shop)" "291 | 7nA"
check "and a row outside a view with LIMIT" \
  "$(race main "${held//\{k\}/292}" "SELECT id FROM {t}_limit FOR UPDATE NOWAIT" 292 shop)" "1 2 3 | 7nA"

q -c "GRANT SELECT, UPDATE ON shop_view, twin_view, shop_vv, twin_vv TO rb_view_locker" -c "GRANT SELECT ON shop_sb, twin_sb TO rb_view_locker" \
  -c "GRANT USAGE ON SCHEMA rowbranch TO rb_view_locker" \
  -c "CREATE FUNCTION seen(int) RETURNS boolean LANGUAGE plpgsql COST 0.0001 AS \$\$ BEGIN RAISE NOTICE 'saw %', \$1; RETURN true; END \$\$" >/dev/null
for t in shop twin; do
  locker="SET SESSION AUTHORIZATION rb_view_locker"
  check "a role with UPDATE on the view only locks through it ($t)" \
    "$(q -c "$locker" -c "SELECT id FROM ${t}_vv WHERE id = 30 FOR UPDATE")" "30"
  check "and a role without UPDATE on the view may not ($t)" \
    "$(q -c "$locker" -c "SELECT id FROM ${t}_sb WHERE id = 30 FOR UPDATE" | tail -1)" "ERROR:  42501"
done
leaks() { q -c "SET client_min_messages = notice" -c "SELECT id FROM $1_sb WHERE seen(id) AND id < 5 FOR UPDATE" | sort | tr '\n' ' '; }
check "a security_barrier view runs a leaky function only on the rows it shows" "$(leaks shop)" "$(leaks twin)"
exit $status
