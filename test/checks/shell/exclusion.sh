#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_exclusion" -c "DROP ROLE IF EXISTS rb_excl_owner" -c "CREATE ROLE rb_excl_owner LOGIN" \
  -c "CREATE DATABASE rb_exclusion"
export PGDATABASE=rb_exclusion
q() { psql -X -q -At "$@" 2>&1; }
on() { local branch=$1; shift; q -c "SET rowbranch.branch = '$branch'" "$@"; }
code() { on "$@" -v VERBOSITY=sqlstate | grep -o 'ERROR: *[0-9A-Z]\{5\}' | grep -o '[0-9A-Z]\{5\}$' | tail -1; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

q -c "CREATE EXTENSION pg_rowbranch" \
  -c "CREATE TABLE partial (id int PRIMARY KEY, r int4range, v int, CONSTRAINT partial_x EXCLUDE USING gist (r WITH &&) WHERE (id > 0))" \
  -c "CREATE TABLE expr (id int PRIMARY KEY, r int4range, v int, CONSTRAINT expr_x EXCLUDE ((v % 10) WITH =))" \
  -c "CREATE TABLE hashed (id int PRIMARY KEY, r int4range, v int, CONSTRAINT hashed_x EXCLUDE USING hash (v WITH =))" \
  -c "INSERT INTO partial VALUES (1, '[0,10)', 1), (-1, '[0,10)', 1)" -c "INSERT INTO expr VALUES (1, NULL, 1)" -c "INSERT INTO hashed VALUES (1, NULL, 1)" \
  -c "CREATE OPERATOR === (LEFTARG = text, RIGHTARG = text, FUNCTION = texteq, COMMUTATOR = ===)" \
  -c "CREATE OPERATOR CLASS own_ops FOR TYPE text USING spgist AS OPERATOR 3 ===, FUNCTION 1 spg_text_config(internal, internal), FUNCTION 2 spg_text_choose(internal, internal), FUNCTION 3 spg_text_picksplit(internal, internal), FUNCTION 4 spg_text_inner_consistent(internal, internal), FUNCTION 5 spg_text_leaf_consistent(internal, internal)" \
  -c "CREATE TABLE boxed (id int PRIMARY KEY, b text, EXCLUDE USING spgist (b own_ops WITH ===))" \
  -c "CREATE TABLE soft (id int PRIMARY KEY, r int4range, gone boolean NOT NULL DEFAULT false, note text)" \
  -c "INSERT INTO soft VALUES (1, '[0,10)', false, 'a'), (2, '[20,30)', true, 'b')" >/dev/null
check "enable refuses an exclusion constraint with an operator that only an spgist operator class has" "$(q -c "SELECT rowbranch.enable('boxed')" | grep -o 'which branches do not support')" "which branches do not support"
check "the refused table is untouched" "$(q -c "SELECT relkind::text || ' ' || relnamespace::regnamespace FROM pg_class WHERE relname = 'boxed'")" "r public"
check "enable accepts a partial exclusion constraint, one on an expression and one USING hash" \
  "$(q -c "SELECT rowbranch.enable(t) FROM unnest(ARRAY['partial', 'expr', 'hashed', 'soft']::regclass[]) t")" ""

q -c "CREATE TABLE codes (id int PRIMARY KEY, v int, EXCLUDE USING btree (v WITH =))" -c "INSERT INTO codes VALUES (1, 1), (2, 2)" \
  -c "CREATE TABLE boxes (id int PRIMARY KEY, a int4range, b int4range, CONSTRAINT boxes_apart EXCLUDE USING gist (a WITH &&, b WITH &&))" \
  -c "INSERT INTO boxes VALUES (1, '[0,10)', '[0,10)'), (6, '[20,30)', '[20,30)')" \
  -c "CREATE TABLE slots (id int PRIMARY KEY, r int4range, note text, CONSTRAINT slots_apart EXCLUDE USING gist (r WITH &&))" \
  -c "INSERT INTO slots VALUES (1, '[1,5)', 'a'), (2, '[10,20)', 'b'), (3, '[30,40)', 'c')" \
  -c "CREATE TABLE rooms (id int PRIMARY KEY, r int4range, EXCLUDE USING gist (r WITH &&))" \
  -c "INSERT INTO rooms VALUES (1, '[0,10)'), (2, '[10,20)')" \
  -c "SELECT rowbranch.enable('codes')" -c "SELECT rowbranch.enable('boxes')" -c "SELECT rowbranch.enable('slots')" \
  -c "SELECT rowbranch.enable('rooms')" \
  -c "SELECT rowbranch.create_branch('f', 'main')" -c "SELECT rowbranch.create_branch('g', 'main')" >/dev/null
check "enable()d partial constraint: an inherited row inside and one outside the WHERE" \
  "$(code f -c "INSERT INTO partial VALUES (2, '[5,6)', 2)")|$(on f -c "INSERT INTO partial VALUES (-2, '[5,6)', 2) RETURNING id")" "23P01|-2"
check "enable()d constraint on an expression: an inherited value of the expression" \
  "$(code f -c "INSERT INTO expr VALUES (2, NULL, 11)")|$(on f -c "INSERT INTO expr VALUES (3, NULL, 12) RETURNING id")" "23P01|3"
check "enable()d hash constraint: an inherited value" "$(code f -c "INSERT INTO hashed VALUES (2, NULL, 1)")" "23P01"
check "btree: a value an inherited row holds" "$(code f -c "INSERT INTO codes VALUES (3, 1)")" "23P01"
check "btree: a value another branch took" "$(on g -c "INSERT INTO codes VALUES (3, 5) RETURNING id" && on f -c "INSERT INTO codes VALUES (4, 5) RETURNING id")" "3
4"
check "btree: a value freed by a delete on the branch" "$(on f -c "DELETE FROM codes WHERE id = 2" -c "INSERT INTO codes VALUES (5, 2) RETURNING id")" "5"
check "btree: main keeps its own rows" "$(code main -c "INSERT INTO codes VALUES (6, 2)")" "23P01"
check "two columns: overlapping in one only" "$(on f -c "INSERT INTO boxes VALUES (2, '[5,15)', '[10,20)') RETURNING id")" "2"
check "two columns: overlapping an inherited row in both" "$(code f -c "INSERT INTO boxes VALUES (3, '[5,15)', '[5,15)')")" "23P01"
check "two columns: an update of an inherited row into an overlap in both" "$(code g -c "UPDATE boxes SET a = '[25,26)', b = '[25,26)' WHERE id = 1")" "23P01"
check "two columns: an update of an inherited row into an overlap in one" "$(on g -c "UPDATE boxes SET a = '[25,26)' WHERE id = 1" -c "SELECT a || b::text FROM boxes WHERE id = 1")" "[25,26)[0,10)"

check "DO NOTHING without a target skips a row overlapping an inherited row" \
  "$(on f -c "INSERT INTO rooms VALUES (3, '[5,6)') ON CONFLICT DO NOTHING RETURNING id" -c "SELECT count(*) FROM rooms")" "2"
check "DO NOTHING without a target: two rows of one statement that overlap" \
  "$(on f -c "INSERT INTO rooms VALUES (4, '[30,40)'), (5, '[35,36)'), (6, '[50,51)') ON CONFLICT DO NOTHING RETURNING id")" "4
6"
check "DO NOTHING without a target: a range only another branch holds" \
  "$(on main -c "INSERT INTO rooms VALUES (7, '[35,36)') ON CONFLICT DO NOTHING RETURNING id")" "7"
check "DO NOTHING without a target: a range of a row the branch deleted" \
  "$(on f -c "DELETE FROM rooms WHERE id = 2" -c "INSERT INTO rooms VALUES (8, '[12,13)') ON CONFLICT DO NOTHING RETURNING id")" "8"

q -c "SELECT rowbranch.create_branch('p', 'main')" >/dev/null
on p -c "UPDATE slots SET note = note || '!' WHERE id IN (1, 2)" >/dev/null
q -c "SELECT rowbranch.create_branch('s', 'p')" >/dev/null
on s -c "UPDATE slots SET r = '[50,60)' WHERE id = 1" -c "UPDATE slots SET r = '[1,5)' WHERE id = 2" -c "UPDATE slots SET r = '[10,20)' WHERE id = 1" >/dev/null
check "merge into a branch: ranges of two rows its parent wrote swapped" "$(q -c "SELECT rowbranch.merge('s')")" "2"
check "rows of p after the swap" "$(on p -c "SELECT string_agg(id || r::text, ' ' ORDER BY id) FROM slots")" "1[10,20) 2[1,5) 3[30,40)"
q -c "SELECT rowbranch.create_branch('t', 'p')" -c "INSERT INTO slots VALUES (20, '[100,110)', 'm')" -c "SELECT rowbranch.merge('p')" >/dev/null
on t -c "INSERT INTO slots VALUES (30, '[105,108)', 't')" >/dev/null
check "merge into a branch: a range the parent inherits from main" "$(q -c "SELECT rowbranch.merge('t')" | grep -o 'conflicts with existing key (r)=(\[100,110))')" \
  "conflicts with existing key (r)=([100,110))"
check "code of the refused merge" "$(code main -c "SELECT rowbranch.merge('t')")" "23P01"
check "conflicts of the refused merge" "$(q -c "SELECT count(*) FROM rowbranch.conflicts('t')")" "0"
check "p after the refused merge" "$(on p -c "SELECT string_agg(id || r::text, ' ' ORDER BY id) FROM slots")" "1[10,20) 2[1,5) 3[30,40) 20[100,110)"
check "diff of t after the refused merge" "$(q -c "SELECT count(*) FROM rowbranch.diff('t')")" "1"
check "merge once t takes another range" "$(on t -c "UPDATE slots SET r = '[200,210)' WHERE id = 30" -c "RESET rowbranch.branch" -c "SELECT rowbranch.merge('t')")" "1"
check "p at the end" "$(on p -c "SELECT string_agg(id || r::text, ' ' ORDER BY id) FROM slots")" "1[10,20) 2[1,5) 3[30,40) 20[100,110) 30[200,210)"

for b in f g s t p; do q -c "SELECT rowbranch.drop_branch('$b')" >/dev/null; done
check "disable a table with an exclusion constraint" "$(q -c "SELECT rowbranch.disable('slots')")" ""
check "the constraint after disable" "$(q -c "SELECT conname || ' ' || pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid = 'slots'::regclass AND contype = 'x'")" \
  "slots_apart EXCLUDE USING gist (r WITH &&)"
check "the constraint holds after disable" "$(code main -c "INSERT INTO slots VALUES (40, '[2,3)', 'x')")" "23P01"

q -c "CREATE SCHEMA other" \
  -c "CREATE TABLE shifts (id int PRIMARY KEY, r int4range)" -c "INSERT INTO shifts VALUES (1, '[0,10)'), (2, '[5,8)')" \
  -c "CREATE TABLE late (id int PRIMARY KEY, r int4range, v int)" -c "INSERT INTO late VALUES (1, '[0,10)', 1), (2, '[20,30)', 2)" \
  -c "CREATE TABLE other.late (id int PRIMARY KEY, r int4range)" -c "INSERT INTO other.late VALUES (1, '[0,10)')" \
  -c "SELECT rowbranch.enable(t) FROM unnest(ARRAY['shifts', 'late', 'other.late']::regclass[]) t" \
  -c "SELECT rowbranch.create_branch('h')" -c "UPDATE shifts SET r = '[100,110)' WHERE id = 1" >/dev/null
check "ADD EXCLUDE while only the version of a row that a branch still reads overlaps another row" \
  "$(code main -c "ALTER TABLE shifts ADD EXCLUDE USING gist (r WITH &&)")" "23P01"
check "ADD EXCLUDE on a column the branches keep beside the table's own" "$(code main -c "ALTER TABLE late ADD EXCLUDE (rb_dead WITH =)")" "42703"
check "ADD EXCLUDE without a name gets PostgreSQL's name" \
  "$(on main -c "ALTER TABLE late ADD EXCLUDE USING gist (r WITH &&)" -c "SELECT conname FROM pg_constraint WHERE contype = 'x' AND conrelid = (SELECT data_rel FROM rowbranch.enabled WHERE user_rel = 'late'::regclass)")" \
  "late_r_excl"
check "a btree EXCLUDE added after enable() refuses on a branch a value the branch inherits" \
  "$(on main -c "ALTER TABLE late ADD CONSTRAINT late_v EXCLUDE (v WITH =)" >/dev/null; code h -c "INSERT INTO late VALUES (3, '[40,50)', 1)")" "23P01"
check "the same name on a table of another schema, dropped by that name" \
  "$(on main -c "ALTER TABLE other.late ADD CONSTRAINT late_r_excl EXCLUDE USING gist (r WITH &&)" -c "ALTER TABLE other.late DROP CONSTRAINT late_r_excl" -c "SET rowbranch.branch = 'h'" -c "INSERT INTO other.late VALUES (2, '[5,6)') RETURNING id")|$(code h -c "INSERT INTO late VALUES (4, '[5,6)', 4)")" \
  "2|23P01"
check "DROP CONSTRAINT of an exclusion constraint made before enable()" \
  "$(on main -c "ALTER TABLE rooms DROP CONSTRAINT rooms_r_excl" -c "SET rowbranch.branch = 'h'" -c "INSERT INTO rooms VALUES (9, '[1,2)') RETURNING id")" "9"

q -c "SELECT rowbranch.create_branch('k')" -c "SET rowbranch.branch = 'k'" -c "INSERT INTO soft VALUES (3, '[5,6)', false, 'c')" >/dev/null
check "ADD EXCLUDE ... WHERE while a branch holds a live row overlapping a live row it inherits" \
  "$(code main -c "ALTER TABLE soft ADD CONSTRAINT soft_live EXCLUDE USING gist (r WITH &&) WHERE (NOT gone)")" "23P01"
check "ADD EXCLUDE ... WHERE once that row is outside the WHERE" \
  "$(on k -c "UPDATE soft SET gone = true WHERE id = 3" >/dev/null; on main -c "ALTER TABLE soft ADD CONSTRAINT soft_live EXCLUDE USING gist (r WITH &&) WHERE (NOT gone)")" ""
check "a live row overlapping only a row outside the WHERE that the branch inherits" "$(on k -c "INSERT INTO soft VALUES (4, '[25,26)', false, 'd') RETURNING id")" "4"
check "a live row overlapping a live row the branch inherits" "$(code k -c "INSERT INTO soft VALUES (5, '[1,2)', false, 'e')")" "23P01"
check "an UPDATE of the column of the WHERE into an overlap" "$(code k -c "UPDATE soft SET gone = false WHERE id = 3")" "23P01"
check "hash: ADD EXCLUDE USING hash, then a value the branch inherits" \
  "$(on main -c "ALTER TABLE soft ADD CONSTRAINT soft_note EXCLUDE USING hash (note WITH =)" >/dev/null; code k -c "INSERT INTO soft VALUES (6, '[40,41)', true, 'a')")" "23P01"
check "hash: DESC, as on a table" "$(code main -c "ALTER TABLE soft ADD EXCLUDE USING hash (note DESC WITH =)")" "0A000"
check "hash: two columns, as on a table" "$(code main -c "ALTER TABLE soft ADD EXCLUDE USING hash (note WITH =, id WITH =)")" "0A000"
check "expression: ADD EXCLUDE without a name gets PostgreSQL's name" \
  "$(on main -c "ALTER TABLE soft ADD EXCLUDE (lower(note) WITH =)" -c "SELECT conname FROM pg_constraint WHERE contype = 'x' AND conname LIKE 'soft_lower%' AND conrelid = (SELECT data_rel FROM rowbranch.enabled WHERE user_rel = 'soft'::regclass)")" "soft_lower_excl"
check "expression: a value of the expression the branch inherits" "$(code k -c "INSERT INTO soft VALUES (7, '[50,51)', true, 'A')")" "23P01"
check "expression: a column the branches keep beside the table's own" "$(code main -c "ALTER TABLE soft ADD EXCLUDE ((rb_seq + 1) WITH =)")" "42703"
check "DO NOTHING without a target: an inherited value of the expression and an overlap with a row outside the WHERE" \
  "$(on k -c "INSERT INTO soft VALUES (8, '[60,61)', true, 'A'), (9, '[21,22)', false, 'z') ON CONFLICT DO NOTHING RETURNING id")" "9"
check "LIKE ... INCLUDING ALL copies the three kinds as from a table" \
  "$(q -c "CREATE TABLE copied (LIKE soft INCLUDING ALL)" -c "SELECT string_agg(pg_get_constraintdef(oid), '; ' ORDER BY pg_get_constraintdef(oid)) FROM pg_constraint WHERE conrelid = 'copied'::regclass AND contype = 'x'")" \
  "$(q -c "CREATE TEMP TABLE twin (id int, r int4range, gone boolean, note text, EXCLUDE USING gist (r WITH &&) WHERE (NOT gone), EXCLUDE USING hash (note WITH =), EXCLUDE (lower(note) WITH =))" \
       -c "SELECT string_agg(pg_get_constraintdef(oid), '; ' ORDER BY pg_get_constraintdef(oid)) FROM pg_constraint WHERE conrelid = 'twin'::regclass AND contype = 'x'")"
q -c "SELECT rowbranch.create_branch('m')" -c "SET rowbranch.branch = 'm'" -c "INSERT INTO soft VALUES (12, '[85,86)', false, 'm2')" \
  -c "RESET rowbranch.branch" -c "INSERT INTO soft VALUES (11, '[80,90)', false, 'm1')" >/dev/null
check "merge of a live row overlapping a live row main took after the fork" "$(code main -c "SELECT rowbranch.merge('m')")" "23P01"
check "merge once that row is outside the WHERE" "$(on m -c "UPDATE soft SET gone = true WHERE id = 12" -c "RESET rowbranch.branch" -c "SELECT rowbranch.merge('m')")" "1"
check "DROP CONSTRAINT of the hash and the expression constraints" \
  "$(on main -c "ALTER TABLE soft DROP CONSTRAINT soft_note" -c "ALTER TABLE soft DROP CONSTRAINT soft_lower_excl" -c "SET rowbranch.branch = 'k'" -c "INSERT INTO soft VALUES (10, '[70,71)', true, 'A') RETURNING id")" "10"
q -c "ALTER TABLE hashed RENAME CONSTRAINT hashed_x TO hashed_v" >/dev/null
for b in h k m; do q -c "SELECT rowbranch.drop_branch('$b')" >/dev/null; done
while read -r table name definition; do
  q -c "SELECT rowbranch.disable('$table')" >/dev/null
  check "disable() gives $table back its constraint" \
    "$(q -c "SELECT conname || ' ' || pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid = '$table'::regclass AND contype = 'x'")" \
    "$(q -c "CREATE TEMP TABLE twin (id int, r int4range, v int, CONSTRAINT $name $definition)" \
         -c "SELECT conname || ' ' || pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid = 'twin'::regclass AND contype = 'x'")"
done <<'EOF'
partial partial_x EXCLUDE USING gist (r WITH &&) WHERE (id > 0)
expr expr_x EXCLUDE ((v % 10) WITH =)
hashed hashed_v EXCLUDE USING hash (v WITH =)
EOF

q -c "CREATE TABLE owned (id int PRIMARY KEY, n int)" -c "ALTER TABLE owned OWNER TO rb_excl_owner" -c "SELECT rowbranch.enable('owned')" >/dev/null
check "ADD EXCLUDE by the owner without CREATE on the table's schema: btree, partial, hash, expression, beside ADD COLUMN" \
  "$(code main -U rb_excl_owner -c "ALTER TABLE owned ADD CONSTRAINT owned_n EXCLUDE (n WITH =)")|$(code main -U rb_excl_owner -c "ALTER TABLE owned ADD EXCLUDE (n WITH =) WHERE (n > 0)")|$(code main -U rb_excl_owner -c "ALTER TABLE owned ADD EXCLUDE USING hash (n WITH =)")|$(code main -U rb_excl_owner -c "ALTER TABLE owned ADD EXCLUDE ((n + 1) WITH =)")|$(code main -U rb_excl_owner -c "ALTER TABLE owned ADD COLUMN r int4range, ADD EXCLUDE USING gist (r WITH &&)")" \
  "42501|42501|42501|42501|42501"
check "what the refused statements leave" \
  "$(q -c "SELECT count(*) FROM pg_constraint WHERE contype = 'x' AND conrelid = (SELECT data_rel FROM rowbranch.enabled WHERE user_rel = 'owned'::regclass)")|$(q -c "SELECT count(*) FROM pg_attribute WHERE attrelid = 'owned'::regclass AND attname = 'r'")" "0|0"
check "ADD EXCLUDE once CREATE is granted, DROP CONSTRAINT once it is revoked" \
  "$(q -c "GRANT CREATE ON SCHEMA public TO rb_excl_owner" && q -U rb_excl_owner -c "ALTER TABLE owned ADD CONSTRAINT owned_n EXCLUDE (n WITH =)" -c "INSERT INTO owned VALUES (1, 1)" &&
     code main -U rb_excl_owner -c "INSERT INTO owned VALUES (2, 1)")|$(q -c "REVOKE CREATE ON SCHEMA public FROM rb_excl_owner" && q -U rb_excl_owner -c "ALTER TABLE owned DROP CONSTRAINT owned_n" -c "INSERT INTO owned VALUES (2, 1) RETURNING id")" "23P01|2"

