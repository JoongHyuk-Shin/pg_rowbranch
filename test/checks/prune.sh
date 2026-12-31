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
pick() { picked=${names[$((RANDOM % $1 + $2))]}; }
write_beside_keys() {
  local id=$((RANDOM % 8 + 1)) other=$((RANDOM % 8 + 1)) referenced=berth referencing=sailor
  case $((RANDOM % 4)) in
    0) referencing=buoy ;;
    1) referenced=slot referencing=guest ;;
  esac
  case $((RANDOM % 9)) in
    0) echo "insert into $referenced values ($id, $((other * 10)), 'made $RANDOM') on conflict do nothing;" ;;
    1 | 2) echo "insert into $referencing values ($id, $((other * 10)), 'made $RANDOM') on conflict do nothing;" ;;
    3) echo "update $referencing set number = $((other * 10)) where id = $id;" ;;
    4) echo "update $referenced set note = 'noted $RANDOM' where id between $id and $id + 2;" ;;
    5) echo "delete from $referenced where id = $id;" ;;
    6) echo "delete from $referencing where id = $id;" ;;
    7) echo "update $referenced set number = $((other * 10)) where id = $id;" ;;
    8) echo "do \$\$ begin update $referenced set number = -number where id in ($id, $other); update $referenced t set number = -o.number from $referenced o where t.id in ($id, $other) and o.id = $id + $other - t.id; end \$\$;" ;;
  esac
}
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
  local name rows
  for name in "${names[@]}"; do
    echo "set rowbranch.branch = '$name';"
    for rows in "${shown[@]}"; do echo "select '$name', * from $rows;"; done
    [ -z "${name##b*}" ] || continue
    echo "select tbl, pk, op, old_row, new_row from rowbranch.diff('$name') order by tbl::text, pk;"
    echo "select tbl, pk, base_row, branch_row, parent_row, columns from rowbranch.conflicts('$name') order by tbl::text, pk;"
    echo "select tbl, pk, base_row, session_row, branch_row, columns from rowbranch.conflicts_from('${parent[$name]}') order by tbl::text, pk;"
  done
  echo "reset rowbranch.branch;"
  echo "select k, h.tag, h.row_seen from generate_series(1, 25) k, rowbranch.history('${shown[0]%% *}', jsonb_build_object('id', k)) h order by k, h.tag;"
}
resolve() {
  if [ "$write" = write ]; then
    echo "select rowbranch.resolve('$1', tbl, pk, '$2') from rowbranch.conflicts_from('$1');"
  else
    echo "select format('select rowbranch.resolve(%L, %L, %L, %L)', '$1', tbl, pk, case when hashtext(pk::text || tbl) % 3 = 0 then 'mine' else '$2' end) from rowbranch.conflicts_from('$1') order by tbl::text, pk \\gexec"
  fi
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
      2) echo "select rowbranch.drop_branch('$branch');"
        [ "$write" = write ] || echo "select rowbranch.create_branch('$branch', '${parent[$branch]}');" ;;
      3 | 4) echo "select rowbranch.create_tag('$tag');" ;;
      5) echo "select rowbranch.drop_tag('$tag');" ;;
      6 | 7 | 8) taker=${parent[$branch]} giver=$branch
        [ $((RANDOM % 2)) = 0 ] || { giver=$taker taker=$branch; }
        echo "set rowbranch.branch = '$taker';"
        [ $((RANDOM % 3)) = 0 ] || resolve "$giver" "${sides[$((RANDOM % 2))]}"
        if [ "$giver" = "$branch" ] && [ $((RANDOM % 2)) = 0 ]; then echo "select 'merged', rowbranch.merge('$giver');"; else echo "select 'merged', rowbranch.merge_from('$giver');"; fi ;;
      *) pick 4 0
         echo "set rowbranch.branch = '$picked';"
         "$write"
         "$write"
         [ "$write" = write ] || { "$write"; "$write"; "$write"; } ;;
    esac
    [ $((step % 9)) != 4 ] || echo "commit;"
    [ $((step % 15)) != 0 ] || show
  done
  echo "commit;"
  show
}
compare_runs() {
  local kind=$1 run apart
  write=$2 shown=("${@:3}")
  RANDOM=$seed
  statements > "$w/statements.sql"
  awk '{ print } /^(insert|update|delete|do|select rowbranch|select .merged)/ { print "\\o /dev/null\nselect rowbranch.prune();\n\\o" }' "$w/statements.sql" > "$w/pruned.sql"
  cp "$w/statements.sql" "$w/held.sql"
  for run in held statements pruned; do
    dropdb --if-exists "$db" 2>/dev/null
    createdb "$db"
    q -f "$w/setup.sql" > /dev/null
    if [ "$run" = held ]; then
      PGAPPNAME=holder psql -X -q -d "$db" -c "begin" -c "lock table rowbranch.branch_list in row exclusive mode" -c "select pg_sleep(600)" > /dev/null 2>&1 &
      until [ "$(q -c "select count(*) from pg_stat_activity where application_name = 'holder' and wait_event = 'PgSleep'")" = 1 ]; do sleep 0.05; done
    fi
    PGOPTIONS="-c prunes.from_a_trigger=$run" psql -X -q -At -v ON_ERROR_ROLLBACK=on -v VERBOSITY=terse -v SHOW_CONTEXT=never -d "$db" -f "$w/$run.sql" 2>&1 | sed 's/^psql:[^ ]*: //' > "$w/$run.out"
    q -c "select format('select count(*) from %s union all select count(*) from %s;', history, layer_history) from rowbranch.enabled" | q -f - | awk '{ sum += $1 } END { print sum }' > "$w/$run.kept"
    q -c "select pg_terminate_backend(pid) from pg_stat_activity where application_name = 'holder'" > /dev/null
    wait
  done
  apart=$({ diff "$w/held.out" "$w/statements.out"; diff "$w/statements.out" "$w/pruned.out"; } | grep -c '^[<>]' || true)
  { diff "$w/held.out" "$w/statements.out"; diff "$w/statements.out" "$w/pruned.out"; } | head -10 || true
  echo "prune: $steps random steps on $kind while nothing can be deleted, as they are, and with a prune after each, seed $seed: lines_compared=$(wc -l < "$w/statements.out") lines_apart=$apart merges=$(grep -c '^merged|' "$w/statements.out") errors=$(grep -c '^ERROR' "$w/statements.out") versions_kept=$(cat "$w/held.kept"), $(cat "$w/statements.kept") and $(cat "$w/pruned.kept")"
  answer "lines apart between the runs on $kind" "$apart" 0
  answer "the drops and merges deleted versions of $kind" "$([ "$(cat "$w/statements.kept")" -lt "$(cat "$w/held.kept")" ] && echo yes)" yes
}
printf '%s\n' "create extension pg_rowbranch;" \
  "create table item (id int primary key, n int not null, note text);" \
  "create table pair (a text default 'x', b int, n int not null, note text, primary key (a, b));" \
  "insert into item select g, 0, 'first' from generate_series(1, 20) g;" \
  "insert into pair (b, n) select g, 0 from generate_series(1, 20) g;" \
  "select rowbranch.enable('item'), rowbranch.enable('pair');" \
  "select rowbranch.create_branch('b1'), rowbranch.create_branch('b2', 'b1'), rowbranch.create_branch('b3');" > "$w/setup.sql"
