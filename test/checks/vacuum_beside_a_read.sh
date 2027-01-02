#!/bin/bash
set -uo pipefail
db=rowbranch_vacuum_beside_a_read
q() { psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" "$@"; }

dropdb --if-exists "$db" 2>/dev/null
createdb "$db"
q > /dev/null <<SQL
create extension pg_rowbranch;
create table t (id int primary key, n int not null, page char(1900) not null default '');
insert into t (id, n) select g, 0 from generate_series(1, 20) g;
select rowbranch.enable('t');
select rowbranch.create_branch('b');
update t set n = 1 where id = 5;
set rowbranch.branch = 'b';
update t set n = 2 where id = 20;
begin;
update t set n = 3 where id < 5;
rollback;
create function wait_at_the_fifth(id int) returns boolean language plpgsql as \$\$ begin perform pg_advisory_xact_lock(1) where id = 5; return true; end \$\$;
SQL
layer=$(q -c "select layer from rowbranch.enabled")
wrong=0
is_there() {
  for _ in $(seq 200); do
    [ "$(q -c "select count(*) from pg_stat_activity where datname = '$db' and application_name = '$1' and wait_event ~ '^($2)\$'")" = 1 ] && return
    sleep 0.05
  done
  echo "vacuum_beside_a_read: the $1 never got to its wait"
  return 1
}

PGAPPNAME=holder q -c "select pg_advisory_lock(1)" -c "select pg_sleep(60)" > /dev/null 2>&1 &
holder=$!
is_there holder PgSleep || wrong=$((wrong + 1))
answer=$(mktemp)
PGAPPNAME=reader q -c "load 'rowbranch_test'" -c "set rowbranch_test.probes_before_hash = -2" -c "set rowbranch.branch = 'b'" -c "select count(*) from t where wait_at_the_fifth(id)" > "$answer" &
reader=$!
is_there reader advisory || wrong=$((wrong + 1))
PGAPPNAME=vacuum q -c "vacuum (index_cleanup on, truncate off) $layer" &
vacuum=$!
is_there vacuum 'BufferPin|BufferCleanup' || wrong=$((wrong + 1))
q -c "select pg_terminate_backend(pid) from pg_stat_activity where application_name = 'holder'" > /dev/null
wait "$reader" || wrong=$((wrong + 1))
wait "$vacuum" || wrong=$((wrong + 1))
wait "$holder" 2> /dev/null
[ "$(cat "$answer")" = 20 ] || wrong=$((wrong + 1))
rm "$answer"
echo "vacuum_beside_a_read: VACUUM of a layer waits for a read that is at the page of its index: wrong=$wrong"
dropdb "$db"
[ "$wrong" = 0 ] && echo "vacuum_beside_a_read: PASS" || { echo "vacuum_beside_a_read: FAIL"; exit 1; }
