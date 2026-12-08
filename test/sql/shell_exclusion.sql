\set VERBOSITY sqlstate
\set SHOW_CONTEXT never
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_exclusion;
DROP ROLE IF EXISTS rb_excl_owner;
CREATE ROLE rb_excl_owner LOGIN;
CREATE DATABASE rb_exclusion;
\c rb_exclusion :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE partial (id int PRIMARY KEY, r int4range, v int, CONSTRAINT partial_x EXCLUDE USING gist (r WITH &&) WHERE (id > 0));
CREATE TABLE expr (id int PRIMARY KEY, r int4range, v int, CONSTRAINT expr_x EXCLUDE ((v % 10) WITH =));
CREATE TABLE hashed (id int PRIMARY KEY, r int4range, v int, CONSTRAINT hashed_x EXCLUDE USING hash (v WITH =));
INSERT INTO partial VALUES (1, '[0,10)', 1), (-1, '[0,10)', 1);
INSERT INTO expr VALUES (1, NULL, 1);
INSERT INTO hashed VALUES (1, NULL, 1);
CREATE OPERATOR === (LEFTARG = text, RIGHTARG = text, FUNCTION = texteq, COMMUTATOR = ===);
CREATE OPERATOR CLASS own_ops FOR TYPE text USING spgist AS OPERATOR 3 ===, FUNCTION 1 spg_text_config(internal, internal), FUNCTION 2 spg_text_choose(internal, internal), FUNCTION 3 spg_text_picksplit(internal, internal), FUNCTION 4 spg_text_inner_consistent(internal, internal), FUNCTION 5 spg_text_leaf_consistent(internal, internal);
CREATE TABLE boxed (id int PRIMARY KEY, b text, EXCLUDE USING spgist (b own_ops WITH ===));
CREATE TABLE soft (id int PRIMARY KEY, r int4range, gone boolean NOT NULL DEFAULT false, note text);
INSERT INTO soft VALUES (1, '[0,10)', false, 'a'), (2, '[20,30)', true, 'b');
\o
\c
\set VERBOSITY default
SELECT rowbranch.enable('boxed');
\set VERBOSITY sqlstate
\c
SELECT relkind::text || ' ' || relnamespace::regnamespace FROM pg_class WHERE relname = 'boxed';
\c
SELECT rowbranch.enable(t) FROM unnest(ARRAY['partial', 'expr', 'hashed', 'soft']::regclass[]) t \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE codes (id int PRIMARY KEY, v int, EXCLUDE USING btree (v WITH =));
INSERT INTO codes VALUES (1, 1), (2, 2);
CREATE TABLE boxes (id int PRIMARY KEY, a int4range, b int4range, CONSTRAINT boxes_apart EXCLUDE USING gist (a WITH &&, b WITH &&));
INSERT INTO boxes VALUES (1, '[0,10)', '[0,10)'), (6, '[20,30)', '[20,30)');
CREATE TABLE slots (id int PRIMARY KEY, r int4range, note text, CONSTRAINT slots_apart EXCLUDE USING gist (r WITH &&));
INSERT INTO slots VALUES (1, '[1,5)', 'a'), (2, '[10,20)', 'b'), (3, '[30,40)', 'c');
CREATE TABLE rooms (id int PRIMARY KEY, r int4range, EXCLUDE USING gist (r WITH &&));
INSERT INTO rooms VALUES (1, '[0,10)'), (2, '[10,20)');
SELECT rowbranch.enable('codes');
SELECT rowbranch.enable('boxes');
SELECT rowbranch.enable('slots');
SELECT rowbranch.enable('rooms');
SELECT rowbranch.create_branch('f', 'main');
SELECT rowbranch.create_branch('g', 'main');
\o
\c
SET rowbranch.branch = 'f';
INSERT INTO partial VALUES (2, '[5,6)', 2);
\c
SET rowbranch.branch = 'f';
INSERT INTO partial VALUES (-2, '[5,6)', 2) RETURNING id;
\c
SET rowbranch.branch = 'f';
INSERT INTO expr VALUES (2, NULL, 11);
\c
SET rowbranch.branch = 'f';
INSERT INTO expr VALUES (3, NULL, 12) RETURNING id;
\c
SET rowbranch.branch = 'f';
INSERT INTO hashed VALUES (2, NULL, 1);
\c
SET rowbranch.branch = 'f';
INSERT INTO codes VALUES (3, 1);
\c
SET rowbranch.branch = 'g';
INSERT INTO codes VALUES (3, 5) RETURNING id;
\c
SET rowbranch.branch = 'f';
INSERT INTO codes VALUES (4, 5) RETURNING id;
\c
SET rowbranch.branch = 'f';
DELETE FROM codes WHERE id = 2;
INSERT INTO codes VALUES (5, 2) RETURNING id;
\c
SET rowbranch.branch = 'main';
INSERT INTO codes VALUES (6, 2);
\c
SET rowbranch.branch = 'f';
INSERT INTO boxes VALUES (2, '[5,15)', '[10,20)') RETURNING id;
\c
SET rowbranch.branch = 'f';
INSERT INTO boxes VALUES (3, '[5,15)', '[5,15)');
\c
SET rowbranch.branch = 'g';
UPDATE boxes SET a = '[25,26)', b = '[25,26)' WHERE id = 1;
\c
SET rowbranch.branch = 'g';
UPDATE boxes SET a = '[25,26)' WHERE id = 1;
SELECT a || b::text FROM boxes WHERE id = 1;
\c
SET rowbranch.branch = 'f';
INSERT INTO rooms VALUES (3, '[5,6)') ON CONFLICT DO NOTHING RETURNING id;
SELECT count(*) FROM rooms;
\c
SET rowbranch.branch = 'f';
INSERT INTO rooms VALUES (4, '[30,40)'), (5, '[35,36)'), (6, '[50,51)') ON CONFLICT DO NOTHING RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
INSERT INTO rooms VALUES (7, '[35,36)') ON CONFLICT DO NOTHING RETURNING id;
\c
SET rowbranch.branch = 'f';
DELETE FROM rooms WHERE id = 2;
INSERT INTO rooms VALUES (8, '[12,13)') ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('p', 'main');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'p';
UPDATE slots SET note = note || '!' WHERE id IN (1, 2);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('s', 'p');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 's';
UPDATE slots SET r = '[50,60)' WHERE id = 1;
UPDATE slots SET r = '[1,5)' WHERE id = 2;
UPDATE slots SET r = '[10,20)' WHERE id = 1;
\o
\c
SELECT rowbranch.merge('s');
\c
SET rowbranch.branch = 'p';
SELECT string_agg(id || r::text, ' ' ORDER BY id) FROM slots;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('t', 'p');
INSERT INTO slots VALUES (20, '[100,110)', 'm');
SELECT rowbranch.merge('p');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 't';
INSERT INTO slots VALUES (30, '[105,108)', 't');
\o
\c
\set VERBOSITY default
SELECT rowbranch.merge('t');
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'main';
SELECT rowbranch.merge('t');
\c
SELECT count(*) FROM rowbranch.conflicts('t');
\c
SET rowbranch.branch = 'p';
SELECT string_agg(id || r::text, ' ' ORDER BY id) FROM slots;
\c
SELECT count(*) FROM rowbranch.diff('t');
\c
SET rowbranch.branch = 't';
UPDATE slots SET r = '[200,210)' WHERE id = 30;
RESET rowbranch.branch;
SELECT rowbranch.merge('t');
\c
SET rowbranch.branch = 'p';
SELECT string_agg(id || r::text, ' ' ORDER BY id) FROM slots;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.drop_branch('f');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.drop_branch('g');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.drop_branch('s');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.drop_branch('t');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.drop_branch('p');
\o
\c
SELECT rowbranch.disable('slots');
\c
SELECT conname || ' ' || pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid = 'slots'::regclass AND contype = 'x';
\c
SET rowbranch.branch = 'main';
INSERT INTO slots VALUES (40, '[2,3)', 'x');
\c
SET client_min_messages = warning;
\o /dev/null
CREATE SCHEMA other;
CREATE TABLE shifts (id int PRIMARY KEY, r int4range);
INSERT INTO shifts VALUES (1, '[0,10)'), (2, '[5,8)');
CREATE TABLE late (id int PRIMARY KEY, r int4range, v int);
INSERT INTO late VALUES (1, '[0,10)', 1), (2, '[20,30)', 2);
CREATE TABLE other.late (id int PRIMARY KEY, r int4range);
INSERT INTO other.late VALUES (1, '[0,10)');
SELECT rowbranch.enable(t) FROM unnest(ARRAY['shifts', 'late', 'other.late']::regclass[]) t;
SELECT rowbranch.create_branch('h');
UPDATE shifts SET r = '[100,110)' WHERE id = 1;
\o
\c
SET rowbranch.branch = 'main';
ALTER TABLE shifts ADD EXCLUDE USING gist (r WITH &&);
\c
SET rowbranch.branch = 'main';
ALTER TABLE late ADD EXCLUDE (rb_dead WITH =);
\c
SET rowbranch.branch = 'main';
ALTER TABLE late ADD EXCLUDE USING gist (r WITH &&);
SELECT conname FROM pg_constraint WHERE contype = 'x' AND conrelid = (SELECT data_rel FROM rowbranch.enabled WHERE user_rel = 'late'::regclass);
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
ALTER TABLE late ADD CONSTRAINT late_v EXCLUDE (v WITH =);
\o
\c
SET rowbranch.branch = 'h';
INSERT INTO late VALUES (3, '[40,50)', 1);
\c
SET rowbranch.branch = 'main';
ALTER TABLE other.late ADD CONSTRAINT late_r_excl EXCLUDE USING gist (r WITH &&);
ALTER TABLE other.late DROP CONSTRAINT late_r_excl;
SET rowbranch.branch = 'h';
INSERT INTO other.late VALUES (2, '[5,6)') RETURNING id;
\c
SET rowbranch.branch = 'h';
INSERT INTO late VALUES (4, '[5,6)', 4);
\c
SET rowbranch.branch = 'main';
ALTER TABLE rooms DROP CONSTRAINT rooms_r_excl;
SET rowbranch.branch = 'h';
INSERT INTO rooms VALUES (9, '[1,2)') RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('k');
SET rowbranch.branch = 'k';
INSERT INTO soft VALUES (3, '[5,6)', false, 'c');
\o
\c
SET rowbranch.branch = 'main';
ALTER TABLE soft ADD CONSTRAINT soft_live EXCLUDE USING gist (r WITH &&) WHERE (NOT gone);
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'k';
UPDATE soft SET gone = true WHERE id = 3;
\o
\c
SET rowbranch.branch = 'main';
ALTER TABLE soft ADD CONSTRAINT soft_live EXCLUDE USING gist (r WITH &&) WHERE (NOT gone);
\c
SET rowbranch.branch = 'k';
INSERT INTO soft VALUES (4, '[25,26)', false, 'd') RETURNING id;
\c
SET rowbranch.branch = 'k';
INSERT INTO soft VALUES (5, '[1,2)', false, 'e');
\c
SET rowbranch.branch = 'k';
UPDATE soft SET gone = false WHERE id = 3;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
ALTER TABLE soft ADD CONSTRAINT soft_note EXCLUDE USING hash (note WITH =);
\o
\c
SET rowbranch.branch = 'k';
INSERT INTO soft VALUES (6, '[40,41)', true, 'a');
\c
SET rowbranch.branch = 'main';
ALTER TABLE soft ADD EXCLUDE USING hash (note DESC WITH =);
\c
SET rowbranch.branch = 'main';
ALTER TABLE soft ADD EXCLUDE USING hash (note WITH =, id WITH =);
\c
SET rowbranch.branch = 'main';
ALTER TABLE soft ADD EXCLUDE (lower(note) WITH =);
SELECT conname FROM pg_constraint WHERE contype = 'x' AND conname LIKE 'soft_lower%' AND conrelid = (SELECT data_rel FROM rowbranch.enabled WHERE user_rel = 'soft'::regclass);
\c
SET rowbranch.branch = 'k';
INSERT INTO soft VALUES (7, '[50,51)', true, 'A');
\c
SET rowbranch.branch = 'main';
ALTER TABLE soft ADD EXCLUDE ((rb_seq + 1) WITH =);
\c
SET rowbranch.branch = 'k';
INSERT INTO soft VALUES (8, '[60,61)', true, 'A'), (9, '[21,22)', false, 'z') ON CONFLICT DO NOTHING RETURNING id;
\c
CREATE TABLE copied (LIKE soft INCLUDING ALL);
SELECT string_agg(pg_get_constraintdef(oid), '; ' ORDER BY pg_get_constraintdef(oid)) FROM pg_constraint WHERE conrelid = 'copied'::regclass AND contype = 'x';
\c
CREATE TEMP TABLE twin (id int, r int4range, gone boolean, note text, EXCLUDE USING gist (r WITH &&) WHERE (NOT gone), EXCLUDE USING hash (note WITH =), EXCLUDE (lower(note) WITH =));
SELECT string_agg(pg_get_constraintdef(oid), '; ' ORDER BY pg_get_constraintdef(oid)) FROM pg_constraint WHERE conrelid = 'twin'::regclass AND contype = 'x';
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('m');
SET rowbranch.branch = 'm';
INSERT INTO soft VALUES (12, '[85,86)', false, 'm2');
RESET rowbranch.branch;
INSERT INTO soft VALUES (11, '[80,90)', false, 'm1');
\o
\c
SET rowbranch.branch = 'main';
SELECT rowbranch.merge('m');
\c
SET rowbranch.branch = 'm';
UPDATE soft SET gone = true WHERE id = 12;
RESET rowbranch.branch;
SELECT rowbranch.merge('m');
\c
SET rowbranch.branch = 'main';
ALTER TABLE soft DROP CONSTRAINT soft_note;
ALTER TABLE soft DROP CONSTRAINT soft_lower_excl;
SET rowbranch.branch = 'k';
INSERT INTO soft VALUES (10, '[70,71)', true, 'A') RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE hashed RENAME CONSTRAINT hashed_x TO hashed_v;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.drop_branch('h');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.drop_branch('k');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.drop_branch('m');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.disable('partial');
\o
\c
SELECT conname || ' ' || pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid = 'partial'::regclass AND contype = 'x';
\c
CREATE TEMP TABLE twin (id int, r int4range, v int, CONSTRAINT partial_x EXCLUDE USING gist (r WITH &&) WHERE (id > 0));
SELECT conname || ' ' || pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid = 'twin'::regclass AND contype = 'x';
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.disable('expr');
\o
\c
SELECT conname || ' ' || pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid = 'expr'::regclass AND contype = 'x';
\c
CREATE TEMP TABLE twin (id int, r int4range, v int, CONSTRAINT expr_x EXCLUDE ((v % 10) WITH =));
SELECT conname || ' ' || pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid = 'twin'::regclass AND contype = 'x';
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.disable('hashed');
\o
\c
SELECT conname || ' ' || pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid = 'hashed'::regclass AND contype = 'x';
\c
CREATE TEMP TABLE twin (id int, r int4range, v int, CONSTRAINT hashed_v EXCLUDE USING hash (v WITH =));
SELECT conname || ' ' || pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid = 'twin'::regclass AND contype = 'x';
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE owned (id int PRIMARY KEY, n int);
ALTER TABLE owned OWNER TO rb_excl_owner;
SELECT rowbranch.enable('owned');
\o
\c rb_exclusion rb_excl_owner
SET rowbranch.branch = 'main';
ALTER TABLE owned ADD CONSTRAINT owned_n EXCLUDE (n WITH =);
\c
SET rowbranch.branch = 'main';
ALTER TABLE owned ADD EXCLUDE (n WITH =) WHERE (n > 0);
\c
SET rowbranch.branch = 'main';
ALTER TABLE owned ADD EXCLUDE USING hash (n WITH =);
\c
SET rowbranch.branch = 'main';
ALTER TABLE owned ADD EXCLUDE ((n + 1) WITH =);
\c
SET rowbranch.branch = 'main';
ALTER TABLE owned ADD COLUMN r int4range, ADD EXCLUDE USING gist (r WITH &&);
\c rb_exclusion :"boot"
SELECT count(*) FROM pg_constraint WHERE contype = 'x' AND conrelid = (SELECT data_rel FROM rowbranch.enabled WHERE user_rel = 'owned'::regclass);
\c
SELECT count(*) FROM pg_attribute WHERE attrelid = 'owned'::regclass AND attname = 'r';
\c
GRANT CREATE ON SCHEMA public TO rb_excl_owner;
\c rb_exclusion rb_excl_owner
ALTER TABLE owned ADD CONSTRAINT owned_n EXCLUDE (n WITH =);
INSERT INTO owned VALUES (1, 1);
\c
SET rowbranch.branch = 'main';
INSERT INTO owned VALUES (2, 1);
\c rb_exclusion :"boot"
REVOKE CREATE ON SCHEMA public FROM rb_excl_owner;
\c rb_exclusion rb_excl_owner
ALTER TABLE owned DROP CONSTRAINT owned_n;
INSERT INTO owned VALUES (2, 1) RETURNING id;
\c rb_exclusion :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE rings (id int PRIMARY KEY, c circle, area box, v int, CONSTRAINT rings_c EXCLUDE USING gist (c WITH &&)) \;
  INSERT INTO rings SELECT k, circle(point(k * 10, 0), 1), box(point(k * 10 + 1, 1), point(k * 10, 0)), k FROM generate_series(1, 4) k;
