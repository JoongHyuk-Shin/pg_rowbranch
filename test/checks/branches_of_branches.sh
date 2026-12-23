#!/bin/bash
set -euo pipefail
secs=${WRITER_SECS:-5}
writers=4
db=${CHECK_DB:-rowbranch_branches_of_branches}
w=$(mktemp -d)
trap 'touch "$w/done"' EXIT
export PGUSER=${PGUSER:-postgres}
q() { psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" "$@"; }
on_branch() { PGOPTIONS="-c rowbranch.branch=$1" psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" -c "$2"; }
read_beside_merges() {
  local answer
  for _ in $(seq 20); do
    if answer=$(PGOPTIONS="-c rowbranch.branch=$1" psql -X -q -v ON_ERROR_STOP=1 -v VERBOSITY=sqlstate -At -d "$db" -c "$2" 2> "$w/read.err"); then
      echo "$answer"
      return 0
    fi
    grep -q '^ERROR:  40001$' "$w/read.err" || break
    echo retried >> "$w/retried"
  done
  cat "$w/read.err" >&2
  return 1
}
processed_of() { sed -n 's/^number of transactions actually processed: \([0-9]*\).*/\1/p' "$1"; }
merge_until_done() {
  while [ ! -e "$w/done" ] && kill -0 "$$" 2>/dev/null; do
    q -c "select rowbranch.merge('$1')" > /dev/null 2>> "$w/merge_$1.err" || true
  done
}

dropdb --if-exists "$db" 2>/dev/null
createdb "$db"
q > /dev/null <<SQL
create extension pg_rowbranch;
create table t (id int primary key, v int not null);
insert into t select g, 0 from generate_series(1, 100) g;
select rowbranch.enable('t');
select rowbranch.create_branch('b');
SQL
printf 'BEGIN;\nUPDATE t SET v = v + 1 WHERE id = 1;\nUPDATE t SET v = v + 1 WHERE id = 2;\nCOMMIT;\n' > "$w/pair.sql"
printf 'BEGIN;\nUPDATE t SET v = v + 1 WHERE id = 11;\nUPDATE t SET v = v + 1 WHERE id = 12;\nCOMMIT;\n' > "$w/pair_of_the_child.sql"
printf 'UPDATE t SET v = v + 1 WHERE id = 13;\n' > "$w/one_of_the_parent.sql"

failed=0
PGOPTIONS="-c rowbranch.branch=b" pgbench -n -c "$writers" -j "$writers" -T "$secs" -f "$w/pair.sql" "$db" > "$w/b.log" 2>&1 &
writer=$!
merge_until_done b &
merger=$!
made=0
outside=0
while kill -0 "$writer" 2>/dev/null; do
  made=$((made + 1))
  main_before=$(q -c "select v from t where id = 1")
  q -c "select rowbranch.create_branch('k$made', 'b')" > /dev/null
  parent_after=$(read_beside_merges b "select v from t where id = 1")
  on_branch "k$made" "select string_agg(v::text, ',' order by id) from t where id in (1, 2)" > "$w/k$made.then"
  first=$(cut -d, -f1 "$w/k$made.then")
  if [ "$first" -lt "$main_before" ] || [ "$first" -gt "$parent_after" ] || [ "$first,$first" != "$(cat "$w/k$made.then")" ]; then
    outside=$((outside + 1))
  fi
done
wait "$writer" || failed=$((failed + 1))
touch "$w/done"
wait "$merger"
q -c "select rowbranch.merge('b')" > /dev/null
written=$(processed_of "$w/b.log")
main_pair=$(q -c "select string_agg(v::text, ',' order by id) from t where id in (1, 2)")
moved=0
for child in $(seq "$made"); do
  [ "$(on_branch "k$child" "select string_agg(v::text, ',' order by id) from t where id in (1, 2)")" = "$(cat "$w/k$child.then")" ] || moved=$((moved + 1))
done
layers_kept=$(q -c "select count(distinct l) from rowbranch.branch_list b, unnest(b.layers_under) l")
for child in $(seq "$made"); do
  q -c "select rowbranch.drop_branch('k$child')" > /dev/null
done
left=$(q -c "select (select count(*) from rowbranch.pins) || ',' || (select count(distinct layer) from rowbranch.branch_list)")
left_rows=$(q -c "select format('select count(*) from %s l where l.rb_layer <> (select layer from rowbranch.branch_list)', e.layer) from rowbranch.enabled e" | q -f -)
merge_errors=$(grep -c ERROR "$w/merge_b.err" || true)

rm "$w/done"
q -c "select rowbranch.create_branch('c', 'b')" > /dev/null
PGOPTIONS="-c rowbranch.branch=c" pgbench -n -c "$writers" -j "$writers" -T "$secs" -f "$w/pair_of_the_child.sql" "$db" > "$w/c.log" 2>&1 &
writer_of_the_child=$!
PGOPTIONS="-c rowbranch.branch=b" pgbench -n -c "$writers" -j "$writers" -T "$secs" -f "$w/one_of_the_parent.sql" "$db" > "$w/b2.log" 2>&1 &
writer_of_the_parent=$!
: > "$w/merge_b.err"
merge_until_done c &
merger_of_the_child=$!
merge_until_done b &
merger_of_the_parent=$!
wait "$writer_of_the_child" || failed=$((failed + 1))
wait "$writer_of_the_parent" || failed=$((failed + 1))
touch "$w/done"
wait "$merger_of_the_child" "$merger_of_the_parent"
q -c "select rowbranch.merge('c')" > /dev/null
q -c "select rowbranch.merge('b')" > /dev/null
written_on_the_child=$(processed_of "$w/c.log")
written_on_the_parent=$(processed_of "$w/b2.log")
main_after=$(q -c "select string_agg(v::text, ',' order by id) from t where id in (11, 12, 13)")
merge_errors_of_two=$(cat "$w/merge_b.err" "$w/merge_c.err" 2>/dev/null | grep -c ERROR || true)

echo "select rowbranch.create_tag('tag_' || pg_backend_pid() || '_' || clock_timestamp())" > "$w/tags.sql"
pgbench -n -c 8 -j 8 -t 25 -f "$w/tags.sql" "$db" > "$w/tags.log" 2>&1 || true
tags_made=$(q -c "select count(*) from rowbranch.tags()")
[ "$tags_made" = 200 ] || failed=$((failed + 1))

echo "branches_of_branches: $writers sessions writing two rows of b in one transaction for ${secs}s beside merge('b') in a loop and create_branch(k, 'b') in a loop: transactions=$written main_reads=$main_pair children_made=$made children_reading_outside_what_b_held=$outside children_whose_rows_moved_later=$moved reads_of_b_run_again_after_40001=$(cat "$w/retried" 2>/dev/null | wc -l) layers_kept_for_children=$layers_kept merge_errors=$merge_errors; after the children were dropped: pins,layers=$left rows_in_layers_no_branch_reads=$left_rows; $writers sessions on a child c and $writers on b for ${secs}s beside merge('c') and merge('b') in two loops: transactions_on_c=$written_on_the_child transactions_on_b=$written_on_the_parent main_reads=$main_after merge_errors=$merge_errors_of_two; 25 tags by each of 8 sessions at once: made=$tags_made"
if [ "$failed" != 0 ] || [ -z "$written" ] || [ "$main_pair" != "$written,$written" ] || [ "$outside" != 0 ] || [ "$moved" != 0 ] || [ "$made" -lt 3 ] || [ "$layers_kept" -lt 2 ] \
   || [ "$merge_errors" != 0 ] || [ "$left" != "1,1" ] || [ "$left_rows" != 0 ] \
   || [ -z "$written_on_the_child" ] || [ "$main_after" != "$written_on_the_child,$written_on_the_child,$written_on_the_parent" ] || [ "$merge_errors_of_two" != 0 ]; then
  tail -n 5 "$w/b.log" "$w/c.log" "$w/b2.log" "$w/tags.log" "$w"/merge_*.err
  echo "branches_of_branches: FAIL"
  exit 1
fi
echo "branches_of_branches: PASS"
