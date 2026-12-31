#!/bin/bash
set -euo pipefail
secs=${SECS:-10}
reps=${REPS:-3}
w=$(mktemp -d)
export PGUSER=${PGUSER:-postgres}
printf 'CREATE TABLE gate_probe (id integer);\nDROP TABLE gate_probe;\n' > "$w/pair.sql"
printf "COMMENT ON TABLE beside IS 'x';\n" > "$w/comment.sql"
printf 'ALTER TABLE held_1 ALTER a SET DEFAULT 1;\n' > "$w/alter.sql"

new_database() {
  dropdb --if-exists "$1" 2>/dev/null
  createdb "$1"
  psql -X -q -v ON_ERROR_STOP=1 -At -d "$1" <<'SQL'
set allow_system_table_mods = on;
select format('alter table %s set (autovacuum_enabled = false)', oid::regclass)
  from pg_class
 where relnamespace = 'pg_catalog'::regnamespace and relkind = 'r' and not relisshared
\gexec
SQL
}
pairs() {
  latencies "$1" pair.sql "pair of statements"
}
latencies() {
  local db=$1 script=$2 unit=$3 state=${4:-analyzed} rep res out="" known
  for rep in $(seq "$reps"); do
    [ "$state" = unanalyzed ] || psql -X -q -v ON_ERROR_STOP=1 -d "$db" -c 'vacuum analyze'
    res=$(pgbench -n -c 1 -j 1 -T "$secs" -f "$w/$script" "$db" 2>&1)
    out="$out $(echo "$res" | awk '/latency average/ {print $4}')"
  done
  known=$(psql -X -q -At -d "$db" -c "select format('pg_class rows known=%s autoanalyzed=%s', c.reltuples, (select sum(autoanalyze_count) from pg_stat_sys_tables where schemaname = 'pg_catalog')) from pg_class c where c.oid = 'pg_class'::regclass")
  echo "ms per $unit, each of $reps runs:$out ($state, $known)"
}
prepared_statements_run_once() {
  local db=$1 number=$2 behind=$3 rep out="" n
  {
    echo "\\o /dev/null"
    for n in $(seq "$number"); do echo "PREPARE read_$n (integer) AS SELECT a FROM held_$((n % 100 + 1)) WHERE id = \$1 AND $n > 0;"; done
    for n in $(seq "$number"); do echo "EXECUTE read_$n (1);"; done
    echo "$behind"
    echo "SELECT clock_timestamp() AS started \\gset"
    for n in $(seq "$number"); do echo "EXECUTE read_$n (1);"; done
    echo "\\o"
    echo "SELECT round(extract(epoch FROM clock_timestamp() - :'started') * 1000, 1);"
  } > "$w/prepared.sql"
  for rep in $(seq "$reps"); do out="$out $(psql -X -q -At -v ON_ERROR_STOP=1 -d "$db" -f "$w/prepared.sql")"; done
  echo "each of $reps runs:$out"
}
with_enabled_tables() {
  local db=$1 wanted=$2
  psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" > /dev/null <<SQL
select format('create table held_%s (id integer primary key, a integer, b text, c timestamptz, d numeric, e boolean, f integer, g text)', n)
  from generate_series(1, $wanted) n
 where to_regclass(format('held_%s', n)) is null
\gexec
select rowbranch.enable(format('held_%s', n)::regclass)
  from generate_series(1, $wanted) n
 where not exists (select 1 from rowbranch.enabled where relid = format('held_%s', n)::regclass);
SQL
  echo "enabled tables=$(psql -X -q -At -d "$db" -c 'select count(*) from rowbranch.enabled')"
}

with_checked_tables() {
  local db=$1 wanted=$2
  psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" > /dev/null <<SQL
select format('create table checked_%s (id integer primary key, a integer check (a > 0), b text, c timestamptz, twice integer generated always as (a * 2) stored)', n)
  from generate_series(1, $wanted) n
 where to_regclass(format('checked_%s', n)) is null
\gexec
select rowbranch.enable(format('checked_%s', n)::regclass)
  from generate_series(1, $wanted) n
 where not exists (select 1 from rowbranch.enabled where relid = format('checked_%s', n)::regclass);
SQL
  echo "enabled tables with a CHECK and a generated column=$(psql -X -q -At -d "$db" -c 'select count(*) from rowbranch.enabled')"
}

