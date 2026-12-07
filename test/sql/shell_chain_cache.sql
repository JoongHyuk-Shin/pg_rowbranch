\set VERBOSITY sqlstate
\set rows 'SELECT string_agg(id || ''='' || val, '' '' ORDER BY id) AS rows FROM items;'
SET client_min_messages = warning;
DROP TABLE IF EXISTS items;
DROP EXTENSION IF EXISTS pg_rowbranch CASCADE;
DROP SCHEMA IF EXISTS rowbranch CASCADE;
RESET client_min_messages;
CREATE EXTENSION pg_rowbranch;
CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL);
INSERT INTO items VALUES (1, 'a'), (2, 'b'), (3, 'c');
SELECT rowbranch.enable('items') \g /dev/null
SELECT rowbranch.create_branch('f') \g /dev/null
SET rowbranch.branch = 'f';
UPDATE items SET val = 'F' WHERE id = 1;
RESET rowbranch.branch;
UPDATE items SET val = 'M' WHERE id = 3;
SELECT rowbranch.create_branch('g', 'f') \g /dev/null
SET rowbranch.branch = 'g';
UPDATE items SET val = 'G' WHERE id = 2;
RESET rowbranch.branch;
SET rowbranch.branch = 'f';
:rows
SET rowbranch.branch = 'g';
:rows
RESET rowbranch.branch;
:rows
SET client_min_messages = warning;
DROP TABLE IF EXISTS items;
DROP EXTENSION IF EXISTS pg_rowbranch CASCADE;
DROP SCHEMA IF EXISTS rowbranch CASCADE;
RESET client_min_messages;
CREATE EXTENSION pg_rowbranch;
CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL);
INSERT INTO items VALUES (1, 'a'), (2, 'b'), (3, 'c');
SELECT rowbranch.enable('items') \g /dev/null
SELECT rowbranch.create_branch('f') \g /dev/null
SET rowbranch.branch = 'f';
UPDATE items SET val = 'F' WHERE id = 1;
RESET rowbranch.branch;
UPDATE items SET val = 'M' WHERE id = 3;
SELECT rowbranch.create_branch('g', 'f') \g /dev/null
SET rowbranch.branch = 'g';
UPDATE items SET val = 'G' WHERE id = 2;
RESET rowbranch.branch;
BEGIN;
SET LOCAL rowbranch.branch = 'f';
:rows
SELECT rowbranch.merge('f') IS NOT NULL AS merged;
:rows
COMMIT;
SET client_min_messages = warning;
DROP TABLE IF EXISTS items;
DROP EXTENSION IF EXISTS pg_rowbranch CASCADE;
DROP SCHEMA IF EXISTS rowbranch CASCADE;
RESET client_min_messages;
CREATE EXTENSION pg_rowbranch;
CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL);
INSERT INTO items VALUES (1, 'a'), (2, 'b'), (3, 'c');
SELECT rowbranch.enable('items') \g /dev/null
SELECT rowbranch.create_branch('f') \g /dev/null
SET rowbranch.branch = 'f';
UPDATE items SET val = 'F' WHERE id = 1;
RESET rowbranch.branch;
UPDATE items SET val = 'M' WHERE id = 3;
SELECT rowbranch.create_branch('g', 'f') \g /dev/null
SET rowbranch.branch = 'g';
UPDATE items SET val = 'G' WHERE id = 2;
RESET rowbranch.branch;
BEGIN;
SET LOCAL rowbranch.branch = 'tmp';
SAVEPOINT s;
SELECT rowbranch.create_branch('tmp') \g /dev/null
:rows
ROLLBACK TO s;
:rows
ROLLBACK;
SET client_min_messages = warning;
DROP TABLE items;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
