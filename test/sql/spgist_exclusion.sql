\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items_on_main (id int PRIMARY KEY, during int4range NOT NULL, spot point, note text, CONSTRAINT items_on_main_apart EXCLUDE USING spgist (during WITH &&));
INSERT INTO items_on_main VALUES (1, '[1,5)', '(1,1)', 'a'), (2, '[10,20)', '(2,2)', 'b'), (3, '[30,40)', '(3,3)', 'c');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE items (id int PRIMARY KEY, during int4range NOT NULL, spot point, note text, CONSTRAINT items_apart EXCLUDE USING spgist (during WITH &&));
INSERT INTO items VALUES (1, '[1,5)', '(1,1)', 'a'), (2, '[10,20)', '(2,2)', 'b'), (3, '[30,40)', '(3,3)', 'c');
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
CREATE TABLE items_on_f (id int PRIMARY KEY, during int4range NOT NULL, spot point, note text, CONSTRAINT items_on_f_apart EXCLUDE USING spgist (during WITH &&));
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
CREATE TABLE items_on_g (id int PRIMARY KEY, during int4range NOT NULL, spot point, note text, CONSTRAINT items_on_g_apart EXCLUDE USING spgist (during WITH &&));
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
INSERT INTO items_on_f VALUES (4, '[12,14)', '(4,4)', 'd');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (4, '[12,14)', '(4,4)', 'd');
\c
SET client_min_messages = warning;
INSERT INTO items_on_f VALUES (4, '[50,60)', '(4,4)', 'd') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (4, '[50,60)', '(4,4)', 'd') RETURNING id;
\c
SET client_min_messages = warning;
UPDATE items_on_g SET during = '[3,8)' WHERE id = 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE items SET during = '[3,8)' WHERE id = 2;
\c
SET client_min_messages = warning;
DELETE FROM items_on_g WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM items WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE items_on_g SET during = '[3,8)' WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE items SET during = '[3,8)' WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO items_on_main VALUES (5, '[35,36)', '(5,5)', 'e');
\c
SET client_min_messages = warning;
INSERT INTO items VALUES (5, '[35,36)', '(5,5)', 'e');
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main ADD CONSTRAINT items_on_main_spot EXCLUDE USING spgist (spot WITH ~=);
ALTER TABLE items_on_f ADD CONSTRAINT items_on_f_spot EXCLUDE USING spgist (spot WITH ~=);
ALTER TABLE items_on_g ADD CONSTRAINT items_on_g_spot EXCLUDE USING spgist (spot WITH ~=);
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items ADD CONSTRAINT items_spot EXCLUDE USING spgist (spot WITH ~=);
\o
\c
SET client_min_messages = warning;
INSERT INTO items_on_f VALUES (6, '[70,71)', '(2,2)', 'x');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (6, '[70,71)', '(2,2)', 'x');
\c
SET client_min_messages = warning;
INSERT INTO items_on_f VALUES (6, '[70,71)', '(6,6)', 'x') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (6, '[70,71)', '(6,6)', 'x') RETURNING id;
\c
SET client_min_messages = warning;
UPDATE items_on_main SET spot = '(1,1)' WHERE id = 3;
\c
SET client_min_messages = warning;
UPDATE items SET spot = '(1,1)' WHERE id = 3;
\c
SET client_min_messages = warning;
UPDATE items_on_main SET spot = '(9,9)' WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE items SET spot = '(9,9)' WHERE id = 3 RETURNING id;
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
BEGIN;
ALTER TABLE items_on_main DROP CONSTRAINT items_on_main_apart;
ALTER TABLE items_on_f DROP CONSTRAINT items_on_f_apart;
ALTER TABLE items_on_g DROP CONSTRAINT items_on_g_apart;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items DROP CONSTRAINT items_apart;
\o
\c
SET client_min_messages = warning;
INSERT INTO items_on_f VALUES (7, '[2,3)', '(7,7)', 'z') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (7, '[2,3)', '(7,7)', 'z') RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items_on_k (id int PRIMARY KEY, during int4range NOT NULL, spot point, note text, CONSTRAINT items_on_k_apart EXCLUDE USING spgist (during WITH &&));
ALTER TABLE items_on_k ADD CONSTRAINT items_on_k_spot EXCLUDE USING spgist (spot WITH ~=);
ALTER TABLE items_on_k DROP CONSTRAINT items_on_k_apart;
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
INSERT INTO items_on_k VALUES (10, '[80,81)', '(3,3)', 'k');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO items VALUES (10, '[80,81)', '(3,3)', 'k');
\c
SET client_min_messages = warning;
INSERT INTO items_on_k VALUES (10, '[80,81)', '(10,10)', 'k') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO items VALUES (10, '[80,81)', '(10,10)', 'k') RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items_on_m (id int PRIMARY KEY, during int4range NOT NULL, spot point, note text, CONSTRAINT items_on_m_apart EXCLUDE USING spgist (during WITH &&));
ALTER TABLE items_on_m ADD CONSTRAINT items_on_m_spot EXCLUDE USING spgist (spot WITH ~=);
ALTER TABLE items_on_m DROP CONSTRAINT items_on_m_apart;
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
INSERT INTO items_on_m VALUES (11, '[90,91)', '(11,11)', 'm') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO items VALUES (11, '[90,91)', '(11,11)', 'm') RETURNING id;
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