compare_runs "rows" write "item order by id" "pair order by a, b"
cat > "$w/setup.sql" <<SQL
create extension pg_rowbranch;
create table berth (id int primary key, number int unique, note text);
create table sailor (id int primary key, number int references berth (number) on delete set null deferrable initially deferred, note text);
create table buoy (id int primary key, number int, note text);
create table slot (id int primary key, number int unique, note text);
create table guest (id int primary key, number int references slot (number) on update cascade on delete cascade, note text);
insert into berth select g, g * 10, 'first' from generate_series(1, 6) g;
insert into slot select * from berth;
insert into sailor select g, g * 10, 'first' from generate_series(1, 4) g;
insert into guest select * from sailor;
insert into buoy select g, g * 10, 'first' from generate_series(4, 7) g;
alter table buoy add foreign key (number) references berth (number) deferrable not valid;
create function prune_meanwhile() returns trigger language plpgsql as 'begin if current_setting(''prunes.from_a_trigger'', true) = ''pruned'' then perform rowbranch.prune(); end if; return null; end';
create trigger prunes after update or delete on guest for each row execute function prune_meanwhile();
select rowbranch.enable(tbl) from unnest('{berth,sailor,buoy,slot,guest}'::regclass[]) tbl;
select rowbranch.create_branch('b1'), rowbranch.create_branch('b2', 'b1'), rowbranch.create_branch('b3');
SQL
compare_runs "rows with foreign keys" write_beside_keys "berth order by id" "sailor order by id" "buoy order by id" "slot order by id" "guest order by id"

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

