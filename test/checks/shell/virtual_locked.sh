#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/../../.."
make -s install >/dev/null
D=.burn/virtual_locked_$$
initdb -D $D -A trust -U postgres --no-sync >/dev/null
printf "port = %s\nunix_socket_directories = ''\nlisten_addresses = '127.0.0.1'\nmax_connections = 40\n" "$PGPORT" >> $D/postgresql.conf
cat rowbranch.conf >> $D/postgresql.conf
pg_ctl -D $D -l $D.log -w start >/dev/null || exit 1
trap 'pg_ctl -D $D -m fast stop >/dev/null' EXIT
P="psql -X -q -A -t -h 127.0.0.1 -p $PGPORT -U postgres -d postgres"
OUT=$D.out
mkdir -p $OUT

TABLE="CREATE TABLE %s (id int PRIMARY KEY, qty int, note text, twice int GENERATED ALWAYS AS (qty * 2) VIRTUAL,
  label text COLLATE \"C\" GENERATED ALWAYS AS (note || ':' || qty) VIRTUAL);
INSERT INTO %s SELECT k, k + 2, 'n' FROM generate_series(1, 60) k;"
TRIGGERS="CREATE TABLE %s_log (op text, old_twice int, new_twice int, old_label text, new_label text);
CREATE FUNCTION %s_trg() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN
  INSERT INTO %s_log VALUES (TG_WHEN || ' ' || TG_OP,
    CASE WHEN TG_OP <> 'INSERT' THEN OLD.twice END, CASE WHEN TG_OP <> 'DELETE' THEN NEW.twice END,
    CASE WHEN TG_OP <> 'INSERT' THEN OLD.label END, CASE WHEN TG_OP <> 'DELETE' THEN NEW.label END);
  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF; RETURN NEW; END \$\$;
CREATE TRIGGER %s_b BEFORE INSERT OR UPDATE OR DELETE ON %s FOR EACH ROW EXECUTE FUNCTION %s_trg();
CREATE TRIGGER %s_a AFTER INSERT OR UPDATE OR DELETE ON %s FOR EACH ROW EXECUTE FUNCTION %s_trg();"
CONDITIONS="CREATE TABLE {t}_log (op text);
CREATE FUNCTION {t}_when() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN
  INSERT INTO {t}_log VALUES (TG_ARGV[0]);
  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF; RETURN NEW; END \$\$;
CREATE TRIGGER {t}_1 AFTER UPDATE ON {t} FOR EACH ROW WHEN (NEW.twice > 30 AND OLD.twice < 30) EXECUTE FUNCTION {t}_when('after update, new twice over 30, old under');
CREATE TRIGGER {t}_2 BEFORE UPDATE ON {t} FOR EACH ROW WHEN (OLD.twice > 20) EXECUTE FUNCTION {t}_when('before update, old twice over 20');
CREATE TRIGGER {t}_3 AFTER UPDATE ON {t} FOR EACH ROW WHEN (NEW.twice IS NULL) EXECUTE FUNCTION {t}_when('after update, new twice null');
CREATE TRIGGER {t}_4 AFTER UPDATE ON {t} FOR EACH ROW WHEN (OLD.* IS DISTINCT FROM NEW.* AND NEW IS NOT NULL) EXECUTE FUNCTION {t}_when('after update, whole new row not null');
CREATE TRIGGER {t}_5 BEFORE DELETE ON {t} FOR EACH ROW WHEN (OLD.label = 'n:9') EXECUTE FUNCTION {t}_when('before delete, old label n:9');
CREATE TRIGGER {t}_6 AFTER INSERT ON {t} FOR EACH ROW WHEN (NEW.twice = 14 AND NEW.label = 'i:7') EXECUTE FUNCTION {t}_when('after insert, new twice 14');
CREATE TRIGGER {t}_7 AFTER DELETE ON {t} FOR EACH ROW WHEN (OLD IS NOT NULL) EXECUTE FUNCTION {t}_when('after delete, whole old row not null');"
setup="CREATE EXTENSION pg_rowbranch;"
for t in shop twin shop_t twin_t shop_w twin_w; do
  setup="$setup $(printf "$TABLE" $t $t)"
