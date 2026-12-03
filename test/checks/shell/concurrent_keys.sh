#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/../../.."
make -s install >/dev/null
D=.burn/concurrent_keys
pg_ctl -D $D -m immediate stop >/dev/null 2>&1
rm -rf $D
initdb -D $D -A trust -U postgres --no-sync >/dev/null
printf "port = %s\nunix_socket_directories = ''\nlisten_addresses = '127.0.0.1'\n" "$PGPORT" >> $D/postgresql.conf
cat rowbranch.conf >> $D/postgresql.conf
pg_ctl -D $D -l $D.log -w start >/dev/null
P="psql -X -q -A -t -h 127.0.0.1 -p $PGPORT -U postgres -d postgres"
rows() { $P -c "SET rowbranch.branch='$1'; SELECT string_agg(id || '=' || val, ' ' ORDER BY id) FROM items;"; }
err() {
  local code
  code=$($P -c "\set VERBOSITY sqlstate" -c "$1" 2>&1 | grep -o 'ERROR: *[0-9A-Z]*' | tr -s ' ')
  echo "${code:-ok}"
}

$P -c "CREATE EXTENSION pg_rowbranch; CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL);
       INSERT INTO items VALUES (1,'a'),(2,'b'),(3,'c'); SELECT rowbranch.enable('items');
       CREATE TABLE coded (id int GENERATED ALWAYS AS (a * 2) STORED PRIMARY KEY, a int, val text);
       INSERT INTO coded (a, val) VALUES (1,'a'),(2,'b'),(3,'c'); SELECT rowbranch.enable('coded');
       CREATE TABLE shop (id int PRIMARY KEY, code text UNIQUE, src text, label text GENERATED ALWAYS AS ('l' || src) STORED UNIQUE, note text);
       INSERT INTO shop (id, code, src, note) SELECT i, 'c' || i, i, 'p' FROM generate_series(1000, 2999) i;
       CREATE TABLE kids (id bigint PRIMARY KEY, pid bigint REFERENCES shop, code text REFERENCES shop (code), label text REFERENCES shop (label));
       CREATE TABLE stores (id int PRIMARY KEY, code text UNIQUE, note text);
       INSERT INTO stores SELECT i, 'c' || i FROM generate_series(1000, 2999) i;
       CREATE FUNCTION stores_move() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN IF NEW.note = 'move' THEN NEW.code := 'm' || OLD.code; END IF; RETURN NEW; END \$\$;
       CREATE TRIGGER stores_move BEFORE UPDATE ON stores FOR EACH ROW EXECUTE FUNCTION stores_move();
       CREATE TABLE stock (id bigint PRIMARY KEY, code text REFERENCES stores (code));
       CREATE TABLE late (id int PRIMARY KEY, pid int REFERENCES shop DEFERRABLE INITIALLY DEFERRED);
       INSERT INTO kids (id) SELECT generate_series(1000, 2999);
       CREATE TABLE rates (id numeric PRIMARY KEY); INSERT INTO rates SELECT generate_series(1000, 2999);
       CREATE TABLE quotes (id int PRIMARY KEY, rate numeric REFERENCES rates);
       CREATE TABLE depots (id int PRIMARY KEY); INSERT INTO depots SELECT generate_series(1000, 2999);
       CREATE TABLE orders (id int PRIMARY KEY, pid int REFERENCES depots, note text);
       INSERT INTO orders SELECT i, i, 'pre' FROM generate_series(1000, 2999) i;
       CREATE TABLE carts (id int, pid int REFERENCES depots, note text, PRIMARY KEY (id, pid));
       INSERT INTO carts SELECT i, i, 'pre' FROM generate_series(1000, 2999) i;
       SELECT rowbranch.enable(t) FROM unnest(ARRAY['shop', 'kids', 'late', 'rates', 'quotes', 'depots', 'orders', 'carts', 'stores', 'stock']::regclass[]) t;
       CREATE ROLE rb_clerk; GRANT SELECT, INSERT, UPDATE, DELETE ON shop, kids TO rb_clerk;
       CREATE ROLE rb_guest; GRANT USAGE ON SCHEMA rowbranch TO rb_guest; GRANT SELECT ON shop TO rb_guest;
       SELECT rowbranch.create_branch(b) FROM unnest(ARRAY['f', 'e', 'h', 'x']) b;
       ALTER TABLE quotes ALTER COLUMN rate TYPE int;" >/dev/null