q > /dev/null <<SQL
create table long (id int primary key, n int not null);
insert into long select g, 0 from generate_series(1, 2000) g;
select rowbranch.enable('long');
create function wait_between_two_rows() returns trigger language plpgsql as 'begin perform pg_advisory_xact_lock(1); return null; end';
create trigger waits after update on long for each row when (new.id = 1000) execute function wait_between_two_rows();
select rowbranch.create_tag('dropped_first'), rowbranch.create_tag('dropped_last');
SQL
of_the_long=$(q -c "select history from rowbranch.enabled where relid = 'long'::regclass")
ask first "select pg_advisory_lock(1);" > /dev/null
tell writer "update long set n = 1;"
until_it_waits writer
q -c "vacuum $of_the_long"
pages_seen=$(q -c "select relpages from pg_class where oid = '$of_the_long'::regclass")
ask first "select pg_advisory_unlock(1);" > /dev/null
ask writer "" > /dev/null
answer "a statement open while the history was vacuumed writes on past what the vacuum saw" "$(q -c "select $pages_seen > 0 and pg_relation_size('$of_the_long') / current_setting('block_size')::int > $pages_seen")" t
q -c "select rowbranch.drop_tag('dropped_first')" > /dev/null
answer "versions of that statement that a tag still reads, after the drop of another" "$(q -c "select count(*) from $of_the_long")" 2000
q -c "select rowbranch.drop_tag('dropped_last')" -c "select rowbranch.create_tag('next')" -c "select rowbranch.drop_tag('next')" > /dev/null
answer "versions of that statement and pins kept, after the drop of the last and one more" "$(q -c "select count(*) from $of_the_long") $(q -c "select count(*) from rowbranch.pins")" "0 0"
q -c "drop table long" -c "drop function wait_between_two_rows()" -c "update t set n = -1 where id = 2"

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
layer_of_the_dropped=$(q -c "select layer from rowbranch.branch_list where name = 'dropped'")
versions_of_the_dropped() { q -c "select count(*) from $(q -c "select layer_history from rowbranch.enabled where relid = 't'::regclass") where rb_layer = $layer_of_the_dropped"; }
ask pruner "begin; select rowbranch.prune('t');" > /dev/null
q -c "update t set n = 5 where id = 10"
answer "drop_branch beside an open prune" "$(ask writer "select rowbranch.drop_branch('dropped') is not null;")" t
answer "merge_from beside an open prune" "$(ask writer "set rowbranch.branch = 'taking'; select rowbranch.merge_from('main'); reset rowbranch.branch;")" 1
ask pruner "rollback;" > /dev/null
answer "a branch after it took rows beside a prune" "$(at taking "select n from t where id in (9, 10) order by id")" "8 5"
answer "versions of a branch dropped beside a prune that was undone" "$(versions_of_the_dropped)" 1
q -c "select rowbranch.create_tag('next')" -c "select rowbranch.drop_tag('next')" > /dev/null
answer "those after the next drop" "$(versions_of_the_dropped)" 0

versions_of() { q -c "select count(*) from $(q -c "select history from rowbranch.enabled where relid = 't'::regclass") where id = $1 and n = $2"; }
q -c "update t set n = 1 where id between 11 and 17" -c "select rowbranch.create_tag('left'), rowbranch.create_tag('right')" -c "update t set n = 2 where id = 11" > /dev/null
ask first "begin; select rowbranch.drop_tag('left');" > /dev/null
answer "a drop beside another that is open" "$(ask second "select rowbranch.drop_tag('right') is not null;")" t
ask first "commit;" > /dev/null
answer "versions two drops at once both had to leave" "$(versions_of 11 1)" 1
q -c "select rowbranch.create_tag('next')" -c "select rowbranch.drop_tag('next')" > /dev/null
answer "those versions after the next drop" "$(versions_of 11 1)" 0

