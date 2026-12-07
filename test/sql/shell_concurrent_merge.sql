\set VERBOSITY sqlstate
SET client_min_messages = warning;
CREATE EXTENSION pg_rowbranch;
CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL);
INSERT INTO items VALUES (1, 'a'), (2, 'b'), (3, 'c');
SELECT rowbranch.enable('items') \g /dev/null
SELECT rowbranch.create_branch('f') \g /dev/null
SET rowbranch.branch = 'f';
UPDATE items SET val = 'F' WHERE id = 1;
SELECT rowbranch.create_branch('g', 'f') \g /dev/null
RESET rowbranch.branch;
BEGIN;
SELECT rowbranch.merge('f') \g /dev/null
ROLLBACK;
SET rowbranch.branch = 'main';
SELECT string_agg(id || '=' || val, ' ' ORDER BY id) AS main FROM items;
SET rowbranch.branch = 'f';
SELECT string_agg(id || '=' || val, ' ' ORDER BY id) AS f FROM items;
SET rowbranch.branch = 'g';
SELECT string_agg(id || '=' || val, ' ' ORDER BY id) AS g FROM items;
RESET rowbranch.branch;
SELECT coalesce(string_agg(pk->>'id' || ':' || op, ' ' ORDER BY pk->>'id'), '-') AS diff_f FROM rowbranch.diff('f');
SELECT count(*) AS layers FROM rowbranch.branch_list;
DROP TABLE items;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
