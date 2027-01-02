#!/bin/bash
set -uo pipefail
db=rowbranch_repack
w=$(mktemp -d /tmp/rowbranch-repack.XXXXXX)
trap 'rm -rf "$w"' EXIT
q() { psql -X -q -v VERBOSITY=sqlstate -At -d "$db" "$@" 2>&1 | paste -sd ' '; }

dropdb --if-exists "$db" 2>/dev/null
createdb "$db"
q > /dev/null <<SQL
create extension pg_rowbranch;
create table t (id int primary key, n int unique);
insert into t select g, g from generate_series(1, 3) g;
select rowbranch.enable('t');
select rowbranch.create_branch('b');
select rowbranch.create_tag('g');
set rowbranch.branch = 'b';
update t set n = 20 where id = 2;
SQL
refused=0A000
if [ "$(q -c "select current_setting('server_version_num')::int >= 190000")" = t ]; then move='repack (concurrently)'; else move='vacuum full'; fi
wrong=0
is() {
  [ "$2" = "$3" ] && return
  echo "repack: $1: $2"
  wrong=$((wrong + 1))
}
with_an_old_snapshot() {
  q <<SQL
set rowbranch.branch = '$1';
begin isolation level repeatable read;
select from pg_class limit 0;
\! psql -X -q -d $db -c "$move t"
$2;
commit;
SQL
}
if [ "$move" = 'vacuum full' ]; then
  is "a branch under an old snapshot" "$(with_an_old_snapshot b 'select * from t order by id')" "1|1 2|20 3|3"
else
  is "a branch under an old snapshot" "$(with_an_old_snapshot b 'select * from t order by id')" "ERROR:  40001"
  is "a tag under an old snapshot" "$(with_an_old_snapshot g 'select * from t order by id')" "ERROR:  40001"
  is "a value taken twice under an old snapshot" "$(with_an_old_snapshot b 'insert into t values (4, 3)')" "ERROR:  40001"
  q -c "with slept as materialized (select pg_sleep(2)) select op, new_row from slept, lateral rowbranch.diff('b')" > "$w/late" &
  for _ in $(seq 100); do
    [ "$(q -c "select count(*) from pg_stat_activity where datname = current_database() and wait_event = 'PgSleep'")" = 1 ] && break
    sleep 0.05
  done
  is "the move beside a call" "$(q -c "$move t")" ""
  wait
  is "a call that began before it" "$(cat "$w/late")" 'update|{"n": 20, "id": 2}'
  for kept in $(q -c "select layer from rowbranch.enabled") rowbranch.branch_list rowbranch.pins; do
    is "$kept" "$(q -c "$move $kept")" "ERROR:  $refused"
    is "$kept without concurrently" "$(q -c "repack $kept")" ""
  done
fi
is "the branch" "$(q -c "set rowbranch.branch = 'b'" -c "select * from t order by id")" "1|1 2|20 3|3"
is "the tag" "$(q -c "set rowbranch.branch = 'g'" -c "select * from t order by id")" "1|1 2|2 3|3"
echo "repack: a table that is repacked beside an older snapshot: wrong=$wrong"
dropdb "$db"
[ "$wrong" = 0 ] && echo "repack: PASS" || { echo "repack: FAIL"; exit 1; }