q -c "select rowbranch.create_tag('older')" -c "update t set n = 3 where id = 12" > /dev/null
ask writer "begin; update t set n = 2 where id = 12;" > /dev/null
ask first "begin; select rowbranch.create_tag('open');" > /dev/null
ask writer "commit;" > /dev/null
q -c "select rowbranch.drop_tag('older')" > /dev/null
ask first "commit;" > /dev/null
answer "a tag whose transaction was open beside a drop" "$(at open "select n from t where id = 12")" 3

q -c "update t set n = 5 where id = 13"
ask first "select rowbranch.pin_reserve();" > /dev/null
ask first "begin isolation level repeatable read; select n from t where id = 13;" > /dev/null
q -c "update t set n = 6 where id = 13" -c "select rowbranch.create_tag('ahead_of_it'), rowbranch.create_tag('lent')" -c "select rowbranch.drop_tag('lent')" > /dev/null
ask first "select rowbranch.create_tag('of_a_snapshot_before_the_drop'); commit;" > /dev/null
answer "a tag of a snapshot older than a drop" "$(at of_a_snapshot_before_the_drop "select n from t where id = 13")" 5
q -c "select rowbranch.create_tag('next')" -c "select rowbranch.drop_tag('next')" > /dev/null
answer "that tag after another drop, beside a tag made ahead of it of a newer snapshot" "$(at of_a_snapshot_before_the_drop "select n from t where id = 13")" 5
q -c "select rowbranch.drop_tag('ahead_of_it')" > /dev/null

above_read_committed() {
  q -c "update t set n = $3 where id = 14" -c "select rowbranch.create_tag('shown')" -c "update t set n = 0 where id = 14" -c "select rowbranch.$1('its_own')" > /dev/null
  ask second "begin isolation level repeatable read; select row_seen from rowbranch.history('t', '{\"id\": 14}') where tag = 'shown';" > /dev/null
  q -c "select rowbranch.drop_tag('shown')" > /dev/null
  answer "a tag that another session dropped, in history() after $2 above READ COMMITTED" "$(ask second "select from rowbranch.$2('its_own'); select row_seen from rowbranch.history('t', '{\"id\": 14}') where tag = 'shown'; commit;")" "{\"n\": $3, \"id\": 14}"
  answer "the version it read" "$(versions_of 14 "$3")" 1
  q -c "select rowbranch.create_tag('next')" -c "select rowbranch.drop_tag('next')" > /dev/null
  answer "that version after the next drop under READ COMMITTED" "$(versions_of 14 "$3")" 0
}
above_read_committed create_tag drop_tag 51
above_read_committed create_branch drop_branch 52

q > /dev/null <<SQL
create function call_once_let_go(call text) returns text language plpgsql as 'begin perform pg_advisory_xact_lock_shared(1); execute ''select from rowbranch.'' || call; return call; end';
create table called (call text);
create table seen (n int);
create rule and_the_history as on insert to called do also insert into seen select (h.row_seen ->> 'n')::int from rowbranch.history('t', '{"id": 14}') h where h.tag = 'shown';
SQL
let_go_meanwhile() {
  ask first "select pg_advisory_unlock(1);" > /dev/null
  ask second "" > /dev/null
}
what_a_rule_reads() {
  answer "a tag that another session dropped, in a rule of a statement that $1" "$(q -c "select n from seen")" "$2"
  answer "the version that rule read" "$(versions_of 14 "$2")" 1
  q -c "select rowbranch.create_tag('next')" -c "select rowbranch.drop_tag('next')" -c "truncate seen" > /dev/null
  answer "that version after the drop after that statement" "$(versions_of 14 "$2")" 0
}
set_up_for_a_rule() {
  q -c "update t set n = $1 where id = 14" -c "select rowbranch.create_tag('shown')" -c "update t set n = 0 where id = 14" -c "select rowbranch.create_tag('its_own')" > /dev/null
  ask first "select pg_advisory_lock(1);" > /dev/null
}
beside_a_rule() {
  set_up_for_a_rule "$3"
  tell second "insert into called values (call_once_let_go(\$\$$1\$\$));"
  until_it_waits second
  ask pruner "begin; select rowbranch.create_tag('holds_the_versions');" > /dev/null
  q -c "select rowbranch.drop_tag('shown')$2" > /dev/null
  ask pruner "rollback;" > /dev/null
  let_go_meanwhile
  what_a_rule_reads "calls $1" "$3"
}
beside_a_rule "drop_tag('its_own')" "" 53
beside_a_rule "prune()" ", rowbranch.drop_tag('its_own')" 54
set_up_for_a_rule 56
q -c "create function write_once_let_go() returns text language plpgsql as 'begin perform pg_advisory_xact_lock_shared(1); update t set n = 9 where id = 14; return ''written''; end'"
tell second "insert into called values (write_once_let_go());"
until_it_waits second
q -c "select rowbranch.drop_tag('shown'), rowbranch.drop_tag('its_own')" -c "select rowbranch.prune()" > /dev/null
let_go_meanwhile
what_a_rule_reads "writes" 56
q -c "drop function write_once_let_go()"

