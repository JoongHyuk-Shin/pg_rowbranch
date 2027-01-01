#!/bin/bash
set -euo pipefail
db=rowbranch_merge_sources
w=$(mktemp -d /tmp/rowbranch-merges.XXXXXX)
trap 'rm -rf "$w"' EXIT
q() { psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" "$@"; }

dropdb --if-exists "$db" 2>/dev/null
createdb "$db"
for schema in plain branched; do
  q > /dev/null <<SQL
create extension if not exists pg_rowbranch;
create schema $schema;
set search_path = $schema, public;
create table t (id int primary key, n int);
create table e (id int primary key, n int);
create table never_enabled (id int primary key, n int);
create table o (id int primary key, n int);
create view seen as select id, n from e where n > 0;
create sequence asked;
create function is_asked(int) returns boolean language plpgsql stable as \$\$ begin perform nextval('asked'); return true; end \$\$;
create table gate (least int);
insert into gate values (0);
create function least_now() returns int language plpgsql volatile as \$\$ begin return (select least from gate); end \$\$;
create function is_over(int, int default least_now()) returns boolean language plpgsql immutable as \$\$ begin return \$1 > \$2; end \$\$;
create function is_over_the_least(int) returns boolean language sql as 'select \$1 > least_now()';
create function is_over_the_least(int, int) returns boolean language plpgsql as \$\$ begin return \$1 + \$2 > least_now(); end \$\$;
create operator >>> (function = is_over_the_least, leftarg = int, rightarg = int);
insert into t select g, g from generate_series(1, 5) g;
insert into never_enabled table t;
insert into o table t;
insert into e select g, g * 100 from generate_series(1, 6) g;
SQL
done
q -c "select rowbranch.enable('branched.t'), rowbranch.enable('branched.e')" -c "select rowbranch.create_branch('b')" \
  -c "set rowbranch.branch = 'b'" -c "update branched.e set n = n where id = 1" > /dev/null

wrong=0
until_the_second_waits="do \$\$ begin
  for i in 1..600 loop
    perform pg_sleep(0.05), pg_stat_clear_snapshot();
    if exists (select from pg_stat_activity where application_name = 'second' and wait_event_type = 'Lock') then return; end if;
  end loop;
  raise exception 'the second statement did not wait';
end \$\$"
answer() {
  local schema=$1 first=$2 second=$3 first_session
  export PGOPTIONS="-c search_path=$schema,public"
  [ "$schema" = plain ] || PGOPTIONS="$PGOPTIONS -c rowbranch.branch=b"
  PGAPPNAME=first q -c "begin" -c "$first" -c "$until_the_second_waits" -c "commit" > /dev/null 2>&1 &
  first_session=$!
  for i in $(seq 600); do
    [ "$(q -c "select count(*) from pg_stat_activity where application_name = 'first' and wait_event = 'PgSleep'")" = 1 ] && break
    sleep 0.05
  done
  PGAPPNAME=second q -v VERBOSITY=sqlstate -c "begin" -c "$second" -c "rollback" > "$w/second" 2>&1 &
  wait "$first_session" || echo "did not wait"
  wait
  sort "$w/second" | paste -sd ' '
  unset PGOPTIONS
}
beside() {
  local plain branched
  plain=$(answer plain "$1" "$2")
  branched=$(answer branched "$1" "$2")
  if [ "$plain" != "$branched" ] || [[ "$plain" != *UPDATE* ]] || [[ "$plain" == *"did not wait"* ]]; then
    echo "merge_sources: after '$1' the statement '$2' answered '$branched' and on a plain table '$plain'"
    wrong=$((wrong + 1))
  fi
}
actions="on t.id = s.id when matched then update set n = t.n + s.n when not matched then insert values (s.id + 100, s.n)"
answers="returning merge_action(), t.id, t.n"
beside "update t set n = n + 10 where id = 2" "merge into t using e s $actions $answers"
beside "update t set n = n + 10 where id = 2" "merge into t using seen s $actions $answers"
beside "update t set n = n + 10 where id = 2" "merge into t using (select e.id, e.n + o.n as n from e join e o using (id)) s $actions $answers"
beside "update never_enabled set n = n + 10 where id = 2" "with s as (select * from e) merge into never_enabled t using s $actions $answers"
beside "update never_enabled set n = n + 10 where id = 2" "with s as (select * from e), m as (merge into never_enabled t using s $actions $answers) select * from m"
beside "update t set n = n + 10 where id = 2" "merge into t using e s $actions when not matched by source then delete $answers"
beside "delete from t where id = 3" "merge into t using e s $actions $answers"
nested="set local enable_hashjoin = off; set local enable_mergejoin = off;"
inserted="and exists (select from e where e.id = t.id) when matched then update set n = t.n + s.n when not matched then insert values (s.id + 100, s.n)"
beside "update never_enabled set n = n + 10 where id = 2" "$nested merge into never_enabled t using (values (1, 5), (2, 6)) s (id, n) on t.id = s.id $inserted $answers"
beside "update never_enabled set n = n + 10 where id = 2" "$nested with e as (select * from e) merge into never_enabled t using (values (1, 5), (2, 6)) s (id, n) on t.id = s.id $inserted $answers"
asked() { beside "update never_enabled set n = n + 10 where id = 2" "$nested merge into never_enabled t using (values (1, 5), (2, 6)) s (id, n) on t.id = s.id and $1 when matched then update set n = t.n + s.n when not matched then insert values (s.id + 100, s.n) $answers"; }
asked "t.id in (select id from e union all select id from e)"
asked "not exists (select from e where e.id = t.id and e.n = 0)"
asked "exists (select from o where o.id = t.id and exists (select from e where e.id = o.id))"
beside "update never_enabled set n = n + 10 where id = 2" "$nested merge into never_enabled t using (o s join o z on z.id = s.id and exists (select from e where e.id = z.id)) $actions $answers"
beside "update never_enabled set n = n + 10 where id = 2" "with w as (select * from e) merge into never_enabled t using (select w.id, w.n from w where w.n > 0) s $actions $answers"
found="returning 'UPDATE', t.id, t.n"
by_index="$nested set local enable_seqscan = off; set local enable_material = off;"
by_hash="set local enable_nestloop = off; set local enable_mergejoin = off;"
in_order="set local enable_nestloop = off; set local enable_hashjoin = off; set local enable_sort = off; set local enable_seqscan = off;"
changed="update never_enabled set n = n + 10 where id = 2"
moved="update never_enabled set n = 3 where id = 2"
joined() {
  q -c "update plain.never_enabled set n = id" -c "update branched.never_enabled set n = id" -c "update plain.t set n = id" \
    -c "set rowbranch.branch = 'b'" -c "update branched.t set n = id"
  beside "$1" "$2"
}
beside "$changed" "$by_index update never_enabled t set n = t.n + 5 where t.id in (select id from e) $found"
joined "$moved" "$by_index delete from never_enabled t using e where e.id = t.n $found"
joined "$moved" "$by_hash delete from never_enabled t using e where e.id = t.n $found"
joined "$moved" "$in_order delete from never_enabled t using e where e.id = t.n $found"
beside "$changed" "$by_hash select 'UPDATE', t.id, t.n, e.id from never_enabled t join (select id, id / 4 as half from e) e on e.half = t.id / 4 for update of t"
joined "$moved" "$by_hash with w as (delete from never_enabled t using e where e.id = t.n $found) select * from w"
joined "$moved" "$by_hash select 'UPDATE', o.id, s.n from o join (select t.id, t.n from never_enabled t join e on e.id = t.n for update of t) s on s.id = o.id"
joined "update never_enabled set n = 1 where id = 3" "$by_index select 'UPDATE', t.id, t.n, e.id from never_enabled t left join e on e.id + 0 = t.n + 4 for update of t"
joined "$moved" "$by_hash delete from never_enabled t using (select id, random() from e union all select id + 10, random() from o) s where s.id = t.n $found"
every_row_changed() {
  local branched
  q -c "update branched.never_enabled set n = id"
  branched=$(answer branched "$1" "$2")
  if [ "$branched" != "$3" ]; then
    echo "merge_sources: after '$1' the statement '$2' answered '$branched' and not '$3'"
    wrong=$((wrong + 1))
  fi
}
by_key="$by_index set local enable_hashagg = off;"
twice="(select id, n from e union all select id + 10, n from e)"
to_the_source="UPDATE|1|100 UPDATE|2|200 UPDATE|3|300 UPDATE|4|400 UPDATE|5|500"
every_row_changed "$changed" "$by_key update never_enabled t set n = s.n from $twice s where s.id = t.id $found" "$to_the_source"
every_row_changed "$changed" "$by_key update never_enabled t set n = s.n from (select id, n, random() from e union all select id + 10, n, random() from o) s where s.id = t.id $found" "$to_the_source"
every_row_changed "update never_enabled set n = n + 10 where id in (2, 4)" "$by_key update never_enabled t set n = t.n + s.n from $twice s where s.id = t.id $found" \
  "UPDATE|1|101 UPDATE|2|212 UPDATE|3|303 UPDATE|4|414 UPDATE|5|505"
every_row_changed "$changed" "merge into never_enabled t using (select * from (select id, n, random() from e where id <= 3 union all select id + 1, n, random() from e where id in (3, 4)) u) s $actions $answers" \
  "UPDATE|1|101 UPDATE|2|212 UPDATE|3|303 UPDATE|4|304 UPDATE|5|405"
united="with s as (select id, n from e where id <= 3 union all select id, n from e where id > 3)"
for merged in "$united merge into never_enabled t using s $actions $answers" "$united, m as (merge into never_enabled t using s $actions $answers) select * from m"; do
  every_row_changed "$changed" "$merged" "INSERT|106|600 UPDATE|1|101 UPDATE|2|212 UPDATE|3|303 UPDATE|4|404 UPDATE|5|505"
done
joined "update t set n = 3 where id = 2" "$by_hash delete from t using e where e.id = t.n $found"
every_row_changed "update never_enabled set n = n + 10 where id in (2, 4)" \
  "$by_hash alter sequence asked restart; delete from never_enabled t using e where e.id = t.id and is_asked(e.n) and e.n <= (select max(n) from e) $found + 0 * least_now(); select 'ASKED', last_value from asked" \
  "ASKED|6 UPDATE|1|1 UPDATE|2|12 UPDATE|3|3 UPDATE|4|14 UPDATE|5|5"
every_row_changed "$changed" "$nested set local enable_material = off; update never_enabled t set n = coalesce(s.n, 0) from (select id from o union all select id + 10 from o) u left join e s on s.n = u.id * 100 where u.id + 0 = t.id + 0 $found" "$to_the_source"
beside "$changed" "$by_hash select 'UPDATE', t.id, s.n from never_enabled t left join (select id, coalesce(n, 0) as n from e) s on s.id = t.id for update of t"
asked_again() {
  q -c "update plain.gate set least = 0" -c "update branched.gate set least = 0"
  joined "$changed; update gate set least = 250" "$by_hash $1"
}
for condition in "e.n > least_now()" "is_over(e.n)" "is_over_the_least(e.n)" "e.n >>> 0" \
  "e.n > (select least_now() from o where o.id = e.id)" \
  "exists (select from generate_series(least_now(), e.n))" \
  "e.n > (select x from (values (least_now() + 0 * e.id)) v (x))"; do
  asked_again "delete from never_enabled t using e where e.id = t.id and $condition $found"
done
asked_again "delete from never_enabled t using (select id from e where n > least_now()) s where s.id = t.id $found"
asked_again "select 'UPDATE', o.id, (select t.n from never_enabled t join e on e.id = t.id and e.n > least_now() where t.id = o.id for update of t) from o"
for merged in "(values (1, 5)) s (id, n) on t.id = s.id when matched then update set n = s.n when not matched by source then delete" \
  "(values (1, 5)) s (id, n) on t.id = s.id when matched then update set n = s.n when not matched by source and t.n > 0 then update set n = t.n + 7" \
  "(values (1, 5), (4, 6)) s (id, n) $actions when not matched by source then update set n = t.n + 7"; do
  q -c "delete from plain.t" -c "insert into plain.t select g, g from generate_series(1, 5) g" -c "set rowbranch.branch = 'b'" -c "delete from branched.t" -c "insert into branched.t select g, g from generate_series(1, 5) g"
  beside "delete from t where id = 4" "merge into t using $merged $answers"
done
q -c "create function branched.another() returns setof int language plpgsql stable as 'begin return next nextval(''branched.asked'') % 5 + 1; end'" \
  -c "select rowbranch.create_branch('c')" > /dev/null
left=$(q -c "set rowbranch.branch = 'c'" \
  -c "merge into branched.t using branched.another() s (id) on t.id = s.id when matched then do nothing when not matched by source then delete" \
  -c "select count(*) from branched.t")
if [ "$left" != 1 ]; then
  echo "merge_sources: a merge that deletes every inherited row without a source left $left rows, its source had one"
  wrong=$((wrong + 1))
fi
dropdb "$db"
echo "merge_sources: a statement that waits for another session of its branch answers as on a plain table: wrong=$wrong"
if [ "$wrong" = 0 ]; then echo "merge_sources: PASS"; else echo "merge_sources: FAIL"; exit 1; fi