done
for t in shop_t twin_t; do
  setup="$setup $(printf "$TRIGGERS" $t $t $t $t $t $t $t $t $t)"
done
for t in shop_w twin_w; do
  setup="$setup ${CONDITIONS//\{t\}/$t}"
done
for t in shop_z twin_z; do
  setup="$setup CREATE TABLE $t (id int PRIMARY KEY, qty int, note text); INSERT INTO $t SELECT k, k % 4, 'n' FROM generate_series(1, 60) k;"
done
setup="$setup SELECT rowbranch.enable('shop'); SELECT rowbranch.enable('shop_t'); SELECT rowbranch.enable('shop_w'); SELECT rowbranch.enable('shop_z');
  SELECT rowbranch.create_branch('f');"
$P -c "$setup" >/dev/null || exit 1
[ "$($P -c "SELECT count(*) FROM rowbranch.enabled")" = 4 ] || { echo "FAIL setup: shop, shop_t, shop_w and shop_z are not all enabled"; exit 1; }
$P -c "SET rowbranch.branch = 'f'; UPDATE shop SET note = note WHERE id > 40; UPDATE shop_t SET note = note WHERE id > 40;
       UPDATE shop_w SET note = note WHERE id > 40; TRUNCATE shop_t_log, shop_w_log;" >/dev/null || exit 1
$P -c "UPDATE twin SET note = note WHERE id > 40; UPDATE twin_t SET note = note WHERE id > 40;
       UPDATE twin_w SET note = note WHERE id > 40; TRUNCATE twin_t_log, twin_w_log;" >/dev/null || exit 1
$P -c "SET rowbranch.branch = 'f'; UPDATE shop_z SET note = note WHERE id > 40; RESET rowbranch.branch;
       UPDATE twin_z SET note = note WHERE id > 40;
       ALTER TABLE shop_z ADD COLUMN per int GENERATED ALWAYS AS (100 / qty) VIRTUAL;
       ALTER TABLE twin_z ADD COLUMN per int GENERATED ALWAYS AS (100 / qty) VIRTUAL;" >/dev/null || exit 1

checks=0
failed=0
known=0

same() {
  local label=$1 plain=$2 enabled=$3
  checks=$((checks + 1))
  if grep -q '^psql:' <<< "$plain"; then
    failed=$((failed + 1))
    echo "FAIL $label: the plain table's run did not connect: $plain"
  elif [ "$plain" != "$enabled" ]; then
    failed=$((failed + 1))
    echo "FAIL $label"
    echo "  plain:   $(tr '\n' ' ' <<< "$plain")"
    echo "  enabled: $(tr '\n' ' ' <<< "$enabled")"
  elif [ "${VERBOSE:-0}" = 1 ]; then
    echo "ok $label: $(tr '\n' ' ' <<< "$enabled")"
  fi
}

