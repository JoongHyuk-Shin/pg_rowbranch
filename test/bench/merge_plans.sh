#!/bin/bash
set -euo pipefail
rows=${ROWS:-1000000}
extra=${EXTRA_COLUMNS:-0}
changed=${CHANGED:-10000}
db=rowbranch_bench
export PGUSER=${PGUSER:-postgres}
q() { psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" "$@"; }
on() { PGOPTIONS="-c rowbranch.branch=$1" psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" -c "$2"; }
explained_merge() {
  psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" 2>&1 <<SQL | grep -vE '^(CONTEXT|PL/pgSQL function|SQL statement|SQL function)' | cut -c1-300
load 'auto_explain';
set auto_explain.log_min_duration = '${SLOWER_THAN_MS:-5}ms';
set auto_explain.log_analyze = on;
set auto_explain.log_nested_statements = on;
set auto_explain.log_timing = on;
set client_min_messages = log;
\timing on
select rowbranch.merge('work');
SQL
}

dropdb --if-exists "$db" 2>/dev/null
createdb "$db"
q > /dev/null <<SQL
create extension pg_rowbranch;
create table t (id bigint primary key, k int not null, v int not null, pad text not null$(for i in $(seq "$extra"); do printf ", c%s text default 'value %s'" "$i" "$i"; done));
insert into t select g, g % 100000, 0, repeat('x', 60) from generate_series(1, $rows) g;
create index on t (k);
select rowbranch.enable('t');
vacuum analyze;
select rowbranch.create_branch('work');
SQL
echo "plans of the statements of a merge rows=$rows extra_columns=$extra server=$(q -c 'show server_version')"
for state in "nothing analyzed since the table was enabled" "nothing analyzed, second merge" "after ANALYZE of the database"; do
  if [ "$state" = "after ANALYZE of the database" ]; then q -c "analyze" > /dev/null; fi
  on work "update t set v = v + 1 where id % ($rows / $changed) = 1" > /dev/null
  echo "== merge of $changed updated rows, $state"
  explained_merge
done
dropdb "$db"