CREATE TABLE spots (id int PRIMARY KEY, p point, EXCLUDE USING gist (p WITH ~=));
INSERT INTO spots VALUES (1, '(1,1)'), (2, '(2,2)');
SELECT rowbranch.enable(t) FROM unnest(ARRAY['rings', 'spots']::regclass[]) t;
SELECT rowbranch.create_branch('d');
SELECT rowbranch.create_branch('e', 'd');
ALTER TABLE rings ADD CONSTRAINT rings_area EXCLUDE USING gist (area WITH &&);
SET search_path = twin;
CREATE SCHEMA twin;
CREATE TABLE rings (id int PRIMARY KEY, c circle, area box, v int, CONSTRAINT rings_c EXCLUDE USING gist (c WITH &&)) \;
  INSERT INTO rings SELECT k, circle(point(k * 10, 0), 1), box(point(k * 10 + 1, 1), point(k * 10, 0)), k FROM generate_series(1, 4) k;
ALTER TABLE rings ADD CONSTRAINT rings_area EXCLUDE USING gist (area WITH &&);
\o
\c
SET rowbranch.branch = 'e';
UPDATE rings SET c = circle(point(20, 0), 1) WHERE id = 1;
SELECT * FROM rings ORDER BY id;
\c
SET search_path = twin;
UPDATE rings SET c = circle(point(20, 0), 1) WHERE id = 1;
SELECT * FROM rings ORDER BY id;
\c
SET rowbranch.branch = 'e';
UPDATE rings SET c = circle(point(90, 0), 1) WHERE id = 1 RETURNING id;
SELECT * FROM rings ORDER BY id;
\c
SET search_path = twin;
UPDATE rings SET c = circle(point(90, 0), 1) WHERE id = 1 RETURNING id;
SELECT * FROM rings ORDER BY id;
\c
SET rowbranch.branch = 'e';
UPDATE rings SET c = circle(point(30, 0), 1) WHERE id = 1;
SELECT * FROM rings ORDER BY id;
\c
SET search_path = twin;
UPDATE rings SET c = circle(point(30, 0), 1) WHERE id = 1;
SELECT * FROM rings ORDER BY id;
\c
SET rowbranch.branch = 'e';
UPDATE rings SET c = circle(point(10, 0), 1) WHERE id = 2 RETURNING id;
SELECT * FROM rings ORDER BY id;
\c
SET search_path = twin;
UPDATE rings SET c = circle(point(10, 0), 1) WHERE id = 2 RETURNING id;
SELECT * FROM rings ORDER BY id;
\c
SET rowbranch.branch = 'e';
UPDATE rings SET c = s.c FROM (SELECT circle(point(40, 0), 1) AS c) s WHERE id = 3;
SELECT * FROM rings ORDER BY id;
\c
SET search_path = twin;
UPDATE rings SET c = s.c FROM (SELECT circle(point(40, 0), 1) AS c) s WHERE id = 3;
SELECT * FROM rings ORDER BY id;
\c
SET rowbranch.branch = 'e';
INSERT INTO rings (id) VALUES (3) ON CONFLICT (id) DO UPDATE SET c = circle(point(40, 0), 1);
SELECT * FROM rings ORDER BY id;
\c
SET search_path = twin;
INSERT INTO rings (id) VALUES (3) ON CONFLICT (id) DO UPDATE SET c = circle(point(40, 0), 1);
SELECT * FROM rings ORDER BY id;
\c
SET rowbranch.branch = 'e';
MERGE INTO rings USING (VALUES (3)) s(id) ON s.id = rings.id WHEN MATCHED THEN UPDATE SET c = circle(point(40, 0), 1);
SELECT * FROM rings ORDER BY id;
\c
SET search_path = twin;
MERGE INTO rings USING (VALUES (3)) s(id) ON s.id = rings.id WHEN MATCHED THEN UPDATE SET c = circle(point(40, 0), 1);
SELECT * FROM rings ORDER BY id;
\c
SET rowbranch.branch = 'e';
UPDATE rings SET id = 33, c = circle(point(40, 0), 1) WHERE id = 3;
SELECT * FROM rings ORDER BY id;
\c
SET search_path = twin;
UPDATE rings SET id = 33, c = circle(point(40, 0), 1) WHERE id = 3;
SELECT * FROM rings ORDER BY id;
\c
SET rowbranch.branch = 'e';
UPDATE rings SET v = 30, c = c WHERE id = 3 RETURNING id;
SELECT * FROM rings ORDER BY id;
\c
SET search_path = twin;
UPDATE rings SET v = 30, c = c WHERE id = 3 RETURNING id;
SELECT * FROM rings ORDER BY id;
\c
SET rowbranch.branch = 'e';
UPDATE rings SET area = box(point(41, 1), point(40, 0)) WHERE id = 1;
SELECT * FROM rings ORDER BY id;
\c
SET search_path = twin;
UPDATE rings SET area = box(point(41, 1), point(40, 0)) WHERE id = 1;
SELECT * FROM rings ORDER BY id;
\c
SET rowbranch.branch = 'e';
UPDATE spots SET p = '(2,2)' WHERE id = 1;
\c
SET rowbranch.branch = 'e';
UPDATE spots SET p = '(3,3)' WHERE id = 1 RETURNING p;
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE spots DROP CONSTRAINT spots_p_excl;
INSERT INTO rings VALUES (20, circle(point(400, 0), 1), NULL, 20);
SELECT rowbranch.create_branch('x');
SELECT rowbranch.create_branch('y', 'x');
INSERT INTO rings VALUES (21, circle(point(500, 0), 1), NULL, 21);
SET rowbranch.branch = 'x';
UPDATE rings SET v = 1 WHERE id = 1;
RESET rowbranch.branch;
SELECT rowbranch.merge('x');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'y';
UPDATE rings SET c = circle(point(500, 0), 1) WHERE id = 20;
\o
\c
SET rowbranch.branch = 'main';
SELECT rowbranch.merge('y');
\c
SET rowbranch.branch = 'y';
UPDATE rings SET c = circle(point(600, 0), 1) WHERE id = 20;
RESET rowbranch.branch;
SELECT rowbranch.merge('y');
SET rowbranch.branch = 'x';
SELECT c FROM rings WHERE id = 20;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.drop_branch('y');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.drop_branch('x');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.drop_branch('e');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.drop_branch('d');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE FUNCTION nothing() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RETURN NULL; END $$;
CREATE TABLE noted (id int PRIMARY KEY, n int, EXCLUDE (n WITH =) DEFERRABLE);
INSERT INTO noted VALUES (1, 1);
CREATE TRIGGER noted_insert AFTER INSERT ON noted FOR EACH STATEMENT EXECUTE FUNCTION nothing();
SELECT rowbranch.enable('noted');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE flex (id int PRIMARY KEY, r int4range, note text, c circle, live boolean NOT NULL DEFAULT true, a int,
  twice int GENERATED ALWAYS AS (a * 2) STORED, CONSTRAINT flex_r EXCLUDE USING gist (r WITH &&) DEFERRABLE INITIALLY DEFERRED,
  CONSTRAINT flex_twice EXCLUDE (twice WITH =) DEFERRABLE) \;
  INSERT INTO flex (id, r, note, c, a) SELECT k, int4range(k * 10, k * 10 + 5), 'n' || k, circle(point(k * 10, 0), 1), k FROM generate_series(1, 6) k;