READS=(
  "SELECT id, qty, twice FROM {t} WHERE id = 3 FOR UPDATE"
  "SELECT twice FROM {t} WHERE id IN (4, 5) ORDER BY id FOR SHARE"
  "SELECT id, twice + 1 FROM {t} WHERE twice = 16 FOR NO KEY UPDATE"
  "SELECT t.twice, t.note FROM {t} t WHERE t.id = 7 FOR KEY SHARE OF t"
  "SELECT id, qty, twice FROM {t} WHERE id = 8 FOR UPDATE SKIP LOCKED"
  "SELECT id, qty, twice FROM {t} WHERE id = 9 FOR UPDATE NOWAIT"
  "SELECT id, qty, twice, label FROM {t} WHERE id = 45 FOR UPDATE"
  "SELECT label FROM {t} WHERE label = 'n:12' FOR UPDATE"
  "SELECT id, twice FROM {t} WHERE id IN (15, 16) ORDER BY twice DESC FOR UPDATE"
  "SELECT id, twice FROM {t} ORDER BY twice DESC LIMIT 2 FOR UPDATE"
  "SELECT s.id, s.twice, s.label FROM {t} s JOIN (VALUES (17)) v(id) ON v.id = s.id FOR UPDATE OF s"
  "SELECT (SELECT twice FROM {t} WHERE id = 18 FOR UPDATE)"
  "SELECT id FROM {t} WHERE twice IN (SELECT 40) FOR SHARE"
  "SELECT count(*) FROM (SELECT 1 FROM {t} WHERE twice > 100 FOR UPDATE) x"
  "SELECT id, qty, twice FROM {t} WHERE id = 10"
  "INSERT INTO {t} VALUES (100, 7, 'i') RETURNING id, twice, label"
  "UPDATE {t} SET qty = qty + 1 WHERE id = 3 RETURNING id, qty, twice, label"
  "UPDATE {t} SET qty = qty + 1 WHERE id = 45 RETURNING id, qty, twice, label"
  "UPDATE {t} SET qty = qty + 1 WHERE id = 4 RETURNING old.twice, new.twice, old.label, new.label"
  "DELETE FROM {t} WHERE id = 5 RETURNING id, twice, label"
  "DELETE FROM {t} WHERE id = 46 RETURNING old.twice, new.twice"
  "INSERT INTO {t} VALUES (6, 1, 'u') ON CONFLICT (id) DO UPDATE SET qty = {t}.qty + excluded.qty RETURNING id, qty, twice, label"
  "INSERT INTO {t} VALUES (47, 1, 'u') ON CONFLICT (id) DO UPDATE SET note = excluded.note || {t}.twice || excluded.twice RETURNING id, qty, twice, label"
  "INSERT INTO {t} VALUES (7, 1, 'u') ON CONFLICT (id) DO UPDATE SET note = 'w' WHERE {t}.twice = 18 RETURNING id, twice"
  "MERGE INTO {t} USING (VALUES (8), (200)) v(id) ON {t}.id = v.id WHEN MATCHED THEN UPDATE SET qty = qty + 1 WHEN NOT MATCHED THEN INSERT VALUES (v.id, 3, 'm') RETURNING merge_action(), {t}.id, {t}.twice, {t}.label"
  "MERGE INTO {t} USING (VALUES (9)) v(id) ON {t}.id = v.id AND {t}.twice = 22 WHEN MATCHED THEN DELETE RETURNING {t}.twice"
  "UPDATE {t} SET note = 'c' WHERE twice = 24 RETURNING id, twice"
  "DELETE FROM {t} WHERE twice = 26 RETURNING id"
  "UPDATE {t} SET note = 'd' WHERE label = 'n:50' RETURNING id, label"
  "WITH u AS (UPDATE {t} SET qty = 0 WHERE id = 14 RETURNING twice, label) SELECT * FROM u"
  "WITH d AS (DELETE FROM {t} WHERE id = 48 RETURNING twice) SELECT * FROM d"
)
TRIGGER_WRITES=(
  "UPDATE {t} SET qty = qty + 1 WHERE id = 3"
  "UPDATE {t} SET qty = qty + 1 WHERE id = 45"
  "DELETE FROM {t} WHERE id = 5"
  "INSERT INTO {t} VALUES (6, 1, 'u') ON CONFLICT (id) DO UPDATE SET qty = {t}.qty + excluded.qty"
  "INSERT INTO {t} VALUES (100, 7, 'i')"
  "MERGE INTO {t} USING (VALUES (8), (200)) v(id) ON {t}.id = v.id WHEN MATCHED THEN UPDATE SET qty = qty + 1 WHEN NOT MATCHED THEN INSERT VALUES (v.id, 3, 'm')"
  "WITH u AS (UPDATE {t} SET qty = 0 WHERE id = 14 RETURNING twice) SELECT * FROM u"
)
LOG="SELECT op, old_twice, new_twice, old_label, new_label FROM {t}_log ORDER BY 1, 2, 3"
CONDITION_WRITES=(
  "${TRIGGER_WRITES[@]}"
  "UPDATE {t} SET qty = qty + 10 WHERE id IN (10, 12, 13)"
  "UPDATE {t} SET note = 'x' WHERE id = 50"
  "DELETE FROM {t} WHERE id IN (7, 9)"
  "WITH d AS (DELETE FROM {t} WHERE id IN (7, 9) RETURNING id) SELECT count(*) FROM d"
  "WITH u AS (UPDATE {t} SET qty = qty + 10 WHERE id IN (10, 12) RETURNING id) SELECT count(*) FROM u"
  "INSERT INTO {t} VALUES (12, 1, 'u') ON CONFLICT (id) DO UPDATE SET qty = {t}.qty + 10"
)
CONDITION_LOG="SELECT op, count(*) FROM {t}_log GROUP BY op ORDER BY op"
UNREAD=(
  "SELECT id, qty FROM {t} WHERE id = 4 FOR UPDATE"
  "SELECT id FROM {t} WHERE id IN (7, 8) ORDER BY id FOR SHARE"
  "SELECT note FROM {t} WHERE id = 12 FOR NO KEY UPDATE"
  "SELECT id, qty FROM {t} WHERE id = 16 FOR KEY SHARE"
  "SELECT id FROM {t} WHERE id = 20 FOR UPDATE SKIP LOCKED"
  "SELECT id, qty FROM {t} WHERE id = 44 FOR UPDATE NOWAIT"
  "SELECT id, per FROM {t} WHERE id = 5 FOR UPDATE"
  "SELECT id, per FROM {t} WHERE id = 24 FOR UPDATE"
  "SELECT id, qty FROM {t} WHERE id = 52"
  "SELECT id, CASE WHEN qty = 0 THEN -1 ELSE per END FROM {t} WHERE id IN (3, 4, 43, 44) ORDER BY id FOR UPDATE"
  "SELECT id FROM {t} WHERE qty <> 0 AND per > 40 AND id < 12 ORDER BY id FOR UPDATE"
  "SELECT id FROM {t} WHERE id < 10 ORDER BY per FOR UPDATE"
  "SELECT z FROM {t} z WHERE id = 5 FOR UPDATE"
  "SELECT z FROM {t} z WHERE id = 4 FOR UPDATE"
  "SELECT z.id FROM {t} z JOIN (VALUES (8), (9)) v(id) ON v.id = z.id ORDER BY z.id FOR UPDATE OF z"
  "SELECT (SELECT qty FROM {t} WHERE id = 12 FOR UPDATE)"
  "SELECT count(*) FROM (SELECT 1 FROM {t} WHERE id > 30 FOR UPDATE) x"
)

