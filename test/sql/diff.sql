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
SELECT tbl::text, pk::text, op, coalesce(old_row::text, 'null'), coalesce(new_row::text, 'null') FROM rowbranch.diff('f') ORDER BY pk::text;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE items SET val = 'B' WHERE id = 2; DELETE FROM items WHERE id = 3; INSERT INTO items VALUES (4, 'd');
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE items SET val = 'main' WHERE id = 1; INSERT INTO items VALUES (9, 'm');
\o
\c
SET client_min_messages = warning;
SELECT tbl::text, pk::text, op, coalesce(old_row::text, 'null'), coalesce(new_row::text, 'null') FROM rowbranch.diff('f') ORDER BY pk::text;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE items SET val = 'c' WHERE id = 2; INSERT INTO items VALUES (5, 'e'); DELETE FROM items WHERE id = 5;
\o
\c
SET client_min_messages = warning;
SELECT tbl::text, pk::text, op, coalesce(old_row::text, 'null'), coalesce(new_row::text, 'null') FROM rowbranch.diff('f') ORDER BY pk::text;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT * FROM rowbranch.diff('nope');
\o
\c
SET client_min_messages = warning;
DROP TABLE items;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