SELECT rowbranch.enable('flex');
SELECT rowbranch.create_branch('d');
SELECT rowbranch.create_branch('e', 'd');
SET search_path = twin;
CREATE TABLE flex (id int PRIMARY KEY, r int4range, note text, c circle, live boolean NOT NULL DEFAULT true, a int,
  twice int GENERATED ALWAYS AS (a * 2) STORED, CONSTRAINT flex_r EXCLUDE USING gist (r WITH &&) DEFERRABLE INITIALLY DEFERRED,
  CONSTRAINT flex_twice EXCLUDE (twice WITH =) DEFERRABLE) \;
  INSERT INTO flex (id, r, note, c, a) SELECT k, int4range(k * 10, k * 10 + 5), 'n' || k, circle(point(k * 10, 0), 1), k FROM generate_series(1, 6) k;
\o
\c
ALTER TABLE flex ADD CONSTRAINT flex_note EXCLUDE (lower(note) WITH =) WHERE (live) DEFERRABLE;
\c
SET search_path = twin;
ALTER TABLE flex ADD CONSTRAINT flex_note EXCLUDE (lower(note) WITH =) WHERE (live) DEFERRABLE;
\c
ALTER TABLE flex ADD CONSTRAINT flex_c EXCLUDE USING gist (c WITH &&) DEFERRABLE;
\c
SET search_path = twin;
ALTER TABLE flex ADD CONSTRAINT flex_c EXCLUDE USING gist (c WITH &&) DEFERRABLE;
\c
SET rowbranch.branch = 'e';
BEGIN \; INSERT INTO flex (id, r) VALUES (20, '[11,12)') RETURNING 'stored' \; COMMIT;
SELECT id, r, note, c, live, twice FROM flex ORDER BY id;
\c
SET search_path = twin;
BEGIN \; INSERT INTO flex (id, r) VALUES (20, '[11,12)') RETURNING 'stored' \; COMMIT;
SELECT id, r, note, c, live, twice FROM flex ORDER BY id;
\c
SET rowbranch.branch = 'e';
BEGIN \; UPDATE flex SET r = '[20,25)' WHERE id = 1 \; UPDATE flex SET r = '[10,15)' WHERE id = 2 \; COMMIT;
SELECT id, r, note, c, live, twice FROM flex ORDER BY id;
\c
SET search_path = twin;
BEGIN \; UPDATE flex SET r = '[20,25)' WHERE id = 1 \; UPDATE flex SET r = '[10,15)' WHERE id = 2 \; COMMIT;
SELECT id, r, note, c, live, twice FROM flex ORDER BY id;
\c
SET rowbranch.branch = 'e';
BEGIN \; INSERT INTO flex (id, r) VALUES (20, '[11,12)') RETURNING 'stored' \; COMMIT;
SELECT id, r, note, c, live, twice FROM flex ORDER BY id;
\c
SET search_path = twin;
BEGIN \; INSERT INTO flex (id, r) VALUES (20, '[11,12)') RETURNING 'stored' \; COMMIT;
SELECT id, r, note, c, live, twice FROM flex ORDER BY id;
\c
SET rowbranch.branch = 'e';
BEGIN \; INSERT INTO flex (id, r) VALUES (20, '[31,32)') \; UPDATE flex SET id = 21 WHERE id = 20 \; COMMIT;
SELECT id, r, note, c, live, twice FROM flex ORDER BY id;
\c
SET search_path = twin;
BEGIN \; INSERT INTO flex (id, r) VALUES (20, '[31,32)') \; UPDATE flex SET id = 21 WHERE id = 20 \; COMMIT;
SELECT id, r, note, c, live, twice FROM flex ORDER BY id;
\c
SET rowbranch.branch = 'e';
BEGIN \; INSERT INTO flex (id, r) VALUES (20, '[31,32)') \; UPDATE flex SET r = '[101,102)' WHERE id = 20 \; COMMIT;
SELECT id, r, note, c, live, twice FROM flex ORDER BY id;
\c
SET search_path = twin;
BEGIN \; INSERT INTO flex (id, r) VALUES (20, '[31,32)') \; UPDATE flex SET r = '[101,102)' WHERE id = 20 \; COMMIT;
SELECT id, r, note, c, live, twice FROM flex ORDER BY id;
\c
SET rowbranch.branch = 'e';
BEGIN \; INSERT INTO flex (id, r) VALUES (22, '[31,32)') \; SET CONSTRAINTS flex_r IMMEDIATE;
SELECT id, r, note, c, live, twice FROM flex ORDER BY id;
\c
SET search_path = twin;
BEGIN \; INSERT INTO flex (id, r) VALUES (22, '[31,32)') \; SET CONSTRAINTS flex_r IMMEDIATE;
SELECT id, r, note, c, live, twice FROM flex ORDER BY id;
\c
SET rowbranch.branch = 'e';
BEGIN \; SET CONSTRAINTS ALL IMMEDIATE \; SET CONSTRAINTS flex_r DEFERRED \; UPDATE flex SET r = '[10,15)' WHERE id = 1 \; UPDATE flex SET r = '[20,25)' WHERE id = 2 \; COMMIT;
SELECT id, r, note, c, live, twice FROM flex ORDER BY id;
\c
SET search_path = twin;
BEGIN \; SET CONSTRAINTS ALL IMMEDIATE \; SET CONSTRAINTS flex_r DEFERRED \; UPDATE flex SET r = '[10,15)' WHERE id = 1 \; UPDATE flex SET r = '[20,25)' WHERE id = 2 \; COMMIT;
SELECT id, r, note, c, live, twice FROM flex ORDER BY id;
\c
SET rowbranch.branch = 'e';
BEGIN \; INSERT INTO flex (id, note) VALUES (23, 'N3');
SELECT id, r, note, c, live, twice FROM flex ORDER BY id;
\c
SET search_path = twin;
BEGIN \; INSERT INTO flex (id, note) VALUES (23, 'N3');
SELECT id, r, note, c, live, twice FROM flex ORDER BY id;
\c
SET rowbranch.branch = 'e';
INSERT INTO flex (id, note, live) VALUES (23, 'N3', false);
SELECT id, r, note, c, live, twice FROM flex ORDER BY id;
\c
SET search_path = twin;
INSERT INTO flex (id, note, live) VALUES (23, 'N3', false);
SELECT id, r, note, c, live, twice FROM flex ORDER BY id;
\c
SET rowbranch.branch = 'e';
UPDATE flex SET live = true WHERE id = 23;
SELECT id, r, note, c, live, twice FROM flex ORDER BY id;
\c
SET search_path = twin;
UPDATE flex SET live = true WHERE id = 23;
SELECT id, r, note, c, live, twice FROM flex ORDER BY id;
\c
SET rowbranch.branch = 'e';
UPDATE flex SET note = CASE id WHEN 3 THEN 'n4' ELSE 'n3' END WHERE id IN (3, 4);
SELECT id, r, note, c, live, twice FROM flex ORDER BY id;
\c
SET search_path = twin;
UPDATE flex SET note = CASE id WHEN 3 THEN 'n4' ELSE 'n3' END WHERE id IN (3, 4);
SELECT id, r, note, c, live, twice FROM flex ORDER BY id;
\c
SET rowbranch.branch = 'e';
UPDATE flex SET c = circle(point(30, 0), 1) WHERE id = 4;
SELECT id, r, note, c, live, twice FROM flex ORDER BY id;
\c
SET search_path = twin;
UPDATE flex SET c = circle(point(30, 0), 1) WHERE id = 4;
SELECT id, r, note, c, live, twice FROM flex ORDER BY id;
\c
SET rowbranch.branch = 'e';
UPDATE flex SET a = 4 WHERE id = 3;
SELECT id, r, note, c, live, twice FROM flex ORDER BY id;
\c
SET search_path = twin;
UPDATE flex SET a = 4 WHERE id = 3;
SELECT id, r, note, c, live, twice FROM flex ORDER BY id;
\c
SET rowbranch.branch = 'e';
INSERT INTO flex (id) VALUES (5) ON CONFLICT (id) DO UPDATE SET note = 'N6';
SELECT id, r, note, c, live, twice FROM flex ORDER BY id;
\c
SET search_path = twin;
INSERT INTO flex (id) VALUES (5) ON CONFLICT (id) DO UPDATE SET note = 'N6';
SELECT id, r, note, c, live, twice FROM flex ORDER BY id;
\c
SET rowbranch.branch = 'e';
INSERT INTO flex (id, note) VALUES (24, 'n24') ON CONFLICT DO NOTHING;
\c
SET rowbranch.branch = 'e';
INSERT INTO noted VALUES (2, 1) ON CONFLICT DO NOTHING;
\c
BEGIN \; UPDATE flex SET r = '[30,35)' WHERE id = 5 \; ALTER TABLE flex RENAME CONSTRAINT flex_r TO flex_range \; UPDATE flex SET r = '[50,55)' WHERE id = 5 \; COMMIT;
\c
SET search_path = twin;
BEGIN \; UPDATE flex SET r = '[30,35)' WHERE id = 5 \; ALTER TABLE flex RENAME CONSTRAINT flex_r TO flex_range \; UPDATE flex SET r = '[50,55)' WHERE id = 5 \; COMMIT;
\c
BEGIN \; UPDATE flex SET r = '[30,35)' WHERE id = 5 \; ALTER INDEX flex_range RENAME TO flex_r \; COMMIT;
\c
SET search_path = twin;
BEGIN \; UPDATE flex SET r = '[30,35)' WHERE id = 5 \; ALTER INDEX flex_range RENAME TO flex_r \; COMMIT;
\c
SET rowbranch.branch = 'e';
SET CONSTRAINTS flex_r DEFERRED \; SET CONSTRAINTS flex_range IMMEDIATE;
SELECT id, r, note, c, live, twice FROM flex ORDER BY id;
\c
SET search_path = twin;
SET CONSTRAINTS flex_r DEFERRED \; SET CONSTRAINTS flex_range IMMEDIATE;
SELECT id, r, note, c, live, twice FROM flex ORDER BY id;
\c
BEGIN \; UPDATE flex SET r = '[30,35)' WHERE id = 5 \; ALTER TABLE flex DROP CONSTRAINT flex_range;
\c
SET search_path = twin;
BEGIN \; UPDATE flex SET r = '[30,35)' WHERE id = 5 \; ALTER TABLE flex DROP CONSTRAINT flex_range;
\c
BEGIN \; UPDATE flex SET r = '[900,905)' WHERE id = 5 \; ALTER TABLE flex DROP CONSTRAINT flex_range \; ROLLBACK;
\c
SET search_path = twin;
BEGIN \; UPDATE flex SET r = '[900,905)' WHERE id = 5 \; ALTER TABLE flex DROP CONSTRAINT flex_range \; ROLLBACK;
\c
ALTER TABLE flex ALTER COLUMN note TYPE varchar(20);
\c
SET search_path = twin;
ALTER TABLE flex ALTER COLUMN note TYPE varchar(20);
\c
SET rowbranch.branch = 'e';
BEGIN \; SET CONSTRAINTS flex_note DEFERRED \; INSERT INTO flex (id, note) VALUES (25, 'w'), (26, 'W') \; UPDATE flex SET note = 'v' WHERE id = 26 \; COMMIT;
SELECT id, r, note, c, live, twice FROM flex ORDER BY id;
\c
SET search_path = twin;
BEGIN \; SET CONSTRAINTS flex_note DEFERRED \; INSERT INTO flex (id, note) VALUES (25, 'w'), (26, 'W') \; UPDATE flex SET note = 'v' WHERE id = 26 \; COMMIT;
SELECT id, r, note, c, live, twice FROM flex ORDER BY id;
\c
CREATE TEMP TABLE copied (LIKE flex INCLUDING ALL);
SELECT pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid = 'copied'::regclass AND contype = 'x' ORDER BY 1;
\c
CREATE TEMP TABLE copied (LIKE twin.flex INCLUDING ALL);
SELECT pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid = 'copied'::regclass AND contype = 'x' ORDER BY 1;
\c
COMMENT ON CONSTRAINT flex_c ON flex IS 'apart';
SELECT obj_description(oid, 'pg_constraint') FROM pg_constraint WHERE conrelid = 'flex'::regclass AND conname = 'flex_c';
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'e';
INSERT INTO flex (id, r) VALUES (40, '[400,410)');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'd';
INSERT INTO flex (id, r) VALUES (41, '[405,406)');
\o
\c
SET rowbranch.branch = 'main';
BEGIN;
SELECT rowbranch.merge('e');
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
INSERT INTO flex (id, r) VALUES (42, '[405,406)');
\o
\c
SET rowbranch.branch = 'main';
SELECT rowbranch.merge('d');
\c
SET rowbranch.branch = 'd';
SELECT count(*) FROM flex WHERE r && '[400,410)';
\c
SET rowbranch.branch = 'main';
SELECT string_agg(id::text, ' ') FROM flex WHERE r && '[400,410)';
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'd';
DELETE FROM flex WHERE id = 41;
\o
\c
SET rowbranch.branch = 'main';
DELETE FROM flex WHERE id = 42;
SELECT rowbranch.merge('e') > 0;
SELECT rowbranch.merge('d') > 0;
SELECT string_agg(id::text, ' ') FROM flex WHERE r && '[400,410)';
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('g');
SELECT rowbranch.create_branch('h', 'g');
SET rowbranch.branch = 'g';
UPDATE flex SET live = false WHERE id = 1;
RESET rowbranch.branch;
\o
\c
SET rowbranch.branch = 'main';
ALTER TABLE flex ADD EXCLUDE (live WITH =) WHERE (id < 3 AND NOT live OR id = 23) DEFERRABLE;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.drop_branch('h');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.drop_branch('g');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.drop_branch('e');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.drop_branch('d');
\o
\c
SELECT rowbranch.disable('flex');
SELECT conname || ' ' || pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid = 'flex'::regclass AND contype = 'x' ORDER BY 1;
\c
SELECT conname || ' ' || pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid = 'twin.flex'::regclass AND contype = 'x' ORDER BY 1;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE many (id int PRIMARY KEY, r int4range, v int, CONSTRAINT many_r EXCLUDE USING gist (r WITH &&), CONSTRAINT many_v EXCLUDE (v WITH =));
CREATE INDEX many_low ON many USING gist (int4range(id, id + 1));
INSERT INTO many SELECT k, int4range(k * 10, k * 10 + 5), k FROM generate_series(1, 2000) k;
SELECT rowbranch.enable('many');
SELECT rowbranch.create_branch('w');
UPDATE many SET r = int4range(id * 10 + 500000, id * 10 + 500005), v = id + 50000 WHERE id <= 1000;
\o
\c
SELECT string_agg(rowbranch.index_body(i.indexrelid), ' | ' ORDER BY rowbranch.index_body(i.indexrelid)) FROM rowbranch.enabled e JOIN pg_index i ON i.indrelid = e.base_rel
         WHERE e.user_rel = 'many'::regclass AND NOT i.indisprimary;
