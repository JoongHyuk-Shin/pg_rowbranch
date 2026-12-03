#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/../../.."
make -s install >/dev/null || exit 1
mkdir -p .burn
D=$(mktemp -d .burn/alter_beside_calls_XXXX)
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
  local db=$1 hold=$2 racer=$3 role=${4:-postgres} holder tries=0
  $P -d $db -v ON_ERROR_STOP=1 -c "BEGIN; $hold SELECT pg_sleep(4); COMMIT;" > $D.hold 2>&1 &
  holder=$!
  until [ "$(q $db -c "SELECT count(*) FROM pg_stat_activity WHERE wait_event = 'PgSleep' AND datname = current_database();")" == 1 ]; do
    tries=$((tries + 1))
    if [ $tries -gt 300 ] || ! kill -0 $holder 2>/dev/null; then
      wait $holder
      echo "the other session never reached its sleep: $(cat $D.hold)"
      return
    fi
    sleep 0.1
  done
  racer_out=$(q $db -U $role -c "$racer")
  racer_early=no
  [ "$(q $db -c "SELECT count(*) FROM pg_stat_activity WHERE wait_event = 'PgSleep' AND datname = current_database();")" == 1 ] && racer_early=yes
  if ! wait $holder; then racer_out="$racer_out; the other session failed: $(cat $D.hold)"; fi
}
answers() {
  local db=$1 t=$2 out; shift 2
  out=$(q $db -c "${1//\{t\}/$t}")
  shift
  for statement in "$@"; do out="$out | $(q $db -c "${statement//\{t\}/$t}")"; done
  echo "$out"
}

table="CREATE TABLE {t} (id int PRIMARY KEY, room int4range, during daterange, who text);
INSERT INTO {t} VALUES (1, '[1,2)', '[2026-01-01,2026-02-01)', 'a'), (2, '[2,3)', '[2026-01-10,2026-02-10)', 'b');"
$P -d postgres -c "CREATE ROLE reader" -c "CREATE ROLE stranger LOGIN" >/dev/null

beside() {
  local name=$1 extra=$2 db want control got
  shift 2
  for direction in disable enable; do
    db=${direction}_$name
    setup $db -c "${table//\{t\}/shop}" -c "${table//\{t\}/twin}" -c "${extra//\{t\}/shop}" -c "${extra//\{t\}/twin}"
    want=$(answers $db twin "$@")
    if [ $direction == disable ]; then
      q $db -c "SELECT rowbranch.enable('shop');" >/dev/null
    else
      setup control_$name -c "${table//\{t\}/shop}" -c "${extra//\{t\}/shop}" -c "SELECT rowbranch.enable('shop');"
      control=$(answers control_$name shop "$@")
      if [ "$control" != "$want" ]; then
        echo "note $name: an enabled table answers [$control] where a plain table answers [$want], with nothing beside it"
        want=$control
      fi
    fi
    race $db "SELECT rowbranch.$direction('shop');" "${1//\{t\}/shop}"
    got=$racer_out
    for statement in "${@:2}"; do got="$got | $(q $db -c "${statement//\{t\}/shop}")"; done
    check "$db: \`${1//\{t\}/shop}\` beside another session's uncommitted $direction() answers as after its commit" "$got" "$want"
  done
}

row="INSERT INTO {t} VALUES (8, '[5,6)', NULL, 'n');"

beside index "" "CREATE INDEX {t}_who_i ON {t} (who);" "DROP INDEX {t}_who_i;"
beside unique_index "" "CREATE UNIQUE INDEX {t}_who_u ON {t} (who);" "INSERT INTO {t} VALUES (8, '[5,6)', NULL, 'a');" "$row"
beside trigger "CREATE OR REPLACE FUNCTION up() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN NEW.who := upper(NEW.who); RETURN NEW; END';" \
  "CREATE TRIGGER {t}_up BEFORE INSERT ON {t} FOR EACH ROW EXECUTE FUNCTION up();" "$row" "SELECT who FROM {t} WHERE id = 8;"
beside policy "" "CREATE POLICY {t}_p ON {t} USING (who <> 'b');" "ALTER POLICY {t}_p ON {t} USING (who <> 'a');" "DROP POLICY {t}_p ON {t};"
beside foreign_key "CREATE TABLE IF NOT EXISTS refs (id int PRIMARY KEY); INSERT INTO refs VALUES (1), (2), (3) ON CONFLICT DO NOTHING;" \
  "ALTER TABLE {t} ADD CONSTRAINT {t}_ref FOREIGN KEY (id) REFERENCES refs (id);" "$row" "INSERT INTO {t} VALUES (3, '[5,6)', NULL, 'n');"
beside referenced "CREATE TABLE {t}_kids (k int, parent int);" \
  "ALTER TABLE {t}_kids ADD FOREIGN KEY (parent) REFERENCES {t} (id);" "INSERT INTO {t}_kids VALUES (1, 9);" "INSERT INTO {t}_kids VALUES (1, 1);"
beside generated "" "ALTER TABLE {t} ADD COLUMN twice int GENERATED ALWAYS AS (id * 2) STORED;" \
  "$row" "SELECT id, twice FROM {t} ORDER BY id;"
beside vacuum "" "VACUUM (ANALYZE) {t};" "SELECT count(*) FROM {t};"
beside analyze "" "ANALYZE {t} (who);" "SELECT count(*) FROM {t};"
beside comment "" "COMMENT ON TABLE {t} IS 'goods';" "SELECT obj_description('{t}'::regclass, 'pg_class');"
beside comment_column "" "COMMENT ON COLUMN {t}.who IS 'buyer';" "SELECT col_description('{t}'::regclass, 4);"
beside rename_column "" "ALTER TABLE {t} RENAME COLUMN who TO buyer;" "SELECT id, buyer FROM {t} ORDER BY id;"
beside column_type "" "ALTER TABLE {t} ALTER COLUMN who TYPE varchar(3);" \
  "INSERT INTO {t} VALUES (8, '[5,6)', NULL, 'long');" "$row" "SELECT id, who FROM {t} ORDER BY id;"
beside drop_column "" "ALTER TABLE {t} DROP COLUMN who;" "SELECT * FROM {t} ORDER BY id;"
beside owner "" "ALTER TABLE {t} OWNER TO reader;" "SELECT relowner::regrole FROM pg_class WHERE oid = '{t}'::regclass;"
beside statistics "" "CREATE STATISTICS {t}_st ON id, who FROM {t};" "DROP STATISTICS {t}_st;"
beside truncate "" "TRUNCATE {t};" "SELECT count(*) FROM {t};"
beside copy_out "" "COPY {t} TO STDOUT;" "SELECT count(*) FROM {t};"
beside reserved_column "" "ALTER TABLE {t} ADD COLUMN rb_dead int;" "SELECT count(*) FROM {t};"

for direction in disable enable; do
  setup no_rights_$direction -c "${table//\{t\}/shop}"
  [ $direction == disable ] && q no_rights_$direction -c "SELECT rowbranch.enable('shop');" >/dev/null
  race no_rights_$direction "SELECT rowbranch.$direction('shop');" "ALTER TABLE shop ADD COLUMN extra int;" stranger
  if [ $direction == enable ]; then
    check "no_rights_enable: a role without rights on shop gets 42501 before another session's enable() commits, as on a table" \
      "$racer_out, early: $racer_early" "ERROR:  42501, early: yes"
  else
    check "no_rights_disable: a role without rights on shop gets 42501 beside another session's disable(), as on a table" "$racer_out" "ERROR:  42501"
  fi
done

pg_ctl -D $D -m immediate stop >/dev/null
echo "$failures failures"
[ $failures -eq 0 ]
