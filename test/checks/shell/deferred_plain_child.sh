#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/../../.."
make -s install >/dev/null
mkdir -p .burn
D=$(mktemp -d "$PWD/.burn/deferred_plain_child_XXXXXX")
initdb -D $D -A trust -U postgres --no-sync >/dev/null || exit 1
printf "port = %s\nunix_socket_directories = ''\nlisten_addresses = '127.0.0.1'\nmax_connections = 40\n" "$PGPORT" >> $D/postgresql.conf
cat rowbranch.conf >> $D/postgresql.conf
pg_ctl -D $D -l $D.log -w start >/dev/null || { echo "FAIL the server did not start"; exit 1; }
trap 'pg_ctl -D $D -m fast stop >/dev/null' EXIT
export PGHOST=127.0.0.1 PGPORT PGUSER=postgres PGDATABASE=postgres
q() { psql -X -q -At -v VERBOSITY=sqlstate "$@" 2>&1 | sed -e 's/^psql:[^ ]* //'; }
status=0
check() {
  if [ -n "$3" ] && [ "$2" = "$3" ] && [[ "$3" != *rror:* || "$4" = errors ]]; then echo "ok   $1: $3" | paste -sd' '
  else echo "FAIL $1: expected [$3], got [$2]" | paste -sd' '; status=1; fi
}
setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }

setup -c "CREATE EXTENSION pg_rowbranch"
for t in s p; do
  setup -c "CREATE TABLE $t (id int PRIMARY KEY, qty int)" -c "INSERT INTO $t SELECT k, 5 FROM generate_series(1, 300) k" \
    -c "CREATE TABLE ${t}_kids (id int PRIMARY KEY, pid int REFERENCES $t DEFERRABLE INITIALLY DEFERRED)" \
    -c "INSERT INTO ${t}_kids SELECT k, k FROM generate_series(1, 300) k" \
    -c "CREATE TABLE ${t}_late (id int PRIMARY KEY, pid int CONSTRAINT ${t}_late_key REFERENCES $t DEFERRABLE INITIALLY IMMEDIATE)" \
    -c "INSERT INTO ${t}_late SELECT k, k FROM generate_series(24, 39) k" \
    -c "CREATE TABLE ${t}_strict (id int PRIMARY KEY, pid int REFERENCES $t ON DELETE RESTRICT DEFERRABLE INITIALLY DEFERRED)" \
    -c "INSERT INTO ${t}_strict SELECT k, k FROM generate_series(291, 300) k"
done
setup -c "CREATE TABLE s_more (id int PRIMARY KEY, pid int CONSTRAINT s_more_key REFERENCES s DEFERRABLE INITIALLY DEFERRED)" \
  -c "INSERT INTO s_more SELECT k, k FROM generate_series(70, 79) k"
setup -c "SELECT rowbranch.enable('s')"
check "s is enabled, its referencing tables and the twins stay plain" \
  "$(q -c "SELECT string_agg(e.user_rel::regclass::text, ',') FROM rowbranch.enabled e")" "s"
check "the three keys keep their deferral" \
  "$(q -c "SELECT string_agg(rowbranch.user_name(k.child) || ':' || k.deferral::text, ',' ORDER BY k.name) FROM rowbranch.foreign_keys k")" \
  "s_kids:d,s_late:i,s_more:d,s_strict:d"
check "each deferrable key has a constraint of its name on its referencing table, as on a plain table" \
  "$(q -c "SELECT string_agg(c.conrelid::regclass || '.' || c.conname || ':' || c.condeferred, ',' ORDER BY c.conname)
             FROM pg_constraint c WHERE c.conrelid IN ('s_kids'::regclass, 's_late'::regclass, 's_strict'::regclass) AND c.contype IN ('f', 't')")" \
  "s_kids.s_kids_pid_fkey:true,s_late.s_late_key:false,s_strict.s_strict_pid_fkey:true"

