\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
DO $$ BEGIN CREATE DOMAIN lowtext AS text CHECK (VALUE = lower(VALUE)); EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN CREATE DOMAIN posint AS int CHECK (VALUE > 0); EXCEPTION WHEN duplicate_object THEN NULL; END $$;
CREATE TABLE items_on_main (id int PRIMARY KEY, email text NOT NULL, gone boolean NOT NULL DEFAULT false, slot int);
CREATE UNIQUE INDEX items_on_main_email ON items_on_main ((lower(email)::lowtext));
CREATE UNIQUE INDEX items_on_main_slot ON items_on_main ((slot::posint)) WHERE NOT gone;
INSERT INTO items_on_main VALUES (1, 'Ann@x', false, 1), (2, 'bob@x', false, 2), (3, 'cy@x', true, 3), (4, 'dee@x', false, NULL);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
DO $$ BEGIN CREATE DOMAIN lowtext AS text CHECK (VALUE = lower(VALUE)); EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN CREATE DOMAIN posint AS int CHECK (VALUE > 0); EXCEPTION WHEN duplicate_object THEN NULL; END $$;
CREATE TABLE items (id int PRIMARY KEY, email text NOT NULL, gone boolean NOT NULL DEFAULT false, slot int);
CREATE UNIQUE INDEX items_email ON items ((lower(email)::lowtext));
CREATE UNIQUE INDEX items_slot ON items ((slot::posint)) WHERE NOT gone;
INSERT INTO items VALUES (1, 'Ann@x', false, 1), (2, 'bob@x', false, 2), (3, 'cy@x', true, 3), (4, 'dee@x', false, NULL);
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
DO $$ BEGIN CREATE DOMAIN lowtext AS text CHECK (VALUE = lower(VALUE)); EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN CREATE DOMAIN posint AS int CHECK (VALUE > 0); EXCEPTION WHEN duplicate_object THEN NULL; END $$;
CREATE TABLE items_on_f (id int PRIMARY KEY, email text NOT NULL, gone boolean NOT NULL DEFAULT false, slot int);
CREATE UNIQUE INDEX items_on_f_email ON items_on_f ((lower(email)::lowtext));
CREATE UNIQUE INDEX items_on_f_slot ON items_on_f ((slot::posint)) WHERE NOT gone;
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
DO $$ BEGIN CREATE DOMAIN lowtext AS text CHECK (VALUE = lower(VALUE)); EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN CREATE DOMAIN posint AS int CHECK (VALUE > 0); EXCEPTION WHEN duplicate_object THEN NULL; END $$;
CREATE TABLE items_on_g (id int PRIMARY KEY, email text NOT NULL, gone boolean NOT NULL DEFAULT false, slot int);
CREATE UNIQUE INDEX items_on_g_email ON items_on_g ((lower(email)::lowtext));
CREATE UNIQUE INDEX items_on_g_slot ON items_on_g ((slot::posint)) WHERE NOT gone;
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
INSERT INTO items_on_f VALUES (5, 'ANN@X', false, 5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (5, 'ANN@X', false, 5);
\c
SET client_min_messages = warning;
INSERT INTO items_on_f VALUES (5, 'eve@x', false, 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (5, 'eve@x', false, 1);
\c
SET client_min_messages = warning;
INSERT INTO items_on_f VALUES (5, 'eve@x', true, 1) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (5, 'eve@x', true, 1) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO items_on_f VALUES (6, 'fay@x', false, 0);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (6, 'fay@x', false, 0);
\c
SET client_min_messages = warning;
INSERT INTO items_on_f VALUES (6, 'fay@x', true, -1) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (6, 'fay@x', true, -1) RETURNING id;
\c
SET client_min_messages = warning;
UPDATE items_on_f SET gone = false WHERE id = 6;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET gone = false WHERE id = 6;
\c
SET client_min_messages = warning;
UPDATE items_on_g SET email = 'BOB@X' WHERE id = 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE items SET email = 'BOB@X' WHERE id = 1;
\c
SET client_min_messages = warning;
DELETE FROM items_on_g WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM items WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO items_on_g VALUES (7, 'Bob@X', false, 2) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO items VALUES (7, 'Bob@X', false, 2) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO items_on_g VALUES (20, 'CY@x', false, NULL) ON CONFLICT ((lower(email)::lowtext)) DO UPDATE SET slot = 77 RETURNING id, slot;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO items VALUES (20, 'CY@x', false, NULL) ON CONFLICT ((lower(email)::lowtext)) DO UPDATE SET slot = 77 RETURNING id, slot;
\c
SET client_min_messages = warning;
INSERT INTO items_on_g VALUES (21, 'new@x', false, 2) ON CONFLICT ((slot::posint)) WHERE NOT gone DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO items VALUES (21, 'new@x', false, 2) ON CONFLICT ((slot::posint)) WHERE NOT gone DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO items_on_main VALUES (10, 'ANN@x', false, 8);
\c
SET client_min_messages = warning;
INSERT INTO items VALUES (10, 'ANN@x', false, 8);
\c
SET client_min_messages = warning;
INSERT INTO items_on_main VALUES (10, 'gus@x', false, 9) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO items VALUES (10, 'gus@x', false, 9) RETURNING id;
\c
SET client_min_messages = warning;
UPDATE items_on_main SET slot = 2 WHERE id = 4;
\c
SET client_min_messages = warning;
UPDATE items SET slot = 2 WHERE id = 4;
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
CREATE UNIQUE INDEX items_on_main_low ON items_on_main ((email::lowtext));
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE UNIQUE INDEX items_low ON items ((email::lowtext));
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
CREATE UNIQUE INDEX items_on_main_num ON items_on_main (((id + 100)::posint));
CREATE UNIQUE INDEX items_on_f_num ON items_on_f (((id + 100)::posint));
CREATE UNIQUE INDEX items_on_g_num ON items_on_g (((id + 100)::posint));
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE UNIQUE INDEX items_num ON items (((id + 100)::posint));
\o
\c
SET client_min_messages = warning;
INSERT INTO items_on_main VALUES (-200, 'neg@x', true, NULL);
\c
SET client_min_messages = warning;
INSERT INTO items VALUES (-200, 'neg@x', true, NULL);
\c
SET client_min_messages = warning;
INSERT INTO items_on_f VALUES (-100, 'neg@x', true, NULL);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (-100, 'neg@x', true, NULL);
\c
SET client_min_messages = warning;
INSERT INTO items_on_f VALUES (-50, 'neg@x', true, NULL) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (-50, 'neg@x', true, NULL) RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
DO $$ BEGIN CREATE DOMAIN lowtext AS text CHECK (VALUE = lower(VALUE)); EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN CREATE DOMAIN posint AS int CHECK (VALUE > 0); EXCEPTION WHEN duplicate_object THEN NULL; END $$;
CREATE TABLE items_on_k (id int PRIMARY KEY, email text NOT NULL, gone boolean NOT NULL DEFAULT false, slot int);
CREATE UNIQUE INDEX items_on_k_email ON items_on_k ((lower(email)::lowtext));
CREATE UNIQUE INDEX items_on_k_slot ON items_on_k ((slot::posint)) WHERE NOT gone;
CREATE UNIQUE INDEX items_on_k_num ON items_on_k (((id + 100)::posint));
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
INSERT INTO items_on_k VALUES (14, 'EVE@x', false, 25);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO items VALUES (14, 'EVE@x', false, 25);
\c
SET client_min_messages = warning;
INSERT INTO items_on_k VALUES (14, 'lee@x', false, 25) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO items VALUES (14, 'lee@x', false, 25) RETURNING id;
\c
SET client_min_messages = warning;
UPDATE items_on_k SET id = -150 WHERE id = 14;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
UPDATE items SET id = -150 WHERE id = 14;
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
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_g b FULL JOIN items_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
\o /dev/null
SET session_replication_role = replica;
CREATE TEMP TABLE moved_items AS SELECT coalesce(b.id, o.id) AS id FROM items_on_g b FULL JOIN items_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o);
DELETE FROM items_on_main WHERE id IN (SELECT id FROM moved_items);
INSERT INTO items_on_main SELECT * FROM items_on_g WHERE id IN (SELECT id FROM moved_items);
DELETE FROM items_on_g;
DELETE FROM items_on_base_of_g;
INSERT INTO items_on_g SELECT * FROM items_on_main;
INSERT INTO items_on_base_of_g SELECT * FROM items_on_main;
\o
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('g');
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
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_f b FULL JOIN items_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
\o /dev/null
SET session_replication_role = replica;
CREATE TEMP TABLE moved_items AS SELECT coalesce(b.id, o.id) AS id FROM items_on_f b FULL JOIN items_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o);
DELETE FROM items_on_main WHERE id IN (SELECT id FROM moved_items);
INSERT INTO items_on_main SELECT * FROM items_on_f WHERE id IN (SELECT id FROM moved_items);
DELETE FROM items_on_f;
DELETE FROM items_on_base_of_f;
INSERT INTO items_on_f SELECT * FROM items_on_main;
INSERT INTO items_on_base_of_f SELECT * FROM items_on_main;
\o
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('f');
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
DROP TABLE items_on_main, items, items_on_f, items_on_base_of_f, items_on_g, items_on_base_of_g, items_on_k, items_on_base_of_k;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP TYPE lowtext, posint;
