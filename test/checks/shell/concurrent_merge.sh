#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/../../.."
make -s install >/dev/null
D=.burn/concurrent_merge
pg_ctl -D $D -m immediate stop >/dev/null 2>&1
rm -rf $D
initdb -D $D -A trust -U postgres --no-sync >/dev/null
printf "port = %s\nunix_socket_directories = ''\nlisten_addresses = '127.0.0.1'\n" "$PGPORT" >> $D/postgresql.conf
cat rowbranch.conf >> $D/postgresql.conf
pg_ctl -D $D -l $D.log -w start >/dev/null
P="psql -X -q -A -t -v ON_ERROR_STOP=1 -h 127.0.0.1 -p $PGPORT -U postgres -d postgres"
rows() { $P -c "SET rowbranch.branch='$1'; SELECT string_agg(id || '=' || val, ' ' ORDER BY id) FROM items;"; }
changes() { $P -c "SELECT coalesce(string_agg(pk->>'id' || ':' || op, ' ' ORDER BY pk->>'id'), '-') FROM rowbranch.diff('$1');"; }
conflicting() { $P -c "SELECT coalesce(string_agg(pk->>'id', ' ' ORDER BY pk->>'id'), '-') FROM rowbranch.conflicts('$1');"; }
failed=0
expect() {
  if [ "$2" != "$3" ]; then echo "FAIL $1: expected [$3], got [$2]"; failed=1; else echo "PASS $1"; fi
}
fresh() {
  $P -c "SET client_min_messages = warning; DROP EXTENSION IF EXISTS pg_rowbranch CASCADE; DROP SCHEMA IF EXISTS rowbranch CASCADE;
         CREATE EXTENSION pg_rowbranch; CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL);
         INSERT INTO items VALUES (1,'a'),(2,'b'),(3,'c'); SELECT rowbranch.enable('items');
         SELECT rowbranch.create_branch('f');" >/dev/null
}

fresh
$P -c "SET rowbranch.branch='f'; BEGIN; UPDATE items SET val = 'F' WHERE id = 1; SELECT pg_sleep(2); COMMIT;" >/dev/null &
sleep 0.5
merged=$($P -c "SELECT rowbranch.merge('f');")
wait
expect "merge waits for a writer on the branch and applies its row" "$merged | main: $(rows main) | f: $(rows f)" \
  "1 | main: 1=F 2=b 3=c | f: 1=F 2=b 3=c"

fresh
$P -c "SET rowbranch.branch='f'; UPDATE items SET val = 'F' WHERE id = 1;"
$P -c "BEGIN; SELECT rowbranch.merge('f'); SELECT pg_sleep(2); COMMIT;" >/dev/null &
sleep 0.5
$P -c "SET rowbranch.branch='f'; UPDATE items SET val = 'late' WHERE id = 2;"
wait
expect "a writer on the branch during a merge lands after the reset" "main: $(rows main) | f: $(rows f) | diff f: $(changes f)" \
  "main: 1=F 2=b 3=c | f: 1=F 2=late 3=c | diff f: 2:update"

fresh
$P -c "SET rowbranch.branch='f'; UPDATE items SET val = 'F' WHERE id = 1;"
$P -c "BEGIN; SELECT rowbranch.merge('f'); SELECT pg_sleep(2); COMMIT;" >/dev/null &
sleep 0.5
$P -c "INSERT INTO items VALUES (4, 'main-late');"
wait
expect "a write on the parent that starts during a merge stays out of the reset branch" \
  "main: $(rows main) | f: $(rows f) | diff f: $(changes f)" "main: 1=F 2=b 3=c 4=main-late | f: 1=F 2=b 3=c | diff f: -"

fresh
$P -c "BEGIN; UPDATE items SET val = 'M' WHERE id = 3; SELECT pg_sleep(2); COMMIT;" >/dev/null &
sleep 0.5
$P -c "SET rowbranch.branch='f'; UPDATE items SET val = 'F' WHERE id = 1;"
$P -c "SELECT rowbranch.merge('f');" >/dev/null
wait
expect "merge waits for a writer on the parent and the reset branch sees its row" "main: $(rows main) | f: $(rows f)" \
  "main: 1=F 2=b 3=M | f: 1=F 2=b 3=M"