\c
SET rowbranch.branch = 'w';
BEGIN;
INSERT INTO many SELECT k, int4range(k * 10, k * 10 + 5), k FROM generate_series(2001, 2500) k;
SELECT sum(coalesce(s.seq_tup_read, 0) + coalesce(s.idx_tup_fetch, 0)) <= 5000 AS within_limit FROM pg_stat_xact_all_tables s JOIN rowbranch.enabled e ON s.relid IN (e.data_rel, e.base_rel)
         WHERE e.user_rel = 'many'::regclass;
ROLLBACK;
\c
SET rowbranch.branch = 'w';
BEGIN;
UPDATE many SET r = int4range(id * 10 + 900000, id * 10 + 900005), v = id + 90000 WHERE id > 1500;
SELECT sum(coalesce(s.seq_tup_read, 0) + coalesce(s.idx_tup_fetch, 0)) <= 10000 AS within_limit FROM pg_stat_xact_all_tables s JOIN rowbranch.enabled e ON s.relid IN (e.data_rel, e.base_rel)
         WHERE e.user_rel = 'many'::regclass;
ROLLBACK;
\c
SET rowbranch.branch = 'w';
BEGIN;
INSERT INTO many SELECT 1, NULL::int4range, NULL::int WHERE false;
SELECT sum(coalesce(s.seq_tup_read, 0) + coalesce(s.idx_tup_fetch, 0)) <= 0 AS within_limit FROM pg_stat_xact_all_tables s JOIN rowbranch.enabled e ON s.relid IN (e.data_rel, e.base_rel)
         WHERE e.user_rel = 'many'::regclass;
