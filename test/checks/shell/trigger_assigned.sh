#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_trigger_assigned" -c "CREATE DATABASE rb_trigger_assigned"
export PGDATABASE=rb_trigger_assigned
q() { psql -X -q -At "$@" 2>&1; }
on() { local branch=$1; shift; q -c "SET rowbranch.branch = '$branch'" "$@"; }
code() { on "$@" -v VERBOSITY=sqlstate | grep -o 'ERROR: *[0-9A-Z]\{5\}' | grep -o '[0-9A-Z]\{5\}$' | tail -1; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }
setup() { local said; said=$(q -v ON_ERROR_STOP=1 "$@") || { echo "FAIL setup: $said"; exit 1; }; }

setup -c "CREATE EXTENSION pg_rowbranch" \
  -c "CREATE FUNCTION assign() RETURNS trigger LANGUAGE plpgsql AS \$\$ DECLARE m text[] := regexp_match(NEW.note, '^(\w+)=(.*)$'); BEGIN IF m IS NOT NULL THEN NEW := jsonb_populate_record(NEW, jsonb_build_object(m[1], m[2])); END IF; RETURN NEW; END \$\$" \
  -c "CREATE TABLE shop (id int PRIMARY KEY, note text)" -c "INSERT INTO shop SELECT k FROM generate_series(1, 9) k" \
  -c "CREATE TABLE stock (id int PRIMARY KEY)" -c "INSERT INTO stock SELECT generate_series(1, 9)" \
  -c "CREATE TABLE kids (id int PRIMARY KEY, pid int REFERENCES shop, src int, late int REFERENCES shop DEFERRABLE INITIALLY DEFERRED, n int, note text, gen int GENERATED ALWAYS AS (src + 0) STORED REFERENCES shop)" \
  -c "INSERT INTO kids (id, pid, src, late) SELECT k, k, k, k FROM generate_series(1, 6) k" \
  -c "CREATE TABLE slots (id int PRIMARY KEY, during int4range, a int, b int, active bool, at circle, note text, g int4range GENERATED ALWAYS AS (int4range(a, b)) STORED, EXCLUDE USING gist (during WITH &&) WHERE (active), EXCLUDE USING gist (g WITH &&), EXCLUDE USING gist ((circle(center(at), 1)) WITH &&))" \
  -c "INSERT INTO slots (id, during, a, b, active, at) SELECT k, int4range(k * 10, k * 10 + 5), k * 10, k * 10 + 5, k < 6, circle(point(k * 10, 0), 1) FROM generate_series(1, 6) k" \
  -c "CREATE TABLE later (id int PRIMARY KEY, during int4range, note text, EXCLUDE USING gist (during WITH &&) DEFERRABLE)" \
  -c "INSERT INTO later (id, during) SELECT k, int4range(k * 10, k * 10 + 5) FROM generate_series(1, 6) k" \
  -c "CREATE TABLE broken (id int PRIMARY KEY, pid int REFERENCES shop, was int, note text)" \
  -c "INSERT INTO broken (id, pid, was) SELECT k, k, 500 + k FROM generate_series(1, 9) k" \
  -c "CREATE TABLE broken_late (LIKE broken INCLUDING ALL, FOREIGN KEY (pid) REFERENCES shop)" -c "INSERT INTO broken_late SELECT * FROM broken" \
  -c "CREATE TABLE broken_plain (LIKE broken INCLUDING ALL, FOREIGN KEY (pid) REFERENCES shop)" -c "INSERT INTO broken_plain SELECT * FROM broken" \
  -c "ALTER TABLE broken ADD FOREIGN KEY (was) REFERENCES shop NOT VALID" \
  -c "ALTER TABLE broken_late ADD FOREIGN KEY (was) REFERENCES shop DEFERRABLE INITIALLY DEFERRED NOT VALID" \
  -c "ALTER TABLE broken_plain ADD FOREIGN KEY (was) REFERENCES stock NOT VALID"
for t in kids slots later broken broken_late broken_plain; do
  setup -c "CREATE TRIGGER assign BEFORE INSERT OR UPDATE ON $t FOR EACH ROW EXECUTE FUNCTION assign()"
