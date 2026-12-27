#!/bin/bash
set -euo pipefail
db=${CHECK_DB:-rowbranch_not_preloaded}
enabled=${db}_enabled
export PGUSER=${PGUSER:-postgres}

if [ "${1:-}" = make_the_tables ]; then
  dropdb --if-exists "$enabled" 2>/dev/null
  createdb "$enabled"
  psql -X -q -v ON_ERROR_STOP=1 -d "$enabled" > /dev/null <<'SQL'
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
select rowbranch.create_branch('b');
SQL
  exit 0
fi

wanted='ERROR:  pg_rowbranch must be loaded through shared_preload_libraries'
dropdb --if-exists "$db" 2>/dev/null
createdb "$db"
said=$(psql -X -q -d "$db" -c 'CREATE EXTENSION pg_rowbranch' 2>&1 || true)
echo "not_preloaded: said=$(head -n 1 <<< "$said")"
joined=
for statement in 'alter table p attach partition t default' 'create table kid () inherits (t)' 'alter table apart inherit t' \
  'create schema s create table kid () inherits (public.t)' "do \$\$ begin execute 'create table kid () inherits (t)'; exception when division_by_zero then null; end \$\$" \
  'alter table apart alter column x type bigint, inherit t' 'alter table apart add column w integer' 'alter table held add column w integer' 'alter table kid_there add column x integer'; do
  answer=$(psql -X -q -v VERBOSITY=sqlstate -d "$enabled" -c "$statement" 2>&1 || true)
  joined+="${answer:-done} "
done
written=$(psql -X -q -v VERBOSITY=sqlstate -d "$enabled" -c "set rowbranch.branch = 'b'" -c 'insert into part values (1, 1)' 2>&1 || true)
links=$(psql -X -q -At -d "$enabled" -c 'select count(*) from pg_inherits')
echo "not_preloaded: statements that join an enabled table, and three that join nothing, each the first of its session: said='$joined' links=$links"
echo "not_preloaded: a row for an enabled partition from a session on a branch: said='$written'"
if [ "$(head -n 1 <<< "$said")" != "$wanted" ] || [ "${joined//ERROR:  /}" != '42809 42809 42809 42809 42809 42809 done done done ' ] || [ "$links" != 2 ] || [ "$written" != 'ERROR:  55000' ]; then
  echo "not_preloaded: FAIL"
  exit 1
fi
echo "not_preloaded: PASS"
