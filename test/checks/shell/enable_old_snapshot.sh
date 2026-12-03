#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/../../.."
make -s install >/dev/null || exit 1
mkdir -p .burn
D=$(mktemp -d .burn/enable_old_snapshot_XXXX)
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
sleepers() {
  local db=$1 wanted=$2 tries=0
  shift 2
  until [ "$(q $db -c "SELECT count(*) FROM pg_stat_activity WHERE wait_event = 'PgSleep' AND datname = current_database();")" == "$wanted" ]; do
    tries=$((tries + 1))
    for pid in "$@"; do
      if ! kill -0 $pid 2>/dev/null; then return 1; fi
    done
    if [ $tries -gt 300 ]; then return 1; fi
    sleep 0.1
  done
}
stale() {
  local db=$1 level=$2 hold=$3 order=$4 racer holder
  racer_out="the race did not run as planned"
  $P -d $db -c "BEGIN ISOLATION LEVEL $level; SELECT 1; SELECT pg_sleep(3); SELECT rowbranch.enable('shop'); COMMIT;" > $D.racer 2>&1 &
  racer=$!
  if ! sleepers $db 1 $racer; then wait $racer; racer_out="the enabling session never reached its sleep: $(cat $D.racer)"; return; fi
  if [ "$order" == uncommitted ]; then
    $P -d $db -v ON_ERROR_STOP=1 -c "BEGIN; $hold SELECT pg_sleep(5); COMMIT;" > $D.hold 2>&1 &
    holder=$!
    if ! sleepers $db 2 $racer $holder; then
      wait $racer; wait $holder
      racer_out="the changing session did not reach its sleep while the enabling session was in its own: $(cat $D.hold)"
      return
    fi
    if ! wait $holder; then wait $racer; racer_out="the changing session failed: $(cat $D.hold)"; return; fi
  else
    if ! q $db -v ON_ERROR_STOP=1 -c "$hold" > $D.hold; then wait $racer; racer_out="the change failed: $(cat $D.hold)"; return; fi
    if [ "$(q $db -c "SELECT count(*) FROM pg_stat_activity WHERE wait_event = 'PgSleep' AND datname = current_database();")" != 1 ]; then
      wait $racer
      racer_out="the change committed after the enabling session had woken up"
      return
    fi
  fi
  wait $racer
  racer_out=$(grep -o 'ERROR:  [0-9A-Z]*' $D.racer)
}

shop="CREATE TABLE shop (id int PRIMARY KEY, room int4range, during daterange, who text);
INSERT INTO shop VALUES (1, '[1,2)', '[2026-01-01,2026-02-01)', 'a'), (2, '[2,3)', '[2026-01-10,2026-02-10)', 'b');"
temporal="ALTER TABLE shop ADD CONSTRAINT shop_room_during UNIQUE (room, during WITHOUT OVERLAPS);"
overlap="INSERT INTO shop VALUES (3, '[1,2)', '[2026-01-15,2026-03-01)', 'x');"
empty="INSERT INTO shop VALUES (7, '[1,2)', 'empty', 'm');"
own_ops="CREATE OPERATOR === (LEFTARG = text, RIGHTARG = text, FUNCTION = texteq, COMMUTATOR = ===);
CREATE OPERATOR CLASS own_ops FOR TYPE text USING spgist AS OPERATOR 3 ===, FUNCTION 1 spg_text_config(internal, internal),
  FUNCTION 2 spg_text_choose(internal, internal), FUNCTION 3 spg_text_picksplit(internal, internal),
  FUNCTION 4 spg_text_inner_consistent(internal, internal), FUNCTION 5 spg_text_leaf_consistent(internal, internal);"
plain="SELECT (SELECT count(*) FROM rowbranch.enabled), (SELECT relkind FROM pg_class WHERE oid = 'shop'::regclass);"

refused() {
  local db=$1 level=$2 hold=$3 what=$4 order=${5:-uncommitted}
  stale $db "$level" "$hold" $order
  check "$db: enable() at $level with a snapshot older than another session's $what is refused" "$racer_out" "ERROR:  40001"
  check "$db: shop stays a plain table" "$(q $db -c "$plain")" "0|r"
  check "$db: enable() in a new transaction refuses the table as at READ COMMITTED" "$(q $db -c "SELECT rowbranch.enable('shop');")" "ERROR:  RB400"
}

