\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE things_on_main (id int PRIMARY KEY, name text, qty int, note text);
INSERT INTO things_on_main SELECT k, 'p' || k, k * 10, 'n' || k FROM generate_series(1, 12) k;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE things (id int PRIMARY KEY, name text, qty int, note text);
INSERT INTO things SELECT k, 'p' || k, k * 10, 'n' || k FROM generate_series(1, 12) k;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('things');
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.enabled;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE things_on_f (id int PRIMARY KEY, name text, qty int, note text);
SET session_replication_role = replica;
INSERT INTO things_on_f SELECT * FROM things_on_main;
CREATE TABLE things_on_base_of_f AS SELECT * FROM things_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f', 'main');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE things_on_g (id int PRIMARY KEY, name text, qty int, note text);
SET session_replication_role = replica;
INSERT INTO things_on_g SELECT * FROM things_on_main;
CREATE TABLE things_on_base_of_g AS SELECT * FROM things_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('g', 'main');
\o
\c
SET client_min_messages = warning;
UPDATE things_on_f SET name = NULL WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE things SET name = NULL WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM things_on_f WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM things WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO things_on_main VALUES (20, NULL, 1, 'm') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO things VALUES (20, NULL, 1, 'm') RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM things_on_main WHERE id = 20 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM things WHERE id = 20 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO things_on_g VALUES (30, NULL, 1, 'g') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO things VALUES (30, NULL, 1, 'g') RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM things_on_g WHERE id = 30 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM things WHERE id = 30 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE things_on_main SET name = NULL WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE things SET name = NULL WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM things_on_main WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM things WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE things_on_main ALTER COLUMN name SET NOT NULL;
ALTER TABLE things_on_f ALTER COLUMN name SET NOT NULL;
ALTER TABLE things_on_g ALTER COLUMN name SET NOT NULL;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE things ALTER COLUMN name SET NOT NULL;
\o
\c
SET client_min_messages = warning;
INSERT INTO things_on_f VALUES (40, NULL, 1, 'f');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO things VALUES (40, NULL, 1, 'f');
\c
SET client_min_messages = warning;
INSERT INTO things_on_f VALUES (3, 'again', 1, 'f') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO things VALUES (3, 'again', 1, 'f') RETURNING id;
\c
SET client_min_messages = warning;
UPDATE things_on_f SET qty = NULL WHERE id IN (5, 6) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE things SET qty = NULL WHERE id IN (5, 6) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE things_on_main SET qty = NULL WHERE id = 7 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE things SET qty = NULL WHERE id = 7 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE things_on_g SET note = NULL WHERE id = 8 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE things SET note = NULL WHERE id = 8 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM things_on_g WHERE id = 8 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM things WHERE id = 8 RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE things_on_main ADD CONSTRAINT things_on_main_note_nn NOT NULL note;
ALTER TABLE things_on_f ADD CONSTRAINT things_on_f_note_nn NOT NULL note;
ALTER TABLE things_on_g ADD CONSTRAINT things_on_g_note_nn NOT NULL note;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE things ADD CONSTRAINT things_note_nn NOT NULL note;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE things_on_main ADD CONSTRAINT things_on_main_qty_nn NOT NULL qty NOT VALID;
ALTER TABLE things_on_f ADD CONSTRAINT things_on_f_qty_nn NOT NULL qty NOT VALID;
ALTER TABLE things_on_g ADD CONSTRAINT things_on_g_qty_nn NOT NULL qty NOT VALID;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE things ADD CONSTRAINT things_qty_nn NOT NULL qty NOT VALID;
\o
\c
SET client_min_messages = warning;
DELETE FROM things_on_f WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM things WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE things_on_f SET name = 'qty still null' WHERE id = 6;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE things SET name = 'qty still null' WHERE id = 6;
\c
SET client_min_messages = warning;
UPDATE things_on_f SET qty = 1 WHERE id = 6 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE things SET qty = 1 WHERE id = 6 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM things_on_main WHERE id = 7 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM things WHERE id = 7 RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE things_on_main VALIDATE CONSTRAINT things_on_main_qty_nn;
ALTER TABLE things_on_f VALIDATE CONSTRAINT things_on_f_qty_nn;
ALTER TABLE things_on_g VALIDATE CONSTRAINT things_on_g_qty_nn;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE things VALIDATE CONSTRAINT things_qty_nn;
\o
\c
SET client_min_messages = warning;
INSERT INTO things_on_main VALUES (50, 'x', NULL, 'n');
\c
SET client_min_messages = warning;
INSERT INTO things VALUES (50, 'x', NULL, 'n');
\c
SET client_min_messages = warning;
INSERT INTO things_on_main VALUES (60, 'x', 1, 'n') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO things VALUES (60, 'x', 1, 'n') RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM things_on_main WHERE id = 9 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM things WHERE id = 9 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO things_on_f VALUES (51, 'x', NULL, 'n');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO things VALUES (51, 'x', NULL, 'n');
\c
SET client_min_messages = warning;
INSERT INTO things_on_f VALUES (61, 'x', 1, 'n') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO things VALUES (61, 'x', 1, 'n') RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM things_on_f WHERE id = 10 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM things WHERE id = 10 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO things_on_g VALUES (52, 'x', NULL, 'n');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO things VALUES (52, 'x', NULL, 'n');
\c
SET client_min_messages = warning;
INSERT INTO things_on_g VALUES (62, 'x', 1, 'n') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO things VALUES (62, 'x', 1, 'n') RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM things_on_g WHERE id = 11 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM things WHERE id = 11 RETURNING id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM things_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM things r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM things_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM things r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM things_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM things r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM things_on_f b FULL JOIN things_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'things'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM things_on_g b FULL JOIN things_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'things'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM things_on_f b FULL JOIN things_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
\o /dev/null
SET session_replication_role = replica;
CREATE TEMP TABLE moved_things AS SELECT coalesce(b.id, o.id) AS id FROM things_on_f b FULL JOIN things_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o);
DELETE FROM things_on_main WHERE id IN (SELECT id FROM moved_things);
INSERT INTO things_on_main SELECT * FROM things_on_f WHERE id IN (SELECT id FROM moved_things);
DELETE FROM things_on_f;
DELETE FROM things_on_base_of_f;
INSERT INTO things_on_f SELECT * FROM things_on_main;
INSERT INTO things_on_base_of_f SELECT * FROM things_on_main;
\o
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('f');
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM things_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM things r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM things_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM things r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM things_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM things r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM things_on_f b FULL JOIN things_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'things'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM things_on_g b FULL JOIN things_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'things'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM things_on_g b FULL JOIN things_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
\o /dev/null
SET session_replication_role = replica;
CREATE TEMP TABLE moved_things AS SELECT coalesce(b.id, o.id) AS id FROM things_on_g b FULL JOIN things_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o);
DELETE FROM things_on_main WHERE id IN (SELECT id FROM moved_things);
INSERT INTO things_on_main SELECT * FROM things_on_g WHERE id IN (SELECT id FROM moved_things);
DELETE FROM things_on_g;
DELETE FROM things_on_base_of_g;
INSERT INTO things_on_g SELECT * FROM things_on_main;
INSERT INTO things_on_base_of_g SELECT * FROM things_on_main;
\o
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('g');
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM things_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM things r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM things_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM things r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM things_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM things r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM things_on_f b FULL JOIN things_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'things'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM things_on_g b FULL JOIN things_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'things'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
DROP TABLE things_on_main, things, things_on_f, things_on_base_of_f, things_on_g, things_on_base_of_g;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