for branch in main f; do
  for statement in "${READS[@]}"; do
    plain=$($P -c "\set VERBOSITY sqlstate" -c "BEGIN" -c "${statement//\{t\}/twin}" -c "ROLLBACK" 2>&1)
    enabled=$($P -c "\set VERBOSITY sqlstate" -c "SET rowbranch.branch = '$branch'" -c "BEGIN" -c "${statement//\{t\}/shop}" -c "ROLLBACK" 2>&1)
    same "on $branch: ${statement//\{t\}/shop}" "$plain" "$enabled"
  done
  for statement in "${UNREAD[@]}"; do
    plain=$($P -c "\set VERBOSITY sqlstate" -c "BEGIN" -c "${statement//\{t\}/twin_z}" -c "ROLLBACK" 2>&1)
    enabled=$($P -c "\set VERBOSITY sqlstate" -c "SET rowbranch.branch = '$branch'" -c "BEGIN" -c "${statement//\{t\}/shop_z}" -c "ROLLBACK" 2>&1)
    same "a virtual column that fails where qty = 0, on $branch: ${statement//\{t\}/shop_z}" "$plain" "$enabled"
  done
  n=0
  for statement in "${TRIGGER_WRITES[@]}"; do
    plain=$($P -c "\set VERBOSITY sqlstate" -c "BEGIN" -c "${statement//\{t\}/twin_t}" -c "${LOG//\{t\}/twin_t}" -c "ROLLBACK" 2>&1)
    enabled=$($P -c "\set VERBOSITY sqlstate" -c "SET rowbranch.branch = '$branch'" -c "BEGIN" -c "${statement//\{t\}/shop_t}" -c "${LOG//\{t\}/shop_t}" -c "ROLLBACK" 2>&1)
    same "rows the triggers see on $branch: ${statement//\{t\}/shop_t}" "$plain" "$enabled"
  done
  for statement in "${CONDITION_WRITES[@]}"; do
    plain=$($P -c "\set VERBOSITY sqlstate" -c "BEGIN" -c "${statement//\{t\}/twin_w}" -c "${CONDITION_LOG//\{t\}/twin_w}" -c "ROLLBACK" 2>&1)
    enabled=$($P -c "\set VERBOSITY sqlstate" -c "SET rowbranch.branch = '$branch'" -c "BEGIN" -c "${statement//\{t\}/shop_w}" -c "${CONDITION_LOG//\{t\}/shop_w}" -c "ROLLBACK" 2>&1)
    same "triggers whose WHEN reads a virtual column, on $branch: ${statement//\{t\}/shop_w}" "$plain" "$enabled"
  done
