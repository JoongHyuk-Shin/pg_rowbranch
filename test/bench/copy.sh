#!/bin/bash
set -euo pipefail
rows=${ROWS:-1000000}
reps=${REPS:-3}
db=rowbranch_bench
w=/tmp/rowbranch_copy_bench
rm -rf "$w"
mkdir "$w"
chmod 777 "$w"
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
create unlogged table staged (id bigint, k int, v int, pad text);
vacuum analyze;
SQL
for branch in copied inserted; do q -c "select rowbranch.create_branch('$branch')" > /dev/null; done
echo "bench copy rows=$rows reps=$reps server=$(q -c 'show server_version')"

for count in 10000 100000; do
  plain=() main=() branch=() insert=()
  for i in $(seq "$reps"); do
    from=$((rows * (count / 10000 + i) + 1))
    file="$w/rows_${count}_$i"
    q -c "copy (select g, 0, 1, repeat('x', 60) from generate_series($from, $((from + count - 1))) g) to '$file'"
    q -c "truncate staged" -c "copy staged from '$file'" -c "analyze staged"
    plain+=("$(ms main "copy p from '$file'")")
    insert+=("$(ms inserted "insert into t select * from staged")")
    branch+=("$(ms copied "copy t from '$file'")")
    q -c "delete from p where id >= $from"
    main+=("$(ms main "copy t from '$file'")")
    q -c "delete from t where id >= $from"
  done
  echo "copy of $count new rows from a file, ms: plain=${plain[*]} median=$(median "${plain[@]}"); main=${main[*]} median=$(median "${main[@]}"); branch=${branch[*]} median=$(median "${branch[@]}"); the same rows on a branch by INSERT ... SELECT from a table=${insert[*]} median=$(median "${insert[@]}")"
done
echo "copy check: branch copied count=$(on copied 'select count(*) from t') expected=$((rows + reps * 110000)); branch inserted count=$(on inserted 'select count(*) from t') expected=$((rows + reps * 110000)); main count=$(q -c 'select count(*) from t') expected=$rows; plain count=$(q -c 'select count(*) from p') expected=$rows"
rows_out=$(ms copied "copy t to '$w/out_branch'")
rows_main=$(ms main "copy t to '$w/out_main'")
rows_plain=$(ms main "copy p to '$w/out_plain'")
echo "copy of every row to a file, ms, one run: plain=$rows_plain main=$rows_main branch=$rows_out; lines: plain=$(wc -l < "$w/out_plain") main=$(wc -l < "$w/out_main") branch=$(wc -l < "$w/out_branch")"
