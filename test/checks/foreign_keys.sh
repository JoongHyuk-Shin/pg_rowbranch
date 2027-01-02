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
insert into parent select g from generate_series(1, 7) g;
select rowbranch.enable('parent'), rowbranch.enable('child');
select rowbranch.create_branch('b');
set rowbranch.branch = 'b';
update parent set note = 'of the branch' where id between 4 and 7;
reset rowbranch.branch;
create table place (id int primary key, seat int unique);
create table guest (id int primary key, seat int references place (seat) on update cascade);
insert into place values (1, 10);
select rowbranch.enable('place'), rowbranch.enable('guest');
select rowbranch.create_branch('hall'), rowbranch.create_branch('table_of_the_hall', 'hall');
set rowbranch.branch = 'table_of_the_hall';
delete from place;
insert into place values (2, 10);
set rowbranch.branch = 'hall';
delete from place;
insert into place values (2, 10);
SQL

export PGOPTIONS="-c rowbranch.branch=b"
wrong=0
until_it_waits() {
  echo "do \$\$ begin
  for i in 1..600 loop
    perform pg_sleep(0.05), pg_stat_clear_snapshot();
    if exists (select from pg_stat_activity where application_name = '$1' and wait_event_type = 'Lock') then return; end if;
  end loop;
  raise exception 'the $1 statement did not wait';
end \$\$"
}
let_it_come_to_its_end() {
  for i in $(seq 600); do
    [ "$(q -c "select count(*) from pg_stat_activity where application_name = '$1' and wait_event = 'PgSleep'")" = 1 ] && break
    sleep 0.05
  done
}
beside() {
  local first=$1 end=$2 second=$3 expected=$4 waiting=1 first_session
  PGAPPNAME=first q -c "begin" -c "$first" -c "$(until_it_waits second)" -c "$end" > /dev/null 2>&1 &
  first_session=$!
  let_it_come_to_its_end first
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
beside "delete from parent where id = 6" commit "insert into child values (6, 6)" "ERROR:  23503"
PGAPPNAME=noting q -c "begin" -c "select pg_advisory_xact_lock(1)" -c "update parent set note = 'noted' where id = 7" -c "$(until_it_waits first)" -c "commit" > /dev/null &
let_it_come_to_its_end noting
beside "insert into child values (7, 7); select pg_advisory_xact_lock(1)" commit "delete from parent where id = 7" "ERROR:  23503"
orphans=$(q -c "select count(*) from child c where not exists (select 1 from parent p where p.id = c.pid)")
rows=$(q -c "select count(*) from child")
q -c "set rowbranch.branch = hall" -c "delete from place" -c "insert into place values (1, 10)"
export PGOPTIONS="-c rowbranch.branch=hall"
beside "insert into guest values (1, 10)" commit "select rowbranch.merge('table_of_the_hall')" "ERROR:  23503"
unset PGOPTIONS
q -c "set rowbranch.branch = hall" -c "delete from guest" -c "delete from place" -c "insert into place values (2, 10)"
beside "insert into guest values (1, 10)" commit "select rowbranch.merge('hall')" "ERROR:  23503"
q > /dev/null <<SQL
create function passes_the_gate() returns boolean language plpgsql as \$\$
begin
  if current_setting('gate.is_asked', true) = 'on' then perform pg_advisory_xact_lock_shared(1); end if;
  return true;
end \$\$;
create domain behind_the_gate as int check (passes_the_gate());
create table locker (id behind_the_gate primary key, note text);
create table key_of_a_locker (id int primary key, locker behind_the_gate references locker on delete cascade);
create table bench (id int primary key, note text);
create table towel (id int primary key, bench int references bench on delete cascade);
insert into locker values (1, 'made');
insert into bench values (1, 'made');
insert into towel values (1, 1);
select rowbranch.enable('locker'), rowbranch.enable('key_of_a_locker'), rowbranch.enable('bench'), rowbranch.enable('towel');
select rowbranch.create_branch('gym');
update locker set note = 'main';
update bench set note = 'main';
set rowbranch.branch = 'gym';
delete from locker;
delete from bench;
select rowbranch.resolve('main', 'locker', '{"id": 1}', 'theirs'), rowbranch.resolve('main', 'bench', '{"id": 1}', 'theirs');
SQL
beside "select pg_advisory_xact_lock(1); update bench set note = 'made'" commit "set rowbranch.branch = gym; set enable_hashagg = off; set gate.is_asked = on; select from rowbranch.merge_from('main')" "ERROR:  RB409"
q > /dev/null <<SQL
create table hook (id int primary key, place int unique);
create table coat (id int primary key, place int references hook (place) on delete cascade, late int references hook (place) deferrable initially deferred);
insert into hook select g, g * 10 from generate_series(1, 8) g;
select rowbranch.enable('hook'), rowbranch.enable('coat');
select rowbranch.create_branch('cloakroom'), rowbranch.create_branch('without_the_last');
set rowbranch.branch = 'cloakroom';
update hook set place = 91 where id = 1;
update hook set place = 10 where id = 2;
set rowbranch.branch = 'without_the_last';
update hook set place = 95 where id = 5;
reset rowbranch.branch;
insert into coat values (1, 10, null), (3, null, 50);
SQL
if [ "$(q -c "show server_version_num")" -ge 190000 ]; then
  answered=$(q -v VERBOSITY=terse -c "set rowbranch.branch = cloakroom" -c "begin" -c "insert into coat values (9, null, 20)" -c "repack coat" 2>&1 || true)
  [ "$answered" = 'ERROR:  cannot REPACK "coat" because it has pending trigger events' ] || { echo "foreign_keys: REPACK beside a check that waits answered '$answered'"; wrong=$((wrong + 1)); }
fi
beside "delete from coat where id = 1" rollback "select from rowbranch.merge('cloakroom')" "ERROR:  23503"
beside "update coat set place = 80 where id = 1" commit "select from rowbranch.merge('cloakroom')" ""
beside "delete from coat where id = 3" commit "select from rowbranch.merge('without_the_last')" ""
q -c "set rowbranch.branch = cloakroom" -c "update hook set place = 93 where id = 3" -c "update hook set place = 94 where id = 4" -c "update hook set place = 40 where id = 6" -c "update hook set place = 30 where id = 7"
beside "select from hook where id = 3 for update" "select from hook where id = 4 for update" "select from rowbranch.merge('cloakroom')" ""
q -c "set rowbranch.branch = cloakroom" -c "update hook set place = 96 where id = 6" -c "update hook set place = 40 where id = 7"
beside "insert into coat values (4, 40)" commit "select from rowbranch.merge('cloakroom')" "ERROR:  23503"
q > /dev/null <<SQL
create function waits_for_the_second(weight int) returns int immutable language plpgsql as \$\$
begin
  while weight = 777 and current_setting('application_name') = 'first' and pg_stat_clear_snapshot() is not null
    and not exists (select from pg_stat_activity where application_name = 'second' and wait_event_type = 'Lock') loop
    perform pg_sleep(0.05);
  end loop;
  return weight;
end \$\$;
create table shelf (id int primary key, place int4range, weight int, exclude using gist (place with &&));
create index on shelf (waits_for_the_second(weight));
select rowbranch.enable('shelf'), rowbranch.create_branch('filled');
set rowbranch.branch = 'filled';
insert into shelf values (1, '[1,5)', 1), (2, '[5,9)', 777);
SQL
beside "select from rowbranch.merge('filled')" commit "insert into shelf values (3, '[2,3)', 1)" "ERROR:  23P01"
q > /dev/null <<SQL
create table pier (id int primary key, number int unique, note text);
create table boat (id int primary key, pier int references pier (number) on delete cascade, note text);
insert into pier values (1, 10), (2, 20);
insert into boat values (1, 10);
select rowbranch.enable('pier'), rowbranch.enable('boat');
select rowbranch.create_branch('marina');
set rowbranch.branch = 'marina';
update boat set note = 'marina';
delete from pier where id = 2;
reset rowbranch.branch;
delete from boat;
update pier set number = 21 where id = 2;
SQL
beside "alter table pier drop column note" commit "begin isolation level repeatable read; select rowbranch.resolve('marina', 'boat', '{\"id\": 1}', 'theirs')" "ERROR:  40001"
beside "alter table boat drop column note" commit "begin isolation level repeatable read; select rowbranch.resolve('marina', 'pier', '{\"id\": 2}', 'theirs')" "ERROR:  40001"
q -c "select rowbranch.resolve('marina', 'pier', '{\"id\": 2}', 'mine')" > /dev/null
beside "select rowbranch.create_branch('yard', 'marina')" "select rowbranch.merge_from('marina'); rollback" "select from rowbranch.resolve('marina', 'pier', '{\"id\": 2}', 'theirs')" ""
q > /dev/null <<SQL
create table wharf (id int primary key, number int unique, note text);
create table barge (id int primary key, wharf int references wharf (number) on delete set null, note text);
insert into wharf values (1, 10), (3, 30);
insert into barge values (1, 10);
select rowbranch.enable('wharf'), rowbranch.enable('barge');
select rowbranch.create_branch('delta');
set rowbranch.branch = 'delta';
update barge set wharf = null;
delete from wharf where id = 1;
update wharf set number = 10 where id = 3;
update barge set wharf = 10, note = 'delta';
reset rowbranch.branch;
delete from barge;
update wharf set note = 'main' where id = 1;
SQL
beside "select from rowbranch.resolve('delta', 'barge', '{\"id\": 1}', 'theirs')" commit "select from rowbranch.resolve('delta', 'wharf', '{\"id\": 1}', 'theirs')" "ERROR:  23503"
q -c "update wharf set number = 33 where id = 3" -c "select rowbranch.resolve('delta', 'wharf', '{\"id\": 1}', 'mine'), rowbranch.resolve('delta', 'wharf', '{\"id\": 3}', 'mine')" > /dev/null
beside "delete from barge where id = 1" commit "select from rowbranch.merge('delta')" ""
q > /dev/null <<SQL
create table quay (id int primary key, note text);
create table rope (id int primary key, quay int references quay on delete cascade, note text);
insert into quay values (1), (3);
insert into rope values (1, 1), (3, 3);
select rowbranch.enable('quay'), rowbranch.enable('rope');
select rowbranch.create_branch('dredged');
set rowbranch.branch = 'dredged';
delete from quay;
reset rowbranch.branch;
update quay set note = 'main';
update rope set note = 'main' where id = 3;
SQL
beside "select from rowbranch.resolve('dredged', 'rope', '{\"id\": 3}', 'theirs')" commit "select from rowbranch.resolve('dredged', 'quay', '{\"id\": 3}', 'theirs')" ""
beside "insert into rope values (2, 1)" commit "begin isolation level repeatable read; select rowbranch.resolve('dredged', 'quay', '{\"id\": 1}', 'theirs')" "ERROR:  23503"
q -c "delete from rope where id = 2"
beside "alter table rope add column length int" commit "select from rowbranch.resolve('dredged', 'mine')" ""
q -c "select rowbranch.resolve('dredged', 'quay', '{\"id\": 1}', 'undecided'), rowbranch.resolve('dredged', 'rope', '{\"id\": 1}', 'undecided')" > /dev/null
beside "update rope set note = 'of the first session'" commit "select rowbranch.resolve('dredged', 'quay', '{\"id\": 1}', 'theirs')" "ERROR:  09000"
q > /dev/null <<SQL
create table code (id int primary key, code text unique);
insert into code values (1, 'a'), (2, 'b');
create table coded (id int primary key, code text references code (code) on update cascade, note text);
select rowbranch.enable('code');
set rowbranch.branch = 'b';
select rowbranch.merge_from('main');
update code set code = 'x' where id = 1;
update code set code = 'a' where id = 2;
update code set code = 'b' where id = 1;
reset rowbranch.branch;
insert into coded values (1, 'a'), (2, 'b');
SQL
beside "update coded set note = 'of the first session'" commit "select from rowbranch.merge('b')" ""
kept=$(q -c "select string_agg(id || code || note, ',' order by id) from coded")
dropdb "$db"
echo "foreign_keys: a child and the delete of its parent by two sessions of a branch: wrong=$wrong orphans=$orphans children=$rows written beside a merge: $kept"
if [ "$wrong" = 0 ] && [ "$orphans" = 0 ] && [ "$rows" = 5 ] && [ "$kept" = "1bof the first session,2aof the first session" ]; then echo "foreign_keys: PASS"; else echo "foreign_keys: FAIL"; exit 1; fi