done

race() {
  local file=$1 branch=$2 first=$3 second=$4 read=$5 name=$6
  $P -c "SET rowbranch.branch = '$branch'; BEGIN; $first;
         DO \$\$ BEGIN FOR i IN 1..60 LOOP
           PERFORM pg_stat_clear_snapshot();
           EXIT WHEN EXISTS (SELECT 1 FROM pg_stat_activity WHERE application_name = '$name' AND wait_event_type = 'Lock');
           PERFORM pg_sleep(0.05); END LOOP; END \$\$;
         SELECT pg_stat_clear_snapshot();
         SELECT 'waited=' || count(*) FROM pg_stat_activity WHERE application_name = '$name' AND wait_event_type = 'Lock';
         COMMIT;" > $file.first 2>&1 &
  local holder=$!
  sleep 0.2
  PGAPPNAME=$name $P -c "\set VERBOSITY sqlstate" -c "SET rowbranch.branch = '$branch'" -c "$second" > $file.second 2>&1
  wait $holder
  {
    grep -o 'waited=[0-9]*' $file.first || echo "first: $(tr '\n' ' ' < $file.first)"
    grep -o 'ERROR: *[0-9A-Z]*' $file.second | tr -s ' ' || true
    grep -v 'ERROR' $file.second
    echo "after:"
    $P -c "SET rowbranch.branch = '$branch'; $read" 2>&1
  } > $file
}

FIRST="UPDATE {t} SET qty = qty + 5 WHERE id = {k}"
AFTER="SELECT id, qty, note, twice, label FROM {t} WHERE id = {k}"
RACES=(
  "SELECT id, qty, twice, label FROM {t} WHERE id = {k} FOR UPDATE"
  "SELECT id, twice FROM {t} WHERE twice = {old} FOR UPDATE"
  "SELECT id, twice + 1 FROM {t} WHERE id = {k} AND twice > 0 FOR SHARE"
  "SELECT label FROM {t} WHERE label = 'n:{oldqty}' FOR NO KEY UPDATE"
  "UPDATE {t} SET note = 'x' WHERE id = {k} AND twice = {old} RETURNING id, twice"
  "UPDATE {t} SET qty = qty + 1 WHERE id = {k} AND twice >= {old} RETURNING id, qty, twice, label"
  "DELETE FROM {t} WHERE id = {k} AND twice = {old} RETURNING id, twice"
  "DELETE FROM {t} WHERE twice = {old} RETURNING id"
  "INSERT INTO {t} VALUES ({k}, 0, 'u') ON CONFLICT (id) DO UPDATE SET note = 'u' WHERE {t}.twice = {old} RETURNING id, twice"
  "INSERT INTO {t} VALUES ({k}, 0, 'u') ON CONFLICT (id) DO UPDATE SET qty = {t}.qty + 1 RETURNING id, twice, label"
  "MERGE INTO {t} USING (VALUES ({k})) v(id) ON {t}.id = v.id WHEN MATCHED AND {t}.twice = {old} THEN UPDATE SET note = 'm' RETURNING {t}.twice"
  "MERGE INTO {t} USING (VALUES ({k})) v(id) ON {t}.id = v.id WHEN MATCHED THEN UPDATE SET qty = {t}.qty + 1 RETURNING {t}.twice, {t}.label"
)
SPOTS=("main 0 a row of main" "f 20 a row f inherits" "f 40 a row f wrote before")

