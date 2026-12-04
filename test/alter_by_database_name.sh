#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/.."
make -s install >/dev/null || exit 1
mkdir -p .burn
D=$(mktemp -d .burn/alter_by_database_name_XXXX)
initdb -D $D -A trust -U postgres --no-sync >/dev/null || exit 1
printf "port = %s\nunix_socket_directories = ''\nlisten_addresses = '127.0.0.1'\nmax_connections = 100\n" "$PGPORT" >> $D/postgresql.conf
cat rowbranch.conf >> $D/postgresql.conf
pg_ctl -D $D -l $D.log -w start >/dev/null || { tail -3 $D.log; exit 1; }
P="psql -X -q -A -t -v VERBOSITY=sqlstate -h 127.0.0.1 -p $PGPORT -U postgres"
failures=0
check() {
  if [ "$2" == "$3" ]; then echo "ok   $1"; else failures=$((failures + 1)); echo "FAIL $1: expected [$3], got [$2]"; fi
}
q() { local db=$1; shift; $P -d "$db" "$@" 2>&1; }
named() {
  local db=$1 t=$2 statement=$3
  statement=${statement//\{T\}/$db.public.$t}
  echo "${statement//\{t\}/$t}"
}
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
      racer_out="the other session never reached its sleep: $(cat $D.hold)"
      return
    fi
    sleep 0.1
  done
  racer_out=$(q $db -c "$racer")
  if ! wait $holder; then racer_out="$racer_out; the other session failed: $(cat $D.hold)"; fi
}
answers() {
  local db=$1 t=$2 out statement
  shift 2
  out=$(q $db -c "$(named $db $t "$1")")
  shift
  for statement in "$@"; do out="$out | $(q $db -c "$(named $db $t "$statement")")"; done
  echo "$out"
}

table="CREATE TABLE {t} (id int PRIMARY KEY, room int4range, during daterange, who text);
INSERT INTO {t} VALUES (1, '[1,2)', '[2026-01-01,2026-02-01)', 'a'), (2, '[2,3)', '[2026-01-10,2026-02-10)', 'b');"
$P -d postgres -c "CREATE ROLE reader" >/dev/null