$P -c "SET rowbranch.branch='f'; DELETE FROM items WHERE id = 2;"

$P -c "SET rowbranch.branch='f'; BEGIN; INSERT INTO items VALUES (2,'A'); SELECT pg_sleep(2); COMMIT;" >/dev/null &
sleep 0.5
a=$(err "SET rowbranch.branch='f'; INSERT INTO items VALUES (2,'B');")
wait
a="$a | f: $(rows f)"

$P -c "SET rowbranch.branch='f'; BEGIN; DELETE FROM items WHERE id = 3; SELECT pg_sleep(2); COMMIT;" >/dev/null &
sleep 0.5
b=$(err "UPDATE items SET val = 'C' WHERE id = 3;")
wait
b="$b | main: $(rows main) | f: $(rows f)"

$P -c "BEGIN; UPDATE items SET val = 'M1' WHERE id = 1; SELECT pg_sleep(2); COMMIT;" >/dev/null &
sleep 0.5
c=$(err "SET rowbranch.branch='f'; UPDATE items SET val = 'F1' WHERE id = 1;")
wait
c="$c | main: $(rows main) | f: $(rows f)"

$P -c "SELECT rowbranch.create_branch('g');" >/dev/null
UPSERT="INSERT INTO items VALUES (%s, '%s') ON CONFLICT (id) DO UPDATE SET val = items.val || '+' || excluded.val"
$P -c "SET rowbranch.branch='g'; BEGIN; $(printf "$UPSERT" 2 A); SELECT pg_sleep(2); COMMIT;" >/dev/null &
sleep 0.5
d=$($P -c "SET rowbranch.branch='g'; $(printf "$UPSERT" 2 B) RETURNING val;" 2>&1)
wait

$P -c "SET rowbranch.branch='g'; BEGIN; DELETE FROM items WHERE id = 3; SELECT pg_sleep(2); COMMIT;" >/dev/null &
sleep 0.5
e=$($P -c "SET rowbranch.branch='g'; $(printf "$UPSERT" 3 B) RETURNING val;" 2>&1)
wait
e="$e | g: $(rows g) | main: $(rows main)"

$P -c "SET rowbranch.branch='g'; BEGIN; INSERT INTO items VALUES (2, 'N') ON CONFLICT DO NOTHING; SELECT pg_sleep(2); COMMIT;" >/dev/null &
sleep 0.5
h=$(err "SET rowbranch.branch='g'; SET lock_timeout = '500ms'; UPDATE items SET val = 'U' WHERE id = 2;")
wait
h="$h | g: $(rows g)"

MOVE="INSERT INTO coded AS t (a, val) VALUES (%s, 'x') ON CONFLICT (id) DO UPDATE SET a = %s, val = t.val || '+B' RETURNING id, val"
$P -c "BEGIN; UPDATE coded SET val = val || '+A' WHERE id = 2; SELECT pg_sleep(2); COMMIT;" >/dev/null &
sleep 0.5
i=$($P -c "$(printf "$MOVE" 1 9)" 2>&1)
wait

$P -c "BEGIN; DELETE FROM coded WHERE id = 6; SELECT pg_sleep(2); COMMIT;" >/dev/null &
sleep 0.5
j=$($P -c "$(printf "$MOVE" 2 3)" 2>&1)
wait
j="$j | $($P -c "SELECT string_agg(id || '=' || val, ' ' ORDER BY id) FROM coded")"

