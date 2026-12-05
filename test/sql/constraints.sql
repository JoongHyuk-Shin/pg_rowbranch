\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL, n int);
INSERT INTO items SELECT k, 'v' || k, k * 10 FROM generate_series(1, 6) k;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items_on_main (id int PRIMARY KEY, val text NOT NULL, n int);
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
UPDATE items_on_f SET n = -1 WHERE id = 2 RETURNING n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET n = -1 WHERE id = 2 RETURNING n;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main ADD CONSTRAINT n_positive CHECK (n > 0);
ALTER TABLE items_on_f ADD CONSTRAINT n_positive CHECK (n > 0);
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items ADD CONSTRAINT n_positive CHECK (n > 0);
\o
\c
SET client_min_messages = warning;
UPDATE items_on_f SET n = 0 WHERE id = 2 RETURNING n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET n = 0 WHERE id = 2 RETURNING n;
\c
SET client_min_messages = warning;
UPDATE items_on_f SET n = 22 WHERE id = 2 RETURNING n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET n = 22 WHERE id = 2 RETURNING n;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main ADD CONSTRAINT n_positive CHECK (n > 0);
ALTER TABLE items_on_f ADD CONSTRAINT n_positive CHECK (n > 0);
ALTER TABLE items_on_g ADD CONSTRAINT n_positive CHECK (n > 0);
ALTER TABLE items_base_of_f ADD CONSTRAINT n_positive CHECK (n > 0);
ALTER TABLE items_base_of_g ADD CONSTRAINT n_positive CHECK (n > 0);
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items ADD CONSTRAINT n_positive CHECK (n > 0);
\o
\c
SET client_min_messages = warning;
INSERT INTO items_on_main VALUES (10, 'x', 0);
\c
SET client_min_messages = warning;
INSERT INTO items VALUES (10, 'x', 0);
\c
SET client_min_messages = warning;
INSERT INTO items_on_f VALUES (10, 'x', 0);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (10, 'x', 0);
\c
SET client_min_messages = warning;
INSERT INTO items_on_g VALUES (10, 'x', 0);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO items VALUES (10, 'x', 0);
\c
SET client_min_messages = warning;
UPDATE items_on_g SET n = -5 WHERE id = 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE items SET n = -5 WHERE id = 1;
\c
SET client_min_messages = warning;
UPDATE items_on_f SET n = n - 10 WHERE id IN (1, 3) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET n = n - 10 WHERE id IN (1, 3) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO items_on_main VALUES (20, 'm20', NULL) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO items VALUES (20, 'm20', NULL) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO items_on_g VALUES (10, 'g10', 1) ON CONFLICT (id) DO UPDATE SET n = -1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO items VALUES (10, 'g10', 1) ON CONFLICT (id) DO UPDATE SET n = -1;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main ADD CONSTRAINT n_positive CHECK (n > -100);
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items ADD CONSTRAINT n_positive CHECK (n > -100);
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
ALTER TABLE items_on_main DROP CONSTRAINT n_positive;
ALTER TABLE items_on_f DROP CONSTRAINT n_positive;
ALTER TABLE items_on_g DROP CONSTRAINT n_positive;
ALTER TABLE items_base_of_f DROP CONSTRAINT n_positive;
ALTER TABLE items_base_of_g DROP CONSTRAINT n_positive;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items DROP CONSTRAINT n_positive;
\o
\c
SET client_min_messages = warning;
INSERT INTO items_on_f VALUES (11, 'f11', 0) RETURNING n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (11, 'f11', 0) RETURNING n;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main DROP CONSTRAINT n_positive;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items DROP CONSTRAINT n_positive;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main DROP CONSTRAINT IF EXISTS n_positive;
ALTER TABLE items_on_f DROP CONSTRAINT IF EXISTS n_positive;
ALTER TABLE items_on_g DROP CONSTRAINT IF EXISTS n_positive;
ALTER TABLE items_base_of_f DROP CONSTRAINT IF EXISTS n_positive;
ALTER TABLE items_base_of_g DROP CONSTRAINT IF EXISTS n_positive;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items DROP CONSTRAINT IF EXISTS n_positive;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main ADD CHECK (n < 1000);
ALTER TABLE items_on_f ADD CHECK (n < 1000);
ALTER TABLE items_on_g ADD CHECK (n < 1000);
ALTER TABLE items_base_of_f ADD CHECK (n < 1000);
ALTER TABLE items_base_of_g ADD CHECK (n < 1000);
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items ADD CHECK (n < 1000);
\o
\c
SET client_min_messages = warning;
UPDATE items_on_g SET n = 1000 WHERE id = 4;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE items SET n = 1000 WHERE id = 4;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main DROP CONSTRAINT items_on_main_n_check;
ALTER TABLE items_on_f DROP CONSTRAINT items_on_f_n_check;
ALTER TABLE items_on_g DROP CONSTRAINT items_on_g_n_check;
ALTER TABLE items_base_of_f DROP CONSTRAINT items_base_of_f_n_check;
ALTER TABLE items_base_of_g DROP CONSTRAINT items_base_of_g_n_check;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items DROP CONSTRAINT items_n_check;
\o
\c
SET client_min_messages = warning;
UPDATE items_on_g SET n = 1000 WHERE id = 4 RETURNING n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE items SET n = 1000 WHERE id = 4 RETURNING n;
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
UPDATE items_on_g SET val = 'v1' WHERE id = 3 RETURNING val;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE items SET val = 'v1' WHERE id = 3 RETURNING val;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main ADD CONSTRAINT items_on_main_val_key UNIQUE (val);
ALTER TABLE items_on_f ADD CONSTRAINT items_on_f_val_key UNIQUE (val);
ALTER TABLE items_on_g ADD CONSTRAINT items_on_g_val_key UNIQUE (val);
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items ADD CONSTRAINT items_val_key UNIQUE (val);
\o
\c
SET client_min_messages = warning;
UPDATE items_on_g SET val = 'g3' WHERE id = 3 RETURNING val;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE items SET val = 'g3' WHERE id = 3 RETURNING val;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main ADD CONSTRAINT items_on_main_val_key UNIQUE (val);
ALTER TABLE items_on_f ADD CONSTRAINT items_on_f_val_key UNIQUE (val);
ALTER TABLE items_on_g ADD CONSTRAINT items_on_g_val_key UNIQUE (val);
ALTER TABLE items_base_of_f ADD CONSTRAINT items_base_of_f_val_key UNIQUE (val);
ALTER TABLE items_base_of_g ADD CONSTRAINT items_base_of_g_val_key UNIQUE (val);
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items ADD CONSTRAINT items_val_key UNIQUE (val);
\o
\c
SET client_min_messages = warning;
INSERT INTO items_on_f VALUES (12, 'v1', 5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (12, 'v1', 5);
\c
SET client_min_messages = warning;
UPDATE items_on_f SET val = 'free' WHERE id = 1 RETURNING val;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET val = 'free' WHERE id = 1 RETURNING val;
\c
SET client_min_messages = warning;
INSERT INTO items_on_f VALUES (12, 'v1', 5) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (12, 'v1', 5) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO items_on_main VALUES (12, 'v1', 5);
\c
SET client_min_messages = warning;
INSERT INTO items VALUES (12, 'v1', 5);
\c
SET client_min_messages = warning;
INSERT INTO items_on_g VALUES (13, 'g3', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO items VALUES (13, 'g3', 1);
\c
SET client_min_messages = warning;
UPDATE items_on_g SET val = 'v5' WHERE id = 6;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE items SET val = 'v5' WHERE id = 6;
\c
SET client_min_messages = warning;
INSERT INTO items_on_main VALUES (14, 'v5', 9) ON CONFLICT (val) DO UPDATE SET n = 99 RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO items VALUES (14, 'v5', 9) ON CONFLICT (val) DO UPDATE SET n = 99 RETURNING id, n;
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
INSERT INTO items_on_k VALUES (15, 'v6', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO items VALUES (15, 'v6', 1);
\c
SET client_min_messages = warning;
INSERT INTO items_on_k VALUES (15, 'k15', 1) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO items VALUES (15, 'k15', 1) RETURNING id;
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
\o /dev/null
BEGIN;
ALTER TABLE items_on_main DROP CONSTRAINT items_on_main_val_key;
ALTER TABLE items_on_f DROP CONSTRAINT items_on_f_val_key;
ALTER TABLE items_on_g DROP CONSTRAINT items_on_g_val_key;
ALTER TABLE items_on_k DROP CONSTRAINT items_on_k_val_key;
ALTER TABLE items_base_of_f DROP CONSTRAINT items_base_of_f_val_key;
ALTER TABLE items_base_of_g DROP CONSTRAINT items_base_of_g_val_key;
ALTER TABLE items_base_of_k DROP CONSTRAINT items_base_of_k_val_key;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items DROP CONSTRAINT items_val_key;
\o
\c
SET client_min_messages = warning;
INSERT INTO items_on_main VALUES (16, 'v2', 1) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO items VALUES (16, 'v2', 1) RETURNING id;
\c
SET client_min_messages = warning;
UPDATE items_on_k SET val = 'v6' WHERE id = 15 RETURNING val;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
UPDATE items SET val = 'v6' WHERE id = 15 RETURNING val;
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
DROP TABLE items_on_main, items, items_on_f, items_base_of_f, items_on_g, items_base_of_g, items_on_k, items_base_of_k;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
