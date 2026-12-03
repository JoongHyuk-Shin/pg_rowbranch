#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/../../.."
make -s install >/dev/null || exit 1
mkdir -p .burn
D=$(mktemp -d .burn/enable_beside_new_key_XXXX)
initdb -D $D -A trust -U postgres --no-sync >/dev/null || exit 1
printf "port = %s\nunix_socket_directories = ''\nlisten_addresses = '127.0.0.1'\n" "$PGPORT" >> $D/postgresql.conf
cat rowbranch.conf >> $D/postgresql.conf
pg_ctl -D $D -l $D.log -w start >/dev/null || { tail -3 $D.log; exit 1; }
P="psql -X -q -A -t -v VERBOSITY=sqlstate -h 127.0.0.1 -p $PGPORT -U postgres"
failures=0
check() {
  if [ "$2" == "$3" ]; then echo "ok   $1"; else failures=$((failures + 1)); echo "FAIL $1: expected [$3], got [$2]"; fi
}
q() { local db=$1; shift; $P -d "$db" "$@" 2>&1; }
setup() {
  local db=$1; shift
  $P -d postgres -c "CREATE DATABASE $db" >/dev/null
  $P -d $db -v ON_ERROR_STOP=1 -c "CREATE EXTENSION pg_rowbranch" "$@" >/dev/null 2>$D.err || { echo "setup of $db failed: $(cat $D.err)"; exit 1; }
}
race() {
  local db=$1 hold=$2 racer=$3 holder tries=0
  $P -d $db -v ON_ERROR_STOP=1 -c "BEGIN; $hold SELECT pg_sleep(4); COMMIT;" > $D.hold 2>&1 &
  holder=$!
  until [ "$(q $db -c "SELECT count(*) FROM pg_stat_activity WHERE wait_event = 'PgSleep' AND datname = current_database();")" == 1 ]; do
    tries=$((tries + 1))
    if [ $tries -gt 300 ] || ! kill -0 $holder 2>/dev/null; then
      wait $holder
      echo "the second session never reached its sleep: $(cat $D.hold)"
      return
    fi
    sleep 0.1
  done
  racer_out=$(q $db -c "$racer")
  if ! wait $holder; then racer_out="$racer_out; the second session failed: $(cat $D.hold)"; fi
}

shop="CREATE TABLE shop (id int PRIMARY KEY, room int4range, during daterange, who text);
INSERT INTO shop VALUES (1, '[1,2)', '[2026-01-01,2026-02-01)', 'a'), (2, '[2,3)', '[2026-01-10,2026-02-10)', 'b');"
temporal="ALTER TABLE shop ADD CONSTRAINT shop_room_during UNIQUE (room, during WITHOUT OVERLAPS);"
overlap="INSERT INTO shop VALUES (3, '[1,2)', '[2026-01-15,2026-03-01)', 'x');"
own_ops="CREATE OPERATOR === (LEFTARG = text, RIGHTARG = text, FUNCTION = texteq, COMMUTATOR = ===);
CREATE OPERATOR CLASS own_ops FOR TYPE text USING spgist AS OPERATOR 3 ===, FUNCTION 1 spg_text_config(internal, internal),
  FUNCTION 2 spg_text_choose(internal, internal), FUNCTION 3 spg_text_picksplit(internal, internal),
  FUNCTION 4 spg_text_inner_consistent(internal, internal), FUNCTION 5 spg_text_leaf_consistent(internal, internal);"
plain="SELECT (SELECT count(*) FROM rowbranch.enabled), (SELECT relkind FROM pg_class WHERE oid = 'shop'::regclass);"

refused() {
  local db=$1 hold=$2 what=$3
  race $db "$hold" "SELECT rowbranch.enable('shop');"
  check "$db: enable() beside another session's uncommitted $what is refused" "$racer_out" "ERROR:  RB400"
}

setup temporal -c "$shop"
refused temporal "$temporal" "ADD CONSTRAINT UNIQUE (room, during WITHOUT OVERLAPS)"
check "temporal: shop stays a plain table" "$(q temporal -c "$plain")" "0|r"
check "temporal: the key WITHOUT OVERLAPS holds on shop" "$(q temporal -c "$overlap")" "ERROR:  23P01"
check "temporal: an empty range is refused" "$(q temporal -c "INSERT INTO shop VALUES (7, '[1,2)', 'empty', 'm');")" "ERROR:  23514"

setup partition -c "$shop" -c "CREATE TABLE parts (id int, room int4range, during daterange, who text) PARTITION BY RANGE (id)"
refused partition "ALTER TABLE parts ATTACH PARTITION shop FOR VALUES FROM (0) TO (100);" "ATTACH PARTITION"

setup inherits -c "$shop" -c "CREATE TABLE elder (id int, room int4range, during daterange, who text)"
refused inherits "ALTER TABLE shop INHERIT elder;" "ALTER TABLE shop INHERIT"

setup child -c "$shop"
refused child "CREATE TABLE kid () INHERITS (shop);" "CREATE TABLE ... INHERITS (shop)"

setup typed -c "$shop" -c "CREATE TYPE shop_t AS (id int, room int4range, during daterange, who text)"
refused typed "ALTER TABLE shop OF shop_t;" "ALTER TABLE shop OF"

setup keeper -c "$shop"
refused keeper "CREATE TABLE keeper (s shop);" "CREATE TABLE keeper (s shop)"

setup spgist -c "$shop" -c "$own_ops"
refused spgist "ALTER TABLE shop ADD CONSTRAINT shop_who EXCLUDE USING spgist (who own_ops WITH ===);" "EXCLUDE USING spgist"

setup no_key -c "$shop"
refused no_key "ALTER TABLE shop DROP CONSTRAINT shop_pkey;" "DROP CONSTRAINT of the primary key"

setup reserved -c "$shop"
refused reserved "ALTER TABLE shop ADD COLUMN rb_dead int;" "ADD COLUMN rb_dead"

setup branch -c "$shop"
refused branch "SELECT rowbranch.create_branch('g');" "create_branch('g')"

setup unique_late -c "$shop"
race unique_late "SELECT rowbranch.enable('shop');" "ALTER TABLE shop ADD CONSTRAINT shop_who UNIQUE (who);"
check "unique_late: ADD CONSTRAINT UNIQUE beside another session's uncommitted enable() goes through" "$racer_out" ""
check "unique_late: the unique constraint holds on the enabled table" \
  "$(q unique_late -c "SELECT count(*) FROM rowbranch.enabled;" -c "INSERT INTO shop VALUES (3, '[3,4)', NULL, 'a');")" "1
ERROR:  23505"

setup temporal_late -c "$shop"
race temporal_late "SELECT rowbranch.enable('shop');" "$temporal"
check "temporal_late: ADD CONSTRAINT WITHOUT OVERLAPS beside another session's uncommitted enable() is refused as on an enabled table" \
  "$racer_out" "ERROR:  0A000"

pg_ctl -D $D -m immediate stop >/dev/null
echo "$failures failures"
[ $failures -eq 0 ]
