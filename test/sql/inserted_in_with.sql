\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, note text);
INSERT INTO shop SELECT k, 'p' FROM generate_series(1, 40) k;
CREATE TABLE shop_c1 (id int PRIMARY KEY, pid int REFERENCES shop ON DELETE CASCADE);
CREATE TABLE shop_c2 (id int PRIMARY KEY, pid int REFERENCES shop ON DELETE SET NULL);
CREATE TABLE shop_c3 (id int PRIMARY KEY, pid int DEFAULT 1 REFERENCES shop ON DELETE SET DEFAULT);
CREATE TABLE twin (id int PRIMARY KEY, note text);
INSERT INTO twin SELECT k, 'p' FROM generate_series(1, 40) k;
CREATE TABLE twin_c1 (id int PRIMARY KEY, pid int REFERENCES twin ON DELETE CASCADE);
CREATE TABLE twin_c2 (id int PRIMARY KEY, pid int REFERENCES twin ON DELETE SET NULL);
CREATE TABLE twin_c3 (id int PRIMARY KEY, pid int DEFAULT 1 REFERENCES twin ON DELETE SET DEFAULT);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
SELECT rowbranch.enable('shop');
SELECT rowbranch.enable('shop_c1');
SELECT rowbranch.enable('shop_c2');
SELECT rowbranch.enable('shop_c3');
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
WITH i AS (INSERT INTO twin_c1 VALUES (110, 10) RETURNING id) DELETE FROM twin WHERE id = 10 RETURNING id;
\c
SET client_min_messages = warning;
WITH i AS (INSERT INTO shop_c1 VALUES (110, 10) RETURNING id) DELETE FROM shop WHERE id = 10 RETURNING id;
\c
SET client_min_messages = warning;
WITH i AS (INSERT INTO twin_c1 VALUES (1120, 20) RETURNING id) DELETE FROM twin WHERE id = 20 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
WITH i AS (INSERT INTO shop_c1 VALUES (1120, 20) RETURNING id) DELETE FROM shop WHERE id = 20 RETURNING id;
\c
SET client_min_messages = warning;
WITH i AS (INSERT INTO twin_c2 VALUES (111, 11) RETURNING id) DELETE FROM twin WHERE id = 11 RETURNING id;
\c
SET client_min_messages = warning;
WITH i AS (INSERT INTO shop_c2 VALUES (111, 11) RETURNING id) DELETE FROM shop WHERE id = 11 RETURNING id;
\c
SET client_min_messages = warning;
WITH i AS (INSERT INTO twin_c2 VALUES (1121, 21) RETURNING id) DELETE FROM twin WHERE id = 21 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
WITH i AS (INSERT INTO shop_c2 VALUES (1121, 21) RETURNING id) DELETE FROM shop WHERE id = 21 RETURNING id;
\c
SET client_min_messages = warning;
WITH i AS (INSERT INTO twin_c3 VALUES (112, 12) RETURNING id) DELETE FROM twin WHERE id = 12 RETURNING id;
\c
SET client_min_messages = warning;
WITH i AS (INSERT INTO shop_c3 VALUES (112, 12) RETURNING id) DELETE FROM shop WHERE id = 12 RETURNING id;
\c
SET client_min_messages = warning;
WITH i AS (INSERT INTO twin_c3 VALUES (1122, 22) RETURNING id) DELETE FROM twin WHERE id = 22 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
WITH i AS (INSERT INTO shop_c3 VALUES (1122, 22) RETURNING id) DELETE FROM shop WHERE id = 22 RETURNING id;
\c
SET client_min_messages = warning;
SELECT 'c1', id, pid FROM twin_c1 WHERE id < 1000 UNION ALL SELECT 'c2', id, pid FROM twin_c2 WHERE id < 1000 UNION ALL SELECT 'c3', id, pid FROM twin_c3 WHERE id < 1000 ORDER BY 1, 2;
\c
SET client_min_messages = warning;
SELECT 'c1', id, pid FROM shop_c1 WHERE id < 1000 UNION ALL SELECT 'c2', id, pid FROM shop_c2 WHERE id < 1000 UNION ALL SELECT 'c3', id, pid FROM shop_c3 WHERE id < 1000 ORDER BY 1, 2;
\c
SET client_min_messages = warning;
SELECT 'c1', id, pid FROM twin_c1 WHERE id > 1000 UNION ALL SELECT 'c2', id, pid FROM twin_c2 WHERE id > 1000 UNION ALL SELECT 'c3', id, pid FROM twin_c3 WHERE id > 1000 ORDER BY 1, 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT 'c1', id, pid FROM shop_c1 WHERE id > 1000 UNION ALL SELECT 'c2', id, pid FROM shop_c2 WHERE id > 1000 UNION ALL SELECT 'c3', id, pid FROM shop_c3 WHERE id > 1000 ORDER BY 1, 2;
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
SELECT to_jsonb(r) FROM twin_c1 r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shop_c1 r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM twin_c2 r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shop_c2 r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM twin_c3 r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shop_c3 r ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE twin, twin_c1, twin_c2, twin_c3, shop, shop_c1, shop_c2, shop_c3;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