done
setup -c "SELECT rowbranch.enable(t) FROM unnest(ARRAY['shop', 'kids', 'slots', 'later', 'broken', 'broken_late', 'broken_plain']::regclass[]) t" \
  -c "SELECT rowbranch.create_branch('f')"
check "enabled tables" "$(q -c "SELECT count(*) FROM rowbranch.enabled")" "7"

for branch in main f; do
  check "a missing reference on $branch" "$(code $branch -c "UPDATE kids SET note = 'pid=99' WHERE id = 1")" "23503"
  check "the source of a generated reference on $branch" "$(code $branch -c "UPDATE kids SET note = 'src=99' WHERE id = 1")" "23503"
  check "a deferred reference on $branch" "$(on $branch -c "BEGIN" -c "UPDATE kids SET note = 'late=99' WHERE id = 1" -c "SELECT late FROM kids WHERE id = 1" -c "COMMIT" | grep -o '^99$\|Key (late)=(99)')" $'99\nKey (late)=(99)'
  check "one row of two on $branch" "$(code $branch -c "UPDATE kids SET note = CASE id WHEN 2 THEN 'pid=99' ELSE 'x' END WHERE id IN (2, 3)")" "23503"
  check "references that exist on $branch" "$(on $branch -c "UPDATE kids SET note = CASE id WHEN 1 THEN 'pid=7' WHEN 2 THEN 'src=8' ELSE 'late=9' END WHERE id < 4 RETURNING id, pid, gen, late")" $'1|7|1|1\n2|2|8|2\n3|3|3|9'
  check "a row of the branch's own on $branch" "$(code $branch -c "UPDATE kids SET note = 'pid=99' WHERE id = 1")" "23503"
  check "a range within the WHERE on $branch" "$(code $branch -c "UPDATE slots SET note = 'during=[22,23)' WHERE id = 3")" "23P01"
  check "a column of the WHERE on $branch" "$(code $branch -c "BEGIN" -c "UPDATE slots SET note = 'during=[22,23)' WHERE id = 6" -c "UPDATE slots SET note = 'active=true' WHERE id = 6")" "23P01"
  check "the source of a generated range on $branch" "$(code $branch -c "UPDATE slots SET note = 'b=21' WHERE id = 1")" "23P01"
  check "a column an element's expression reads on $branch" "$(code $branch -c "UPDATE slots SET note = 'at=<(21,0),1>' WHERE id = 3")" "23P01"
  check "a deferrable constraint on $branch" "$(code $branch -c "UPDATE later SET note = 'during=[22,23)' WHERE id = 3")" "23P01"
  check "ranges that are free on $branch" "$(on $branch -c "UPDATE slots SET note = 'during=[300,301)' WHERE id = 3 RETURNING during" -c "UPDATE later SET note = 'during=[300,301)' WHERE id = 3 RETURNING during")" $'[300,301)\n[300,301)'
  check "a trigger that assigns no such column leaves the statement unchecked on $branch" "$(on $branch -c "BEGIN" -c "UPDATE kids SET note = 'n=5' WHERE id = 4" -c "SELECT n, coalesce(current_setting('rowbranch.checked_' || data_rel::oid, true), '') FROM kids, rowbranch.enabled WHERE id = 4 AND user_rel = 'kids'::regclass")" "5|"
done

for t in broken broken_late broken_plain; do
  check "$t: a broken reference of an inherited row that the trigger leaves" "$(on f -c "UPDATE $t SET note = CASE id WHEN 1 THEN 'pid=2' ELSE 'x' END WHERE id < 3 RETURNING id, pid, was")" $'1|2|501\n2|2|502'
  check "$t: the same through an upsert" "$(on f -c "INSERT INTO $t (id) VALUES (3) ON CONFLICT (id) DO UPDATE SET note = 'x' RETURNING was")" "503"
  check "$t: a new broken reference beside it" "$(code f -c "UPDATE $t SET note = CASE id WHEN 4 THEN 'was=600' ELSE 'pid=2' END WHERE id IN (4, 5)")" "23503"
  check "$t: an inserted broken reference" "$(code f -c "INSERT INTO $t (id, was) VALUES (20, 520)")" "23503"
  on f -c "DELETE FROM $t WHERE id = 6" >/dev/null
done
setup -c "SELECT rowbranch.create_branch('g', 'f')"
for t in broken broken_late broken_plain; do
  check "$t: a row its parent deleted comes back broken" "$(code g -c "INSERT INTO $t (id, was) VALUES (6, 506) ON CONFLICT (id) DO NOTHING")" "23503"