rings="CREATE TABLE rings (id int PRIMARY KEY, c circle, area box, v int, CONSTRAINT rings_c EXCLUDE USING gist (c WITH &&));
  INSERT INTO rings SELECT k, circle(point(k * 10, 0), 1), box(point(k * 10 + 1, 1), point(k * 10, 0)), k FROM generate_series(1, 4) k"
q -c "$rings" -c "CREATE TABLE spots (id int PRIMARY KEY, p point, EXCLUDE USING gist (p WITH ~=))" -c "INSERT INTO spots VALUES (1, '(1,1)'), (2, '(2,2)')" \
  -c "SELECT rowbranch.enable(t) FROM unnest(ARRAY['rings', 'spots']::regclass[]) t" -c "SELECT rowbranch.create_branch('d')" -c "SELECT rowbranch.create_branch('e', 'd')" \
  -c "ALTER TABLE rings ADD CONSTRAINT rings_area EXCLUDE USING gist (area WITH &&)" \
  -c "SET search_path = twin" -c "CREATE SCHEMA twin" -c "$rings" -c "ALTER TABLE rings ADD CONSTRAINT rings_area EXCLUDE USING gist (area WITH &&)" >/dev/null
rings_on_e() {
  check "$1" "$(on e -v VERBOSITY=sqlstate -c "$2" -c "SELECT * FROM rings ORDER BY id")" \
    "$(q -v VERBOSITY=sqlstate -c "SET search_path = twin" -c "$2" -c "SELECT * FROM rings ORDER BY id")"
}
rings_on_e "equal under =: a circle moves onto an inherited one of its size" "UPDATE rings SET c = circle(point(20, 0), 1) WHERE id = 1"
rings_on_e "equal under =: a circle moves to a free place" "UPDATE rings SET c = circle(point(90, 0), 1) WHERE id = 1 RETURNING id"
rings_on_e "equal under =: an UPDATE of the branch's own row moves its circle onto an inherited one" "UPDATE rings SET c = circle(point(30, 0), 1) WHERE id = 1"
rings_on_e "equal under =: a circle moves to the place an inherited row has left" "UPDATE rings SET c = circle(point(10, 0), 1) WHERE id = 2 RETURNING id"
rings_on_e "equal under =: UPDATE ... FROM" "UPDATE rings SET c = s.c FROM (SELECT circle(point(40, 0), 1) AS c) s WHERE id = 3"
rings_on_e "equal under =: an upsert's DO UPDATE" "INSERT INTO rings (id) VALUES (3) ON CONFLICT (id) DO UPDATE SET c = circle(point(40, 0), 1)"
rings_on_e "equal under =: MERGE" "MERGE INTO rings USING (VALUES (3)) s(id) ON s.id = rings.id WHEN MATCHED THEN UPDATE SET c = circle(point(40, 0), 1)"
rings_on_e "equal under =: an UPDATE that changes the key too" "UPDATE rings SET id = 33, c = circle(point(40, 0), 1) WHERE id = 3"
rings_on_e "equal under =: an UPDATE of another column" "UPDATE rings SET v = 30, c = c WHERE id = 3 RETURNING id"
rings_on_e "equal under =: a box moves onto an inherited one of its size" "UPDATE rings SET area = box(point(41, 1), point(40, 0)) WHERE id = 1"
check "a type without =: a point moves onto an inherited one" "$(code e -c "UPDATE spots SET p = '(2,2)' WHERE id = 1")" "23P01"
check "a type without =: a point moves to a free place" "$(on e -c "UPDATE spots SET p = '(3,3)' WHERE id = 1 RETURNING p")" "(3,3)"
q -c "ALTER TABLE spots DROP CONSTRAINT spots_p_excl" -c "INSERT INTO rings VALUES (20, circle(point(400, 0), 1), NULL, 20)" -c "SELECT rowbranch.create_branch('x')" -c "SELECT rowbranch.create_branch('y', 'x')" \
  -c "INSERT INTO rings VALUES (21, circle(point(500, 0), 1), NULL, 21)" -c "SET rowbranch.branch = 'x'" -c "UPDATE rings SET v = 1 WHERE id = 1" \
  -c "RESET rowbranch.branch" -c "SELECT rowbranch.merge('x')" >/dev/null
