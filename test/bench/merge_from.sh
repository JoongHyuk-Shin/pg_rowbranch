#!/bin/bash
set -euo pipefail
rows=${ROWS:-1000000}
reps=${REPS:-3}
db=rowbranch_bench
export PGUSER=${PGUSER:-postgres}
q() { psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" "$@"; }
on() { PGOPTIONS="-c rowbranch.branch=$1" psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" -c "$2"; }
ms() { PGOPTIONS="-c rowbranch.branch=$1" psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" -c '\timing on' -c "$2" 2>&1 | awk '/^Time:/ {print $2}' | tail -1; }
median() { printf '%s\n' "$@" | sort -g | sed -n "$(( ($# + 1) / 2 ))p"; }

dropdb --if-exists "$db" 2>/dev/null
createdb "$db"
q > /dev/null <<SQL
create extension pg_rowbranch;
create table t (id bigint primary key, k int not null, v int not null, pad text not null);
insert into t select g, g % 100000, 0, repeat('x', 60) from generate_series(1, $rows) g;
create index on t (k);
select rowbranch.enable('t');
vacuum analyze;
SQL
echo "bench merge_from rows=$rows reps=$reps server=$(q -c 'show server_version') jit=$(q -c 'show jit')"
history=$(q -c "select history from rowbranch.enabled")

expected=0
take_and_give() {
  local changed=$1 took=() gave=() again=()
  for i in $(seq "$reps"); do
    on main "update t set v = v + 1 where id % ($rows / $changed) = $i" > /dev/null
    on work "update t set v = v + 1 where id % ($rows / $changed) = $i + 5" > /dev/null
    took+=("$(ms work "select rowbranch.merge_from('main')")")
    gave+=("$(ms main "select rowbranch.merge_from('work')")")
    again+=("$(ms work "select rowbranch.merge_from('main')")")
    expected=$((expected + 2 * changed))
  done
  echo "history records=$(q -c "select count(*) from $history"), $changed rows changed on each side, ms: the branch takes main=${took[*]} median=$(median "${took[@]}"); main takes the branch=${gave[*]} median=$(median "${gave[@]}"); the branch takes main again, nothing new=${again[*]} median=$(median "${again[@]}")"
  echo "check: sum on main=$(on main 'select sum(v) from t') on the branch=$(on work 'select sum(v) from t') expected=$expected"
}

q -c "select rowbranch.create_branch('work')" > /dev/null
take_and_give 100
take_and_give 10000
for round in 1 2 3; do
  q -c "select rowbranch.create_tag('round_$round')" -c "update t set pad = repeat('$round', 60)" > /dev/null
done
q -c "vacuum analyze" > /dev/null
on work "select rowbranch.merge_from('main')" > /dev/null
take_and_give 100
take_and_give 10000
echo "the statement that looks for the changed keys, after a pin, ms: $(ms main "select count(*) from $history where rb_died_seq > (select newest_pin_seq from rowbranch.pin_state())")"
dropdb "$db"
