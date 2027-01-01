#!/bin/bash
set -euo pipefail
db=${CHECK_DB:-rowbranch_not_preloaded}
enabled=${db}_enabled
owner=${db}_owner
export PGUSER=${PGUSER:-postgres}

if [ "${1:-}" = make_the_tables ]; then
  dropdb --if-exists "$enabled" 2>/dev/null
  createdb "$enabled"
  psql -X -q -v ON_ERROR_STOP=1 -v owner="$owner" -d "$enabled" > /dev/null <<'SQL'
create extension pg_rowbranch;
create table t (id integer primary key, v integer);
create table p (id integer not null, v integer) partition by range (id);
create table apart (id integer not null, v integer, x integer);
create table held (id integer primary key, v integer);
select rowbranch.enable('t'), rowbranch.enable('held');
create function run_without_catalog_hooks(statement text) returns void language c as 'rowbranch_test', 'run_without_catalog_hooks';
select run_without_catalog_hooks('create table kid_there () inherits (held)');
create table part (id integer primary key, v integer);
select rowbranch.enable('part');
select run_without_catalog_hooks('alter table p attach partition part for values from (0) to (10)');
create table town (id integer primary key) partition by range (id);
create table town_1 partition of town for values from (0) to (10);
create table town_2 partition of town for values from (10) to (20);
insert into town values (1), (11);
create table quay (id integer primary key) partition by range (id);
create table quay_1 partition of quay for values from (0) to (10);
create table trip (id integer primary key, town_id integer references town);
create domain label as text;
create function with_half_a_path(value text) returns text language plpgsql immutable set search_path = public as $$ begin return value::label; end $$;
create table named (id integer primary key, name text);
create unique index on named (with_half_a_path(name));
insert into named values (1, 'one');
create function as_the_owner(statement text) returns void language plpgsql security definer as $$ begin execute statement; end $$;
create function is_told(value text) returns boolean language plpgsql as $$ begin raise warning 'told %', value; return true; end $$;
drop role if exists :owner;
create role :owner;
alter table named owner to :owner;
alter function as_the_owner owner to :owner;
grant usage on schema rowbranch to :owner;
grant execute on function rowbranch.merge(text) to :owner;
select rowbranch.enable('trip'), rowbranch.enable('named');
select rowbranch.create_branch('b'), rowbranch.create_branch('named');
insert into trip values (2, 11);
set rowbranch.branch = 'b';
insert into trip values (1, 1);
set rowbranch.branch = 'named';
update named set name = 'one more';
create function runs_inside() returns event_trigger language plpgsql as 'declare
  inside text := current_setting(''inside.runs'', true);
