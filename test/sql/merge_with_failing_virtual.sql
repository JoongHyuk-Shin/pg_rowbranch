\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE gen (id int PRIMARY KEY, a int, b int, g int GENERATED ALWAYS AS (a / b) VIRTUAL);
INSERT INTO gen VALUES (1, 10, 2), (2, 20, 4), (3, 30, 5), (4, 40, 8), (5, 50, 5);
SELECT rowbranch.enable('gen');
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
UPDATE gen SET b = 0 WHERE id = 1;
INSERT INTO gen VALUES (6, 5, 0);
DELETE FROM gen WHERE id = 4;
UPDATE gen SET a = 51 WHERE id = 5;
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(gen) FROM gen WHERE id = 5;
\c
SET client_min_messages = warning;
SELECT tbl, pk, op FROM rowbranch.diff('f') ORDER BY pk::text;
\c
SET client_min_messages = warning;
SELECT new_row FROM rowbranch.diff('f') WHERE pk = '{"id": 5}';
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, a, b FROM gen ORDER BY id;
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('f');
\c
SET client_min_messages = warning;
SELECT id, a, b FROM gen ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE gen SET b = 0 WHERE id = 2;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('g');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'g';
UPDATE gen SET a = 21 WHERE id = 2;
UPDATE gen SET a = 31 WHERE id = 3;
\o
\c
SET client_min_messages = warning;
SELECT tbl, pk, op FROM rowbranch.diff('g') ORDER BY pk::text;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT id, a, b FROM gen ORDER BY id;
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('g');
\c
SET client_min_messages = warning;
SELECT id, a, b FROM gen ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('h');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'h';
UPDATE gen SET a = 22 WHERE id = 2;
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE gen SET a = 23 WHERE id = 2;
\o
\c
SET client_min_messages = warning;
SELECT id, a, b FROM gen ORDER BY id;
\c
SET client_min_messages = warning;
SELECT tbl, pk FROM rowbranch.conflicts('h') ORDER BY pk::text;
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('h');
\c
SET client_min_messages = warning;
SELECT id, a, b FROM gen ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE gen;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
