#!/bin/bash
set -euo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -c "DROP DATABASE IF EXISTS rb_dump_source" -c "DROP DATABASE IF EXISTS rb_dump_copy" \
  -c "CREATE DATABASE rb_dump_source" -c "CREATE DATABASE rb_dump_copy"
q() { psql -X -q -At -v ON_ERROR_STOP=1 "$@"; }
expect() {
  if [ "$2" != "$3" ]; then echo "FAIL $1: expected [$3], got [$2]"; exit 1; fi
  echo "PASS $1"
}
q -d rb_dump_source -c "CREATE EXTENSION pg_rowbranch" -c "CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL)" \
  -c "INSERT INTO items VALUES (1, 'a'), (2, 'b'), (3, 'c')" -c "SELECT rowbranch.enable('items')" \
  -c "SELECT rowbranch.create_branch('f')" >/dev/null
q -d rb_dump_source -c "SET rowbranch.branch = 'f'" -c "UPDATE items SET val = 'B' WHERE id = 2" \
  -c "DELETE FROM items WHERE id = 3" -c "INSERT INTO items VALUES (4, 'd')"
pg_dump -d rb_dump_source | q -d rb_dump_copy -f - >/dev/null

expect "diff of f in the restored database" \
  "$(q -d rb_dump_copy -c "SELECT string_agg(concat_ws(' ', tbl, pk, op, old_row, new_row), ' | ' ORDER BY pk::text) FROM rowbranch.diff('f')")" \
  'items {"id": 2} update {"id": 2, "val": "b"} {"id": 2, "val": "B"} | items {"id": 3} delete {"id": 3, "val": "c"} | items {"id": 4} insert {"id": 4, "val": "d"}'

rows() { q -d rb_dump_copy -c "SET rowbranch.branch = '$1'" -c "SELECT string_agg(id || '=' || val, ' ' ORDER BY id) FROM items"; }
q -d rb_dump_source -c "SELECT rowbranch.create_branch('g', 'f')" -c "SELECT rowbranch.merge('f')" \
  -c "SET rowbranch.branch = 'f'" -c "UPDATE items SET val = 'F' WHERE id = 1" >/dev/null
psql -X -q -c "DROP DATABASE rb_dump_copy" -c "CREATE DATABASE rb_dump_copy"
pg_dump -d rb_dump_source | q -d rb_dump_copy -f - >/dev/null
expect "a child of a merged branch in the restored database" "$(rows g)" "1=a 2=B 4=d"
expect "merge in the restored database" "$(q -d rb_dump_copy -c "SELECT rowbranch.merge('f')") | main: $(rows main)" \
  "1 | main: 1=F 2=B 4=d"
expect "ON CONFLICT ON CONSTRAINT in the restored database" \
  "$(q -d rb_dump_copy -c "INSERT INTO items VALUES (2, 'x') ON CONFLICT ON CONSTRAINT items_pkey DO UPDATE SET val = items.val || '+c' RETURNING id, val")" \
  "2|B+c"

psql -X -q -c "DROP DATABASE IF EXISTS rb_dump_switch" -c "DROP DATABASE IF EXISTS rb_dump_switch_copy" \
  -c "CREATE DATABASE rb_dump_switch" -c "CREATE DATABASE rb_dump_switch_copy"
q -d rb_dump_switch -c "CREATE EXTENSION pg_rowbranch" \
  -c "CREATE FUNCTION mark() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN NEW.val := NEW.val || '+' || TG_NAME; RETURN NEW; END \$\$" \
  -c "CREATE TABLE owners (id int PRIMARY KEY)" -c "INSERT INTO owners VALUES (1), (2)" \
  -c "CREATE TABLE pets (id int PRIMARY KEY, owner int REFERENCES owners, val text)" -c "INSERT INTO pets VALUES (1, 1, 'a'), (4, 2, 'd')" \
  -c "CREATE TABLE logs (id int PRIMARY KEY, val text)" \
  -c "SELECT rowbranch.enable(t) FROM unnest(ARRAY['owners', 'pets', 'logs']::regclass[]) t" \
  -c "CREATE TRIGGER pet_mark BEFORE INSERT ON pets FOR EACH ROW EXECUTE FUNCTION mark()" \
  -c "CREATE TRIGGER log_mark BEFORE INSERT ON logs FOR EACH ROW EXECUTE FUNCTION mark()" \
  -c "ALTER TABLE pets DISABLE TRIGGER ALL" -c "ALTER TABLE owners DISABLE TRIGGER ALL" \
  -c "ALTER TABLE logs ENABLE ALWAYS TRIGGER log_mark" -c "ALTER TRIGGER log_mark ON logs RENAME TO log_renamed" \
  -c "SELECT rowbranch.create_branch('f')" >/dev/null
