#!/bin/bash
set -euo pipefail
db=rowbranch_rows_in_key_order
w=$(mktemp -d /tmp/rowbranch-order.XXXXXX)
trap 'rm -rf "$w"' EXIT
q() { psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" "$@"; }

dropdb --if-exists "$db" 2>/dev/null
createdb "$db"
q > /dev/null <<SQL
create extension pg_rowbranch;
create sequence second_seen;
create function set_code() returns trigger language plpgsql as \$\$ begin new.code := new.id || ' set'; return new; end \$\$;
create function take_the_code() returns trigger language plpgsql as \$\$ begin delete from t where code = new.code; return new; end \$\$;
create function lower_code() returns trigger language plpgsql as \$\$ begin new.code := lower(new.code); return new; end \$\$;
create schema plain;
create schema held;
SQL
for schema in plain held; do
  q > /dev/null <<SQL
set search_path = $schema, public;
create table t (id int primary key, code text unique, n int not null default 0);
insert into t select g, 'c' || g from generate_series(1, 400) g;
create trigger take_the_code before insert on t for each row when (new.n = -1) execute function take_the_code();
create trigger lower_code before insert on t for each row when (new.n = -2) execute function lower_code();
create table parent (id int primary key, code text unique, children int not null default 0);
insert into parent select g, 'p' || g from generate_series(1, 9) g;
create table child (id int primary key, parent int references parent, code text references parent (code),
  label text unique, note text, note_key text generated always as (lower(note)) stored unique);
insert into child select g from generate_series(11, 19) g;
create table made (id int, n int, key int generated always as (id + 100) stored primary key);
insert into made values (1, 1);
create trigger set_code before update on parent for each row when (new.children < 0) execute function set_code();
SQL
done
q > /dev/null <<SQL
select rowbranch.enable('held.t'), rowbranch.enable('held.parent'), rowbranch.enable('held.child'), rowbranch.enable('held.made');
select rowbranch.create_branch('b');
set rowbranch.branch = 'b';
update held.t set n = 0 where id % 10 = 4;
update held.t set n = 0 where id % 10 in (1, 3);
delete from held.t where id = 71;
update held.parent set children = 0;
update held.child set parent = null;
update held.made set n = 0;
SQL
q -c "delete from plain.t where id = 71"

wrong=0
answer() {
  local schema=$1 first=$2 next=$3 second=$4 asked seen=0 second_session
  export PGOPTIONS="-c search_path=$schema,public -c rowbranch.branch=$([ "$schema" = held ] && echo b)"
  asked=$(q -c "select last_value from second_seen")
  PGAPPNAME=first q -v VERBOSITY=sqlstate -c "begin" -c "$first" -c "do 'begin for i in 1 .. 600 loop exit when (select last_value from second_seen) > $asked; perform pg_sleep(0.05); end loop; end'" -c "$next" -c "commit" > "$w/$schema.first" 2>&1 &
  for i in $(seq 600); do
    [ "$(q -c "select count(*) from pg_stat_activity where application_name = 'first' and wait_event = 'PgSleep'")" = 1 ] && break
    sleep 0.05
  done
  PGAPPNAME=second q -v VERBOSITY=sqlstate -c "$second" > "$w/$schema.second" 2>&1 &
  second_session=$!
  while [ "$seen" = 0 ] && kill -0 "$second_session" 2>/dev/null; do
    seen=$(q -c "select count(*) from pg_stat_activity where application_name = 'second' and wait_event_type = 'Lock'")
    sleep 0.05
  done
  q -c "select setval('second_seen', $asked + 1)" > /dev/null
  wait
  [[ $second == *"order by"* ]] || sort -o "$w/$schema.second" "$w/$schema.second"
  echo "the first: $(tr '\n' ' ' < "$w/$schema.first"); the second waited=$seen: $(tr '\n' ' ' < "$w/$schema.second")" > "$w/$schema"
}
beside() {
  answer plain "$@"
  answer held "$@"
  if ! cmp -s "$w/plain" "$w/held" || grep -q 40P01 "$w/plain"; then
    echo "rows_in_key_order: '$1; $2' beside '$3': on the branch $(cat "$w/held"), on a plain table $(cat "$w/plain")"
    wrong=$((wrong + 1))
  fi
}
one_then_next() { beside "update t set n = n + 1 where id = $1" "update t set n = n + 1 where id = $2" "$3"; }
one_then_next 1 2 "update t set n = n + 10 where id in (1, 2) returning id, n"
one_then_next 11 12 "delete from t where id in (11, 12) returning id, n"
one_then_next 21 22 "insert into t (id) values (21), (22) on conflict (id) do update set n = t.n + 10 returning id, n"
one_then_next 31 32 "insert into t (id, code) values (1031, 'c31'), (1032, 'c32') on conflict (code) do update set n = t.n + 10 returning id, n"
one_then_next 41 42 "merge into t using (values (41), (42)) v (id) on t.id = v.id when matched then update set n = t.n + 10 returning t.id, t.n"
one_then_next 101 102 "insert into t (id) values (101), (102), (601) on conflict do nothing returning id"
one_then_next 51 52 "select id, n from t where id in (51, 52) order by id for update"
one_then_next 63 64 "update t set n = n + 10 where id between 63 and 64"
one_then_next 141 142 "begin; declare c cursor for select id, n from t where id in (141, 142) order by id for update; fetch 1 from c; commit"
beside "insert into t (id) values (71) on conflict (id) do update set n = t.n + 1" "update t set n = n + 1 where id = 81" \
  "insert into t (id) values (71), (81) on conflict (id) do update set n = t.n + 10 returning id, n"
beside "insert into child values (1, 1)" "update parent set children = children + 1 where id = 1" \
  "begin; insert into child values (2, 1); update parent set children = children + 1 where id = 1; commit"
beside "insert into child values (3, 3, 'p3')" "select 1" "update parent set code = 'given' where id = 3"
beside "insert into child values (4, 4, 'p4')" "select 1" "update parent set children = -1 where id = 4"
beside "update t set n = n + 1 where id = 91" "select 1" "select id from t where id in (91, 92) for update skip locked"
beside "update t set n = n + 1 where id = 111" "select 1" "merge into t using (values (111), (511)) v (id) on t.id = v.id when not matched then insert (id) values (v.id) returning t.id"
beside "update t set n = n + 1 where id = 121" "select 1" \
  "merge into t using (values (121, false), (122, true)) v (id, changes) on t.id = v.id when matched and v.changes then update set n = t.n + 10 returning t.id, t.n"
one_then_next 131 132 "merge into t using (values (131, false), (131, true), (131, false), (132, true)) v (id, changes) on t.id = v.id when matched and v.changes then update set n = t.n + 10 returning t.id, t.n"
beside "update t set n = n + 1 where id = 161" "select 1" \
  "merge into t using (values (161, false), (162, true)) v (id, goes) on t.id = v.id when matched and not v.goes then do nothing when matched then delete returning t.id"
beside "update t set n = n + 1 where id = 173" "select 1" \
  "merge into t using (values (171)) v (id) on t.id = v.id when matched and t.n > 9 then delete when not matched by source and t.id = 174 then delete returning t.id"
beside "update t set n = n + 1 where id = 181" "select 1" \
  "merge into t using (values (181)) v (id) on t.id = v.id when not matched by source and t.id in (181, 183) then update set n = t.n + 10 returning t.id, t.n"
beside "delete from t where id = 152" "select 1" "insert into t values (152, 'taken') returning id"
beside "delete from t where id = 155" "rollback" "insert into t values (155, 'not given up') returning id"
beside "select id from t where id = 156 for update" "insert into t values (656, 'first')" "insert into t values (656, 'second'), (156, 'not given up')"
beside "insert into t values (657, 'c157', -1)" "select 1" "insert into t values (757, 'c157', -1)"
beside "delete from t where id = 164" "select 1" "begin isolation level repeatable read; insert into t values (664, 'C164', -2) on conflict (code) do nothing returning id; commit"
beside "insert into child values (5, 5)" "update parent set children = children + 1 where id = 6" "update parent set code = 'given ' || id where id in (5, 6)"
beside "select id from child where id = 1 for key share" "select 1" \
  "merge into child using (values (1)) v (id) on child.id = v.id when matched and random() >= 0 then delete when not matched then insert (id) values (v.id) returning child.id"
beside "select id from child where id = 3 for key share" "select 1" \
  "merge into child using (values (4)) v (id) on child.id = v.id when not matched by source and child.id = 3 and random() >= 0 then delete returning child.id"
merge_beside_a_shared_key() {
  beside "select id from child where id = $1 for key share" "select 1" \
    "merge into child using (values ($1, false), ($2, true)) v (id, goes) on child.id = v.id when matched and v.goes then delete when matched then update set $3 = 7 returning child.id"
}
merge_beside_a_shared_key 11 12 parent
merge_beside_a_shared_key 13 14 label
merge_beside_a_shared_key 15 16 note
beside "select id from child where id = 17 for key share" "update child set parent = 7 where id = 18" \
  "merge into child using (values (17), (18), (19)) v (id) on child.id = v.id when matched and v.id = 19 then do nothing when matched then delete returning child.id"
beside "insert into parent values (7, 'p7') on conflict do nothing" "select 1" "insert into child values (7, 7)"
beside "insert into made (id) values (1) on conflict do nothing" "select 1" "select id from made where id = 1 for key share"
beside "insert into child values (8, 8)" "select 1" "insert into parent values (8, 'taken')"
export PGOPTIONS="-c rowbranch.branch=b"
apart=0
for table in t parent child; do
  apart=$((apart + $(q -c "select count(*) from held.$table h full join plain.$table p on (h.*)::text = (p.*)::text where h.id is null or p.id is null")))
done
unset PGOPTIONS
dropdb "$db"
echo "rows_in_key_order: two sessions of a branch that reach the same rows, against a plain table: wrong=$wrong rows_apart=$apart"
if [ "$wrong" = 0 ] && [ "$apart" = 0 ]; then echo "rows_in_key_order: PASS"; else echo "rows_in_key_order: FAIL"; exit 1; fi