fresh
$P -c "SET rowbranch.branch='f'; UPDATE items SET val = 'F' WHERE id = 1;"
$P -c "BEGIN; UPDATE items SET val = 'M' WHERE id = 1; SELECT pg_sleep(2); COMMIT;" >/dev/null &
sleep 0.5
refused=$($P -v VERBOSITY=sqlstate -c "SELECT rowbranch.merge('f');" 2>&1)
wait
expect "merge waits for a writer on the parent and refuses the row both changed" \
  "$refused | main: $(rows main) | f: $(rows f) | conflicts f: $(conflicting f)" \
  "ERROR:  RB409 | main: 1=M 2=b 3=c | f: 1=F 2=b 3=c | conflicts f: 1"

fresh
$P -c "SET rowbranch.branch='f'; UPDATE items SET val = 'F' WHERE id = 1; SELECT rowbranch.create_branch('g', 'f');"
$P -c "BEGIN; SELECT rowbranch.merge('f'); ROLLBACK;" >/dev/null
expect "a rolled back merge leaves both sides and the child as they were" \
  "main: $(rows main) | f: $(rows f) | g: $(rows g) | diff f: $(changes f) | layers: $($P -c "SELECT count(*) FROM rowbranch.branch_list")" \
  "main: 1=a 2=b 3=c | f: 1=F 2=b 3=c | g: 1=F 2=b 3=c | diff f: 1:update | layers: 3"

fresh
$P -c "SET rowbranch.branch='f'; UPDATE items SET val = 'F' WHERE id = 1;"
$P -c "UPDATE items SET val = 'M' WHERE id = 3;"
$P -c "BEGIN; SELECT rowbranch.merge('f'); SELECT pg_sleep(2); COMMIT;" >/dev/null &
sleep 0.5
created=$($P -c "SET lock_timeout = '1s'; SELECT rowbranch.create_branch('h', 'f');" 2>&1)
wait
$P -c "UPDATE items SET val = 'late' WHERE id = 2;"
expect "create_branch during a merge of its source does not wait and forks the source as it was before the merge" \
  "$created | f: $(rows f) | h: $(rows h) | diff h: $(changes h)" " | f: 1=F 2=b 3=M | h: 1=F 2=b 3=c | diff h: -"

fresh
$P -c "SET rowbranch.branch='f'; UPDATE items SET val = 'F' WHERE id = 1;"
$P -c "UPDATE items SET val = 'M' WHERE id = 3;"
$P -c "BEGIN; SELECT rowbranch.create_branch('h', 'f'); SELECT pg_sleep(2); COMMIT;" >/dev/null &
sleep 0.5
merged=$($P -c "SET lock_timeout = '1s'; SELECT rowbranch.merge('f');" 2>&1)
wait
$P -c "UPDATE items SET val = 'late' WHERE id = 2;"
expect "merge during a create_branch from the merged branch does not wait, and the new branch keeps the branch as it was" \
  "$merged | f: $(rows f) | h: $(rows h) | merge h: $($P -c "SELECT rowbranch.merge('h');") | h: $(rows h)" \
  "1 | f: 1=F 2=b 3=M | h: 1=F 2=b 3=c | merge h: 0 | h: 1=F 2=b 3=M"
$P -c "SELECT rowbranch.drop_branch('h'); SELECT rowbranch.drop_branch('f');" >/dev/null
data=$($P -c "SELECT data_rel FROM rowbranch.enabled")
expect "dropping every branch after merges leaves only main's layer and rows" \
  "$($P -c "SELECT count(*) FROM rowbranch.branch_list") | $($P -c "SELECT string_agg(DISTINCT rb_branch::text, ' ') FROM $data")" "1 | 1"

pg_ctl -D $D -m fast stop >/dev/null
exit $failed
