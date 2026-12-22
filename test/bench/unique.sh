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
median() { printf '%s\n' "$@" | sort -g | sed -n "$(( ($# + 1) / 2 ))p"; }

dropdb --if-exists "$db" 2>/dev/null
createdb "$db"
q > /dev/null <<SQL
create extension pg_rowbranch;
create table p (id bigint primary key, u bigint not null unique, v int not null, pad text not null);
insert into p select g, g, 0, repeat('x', 60) from generate_series(1, $rows) g;
create table t (id bigint primary key, u bigint not null unique, v int not null, pad text not null);
insert into t select g, g, 0, repeat('x', 60) from generate_series(1, $rows) g;
select rowbranch.enable('t');
create sequence seq start $((rows * 100));
vacuum analyze;
SQL
for branch in bulk1 bulk2 bulk3 one held; do q -c "select rowbranch.create_branch('$branch')" > /dev/null; done
echo "bench unique rows=$rows secs=$secs reps=$reps server=$(q -c 'show server_version')"

plain_insert=() branch_insert=() plain_update=() first_update=() plain_other=() first_other=()
for i in 1 2 3; do
  plain_insert+=("$(ms main "insert into p select g, g, 0, repeat('x', 60) from generate_series($rows + $i * 100000 + 1, $rows + $i * 100000 + 10000) g")")
  branch_insert+=("$(ms "bulk$i" "insert into t select g, g, 0, repeat('x', 60) from generate_series($rows + $i * 100000 + 1, $rows + $i * 100000 + 10000) g")")
  plain_update+=("$(ms main "update p set u = u + 1000000000 where id <= $rows and id % 100 = $i")")
  first_update+=("$(ms "bulk$i" "update t set u = u + 1000000000 where id <= $rows and id % 100 = $i")")
  plain_other+=("$(ms main "update p set v = v + 1 where id <= $rows and id % 100 = 50 + $i")")
  first_other+=("$(ms "bulk$i" "update t set v = v + 1 where id <= $rows and id % 100 = 50 + $i")")
done
again=()
for i in 1 2 3; do again+=("$(ms bulk1 "update t set u = u + 1000000000 where id <= $rows and id % 100 = 1")"); done
echo "insert of 10000 new rows in one statement, ms: plain=${plain_insert[*]} median=$(median "${plain_insert[@]}"); branch=${branch_insert[*]} median=$(median "${branch_insert[@]}")"
echo "update of the unique column of 10000 rows in one statement, ms: plain=${plain_update[*]} median=$(median "${plain_update[@]}"); branch, rows first written=${first_update[*]} median=$(median "${first_update[@]}"); branch, rows written before=${again[*]} median=$(median "${again[@]}")"
echo "update of another column of 10000 rows in one statement, ms: plain=${plain_other[*]} median=$(median "${plain_other[@]}"); branch, rows first written=${first_other[*]} median=$(median "${first_other[@]}")"
echo "check: bulk1 rows=$(on bulk1 'select count(*) from t') distinct_u=$(on bulk1 'select count(distinct u) from t') expected=$((rows + 10000)) both"

on held "update t set v = v + 1 where id % 100 = 0"
q -c "vacuum analyze"
printf 'INSERT INTO :tbl SELECT n, n, 0, repeat($$x$$, 60) FROM nextval($$seq$$) AS n;\n' > "$w/w_insert.sql"
printf '\\set id random(1, %d)\nUPDATE :tbl SET u = u + %d WHERE id = :id AND u < %d;\n' "$rows" "$((rows * 20))" "$((rows * 20))" > "$w/w_unique.sql"
printf '\\set n random(1, %d)\nUPDATE :tbl SET u = -u WHERE id = :n * 100;\n' "$((rows / 100))" > "$w/w_held.sql"
lat() {
  local script=$1 tbl=$2 branch=$3 proto=${4:-simple} out=()
  sed "s/:tbl/$tbl/g" "$w/$script.sql" > "$w/run.sql"
  for _ in $(seq "$reps"); do
    out+=("$(PGOPTIONS="-c rowbranch.branch=$branch" pgbench -n -M "$proto" -c 1 -T "$secs" -f "$w/run.sql" "$db" 2>&1 | awk '/latency average/ {print $4}')")
  done
  echo "${out[*]}"
}
echo "insert of one new row, 1 client, ms, each of $reps runs: plain=$(lat w_insert p main) branch=$(lat w_insert t one)"
echo "update of the unique column of one row, 1 client, ms, each of $reps runs: plain=$(lat w_unique p main) branch, random row=$(lat w_unique t one) branch, row written before=$(lat w_held t held)"
echo "insert of one new row, 1 client, ms, prepared, each of $reps runs: plain=$(lat w_insert p main prepared) branch=$(lat w_insert t one prepared)"
echo "update of the unique column of one row, 1 client, ms, prepared, each of $reps runs: plain=$(lat w_unique p main prepared) branch, random row=$(lat w_unique t one prepared) branch, row written before=$(lat w_held t held prepared)"
dropdb "$db"
