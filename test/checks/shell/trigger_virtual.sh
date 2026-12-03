#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/../../.."
make -s install >/dev/null
D=.burn/trigger_virtual_$$
initdb -D $D -A trust -U postgres --no-sync >/dev/null
printf "port = %s\nunix_socket_directories = ''\nlisten_addresses = '127.0.0.1'\nmax_connections = 40\n" "$PGPORT" >> $D/postgresql.conf
cat rowbranch.conf >> $D/postgresql.conf
pg_ctl -D $D -l $D.log -w start >/dev/null || exit 1
trap 'pg_ctl -D $D -m fast stop >/dev/null' EXIT
P="psql -X -q -A -t -h 127.0.0.1 -p $PGPORT -U postgres -d postgres"

TABLE="CREATE TABLE {t} (id int PRIMARY KEY, qty int{ref}, note text,
  twice int GENERATED ALWAYS AS (qty * 2) VIRTUAL, thrice int GENERATED ALWAYS AS (qty * 3) STORED);
INSERT INTO {t} SELECT k, k + 2{shift}, 'n' FROM generate_series(1, 60) k;
CREATE TABLE {t}_log (n serial, ev text, old_qty int, new_qty int, old_twice int, new_twice int, old_thrice int, new_thrice int);
CREATE FUNCTION {t}_seen() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN
  IF TG_OP = 'INSERT' THEN
    INSERT INTO {t}_log (ev, new_qty, new_twice, new_thrice) VALUES (TG_ARGV[0] || ' ' || TG_OP, NEW.qty, NEW.twice, NEW.thrice);
  ELSIF TG_OP = 'UPDATE' THEN
    INSERT INTO {t}_log (ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice)
      VALUES (TG_ARGV[0] || ' ' || TG_OP, OLD.qty, NEW.qty, OLD.twice, NEW.twice, OLD.thrice, NEW.thrice);
  ELSE
    INSERT INTO {t}_log (ev, old_qty, old_twice, old_thrice) VALUES (TG_ARGV[0] || ' ' || TG_OP, OLD.qty, OLD.twice, OLD.thrice);
    RETURN OLD;
  END IF;
  RETURN NEW;
END \$\$;
CREATE TRIGGER {t}_a AFTER INSERT OR UPDATE OR DELETE ON {t} FOR EACH ROW EXECUTE FUNCTION {t}_seen('after');
CREATE TRIGGER {t}_b BEFORE INSERT OR UPDATE OR DELETE ON {t} FOR EACH ROW EXECUTE FUNCTION {t}_seen('before');"
EXTRA="CREATE FUNCTION {t}_assign() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN
  NEW.twice := 99;
  NEW.thrice := 99;
  IF NEW.note = 'bump' THEN NEW.qty := NEW.qty + 100; END IF;
  RETURN NEW;
END \$\$;
CREATE TRIGGER {t}_0 BEFORE INSERT OR UPDATE ON {t} FOR EACH ROW EXECUTE FUNCTION {t}_assign();
CREATE FUNCTION {t}_updated() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN
  INSERT INTO {t}_log (ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice)
    SELECT 'updated rows', (SELECT count(*) FROM o), (SELECT count(*) FROM n), (SELECT sum(twice) FROM o), (SELECT sum(twice) FROM n),
           (SELECT sum(thrice) FROM o), (SELECT sum(thrice) FROM n);
  RETURN NULL;
END \$\$;
CREATE FUNCTION {t}_inserted() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN
  INSERT INTO {t}_log (ev, new_qty, new_twice, new_thrice) SELECT 'inserted rows', count(*), sum(twice), sum(thrice) FROM n;
  RETURN NULL;
END \$\$;
CREATE FUNCTION {t}_deleted() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN
  INSERT INTO {t}_log (ev, old_qty, old_twice, old_thrice) SELECT 'deleted rows', count(*), sum(twice), sum(thrice) FROM o;
  RETURN NULL;
END \$\$;
CREATE FUNCTION {t}_statement() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN
  INSERT INTO {t}_log (ev) VALUES (TG_WHEN || ' ' || TG_OP);
  RETURN NULL;
END \$\$;
CREATE TRIGGER {t}_su AFTER UPDATE ON {t} REFERENCING OLD TABLE AS o NEW TABLE AS n FOR EACH STATEMENT EXECUTE FUNCTION {t}_updated();
CREATE TRIGGER {t}_si AFTER INSERT ON {t} REFERENCING NEW TABLE AS n FOR EACH STATEMENT EXECUTE FUNCTION {t}_inserted();
CREATE TRIGGER {t}_sd AFTER DELETE ON {t} REFERENCING OLD TABLE AS o FOR EACH STATEMENT EXECUTE FUNCTION {t}_deleted();
CREATE TRIGGER {t}_tb BEFORE TRUNCATE ON {t} FOR EACH STATEMENT EXECUTE FUNCTION {t}_statement();
CREATE TRIGGER {t}_ta AFTER TRUNCATE ON {t} FOR EACH STATEMENT EXECUTE FUNCTION {t}_statement();
CREATE TRIGGER {t}_w AFTER UPDATE ON {t} FOR EACH ROW WHEN (NEW.twice > OLD.twice AND NEW.thrice > OLD.thrice)
  EXECUTE FUNCTION {t}_seen('when twice grew');
