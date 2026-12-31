#!/bin/bash
set -euo pipefail
rows=${ROWS:-1000000}
reps=${REPS:-3}
rounds=$((reps * 7))
db=rowbranch_bench
export PGUSER=${PGUSER:-postgres}
q() { psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" "$@"; }
on() { PGOPTIONS="-c rowbranch.branch=$1" q -c "$2"; }
ms() { q -c '\timing on' -c "$1" 2>&1 | awk '/^Time:/ {print $2}' | tail -1; }
spread() { sort -g | awk '{ took[NR] = $1 } END { printf "median=%s lowest=%s highest=%s", took[int((NR + 1) / 2)], took[1], took[NR] }'; }
kept() { q -c "select 'versions=' || count(*) from $history"; }

small() {
  local call=$1 changed=${2:-100} n
  for n in $(seq "$rounds"); do
    case $call in
      drop_tag) q -c "select rowbranch.create_tag('x')" > /dev/null ;;
      drop_branch) q -c "select rowbranch.create_branch('x')" > /dev/null; on x "update t set v = v + 1 where id between $((n * 1000)) and $((n * 1000 + changed - 1))" ;;
      merge) on work "update t set v = v + 1 where id between 500000 and $((500000 + changed - 1))" ;;
    esac
    q -c "update t set v = v + 1 where id between $((rows - n * 1000)) and $((rows - n * 1000 + 99))"
    case $call in
      merge) ms "select rowbranch.merge('work')" ;;
      *) ms "select rowbranch.$call('x')" ;;
    esac
  done | spread
}
calls() {
  echo "$1: $(kept); ms: drop_tag $(small drop_tag); drop_branch $(small drop_branch); merge $(small merge); after them $(kept)"
}

set_up() {
  dropdb --if-exists "$db" 2>/dev/null
  createdb "$db"
  q > /dev/null <<SQL
create extension pg_rowbranch;
create table t (id bigint primary key, k int not null, v int not null, pad text not null);
create index on t (k);
select rowbranch.enable('t');
insert into t select g, g % 100000, 0, repeat('x', 60) from generate_series(1, $rows) g;
vacuum analyze;
SQL
  history=$(q -c "select history from rowbranch.enabled")
}
set_up
echo "bench drop rows=$rows rounds=$rounds changed_on_the_branch=100 changed_on_main=100 server=$(q -c 'show server_version')"
dropped() { q -c "select rowbranch.create_tag('x')" > /dev/null; ms "select rowbranch.drop_tag('x')"; }
echo "after $rows rows inserted with no branch and no tag, $(kept): first drop_tag $(dropped) ms; the next $(dropped) ms; $(kept)"
q -c "vacuum analyze"
echo "after a vacuum of the history: drop_tag $(dropped) ms"
q -c "select rowbranch.create_tag('old'), rowbranch.create_branch('work')" > /dev/null
calls "a short history"
q -c "update t set v = v + 1" -c "vacuum analyze"
calls "a version of every row"
q -c "select rowbranch.create_branch('wide')" > /dev/null
q -c "select rowbranch.create_tag('later')" -c "update t set v = v + 1" -c "vacuum analyze" > /dev/null
echo "drop_branch of a branch beside which every row was changed on main, read by a tag that is left: $(ms "select rowbranch.drop_branch('wide')") ms; $(kept)"
echo "drop_tag of a tag that read a version of every row a branch still reads: $(ms "select rowbranch.drop_tag('later')") ms; $(kept)"
on work "update t set v = v + 1 where id = 1"
echo "merge of one row on the branch that was the last to read them: $(ms "select rowbranch.merge('work')") ms; $(kept)"
echo "the drop_tag after it, which deletes them: $(dropped) ms; $(kept)"
echo "merge of $((rows / 10)) rows, one after the other, ms: $(for n in 1 2 3 4; do on work "update t set v = v + 1 where id <= $((rows / 10))"; ms "select rowbranch.merge('work')"; done | paste -sd' '); $(kept)"
echo "check: the tag reads $(PGOPTIONS='-c rowbranch.branch=old' q -c 'select count(*), sum(v) from t')"
for tags in 1 300; do
  set_up
  q -c "do 'begin for n in 1..$tags loop perform rowbranch.create_tag(''made_before_'' || n); commit; end loop; end'" -c "update t set v = v + 1"
  q -c "select rowbranch.create_tag('last')" -c "update t set v = v + 1" -c "vacuum analyze" > /dev/null
  echo "beside a tag that reads a version of every row and $tags made before those versions: first drop_tag $(dropped) ms; the next $(dropped) $(dropped) $(dropped) ms; $(kept)"
done
dropdb "$db"
