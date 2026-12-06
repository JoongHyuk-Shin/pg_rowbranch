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
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE items SET val = 'B' WHERE id = 2; DELETE FROM items WHERE id = 3; INSERT INTO items VALUES (4, 'd');
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE items SET val = 'A' WHERE id = 1;
\o
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('f');
\c
SET client_min_messages = warning;
SELECT id, val FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, val FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SELECT tbl::text, pk::text, op, coalesce(old_row::text, 'null'), coalesce(new_row::text, 'null') FROM rowbranch.diff('f') ORDER BY pk::text;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE items SET val = 'D' WHERE id = 4;
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO items VALUES (5, 'e');
\o
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('f');
\c
SET client_min_messages = warning;
SELECT id, val FROM items ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('g', 'f');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'g';
INSERT INTO items VALUES (6, 'g');
\o
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('g');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, val FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, val FROM items ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE items;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
