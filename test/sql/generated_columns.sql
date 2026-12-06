\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, val text NOT NULL, n int, grp int, g int GENERATED ALWAYS AS (n * 2) STORED);
INSERT INTO shop (id, val, n, grp) SELECT k, 'v' || k, k, k % 5 FROM generate_series(1, 20) k;
CREATE TABLE twin (id int PRIMARY KEY, val text NOT NULL, n int, grp int, g int GENERATED ALWAYS AS (n * 2) STORED);
INSERT INTO twin (id, val, n, grp) SELECT k, 'v' || k, k, k % 5 FROM generate_series(1, 20) k;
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
ALTER TABLE twin ADD COLUMN v int GENERATED ALWAYS AS (n * 3) VIRTUAL;
\c
SET client_min_messages = warning;
ALTER TABLE shop ADD COLUMN v int GENERATED ALWAYS AS (n * 3) VIRTUAL;
\c
SET client_min_messages = warning;
SELECT id, v FROM twin WHERE id < 4 ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, v FROM shop WHERE id < 4 ORDER BY id;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, val, n, grp) VALUES (1001, 'f', 7, 1) RETURNING v, g;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop (id, val, n, grp) VALUES (1001, 'f', 7, 1) RETURNING v, g;
\c
SET client_min_messages = warning;
UPDATE twin SET n = 8 WHERE id = 1001 RETURNING v, g;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop SET n = 8 WHERE id = 1001 RETURNING v, g;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, val, n, grp, v) VALUES (30, 'x', 1, 1, 5);
\c
SET client_min_messages = warning;
INSERT INTO shop (id, val, n, grp, v) VALUES (30, 'x', 1, 1, 5);
\c
SET client_min_messages = warning;
UPDATE twin SET v = 1 WHERE id = 1;
\c
SET client_min_messages = warning;
UPDATE shop SET v = 1 WHERE id = 1;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, val, n, grp, v) VALUES (30, 'x', 4, 1, DEFAULT) RETURNING v;
\c
SET client_min_messages = warning;
INSERT INTO shop (id, val, n, grp, v) VALUES (30, 'x', 4, 1, DEFAULT) RETURNING v;
\c
SET client_min_messages = warning;
ALTER TABLE twin ADD COLUMN v2 int GENERATED ALWAYS AS (n + grp);
\c
SET client_min_messages = warning;
ALTER TABLE shop ADD COLUMN v2 int GENERATED ALWAYS AS (n + grp);
\c
SET client_min_messages = warning;
SELECT id, v2 FROM twin WHERE v2 > 20 AND id < 1000 ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, v2 FROM shop WHERE v2 > 20 AND id < 1000 ORDER BY id;
\c
SET client_min_messages = warning;
SELECT sum(v), sum(v2) FROM twin WHERE id <= 20;
\c
SET client_min_messages = warning;
SELECT sum(v), sum(v2) FROM shop WHERE id <= 20;
\c
SET client_min_messages = warning;
UPDATE twin SET n = n + 100 WHERE id = 6 RETURNING v, v2, g;
\c
SET client_min_messages = warning;
UPDATE shop SET n = n + 100 WHERE id = 6 RETURNING v, v2, g;
\c
SET client_min_messages = warning;
ALTER TABLE twin ADD COLUMN v3 text GENERATED ALWAYS AS (val || '/' || n) VIRTUAL;
\c
SET client_min_messages = warning;
ALTER TABLE shop ADD COLUMN v3 text GENERATED ALWAYS AS (val || '/' || n) VIRTUAL;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, val, n, grp) VALUES (31, 'null n', NULL, 1);
\c
SET client_min_messages = warning;
INSERT INTO shop (id, val, n, grp) VALUES (31, 'null n', NULL, 1);
\c
SET client_min_messages = warning;
ALTER TABLE twin ALTER COLUMN v SET EXPRESSION AS (n * 4);
\c
SET client_min_messages = warning;
ALTER TABLE shop ALTER COLUMN v SET EXPRESSION AS (n * 4);
\c
SET client_min_messages = warning;
SELECT id, v FROM twin WHERE id < 4 ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, v FROM shop WHERE id < 4 ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, v, v2 FROM twin WHERE id >= 1000 ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, v, v2 FROM shop WHERE id >= 1000 ORDER BY id;
\c
SET client_min_messages = warning;
ALTER TABLE twin ALTER COLUMN g SET EXPRESSION AS (n * 5);
\c
SET client_min_messages = warning;
ALTER TABLE shop ALTER COLUMN g SET EXPRESSION AS (n * 5);
\c
SET client_min_messages = warning;
SELECT id, g FROM twin WHERE id < 4 ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, g FROM shop WHERE id < 4 ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, g FROM twin WHERE id >= 1000 ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, g FROM shop WHERE id >= 1000 ORDER BY id;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, val, n, grp) VALUES (1002, 'f2', 9, 1) RETURNING v, v2, g;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop (id, val, n, grp) VALUES (1002, 'f2', 9, 1) RETURNING v, v2, g;
\c
SET client_min_messages = warning;
ALTER TABLE twin ALTER COLUMN v DROP EXPRESSION;
\c
SET client_min_messages = warning;
ALTER TABLE shop ALTER COLUMN v DROP EXPRESSION;
\c
SET client_min_messages = warning;
ALTER TABLE twin DROP COLUMN v2;
\c
SET client_min_messages = warning;
ALTER TABLE shop DROP COLUMN v2;
\c
SET client_min_messages = warning;
ALTER TABLE twin ALTER COLUMN g DROP EXPRESSION;
\c
SET client_min_messages = warning;
ALTER TABLE shop ALTER COLUMN g DROP EXPRESSION;
\c
SET client_min_messages = warning;
UPDATE twin SET g = 1 WHERE id = 1 RETURNING g;
\c
SET client_min_messages = warning;
UPDATE shop SET g = 1 WHERE id = 1 RETURNING g;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, val, n, grp) VALUES (32, 'no g', 3, 1) RETURNING g, v, v3;
\c
SET client_min_messages = warning;
INSERT INTO shop (id, val, n, grp) VALUES (32, 'no g', 3, 1) RETURNING g, v, v3;
\c
SET client_min_messages = warning;
ALTER TABLE twin ALTER COLUMN val SET EXPRESSION AS ('x');
\c
SET client_min_messages = warning;
ALTER TABLE shop ALTER COLUMN val SET EXPRESSION AS ('x');
\c
SET client_min_messages = warning;
ALTER TABLE twin ALTER COLUMN n TYPE bigint;
\c
SET client_min_messages = warning;
ALTER TABLE shop ALTER COLUMN n TYPE bigint;
\c
SET client_min_messages = warning;
ALTER TABLE twin DROP COLUMN v;
\c
SET client_min_messages = warning;
ALTER TABLE shop DROP COLUMN v;
\c
SET client_min_messages = warning;
SELECT id, v3 FROM twin WHERE id < 3 ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, v3 FROM shop WHERE id < 3 ORDER BY id;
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
