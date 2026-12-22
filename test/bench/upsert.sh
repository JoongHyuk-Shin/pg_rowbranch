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
create table p (id bigint primary key, k int not null, v int not null, pad text not null);
insert into p select g, g % 100000, 0, repeat('x', 60) from generate_series(1, $rows) g;
create table t (id bigint primary key, k int not null, v int not null, pad text not null);
insert into t select g, g % 100000, 0, repeat('x', 60) from generate_series(1, $rows) g;
select rowbranch.enable('t');
vacuum analyze;
SQL
for branch in bulk1 bulk2 bulk3 fresh held first; do q -c "select rowbranch.create_branch('$branch')" > /dev/null; done
echo "bench upsert rows=$rows secs=$secs reps=$reps server=$(q -c 'show server_version')"

given="select g, 0, 1, repeat('x', 60) from generate_series(1, $rows) g where g % 100 ="
update_action="on conflict (id) do update set v = :tbl.v + excluded.v"
first=() again=() plain=() main=()
for i in 1 2 3; do
  plain+=("$(ms main "insert into p $given $i ${update_action//:tbl/p}")")
  main+=("$(ms main "insert into t $given $i ${update_action//:tbl/t}")")
  first+=("$(ms "bulk$i" "insert into t $given 0 ${update_action//:tbl/t}")")
done
for i in 1 2 3; do again+=("$(ms bulk1 "insert into t $given 0 ${update_action//:tbl/t}")"); done
keys=$((rows / 100))
echo "upsert of $keys existing keys in one statement, DO UPDATE, ms: plain=${plain[*]} median=$(median "${plain[@]}"); main=${main[*]} median=$(median "${main[@]}"); branch, keys first written=${first[*]} median=$(median "${first[@]}"); branch, keys written before=${again[*]} median=$(median "${again[@]}")"
new_keys="select g, 0, 1, repeat('x', 60) from generate_series($((rows + 1)), $((rows + 10000))) g"
echo "upsert of 10000 new keys in one statement, ms: DO UPDATE: plain=$(ms main "insert into p $new_keys ${update_action//:tbl/p}") branch=$(ms fresh "insert into t $new_keys ${update_action//:tbl/t}"); DO NOTHING over the same keys again: plain=$(ms main "insert into p $new_keys on conflict do nothing") branch=$(ms fresh "insert into t $new_keys on conflict do nothing"); DO NOTHING over $keys inherited keys: plain=$(ms main "insert into p $given 7 on conflict do nothing") branch=$(ms fresh "insert into t $given 7 on conflict do nothing")"
echo "bulk check: bulk1 sum=$(on bulk1 'select sum(v) from t') expected=$((keys * 4)); fresh count=$(on fresh 'select count(*) from t') expected=$((rows + 10000)); main sum=$(q -c 'select sum(v) from t') expected=$((keys * 3))"

on held "update t set v = v + 1 where id % 100 = 0" > /dev/null
q -c "vacuum analyze"
printf '\\set id random(1, %d)\nINSERT INTO :tbl VALUES (:id, 0, 1, '"'"'x'"'"') ON CONFLICT (id) DO UPDATE SET v = :tbl.v + 1;\n' "$rows" > "$w/u_point.sql"
printf '\\set n random(1, %d)\nINSERT INTO :tbl VALUES (:n * 100, 0, 1, '"'"'x'"'"') ON CONFLICT (id) DO UPDATE SET v = :tbl.v + 1;\n' "$((rows / 100))" > "$w/u_held.sql"
printf '\\set id random(1, %d)\nINSERT INTO :tbl VALUES (:id, 0, 1, '"'"'x'"'"') ON CONFLICT (id) DO NOTHING;\n' "$rows" > "$w/u_nothing.sql"
printf '\\set id random(1, %d)\nUPDATE :tbl SET v = v + 1 WHERE id = :id;\n' "$rows" > "$w/w_point.sql"
lat() {
  local script=$1 tbl=$2 branch=$3 proto=${4:-simple} out=()
  sed "s/:tbl/$tbl/g" "$w/$script.sql" > "$w/run.sql"
  for _ in $(seq "$reps"); do
    out+=("$(PGOPTIONS="-c rowbranch.branch=$branch" pgbench -n -M "$proto" -c 1 -T "$secs" -f "$w/run.sql" "$db" 2>&1 | awk '/latency average/ {print $4}')")
  done
  median "${out[@]}"
}
echo "upsert of one existing key, DO UPDATE, 1 client, ms, simple: plain=$(lat u_point p main) main=$(lat u_point t main) branch, random key=$(lat u_point t first) branch, key written before=$(lat u_held t held); the update of one row beside it: branch, random row=$(lat w_point t first)"
echo "upsert of one existing key, DO UPDATE, 1 client, ms, prepared: plain=$(lat u_point p main prepared) main=$(lat u_point t main prepared) branch, random key=$(lat u_point t first prepared) branch, key written before=$(lat u_held t held prepared); the update of one row beside it: branch, random row=$(lat w_point t first prepared)"
echo "upsert of one existing key, DO NOTHING, 1 client, ms, simple: plain=$(lat u_nothing p main) main=$(lat u_nothing t main) branch, random key=$(lat u_nothing t first)"
third() { PGOPTIONS="-c rowbranch.branch=$1" psql -X -q -At -d "$db" -c "$2" -c "$2" -c "$2" | grep -E 'Planning Time|Execution Time' | tail -2 | tr '\n' ' '; }
echo "third run in one session, upsert of one key: plain: $(third main "explain (analyze, costs off, timing off) insert into p values (777, 0, 1, 'x') on conflict (id) do update set v = p.v + 1"); main: $(third main "explain (analyze, costs off, timing off) insert into t values (777, 0, 1, 'x') on conflict (id) do update set v = t.v + 1"); branch: $(third held "explain (analyze, costs off, timing off) insert into t values (777, 0, 1, 'x') on conflict (id) do update set v = t.v + 1")"
dropdb "$db"