ROLLBACK;
\c
SET rowbranch.branch = 'w';
INSERT INTO many VALUES (9000, '[41,42)', 9000);
\c
SET rowbranch.branch = 'w';
INSERT INTO many VALUES (9000, '[800000,800001)', 4);
\c
SET rowbranch.branch = 'w';
BEGIN;
INSERT INTO many VALUES (9000, '[500041,500042)', 50004) RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'w';
INSERT INTO many SELECT 9000 + k, int4range(700000 + k * 10, 700005 + k * 10), 9000 + k FROM generate_series(1, 50) k UNION ALL SELECT 9999, '[18001,18002)', 9999;
\c
SET client_min_messages = warning;
\o /dev/null
ANALYZE many;
\o
\c
SET rowbranch.branch = 'w';
BEGIN;
INSERT INTO many SELECT k, int4range(k * 10, k * 10 + 5), k FROM generate_series(2001, 2500) k;
SELECT sum(coalesce(s.seq_tup_read, 0) + coalesce(s.idx_tup_fetch, 0)) <= 5000 AS within_limit FROM pg_stat_xact_all_tables s JOIN rowbranch.enabled e ON s.relid IN (e.data_rel, e.base_rel)
         WHERE e.user_rel = 'many'::regclass;
ROLLBACK;
\c
SET rowbranch.branch = 'w';
BEGIN;
UPDATE many SET r = int4range(id * 10 + 900000, id * 10 + 900005), v = id + 90000 WHERE id > 1500;
SELECT sum(coalesce(s.seq_tup_read, 0) + coalesce(s.idx_tup_fetch, 0)) <= 10000 AS within_limit FROM pg_stat_xact_all_tables s JOIN rowbranch.enabled e ON s.relid IN (e.data_rel, e.base_rel)
         WHERE e.user_rel = 'many'::regclass;