for group in "${SPOTS[@]}"; do
  read -r branch base kind <<< "$group"
  n=0
  for second in "${RACES[@]}"; do
    n=$((n + 1))
    if ! grep -Eq "^(${ONLY:-.*})$" <<< "$n"; then
      continue
    fi
    k=$((base + n))
    sub="s/{k}/$k/g; s/{old}/$((2 * k + 4))/g; s/{oldqty}/$((k + 2))/g"
    first=$(sed "$sub" <<< "$FIRST")
    late=$(sed "$sub" <<< "$second")
    read=$(sed "$sub" <<< "$AFTER")
    race $OUT/$k.p main "${first//\{t\}/twin}" "${late//\{t\}/twin}" "${read//\{t\}/twin}" "p$k" &
    pp=$!
    race $OUT/$k.e $branch "${first//\{t\}/shop}" "${late//\{t\}/shop}" "${read//\{t\}/shop}" "e$k"
    wait $pp
    same "$kind, after a wait for \`${first//\{t\}/shop}\` on $branch: ${late//\{t\}/shop}" "$(cat $OUT/$k.p)" "$(cat $OUT/$k.e)"
  done
done

UNREAD_AFTER="SELECT id, qty, note FROM {t} WHERE id = {k}"
UNREAD_RACES=(
  "4|SELECT id FROM {t} WHERE id = {k} FOR UPDATE|SELECT id, qty, note FROM {t} WHERE id = {k} FOR UPDATE"
  "5|UPDATE {t} SET qty = 0 WHERE id = {k}|SELECT id, qty FROM {t} WHERE id = {k} FOR UPDATE"
  "6|UPDATE {t} SET qty = 0 WHERE id = {k}|SELECT id FROM {t} WHERE id = {k} AND (qty = 0 OR per > 0) FOR UPDATE"
  "7|UPDATE {t} SET qty = 0 WHERE id = {k}|SELECT id, per FROM {t} WHERE id = {k} FOR UPDATE"
)

for group in "${SPOTS[@]}"; do
  read -r branch base kind <<< "$group"
  for spec in "${UNREAD_RACES[@]}"; do
    IFS='|' read -r offset first late <<< "$spec"
    k=$((base + offset))
    first=${first//\{k\}/$k}
    late=${late//\{k\}/$k}
    read=${UNREAD_AFTER//\{k\}/$k}
    race $OUT/z$k.p main "${first//\{t\}/twin_z}" "${late//\{t\}/twin_z}" "${read//\{t\}/twin_z}" "pz$k" &
    pp=$!
    race $OUT/z$k.e $branch "${first//\{t\}/shop_z}" "${late//\{t\}/shop_z}" "${read//\{t\}/shop_z}" "ez$k"
    wait $pp
    same "$kind of a table whose virtual column fails where qty = 0, after a wait for \`${first//\{t\}/shop_z}\` on $branch: ${late//\{t\}/shop_z}" "$(cat $OUT/z$k.p)" "$(cat $OUT/z$k.e)"
  done
done

echo "virtual_locked: $checks checks, $failed failed, $known known differences not compared"
[ $failed -eq 0 ]
