\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL);
INSERT INTO items VALUES (1, 'a'), (2, 'b');
CREATE TABLE notes (id int PRIMARY KEY, body text NOT NULL);
INSERT INTO notes VALUES (1, 'n1'), (2, 'n2');
CREATE ROLE other;
GRANT SELECT ON notes TO other;
SELECT rowbranch.enable('items');
SELECT rowbranch.enable('notes');
SELECT rowbranch.create_branch('f');
CREATE VIEW item_names AS SELECT val FROM items;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE notes SET body = 'f1' WHERE id = 1; INSERT INTO notes VALUES (3, 'f3'); UPDATE items SET val = 'B' WHERE id = 2;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN; DROP TABLE notes; ROLLBACK;
\o
\c
SET client_min_messages = warning;
SELECT * FROM notes ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT * FROM notes ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION other;
DROP TABLE notes;
\o
\c
SET client_min_messages = warning;
\o /dev/null
DROP TABLE items;
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, val FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT * FROM notes ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
DROP TABLE notes;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT * FROM notes;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SELECT * FROM notes;
\o
\c
SET client_min_messages = warning;
SELECT tbl::text, pk ->> 'id', op FROM rowbranch.diff('f');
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
\o /dev/null
SELECT rowbranch.create_branch('h');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'h';
INSERT INTO items VALUES (3, 'c');
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'h';
SELECT id, val FROM items ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE notes (id int PRIMARY KEY, body text NOT NULL, extra int);
INSERT INTO notes VALUES (7, 'fresh', 1);
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'h';
SELECT * FROM notes ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.drop_branch('f');
SELECT rowbranch.drop_branch('h');
SELECT rowbranch.enable('notes');
SELECT rowbranch.create_branch('k');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'k';
INSERT INTO notes VALUES (8, 'on k', 2); UPDATE items SET val = 'K' WHERE id = 1;
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT * FROM notes ORDER BY id;
\c
SET client_min_messages = warning;
SELECT * FROM notes ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
DROP TABLE items CASCADE;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT * FROM item_names;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'k';
SELECT * FROM items;
\o
\c
SET client_min_messages = warning;
SELECT tbl::text, pk ->> 'id', op FROM rowbranch.diff('k');
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('k');
\c
SET client_min_messages = warning;
SELECT * FROM notes ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
DROP TABLE IF EXISTS items, notes;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'k';
SELECT * FROM notes;
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.diff('k');
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.drop_branch('k');
CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL);
SELECT rowbranch.enable('items');
INSERT INTO items VALUES (1, 'again');
\o
\c
SET client_min_messages = warning;
SELECT id, val FROM items ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE items;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP OWNED BY other;
DROP ROLE other;