ROLLBACK;
\c
SET rowbranch.branch = 'w';
BEGIN;
INSERT INTO many SELECT 1, NULL::int4range, NULL::int WHERE false;
SELECT sum(coalesce(s.seq_tup_read, 0) + coalesce(s.idx_tup_fetch, 0)) <= 0 AS within_limit FROM pg_stat_xact_all_tables s JOIN rowbranch.enabled e ON s.relid IN (e.data_rel, e.base_rel)
         WHERE e.user_rel = 'many'::regclass;
ROLLBACK;
\c
SET rowbranch.branch = 'w';
INSERT INTO many VALUES (9000, '[41,42)', 9000);
\c
SET rowbranch.branch = 'w';
INSERT INTO many VALUES (9000, '[800000,800001)', 4);
\c
SET rowbranch.branch = 'w';
BEGIN;
INSERT INTO many VALUES (9000, '[500041,500042)', 50004) RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'w';
INSERT INTO many SELECT 9000 + k, int4range(700000 + k * 10, 700005 + k * 10), 9000 + k FROM generate_series(1, 50) k UNION ALL SELECT 9999, '[18001,18002)', 9999;
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE many ADD CONSTRAINT many_id EXCLUDE ((id * 2) WITH =) WHERE (v > 0);
ALTER TABLE many RENAME COLUMN r TO span;
\o
\c
SELECT string_agg(rowbranch.index_body(i.indexrelid), ' | ' ORDER BY rowbranch.index_body(i.indexrelid)) FROM rowbranch.enabled e JOIN pg_index i ON i.indrelid = e.base_rel
         WHERE e.user_rel = 'many'::regclass AND NOT i.indisprimary;
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE many DROP CONSTRAINT many_id;
ALTER TABLE many DROP CONSTRAINT many_r;
ALTER TABLE many DROP COLUMN v;
\o
\c
SELECT string_agg(rowbranch.index_body(i.indexrelid), ' | ' ORDER BY rowbranch.index_body(i.indexrelid)) FROM rowbranch.enabled e JOIN pg_index i ON i.indrelid = e.base_rel
         WHERE e.user_rel = 'many'::regclass AND NOT i.indisprimary;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.drop_branch('w');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE SCHEMA twin_s;
