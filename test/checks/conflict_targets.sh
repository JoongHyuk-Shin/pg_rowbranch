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
  PGAPPNAME=first q -c "begin" -c "${first//TABLE/$table}" -c "do 'begin for i in 1 .. 400 loop exit when (select last_value from second_seen) > $asked; perform pg_sleep(0.05); end loop; end'" -c "$end" > /dev/null &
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
dropdb "$db"
echo "conflict_targets: ON CONFLICT on a unique column beside another session of the branch: wrong=$wrong rows_apart=$apart"
if [ "$wrong" = 0 ] && [ "$apart" = 0 ]; then echo "conflict_targets: PASS"; else echo "conflict_targets: FAIL"; exit 1; fi