on y -c "UPDATE rings SET c = circle(point(500, 0), 1) WHERE id = 20" >/dev/null
check "equal under =: merge into a branch of a circle moved onto one the parent inherits" "$(code main -c "SELECT rowbranch.merge('y')")" "23P01"
check "equal under =: merge once the circle is elsewhere" \
  "$(on y -c "UPDATE rings SET c = circle(point(600, 0), 1) WHERE id = 20" -c "RESET rowbranch.branch" -c "SELECT rowbranch.merge('y')" -c "SET rowbranch.branch = 'x'" -c "SELECT c FROM rings WHERE id = 20")" "1
<(600,0),1>"
for b in y x e d; do q -c "SELECT rowbranch.drop_branch('$b')" >/dev/null; done

flex="CREATE TABLE flex (id int PRIMARY KEY, r int4range, note text, c circle, live boolean NOT NULL DEFAULT true, a int,
  twice int GENERATED ALWAYS AS (a * 2) STORED, CONSTRAINT flex_r EXCLUDE USING gist (r WITH &&) DEFERRABLE INITIALLY DEFERRED,
  CONSTRAINT flex_twice EXCLUDE (twice WITH =) DEFERRABLE);
  INSERT INTO flex (id, r, note, c, a) SELECT k, int4range(k * 10, k * 10 + 5), 'n' || k, circle(point(k * 10, 0), 1), k FROM generate_series(1, 6) k"
