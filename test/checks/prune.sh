#!/bin/bash
set -euo pipefail
seed=${SEED:-20261226}
steps=${STEPS:-120}
db=rowbranch_prune
w=$(mktemp -d /tmp/rowbranch-prune.XXXXXX)
trap 'rm -rf "$w"' EXIT
q() { psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" "$@"; }
failed=0
answer() {
  if [ "$2" != "$3" ]; then
    echo "prune: $1: expected '$3', got '$2'"
    failed=$((failed + 1))
  fi
}

names=(main b1 b2 b3 t1 t2 t3)
declare -A parent=([main]=b1 [b1]=main [b2]=b1 [b3]=main [t1]=main [t2]=main [t3]=main)
RANDOM=$seed
pick() { picked=${names[$((RANDOM % $1 + $2))]}; }
write() {
  local id=$((RANDOM % 25 + 1)) other=$((RANDOM % 25 + 1)) n=$((RANDOM % 5)) tbl column
  if [ $((RANDOM % 3)) = 0 ]; then tbl=pair column=b; else tbl=item column=id; fi
  case $((RANDOM % 6)) in
    0 | 1) echo "insert into $tbl ($column, n, note) values ($id, $n, 'made $RANDOM') on conflict do nothing;" ;;
    2) echo "update $tbl set n = $n where $column = $id;" ;;
    3) echo "update $tbl set note = 'noted $RANDOM' where $column between $id and $id + 3;" ;;
    4) echo "delete from $tbl where $column = $id;" ;;
    5) echo "update $tbl set $column = $other where $column = $id;" ;;
  esac
}
show() {
  local name
  for name in "${names[@]}"; do
    echo "set rowbranch.branch = '$name';"
    echo "select '$name', * from item order by id;"
    echo "select '$name', * from pair order by a, b;"
    [ -z "${name##b*}" ] || continue
    echo "select tbl, pk, op, old_row, new_row from rowbranch.diff('$name') order by tbl::text, pk;"
    echo "select tbl, pk, base_row, branch_row, parent_row, columns from rowbranch.conflicts('$name') order by tbl::text, pk;"
    echo "select tbl, pk, base_row, session_row, branch_row, columns from rowbranch.conflicts_from('${parent[$name]}') order by tbl::text, pk;"
  done
  echo "reset rowbranch.branch;"
  echo "select k, h.tag, h.row_seen from generate_series(1, 25) k, rowbranch.history('item', jsonb_build_object('id', k)) h order by k, h.tag;"
}
statements() {
  local step picked branch tag taker giver sides=(mine theirs)
  for step in $(seq "$steps"); do
    [ $((step % 9)) != 0 ] || echo "begin;"
    pick 3 4
    tag=$picked
    pick 3 1
    branch=$picked
    case $((RANDOM % 16)) in
      0 | 1) echo "select rowbranch.create_branch('$branch', '${parent[$branch]}');" ;;
      2) echo "select rowbranch.drop_branch('$branch');" ;;
      3 | 4) echo "select rowbranch.create_tag('$tag');" ;;
      5) echo "select rowbranch.drop_tag('$tag');" ;;
      6 | 7 | 8) taker=${parent[$branch]} giver=$branch
        [ $((RANDOM % 2)) = 0 ] || { giver=$taker taker=$branch; }
        echo "set rowbranch.branch = '$taker';"
        [ $((RANDOM % 3)) = 0 ] || echo "select rowbranch.resolve('$giver', tbl, pk, '${sides[$((RANDOM % 2))]}') from rowbranch.conflicts_from('$giver');"
        if [ "$giver" = "$branch" ] && [ $((RANDOM % 2)) = 0 ]; then echo "select 'merged', rowbranch.merge('$giver');"; else echo "select 'merged', rowbranch.merge_from('$giver');"; fi ;;
      *) pick 4 0
         echo "set rowbranch.branch = '$picked';"
         write
         write ;;
    esac
    [ $((step % 9)) != 4 ] || echo "commit;"
    [ $((step % 15)) != 0 ] || show
  done
  echo "commit;"
  show
}
printf '%s\n' "create extension pg_rowbranch;" \
  "create table item (id int primary key, n int not null, note text);" \
  "create table pair (a text default 'x', b int, n int not null, note text, primary key (a, b));" \
  "insert into item select g, 0, 'first' from generate_series(1, 20) g;" \
  "insert into pair (b, n) select g, 0 from generate_series(1, 20) g;" \
  "select rowbranch.enable('item'), rowbranch.enable('pair');" \
  "select rowbranch.create_branch('b1'), rowbranch.create_branch('b2', 'b1'), rowbranch.create_branch('b3');" > "$w/setup.sql"