pg_dump -d rb_dump_switch | q -d rb_dump_switch_copy -f - >/dev/null
switched() {
  q -d "$1" -c "SET rowbranch.branch = 'f'" -c "INSERT INTO pets VALUES (2, 9, 'b') RETURNING val" -c "DELETE FROM owners WHERE id = 1 RETURNING id" \
    -c "INSERT INTO logs VALUES (1, 'x') RETURNING val" -c "ALTER TABLE pets ADD COLUMN extra int" -c "ALTER TABLE owners ADD COLUMN extra int" \
    -c "INSERT INTO pets VALUES (3, 8, 'c') RETURNING val" -c "DELETE FROM owners WHERE id = 2 RETURNING id" 2>&1
}
expect "DISABLE TRIGGER ALL, ENABLE ALWAYS TRIGGER and a renamed trigger in the restored database, also after ADD COLUMN" \
  "$(switched rb_dump_switch_copy)" "b
1
x+log_renamed
c
2"
expect "the same writes in the dumped database" "$(switched rb_dump_switch)" "b
1
x+log_renamed
c
2"

psql -X -q -c "DROP DATABASE IF EXISTS rb_dump_defer" -c "DROP DATABASE IF EXISTS rb_dump_defer_copy" \
  -c "CREATE DATABASE rb_dump_defer" -c "CREATE DATABASE rb_dump_defer_copy"
q -d rb_dump_defer -c "CREATE EXTENSION pg_rowbranch" -c "CREATE TABLE seats (id int PRIMARY KEY, a int, b int)" \
  -c "INSERT INTO seats VALUES (1, 1, 1), (2, 2, 2)" -c "SELECT rowbranch.enable('seats')" \
  -c "ALTER TABLE seats ADD CONSTRAINT seats_a_key UNIQUE (a) DEFERRABLE INITIALLY DEFERRED" \
  -c "ALTER TABLE seats ADD CONSTRAINT seats_b_key UNIQUE (b) DEFERRABLE" -c "SELECT rowbranch.create_branch('f')" \
  -c "CREATE TABLE rooms (id int PRIMARY KEY, r int4range, CONSTRAINT rooms_apart EXCLUDE USING gist (r WITH &&) DEFERRABLE INITIALLY DEFERRED)" \
  -c "INSERT INTO rooms VALUES (1, '[0,10)'), (2, '[10,20)')" \
  -c "CREATE TABLE halls (id int PRIMARY KEY, r int4range, CONSTRAINT halls_apart EXCLUDE USING gist (r WITH &&))" -c "INSERT INTO halls VALUES (1, '[0,10)')" >/dev/null
q -d rb_dump_defer -c "SELECT rowbranch.drop_branch('f')" -c "SELECT rowbranch.enable(t) FROM unnest(ARRAY['rooms', 'halls']::regclass[]) t" \
  -c "SELECT rowbranch.create_branch('f')" >/dev/null
pg_dump -d rb_dump_defer | q -d rb_dump_defer_copy -f - >/dev/null
on_f() { local db=$1; shift; q -d "$db" -v VERBOSITY=sqlstate -c "SET rowbranch.branch = 'f'" "$@" 2>&1 | paste -sd ' '; }
deferrable() {
  on_f "$1" -c "BEGIN" -c "INSERT INTO seats VALUES (3, 1, 3) RETURNING id" -c "COMMIT"
  on_f "$1" -c "BEGIN" -c "INSERT INTO seats VALUES (4, 2, 4) RETURNING id" -c "SET CONSTRAINTS seats_a_key IMMEDIATE"
  on_f "$1" -c "BEGIN" -c "INSERT INTO seats VALUES (5, 5, 1) RETURNING id" -c "COMMIT"
  on_f "$1" -c "SELECT string_agg(id::text, ' ' ORDER BY id) FROM seats"
}
expect "DEFERRABLE unique constraints added after enable() in the restored database: at COMMIT, at SET CONSTRAINTS, at the statement" \
  "$(deferrable rb_dump_defer_copy)" "3 ERROR:  23505
4 ERROR:  23505
ERROR:  23505
1 2"
expect "the same statements in the dumped database" "$(deferrable rb_dump_defer)" "3 ERROR:  23505
4 ERROR:  23505
ERROR:  23505
1 2"

