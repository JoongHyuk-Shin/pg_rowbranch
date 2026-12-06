\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items_on_main (id int PRIMARY KEY, during int4range NOT NULL, gone boolean NOT NULL DEFAULT false, note text);
INSERT INTO items_on_main VALUES (1, '[1,5)', false, 'a'), (2, '[10,20)', false, 'b'), (3, '[30,40)', true, 'c'), (4, '[32,34)', true, 'd');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE items (id int PRIMARY KEY, during int4range NOT NULL, gone boolean NOT NULL DEFAULT false, note text);
INSERT INTO items VALUES (1, '[1,5)', false, 'a'), (2, '[10,20)', false, 'b'), (3, '[30,40)', true, 'c'), (4, '[32,34)', true, 'd');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('items');
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.enabled;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items_on_f (id int PRIMARY KEY, during int4range NOT NULL, gone boolean NOT NULL DEFAULT false, note text);
SET session_replication_role = replica;
INSERT INTO items_on_f SELECT * FROM items_on_main;
CREATE TABLE items_on_base_of_f AS SELECT * FROM items_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f', 'main');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items_on_g (id int PRIMARY KEY, during int4range NOT NULL, gone boolean NOT NULL DEFAULT false, note text);
SET session_replication_role = replica;
INSERT INTO items_on_g SELECT * FROM items_on_main;
CREATE TABLE items_on_base_of_g AS SELECT * FROM items_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('g', 'main');
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main ADD CONSTRAINT items_on_main_live EXCLUDE USING gist (during WITH &&) WHERE (NOT gone);
ALTER TABLE items_on_f ADD CONSTRAINT items_on_f_live EXCLUDE USING gist (during WITH &&) WHERE (NOT gone);
ALTER TABLE items_on_g ADD CONSTRAINT items_on_g_live EXCLUDE USING gist (during WITH &&) WHERE (NOT gone);
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items ADD CONSTRAINT items_live EXCLUDE USING gist (during WITH &&) WHERE (NOT gone);
\o
\c
SET client_min_messages = warning;
INSERT INTO items_on_f VALUES (5, '[3,8)', false, 'e');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (5, '[3,8)', false, 'e');
\c
SET client_min_messages = warning;
INSERT INTO items_on_f VALUES (5, '[3,8)', true, 'e') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (5, '[3,8)', true, 'e') RETURNING id;
\c
SET client_min_messages = warning;
UPDATE items_on_f SET gone = false WHERE id = 5;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET gone = false WHERE id = 5;
\c
SET client_min_messages = warning;
UPDATE items_on_f SET gone = true WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET gone = true WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE items_on_f SET gone = false WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET gone = false WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE items_on_g SET gone = false WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE items SET gone = false WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE items_on_g SET gone = false WHERE id = 4;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE items SET gone = false WHERE id = 4;
\c
SET client_min_messages = warning;
INSERT INTO items_on_main VALUES (6, '[15,16)', false, 'f');
\c
SET client_min_messages = warning;
INSERT INTO items VALUES (6, '[15,16)', false, 'f');
\c
SET client_min_messages = warning;
INSERT INTO items_on_main VALUES (6, '[50,60)', false, 'f') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO items VALUES (6, '[50,60)', false, 'f') RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main ADD CONSTRAINT items_on_main_note EXCLUDE USING hash (note WITH =);
ALTER TABLE items_on_f ADD CONSTRAINT items_on_f_note EXCLUDE USING hash (note WITH =);
ALTER TABLE items_on_g ADD CONSTRAINT items_on_g_note EXCLUDE USING hash (note WITH =);
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items ADD CONSTRAINT items_note EXCLUDE USING hash (note WITH =);
\o
\c
SET client_min_messages = warning;
INSERT INTO items_on_main VALUES (7, '[70,71)', false, 'a');
\c
SET client_min_messages = warning;
INSERT INTO items VALUES (7, '[70,71)', false, 'a');
\c
SET client_min_messages = warning;
INSERT INTO items_on_f VALUES (7, '[70,71)', true, 'f');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (7, '[70,71)', true, 'f');
\c
SET client_min_messages = warning;
INSERT INTO items_on_g VALUES (7, '[70,71)', true, 'g') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO items VALUES (7, '[70,71)', true, 'g') RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main ADD CONSTRAINT items_on_main_low EXCLUDE (lower(note) WITH =);
ALTER TABLE items_on_f ADD CONSTRAINT items_on_f_low EXCLUDE (lower(note) WITH =);
ALTER TABLE items_on_g ADD CONSTRAINT items_on_g_low EXCLUDE (lower(note) WITH =);
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items ADD CONSTRAINT items_low EXCLUDE (lower(note) WITH =);
\o
\c
SET client_min_messages = warning;
INSERT INTO items_on_g VALUES (8, '[80,81)', true, 'G');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO items VALUES (8, '[80,81)', true, 'G');
\c
SET client_min_messages = warning;
INSERT INTO items_on_g VALUES (8, '[80,81)', true, 'H') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO items VALUES (8, '[80,81)', true, 'H') RETURNING id;
\c
SET client_min_messages = warning;
UPDATE items_on_main SET note = 'B' WHERE id = 1;
\c
SET client_min_messages = warning;
UPDATE items SET note = 'B' WHERE id = 1;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM items r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM items r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_f b FULL JOIN items_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_g b FULL JOIN items_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items_on_k (id int PRIMARY KEY, during int4range NOT NULL, gone boolean NOT NULL DEFAULT false, note text);
ALTER TABLE items_on_k ADD CONSTRAINT items_on_k_live EXCLUDE USING gist (during WITH &&) WHERE (NOT gone);
ALTER TABLE items_on_k ADD CONSTRAINT items_on_k_note EXCLUDE USING hash (note WITH =);
ALTER TABLE items_on_k ADD CONSTRAINT items_on_k_low EXCLUDE (lower(note) WITH =);
SET session_replication_role = replica;
INSERT INTO items_on_k SELECT * FROM items_on_g;
CREATE TABLE items_on_base_of_k AS SELECT * FROM items_on_g;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('k', 'g');
\o
\c
SET client_min_messages = warning;
INSERT INTO items_on_k VALUES (9, '[31,33)', false, 'k');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO items VALUES (9, '[31,33)', false, 'k');
\c
SET client_min_messages = warning;
INSERT INTO items_on_k VALUES (9, '[90,91)', false, 'h');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO items VALUES (9, '[90,91)', false, 'h');
\c
SET client_min_messages = warning;
INSERT INTO items_on_k VALUES (9, '[90,91)', false, 'k') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO items VALUES (9, '[90,91)', false, 'k') RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main DROP CONSTRAINT items_on_main_note;
ALTER TABLE items_on_f DROP CONSTRAINT items_on_f_note;
ALTER TABLE items_on_g DROP CONSTRAINT items_on_g_note;
ALTER TABLE items_on_k DROP CONSTRAINT items_on_k_note;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items DROP CONSTRAINT items_note;
\o
\c
SET client_min_messages = warning;
INSERT INTO items_on_k VALUES (11, '[95,96)', true, 'K');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO items VALUES (11, '[95,96)', true, 'K');
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main DROP CONSTRAINT items_on_main_low;
ALTER TABLE items_on_f DROP CONSTRAINT items_on_f_low;
ALTER TABLE items_on_g DROP CONSTRAINT items_on_g_low;
ALTER TABLE items_on_k DROP CONSTRAINT items_on_k_low;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items DROP CONSTRAINT items_low;
\o
\c
SET client_min_messages = warning;
INSERT INTO items_on_k VALUES (11, '[95,96)', true, 'K') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO items VALUES (11, '[95,96)', true, 'K') RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items_on_m (id int PRIMARY KEY, during int4range NOT NULL, gone boolean NOT NULL DEFAULT false, note text);
ALTER TABLE items_on_m ADD CONSTRAINT items_on_m_live EXCLUDE USING gist (during WITH &&) WHERE (NOT gone);
ALTER TABLE items_on_m ADD CONSTRAINT items_on_m_note EXCLUDE USING hash (note WITH =);
ALTER TABLE items_on_m ADD CONSTRAINT items_on_m_low EXCLUDE (lower(note) WITH =);
ALTER TABLE items_on_m DROP CONSTRAINT items_on_m_note;
ALTER TABLE items_on_m DROP CONSTRAINT items_on_m_low;
SET session_replication_role = replica;
INSERT INTO items_on_m SELECT * FROM items_on_main;
CREATE TABLE items_on_base_of_m AS SELECT * FROM items_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('m', 'main');
\o
\c
SET client_min_messages = warning;
INSERT INTO items_on_m VALUES (12, '[200,210)', false, 'm') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO items VALUES (12, '[200,210)', false, 'm') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO items_on_m VALUES (13, '[205,206)', false, 'n');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO items VALUES (13, '[205,206)', false, 'n');
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_m b FULL JOIN items_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
\o /dev/null
SET session_replication_role = replica;
CREATE TEMP TABLE moved_items AS SELECT coalesce(b.id, o.id) AS id FROM items_on_m b FULL JOIN items_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o);
DELETE FROM items_on_main WHERE id IN (SELECT id FROM moved_items);
INSERT INTO items_on_main SELECT * FROM items_on_m WHERE id IN (SELECT id FROM moved_items);
DELETE FROM items_on_m;
DELETE FROM items_on_base_of_m;
INSERT INTO items_on_m SELECT * FROM items_on_main;
INSERT INTO items_on_base_of_m SELECT * FROM items_on_main;
\o
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('m');
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM items r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM items r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items_on_k r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT to_jsonb(r) FROM items r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items_on_m r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SELECT to_jsonb(r) FROM items r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_f b FULL JOIN items_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_g b FULL JOIN items_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_k b FULL JOIN items_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_m b FULL JOIN items_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('m') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
DROP TABLE items_on_main, items, items_on_f, items_on_base_of_f, items_on_g, items_on_base_of_g, items_on_k, items_on_base_of_k, items_on_m, items_on_base_of_m;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
