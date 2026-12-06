\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, note text);
INSERT INTO shop SELECT k, 'n' || k FROM generate_series(1, 9) k;
CREATE TABLE shop_kids (id int PRIMARY KEY, pid int REFERENCES shop, note text);
INSERT INTO shop_kids VALUES (10, 1, 'a'), (20, 2, 'b'), (50, 5, 'e'), (90, 9, 'i');
CREATE TABLE shop_nulls (id int PRIMARY KEY, pid int REFERENCES shop ON DELETE SET NULL, note text);
INSERT INTO shop_nulls VALUES (11, 3, 'a'), (21, 4, 'b'), (61, 6, 'f'), (71, 7, 'g'), (81, 8, 'h');
CREATE TABLE twin (id int PRIMARY KEY, note text);
INSERT INTO twin SELECT k, 'n' || k FROM generate_series(1, 9) k;
CREATE TABLE twin_kids (id int PRIMARY KEY, pid int REFERENCES twin, note text);
INSERT INTO twin_kids VALUES (10, 1, 'a'), (20, 2, 'b'), (50, 5, 'e'), (90, 9, 'i');
CREATE TABLE twin_nulls (id int PRIMARY KEY, pid int REFERENCES twin ON DELETE SET NULL, note text);
INSERT INTO twin_nulls VALUES (11, 3, 'a'), (21, 4, 'b'), (61, 6, 'f'), (71, 7, 'g'), (81, 8, 'h');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
SELECT rowbranch.enable('shop');
SELECT rowbranch.enable('shop_kids');
SELECT rowbranch.enable('shop_nulls');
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
WITH d AS (DELETE FROM twin_kids WHERE id = 10 RETURNING id) DELETE FROM twin WHERE id = 1;
\c
SET client_min_messages = warning;
WITH d AS (DELETE FROM shop_kids WHERE id = 10 RETURNING id) DELETE FROM shop WHERE id = 1;
\c
SET client_min_messages = warning;
SELECT (SELECT count(*) FROM twin WHERE id = 1), (SELECT count(*) FROM twin_kids WHERE id = 10);
\c
SET client_min_messages = warning;
SELECT (SELECT count(*) FROM shop WHERE id = 1), (SELECT count(*) FROM shop_kids WHERE id = 10);
\c
SET client_min_messages = warning;
WITH d AS (DELETE FROM twin_nulls WHERE id = 11 RETURNING id) DELETE FROM twin WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
WITH d AS (DELETE FROM shop_nulls WHERE id = 11 RETURNING id) DELETE FROM shop WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
WITH d AS (DELETE FROM twin WHERE id = 7 RETURNING id) DELETE FROM twin_nulls WHERE id = 71;
\c
SET client_min_messages = warning;
WITH d AS (DELETE FROM shop WHERE id = 7 RETURNING id) DELETE FROM shop_nulls WHERE id = 71;
\c
SET client_min_messages = warning;
WITH d AS (DELETE FROM twin_kids WHERE id = 20 RETURNING id) DELETE FROM twin WHERE id = 9;
\c
SET client_min_messages = warning;
WITH d AS (DELETE FROM shop_kids WHERE id = 20 RETURNING id) DELETE FROM shop WHERE id = 9;
\c
SET client_min_messages = warning;
SELECT id, pid FROM twin_nulls WHERE id IN (11, 71) ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, pid FROM shop_nulls WHERE id IN (11, 71) ORDER BY id;
\c
SET client_min_messages = warning;
WITH d AS (DELETE FROM twin_kids WHERE id = 50 RETURNING id) DELETE FROM twin WHERE id = 5;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
WITH d AS (DELETE FROM shop_kids WHERE id = 50 RETURNING id) DELETE FROM shop WHERE id = 5;
\c
SET client_min_messages = warning;
SELECT (SELECT count(*) FROM twin WHERE id = 5), (SELECT count(*) FROM twin_kids WHERE id = 50);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT (SELECT count(*) FROM shop WHERE id = 5), (SELECT count(*) FROM shop_kids WHERE id = 50);
\c
SET client_min_messages = warning;
WITH d AS (DELETE FROM twin_nulls WHERE id = 61 RETURNING id) DELETE FROM twin WHERE id = 6 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
WITH d AS (DELETE FROM shop_nulls WHERE id = 61 RETURNING id) DELETE FROM shop WHERE id = 6 RETURNING id;
\c
SET client_min_messages = warning;
SELECT id, pid FROM twin_nulls WHERE id IN (61, 81) ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, pid FROM shop_nulls WHERE id IN (61, 81) ORDER BY id;
\c
SET client_min_messages = warning;
WITH d AS (DELETE FROM twin WHERE id = 8 RETURNING id) DELETE FROM twin_nulls WHERE id = 81;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
WITH d AS (DELETE FROM shop WHERE id = 8 RETURNING id) DELETE FROM shop_nulls WHERE id = 81;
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
SELECT to_jsonb(r) FROM twin_kids r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shop_kids r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM twin_nulls r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shop_nulls r ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE twin, twin_kids, twin_nulls, shop, shop_kids, shop_nulls;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
