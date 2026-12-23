#!/bin/bash
set -euo pipefail
phase=$1
db=rowbranch_restart
export PGUSER=${PGUSER:-postgres}
q() { psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" "$@"; }
read_at_pin() { q -c "select string_agg(id || ':' || v, ',' order by id) from ($(q -c "select rowbranch.as_of_sql('r', $1)")) at_pin"; }
wait_for_server() {
  for _ in $(seq 60); do
    q -c 'select 1' >/dev/null 2>&1 && return 0
    sleep 1
  done
  return 1
}

if [ "$phase" = before ]; then
  dropdb --if-exists "$db" 2>/dev/null
  createdb "$db"
  q > /dev/null <<SQL
create extension pg_rowbranch;
create table r (id int primary key, v int not null);
insert into r values (1, 0), (2, 0);
select rowbranch.enable('r');
update r set v = 1 where id = 1;
update r set v = 2 where id = 1;
update r set v = 1 where id = 2;
create table first_written (id int primary key, v int not null);
insert into first_written values (1, 0);
select rowbranch.enable('first_written');
SQL
  q -c "select rowbranch.take_pin()" > /tmp/restart_pin
  q -c "update r set v = 2 where id = 2" -c "update r set v = 3 where id = 2"
  q -c "begin" -c "select rowbranch.take_pin()" -c "prepare transaction 'restart_pin'" > /tmp/restart_prepared_pin
  echo "restart before: pin=$(cat /tmp/restart_pin) read_at_pin=$(read_at_pin "$(cat /tmp/restart_pin)") pin_of_a_prepared_transaction=$(cat /tmp/restart_prepared_pin) now=$(q -c "select string_agg(id || ':' || v, ',' order by id) from r")"
  exit 0
fi

pin=$(cat /tmp/restart_pin)
prepared_pin=$(cat /tmp/restart_prepared_pin)
q -c "update first_written set v = 1" -c "update first_written set v = 2" -c "update first_written set v = 3"
records_of_the_first_written=$(q -c "select count(*) from $(q -c "select history from rowbranch.enabled where relid = 'first_written'::regclass")")
q -c "update r set v = 3 where id = 1" -c "update r set v = 4 where id = 1" -c "update r set v = 4 where id = 2" -c "update r set v = 5 where id = 2"
q -c "commit prepared 'restart_pin'"
after_restart=$(read_at_pin "$pin")
prepared_after_restart=$(read_at_pin "$prepared_pin")
published_after_restart=$(q -c "select newest_pin_seq >= $prepared_pin from rowbranch.pin_state()")

psql -X -q -At -d "$db" -c "select rowbranch.pin_reserve()" -c "select pg_sleep(60)" >/dev/null 2>&1 &
sleep 1
count_while_reserved=$(q -c 'select pins_being_taken from rowbranch.pin_state()')
q -c "select pg_terminate_backend(pid) from pg_stat_activity where query like '%pg_sleep(60)%' and pid <> pg_backend_pid()" >/dev/null
sleep 1
count_after_terminate=$(q -c 'select pins_being_taken from rowbranch.pin_state()')

psql -X -q -At -d "$db" -c "select rowbranch.pin_reserve()" -c "select pg_sleep(61)" >/dev/null 2>&1 &
sleep 1
count_before_kill=$(q -c 'select pins_being_taken from rowbranch.pin_state()')
kill -9 "$(q -c "select pid from pg_stat_activity where query like '%pg_sleep(61)%' and pid <> pg_backend_pid()")"
sleep 2
wait_for_server
count_after_kill=$(q -c 'select pins_being_taken from rowbranch.pin_state()')
q -c "update r set v = 5 where id = 1" -c "update r set v = 6 where id = 1" -c "update r set v = 6 where id = 2" -c "update r set v = 7 where id = 2"
after_kill=$(read_at_pin "$pin")
prepared_after_kill=$(read_at_pin "$prepared_pin")
wait || true

echo "restart after: read_at_pin: after_restart=$after_restart after_kill=$after_kill read_at_pin_of_a_prepared_transaction: after_restart=$prepared_after_restart after_kill=$prepared_after_kill newest_pin_published_after_restart=$published_after_restart history_records_of_a_row_first_written_after_restart=$records_of_the_first_written pins_being_taken: reserved=$count_while_reserved after_terminate=$count_after_terminate before_kill=$count_before_kill after_kill=$count_after_kill now=$(q -c "select string_agg(id || ':' || v, ',' order by id) from r")"
dropdb "$db"
if [ "$after_restart" = "1:2,2:1" ] && [ "$after_kill" = "1:2,2:1" ] &&
   [ "$prepared_after_restart" = "1:2,2:3" ] && [ "$prepared_after_kill" = "1:2,2:3" ] && [ "$published_after_restart" = t ] && [ "$records_of_the_first_written" = 2 ] &&
   [ "$count_while_reserved" = 1 ] && [ "$count_after_terminate" = 0 ] && [ "$count_before_kill" = 1 ] && [ "$count_after_kill" = 0 ]; then
  echo "restart PASS"
else
  echo "restart FAIL"
  exit 1
fi
