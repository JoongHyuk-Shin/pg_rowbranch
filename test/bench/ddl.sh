#!/bin/bash
set -euo pipefail
secs=${SECS:-10}
reps=${REPS:-3}
w=$(mktemp -d)
export PGUSER=${PGUSER:-postgres}
printf 'CREATE TABLE gate_probe (id integer);\nDROP TABLE gate_probe;\n' > "$w/pair.sql"

pairs() {
  local db=$1 rep res out=""
  for rep in $(seq "$reps"); do
    res=$(pgbench -n -c 1 -j 1 -T "$secs" -f "$w/pair.sql" "$db" 2>&1)
    out="$out $(echo "$res" | awk '/latency average/ {print $4}')"
  done
  echo "ms per pair of statements, each of $reps runs:$out"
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

for db in rowbranch_ddl_plain rowbranch_ddl; do dropdb --if-exists "$db" 2>/dev/null; createdb "$db"; done
psql -X -q -At -d rowbranch_ddl -c 'create extension pg_rowbranch'
echo "bench ddl secs=$secs reps=$reps clients=1 statements='CREATE TABLE gate_probe (id integer); DROP TABLE gate_probe;' server=$(psql -X -q -At -d rowbranch_ddl -c 'show server_version')"
echo "database without the extension: $(pairs rowbranch_ddl_plain)"
echo "extension, $(with_enabled_tables rowbranch_ddl 0): $(pairs rowbranch_ddl)"
echo "extension, $(with_enabled_tables rowbranch_ddl 10): $(pairs rowbranch_ddl)"
echo "extension, $(with_enabled_tables rowbranch_ddl 100): $(pairs rowbranch_ddl)"
psql -X -q -At -d rowbranch_ddl -c "select rowbranch.create_branch('held')" > /dev/null
echo "extension, $(with_enabled_tables rowbranch_ddl 100), 1 branch: $(pairs rowbranch_ddl)"
echo "database without the extension, again: $(pairs rowbranch_ddl_plain)"
dropdb rowbranch_ddl
dropdb rowbranch_ddl_plain