statements > "$w/statements.sql"
awk '{ print } /^(insert|update|delete|select rowbranch|select .merged)/ { print "\\o /dev/null\nselect rowbranch.prune();\n\\o" }' "$w/statements.sql" > "$w/pruned.sql"
for run in statements pruned; do
  dropdb --if-exists "$db" 2>/dev/null
  createdb "$db"
  q -f "$w/setup.sql" > /dev/null
  psql -X -q -At -v ON_ERROR_ROLLBACK=on -v VERBOSITY=terse -v SHOW_CONTEXT=never -d "$db" -f "$w/$run.sql" 2>&1 | sed 's/^psql:[^ ]*: //' > "$w/$run.out"
  q -c "select format('select count(*) from %s union all select count(*) from %s;', history, layer_history) from rowbranch.enabled" | q -f - | awk '{ sum += $1 } END { print sum }' > "$w/$run.kept"
done
apart=$(diff "$w/statements.out" "$w/pruned.out" | grep -c '^[<>]' || true)
diff "$w/statements.out" "$w/pruned.out" | head -10 || true
echo "prune: $steps random steps with and without a prune after each statement, seed $seed: lines_compared=$(wc -l < "$w/statements.out") lines_apart=$apart merges=$(grep -c '^merged|' "$w/statements.out") errors_in_both=$(grep -c '^ERROR' "$w/statements.out") versions_kept=$(cat "$w/statements.kept") and $(cat "$w/pruned.kept")"
answer "lines apart between the two runs" "$apart" 0

dropdb "$db"
createdb "$db"
q > /dev/null <<SQL
create extension pg_rowbranch;
create table t (id int primary key, n int not null);
insert into t select g, 0 from generate_series(1, 20) g;
select rowbranch.enable('t');
update t set n = -1 where id = 2;
SQL
declare -A into
for session in first second pruner writer; do
  mkfifo "$w/$session.in"
  PGAPPNAME=$session PGOPTIONS='-c statement_timeout=20s' psql -X -q -At -v VERBOSITY=terse -d "$db" < "$w/$session.in" > "$w/$session.said" 2>&1 &
  exec {opened}> "$w/$session.in"
  into[$session]=$opened
done
tell() { printf '%s\n' "$2" >&"${into[$1]}"; }
ask() {
  local nth=$(($(grep -c '^== ' "$w/$1.said" || true) + 1))
  tell "$1" "$2"
  tell "$1" "\\echo == $nth"
  for _ in $(seq 600); do
    ! grep -qx "== $nth" "$w/$1.said" || break
    sleep 0.05
  done
  awk -v from="== $((nth - 1))" -v upto="== $nth" -v is_on="$((nth == 1))" '$0 == upto { is_on = 0 } is_on && $0 != "" { print } $0 == from { is_on = 1 }' "$w/$1.said" | paste -sd' '
}
until_it_waits() {
  for _ in $(seq 200); do
    [ "$(q -c "select count(*) from pg_stat_activity where application_name = '$1' and wait_event_type = 'Lock' and wait_event like '${2:-%}'")" = 0 ] || return 0
    sleep 0.05
  done
}
at() { PGOPTIONS="-c rowbranch.branch=$1" q -c "$2" | paste -sd' '; }

ask first "begin; select rowbranch.create_tag('made_before');" > /dev/null
q -c "update t set n = 1 where id = 1"
tell pruner "select rowbranch.prune('t');"
until_it_waits pruner
ask second "begin; select rowbranch.create_branch('made_while_it_waits');" > /dev/null
q -c "update t set n = 2 where id = 1"
ask first "commit;" > /dev/null
answer "what a prune deletes that waited for a tag being made" "$(ask pruner "")" 1
ask second "commit;" > /dev/null
answer "a tag whose transaction was open as the prune began" "$(at made_before "select n from t where id = 1")" 0
answer "a branch made while the prune waited" "$(at made_while_it_waits "select n from t where id = 1")" 1