same() {
  local label=$1 script=$2
  check "$label" "$(q -c "${script//\{t\}/s}" | paste -sd' ')" "$(q -c "${script//\{t\}/p}" | paste -sd' ')" errors
}
reads() {
  same "rows of the tables after: $1" "SELECT string_agg(id::text, ',' ORDER BY id) FROM {t} WHERE id > 290 OR id IN ($2);
SELECT string_agg(id || '>' || pid, ',' ORDER BY id) FROM {t}_kids WHERE id > 290 OR id IN ($2) OR pid IN ($2);"
}

echo "-- main is the only branch: the unit body's transactions, each beside the plain twin"
same "delete of a referenced row, then of its referencing row" \
  "BEGIN; DELETE FROM {t} WHERE id = 11 RETURNING id; DELETE FROM {t}_kids WHERE id = 11 RETURNING id; COMMIT;"
same "delete of a referenced row whose referencing row stays: 23503 at COMMIT, after the RETURNING row" \
  "BEGIN; DELETE FROM {t} WHERE id = 12 RETURNING id; COMMIT;"
same "key move of a referenced row, then of the referencing value" \
  "BEGIN; UPDATE {t} SET id = 513 WHERE id = 13 RETURNING id; UPDATE {t}_kids SET pid = 513 WHERE id = 13 RETURNING pid; COMMIT;"
same "referencing row inserted before its referenced row" \
  "BEGIN; INSERT INTO {t}_kids VALUES (314, 314) RETURNING id; INSERT INTO {t} VALUES (314, 5) RETURNING id; COMMIT;"
same "SET CONSTRAINTS ALL IMMEDIATE before the delete: 23503 at the DELETE" \
  "BEGIN; SET CONSTRAINTS ALL IMMEDIATE; DELETE FROM {t} WHERE id = 15 RETURNING id; COMMIT;"
same "SET CONSTRAINTS ALL IMMEDIATE after the delete: 23503 at SET CONSTRAINTS" \
  "BEGIN; DELETE FROM {t} WHERE id = 16 RETURNING id; SET CONSTRAINTS ALL IMMEDIATE; COMMIT;"
reads "the unit body's transactions" "11, 12, 13, 15, 16, 314, 513"

echo "-- main is the only branch: further cases"
same "SET CONSTRAINTS by the key's name after the delete: 23503 there" \
  "BEGIN; DELETE FROM {t} WHERE id = 17 RETURNING id; SET CONSTRAINTS {t}_kids_pid_fkey IMMEDIATE; COMMIT;"
same "SET CONSTRAINTS by the key's name, then the referencing row goes too" \
  "BEGIN; DELETE FROM {t} WHERE id = 18 RETURNING id; DELETE FROM {t}_kids WHERE id = 18 RETURNING id; SET CONSTRAINTS {t}_kids_pid_fkey IMMEDIATE; COMMIT;"
same "a referencing row without its row that is deleted again before COMMIT is not checked" \
  "BEGIN; INSERT INTO {t}_kids VALUES (319, 319) RETURNING id; DELETE FROM {t}_kids WHERE id = 319 RETURNING id; COMMIT;"
same "a referencing row without its row whose value changes again before COMMIT is checked for the new value only" \
  "BEGIN; INSERT INTO {t}_kids VALUES (320, 320) RETURNING id; UPDATE {t}_kids SET pid = 20 WHERE id = 320 RETURNING pid; COMMIT;"
same "a referencing row without its row stays: 23503 at COMMIT" \
  "BEGIN; INSERT INTO {t}_kids VALUES (321, 321) RETURNING id; COMMIT;"
same "a referenced row deleted and inserted again before COMMIT" \
  "BEGIN; DELETE FROM {t} WHERE id = 22 RETURNING id; INSERT INTO {t} VALUES (22, 7) RETURNING id; COMMIT;"
same "a delete rolled back to a savepoint queues nothing" \
  "BEGIN; SAVEPOINT a; DELETE FROM {t} WHERE id = 23 RETURNING id; ROLLBACK TO a; COMMIT;"
same "an INITIALLY IMMEDIATE key is checked at the DELETE" \
  "BEGIN; DELETE FROM {t} WHERE id = 24 RETURNING id; COMMIT;"
same "an INITIALLY IMMEDIATE key after SET CONSTRAINTS ALL DEFERRED is checked at COMMIT" \
  "BEGIN; SET CONSTRAINTS ALL DEFERRED; DELETE FROM {t} WHERE id = 25 RETURNING id; DELETE FROM {t}_late WHERE id = 25 RETURNING id; DELETE FROM {t}_kids WHERE id = 25 RETURNING id; COMMIT;"
same "an INITIALLY IMMEDIATE key after SET CONSTRAINTS <name> DEFERRED: 23503 at COMMIT" \
  "BEGIN; SET CONSTRAINTS {t}_late_key, {t}_kids_pid_fkey DEFERRED; DELETE FROM {t} WHERE id = 26 RETURNING id; COMMIT;"
same "an INITIALLY IMMEDIATE key: a referencing row before its row, after SET CONSTRAINTS ALL DEFERRED" \
  "BEGIN; SET CONSTRAINTS ALL DEFERRED; INSERT INTO {t}_late VALUES (327, 327) RETURNING id; INSERT INTO {t} VALUES (327, 5) RETURNING id; COMMIT;"
same "an INITIALLY IMMEDIATE key: a referencing row before its row: 23503 at the INSERT" \
  "BEGIN; INSERT INTO {t}_late VALUES (328, 328) RETURNING id; COMMIT;"
same "ON DELETE RESTRICT is not deferred: 23001 at the DELETE" \
  "BEGIN; DELETE FROM {t} WHERE id = 291 RETURNING id; DELETE FROM {t}_strict WHERE id = 291 RETURNING id; COMMIT;"
reads "the further cases" "17, 18, 22, 23, 24, 25, 26, 291, 319, 320, 321, 327, 328"
same "ALTER TABLE of the referenced table while its check is pending: 55006" \
  "BEGIN; DELETE FROM {t} WHERE id = 50 RETURNING id; ALTER TABLE {t} ADD COLUMN extra int; COMMIT;"
same "ALTER TABLE of the referencing table while its check is pending: 55006" \
  "BEGIN; INSERT INTO {t}_kids VALUES (330, 330) RETURNING id; ALTER TABLE {t}_kids ADD COLUMN extra int; COMMIT;"
same "DROP TABLE of the referencing table while its check is pending: 55006" \
  "BEGIN; INSERT INTO {t}_kids VALUES (331, 331) RETURNING id; DROP TABLE {t}_kids; COMMIT;"
same "DROP TABLE of a referencing table while only a check of the referenced row is pending goes through" \
  "BEGIN; DELETE FROM {t} WHERE id = 52 RETURNING id; DELETE FROM {t}_kids WHERE id = 52; DROP TABLE {t}_strict; SELECT 'dropped'; ROLLBACK;"
drop_key_refusal() {
  psql -X -q -At -c "BEGIN" -c "DELETE FROM $1 WHERE id = 53 RETURNING id" -c "ALTER TABLE $1_kids DROP CONSTRAINT $1_kids_pid_fkey" -c "ROLLBACK" 2>&1 |
    grep -o 'ERROR: .*' | sed "s/\"$1\"/\"{t}\"/g"
}
check "DROP CONSTRAINT of the key while a check of its referenced row is pending names the referenced table, as on a plain table" \
  "$(drop_key_refusal s)" "$(drop_key_refusal p)" errors

echo "-- the key's constraint follows the key"
setup -c "CREATE FUNCTION kids_noop() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN RETURN NULL; END'" \
  -c "CREATE CONSTRAINT TRIGGER kids_watch AFTER INSERT ON s_kids DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION kids_noop()"
setup -c "ALTER TABLE s_late RENAME CONSTRAINT s_late_key TO s_late_renamed" -c "ALTER TABLE p_late RENAME CONSTRAINT p_late_key TO p_late_renamed"
check "a user's constraint trigger on a referencing table stays when the keys' constraints are made again" \
  "$(q -c "SELECT string_agg(c.conname, ',' ORDER BY c.conname) FROM pg_constraint c WHERE c.conrelid = 's_kids'::regclass AND c.contype = 't'")" \
  "kids_watch,s_kids_pid_fkey"
same "SET CONSTRAINTS by the new name" \
  "BEGIN; SET CONSTRAINTS {t}_late_renamed DEFERRED; DELETE FROM {t} WHERE id = 31 RETURNING id; DELETE FROM {t}_late WHERE id = 31; DELETE FROM {t}_kids WHERE id = 31; COMMIT;"
same "SET CONSTRAINTS by the old name: 42704" "BEGIN; SET CONSTRAINTS {t}_late_key DEFERRED; COMMIT;"
same "DROP CONSTRAINT of the renamed key" "ALTER TABLE {t}_late DROP CONSTRAINT {t}_late_renamed; SELECT count(*) FROM {t}_late;"
same "the dropped key no longer checks" "BEGIN; DELETE FROM {t}_kids WHERE id = 32; DELETE FROM {t}_strict WHERE id = 32; DELETE FROM {t} WHERE id = 32 RETURNING id; COMMIT;"
check "no constraint is left on the table whose key was dropped" \
  "$(q -c "SELECT count(*) FROM pg_constraint c WHERE c.conrelid = 's_late'::regclass AND c.contype = 't'")" "0"

echo "-- a dump restored into a new database keeps the deferral"
setup -c "CREATE DATABASE rb_deferred_plain_copy"
restored=$(pg_dump -d postgres | q -v ON_ERROR_STOP=1 -d rb_deferred_plain_copy -f -) || { echo "FAIL restore of the dump: $restored"; status=1; }
check "the restored copy has the key's constraint on its referencing table" \
  "$(q -d rb_deferred_plain_copy -c "SELECT string_agg(c.conname || ':' || c.condeferred, ',' ORDER BY c.conname) FROM pg_constraint c
                                      WHERE c.conrelid IN ('s_kids'::regclass, 's_strict'::regclass) AND c.contype = 't'")" \
  "kids_watch:true,s_kids_pid_fkey:true,s_strict_pid_fkey:true"
check "in the copy, a delete of a referenced row and of its referencing row commits" \
  "$(q -d rb_deferred_plain_copy -c "BEGIN; DELETE FROM s WHERE id = 60 RETURNING id; DELETE FROM s_kids WHERE id = 60 RETURNING id; COMMIT;" | paste -sd' ')" "60 60"
check "in the copy, a delete of a referenced row whose referencing row stays: 23503 at COMMIT" \
  "$(q -d rb_deferred_plain_copy -c "BEGIN; DELETE FROM s WHERE id = 61 RETURNING id; COMMIT;" | paste -sd' ')" "61 ERROR:  23503" errors

echo "-- a referencing table enabled later takes its key's constraint along"
check "while s_more is plain, its key's constraint is on it" \
  "$(q -c "SELECT string_agg(c.conrelid::regclass || '.' || c.conname, ',') FROM pg_constraint c WHERE c.conname = 's_more_key'")" "s_more.s_more_key"
setup -c "SELECT rowbranch.enable('s_more')"
check "after enable('s_more') the key's constraint is on the view only" \
  "$(q -c "SELECT string_agg(c.conrelid::regclass || '.' || c.contype::text, ',') FROM pg_constraint c WHERE c.conname = 's_more_key'")" "s_more.t"
check "the key between the two enabled tables is still checked at COMMIT" \
  "$(q -c "BEGIN; DELETE FROM s WHERE id = 70 RETURNING id; DELETE FROM s_kids WHERE id = 70 RETURNING id; COMMIT;" | paste -sd' ')" "70 70 ERROR:  23503" errors
check "and goes through when the referencing rows go too" \
  "$(q -c "BEGIN; DELETE FROM s WHERE id = 71 RETURNING id; DELETE FROM s_kids WHERE id = 71 RETURNING id; DELETE FROM s_more WHERE id = 71 RETURNING id; COMMIT;" | paste -sd' ')" "71 71 71"

echo "-- a branch f beside main: every branch at COMMIT (DESIGN.md: such a key holds on every branch at once)"
setup -c "SELECT rowbranch.create_branch('f')"
onf() { q -c "SET rowbranch.branch = 'f'" -c "$1" | paste -sd' '; }
check "on f: delete of a referenced row whose referencing row stays: 23503 at COMMIT" \
  "$(onf "BEGIN; DELETE FROM s WHERE id = 41 RETURNING id; COMMIT;")" "41 ERROR:  23503" errors
check "on f: delete of a referenced row and of its referencing row commits" \
  "$(onf "BEGIN; DELETE FROM s WHERE id = 42 RETURNING id; DELETE FROM s_kids WHERE id = 42 RETURNING id; COMMIT;")" "42 42"
check "on f: delete of a referenced row inserted again on f commits" \
  "$(onf "BEGIN; DELETE FROM s WHERE id = 43 RETURNING id; INSERT INTO s VALUES (43, 9) RETURNING id; COMMIT;")" "43 43"
check "on f: SET CONSTRAINTS ALL IMMEDIATE before the delete: 23503 at the DELETE" \
  "$(onf "BEGIN; SET CONSTRAINTS ALL IMMEDIATE; DELETE FROM s WHERE id = 44 RETURNING id; COMMIT;")" "ERROR:  23503" errors
check "on f: a referencing row before its row, which only f gets: 23503 at COMMIT (main does not see it)" \
  "$(onf "BEGIN; INSERT INTO s_kids VALUES (345, 345) RETURNING id; INSERT INTO s VALUES (345, 5) RETURNING id; COMMIT;")" "345 345 ERROR:  23503" errors
check "on main: a key move whose new key f does not see: 23503 at COMMIT" \
  "$(q -c "BEGIN; UPDATE s SET id = 546 WHERE id = 46 RETURNING id; UPDATE s_kids SET pid = 546 WHERE id = 46 RETURNING pid; COMMIT;" | paste -sd' ')" \
  "546 546 ERROR:  23503" errors
check "on main: a referencing row before its row, which f does not see: 23503 at COMMIT" \
  "$(q -c "BEGIN; INSERT INTO s_kids VALUES (347, 347) RETURNING id; INSERT INTO s VALUES (347, 5) RETURNING id; COMMIT;" | paste -sd' ')" \
  "347 347 ERROR:  23503" errors
check "on main: a referencing row before its row, given on both branches, commits" \
  "$(q -c "BEGIN; INSERT INTO s_kids VALUES (348, 348) RETURNING id; INSERT INTO s VALUES (348, 5) RETURNING id; SET rowbranch.branch = 'f'; INSERT INTO s VALUES (348, 5) RETURNING id; COMMIT;" | paste -sd' ')" \
  "348 348 348"
check "on main: delete of a row f still sees, and of its referencing row, commits" \
  "$(q -c "BEGIN; DELETE FROM s WHERE id = 49 RETURNING id; DELETE FROM s_kids WHERE id = 49 RETURNING id; COMMIT;" | paste -sd' ')" "49 49"
check "rows on main and on f afterwards" \
  "$(q -c "SELECT string_agg(id::text, ',' ORDER BY id) FROM s WHERE id BETWEEN 41 AND 49 OR id BETWEEN 341 AND 349" -c "SET rowbranch.branch = 'f'" \
       -c "SELECT string_agg(id::text, ',' ORDER BY id) FROM s WHERE id BETWEEN 41 AND 49 OR id BETWEEN 341 AND 349" \
       -c "SELECT string_agg(id || '>' || pid, ',' ORDER BY id) FROM s_kids WHERE id BETWEEN 41 AND 49 OR id BETWEEN 341 AND 349" | paste -sd' ')" \
  "41,42,43,44,45,46,47,48,348 41,43,44,45,46,47,48,49,348 41>41,43>43,44>44,45>45,46>46,47>47,48>48,348>348"

echo "-- two sessions, each pair beside the same pair on the plain twins"
race() {
  local branch=$1 first_branch=$2 table=$3 level=$4 ending=$5 k=$6 tag=$7 first=$8 second=$9 waited_at returned
  PGAPPNAME=first-$tag q -c "SET rowbranch.branch = '$first_branch'" -c "BEGIN" -c "$(echo "$first" | sed -e "s/{t}/$table/g" -e "s/{k}/$k/g")" \
    -c "SELECT pg_sleep(1.5)" -c "$ending" >/dev/null &
  for _ in $(seq 300); do
    [ "$(q -c "SELECT count(*) FROM pg_stat_activity WHERE application_name = 'first-$tag' AND query LIKE 'SELECT pg_sleep%'")" = 1 ] && break
  done
  PGAPPNAME=second-$tag q -c "SET rowbranch.branch = '$branch'" -c "BEGIN ISOLATION LEVEL $level" \
    -c "$(echo "$second" | sed -e "s/{t}/$table/g" -e "s/{k}/$k/g")" -c "SELECT pg_sleep(0.3)" -c "COMMIT" > "$D.second-$tag" &
  waited_at=none
  for _ in $(seq 400); do
    waited_at=$(q -c "SELECT CASE WHEN query LIKE 'COMMIT%' THEN 'COMMIT' ELSE split_part(query, ' ', 1) END FROM pg_stat_activity
                       WHERE application_name = 'second-$tag' AND wait_event_type = 'Lock'")
    [ -n "$waited_at" ] && break
    [ "$(q -c "SELECT count(*) FROM pg_stat_activity WHERE application_name = 'first-$tag'")" = 0 ] && { waited_at=none; break; }
  done
  wait
  returned=$(grep -v '^\(COMMIT\|\)$' "$D.second-$tag" | paste -sd,)
  echo "waited at ${waited_at:-none}: $returned; rows $(q -c "SET rowbranch.branch = '$branch'" \
    -c "SELECT coalesce(string_agg(id::text, ','), '-') FROM $table WHERE id = $k" \
    -c "SELECT coalesce(string_agg(id || '>' || pid, ','), '-') FROM ${table}_kids WHERE pid = $k" | paste -sd' ')"
}
pairs() {
  local label=$1 first=$3 second=$4 k=$2
  for branch in main f; do
    for level in "READ COMMITTED" "REPEATABLE READ"; do
      for ending in COMMIT ROLLBACK; do
        k=$((k + 1))
        race "$branch" "$branch" s "$level" "$ending" "$k" "e$k" "$first" "$second" > "$D.enabled-$k" &
        race main main p "$level" "$ending" "$k" "p$k" "$first" "$second" > "$D.plain-$k" &
        wait
        check "$label, on $branch at $level, the other session ends with $ending" "$(cat "$D.enabled-$k")" "$(cat "$D.plain-$k")" errors
      done
    done
  done
}
pairs "the other session's DELETE of the referencing row is uncommitted; this one deletes the referenced row" 100 \
  "DELETE FROM {t}_kids WHERE id = {k}" "DELETE FROM {t} WHERE id = {k} RETURNING id"
setup -c "DELETE FROM s_kids WHERE id BETWEEN 201 AND 208" -c "DELETE FROM p_kids WHERE id BETWEEN 201 AND 208"
pairs "the other session's DELETE of the referenced row is uncommitted; this one inserts a referencing row" 200 \
  "DELETE FROM {t} WHERE id = {k}" "INSERT INTO {t}_kids VALUES ({k} + 600, {k}) RETURNING id"

echo "-- the rule at the end: no row of s_kids without its row, on main and on f"
for branch in main f; do
  check "on $branch every row of s_kids has its row of s" \
    "$(q -c "SET rowbranch.branch = '$branch'" -c "SELECT count(*) FROM s_kids k WHERE NOT EXISTS (SELECT 1 FROM s WHERE s.id = k.pid)")" "0"
done
exit $status
