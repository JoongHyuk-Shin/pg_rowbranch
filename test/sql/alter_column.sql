\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL, n int, tag text DEFAULT 'none');
INSERT INTO items SELECT k, 'v' || k, k * 10 FROM generate_series(1, 6) k;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items_on_main (id int PRIMARY KEY, val text NOT NULL, n int, tag text DEFAULT 'none');
INSERT INTO items_on_main SELECT k, 'v' || k, k * 10 FROM generate_series(1, 6) k;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('items');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f', 'main');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items_on_f (LIKE items_on_main INCLUDING ALL);
INSERT INTO items_on_f SELECT * FROM items_on_main;
CREATE TABLE items_base_of_f (LIKE items_on_main INCLUDING ALL);
INSERT INTO items_base_of_f SELECT * FROM items_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('g', 'main');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items_on_g (LIKE items_on_main INCLUDING ALL);
INSERT INTO items_on_g SELECT * FROM items_on_main;
CREATE TABLE items_base_of_g (LIKE items_on_main INCLUDING ALL);
INSERT INTO items_base_of_g SELECT * FROM items_on_main;
\o
\c
SET client_min_messages = warning;
UPDATE items_on_f SET n = NULL WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET n = NULL WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main ALTER COLUMN n SET NOT NULL;
ALTER TABLE items_on_f ALTER COLUMN n SET NOT NULL;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items ALTER COLUMN n SET NOT NULL;
\o
\c
SET client_min_messages = warning;
UPDATE items_on_f SET n = 21 WHERE id = 2 RETURNING n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET n = 21 WHERE id = 2 RETURNING n;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main ALTER COLUMN n SET NOT NULL;
ALTER TABLE items_on_f ALTER COLUMN n SET NOT NULL;
ALTER TABLE items_on_g ALTER COLUMN n SET NOT NULL;
ALTER TABLE items_base_of_f ALTER COLUMN n SET NOT NULL;
ALTER TABLE items_base_of_g ALTER COLUMN n SET NOT NULL;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items ALTER COLUMN n SET NOT NULL;
\o
\c
SET client_min_messages = warning;
INSERT INTO items_on_main (id, val) VALUES (10, 'x');
\c
SET client_min_messages = warning;
INSERT INTO items (id, val) VALUES (10, 'x');
\c
SET client_min_messages = warning;
INSERT INTO items_on_f (id, val) VALUES (10, 'x');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items (id, val) VALUES (10, 'x');
\c
SET client_min_messages = warning;
INSERT INTO items_on_g (id, val) VALUES (10, 'x');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO items (id, val) VALUES (10, 'x');
\c
SET client_min_messages = warning;
UPDATE items_on_g SET n = NULL WHERE id = 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE items SET n = NULL WHERE id = 1;
\c
SET client_min_messages = warning;
INSERT INTO items_on_g (id, val, n) VALUES (10, 'g10', 100) RETURNING tag;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO items (id, val, n) VALUES (10, 'g10', 100) RETURNING tag;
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
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_f b FULL JOIN items_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_g b FULL JOIN items_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main ALTER COLUMN val DROP NOT NULL;
ALTER TABLE items_on_f ALTER COLUMN val DROP NOT NULL;
ALTER TABLE items_on_g ALTER COLUMN val DROP NOT NULL;
ALTER TABLE items_base_of_f ALTER COLUMN val DROP NOT NULL;
ALTER TABLE items_base_of_g ALTER COLUMN val DROP NOT NULL;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items ALTER COLUMN val DROP NOT NULL;
\o
\c
SET client_min_messages = warning;
INSERT INTO items_on_f (id, val, n) VALUES (11, NULL, 110) RETURNING id, val IS NULL;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items (id, val, n) VALUES (11, NULL, 110) RETURNING id, val IS NULL;
\c
SET client_min_messages = warning;
UPDATE items_on_main SET val = NULL WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE items SET val = NULL WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main ALTER COLUMN val SET NOT NULL;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items ALTER COLUMN val SET NOT NULL;
\o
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
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_f b FULL JOIN items_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_g b FULL JOIN items_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main ALTER COLUMN n TYPE bigint;
ALTER TABLE items_on_f ALTER COLUMN n TYPE bigint;
ALTER TABLE items_on_g ALTER COLUMN n TYPE bigint;
ALTER TABLE items_base_of_f ALTER COLUMN n TYPE bigint;
ALTER TABLE items_base_of_g ALTER COLUMN n TYPE bigint;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items ALTER COLUMN n TYPE bigint;
\o
\c
SET client_min_messages = warning;
UPDATE items_on_g SET n = 5000000000 WHERE id = 4 RETURNING n, pg_typeof(n);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE items SET n = 5000000000 WHERE id = 4 RETURNING n, pg_typeof(n);
\c
SET client_min_messages = warning;
SELECT pg_typeof(n), sum(n) FROM items_on_main GROUP BY 1;
\c
SET client_min_messages = warning;
SELECT pg_typeof(n), sum(n) FROM items GROUP BY 1;
\c
SET client_min_messages = warning;
UPDATE items_on_g SET tag = 'longer' WHERE id = 5 RETURNING tag;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE items SET tag = 'longer' WHERE id = 5 RETURNING tag;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main ALTER COLUMN tag TYPE varchar(4);
ALTER TABLE items_on_f ALTER COLUMN tag TYPE varchar(4);
ALTER TABLE items_on_g ALTER COLUMN tag TYPE varchar(4);
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items ALTER COLUMN tag TYPE varchar(4);
\o
\c
SET client_min_messages = warning;
UPDATE items_on_g SET tag = 'shrt' WHERE id = 5 RETURNING tag;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE items SET tag = 'shrt' WHERE id = 5 RETURNING tag;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main ALTER COLUMN tag TYPE varchar(4);
ALTER TABLE items_on_f ALTER COLUMN tag TYPE varchar(4);
ALTER TABLE items_on_g ALTER COLUMN tag TYPE varchar(4);
ALTER TABLE items_base_of_f ALTER COLUMN tag TYPE varchar(4);
ALTER TABLE items_base_of_g ALTER COLUMN tag TYPE varchar(4);
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items ALTER COLUMN tag TYPE varchar(4);
\o
\c
SET client_min_messages = warning;
UPDATE items_on_f SET tag = 'longer' WHERE id = 6;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET tag = 'longer' WHERE id = 6;
\c
SET client_min_messages = warning;
UPDATE items_on_f SET tag = 'f6' WHERE id = 6 RETURNING tag, pg_typeof(tag);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET tag = 'f6' WHERE id = 6 RETURNING tag, pg_typeof(tag);
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main ALTER COLUMN n TYPE text USING 'n' || n;
ALTER TABLE items_on_f ALTER COLUMN n TYPE text USING 'n' || n;
ALTER TABLE items_on_g ALTER COLUMN n TYPE text USING 'n' || n;
ALTER TABLE items_base_of_f ALTER COLUMN n TYPE text USING 'n' || n;
ALTER TABLE items_base_of_g ALTER COLUMN n TYPE text USING 'n' || n;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items ALTER COLUMN n TYPE text USING 'n' || n;
\o
\c
SET client_min_messages = warning;
UPDATE items_on_f SET n = n || '!' WHERE id = 1 RETURNING n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET n = n || '!' WHERE id = 1 RETURNING n;
\c
SET client_min_messages = warning;
SELECT id, n FROM items_on_main WHERE n LIKE 'n%' ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, n FROM items WHERE n LIKE 'n%' ORDER BY id;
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
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_f b FULL JOIN items_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_g b FULL JOIN items_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main ALTER COLUMN tag SET DEFAULT 'dflt';
ALTER TABLE items_on_f ALTER COLUMN tag SET DEFAULT 'dflt';
ALTER TABLE items_on_g ALTER COLUMN tag SET DEFAULT 'dflt';
ALTER TABLE items_base_of_f ALTER COLUMN tag SET DEFAULT 'dflt';
ALTER TABLE items_base_of_g ALTER COLUMN tag SET DEFAULT 'dflt';
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items ALTER COLUMN tag SET DEFAULT 'dflt';
\o
\c
SET client_min_messages = warning;
INSERT INTO items_on_f (id, val, n) VALUES (12, 'd', 'n12') RETURNING tag;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items (id, val, n) VALUES (12, 'd', 'n12') RETURNING tag;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main ALTER COLUMN tag DROP DEFAULT;
ALTER TABLE items_on_f ALTER COLUMN tag DROP DEFAULT;
ALTER TABLE items_on_g ALTER COLUMN tag DROP DEFAULT;
ALTER TABLE items_base_of_f ALTER COLUMN tag DROP DEFAULT;
ALTER TABLE items_base_of_g ALTER COLUMN tag DROP DEFAULT;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items ALTER COLUMN tag DROP DEFAULT;
\o
\c
SET client_min_messages = warning;
INSERT INTO items_on_main (id, val, n) VALUES (13, 'e', 'n13') RETURNING tag IS NULL;
\c
SET client_min_messages = warning;
INSERT INTO items (id, val, n) VALUES (13, 'e', 'n13') RETURNING tag IS NULL;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('k', 'main');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items_on_k (LIKE items_on_main INCLUDING ALL);
INSERT INTO items_on_k SELECT * FROM items_on_main;
CREATE TABLE items_base_of_k (LIKE items_on_main INCLUDING ALL);
INSERT INTO items_base_of_k SELECT * FROM items_on_main;
\o
\c
SET client_min_messages = warning;
UPDATE items_on_k SET n = 'k' WHERE id = 13 RETURNING n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
UPDATE items SET n = 'k' WHERE id = 13 RETURNING n;
\c
SET client_min_messages = warning;
INSERT INTO items_on_k (id, val) VALUES (14, 'x');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO items (id, val) VALUES (14, 'x');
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
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_f b FULL JOIN items_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_g b FULL JOIN items_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_k b FULL JOIN items_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_f b FULL JOIN items_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('f');
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TEMP TABLE moved AS SELECT coalesce(b.id, o.id) AS id FROM items_on_f b FULL JOIN items_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o);
DELETE FROM items_on_main WHERE id IN (SELECT id FROM moved);
INSERT INTO items_on_main SELECT * FROM items_on_f WHERE id IN (SELECT id FROM moved);
TRUNCATE items_on_f, items_base_of_f;
INSERT INTO items_on_f SELECT * FROM items_on_main;
INSERT INTO items_base_of_f SELECT * FROM items_on_main;
\o
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_g b FULL JOIN items_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('g');
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TEMP TABLE moved AS SELECT coalesce(b.id, o.id) AS id FROM items_on_g b FULL JOIN items_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o);
DELETE FROM items_on_main WHERE id IN (SELECT id FROM moved);
INSERT INTO items_on_main SELECT * FROM items_on_g WHERE id IN (SELECT id FROM moved);
TRUNCATE items_on_g, items_base_of_g;
INSERT INTO items_on_g SELECT * FROM items_on_main;
INSERT INTO items_base_of_g SELECT * FROM items_on_main;
\o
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
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_f b FULL JOIN items_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_g b FULL JOIN items_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_k b FULL JOIN items_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
DROP TABLE items_on_main, items_on_f, items_base_of_f, items_on_g, items_base_of_g, items, items_on_k, items_base_of_k;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