q -c "CREATE FUNCTION nothing() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN RETURN NULL; END \$\$" \
  -c "CREATE TABLE noted (id int PRIMARY KEY, n int, EXCLUDE (n WITH =) DEFERRABLE)" -c "INSERT INTO noted VALUES (1, 1)" \
  -c "CREATE TRIGGER noted_insert AFTER INSERT ON noted FOR EACH STATEMENT EXECUTE FUNCTION nothing()" -c "SELECT rowbranch.enable('noted')" >/dev/null
q -c "$flex" -c "SELECT rowbranch.enable('flex')" -c "SELECT rowbranch.create_branch('d')" -c "SELECT rowbranch.create_branch('e', 'd')" -c "SET search_path = twin" -c "$flex" >/dev/null
flex_ddl() { check "$1" "$(q -v VERBOSITY=sqlstate -c "$2")" "$(q -v VERBOSITY=sqlstate -c "SET search_path = twin" -c "$2")"; }
flex_on_e() {
  check "$1" "$(on e -v VERBOSITY=sqlstate -c "$2" -c "SELECT id, r, note, c, live, twice FROM flex ORDER BY id" | sed 's/^psql:[^ ]* //')" \
    "$(q -v VERBOSITY=sqlstate -c "SET search_path = twin" -c "$2" -c "SELECT id, r, note, c, live, twice FROM flex ORDER BY id" | sed 's/^psql:[^ ]* //')"
}
flex_ddl "deferrable: ADD EXCLUDE (lower(note) WITH =) WHERE (live) DEFERRABLE" "ALTER TABLE flex ADD CONSTRAINT flex_note EXCLUDE (lower(note) WITH =) WHERE (live) DEFERRABLE"
flex_ddl "deferrable: ADD EXCLUDE on circles, DEFERRABLE" "ALTER TABLE flex ADD CONSTRAINT flex_c EXCLUDE USING gist (c WITH &&) DEFERRABLE"
flex_on_e "deferrable: an overlap with an inherited row raises at COMMIT" "BEGIN; INSERT INTO flex (id, r) VALUES (20, '[11,12)') RETURNING 'stored'; COMMIT"
flex_on_e "deferrable: two inherited ranges swapped in one transaction" "BEGIN; UPDATE flex SET r = '[20,25)' WHERE id = 1; UPDATE flex SET r = '[10,15)' WHERE id = 2; COMMIT"
flex_on_e "deferrable: an overlap with a row of the branch's own raises at COMMIT" "BEGIN; INSERT INTO flex (id, r) VALUES (20, '[11,12)') RETURNING 'stored'; COMMIT"
flex_on_e "deferrable: the key of a row whose check is pending changes" "BEGIN; INSERT INTO flex (id, r) VALUES (20, '[31,32)'); UPDATE flex SET id = 21 WHERE id = 20; COMMIT"
flex_on_e "deferrable: the pending row moves away" "BEGIN; INSERT INTO flex (id, r) VALUES (20, '[31,32)'); UPDATE flex SET r = '[101,102)' WHERE id = 20; COMMIT"
flex_on_e "deferrable: SET CONSTRAINTS <name> IMMEDIATE raises for a pending overlap" "BEGIN; INSERT INTO flex (id, r) VALUES (22, '[31,32)'); SET CONSTRAINTS flex_r IMMEDIATE"
flex_on_e "deferrable: SET CONSTRAINTS ALL IMMEDIATE, then <name> DEFERRED, defers on main's and the branch's own rows" \
  "BEGIN; SET CONSTRAINTS ALL IMMEDIATE; SET CONSTRAINTS flex_r DEFERRED; UPDATE flex SET r = '[10,15)' WHERE id = 1; UPDATE flex SET r = '[20,25)' WHERE id = 2; COMMIT"
