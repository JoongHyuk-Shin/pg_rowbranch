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
UPDATE items_on_f SET n = 21 WHERE id = 2 RETURNING n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET n = 21 WHERE id = 2 RETURNING n;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main ALTER COLUMN n TYPE bigint, ALTER COLUMN n SET DEFAULT 5, ALTER COLUMN n SET NOT NULL;
ALTER TABLE items_on_f ALTER COLUMN n TYPE bigint, ALTER COLUMN n SET DEFAULT 5, ALTER COLUMN n SET NOT NULL;
ALTER TABLE items_on_g ALTER COLUMN n TYPE bigint, ALTER COLUMN n SET DEFAULT 5, ALTER COLUMN n SET NOT NULL;
ALTER TABLE items_base_of_f ALTER COLUMN n TYPE bigint, ALTER COLUMN n SET DEFAULT 5, ALTER COLUMN n SET NOT NULL;
ALTER TABLE items_base_of_g ALTER COLUMN n TYPE bigint, ALTER COLUMN n SET DEFAULT 5, ALTER COLUMN n SET NOT NULL;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items ALTER COLUMN n TYPE bigint, ALTER COLUMN n SET DEFAULT 5, ALTER COLUMN n SET NOT NULL;
\o
\c
SET client_min_messages = warning;
INSERT INTO items_on_g (id, val) VALUES (10, 'g10') RETURNING n, pg_typeof(n);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO items (id, val) VALUES (10, 'g10') RETURNING n, pg_typeof(n);
\c
SET client_min_messages = warning;
UPDATE items_on_f SET n = NULL WHERE id = 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET n = NULL WHERE id = 1;
\c
SET client_min_messages = warning;
UPDATE items_on_f SET n = 5000000000 WHERE id = 1 RETURNING n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET n = 5000000000 WHERE id = 1 RETURNING n;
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
ALTER TABLE items_on_main ADD COLUMN price numeric DEFAULT 1.5, ADD COLUMN note text, DROP COLUMN tag;
ALTER TABLE items_on_f ADD COLUMN price numeric DEFAULT 1.5, ADD COLUMN note text, DROP COLUMN tag;
ALTER TABLE items_on_g ADD COLUMN price numeric DEFAULT 1.5, ADD COLUMN note text, DROP COLUMN tag;
ALTER TABLE items_base_of_f ADD COLUMN price numeric DEFAULT 1.5, ADD COLUMN note text, DROP COLUMN tag;
ALTER TABLE items_base_of_g ADD COLUMN price numeric DEFAULT 1.5, ADD COLUMN note text, DROP COLUMN tag;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items ADD COLUMN price numeric DEFAULT 1.5, ADD COLUMN note text, DROP COLUMN tag;
\o
\c
SET client_min_messages = warning;
INSERT INTO items_on_f (id, val) VALUES (11, 'f11') RETURNING price, note IS NULL;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items (id, val) VALUES (11, 'f11') RETURNING price, note IS NULL;
\c
SET client_min_messages = warning;
SELECT * FROM items_on_main WHERE id = 1;
\c
SET client_min_messages = warning;
SELECT * FROM items WHERE id = 1;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main ADD CONSTRAINT price_positive CHECK (price > 0), ALTER COLUMN note SET DEFAULT 'n/a', ALTER COLUMN val DROP NOT NULL;
ALTER TABLE items_on_f ADD CONSTRAINT price_positive CHECK (price > 0), ALTER COLUMN note SET DEFAULT 'n/a', ALTER COLUMN val DROP NOT NULL;
ALTER TABLE items_on_g ADD CONSTRAINT price_positive CHECK (price > 0), ALTER COLUMN note SET DEFAULT 'n/a', ALTER COLUMN val DROP NOT NULL;
ALTER TABLE items_base_of_f ADD CONSTRAINT price_positive CHECK (price > 0), ALTER COLUMN note SET DEFAULT 'n/a', ALTER COLUMN val DROP NOT NULL;
ALTER TABLE items_base_of_g ADD CONSTRAINT price_positive CHECK (price > 0), ALTER COLUMN note SET DEFAULT 'n/a', ALTER COLUMN val DROP NOT NULL;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items ADD CONSTRAINT price_positive CHECK (price > 0), ALTER COLUMN note SET DEFAULT 'n/a', ALTER COLUMN val DROP NOT NULL;
\o
\c
SET client_min_messages = warning;
UPDATE items_on_g SET price = -1 WHERE id = 3;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE items SET price = -1 WHERE id = 3;
\c
SET client_min_messages = warning;
INSERT INTO items_on_g (id) VALUES (12) RETURNING val IS NULL, note, price;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO items (id) VALUES (12) RETURNING val IS NULL, note, price;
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
ALTER TABLE items_on_main ADD COLUMN extra int DEFAULT 0, ALTER COLUMN note SET NOT NULL;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items ADD COLUMN extra int DEFAULT 0, ALTER COLUMN note SET NOT NULL;
\o
\c
SET client_min_messages = warning;
SELECT extra FROM items_on_main LIMIT 1;
\c
SET client_min_messages = warning;
SELECT extra FROM items LIMIT 1;
\c
SET client_min_messages = warning;
INSERT INTO items_on_f (id, val, note) VALUES (13, 'f13', NULL) RETURNING note IS NULL;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items (id, val, note) VALUES (13, 'f13', NULL) RETURNING note IS NULL;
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
ALTER TABLE items_on_main DROP CONSTRAINT price_positive, DROP COLUMN note, ADD COLUMN flag boolean NOT NULL DEFAULT false;
ALTER TABLE items_on_f DROP CONSTRAINT price_positive, DROP COLUMN note, ADD COLUMN flag boolean NOT NULL DEFAULT false;
ALTER TABLE items_on_g DROP CONSTRAINT price_positive, DROP COLUMN note, ADD COLUMN flag boolean NOT NULL DEFAULT false;
ALTER TABLE items_base_of_f DROP CONSTRAINT price_positive, DROP COLUMN note, ADD COLUMN flag boolean NOT NULL DEFAULT false;
ALTER TABLE items_base_of_g DROP CONSTRAINT price_positive, DROP COLUMN note, ADD COLUMN flag boolean NOT NULL DEFAULT false;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items DROP CONSTRAINT price_positive, DROP COLUMN note, ADD COLUMN flag boolean NOT NULL DEFAULT false;
\o
\c
SET client_min_messages = warning;
UPDATE items_on_g SET price = -1 WHERE id = 3 RETURNING price, flag;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE items SET price = -1 WHERE id = 3 RETURNING price, flag;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main ADD COLUMN code text, ADD CONSTRAINT items_on_main_code_key UNIQUE (code);
ALTER TABLE items_on_f ADD COLUMN code text, ADD CONSTRAINT items_on_f_code_key UNIQUE (code);
ALTER TABLE items_on_g ADD COLUMN code text, ADD CONSTRAINT items_on_g_code_key UNIQUE (code);
ALTER TABLE items_base_of_f ADD COLUMN code text, ADD CONSTRAINT items_base_of_f_code_key UNIQUE (code);
ALTER TABLE items_base_of_g ADD COLUMN code text, ADD CONSTRAINT items_base_of_g_code_key UNIQUE (code);
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items ADD COLUMN code text, ADD CONSTRAINT items_code_key UNIQUE (code);
\o
\c
SET client_min_messages = warning;
INSERT INTO items_on_f (id, val, code) VALUES (14, 'f14', 'a') RETURNING code;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items (id, val, code) VALUES (14, 'f14', 'a') RETURNING code;
\c
SET client_min_messages = warning;
INSERT INTO items_on_f (id, val, code) VALUES (15, 'f15', 'a');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items (id, val, code) VALUES (15, 'f15', 'a');
\c
SET client_min_messages = warning;
INSERT INTO items_on_g (id, val, code) VALUES (16, 'g16', 'b') RETURNING code;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO items (id, val, code) VALUES (16, 'g16', 'b') RETURNING code;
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
INSERT INTO items_on_k (id, val) VALUES (17, 'k17') RETURNING flag, n, price;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO items (id, val) VALUES (17, 'k17') RETURNING flag, n, price;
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
