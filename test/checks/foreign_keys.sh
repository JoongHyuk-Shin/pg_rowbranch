#!/bin/bash
set -euo pipefail
db=rowbranch_foreign_keys
w=$(mktemp -d /tmp/rowbranch-keys.XXXXXX)
trap 'rm -rf "$w"' EXIT
q() { psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" "$@"; }

dropdb --if-exists "$db" 2>/dev/null
createdb "$db"
q > /dev/null <<SQL
create extension pg_rowbranch;
create table parent (id int primary key, note text);
create table child (id int primary key, pid int references parent);
insert into parent select g from generate_series(1, 5) g;
select rowbranch.enable('parent'), rowbranch.enable('child');
select rowbranch.create_branch('b');
set rowbranch.branch = 'b';
update parent set note = 'of the branch' where id in (4, 5);
SQL

export PGOPTIONS="-c rowbranch.branch=b"
wrong=0
until_the_second_waits="do \$\$ begin
  for i in 1..600 loop
    perform pg_sleep(0.05), pg_stat_clear_snapshot();
    if exists (select from pg_stat_activity where application_name = 'second' and wait_event_type = 'Lock') then return; end if;
  end loop;
  raise exception 'the second statement did not wait';
end \$\$"
beside() {
  local first=$1 end=$2 second=$3 expected=$4 waiting=1 first_session
  PGAPPNAME=first q -c "begin" -c "$first" -c "$until_the_second_waits" -c "$end" > /dev/null 2>&1 &
  first_session=$!
  for i in $(seq 600); do
    [ "$(q -c "select count(*) from pg_stat_activity where application_name = 'first' and wait_event = 'PgSleep'")" = 1 ] && break
    sleep 0.05
  done
  PGAPPNAME=second q -v VERBOSITY=sqlstate -c "$second" > "$w/second" 2>&1 &
  wait "$first_session" || waiting=0
  wait
  if [ "$waiting" != 1 ] || [ "$(cat "$w/second")" != "$expected" ]; then
    echo "foreign_keys: after '$first; $end' the statement '$second' waited=$waiting and answered '$(cat "$w/second")'"
    wrong=$((wrong + 1))
  fi
}
beside "insert into child values (1, 1)" commit "delete from parent where id = 1" "ERROR:  23503"
beside "delete from parent where id = 2" commit "insert into child values (2, 2)" "ERROR:  23503"
beside "delete from parent where id = 3" rollback "insert into child values (3, 3)" ""
beside "insert into child values (4, 4)" commit "delete from parent where id = 4" "ERROR:  23503"
beside "insert into child values (5, 5)" commit "merge into parent p using (values (5), (6)) v (id) on p.id = v.id when matched and random() >= 0 then delete when not matched then insert (id) values (v.id)" "ERROR:  23503"
orphans=$(q -c "select count(*) from child c where not exists (select 1 from parent p where p.id = c.pid)")
rows=$(q -c "select count(*) from child")
unset PGOPTIONS
dropdb "$db"
echo "foreign_keys: a child and the delete of its parent by two sessions of a branch: wrong=$wrong orphans=$orphans children=$rows"
if [ "$wrong" = 0 ] && [ "$orphans" = 0 ] && [ "$rows" = 4 ]; then echo "foreign_keys: PASS"; else echo "foreign_keys: FAIL"; exit 1; fi
