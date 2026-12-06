\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items_log (id int PRIMARY KEY, name text);
INSERT INTO items_log VALUES (1, 'one'), (2, 'two'), (3, 'three');
CREATE TABLE items (id int PRIMARY KEY, n int, body text);
INSERT INTO items SELECT g, g, 'row ' || g FROM generate_series(1, 6) g;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items_on_main_log (id int PRIMARY KEY, name text);
INSERT INTO items_on_main_log VALUES (1, 'one'), (2, 'two'), (3, 'three');
CREATE TABLE items_on_main (id int PRIMARY KEY, n int, body text);
INSERT INTO items_on_main SELECT g, g, 'row ' || g FROM generate_series(1, 6) g;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('items');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('items_log');
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.enabled;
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
CREATE TABLE items_on_f_log (LIKE items_on_main_log INCLUDING ALL);
INSERT INTO items_on_f_log SELECT * FROM items_on_main_log;
\o
\c
SET client_min_messages = warning;
UPDATE items_on_f SET n = 60, body = 'f6' WHERE id = 6 RETURNING id, n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET n = 60, body = 'f6' WHERE id = 6 RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO items_on_f VALUES (7, 7, 'f7') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (7, 7, 'f7') RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM items_on_f WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM items WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE items_on_main SET n = 10 WHERE id = 1 RETURNING id, n;
\c
SET client_min_messages = warning;
UPDATE items SET n = 10 WHERE id = 1 RETURNING id, n;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main ADD COLUMN code text UNIQUE;
ALTER TABLE items_on_f ADD COLUMN code text UNIQUE;
ALTER TABLE items_base_of_f ADD COLUMN code text UNIQUE;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items ADD COLUMN code text UNIQUE;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main ADD COLUMN dflt int DEFAULT 7 UNIQUE;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items ADD COLUMN dflt int DEFAULT 7 UNIQUE;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main ADD COLUMN ref int REFERENCES items_on_main_log;
ALTER TABLE items_on_f ADD COLUMN ref int REFERENCES items_on_f_log;
ALTER TABLE items_base_of_f ADD COLUMN ref int REFERENCES items_on_f_log;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items ADD COLUMN ref int REFERENCES items_log;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main ADD COLUMN badref int DEFAULT 9 REFERENCES items_on_main_log;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items ADD COLUMN badref int DEFAULT 9 REFERENCES items_log;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main ADD COLUMN owner int DEFAULT 2 REFERENCES items_on_main_log;
ALTER TABLE items_on_f ADD COLUMN owner int DEFAULT 2 REFERENCES items_on_f_log;
ALTER TABLE items_base_of_f ADD COLUMN owner int DEFAULT 2 REFERENCES items_on_f_log;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items ADD COLUMN owner int DEFAULT 2 REFERENCES items_log;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main ADD COLUMN IF NOT EXISTS ref int REFERENCES items_on_main_log;
ALTER TABLE items_on_f ADD COLUMN IF NOT EXISTS ref int REFERENCES items_on_f_log;
ALTER TABLE items_base_of_f ADD COLUMN IF NOT EXISTS ref int REFERENCES items_on_f_log;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items ADD COLUMN IF NOT EXISTS ref int REFERENCES items_log;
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
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_f b FULL JOIN items_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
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
\o /dev/null
CREATE TABLE items_on_g_log (LIKE items_on_main_log INCLUDING ALL);
INSERT INTO items_on_g_log SELECT * FROM items_on_main_log;
ALTER TABLE items_on_g ADD FOREIGN KEY (ref) REFERENCES items_on_g_log, ADD FOREIGN KEY (owner) REFERENCES items_on_g_log;
ALTER TABLE items_base_of_g ADD FOREIGN KEY (ref) REFERENCES items_on_g_log, ADD FOREIGN KEY (owner) REFERENCES items_on_g_log;
\o
\c
SET client_min_messages = warning;
UPDATE items_on_main SET code = 'm' WHERE id = 3 RETURNING id, code;
\c
SET client_min_messages = warning;
UPDATE items SET code = 'm' WHERE id = 3 RETURNING id, code;
\c
SET client_min_messages = warning;
UPDATE items_on_f SET code = 'm' WHERE id = 4 RETURNING id, code;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET code = 'm' WHERE id = 4 RETURNING id, code;
\c
SET client_min_messages = warning;
UPDATE items_on_f SET code = 'a' WHERE id = 2 RETURNING id, code;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET code = 'a' WHERE id = 2 RETURNING id, code;
\c
SET client_min_messages = warning;
INSERT INTO items_on_f (id, n, body, code) VALUES (8, 8, 'f8', 'a');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items (id, n, body, code) VALUES (8, 8, 'f8', 'a');
\c
SET client_min_messages = warning;
INSERT INTO items_on_main (id, n, body, code) VALUES (9, 9, 'm9', 'm');
\c
SET client_min_messages = warning;
INSERT INTO items (id, n, body, code) VALUES (9, 9, 'm9', 'm');
\c
SET client_min_messages = warning;
UPDATE items_on_main SET code = 'n' WHERE id = 3 RETURNING id, code;
\c
SET client_min_messages = warning;
UPDATE items SET code = 'n' WHERE id = 3 RETURNING id, code;
\c
SET client_min_messages = warning;
INSERT INTO items_on_g (id, n, body, code, ref) VALUES (20, 20, 'g20', 'g', 3) RETURNING id, code, ref, owner;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO items (id, n, body, code, ref) VALUES (20, 20, 'g20', 'g', 3) RETURNING id, code, ref, owner;
\c
SET client_min_messages = warning;
INSERT INTO items_on_g (id, n, body, code, ref) VALUES (21, 21, 'g21', 'g', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO items (id, n, body, code, ref) VALUES (21, 21, 'g21', 'g', 1);
\c
SET client_min_messages = warning;
INSERT INTO items_on_g (id, n, body, code, ref) VALUES (22, 22, 'g22', 'h', 4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO items (id, n, body, code, ref) VALUES (22, 22, 'g22', 'h', 4);
\c
SET client_min_messages = warning;
INSERT INTO items_on_f (id, n, body, code) VALUES (30, 0, 'x', 'a') ON CONFLICT ON CONSTRAINT items_on_f_code_key DO UPDATE SET body = 'by name' RETURNING id, code, body;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items (id, n, body, code) VALUES (30, 0, 'x', 'a') ON CONFLICT ON CONSTRAINT items_code_key DO UPDATE SET body = 'by name' RETURNING id, code, body;
\c
SET client_min_messages = warning;
UPDATE items_on_f SET ref = 3 WHERE id = 2 RETURNING id, ref;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET ref = 3 WHERE id = 2 RETURNING id, ref;
\c
SET client_min_messages = warning;
UPDATE items_on_f SET ref = 4 WHERE id = 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET ref = 4 WHERE id = 2;
\c
SET client_min_messages = warning;
INSERT INTO items_on_main (id, n, body, ref) VALUES (10, 10, 'm10', 5);
\c
SET client_min_messages = warning;
INSERT INTO items (id, n, body, ref) VALUES (10, 10, 'm10', 5);
\c
SET client_min_messages = warning;
INSERT INTO items_on_main (id, n, body, ref) VALUES (10, 10, 'm10', 1) RETURNING id, ref, owner;
\c
SET client_min_messages = warning;
INSERT INTO items (id, n, body, ref) VALUES (10, 10, 'm10', 1) RETURNING id, ref, owner;
\c
SET client_min_messages = warning;
DELETE FROM items_on_f_log WHERE id = 3;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM items_log WHERE id = 3;
\c
SET client_min_messages = warning;
DELETE FROM items_on_main_log WHERE id = 2;
\c
SET client_min_messages = warning;
DELETE FROM items_log WHERE id = 2;
\c
SET client_min_messages = warning;
INSERT INTO items_on_f (id, n, body) VALUES (13, 13, 'f13') RETURNING id, code, ref, owner;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items (id, n, body) VALUES (13, 13, 'f13') RETURNING id, code, ref, owner;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main DROP CONSTRAINT items_on_main_owner_fkey;
ALTER TABLE items_on_f DROP CONSTRAINT items_on_f_owner_fkey;
ALTER TABLE items_on_g DROP CONSTRAINT items_on_g_owner_fkey;
ALTER TABLE items_base_of_f DROP CONSTRAINT items_base_of_f_owner_fkey;
ALTER TABLE items_base_of_g DROP CONSTRAINT items_base_of_g_owner_fkey;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items DROP CONSTRAINT items_owner_fkey;
\o
\c
SET client_min_messages = warning;
UPDATE items_on_main SET owner = 99 WHERE id = 10 RETURNING id, owner;
\c
SET client_min_messages = warning;
UPDATE items SET owner = 99 WHERE id = 10 RETURNING id, owner;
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
ALTER TABLE items_on_main ADD COLUMN twice int GENERATED ALWAYS AS (n * 2) STORED;
ALTER TABLE items_on_f ADD COLUMN twice int GENERATED ALWAYS AS (n * 2) STORED;
ALTER TABLE items_on_g ADD COLUMN twice int GENERATED ALWAYS AS (n * 2) STORED;
ALTER TABLE items_base_of_f ADD COLUMN twice int GENERATED ALWAYS AS (n * 2) STORED;
ALTER TABLE items_base_of_g ADD COLUMN twice int GENERATED ALWAYS AS (n * 2) STORED;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items ADD COLUMN twice int GENERATED ALWAYS AS (n * 2) STORED;
\o
\c
SET client_min_messages = warning;
UPDATE items_on_f SET n = 21 WHERE id = 2 RETURNING id, n, twice;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET n = 21 WHERE id = 2 RETURNING id, n, twice;
\c
SET client_min_messages = warning;
INSERT INTO items_on_main (id, n, body) VALUES (11, 11, 'm11') RETURNING id, twice;
\c
SET client_min_messages = warning;
INSERT INTO items (id, n, body) VALUES (11, 11, 'm11') RETURNING id, twice;
\c
SET client_min_messages = warning;
INSERT INTO items_on_f (id, n, body, twice) VALUES (12, 1, 'x', 5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items (id, n, body, twice) VALUES (12, 1, 'x', 5);
\c
SET client_min_messages = warning;
UPDATE items_on_main SET twice = 1 WHERE id = 1;
\c
SET client_min_messages = warning;
UPDATE items SET twice = 1 WHERE id = 1;
\c
SET client_min_messages = warning;
SELECT id, n, twice FROM items_on_g ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT id, n, twice FROM items ORDER BY id;
\c
SET client_min_messages = warning;
INSERT INTO items_on_f (id, n, body) VALUES (14, NULL, 'f14') RETURNING id, twice;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items (id, n, body) VALUES (14, NULL, 'f14') RETURNING id, twice;
\c
SET client_min_messages = warning;
UPDATE items_on_main SET twice = DEFAULT, n = 3 WHERE id = 3 RETURNING id, twice;
\c
SET client_min_messages = warning;
UPDATE items SET twice = DEFAULT, n = 3 WHERE id = 3 RETURNING id, twice;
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
DROP TABLE items_on_main_log, items_on_main, items, items_log, items_on_f, items_base_of_f, items_on_f_log, items_on_g, items_base_of_g, items_on_g_log;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
