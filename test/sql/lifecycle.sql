\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL);
INSERT INTO items VALUES (1, 'a');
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
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('g', 'nope');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('child', 'f');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.drop_branch('f');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.drop_branch('nope');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.merge('main');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.merge('nope');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE later (id int PRIMARY KEY, v text);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('later');
\o
\c
SET client_min_messages = warning;
SELECT name, coalesce(parent, '-') FROM rowbranch.branches() ORDER BY name;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.drop_branch('child'); SELECT rowbranch.drop_branch('f');
\o
\c
SET client_min_messages = warning;
SELECT name FROM rowbranch.branches();
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.drop_branch('main');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SELECT * FROM items;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE nokey (v text);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('nokey');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('later'); INSERT INTO later VALUES (1, 'x');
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
UPDATE later SET v = 'y' WHERE id = 1; INSERT INTO items VALUES (2, 'b');
\o
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('f');
\c
SET client_min_messages = warning;
SELECT id, v FROM later;
\c
SET client_min_messages = warning;
SELECT id, val FROM items ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE items, nokey, later;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
