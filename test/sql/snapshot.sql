\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
CREATE EXTENSION pg_rowbranch;
CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL);
INSERT INTO items VALUES (1, 'a'), (2, 'b');
SELECT rowbranch.enable('items') \g /dev/null
\c
SET client_min_messages = warning;
SELECT rowbranch.create_branch('f1') \g /dev/null
\c
SET client_min_messages = warning;
INSERT INTO items VALUES (3, 'main-later'); UPDATE items SET val = 'A' WHERE id = 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f1';
SELECT id, val FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f1';
UPDATE items SET val = 'f1' WHERE id = 2;
\c
SET client_min_messages = warning;
SELECT rowbranch.create_branch('f2', 'f1') \g /dev/null
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f2';
SELECT id, val FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f1';
INSERT INTO items VALUES (7, 'f1-later');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f2';
SELECT id, val FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f2';
DELETE FROM items WHERE id = 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f1';
SELECT id, val FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, val FROM items ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE items;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
