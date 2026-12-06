\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
CREATE EXTENSION pg_rowbranch;
CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL);
INSERT INTO items VALUES (1, 'a'), (2, 'b'), (3, 'c');
SELECT rowbranch.enable('items');
SELECT rowbranch.create_branch('f');
SELECT rowbranch.create_branch('g');
\c
SET client_min_messages = warning;
PREPARE q(int) AS SELECT val FROM items WHERE id = $1;
PREPARE w(int, text) AS UPDATE items SET val = $2 WHERE id = $1;
CREATE FUNCTION pg_temp.rd(k int) RETURNS text LANGUAGE plpgsql AS $$ DECLARE r text; BEGIN SELECT val INTO r FROM items WHERE id = k; RETURN r; END $$;
CREATE FUNCTION pg_temp.wr(k int, v text) RETURNS void LANGUAGE plpgsql AS $$ BEGIN UPDATE items SET val = v WHERE id = k; END $$;
PREPARE up(int, text) AS INSERT INTO items VALUES ($1, $2) ON CONFLICT (id) DO UPDATE SET val = items.val || '+' || EXCLUDED.val RETURNING id, val;
SET rowbranch.branch = 'f';
EXECUTE q(2);
EXECUTE q(2);
EXECUTE q(2);
EXECUTE q(2);
EXECUTE q(2);
EXECUTE q(2);
EXECUTE w(2, 'f2');
EXECUTE w(2, 'f2');
EXECUTE w(2, 'f2');
EXECUTE w(2, 'f2');
EXECUTE w(2, 'f2');
EXECUTE w(2, 'f2');
SELECT pg_temp.rd(3);
SELECT pg_temp.rd(3);
SELECT pg_temp.rd(3);
SELECT pg_temp.rd(3);
SELECT pg_temp.rd(3);
SELECT pg_temp.rd(3);
SELECT pg_temp.wr(3, 'f3');
SELECT pg_temp.wr(3, 'f3');
SELECT pg_temp.wr(3, 'f3');
SELECT pg_temp.wr(3, 'f3');
SELECT pg_temp.wr(3, 'f3');
SELECT pg_temp.wr(3, 'f3');
SET rowbranch.branch = 'g';
EXECUTE q(2);
EXECUTE w(2, 'g2');
EXECUTE q(2);
SELECT pg_temp.rd(3);
SELECT pg_temp.wr(3, 'g3');
SELECT pg_temp.rd(3);
RESET rowbranch.branch;
EXECUTE q(2);
SELECT pg_temp.rd(3);
SET rowbranch.branch = 'f';
SET rowbranch.branch = '';
SELECT val FROM items WHERE id = 2;
BEGIN;
SET LOCAL rowbranch.branch = 'f';
EXECUTE q(2);
COMMIT;
EXECUTE q(2);
SELECT set_config('rowbranch.branch', 'g', false);
EXECUTE q(2);
BEGIN;
SELECT set_config('rowbranch.branch', 'f', true);
SELECT pg_temp.rd(3);
ROLLBACK;
BEGIN;
SET rowbranch.branch = 'f';
ROLLBACK;
SELECT pg_temp.rd(3);
SET rowbranch.branch = 'f';
EXECUTE up(1, 'x');
EXECUTE up(9, 'n');
SET rowbranch.branch = 'g';
EXECUTE up(1, 'y');
EXECUTE up(9, 'm');
RESET rowbranch.branch;
EXECUTE up(1, 'z');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (2, 'no'), (40, 'new') ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (3, 'skip') ON CONFLICT (id) DO UPDATE SET val = EXCLUDED.val WHERE items.val = 'nomatch' RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM items WHERE id = 3;
INSERT INTO items VALUES (3, 'back') ON CONFLICT (id) DO UPDATE SET val = 'wrong';
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (1, 'dup');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, val FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT id, val FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, val FROM items ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE items;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
