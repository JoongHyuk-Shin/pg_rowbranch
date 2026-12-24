#!/bin/bash
set -uo pipefail
databases=${DATABASES:-70}
export PGUSER=${PGUSER:-postgres}
refused=0
first_refusal=""
for number in $(seq "$databases"); do
  db="rowbranch_many_$number"
  dropdb --if-exists "$db" 2>/dev/null
  createdb "$db"
  answer=$(psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" 2>&1 <<SQL
create extension pg_rowbranch;
create table t (id int primary key, v int);
insert into t values (1, 1);
select rowbranch.enable('t');
select rowbranch.create_branch('b');
update t set v = 2;
set rowbranch.branch = 'b';
select 'read ' || v from t;
SQL
  )
  if [ "$(echo "$answer" | tail -1)" != "read 1" ]; then
    refused=$((refused + 1))
    [ -z "$first_refusal" ] && first_refusal="database $number: $(echo "$answer" | grep -m1 ERROR)"
  fi
  dropdb "$db"
done
echo "many_databases: used_and_dropped=$databases refused=$refused $first_refusal"
if [ "$refused" != 0 ]; then
  echo "many_databases: FAIL"
  exit 1
fi
echo "many_databases: PASS"

export KEEPER=rowbranch_keeper
export FILL_SCRIPT="$(cd "$(dirname "$0")" && pwd)/fill_databases.sh"
for db in rowbranch_low_a rowbranch_low_b "$KEEPER"; do
  dropdb --if-exists "$db" 2>/dev/null
  createdb "$db"
  psql -X -q -At -d "$db" -c "create extension pg_rowbranch" -c "select rowbranch.create_branch('b')" > /dev/null
done
seen=$(psql -X -q -At -d "$KEEPER" 2>&1 <<'SQL'
select 'attached ' || newest_pin_seq from rowbranch.pin_state();
\! bash "$FILL_SCRIPT"
select 'old session ' || newest_pin_seq from rowbranch.pin_state();
SQL
)
filled=$(echo "$seen" | sed -n 's/^filled //p')
new_session=$(echo "$seen" | sed -n 's/^new session //p')
installed=$(echo "$seen" | sed -n 's/^installed beyond them //p')
old_session=$(echo "$seen" | sed -n 's/^old session //p')
for number in $(seq $((${filled:-0} + 1))); do
  dropdb --if-exists "rowbranch_fill_$number" 2>/dev/null
done
dropdb --if-exists "$KEEPER" 2>/dev/null
echo "one_entry_per_database: databases_filled_until_refused=$filled installed_in_one_more=$installed newest_pin_seen_by_a_new_session=$new_session by_the_session_that_stayed=$old_session"
if [ "$installed" != 1 ] || [ -z "$new_session" ] || [ "$new_session" != "$old_session" ] || [ "${filled:-70}" = 70 ]; then
  echo "one_entry_per_database: FAIL"
  exit 1
fi
echo "one_entry_per_database: PASS"
