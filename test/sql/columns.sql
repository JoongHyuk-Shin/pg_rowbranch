\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL);
INSERT INTO items VALUES (1, 'a'), (2, 'b'), (3, 'c');
SELECT rowbranch.enable('items');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE ROLE writer;
GRANT SELECT, INSERT, UPDATE, DELETE ON items TO writer;
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE items SET val = 'B' WHERE id = 2; INSERT INTO items VALUES (4, 'd');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION writer;
ALTER TABLE items ADD COLUMN qty int;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN; ALTER TABLE items ADD COLUMN qty int; ROLLBACK;
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT * FROM items ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items ADD COLUMN qty int NOT NULL DEFAULT 5;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items ADD COLUMN qty int;
\o
\c
SET client_min_messages = warning;
SELECT * FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT * FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op, coalesce(old_row ->> 'qty', '-'), coalesce(new_row ->> 'qty', '-') FROM rowbranch.diff('f') ORDER BY 1;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE items SET qty = 9 WHERE id = 1; INSERT INTO items VALUES (6, 'six', 1); INSERT INTO items (id, val) VALUES (7, 'seven');
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION writer;
UPDATE items SET qty = qty + 1 WHERE id = 3 RETURNING qty;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT * FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SELECT * FROM items ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('g', 'f');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'g';
DELETE FROM items WHERE id = 7; UPDATE items SET qty = 0 WHERE id = 6;
\o
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('f');
\c
SET client_min_messages = warning;
SELECT * FROM items ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION writer;
ALTER TABLE items DROP COLUMN val;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items DROP COLUMN val;
\o
\c
SET client_min_messages = warning;
SELECT * FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT * FROM items ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'g';
INSERT INTO items VALUES (8, 2);
\o
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op, coalesce(old_row ->> 'qty', '-'), coalesce(new_row ->> 'qty', '-'), (coalesce(old_row, new_row) ? 'val')::text FROM rowbranch.diff('g') ORDER BY 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SET SESSION AUTHORIZATION writer;
UPDATE items SET qty = 3 WHERE id = 8 RETURNING id, qty;
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('g');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT * FROM items ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE items;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP OWNED BY writer;
DROP ROLE writer;
