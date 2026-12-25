#!/bin/bash
set -euo pipefail
db=rowbranch_ddl_beside_enable
w=$(mktemp -d /tmp/rowbranch-ddl.XXXXXX)
trap 'rm -rf "$w"' EXIT
q() { psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" "$@"; }

dropdb --if-exists "$db" 2>/dev/null
createdb "$db"
q > /dev/null <<SQL
create extension pg_rowbranch;
create table plain (id int primary key);
create table kept (id int primary key);
create table given_up (id int primary key);
create table taken_up (id int primary key);
select rowbranch.enable('kept'), rowbranch.enable('given_up');
SQL

wrong=0
until_the_other() { echo "do \$\$ begin
  for i in 1..600 loop
    if exists (select from pg_stat_activity where application_name = '$1' and $2) then return; end if;
    perform pg_sleep(0.05), pg_stat_clear_snapshot();
  end loop;
  raise exception 'the other session did not come this far';
end \$\$"; }
beside() {
  local change=$1 catalog_read_next=$2 waiting=1 second_session
  PGAPPNAME=second q -v VERBOSITY=sqlstate -c "comment on table plain is 'planned'" -c "$(until_the_other first "wait_event = 'PgSleep'")" -c "comment on table plain is 'beside'" > "$w/second" 2>&1 &
  second_session=$!
  for i in $(seq 600); do
    [ "$(q -c "select count(*) from pg_stat_activity where application_name = 'second' and wait_event = 'PgSleep'")" = 1 ] && break
    sleep 0.05
  done
  PGAPPNAME=first q -c "begin" -c "$change" -c "lock table $catalog_read_next in access exclusive mode" -c "$(until_the_other second "wait_event_type = 'Lock'")" -c "commit" > "$w/first" 2>&1 || waiting=0
  wait "$second_session" || true
  if [ "$waiting" != 1 ] || [ -s "$w/second" ]; then
    echo "ddl_beside_enable: beside '$change' a COMMENT that has yet to read $catalog_read_next waited=$waiting and answered '$(cat "$w/second")'"
    wrong=$((wrong + 1))
  fi
}
beside "select rowbranch.enable('taken_up')" pg_trigger
beside "select rowbranch.disable('given_up')" pg_attribute
enabled=$(q -c "select string_agg(relid::text, ',' order by relid::text) from rowbranch.enabled")
dropdb "$db"
echo "ddl_beside_enable: a DDL statement while another session enables and disables a table: wrong=$wrong enabled=$enabled"
if [ "$wrong" = 0 ] && [ "$enabled" = kept,taken_up ]; then echo "ddl_beside_enable: PASS"; else echo "ddl_beside_enable: FAIL"; exit 1; fi
