\set VERBOSITY sqlstate
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL);
INSERT INTO items VALUES (1,'a'),(2,'b'),(3,'c'),(4,'d');
SELECT rowbranch.enable('items');
SELECT rowbranch.create_branch('f');
SET rowbranch.branch = 'f';
UPDATE items SET val = 'F1' WHERE id = 1;
RESET rowbranch.branch;
UPDATE items SET val = 'M1' WHERE id = 1;
UPDATE items SET val = 'M2' WHERE id = 2;
SET rowbranch.branch = 'f';
UPDATE items SET val = val || 'f' WHERE id IN (2, 3);
RESET rowbranch.branch;
\o
SELECT string_agg(pk->>'id' || ' ' || op || ' ' || coalesce(old_row->>'val', '-') || '>' || coalesce(new_row->>'val', '-'), ', ' ORDER BY (pk->>'id')::int) AS overwrite_of_pushed_row FROM rowbranch.diff('f');
\o /dev/null
SELECT rowbranch.create_branch('g', 'f');
SET rowbranch.branch = 'f';
UPDATE items SET val = val || '+';
DELETE FROM items WHERE id = 4;
SET rowbranch.branch = 'g';
\o
SELECT string_agg(id || ':' || val, ' ' ORDER BY id) AS child_keeps_parent_rows FROM items;
RESET rowbranch.branch;
SELECT string_agg(pk->>'id' || ' ' || op || ' ' || coalesce(old_row->>'val', '-') || '>' || coalesce(new_row->>'val', '-'), ', ' ORDER BY (pk->>'id')::int) AS child_diff_empty FROM rowbranch.diff('g');
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || val, ' ' ORDER BY id) AS parent_own_writes FROM items;
SET rowbranch.branch = 'g';
UPDATE items SET id = 5 - id WHERE id IN (1, 4);
SELECT string_agg(id || ':' || val, ' ' ORDER BY id) AS key_swap FROM items;
\set VERBOSITY terse
INSERT INTO items VALUES (2, 'x');
INSERT INTO items VALUES (7, 'x'), (7, 'y');
\set VERBOSITY sqlstate
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (4, 'D');
SELECT val AS reinserted FROM items WHERE id = 4;
SET rowbranch.branch = 'g';
SELECT string_agg(id || ':' || val, ' ' ORDER BY id) AS child_still_old FROM items;
SET rowbranch.branch = 'main';
SELECT string_agg(id || ':' || val, ' ' ORDER BY id) AS main_unchanged FROM items;
SET rowbranch.branch = 'g';
UPDATE items SET val = s.v FROM (VALUES (2, 'x'), (2, 'x')) s(id, v) WHERE items.id = s.id;
SELECT val AS inherited_twice FROM items WHERE id = 2;
UPDATE items SET val = s.v FROM (VALUES (2, 'y'), (2, 'y')) s(id, v) WHERE items.id = s.id;
SELECT val AS own_twice FROM items WHERE id = 2;
RESET rowbranch.branch;
DROP TABLE items;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
