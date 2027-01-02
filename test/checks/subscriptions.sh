#!/bin/bash
set -uo pipefail
export PGUSER=${PGUSER:-postgres}
source=rowbranch_source
copy=rowbranch_copy
target=rowbranch_target
failed=0
q() { local db=$1; shift; psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" "$@"; }
read_branch() { PGOPTIONS="-c rowbranch.branch=$2" q "$1" -c "select string_agg(id || ':' || a, ',' order by id) from t"; }
write_branch() { PGOPTIONS="-c rowbranch.branch=$2" q "$1" -c "$3"; }
expect() {
  if [ "$2" != "$3" ]; then
    echo "subscriptions: $1: expected '$2', got '$3'"
    failed=1
  fi
}
wait_for() {
  for _ in $(seq 100); do
    [ "$(q "$1" -c "$2" 2>/dev/null)" = t ] && return 0
    sleep 0.1
  done
  echo "subscriptions: waited in vain for: $2"
  failed=1
}
applied() { wait_for "$source" "select confirmed_flush_lsn >= '$(q "$source" -c 'select pg_current_wal_lsn()')' from pg_replication_slots where slot_name = '$1'"; }
let_go() {
  q "$1" -c "alter subscription $2 disable" -c "alter subscription $2 set (slot_name = none)" -c "drop subscription $2"
  wait_for "$source" "select not active from pg_replication_slots where slot_name = '$2'"
  q "$source" -c "select pg_drop_replication_slot('$2')" > /dev/null
}
connection="host=$PGHOST port=${PGPORT:-5432} dbname=$source user=$PGUSER"

createdb "$source"
createdb "$target"
q "$source" > /dev/null <<SQL
create extension pg_rowbranch;
create table t (id int primary key, a text);
insert into t select g, 'main' from generate_series(1, 5) g;
select rowbranch.enable('t'), rowbranch.create_branch('dev');
set client_min_messages = error;
create publication everything for all tables;
create publication one_table for table t where (id > 0);
select pg_create_logical_replication_slot('$copy', 'pgoutput');
SQL
write_branch "$source" dev "update t set a = 'dev' where id = 1; delete from t where id = 2; insert into t values (9, 'dev')"
createdb -T "$source" "$copy"
q "$copy" -c "create subscription $copy connection '$connection' publication everything with (create_slot = false, slot_name = '$copy', copy_data = false)" 2> /dev/null
q "$source" -c "update t set a = 'once' where id = 3" -c "update t set a = 'twice' where id = 3" -c "delete from t where id = 4" -c "insert into t values (6, 'new')" -c "select rowbranch.create_branch('later')" -c "update t set a = 'thrice' where id = 3" -c "delete from t where id = 5" -c "insert into t values (5, 'back')" -c "delete from t where id = 5" > /dev/null
write_branch "$source" dev "update t set a = 'again' where id = 1; insert into t values (10, 'dev')"
applied "$copy"
expect "rows of main in a copy of the database" "$(read_branch "$source" main)" "$(read_branch "$copy" main)"
expect "rows of a branch in a copy of the database" "1:dev,3:main,4:main,5:main,9:dev" "$(read_branch "$copy" dev)"
expect "branches in a copy of the database" "dev,main" "$(q "$copy" -c "select string_agg(name, ',' order by name) from rowbranch.branches()")"
q "$copy" -c "select rowbranch.create_branch('own')" > /dev/null || failed=1
let_go "$copy" "$copy"

q "$source" -c "alter database $source set rowbranch.branch = 'dev'" -c "alter database $source set debug_parallel_query = on" -c "select pg_create_logical_replication_slot('$target', 'pgoutput')" > /dev/null
q "$target" > /dev/null <<SQL
create extension pg_rowbranch;
create table noted (id int generated always as identity primary key, what text);
create function copied() returns int language plpgsql set rowbranch.branch = 'dev' as \$\$ begin insert into public.noted (what) values ('copied'); return 1; end \$\$;
create table t (id int primary key, a text, by_default int default copied());
create function tell(what text) returns void language plpgsql as \$\$ begin insert into public.noted (what) values (tell.what); end \$\$;
create function note() returns trigger language plpgsql as \$\$
declare
  rows_seen bigint;
begin
  execute 'select count(*) from public.t' into rows_seen;
  perform public.tell(tg_op || ' beside ' || rows_seen);
  return null;
end \$\$;
create trigger note after update on t for each row execute function note();
create function note_on_the_branch() returns trigger language plpgsql set rowbranch.branch = 'dev' as \$\$ begin perform public.tell('on the branch'); return null; end \$\$;
create trigger note_on_the_branch after update on t for each row execute function note_on_the_branch();
alter table t enable always trigger note, enable always trigger note_on_the_branch;
select rowbranch.enable('t'), rowbranch.enable('noted'), rowbranch.create_branch('dev');
alter database $target set rowbranch.branch = 'dev';
alter database $target set debug_parallel_query = on;
alter database $target set plan_cache_mode = force_generic_plan;
SQL
q "$target" -c "create subscription $target connection '$connection' publication one_table with (create_slot = false, slot_name = '$target')" 2> /dev/null
wait_for "$target" "select count(*) = 1 from pg_subscription_rel where srsubstate = 'r'"
expect "rows copied from a database set to a branch" "$(read_branch "$source" main)" "$(read_branch "$target" main)"
write_branch "$source" main "update t set a = 'last' where id = 6"
applied "$target"
expect "rows noted on main for a database set to a branch" "UPDATE beside 4" "$(write_branch "$target" main "select string_agg(what, ',') from noted")"
expect "rows noted by a function set to a branch" "copied,copied,copied,copied,on the branch" "$(write_branch "$target" dev "select string_agg(what, ',') from noted")"
write_branch "$source" main "truncate t"
applied "$target"
expect "rows of main after a published TRUNCATE" "" "$(read_branch "$target" main)"
let_go "$target" "$target"
if [ "$(q "$source" -c 'show server_version_num')" -ge 190000 ]; then
  for db in "$source" "$target"; do q "$db" -c "create sequence counted"; done
  q "$source" -c "select setval('counted', 77)" -c "create publication numbers for all sequences" -c "select pg_create_logical_replication_slot('numbers', 'pgoutput')" > /dev/null
  own_numbers() { q "$target" -c "select (select last_value from rowbranch.write_seq), (select last_value from rowbranch.layer_seq)"; }
  numbers_before=$(own_numbers)
  q "$target" -c "create subscription numbers connection '$connection' publication numbers with (create_slot = false)" 2> /dev/null
  wait_for "$target" "select last_value = 77 from counted"
  wait_for "$target" "select bool_and(srsubstate = 'r') from pg_subscription_rel"
  q "$target" -c "alter subscription numbers refresh publication"
  expect "sequences a subscription copies" counted "$(q "$target" -c "select string_agg(srrelid::regclass::text, ',' order by srrelid) from pg_subscription_rel")"
  expect "numbers of the extension beside a subscription to all sequences" "$numbers_before" "$(own_numbers)"
  let_go "$target" numbers
fi
expect "branch of a replication connection" main "$(psql -X -At "dbname=$source replication=database" -c "select rowbranch.session_branch()")"

for db in "$copy" "$target" "$source"; do
  dropdb "$db"
done
if [ "$failed" != 0 ]; then
  echo "subscriptions: FAIL"
  exit 1
fi
echo "subscriptions: PASS"