flex_on_e "deferrable: INITIALLY IMMEDIATE raises at the end of the statement" "BEGIN; INSERT INTO flex (id, note) VALUES (23, 'N3')"
flex_on_e "deferrable: a row outside the WHERE is let through" "INSERT INTO flex (id, note, live) VALUES (23, 'N3', false)"
flex_on_e "deferrable: an UPDATE brings it back under the WHERE" "UPDATE flex SET live = true WHERE id = 23"
flex_on_e "deferrable: one UPDATE swaps two values" "UPDATE flex SET note = CASE id WHEN 3 THEN 'n4' ELSE 'n3' END WHERE id IN (3, 4)"
flex_on_e "deferrable: a circle moves onto an inherited one of its size" "UPDATE flex SET c = circle(point(30, 0), 1) WHERE id = 4"
flex_on_e "deferrable: an UPDATE of the column that a generated column of the constraint is computed from" "UPDATE flex SET a = 4 WHERE id = 3"
flex_on_e "deferrable: an upsert's DO UPDATE takes an inherited value" "INSERT INTO flex (id) VALUES (5) ON CONFLICT (id) DO UPDATE SET note = 'N6'"
check "deferrable: DO NOTHING without a target, also on a table with a statement trigger, as on a table" \
  "$(code e -c "INSERT INTO flex (id, note) VALUES (24, 'n24') ON CONFLICT DO NOTHING")|$(code e -c "INSERT INTO noted VALUES (2, 1) ON CONFLICT DO NOTHING")" "55000|55000"