CREATE TABLE spans (id int PRIMARY KEY, r int4range, p point, t text, c inet, n int, CONSTRAINT spans_r EXCLUDE USING spgist (r WITH &&) WHERE (n > 0), CONSTRAINT spans_p EXCLUDE USING spgist (p kd_point_ops WITH ~=) DEFERRABLE);
CREATE TABLE twin_s.spans (id int PRIMARY KEY, r int4range, p point, t text, c inet, n int, CONSTRAINT spans_r EXCLUDE USING spgist (r WITH &&) WHERE (n > 0), CONSTRAINT spans_p EXCLUDE USING spgist (p kd_point_ops WITH ~=) DEFERRABLE);
INSERT INTO spans VALUES (1, '[0,10)', '(1,1)', 'a', '10.0.0.0/24', 1);
INSERT INTO twin_s.spans VALUES (1, '[0,10)', '(1,1)', 'a', '10.0.0.0/24', 1);
\o
\c
SELECT rowbranch.enable('spans');
SELECT rowbranch.create_branch('f');
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
ALTER TABLE spans ADD CONSTRAINT spans_c EXCLUDE USING spgist (c WITH &&);
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin_s, public;
ALTER TABLE spans ADD CONSTRAINT spans_c EXCLUDE USING spgist (c WITH &&);
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
ALTER TABLE spans ADD CONSTRAINT spans_t EXCLUDE USING spgist (t WITH =) INCLUDE (n) WITH (fillfactor = 70);
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin_s, public;
ALTER TABLE spans ADD CONSTRAINT spans_t EXCLUDE USING spgist (t WITH =) INCLUDE (n) WITH (fillfactor = 70);
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
ALTER TABLE spans ADD EXCLUDE USING spgist ((r * int4range(0, 100)) WITH -|-);
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin_s, public;
ALTER TABLE spans ADD EXCLUDE USING spgist ((r * int4range(0, 100)) WITH -|-);
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
ALTER TABLE spans ADD EXCLUDE USING spgist (r WITH &&, p WITH ~=);
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin_s, public;
ALTER TABLE spans ADD EXCLUDE USING spgist (r WITH &&, p WITH ~=);
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
ALTER TABLE spans ADD EXCLUDE USING spgist (r DESC WITH &&);
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin_s, public;
ALTER TABLE spans ADD EXCLUDE USING spgist (r DESC WITH &&);
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
ALTER TABLE spans ADD EXCLUDE USING spgist (n WITH =);
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin_s, public;
ALTER TABLE spans ADD EXCLUDE USING spgist (n WITH =);
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
ALTER TABLE spans ADD EXCLUDE USING spgist (r no_ops WITH &&);
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin_s, public;
ALTER TABLE spans ADD EXCLUDE USING spgist (r no_ops WITH &&);
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
ALTER TABLE spans ADD EXCLUDE USING spgist (r WITH <<);
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin_s, public;
ALTER TABLE spans ADD EXCLUDE USING spgist (r WITH <<);
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
ALTER TABLE spans ADD EXCLUDE USING spgist (t WITH <>);
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin_s, public;
ALTER TABLE spans ADD EXCLUDE USING spgist (t WITH <>);
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
ALTER TABLE spans ADD EXCLUDE USING spgist (r WITH &&) WITH (buffering = off);
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin_s, public;
ALTER TABLE spans ADD EXCLUDE USING spgist (r WITH &&) WITH (buffering = off);
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'main';
ALTER TABLE spans ADD EXCLUDE USING spgist (nosuch WITH &&);
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
ALTER TABLE spans ALTER t TYPE int USING 1;
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin_s, public;
ALTER TABLE spans ALTER t TYPE int USING 1;
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
ALTER TABLE spans ALTER p TYPE box USING box(p, p);
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin_s, public;
ALTER TABLE spans ALTER p TYPE box USING box(p, p);
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
ALTER TABLE spans ALTER t TYPE varchar(20);
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin_s, public;
ALTER TABLE spans ALTER t TYPE varchar(20);
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'main';
ALTER TABLE spans ADD EXCLUDE USING spgist (t own_ops WITH ===);
\c
SET rowbranch.branch = 'f';
INSERT INTO spans VALUES (2, '[5,6)', NULL, NULL, NULL, 1);
\c
SET rowbranch.branch = 'f';
INSERT INTO spans VALUES (2, NULL, '(1,1)', NULL, NULL, 1);
\c
SET rowbranch.branch = 'f';
INSERT INTO spans VALUES (2, NULL, NULL, 'a', NULL, 1);
\c
SET rowbranch.branch = 'f';
INSERT INTO spans VALUES (2, NULL, NULL, NULL, '10.0.0.7', 1);
\c
SET rowbranch.branch = 'f';
INSERT INTO spans VALUES (2, '[10,12)', NULL, NULL, NULL, 0);
\c
SET rowbranch.branch = 'f';
BEGIN;
INSERT INTO spans VALUES (3, '[5,6)', NULL, NULL, NULL, 0) RETURNING id;
SET CONSTRAINTS spans_p DEFERRED;
INSERT INTO spans VALUES (4, NULL, '(1,1)', NULL, NULL, 1) RETURNING id;
DELETE FROM spans WHERE id = 1;
COMMIT;
SELECT string_agg(id::text, ',' ORDER BY id) FROM spans;
\c
CREATE TABLE like_spans (LIKE spans INCLUDING ALL);
\c
SELECT string_agg(conname || ' ' || pg_get_constraintdef(oid), '; ' ORDER BY conname) FROM pg_constraint WHERE contype = 'x' AND conrelid = 'like_spans'::regclass;
\c
CREATE TABLE twin_s.like_spans (LIKE twin_s.spans INCLUDING ALL);
\c
SELECT string_agg(conname || ' ' || pg_get_constraintdef(oid), '; ' ORDER BY conname) FROM pg_constraint WHERE contype = 'x' AND conrelid = 'twin_s.like_spans'::regclass;
\c
SET client_min_messages = warning;
\o /dev/null
ALTER INDEX spans_t SET (deduplicate_items = off);
\o
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
ALTER TABLE spans RENAME CONSTRAINT spans_p TO spans_spot;
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin_s, public;
ALTER TABLE spans RENAME CONSTRAINT spans_p TO spans_spot;
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
ALTER INDEX spans_c RENAME TO spans_net;
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin_s, public;
ALTER INDEX spans_c RENAME TO spans_net;
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\c
SELECT name FROM rowbranch.branches() WHERE name <> 'main';
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.drop_branch('f');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.disable('spans');
\o
\c
SELECT string_agg(conname || ' ' || pg_get_constraintdef(oid), '; ' ORDER BY conname) FROM pg_constraint WHERE contype = 'x' AND conrelid = 'spans'::regclass;
\c
SELECT string_agg(conname || ' ' || pg_get_constraintdef(oid), '; ' ORDER BY conname) FROM pg_constraint WHERE contype = 'x' AND conrelid = 'twin_s.spans'::regclass;
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_exclusion;
DROP OWNED BY rb_excl_owner;
DROP ROLE rb_excl_owner;
