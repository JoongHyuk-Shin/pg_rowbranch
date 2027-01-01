#!/bin/bash
set -euo pipefail
db=rowbranch_following_beside_ddl
w=$(mktemp -d /tmp/rowbranch-following.XXXXXX)
trap 'rm -rf "$w"' EXIT
q() { psql -X -q -v ON_ERROR_STOP=1 -v VERBOSITY=sqlstate -At -d "$db" "$@"; }
behind_the_gate() { q -c "alter event trigger rowbranch_keep_in_step disable" "$@" -c "alter event trigger rowbranch_keep_in_step enable always"; }

dropdb --if-exists "$db" 2>/dev/null
createdb "$db"
q > /dev/null <<SQL
create extension pg_rowbranch;
create function pass() returns trigger language plpgsql as 'begin return new; end';
create table plain (id int primary key);
create table other (id int primary key);
create table gone (id int primary key, qty int check (qty > 0));
create table renamed (id int primary key);
create trigger one after insert on renamed for each row execute function pass();
create table loose (id int primary key, qty int check (qty > 0), twice int generated always as (qty * 2) stored);
alter table loose add not null qty not valid;
create table low (id int primary key);
create table high (id int primary key);
create table parent (id int primary key);
create table child (id int primary key, parent int references parent);
create table second_child (id int primary key, parent int references parent);
select rowbranch.enable('gone');
SQL