beside() {
  local name=$1 extra=$2 db want control got statement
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
      control=${control//control_$name/$db}
      if [ "$control" != "$want" ]; then
        echo "note $name: an enabled table answers [$control] where a plain table answers [$want], with nothing beside it"
        want=$control
      fi
    fi
    want=${want//twin/shop}
    race $db "SELECT rowbranch.$direction('shop');" "$(named $db shop "$1")"
    got=$racer_out
    for statement in "${@:2}"; do got="$got | $(q $db -c "$(named $db shop "$statement")")"; done
    check "$db: \`$(named $db shop "$1")\` beside another session's uncommitted $direction() answers as after its commit" "$got" "$want"
  done
}

row="INSERT INTO {t} VALUES (8, '[5,6)', NULL, 'n');"

beside add_column "" "ALTER TABLE {T} ADD COLUMN extra int;" "SELECT id, extra FROM {t} ORDER BY id;"
beside not_null "" "ALTER TABLE {T} ALTER COLUMN who SET NOT NULL;" "INSERT INTO {t} VALUES (8, '[5,6)', NULL, NULL);"
beside unique_index "" "CREATE UNIQUE INDEX {t}_who_u ON {T} (who);" "INSERT INTO {t} VALUES (8, '[5,6)', NULL, 'a');" "$row"
beside index "" "CREATE INDEX {t}_who_i ON {T} (who);" "DROP INDEX {t}_who_i;"
beside column_type "" "ALTER TABLE {T} ALTER COLUMN who TYPE varchar(3);" \
  "INSERT INTO {t} VALUES (8, '[5,6)', NULL, 'long');" "$row" "SELECT id, who FROM {t} ORDER BY id;"
beside drop_column "" "ALTER TABLE {T} DROP COLUMN who;" "SELECT * FROM {t} ORDER BY id;"
beside generated "" "ALTER TABLE {T} ADD COLUMN twice int GENERATED ALWAYS AS (id * 2) STORED;" "$row" "SELECT id, twice FROM {t} ORDER BY id;"
beside owner "" "ALTER TABLE {T} OWNER TO reader;" "SELECT relowner::regrole FROM pg_class WHERE oid = '{t}'::regclass;"
beside foreign_key "CREATE TABLE IF NOT EXISTS refs (id int PRIMARY KEY); INSERT INTO refs VALUES (1), (2), (3) ON CONFLICT DO NOTHING;" \
  "ALTER TABLE {T} ADD CONSTRAINT {t}_ref FOREIGN KEY (id) REFERENCES refs (id);" "$row" "INSERT INTO {t} VALUES (3, '[5,6)', NULL, 'n');"
beside referenced "CREATE TABLE {t}_kids (k int, parent int);" \
  "ALTER TABLE {t}_kids ADD FOREIGN KEY (parent) REFERENCES {T} (id);" "INSERT INTO {t}_kids VALUES (1, 9);" "INSERT INTO {t}_kids VALUES (1, 1);"
beside like "" "CREATE TABLE {t}_copy (LIKE {T} INCLUDING ALL);" "INSERT INTO {t}_copy VALUES (1, NULL, NULL, 'x');" "SELECT count(*) FROM {t}_copy;"
beside trigger "CREATE OR REPLACE FUNCTION up() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN NEW.who := upper(NEW.who); RETURN NEW; END';" \
  "CREATE TRIGGER {t}_up BEFORE INSERT ON {T} FOR EACH ROW EXECUTE FUNCTION up();" "$row" "SELECT who FROM {t} WHERE id = 8;"
beside drop_trigger "CREATE OR REPLACE FUNCTION up() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN NEW.who := upper(NEW.who); RETURN NEW; END';
CREATE TRIGGER {t}_up BEFORE INSERT ON {t} FOR EACH ROW EXECUTE FUNCTION up();" \
  "DROP TRIGGER {t}_up ON {T};" "$row" "SELECT who FROM {t} WHERE id = 8;"
beside policy "" "CREATE POLICY {t}_p ON {T} USING (who <> 'b');" "ALTER POLICY {t}_p ON {t} USING (who <> 'a');" "DROP POLICY {t}_p ON {t};"
beside alter_policy "CREATE POLICY {t}_p ON {t} USING (who <> 'b');" "ALTER POLICY {t}_p ON {T} USING (who <> 'a');" "DROP POLICY {t}_p ON {t};"
beside drop_policy "CREATE POLICY {t}_p ON {t} USING (who <> 'b');" "DROP POLICY {t}_p ON {T};" "CREATE POLICY {t}_p ON {t} USING (true);"
beside rename_column "" "ALTER TABLE {T} RENAME COLUMN who TO buyer;" "SELECT id, buyer FROM {t} ORDER BY id;"
beside rename_table "" "ALTER TABLE {T} RENAME TO {t}_new;" "SELECT count(*) FROM {t}_new;"
beside set_schema "CREATE SCHEMA IF NOT EXISTS elsewhere;" "ALTER TABLE {T} SET SCHEMA elsewhere;" "SELECT count(*) FROM elsewhere.{t};"
beside statistics "" "CREATE STATISTICS {t}_st ON id, who FROM {T};" "DROP STATISTICS {t}_st;"
beside cluster "" "CLUSTER {T} USING {t}_pkey;" "SELECT count(*) FROM {t};"
beside reindex "" "REINDEX TABLE {T};" "SELECT count(*) FROM {t};"
beside vacuum "" "VACUUM (ANALYZE) {T};" "SELECT count(*) FROM {t};"
beside analyze "" "ANALYZE {T} (who);" "SELECT count(*) FROM {t};"
beside truncate "" "TRUNCATE {T};" "SELECT count(*) FROM {t};"
beside copy_out "" "COPY {T} TO STDOUT;" "SELECT count(*) FROM {t};"
beside copy_in "" "COPY {T} (id, who) FROM PROGRAM 'echo 9,z' (FORMAT csv);" "SELECT count(*) FROM {t};"
beside comment "" "COMMENT ON TABLE {T} IS 'goods';" "SELECT obj_description('{t}'::regclass, 'pg_class');"
beside comment_column "" "COMMENT ON COLUMN {T}.who IS 'buyer';" "SELECT col_description('{t}'::regclass, 4);"
beside drop_table "" "DROP TABLE {T};" "SELECT to_regclass('{t}') IS NULL;"
beside other_database "" "ALTER TABLE nowhere.public.{t} ADD COLUMN extra int;" "SELECT count(*) FROM {t};"

pg_ctl -D $D -m immediate stop >/dev/null
echo "$failures failures"
[ $failures -eq 0 ]