apart() {
  on_f "$1" -c "BEGIN" -c "INSERT INTO rooms VALUES (3, '[2,3)') RETURNING id" -c "COMMIT"
  on_f "$1" -c "BEGIN" -c "INSERT INTO rooms VALUES (4, '[12,13)') RETURNING id" -c "SET CONSTRAINTS rooms_apart IMMEDIATE"
  on_f "$1" -c "BEGIN" -c "SET CONSTRAINTS ALL IMMEDIATE" -c "SET CONSTRAINTS rooms_apart DEFERRED" -c "UPDATE rooms SET r = '[10,20)' WHERE id = 1 RETURNING id" \
    -c "UPDATE rooms SET r = '[0,10)' WHERE id = 2" -c "COMMIT" -c "BEGIN" -c "SET CONSTRAINTS ALL IMMEDIATE" -c "SET CONSTRAINTS rooms_apart DEFERRED" \
    -c "UPDATE rooms SET r = '[0,10)' WHERE id = 1 RETURNING id" -c "UPDATE rooms SET r = '[10,20)' WHERE id = 2" -c "COMMIT"
}
expected="3 ERROR:  23P01
4 ERROR:  23P01
1 1"
expect "a DEFERRABLE exclusion constraint in the restored database: at COMMIT, at SET CONSTRAINTS, deferred by name after ALL IMMEDIATE" "$(apart rb_dump_defer_copy)" "$expected"
expect "the same statements in the dumped database" "$(apart rb_dump_defer)" "$expected"
psql -X -q -c "DROP DATABASE IF EXISTS rb_dump_defer_late" -c "CREATE DATABASE rb_dump_defer_late"
late=$(mktemp -d)
pg_dump -Fc -d rb_dump_defer -f "$late/dump"
pg_restore -l "$late/dump" | awk '/ CONSTRAINT rowbranch .* (rooms|halls)_apart /{held = held $0 "\n"; next} {print} END {printf "%s", held}' > "$late/list"
pg_restore -L "$late/list" -d rb_dump_defer_late "$late/dump"
expect "the same statements in a database where the constraint was restored after the table's triggers" "$(apart rb_dump_defer_late)" "$expected"
named() { on_f "$1" -c "INSERT INTO halls VALUES (2, '[2,3)'), (3, '[20,30)'), (4, '[25,26)') ON CONFLICT ON CONSTRAINT halls_apart DO NOTHING RETURNING id"; }
expect "ON CONFLICT ON CONSTRAINT of an exclusion constraint in the restored database" "$(named rb_dump_defer_copy)" "3"
expect "the same statement in a database where the constraint was restored after the table's triggers" "$(named rb_dump_defer_late)" "3"

all_three() { deferrable "$1"; apart "$1"; named "$1"; }
all_expected="3 ERROR:  23505
4 ERROR:  23505
ERROR:  23505
1 2
$expected
3"
restored_last() {
  psql -X -q -c "DROP DATABASE IF EXISTS rb_dump_defer_late" -c "CREATE DATABASE rb_dump_defer_late"
  pg_restore -l "$late/dump" | awk -v last="$1" '$0 ~ last {held = held $0 "\n"; next} {print} END {printf "%s", held}' > "$late/list"
  PGOPTIONS=${2:-} pg_restore --exit-on-error -L "$late/list" -d rb_dump_defer_late "$late/dump"
  all_three rb_dump_defer_late
}
expect "the statements in a database where the indexes of deferrable unique constraints were restored after the triggers" "$(restored_last ' INDEX rowbranch seats_')" "$all_expected"
for table in branch_list enabled index_names foreign_keys; do
  expect "the statements in a database where the rows of rowbranch.$table were restored after everything else" "$(restored_last " TABLE DATA rowbranch $table ")" "$all_expected"
done
expect "the rows of rowbranch.enabled restored last by a session that fires replica triggers only" \
  "$(restored_last ' TABLE DATA rowbranch enabled ' '-c session_replication_role=replica')" "$all_expected"
for run in 1 2 3 4 5 6; do
  psql -X -q -c "DROP DATABASE IF EXISTS rb_dump_defer_jobs" -c "CREATE DATABASE rb_dump_defer_jobs"
  pg_restore --exit-on-error -j 6 -d rb_dump_defer_jobs "$late/dump"
  expect "the statements in a database restored by six jobs, run $run" "$(all_three rb_dump_defer_jobs)" "$all_expected"
done
