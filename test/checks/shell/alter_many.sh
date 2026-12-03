#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_alter_many" -c "DROP ROLE IF EXISTS rb_many_other" \
  -c "DROP ROLE IF EXISTS rb_many_owner" -c "DROP ROLE IF EXISTS rb_many_heir" \
  -c "CREATE DATABASE rb_alter_many" -c "CREATE ROLE rb_many_other LOGIN" -c "CREATE ROLE rb_many_heir" \
  -c "CREATE ROLE rb_many_owner LOGIN" -c "GRANT rb_many_heir TO rb_many_owner WITH INHERIT FALSE"
export PGDATABASE=rb_alter_many
q() { psql -X -q -At "$@" 2>&1; }
on() { local branch=$1; shift; q -c "SET rowbranch.branch = '$branch'" "$@"; }
code() { on "$@" -v VERBOSITY=sqlstate | grep -o 'ERROR: *[0-9A-Z]\{5\}' | grep -o '[0-9A-Z]\{5\}$' | tail -1; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
for t in items plain; do
  setup -c "CREATE TABLE $t (id int PRIMARY KEY, val text NOT NULL, n int)" -c "INSERT INTO $t SELECT k, 'v' || k, k FROM generate_series(1, 4) k"
done
for t in teams plain_teams; do
  setup -c "CREATE TABLE $t (id int PRIMARY KEY)" -c "INSERT INTO $t VALUES (1), (2)"
done
setup -c "GRANT CREATE ON SCHEMA public TO rb_many_heir" -c "CREATE EXTENSION pg_rowbranch" -c "SELECT rowbranch.enable('items')" \
  -c "SELECT rowbranch.enable('teams')" -c "SELECT rowbranch.create_branch('f')"

for actions in "ADD CONSTRAINT code_key UNIQUE (code), ADD COLUMN code text" "ADD COLUMN y int, DROP COLUMN y" \
               "ALTER COLUMN n TYPE bigint, ALTER COLUMN n TYPE text"; do
  check "\`$actions\` as on a table" "$(code main -c "ALTER TABLE items $actions")" "$(code main -c "ALTER TABLE plain $actions")"
done
check "a role that does not own the table, before any other refusal" \
  "$(code main -U rb_many_other -c "ALTER TABLE items ALTER COLUMN n TYPE bigint, ALTER COLUMN n TYPE text")" "42501"
check "the unique constraint added before its column holds on f" \
  "$(code f -c "INSERT INTO items (id, val, code) VALUES (10, 'a', 'c')" -c "INSERT INTO items (id, val, code) VALUES (11, 'b', 'c')")" "23505"
check "a foreign key written before a CHECK, both broken, fails on the CHECK as on a table" \
  "$(code main -c "ALTER TABLE items ADD CONSTRAINT n_team FOREIGN KEY (n) REFERENCES teams, ADD CONSTRAINT n_big CHECK (n > 100)")" \
  "$(code main -c "ALTER TABLE plain ADD CONSTRAINT n_team FOREIGN KEY (n) REFERENCES plain_teams, ADD CONSTRAINT n_big CHECK (n > 100)")"

for actions in "DISABLE TRIGGER USER, OWNER TO CURRENT_USER" "ENABLE TRIGGER USER, ADD CONSTRAINT lock_fk FOREIGN KEY (n) REFERENCES teams"; do
  (q -c "BEGIN" -c "SELECT count(*) FROM items" -c "SELECT pg_sleep(4)" -c "COMMIT" >/dev/null) &
  sleep 1
  (PGAPPNAME=rb_many_lock q -c "ALTER TABLE items $actions" >/dev/null) &
  sleep 1.5
  check "\`$actions\` holds no lock on the table while it waits for ACCESS EXCLUSIVE" \
    "$(q -c "SELECT count(*) FILTER (WHERE l.granted AND l.mode <> 'AccessShareLock') || '|' || count(*) FILTER (WHERE NOT l.granted AND l.mode = 'AccessExclusiveLock') FROM pg_locks l JOIN pg_stat_activity a USING (pid) WHERE a.application_name = 'rb_many_lock' AND l.relation = 'items'::regclass")" "0|1"
  wait
done

setup -c "ALTER TABLE items OWNER TO rb_many_owner" -c "ALTER TABLE plain OWNER TO rb_many_owner"
for t in items plain; do
  check "OWNER TO before DISABLE TRIGGER USER by an owner who is not a superuser, on $t" \
    "$(code main -U rb_many_owner -c "ALTER TABLE $t OWNER TO rb_many_heir, DISABLE TRIGGER USER"; q -c "SELECT relowner::regrole FROM pg_class WHERE oid = '$t'::regclass")" "rb_many_heir"
done
exit $status