ask first "select rowbranch.pin_reserve();" > /dev/null
q -c "update t set n = 1 where id = 3"
ask first "begin isolation level repeatable read; select n from t where id = 3;" > /dev/null
q -c "update t set n = 2 where id = 3" -c "select rowbranch.prune('t')" > /dev/null
ask first "select rowbranch.create_tag('of_an_older_snapshot'); commit;" > /dev/null
answer "a tag of a snapshot older than the prune" "$(at of_an_older_snapshot "select n from t where id = 3")" 1

q -c "select rowbranch.drop_tag('of_an_older_snapshot')" > /dev/null
history=$(q -c "select history from rowbranch.enabled where relid = 't'::regclass")
ask first "select rowbranch.pin_reserve();" > /dev/null
ask first "begin isolation level repeatable read; select n from t where id = 3;" > /dev/null
q -c "update t set n = 1 where id = 3"
ask second "begin; lock table $history in share mode;" > /dev/null
tell pruner "select rowbranch.prune('t');"
until_it_waits pruner
ask first "select rowbranch.create_branch('made_meanwhile'); commit;" > /dev/null
ask second "commit;" > /dev/null
ask pruner "" > /dev/null
answer "a branch of a snapshot older than the prune, made as it waited for the history" "$(at made_meanwhile "select n from t where id = 3")" 2
q -c "select rowbranch.drop_branch('made_meanwhile')" > /dev/null
beside_an_open_prune() {
  local id=$1 pruned=$2
  q -c "update t set n = 1 where id = $id" -c "update t set n = 2 where id = $id"
  ask pruner "begin; select rowbranch.prune('t');" > /dev/null
  answer "a write beside an open prune, $3" "$(ask writer "begin; update t set n = 3 where id = $id returning n;")" 3
  q -c "select rowbranch.create_tag('beside_$id')" > /dev/null
  ask writer "commit;" > /dev/null
  ask pruner "$pruned;" > /dev/null
  q -c "update t set n = 4 where id = $id"
  answer "a tag made between a write and the end of a prune, $3" "$(at "beside_$id" "select n from t where id = $id")" 2
}
beside_an_open_prune 4 rollback "undone"
beside_an_open_prune 5 commit "kept"
q -c "create publication everything for all tables" 2> /dev/null
beside_an_open_prune 6 rollback "undone, published"
beside_an_open_prune 7 commit "kept, published"
q -c "drop publication everything"

q -c "update t set n = 1 where id = 8" -c "update t set n = 2 where id = 8"
ask writer "begin; update t set n = 3 where id = 8;" > /dev/null
versions=$(q -c "select count(*) from $history")
deleted=$(ask pruner "select rowbranch.prune('t');")
answer "versions that a prune beside a write that is open says it deleted" "$deleted" "$((versions - $(q -c "select count(*) from $history")))"
ask writer "rollback;" > /dev/null

for call in "prune()" "prune('t')"; do
  ask first "begin; select rowbranch.create_tag('ahead_of_ddl');" > /dev/null
  tell pruner "select rowbranch.$call >= 0;"
  until_it_waits pruner
  answer "ALTER TABLE after a tag in one transaction, beside $call that waits for it" "$(ask first "alter table t alter column n set default 0; select 'done'; rollback;")" "done"
  answer "$call that waited for that transaction" "$(ask pruner "")" t
done

for ends in "" "commit;"; do
  ask writer "update t set n = n where id = 20;" > /dev/null
  q -c "select rowbranch.prune('t')" -c "update t set n = 1 where id = 20" -c "update t set n = 2 where id = 20" -c "alter table $history set (fillfactor = 85)" > /dev/null
  ask first "begin; lock table pg_publication in access exclusive mode;" > /dev/null
  tell writer "update t set n = 3 where id = 20 returning n;"
  until_it_waits writer
  answer "tables that write holds as it waits" "$(q -c "select string_agg(l.relation::regclass::text, ' ' order by l.relation) from pg_locks l join pg_stat_activity a using (pid) where a.application_name = 'writer' and l.granted and l.relation in ('t'::regclass, '$history'::regclass)")" "t $history"
  answer "a prune beside a write that has found the version to write over" "$(ask pruner "${ends:+begin; }select rowbranch.prune('t');")" 1
  ask first "commit;" > /dev/null
  if [ -n "$ends" ]; then
    until_it_waits writer transactionid
    answer "what that write waits for while the prune is open" "$(q -c "select wait_event from pg_stat_activity where application_name = 'writer'")" transactionid
    ask pruner "$ends" > /dev/null
  fi
  answer "that write" "$(ask writer "")" 3
