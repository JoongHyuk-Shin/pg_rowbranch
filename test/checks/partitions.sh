#!/bin/bash
set -euo pipefail
db=rowbranch_partitions
w=$(mktemp -d /tmp/rowbranch-partitions.XXXXXX)
trap 'rm -rf "$w"' EXIT
q() { psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" "$@"; }

dropdb --if-exists "$db" 2>/dev/null
createdb "$db"
q > /dev/null <<SQL
create extension pg_rowbranch;
create table town (id int primary key) partition by range (id);
create table town_1 partition of town for values from (10) to (20);
create table town_2 partition of town for values from (20) to (30);
create table town_3 partition of town for values from (30) to (40);
create table town_4 partition of town for values from (40) to (50);
insert into town values (11), (21), (31), (41);
create table trip (id int primary key, town_id int references town);
create table plain_trip (id int primary key, town_id int references town);
insert into trip values (1, 11), (2, 21), (3, 31);
select rowbranch.enable('trip');
select rowbranch.create_branch('b');
set rowbranch.branch = 'b';
delete from trip where id = 3;
SQL

wrong=0
until_the_second_waits="do \$\$ begin
  for i in 1..600 loop
    perform pg_sleep(0.05), pg_stat_clear_snapshot();
    if exists (select from pg_stat_activity where application_name = 'second' and wait_event_type = 'Lock') then return; end if;
  end loop;
  raise exception 'the second statement did not wait';
end \$\$"
beside() {
  local begin=$1 first=$2 between=$3 end=$4 second=$5 expected_of_the_first=$6 expected=$7 answered
  PGAPPNAME=first psql -X -q -At -d "$db" -v VERBOSITY=sqlstate -c "$begin" -c "$first" -c "$until_the_second_waits" -c "$end" > "$w/first" 2>&1 &
  for i in $(seq 600); do
    [ "$(q -c "select count(*) from pg_stat_activity where application_name = 'first' and wait_event = 'PgSleep'")" = 1 ] && break
    sleep 0.05
  done
  q -c "$between"
  PGAPPNAME=second q -v VERBOSITY=sqlstate -c "$second" > "$w/second" 2>&1 &
  wait
  answered="$(grep -a ERROR "$w/first" || true) / $(cat "$w/second")"
  if [ "$answered" != "$expected_of_the_first / $expected" ]; then
    echo "partitions: beside '$first; $end' the statement '$second' answered '$answered'"
    wrong=$((wrong + 1))
  fi
}
beside begin "delete from trip where id = 1" "" commit "alter table town detach partition town_1" "" "ERROR:  23503"
beside begin "delete from trip where id = 2" "" commit "alter table town detach partition town_2 concurrently" "" "ERROR:  23503"
beside begin "select rowbranch.create_branch('late')" "delete from trip where id = 3" commit "alter table town detach partition town_3" "" "ERROR:  23503"
at_an_old_snapshot="begin isolation level repeatable read; set local rowbranch.branch = 'b'"
beside "$at_an_old_snapshot" "select from town" "" "insert into plain_trip values (4, 41)" "alter table town detach partition town_4 concurrently" "ERROR:  23503" ""
q -c "alter table town attach partition town_4 for values from (40) to (50)"
beside "$at_an_old_snapshot" "select from town" "" "insert into trip values (4, 41)" "alter table town detach partition town_4 concurrently" "ERROR:  23503" ""
orphans=$(for branch in main b late; do q -c "set rowbranch.branch = '$branch'" -c "select '$branch:' || count(*) from trip t where not exists (select 1 from town where id = t.town_id)"; done | tr '\n' ' ')
partitions=$(q -c "select count(*) from pg_inherits where inhparent = 'town'::regclass")
dropdb "$db"
echo "partitions: a partition taken off beside a write, a new branch and an old snapshot: wrong=$wrong orphans=${orphans% } partitions=$partitions"
if [ "$wrong" = 0 ] && [ "$orphans" = "main:0 b:0 late:0 " ] && [ "$partitions" = 3 ]; then echo "partitions: PASS"; else echo "partitions: FAIL"; exit 1; fi
