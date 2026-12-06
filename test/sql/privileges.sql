\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL);
INSERT INTO items VALUES (1, 'a'), (2, 'b');
CREATE ROLE writer; CREATE ROLE reader; CREATE ROLE stranger;
GRANT SELECT, INSERT, UPDATE, DELETE ON items TO writer;
GRANT SELECT ON items TO reader;
SELECT rowbranch.enable('items');
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION writer;
INSERT INTO items VALUES (3, 'w'); UPDATE items SET val = 'A' WHERE id = 1; DELETE FROM items WHERE id = 2;
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION writer;
SELECT id, val FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION writer;
SELECT id, val FROM items ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION writer;
INSERT INTO items VALUES (4, 'm');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION writer;
INSERT INTO items VALUES (1, 'dup');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'nope';
SET SESSION AUTHORIZATION writer;
SELECT * FROM items;
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION reader;
SELECT id, val FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION reader;
SELECT id, val FROM items ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION reader;
INSERT INTO items VALUES (9, 'r');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION reader;
UPDATE items SET val = 'r' WHERE id = 1;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION reader;
DELETE FROM items WHERE id = 1;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION stranger;
SELECT * FROM items;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION reader;
INSERT INTO items VALUES (9, 'r');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION reader;
UPDATE items SET val = 'r' WHERE id = 1;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION reader;
DELETE FROM items WHERE id = 1;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION stranger;
SELECT * FROM items;
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, val FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, val FROM items ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
GRANT SELECT ON items TO stranger;
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION stranger;
SELECT id, val FROM items ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION stranger;
DELETE FROM items;
\o
\c
SET client_min_messages = warning;
DROP TABLE items;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP OWNED BY writer, reader, stranger;
DROP ROLE writer, reader, stranger;