done

q -c "select rowbranch.create_branch('dropped'), rowbranch.create_branch('taking')" > /dev/null
for branch in dropped taking; do at "$branch" "update t set n = 7 where id = 9; update t set n = 8 where id = 9" > /dev/null; done
ask pruner "begin; select rowbranch.prune('t');" > /dev/null
q -c "update t set n = 5 where id = 10"
answer "drop_branch beside an open prune" "$(ask writer "select rowbranch.drop_branch('dropped') is not null;")" t
answer "merge_from beside an open prune" "$(ask writer "set rowbranch.branch = 'taking'; select rowbranch.merge_from('main'); reset rowbranch.branch;")" 1
ask pruner "rollback;" > /dev/null
answer "a branch after it took rows beside a prune" "$(at taking "select n from t where id in (9, 10) order by id")" "8 5"

q > /dev/null <<SQL
create function prune_once_let_go() returns bigint language plpgsql as 'begin perform pg_advisory_xact_lock_shared(1); return rowbranch.prune(); end';
create table called (deleted bigint);
create table seen (n int);
create rule and_the_history as on insert to called do also insert into seen select (h.row_seen ->> 'n')::int from rowbranch.history('t', '{"id": 14}') h where h.tag = 'shown';
update t set n = 5 where id = 14;
select rowbranch.create_tag('shown');
update t set n = 6 where id = 14;
SQL
ask first "select pg_advisory_lock(1);" > /dev/null
tell second "insert into called values (prune_once_let_go());"
until_it_waits second
q -c "select rowbranch.drop_tag('shown')" > /dev/null
ask first "select pg_advisory_unlock(1);" > /dev/null
ask second "" > /dev/null
answer "a tag that another session dropped, in a rule of a statement that prunes" "$(q -c "select n from seen")" 5
answer "versions of that tag, before the next prune and after it" "$(q -c "select count(*) from $history where id = 14 and n = 5" -c "select rowbranch.prune() > 0" -c "select count(*) from $history where id = 14 and n = 5" | paste -sd' ')" "1 t 0"
q > /dev/null <<SQL
create function write_once_let_go() returns bigint language plpgsql as 'begin perform pg_advisory_xact_lock_shared(1); update t set n = 9 where id = 15; return 1; end';
create or replace rule and_the_history as on insert to called do also insert into seen select (h.row_seen ->> 'n')::int from rowbranch.history('t', '{"id": 15}') h where h.tag = 'shown';
delete from seen;
update t set n = 5 where id = 15;
select rowbranch.create_tag('shown');
update t set n = 6 where id = 15;
SQL
ask first "select pg_advisory_lock(1);" > /dev/null
tell second "insert into called values (write_once_let_go());"
until_it_waits second
q -c "select rowbranch.drop_tag('shown')" -c "select rowbranch.prune()" > /dev/null
ask first "select pg_advisory_unlock(1);" > /dev/null
ask second "" > /dev/null
answer "a tag dropped and pruned after, in a rule of a statement that writes" "$(q -c "select n from seen")" 5
q -c "drop table called, seen" -c "drop function prune_once_let_go(), write_once_let_go()"

q > /dev/null <<SQL
create role rowbranch_prune_owner;
grant usage on schema rowbranch to rowbranch_prune_owner;
create table held_up (id int primary key, n int);
create table gone_meanwhile (id int primary key);
insert into held_up values (1, 0);
alter table held_up owner to rowbranch_prune_owner;
alter table gone_meanwhile owner to rowbranch_prune_owner;
select rowbranch.enable('held_up'), rowbranch.enable('gone_meanwhile');
SQL
q -c "select rowbranch.create_tag('beside_ddl')" -c "update t set n = 5 where id = 18" -c "update t set n = 2 where id = 18" > /dev/null
ask pruner "begin; select rowbranch.prune('t');" > /dev/null
tell writer "create index on t (n, id);"
until_it_waits writer
answer "a write after prune('t') beside CREATE INDEX" "$(ask pruner "update t set n = 3 where id = 18 returning n;")" 3
ask pruner "commit;" > /dev/null
answer "CREATE INDEX beside prune('t')" "$(ask writer "select 'done';")" "done"
q -c "select rowbranch.drop_tag('beside_ddl')" > /dev/null

