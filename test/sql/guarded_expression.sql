\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items_on_main (id int PRIMARY KEY, email text NOT NULL, slot int NOT NULL, per int NOT NULL);
CREATE UNIQUE INDEX items_on_main_rate ON items_on_main ((100 / per)) WHERE per <> 0;
INSERT INTO items_on_main VALUES (1, 'a@x', 1, 1), (2, 'b@x', 2, 2), (3, 'c@x', 3, 0), (4, 'd@x', 4, 0);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE items (id int PRIMARY KEY, email text NOT NULL, slot int NOT NULL, per int NOT NULL);
CREATE UNIQUE INDEX items_rate ON items ((100 / per)) WHERE per <> 0;
INSERT INTO items VALUES (1, 'a@x', 1, 1), (2, 'b@x', 2, 2), (3, 'c@x', 3, 0), (4, 'd@x', 4, 0);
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
CREATE TABLE items_on_f (id int PRIMARY KEY, email text NOT NULL, slot int NOT NULL, per int NOT NULL);
CREATE UNIQUE INDEX items_on_f_rate ON items_on_f ((100 / per)) WHERE per <> 0;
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
CREATE TABLE items_on_g (id int PRIMARY KEY, email text NOT NULL, slot int NOT NULL, per int NOT NULL);
CREATE UNIQUE INDEX items_on_g_rate ON items_on_g ((100 / per)) WHERE per <> 0;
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
INSERT INTO items_on_f VALUES (5, 'e@x', 5, 0) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (5, 'e@x', 5, 0) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO items_on_f VALUES (6, 'f@x', 6, 4) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (6, 'f@x', 6, 4) RETURNING id;
\c
SET client_min_messages = warning;
SET enable_indexscan = off; SET enable_bitmapscan = off; SET enable_indexonlyscan = off; INSERT INTO items_on_f VALUES (7, 'g@x', 7, 5) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET enable_indexscan = off; SET enable_bitmapscan = off; SET enable_indexonlyscan = off; INSERT INTO items VALUES (7, 'g@x', 7, 5) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO items_on_f VALUES (8, 'h@x', 8, 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (8, 'h@x', 8, 1);
\c
SET client_min_messages = warning;
SET enable_indexscan = off; SET enable_bitmapscan = off; SET enable_indexonlyscan = off; UPDATE items_on_f SET per = 10 WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET enable_indexscan = off; SET enable_bitmapscan = off; SET enable_indexonlyscan = off; UPDATE items SET per = 10 WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO items_on_g VALUES (9, 'i@x', 9, 0) ON CONFLICT ((100 / per)) WHERE per <> 0 DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO items VALUES (9, 'i@x', 9, 0) ON CONFLICT ((100 / per)) WHERE per <> 0 DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO items_on_g VALUES (10, 'j@x', 10, 2) ON CONFLICT ((100 / per)) WHERE per <> 0 DO UPDATE SET email = 'dup@x' RETURNING id, email;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO items VALUES (10, 'j@x', 10, 2) ON CONFLICT ((100 / per)) WHERE per <> 0 DO UPDATE SET email = 'dup@x' RETURNING id, email;
\c
SET client_min_messages = warning;
SET enable_indexscan = off; SET enable_bitmapscan = off; SET enable_indexonlyscan = off; INSERT INTO items_on_g VALUES (13, 'm@x', 13, 0) ON CONFLICT ((100 / per)) WHERE per <> 0 DO UPDATE SET email = 'never@x' RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SET enable_indexscan = off; SET enable_bitmapscan = off; SET enable_indexonlyscan = off; INSERT INTO items VALUES (13, 'm@x', 13, 0) ON CONFLICT ((100 / per)) WHERE per <> 0 DO UPDATE SET email = 'never@x' RETURNING id;
\c
SET client_min_messages = warning;
UPDATE items_on_main SET per = 0 WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE items SET per = 0 WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
SET enable_indexscan = off; SET enable_bitmapscan = off; SET enable_indexonlyscan = off; INSERT INTO items_on_main VALUES (11, 'k@x', 11, 2) RETURNING id;
\c
SET client_min_messages = warning;
SET enable_indexscan = off; SET enable_bitmapscan = off; SET enable_indexonlyscan = off; INSERT INTO items VALUES (11, 'k@x', 11, 2) RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
CREATE UNIQUE INDEX items_on_main_pair ON items_on_main ((slot / per), email) WHERE per <> 0;
CREATE UNIQUE INDEX items_on_f_pair ON items_on_f ((slot / per), email) WHERE per <> 0;
CREATE UNIQUE INDEX items_on_g_pair ON items_on_g ((slot / per), email) WHERE per <> 0;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE UNIQUE INDEX items_pair ON items ((slot / per), email) WHERE per <> 0;
\o
\c
SET client_min_messages = warning;
UPDATE items_on_g SET per = 0 WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE items SET per = 0 WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE items_on_g SET per = 1 WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE items SET per = 1 WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE items_on_g SET per = 1 WHERE id = 4;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE items SET per = 1 WHERE id = 4;
\c
SET client_min_messages = warning;
SET enable_indexscan = off; SET enable_bitmapscan = off; SET enable_indexonlyscan = off; INSERT INTO items_on_g VALUES (14, 'c@x', 3, 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SET enable_indexscan = off; SET enable_bitmapscan = off; SET enable_indexonlyscan = off; INSERT INTO items VALUES (14, 'c@x', 3, 1);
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
CREATE TABLE items_on_k (id int PRIMARY KEY, email text NOT NULL, slot int NOT NULL, per int NOT NULL);
CREATE UNIQUE INDEX items_on_k_rate ON items_on_k ((100 / per)) WHERE per <> 0;
CREATE UNIQUE INDEX items_on_k_pair ON items_on_k ((slot / per), email) WHERE per <> 0;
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
SET enable_indexscan = off; SET enable_bitmapscan = off; SET enable_indexonlyscan = off; INSERT INTO items_on_k VALUES (12, 'l@x', 12, 0) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SET enable_indexscan = off; SET enable_bitmapscan = off; SET enable_indexonlyscan = off; INSERT INTO items VALUES (12, 'l@x', 12, 0) RETURNING id;
\c
SET client_min_messages = warning;
SET enable_indexscan = off; SET enable_bitmapscan = off; SET enable_indexonlyscan = off; UPDATE items_on_k SET per = per * 2 WHERE id = 6 RETURNING per;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SET enable_indexscan = off; SET enable_bitmapscan = off; SET enable_indexonlyscan = off; UPDATE items SET per = per * 2 WHERE id = 6 RETURNING per;
\c
SET client_min_messages = warning;
SET enable_indexscan = off; SET enable_bitmapscan = off; SET enable_indexonlyscan = off; UPDATE items_on_k SET per = 1 WHERE id = 5;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SET enable_indexscan = off; SET enable_bitmapscan = off; SET enable_indexonlyscan = off; UPDATE items SET per = 1 WHERE id = 5;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items_on_m (id int PRIMARY KEY, email text NOT NULL, slot int NOT NULL, per int NOT NULL);
CREATE UNIQUE INDEX items_on_m_rate ON items_on_m ((100 / per)) WHERE per <> 0;
CREATE UNIQUE INDEX items_on_m_pair ON items_on_m ((slot / per), email) WHERE per <> 0;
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
SET enable_indexscan = off; SET enable_bitmapscan = off; SET enable_indexonlyscan = off; INSERT INTO items_on_m VALUES (15, 'o@x', 15, 0) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SET enable_indexscan = off; SET enable_bitmapscan = off; SET enable_indexonlyscan = off; INSERT INTO items VALUES (15, 'o@x', 15, 0) RETURNING id;
\c
SET client_min_messages = warning;
SET enable_indexscan = off; SET enable_bitmapscan = off; SET enable_indexonlyscan = off; INSERT INTO items_on_m VALUES (16, 'p@x', 16, 3) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SET enable_indexscan = off; SET enable_bitmapscan = off; SET enable_indexonlyscan = off; INSERT INTO items VALUES (16, 'p@x', 16, 3) RETURNING id;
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
