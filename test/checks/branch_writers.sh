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
create table t (id int primary key, v int not null, touched int not null default 0);
insert into t select g, 0 from generate_series(1, 100) g;
select rowbranch.enable('t');
create table u (id int primary key, code text unique, touched int not null default 0);
insert into u select g, 'u' || g from generate_series(101, 150) g;
select rowbranch.enable('u');
SQL
printf 'UPDATE t SET v = v + 1 WHERE id = 1;\n' > "$w/one.sql"
printf 'INSERT INTO t VALUES (2, 1) ON CONFLICT (id) DO UPDATE SET v = t.v + 1;\nINSERT INTO t VALUES (200, 1) ON CONFLICT (id) DO UPDATE SET v = t.v + 1;\nINSERT INTO t VALUES (201, 7) ON CONFLICT DO NOTHING;\n' > "$w/upsert.sql"
printf 'MERGE INTO t USING (VALUES (3)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET v = t.v + 1 WHEN NOT MATCHED THEN INSERT (id, v) VALUES (s.id, 1);\nMERGE INTO t USING (VALUES (4)) s(id) ON t.id = s.id WHEN MATCHED THEN DELETE;\nMERGE INTO t USING (VALUES (5)) s(id) ON t.id = s.id WHEN NOT MATCHED BY SOURCE AND t.id = 6 THEN UPDATE SET v = t.v + 1;\n' > "$w/merge.sql"
printf 'MERGE INTO t USING (VALUES (7), (202)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET v = t.v + 1 WHEN NOT MATCHED THEN INSERT (id, v) VALUES (s.id, 1);\n' > "$w/merge_new.sql"
for id in $(seq 101 150); do echo "UPDATE u SET touched = touched + 1 WHERE id = $id;"; done > "$w/first_writes.sql"
printf 'UPDATE t SET id = id + 1000 WHERE id = 60;\n' > "$w/move_once.sql"
printf '\\set k random(70, 89)\nUPDATE t SET id = CASE WHEN id < 1000 THEN id + 1000 ELSE id - 1000 END, v = v + 1 WHERE id IN (:k, :k + 1000);\n' > "$w/move.sql"
printf '\\set k random(70, 89)\nUPDATE t SET touched = touched + 1 WHERE id %% 1000 = :k;\n' > "$w/touch.sql"

q -c "create table put_away (id int primary key, v int)" -c "insert into put_away select g, 0 from generate_series(1, 20) g" -c "select rowbranch.enable('put_away')" > /dev/null
q -c "update put_away set v = v + 1 where pg_sleep(0.05) is not null" &
sleep 0.3
disabled=$(q -c "select 'behind the writer' from rowbranch.disable('put_away')" 2>&1 || true)
wait || true
q -c "select rowbranch.create_branch('kept')" > /dev/null
q -c "select count(*) from t where pg_sleep(0.02) is not null" > /dev/null &
sleep 0.3
refused=$(q -v VERBOSITY=sqlstate -c "set lock_timeout = 100" -c "select rowbranch.disable('t')" 2>&1 || true)
wait || true
q -c "select rowbranch.drop_branch('kept')" > /dev/null