q -c "update held_up set n = 1" -c "update held_up set n = 2"
ask first "begin; select rowbranch.create_tag('holds_the_prune');" > /dev/null
ask pruner "set role rowbranch_prune_owner;" > /dev/null
tell pruner "select rowbranch.prune();"
until_it_waits pruner
q -c "drop table gone_meanwhile"
ask first "rollback;" > /dev/null
answer "a prune of every table while one of them is dropped" "$(ask pruner "reset role;")" 1
q -c "drop table held_up" -c "drop owned by rowbranch_prune_owner" -c "drop role rowbranch_prune_owner"

ask first "begin; set local rowbranch.branch = 'made_before'; declare rows_of_the_tag cursor for select n from t order by id; fetch 1 from rows_of_the_tag;" > /dev/null
q -c "select rowbranch.drop_tag('made_before')" -c "select rowbranch.prune()" > /dev/null
answer "a cursor open on a tag that another session dropped" "$(ask first "fetch 3 from rows_of_the_tag; commit;")" "-1 0 0"

an_older_snapshot() {
  local before
  before=$(ask first "begin isolation level repeatable read; $2")
  ask second "$4" > /dev/null
  ask first "$5" > /dev/null
  answer "$1, as an older snapshot had it and has it after a write" "$before, $(ask first "$2 rollback;")" "$3, $3"
}
prune="select rowbranch.prune();"
history_of() { echo "select string_agg(tag || ' ' || coalesce(row_seen ->> 'n', 'none'), ' ' order by tag) from rowbranch.history('t', '{\"id\": $1}') where tag ~ '^older';"; }
diff_of() { echo "select string_agg(concat_ws(' ', pk ->> 'id', op, old_row ->> 'n', new_row ->> 'n'), ' ' order by pk::text) from rowbranch.diff('$1'); select count(*) from rowbranch.conflicts('$1');"; }
q -c "select rowbranch.drop_tag(name) from rowbranch.tags()" -c "select rowbranch.drop_branch(name) from rowbranch.branches() where name <> 'main'" > /dev/null
q -c "select rowbranch.create_tag('older')" -c "insert into t values (31, 1)"
an_older_snapshot "a tag dropped that saw no row" "$(history_of 31)" "older none" "select rowbranch.drop_tag('older'); $prune" "update t set n = 5 where id = 31;"
q -c "select rowbranch.create_tag('older')" -c "insert into t values (32, 1)"
ask second "begin; select rowbranch.drop_tag('older');" > /dev/null
an_older_snapshot "a tag whose drop was open as the snapshot was taken" "$(history_of 32)" "older none" "commit; $prune" "update t set n = 5 where id = 32;"
q -c "insert into t values (39, 0)"
ask writer "begin; update t set n = 1 where id = 39;" > /dev/null
q -c "select rowbranch.create_tag('older')" > /dev/null
ask writer "commit;" > /dev/null
an_older_snapshot "a tag dropped that was made beside a write" "$(history_of 39)" "older 0" "select rowbranch.drop_tag('older'); $prune" "update t set n = 5 where id = 39;"
q -c "insert into t values (33, 0)" -c "select rowbranch.create_tag('older_1')" -c "update t set n = 1 where id = 33" -c "select rowbranch.create_tag('older_2')" -c "update t set n = 2 where id = 33"
an_older_snapshot "the later of two tags dropped" "$(history_of 33)" "older_1 0 older_2 1" "select rowbranch.drop_tag('older_2'); $prune" "update t set n = 5 where id = 33;"
q -c "select rowbranch.drop_tag('older_1')" > /dev/null
for taker in main merged; do
  if [ "$taker" = main ]; then giver=merged call="merge('merged')"; else giver=main call="merge_from('main')"; fi
  q -c "delete from t where id > 30" -c "insert into t values (34, 0), (35, 0)" -c "select rowbranch.create_branch('merged')" -c "update t set n = 1 where id in (34, 35)" -c "insert into t values (36, 1)" > /dev/null
  at merged "update t set n = 7 where id = 35"
  an_older_snapshot "a branch and $call" "$(diff_of merged)" "35 update 0 7 1" "set rowbranch.branch = '$taker'; select rowbranch.resolve('$giver', 't', '{\"id\": 35}', 'mine'), rowbranch.$call; reset rowbranch.branch; $prune" "update t set n = 5 where id > 30;"
  q -c "select rowbranch.drop_branch('merged')" > /dev/null
