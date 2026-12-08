\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items (id int PRIMARY KEY, sku text NOT NULL, qty int);
INSERT INTO items VALUES (1, 'a', 1), (2, 'b', 2), (3, 'c', -3), (4, 'd', 4);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items_on_main (id int PRIMARY KEY, sku text NOT NULL, qty int);
INSERT INTO items_on_main VALUES (1, 'a', 1), (2, 'b', 2), (3, 'c', -3), (4, 'd', 4);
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
SELECT count(*) FROM rowbranch.enabled;
\c
SET client_min_messages = warning;
UPDATE items_on_f SET qty = -20 WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET qty = -20 WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main ADD CONSTRAINT qty_pos CHECK (qty >= 0) NOT VALID;
ALTER TABLE items_on_f ADD CONSTRAINT qty_pos CHECK (qty >= 0) NOT VALID;
ALTER TABLE items_on_g ADD CONSTRAINT qty_pos CHECK (qty >= 0) NOT VALID;
ALTER TABLE items_base_of_f ADD CONSTRAINT qty_pos CHECK (qty >= 0) NOT VALID;
ALTER TABLE items_base_of_g ADD CONSTRAINT qty_pos CHECK (qty >= 0) NOT VALID;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items ADD CONSTRAINT qty_pos CHECK (qty >= 0) NOT VALID;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main ADD CONSTRAINT qty_pos CHECK (qty >= 0) NOT VALID;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items ADD CONSTRAINT qty_pos CHECK (qty >= 0) NOT VALID;
\o
\c
SET client_min_messages = warning;
INSERT INTO items_on_main VALUES (10, 'neg', -1);
\c
SET client_min_messages = warning;
INSERT INTO items VALUES (10, 'neg', -1);
\c
SET client_min_messages = warning;
UPDATE items_on_main SET sku = sku || '!' WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE items SET sku = sku || '!' WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO items_on_main VALUES (20, 'pos', 5) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO items VALUES (20, 'pos', 5) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO items_on_main VALUES (4, 'again', -4) ON CONFLICT (id) DO UPDATE SET qty = excluded.qty;
\c
SET client_min_messages = warning;
INSERT INTO items VALUES (4, 'again', -4) ON CONFLICT (id) DO UPDATE SET qty = excluded.qty;
\c
SET client_min_messages = warning;
INSERT INTO items_on_f VALUES (11, 'neg', -1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (11, 'neg', -1);
\c
SET client_min_messages = warning;
UPDATE items_on_f SET sku = sku || '!' WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET sku = sku || '!' WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO items_on_f VALUES (21, 'pos', 5) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (21, 'pos', 5) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO items_on_f VALUES (4, 'again', -4) ON CONFLICT (id) DO UPDATE SET qty = excluded.qty;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (4, 'again', -4) ON CONFLICT (id) DO UPDATE SET qty = excluded.qty;
\c
SET client_min_messages = warning;
INSERT INTO items_on_g VALUES (12, 'neg', -1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO items VALUES (12, 'neg', -1);
\c
SET client_min_messages = warning;
UPDATE items_on_g SET sku = sku || '!' WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE items SET sku = sku || '!' WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO items_on_g VALUES (22, 'pos', 5) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO items VALUES (22, 'pos', 5) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO items_on_g VALUES (4, 'again', -4) ON CONFLICT (id) DO UPDATE SET qty = excluded.qty;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO items VALUES (4, 'again', -4) ON CONFLICT (id) DO UPDATE SET qty = excluded.qty;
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
ALTER TABLE items_on_main VALIDATE CONSTRAINT qty_pos;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items VALIDATE CONSTRAINT qty_pos;
\o
\c
SET client_min_messages = warning;
UPDATE items_on_f SET qty = abs(qty) WHERE qty < 0 RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET qty = abs(qty) WHERE qty < 0 RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main VALIDATE CONSTRAINT qty_pos;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items VALIDATE CONSTRAINT qty_pos;
\o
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
\o /dev/null
BEGIN;
ALTER TABLE items_on_main VALIDATE CONSTRAINT qty_pos;
ALTER TABLE items_on_f VALIDATE CONSTRAINT qty_pos;
ALTER TABLE items_on_g VALIDATE CONSTRAINT qty_pos;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items VALIDATE CONSTRAINT qty_pos;
\o
\c
SET client_min_messages = warning;
UPDATE items_on_g SET qty = 7 WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE items SET qty = 7 WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main VALIDATE CONSTRAINT qty_pos;
ALTER TABLE items_on_f VALIDATE CONSTRAINT qty_pos;
ALTER TABLE items_on_g VALIDATE CONSTRAINT qty_pos;
ALTER TABLE items_base_of_f VALIDATE CONSTRAINT qty_pos;
ALTER TABLE items_base_of_g VALIDATE CONSTRAINT qty_pos;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items VALIDATE CONSTRAINT qty_pos;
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
SELECT rowbranch.drop_branch('g');
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main VALIDATE CONSTRAINT qty_pos;
ALTER TABLE items_on_f VALIDATE CONSTRAINT qty_pos;
ALTER TABLE items_base_of_f VALIDATE CONSTRAINT qty_pos;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items VALIDATE CONSTRAINT qty_pos;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main VALIDATE CONSTRAINT qty_pos;
ALTER TABLE items_on_f VALIDATE CONSTRAINT qty_pos;
ALTER TABLE items_base_of_f VALIDATE CONSTRAINT qty_pos;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items VALIDATE CONSTRAINT qty_pos;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main VALIDATE CONSTRAINT no_such_check;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items VALIDATE CONSTRAINT no_such_check;
\o
\c
SET client_min_messages = warning;
UPDATE items_on_main SET qty = -qty WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE items SET qty = -qty WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE items_on_f SET qty = -qty WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET qty = -qty WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('h', 'f');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items_on_h (LIKE items_on_f INCLUDING ALL);
INSERT INTO items_on_h SELECT * FROM items_on_f;
CREATE TABLE items_base_of_h (LIKE items_on_f INCLUDING ALL);
INSERT INTO items_base_of_h SELECT * FROM items_on_f;
\o
\c
SET client_min_messages = warning;
INSERT INTO items_on_h VALUES (30, 'h', -1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'h';
INSERT INTO items VALUES (30, 'h', -1);
\c
SET client_min_messages = warning;
INSERT INTO items_on_h VALUES (31, 'h', 1) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'h';
INSERT INTO items VALUES (31, 'h', 1) RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main DROP CONSTRAINT qty_pos;
ALTER TABLE items_on_f DROP CONSTRAINT qty_pos;
ALTER TABLE items_on_h DROP CONSTRAINT qty_pos;
ALTER TABLE items_base_of_f DROP CONSTRAINT qty_pos;
ALTER TABLE items_base_of_h DROP CONSTRAINT qty_pos;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items DROP CONSTRAINT qty_pos;
\o
\c
SET client_min_messages = warning;
INSERT INTO items_on_h VALUES (32, 'h', -1) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'h';
INSERT INTO items VALUES (32, 'h', -1) RETURNING id;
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
SELECT to_jsonb(r) FROM items_on_h r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'h';
SELECT to_jsonb(r) FROM items r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_f b FULL JOIN items_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('h') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_h b FULL JOIN items_base_of_h o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
DROP TABLE items_on_main, items, items_on_f, items_base_of_f, items_on_g, items_base_of_g, items_on_h, items_base_of_h;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