flex_ddl "deferrable: RENAME CONSTRAINT with its check pending, the overlap gone before COMMIT" \
  "BEGIN; UPDATE flex SET r = '[30,35)' WHERE id = 5; ALTER TABLE flex RENAME CONSTRAINT flex_r TO flex_range; UPDATE flex SET r = '[50,55)' WHERE id = 5; COMMIT"
flex_ddl "deferrable: ALTER INDEX ... RENAME with its check pending, the overlap left" \
  "BEGIN; UPDATE flex SET r = '[30,35)' WHERE id = 5; ALTER INDEX flex_range RENAME TO flex_r; COMMIT"
flex_on_e "deferrable: after the renames the new name is the one SET CONSTRAINTS knows" "SET CONSTRAINTS flex_r DEFERRED; SET CONSTRAINTS flex_range IMMEDIATE"
flex_ddl "deferrable: DROP CONSTRAINT with its check pending" "BEGIN; UPDATE flex SET r = '[30,35)' WHERE id = 5; ALTER TABLE flex DROP CONSTRAINT flex_range"
flex_ddl "deferrable: DROP CONSTRAINT after a write that overlaps nothing" "BEGIN; UPDATE flex SET r = '[900,905)' WHERE id = 5; ALTER TABLE flex DROP CONSTRAINT flex_range; ROLLBACK"
flex_ddl "deferrable: ALTER COLUMN ... TYPE keeps the constraint" "ALTER TABLE flex ALTER COLUMN note TYPE varchar(20)"
flex_on_e "deferrable: after ALTER COLUMN ... TYPE, SET CONSTRAINTS <name> DEFERRED defers" \
  "BEGIN; SET CONSTRAINTS flex_note DEFERRED; INSERT INTO flex (id, note) VALUES (25, 'w'), (26, 'W'); UPDATE flex SET note = 'v' WHERE id = 26; COMMIT"
check "deferrable: LIKE ... INCLUDING ALL copies it as from a table" \
  "$(q -c "CREATE TEMP TABLE copied (LIKE flex INCLUDING ALL)" -c "SELECT pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid = 'copied'::regclass AND contype = 'x' ORDER BY 1")" \
  "$(q -c "CREATE TEMP TABLE copied (LIKE twin.flex INCLUDING ALL)" -c "SELECT pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid = 'copied'::regclass AND contype = 'x' ORDER BY 1")"
check "deferrable: COMMENT ON CONSTRAINT shows on the table's constraint" \
  "$(q -c "COMMENT ON CONSTRAINT flex_c ON flex IS 'apart'" -c "SELECT obj_description(oid, 'pg_constraint') FROM pg_constraint WHERE conrelid = 'flex'::regclass AND conname = 'flex_c'")" "apart"
on e -c "INSERT INTO flex (id, r) VALUES (40, '[400,410)')" >/dev/null
on d -c "INSERT INTO flex (id, r) VALUES (41, '[405,406)')" >/dev/null
check "deferrable: merge into a branch refuses a result with an overlap, at once" "$(code main -c "BEGIN" -c "SELECT rowbranch.merge('e')")" "23P01"
check "deferrable: merge into main refuses a result with an overlap" \
  "$(on main -c "INSERT INTO flex (id, r) VALUES (42, '[405,406)')" >/dev/null; code main -c "SELECT rowbranch.merge('d')")" "23P01"
check "deferrable: the refused merges change nothing" "$(on d -c "SELECT count(*) FROM flex WHERE r && '[400,410)'")|$(on main -c "SELECT string_agg(id::text, ' ') FROM flex WHERE r && '[400,410)'")" "1|42"
check "deferrable: both merges once the ranges are free" \
  "$(on d -c "DELETE FROM flex WHERE id = 41" >/dev/null; on main -c "DELETE FROM flex WHERE id = 42" -c "SELECT rowbranch.merge('e') > 0" -c "SELECT rowbranch.merge('d') > 0" -c "SELECT string_agg(id::text, ' ') FROM flex WHERE r && '[400,410)'")" "t
t
40"
q -c "SELECT rowbranch.create_branch('g')" -c "SELECT rowbranch.create_branch('h', 'g')" -c "SET rowbranch.branch = 'g'" -c "UPDATE flex SET live = false WHERE id = 1" -c "RESET rowbranch.branch" >/dev/null
check "deferrable: ADD refused while a branch holds a row that conflicts with one it inherits" "$(code main -c "ALTER TABLE flex ADD EXCLUDE (live WITH =) WHERE (id < 3 AND NOT live OR id = 23) DEFERRABLE")" "23P01"
for b in h g e d; do q -c "SELECT rowbranch.drop_branch('$b')" >/dev/null; done
check "deferrable: disable() gives the table its constraints as they were" \
  "$(q -c "SELECT rowbranch.disable('flex')" -c "SELECT conname || ' ' || pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid = 'flex'::regclass AND contype = 'x' ORDER BY 1")" \
  "
