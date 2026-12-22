#!/bin/bash
set -euo pipefail
rows=${ROWS:-1000000}
reps=${REPS:-3}
limit=${STATEMENT_LIMIT:-120s}
db=rowbranch_bench
export PGUSER=${PGUSER:-postgres}
q() { psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" "$@"; }
on() { PGOPTIONS="-c rowbranch.branch=$1" psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" -c "$2"; }
ms() { PGOPTIONS="-c rowbranch.branch=$1 -c statement_timeout=$limit" psql -X -q -At -d "$db" -c '\timing on' -c "$2" 2>&1 | awk '/^Time:/ {t = $2} /ERROR|FATAL|server closed|could not/ {e = e "(" $0 ")"} END {print t e}' | tr ' ' '_' || true; }
shape() {
  q -c "select 'explain ' || rowbranch.changes_sql('t', b, false) from rowbranch.branch_list b where b.name = '$1'" | q -f - > "$w/plan_$1_$2.txt"
  echo "[$(grep -oE 'Seq Scan on [a-z_0-9]+ [a-z_0-9]+|Hash[A-Za-z ]*Join|Merge[A-Za-z ]*Join|Bitmap Heap Scan on [a-z_0-9]+|Materialize|Memoize|Functions: [0-9]+' "$w/plan_$1_$2.txt" | sort | uniq -c | tr -s ' ' | tr '\n' ';') top=$(head -1 "$w/plan_$1_$2.txt" | grep -oE 'cost=[0-9.]+' ) $(q -c "select string_agg(relname || ':' || reltuples::bigint || '/' || relpages || '/' || pg_relation_size(oid) / 8192, ' ' order by relname) from pg_class where relnamespace = 'rowbranch'::regnamespace and relname ~ '^(hist|layer|lhist)_[0-9]+\$'")]"
}
w=$(mktemp -d)

dropdb --if-exists "$db" 2>/dev/null
createdb "$db"
q > /dev/null <<SQL
create extension pg_rowbranch;
create table t (id bigint primary key, k int not null, v int not null, pad text not null);
insert into t select g, g % 100000, 0, repeat('x', 60) from generate_series(1, $rows) g;
create index on t (k);
select rowbranch.enable('t');
vacuum analyze;
select rowbranch.create_branch('work');
select rowbranch.create_branch('idle');
SQL
echo "bench merge_large rows=$rows reps=$reps statement_limit=$limit server=$(q -c 'show server_version') jit=$(q -c 'show jit') work_mem=$(q -c 'show work_mem'); a fifth of the rows changed on a branch of main by one statement, counted and merged, beside one idle branch; every value of every repetition is printed; before each count the plan of the changes is summed up: scans without an index and joins that are not nested loops, its top cost, and reltuples/relpages/pages now of the three relations beside the table"
for i in $(seq "$reps"); do
  echo "branch of main, round $i: update ms=$(ms work "update t set v = v + 1 where id % 5 = $i") plan=$(shape work "$i") count of diff ms=$(ms main "select count(*) from rowbranch.diff('work')") merge ms=$(ms main "select rowbranch.merge('work')")"
done
echo "check: main sum=$(q -c 'select sum(v) from t') expected=$((reps * rows / 5)); rows left in the diff=$(q -c "select count(*) from rowbranch.diff('work')")"
q -c "select rowbranch.create_branch('child', 'work')" > /dev/null
for i in $(seq "$reps"); do
  updated=$(ms child "update t set v = v + 1 where id % 5 = $i")
  plan=$(shape child "$i")
  counted=$(ms main "select count(*) from rowbranch.diff('child')")
  echo "branch of that branch, round $i: update ms=$updated plan=$plan count of diff ms=$counted merge ms=$(ms main "select rowbranch.merge('child')")"
  case "$counted" in *ERROR*) echo "the plan of the count that was stopped:"; cut -c1-170 "$w/plan_child_$i.txt" | grep -vE 'Filter:|Index Cond:|Options:|Functions:|^JIT' ;; esac
done
echo "check: sum on the parent=$(on work 'select sum(v) from t') expected=$((2 * reps * rows / 5)); main sum=$(q -c 'select sum(v) from t'); rows left in the diff=$(q -c "select count(*) from rowbranch.diff('child')")"
echo "the parent merged into main: plan=$(shape work last) count of diff ms=$(ms main "select count(*) from rowbranch.diff('work')") merge ms=$(ms main "select rowbranch.merge('work')"); main sum=$(q -c 'select sum(v) from t')"
mkdir -p /tmp/rb-plans && cp "$w"/plan_*.txt /tmp/rb-plans/ 2>/dev/null || true
dropdb "$db"
