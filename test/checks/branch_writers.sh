#!/bin/bash
set -euo pipefail
rounds=${ROUNDS:-40}
secs=${WRITER_SECS:-5}
writers=8
db=${CHECK_DB:-rowbranch_branch_writers}
w=$(mktemp -d)
export PGUSER=${PGUSER:-postgres}
q() { psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" "$@"; }
on_branch() { PGOPTIONS="-c rowbranch.branch=$1" psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" -c "$2"; }

dropdb --if-exists "$db" 2>/dev/null
createdb "$db"
q > /dev/null <<SQL
create extension pg_rowbranch;
create table t (id int primary key, v int not null);
insert into t select g, 0 from generate_series(1, 100) g;
select rowbranch.enable('t');
SQL
printf 'UPDATE t SET v = v + 1 WHERE id = 1;\n' > "$w/one.sql"
printf 'INSERT INTO t VALUES (2, 1) ON CONFLICT (id) DO UPDATE SET v = t.v + 1;\nINSERT INTO t VALUES (200, 1) ON CONFLICT (id) DO UPDATE SET v = t.v + 1;\nINSERT INTO t VALUES (201, 7) ON CONFLICT DO NOTHING;\n' > "$w/upsert.sql"

short=0
upserts_short=0
failed=0
for round in $(seq "$rounds"); do
  q -c "select rowbranch.create_branch('r$round')" > /dev/null
  PGOPTIONS="-c rowbranch.branch=r$round" pgbench -n -c "$writers" -j "$writers" -t 1 -f "$w/one.sql" "$db" > "$w/round.log" 2>&1 || failed=$((failed + 1))
  [ "$(on_branch "r$round" "select v from t where id = 1")" = "$writers" ] || short=$((short + 1))
  PGOPTIONS="-c rowbranch.branch=r$round" pgbench -n -c "$writers" -j "$writers" -t 1 -f "$w/upsert.sql" "$db" > "$w/upsert.log" 2>&1 || failed=$((failed + 1))
  [ "$(on_branch "r$round" "select string_agg(v::text, ',' order by id) from t where id in (2, 200, 201)")" = "$writers,$writers,7" ] || upserts_short=$((upserts_short + 1))
done

q -c "select rowbranch.create_branch('hot')" > /dev/null
PGOPTIONS="-c rowbranch.branch=hot" pgbench -n -c "$writers" -j "$writers" -T "$secs" -f "$w/one.sql" "$db" > "$w/hot.log" 2>&1 || failed=$((failed + 1))
processed=$(sed -n 's/^number of transactions actually processed: \([0-9]*\).*/\1/p' "$w/hot.log")
errors=$(sed -n 's/^number of failed transactions: \([0-9]*\).*/\1/p' "$w/hot.log")
value=$(on_branch hot "select v from t where id = 1")
main_sum=$(q -c "select sum(v) from t")

echo "branch_writers: first writes of one inherited row by $writers sessions: rounds=$rounds rounds_short_of_$writers=$short; upserts of an inherited key, a new key and a key for DO NOTHING by $writers sessions: rounds_with_another_value=$upserts_short; ${secs}s of $writers sessions on one row: transactions=${processed:-none} value=$value errors=${errors:-none}; pgbench_failures=$failed main_sum=$main_sum"
if [ "$short" != 0 ] || [ "$upserts_short" != 0 ] || [ "$failed" != 0 ] || [ -z "$processed" ] || [ "$processed" != "$value" ] || [ "${errors:-1}" != 0 ] || [ "$main_sum" != 0 ]; then
  tail -n 5 "$w/round.log" "$w/hot.log"
  echo "branch_writers: FAIL"
  exit 1
fi
echo "branch_writers: PASS"