done

psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_trigger_assigned_key" -c "CREATE DATABASE rb_trigger_assigned_key"
export PGDATABASE=rb_trigger_assigned_key
setup -c "CREATE EXTENSION pg_rowbranch" \
  -c "CREATE FUNCTION assign() RETURNS trigger LANGUAGE plpgsql AS \$\$ DECLARE m text[] := regexp_match(NEW.note, '^(\w+)=(.*)$'); BEGIN IF m IS NOT NULL THEN NEW := jsonb_populate_record(NEW, jsonb_build_object(m[1], m[2])); END IF; RETURN NEW; END \$\$" \
  -c "CREATE TABLE keyed (id int PRIMARY KEY, code int UNIQUE, note text)" -c "INSERT INTO keyed SELECT k, k * 10, 'n' FROM generate_series(1, 12) k" \
  -c "CREATE TABLE parts (a int, id numeric, note text, PRIMARY KEY (a, id))" -c "INSERT INTO parts SELECT 1, k FROM generate_series(1, 4) k" \
  -c "CREATE TABLE made (src int, note text, id int GENERATED ALWAYS AS (src * 10) STORED PRIMARY KEY)" -c "INSERT INTO made SELECT k FROM generate_series(1, 4) k" \
  -c "CREATE TABLE owner (id int PRIMARY KEY, note text)" -c "INSERT INTO owner SELECT generate_series(1, 6)" \
  -c "CREATE TABLE fixed (id int PRIMARY KEY, pid int REFERENCES owner)" -c "INSERT INTO fixed VALUES (1, 1)" \
  -c "CREATE TABLE follows (id int PRIMARY KEY, pid int REFERENCES owner ON UPDATE CASCADE ON DELETE CASCADE)" -c "INSERT INTO follows VALUES (1, 2)" \
  -c "CREATE TABLE outside (id int PRIMARY KEY, pid int REFERENCES owner)" -c "INSERT INTO outside VALUES (1, 3)" \
  -c "CREATE TABLE said (n serial, what text)" \
  -c "CREATE FUNCTION say() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN INSERT INTO said (what) VALUES (concat_ws(' ', TG_OP, OLD.id, NEW.id, (SELECT count(*) FROM keyed))); RETURN NULL; END \$\$" \
  -c "CREATE TRIGGER say AFTER INSERT OR UPDATE OR DELETE ON keyed FOR EACH ROW EXECUTE FUNCTION say()"
for t in keyed parts made owner; do
  setup -c "CREATE TRIGGER assign BEFORE UPDATE ON $t FOR EACH ROW EXECUTE FUNCTION assign()"
done
setup -c "SELECT rowbranch.enable(t) FROM unnest(ARRAY['keyed', 'parts', 'made', 'owner', 'fixed', 'follows']::regclass[]) t" \
  -c "SELECT rowbranch.create_branch(b) FROM unnest(ARRAY['k', 'other']) b"