short=0
moves_off=0
upserts_short=0
merges_off=0
merged_keys_off=0
values_off=0
first_writes_refused=0
first_writes_off=0
passed_by=0
failed=0
for round in $(seq "$rounds"); do
  q -c "select rowbranch.create_branch('r$round')" > /dev/null
  PGOPTIONS="-c rowbranch.branch=r$round" pgbench -n -c "$writers" -j "$writers" -t 1 -f "$w/one.sql" "$db" > "$w/round.log" 2>&1 || failed=$((failed + 1))
  [ "$(on_branch "r$round" "select v from t where id = 1")" = "$writers" ] || short=$((short + 1))
  PGOPTIONS="-c rowbranch.branch=r$round" pgbench -n -c "$writers" -j "$writers" -t 1 -f "$w/upsert.sql" "$db" > "$w/upsert.log" 2>&1 || failed=$((failed + 1))
  [ "$(on_branch "r$round" "select string_agg(v::text, ',' order by id) from t where id in (2, 200, 201)")" = "$writers,$writers,7" ] || upserts_short=$((upserts_short + 1))
  PGOPTIONS="-c rowbranch.branch=r$round" pgbench -n -c "$writers" -j "$writers" -t 1 -f "$w/merge.sql" "$db" > "$w/merge.log" 2>&1 || failed=$((failed + 1))
  [ "$(on_branch "r$round" "select string_agg(id || ':' || v, ',' order by id) from t where id in (3, 4, 6)")" = "3:$writers,6:$writers" ] || merges_off=$((merges_off + 1))
  on_branch "r$round" "DELETE FROM t WHERE id = 7"
  PGOPTIONS="-c rowbranch.branch=r$round" pgbench -n -c "$writers" -j "$writers" -t 1 -f "$w/merge_new.sql" "$db" > "$w/merge_new.log" 2>&1 || true
  added=$(sed -n 's/^number of transactions actually processed: \([0-9]*\).*/\1/p' "$w/merge_new.log")
  [ -n "$added" ] && [ "$added" -gt 0 ] && [ "$(on_branch "r$round" "select string_agg(v::text, ',' order by id) from t where id in (7, 202)")" = "$added,$added" ] &&
    [ "$(grep -c 'ERROR' "$w/merge_new.log")" = "$(grep -c 'duplicate key value violates unique constraint "t_pkey"' "$w/merge_new.log")" ] || merged_keys_off=$((merged_keys_off + 1))
  PGOPTIONS="-c rowbranch.branch=r$round" pgbench -n -c "$writers" -j "$writers" -t 1 -f "$w/move_once.sql" "$db" > "$w/move_once.log" 2>&1 || failed=$((failed + 1))
  [ "$(on_branch "r$round" "select string_agg(id::text, ',' order by id) from t where id in (60, 1060, 2060)")" = "1060" ] || moves_off=$((moves_off + 1))
  PGOPTIONS="-c rowbranch.branch=r$round" pgbench -n -c "$writers" -j "$writers" -t 1 -f "$w/first_writes.sql" "$db" > "$w/first_writes.log" 2>&1 || true
  first_writes_refused=$((first_writes_refused + $(grep -c '^pgbench: error.*ERROR' "$w/first_writes.log" || true)))
  [ "$(on_branch "r$round" "select string_agg(distinct touched::text, ',') from u where id > 100")" = "$writers" ] || first_writes_off=$((first_writes_off + 1))
  for client in $(seq "$writers"); do
    on_branch "r$round" "INSERT INTO u VALUES ($client, 'r$round')" > /dev/null 2>&1 &
  done
  wait
  [ "$(on_branch "r$round" "select count(*) from u where code = 'r$round'")" = 1 ] || values_off=$((values_off + 1))
  on_branch "r$round" "BEGIN; UPDATE t SET id = id + 5000 WHERE id IN (40, 41); SELECT pg_sleep(0.5); COMMIT" > /dev/null &
  sleep 0.2
  on_branch "r$round" "COPY (UPDATE t SET touched = touched + 1 WHERE id % 5000 = 40 RETURNING id) TO STDOUT" > /dev/null &
  on_branch "r$round" "EXPLAIN (ANALYZE) UPDATE t SET touched = touched + 1 WHERE id % 5000 = 41" > /dev/null &
  wait
  [ "$(on_branch "r$round" "select string_agg(touched::text, ',' order by id) from t where id in (5040, 5041)")" = "1,1" ] || passed_by=$((passed_by + 1))
done

