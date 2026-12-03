#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_exclusion_race" -c "CREATE DATABASE rb_exclusion_race"
export PGDATABASE=rb_exclusion_race
q() { psql -X -q -At "$@" 2>&1; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
setup -c "CREATE EXTENSION pg_rowbranch"
for t in rooms rooms_p; do
  setup -c "CREATE TABLE $t (id int PRIMARY KEY, r int4range, n int, CONSTRAINT ${t}_r EXCLUDE USING gist (r WITH &&) DEFERRABLE INITIALLY DEFERRED)" \
    -c "INSERT INTO $t SELECT k, int4range(k * 10, k * 10 + 5), k FROM generate_series(1, 8) k"
done
setup -c "SELECT rowbranch.enable('rooms')" -c "SELECT rowbranch.create_branch('f')" \
  -c "DROP ROLE IF EXISTS rb_racer" -c "CREATE ROLE rb_racer" -c "GRANT SELECT, INSERT ON rooms, rooms_p TO rb_racer"
for t in rooms rooms_p; do setup -c "ALTER TABLE $t ADD CONSTRAINT ${t}_n EXCLUDE (n WITH =) DEFERRABLE"; done

race() {
  local branch=$1 table=$2 first=$3 end=$4 second=$5 started finished code
  q -c "SET rowbranch.branch = '$branch'" -c "BEGIN" -c "${first//\{t\}/$table}" -c "SELECT pg_sleep(1.5)" -c "$end" >/dev/null &
  sleep 0.4
  started=$(date +%s%N)
  code=$(q -v VERBOSITY=sqlstate -c "SET rowbranch.branch = '$branch'" -c "${second//\{t\}/$table}" | grep -o 'ERROR: *[0-9A-Z]\{5\}' | grep -o '[0-9A-Z]\{5\}$' | tail -1)
  finished=$(date +%s%N)
  wait
  if [ $(((finished - started) / 1000000)) -ge 700 ]; then echo -n "waited "; else echo -n "at once "; fi
  echo "${code:-ok}"
}
both() {
  local name=$1 branch=$2 expected=$3 read=$4
  shift 4
  for table in rooms_p rooms; do
    if [ $table = rooms_p ] && [ $branch != main ]; then continue; fi
    check "$name ($table on $branch)" "$(race "$branch" "$table" "$@") $(q -c "SET rowbranch.branch = '$branch'" -c "SELECT coalesce(string_agg(id::text, ',' ORDER BY id), '') FROM ${table} WHERE $read")" "$expected"
  done
}

for branch in main f; do
  both "INITIALLY IMMEDIATE: a second n = 100 waits for the first and fails" $branch "waited 23P01 100" "n = 100" \
    "INSERT INTO {t} VALUES (100, NULL, 100)" COMMIT "INSERT INTO {t} VALUES (101, NULL, 100)"
  both "INITIALLY DEFERRED: a second overlap waits at COMMIT and fails" $branch "waited 23P01 110" "r && '[1100,1110)'" \
    "INSERT INTO {t} VALUES (110, '[1100,1110)', 110)" COMMIT "INSERT INTO {t} VALUES (111, '[1105,1106)', 111)"
  both "the overlap moved away before COMMIT does not wait" $branch "at once ok 120,121" "r && '[1200,1250)'" \
    "INSERT INTO {t} VALUES (120, '[1200,1210)', 120)" COMMIT \
    "BEGIN; INSERT INTO {t} VALUES (121, '[1205,1206)', 121); UPDATE {t} SET r = '[1220,1221)' WHERE id = 121; COMMIT"
  both "a first session that rolls back lets the second through" $branch "waited ok 131" "n = 130" \
    "INSERT INTO {t} VALUES (130, NULL, 130)" ROLLBACK "INSERT INTO {t} VALUES (131, NULL, 130)"
  both "the first session's COMMIT does not wait for the second" $branch "waited 23P01 140" "r && '[1400,1410)'" \
    "INSERT INTO {t} VALUES (140, '[1400,1410)', 140)" COMMIT "BEGIN; INSERT INTO {t} VALUES (141, '[1405,1406)', 141); SELECT pg_sleep(2); COMMIT"
  both "REPEATABLE READ: a second overlap waits at COMMIT and fails" $branch "waited 23P01 150" "r && '[1500,1510)'" \
    "INSERT INTO {t} VALUES (150, '[1500,1510)', 150)" COMMIT \
    "BEGIN ISOLATION LEVEL REPEATABLE READ; INSERT INTO {t} VALUES (151, '[1505,1506)', 151); COMMIT"
  both "a second session of a role that is not a superuser waits and fails" $branch "waited 23P01 160" "n = 160" \
    "INSERT INTO {t} VALUES (160, NULL, 160)" COMMIT "SET ROLE rb_racer; INSERT INTO {t} VALUES (161, NULL, 160)"
  both "a second session that overlaps nothing does not wait" $branch "at once ok 170,171" "r && '[1700,1750)'" \
    "INSERT INTO {t} VALUES (170, '[1700,1710)', 170)" COMMIT "INSERT INTO {t} VALUES (171, '[1720,1721)', 171)"
done
both "a value whose row another session deletes waits and goes through when it commits" main "waited ok 180" "n = 3" \
  "DELETE FROM {t} WHERE id = 3" COMMIT "INSERT INTO {t} VALUES (180, NULL, 3)"
both "and fails when it rolls back" main "waited 23P01 4" "n = 4" "DELETE FROM {t} WHERE id = 4" ROLLBACK "INSERT INTO {t} VALUES (181, NULL, 4)"
exit $status
