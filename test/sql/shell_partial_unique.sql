\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_partial_unique;
CREATE DATABASE rb_partial_unique;
\c rb_partial_unique :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE items (id int PRIMARY KEY, email text NOT NULL, gone boolean NOT NULL DEFAULT false, slot int);
CREATE UNIQUE INDEX items_email ON items (lower(email));
CREATE UNIQUE INDEX items_slot ON items (slot) WHERE NOT gone;
INSERT INTO items VALUES (1, 'Ann@x', false, 1), (2, 'bob@x', false, 2), (3, 'cy@x', true, 3);
SELECT rowbranch.enable('items');
SELECT rowbranch.create_branch('p');
SELECT rowbranch.create_branch('r', 'p');
SELECT rowbranch.create_branch('q', 'p');
\o
\c
SELECT string_agg(regexp_replace(pg_get_indexdef(i.indexrelid), '^.* USING ', ''), ' | ' ORDER BY i.indexrelid::regclass::text)
             FROM pg_index i JOIN rowbranch.enabled e ON e.data_rel = i.indrelid AND NOT i.indisprimary;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'r';
INSERT INTO items VALUES (23, 'ron@x', false, 30);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'q';
INSERT INTO items VALUES (24, 'quinn@x', true, 22), (25, 'quill@x', false, 40);
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO items VALUES (22, 'Ron@X', false, 22), (26, 'max@x', false, 40);
SELECT rowbranch.merge('p');
\o
\c
SET rowbranch.branch = 'main';
SELECT rowbranch.merge('r');
\c
SET rowbranch.branch = 'main';
SELECT rowbranch.merge('q');
\c
SET rowbranch.branch = 'p';
SELECT string_agg(id || ':' || email || ':' || gone || ':' || coalesce(slot::text, '-'), ' ' ORDER BY id) FROM items;
\c
SET rowbranch.branch = 'q';
UPDATE items SET slot = 41 WHERE id = 25;
RESET rowbranch.branch;
SELECT rowbranch.merge('q');
\c
SET rowbranch.branch = 'p';
SELECT string_agg(id || ':' || email || ':' || gone || ':' || coalesce(slot::text, '-'), ' ' ORDER BY id) FROM items;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('g', 'p');
\o
\c
SET rowbranch.branch = 'g';
INSERT INTO items VALUES (30, 'gus@x', false, 41);
\c
SET rowbranch.branch = 'g';
UPDATE items SET gone = false WHERE id = 24;
\c
SET rowbranch.branch = 'g';
UPDATE items SET gone = true WHERE id = 22;
UPDATE items SET gone = false WHERE id = 24;
SELECT id FROM items WHERE slot = 22 AND NOT gone;
\c
SET rowbranch.branch = 'main';
INSERT INTO items VALUES (31, 'x@x', false, 22);
\c
SET rowbranch.branch = 'g';
INSERT INTO items VALUES (32, 'Ann@y', false, 60);
RESET rowbranch.branch;
CREATE UNIQUE INDEX items_local ON items (split_part(email, '@', 1)) WHERE slot < 50;
SELECT 'made';
\c
SET rowbranch.branch = 'g';
INSERT INTO items VALUES (33, 'Ann@z', false, 5);
\c
SET rowbranch.branch = 'main';
CREATE UNIQUE INDEX items_name ON items (split_part(email, '@', 1));
\c
SELECT count(*) FROM pg_class WHERE relname = 'items_name';
\c
SET rowbranch.branch = 'g';
INSERT INTO items VALUES (40, 'MAX@x', false, 99) ON CONFLICT DO NOTHING RETURNING id;
SELECT count(*) FROM items WHERE id = 40;
\c
SET rowbranch.branch = 'g';
INSERT INTO items VALUES (40, 'new@x', false, 40) ON CONFLICT DO NOTHING RETURNING id;
SELECT count(*) FROM items WHERE id = 40;
\c
SET rowbranch.branch = 'g';
INSERT INTO items VALUES (40, 'new@x', false, 3) ON CONFLICT DO NOTHING RETURNING id;
\c
SET rowbranch.branch = 'g';
INSERT INTO items VALUES (41, 'MAX@x', false, 99) ON CONFLICT (lower(email)) DO UPDATE SET slot = 98 RETURNING id, slot;
\c
SET rowbranch.branch = 'g';
INSERT INTO items VALUES (42, 'b2@x', false, 2) ON CONFLICT (slot) WHERE NOT gone AND slot > 0 DO UPDATE SET email = 'bob2@x' RETURNING id, email;
\c
SET rowbranch.branch = 'g';
INSERT INTO items VALUES (43, 'c3@x', false, 7) ON CONFLICT (slot) DO NOTHING;
\c
SET rowbranch.branch = 'g';
INSERT INTO items VALUES (43, 'c3@x', false, 7) ON CONFLICT (lower(email) COLLATE "C") DO NOTHING;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE UNIQUE INDEX items_open ON items (slot) WHERE NOT gone OR slot > 35;
SET rowbranch.branch = 'g';
UPDATE items SET gone = true WHERE id = 25;
\o
\c
SET rowbranch.branch = 'g';
INSERT INTO items VALUES (44, 'd4@x', false, 41) ON CONFLICT (slot) WHERE NOT gone DO UPDATE SET email = 'took@x' RETURNING id, email;
\c
SET client_min_messages = warning;
\o /dev/null
DROP INDEX items_open;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE plain (id int PRIMARY KEY, gone boolean NOT NULL, slot int);
CREATE UNIQUE INDEX plain_slot ON plain (slot) WHERE NOT gone;
\o
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ALTER COLUMN gone TYPE int USING gone::int;
\c
SET rowbranch.branch = 'main';
ALTER TABLE plain ALTER COLUMN gone TYPE int USING gone::int;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.drop_branch(b) FROM unnest(ARRAY['g', 'r', 'q', 'p']) b;
DROP INDEX items_local;
SELECT rowbranch.disable('items');
\o
\c
SELECT string_agg(pg_get_indexdef(indexrelid), ' | ' ORDER BY indexrelid::regclass::text) FROM pg_index WHERE indrelid = 'items'::regclass AND NOT indisprimary;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE rates (id int PRIMARY KEY, per int NOT NULL);
CREATE UNIQUE INDEX rates_share ON rates ((100 / per)) WHERE per <> 0;
INSERT INTO rates VALUES (1, 1), (2, 2), (3, 0);
SELECT rowbranch.enable('rates');
SELECT rowbranch.create_branch('s');
\o
\c
SET rowbranch.branch = 's';
INSERT INTO rates VALUES (4, 0) ON CONFLICT ((100 / per)) WHERE per <> 0 DO NOTHING RETURNING id;
\c
SET rowbranch.branch = 's';
INSERT INTO rates VALUES (5, 0), (6, 1) ON CONFLICT ((100 / per)) WHERE per <> 0 DO UPDATE SET per = 10 RETURNING id, per \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_partial_unique;