q -c "select rowbranch.create_branch('moving')" > /dev/null
PGOPTIONS="-c rowbranch.branch=moving" pgbench -n -c 4 -j 4 -T "$secs" -f "$w/touch.sql" "$db" > "$w/touching.log" 2>&1 &
touching=$!
PGOPTIONS="-c rowbranch.branch=moving" pgbench -n -c "$writers" -j "$writers" -T "$secs" -f "$w/move.sql" "$db" > "$w/moving.log" 2>&1 || failed=$((failed + 1))
wait "$touching" || failed=$((failed + 1))
touches=$(sed -n 's/^number of transactions actually processed: \([0-9]*\).*/\1/p' "$w/touching.log")
touch_errors=$(sed -n 's/^number of failed transactions: \([0-9]*\).*/\1/p' "$w/touching.log")
move_errors=$(sed -n 's/^number of failed transactions: \([0-9]*\).*/\1/p' "$w/moving.log")
moved=$(on_branch moving "select format('rows=%s keys=%s moves=%s rows_at_a_key_their_count_of_moves_does_not_give=%s', count(*), count(distinct id % 1000), sum(v), count(*) filter (where (id > 1000) <> (v % 2 = 1))) from t where id % 1000 between 70 and 89")
touched=$(on_branch moving "select sum(touched) from t")

q -c "select rowbranch.create_branch('hot')" > /dev/null
PGOPTIONS="-c rowbranch.branch=hot" pgbench -n -c "$writers" -j "$writers" -T "$secs" -f "$w/one.sql" "$db" > "$w/hot.log" 2>&1 || failed=$((failed + 1))
processed=$(sed -n 's/^number of transactions actually processed: \([0-9]*\).*/\1/p' "$w/hot.log")
errors=$(sed -n 's/^number of failed transactions: \([0-9]*\).*/\1/p' "$w/hot.log")
value=$(on_branch hot "select v from t where id = 1")
main_sum=$(q -c "select sum(v) from t")

echo "branch_writers: first writes of one inherited row by $writers sessions: rounds=$rounds rounds_short_of_$writers=$short; upserts of an inherited key, a new key and a key for DO NOTHING by $writers sessions: rounds_with_another_value=$upserts_short; MERGE of an inherited key, of a row the source does not have and of a row it deletes by $writers sessions: rounds_with_another_value=$merges_off; MERGE of a deleted key and a new one: rounds_with_a_count_the_merges_that_went_through_do_not_give=$merged_keys_off; ${secs}s of $writers sessions on one row: transactions=${processed:-none} value=$value errors=${errors:-none}; pgbench_failures=$failed main_sum=$main_sum; one inherited row moved to another key by $writers sessions: rounds_with_the_row_elsewhere=$moves_off; ${secs}s of $writers sessions moving 20 rows between two keys: $moved errors=${move_errors:-none}, beside 4 sessions that find one of those rows by its key modulo 1000: writes=${touches:-none} rows_written=$touched errors=${touch_errors:-none}; one value of a unique column given to $writers new rows by $writers sessions: rounds_with_other_than_one_row=$values_off; first writes of fifty inherited rows of a table with a unique column by $writers sessions: refused=$first_writes_refused rounds_with_another_count=$first_writes_off; writes through COPY and EXPLAIN ANALYZE beside an open update of a key: rounds_with_a_row_passed_by=$passed_by; disable() beside an UPDATE under way: $disabled; disable() beside a read while there is a branch: $refused"
if [ "$disabled" != "behind the writer" ] || [ "$refused" != "ERROR:  RB400" ] || [ "$short" != 0 ] || [ "$passed_by" != 0 ] || [ "$upserts_short" != 0 ] || [ "$merges_off" != 0 ] || [ "$merged_keys_off" != 0 ] || [ "$failed" != 0 ] || [ -z "$processed" ] || [ "$processed" != "$value" ] || [ "${errors:-1}" != 0 ] || [ "$main_sum" != 0 ] || [ "$moves_off" != 0 ] || [ "${move_errors:-1}" != 0 ] || [ -z "$touches" ] || [ "$touches" != "$touched" ] || [ "${touch_errors:-1}" != 0 ] || [ "$values_off" != 0 ] || [ "$first_writes_refused" != 0 ] || [ "$first_writes_off" != 0 ] ||
   ! [[ "$moved" =~ ^rows=20\ keys=20\ moves=[1-9][0-9]*\ rows_at_a_key_their_count_of_moves_does_not_give=0$ ]]; then
  tail -n 5 "$w/round.log" "$w/hot.log" "$w/move_once.log" "$w/moving.log" "$w/touching.log"
  echo "branch_writers: FAIL"
  exit 1
fi
echo "branch_writers: PASS"
