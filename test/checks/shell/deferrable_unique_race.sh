#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_deferrable_race" -c "CREATE DATABASE rb_deferrable_race"
export PGDATABASE=rb_deferrable_race
q() { psql -X -q -At "$@" 2>&1; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
setup -c "CREATE EXTENSION pg_rowbranch"
for t in seats seats_p; do
  setup -c "CREATE TABLE $t (id int PRIMARY KEY, pos int NOT NULL, a int, b int, who text)" \
    -c "INSERT INTO $t SELECT k, k, k, NULL, 'w' || k FROM generate_series(1, 8) k"
done
setup -c "SELECT rowbranch.enable('seats')" -c "SELECT rowbranch.create_branch('f')" \
  -c "DROP ROLE IF EXISTS racer" -c "CREATE ROLE racer" -c "GRANT SELECT, INSERT ON seats, seats_p TO racer"
for t in seats seats_p; do
  setup -c "ALTER TABLE $t ADD CONSTRAINT ${t}_pos_key UNIQUE (pos) DEFERRABLE INITIALLY DEFERRED" \
    -c "ALTER TABLE $t ADD CONSTRAINT ${t}_ab_key UNIQUE NULLS NOT DISTINCT (a, b) DEFERRABLE" \
    -c "ALTER TABLE $t ADD CONSTRAINT ${t}_who_key UNIQUE (who) DEFERRABLE"
done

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
  for table in seats_p seats; do
    if [ $table = seats_p ] && [ $branch != main ]; then continue; fi
    check "$name ($table on $branch)" "$(race "$branch" "$table" "$@") $(q -c "SET rowbranch.branch = '$branch'" -c "${read//\{t\}/$table}")" "$expected"
  done
}

both "NULLS NOT DISTINCT: a second (70, NULL) waits for the first and fails" main "waited 23505 1" \
  "SELECT count(*) FROM {t} WHERE a = 70 AND b IS NULL" "INSERT INTO {t} VALUES (20, 20, 70, NULL)" COMMIT "INSERT INTO {t} VALUES (21, 21, 70, NULL)"
both "NULLS NOT DISTINCT: a second (70, NULL) waits for the first and fails" f "waited 23505 1" \
  "SELECT count(*) FROM {t} WHERE a = 70 AND b IS NULL" "INSERT INTO {t} VALUES (20, 20, 70, NULL)" COMMIT "INSERT INTO {t} VALUES (21, 21, 70, NULL)"
both "a second (90, NULL) waits and goes through when the first rolls back" main "waited ok 23" \
  "SELECT string_agg(id::text, ',') FROM {t} WHERE a = 90" "INSERT INTO {t} VALUES (22, 22, 90, NULL)" ROLLBACK "INSERT INTO {t} VALUES (23, 23, 90, NULL)"
both "REPEATABLE READ: a second pos waits for the first and fails at COMMIT" main "waited 23505 24" \
  "SELECT string_agg(id::text, ',') FROM {t} WHERE pos = 2400" "INSERT INTO {t} VALUES (24, 2400, 24, 24)" COMMIT \
  "BEGIN ISOLATION LEVEL REPEATABLE READ; INSERT INTO {t} VALUES (25, 2400, 25, 25); COMMIT"
both "REPEATABLE READ: the same on a branch" f "waited 23505 24" \
  "SELECT string_agg(id::text, ',') FROM {t} WHERE pos = 2400" "INSERT INTO {t} VALUES (24, 2400, 24, 24)" COMMIT \
  "BEGIN ISOLATION LEVEL REPEATABLE READ; INSERT INTO {t} VALUES (25, 2400, 25, 25); COMMIT"
both "a value whose row another session deletes waits and goes through when it commits" main "waited ok 26" \
  "SELECT string_agg(id::text, ',') FROM {t} WHERE who = 'w3'" "DELETE FROM {t} WHERE id = 3" COMMIT "INSERT INTO {t} VALUES (26, 26, 26, 26, 'w3')"
both "and fails when it rolls back" main "waited 23505 4" \
  "SELECT string_agg(id::text, ',') FROM {t} WHERE who = 'w4'" "DELETE FROM {t} WHERE id = 4" ROLLBACK "INSERT INTO {t} VALUES (27, 27, 27, 27, 'w4')"
both "a second session of a role that is not a superuser waits and fails" main "waited 23505 31" \
  "SELECT string_agg(id::text, ',') FROM {t} WHERE who = 'r31'" "INSERT INTO {t} VALUES (31, 31, 31, 31, 'r31')" COMMIT \
  "SET ROLE racer; INSERT INTO {t} VALUES (30, 30, 30, 30, 'r31')"
both "a second session whose value nobody else writes does not wait" f "at once ok 28" \
  "SELECT string_agg(id::text, ',') FROM {t} WHERE who = 'x28'" "INSERT INTO {t} VALUES (29, 29, 29, 29, 'x29')" COMMIT "INSERT INTO {t} VALUES (28, 28, 28, 28, 'x28')"
exit $status
