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
insert into kept values (1);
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

enable_after() {
  local change=$1 answer_wanted=$2 level answer committed first_session
  for level in "read committed" "repeatable read"; do
    q -c "set client_min_messages = warning" -c "drop table if exists changed, parted, child, renamed" -c "create table changed (id int primary key, qty int)" -c "create table parted (id int primary key, qty int) partition by range (id)"
    PGAPPNAME=first q -c "begin" -c "$change" -c "$(until_the_other second "wait_event_type = 'Lock'")" -c "commit" > "$w/first" 2>&1 &
    first_session=$!
    for i in $(seq 600); do
      [ "$(q -c "select count(*) from pg_stat_activity where application_name = 'first' and wait_event = 'PgSleep'")" = 1 ] && break
      sleep 0.05
    done
    answer=$(PGAPPNAME=second q -v VERBOSITY=sqlstate -c "begin isolation level $level" -c "select from plain" -c "do \$\$ begin perform rowbranch.enable('changed'); end \$\$" -c "commit" 2>&1) || true
    committed=1
    wait "$first_session" || committed=0
    if [ "$committed" != 1 ] || [ "$answer" != "$answer_wanted" ]; then
      echo "ddl_beside_enable: an enable in $level that waited for '$change', committed=$committed, answered '$answer' and not '$answer_wanted'"
      wrong=$((wrong + 1))
    fi
  done
}
enable_after "alter table parted attach partition changed for values from (0) to (10)" "ERROR:  RB400"
enable_after "create table child () inherits (changed)" "ERROR:  RB400"
enable_after "alter table changed drop constraint changed_pkey" "ERROR:  RB400"
enable_after "alter table changed rename to renamed" ""
enabled=$(q -c "select string_agg(relid::text, ',' order by relid::text) from rowbranch.enabled")
q -c "select rowbranch.create_branch('made_before')" -c "insert into kept values (2)" > /dev/null
PGAPPNAME=first q -c "begin" -c "select rowbranch.create_branch('open')" -c "do \$\$ begin
  for i in 1..200 loop
    perform pg_sleep(0.05), pg_stat_clear_snapshot();
    exit when exists (select from pg_stat_activity where application_name = 'second' and wait_event_type = 'Lock');
  end loop;
end \$\$" -c "commit" > /dev/null 2>&1 &
for i in $(seq 600); do
  [ "$(q -c "select count(*) from pg_stat_activity where application_name = 'first' and wait_event = 'PgSleep'")" = 1 ] && break
  sleep 0.05
done
q -c "delete from kept where id = 2"
PGAPPNAME=second q -c "alter table kept add column no serial"
wait
read_on_the_branch=$(q -c "set rowbranch.branch = 'open'" -c "select string_agg(id || ' has ' || no, ', ' order by id) from kept")
if [ "$read_on_the_branch" != "1 has 1, 2 has 2" ]; then
  echo "ddl_beside_enable: a branch made in a transaction that was open at the ALTER TABLE reads '$read_on_the_branch'"
  wrong=$((wrong + 1))
fi
q > /dev/null <<SQL
create table parent (id int primary key, note text);
create table child (id int primary key, parent int references parent on delete cascade);
insert into parent values (1);
insert into child values (1, 1);
select rowbranch.enable('parent'), rowbranch.enable('child');
select rowbranch.create_branch('kept_parent');
delete from parent;
set rowbranch.branch = 'kept_parent';
update parent set note = 'of the branch';
SQL
merged=$(q -v VERBOSITY=sqlstate 2>&1 <<SQL
begin isolation level repeatable read;
select from plain;
\\! psql -X -q -d $db -c "do 'begin perform rowbranch.resolve(''kept_parent'', ''parent'', ''{\"id\": 1}'', ''theirs''); end'"
alter table parent rename id to number;
commit;
select rowbranch.merge('kept_parent');
SQL
) || true
if [ "$merged" != "ERROR:  RB409" ]; then
  echo "ddl_beside_enable: a merge after a key column was renamed in repeatable read, beside a row written back since its snapshot, answered '$merged'"
  wrong=$((wrong + 1))
fi
dropdb "$db"
echo "ddl_beside_enable: a DDL statement and an enable while another session enables, disables or alters a table: wrong=$wrong enabled=$enabled"
if [ "$wrong" = 0 ] && [ "$enabled" = kept,renamed,taken_up ]; then echo "ddl_beside_enable: PASS"; else echo "ddl_beside_enable: FAIL"; exit 1; fi