q > /dev/null <<SQL
create table also (id int primary key, n int not null);
insert into also values (1, 0);
select rowbranch.enable('also');
alter function rowbranch.pins_read(regclass) rename to pins_read_at_once;
create function rowbranch.pins_read(tbl regclass) returns table (name text, is_tag boolean, layer integer, layer_read integer, seq bigint, xid xid8, snapshot pg_snapshot) language plpgsql as '
begin
  if current_setting(''application_name'') = ''second'' then perform pg_advisory_xact_lock_shared(1); end if;
  return query select * from rowbranch.pins_read_at_once(tbl);
end';
SQL
set_up_for_a_rule 55
tell second "insert into called values (rowbranch.drop_tag('its_own')::text);"
until_it_waits second
q -c "select rowbranch.drop_tag('shown')" > /dev/null
let_go_meanwhile
what_a_rule_reads "lists what is read as that tag is dropped" 55
q -c "select rowbranch.create_tag('its_own')" -c "update t set n = 1 where id = 14" -c "update also set n = 1" > /dev/null
ask first "select pg_advisory_lock(1);" > /dev/null
tell second "select rowbranch.drop_tag('its_own');"
until_it_waits second
ask writer "begin; select rowbranch.create_tag('open_behind_a_drop');" > /dev/null
q -c "update t set n = 2 where id = 14" -c "update also set n = 2"
let_go_meanwhile
ask writer "commit;" > /dev/null
answer "a tag begun as a drop lists what is read" "$(at open_behind_a_drop "select t.n, also.n from t, also where t.id = 14")" "1|1"
q > /dev/null <<SQL
drop function rowbranch.pins_read(regclass);
alter function rowbranch.pins_read_at_once(regclass) rename to pins_read;
select rowbranch.drop_tag('open_behind_a_drop');
drop table also, called, seen;
SQL

q -c "select rowbranch.create_branch('dropped')" > /dev/null
at dropped "update t set n = 7 where id = 9; update t set n = 8 where id = 9" > /dev/null
layer_of_the_dropped=$(q -c "select layer from rowbranch.branch_list where name = 'dropped'")
answer "versions of a branch before and after it is dropped above READ COMMITTED" "$(versions_of_the_dropped) $(ask second "begin isolation level repeatable read; select from rowbranch.drop_branch('dropped'); commit;")$(versions_of_the_dropped)" "1 0"
for call in "merge('left')" "merge_from('main')"; do
  answer "$call above READ COMMITTED" "$(ask second "begin isolation level serializable; select rowbranch.$call; rollback;")" "ERROR:  rowbranch.${call%(*}() runs under READ COMMITTED only"
done

for locked in "$history" t; do
  q -c "update t set n = 5 where id = 15" -c "select rowbranch.create_tag('beside_a_lock')" -c "update t set n = 2 where id = 15" > /dev/null
  ask pruner "begin; lock table $locked in share mode;" > /dev/null
  answer "a drop beside a lock on $locked" "$(ask second "select rowbranch.drop_tag('beside_a_lock') is not null;")" t
  ask pruner "commit;" > /dev/null
  answer "a version that a lock on $locked kept" "$(versions_of 15 5)" 1
  q -c "select rowbranch.create_tag('next')" -c "select rowbranch.drop_tag('next')" > /dev/null
  answer "that version after the drop after the lock on $locked" "$(versions_of 15 5)" 0