CREATE CONSTRAINT TRIGGER {t}_d AFTER INSERT OR UPDATE ON {t} DEFERRABLE INITIALLY DEFERRED FOR EACH ROW
  EXECUTE FUNCTION {t}_seen('deferred');"

table() {
  local name=$1 ref=$2 shift=$3 text=${TABLE//\{t\}/$1}
  text=${text//\{ref\}/$ref}
  echo "${text//\{shift\}/$shift}"
}

setup="CREATE EXTENSION pg_rowbranch;"
for side in shop twin; do
  setup="$setup $(table $side "" "") ${EXTRA//\{t\}/$side}
    CREATE TABLE ${side}_par (id int PRIMARY KEY, v int); INSERT INTO ${side}_par SELECT k, k FROM generate_series(1, 60) k;
    $(table ${side}_kid " REFERENCES ${side}_par ON DELETE CASCADE ON UPDATE CASCADE" " - 2")"
done
setup="$setup SELECT rowbranch.enable('shop'); SELECT rowbranch.enable('shop_par'); SELECT rowbranch.enable('shop_kid');
  SELECT rowbranch.create_branch('f'); CREATE VIEW shop_v AS SELECT * FROM shop; CREATE VIEW twin_v AS SELECT * FROM twin;"
$P -c "$setup" >/dev/null || exit 1
[ "$($P -c "SELECT count(*) FROM rowbranch.enabled")" = 3 ] || { echo "FAIL setup: shop, shop_par and shop_kid are not all enabled"; exit 1; }
for side in shop twin; do
  branch=$([ $side = shop ] && echo f || echo main)
  $P -c "SET rowbranch.branch = '$branch'; UPDATE $side SET note = note WHERE id > 40; UPDATE ${side}_par SET v = v WHERE id > 40;
         UPDATE ${side}_kid SET note = note WHERE id > 40; SET CONSTRAINTS ALL IMMEDIATE;
         TRUNCATE ${side}_log, ${side}_kid_log;" >/dev/null || exit 1
done

LOG="SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM {t}_log ORDER BY ev, 2, 3, 4, 5, 6, 7"
KID_LOG="SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM {t}_kid_log ORDER BY ev, 2, 3, 4, 5, 6, 7"
WRITES=(
  "INSERT INTO {t} VALUES (100, 7, 'i') RETURNING id, twice, thrice"
  "INSERT INTO {t} (id, qty, note) VALUES (101, 1, 'bump') RETURNING id, qty, twice, thrice"
  "INSERT INTO {t} (id, qty, note) SELECT k, k, 's' FROM generate_series(102, 104) k"
  "UPDATE {t} SET qty = qty + 1 WHERE id = 15 RETURNING twice, thrice"
  "UPDATE {t} SET qty = qty + 1 WHERE id = 45 RETURNING twice, thrice"
  "UPDATE {t} SET note = 'bump' WHERE id IN (16, 44) RETURNING id, qty, twice, thrice"
  "UPDATE {t} SET note = 'u' WHERE id IN (17, 46)"
  "DELETE FROM {t} WHERE id IN (18, 47) RETURNING id, twice, thrice"
  "INSERT INTO {t} VALUES (19, 1, 'x') ON CONFLICT (id) DO UPDATE SET qty = excluded.qty RETURNING twice, thrice"
  "INSERT INTO {t} VALUES (48, 1, 'x') ON CONFLICT (id) DO UPDATE SET qty = {t}.qty + excluded.qty WHERE {t}.twice > 0 RETURNING twice"
  "INSERT INTO {t} VALUES (37, 1, 'x') ON CONFLICT (id) DO UPDATE SET qty = 1 WHERE {t}.twice < 0 RETURNING twice"
  "INSERT INTO {t} VALUES (300, 1, 'y') ON CONFLICT (id) DO UPDATE SET qty = 0 RETURNING twice, thrice"
  "INSERT INTO {t} VALUES (20, 1, 'y'), (301, 2, 'z') ON CONFLICT (id) DO NOTHING RETURNING id, twice"
  "INSERT INTO {t} VALUES (28, 1, 'x') ON CONFLICT (id) DO UPDATE SET (qty, note) = (SELECT 5, 'q') RETURNING twice, thrice"
  "INSERT INTO {t} VALUES (54, 1, 'x'), (305, 2, 'z') ON CONFLICT (id) DO UPDATE SET (qty) = (SELECT 6) RETURNING id, twice, thrice"
  "INSERT INTO {t} AS excluded VALUES (29, 1, 'x') ON CONFLICT (id) DO UPDATE SET qty = 7 RETURNING twice, thrice"
  "MERGE INTO {t} USING (VALUES (21), (49), (302)) v(id) ON {t}.id = v.id WHEN MATCHED AND {t}.id = 21 THEN UPDATE SET qty = qty + 1 WHEN MATCHED THEN DELETE WHEN NOT MATCHED THEN INSERT VALUES (v.id, 3, 'm') RETURNING merge_action(), {t}.id, {t}.twice, {t}.thrice"
  "MERGE INTO {t} USING (VALUES (8), (200)) v(id) ON {t}.id = v.id WHEN MATCHED THEN UPDATE SET qty = qty + 1 WHEN NOT MATCHED THEN INSERT VALUES (v.id, 3, 'm')"
  "WITH u AS (UPDATE {t} SET qty = 0 WHERE id IN (22, 50) RETURNING id, twice, thrice) SELECT * FROM u ORDER BY id"
  "WITH d AS (DELETE FROM {t} WHERE id = 23 RETURNING twice, thrice) SELECT * FROM d"
  "WITH i AS (INSERT INTO {t} VALUES (303, 4, 'w') RETURNING twice, thrice) SELECT * FROM i"
  "UPDATE {t} SET id = id + 1000 WHERE id IN (24, 51) RETURNING id, twice, thrice"
  "COPY {t} (id, qty, note) FROM PROGRAM 'echo 400,9,c' WITH (FORMAT csv)"
  "UPDATE {t}_v SET qty = qty + 1 WHERE id IN (25, 52) RETURNING id, twice, thrice"
  "INSERT INTO {t}_v (id, qty, note) VALUES (304, 5, 'v') RETURNING twice, thrice"
  "DELETE FROM {t}_v WHERE id = 26 RETURNING twice"
  "TRUNCATE {t}"
  "UPDATE {t} SET qty = qty + 1 WHERE id IN (27, 53); SET CONSTRAINTS ALL IMMEDIATE"
)
CHILD_WRITES=(
  "DELETE FROM {t}_par WHERE id IN (5, 55)"
  "UPDATE {t}_par SET id = id + 100 WHERE id IN (6, 56)"
  "UPDATE {t}_kid SET qty = qty + 1 WHERE id IN (7, 57) RETURNING twice, thrice"
  "INSERT INTO {t}_kid VALUES (8, 9, 'x') ON CONFLICT (id) DO UPDATE SET qty = excluded.qty RETURNING twice, thrice"
  "INSERT INTO {t}_kid VALUES (58, 9, 'x') ON CONFLICT (id) DO UPDATE SET qty = {t}_kid.qty + 1 WHERE {t}_kid.twice > 0 RETURNING twice, thrice"
  "INSERT INTO {t}_kid VALUES (100, 9, 'x'), (9, 1, 'y') ON CONFLICT (id) DO NOTHING RETURNING id, twice, thrice"
)

checks=0
failed=0

same() {
  local label=$1 plain=$2 enabled=$3
  checks=$((checks + 1))
  plain=${plain//twin/shop}
  if [ "$plain" != "$enabled" ]; then
    failed=$((failed + 1))
    echo "FAIL $label: plain $(tr '\n' ' ' <<< "$plain"), enabled $(tr '\n' ' ' <<< "$enabled")"
  elif [ "${VERBOSE:-0}" = 1 ]; then
    echo "ok $label: $(tr '\n' ' ' <<< "$enabled")"
  fi
}

compare() {
  local branch=$1 statement=$2 log=$3
  local plain enabled
  plain=$($P -c "\set VERBOSITY sqlstate" -c "BEGIN" -c "${statement//\{t\}/twin}" -c "${log//\{t\}/twin}" -c "ROLLBACK" 2>&1)
  enabled=$($P -c "\set VERBOSITY sqlstate" -c "SET rowbranch.branch = '$branch'" -c "BEGIN" -c "${statement//\{t\}/shop}" \
    -c "${log//\{t\}/shop}" -c "ROLLBACK" 2>&1)
  same "on $branch: ${statement//\{t\}/shop}" "$(sort <<< "${plain//twin/shop}")" "$(sort <<< "$enabled")"
}

control=$($P -c "BEGIN" -c "INSERT INTO twin VALUES (100, 7, 'i'); UPDATE twin SET qty = qty + 1 WHERE id = 15" \
  -c "SELECT count(*) FILTER (WHERE new_twice IS NOT NULL OR old_twice IS NOT NULL) || ' ' || count(*) FILTER (WHERE new_thrice IS NOT NULL)
      FROM twin_log WHERE ev LIKE 'after %'" -c "ROLLBACK")
same "control: in AFTER row triggers of the plain twin twice is NULL and thrice is not (2 rows)" "0 2" "$control"

for branch in main f; do
  for statement in "${WRITES[@]}"; do
    compare $branch "$statement" "$LOG"
  done
  for statement in "${CHILD_WRITES[@]}"; do
    compare $branch "$statement" "$KID_LOG"
  done
done

echo "trigger_virtual: $checks checks, $failed failed"
[ $failed -eq 0 ]
