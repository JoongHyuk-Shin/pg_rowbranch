\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL);
INSERT INTO items VALUES (1, 'a'), (2, 'b');
CREATE SCHEMA s;
CREATE TABLE s.things (id int PRIMARY KEY, v text);
INSERT INTO s.things VALUES (1, 'x');
CREATE TABLE s.plain (id int PRIMARY KEY);
CREATE ROLE carol;
CREATE SCHEMA c AUTHORIZATION carol;
CREATE TABLE c.own (id int PRIMARY KEY, v text);
ALTER TABLE c.own OWNER TO carol;
INSERT INTO c.own VALUES (1, 'o');
SELECT rowbranch.enable('items');
SELECT rowbranch.enable('s.things');
SELECT rowbranch.enable('c.own');
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE items SET val = 'f1' WHERE id = 1; UPDATE s.things SET v = 'f' WHERE id = 1; INSERT INTO s.things VALUES (2, 'y');
INSERT INTO c.own VALUES (2, 'p');
\o
\c
SET client_min_messages = warning;
SELECT tbl::text, pk ->> 'id', op FROM rowbranch.diff('f') ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
DROP SCHEMA s;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN; DROP SCHEMA s CASCADE; ROLLBACK;
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, v FROM s.things ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, v FROM s.things ORDER BY id;
\c
SET client_min_messages = warning;
SELECT tbl::text, pk ->> 'id', op FROM rowbranch.diff('f') ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
DROP SCHEMA s CASCADE;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SELECT id, v FROM s.things ORDER BY id;
\o
\c
SET client_min_messages = warning;
SELECT tbl::text, pk ->> 'id', op FROM rowbranch.diff('f') ORDER BY 1, 2;
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.conflicts('f');
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('g', 'f');
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT id, val FROM items ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'g';
INSERT INTO items VALUES (3, 'g3');
\o
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('g');
\c
SET client_min_messages = warning;
\o /dev/null
DROP OWNED BY carol CASCADE;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SELECT * FROM c.own;
\o
\c
SET client_min_messages = warning;
SELECT tbl::text, pk ->> 'id', op FROM rowbranch.diff('f') ORDER BY 1, 2;
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('f');
\c
SET client_min_messages = warning;
SELECT id, val FROM items ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE SCHEMA s;
CREATE TABLE s.things (id int PRIMARY KEY, v text);
INSERT INTO s.things VALUES (7, 'new');
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, v FROM s.things ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.drop_branch('g');
SELECT rowbranch.drop_branch('f');
SELECT rowbranch.enable('s.things');
SELECT rowbranch.create_branch('h');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'h';
UPDATE s.things SET v = 'h7' WHERE id = 7; INSERT INTO items VALUES (4, 'h4');
\o
\c
SET client_min_messages = warning;
SELECT id, v FROM s.things ORDER BY id;
\c
SET client_min_messages = warning;
SELECT tbl::text, pk ->> 'id', op FROM rowbranch.diff('h') ORDER BY 1, 2;
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('h');
\c
SET client_min_messages = warning;
SELECT id, v FROM s.things ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE items, s.things;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP SCHEMA s;
DROP OWNED BY carol;
DROP ROLE carol;
