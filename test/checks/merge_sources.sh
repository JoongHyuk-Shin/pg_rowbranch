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
dropdb "$db"
echo "merge_sources: a MERGE that waits for another session of its branch answers as on a plain table: wrong=$wrong"
if [ "$wrong" = 0 ]; then echo "merge_sources: PASS"; else echo "merge_sources: FAIL"; exit 1; fi
