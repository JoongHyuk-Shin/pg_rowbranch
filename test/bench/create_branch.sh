#!/bin/bash
set -euo pipefail
secs=${SECS:-10}
reps=${REPS:-3}
w=$(mktemp -d)
export PGUSER=${PGUSER:-postgres}
printf "SELECT rowbranch.create_branch('probe');\nSELECT rowbranch.drop_branch('probe');\n" > "$w/pair.sql"

pairs() {
  local db=$1 rep res made="" dropped=""
  for rep in $(seq "$reps"); do
    res=$(pgbench -n -r -c 1 -j 1 -T "$secs" -f "$w/pair.sql" "$db" 2>&1)
    made="$made $(echo "$res" | awk '/create_branch/ {print $1}')"
    dropped="$dropped $(echo "$res" | awk '/drop_branch/ {print $1}')"
  done
  echo "ms per create_branch, each of $reps runs:$made; ms per drop_branch:$dropped"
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

dropdb --if-exists rowbranch_made 2>/dev/null
createdb rowbranch_made
psql -X -q -At -d rowbranch_made -c 'create extension pg_rowbranch'
echo "bench create_branch secs=$secs reps=$reps clients=1 statements=\"SELECT rowbranch.create_branch('probe'); SELECT rowbranch.drop_branch('probe');\" each in its own transaction, tables of 8 columns and no rows, server=$(psql -X -q -At -d rowbranch_made -c 'show server_version')"
echo "$(with_enabled_tables rowbranch_made 1): $(pairs rowbranch_made)"
echo "$(with_enabled_tables rowbranch_made 10): $(pairs rowbranch_made)"
echo "$(with_enabled_tables rowbranch_made 100): $(pairs rowbranch_made)"
psql -X -q -At -d rowbranch_made -c "select rowbranch.create_branch('held')" > /dev/null
echo "$(with_enabled_tables rowbranch_made 100), 1 other branch: $(pairs rowbranch_made)"
dropdb rowbranch_made
