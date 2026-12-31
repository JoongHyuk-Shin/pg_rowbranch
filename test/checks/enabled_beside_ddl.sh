#!/bin/bash
set -euo pipefail
db=rowbranch_enabled_beside_ddl
w=$(mktemp -d /tmp/rowbranch-enabled.XXXXXX)
trap 'rm -rf "$w"' EXIT
q() { psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" "$@"; }

dropdb --if-exists "$db" 2>/dev/null
dropdb --if-exists "${db}_new" 2>/dev/null
createdb "${db}_new"
psql -X -q -v ON_ERROR_STOP=1 -d "${db}_new" > /dev/null <<SQL
create extension pg_rowbranch;
create table elsewhere (id int primary key);
create table town (id int primary key) partition by range (id);
create table town_1 partition of town for values from (10) to (20);
create table town_2 partition of town for values from (20) to (30);
insert into town values (11), (21);
create table land (id int primary key);
create table trip (id int primary key, town_id int references town, stop int);
insert into trip values (1, 11, 1), (2, null, 2);
create table visitor (id int primary key, town_id int references town);
create table shire (id int primary key, trip_id int);
insert into shire values (1, 1);
create table county (id int primary key, trip_id int references trip) partition by range (id);
create table unreferenced (id int not null, town_id int, stop int, primary key (id));
SQL
renew() { dropdb --if-exists "$db" 2>/dev/null; createdb -T "${db}_new" "$db"; q -c "$1" > /dev/null; }

wrong=0
tell() { echo "enabled_beside_ddl: $1"; wrong=$((wrong + 1)); }
at_an_old_snapshot() {
  local before=$1 change=$2 statement=$3 expected=$4 on=${5:-main} answered
  renew "$before"
  echo "$change" > "$w/change"
  answered=$(psql -X -q -At -d "$db" -v VERBOSITY=sqlstate 2>&1 <<SQL || true
set rowbranch.branch = '$on';
begin isolation level repeatable read;
select from elsewhere;
\! psql -X -q -At -v ON_ERROR_STOP=1 -d $db -f $w/change -o /dev/null
$statement;
commit;
SQL
)
  [ "$answered" = "$expected" ] || tell "after '$change' the statement '$statement' at an older snapshot answered '$answered'"
}
off="alter table town detach partition town_1"
on="alter table county attach partition shire for values from (0) to (10)"
key="alter table shire add constraint to_trip foreign key (trip_id) references trip"
enabled="select rowbranch.enable('trip');"
branched="$enabled select rowbranch.create_branch('b');"
deleted="$branched delete from trip where id = 1;"
deleted_on_b="$branched set rowbranch.branch = 'b'; delete from trip where id = 1;"
disabled="select rowbranch.disable('trip');"
refused="ERROR:  0A000"
at_an_old_snapshot "" "$deleted" "$off" "$refused"
at_an_old_snapshot "" "$deleted_on_b" "$on" "$refused"
at_an_old_snapshot "" "$deleted_on_b" "$key" "$refused"
at_an_old_snapshot "" "$branched" "$key; commit; begin; set local rowbranch.branch = 'b'; delete from trip where id = 1" "ERROR:  23503"
at_an_old_snapshot "" "$branched" "$on" ""
at_an_old_snapshot "delete from trip where id = 1" "$branched" "$off" ""
at_an_old_snapshot "alter table trip drop constraint trip_town_id_fkey; $enabled" "alter table trip add foreign key (town_id) references town; select rowbranch.create_branch('b'); delete from trip where id = 1" "$off" "$refused"
at_an_old_snapshot "$deleted select rowbranch.drop_branch('b')" "$disabled" "$off" ""
at_an_old_snapshot "alter table trip add column land_id int references land; $branched" "insert into land values (9)" "insert into trip values (3, null, 3, 9)" "ERROR:  23503" b

until_the_second_waits="do \$\$ begin
  for i in 1..600 loop
    perform pg_sleep(0.05), pg_stat_clear_snapshot();
    if exists (select from pg_stat_activity where application_name = 'second' and wait_event_type = 'Lock') then return; end if;
  end loop;
  raise exception 'the second statement did not wait';
end \$\$"
prepared=""
beside() {
  local first=$1 second=$2 expected=$3 behind=${4:-select} answered
  renew "$prepared"
  PGAPPNAME=first psql -X -q -At -d "$db" -v ON_ERROR_STOP=1 -c "begin" -c "$first" -c "$until_the_second_waits" -c "$behind" -c "commit" > "$w/first" 2>&1 &
  for i in $(seq 600); do
    [ "$(q -c "select count(*) from pg_stat_activity where application_name = 'first' and wait_event = 'PgSleep'")" = 1 ] && break
    sleep 0.05
  done
  answered=$(PGAPPNAME=second q -v VERBOSITY=sqlstate -c "$second" 2>&1 || true)
  wait
  if [ "$answered" != "$expected" ] || grep -q ERROR "$w/first"; then
    tell "beside '$first' the statement '$second' answered '$answered' $(grep ERROR "$w/first" || true)"
  fi
}
beside "$deleted" "$off" "ERROR:  23503"
beside "$deleted" "$off concurrently" "ERROR:  23503"
beside "$deleted_on_b" "$on" "ERROR:  23503"
beside "$deleted_on_b" "$key" "ERROR:  23503"
beside "$enabled insert into trip values (3, 21, 3)" "$off" "ERROR:  23503" "select rowbranch.create_branch('b')"
prepared="alter table trip drop constraint trip_town_id_fkey; $deleted"
for way in "" " concurrently"; do
  beside "alter table trip add foreign key (town_id) references town" "$off$way" "ERROR:  23503"
done
prepared="$deleted_on_b
create table town_3 partition of town for values from (30) to (40) partition by range (id);
create table town_3_low partition of town_3 for values from (30) to (35);
create table town_3_empty partition of town for values from (40) to (50) partition by range (id)"
for part in town_2 town_3 town_3_empty; do
  beside "select rowbranch.create_branch('c')" "alter table town detach partition $part" "" "select from trip"
done
prepared="create table stock (id int primary key, amount int, constraint held exclude using hash (amount with =)); select rowbranch.enable('stock'), rowbranch.create_branch('b')"
beside "alter index held rename to kept" "alter table stock alter amount type xid using amount::text::xid" "$refused"
beside "alter index held rename to kept" "alter table stock alter amount type bigint" ""
hamlet="create table hamlet (id int primary key, trip_id int); insert into hamlet values (1, 1);"
prepared="update shire set trip_id = 2; $hamlet $deleted_on_b"
beside "alter table shire rename to old_shire; alter table hamlet rename to shire" "$on" "ERROR:  23503"
prepared="$deleted_on_b"
beside "comment on table county is ''; $hamlet" "alter table county attach partition hamlet for values from (0) to (10)" "ERROR:  23503"
prepared="delete from trip where id = 1;"
beside "select from town_1" "$off" "" "update trip set stop = 3"
beside "select from town_1" "$off" "" "alter table town_1 add check (id > 0)"
beside "select from town" "$off concurrently" "" "\\! psql -X -q -At -d $db -c \"set lock_timeout = '1s'\" -c 'select from town_1'"
prepared="$prepared create table town_rest partition of town default"
beside "select from town_rest" "$off" "" "alter table town_1 add check (id > 0)"

prepared="create table stay (id int primary key, trip_id int);
create table tour (id int primary key, trip_id int) partition by range (id);
create table tour_1 partition of tour for values from (0) to (10);
alter table stay add constraint at_trip foreign key (trip_id) references trip not valid;
alter table tour add constraint at_trip foreign key (trip_id) references trip not valid;"
validated="alter table stay validate constraint at_trip"
gone="$deleted_on_b set rowbranch.branch = 'main';"
goes_on="alter table elsewhere add column later int; select from rowbranch.create_branch('after')"
at_the_snapshot="begin isolation level repeatable read; select from elsewhere"
then_answers() {
  local statement=$1 expected=$2 answered
  answered=$(q -v VERBOSITY=sqlstate -c "$statement" 2>&1 || true)
  [ "$answered" = "$expected" ] || tell "and then '$statement' answered '$answered'"
}
key_holds() { then_answers "insert into stay values (2, 2); $goes_on; set rowbranch.branch = 'after'; delete from trip where id = 2" "ERROR:  23503"; }
beside "$gone insert into stay values (1, 1)" "$validated" "ERROR:  23503"
then_answers "$goes_on" ""
beside "$gone insert into tour values (1, 1)" "alter table tour validate constraint at_trip" "ERROR:  23503"
beside "$gone insert into tour values (1, 1)" "alter table tour_1 validate constraint at_trip" "ERROR:  23503"
beside "$gone" "$at_the_snapshot; $validated" "$refused"
beside "$branched" "$validated" ""
key_holds
beside "$gone insert into stay values (1, 1)" "$validated" "" "rollback"
beside "$validated" "$enabled" ""
key_holds
beside "$validated" "$enabled" "" "rollback"
key_holds
beside "$validated" "$at_the_snapshot; $enabled commit" ""
key_holds
beside "$validated" "$enabled" "" "insert into trip values (5)"
prepared="$prepared create table tour_2 partition of tour for values from (10) to (20); $gone insert into tour values (1, 2), (11, 1)"
beside "alter table tour_1 rename to old_tour; alter table tour_2 rename to tour_1" "alter table tour_1 validate constraint at_trip" "ERROR:  23503"
prepared="alter table trip add constraint next_stop foreign key (stop) references trip not valid"
beside "insert into trip values (5)" "$enabled" "" "alter table trip add column later int"

while_open() {
  local opened=$1 statement=$2 expected=$3 answered
  answered=$(psql -X -q -At -d "$db" 2>&1 <<SQL || true
begin;
$opened;
\! psql -X -q -At -v VERBOSITY=sqlstate -d $db -c "set lock_timeout = '1s'" -c "$statement" 2>&1
commit;
SQL
)
  [ "$answered" = "$expected" ] || tell "while '$opened' is open the statement '$statement' answered '$answered'"
}
while_enable_is_open() { while_open "select from rowbranch.enable('trip')" "$@"; }
renew "$prepared"
while_enable_is_open "analyze county" ""
renew "$key not enforced"
while_enable_is_open "analyze shire" ""
renew "$key not valid"
while_enable_is_open "insert into shire values (2) returning id" "2"

renew ""
PGAPPNAME=first psql -X -q -At -d "$db" -v ON_ERROR_STOP=1 -c "begin" -c "$key not valid" -c "$until_the_second_waits" -c "commit" > "$w/first" 2>&1 &
for i in $(seq 600); do
  [ "$(q -c "select count(*) from pg_stat_activity where application_name = 'first' and wait_event = 'PgSleep'")" = 1 ] && break
  sleep 0.05
done
PGAPPNAME=second while_enable_is_open "alter table shire validate constraint to_trip" "ERROR:  55P03"
wait
if grep -q ERROR "$w/first"; then tell "beside an enable a key that is not valid answered '$(grep ERROR "$w/first")'"; fi

renew "delete from shire; delete from trip; select rowbranch.enable('unreferenced')"
while_open "select from rowbranch.create_branch('b')" "$off" ""
while_open "select from rowbranch.create_branch('c')" "$on" ""
renew "create table town_rest partition of town default"
while_open "analyze town_1" "$off concurrently" "ERROR:  55000"
while_open "lock table trip" "begin read only; alter table trip validate constraint trip_town_id_fkey, add column later int" "ERROR:  25006"
while_open "lock table trip" "begin read only; $off concurrently" "ERROR:  25006"
while_open "lock table town" "begin; $off concurrently" "ERROR:  25001"
while_open "lock table shire" "alter table elsewhere attach partition shire for values from (0) to (10)" "ERROR:  42809"

renew "create table province (id int, first_trip int references trip, second_trip int references trip) partition by range (id);
create table isle (like province);
create table islet (like province);
insert into isle values (1, 1, 2);
insert into islet values (11, 2, 1);
$deleted_on_b"
then_answers "alter table province attach partition isle for values from (0) to (10)" "ERROR:  23503"
then_answers "alter table province attach partition islet for values from (10) to (20)" "ERROR:  23503"

renew "$branched"
answered=$(psql -X -q -At -d "$db" -v VERBOSITY=sqlstate 2>&1 <<SQL || true
$off concurrently;
delete from trip where id = 1;
$off concurrently;
select count(*), bool_or(inhdetachpending) from pg_inherits where inhparent = 'town'::regclass;
SQL
)
[ "$answered" = "ERROR:  23503
ERROR:  23503
2|f" ] || tell "a partition that main and then b alone reference, taken off twice, answered '$answered'"
renew "create table city (id int, twin int, primary key (id, twin)) partition by range (id);
create table city_1 partition of city for values from (0) to (10);
insert into city values (1, 1);
create table ride (id int primary key, city_id int, foreign key (city_id, city_id) references city);
select rowbranch.enable('ride'), rowbranch.create_branch('b');
set rowbranch.branch = 'b';
insert into ride values (1, 1)"
then_answers "set constraint_exclusion = on; alter table city detach partition city_1" "ERROR:  23503"
renew "$deleted"
q -c "create function empties_the_partition() returns event_trigger language plpgsql as 'begin delete from town_1; end';
create event trigger empties_the_partition on ddl_command_end execute function empties_the_partition()"
then_answers "$off" "ERROR:  23503"
for way in "" " concurrently"; do
  renew "alter table trip drop constraint trip_town_id_fkey; $deleted
create function adds_the_key() returns event_trigger language plpgsql as 'begin
  if current_setting(''beside.is_added'', true) is null then
    set beside.is_added = yes;
    alter table trip add foreign key (town_id) references town;
  end if;
end';
create event trigger adds_the_key on ddl_command_start execute function adds_the_key()"
  then_answers "$off$way" "ERROR:  23503"
done
renew "$deleted alter table shire add constraint to_land foreign key (id) references land not valid;
create function lets_the_row_go() returns event_trigger language plpgsql as 'begin
  if current_setting(''beside.is_gone'', true) is null then
    set beside.is_gone = yes;
    alter table shire drop constraint to_land;
    set rowbranch.branch = b;
    delete from trip where id = 1;
    set rowbranch.branch = main;
  end if;
end';
create event trigger lets_the_row_go on ddl_command_start execute function lets_the_row_go()"
then_answers "$off" ""
renew "$deleted_on_b; alter table trip add foreign key (stop) references town not valid"
then_answers "set track_functions = pl; begin; alter table town detach partition town_2; select calls from pg_stat_xact_user_functions where funcname = 'refuse_to_take_a_partition_off'; commit" "1"
renew "$branched"
then_answers "set track_functions = 'all'; begin; $on; select calls from pg_stat_xact_user_functions where funcname = 'valid_keys_of'; commit" "1"
renew "$enabled select rowbranch.enable('elsewhere'); delete from trip where id = 1;
create function gives_a_branch_the_row() returns event_trigger language plpgsql as 'begin
  if current_setting(''beside.is_given'', true) is null then
    set beside.is_given = yes;
    perform rowbranch.disable(''elsewhere''), rowbranch.create_branch(''b'');
    set rowbranch.branch = b;
    insert into trip values (1, 11, 1);
    set rowbranch.branch = main;
  end if;
end';
create event trigger gives_a_branch_the_row on ddl_command_start execute function gives_a_branch_the_row()"
then_answers "$off" "ERROR:  23503"

dropdb "$db"
dropdb "${db}_new"
if [ "$wrong" = 0 ]; then echo "enabled_beside_ddl: PASS"; else echo "enabled_beside_ddl: FAIL"; exit 1; fi
