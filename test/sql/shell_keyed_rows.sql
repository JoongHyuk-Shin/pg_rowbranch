\set VERBOSITY sqlstate
\c
CREATE EXTENSION pg_rowbranch;
CREATE TABLE a (id int PRIMARY KEY, val text NOT NULL, n int);
CREATE TABLE b (id int PRIMARY KEY, val text NOT NULL, n int);
INSERT INTO a SELECT k, 'v' || k, k FROM generate_series(1, 40) k;
INSERT INTO b SELECT k, 'v' || k, k FROM generate_series(1, 40) k;
SELECT rowbranch.enable('a');
SELECT rowbranch.enable('b');
UPDATE a SET n = n + 100 WHERE id = 1;
UPDATE b SET n = n + 100 WHERE id = 1 AND true;
SELECT rowbranch.create_branch('g');
UPDATE a SET n = n + 1000 WHERE id = 2;
UPDATE b SET n = n + 1000 WHERE id = 2 AND true;
DELETE FROM a WHERE id = 3;
DELETE FROM b WHERE id = 3 AND true;
SET rowbranch.branch = 'g';
UPDATE a SET val = 'g' WHERE id = 4;
UPDATE b SET val = 'g' WHERE id = 4 AND true;
DELETE FROM a WHERE id = 5;
DELETE FROM b WHERE id = 5 AND true;
SELECT rowbranch.create_branch('h', 'g');
UPDATE a SET val = 'g2' WHERE id = 4;
UPDATE b SET val = 'g2' WHERE id = 4 AND true;
UPDATE a SET n = -6 WHERE id = 6;
UPDATE b SET n = -6 WHERE id = 6 AND true;
SET rowbranch.branch = 'h';
UPDATE a SET n = n + 1 WHERE id = 1;
UPDATE b SET n = n + 1 WHERE id = 1 AND true;
UPDATE a SET n = n + 1 WHERE a.id = 2;
UPDATE b SET n = n + 1 WHERE b.id = 2 AND true;
UPDATE a SET n = n + 1 WHERE 3 = id;
UPDATE b SET n = n + 1 WHERE 3 = id AND true;
UPDATE a SET val = val || '+h' WHERE id = 4;
UPDATE b SET val = val || '+h' WHERE id = 4 AND true;
UPDATE a SET n = n + 1 WHERE id = 5;
UPDATE b SET n = n + 1 WHERE id = 5 AND true;
UPDATE a SET n = n + 1 WHERE id = 6;
UPDATE b SET n = n + 1 WHERE id = 6 AND true;
DELETE FROM a WHERE id = 7;
DELETE FROM b WHERE id = 7 AND true;
DELETE FROM a WHERE id = 7;
DELETE FROM b WHERE id = 7 AND true;
UPDATE a SET n = 0 WHERE id = 7;
UPDATE b SET n = 0 WHERE id = 7 AND true;
UPDATE a SET n = n + 1 WHERE id = '8';
UPDATE b SET n = n + 1 WHERE id = '8' AND true;
UPDATE a SET n = n + 1 WHERE id = 99;
UPDATE b SET n = n + 1 WHERE id = 99 AND true;
SELECT 'rows on h', (SELECT (SELECT string_agg(format('%s:%s:%s', id, val, n), ' ' ORDER BY id) FROM a) IS NOT DISTINCT FROM (SELECT string_agg(format('%s:%s:%s', id, val, n), ' ' ORDER BY id) FROM b));
SELECT 'h reads', (SELECT string_agg(format('%s:%s:%s', id, val, n), ' ' ORDER BY id) FROM a WHERE id <= 8);
CREATE FUNCTION pg_temp.keyed_scans(statement text) RETURNS bigint LANGUAGE plpgsql AS $f$
DECLARE
  line text;
  found bigint := 0;
BEGIN
  FOR line IN EXECUTE 'EXPLAIN (COSTS OFF) ' || statement LOOP
    IF strpos(line, 'Function Scan on keyed_row') > 0 THEN
      found := found + 1;
    END IF;
  END LOOP;
  RETURN found;
END
$f$;
SELECT pg_temp.keyed_scans($rb$UPDATE a SET n = n + 1 WHERE id = 1$rb$) + pg_temp.keyed_scans($rb$UPDATE b SET n = n + 1 WHERE id = 1 AND true$rb$) AS keyed;
SET rowbranch.branch = 'g';
SELECT 'rows on g', (SELECT (SELECT string_agg(format('%s:%s:%s', id, val, n), ' ' ORDER BY id) FROM a) IS NOT DISTINCT FROM (SELECT string_agg(format('%s:%s:%s', id, val, n), ' ' ORDER BY id) FROM b));
RESET rowbranch.branch;
SELECT 'rows on main', (SELECT (SELECT string_agg(format('%s:%s:%s', id, val, n), ' ' ORDER BY id) FROM a) IS NOT DISTINCT FROM (SELECT string_agg(format('%s:%s:%s', id, val, n), ' ' ORDER BY id) FROM b));
\c
SET client_min_messages = warning;
DROP TABLE a, b;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
