#!/bin/bash
set -euo pipefail
rows=${ROWS:-1000000}
secs=${SECS:-5}
reps=${REPS:-3}
many_secs=${MANY_SECS:-10}
db=rowbranch_bench
w=$(mktemp -d)
export PGUSER=${PGUSER:-postgres}
ask() { psql -X -q -v ON_ERROR_STOP=1 -At -F ' ' -d postgres "$@"; }
q() { psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" "$@"; }
on() { PGOPTIONS="-c rowbranch.branch=$1" psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" -c "$2"; }
ms() { PGOPTIONS="-c rowbranch.branch=$1" psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" -c '\timing on' -c "$2" 2>&1 | awk '/^Time:/ {print $2}' | tail -1; }
median() { printf '%s\n' "$@" | sort -g | sed -n "$(( ($# + 1) / 2 ))p"; }

dropdb --if-exists "$db" 2>/dev/null
createdb "$db"
ask -c "alter database $db set track_io_timing = on"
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
SQL
for branch in bulk1 bulk2 bulk3 held first many same probe; do q -c "select rowbranch.create_branch('$branch')" > /dev/null; done
layer=$(q -c "select layer from rowbranch.enabled where relid = 't'::regclass")
if [ -n "${FILL:-}" ]; then q -c "alter table $layer set (fillfactor = $FILL)"; fi
echo "bench write rows=$rows secs=$secs reps=$reps many_secs=$many_secs layer_fillfactor=${FILL:-default} server=$(q -c 'show server_version')"

first=() again=() plain=() main=()
for i in 1 2 3; do
  plain+=("$(ms main "update p set v = v + 1 where id % 100 = $i")")
  main+=("$(ms main "update t set v = v + 1 where id % 100 = $i")")
  first+=("$(ms "bulk$i" "update t set v = v + 1 where id % 100 = 0")")
done
for i in 1 2 3; do again+=("$(ms bulk1 "update t set v = v + 1 where id % 100 = 0")"); done
echo "update of 10000 rows in one statement, ms: plain=${plain[*]} median=$(median "${plain[@]}"); main=${main[*]} median=$(median "${main[@]}"); branch, rows first written=${first[*]} median=$(median "${first[@]}"); branch, rows written before=${again[*]} median=$(median "${again[@]}")"
echo "delete of 10000 inherited rows, ms: plain=$(ms main "delete from p where id % 100 = 50") branch=$(ms bulk2 "delete from t where id % 100 = 50"); insert of 10000 new rows, ms: plain=$(ms main "insert into p select g, 0, 0, repeat('x', 60) from generate_series($((rows + 1)), $((rows + 10000))) g") branch=$(ms bulk3 "insert into t select g, 0, 0, repeat('x', 60) from generate_series($((rows + 1)), $((rows + 10000))) g")"
echo "bulk check: bulk1 sum=$(on bulk1 'select sum(v) from t') expected=40000; bulk2 count=$(on bulk2 'select count(*) from t') expected=$((rows - 10000)); bulk3 count=$(on bulk3 'select count(*) from t') expected=$((rows + 10000)); main sum=$(q -c 'select sum(v) from t') expected=30000"

on held "update t set v = v + 1 where id % 100 = 0"
q -c "vacuum analyze"
printf '\\set id random(1, %d)\nUPDATE :tbl SET v = v + 1 WHERE id = :id;\n' "$rows" > "$w/w_point.sql"
printf '\\set n random(1, %d)\nUPDATE :tbl SET v = v + 1 WHERE id = :n * 100;\n' "$((rows / 100))" > "$w/w_held.sql"
printf 'UPDATE :tbl SET v = v + 1 WHERE id = 4200;\n' > "$w/w_same.sql"
lat() {
  local script=$1 tbl=$2 branch=$3 proto=${4:-simple} out=()
  sed "s/:tbl/$tbl/g" "$w/$script.sql" > "$w/run.sql"
  for _ in $(seq "$reps"); do
    out+=("$(PGOPTIONS="-c rowbranch.branch=$branch" pgbench -n -M "$proto" -c 1 -T "$secs" -f "$w/run.sql" "$db" 2>&1 | awk '/latency average/ {print $4}')")
  done
  median "${out[@]}"
}
read_so_far() {
  while [ "$(ask -c "select count(*) from pg_stat_activity where datname = '$db' and backend_type = 'client backend'")" -gt 0 ]; do sleep 0.1; done
  ask -c "select blks_read, round(blk_read_time) from pg_stat_database where datname = '$db'"
}
sample_waits() {
  for _ in $(seq "$((many_secs * 5))"); do
    echo "select coalesce(wait_event_type || ':' || wait_event, 'running') from pg_stat_activity where datname = '$db' and application_name = 'pgbench' and state = 'active'; select pg_sleep(0.2);"
  done | ask | grep .
}
many() {
  local script=$1 tbl=$2 branch=$3 cell=$4 res before after
  sed "s/:tbl/$tbl/g" "$w/$script.sql" > "$w/run_many.sql"
  before=$(read_so_far)
  sample_waits > "$w/waits" &
  res=$(PGOPTIONS="-c rowbranch.branch=$branch" pgbench -n -c 8 -j 8 -T "$many_secs" --max-tries=1 --failures-detailed -f "$w/run_many.sql" "$db" 2>&1 || true)
  wait
  after=$(read_so_far)
  echo "reads and waits, $cell: blks_read=$((${after% *} - ${before% *})) blk_read_time_ms=$((${after#* } - ${before#* })) sampled waits: $(sort "$w/waits" | uniq -c | sort -rn | awk '{printf "%s=%s ", $2, $1}')" >> "$w/reads"
  echo "processed=$(echo "$res" | awk '/number of transactions actually processed/ {print $6}') failed=$(echo "$res" | awk '/number of failed transactions/ {print $5}')"
}
tell_reads() { cat "$w/reads"; rm "$w/reads"; }
echo "update of one row, 1 client, ms, simple: plain=$(lat w_point p main) main=$(lat w_point t main) branch, random row=$(lat w_point t first) branch, row written before=$(lat w_held t held)"
echo "update of one row, 1 client, ms, prepared: plain=$(lat w_point p main prepared) main=$(lat w_point t main prepared) branch, random row=$(lat w_point t first prepared) branch, row written before=$(lat w_held t held prepared)"
q -c "vacuum analyze" -c "checkpoint"
echo "8 clients, random rows: plain: $(many w_point p main "random rows, plain"); main: $(many w_point t main "random rows, main"); branch: $(many w_point t many "random rows, branch")"
tell_reads
q -c "vacuum analyze" -c "checkpoint"
echo "8 clients, one row: plain: $(many w_same p main "one row, plain"); main: $(many w_same t main "one row, main"); branch: $(many w_same t same "one row, branch")"
tell_reads
echo "writers check: branch many sum=$(on many 'select sum(v) from t') branch same value=$(on same 'select v from t where id = 4200') (each equals its processed count when nothing was lost)"
third() { PGOPTIONS="-c rowbranch.branch=$1" psql -X -q -At -d "$db" -c "$2" -c "$2" -c "$2" | grep -E 'Planning Time|Execution Time' | tail -2 | tr '\n' ' '; }
echo "third run in one session, update of one row: plain: $(third main "explain (analyze, costs off, timing off) update p set v = v + 1 where id = 777"); main: $(third main "explain (analyze, costs off, timing off) update t set v = v + 1 where id = 777"); branch: $(third probe "explain (analyze, costs off, timing off) update t set v = v + 1 where id = 777")"
echo "third run in one session, read of one row: main: $(third main "explain (analyze, costs off, timing off) select v from t where id = 777"); branch: $(third probe "explain (analyze, costs off, timing off) select v from t where id = 777")"
q -c "vacuum analyze"
echo "layer: rows=$(q -c "select count(*) from $layer") bytes=$(q -c "select pg_total_relation_size('$layer')") table bytes=$(q -c "select pg_total_relation_size('t')")"
dropdb "$db"
