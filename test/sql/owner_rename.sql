\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL);
INSERT INTO items VALUES (1, 'a'), (2, 'b'), (3, 'c');
CREATE ROLE newowner;
CREATE ROLE reader;
CREATE ROLE writer;
GRANT SELECT ON items TO reader;
GRANT SELECT, INSERT, UPDATE, DELETE ON items TO writer;
SELECT rowbranch.enable('items');
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE items SET val = 'B' WHERE id = 2;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items OWNER TO newowner;
\o
\c
SET client_min_messages = warning;
SELECT id, val FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, val FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION newowner;
SELECT id, val FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION reader;
SELECT id, val FROM items ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION reader;
UPDATE items SET val = 'no' WHERE id = 1;
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION writer;
UPDATE items SET val = 'W' WHERE id = 1 RETURNING val;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION newowner;
UPDATE items SET val = 'O' WHERE id = 3 RETURNING val;
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION newowner;
GRANT UPDATE ON items TO reader;
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION reader;
UPDATE items SET val = val || '!' WHERE id = 3 RETURNING val;
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION newowner;
ALTER TABLE items ADD COLUMN qty int NOT NULL DEFAULT 5;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION newowner;
ALTER TABLE items RENAME COLUMN val TO body;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SELECT val FROM items;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION writer;
UPDATE items SET body = 'renamed' WHERE id = 1; INSERT INTO items (id, body) VALUES (9, 'nine'); DELETE FROM items WHERE id = 2;
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items (id, body) VALUES (9, 'again') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING body;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, body, qty FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, body, qty FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op, coalesce(new_row ->> 'body', '-'), (coalesce(new_row, old_row) ? 'val')::text FROM rowbranch.diff('f') ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.conflicts('f');
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('f');
\c
SET client_min_messages = warning;
SELECT id, body, qty FROM items ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('h');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'h';
SET SESSION AUTHORIZATION writer;
UPDATE items SET body = 'H' WHERE id = 9;
\o
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op, new_row ->> 'body' FROM rowbranch.diff('h');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'h';
SET SESSION AUTHORIZATION reader;
SELECT id, body, qty FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, body, qty FROM items ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE items;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP OWNED BY newowner, reader, writer;
DROP ROLE newowner, reader, writer;
