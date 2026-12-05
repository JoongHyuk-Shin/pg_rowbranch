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
CREATE TABLE plain (id int PRIMARY KEY, val text);
INSERT INTO plain VALUES (1, 'p');
CREATE ROLE cleaner;
CREATE ROLE stranger;
GRANT SELECT, DELETE ON items TO cleaner;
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
SET rowbranch.branch = 'f';
COPY items TO STDOUT;
\c
SET client_min_messages = warning;
COPY items TO STDOUT;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
COPY items (val, id) TO STDOUT WITH (FORMAT csv);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION cleaner;
COPY items TO STDOUT;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION stranger;
COPY items TO STDOUT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'nope';
COPY items TO STDOUT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
BEGIN; TRUNCATE items; ROLLBACK;
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, val FROM items ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION cleaner;
TRUNCATE items;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'nope';
TRUNCATE items;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
TRUNCATE items;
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
SELECT pk ->> 'id', op FROM rowbranch.diff('f') ORDER BY 1;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (1, 'again');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('g');
\o
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE TABLE items, plain;
\o
\c
SET client_min_messages = warning;
SELECT id, val FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SELECT count(*) FROM plain;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT id, val FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, val FROM items ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
GRANT TRUNCATE ON items TO cleaner;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'g';
SET SESSION AUTHORIZATION cleaner;
TRUNCATE items;
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT id, val FROM items ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.merge('f');
\o
\c
SET client_min_messages = warning;
SELECT pk ->> 'id' FROM rowbranch.conflicts('f');
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('g');
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO items VALUES (1, 'new');
\o
\c
SET client_min_messages = warning;
SELECT id, val FROM items ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE items, plain;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP OWNED BY cleaner, stranger;
DROP ROLE cleaner, stranger;
