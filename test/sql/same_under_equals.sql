\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items_on_main (id int PRIMARY KEY, c circle NOT NULL, area box, note text,CONSTRAINT items_on_main_apart EXCLUDE USING gist (c WITH &&));
INSERT INTO items_on_main VALUES (1, '<(0,0),1>', '(1,1),(0,0)', 'a'), (2, '<(10,0),1>', '(11,1),(10,0)', 'b'), (3, '<(20,0),1>', '(21,1),(20,0)', 'c'), (4, '<(30,0),2>', NULL, 'd');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE items (id int PRIMARY KEY, c circle NOT NULL, area box, note text,CONSTRAINT items_apart EXCLUDE USING gist (c WITH &&));
INSERT INTO items VALUES (1, '<(0,0),1>', '(1,1),(0,0)', 'a'), (2, '<(10,0),1>', '(11,1),(10,0)', 'b'), (3, '<(20,0),1>', '(21,1),(20,0)', 'c'), (4, '<(30,0),2>', NULL, 'd');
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
CREATE TABLE items_on_f (id int PRIMARY KEY, c circle NOT NULL, area box, note text,CONSTRAINT items_on_f_apart EXCLUDE USING gist (c WITH &&));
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
CREATE TABLE items_on_g (id int PRIMARY KEY, c circle NOT NULL, area box, note text,CONSTRAINT items_on_g_apart EXCLUDE USING gist (c WITH &&));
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
UPDATE items_on_f SET c = '<(10,0),1>' WHERE id = 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET c = '<(10,0),1>' WHERE id = 1;
\c
SET client_min_messages = warning;
UPDATE items_on_f SET c = '<(10.5,0),1>' WHERE id = 3;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET c = '<(10.5,0),1>' WHERE id = 3;
\c
SET client_min_messages = warning;
UPDATE items_on_f SET c = '<(50,0),1>' WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET c = '<(50,0),1>' WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE items_on_f SET c = '<(31,0),1>' WHERE id = 3;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET c = '<(31,0),1>' WHERE id = 3;
\c
SET client_min_messages = warning;
UPDATE items_on_g SET c = '<(20,0),2>' WHERE id = 4;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE items SET c = '<(20,0),2>' WHERE id = 4;
\c
SET client_min_messages = warning;
UPDATE items_on_g SET c = '<(40,0),2>', note = 'moved' WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE items SET c = '<(40,0),2>', note = 'moved' WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE items_on_main SET c = '<(10,0),1>' WHERE id = 1;
\c
SET client_min_messages = warning;
UPDATE items SET c = '<(10,0),1>' WHERE id = 1;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main ADD CONSTRAINT items_on_main_boxes EXCLUDE USING gist (area WITH &&);
ALTER TABLE items_on_f ADD CONSTRAINT items_on_f_boxes EXCLUDE USING gist (area WITH &&);
ALTER TABLE items_on_g ADD CONSTRAINT items_on_g_boxes EXCLUDE USING gist (area WITH &&);
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items ADD CONSTRAINT items_boxes EXCLUDE USING gist (area WITH &&);
\o
\c
SET client_min_messages = warning;
UPDATE items_on_f SET area = '(11,1),(10,0)' WHERE id = 3;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET area = '(11,1),(10,0)' WHERE id = 3;
\c
SET client_min_messages = warning;
UPDATE items_on_g SET area = '(21.5,1),(20.5,0)' WHERE id = 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE items SET area = '(21.5,1),(20.5,0)' WHERE id = 1;
\c
SET client_min_messages = warning;
UPDATE items_on_g SET area = '(101,1),(100,0)' WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE items SET area = '(101,1),(100,0)' WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE items_on_main SET area = '(10.5,1),(9.5,0)' WHERE id = 1;
\c
SET client_min_messages = warning;
UPDATE items SET area = '(10.5,1),(9.5,0)' WHERE id = 1;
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
CREATE TABLE items_on_k (id int PRIMARY KEY, c circle NOT NULL, area box, note text,CONSTRAINT items_on_k_apart EXCLUDE USING gist (c WITH &&));
ALTER TABLE items_on_k ADD CONSTRAINT items_on_k_boxes EXCLUDE USING gist (area WITH &&);
SET session_replication_role = replica;
INSERT INTO items_on_k SELECT * FROM items_on_f;
CREATE TABLE items_on_base_of_k AS SELECT * FROM items_on_f;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('k', 'f');
\o
\c
SET client_min_messages = warning;
UPDATE items_on_k SET c = '<(20,0),1>' WHERE id = 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
UPDATE items SET c = '<(20,0),1>' WHERE id = 1;
\c
SET client_min_messages = warning;
UPDATE items_on_k SET c = '<(60,0),1>' WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
UPDATE items SET c = '<(60,0),1>' WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items_on_m (id int PRIMARY KEY, c circle NOT NULL, area box, note text,CONSTRAINT items_on_m_apart EXCLUDE USING gist (c WITH &&));
ALTER TABLE items_on_m ADD CONSTRAINT items_on_m_boxes EXCLUDE USING gist (area WITH &&);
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
UPDATE items_on_m SET c = '<(20.5,0),1>' WHERE id = 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
UPDATE items SET c = '<(20.5,0),1>' WHERE id = 2;
\c
SET client_min_messages = warning;
INSERT INTO items_on_m VALUES (9, '<(70,0),1>', NULL, 'm') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO items VALUES (9, '<(70,0),1>', NULL, 'm') RETURNING id;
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