begin
  perform set_config(''inside.runs'', '''', false);
  if inside <> '''' then execute inside; end if;
end';
create event trigger then_runs_inside on ddl_command_start execute function runs_inside();
SQL
  exit 0
fi

wanted='ERROR:  pg_rowbranch must be loaded through shared_preload_libraries
HINT:  Add pg_rowbranch to the setting shared_preload_libraries and restart the server.'
dropdb --if-exists "$db" 2>/dev/null
createdb "$db"
said=$(psql -X -q -v SHOW_CONTEXT=never -d "$db" -c 'CREATE EXTENSION pg_rowbranch' 2>&1 || true)
echo "not_preloaded: said=$said"
joined=
for statement in 'alter table p attach partition t default' 'create table kid () inherits (t)' 'alter table apart inherit t' \
  'create schema s create table kid () inherits (public.t)' "do \$\$ begin execute 'create table kid () inherits (t)'; exception when division_by_zero then null; end \$\$" \
  'alter table apart alter column x type bigint, inherit t' 'alter table apart add column w integer' 'alter table held add column w integer' 'alter table kid_there add column x integer'; do
  answer=$(psql -X -q -v VERBOSITY=sqlstate -d "$enabled" -c "$statement" 2>&1 || true)
  joined+="${answer:-done} "
done
written=$(psql -X -q -v VERBOSITY=sqlstate -d "$enabled" -c "set rowbranch.branch = 'b'" -c 'insert into part values (1, 1)' 2>&1 || true)
links=$(psql -X -q -At -d "$enabled" -c 'select count(*) from pg_inherits')
taken_off=
for statement in 'alter table town detach partition town_1' 'alter table town detach partition town_1 concurrently' \
  'set session_replication_role = replica; alter table town detach partition town_1' 'alter table town rename to city' 'alter table city rename to town' \
  'do $$ begin perform rowbranch.note_a_partition_taken_off(); end $$'; do
  answer=$(psql -X -q -At -v VERBOSITY=sqlstate -d "$enabled" -c "$statement" 2>&1 || true)
  taken_off+="${answer:-done} "
done
on_the_branch=
inside="set inside.runs = 'alter table apart set (fillfactor = 100)';"
fails_inside="set inside.runs = 'do \$\$ begin alter table apart drop column gone; exception when undefined_column then null; end \$\$';"
for statement in 'alter table town detach partition town_2' "$inside alter table town detach partition town_2" 'alter table held add column y integer; select id from trip' \
  "$inside create table fresh (id integer); select id from trip" "$fails_inside create table fresher (id integer); select id from trip"; do
  answer=$(psql -X -q -At -v VERBOSITY=sqlstate -d "$enabled" -c "set rowbranch.branch = 'b'; $statement" 2>&1 || true)
  on_the_branch+="${answer:-done} "
done
asked=$(psql -X -q -At -d "$enabled" -c "set track_functions = 'all'" -c begin -c 'alter table quay detach partition quay_1' \
  -c 'create temp table kept (id integer primary key) on commit drop' -c 'create temp table keeps (id integer references kept) on commit drop' -c commit \
  -c 'select pg_stat_force_next_flush()' -c "select count(*) from pg_stat_user_functions where funcname = 'refuse_to_take_a_partition_off'" 2>&1 | tail -n 1)
echo "not_preloaded: a partition that a branch references taken off in three ways, two renames and a call by hand, each the first of its session: said='$taken_off'"
echo "not_preloaded: a partition that main references taken off from a session on a branch, alone and around another ALTER TABLE, and the row the session reads behind an ALTER TABLE, around one and around one that fails: said='$on_the_branch'"
echo "not_preloaded: a partition with no key to it taken off and then temporary keys dropped with their transaction: asked=$asked"
echo "not_preloaded: statements that join an enabled table, and three that join nothing, each the first of its session: said='$joined' links=$links"
echo "not_preloaded: a row for an enabled partition from a session on a branch: said='$written'"
bound=$(psql -X -q -At -d "$enabled" -c 'select count(*) from rowbranch.bound_roles()' 2>&1 || true)
echo "not_preloaded: bound roles listed by the statement that loads the library: said='$bound'"
computed=$(psql -X -q -At -v VERBOSITY=sqlstate -d "$enabled" <<'SQL' 2>&1 || true
create domain pg_temp.label as text check (is_told(value));
select as_the_owner($$ select rowbranch.merge('named') $$);
set rowbranch.branch = 'named';
select as_the_owner($$ update named set name = 'two' where id = 1 $$);
SQL
)
computed=${computed//$'\n'/ }
echo "not_preloaded: a merge and a write on a branch with the rights of the owner: said='$computed'"
loaded=$(psql -X -q -At -d "$db" <<'SQL' 2>&1 || true
create function loads_it() returns text language plpgsql set search_path = public as $$ begin load 'pg_rowbranch'; return 'loaded'; end $$;
create function under_a_path() returns text language sql set search_path = public as $$ select 'alive' $$;
\c
begin;
select loads_it();
select under_a_path();
commit;
SQL
)
loaded=${loaded//$'\n'/ }
echo "not_preloaded: the first function of a session that sets a path loads the library: said='$loaded'"
if [ "$said" != "$wanted" ] || [ "${joined//ERROR:  /}" != '42809 42809 42809 42809 42809 42809 done done done ' ] || [ "$links" != 8 ] || [ "$written" != 'ERROR:  55000' ] || \
  [ "$taken_off" != 'ERROR:  23503 ERROR:  23503 ERROR:  23503 done done ERROR:  39P03 ' ] || \
  [ "$on_the_branch" != 'ERROR:  23503 ERROR:  23503 1 1 1 ' ] || [ "$asked" != 0 ] || [ "$bound" != 0 ] || \
  [ "$computed" != 'ERROR:  55000 ERROR:  55000' ] || [ "$loaded" != 'loaded alive' ]; then
  echo "not_preloaded: FAIL"
  exit 1
fi
echo "not_preloaded: PASS"
