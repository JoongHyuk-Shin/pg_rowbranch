#!/bin/bash
set -uo pipefail
db=rowbranch_vacuum_beside_a_write
q() { psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" "$@"; }

dropdb --if-exists "$db" 2>/dev/null
createdb "$db"
q > /dev/null <<SQL
create extension pg_rowbranch;
create table t (id int primary key, n int not null);
select rowbranch.enable('t');
insert into t select g, 0 from generate_series(1, 20) g;
update t set n = 1;
update t set n = 2;
create function wait_for_the_other() returns trigger language plpgsql as \$\$ begin perform pg_advisory_xact_lock(1); return null; end \$\$;
create trigger waits after update on t for each row when (new.id = 10) execute function wait_for_the_other();
SQL
history=$(q -c "select history from rowbranch.enabled")
wrong=0
is_there() {
  for _ in $(seq 200); do
    [ "$(q -c "select count(*) from pg_stat_activity where datname = '$db' and application_name = '$1' and wait_event = '$2'")" = 1 ] && return
    sleep 0.05
  done
  echo "vacuum_beside_a_write: the $1 never got to its wait"
  return 1
}

PGAPPNAME=holder q -c "select pg_advisory_lock(1)" -c "select pg_sleep(60)" > /dev/null 2>&1 &
holder=$!
is_there holder PgSleep || wrong=$((wrong + 1))
PGAPPNAME=writer q -c "update t set n = 3" &
writer=$!
is_there writer advisory || wrong=$((wrong + 1))
said=$(PGOPTIONS="-c statement_timeout=5s" q -c "vacuum (freeze, index_cleanup on, truncate off) $history" 2>&1) || wrong=$((wrong + 1))
q -c "select pg_terminate_backend(pid) from pg_stat_activity where application_name = 'holder'" > /dev/null
wait "$writer" || wrong=$((wrong + 1))
wait "$holder" 2> /dev/null
[ "$(q -c "select sum(n) from t")" = 60 ] || wrong=$((wrong + 1))
echo "vacuum_beside_a_write: VACUUM of a history while a trigger of the table waits between two rows: wrong=$wrong ${said//$'\n'/ }"
dropdb "$db"
[ "$wrong" = 0 ] && echo "vacuum_beside_a_write: PASS" || { echo "vacuum_beside_a_write: FAIL"; exit 1; }