with_other_tables() {
  local db=$1 wanted=$2
  psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" > /dev/null <<SQL
alter event trigger rowbranch_keep_in_step disable;
select format('create table other_%s (a integer default 1, b integer default 2)', n) from generate_series(1, $wanted) n
\gexec
alter event trigger rowbranch_keep_in_step enable always;
SQL
  echo "other tables with two defaults each=$wanted"
}

for db in rowbranch_ddl_plain rowbranch_ddl rowbranch_ddl_unanalyzed rowbranch_ddl_checked rowbranch_ddl_beside; do new_database "$db"; done
psql -X -q -At -d rowbranch_ddl -c 'create extension pg_rowbranch'
echo "bench ddl secs=$secs reps=$reps clients=1 statements='CREATE TABLE gate_probe (id integer); DROP TABLE gate_probe;' server=$(psql -X -q -At -d rowbranch_ddl -c 'show server_version')"
echo "database without the extension: $(pairs rowbranch_ddl_plain)"
echo "extension, $(with_enabled_tables rowbranch_ddl 0): $(pairs rowbranch_ddl)"
echo "extension, $(with_enabled_tables rowbranch_ddl 10): $(pairs rowbranch_ddl)"
echo "extension, $(with_enabled_tables rowbranch_ddl 100): $(pairs rowbranch_ddl)"
psql -X -q -At -d rowbranch_ddl -c "select rowbranch.create_branch('held')" > /dev/null
echo "extension, $(with_enabled_tables rowbranch_ddl 100), 1 branch: $(pairs rowbranch_ddl)"
for branch in main held; do
  echo "the same, ALTER TABLE held_1 ALTER a SET DEFAULT 1 from a session on $branch: $(PGOPTIONS="-c rowbranch.branch=$branch" latencies rowbranch_ddl alter.sql statement)"
done
for branch in main held; do
  for behind in "" "ALTER TABLE held_1 ALTER a SET DEFAULT 1;"; do
    echo "the same, 200 prepared statements run once from a session on $branch, behind '$behind': ms for all, $(PGOPTIONS="-c rowbranch.branch=$branch" prepared_statements_run_once rowbranch_ddl 200 "$behind")"
  done
done
echo "database without the extension, again: $(pairs rowbranch_ddl_plain)"
psql -X -q -At -d rowbranch_ddl_unanalyzed -c 'create extension pg_rowbranch'
echo "extension, $(with_enabled_tables rowbranch_ddl_unanalyzed 100): $(latencies rowbranch_ddl_unanalyzed pair.sql "pair of statements" unanalyzed)"
psql -X -q -At -d rowbranch_ddl_checked -c 'create extension pg_rowbranch' -c 'create table beside (id integer)'
for count in 0 100 300; do
  tables=$(with_checked_tables rowbranch_ddl_checked "$count")
  echo "extension, $tables: $(pairs rowbranch_ddl_checked)"
  echo "extension, $tables: $(latencies rowbranch_ddl_checked comment.sql "COMMENT ON TABLE")"
done
psql -X -q -At -d rowbranch_ddl_beside -c 'create extension pg_rowbranch' -c 'create table beside (id integer)'
tables=$(with_checked_tables rowbranch_ddl_beside 10)
for count in 0 5000; do
  others=$(with_other_tables rowbranch_ddl_beside "$count")
  echo "extension, $tables, $others: $(pairs rowbranch_ddl_beside)"
  echo "extension, $tables, $others: $(latencies rowbranch_ddl_beside comment.sql "COMMENT ON TABLE")"
done
dropdb rowbranch_ddl_beside
dropdb rowbranch_ddl_checked
dropdb rowbranch_ddl_unanalyzed
dropdb rowbranch_ddl
dropdb rowbranch_ddl_plain