for level in "REPEATABLE READ" SERIALIZABLE; do
  l=$(echo ${level%% *} | tr A-Z a-z)

  setup calm_$l -c "$shop"
  check "calm_$l: enable() at $level beside no other session goes through" \
    "$(q calm_$l -c "BEGIN ISOLATION LEVEL $level; SELECT 1; SELECT rowbranch.enable('shop'); COMMIT;" -c "$plain" -c "$overlap" -c "SELECT count(*) FROM shop;")" \
    "1

1|v
3"

  setup own_$l -c "$shop"
  check "own_$l: enable() at $level after the transaction's own ALTER TABLE ADD COLUMN goes through" \
    "$(q own_$l -c "BEGIN ISOLATION LEVEL $level; SELECT 1; ALTER TABLE shop ADD COLUMN extra int; SELECT rowbranch.enable('shop'); COMMIT;" -c "$plain" -c "SELECT count(extra) FROM shop;")" \
    "1

1|v
0"

  setup other_$l -c "$shop" -c "CREATE TABLE other (id int PRIMARY KEY)"
  stale other_$l "$level" "ALTER TABLE other ADD COLUMN note text; CREATE TABLE third (id int);" committed
  check "other_$l: enable() at $level with a snapshot older than another session's change of other tables goes through" \
    "$racer_out|$(q other_$l -c "$plain")" "|1|v"

  setup temporal_$l -c "$shop"
  refused temporal_$l "$level" "$temporal" "ADD CONSTRAINT UNIQUE (room, during WITHOUT OVERLAPS)"
  check "temporal_$l: the key WITHOUT OVERLAPS holds on shop" "$(q temporal_$l -c "$overlap")" "ERROR:  23P01"
  check "temporal_$l: an empty range is refused" "$(q temporal_$l -c "$empty")" "ERROR:  23514"

  setup committed_$l -c "$shop"
  refused committed_$l "$level" "$temporal" "ADD CONSTRAINT UNIQUE (room, during WITHOUT OVERLAPS), committed before enable() started," committed
  check "committed_$l: the key WITHOUT OVERLAPS holds on shop" "$(q committed_$l -c "$overlap")" "ERROR:  23P01"

  setup partition_$l -c "$shop" -c "CREATE TABLE parts (id int, room int4range, during daterange, who text) PARTITION BY RANGE (id)"
  refused partition_$l "$level" "ALTER TABLE parts ATTACH PARTITION shop FOR VALUES FROM (0) TO (100);" "ATTACH PARTITION"

  setup inherits_$l -c "$shop" -c "CREATE TABLE elder (id int, room int4range, during daterange, who text)"
  refused inherits_$l "$level" "ALTER TABLE shop INHERIT elder;" "ALTER TABLE shop INHERIT"

  setup child_$l -c "$shop"
  refused child_$l "$level" "CREATE TABLE kid () INHERITS (shop);" "CREATE TABLE ... INHERITS (shop)"

  setup typed_$l -c "$shop" -c "CREATE TYPE shop_t AS (id int, room int4range, during daterange, who text)"
  refused typed_$l "$level" "ALTER TABLE shop OF shop_t;" "ALTER TABLE shop OF"

  setup keeper_$l -c "$shop"
  refused keeper_$l "$level" "CREATE TABLE keeper (s shop);" "CREATE TABLE keeper (s shop)"

  setup spgist_$l -c "$shop" -c "$own_ops"
  refused spgist_$l "$level" "ALTER TABLE shop ADD CONSTRAINT shop_who EXCLUDE USING spgist (who own_ops WITH ===);" "EXCLUDE USING spgist"

  setup no_key_$l -c "$shop"
  refused no_key_$l "$level" "ALTER TABLE shop DROP CONSTRAINT shop_pkey;" "DROP CONSTRAINT of the primary key"

  setup reserved_$l -c "$shop"
  refused reserved_$l "$level" "ALTER TABLE shop ADD COLUMN rb_dead int;" "ADD COLUMN rb_dead"

  setup branch_$l -c "$shop"
  refused branch_$l "$level" "SELECT rowbranch.create_branch('g');" "create_branch('g')"
done

pg_ctl -D $D -m immediate stop >/dev/null
echo "$failures failures"
[ $failures -eq 0 ]