key() { on "$1" -c "$2" | sed 's/^.*ERROR: *//' | grep -v '^DETAIL\|^CONTEXT\|^PL/pgSQL\|^SQL statement'; }
ids() { on "$1" -c "SELECT string_agg(id::text, ',' ORDER BY id) FROM $2"; }
for branch in main k; do
  check "a move onto a key that is taken on $branch" "$(code $branch -c "UPDATE keyed SET note = 'id=2' WHERE id = 3") $(key $branch "UPDATE keyed SET note = 'id=2' WHERE id = 3")" "23505 duplicate key value violates unique constraint \"keyed_pkey\""
  check "a move to a free key on $branch" "$(on $branch -c "UPDATE keyed SET note = 'id=30' WHERE id = 3 RETURNING id, code, note")" "30|30|id=30"
  check "the rows after it on $branch" "$(ids $branch keyed)" "1,2,4,5,6,7,8,9,10,11,12,30"
  check "a move onto a key another row moved to on $branch" "$(code $branch -c "UPDATE keyed SET note = 'id=30' WHERE id = 4")" "23505"
  check "a row written before moves on $branch" "$(on $branch -c "UPDATE keyed SET code = 41 WHERE id = 4" -c "UPDATE keyed SET note = 'id=40' WHERE id = 4 RETURNING id, code" -c "SELECT count(*) FROM keyed WHERE id = 4")" $'40|41\n0'
  check "keys given up are free on $branch" "$(on $branch -c "UPDATE keyed SET note = 'id=3' WHERE id = 5 RETURNING id" -c "UPDATE keyed SET note = 'id=4' WHERE id = 40 RETURNING id")" $'3\n4'
  check "the rows after that on $branch" "$(ids $branch keyed)" "1,2,3,4,6,7,8,9,10,11,12,30"
  check "a deleted key is free on $branch" "$(on $branch -c "DELETE FROM keyed WHERE id = 6" -c "UPDATE keyed SET note = 'id=6' WHERE id = 7 RETURNING id, code")" "6|70"
  check "a row takes the key an earlier row of the statement gave up on $branch" "$(on $branch -c "UPDATE keyed SET note = CASE id WHEN 8 THEN 'id=80' ELSE 'id=8' END WHERE id IN (8, 9) RETURNING id, code")" $'80|80\n8|90'
  check "the same with rows of the branch's own on $branch" "$(on $branch -c "UPDATE keyed SET note = CASE id WHEN 80 THEN 'id=9' ELSE 'id=80' END WHERE id IN (8, 80) RETURNING id" | sort -n | tr '\n' ' ')" "9 80 "
  check "a key twice on $branch" "$(code $branch -c "UPDATE keyed SET note = 'id=90' WHERE id IN (10, 11)")" "23505"
  check "an upsert on $branch" "$(on $branch -c "INSERT INTO keyed AS t VALUES (10, 0, 'x') ON CONFLICT (id) DO UPDATE SET note = 'id=91' RETURNING id, code")" "91|100"
  check "an upsert onto a key that is taken on $branch" "$(code $branch -c "INSERT INTO keyed AS t VALUES (11, 0, 'x') ON CONFLICT (id) DO UPDATE SET note = 'id=12'")" "23505"
  check "the code of a moved row is not taken twice on $branch" "$(code $branch -c "UPDATE keyed SET note = 'code=110' WHERE id = 12")" "23505"
  check "the key goes back, and NULL on $branch" "$(code $branch -c "UPDATE keyed SET note = 'id=3' WHERE id = 3") $(code $branch -c "UPDATE keyed SET note = NULL WHERE id = 3" -c "UPDATE keyed SET note = 'code=777' WHERE id = 11" -c "ALTER TABLE keyed ENABLE TRIGGER assign")" " "
  check "the rows at the end on $branch" "$(on $branch -c "SELECT string_agg(id || ':' || code, ' ' ORDER BY id) FROM keyed")" "1:10 2:20 3:50 4:41 6:70 9:80 11:777 12:120 30:30 80:90 91:100"
  check "AFTER ROW triggers on $branch" "$(q -c "DELETE FROM said" -c "SET rowbranch.branch = '$branch'" -c "UPDATE keyed SET note = CASE id WHEN 1 THEN 'id=15' ELSE 'id=1' END WHERE id < 3" -c "UPDATE keyed SET note = 'id=2' WHERE id = 15" -c "SELECT what FROM said ORDER BY n")" $'UPDATE 1 15 11\nUPDATE 2 1 11\nUPDATE 15 2 11'
  check "the branch's own rows take a key that the parent has and one of them gave up on $branch" "$(on $branch -c "UPDATE keyed SET note = CASE id WHEN 1 THEN 'id=16' ELSE 'id=1' END WHERE id < 3 RETURNING id, code" -c "UPDATE keyed SET note = 'id=2' WHERE id = 1 RETURNING code" -c "UPDATE keyed SET note = 'id=1' WHERE id = 16 RETURNING code")" $'16|20\n1|10\n10\n20'
  check "a key of two columns that only looks different on $branch" "$(on $branch -c "UPDATE parts SET note = 'id=2.0' WHERE id = 2 RETURNING id" -c "UPDATE parts SET note = 'a=5' WHERE id = 3 RETURNING a, id" -c "UPDATE parts SET note = 'a=1' WHERE id = 3 RETURNING a, id" -c "SELECT count(*) FROM parts"; code $branch -c "UPDATE parts SET note = 'id=4.0' WHERE id = 1")" $'2.0\n5|3\n1|3\n4\n23505'
  check "the source of a generated key on $branch" "$(on $branch -c "UPDATE made SET note = 'src=9' WHERE id = 10 RETURNING id" -c "UPDATE made SET note = 'src=1' WHERE id = 20 RETURNING id" -c "SELECT string_agg(id::text, ',' ORDER BY id) FROM made"; code $branch -c "UPDATE made SET note = 'src=9' WHERE id = 30")" $'90\n10\n10,30,40,90\n23505'
  check "a referenced key on $branch" "$(code $branch -c "UPDATE owner SET note = 'id=10' WHERE id = 1")" "23503"
  check "a key that a plain table references on $branch" "$(code $branch -c "UPDATE owner SET note = 'id=10' WHERE id = 3")" "23503"
  check "a reference ON UPDATE CASCADE on $branch" "$(on $branch -c "UPDATE owner SET note = 'id=20' WHERE id = 2 RETURNING id" -c "SELECT id, pid FROM follows")" $'20\n1|20'
  check "a key nothing references, and a savepoint on $branch" "$(on $branch -c "BEGIN" -c "UPDATE owner SET note = 'id=40' WHERE id = 4" -c "SAVEPOINT s" -c "UPDATE owner SET note = 'id=50' WHERE id = 5" -c "ROLLBACK TO s" -c "UPDATE owner SET note = 'id=5' WHERE id = 6" 2>&1 | grep -c ERROR; ids $branch owner)" $'1\n1,3,4,5,6,20'
