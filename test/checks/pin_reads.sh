#!/bin/bash
set -euo pipefail
rows=${ROWS:-20000}
pins=${PINS:-300}
secs=${SECS:-15}
db=${CHECK_DB:-rowbranch_pin_reads}
w=$(mktemp -d)
export PGUSER=${PGUSER:-postgres}
q() { psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" "$@"; }

dropdb --if-exists "$db" 2>/dev/null
createdb "$db"
q > /dev/null <<SQL
create extension pg_rowbranch;
create table t (id bigint primary key, k int not null, v int not null, pad text not null);
insert into t select g, g % 1000, 0, repeat('x', 60) from generate_series(1, $rows) g;
create index on t (k);
select rowbranch.enable('t');
vacuum analyze;
SQL
digest="count(*) || '|' || sum(v) || '|' || sum(hashtextextended(id::text || ':' || v::text || ':' || k::text || ':' || pad, 0)::numeric)"

printf '\\set hot random(1, 3)\nUPDATE t SET v = v + 1 WHERE id = :hot;\n' > "$w/hot.sql"
cat > "$w/mixed.sql" <<SQL
\\set id random(1000, $rows)
\\set flipped random(1000, $rows)
\\set undone random(1000, $rows)
\\set nid random($((rows + 1000001)), $((rows + 1020000)))
\\set did :nid + 1
BEGIN;
UPDATE t SET v = v + 1 WHERE id = :id;
SAVEPOINT s;
UPDATE t SET v = v + 1000 WHERE id = :undone;
ROLLBACK TO s;
UPDATE t SET v = v + 1 WHERE id = :id;
INSERT INTO t VALUES (:nid, 1, 1, 'n') ON CONFLICT (id) DO UPDATE SET v = t.v + 1;
DELETE FROM t WHERE id = :did;
UPDATE t SET id = -id WHERE id = :flipped OR id = -:flipped;
END;
SQL
for i in $(seq 1 $((secs * 2))); do
  ending=commit
  if [ $((i % 2)) = 0 ]; then ending=rollback; fi
  printf "begin;\nupdate t set v = v + 7 where id between 100 and 199;\ndelete from t where id = %d;\ninsert into t values (%d, 1, 1, 'slow');\nselect pg_sleep(0.3);\n%s;\n" \
    "$((200 + i))" "$((rows + 5000000 + i))" "$ending"
done > "$w/slow.sql"
for _ in $(seq "$pins"); do
  printf "select rowbranch.pin_reserve();\nbegin isolation level repeatable read;\nselect %s from t;\nselect rowbranch.take_pin();\ncommit;\n" "$digest"
done > "$w/pins.sql"

pgbench -n -c 4 -j 4 -T "$secs" -f "$w/hot.sql" "$db" > "$w/hot.log" 2>&1 &
hot=$!
pgbench -n -c 6 -j 6 -T "$secs" -f "$w/mixed.sql" "$db" > "$w/mixed.log" 2>&1 &
mixed=$!
psql -X -q -At -d "$db" -f "$w/slow.sql" > /dev/null 2>"$w/slow.err" &
slow=$!
sleep 1
psql -X -q -At -d "$db" -f "$w/pins.sql" > "$w/pins.out" 2>"$w/pins.err"
writers_still_running=$(q -c "select count(*) from pg_stat_activity where application_name = 'pgbench'")
wait $hot $mixed $slow
sed -n '2~3p' "$w/pins.out" > "$w/want"
sed -n '3~3p' "$w/pins.out" > "$w/pin_list"
q -c "vacuum analyze"
while read -r pin; do
  q -c "select format(\$verify\$select $digest from (%s) at_pin;\$verify\$, rowbranch.as_of_sql('t', $pin))"
done < "$w/pin_list" > "$w/verify.sql"
psql -X -q -At -d "$db" -f "$w/verify.sql" > "$w/got" 2>"$w/verify.err"

compared=$(wc -l < "$w/got")
equal=$(paste -d'#' "$w/want" "$w/got" | awk -F'#' '$1 == $2' | wc -l)
different=$(paste -d'#' "$w/want" "$w/got" | awk -F'#' '$1 != $2' | wc -l)
distinct_states=$(sort -u "$w/want" | wc -l)
echo "pin_reads rows=$rows pins_taken=$(wc -l < "$w/pin_list") compared=$compared equal=$equal different=$different distinct_states=$distinct_states writers_still_running_when_pins_ended=$writers_still_running"
echo "pin_reads load: hot_updates=$(awk '/number of transactions actually processed/ {print $6}' "$w/hot.log") mixed_transactions=$(awk '/number of transactions actually processed/ {print $6}' "$w/mixed.log") pin_errors=$(wc -l < "$w/pins.err") slow_errors=$(wc -l < "$w/slow.err") verify_errors=$(wc -l < "$w/verify.err")"
echo "pin_reads history: records=$(q -c "select count(*) from $(q -c "select history from rowbranch.enabled")") pin_state=$(q -c 'select rowbranch.pin_state()')"
echo "pin_reads what the load did: keys_left_flipped=$(q -c 'select count(*) from t where id < 0') rows_inserted_by_the_load=$(q -c "select count(*) from t where pad = 'n'") slow_transactions_committed=$(q -c "select count(*) from t where pad = 'slow'") of $((secs * 2))"
head -3 "$w/pins.err" "$w/slow.err" "$w/verify.err" "$w/hot.log" "$w/mixed.log" 2>/dev/null | grep -iE 'error|fatal|abort' | head -6 || true
paste -d'#' "$w/want" "$w/got" | awk -F'#' '$1 != $2 {print "first differences: want=" $1 " got=" $2}' | head -3

psql -X -q -At -d "$db" > "$w/old_reader.out" 2>&1 <<SQL || true
begin isolation level repeatable read;
select count(*) > 0 from t;
\! psql -X -q -At -d $db -c "update t set v = v + 1 where id = 5000" -c "select rowbranch.take_pin()" > $w/late_pin
\set late_pin \`cat $w/late_pin\`
select rowbranch.as_of_sql('t', :late_pin) is not null;
commit;
select rowbranch.as_of_sql('t', :late_pin) is not null;
SQL
old_reader=resolved
if [ "$(grep -c 'does not exist' "$w/old_reader.out")" = 1 ] && [ "$(tail -1 "$w/old_reader.out")" = t ]; then old_reader=refused; fi
echo "pin_reads reader_with_a_snapshot_older_than_the_pin=$old_reader (a reader that began later resolved the same pin)"
dropdb "$db"
if [ "$compared" -ge "$pins" ] && [ "$different" = 0 ] && [ "$distinct_states" -gt $((pins / 2)) ] && [ "$writers_still_running" -gt 0 ] && [ "$old_reader" = refused ]; then
  echo "pin_reads PASS"
else
  echo "pin_reads FAIL"
  exit 1
fi