done
layers() {
  q -c "delete from t where id > 30" -c "insert into t values (37, 0)" -c "select rowbranch.create_branch('middle')" > /dev/null
  at middle "update t set n = 1 where id = 37; select rowbranch.create_branch('topmost', 'middle'); update t set n = 2 where id = 37; insert into t values (38, 8)" > /dev/null
  at topmost "update t set n = 7 where id = 37; insert into t values (38, 9)"
}
layers
an_older_snapshot "a branch of a branch dropped and pruned after" "$(diff_of topmost)" "37 update 1 7 38 insert 9 2" "select rowbranch.drop_branch('topmost'); $prune" "set local rowbranch.branch = 'middle'; update t set n = 5 where id > 30; reset rowbranch.branch;"
q -c "select rowbranch.drop_branch('middle')" > /dev/null
layers
an_older_snapshot "a branch of a branch dropped, and a prune of that snapshot" "$(diff_of topmost)" "37 update 1 7 38 insert 9 2" "select rowbranch.drop_branch('topmost');" "$prune"
q -c "select rowbranch.drop_branch('middle')" > /dev/null
for session in first second pruner writer; do tell "$session" '\q'; done
wait

q > /dev/null <<SQL
create table account (id int primary key, n int not null);
insert into account select g, 100 from generate_series(1, 50) g;
select rowbranch.enable('account');
select rowbranch.create_branch('worked_on');
SQL
printf '%s\n' '\set one random(1, 49)' '\set other random(:one + 1, 50)' '\set much random(1, 9)' \
  'begin; update account set n = n - :much where id = :one; update account set n = n + :much where id = :other; commit;' > "$w/move.sql"
pgbench -n -c 4 -T "${WRITER_SECS:-3}" -f "$w/move.sql" "$db" > "$w/main.log" 2>&1 &
PGOPTIONS='-c rowbranch.branch=worked_on' pgbench -n -c 2 -T "${WRITER_SECS:-3}" -f "$w/move.sql" "$db" > "$w/branch.log" 2>&1 &
sleep 0.3
prunes=0
made=0
while [ -n "$(jobs -r)" ] && jobs > /dev/null; do
  prunes=$((prunes + 1))
  q -c "select rowbranch.prune('account')" > /dev/null &
  pruning=$!
  while kill -0 "$pruning" 2> /dev/null; do
    made=$((made + 1))
    q -c "select rowbranch.create_tag('tag_$made'), rowbranch.create_branch('branch_$made', 'worked_on')" > /dev/null
    for name in "tag_$made" "branch_$made"; do at "$name" "select md5(string_agg(id || ' ' || n, ',' order by id)) || ' ' || sum(n) from account" > "$w/$name.then"; done
  done
done
wait
q -c "select rowbranch.prune('account')" > /dev/null
moved=0
for name in $(q -c "select name from rowbranch.branch_list where name ~ '^(tag|branch)_'"); do
  at "$name" "select md5(string_agg(id || ' ' || n, ',' order by id)) || ' ' || sum(n) from account" | cmp -s - "$w/$name.then" && grep -q ' 5000$' "$w/$name.then" || moved=$((moved + 1))
done
echo "prune: beside writers of main and of a branch: prunes=$prunes tags_and_branches_made=$((made * 2)) that_read_other_rows=$moved transactions=$(sed -n 's/^number of transactions actually processed: \([0-9]*\).*/\1/p' "$w/main.log") and $(sed -n 's/^number of transactions actually processed: \([0-9]*\).*/\1/p' "$w/branch.log")"
answer "tags and branches made beside writers that read other rows" "$moved" 0
answer "tags and branches were made beside writers" "$([ "$made" -gt 0 ] && echo yes)" yes
dropdb "$db"
if [ "$failed" = 0 ]; then echo "prune: PASS"; else echo "prune: FAIL"; exit 1; fi