done
check "a branch made before the moves on main sees none of them" "$(ids other keyed; ids other owner)" $'1,2,3,4,5,6,7,8,9,10,11,12\n1,2,3,4,5,6'
check "its rows take the triggers" "$(on other -c "UPDATE keyed SET note = 'code=31' WHERE id = 3 RETURNING id, code" -c "SELECT id FROM keyed WHERE id = 3 FOR UPDATE")" $'3|31\n3'
check "a move on main and a change on the branch conflict" "$(code main -c "SELECT rowbranch.merge('other')") $(q -c "SELECT pk, parent_row IS NULL OR (parent_row->>'code')::int = 50 FROM rowbranch.conflicts('other')")" 'RB409 {"id": 3}|t'

setup -c "SELECT rowbranch.create_branch('p')" -c "SET rowbranch.branch = 'p'" -c "UPDATE owner SET note = 'id=60' WHERE id = 6" -c "SELECT rowbranch.create_branch('c', 'p')" -c "UPDATE owner SET note = 'id=6' WHERE id = 5"
check "a child branch keeps the key deleted that its parent used again" "$(ids p owner; ids c owner; on c -c "UPDATE owner SET note = 'id=6' WHERE id = 4 RETURNING id"; ids c owner; ids p owner)" $'1,3,4,6,20,60\n1,3,4,5,20,60\n6\n1,3,5,6,20,60\n1,3,4,6,20,60'
check "diff shows a delete and an insert" "$(q -c "SELECT pk->>'id', op FROM rowbranch.diff('p') WHERE tbl = 'owner'::regclass ORDER BY (pk->>'id')::int")" $'5|delete\n6|update\n60|insert'
check "merge moves the row" "$(q -c "SELECT rowbranch.merge('c') > 0" -c "SELECT rowbranch.merge('p') > 0"; ids main owner)" $'t\nt\n1,3,6,20,60'

setup -c "SELECT rowbranch.create_branch('r')"
race() {
  local out
  psql -X -q -At -c "SET rowbranch.branch = 'r'" -c "BEGIN" -c "$1" -c "SELECT pg_advisory_lock(202), pg_sleep(1)" -c "${3:-COMMIT}" >/dev/null 2>&1 &
  until [ "$(q -c "SELECT count(*) FROM pg_locks WHERE locktype = 'advisory' AND granted")" = 1 ]; do sleep 0.05; done
  out=$(on r -v VERBOSITY=sqlstate -c "$2")
  wait $!
  echo "$out"
}
check "a move waits for another session's INSERT of the new key" "$(race "INSERT INTO owner VALUES (30)" "UPDATE owner SET note = 'id=30' WHERE id = 6")" "ERROR:  23505"
check "a move waits for another session's update of the row" "$(race "UPDATE keyed SET code = 1000, note = 'x' WHERE id = 11" "UPDATE keyed SET note = 'id=111' WHERE id = 11 RETURNING id, code")" "111|1000"
check "an update waits for another session's move" "$(race "UPDATE keyed SET note = 'id=112' WHERE id = 12" "UPDATE keyed SET code = 5 WHERE id = 12 RETURNING id"; on r -c "SELECT id, code FROM keyed WHERE id IN (12, 112)")" $'\n112|120'
check "a move of a row whose other writer rolls back" "$(race "UPDATE keyed SET code = 2000, note = 'x' WHERE id = 80" "UPDATE keyed SET note = 'id=81' WHERE id = 80 RETURNING id, code" ROLLBACK)" "81|90"

psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_trigger_assigned_unique" -c "CREATE DATABASE rb_trigger_assigned_unique"
export PGDATABASE=rb_trigger_assigned_unique
setup -c "CREATE EXTENSION pg_rowbranch" \
  -c "CREATE FUNCTION assign() RETURNS trigger LANGUAGE plpgsql AS \$\$ DECLARE m text[] := regexp_match(NEW.note, '^(\w+)=(.*)$'); BEGIN IF m IS NOT NULL THEN NEW := jsonb_populate_record(NEW, jsonb_build_object(m[1], m[2])); END IF; RETURN NEW; END \$\$" \
  -c "CREATE TABLE coded (id int PRIMARY KEY, code int UNIQUE, note text)" -c "INSERT INTO coded SELECT k, k * 10 FROM generate_series(1, 6) k" \
  -c "CREATE TABLE paired (id int PRIMARY KEY, code int, note text, UNIQUE (id, code))" -c "INSERT INTO paired SELECT * FROM coded" \
  -c "CREATE TRIGGER assign BEFORE UPDATE ON coded FOR EACH ROW EXECUTE FUNCTION assign()" \
  -c "CREATE TRIGGER assign BEFORE UPDATE ON paired FOR EACH ROW EXECUTE FUNCTION assign()" \
  -c "CREATE TABLE coded_kids (id int PRIMARY KEY, pcode int REFERENCES coded (code))" -c "INSERT INTO coded_kids VALUES (1, 10)" \
  -c "CREATE TABLE coded_plain (id int PRIMARY KEY, pcode int REFERENCES coded (code))" -c "INSERT INTO coded_plain VALUES (1, 20)" \
  -c "CREATE TABLE coded_pairs (id int PRIMARY KEY, pid int, pcode int, FOREIGN KEY (pid, pcode) REFERENCES paired (id, code))" -c "INSERT INTO coded_pairs VALUES (1, 3, 30)" \
  -c "CREATE TABLE coded_follows (id int PRIMARY KEY, pcode int REFERENCES coded (code) ON UPDATE CASCADE)" -c "INSERT INTO coded_follows VALUES (1, 40)" \
  -c "SELECT rowbranch.enable(t) FROM unnest(ARRAY['coded', 'paired', 'coded_kids', 'coded_pairs', 'coded_follows']::regclass[]) t" \
  -c "SELECT rowbranch.create_branch('u')"
for branch in main u; do
  check "a referenced code on $branch" "$(code $branch -c "UPDATE coded SET note = 'code=510' WHERE id = 1")" "23503"
  check "a code that a plain table references on $branch" "$(code $branch -c "UPDATE coded SET note = 'code=520' WHERE id = 2")" "23503"
  check "a code referenced with the primary key on $branch" "$(code $branch -c "UPDATE paired SET note = 'code=530' WHERE id = 3")" "23503"
  check "a code referenced ON UPDATE CASCADE on $branch" "$(on $branch -c "UPDATE coded SET note = 'code=540' WHERE id = 4 RETURNING code" -c "SELECT pcode FROM coded_follows")" $'540\n540'
  check "a code nothing references, and a trigger that leaves the code on $branch" "$(on $branch -c "UPDATE coded SET note = 'code=560' WHERE id = 6 RETURNING code" -c "UPDATE coded SET note = 'x' WHERE id = 1 RETURNING code")" $'560\n10'
  check "a referenced code of the branch's own row on $branch" "$(code $branch -c "UPDATE coded SET note = 'code=510' WHERE id = 1")" "23503"
done
exit $status
