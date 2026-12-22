#!/bin/bash
set -euo pipefail
rows=${ROWS:-1000000}
secs=${SECS:-5}
reps=${REPS:-3}
db=rowbranch_bench
w=$(mktemp -d)
export PGUSER=${PGUSER:-postgres}
q() { psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" "$@"; }
on() { PGOPTIONS="-c rowbranch.branch=$1" psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" -c "$2"; }
ms() { PGOPTIONS="-c rowbranch.branch=$1" psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" -c '\timing on' -c "$2" 2>&1 | awk '/^Time:/ {print $2}' | tail -1; }
each() {
  local branch=$1 statement=$2 out=()
  for _ in $(seq "$reps"); do out+=("$(ms "$branch" "$statement")"); done
  echo "${out[*]}"
}
lat() {
  local branch=$1 proto=$2 script=$3 out=()
  for _ in $(seq "$reps"); do
    out+=("$(PGOPTIONS="-c rowbranch.branch=$branch" pgbench -n -M "$proto" -c 1 -T "$secs" -f "$w/$script.sql" "$db" 2>&1 | awk '/latency average/ {print $4}')")
  done
  echo "${out[*]}"
}
own_sum() { on "$1" "select sum(v) from t where id % 4 = $2"; }

dropdb --if-exists "$db" 2>/dev/null
createdb "$db"
q > /dev/null <<SQL
create extension pg_rowbranch;
create table t (id bigint primary key, k int not null, v int not null, pad text not null);
insert into t select g, g % 100000, 0, repeat('x', 60) from generate_series(1, $rows) g;
create index on t (k);
select rowbranch.enable('t');
select rowbranch.create_branch('b1');
SQL
on b1 "update t set v = v + 1 where id % 100 = 1" > /dev/null
q -c "select rowbranch.create_branch('b2', 'b1')" > /dev/null
on b2 "update t set v = v + 1 where id % 100 = 2" > /dev/null
q -c "select rowbranch.create_branch('b3', 'b2')" > /dev/null
on b3 "update t set v = v + 1 where id % 100 = 3" > /dev/null
q -c "update t set v = v + 1 where id % 100 = 4" > /dev/null
on b1 "update t set v = v + 1 where id % 100 = 5" > /dev/null
on b2 "update t set v = v + 1 where id % 100 = 6" > /dev/null
q -c "vacuum analyze"
printf '\\set id random(1, %d)\nSELECT v FROM t WHERE id = :id;\n' "$rows" > "$w/read.sql"
printf '\\set k random(0, 99999)\nSELECT sum(v) FROM t WHERE k = :k;\n' > "$w/by_index.sql"
for class in 0 1 2 3; do
  printf '\\set n random(1, %d)\nUPDATE t SET v = v + 1 WHERE id = :n * 4 - %d;\n' "$((rows / 4))" "$(((4 - class) % 4))" > "$w/write_$class.sql"
done

echo "bench depth rows=$rows secs=$secs reps=$reps server=$(q -c 'show server_version') jit=$(q -c 'show jit'); b1 is made from main, b2 from b1, b3 from b2, each after 1% of the rows were changed on its parent, and main, b1 and b2 changed another 1% afterwards; main writes ids that are 0 modulo 4, b1 those that are 1, b2 2 and b3 3; every value of every repetition is printed"
echo "sums read: main=$(on main 'select sum(v) from t') b1=$(on b1 'select sum(v) from t') b2=$(on b2 'select sum(v) from t') b3=$(on b3 'select sum(v) from t') expected=$((rows / 100)) $((rows / 100 * 2)) $((rows / 100 * 3)) $((rows / 100 * 3))"
for branch in main b1 b2 b3; do
  echo "$branch: one row by key, one client, latency ms: simple=$(lat "$branch" simple read) prepared=$(lat "$branch" prepared read); ten rows by an indexed column, prepared=$(lat "$branch" prepared by_index); count of all rows, ms=$(each "$branch" 'select count(*) from t')"
done
class=0
for branch in main b1 b2 b3; do
  echo "$branch: one row updated by key, one client, prepared, latency ms=$(lat "$branch" prepared "write_$class"); 1% of the rows updated by one statement, ms=$(each "$branch" "update t set v = v + 1 where id % 100 = $((20 + class))")"
  class=$((class + 1))
done
q -c "vacuum analyze"
echo "after the writes and an analyze: one row by key, prepared, latency ms: main=$(lat main prepared read) b1=$(lat b1 prepared read) b2=$(lat b2 prepared read) b3=$(lat b3 prepared read)"
written=$(( $(own_sum main 0) + $(own_sum b1 1) + $(own_sum b2 2) + $(own_sum b3 3) ))
echo "rows in diff: b3=$(q -c "select count(*) from rowbranch.diff('b3')") b2=$(q -c "select count(*) from rowbranch.diff('b2')") b1=$(q -c "select count(*) from rowbranch.diff('b1')")"
echo "merge ms: b3 into b2=$(ms main "select rowbranch.merge('b3')") b2 into b1=$(ms main "select rowbranch.merge('b2')") b1 into main=$(ms main "select rowbranch.merge('b1')")"
echo "check: main sum after the three merges=$(on main 'select sum(v) from t') updates made on the four=$written; b1=$(on b1 'select sum(v) from t') b2=$(on b2 'select sum(v) from t') b3=$(on b3 'select sum(v) from t')"
dropdb "$db"
