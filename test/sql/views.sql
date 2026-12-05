\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL);
INSERT INTO items VALUES (1, 'a'), (2, 'b'), (3, 'c'), (200, 'far');
CREATE ROLE reader;
CREATE SCHEMA app;
CREATE VIEW low AS SELECT id, val FROM items WHERE id < 100;
CREATE VIEW low_count AS SELECT count(*) AS n FROM low;
CREATE VIEW app.shout AS SELECT i.id, upper(i.val) AS val FROM public.items i;
GRANT SELECT ON low TO reader;
SELECT rowbranch.enable('items');
CREATE VIEW late AS SELECT id, val FROM items WHERE id < 100;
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
INSERT INTO items VALUES (5, 'e');
\o
\c
SET client_min_messages = warning;
SELECT id, val FROM late ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, val FROM late ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, val FROM low ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, val FROM low ORDER BY id;
\c
SET client_min_messages = warning;
SELECT n FROM low_count;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT n FROM low_count;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, val FROM app.shout ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION reader;
SELECT id, val FROM low ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION reader;
SELECT * FROM items;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION reader;
SELECT * FROM low_count;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'nope';
SELECT * FROM low;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE late SET val = 'L' WHERE id = 1;
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, val FROM items ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE low SET val = 'W' WHERE id = 4; INSERT INTO low VALUES (6, 'six'); DELETE FROM low WHERE id = 2;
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
SELECT rowbranch.merge('f');
\c
SET client_min_messages = warning;
SELECT id, val FROM low ORDER BY id;
\c
SET client_min_messages = warning;
SELECT n FROM low_count;
\c
SET client_min_messages = warning;
DROP VIEW low, low_count, app.shout, late;
DROP TABLE items;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP SCHEMA app;
DROP OWNED BY reader;
DROP ROLE reader;
