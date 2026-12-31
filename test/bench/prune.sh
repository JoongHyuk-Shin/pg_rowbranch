#!/bin/bash
set -euo pipefail
rows=${ROWS:-1000000}
secs=${SECS:-5}
reps=${REPS:-3}
db=rowbranch_bench
w=$(mktemp -d)
export PGUSER=${PGUSER:-postgres}
q() { psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" "$@"; }
ms() { psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" -c '\timing on' -c "$1" 2>&1 | paste -sd' ' | sed 's/Time: \([0-9.]*\) ms.*/took \1 ms/'; }
kept() { q -c "select 'versions=' || (select count(*) from $history) || ' bytes=' || pg_relation_size('$history') || ' with_indexes=' || pg_total_relation_size('$history')"; }
one_row() {
  local out=()
  for _ in $(seq "$reps"); do
    out+=("$(pgbench -n -c 1 -T "$secs" -f "$w/one.sql" "$db" 2>&1 | awk '/latency average/ {print $4}')")
  done
  echo "${out[*]}"
}

for round in $(seq "$reps"); do
  dropdb --if-exists "$db" 2>/dev/null
  createdb "$db"
  q > /dev/null <<SQL
create extension pg_rowbranch;
create table t (id bigint primary key, k int not null, v int not null, pad text not null);
insert into t select g, g % 100000, 0, repeat('x', 60) from generate_series(1, $rows) g;
create index on t (k);
select rowbranch.enable('t');
alter table t set (autovacuum_enabled = off);
SQL
  history=$(q -c "select history from rowbranch.enabled")
  q -c "alter table $history set (autovacuum_enabled = off)" -c "vacuum analyze"
  printf '\\set id random(1, %d)\nUPDATE t SET v = v + 1 WHERE id = :id;\n' "$rows" > "$w/one.sql"
  echo "bench prune round=$round rows=$rows server=$(q -c 'show server_version')"
  [ "$round" != 1 ] || echo "update of one row on main, ms, no history: $(one_row)"
  q -c "truncate $history"
  echo "update of every row on main: $(ms 'update t set v = v + 1'); $(kept)"
  [ "$round" != 1 ] || echo "update of one row on main, ms, beside a version of every row: $(one_row)"
  echo "prune without a branch or a tag: $(ms "select rowbranch.prune('t')"); $(kept)"
  [ "$round" != 1 ] || echo "update of one row on main, ms, after the prune: $(one_row)"
  echo "vacuum of the history: $(ms "vacuum $history"); $(kept)"
  [ "$round" != 1 ] || echo "update of one row on main, ms, after the vacuum: $(one_row)"
  q -c "select rowbranch.prune()" -c "vacuum $history" -c "vacuum t" -c "select rowbranch.create_tag('read')" > /dev/null
  q -c "update t set v = v + 1" -c "select rowbranch.create_tag('dropped')" -c "update t set v = v + 1" -c "select rowbranch.drop_tag('dropped')" > /dev/null
  echo "two versions of every row, a tag reads one of them: $(kept)"
  echo "prune beside the tag: $(ms "select rowbranch.prune('t')"); $(kept)"
  echo "a second prune beside the tag: $(ms "select rowbranch.prune('t')")"
  echo "what the tag reads: $(PGOPTIONS='-c rowbranch.branch=read' q -c 'select count(*), count(distinct v) from t')"
done
dropdb "$db"
