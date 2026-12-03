#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_plain_key_races" -c "CREATE DATABASE rb_plain_key_races"
export PGDATABASE=rb_plain_key_races
q() { psql -X -q -At "$@" 2>&1; }
status=0
check() {
  if [ -n "$3" ] && [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi
}

setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
setup -c "CREATE EXTENSION pg_rowbranch"
for t in shop shop_p; do
  setup -c "CREATE TABLE $t (id int PRIMARY KEY, note text)" \
    -c "INSERT INTO $t SELECT b * 1000 + n * 10 + d, 'p' FROM generate_series(1, 2) b, generate_series(0, 15) n, (VALUES (0), (5)) v(d)" \
    -c "CREATE TABLE ${t}_kids (id int PRIMARY KEY, pid int REFERENCES $t, note text)" \
    -c "INSERT INTO ${t}_kids SELECT b * 1000 + n * 10 + 1, b * 1000 + n * 10 + 5, 'pre' FROM generate_series(1, 2) b, generate_series(0, 15) n" \
    -c "CREATE TABLE ${t}_g (id int PRIMARY KEY, src text, label text GENERATED ALWAYS AS ('l' || src) STORED UNIQUE)" \
    -c "INSERT INTO ${t}_g (id, src) SELECT b * 1000 + d, (b * 1000 + d)::text FROM generate_series(1, 2) b, generate_series(0, 5) d" \
    -c "CREATE TABLE ${t}_g_kids (id int PRIMARY KEY, pid text REFERENCES ${t}_g (label))" \
    -c "CREATE TABLE ${t}_m (id int PRIMARY KEY, note text)" \
    -c "INSERT INTO ${t}_m SELECT b * 1000 + d, 'p' FROM generate_series(1, 2) b, (VALUES (0), (5)) v(d)" \
    -c "CREATE TABLE ${t}_m_ek (id int PRIMARY KEY, pid int REFERENCES ${t}_m)" \
    -c "CREATE TABLE ${t}_m_kids (id int PRIMARY KEY, pid int REFERENCES ${t}_m)"
done
setup -c "SELECT rowbranch.enable('shop')" -c "SELECT rowbranch.enable('shop_g')" -c "SELECT rowbranch.enable('shop_m')" \
  -c "SELECT rowbranch.enable('shop_m_ek')" -c "SELECT rowbranch.create_branch('f')" \
  -c "DROP ROLE IF EXISTS rb_plain_racer" -c "CREATE ROLE rb_plain_racer" \
  -c "GRANT SELECT, INSERT, UPDATE, DELETE ON shop, shop_p, shop_kids, shop_p_kids TO rb_plain_racer" \
  -c "GRANT USAGE ON SCHEMA rowbranch TO rb_plain_racer"
check "shop, shop_g, shop_m and shop_m_ek are enabled, the tables named kids stay plain" \
  "$(q -c "SELECT string_agg(e.user_rel::regclass::text, ',' ORDER BY e.user_rel::regclass::text) FROM rowbranch.enabled e")" \
  "shop,shop_g,shop_m,shop_m_ek"

uptime_ms() { local up; read -r up _ < /proc/uptime; echo $((10#${up/./} * 10)); }

race() {
  local branch=$1 table=$2 first=$3 end=$4 second=$5 started finished code
  q -c "SET rowbranch.branch = '$branch'" -c "BEGIN" -c "${first//\{t\}/$table}" -c "SELECT pg_sleep(1.5)" -c "${end//\{t\}/$table}" >/dev/null &
  sleep 0.4
  started=$(uptime_ms)
  code=$(q -v VERBOSITY=sqlstate -c "SET rowbranch.branch = '$branch'" -c "${second//\{t\}/$table}" | grep -o 'ERROR: *[0-9A-Z]\{5\}' | grep -o '[0-9A-Z]\{5\}$' | tail -1)
  finished=$(uptime_ms)
  wait
  if [ $((finished - started)) -ge 700 ]; then echo -n "waited "; else echo -n "at once "; fi
  echo "${code:-ok}"
}
rows() {
  q -c "SET rowbranch.branch = '$1'" -c "SELECT coalesce(string_agg(id::text, ',' ORDER BY id), '') FROM $2 WHERE id BETWEEN $3 AND $(($3 + 9))" \
    -c "SELECT coalesce(string_agg(id || '>' || pid, ',' ORDER BY id), '') FROM $2_kids WHERE id BETWEEN $3 AND $(($3 + 9))" | paste -sd' '
}
both() {
  local name=$1 branch=$2 expected=$3 block=$4
  shift 4
  for table in shop_p shop; do
    if [ $table = shop_p ] && [ $branch != main ]; then continue; fi
    check "$name ($table on $branch)" "$(race "$branch" "$table" "$@") $(rows "$branch" "$table${SUFFIX:-}" "$block")" "$expected"
  done
}

for branch in main f; do
  B=$([ $branch = main ] && echo 1000 || echo 2000)
  n() { echo $((B + $1)); }
  both "a delete of a row that an uncommitted insert references waits and fails" $branch \
    "waited 23503 $(n 0),$(n 5) $(n 1)>$(n 5),$(n 2)>$(n 0)" $(n 0) \
    "INSERT INTO {t}_kids VALUES ($(n 2), $(n 0), 'first')" COMMIT "DELETE FROM {t} WHERE id = $(n 0)"
  both "an insert that references a row an uncommitted delete removes waits and fails" $branch \
    "waited 23503 $(n 15) $(n 11)>$(n 15)" $(n 10) \
    "DELETE FROM {t} WHERE id = $(n 10)" COMMIT "INSERT INTO {t}_kids VALUES ($(n 12), $(n 10), 'second')"
  both "a delete of a row that an uncommitted update references waits and fails" $branch \
    "waited 23503 $(n 20),$(n 25) $(n 21)>$(n 20)" $(n 20) \
    "UPDATE {t}_kids SET pid = $(n 20) WHERE id = $(n 21)" COMMIT "DELETE FROM {t} WHERE id = $(n 20)"
  both "an update that references a row an uncommitted delete removes waits and fails" $branch \
    "waited 23503 $(n 35) $(n 31)>$(n 35)" $(n 30) \
    "DELETE FROM {t} WHERE id = $(n 30)" COMMIT "UPDATE {t}_kids SET pid = $(n 30) WHERE id = $(n 31)"
  both "a key change of a row that an uncommitted insert references waits and fails" $branch \
    "waited 23503 $(n 40),$(n 45) $(n 41)>$(n 45),$(n 42)>$(n 40)" $(n 40) \
    "INSERT INTO {t}_kids VALUES ($(n 42), $(n 40), 'first')" COMMIT "UPDATE {t} SET id = $(n 49) WHERE id = $(n 40)"
  both "an insert that references a row an uncommitted key change moves waits and fails" $branch \
    "waited 23503 $(n 55),$(n 59) $(n 51)>$(n 55)" $(n 50) \
    "UPDATE {t} SET id = $(n 59) WHERE id = $(n 50)" COMMIT "INSERT INTO {t}_kids VALUES ($(n 52), $(n 50), 'second')"
  both "a delete that rolls back lets the insert through after the wait" $branch \
    "waited ok $(n 60),$(n 65) $(n 61)>$(n 65),$(n 62)>$(n 60)" $(n 60) \
    "DELETE FROM {t} WHERE id = $(n 60)" ROLLBACK "INSERT INTO {t}_kids VALUES ($(n 62), $(n 60), 'second')"
  both "an insert that rolls back lets the delete through after the wait" $branch \
    "waited ok $(n 75) $(n 71)>$(n 75)" $(n 70) \
    "INSERT INTO {t}_kids VALUES ($(n 72), $(n 70), 'first')" ROLLBACK "DELETE FROM {t} WHERE id = $(n 70)"
  both "the first session writes the row it referenced while the delete waits" $branch \
    "waited 23503 $(n 80),$(n 85) $(n 81)>$(n 85),$(n 82)>$(n 80)" $(n 80) \
    "INSERT INTO {t}_kids VALUES ($(n 82), $(n 80), 'first')" "UPDATE {t} SET note = 'kept' WHERE id = $(n 80); COMMIT" \
    "DELETE FROM {t} WHERE id = $(n 80)"
  both "two inserts that reference one row do not wait for each other" $branch \
    "at once ok $(n 90),$(n 95) $(n 91)>$(n 95),$(n 92)>$(n 90),$(n 93)>$(n 90)" $(n 90) \
    "INSERT INTO {t}_kids VALUES ($(n 92), $(n 90), 'first')" COMMIT "INSERT INTO {t}_kids VALUES ($(n 93), $(n 90), 'second')"
  both "an insert that references another row than the one being deleted does not wait" $branch \
    "at once ok $(n 100),$(n 105) $(n 101)>$(n 105),$(n 103)>$(n 105)" $(n 100) \
    "DELETE FROM {t} WHERE id = $(n 140)" ROLLBACK "INSERT INTO {t}_kids VALUES ($(n 103), $(n 105), 'second')"
  both "a delete by a role that is not a superuser waits and fails" $branch \
    "waited 23503 $(n 110),$(n 115) $(n 111)>$(n 115),$(n 112)>$(n 110)" $(n 110) \
    "SET ROLE rb_plain_racer; INSERT INTO {t}_kids VALUES ($(n 112), $(n 110), 'first')" COMMIT \
    "SET ROLE rb_plain_racer; DELETE FROM {t} WHERE id = $(n 110)"
  both "an insert by a role that is not a superuser waits and fails" $branch \
    "waited 23503 $(n 125) $(n 121)>$(n 125)" $(n 120) \
    "SET ROLE rb_plain_racer; DELETE FROM {t} WHERE id = $(n 120)" COMMIT \
    "SET ROLE rb_plain_racer; INSERT INTO {t}_kids VALUES ($(n 122), $(n 120), 'second')"
  both "the first session writes the row it referenced while a key change waits" $branch \
    "waited 23503 $(n 150),$(n 155) $(n 151)>$(n 155),$(n 152)>$(n 150)" $(n 150) \
    "INSERT INTO {t}_kids VALUES ($(n 152), $(n 150), 'first')" "UPDATE {t} SET note = 'kept' WHERE id = $(n 150); COMMIT" \
    "UPDATE {t} SET id = $(n 159) WHERE id = $(n 150)"
  SUFFIX=_g
  both "a change of a referenced generated column waits for an uncommitted insert and fails" $branch \
    "waited 23503 $(n 0),$(n 1),$(n 2),$(n 3),$(n 4),$(n 5) $(n 1)>l$(n 1)" $(n 0) \
    "INSERT INTO {t}_g_kids VALUES ($(n 1), 'l$(n 1)')" COMMIT "UPDATE {t}_g SET src = 'x' WHERE id = $(n 1)"
  both "an insert that references a generated value an uncommitted update changes waits and fails" $branch \
    "waited 23503 $(n 0),$(n 1),$(n 2),$(n 3),$(n 4),$(n 5) $(n 1)>l$(n 1)" $(n 0) \
    "UPDATE {t}_g SET src = 'y' WHERE id = $(n 2)" COMMIT "INSERT INTO {t}_g_kids VALUES ($(n 3), 'l$(n 2)')"
  SUFFIX=_m
  both "with an enabled table that references it too, the first session writes the row it referenced while a key change waits" $branch \
    "waited 23503 $(n 0),$(n 5) $(n 1)>$(n 0)" $(n 0) \
    "INSERT INTO {t}_m_kids VALUES ($(n 1), $(n 0))" "UPDATE {t}_m SET note = 'kept' WHERE id = $(n 0); COMMIT" \
    "UPDATE {t}_m SET id = $(n 9) WHERE id = $(n 0)"
  SUFFIX=
done

q -c "BEGIN" -c "DELETE FROM shop WHERE id = 1130" -c "SELECT pg_sleep(1.5)" -c "ROLLBACK" >/dev/null &
sleep 0.4
started=$(uptime_ms)
deleted=$(q -c "SET rowbranch.branch = 'f'" -c "BEGIN" -c "DELETE FROM shop WHERE id = 1130 RETURNING id" -c "ROLLBACK")
finished=$(uptime_ms)
wait
check "a delete on f does not wait for an uncommitted delete of the same row on main" \
  "$([ $((finished - started)) -ge 700 ] && echo waited || echo at once) $deleted" "at once 1130"
check "no row of shop_kids is left without its row on main" \
  "$(q -c "SELECT count(*) FROM shop_kids k WHERE NOT EXISTS (SELECT 1 FROM shop s WHERE s.id = k.pid)")" "0"
check "no row of shop_kids is left without its row on f" \
  "$(q -c "SET rowbranch.branch = 'f'" -c "SELECT count(*) FROM shop_kids k WHERE NOT EXISTS (SELECT 1 FROM shop s WHERE s.id = k.pid)")" "0"
exit $status
