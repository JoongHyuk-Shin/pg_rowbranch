#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/../../.."
make -s install >/dev/null
D=.burn/returning_shapes
pg_ctl -D $D -m immediate stop >/dev/null 2>&1
rm -rf $D
initdb -D $D -A trust -U postgres --no-sync >/dev/null
printf "port = %s\nunix_socket_directories = ''\nlisten_addresses = '127.0.0.1'\n" "$PGPORT" >> $D/postgresql.conf
cat rowbranch.conf >> $D/postgresql.conf
pg_ctl -D $D -l $D.log -w start >/dev/null
P="psql -X -q -A -t -h 127.0.0.1 -p $PGPORT -U postgres -d postgres"
run() { $P -c "SET rowbranch.branch = '$1'" -c "\set VERBOSITY sqlstate" -c "$2" 2>&1 | sed 's/items_[fm]/items/g' | sort; }
failures=0
compare() {
  local sql=$1 plain enabled
  for pair in "f items_f" "main items_m"; do
    set -- $pair
    plain=$(run main "${sql//\{t\}/$2}")
    enabled=$(run "$1" "${sql//\{t\}/items}")
    if [ "$plain" == "$enabled" ]; then
      echo "same on $1: $sql"
    else
      failures=$((failures + 1))
      echo "DIFF on $1: $sql"
      echo "  plain:   $(echo "$plain" | tr '\n' ' ')"
      echo "  enabled: $(echo "$enabled" | tr '\n' ' ')"
    fi
  done
}

setup="CREATE SEQUENCE {t}_s;
CREATE TABLE {t} (id int PRIMARY KEY, val text NOT NULL, n int DEFAULT 7, note text, s bigint DEFAULT nextval('{t}_s'));
INSERT INTO {t} SELECT k, 'v' || k, k, NULL FROM generate_series(1, 22) k;"
$P -c "CREATE EXTENSION pg_rowbranch" -c "${setup//\{t\}/items}" -c "${setup//\{t\}/items_f}" -c "${setup//\{t\}/items_m}" \
  -c "SELECT rowbranch.enable('items')" -c "SELECT rowbranch.create_branch('f')" \
  -c "CREATE ROLE rb_cols" -c "GRANT SELECT (id, val), UPDATE (val) ON items, items_f, items_m TO rb_cols" >/dev/null
own="UPDATE {t} SET val = 'own' || id WHERE id BETWEEN 11 AND 20; DELETE FROM {t} WHERE id = 19;"
run f "${own//\{t\}/items}" >/dev/null
run main "${own//\{t\}/items_f}" >/dev/null

compare "UPDATE {t} SET (val, n) = (val || '!', n * 2) WHERE id IN (1, 11) RETURNING *;"
for t in items items_f items_m; do run main "ALTER TABLE $t ALTER COLUMN n SET DEFAULT 42;" >/dev/null; done
compare "UPDATE {t} SET n = DEFAULT, note = DEFAULT WHERE id IN (2, 12) RETURNING id, n, note;"
compare "UPDATE {t} SET val = val || '?' WHERE id IN (3, 13) RETURNING id, old.val, new.val, old.n, old.val || '>' || new.val;"
compare "UPDATE {t} AS x SET val = 'q' WHERE x.id IN (4, 14) RETURNING x.*, old.*, new.*;"
compare "DELETE FROM {t} WHERE id IN (5, 15) RETURNING old.*, new.val, *;"
compare "DELETE FROM {t} AS d WHERE d.id IN (6, 16) RETURNING d.*, old.val, new.id IS NULL;"
compare "UPDATE {t} SET val = val || '#' WHERE id BETWEEN 7 AND 10 OR id BETWEEN 17 AND 20 RETURNING id, old.val, new.val;"
compare "UPDATE {t} SET (val) = ROW('r' || id) WHERE id IN (1, 11) RETURNING old.val, new.val;"
compare "PREPARE p AS UPDATE {t} SET (val, n) = (\$1, DEFAULT) WHERE id = \$2 RETURNING old.val, new.val, n; EXECUTE p('pp', 2); EXECUTE p('pq', 12); DEALLOCATE p;"
compare "UPDATE {t} SET (val, n) = (DEFAULT, 1) WHERE id = 3;"
compare "UPDATE {t} SET val = 'w' WHERE id = 99 RETURNING old.val;"
compare "UPDATE {t} SET val = val || 'W' WHERE id IN (4, 14) RETURNING {t}, old, new;"
compare "SET SESSION AUTHORIZATION rb_cols; UPDATE {t} SET val = 'p' WHERE id IN (8, 18) RETURNING old.val, new.val;"
compare "SET SESSION AUTHORIZATION rb_cols; UPDATE {t} SET val = 'p2' WHERE id = 8 RETURNING *;"
compare "SET SESSION AUTHORIZATION rb_cols; UPDATE {t} SET val = 'p3' WHERE id = 8 RETURNING old.n;"
compare "SELECT * FROM {t} ORDER BY id;"
draws() {
  local got before after drawn
  got=$($P -c "SET rowbranch.branch = '$1'" -c "SELECT nextval('items_s')" -c "UPDATE items SET s = DEFAULT WHERE id = $2 RETURNING s" \
    -c "SELECT nextval('items_s')" | tr '\n' ' ')
  read -r before drawn after <<< "$got"
  if [ $((drawn - before)) -eq 1 ] && [ $((after - drawn)) -eq 1 ]; then echo "one draw on $1, key $2: $got"
  else failures=$((failures + 1)); echo "DRAWS on $1, key $2 (expected three consecutive values): $got"; fi
}
draws f 21
draws f 11
draws main 21
plan() {
  local shape
  shape=$(run f "EXPLAIN (COSTS OFF) $2" | grep -o -m 1 -E "^(Insert on|Update on|Delete on) [a-z_]+" | sed 's/_[0-9]*$//')
  if [ "$shape" == "$1" ]; then echo "plan $1: $2"; else failures=$((failures + 1)); echo "PLAN '$shape', expected '$1': $2"; fi
}
plan "Insert on data" "UPDATE items SET (val, n) = (val, n) WHERE id = 1 RETURNING *"
plan "Insert on data" "UPDATE items SET n = DEFAULT WHERE id = 1"
plan "Insert on data" "UPDATE items x SET val = 'a' WHERE id = 1 RETURNING x.*, old.*, new.*, old.val || new.val"
plan "Insert on data" "DELETE FROM items d WHERE id = 1 RETURNING d.*, old.*, new.val"
plan "Insert on data" "UPDATE items SET (val, n) = (SELECT 'a', 1) WHERE id = 1"
plan "Update on items" "UPDATE items SET val = 'a' WHERE id = 1 RETURNING old"
plan "Update on items" "UPDATE items SET val = 'a' WHERE id = 1 RETURNING WITH (OLD AS o) o.val"
plan "Update on items" "UPDATE items AS old SET val = 'a' WHERE id = 1 RETURNING old.val"
echo "differences: $failures"
pg_ctl -D $D -m fast stop >/dev/null
[ "$failures" -eq 0 ]
