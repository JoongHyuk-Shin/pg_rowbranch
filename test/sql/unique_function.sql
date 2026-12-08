\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE OR REPLACE FUNCTION norm(v text) RETURNS text LANGUAGE plpgsql IMMUTABLE AS $$ BEGIN RETURN lower(v); END $$;
CREATE OR REPLACE FUNCTION live(gone boolean) RETURNS boolean LANGUAGE sql IMMUTABLE AS $$ SELECT NOT gone $$;
CREATE OR REPLACE FUNCTION shout(v text) RETURNS text LANGUAGE plpgsql IMMUTABLE AS $$ BEGIN RETURN upper(v); END $$;
CREATE TABLE items_on_main (id int PRIMARY KEY, email text NOT NULL, gone boolean NOT NULL DEFAULT false, slot int);
CREATE UNIQUE INDEX items_on_main_email ON items_on_main (norm(email));
CREATE UNIQUE INDEX items_on_main_slot ON items_on_main (slot) WHERE live(gone);
INSERT INTO items_on_main VALUES (1, 'Ann@x', false, 1), (2, 'bob@x', false, 2), (3, 'cy@x', true, 3), (4, 'dee@x', false, NULL);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE OR REPLACE FUNCTION norm(v text) RETURNS text LANGUAGE plpgsql IMMUTABLE AS $$ BEGIN RETURN lower(v); END $$;
CREATE OR REPLACE FUNCTION live(gone boolean) RETURNS boolean LANGUAGE sql IMMUTABLE AS $$ SELECT NOT gone $$;
CREATE OR REPLACE FUNCTION shout(v text) RETURNS text LANGUAGE plpgsql IMMUTABLE AS $$ BEGIN RETURN upper(v); END $$;
CREATE TABLE items (id int PRIMARY KEY, email text NOT NULL, gone boolean NOT NULL DEFAULT false, slot int);
CREATE UNIQUE INDEX items_email ON items (norm(email));
CREATE UNIQUE INDEX items_slot ON items (slot) WHERE live(gone);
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
CREATE OR REPLACE FUNCTION norm(v text) RETURNS text LANGUAGE plpgsql IMMUTABLE AS $$ BEGIN RETURN lower(v); END $$;
CREATE OR REPLACE FUNCTION live(gone boolean) RETURNS boolean LANGUAGE sql IMMUTABLE AS $$ SELECT NOT gone $$;
CREATE OR REPLACE FUNCTION shout(v text) RETURNS text LANGUAGE plpgsql IMMUTABLE AS $$ BEGIN RETURN upper(v); END $$;
CREATE TABLE items_on_f (id int PRIMARY KEY, email text NOT NULL, gone boolean NOT NULL DEFAULT false, slot int);
CREATE UNIQUE INDEX items_on_f_email ON items_on_f (norm(email));
CREATE UNIQUE INDEX items_on_f_slot ON items_on_f (slot) WHERE live(gone);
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
CREATE OR REPLACE FUNCTION norm(v text) RETURNS text LANGUAGE plpgsql IMMUTABLE AS $$ BEGIN RETURN lower(v); END $$;
CREATE OR REPLACE FUNCTION live(gone boolean) RETURNS boolean LANGUAGE sql IMMUTABLE AS $$ SELECT NOT gone $$;
CREATE OR REPLACE FUNCTION shout(v text) RETURNS text LANGUAGE plpgsql IMMUTABLE AS $$ BEGIN RETURN upper(v); END $$;
CREATE TABLE items_on_g (id int PRIMARY KEY, email text NOT NULL, gone boolean NOT NULL DEFAULT false, slot int);
CREATE UNIQUE INDEX items_on_g_email ON items_on_g (norm(email));
CREATE UNIQUE INDEX items_on_g_slot ON items_on_g (slot) WHERE live(gone);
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
INSERT INTO items_on_f VALUES (6, 'fay@x', false, 3) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (6, 'fay@x', false, 3) RETURNING id;
\c
SET client_min_messages = warning;
UPDATE items_on_f SET gone = false WHERE id = 3;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET gone = false WHERE id = 3;
\c
SET client_min_messages = warning;
UPDATE items_on_f SET gone = false WHERE id = 5;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET gone = false WHERE id = 5;
\c
SET client_min_messages = warning;
UPDATE items_on_f SET gone = true WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET gone = true WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE items_on_f SET gone = false WHERE id = 5 RETURNING slot;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET gone = false WHERE id = 5 RETURNING slot;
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
INSERT INTO items_on_g VALUES (8, 'gil@x', false, NULL), (9, 'hal@x', false, NULL) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO items VALUES (8, 'gil@x', false, NULL), (9, 'hal@x', false, NULL) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
INSERT INTO items_on_g VALUES (20, 'GIL@x', false, NULL) ON CONFLICT (norm(email)) DO UPDATE SET slot = 77 RETURNING id, slot;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO items VALUES (20, 'GIL@x', false, NULL) ON CONFLICT (norm(email)) DO UPDATE SET slot = 77 RETURNING id, slot;
\c
SET client_min_messages = warning;
INSERT INTO items_on_g VALUES (21, 'new@x', false, 2) ON CONFLICT (slot) WHERE live(gone) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO items VALUES (21, 'new@x', false, 2) ON CONFLICT (slot) WHERE live(gone) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO items_on_main VALUES (10, 'Eve@x', false, 1);
\c
SET client_min_messages = warning;
INSERT INTO items VALUES (10, 'Eve@x', false, 1);
\c
SET client_min_messages = warning;
INSERT INTO items_on_main VALUES (10, 'Eve@x', false, 9) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO items VALUES (10, 'Eve@x', false, 9) RETURNING id;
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
CREATE UNIQUE INDEX items_on_main_upper ON items_on_main (shout(email));
CREATE UNIQUE INDEX items_on_f_upper ON items_on_f (shout(email));
CREATE UNIQUE INDEX items_on_g_upper ON items_on_g (shout(email));
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE UNIQUE INDEX items_upper ON items (shout(email));
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
CREATE UNIQUE INDEX items_on_main_gone ON items_on_main (gone) WHERE NOT live(gone);
CREATE UNIQUE INDEX items_on_f_gone ON items_on_f (gone) WHERE NOT live(gone);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE UNIQUE INDEX items_gone ON items (gone) WHERE NOT live(gone);
\o
\c
SET client_min_messages = warning;
INSERT INTO items_on_main VALUES (11, 'ian@x', false, 15) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO items VALUES (11, 'ian@x', false, 15) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO items_on_main VALUES (12, 'jo@x', false, 17) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO items VALUES (12, 'jo@x', false, 17) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO items_on_f VALUES (12, 'jo@x', false, 17) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (12, 'jo@x', false, 17) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO items_on_f VALUES (13, 'kim@x', false, 19) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (13, 'kim@x', false, 19) RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE OR REPLACE FUNCTION norm(v text) RETURNS text LANGUAGE plpgsql IMMUTABLE AS $$ BEGIN RETURN lower(v); END $$;
CREATE OR REPLACE FUNCTION live(gone boolean) RETURNS boolean LANGUAGE sql IMMUTABLE AS $$ SELECT NOT gone $$;
CREATE OR REPLACE FUNCTION shout(v text) RETURNS text LANGUAGE plpgsql IMMUTABLE AS $$ BEGIN RETURN upper(v); END $$;
CREATE TABLE items_on_k (id int PRIMARY KEY, email text NOT NULL, gone boolean NOT NULL DEFAULT false, slot int);
CREATE UNIQUE INDEX items_on_k_email ON items_on_k (norm(email));
CREATE UNIQUE INDEX items_on_k_slot ON items_on_k (slot) WHERE live(gone);
CREATE UNIQUE INDEX items_on_k_upper ON items_on_k (shout(email));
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
INSERT INTO items_on_k VALUES (14, 'KIM@x', false, 12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO items VALUES (14, 'KIM@x', false, 12);
\c
SET client_min_messages = warning;
INSERT INTO items_on_k VALUES (14, 'ANN@x', false, 25);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO items VALUES (14, 'ANN@x', false, 25);
\c
SET client_min_messages = warning;
INSERT INTO items_on_k VALUES (14, 'lee@x', false, 25) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO items VALUES (14, 'lee@x', false, 25) RETURNING id;
\c
SET client_min_messages = warning;
UPDATE items_on_k SET gone = true WHERE id = 14;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
UPDATE items SET gone = true WHERE id = 14;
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
DELETE FROM items_on_f WHERE id IN (5, 12) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM items WHERE id IN (5, 12) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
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
DROP FUNCTION norm(text), live(boolean), shout(text);
