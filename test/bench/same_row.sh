#!/bin/bash
set -euo pipefail
rows=${ROWS:-1000000}
many_secs=${MANY_SECS:-10}
db=rowbranch_bench
w=$(mktemp -d)
export PGUSER=${PGUSER:-postgres}
q() { psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" "$@"; }

dropdb --if-exists "$db" 2>/dev/null
createdb "$db"
q > /dev/null <<SQL
create extension pg_rowbranch;
create table p (id bigint primary key, k int not null, v int not null, pad text not null);
insert into p select g, g % 100000, 0, repeat('x', 60) from generate_series(1, $rows) g;
create index on p (k);
create table t (id bigint primary key, k int not null, v int not null, pad text not null);
insert into t select g, g % 100000, 0, repeat('x', 60) from generate_series(1, $rows) g;
create index on t (k);
select rowbranch.enable('t');
vacuum analyze;
checkpoint;
SQL
history=$(q -c "select history from rowbranch.enabled where relid = 't'::regclass")
many() {
  local tbl=$1 res
  printf 'UPDATE %s SET v = v + 1 WHERE id = 4200;\n' "$tbl" > "$w/run_many.sql"
  res=$(pgbench -n -c 8 -j 8 -T "$many_secs" --max-tries=1 --failures-detailed -f "$w/run_many.sql" "$db" 2>&1 || true)
  echo "processed=$(echo "$res" | awk '/number of transactions actually processed/ {print $6}') failed=$(echo "$res" | awk '/number of failed transactions/ {print $5}')"
}
records() { echo "history records of the row=$(q -c "select count(*) from $history where id = 4200") history bytes=$(q -c "select pg_total_relation_size('$history')")"; }

echo "bench same_row rows=$rows many_secs=$many_secs clients=8 server=$(q -c 'show server_version')"
echo "plain: $(many p)"
echo "main, no branch: $(many t) $(records)"
q -c "select rowbranch.create_branch('b1')" > /dev/null
echo "main, 1 branch: $(many t) $(records)"
echo "main, 1 branch, again: $(many t) $(records)"
for branch in b2 b3 b4 b5 b6 b7 b8; do q -c "select rowbranch.create_branch('$branch')" > /dev/null; done
echo "main, 8 branches: $(many t) $(records)"
echo "plain again: $(many p)"
beside_a_snapshot() {
  psql -X -q -At -d "$db" -c "begin isolation level repeatable read" -c "select count(*) from pg_class" -c "select pg_sleep($((many_secs + 2)))" -c "commit" > /dev/null &
  sleep 1
  many "$1"
  wait
}
echo "plain, beside a transaction that holds a snapshot: $(beside_a_snapshot p)"
echo "main, 8 branches, beside a transaction that holds a snapshot: $(beside_a_snapshot t) $(records)"
echo "main, 8 branches, after it ended: $(many t) $(records)"
echo "value check: main=$(q -c 'select v from t where id = 4200') branch b1=$(PGOPTIONS='-c rowbranch.branch=b1' psql -X -q -At -d "$db" -c 'select v from t where id = 4200') branch b8=$(PGOPTIONS='-c rowbranch.branch=b8' psql -X -q -At -d "$db" -c 'select v from t where id = 4200')"
dropdb "$db"
