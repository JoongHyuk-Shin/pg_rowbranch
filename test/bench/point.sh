#!/bin/bash
set -euo pipefail
rows=${ROWS:-100000}
secs=${SECS:-5}
reps=${REPS:-5}
db=rowbranch_bench
w=$(mktemp -d)
export PGUSER=${PGUSER:-postgres}
q() { psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" "$@"; }
median() { printf '%s\n' "$@" | sort -g | sed -n "$(( ($# + 1) / 2 ))p"; }

dropdb --if-exists "$db" 2>/dev/null
createdb "$db"
q > /dev/null <<SQL
create extension pg_rowbranch;
create table t (id bigint primary key, v int not null, pad text not null);
insert into t select g, 0, repeat('x', 60) from generate_series(1, $rows) g;
select rowbranch.enable('t');
select rowbranch.create_branch('b1');
SQL
q -c "vacuum analyze"
printf '\\set id random(1, %d)\nSELECT v FROM t WHERE id = :id;\n' "$rows" > "$w/read.sql"

lat() {
  local branch=$1 proto=$2 out=()
  for _ in $(seq "$reps"); do
    out+=("$(PGOPTIONS="-c rowbranch.branch=$branch" pgbench -n -M "$proto" -c 1 -T "$secs" -f "$w/read.sql" "$db" 2>&1 | awk '/latency average/ {print $4}')")
  done
  median "${out[@]}"
}

echo "bench point rows=$rows secs=$secs reps=$reps server=$(q -c 'show server_version') one client, one row read by key, median latency in ms"
echo "main: simple=$(lat main simple) prepared=$(lat main prepared)"
echo "branch: simple=$(lat b1 simple) prepared=$(lat b1 prepared)"
dropdb "$db"
