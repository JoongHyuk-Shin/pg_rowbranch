\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE parts_on_main (id int PRIMARY KEY, code varchar(8) NOT NULL UNIQUE, val text NOT NULL, n smallint);
INSERT INTO parts_on_main SELECT k, 'c' || k, 'v' || k, k FROM generate_series(1, 6) k;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE parts (id int PRIMARY KEY, code varchar(8) NOT NULL UNIQUE, val text NOT NULL, n smallint);
INSERT INTO parts SELECT k, 'c' || k, 'v' || k, k FROM generate_series(1, 6) k;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('parts');
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.enabled;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE parts_on_f (id int PRIMARY KEY, code varchar(8) NOT NULL UNIQUE, val text NOT NULL, n smallint);
SET session_replication_role = replica;
INSERT INTO parts_on_f SELECT * FROM parts_on_main;
CREATE TABLE parts_on_base_of_f AS SELECT * FROM parts_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f', 'main');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE parts_on_g (id int PRIMARY KEY, code varchar(8) NOT NULL UNIQUE, val text NOT NULL, n smallint);
SET session_replication_role = replica;
INSERT INTO parts_on_g SELECT * FROM parts_on_main;
CREATE TABLE parts_on_base_of_g AS SELECT * FROM parts_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('g', 'main');
\o
\c
SET client_min_messages = warning;
UPDATE parts_on_f SET val = 'f2' WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE parts SET val = 'f2' WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM parts_on_g WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM parts WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO parts_on_g VALUES (7, 'c7', 'g7', 7) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO parts VALUES (7, 'c7', 'g7', 7) RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE parts_on_main ALTER COLUMN id TYPE bigint, ALTER COLUMN n TYPE int;
ALTER TABLE parts_on_f ALTER COLUMN id TYPE bigint, ALTER COLUMN n TYPE int;
ALTER TABLE parts_on_g ALTER COLUMN id TYPE bigint, ALTER COLUMN n TYPE int;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE parts ALTER COLUMN id TYPE bigint, ALTER COLUMN n TYPE int;
\o
\c
SET client_min_messages = warning;
INSERT INTO parts_on_main VALUES (3000000000, 'big', 'big', 100000) RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO parts VALUES (3000000000, 'big', 'big', 100000) RETURNING id, n;
\c
SET client_min_messages = warning;
SELECT pg_typeof(id)::text, id, n FROM parts_on_main WHERE id = 3000000000;
\c
SET client_min_messages = warning;
SELECT pg_typeof(id)::text, id, n FROM parts WHERE id = 3000000000;
\c
SET client_min_messages = warning;
UPDATE parts_on_main SET val = val || '!' WHERE id = 3000000000 RETURNING id, val;
\c
SET client_min_messages = warning;
UPDATE parts SET val = val || '!' WHERE id = 3000000000 RETURNING id, val;
\c
SET client_min_messages = warning;
UPDATE parts_on_main SET id = id + 1 WHERE id = 3000000000 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE parts SET id = id + 1 WHERE id = 3000000000 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM parts_on_main WHERE id = 3000000001 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM parts WHERE id = 3000000001 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO parts_on_main VALUES (1, 'dup', 'dup', 1);
\c
SET client_min_messages = warning;
INSERT INTO parts VALUES (1, 'dup', 'dup', 1);
\c
SET client_min_messages = warning;
INSERT INTO parts_on_main VALUES (2, 'x', 'up', 1) ON CONFLICT (id) DO UPDATE SET val = EXCLUDED.val RETURNING id, val;
\c
SET client_min_messages = warning;
INSERT INTO parts VALUES (2, 'x', 'up', 1) ON CONFLICT (id) DO UPDATE SET val = EXCLUDED.val RETURNING id, val;
\c
SET client_min_messages = warning;
SELECT id, val FROM parts_on_main WHERE id = 4;
\c
SET client_min_messages = warning;
SELECT id, val FROM parts WHERE id = 4;
\c
SET client_min_messages = warning;
INSERT INTO parts_on_f VALUES (3000000000, 'big', 'big', 100000) RETURNING id, n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO parts VALUES (3000000000, 'big', 'big', 100000) RETURNING id, n;
\c
SET client_min_messages = warning;
SELECT pg_typeof(id)::text, id, n FROM parts_on_f WHERE id = 3000000000;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT pg_typeof(id)::text, id, n FROM parts WHERE id = 3000000000;
\c
SET client_min_messages = warning;
UPDATE parts_on_f SET val = val || '!' WHERE id = 3000000000 RETURNING id, val;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE parts SET val = val || '!' WHERE id = 3000000000 RETURNING id, val;
\c
SET client_min_messages = warning;
UPDATE parts_on_f SET id = id + 1 WHERE id = 3000000000 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE parts SET id = id + 1 WHERE id = 3000000000 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM parts_on_f WHERE id = 3000000001 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM parts WHERE id = 3000000001 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO parts_on_f VALUES (1, 'dup', 'dup', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO parts VALUES (1, 'dup', 'dup', 1);
\c
SET client_min_messages = warning;
INSERT INTO parts_on_f VALUES (2, 'x', 'up', 1) ON CONFLICT (id) DO UPDATE SET val = EXCLUDED.val RETURNING id, val;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO parts VALUES (2, 'x', 'up', 1) ON CONFLICT (id) DO UPDATE SET val = EXCLUDED.val RETURNING id, val;
\c
SET client_min_messages = warning;
SELECT id, val FROM parts_on_f WHERE id = 4;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, val FROM parts WHERE id = 4;
\c
SET client_min_messages = warning;
INSERT INTO parts_on_g VALUES (3000000000, 'big', 'big', 100000) RETURNING id, n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO parts VALUES (3000000000, 'big', 'big', 100000) RETURNING id, n;
\c
SET client_min_messages = warning;
SELECT pg_typeof(id)::text, id, n FROM parts_on_g WHERE id = 3000000000;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT pg_typeof(id)::text, id, n FROM parts WHERE id = 3000000000;
\c
SET client_min_messages = warning;
UPDATE parts_on_g SET val = val || '!' WHERE id = 3000000000 RETURNING id, val;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE parts SET val = val || '!' WHERE id = 3000000000 RETURNING id, val;
\c
SET client_min_messages = warning;
UPDATE parts_on_g SET id = id + 1 WHERE id = 3000000000 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE parts SET id = id + 1 WHERE id = 3000000000 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM parts_on_g WHERE id = 3000000001 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM parts WHERE id = 3000000001 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO parts_on_g VALUES (1, 'dup', 'dup', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO parts VALUES (1, 'dup', 'dup', 1);
\c
SET client_min_messages = warning;
INSERT INTO parts_on_g VALUES (2, 'x', 'up', 1) ON CONFLICT (id) DO UPDATE SET val = EXCLUDED.val RETURNING id, val;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO parts VALUES (2, 'x', 'up', 1) ON CONFLICT (id) DO UPDATE SET val = EXCLUDED.val RETURNING id, val;
\c
SET client_min_messages = warning;
SELECT id, val FROM parts_on_g WHERE id = 4;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT id, val FROM parts WHERE id = 4;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM parts_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM parts r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM parts_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM parts r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM parts_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM parts r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM parts_on_f b FULL JOIN parts_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'parts'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM parts_on_g b FULL JOIN parts_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'parts'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE parts_on_main ALTER COLUMN code TYPE varchar(1) USING left(code, 1);
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE parts ALTER COLUMN code TYPE varchar(1) USING left(code, 1);
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE parts_on_main ALTER COLUMN code TYPE text;
ALTER TABLE parts_on_f ALTER COLUMN code TYPE text;
ALTER TABLE parts_on_g ALTER COLUMN code TYPE text;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE parts ALTER COLUMN code TYPE text;
\o
\c
SET client_min_messages = warning;
INSERT INTO parts_on_main VALUES (20, 'c1', 'dup code', 1);
\c
SET client_min_messages = warning;
INSERT INTO parts VALUES (20, 'c1', 'dup code', 1);
\c
SET client_min_messages = warning;
INSERT INTO parts_on_main VALUES (21, 'a-long-code-value', 'long', 1) RETURNING code;
\c
SET client_min_messages = warning;
INSERT INTO parts VALUES (21, 'a-long-code-value', 'long', 1) RETURNING code;
\c
SET client_min_messages = warning;
INSERT INTO parts_on_main VALUES (22, 'c22', 'x', 1) ON CONFLICT (code) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO parts VALUES (22, 'c22', 'x', 1) ON CONFLICT (code) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO parts_on_main VALUES (23, 'c22', 'y', 1) ON CONFLICT (code) DO UPDATE SET val = 'again' RETURNING id, val;
\c
SET client_min_messages = warning;
INSERT INTO parts VALUES (23, 'c22', 'y', 1) ON CONFLICT (code) DO UPDATE SET val = 'again' RETURNING id, val;
\c
SET client_min_messages = warning;
SELECT pg_typeof(code)::text FROM parts_on_main WHERE id = 1;
\c
SET client_min_messages = warning;
SELECT pg_typeof(code)::text FROM parts WHERE id = 1;
\c
SET client_min_messages = warning;
INSERT INTO parts_on_f VALUES (20, 'c1', 'dup code', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO parts VALUES (20, 'c1', 'dup code', 1);
\c
SET client_min_messages = warning;
INSERT INTO parts_on_f VALUES (21, 'a-long-code-value', 'long', 1) RETURNING code;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO parts VALUES (21, 'a-long-code-value', 'long', 1) RETURNING code;
\c
SET client_min_messages = warning;
INSERT INTO parts_on_f VALUES (22, 'c22', 'x', 1) ON CONFLICT (code) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO parts VALUES (22, 'c22', 'x', 1) ON CONFLICT (code) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO parts_on_f VALUES (23, 'c22', 'y', 1) ON CONFLICT (code) DO UPDATE SET val = 'again' RETURNING id, val;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO parts VALUES (23, 'c22', 'y', 1) ON CONFLICT (code) DO UPDATE SET val = 'again' RETURNING id, val;
\c
SET client_min_messages = warning;
SELECT pg_typeof(code)::text FROM parts_on_f WHERE id = 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT pg_typeof(code)::text FROM parts WHERE id = 1;
\c
SET client_min_messages = warning;
INSERT INTO parts_on_g VALUES (20, 'c1', 'dup code', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO parts VALUES (20, 'c1', 'dup code', 1);
\c
SET client_min_messages = warning;
INSERT INTO parts_on_g VALUES (21, 'a-long-code-value', 'long', 1) RETURNING code;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO parts VALUES (21, 'a-long-code-value', 'long', 1) RETURNING code;
\c
SET client_min_messages = warning;
INSERT INTO parts_on_g VALUES (22, 'c22', 'x', 1) ON CONFLICT (code) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO parts VALUES (22, 'c22', 'x', 1) ON CONFLICT (code) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO parts_on_g VALUES (23, 'c22', 'y', 1) ON CONFLICT (code) DO UPDATE SET val = 'again' RETURNING id, val;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO parts VALUES (23, 'c22', 'y', 1) ON CONFLICT (code) DO UPDATE SET val = 'again' RETURNING id, val;
\c
SET client_min_messages = warning;
SELECT pg_typeof(code)::text FROM parts_on_g WHERE id = 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT pg_typeof(code)::text FROM parts WHERE id = 1;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE parts_on_main ALTER COLUMN id TYPE smallint USING (id * 100000)::smallint;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE parts ALTER COLUMN id TYPE smallint USING (id * 100000)::smallint;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE parts_on_main ALTER COLUMN code TYPE varchar(40), ALTER COLUMN id TYPE int;
ALTER TABLE parts_on_f ALTER COLUMN code TYPE varchar(40), ALTER COLUMN id TYPE int;
ALTER TABLE parts_on_g ALTER COLUMN code TYPE varchar(40), ALTER COLUMN id TYPE int;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE parts ALTER COLUMN code TYPE varchar(40), ALTER COLUMN id TYPE int;
\o
\c
SET client_min_messages = warning;
INSERT INTO parts_on_f VALUES (3000000000, 'big', 'big', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO parts VALUES (3000000000, 'big', 'big', 1);
\c
SET client_min_messages = warning;
SELECT pg_typeof(id)::text, pg_typeof(code)::text FROM parts_on_f WHERE id = 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT pg_typeof(id)::text, pg_typeof(code)::text FROM parts WHERE id = 1;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM parts_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM parts r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM parts_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM parts r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM parts_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM parts r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM parts_on_f b FULL JOIN parts_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'parts'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM parts_on_g b FULL JOIN parts_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'parts'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE parts_on_k (id int PRIMARY KEY, code varchar(8) NOT NULL UNIQUE, val text NOT NULL, n smallint);
ALTER TABLE parts_on_k ALTER COLUMN id TYPE bigint, ALTER COLUMN n TYPE int;
ALTER TABLE parts_on_k ALTER COLUMN code TYPE text;
ALTER TABLE parts_on_k ALTER COLUMN code TYPE varchar(40), ALTER COLUMN id TYPE int;
SET session_replication_role = replica;
INSERT INTO parts_on_k SELECT * FROM parts_on_main;
CREATE TABLE parts_on_base_of_k AS SELECT * FROM parts_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('k', 'main');
\o
\c
SET client_min_messages = warning;
INSERT INTO parts_on_k VALUES (30, 'k30', 'k', 1) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO parts VALUES (30, 'k30', 'k', 1) RETURNING id;
\c
SET client_min_messages = warning;
UPDATE parts_on_k SET code = 'k1' WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
UPDATE parts SET code = 'k1' WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM parts_on_k b FULL JOIN parts_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
\o /dev/null
SET session_replication_role = replica;
CREATE TEMP TABLE moved_parts AS SELECT coalesce(b.id, o.id) AS id FROM parts_on_k b FULL JOIN parts_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o);
DELETE FROM parts_on_main WHERE id IN (SELECT id FROM moved_parts);
INSERT INTO parts_on_main SELECT * FROM parts_on_k WHERE id IN (SELECT id FROM moved_parts);
DELETE FROM parts_on_k;
DELETE FROM parts_on_base_of_k;
INSERT INTO parts_on_k SELECT * FROM parts_on_main;
INSERT INTO parts_on_base_of_k SELECT * FROM parts_on_main;
\o
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('k');
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM parts_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM parts r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM parts_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM parts r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM parts_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM parts r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM parts_on_k r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT to_jsonb(r) FROM parts r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM parts_on_f b FULL JOIN parts_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'parts'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM parts_on_g b FULL JOIN parts_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'parts'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM parts_on_k b FULL JOIN parts_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'parts'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
DROP TABLE parts_on_main, parts_on_f, parts_on_base_of_f, parts_on_g, parts_on_base_of_g, parts, parts_on_k, parts_on_base_of_k;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