$(q -c "SELECT conname || ' ' || pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid = 'twin.flex'::regclass AND contype = 'x' ORDER BY 1")"

q -c "CREATE TABLE many (id int PRIMARY KEY, r int4range, v int, CONSTRAINT many_r EXCLUDE USING gist (r WITH &&), CONSTRAINT many_v EXCLUDE (v WITH =))" \
  -c "CREATE INDEX many_low ON many USING gist (int4range(id, id + 1))" \
  -c "INSERT INTO many SELECT k, int4range(k * 10, k * 10 + 5), k FROM generate_series(1, 2000) k" \
  -c "SELECT rowbranch.enable('many')" -c "SELECT rowbranch.create_branch('w')" \
  -c "UPDATE many SET r = int4range(id * 10 + 500000, id * 10 + 500005), v = id + 50000 WHERE id <= 1000" >/dev/null
base_bodies() {
  q -c "SELECT string_agg(rowbranch.index_body(i.indexrelid), ' | ' ORDER BY rowbranch.index_body(i.indexrelid)) FROM rowbranch.enabled e JOIN pg_index i ON i.indrelid = e.base_rel
         WHERE e.user_rel = 'many'::regclass AND NOT i.indisprimary"
}
reads_at_most() {
  local out
  out=$(on w -v ON_ERROR_STOP=1 -c "BEGIN" -c "$3" \
    -c "SELECT sum(coalesce(s.seq_tup_read, 0) + coalesce(s.idx_tup_fetch, 0)) FROM pg_stat_xact_all_tables s JOIN rowbranch.enabled e ON s.relid IN (e.data_rel, e.base_rel)
         WHERE e.user_rel = 'many'::regclass" -c "ROLLBACK")
  check "$1" "$([[ $out =~ ^[0-9]+$ ]] && [ "$out" -le "$2" ] && echo yes || echo "$out")" "yes"
}
check "base_<n> has a copy of each exclusion constraint's index, beside the copy of the table's own index" "$(base_bodies)" \
  "USING btree (rb_branch, v) WHERE (NOT rb_dead) | USING gist (int4range(id, (id + 1))) | USING gist (int4range(rb_branch, rb_branch, '[]'::text), r) WHERE (NOT rb_dead)"
for state in "without statistics" "after ANALYZE"; do
  [ "$state" = "after ANALYZE" ] && q -c "ANALYZE many" >/dev/null
  reads_at_most "$state: an INSERT of 500 rows on a branch reads few of the 2,000 it inherits for each" 5000 \
    "INSERT INTO many SELECT k, int4range(k * 10, k * 10 + 5), k FROM generate_series(2001, 2500) k"
  reads_at_most "$state: an UPDATE of 500 rows on a branch reads few of them too" 10000 "UPDATE many SET r = int4range(id * 10 + 900000, id * 10 + 900005), v = id + 90000 WHERE id > 1500"
  reads_at_most "$state: an INSERT of no row on a branch reads no inherited row" 0 "INSERT INTO many SELECT 1, NULL::int4range, NULL::int WHERE false"
  check "$state: a row that overlaps a version main has replaced, one that holds its value, one in the place of the new version" \
    "$(code w -c "INSERT INTO many VALUES (9000, '[41,42)', 9000)")|$(code w -c "INSERT INTO many VALUES (9000, '[800000,800001)', 4)")|$(on w -c "BEGIN" -c "INSERT INTO many VALUES (9000, '[500041,500042)', 50004) RETURNING id" -c "ROLLBACK")" \
    "23P01|23P01|9000"
  check "$state: the last of 51 rows overlaps an inherited row" \
    "$(code w -c "INSERT INTO many SELECT 9000 + k, int4range(700000 + k * 10, 700005 + k * 10), 9000 + k FROM generate_series(1, 50) k UNION ALL SELECT 9999, '[18001,18002)', 9999")" "23P01"
done
q -c "ALTER TABLE many ADD CONSTRAINT many_id EXCLUDE ((id * 2) WITH =) WHERE (v > 0)" -c "ALTER TABLE many RENAME COLUMN r TO span" >/dev/null
check "the copies follow ADD EXCLUDE and RENAME COLUMN" "$(base_bodies)" \
  "USING btree (rb_branch, ((id * 2))) WHERE ((NOT rb_dead) AND (v > 0)) | USING btree (rb_branch, v) WHERE (NOT rb_dead) | USING gist (int4range(id, (id + 1))) | USING gist (int4range(rb_branch, rb_branch, '[]'::text), span) WHERE (NOT rb_dead)"
q -c "ALTER TABLE many DROP CONSTRAINT many_id" -c "ALTER TABLE many DROP CONSTRAINT many_r" -c "ALTER TABLE many DROP COLUMN v" >/dev/null
check "DROP CONSTRAINT and DROP COLUMN take the copies, and not the copy of the table's own index" "$(base_bodies)" "USING gist (int4range(id, (id + 1)))"
q -c "SELECT rowbranch.drop_branch('w')" >/dev/null

SPANS="id int PRIMARY KEY, r int4range, p point, t text, c inet, n int, CONSTRAINT spans_r EXCLUDE USING spgist (r WITH &&) WHERE (n > 0), CONSTRAINT spans_p EXCLUDE USING spgist (p kd_point_ops WITH ~=) DEFERRABLE"
q -c "CREATE SCHEMA twin_s" -c "CREATE TABLE spans ($SPANS)" -c "CREATE TABLE twin_s.spans ($SPANS)" \
  -c "INSERT INTO spans VALUES (1, '[0,10)', '(1,1)', 'a', '10.0.0.0/24', 1)" -c "INSERT INTO twin_s.spans VALUES (1, '[0,10)', '(1,1)', 'a', '10.0.0.0/24', 1)" >/dev/null
check "spgist: enable() accepts it" "$(q -c "SELECT rowbranch.enable('spans')" -c "SELECT rowbranch.create_branch('f')")" ""
both() {
  local statement=$2
  check "spgist: $1" "$(on main -v VERBOSITY=verbose -c "$statement" | grep -E '^(ERROR|HINT)|^[0-9]')" \
    "$(q -v VERBOSITY=verbose -c "SET search_path = twin_s, public" -c "$statement" | grep -E '^(ERROR|HINT)|^[0-9]')"
}
both "ADD EXCLUDE on inet" "ALTER TABLE spans ADD CONSTRAINT spans_c EXCLUDE USING spgist (c WITH &&)"
both "ADD EXCLUDE on text, INCLUDE, fillfactor" "ALTER TABLE spans ADD CONSTRAINT spans_t EXCLUDE USING spgist (t WITH =) INCLUDE (n) WITH (fillfactor = 70)"
both "ADD EXCLUDE on an expression" "ALTER TABLE spans ADD EXCLUDE USING spgist ((r * int4range(0, 100)) WITH -|-)"
both "two columns" "ALTER TABLE spans ADD EXCLUDE USING spgist (r WITH &&, p WITH ~=)"
both "DESC" "ALTER TABLE spans ADD EXCLUDE USING spgist (r DESC WITH &&)"
both "a type without an operator class" "ALTER TABLE spans ADD EXCLUDE USING spgist (n WITH =)"
both "an operator class that does not exist" "ALTER TABLE spans ADD EXCLUDE USING spgist (r no_ops WITH &&)"
both "an operator that does not commute" "ALTER TABLE spans ADD EXCLUDE USING spgist (r WITH <<)"
both "an operator outside the operator family" "ALTER TABLE spans ADD EXCLUDE USING spgist (t WITH <>)"
both "a storage parameter of another index type" "ALTER TABLE spans ADD EXCLUDE USING spgist (r WITH &&) WITH (buffering = off)"
check "spgist: a column that does not exist" "$(code main -c "ALTER TABLE spans ADD EXCLUDE USING spgist (nosuch WITH &&)")" "42703"
both "type change to a type without an operator class" "ALTER TABLE spans ALTER t TYPE int USING 1"
both "type change of a column with a named operator class" "ALTER TABLE spans ALTER p TYPE box USING box(p, p)"
both "type change that keeps the constraint" "ALTER TABLE spans ALTER t TYPE varchar(20)"
check "spgist: ADD EXCLUDE with an operator that only an spgist operator class has" "$(code main -c "ALTER TABLE spans ADD EXCLUDE USING spgist (t own_ops WITH ===)")" "0A000"
check "spgist: each constraint against an inherited row on f" \
  "$(for row in "'[5,6)', NULL, NULL, NULL, 1" "NULL, '(1,1)', NULL, NULL, 1" "NULL, NULL, 'a', NULL, 1" "NULL, NULL, NULL, '10.0.0.7', 1" "'[10,12)', NULL, NULL, NULL, 0"; do code f -c "INSERT INTO spans VALUES (2, $row)"; done | tr '\n' ' ')" \
  "23P01 23P01 23P01 23P01 23P01 "
check "spgist: the WHERE and the deferrable constraint on f" \
  "$(on f -c "BEGIN" -c "INSERT INTO spans VALUES (3, '[5,6)', NULL, NULL, NULL, 0) RETURNING id" -c "SET CONSTRAINTS spans_p DEFERRED" -c "INSERT INTO spans VALUES (4, NULL, '(1,1)', NULL, NULL, 1) RETURNING id" -c "DELETE FROM spans WHERE id = 1" -c "COMMIT" -c "SELECT string_agg(id::text, ',' ORDER BY id) FROM spans" | tr '\n' ' ')" \
  "3 4 3,4 "
definitions() { q -c "SELECT string_agg(conname || ' ' || pg_get_constraintdef(oid), '; ' ORDER BY conname) FROM pg_constraint WHERE contype = 'x' AND conrelid = '$1'::regclass"; }
check "spgist: LIKE ... INCLUDING ALL copies it as from a table" \
  "$(q -c "CREATE TABLE like_spans (LIKE spans INCLUDING ALL)"; definitions like_spans | sed 's/like_spans_[a-z0-9_]* //g')" \
  "$(q -c "CREATE TABLE twin_s.like_spans (LIKE twin_s.spans INCLUDING ALL)"; definitions twin_s.like_spans | sed 's/like_spans_[a-z0-9_]* //g')"
q -c "ALTER INDEX spans_t SET (deduplicate_items = off)" >/dev/null
both "RENAME CONSTRAINT" "ALTER TABLE spans RENAME CONSTRAINT spans_p TO spans_spot"
both "ALTER INDEX RENAME" "ALTER INDEX spans_c RENAME TO spans_net"
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_exclusion_copy" -c "CREATE DATABASE rb_exclusion_copy"
pg_dump -d rb_exclusion 2>/dev/null | psql -X -q -d rb_exclusion_copy >/dev/null 2>&1
check "spgist: on f after a dump and restore" \
  "$(PGDATABASE=rb_exclusion_copy; code f -c "INSERT INTO spans VALUES (9, NULL, '(1,1)', NULL, NULL, 1)"; code main -c "INSERT INTO spans VALUES (9, '[5,6)', NULL, NULL, NULL, 1)"; code main -c "INSERT INTO spans VALUES (9, NULL, NULL, 'a', NULL, 1)"; on f -c "INSERT INTO spans VALUES (9, '[8,9)', NULL, NULL, NULL, 1) RETURNING id")" \
  "$(printf '23P01\n23P01\n23P01\n9')"
for database in rb_exclusion_copy rb_exclusion; do
  PGDATABASE=$database
  for b in $(q -c "SELECT name FROM rowbranch.branches() WHERE name <> 'main'"); do q -c "SELECT rowbranch.drop_branch('$b')" >/dev/null; done
  q -c "SELECT rowbranch.disable('spans')" >/dev/null
  check "spgist: disable() in $database gives the table its constraints as they were" "$(definitions spans)" "$(definitions twin_s.spans)"
done
psql -X -q -d postgres -c "DROP DATABASE rb_exclusion_copy"
exit $status
