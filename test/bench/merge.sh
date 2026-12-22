#!/bin/bash
set -euo pipefail
rows=${ROWS:-1000000}
reps=${REPS:-3}
extra=${EXTRA_COLUMNS:-0}
analyze_once=${ANALYZE_ONCE:-}
db=rowbranch_bench
w=$(mktemp -d)
export PGUSER=${PGUSER:-postgres}
q() { psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" "$@"; }
on() { PGOPTIONS="-c rowbranch.branch=$1" psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" -c "$2"; }
ms() { PGOPTIONS="-c rowbranch.branch=$1" psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" -c '\timing on' -c "$2" 2>&1 | awk '/^Time:/ {print $2}' | tail -1; }
median() { printf '%s\n' "$@" | sort -g | sed -n "$(( ($# + 1) / 2 ))p"; }

dropdb --if-exists "$db" 2>/dev/null
createdb "$db"
q > /dev/null <<SQL
create extension pg_rowbranch;
create table t (id bigint primary key, k int not null, v int not null, pad text not null$(for i in $(seq "$extra"); do printf ", c%s text default 'value %s'" "$i" "$i"; done));
insert into t select g, g % 100000, 0, repeat('x', 60) from generate_series(1, $rows) g;
create index on t (k);
select rowbranch.enable('t');
vacuum analyze;
SQL
for branch in work other idle; do q -c "select rowbranch.create_branch('$branch')" > /dev/null; done
echo "bench merge rows=$rows reps=$reps extra_columns=$extra analyze_after_the_first_merge=${analyze_once:-no} server=$(q -c 'show server_version') jit=$(q -c 'show jit')"

changed=() diffed=() conflicted=() merged=()
for i in $(seq "$reps"); do
  changed+=("$(ms work "update t set v = v + 1 where id % 100 = $i")")
  diffed+=("$(ms main "select count(*) from rowbranch.diff('work')")")
  conflicted+=("$(ms main "select count(*) from rowbranch.conflicts('work')")")
  merged+=("$(ms main "select rowbranch.merge('work')")")
  if [ -n "$analyze_once" ] && [ "$i" = 1 ]; then q -c "analyze" > /dev/null; fi
done
echo "$((rows / 100)) rows changed on a branch by one statement, then counted and merged, ms: update=${changed[*]} median=$(median "${changed[@]}"); count of diff=${diffed[*]} median=$(median "${diffed[@]}"); count of conflicts=${conflicted[*]} median=$(median "${conflicted[@]}"); merge=${merged[*]} median=$(median "${merged[@]}")"
echo "check: main sum=$(q -c 'select sum(v) from t') expected=$((reps * (rows / 100))); rows left in the diff=$(q -c "select count(*) from rowbranch.diff('work')")"

printf '\\set id random(1, 1000)\nUPDATE t SET v = v + 1 WHERE id = :id * 7;\n' > "$w/other.sql"
on other "update t set v = v where id <= 7000 and id % 7 = 0" > /dev/null
beside() {
  local size=$1 merge_ms=none
  if [ "$size" -gt 0 ]; then on work "update t set v = v + 1 where id > 500000 and id <= 500000 + $size" > /dev/null; fi
  rm -f "$w"/log.*
  PGOPTIONS="-c rowbranch.branch=other" pgbench -n -c 1 -T 12 -l --log-prefix="$w/log" -f "$w/other.sql" "$db" > /dev/null 2>&1 &
  sleep 3
  if [ "$size" -gt 0 ]; then merge_ms=$(ms main "select rowbranch.merge('work')"); fi
  wait
  echo "merge of $size rows: merge ms=$merge_ms; one writer of another branch beside it for 12 s: statements=$(cat "$w"/log.* | wc -l) longest ms=$(awk '{ if ($3 > longest) longest = $3 } END { printf "%.3f", longest / 1000 }' "$w"/log.*) median ms=$(awk '{print $3}' "$w"/log.* | sort -n | awk '{ took[NR] = $1 } END { printf "%.3f", took[int((NR + 1) / 2)] / 1000 }')"
}
beside 0
beside 10
beside 1000
beside 100000

on work "update t set v = v + 1 where id = 900001" > /dev/null
PGOPTIONS="-c rowbranch.branch=idle" psql -X -q -d "$db" -c "begin" -c "update t set v = v + 1 where id = 900002" -c "select pg_sleep(4)" -c "commit" > /dev/null &
sleep 1
ms main "select rowbranch.merge('work')" > "$w/merge_behind" &
sleep 1
writer_ms=$(ms other "update t set v = v + 1 where id = 7")
wait
echo "a transaction that wrote a third branch stays open for 4 s: merge of 1 row of another branch, sent after 1 s, ms=$(cat "$w/merge_behind"); a write of one row on yet another branch, sent after 2 s, ms=$writer_ms"

made=() viewed=() tabled=()
for i in 1 2 3 4 5; do
  made+=("$(ms main "select rowbranch.create_branch('made$i')")")
  viewed+=("$(ms main "create view rowbranch.lock_view_$i as select 1")")
  tabled+=("$(ms main "create table rowbranch.lock_table_$i ()")")
done
echo "ms: create_branch=${made[*]} median=$(median "${made[@]}"); create view as select 1=${viewed[*]} median=$(median "${viewed[@]}"); create table with no columns=${tabled[*]} median=$(median "${tabled[@]}")"
dropdb "$db"