done

q > /dev/null <<SQL
create table unchanged (id int primary key);
create role rowbranch_prune_owner;
grant usage on schema rowbranch to rowbranch_prune_owner;
create table held_up (id int primary key, n int);
create table gone_meanwhile (id int primary key);
insert into held_up values (1, 0);
alter table held_up owner to rowbranch_prune_owner;
alter table gone_meanwhile owner to rowbranch_prune_owner;
select rowbranch.enable('unchanged'), rowbranch.enable('held_up'), rowbranch.enable('gone_meanwhile');
SQL
beside_ddl() {
  q -c "select rowbranch.create_tag('beside_ddl')" -c "update t set n = 5 where id = 18" -c "update t set n = 2 where id = 18" > /dev/null
  ask pruner "begin; select rowbranch.$1;" > /dev/null
  answer "the history that $1 deleted versions of, until it commits" "$(q -c "set lock_timeout = '100ms'" -c "do 'begin lock table $history in share mode; end'" 2>&1 | head -1)" "ERROR:  canceling statement due to lock timeout"
  tell writer "create index on t ($2);"
  until_it_waits writer
  answer "a write after $1 beside CREATE INDEX" "$(ask pruner "update t set n = 3 where id = 18 returning n;")" 3
  [ "$1" != "drop_tag('beside_ddl')" ] || answer "ALTER TABLE of a table that $1 deleted nothing of" "$(q -c "set lock_timeout = '2s'" -c "alter table unchanged add column n int" -c "select 'done'" 2>&1)" "done"
  ask pruner "commit;" > /dev/null
  answer "CREATE INDEX beside $1" "$(ask writer "select 'done';")" "done"
}
beside_ddl "drop_tag('beside_ddl')" n
beside_ddl "prune('t')" "n, id"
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

q -c "select rowbranch.create_tag('beside_a_write')" -c "update t set n = 2 where id = 16" -c "update t set n = 3 where id = 16" > /dev/null
ask writer "begin; update t set n = 4 where id = 16;" > /dev/null
q -c "select rowbranch.drop_tag('beside_a_write')" > /dev/null
ask writer "rollback;" > /dev/null
answer "a version that a write was over as the tag was dropped" "$(versions_of 16 2)" 1
q -c "select rowbranch.create_tag('next')" -c "select rowbranch.drop_tag('next')" > /dev/null
answer "that version after the next drop" "$(versions_of 16 2)" 0

ask pruner "begin; comment on sequence rowbranch.write_seq is null;" > /dev/null
tell first "select rowbranch.create_tag('waits_for_its_number');"
until_it_waits first
q -c "update t set n = 9 where id = 16"
ask pruner "commit;" > /dev/null
ask first "" > /dev/null
answer "a row written as a tag waited for its number, read from the tag" "$(at waits_for_its_number "select n from t where id = 16")" 3
q -c "select rowbranch.drop_tag('waits_for_its_number')" > /dev/null

q > /dev/null <<SQL
create table wide (id int primary key, n int not null, pad text not null);
alter table wide alter column pad set storage plain;
insert into wide select g, 0, repeat('x', 1000) from generate_series(1, 700) g;
select rowbranch.enable('wide'), rowbranch.create_tag('reads_all_of_it');
update wide set n = 1;
SQL
of_the_wide=$(q -c "select history from rowbranch.enabled where relid = 'wide'::regclass")
ask first "begin; select rowbranch.create_tag('open_meanwhile');" > /dev/null
for nth in $(seq 12); do q -c "select rowbranch.create_tag('left_$nth')" -c "update wide set n = n + 1 where id = 1" -c "select rowbranch.drop_tag('left_$nth')"; done > /dev/null
answer "versions of tags dropped while another was being made" "$(q -c "select count(*) from $of_the_wide where id = 1")" 13
ask first "rollback;" > /dev/null
q -c "select rowbranch.create_tag('next')" > /dev/null
answer "the next drop reads the history once" "$(q -c "begin" -c "select rowbranch.drop_tag('next') is not null" -c "select pg_stat_get_xact_blocks_fetched('$of_the_wide'::regclass) - 13 - pg_relation_size('$of_the_wide') / current_setting('block_size')::int < 20, pg_relation_size('$of_the_wide') / current_setting('block_size')::int > 90" -c "commit" | paste -sd' ')" "t t|t"
answer "those versions after the next drop" "$(q -c "select count(*) from $of_the_wide where id = 1")" 1
q -c "select rowbranch.drop_tag('reads_all_of_it')" -c "drop table wide" > /dev/null

