#!/bin/bash
set -euo pipefail
rows=${ROWS:-1000000}
changed=${CHANGED:-10000}
reps=${REPS:-3}
export PGUSER=${PGUSER:-postgres}
db=rowbranch_new_column
q() { psql -X -q -At -v ON_ERROR_STOP=1 -d "$db" "$@"; }

ms_to_add() {
  local table=$1 column=$2 rep out=""
  for rep in $(seq "$reps"); do
    out="$out $(q <<SQL
select clock_timestamp() as began \gset
alter table $table add column n $column;
select round((extract(epoch from clock_timestamp() - :'began'::timestamptz) * 1000)::numeric, 1);
alter table $table drop column n;
SQL
)"
  done
  echo "$out"
}
count_of() {
  q -c "select format('select count(*) from %s', $1) from rowbranch.enabled where relid = 'held'::regclass" | q -f -
}
measure() {
  local label=$1 table=$2 kept=""
  q -c "vacuum analyze"
  if [ "$table" = held ]; then
    kept=" [rows of the history=$(count_of history) of the layer=$(count_of layer) of the layer's history=$(count_of layer_history)]"
  fi
  echo "$label, rows of main=$(q -c "select count(*) from $table")$kept"
  echo "  ms to add a serial, each of $reps runs:$(ms_to_add "$table" serial)"
  echo "  ms to add a uuid DEFAULT gen_random_uuid(), each of $reps runs:$(ms_to_add "$table" "uuid default gen_random_uuid()")"
}

dropdb --if-exists "$db" 2>/dev/null
createdb "$db"
q > /dev/null <<SQL
create extension pg_rowbranch;
create table plain (id integer primary key, v integer, note text);
insert into plain select n, n, repeat('x', 60) from generate_series(1, $rows) n;
create table held (like plain including all);
insert into held select * from plain;
select rowbranch.enable('held');
SQL
echo "bench new_column rows=$rows changed=$changed reps=$reps server=$(q -c 'show server_version') assertions=$(q -c 'show debug_assertions') jit=$(q -c 'show jit') work_mem=$(q -c 'show work_mem') shared_buffers=$(q -c 'show shared_buffers')"
measure "not enabled" plain
measure "enabled, no branch" held
q -c "select rowbranch.create_branch('b')" -c "set rowbranch.branch = 'b'" -c "update held set v = v + 1 where id <= $changed" > /dev/null
measure "beside a branch that changed $changed rows" held
q -c "set rowbranch.branch = 'b'" -c "update held set v = v + 1 where id <= $((rows / 2))" -c "insert into held select n, n, repeat('x', 60) from generate_series($rows + 1, $rows + $((rows / 10))) n"
measure "beside a branch that changed $((rows / 2)) rows and inserted $((rows / 10))" held
q -c "delete from held where id % 2 = 0"
measure "the same after main deleted every other row" held
q -c "alter table held add column n serial" -c "create temp table of_main as select id, n from held" -c "select format('numbers given=%s', last_value) from held_n_seq" \
  -c "set max_parallel_workers_per_gather = 0" -c "set rowbranch.branch = 'b'" -c "select format('rows on the branch=%s, numbers on it=%s, keys with another number than on main=%s', count(*), count(distinct n), (select count(*) from held join of_main using (id) where held.n <> of_main.n)) from held"
measure "not enabled, again" plain
dropdb "$db"
