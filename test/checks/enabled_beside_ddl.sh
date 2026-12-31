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
beside() {
  local first=$1 second=$2 expected=$3 behind=${4:-select} answered
  renew ""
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

renew "delete from trip; select rowbranch.enable('unreferenced')"
echo "set lock_timeout = '5s'; $off;" > "$w/change"
answered=$(q 2>&1 <<SQL || true
begin;
select from rowbranch.create_branch('b');
\! psql -X -q -At -v VERBOSITY=sqlstate -d $db -f $w/change 2>&1
commit;
SQL
)
[ "$answered" = "" ] || tell "beside a new branch the partition that no enabled table references answered '$answered'"
dropdb "$db"
dropdb "${db}_new"
if [ "$wrong" = 0 ]; then echo "enabled_beside_ddl: PASS"; else echo "enabled_beside_ddl: FAIL"; exit 1; fi