q -c "update t set n = 5 where id = 19" -c "select rowbranch.create_tag('of_a_writer')" > /dev/null
ask first "begin; update t set n = 6 where id = 19; select rowbranch.drop_tag('of_a_writer');" > /dev/null
q -c "select rowbranch.create_tag('before_it_commits')" > /dev/null
ask first "commit;" > /dev/null
answer "a tag made while a transaction that wrote and dropped a tag is open" "$(at before_it_commits "select n from t where id = 19")" 5

ask first "begin; update t set n = 2 where id = 17; select rowbranch.create_tag('early');" > /dev/null
q -c "select rowbranch.create_tag('late')" > /dev/null
ask first "commit;" > /dev/null
q -c "update t set n = 3 where id = 17" -c "select rowbranch.drop_tag('early')" -c "select rowbranch.create_tag('next')" -c "select rowbranch.drop_tag('next')" > /dev/null
answer "a version that a later tag did not see being made" "$(versions_of 17 2)" 0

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
two_rows() {
  q -c "select rowbranch.drop_tag(name) from rowbranch.tags()" -c "drop table stamped" -c "create table stamped (id int primary key, n int not null)" \
    -c "insert into stamped values (1, 0), (2, 0)" -c "select rowbranch.enable('stamped')" -c "$1" > /dev/null
}
one_more_drop() { q -c "select rowbranch.create_tag('next')" -c "select rowbranch.drop_tag('next')" > /dev/null; }
q -c "create table stamped ()"
two_rows "select 'no tag'"
ask writer "begin; select pg_current_xact_id() is not null;" > /dev/null
q -c "update stamped set n = 1 where id = 1"
ask writer "update stamped set n = 1 where id = 2;" > /dev/null
q -c "select rowbranch.create_tag('kept')" > /dev/null
ask writer "commit;" > /dev/null
one_more_drop
answer "a tag of two rows that two transactions changed, one of them open as it was made" "$(at kept "select n from stamped order by id")" "1 0"
two_rows "select 'no tag'"
ask writer "begin; update stamped set n = 1 where id = 1; select rowbranch.create_tag('kept'); update stamped set n = 1 where id = 2; commit;" > /dev/null
one_more_drop
answer "a tag that a transaction made between its changes of two rows" "$(at kept "select n from stamped order by id")" "1 0"
two_rows "select rowbranch.create_tag('first')"
ask writer "begin; update stamped set n = 1 where id = 1; select rowbranch.create_tag('kept'); update stamped set n = 1 where id = 2; commit;" > /dev/null
q -c "select rowbranch.create_tag('last')" -c "begin; update stamped set n = 2 where id = 2; update stamped set n = 2 where id = 1; commit" -c "select rowbranch.drop_tag('last')" > /dev/null
one_more_drop
answer "that tag after both rows were changed together, the later one first" "$(at kept "select n from stamped order by id")" "1 0"
two_rows "select rowbranch.create_tag('first')"
ask writer "begin; update stamped set n = 1 where id = 1;" > /dev/null
q -c "update stamped set n = 1 where id = 2" -c "select rowbranch.create_tag('kept')" > /dev/null
ask writer "commit;" > /dev/null
q -c "begin; update stamped set n = 2 where id = 1; update stamped set n = 2 where id = 2; commit"
one_more_drop
answer "a tag made beside one of two changes, after both rows were changed together" "$(at kept "select n from stamped order by id")" "0 1"