side_race() {
  local out=$D.race$4 first begun
  PGAPPNAME=race$4 $P -c "SET rowbranch.branch='$1'; BEGIN; $2; COMMIT;" >/dev/null 2>$out.first &
  first=$!
  for _ in {1..100}; do
    [ "$($P -c "SELECT count(*) FROM pg_stat_activity WHERE application_name = 'race$4' AND wait_event = 'PgSleep'")" = 1 ] && break
    sleep 0.1
  done
  begun=$(date +%s%N)
  $P -c "\\set VERBOSITY sqlstate" -c "SET rowbranch.branch='$1'" -c "$3" >$out.second 2>&1
  echo "$([ $(($(date +%s%N) - begun)) -gt 2000000000 ] && echo waited || echo 'at once')" \
    "$(grep -o 'ERROR: *[0-9A-Z]*' $out.second | grep -o '[0-9A-Z]*$' || echo ok)" > $out.result
  wait $first
  [ -s $out.first ] && echo "first failed: $(cat $out.first)" >> $out.result
  [ -z "${5:-}" ] || echo "$(cat $out.result) $($P -c "SET rowbranch.branch='$1'" -c "$5")" > $out.result
}
N=0
for branch in main f; do
  base=$([ $branch = main ] && echo 10 || echo 20)
  S="SELECT pg_sleep(4)"
  while IFS='|' read -r what first second expected; do
    k=$base$(printf %02d $((N % 100)))
    first=${first//K/$k} second=${second//K/$k}
    side_race $branch "${first//HOLD/$S}" "$second" $N &
    WHAT[N]="$branch: $what" EXPECTED[N]=$expected
    N=$((N + 1))
    [ $((N % 12)) = 0 ] && wait
  done <<'CASES'
insert of a referencing row, then delete of its row|INSERT INTO kids VALUES (1K, K); HOLD|DELETE FROM shop WHERE id = K|waited 23503
delete of a row, then insert of a row that references it|DELETE FROM shop WHERE id = K; HOLD|INSERT INTO kids VALUES (1K, K)|waited 23503
update of a reference, then delete of its row|UPDATE kids SET pid = K WHERE id = K; HOLD|DELETE FROM shop WHERE id = K|waited 23503
delete of a row, then update of a reference to it|DELETE FROM shop WHERE id = K; HOLD|UPDATE kids SET pid = K WHERE id = K|waited 23503
insert of a referencing row, then update of the key|INSERT INTO kids VALUES (1K, K); HOLD|UPDATE shop SET id = 1K WHERE id = K|waited 23503
update of a key, then insert of a row that references the old value|UPDATE shop SET id = 1K WHERE id = K; HOLD|INSERT INTO kids VALUES (1K, K)|waited 23503
insert of a referencing row, then update of the referenced unique column|INSERT INTO kids VALUES (1K, NULL, 'cK'); HOLD|UPDATE shop SET code = 'xK' WHERE id = K|waited 23503
update of a referenced unique column, then insert of a row that references the old value|UPDATE shop SET code = 'xK' WHERE id = K; HOLD|INSERT INTO kids VALUES (1K, NULL, 'cK')|waited 23503
insert of a referencing row, then update of the source of the referenced generated column|INSERT INTO kids VALUES (1K, NULL, NULL, 'lK'); HOLD|UPDATE shop SET src = 'xK' WHERE id = K|waited 23503
update of the source of a referenced generated column, then insert of a row that references the old value|UPDATE shop SET src = 'xK' WHERE id = K; HOLD|INSERT INTO kids VALUES (1K, NULL, NULL, 'lK')|waited 23503
insert of a referencing row, then a trigger assigns the referenced unique column|INSERT INTO stock VALUES (1K, 'cK'); HOLD|UPDATE stores SET note = 'move' WHERE id = K|waited 23503
a trigger assigns a referenced unique column, then insert of a row that references the old value|UPDATE stores SET note = 'move' WHERE id = K; HOLD|INSERT INTO stock VALUES (1K, 'cK')|waited 23503
insert of a referencing row, then MERGE that deletes its row|INSERT INTO kids VALUES (1K, K); HOLD|MERGE INTO shop USING (VALUES (K), (9K)) v(i) ON id = i WHEN MATCHED THEN DELETE WHEN NOT MATCHED THEN INSERT (id) VALUES (i)|waited 23503
insert of a referencing row, then delete of another row|INSERT INTO kids VALUES (1K, K); HOLD|DELETE FROM shop WHERE id = K + 500|at once ok
insert of a referencing row, then update of another column of its row|INSERT INTO kids VALUES (1K, K); HOLD|UPDATE shop SET note = 'n' WHERE id = K|at once ok
insert of a referencing row, then insert of another one|INSERT INTO kids VALUES (1K, K); HOLD|INSERT INTO kids VALUES (2K, K)|at once ok
delete of a row that is taken back, then insert of a row that references it|DELETE FROM shop WHERE id = K; HOLD; ABORT; BEGIN|INSERT INTO kids VALUES (1K, K)|waited ok
the first updates the row it references while the second waits to delete it|INSERT INTO kids VALUES (1K, K); HOLD; UPDATE shop SET note = 'n' WHERE id = K|DELETE FROM shop WHERE id = K|waited 23503
the first updates the row it references while the second waits to move its key|INSERT INTO kids VALUES (1K, K); HOLD; UPDATE shop SET note = 'n' WHERE id = K|UPDATE shop SET id = 1K WHERE id = K|waited 23503
REPEATABLE READ, the second deletes|INSERT INTO kids VALUES (1K, K); HOLD|BEGIN ISOLATION LEVEL REPEATABLE READ; SELECT count(*) FROM kids; DELETE FROM shop WHERE id = K; COMMIT|waited 23503
REPEATABLE READ, the second references|DELETE FROM shop WHERE id = K; HOLD|BEGIN ISOLATION LEVEL REPEATABLE READ; SELECT count(*) FROM kids; INSERT INTO kids VALUES (1K, K); COMMIT|waited 40001
a role without rights in schema rowbranch deletes|INSERT INTO kids VALUES (1K, K); HOLD|SET ROLE rb_clerk; DELETE FROM shop WHERE id = K|waited 23503
a role without rights in schema rowbranch references|DELETE FROM shop WHERE id = K; HOLD|SET ROLE rb_clerk; INSERT INTO kids VALUES (1K, K)|waited 23503
insert of a referencing row whose column changed its type, then delete of its row|INSERT INTO quotes VALUES (K, K); HOLD|DELETE FROM rates WHERE id = K|waited 23503
delete of a row, then insert on another branch of a row that references it|DELETE FROM shop WHERE id = K; HOLD|SET rowbranch.branch = 'x'; INSERT INTO kids VALUES (1K, K)|at once ok
insert of a referencing row, then delete of its row on another branch|INSERT INTO kids VALUES (1K, K); HOLD|SET rowbranch.branch = 'x'; DELETE FROM shop WHERE id = K|at once ok
a deferred key, insert of a referencing row, then delete of its row|INSERT INTO late VALUES (1K, K); HOLD|DELETE FROM shop WHERE id = K|waited 23503
CASES
  while IFS='|' read -r what table first second expected; do
    k=$base$(printf %02d $((N % 100)))
    read="SELECT coalesce(string_agg(concat_ws(':', id - K, pid - K, note), ' '), 'none') FROM $table WHERE id IN (K, 100000 + K)"
    first=${first//K/$k} second=${second//K/$k}
    side_race $branch "${first//HOLD/$S}" "$second" $N "${read//K/$k}" &
    WHAT[N]="$branch: $what" EXPECTED[N]=$expected
    N=$((N + 1))
    [ $((N % 12)) = 0 ] && wait
  done <<'CASES'
update of another column, then update of the reference|orders|UPDATE orders SET note = 'first' WHERE id = K; HOLD|UPDATE orders SET pid = K + 500 WHERE id = K|waited ok 0:500:first
update of the reference, then update computed from it|orders|UPDATE orders SET pid = K + 500 WHERE id = K; HOLD|UPDATE orders SET pid = pid + 1, note = 'second' WHERE id = K|waited ok 0:501:second
update of another column, then update of the reference to a row its WITH inserts|orders|UPDATE orders SET note = 'first' WHERE id = K; HOLD|WITH w AS (INSERT INTO depots VALUES (100000 + K) RETURNING id) UPDATE orders SET pid = w.id FROM w WHERE orders.id = K|waited ok 0:100000:first
delete, then update of the reference|orders|DELETE FROM orders WHERE id = K; HOLD|UPDATE orders SET pid = K + 500 WHERE id = K|waited ok none
update of the reference, then update of it whose WHERE no longer matches|orders|UPDATE orders SET pid = K + 500 WHERE pid = K; HOLD|UPDATE orders SET pid = K + 1 WHERE pid = K|waited ok 0:500:pre
update of another column, then update of the reference to a value without a row|orders|UPDATE orders SET note = 'first' WHERE id = K; HOLD|UPDATE orders SET pid = -1 WHERE id = K|waited 23503 0:0:first
update of the reference, then MERGE that updates it|orders|UPDATE orders SET pid = K + 500, note = 'first' WHERE id = K; HOLD|MERGE INTO orders o USING (VALUES (K)) v(i) ON o.id = v.i WHEN MATCHED THEN UPDATE SET pid = o.pid + 1|waited ok 0:501:first
update of the reference, then update of the key and the reference|orders|UPDATE orders SET pid = K + 500, note = 'first' WHERE id = K; HOLD|UPDATE orders SET id = 100000 + K, pid = pid + 1 WHERE id = K|waited ok 100000:501:first
update of another column, then update of a key column that is a reference|carts|UPDATE carts SET note = 'first' WHERE id = K; HOLD|UPDATE carts SET pid = K + 500 WHERE id = K|waited ok 0:500:first
delete, then update of a key column that is a reference|carts|DELETE FROM carts WHERE id = K; HOLD|UPDATE carts SET pid = K + 500 WHERE id = K|waited ok none
CASES
done
WHAT[N]="insert of 300 referencing rows, then delete of one of their rows" EXPECTED[N]="waited 23503"
side_race e "INSERT INTO kids SELECT 100000 + i, i FROM generate_series(1500, 1799) i; $S" "DELETE FROM shop WHERE id = 1750" $N &
N=$((N + 1))
WHAT[N]="delete of 300 rows, then insert of a row that references one of them" EXPECTED[N]="waited 23503"
side_race h "DELETE FROM shop WHERE id BETWEEN 2500 AND 2799; $S" "INSERT INTO kids VALUES (100000, 2750)" $N &
N=$((N + 1))
wait
orphans=""
for branch in main f; do
  orphans+="$($P -c "SET rowbranch.branch='$branch'; SELECT (SELECT count(*) FROM kids k WHERE k.pid IS NOT NULL AND NOT EXISTS (SELECT 1 FROM shop s WHERE s.id = k.pid)
    OR k.code IS NOT NULL AND NOT EXISTS (SELECT 1 FROM shop s WHERE s.code = k.code) OR k.label IS NOT NULL AND NOT EXISTS (SELECT 1 FROM shop s WHERE s.label = k.label))
    + (SELECT count(*) FROM stock k WHERE NOT EXISTS (SELECT 1 FROM stores s WHERE s.code = k.code));") "
done
guest=$(err "SET ROLE rb_guest; SELECT rowbranch.hold_key((SELECT e.oid FROM pg_class e WHERE e.relname LIKE 'data\_%' AND e.relnatts = 8 LIMIT 1), 2, true, 1);")

pg_ctl -D $D -m fast stop >/dev/null
status=0
check() {
  if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected '$3', got '$2'"; status=1; fi
}
check "second concurrent insert of a key f had deleted" "$a" "ERROR: 23505 | f: 1=a 2=A 3=c"
check "main updates a row while f deletes it" "$b" "ok | main: 1=a 2=b 3=C | f: 1=a 2=A"
check "f updates a row while main updates it" "$c" "ok | main: 1=M1 2=b 3=C | f: 1=F1 2=A"
check "second upsert with EXCLUDED of a key g inherits, after the first commits" "$d" "b+A+B"
check "upsert with EXCLUDED of a key g inherits, after another session deleted it" "$e" "B | g: 1=M1 2=b+A+B 3=B | main: 1=M1 2=b 3=C"
check "DO NOTHING on a key g holds leaves the row unlocked" "$h" "ok | g: 1=M1 2=U 3=B"
check "main: an upsert that moves a generated key keeps the update it waited for" "$i" "18|a+A+B"
check "main: an upsert that moves a generated key onto a key another session deletes" "$j" "6|b+B | 6=b+B 18=a+A+B"
for ((n = 0; n < N; n++)); do check "${WHAT[n]}" "$(cat $D.race$n.result)" "${EXPECTED[n]}"; done
check "no referencing row is left without its row, on main and on f" "$orphans" "0 0 "
check "a role with USAGE on schema rowbranch and no rights on the table cannot lock its keys" "$guest" "ERROR: 42501"
exit $status
