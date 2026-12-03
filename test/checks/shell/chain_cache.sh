#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/../../.."
make -s install >/dev/null
D=.burn/chain_cache
pg_ctl -D $D -m immediate stop >/dev/null 2>&1
rm -rf $D
initdb -D $D -A trust -U postgres --no-sync >/dev/null
printf "port = %s\nunix_socket_directories = ''\nlisten_addresses = '127.0.0.1'\n" "$PGPORT" >> $D/postgresql.conf
cat rowbranch.conf >> $D/postgresql.conf
pg_ctl -D $D -l $D.log -w start >/dev/null
P="psql -X -q -A -t -v ON_ERROR_STOP=1 -h 127.0.0.1 -p $PGPORT -U postgres -d postgres"
ROWS="SELECT string_agg(id || '=' || val, ' ' ORDER BY id) FROM items"
failed=0
expect() {
  if [ "$2" != "$3" ]; then echo "FAIL $1: expected [$3], got [$2]"; failed=1; else echo "PASS $1"; fi
}
fresh() {
  $P -c "SET client_min_messages = warning; DROP EXTENSION IF EXISTS pg_rowbranch CASCADE; DROP SCHEMA IF EXISTS rowbranch CASCADE;
         CREATE EXTENSION pg_rowbranch; CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL);
         INSERT INTO items VALUES (1,'a'),(2,'b'),(3,'c'); SELECT rowbranch.enable('items');
         SELECT rowbranch.create_branch('f'); SET rowbranch.branch = 'f'; UPDATE items SET val = 'F' WHERE id = 1;
         RESET rowbranch.branch; UPDATE items SET val = 'M' WHERE id = 3;
         SELECT rowbranch.create_branch('g', 'f'); SET rowbranch.branch = 'g'; UPDATE items SET val = 'G' WHERE id = 2;" >/dev/null
}

fresh
expect "one session reads f, g and main in turn" \
  "$($P -c "SET rowbranch.branch = 'f'; $ROWS; SET rowbranch.branch = 'g'; $ROWS; RESET rowbranch.branch; $ROWS;" | tr '\n' '|')" \
  "1=F 2=b 3=c|1=F 2=G 3=c|1=a 2=b 3=M|"

fresh
expect "a branch merged in the same transaction is read through its new layer" \
  "$($P -c "BEGIN; SET LOCAL rowbranch.branch = 'f'; $ROWS; SELECT rowbranch.merge('f'); $ROWS; COMMIT;" | grep '=' | tr '\n' '|')" \
  "1=F 2=b 3=c|1=F 2=b 3=M|"

fresh
expect "a branch rolled back to a savepoint is gone for the next read" \
  "$($P -c "\set VERBOSITY sqlstate" -c "BEGIN; SET LOCAL rowbranch.branch = 'tmp'; SAVEPOINT s;
            SELECT rowbranch.create_branch('tmp'); $ROWS; ROLLBACK TO s; $ROWS;" 2>&1 | tr '\n' '|')" \
  "|1=a 2=b 3=M|ERROR:  RB404|"

fresh
(sleep 0.5; $P -c "SELECT txid_current();" >/dev/null) &
expect "a branch rolled back to a savepoint is gone after another session committed a later transaction" \
  "$($P -c "\set VERBOSITY sqlstate" -c "BEGIN; SET LOCAL rowbranch.branch = 'tmp'; SAVEPOINT s;
            SELECT rowbranch.create_branch('tmp'); SELECT pg_sleep(1); $ROWS; ROLLBACK TO s; $ROWS;" 2>&1 | grep -v '^$' | tr '\n' '|')" \
  "1=a 2=b 3=M|ERROR:  RB404|"
wait

fresh
(sleep 0.5; $P -c "SELECT txid_current();" >/dev/null) &
expect "a branch rolled back with its transaction is gone in the next transaction at the same command" \
  "$($P -c "\set VERBOSITY sqlstate" -c "SET rowbranch.branch = 'tmp'" -c "BEGIN; SELECT rowbranch.create_branch('tmp');
            SELECT pg_sleep(1); $ROWS; ROLLBACK; BEGIN; SELECT rowbranch.create_branch('other'); $ROWS;" 2>&1 | grep -v '^$' | tr '\n' '|')" \
  "1=a 2=b 3=M|ERROR:  RB404|"
wait

fresh
$P -c "BEGIN; SELECT txid_current(); SELECT pg_sleep(3); COMMIT;" >/dev/null &
sleep 0.3
$P -c "SET rowbranch.branch = 'f'; BEGIN; $ROWS; SELECT pg_sleep(2); $ROWS; COMMIT;" > $D.committed &
$P -c "SET rowbranch.branch = 'f'; BEGIN ISOLATION LEVEL REPEATABLE READ; $ROWS; SELECT pg_sleep(2); $ROWS; COMMIT;" > $D.repeatable &
sleep 0.5
$P -c "SELECT rowbranch.merge('f');" >/dev/null
wait
expect "read committed: the next statement reads the layer another session's merge gave f" \
  "$(grep '=' $D.committed | tr '\n' '|')" "1=F 2=b 3=c|1=F 2=b 3=M|"
expect "repeatable read: the transaction keeps the layer it started with" \
  "$(grep '=' $D.repeatable | tr '\n' '|')" "1=F 2=b 3=c|1=F 2=b 3=c|"

pg_ctl -D $D -m fast stop >/dev/null
exit $failed
