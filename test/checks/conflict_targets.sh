#!/bin/bash
set -euo pipefail
db=rowbranch_conflict_targets
w=$(mktemp -d /tmp/rowbranch-targets.XXXXXX)
trap 'rm -rf "$w"' EXIT
q() { psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" "$@"; }

dropdb --if-exists "$db" 2>/dev/null
createdb "$db"
q > /dev/null <<SQL
create extension pg_rowbranch;
create table held (id int primary key, email text unique, n int);
create table plain (id int primary key, email text unique, n int);
create sequence second_seen;
insert into held select g, 'u' || g, g from generate_series(1, 9) g;
insert into plain select g, 'u' || g, g from generate_series(1, 9) g;
select rowbranch.enable('held');
select rowbranch.create_branch('b');
SQL

export PGOPTIONS="-c rowbranch.branch=b"
wrong=0
answer() {
  local table=$1 first=$2 end=$3 second=$4 waiting asked waiter
  asked=$(q -c "select last_value from second_seen")
  PGAPPNAME=first q -c "begin" -c "${first//TABLE/$table}" -c "do 'begin for i in 1 .. 400 loop exit when (select last_value from second_seen) > $asked; perform pg_sleep(0.05); end loop; end'" -c "${end//TABLE/$table}" > /dev/null &
  for i in $(seq 100); do
    [ "$(q -c "select count(*) from pg_stat_activity where application_name = 'first' and wait_event = 'PgSleep'")" = 1 ] && break
    sleep 0.05
  done
  PGAPPNAME=second q -v VERBOSITY=sqlstate -c "${second//TABLE/$table}" > "$w/$table" 2>&1 &
  waiter=$!
  for i in $(seq 100); do
    waiting=$(q -c "select count(*) from pg_stat_activity where application_name = 'second' and wait_event_type = 'Lock'")
    if [ "$waiting" = 1 ] || ! kill -0 "$waiter" 2> /dev/null; then break; fi
    sleep 0.05
  done
  q -c "select setval('second_seen', $asked + 1)" > /dev/null
  wait
  echo "waited=$waiting" >> "$w/$table"
}
beside() {
  answer plain "$@"
  answer held "$@"
  if ! cmp -s "$w/plain" "$w/held" || ! grep -q "waited=${waits:-1}" "$w/held"; then
    echo "conflict_targets: after '$1; $2' the statement '$3' answered '$(tr '\n' ' ' < "$w/held")' on the branch and '$(tr '\n' ' ' < "$w/plain")' on a plain table"
    wrong=$((wrong + 1))
  fi
}
if [ "$(q -c "show server_version_num")" -ge 190000 ]; then
  for locks in '' 'for update'; do
    answered=$(q -v VERBOSITY=sqlstate -c "insert into held values (1, 'given', 0) on conflict (id) do select $locks returning *" 2>&1 || true)
    [ "$answered" = 'ERROR:  0A000' ] || { echo "conflict_targets: DO SELECT $locks answered '$answered'"; wrong=$((wrong + 1)); }
  done
fi
upsert="on conflict (email) do update set n = TABLE.n + excluded.n"
beside "insert into TABLE values (20, 'n', 20) $upsert" commit "insert into TABLE values (21, 'n', 100) $upsert returning old.id, new.*"
beside "insert into TABLE values (22, 'm', 22) $upsert" rollback "insert into TABLE values (23, 'm', 100) $upsert returning old.id, new.*"
beside "delete from TABLE where id = 1" commit "insert into TABLE values (24, 'u1', 100) $upsert returning old.id, new.*"
beside "update TABLE set email = 'moved' where id = 2" commit "insert into TABLE values (25, 'u2', 100) $upsert returning old.id, new.*"
beside "insert into TABLE values (26, 'u3', 1000) $upsert" commit "insert into TABLE values (27, 'u3', 100) $upsert returning old.id, old.n, new.*"
beside "insert into TABLE values (30, 'q', 30)" commit "insert into TABLE values (31, 'q', 100), (32, 'r', 100) on conflict do nothing returning *"
export PGOPTIONS="$PGOPTIONS -c default_transaction_isolation=repeatable\ read"
beside "insert into TABLE values (40, 's', 40)" commit "insert into TABLE values (41, 's', 100) $upsert returning old.id, new.*"
unset PGOPTIONS
q -c "alter table held add later varchar(9) unique deferrable" -c "alter table plain add later varchar(9) unique deferrable"
export PGOPTIONS="-c rowbranch.branch=b"
later="set constraints all deferred"
beside "insert into TABLE values (50, 'e50', 50, 7)" commit "insert into TABLE values (51, 'e51', 51, 7)"
beside "insert into TABLE values (52, 'e52', 52, 8)" rollback "insert into TABLE values (53, 'e53', 53, 8)"
beside "$later; insert into TABLE values (54, 'e54', 54, 9)" commit "begin; $later; insert into TABLE values (55, 'e55', 55, 9); select 'written'; commit"
beside "$later; insert into TABLE values (60, 'e60', 60, 10)" commit "begin; $later; insert into TABLE values (61, 'e61', 61, 10); update TABLE set n = 0 where id = 61; select 'written'; commit"
beside "insert into TABLE values (62, 'e62', 62, 11)" commit "begin isolation level repeatable read; insert into TABLE values (63, 'e63', 63, 11); commit"
beside "delete from TABLE where id = 50" commit "begin; $later; insert into TABLE values (56, 'e56', 56, 7); select 'written'; commit"
unset PGOPTIONS
q -c "alter table held alter later type text" -c "alter table plain alter later type text"
export PGOPTIONS="-c rowbranch.branch=b"
beside "$later; insert into TABLE values (64, 'e64', 64, 12)" commit "begin; $later; insert into TABLE values (65, 'e65', 65, 12); update TABLE set n = 0 where id = 65; select 'written'; commit"
unset PGOPTIONS
q -c "alter table held add area circle, add exclude using gist (area with &&) deferrable" -c "alter table plain add area circle, add exclude using gist (area with &&) deferrable"
export PGOPTIONS="-c rowbranch.branch=b"
waits=0 beside "insert into TABLE values (70, 'e70', 70, 70, '<(0,0),1>')" commit "insert into TABLE values (71, 'e71', 71, 71, '<(1.9,1.9),1>') returning id"
apart=$(q -c "select count(*) from held full join plain on (held.*)::text = (plain.*)::text where held.id is null or plain.id is null")
answer held "alter table TABLE alter later type varchar" commit "begin isolation level repeatable read; select 'read'; insert into TABLE values (80, 'e80', 80, 80); commit"
if [ "$(tr '\n' ' ' < "$w/held")" != "read ERROR:  40001 waited=1 " ]; then
  echo "conflict_targets: a write on the branch under a snapshot older than a change of type answered '$(tr '\n' ' ' < "$w/held")'"
  wrong=$((wrong + 1))
fi
unset PGOPTIONS
q > /dev/null <<SQL
set client_min_messages = warning;
drop role if exists regress_rb_writer;
create role regress_rb_writer;
create policy own_rows on held to regress_rb_writer using (n < 200) with check (true);
create policy own_rows on plain to regress_rb_writer using (n < 200) with check (true);
alter table held enable row level security;
alter table plain enable row level security;
grant all on held, plain to regress_rb_writer;
insert into held (id, email, n) select g, 'h' || g, g from generate_series(201, 203) g;
insert into plain (id, email, n) select g, 'h' || g, g from generate_series(201, 203) g;
select rowbranch.create_branch('c');
SQL
export PGOPTIONS="-c rowbranch.branch=c"
written="insert into TABLE (id, email, n)"
beside "delete from TABLE where id = 201" commit "set role regress_rb_writer; $written values (201, 'free', 1) on conflict (id) do update set n = 7 returning old.id, new.n"
beside "update TABLE set n = 1 where id = 202" commit "set role regress_rb_writer; $written values (202, 'seen', 1) on conflict (id) do update set n = 7 returning old.id, new.n"
beside "update TABLE set n = 1 where id = 203" rollback "set role regress_rb_writer; $written values (203, 'hidden', 1) on conflict (id) do update set n = 7 returning old.id, new.n"
unset PGOPTIONS
q > /dev/null <<SQL
create function slowly(value text) returns text language plpgsql immutable as \$\$
begin
  if current_setting('slowly.calls_left', true) <> '' then
    perform set_config('slowly.calls_left', (current_setting('slowly.calls_left')::int - 1)::text, false);
    if current_setting('slowly.calls_left') = '0' then
      perform pg_advisory_lock_shared(7), pg_advisory_unlock_shared(7);
    end if;
  end if;
  return value;
end \$\$;
create unique index on held (slowly(email));
create unique index on plain (slowly(email));
insert into held (id, email, n) values (204, 'h204', 204);
insert into plain (id, email, n) values (204, 'h204', 204);
SQL
export PGOPTIONS="-c rowbranch.branch=c"
beside "select pg_advisory_xact_lock(7)" "update TABLE set email = 'moved away', n = 1 where id = 204; commit" "set role regress_rb_writer; set slowly.calls_left = 2; $written values (304, 'h204', 1) on conflict (slowly(email)) do update set n = 7 returning id, n"
unset PGOPTIONS
for table in plain held; do
  q <<SQL > /dev/null
alter table $table add kept int not null default 0;
create unique index on $table (id, n) where kept is not null;
begin isolation level repeatable read;
select count(*) from second_seen;
\! psql -X -q -d $db -c "set lock_timeout = '200ms'" -c "reindex table concurrently $table" 2> /dev/null
commit;
SQL
done
left=$(q -c "select count(*) from pg_index where indrelid = 'held'::regclass and indisready and not indisvalid")
[ "$left" -gt 0 ] || { echo "conflict_targets: no index was left half made"; wrong=$((wrong + 1)); }
for target in '(id, n)' '(id)' '(email)' 'on constraint TABLE_pkey' 'on constraint TABLE_email_key'; do
  for table in plain held; do
    answers=$(q -v VERBOSITY=sqlstate -c "$([ "$table" = plain ] || echo "set rowbranch.branch = 'c'")" \
      -c "insert into $table (id, email, n) values (5, 'u5', 5) on conflict ${target//TABLE/$table} do update set n = -1 returning id, n" 2>&1 || true)
    [ "$table" = held ] || on_a_plain_table=$answers
  done
  [ "$answers" = "$on_a_plain_table" ] || { echo "conflict_targets: on conflict $target answered '$answers' on the branch and '$on_a_plain_table' on a plain table"; wrong=$((wrong + 1)); }
  q -c "update plain set n = 5 where id = 5" -c "set rowbranch.branch = 'c'" -c "update held set n = 5 where id = 5"
done
dropdb "$db"
psql -X -q -d postgres -c "drop role regress_rb_writer"
echo "conflict_targets: ON CONFLICT on a unique column beside another session of the branch: wrong=$wrong rows_apart=$apart"
if [ "$wrong" = 0 ] && [ "$apart" = 0 ]; then echo "conflict_targets: PASS"; else echo "conflict_targets: FAIL"; exit 1; fi