kept_of_stamped() { q -c "select count(*) from $(q -c "select ${1:-history} from rowbranch.enabled where relid = 'stamped'::regclass")"; }
two_rows "select 'no tag'"
ask writer "begin; select rowbranch.create_tag('kept'); update stamped set n = 1 where id = 1; select rowbranch.create_tag('passed'); update stamped set n = 2 where id = 1; commit;" > /dev/null
q -c "select rowbranch.drop_tag('passed')" > /dev/null
one_more_drop
answer "versions of a row that a transaction changed twice behind its own tag" "$(kept_of_stamped)" 1
two_rows "select rowbranch.create_tag('passed')"
q -c "update stamped set n = 1"
ask first "\\connect postgres" > /dev/null
ask first "begin isolation level repeatable read; select 1;" > /dev/null
q -c "select rowbranch.drop_tag('passed')" > /dev/null
one_more_drop
answer "versions that a tag read, dropped beside a reader of another database" "$(kept_of_stamped)" 0
ask first "commit;" > /dev/null
ask first "\\connect $db" > /dev/null
two_rows "select rowbranch.create_tag('passed')"
q -c "update stamped set n = 1" -c "select rowbranch.drop_tag('passed')" > /dev/null
ask first "begin isolation level repeatable read; select 1;" > /dev/null
q -c "update stamped set n = 2"
one_more_drop
answer "versions made beside a reader that began after the last tag was dropped" "$(kept_of_stamped)" 0
ask first "commit;" > /dev/null
two_rows "select rowbranch.create_branch('worked_on')"
at worked_on "update stamped set n = 1" > /dev/null
q -c "select rowbranch.create_tag('of_main')" > /dev/null
at worked_on "update stamped set n = 2" > /dev/null
ask first "begin isolation level repeatable read; select 1;" > /dev/null
q -c "begin; select rowbranch.drop_tag('of_main'); rollback" > /dev/null
one_more_drop
answer "versions of a branch beside a tag of main whose drop was undone" "$(kept_of_stamped layer_history)" 0
ask first "commit;" > /dev/null
q -c "select rowbranch.drop_tag('of_main'), rowbranch.drop_branch('worked_on')" -c "drop table stamped" > /dev/null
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
createdb "$db"
q > /dev/null <<SQL
create extension pg_rowbranch;
create table own (id int primary key, n int not null);
insert into own select g, 0 from generate_series(0, 3) g;
select rowbranch.enable('own');
select rowbranch.create_tag('stays');
SQL
printf '%s\n' "set rowbranch.branch = 'main';" 'update own set n = n + 1 where id = :client_id;' "select rowbranch.create_tag('tag_:client_id');" \
  "select rowbranch.create_branch('branch_:client_id');" "set rowbranch.branch = 'branch_:client_id';" 'update own set n = n + 1 where id = :client_id;' \
  "select rowbranch.merge('branch_:client_id');" 'update own set n = n + 1 where id = :client_id;' "set rowbranch.branch = 'main';" \
  "select rowbranch.drop_tag('tag_:client_id');" "select rowbranch.drop_branch('branch_:client_id');" > "$w/round.sql"
pgbench -n -c 4 -T "${WRITER_SECS:-3}" -f "$w/round.sql" "$db" > "$w/rounds.log" 2>&1 || true
rounds=$(sed -n 's/^number of transactions actually processed: \([0-9]*\).*/\1/p' "$w/rounds.log")
q -c "select rowbranch.create_tag('last')" -c "select rowbranch.drop_tag('last')" > /dev/null
versions_kept=$(q -c "select count(*) from $(q -c "select history from rowbranch.enabled")")
echo "prune: 4 sessions that make, merge and drop: rounds=$rounds errors=$(grep -c 'ERROR' "$w/rounds.log" || true) versions_kept=$versions_kept"
grep -m 5 ERROR "$w/rounds.log" || true
answer "errors of sessions that make, merge and drop" "$(grep -c 'ERROR' "$w/rounds.log" || true)" 0
answer "rows after those sessions" "$(q -c "select count(*) from own where n > 0 and n % 2 = 0")" 4
answer "rows of a tag older than those sessions" "$(at stays "select n from own order by id")" "0 0 0 0"
answer "versions left beside those of the older tag after one more drop" "$versions_kept" 4
answer "pins left beside that of the older tag" "$(q -c "select count(*) from rowbranch.pins")" 1
dropdb "$db"
if [ "$failed" = 0 ]; then echo "prune: PASS"; else echo "prune: FAIL"; exit 1; fi