wrong=0
until_it_is_so() { echo "do \$\$ begin
  for i in 1..600 loop
    if $1 then return; end if;
    perform pg_sleep(0.05), pg_stat_clear_snapshot();
  end loop;
  raise exception 'the other session did not come this far';
end \$\$"; }
the_second_waits="exists (select from pg_stat_activity where application_name = 'second' and wait_event_type = 'Lock')"
beside() {
  local scene=$1 change=$2 come_this_far=$3 statement=$4 then=${5:-select} first=done first_session
  PGAPPNAME=first q -c "begin" -c "$change" -c "$(until_it_is_so "$come_this_far")" -c "$then" -c "commit" > "$w/first" 2>&1 &
  first_session=$!
  for i in $(seq 600); do
    [ "$(q -c "select count(*) from pg_stat_activity where application_name = 'first' and wait_event = 'PgSleep'")" = 1 ] && break
    sleep 0.05
  done
  PGAPPNAME=second q -c "set lock_timeout = '10s'" -c "$statement" > "$w/second" 2>&1 || true
  wait "$first_session" || first=failed
  if [ "$first" != "done" ] || [ -s "$w/second" ]; then
    echo "following_beside_ddl: $scene: the first session $first and the second answered '$(cat "$w/second")'"
    wrong=$((wrong + 1))
  fi
}
kept_beside() { q -c "select $1 from rowbranch.enabled where relid = '$2'::regclass"; }
named_on_the_layer() { q -c "select string_agg(t.tgname, ',') from rowbranch.enabled e join pg_trigger t on t.tgrelid = e.layer and t.tgfoid = 'rowbranch.relay_row'::regproc where e.relid = 'renamed'::regclass"; }

behind_the_gate -c "alter table gone add late int"
beside "a table out of step is disabled" "select rowbranch.disable('gone')" "$the_second_waits" "comment on table plain is 'beside a disable'"

q -c "select rowbranch.enable('renamed'), rowbranch.enable('loose')" > /dev/null
behind_the_gate -c "alter trigger one on renamed rename to two"
beside "a table out of step is brought in step by both" "comment on table other is 'followed'" "$the_second_waits" "comment on table plain is 'beside another that follows'"
names=$(named_on_the_layer)

behind_the_gate -c "alter trigger two on renamed rename to three"
beside "a table out of step is written, one in step is altered and a branch is made" \
  "insert into renamed values (1); lock table loose, $(kept_beside layer loose) in access exclusive mode; lock table rowbranch.branch_list in row exclusive mode" "obj_description('plain'::regclass) = 'beside a writer'" "comment on table plain is 'beside a writer'"
names=$names,$(named_on_the_layer)

history=$(kept_beside history renamed)
beside "storage is altered while it is dropped" "select rowbranch.disable('renamed')" "$the_second_waits" "do \$\$ begin perform rowbranch.alter_as_the_owner('$history', 'ADD COLUMN late int'); end \$\$"

q -c "select rowbranch.enable('high'), rowbranch.enable('low')" > /dev/null
behind_the_gate -c "alter table high add late int" -c "alter table low add late int" \
  -c "do \$\$ begin for i in 1..90 loop execute 'alter table low set (fillfactor = ' || 10 + i || ')'; end loop; end \$\$"
beside "two tables out of step are brought in step while their storage is locked" "lock table $(kept_beside layer low) in access exclusive mode" "$the_second_waits" "comment on table plain is 'beside storage'" \
  "lock table $(kept_beside layer high), $(kept_beside history low) in access exclusive mode"
beside "a table is disabled while its storage is locked" "lock table $(kept_beside layer low) in access exclusive mode" "$the_second_waits" "do \$\$ begin perform rowbranch.disable('low'); end \$\$" \
  "lock table $(kept_beside history low) in access exclusive mode"

q -c "insert into parent values (1)" -c "select rowbranch.enable('parent'), rowbranch.enable('child')" -c "select rowbranch.create_branch('b')" -c "delete from parent" -c "select rowbranch.drop_branch('b')" > /dev/null
beside "a table is enabled while the one its key references is locked and then altered" "comment on table parent is 'held'" "exists (select from rowbranch.enabled where relid = 'second_child'::regclass)" "do \$\$ begin perform rowbranch.enable('second_child'); end \$\$" \
  "alter table parent add late int"
beside "a table is disabled while the one its key references is altered" "alter table parent add later int" "not exists (select from rowbranch.enabled where relid = 'child'::regclass)" "do \$\$ begin perform rowbranch.disable('child'); end \$\$"
beside "a table is disabled above READ COMMITTED while one that no key joins to it is locked" "lock table loose in access exclusive mode" "not exists (select from rowbranch.enabled where relid = 'second_child'::regclass)" "begin isolation level repeatable read; do \$\$ begin perform rowbranch.disable('second_child'); end \$\$; commit"
left=$(q -c "select count(*) from rowbranch.tables_to_look_at(array(select e from rowbranch.enabled e where e.relid = 'parent'::regclass))")
beside "a table is enabled while a branch is dropped" "lock table rowbranch.branch_list in row exclusive mode" "$the_second_waits" "do \$\$ begin perform rowbranch.enable('child'); end \$\$" \
  "lock table $(kept_beside layer parent) in row exclusive mode"
beside "a table and the one its key references are disabled together" "select rowbranch.disable('child')" "$the_second_waits" "alter table parent add latest int" "select rowbranch.disable('parent')"

after_the_snapshot() {
  local scene=$1 answer_wanted=$3 answer
  answer=$(BESIDE=$2 PGDATABASE=$db q -c "begin isolation level repeatable read" -c "select from plain" -c '\! psql -X -q -v ON_ERROR_STOP=1 -c "$BESIDE" 2>&1 > /dev/null' -c "$4" -c "${5:-select from plain where false}" -c "commit" 2>&1) || true
  if [ "$answer" != "$answer_wanted" ]; then
    echo "following_beside_ddl: above READ COMMITTED, $scene: '$answer'"
    wrong=$((wrong + 1))
  fi
}
q > /dev/null <<SQL
create table enabled_late (id int primary key);
create table dropped_late (id int primary key);
create table looked_from (id int primary key);
create table attached_late (id int primary key);
create table parted (id int primary key) partition by range (id);
create table over_periods (seat int4range, during int4range, primary key (seat, during without overlaps));
create function look() returns event_trigger language plpgsql as '
begin
  if exists (select from public.plain) or exists (select from pg_class where relname = ''made_meanwhile'') then
    raise exception ''an event trigger read what was added after the snapshot'' using errcode = ''P0002'';
  end if;
end';
alter event trigger rowbranch_keep_in_step disable;
alter table loose add late int;
alter event trigger rowbranch_keep_in_step enable always;
SQL
after_the_snapshot "a table out of step is disabled meanwhile" "select rowbranch.disable('loose')" "" "comment on table plain is 'after a disable'"
q -c "create table listed (id int primary key)" -c "select rowbranch.enable('listed')" > /dev/null
after_the_snapshot "a table is disabled meanwhile and the enabled tables are listed" "select rowbranch.disable('listed')" "1" "select count(*) from rowbranch.enabled_tables() where relid = 'listed'::regclass"
after_the_snapshot "a table enabled meanwhile gets a column" "select rowbranch.enable('enabled_late')" "" "alter table enabled_late add late int"
written=$(q -c "insert into enabled_late values (1, 2) returning id, late" 2>&1) || true
after_the_snapshot "a table enabled meanwhile is dropped" "select rowbranch.enable('dropped_late')" "" "drop table dropped_late"
after_the_snapshot "a table with a key over periods is dropped meanwhile" "drop table over_periods" "" "select named from rowbranch.keys_over_periods_not_held(array[$(q -c "select 'over_periods'::regclass::oid")]::regclass[])"
after_the_snapshot "a table enabled meanwhile is made a partition" "select rowbranch.enable('attached_late')" "ERROR:  42809" "alter table parted attach partition attached_late for values from (0) to (9)"
after_the_snapshot "a table is disabled under a branch made meanwhile" "select rowbranch.create_branch('b')" "ERROR:  RB400" "do \$\$ begin perform rowbranch.disable('enabled_late'); end \$\$"
after_the_snapshot "a table is enabled and a row and a table are added meanwhile" "create table made_meanwhile (); create event trigger look on ddl_command_end execute function look(); insert into plain values (1)" $'|\n0' \
  "select rowbranch.enable('looked_from'), rowbranch.create_branch('c')" "select count(*) from pg_class where relname = 'made_meanwhile'"

q > /dev/null <<SQL
drop event trigger look;
select rowbranch.drop_branch('b'), rowbranch.drop_branch('c');
create table keyed (id varchar(9) primary key, qty int, early int);
insert into keyed values ('a', 1), ('b', 1);
select rowbranch.enable('keyed');
SQL
after_the_snapshot "the key of a table read by a branch made meanwhile takes another type" "select rowbranch.create_branch('d'); update keyed set qty = 2 where id = 'a'; delete from keyed where id = 'b'" "" "alter table keyed alter id type text"
kept=$(q -c "set rowbranch.branch = 'd'" -c "select string_agg(id || qty, ',' order by id) from keyed")
behind_the_gate -c "alter table keyed drop early"
beside "a table out of step is rewritten while another session brings it in step" "lock table $(kept_beside layer keyed) in access exclusive mode" "$the_second_waits" "alter table keyed alter qty type bigint" \
  "comment on table plain is 'beside a rewrite'"

q > /dev/null <<SQL
select rowbranch.drop_branch('d');
create table referenced (id int primary key);
create table referencing (id int primary key, qty int, referenced int references referenced, limited int check (limited > 0), loose int);
insert into referenced values (1);
insert into referencing values (1, 1, 1, 1, null), (2, 2, 1, 2, 2);
alter table referencing add not null loose not valid;
create cast (int as date) without function;
create table asked (id int primary key, second int not null, day int, qty int, twice int generated always as (qty * 2) virtual);
select rowbranch.enable('referenced'), rowbranch.enable('referencing'), rowbranch.enable('asked');
SQL
q -c "alter table referencing alter qty type bigint"
remade=$(q -c "select 'checks ' || sum((select count(*) from rowbranch.checks_out_of_step(array[e]))) || ', not null ' || sum((select count(*) from rowbranch.not_null_out_of_step(e.relid, e.layer))) || ', triggers ' || sum((select count(*) from rowbranch.layer_triggers_out_of_step(array[e])))
  from rowbranch.enabled e where e.relid in ('referenced'::regclass, 'referencing'::regclass)")
beside "a branch is made while a table is rewritten" "alter table referencing alter qty type int" "$the_second_waits" "do \$\$ begin perform rowbranch.create_branch('r'); end \$\$"
checked=$(q -c "set rowbranch.branch = 'r'" -c "delete from referencing where loose is null returning id" -c "update referencing set limited = -7" 2>&1) || true
q -c "select rowbranch.drop_branch('r')" > /dev/null
for change in "alter qty set not null" "drop constraint asked_pkey, add primary key (second)" "alter day type date using day::date" "alter twice set expression as (qty * 3), alter twice set not null"; do
  beside "the list of branches is held by a session that comes to the storage: $change" "lock table rowbranch.branch_list in row exclusive mode" "$the_second_waits" "alter table asked $change" \
    "lock table $(kept_beside layer asked) in row exclusive mode"
done
beside "a tag is made while a table that a key joins to another is rewritten again" "lock table rowbranch.branch_list in share mode" "$the_second_waits" "do \$\$ begin perform rowbranch.create_tag('rewritten'); end \$\$" \
  "alter table referencing alter qty type int"
q > /dev/null <<SQL
select rowbranch.drop_tag('rewritten');
create table named (id int primary key);
insert into named values (1);
create table naming (id int primary key, named int);
alter table naming add constraint names foreign key (named) references named not valid;
select rowbranch.enable('named'), rowbranch.enable('naming');
alter event trigger rowbranch_keep_in_step disable;
alter table naming validate constraint names;
alter event trigger rowbranch_keep_in_step enable always;
SQL
PGAPPNAME=third q -c "begin" -c "lock table naming in share update exclusive mode" -c "$(until_it_is_so "exists (select from pg_stat_activity where application_name = 'first' and wait_event = 'PgSleep')")" -c "commit" > /dev/null &
q -c "$(until_it_is_so "exists (select from pg_locks where relation = 'naming'::regclass and mode = 'ShareUpdateExclusiveLock' and granted)")"
beside "a key is followed above READ COMMITTED while the table it references is disabled" "select rowbranch.disable('named')" "$the_second_waits" "begin isolation level repeatable read; comment on table plain is 'beside a key'; commit"
wait
q > /dev/null <<SQL
create domain bag as int[];
create table top_parent (v16 bag);
create table middle () inherits (top_parent);
select format('create table joined (id int primary key, %s, v16 bag, unique nulls not distinct (%s, v16) deferrable)', string_agg(format('v%s int[]', n), ', '), string_agg(format('v%s', n), ', ')) from generate_series(1, 15) n \\gexec
select rowbranch.enable('joined'), rowbranch.create_branch('j');
SQL
beside "the type of a column is changed through a parent that another session gives a child" "alter table joined inherit middle" "$the_second_waits" "do \$\$ begin
  alter table top_parent alter v16 type int[];
  raise exception 'the change was not refused';
exception when feature_not_supported then if sqlerrm !~ 'under .joined_' then raise; end if;
end \$\$"
q > /dev/null <<SQL
create table noted (id int primary key, qty int);
select rowbranch.enable('noted');
create function does_nothing() returns event_trigger language plpgsql as 'begin end';
SQL
for i in $(seq 1500); do echo "create event trigger comes_and_goes on ddl_command_end when tag in ('CREATE SCHEMA') execute function does_nothing(); drop event trigger comes_and_goes;"; done > "$w/event_triggers"
q -f "$w/event_triggers" > "$w/first" 2>&1 &
made=$!
rewritten_beside=0
while kill -0 "$made" 2>/dev/null; do
  q -c "begin; alter table noted alter qty type bigint; rollback" > "$w/second" 2>&1 || break
  rewritten_beside=$((rewritten_beside + 1))
done
wait "$made" || true
if [ -s "$w/first" ] || [ -s "$w/second" ] || [ "$rewritten_beside" -lt 3 ]; then
  echo "following_beside_ddl: after $rewritten_beside rewrites beside a session that makes event triggers one answered '$(cat "$w/second")' and the other '$(tail -1 "$w/first")'"
  wrong=$((wrong + 1))
fi
dropdb "$db"
echo "following_beside_ddl: DDL that brings another table in step beside a second session: wrong=$wrong names=$names left_out_of_step_by_a_disable=$left written_after_the_column=$written kept_for_a_branch=$kept left_out_of_step_by_a_rewrite=$remade changed_on_a_branch_made_beside_a_rewrite=${checked//$'\n'/ }"
if [ "$wrong" = 0 ] && [ "$names" = two,three ] && [ "$left" = 0 ] && [ "$written" = '1|2' ] && [ "$kept" = a1,b1 ] && [ "$remade" = "checks 0, not null 0, triggers 0" ] && [ "$checked" = $'1\nERROR:  23514' ]; then echo "following_beside_ddl: PASS"; else echo "following_beside_ddl: FAIL"; exit 1; fi
