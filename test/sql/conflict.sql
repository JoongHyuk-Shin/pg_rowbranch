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
UPDATE items SET val = 'x' WHERE id = 2; INSERT INTO items VALUES (4, 'd'); DELETE FROM items WHERE id = 3;
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE items SET val = 'y' WHERE id = 2; UPDATE items SET val = 'C' WHERE id = 3;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.merge('f');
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
SELECT tbl::text, pk::text, coalesce(base_row::text, 'null'), coalesce(branch_row::text, 'null'), coalesce(parent_row::text, 'null') FROM rowbranch.conflicts('f') ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE items SET val = 'y' WHERE id = 2; INSERT INTO items VALUES (3, 'C');
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.conflicts('f');
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('f');
\c
SET client_min_messages = warning;
SELECT id, val FROM items ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE items;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
