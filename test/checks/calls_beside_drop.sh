#!/bin/bash
set -euo pipefail
db=rowbranch_calls_beside_drop
w=$(mktemp -d /tmp/rowbranch-calls.XXXXXX)
trap 'rm -rf "$w"' EXIT
q() { psql -X -q -v ON_ERROR_STOP=1 -v VERBOSITY=sqlstate -At -d "$db" "$@"; }

dropdb --if-exists "$db" 2>/dev/null
createdb "$db"
q -c "create extension pg_rowbranch" -c "create table answered (id int primary key)"

wrong=0 calls=0
until_the_call_waits_or_is_done="do \$\$ begin
  for i in 1..600 loop
    if exists (select from pg_stat_activity where application_name = 'second' and wait_event_type = 'Lock') then raise warning 'the call waits'; return; end if;
    if exists (select from answered) then return; end if;
    perform pg_sleep(0.05), pg_stat_clear_snapshot();
  end loop;
  raise exception 'the call neither waited nor returned';
end \$\$"
beside_a_drop() {
  local made=$1 call=$2 answer_wanted=$3 may_wait=${4:-yes} answer dropped=1 waited=no first_session
  q -c "set client_min_messages = warning" -c "drop table if exists doomed, stays, unrelated" -c "truncate answered" \
    -c "create table doomed (id int primary key, qty int check (qty > 0), during int4range, exclude using gist (during with &&) deferrable)" -c "create table stays (id int primary key, qty int)" \
    -c "insert into doomed values (1, 1), (2, 2)" -c "insert into stays values (1, 1), (2, 2)" -c "$made" > /dev/null
  PGAPPNAME=first q -c "begin" -c "drop table doomed" -c "$until_the_call_waits_or_is_done" -c "commit" > "$w/first" 2>&1 &
  first_session=$!
  for i in $(seq 600); do
    [ "$(q -c "select count(*) from pg_stat_activity where application_name = 'first' and wait_event = 'PgSleep'")" = 1 ] && break
    sleep 0.05
  done
  answer=$(PGAPPNAME=second q -c "set lock_timeout = '10s'" -c "$call" -c "insert into answered values (1)" 2>&1) || true
  wait "$first_session" || dropped=0
  calls=$((calls + 1))
  [ ! -s "$w/first" ] || waited=yes
  if [ "$dropped" != 1 ] || [ "$answer" != "$answer_wanted" ] || [ "$may_wait$waited" = noyes ]; then
    echo "calls_beside_drop: '$call' beside a DROP TABLE, dropped=$dropped, waited=$waited, answered '$answer' and not '$answer_wanted'"
    wrong=$((wrong + 1))
  fi
  q -c "do \$\$ begin
    if exists (select from rowbranch.branches() where name = 'made') then perform rowbranch.drop_branch('made'); end if;
    if exists (select from rowbranch.branches() where name = 'b') then perform rowbranch.drop_branch('b'); end if;
    perform rowbranch.drop_tag(name) from rowbranch.tags();
  end \$\$"
}
not_there="ERROR:  42P01"
enabled="select rowbranch.enable('doomed'), rowbranch.enable('stays')"
on_a_branch="$enabled; select rowbranch.create_branch('b'); set rowbranch.branch = 'b'; update doomed set qty = 20 where id = 2; update stays set qty = 20 where id = 2; set rowbranch.branch = 'main'"
in_conflict="$on_a_branch; update doomed set qty = 200 where id = 2; update stays set qty = 200 where id = 2"

beside_a_drop "select" "select rowbranch.enable('doomed')" "$not_there"
beside_a_drop "$enabled" "select rowbranch.disable('doomed')" "$not_there"
beside_a_drop "$enabled" "select rowbranch.set_merge_rule('doomed', 'qty', 'mine')" "$not_there"
beside_a_drop "$enabled" "select row_seen from rowbranch.history('doomed', '{\"id\": 1}')" "$not_there"
beside_a_drop "$enabled" "select from rowbranch.create_branch('made')" "" no
beside_a_drop "$enabled" "select from rowbranch.create_tag('made')" "" no
beside_a_drop "$enabled" "create table unrelated (id int)" "" no
beside_a_drop "$on_a_branch" "select from rowbranch.drop_branch('b')" ""
beside_a_drop "$on_a_branch" "select rowbranch.merge('b')" "1"
beside_a_drop "$on_a_branch" "set rowbranch.branch = 'b'; select rowbranch.merge_from('main')" "0"
beside_a_drop "$on_a_branch" "select tbl, pk from rowbranch.diff('b')" "stays|{\"id\": 2}"
beside_a_drop "$in_conflict" "select tbl, pk from rowbranch.conflicts('b')" "stays|{\"id\": 2}"
beside_a_drop "$in_conflict" "select rowbranch.resolve('b', 'doomed', '{\"id\": 2}', 'mine')" "$not_there"
dropdb "$db"
echo "calls_beside_drop: public calls while another session drops a table: calls=$calls wrong=$wrong"
if [ "$wrong" = 0 ] && [ "$calls" = 13 ]; then echo "calls_beside_drop: PASS"; else echo "calls_beside_drop: FAIL"; exit 1; fi
