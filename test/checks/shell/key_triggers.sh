#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/../../.."
make -s install >/dev/null
mkdir -p .burn
D=$(mktemp -d .burn/key_triggers_XXXXXX)
initdb -D "$D" -A trust -U postgres --no-sync >/dev/null
printf "port = %s\nunix_socket_directories = ''\nlisten_addresses = '127.0.0.1'\n" "$PGPORT" >> "$D/postgresql.conf"
cat rowbranch.conf >> "$D/postgresql.conf"
pg_ctl -D "$D" -l "$D.log" -w start >/dev/null
P="psql -X -q -A -t -h 127.0.0.1 -p $PGPORT -U postgres -d postgres"
T="psql -X -A -t -h 127.0.0.1 -p $PGPORT -U postgres -d postgres"
plain_names() { sed -E 's/(items|kept|seen|linked|tagged)_[fm]/\1/g'; }
run() { $P -c "SET rowbranch.branch = '$1'" -c "\set VERBOSITY sqlstate" -c "$2" 2>&1 | plain_names; }
tag() { $T -c "SET rowbranch.branch = '$1'" -c "$2" 2>&1 | tail -1; }
failures=0
report() {
  if [ "$3" == "$4" ]; then
    echo "same on $1: $2"
    [ -z "${VERBOSE:-}" ] || echo "  both:    $(echo "$3" | tr '\n' ' ')"
  else
    failures=$((failures + 1))
    echo "DIFF on $1: $2"
    echo "  plain:   $(echo "$3" | tr '\n' ' ')"
    echo "  enabled: $(echo "$4" | tr '\n' ' ')"
  fi
}
logged() { run "$1" "DELETE FROM log; $2 SELECT line FROM log ORDER BY seq;"; }
compare() {
  local shape=$1 table=$2 order=${3:-cat} sql
  for pair in "f ${table}_f" "main ${table}_m"; do
    set -- $pair
    sql=${shape//\{t\}/$2}
    report "$1" "$shape" "$(logged main "${sql//\{s\}/${2##*_}}" | $order)" \
      "$(sql=${shape//\{t\}/$table}; logged "$1" "${sql//\{s\}/$([ "$1" == f ] && echo ef || echo em)}" | $order)"
  done
}
raced() {
  local branch=$1 table=$2 first=$3 second=$4 key=$5 out
  $P -c "DELETE FROM log" >/dev/null
  $P -c "SET rowbranch.branch = '$branch'" -c "BEGIN" -c "$first" -c "SELECT pg_sleep(1.5)" -c "COMMIT" >/dev/null 2>&1 &
  sleep 0.5
  out=$(run "$branch" "$second")
  wait
  echo "returned [$out] afterwards [$(run "$branch" "SELECT * FROM $table WHERE id IN ($key, $key + 100, $key + 200) ORDER BY id")] logged [$($P -c "SELECT line FROM log ORDER BY seq")]"
}
race() {
  local first_shape=$1 second_shape=$2 i=$3 first second
  for case in "f items_f $((40 + i))" "f items_f $((50 + i))" "main items_m $((60 + i))"; do
    set -- $case
    first=${first_shape//\{k\}/$3}
    second=${second_shape//\{k\}/$3}
    report "$1, key $3" "$first then $second" \
      "$(raced main "$2" "${first//\{t\}/$2}" "${second//\{t\}/$2}" "$3")" \
      "$(raced "$1" items "${first//\{t\}/items}" "${second//\{t\}/items}" "$3")"
  done
}
plan() {
  local shape
  shape=$(run f "EXPLAIN (COSTS OFF) $2" | grep -o -m 1 -E "^(Insert on|Update on) [a-z_]+" | sed 's/_[0-9]*$//')
  if [ "$shape" == "$1" ]; then echo "plan $1: $2"; else failures=$((failures + 1)); echo "PLAN '$shape', expected '$1': $2"; fi
}

functions="CREATE TABLE log (seq serial PRIMARY KEY, line text);
CREATE FUNCTION say() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN
  INSERT INTO log (line) VALUES (concat_ws(' ', TG_NAME, TG_WHEN, TG_OP, pg_trigger_depth(), to_jsonb(OLD) ->> 'id', to_jsonb(OLD) ->> 'note',
                                           '>', to_jsonb(NEW) ->> 'id', to_jsonb(NEW) ->> 'note'));
  RETURN coalesce(NEW, OLD); END \$\$;
CREATE FUNCTION alter_row() RETURNS trigger LANGUAGE plpgsql AS \$\$ DECLARE here bigint; BEGIN
  EXECUTE format('SELECT count(*) FROM %I WHERE id = \$1', TG_TABLE_NAME) USING OLD.id INTO here;
  INSERT INTO log (line) VALUES (concat_ws(' ', TG_NAME, 'sees', here, 'row with the old key'));
  IF OLD.note LIKE 'stay%' THEN RETURN NULL; END IF;
  IF OLD.note LIKE 'further%' THEN NEW.id := NEW.id + 1000; END IF;
  NEW.note := NEW.note || '+b';
  RETURN NEW; END \$\$;
CREATE FUNCTION say_tables() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN
  INSERT INTO log (line) SELECT concat_ws(' ', TG_NAME, TG_OP, NEW.id, (SELECT string_agg(id || ':' || note, ',' ORDER BY id) FROM was),
                                          '>', (SELECT string_agg(id || ':' || note, ',' ORDER BY id) FROM now));
  RETURN NULL; END \$\$;
CREATE FUNCTION count_up() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN
  EXECUTE format('UPDATE %I SET n = n + 1 WHERE id = 100', TG_TABLE_NAME);
  IF OLD.note = 'old' THEN RETURN OLD; END IF;
  RETURN NEW; END \$\$;
CREATE SEQUENCE draws_f START 2000; CREATE SEQUENCE draws_m START 2000; CREATE SEQUENCE draws_ef START 2000; CREATE SEQUENCE draws_em START 2000;"
triggers="CREATE TABLE {t} (id int PRIMARY KEY, note text, n int, code text UNIQUE);
INSERT INTO {t} SELECT k, 'v' || k, k, 'c' || k FROM generate_series(1, 70) k;
CREATE TRIGGER b_all BEFORE INSERT OR UPDATE OR DELETE ON {t} FOR EACH ROW EXECUTE FUNCTION say();
CREATE TRIGGER a_all AFTER INSERT OR UPDATE OR DELETE ON {t} FOR EACH ROW EXECUTE FUNCTION say();
CREATE TRIGGER a_key AFTER UPDATE OF id ON {t} FOR EACH ROW EXECUTE FUNCTION say();
CREATE TRIGGER b_key BEFORE UPDATE OF id ON {t} FOR EACH ROW EXECUTE FUNCTION say();
CREATE TRIGGER a_note AFTER UPDATE OF note ON {t} FOR EACH ROW EXECUTE FUNCTION say();
CREATE TRIGGER a_far AFTER UPDATE ON {t} FOR EACH ROW WHEN (NEW.id > OLD.id + 150) EXECUTE FUNCTION say();"
altered="CREATE TABLE {t} (id int PRIMARY KEY, note text, code int UNIQUE);
INSERT INTO {t} SELECT k, CASE k % 3 WHEN 0 THEN 'stay' WHEN 1 THEN 'go' ELSE 'further' END || k, k FROM generate_series(1, 30) k;
CREATE TRIGGER b_alter BEFORE UPDATE ON {t} FOR EACH ROW EXECUTE FUNCTION alter_row();
CREATE TRIGGER b_then BEFORE UPDATE ON {t} FOR EACH ROW EXECUTE FUNCTION say();
CREATE TRIGGER a_all AFTER INSERT OR UPDATE OR DELETE ON {t} FOR EACH ROW EXECUTE FUNCTION say();"
tables="CREATE TABLE {t} (id int PRIMARY KEY, note text);
INSERT INTO {t} SELECT k, 'v' || k FROM generate_series(1, 20) k;
CREATE TRIGGER a_rows AFTER UPDATE ON {t} REFERENCING OLD TABLE AS was NEW TABLE AS now FOR EACH ROW EXECUTE FUNCTION say_tables();
CREATE TRIGGER a_inserted AFTER INSERT ON {t} FOR EACH ROW EXECUTE FUNCTION say();"
linked="CREATE TABLE {t} (id int PRIMARY KEY, n int, note text);
INSERT INTO {t} SELECT k, k, CASE WHEN k = 6 THEN 'old' ELSE 'v' || k END FROM generate_series(1, 10) k;
INSERT INTO {t} VALUES (100, 0, 'count');
CREATE TRIGGER b_count BEFORE UPDATE ON {t} FOR EACH ROW WHEN (OLD.id < 100) EXECUTE FUNCTION count_up();
CREATE TRIGGER a_all AFTER UPDATE ON {t} FOR EACH ROW WHEN (OLD.id < 100) EXECUTE FUNCTION say();"
tagged="CREATE TABLE {t} (id int PRIMARY KEY, note text);
INSERT INTO {t} SELECT k, 'v' || k FROM generate_series(1, 20) k;
CREATE TRIGGER b_all BEFORE UPDATE ON {t} FOR EACH ROW EXECUTE FUNCTION say();
CREATE TRIGGER a_all AFTER INSERT OR UPDATE ON {t} FOR EACH ROW EXECUTE FUNCTION say();"
many="CREATE FUNCTION pass() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN RETURN NEW; END \$\$;
CREATE TABLE many (id int PRIMARY KEY, note text);
INSERT INTO many SELECT k, 'n' || k FROM generate_series(1, 60000) k;
CREATE TRIGGER b BEFORE UPDATE ON many FOR EACH ROW EXECUTE FUNCTION pass();
CREATE TRIGGER a AFTER UPDATE ON many FOR EACH ROW EXECUTE FUNCTION pass();"
$P -c "$functions" >/dev/null
$P -c "$many"
for table in items items_f items_m; do $P -c "${triggers//\{t\}/$table}"; done
for table in kept kept_f kept_m; do $P -c "${altered//\{t\}/$table}"; done
for table in seen seen_f seen_m; do $P -c "${tables//\{t\}/$table}"; done
for table in linked linked_f linked_m; do $P -c "${linked//\{t\}/$table}"; done
for table in tagged tagged_f tagged_m; do $P -c "${tagged//\{t\}/$table}"; done
$P -c "CREATE EXTENSION pg_rowbranch" >/dev/null
for table in items kept seen linked tagged many; do $P -c "SELECT rowbranch.enable('$table')" >/dev/null; done
$P -c "SELECT rowbranch.create_branch('f')" \
  -c "CREATE ROLE rb_keys" -c "GRANT INSERT, SELECT ON log TO rb_keys" -c "GRANT USAGE ON SEQUENCE log_seq_seq TO rb_keys" \
  -c "GRANT SELECT (id), UPDATE (id) ON items, items_f, items_m TO rb_keys" >/dev/null
own="UPDATE {t} SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 60;"
run f "${own//\{t\}/items}" >/dev/null
run main "${own//\{t\}/items_f}" >/dev/null
run f "UPDATE kept SET code = -code WHERE id > 15 AND note NOT LIKE 'further%'" >/dev/null
run main "UPDATE kept_f SET code = -code WHERE id > 15 AND note NOT LIKE 'further%'" >/dev/null

compare "UPDATE {t} SET id = 170 WHERE id = 1 RETURNING id, note;" items
compare "UPDATE {t} SET id = id + 100, note = note || '+' WHERE id IN (2, 3, 21) RETURNING id, note;" items sort
compare "UPDATE {t} SET id = id, n = 0 WHERE id IN (4, 22) RETURNING id, n;" items sort
compare "UPDATE {t} SET id = id + 200 WHERE id IN (5, 23) RETURNING *;" items sort
compare "UPDATE {t} SET id = 7 WHERE id = 6;" items
compare "UPDATE {t} SET id = 500, code = 'c9' WHERE id = 8;" items
compare "UPDATE {t} SET id = id + 100 WHERE id = 999;" items
compare "UPDATE {t} SET id = NULL WHERE id = 10;" items
compare "UPDATE {t} AS x SET id = x.id + y.k FROM (VALUES (9, 150), (24, 250)) y(id, k) WHERE x.id = y.id RETURNING x.id;" items sort
compare "UPDATE {t} SET id = (SELECT max(id) + 1 FROM {t} s WHERE s.id < 100) WHERE id = 11 RETURNING id;" items
compare "PREPARE p(int) AS UPDATE {t} SET id = id + 300 WHERE id = \$1 RETURNING id; EXECUTE p(12); EXECUTE p(25);" items
compare "SET ROLE rb_keys; UPDATE {t} SET id = id + 300 WHERE id = 13 RETURNING id; RESET ROLE;" items
compare "UPDATE {t} SET id = id + 100 WHERE id = 29 RETURNING id, n;" items
compare "UPDATE {t} SET id = nextval('draws_{s}') WHERE id = 14 RETURNING id; SELECT last_value FROM draws_{s};" items
compare "UPDATE {t} SET id = nextval('draws_{s}') WHERE id = 26 RETURNING id; SELECT last_value FROM draws_{s};" items
compare "DO \$\$ BEGIN UPDATE {t} SET id = id + 600 WHERE id = 15; UPDATE {t} SET id = id - 600 WHERE id = 615; END \$\$;" items
compare "BEGIN; SAVEPOINT s; UPDATE {t} SET id = id + 700 WHERE id = 16; ROLLBACK TO s; UPDATE {t} SET id = id + 800 WHERE id = 16; COMMIT;" items
compare "DO \$\$ DECLARE new record; old record; BEGIN SELECT 1300 AS k, 'named' AS s INTO new; SELECT 34 AS k INTO old;
  UPDATE {t} SET id = new.k, note = new.s WHERE id = old.k; END \$\$;" items
compare "UPDATE {t} SET note = 'other' WHERE id = 17;" items
compare "DELETE FROM {t} WHERE id = 18;" items
compare "INSERT INTO {t} VALUES (18, 'back', 18, 'c18');" items
compare "UPDATE {t} SET id = 218 WHERE id = 18 RETURNING id, note;" items
compare "SELECT * FROM {t} ORDER BY id;" items
compare "UPDATE {t} SET id = id + 100 WHERE id IN (1, 2, 3) RETURNING id, note, code;" kept sort
compare "UPDATE {t} SET id = id + 100, note = 'stay here' WHERE id IN (16, 17, 18) RETURNING id, note, code;" kept sort
compare "UPDATE {t} SET id = id + 100 WHERE id IN (6, 9);" kept sort
compare "UPDATE {t} SET id = 1105 WHERE id = 8;" kept
compare "UPDATE {t} SET id = 105 WHERE id = 5;" kept
compare "SELECT * FROM {t} ORDER BY id;" kept
compare "UPDATE {t} SET id = id + 100 WHERE id IN (1, 2);" seen sort
compare "UPDATE {t} SET id = 103, note = 'x' WHERE id = 3;" seen
compare "UPDATE {t} SET id = id + 200 WHERE id IN (1, 2, 3);" linked sort
compare "UPDATE {t} SET id = id + 200 WHERE id = 6 RETURNING id, n;" linked
compare "UPDATE {t} SET id = id + 200 WHERE id IN (4, 5, 6) RETURNING id;" linked sort
compare "SELECT * FROM {t} ORDER BY id;" linked
for pair in "f items_f tagged_f" "main items_m tagged_m"; do
  set -- $pair
  upsert="WITH up AS (INSERT INTO {u} VALUES (9, 'up'), (40, 'new') ON CONFLICT (id) DO UPDATE SET note = excluded.note || {u}.note RETURNING id)
    UPDATE {t} SET id = id + 1100 WHERE id IN (31, 33) AND EXISTS (SELECT 1 FROM up) RETURNING id;"
  plain=${upsert//\{t\}/$2}
  enabled=${upsert//\{t\}/items}
  report "$1" "$upsert" "$(logged main "${plain//\{u\}/$3}" | sort)" "$(logged "$1" "${enabled//\{u\}/tagged}" | sort)"
done
compare "SELECT * FROM {t} ORDER BY id;" tagged
compare "SELECT * FROM {t} ORDER BY id;" seen
for pair in "f items_f" "main items_m"; do
  set -- $pair
  report "$1" "tag" "$(tag main "UPDATE $2 SET id = id + 900 WHERE id IN (19, 20)")" "$(tag "$1" "UPDATE items SET id = id + 900 WHERE id IN (19, 20)")"
done
report f "20000 rows within 30 seconds" "UPDATE 20000" \
  "$(tag f "SET statement_timeout = '30s'; UPDATE many SET id = id + 1000000 WHERE id <= 20000;")"

race "UPDATE {t} SET note = note || '+A' WHERE id = {k};" "UPDATE {t} SET id = id + 100, n = n + 1 WHERE id = {k} RETURNING id, note, n;" 1
race "UPDATE {t} SET note = note || '+A' WHERE id = {k};" "UPDATE {t} SET id = id + 100 WHERE id = {k} AND note NOT LIKE '%+A' RETURNING id;" 2
race "DELETE FROM {t} WHERE id = {k};" "UPDATE {t} SET id = id + 100 WHERE id = {k} RETURNING id;" 3
race "UPDATE {t} SET id = id + 100 WHERE id = {k};" "UPDATE {t} SET note = note || '+B' WHERE id = {k} RETURNING note;" 4
race "UPDATE {t} SET id = id + 100 WHERE id = {k};" "UPDATE {t} SET id = id + 200 WHERE id = {k} RETURNING id;" 5
plan "Insert on items" "UPDATE items SET id = id + 100 WHERE id = 30 RETURNING id;"

before=$($P -c "SELECT rowbranch.create_branch('g', 'f')" >/dev/null; run g "SELECT * FROM items WHERE id IN (27, 28, 1027, 1028) ORDER BY id")
run f "UPDATE items SET id = id + 1000, note = note || '+f' WHERE id IN (27, 28)" >/dev/null
report g "rows of g after f moved two of the rows g forked with" "$before" "$(run g "SELECT * FROM items WHERE id IN (27, 28, 1027, 1028) ORDER BY id")"

echo "differences: $failures"
pg_ctl -D "$D" -m fast stop >/dev/null
[ "$failures" -eq 0 ]
