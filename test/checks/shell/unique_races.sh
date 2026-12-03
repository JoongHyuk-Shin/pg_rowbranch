#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/../../.."
make -s install >/dev/null
D=.burn/unique_races
pg_ctl -D $D -m immediate stop >/dev/null 2>&1
rm -rf $D
initdb -D $D -A trust -U postgres --no-sync >/dev/null
printf "port = %s\nunix_socket_directories = ''\nlisten_addresses = '127.0.0.1'\n" "$PGPORT" >> $D/postgresql.conf
cat rowbranch.conf >> $D/postgresql.conf
pg_ctl -D $D -l $D.log -w start >/dev/null
P="psql -X -q -A -t -h 127.0.0.1 -p $PGPORT -U postgres -d postgres"
run() { $P -c "SET rowbranch.branch = '$1'" -c "\set VERBOSITY sqlstate" -c "$2" 2>&1 | sed -E 's/(items|cards|shops|rooms)_[fm]/\1/g' | sort; }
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
compare() { compare_on items "$1"; }
compare_on() {
  local table=$1 sql=$2
  for pair in "f ${table}_f" "main ${table}_m"; do
    set -- $pair
    report "$1" "$sql" "$(run main "${sql//\{t\}/$2}")" "$(run "$1" "${sql//\{t\}/$table}")"
  done
}
upsert() { compare_on shops "$1"; }
apart() { compare_on rooms "$1"; }
raced() {
  local branch=$1 table=$2 first=$3 second=$4 key=$5 out
  $P -c "SET rowbranch.branch = '$branch'" -c "BEGIN" -c "$first" -c "SELECT pg_sleep(1.5)" -c "COMMIT" >/dev/null 2>&1 &
  sleep 0.5
  out=$(run "$branch" "$second")
  wait
  echo "returned [$out] afterwards [$(run "$branch" "SELECT * FROM $table WHERE id IN ($key, $key + 100, $key + 200) ORDER BY id")]"
}
race() {
  local table=$1 first_shape=$2 second_shape=$3 i=$4 first second
  for case in "f ${table}_f $((30 + i))" "f ${table}_f $((50 + i))" "main ${table}_m $((70 + i))"; do
    set -- $case
    first=${first_shape//\{k\}/$3}
    second=${second_shape//\{k\}/$3}
    report "$1, key $3" "$first then $second" \
      "$(raced main "$2" "${first//\{t\}/$2}" "${second//\{t\}/$2}" "$3")" \
      "$(raced "$1" "$table" "${first//\{t\}/$table}" "${second//\{t\}/$table}" "$3")"
  done
}
plan() {
  local shape
  shape=$(run f "EXPLAIN (COSTS OFF) $2" | grep -o -m 1 -E "^(Insert on|Update on|Delete on|Merge on) [a-z_]+" | sed 's/_[0-9]*$//')
  if [ "$shape" == "$1" ]; then echo "plan $1: $2"; else failures=$((failures + 1)); echo "PLAN '$shape', expected '$1': $2"; fi
}

items="CREATE TABLE {t} (id int PRIMARY KEY, val text NOT NULL, n int NOT NULL DEFAULT 0, code text UNIQUE);
INSERT INTO {t} (id, val, code) SELECT k, 'v' || k, 'c' || k FROM generate_series(1, 90) k;"
cards="CREATE TABLE {t} (id int PRIMARY KEY, email text NOT NULL, gone boolean NOT NULL DEFAULT false, slot int, n int NOT NULL DEFAULT 0);
CREATE UNIQUE INDEX {t}_email ON {t} (lower(email));
CREATE UNIQUE INDEX {t}_slot ON {t} (slot) WHERE NOT gone;
INSERT INTO {t} (id, email, slot) SELECT k, 'U' || k || '@x', k FROM generate_series(1, 90) k;"
groups="CREATE TABLE {t}_groups (id int PRIMARY KEY);
INSERT INTO {t}_groups SELECT generate_series(1, 5);"
shops="${groups}CREATE TABLE {t} (id int PRIMARY KEY, code text, note text, n int NOT NULL DEFAULT 0, group_id int REFERENCES {t}_groups, CONSTRAINT {t}_code UNIQUE (code));
CREATE UNIQUE INDEX {t}_note ON {t} (lower(note)) WHERE n < 100;
CREATE TABLE {t}_fired (n serial PRIMARY KEY, what text);
CREATE FUNCTION {t}_note() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN
  INSERT INTO {t}_fired (what) VALUES (concat_ws(' ', TG_WHEN, TG_OP, CASE WHEN TG_OP = 'UPDATE' THEN concat(OLD.id, OLD.note) END, concat(NEW.id, NEW.note)));
  RETURN NEW; END \$\$;
CREATE FUNCTION {t}_put(c text) RETURNS text LANGUAGE plpgsql AS \$\$ BEGIN
  INSERT INTO {t} (id, code, note) VALUES (950, c, 'inner') ON CONFLICT (code) DO UPDATE SET note = 'inner'; RETURN 'outer'; END \$\$;
INSERT INTO {t} (id, code, note, group_id) SELECT k, 's' || k, 'n' || k, CASE k WHEN 10 THEN 5 END FROM generate_series(1, 90) k;
CREATE TRIGGER before_row BEFORE INSERT OR UPDATE ON {t} FOR EACH ROW WHEN (NEW.n = 7) EXECUTE FUNCTION {t}_note();
CREATE TRIGGER after_row AFTER INSERT OR UPDATE ON {t} FOR EACH ROW WHEN (NEW.n = 7) EXECUTE FUNCTION {t}_note();"
rooms="CREATE TABLE {t} (id int PRIMARY KEY, during int4range, tag text, note text, n int NOT NULL DEFAULT 0, CONSTRAINT {t}_apart EXCLUDE USING gist (during WITH &&),
  CONSTRAINT {t}_tag EXCLUDE (lower(tag) WITH =) WHERE (n < 100));
CREATE TABLE {t}_fired (n serial PRIMARY KEY, what text);
CREATE FUNCTION {t}_note() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN
  IF TG_WHEN = 'BEFORE' AND NEW.note LIKE 'to %' THEN NEW.during := substr(NEW.note, 4)::int4range; END IF;
  INSERT INTO {t}_fired (what) VALUES (concat_ws(' ', TG_WHEN, TG_OP, NEW.id, NEW.during)); RETURN NEW; END \$\$;
INSERT INTO {t} (id, during, tag, note) SELECT k, int4range(k * 10, k * 10 + 5), 'T' || k, 'n' || k FROM generate_series(1, 90) k;
CREATE TRIGGER before_row BEFORE INSERT ON {t} FOR EACH ROW WHEN (NEW.note LIKE 'to %') EXECUTE FUNCTION {t}_note();
CREATE TRIGGER after_row AFTER INSERT ON {t} FOR EACH ROW WHEN (NEW.note LIKE 'to %') EXECUTE FUNCTION {t}_note();"
$P -c "CREATE EXTENSION pg_rowbranch" \
  -c "${items//\{t\}/items}" -c "${items//\{t\}/items_f}" -c "${items//\{t\}/items_m}" \
  -c "${cards//\{t\}/cards}" -c "${cards//\{t\}/cards_f}" -c "${cards//\{t\}/cards_m}" \
  -c "${shops//\{t\}/shops}" -c "${shops//\{t\}/shops_f}" -c "${shops//\{t\}/shops_m}" \
  -c "${rooms//\{t\}/rooms}" -c "${rooms//\{t\}/rooms_f}" -c "${rooms//\{t\}/rooms_m}" \
  -c "CREATE TABLE halls (id int PRIMARY KEY, during int4range, CONSTRAINT halls_apart EXCLUDE USING gist (during WITH &&))" \
  -c "INSERT INTO halls SELECT k, int4range(k * 10, k * 10 + 5) FROM generate_series(1, 20000) k" -c "SELECT rowbranch.enable('halls')" -c "ANALYZE halls" \
  -c "SELECT rowbranch.enable('items')" -c "SELECT rowbranch.enable('cards')" -c "SELECT rowbranch.enable('rooms_fired')" -c "SELECT rowbranch.enable('rooms')" \
  -c "SELECT rowbranch.enable('shops_groups')" -c "SELECT rowbranch.enable('shops_fired')" -c "SELECT rowbranch.enable('shops')" \
  -c "SELECT rowbranch.create_branch('f')" \
  -c "CREATE ROLE rb_codes" -c "GRANT SELECT (id, code), UPDATE (code) ON items, items_f, items_m TO rb_codes" \
  -c "CREATE ROLE rb_vals" -c "GRANT SELECT (id, val), UPDATE (val) ON items, items_f, items_m TO rb_vals" \
  -c "CREATE ROLE rb_few" -c "GRANT SELECT (id, code), INSERT (id, code), UPDATE (code) ON shops, shops_f, shops_m TO rb_few" \
  -c "GRANT SELECT (id, during), INSERT (id, during) ON rooms, rooms_f, rooms_m TO rb_few" >/dev/null
report main "tables enabled before the branch" "8" "$($P -c "SELECT count(*) FROM rowbranch.enabled")"
own="UPDATE {t} SET n = 1 WHERE id BETWEEN 11 AND 29 OR id BETWEEN 51 AND 69;"
run f "${own//\{t\}/items}" >/dev/null
run f "${own//\{t\}/cards}" >/dev/null
run f "${own//\{t\}/shops}" >/dev/null
run f "${own//\{t\}/rooms}" >/dev/null
run main "${own//\{t\}/items_f}" >/dev/null
run main "${own//\{t\}/cards_f}" >/dev/null
run main "${own//\{t\}/shops_f}" >/dev/null
run main "${own//\{t\}/rooms_f}" >/dev/null

compare "UPDATE {t} SET code = code || '+s' WHERE id IN (1, 11) RETURNING id, code, n;"
compare "UPDATE {t} SET code = code, val = val || '+s' WHERE id IN (2, 12) RETURNING *;"
compare "UPDATE {t} SET code = 'c4' WHERE id = 3 RETURNING id;"
compare "UPDATE {t} SET code = NULL WHERE id IN (5, 15) RETURNING id, code;"
compare "UPDATE {t} SET code = 'c5' WHERE id = 6 RETURNING id, code;"
compare "DELETE FROM {t} WHERE id = 7 RETURNING id;"
compare "UPDATE {t} SET code = 'c7' WHERE id = 17 RETURNING id, code;"
compare "UPDATE {t} SET code = 'none' WHERE val = 'none' RETURNING id;"
compare "UPDATE {t} AS x SET code = s.c FROM (VALUES (8, 'eight'), (18, 'eighteen')) s(k, c) WHERE x.id = s.k RETURNING x.id, x.code;"
compare "UPDATE {t} t SET id = s.k + 100, code = t.code || s.c FROM (VALUES (9, '+n'), (19, '+m')) s(k, c) WHERE t.id = s.k RETURNING t.id, t.code;"
compare "UPDATE {t} t SET id = t.id + 100 FROM (VALUES (10), (10), (20)) s(k) WHERE t.id = s.k RETURNING t.id, t.n;"
compare "UPDATE {t} t SET id = t.id + 100 FROM (VALUES (21, 'x')) s(k, c) WHERE t.id = s.k RETURNING t.id, s.c;"
compare "UPDATE {t} t SET id = t.id + 100 FROM {t} o WHERE o.id = 22 AND t.id = o.id + 1 RETURNING t.id, t.val;"
compare "UPDATE {t} t SET id = 25 FROM (VALUES (24)) s(k) WHERE t.id = s.k RETURNING t.id;"
compare "UPDATE {t} t SET id = s.k + 100, n = '7', val = s.v FROM (VALUES (89, 'x89')) s(k, v) WHERE t.id = s.k RETURNING t.id, t.n, t.val;"
compare "UPDATE {t} SET code = 'c36' WHERE id = 4 RETURNING id;"
compare "UPDATE {t} SET code = 'c37' WHERE id = 13 RETURNING id;"
compare "UPDATE {t} SET code = 'c16' WHERE id = 14 RETURNING id;"
compare "MERGE INTO {t} t USING (VALUES (16, 'c38')) s(k, c) ON t.id = s.k WHEN MATCHED THEN UPDATE SET code = s.c;"
compare "MERGE INTO {t} t USING (VALUES (16, 'merged16')) s(k, c) ON t.id = s.k WHEN MATCHED THEN UPDATE SET code = s.c RETURNING t.code;"
compare "UPDATE {t} SET code = CASE id WHEN 28 THEN 'c29' ELSE 'c28' END WHERE id IN (28, 29) RETURNING id;"
compare "SET ROLE rb_codes; UPDATE {t} SET code = code || '+r' WHERE id = 26 RETURNING id, code;"
compare "SET ROLE rb_vals; UPDATE {t} SET code = 'r' WHERE id = 27 RETURNING id;"
compare "SELECT id, val, n, code FROM {t} WHERE id < 30 OR id > 100 ORDER BY id;"

race items "UPDATE {t} SET n = n + 1 WHERE id = {k};" "UPDATE {t} SET code = code || '-b' WHERE id = {k} RETURNING code, n;" 1
race items "UPDATE {t} SET code = 'first{k}' WHERE id = {k};" "UPDATE {t} SET code = code || '-b' WHERE id = {k} RETURNING code;" 2
race items "UPDATE {t} SET code = 'moved{k}' WHERE id = {k};" "UPDATE {t} SET code = 'late{k}', n = n + 5 WHERE code = 'c{k}' RETURNING id;" 3
race items "DELETE FROM {t} WHERE id = {k};" "UPDATE {t} SET code = 'gone{k}' WHERE id = {k} RETURNING id;" 4
race items "UPDATE {t} SET id = id + 100 WHERE id = {k};" "UPDATE {t} SET code = 'x{k}' WHERE id = {k} RETURNING id;" 5
race items "UPDATE {t} SET n = n + 1 WHERE id = {k};" \
  "UPDATE {t} t SET id = t.id + 100 FROM (VALUES ({k})) v(k) WHERE t.id = v.k RETURNING t.id, t.n;" 6
race items "UPDATE {t} SET n = -1 WHERE id = {k};" \
  "UPDATE {t} t SET id = t.id + 100 FROM (VALUES ({k})) v(k) WHERE t.id = v.k AND t.n >= 0 RETURNING t.id;" 7
race items "UPDATE {t} SET val = val || '+A' WHERE id = {k};" \
  "UPDATE {t} t SET id = v.k + 200, val = t.val || v.s FROM (VALUES ({k}, '+B')) v(k, s) WHERE t.id = v.k RETURNING t.id, t.val;" 8
race items "DELETE FROM {t} WHERE id = {k};" \
  "UPDATE {t} t SET id = t.id + 100 FROM (VALUES ({k})) v(k) WHERE t.id = v.k RETURNING t.id;" 9
race items "UPDATE {t} SET n = n + 1 WHERE id = {k};" \
  "UPDATE {t} t SET code = t.code || v.s FROM (VALUES ({k}, '-v')) v(k, s) WHERE t.id = v.k RETURNING t.code, t.n;" 10
race cards "UPDATE {t} SET n = n + 1 WHERE id = {k};" "UPDATE {t} SET email = email || 'b' WHERE id = {k} RETURNING email, n;" 11
race cards "UPDATE {t} SET email = 'first{k}@x' WHERE id = {k};" "UPDATE {t} SET email = email || 'b' WHERE id = {k} RETURNING email;" 12
race cards "UPDATE {t} SET n = n + 1 WHERE id = {k};" "UPDATE {t} SET gone = true WHERE id = {k} RETURNING gone, n;" 13
race cards "UPDATE {t} SET gone = true WHERE id = {k};" "UPDATE {t} SET slot = slot + 1000 WHERE id = {k} AND NOT gone RETURNING slot;" 14

upsert "INSERT INTO {t} (id, code, note) VALUES (201, 's1', 'x') ON CONFLICT (code) DO NOTHING RETURNING id;"
upsert "INSERT INTO {t} (id, code, note) VALUES (201, 's11', 'x') ON CONFLICT ON CONSTRAINT {t}_code DO NOTHING RETURNING id;"
upsert "INSERT INTO {t} (id, code, note) VALUES (201, 's1', 'x'), (202, 's12', 'y'), (203, 'new203', 'z') ON CONFLICT (code) DO UPDATE SET note = {t}.note || excluded.note || excluded.id RETURNING id, old.note, new.note, n;"
upsert "INSERT INTO {t} (id, code, note) VALUES (2, 's3', 'x') ON CONFLICT (code) DO UPDATE SET note = 'given key held' RETURNING id;"
upsert "INSERT INTO {t} (id, code, note) VALUES (2, 'new2', 'x') ON CONFLICT (code) DO NOTHING RETURNING id;"
upsert "INSERT INTO {t} (id, code, note) VALUES (2, 'new2', 'x') ON CONFLICT (code) DO UPDATE SET n = 1 RETURNING id;"
upsert "INSERT INTO {t} (id, code, note) VALUES (4, 's4', 'x') ON CONFLICT (code) DO UPDATE SET note = excluded.note || 4 WHERE {t}.n > 5 RETURNING id;"
upsert "INSERT INTO {t} (id, code, note) VALUES (204, 'twice', 'a'), (205, 'twice', 'b') ON CONFLICT (code) DO NOTHING RETURNING id;"
upsert "INSERT INTO {t} (id, code, note) VALUES (206, 'both', 'c'), (206, 'both', 'd') ON CONFLICT (code) DO UPDATE SET n = 2;"
upsert "INSERT INTO {t} (id, code, note) VALUES (207, 'chain', 'e'), (3, 'chain', 'f') ON CONFLICT (code) DO NOTHING RETURNING id;"
upsert "INSERT INTO {t} (id, code, note) VALUES (208, 's5', 'E5') ON CONFLICT (code) DO UPDATE SET note = 'N6' RETURNING id;"
upsert "INSERT INTO {t} (id, code, note) VALUES (208, 'new208', 'N6') ON CONFLICT (lower(note)) WHERE n < 100 DO UPDATE SET code = excluded.code RETURNING id, code;"
upsert "INSERT INTO {t} (id, code, note, n) VALUES (209, 'new209', 'N6', 100) ON CONFLICT (lower(note)) WHERE n < 100 DO NOTHING RETURNING id;"
upsert "INSERT INTO {t} (id, code, note) VALUES (210, 's7', 'x') ON CONFLICT (code) DO UPDATE SET code = 's8' RETURNING id;"
upsert "DELETE FROM {t} WHERE id IN (5, 15, 16, 30) RETURNING id;"
upsert "INSERT INTO {t} (id, code, note) VALUES (5, 's5', 'back'), (15, 'new15', 'back15') ON CONFLICT (code) DO NOTHING RETURNING id, note;"
upsert "INSERT INTO {t} (id, code, note) VALUES (16, 's8', 'k') ON CONFLICT (code) DO UPDATE SET note = 'the deleted key stays deleted' RETURNING id;"
upsert "INSERT INTO {t} (id, code, note) VALUES (211, 'late', 'l'), (16, 'late', 'm') ON CONFLICT (code) DO NOTHING RETURNING id;"
upsert "SELECT id FROM {t} WHERE id = 16;"
upsert "INSERT INTO {t} (id, code, note, n) VALUES (30, 'new30', 'fired', 7) ON CONFLICT (code) DO UPDATE SET n = 7 RETURNING id, old.note;"
upsert "INSERT INTO {t} (id, code, note, n) VALUES (212, 's9', 'fired9', 7) ON CONFLICT (code) DO UPDATE SET n = 7, note = excluded.note RETURNING id, old.note;"
upsert "INSERT INTO {t} (id, code, note, n) VALUES (213, 's9', 'fired10', 7) ON CONFLICT (code) DO NOTHING RETURNING id;"
upsert "SELECT what FROM {t}_fired ORDER BY n;"
upsert "INSERT INTO {t} (id, code, note) VALUES (224, 's27', 'x'), (225, 's39', 'y') ON CONFLICT (code) DO UPDATE SET n = 7, note = {t}_put('s40') || {t}.id RETURNING id, note, n;"
upsert "SELECT what FROM {t}_fired ORDER BY n;"
upsert "DELETE FROM {t} WHERE id = 10; DELETE FROM {t}_groups WHERE id = 5;"
upsert "INSERT INTO {t} (id, code, group_id) VALUES (10, 's10', 5) ON CONFLICT (code) DO NOTHING RETURNING id;"
upsert "INSERT INTO {t} (id, code, group_id) VALUES (10, 's10', 4) ON CONFLICT (code) DO NOTHING RETURNING id;"
upsert "INSERT INTO {t} (id, code, group_id) VALUES (214, 's10', 5) ON CONFLICT (code) DO UPDATE SET group_id = excluded.group_id RETURNING id;"
upsert "SET ROLE rb_few; INSERT INTO {t} (id, code) VALUES (215, 's17'), (216, 'new216') ON CONFLICT (code) DO UPDATE SET code = excluded.code || 'r' RETURNING id, code;"
upsert "SET ROLE rb_few; INSERT INTO {t} (id, code) VALUES (217, 's18'), (218, 'new218') ON CONFLICT ON CONSTRAINT {t}_code DO NOTHING RETURNING id;"
upsert "SET ROLE rb_few; INSERT INTO {t} (id, code) VALUES (217, 's18') ON CONFLICT (code) DO UPDATE SET n = 5;"
upsert "SET ROLE rb_few; INSERT INTO {t} (id, code) VALUES (217, 's18') ON CONFLICT (code) DO NOTHING RETURNING note;"
upsert "WITH up AS (INSERT INTO {t} (id, code, note) VALUES (219, 's20', 'w'), (220, 'new220', 'w2') ON CONFLICT (code) DO UPDATE SET note = 'with' RETURNING id, note) SELECT * FROM up;"
for table in shops shops_f shops_m; do
  run main "CREATE VIEW ${table}_v AS SELECT id, code, note FROM $table; GRANT SELECT, INSERT, UPDATE ON ${table}_v TO rb_vals;" >/dev/null
done
upsert "SET ROLE rb_vals; INSERT INTO {t}_v (id, code, note) VALUES (226, 's38', 'x'), (227, 'new227', 'y') ON CONFLICT (code) DO UPDATE SET note = 'through a view' RETURNING id, note;"
upsert "SET ROLE rb_vals; INSERT INTO {t}_v (id, code, note) VALUES (228, 's38', 'x'), (229, 'new229', 'z') ON CONFLICT (code) DO NOTHING RETURNING id;"
upsert "INSERT INTO {t} (id, code, note) VALUES (221, 's24', 'x') ON CONFLICT (code) DO UPDATE SET note = excluded::text || {t}::text RETURNING note;"
upsert "INSERT INTO {t} (id, code, note) VALUES (221, 's32', 'x') ON CONFLICT (code) DO UPDATE SET note = ROW(excluded.*)::text || ROW({t}.*)::text RETURNING note;"
upsert "WITH a AS (INSERT INTO {t} (id, code, note) VALUES (222, 'new222', 'N36') ON CONFLICT (code) DO NOTHING RETURNING id),
  b AS (INSERT INTO {t} (id, code, note) VALUES (223, 'new223', 'x') ON CONFLICT (id) DO NOTHING RETURNING id) SELECT a.id, b.id FROM a, b;"
upsert "WITH a AS (INSERT INTO {t} (id, code, note) VALUES (222, 'new222', 'N36') ON CONFLICT (id) DO NOTHING RETURNING id),
  b AS (INSERT INTO {t} (id, code, note) VALUES (223, 'new223', 'x') ON CONFLICT (code) DO NOTHING RETURNING id) SELECT a.id, b.id FROM a, b;"
upsert "SELECT * FROM {t} ORDER BY id;"
run main "ALTER TABLE shops ENABLE ROW LEVEL SECURITY; CREATE POLICY p_read ON shops FOR SELECT USING (id < 40); CREATE POLICY p_put ON shops FOR INSERT WITH CHECK (id < 500);
  CREATE POLICY p_up ON shops FOR UPDATE USING (id NOT IN (22, 37)) WITH CHECK (code <> 'barred');" >/dev/null
for twin in shops_f shops_m; do
  run main "ALTER TABLE $twin ENABLE ROW LEVEL SECURITY; CREATE POLICY p_read ON $twin FOR SELECT USING (id < 40); CREATE POLICY p_put ON $twin FOR INSERT WITH CHECK (id < 500);
    CREATE POLICY p_up ON $twin FOR UPDATE USING (id NOT IN (22, 37)) WITH CHECK (code <> 'barred');" >/dev/null
done
upsert "SET ROLE rb_few; INSERT INTO {t} (id, code) VALUES (37, 's25') ON CONFLICT (code) DO UPDATE SET code = excluded.code || 'q' RETURNING id, code;"
upsert "SET ROLE rb_few; INSERT INTO {t} (id, code) VALUES (1, 's21'), (2, 's31') ON CONFLICT (code) DO UPDATE SET code = excluded.code || 'p' RETURNING id, code;"
upsert "SET ROLE rb_few; INSERT INTO {t} (id, code) VALUES (3, 's22') ON CONFLICT (code) DO UPDATE SET code = 'p';"
upsert "SET ROLE rb_few; INSERT INTO {t} (id, code) VALUES (3, 's41') ON CONFLICT (code) DO UPDATE SET code = 'p';"
upsert "SET ROLE rb_few; INSERT INTO {t} (id, code) VALUES (3, 's42') ON CONFLICT (code) DO NOTHING;"
upsert "SET ROLE rb_few; INSERT INTO {t} (id, code) VALUES (501, 's23') ON CONFLICT (code) DO NOTHING;"
upsert "SET ROLE rb_few; INSERT INTO {t} (id, code) VALUES (4, 's23') ON CONFLICT (code) DO UPDATE SET code = 'barred';"
upsert "SELECT * FROM {t} ORDER BY id;"
run main "ALTER TABLE shops DISABLE ROW LEVEL SECURITY; ALTER TABLE shops_f DISABLE ROW LEVEL SECURITY; ALTER TABLE shops_m DISABLE ROW LEVEL SECURITY;" >/dev/null

report f "a child forked before a deleted key was inserted again" "gone gone 31" \
  "$(run f "DELETE FROM shops WHERE id = 31; SELECT rowbranch.create_branch('g', 'f'); INSERT INTO shops (id, code) VALUES (31, 'again31') ON CONFLICT (code) DO NOTHING;" >/dev/null
     echo "$(run g "SELECT coalesce((SELECT 'here' FROM shops WHERE id = 31), 'gone')") $(run g "SELECT coalesce((SELECT 'here' FROM shops WHERE code = 'again31'), 'gone')") $(run f "SELECT id FROM shops WHERE code = 'again31'")")"
for call in "rowbranch.hold_row(s, true)" "rowbranch.hold_row(s, false)" "rowbranch.claim_key(s, '{1}')"; do
  report main "$call called directly" "ERROR:  42501" "$(run main "SELECT $call FROM shops s LIMIT 1")"
done

race shops "INSERT INTO {t} (id, code) VALUES ({k} + 100, 's{k}') ON CONFLICT (code) DO UPDATE SET code = 'moved{k}';" \
  "INSERT INTO {t} (id, code) VALUES ({k} + 200, 's{k}') ON CONFLICT (code) DO NOTHING RETURNING id;" 5
race shops "INSERT INTO {t} (id, code) VALUES ({k} + 100, 'r{k}');" \
  "INSERT INTO {t} (id, code, note) VALUES ({k} + 200, 'r{k}', 'second') ON CONFLICT ON CONSTRAINT {t}_code DO NOTHING RETURNING id;" 11
race shops "INSERT INTO {t} (id, code, note) VALUES ({k} + 100, 'r{k}', 'first{k}');" \
  "INSERT INTO {t} (id, code, note) VALUES ({k} + 200, 'r{k}', 'second') ON CONFLICT (code) DO UPDATE SET note = {t}.note || excluded.note RETURNING id, note;" 12
race shops "INSERT INTO {t} (id, code, note) VALUES ({k} + 100, 'r{k}', 'Same{k}');" \
  "INSERT INTO {t} (id, code, note) VALUES ({k} + 200, 'q{k}', 'sAME{k}') ON CONFLICT (lower(note)) WHERE n < 100 DO UPDATE SET code = excluded.code RETURNING id, code;" 13
race shops "SAVEPOINT a; INSERT INTO {t} (id, code) VALUES ({k} + 100, 'r{k}'); SELECT pg_sleep(1); ROLLBACK TO a;" \
  "INSERT INTO {t} (id, code, note) VALUES ({k} + 200, 'r{k}', 'second{k}') ON CONFLICT (code) DO NOTHING RETURNING id, note;" 14
race shops "DELETE FROM {t} WHERE id = {k};" "INSERT INTO {t} (id, code) VALUES ({k} + 200, 's{k}') ON CONFLICT (code) DO UPDATE SET n = 9 RETURNING id, n;" 15
race shops "DELETE FROM {t} WHERE id = {k};" "INSERT INTO {t} (id, code) VALUES ({k} + 200, 's{k}') ON CONFLICT (code) DO NOTHING RETURNING id;" 16
race shops "DELETE FROM {t} WHERE id = {k};" "INSERT INTO {t} (id, code) VALUES ({k}, 'k{k}') ON CONFLICT (code) DO UPDATE SET n = 9 RETURNING id, n;" 17
race shops "UPDATE {t} SET code = 'moved{k}' WHERE id = {k};" "INSERT INTO {t} (id, code) VALUES ({k} + 200, 's{k}') ON CONFLICT (code) DO UPDATE SET n = 9 RETURNING id, n;" 18
race shops "UPDATE {t} SET note = note || '+A' WHERE id = {k};" \
  "INSERT INTO {t} (id, code, note) VALUES ({k} + 200, 's{k}', 'B') ON CONFLICT (code) DO UPDATE SET note = {t}.note || '+' || excluded.note RETURNING id, note;" 19
race shops "UPDATE {t} SET code = 'moved{k}' WHERE id = {k};" "INSERT INTO {t} (id, code) VALUES ({k} + 200, 's{k}') ON CONFLICT (code) DO NOTHING RETURNING id;" 20

held() {
  $P -c "SET rowbranch.branch = '$1'" -c "BEGIN" -c "$2" -c "SELECT pg_sleep(1)" -c "COMMIT" >/dev/null 2>&1 &
  sleep 0.4
  run "$1" "SET lock_timeout = '300ms'; $3"
  wait
}
for case in "f 33" "f 52" "main 73"; do
  set -- $case
  report "$1" "DO NOTHING leaves the row that holds the value unlocked (key $2)" "3" \
    "$(held "$1" "INSERT INTO shops (id, code) VALUES (900, 's$2') ON CONFLICT (code) DO NOTHING;" "UPDATE shops SET n = 3 WHERE id = $2 RETURNING n;")"
done
for case in "f 34" "f 53" "main 74"; do
  set -- $case
  report "$1" "DO NOTHING does not wait for a row lock (key $2)" "" \
    "$(held "$1" "SELECT id FROM shops WHERE id = $2 FOR UPDATE;" "INSERT INTO shops (id, code) VALUES (901, 's$2') ON CONFLICT (code) DO NOTHING RETURNING id;")"
done
echo '\set code random(1, 12)
INSERT INTO shops (id, code, n) VALUES (nextval($$ids$$), $$many$$ || :code, 1) ON CONFLICT (code) DO UPDATE SET n = shops.n + 1;' > .burn/unique_races_many.sql
$P -c "CREATE SEQUENCE ids START 100000" >/dev/null
for branch in f main; do
  PGOPTIONS="-c rowbranch.branch=$branch" pgbench -n -h 127.0.0.1 -p "$PGPORT" -U postgres -c 8 -t 50 -f .burn/unique_races_many.sql postgres >/dev/null 2>.burn/unique_races_many.log
  report "$branch" "8 sessions, 50 upserts each of 12 codes" "12|400" "$(run "$branch" "SELECT count(*), sum(n) FROM shops WHERE code LIKE 'many%'")"
done

by="ON CONFLICT ON CONSTRAINT {t}_apart DO NOTHING"
apart "INSERT INTO {t} (id, during) VALUES (201, '[12,13)'), (202, '[2020,2030)'), (203, '[2025,2035)'), (204, '[2032,2033)'), (205, '[112,113)') $by RETURNING id, during;"
apart "INSERT INTO {t} (id, tag) VALUES (206, 't2'), (207, 'new'), (208, 'NEW') ON CONFLICT ON CONSTRAINT {t}_tag DO NOTHING RETURNING id, tag;"
apart "INSERT INTO {t} (id, tag, n) VALUES (209, 't2', 100), (210, 't12', 99) ON CONFLICT ON CONSTRAINT {t}_tag DO NOTHING RETURNING id, tag;"
apart "INSERT INTO {t} (id, during, tag) VALUES (211, '[2110,2111)', 't3') $by;"
apart "INSERT INTO {t} (id, during, tag) VALUES (211, '[12,13)', 't3') $by RETURNING id;"
apart "INSERT INTO {t} (id, during) VALUES (1, '[2120,2121)') $by;"
apart "INSERT INTO {t} (id, during) VALUES (1, '[22,23)') $by RETURNING id;"
apart "DELETE FROM {t} WHERE id IN (3, 13, 4, 16, 17) RETURNING id;"
apart "INSERT INTO {t} (id, during) VALUES (3, '[32,33)'), (13, '[130,135)'), (212, '[42,43)'), (4, '[43,44)') $by RETURNING id, during;"
apart "INSERT INTO {t} (id, during) VALUES (17, '[12,13)') $by RETURNING id;"
apart "INSERT INTO {t} (id, during) VALUES (213, '[2130,2131)'), (17, '[2130,2132)') $by RETURNING id;"
apart "SELECT id, during FROM {t} WHERE id < 5 OR id IN (13, 17, 212, 213) ORDER BY id;"
apart "INSERT INTO {t} (id, during, note) VALUES (214, '[2140,2141)', 'to [52,53)'), (215, '[62,63)', 'to [2150,2151)'), (216, '[2160,2161)', 'to [2150,2153)'), (16, '[2161,2162)', 'to [2162,2163)') $by RETURNING id, during;"
apart "SELECT what FROM {t}_fired ORDER BY n;"
apart "SET ROLE rb_few; INSERT INTO {t} (id, during) VALUES (217, '[72,73)'), (218, '[2180,2181)') $by RETURNING id, during;"
apart "SET ROLE rb_few; INSERT INTO {t} (id, during, note) VALUES (219, '[2190,2191)', 'x') $by;"
apart "SET ROLE rb_few; INSERT INTO {t} (id, during) VALUES (219, '[2190,2191)') $by RETURNING note;"
apart "WITH w AS (INSERT INTO {t} (id, during) VALUES (219, '[2190,2191)'), (220, '[73,74)') $by RETURNING id) SELECT * FROM w;"
apart "INSERT INTO {t} (id, during) VALUES (221, '[2210,2211)') ON CONFLICT ON CONSTRAINT {t}_apart DO UPDATE SET n = 1;"
apart "PREPARE p AS INSERT INTO {t} (id, tag) VALUES (\$1, \$2) ON CONFLICT ON CONSTRAINT {t}_tag DO NOTHING RETURNING id; EXECUTE p(222, 't8'); EXECUTE p(223, 'x223');
  BEGIN; ALTER TABLE {t} DROP CONSTRAINT {t}_tag; ALTER TABLE {t} ADD CONSTRAINT {t}_tag EXCLUDE (tag WITH =); EXECUTE p(224, 't8'); EXECUTE p(225, 'T8'); ROLLBACK;"
run main "ALTER TABLE rooms ENABLE ROW LEVEL SECURITY; CREATE POLICY p_read ON rooms FOR SELECT USING (id <> 9); CREATE POLICY p_put ON rooms FOR INSERT WITH CHECK (id < 500);" >/dev/null
for twin in rooms_f rooms_m; do
  run main "ALTER TABLE $twin ENABLE ROW LEVEL SECURITY; CREATE POLICY p_read ON $twin FOR SELECT USING (id <> 9); CREATE POLICY p_put ON $twin FOR INSERT WITH CHECK (id < 500);" >/dev/null
done
apart "SET ROLE rb_few; INSERT INTO {t} (id, during) VALUES (226, '[92,93)'), (227, '[2270,2271)') $by RETURNING id;"
apart "SET ROLE rb_few; INSERT INTO {t} (id, during) VALUES (501, '[92,93)') $by;"
apart "SET ROLE rb_few; INSERT INTO {t} (id, during) VALUES (9, '[2280,2281)') $by;"
apart "SELECT * FROM {t} ORDER BY id;"
run main "ALTER TABLE rooms DISABLE ROW LEVEL SECURITY; ALTER TABLE rooms_f DISABLE ROW LEVEL SECURITY; ALTER TABLE rooms_m DISABLE ROW LEVEL SECURITY;" >/dev/null

over="VALUES ({k} + 200, int4range({k} * 10, {k} * 10 + 1), 'second')"
race rooms "INSERT INTO {t} (id, during) VALUES ({k} + 100, int4range({k} * 10 + 5000, {k} * 10 + 5008));" \
  "INSERT INTO {t} (id, during) VALUES ({k} + 200, int4range({k} * 10 + 5005, {k} * 10 + 5006)), ({k}, int4range({k} * 10 + 5005, {k} * 10 + 5006)) $by RETURNING id;" 1
race rooms "INSERT INTO {t} (id, tag) VALUES ({k} + 100, 'Race{k}');" \
  "INSERT INTO {t} (id, tag, n) VALUES ({k} + 200, 'rACE{k}', 99) ON CONFLICT ON CONSTRAINT {t}_tag DO NOTHING RETURNING id;" 2
race rooms "SAVEPOINT a; INSERT INTO {t} (id, during) VALUES ({k} + 100, int4range({k} * 10 + 5000, {k} * 10 + 5008)); SELECT pg_sleep(1); ROLLBACK TO a;" \
  "INSERT INTO {t} (id, during) VALUES ({k} + 200, int4range({k} * 10 + 5005, {k} * 10 + 5006)) $by RETURNING id;" 3
race rooms "DELETE FROM {t} WHERE id = {k};" "INSERT INTO {t} (id, during, note) $over $by RETURNING id, note;" 4
race rooms "UPDATE {t} SET during = int4range({k} * 10 + 5000, {k} * 10 + 5008) WHERE id = {k};" "INSERT INTO {t} (id, during, note) $over $by RETURNING id, note;" 5
race rooms "UPDATE {t} SET n = 5 WHERE id = {k};" "INSERT INTO {t} (id, during, note) $over $by RETURNING id, note;" 6
race rooms "DELETE FROM {t} WHERE id = {k};" "INSERT INTO {t} (id, during, note) VALUES ({k}, int4range({k} * 10, {k} * 10 + 1), 'second') $by RETURNING id, note;" 7
race rooms "UPDATE {t} SET during = int4range({k} * 10 + 5000, {k} * 10 + 5008) WHERE id = {k};" \
  "INSERT INTO {t} (id, during) VALUES ({k} + 200, int4range({k} * 10 + 5005, {k} * 10 + 5006)), ({k} + 100, int4range({k} * 10 + 7000, {k} * 10 + 7001)) $by RETURNING id;" 8
for case in "f 33" "f 52" "main 73"; do
  set -- $case
  report "$1" "DO NOTHING leaves the row of an overlapping range unlocked (key $2)" "3" \
    "$(held "$1" "INSERT INTO rooms (id, during) VALUES (900, '[$2"2",$2"3")') ON CONFLICT ON CONSTRAINT rooms_apart DO NOTHING;" "UPDATE rooms SET n = 3 WHERE id = $2 RETURNING n;")"
done
echo '\set low random(1, 900)
INSERT INTO rooms (id, during) VALUES (nextval($$ids$$), int4range(:low + 8000, :low + 8007)) ON CONFLICT ON CONSTRAINT rooms_apart DO NOTHING;' > .burn/unique_races_ranges.sql
for branch in f main; do
  PGOPTIONS="-c rowbranch.branch=$branch" pgbench -n -h 127.0.0.1 -p "$PGPORT" -U postgres -c 8 -t 60 -f .burn/unique_races_ranges.sql postgres >/dev/null 2>.burn/unique_races_ranges.log
  report "$branch" "8 sessions, 60 inserts each of ranges that overlap" "0 t 0" \
    "$(grep -c ERROR .burn/unique_races_ranges.log) $(run "$branch" "SELECT count(*) > 50 FROM rooms WHERE lower(during) > 8000") $(run "$branch" "SELECT count(*) FROM rooms a JOIN rooms b ON a.id < b.id AND a.during && b.during")"
done
report main "no sequential scan of the stored rows for each given row" "0" \
  "$(run main "EXPLAIN INSERT INTO halls SELECT k, int4range(k * 10, k * 10 + 5) FROM generate_series(30000, 31000) k ON CONFLICT ON CONSTRAINT halls_apart DO NOTHING" | grep -c "Seq Scan on data")"

plan "Insert on data" "INSERT INTO rooms (id, during) VALUES (90, '[1,2)') ON CONFLICT ON CONSTRAINT rooms_apart DO NOTHING;"
plan "Insert on rooms" "INSERT INTO rooms (id, during) OVERRIDING USER VALUE VALUES (90, '[1,2)') ON CONFLICT ON CONSTRAINT rooms_apart DO NOTHING;"
plan "Insert on data" "INSERT INTO shops (id, code) VALUES (90, 's1') ON CONFLICT (code) DO NOTHING;"
plan "Insert on data" "INSERT INTO shops (id, code) VALUES (90, 's1') ON CONFLICT (lower(note)) WHERE n < 100 DO UPDATE SET n = 2;"
plan "Merge on shops" "INSERT INTO shops (id, code) VALUES (90, 's1') ON CONFLICT (code) DO UPDATE SET id = 91;"
plan "Insert on data" "UPDATE items SET code = code WHERE id = 90;"
plan "Insert on data" "MERGE INTO items t USING (VALUES (90)) s(k) ON t.id = s.k WHEN MATCHED THEN UPDATE SET code = 'm';"
plan "Insert on items" "UPDATE items t SET id = t.id + 100 FROM (VALUES (90)) s(k) WHERE t.id = s.k RETURNING t.id;"
plan "Update on items" "UPDATE items t SET id = t.id + 100 FROM (VALUES (90)) s(k) WHERE t.id = s.k RETURNING s.k;"

echo "differences: $failures"
pg_ctl -D $D -m fast stop >/dev/null
[ "$failures" -eq 0 ]
