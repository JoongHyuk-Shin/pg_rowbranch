\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, a int NOT NULL, note text, s int GENERATED ALWAYS AS (a * 2) STORED UNIQUE);
INSERT INTO shop (id, a, note) SELECT k, k, 'n' || k FROM generate_series(1, 8) k;
CREATE TABLE shop_kids (id int PRIMARY KEY, b int NOT NULL, note text, r int GENERATED ALWAYS AS (b + 0) STORED REFERENCES shop (s));
INSERT INTO shop_kids (id, b, note) VALUES (10, 2, 'a'), (20, 4, 'b'), (30, 6, 'c');
CREATE TABLE twin (id int PRIMARY KEY, a int NOT NULL, note text, s int GENERATED ALWAYS AS (a * 2) STORED UNIQUE);
INSERT INTO twin (id, a, note) SELECT k, k, 'n' || k FROM generate_series(1, 8) k;
CREATE TABLE twin_kids (id int PRIMARY KEY, b int NOT NULL, note text, r int GENERATED ALWAYS AS (b + 0) STORED REFERENCES twin (s));
INSERT INTO twin_kids (id, b, note) VALUES (10, 2, 'a'), (20, 4, 'b'), (30, 6, 'c');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
SELECT rowbranch.enable('shop');
SELECT rowbranch.enable('shop_kids');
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
UPDATE twin SET a = 50 WHERE id = 1;
\c
SET client_min_messages = warning;
UPDATE shop SET a = 50 WHERE id = 1;
\c
SET client_min_messages = warning;
UPDATE twin SET a = 70 WHERE id = 7 RETURNING s;
\c
SET client_min_messages = warning;
UPDATE shop SET a = 70 WHERE id = 7 RETURNING s;
\c
SET client_min_messages = warning;
UPDATE twin_kids SET b = 5 WHERE id = 20;
\c
SET client_min_messages = warning;
UPDATE shop_kids SET b = 5 WHERE id = 20;
\c
SET client_min_messages = warning;
UPDATE twin_kids SET b = 16 WHERE id = 20 RETURNING r;
\c
SET client_min_messages = warning;
UPDATE shop_kids SET b = 16 WHERE id = 20 RETURNING r;
\c
SET client_min_messages = warning;
DELETE FROM twin WHERE id = 8;
\c
SET client_min_messages = warning;
DELETE FROM shop WHERE id = 8;
\c
SET client_min_messages = warning;
DELETE FROM twin WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM shop WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE twin SET a = 60 WHERE id = 3;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop SET a = 60 WHERE id = 3;
\c
SET client_min_messages = warning;
UPDATE twin_kids SET b = 7 WHERE id = 30;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop_kids SET b = 7 WHERE id = 30;
\c
SET client_min_messages = warning;
UPDATE twin_kids SET b = 10 WHERE id = 30 RETURNING r;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop_kids SET b = 10 WHERE id = 30 RETURNING r;
\c
SET client_min_messages = warning;
UPDATE twin SET a = 30 WHERE id = 6 RETURNING s;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop SET a = 30 WHERE id = 6 RETURNING s;
\c
SET client_min_messages = warning;
DELETE FROM twin WHERE id = 5;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM shop WHERE id = 5;
\c
SET client_min_messages = warning;
INSERT INTO twin_kids (id, b, note) VALUES (40, 9, 'f');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop_kids (id, b, note) VALUES (40, 9, 'f');
\c
SET client_min_messages = warning;
INSERT INTO twin_kids (id, b, note) VALUES (40, 60, 'f') RETURNING r;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop_kids (id, b, note) VALUES (40, 60, 'f') RETURNING r;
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
DROP TABLE twin, twin_kids, shop, shop_kids;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
