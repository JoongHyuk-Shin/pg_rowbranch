\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, a numeric, b numeric, g numeric GENERATED ALWAYS AS (a * 2) STORED UNIQUE);
INSERT INTO shop (id, a, b) VALUES (1, 1, 1), (2, 2, 2);
CREATE TABLE twin (id int PRIMARY KEY, a numeric, b numeric, g numeric GENERATED ALWAYS AS (a * 2) STORED UNIQUE);
INSERT INTO twin (id, a, b) VALUES (1, 1, 1), (2, 2, 2);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
SELECT rowbranch.enable('shop');
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.enabled;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
INSERT INTO twin (id, a, b) VALUES (1003, 3, 1) RETURNING g;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop (id, a, b) VALUES (1003, 3, 1) RETURNING g;
\c
SET client_min_messages = warning;
ALTER TABLE twin ALTER COLUMN g SET EXPRESSION AS (b);
\c
SET client_min_messages = warning;
ALTER TABLE shop ALTER COLUMN g SET EXPRESSION AS (b);
\c
SET client_min_messages = warning;
SELECT id, g FROM twin WHERE id IN (1, 2, 1003) ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, g FROM shop WHERE id IN (1, 2, 1003) ORDER BY id;
\c
SET client_min_messages = warning;
ALTER TABLE twin ALTER COLUMN g SET EXPRESSION AS (b + a);
\c
SET client_min_messages = warning;
ALTER TABLE shop ALTER COLUMN g SET EXPRESSION AS (b + a);
\c
SET client_min_messages = warning;
SELECT id, g FROM twin WHERE id IN (1, 2, 1003) ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, g FROM shop WHERE id IN (1, 2, 1003) ORDER BY id;
\c
SET client_min_messages = warning;
ALTER TABLE twin ALTER COLUMN g SET EXPRESSION AS (a * 3);
\c
SET client_min_messages = warning;
ALTER TABLE shop ALTER COLUMN g SET EXPRESSION AS (a * 3);
\c
SET client_min_messages = warning;
SELECT id, g FROM twin WHERE id IN (1, 2, 1003) ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, g FROM shop WHERE id IN (1, 2, 1003) ORDER BY id;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, a, b) VALUES (1004, 1, 5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop (id, a, b) VALUES (1004, 1, 5);
\c
SET client_min_messages = warning;
UPDATE twin SET a = 2 WHERE id = 1003 RETURNING g;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop SET a = 2 WHERE id = 1003 RETURNING g;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, a, b) VALUES (4, 4, 4) RETURNING g;
\c
SET client_min_messages = warning;
INSERT INTO shop (id, a, b) VALUES (4, 4, 4) RETURNING g;
\c
SET client_min_messages = warning;
SELECT id, g FROM twin WHERE id IN (1, 2, 4) ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, g FROM shop WHERE id IN (1, 2, 4) ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.merge('f');
\o
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM twin r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shop r ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE twin, shop;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
