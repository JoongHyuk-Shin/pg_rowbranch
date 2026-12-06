\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, a int NOT NULL, b int NOT NULL, note text, s int GENERATED ALWAYS AS (a * 2) STORED UNIQUE, t int GENERATED ALWAYS AS (b + 1) STORED, CONSTRAINT shop_t_key UNIQUE (t) DEFERRABLE);
INSERT INTO shop (id, a, b, note) SELECT k, k, k * 10, 'n' || k FROM generate_series(1, 6) k;
CREATE TABLE twin (id int PRIMARY KEY, a int NOT NULL, b int NOT NULL, note text, s int GENERATED ALWAYS AS (a * 2) STORED UNIQUE, t int GENERATED ALWAYS AS (b + 1) STORED, CONSTRAINT twin_t_key UNIQUE (t) DEFERRABLE);
INSERT INTO twin (id, a, b, note) SELECT k, k, k * 10, 'n' || k FROM generate_series(1, 6) k;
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
UPDATE twin SET a = 2 WHERE id = 3;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop SET a = 2 WHERE id = 3;
\c
SET client_min_messages = warning;
UPDATE twin SET a = 30 WHERE id = 3 RETURNING s;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop SET a = 30 WHERE id = 3 RETURNING s;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, a, b) VALUES (7, 1, 70);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop (id, a, b) VALUES (7, 1, 70);
\c
SET client_min_messages = warning;
UPDATE twin SET b = 20 WHERE id = 4;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop SET b = 20 WHERE id = 4;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, a, b) VALUES (6, 6, 600) ON CONFLICT (id) DO UPDATE SET a = 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop (id, a, b) VALUES (6, 6, 600) ON CONFLICT (id) DO UPDATE SET a = 1;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS twin_t_key DEFERRED; UPDATE twin SET b = 20 WHERE id = 4; UPDATE twin SET b = 21 WHERE id = 2; COMMIT; SELECT id, b, t FROM twin WHERE id IN (2, 4) ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN; SET CONSTRAINTS shop_t_key DEFERRED; UPDATE shop SET b = 20 WHERE id = 4; UPDATE shop SET b = 21 WHERE id = 2; COMMIT; SELECT id, b, t FROM shop WHERE id IN (2, 4) ORDER BY id;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS twin_t_key DEFERRED; UPDATE twin SET b = 10 WHERE id = 6; COMMIT;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN; SET CONSTRAINTS shop_t_key DEFERRED; UPDATE shop SET b = 10 WHERE id = 6; COMMIT;
\c
SET client_min_messages = warning;
UPDATE twin SET b = 10 WHERE id = 5;
\c
SET client_min_messages = warning;
UPDATE shop SET b = 10 WHERE id = 5;
\c
SET client_min_messages = warning;
UPDATE twin SET a = 1 WHERE id = 5;
\c
SET client_min_messages = warning;
UPDATE shop SET a = 1 WHERE id = 5;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS ALL DEFERRED; UPDATE twin SET b = 10 WHERE id = 5; COMMIT;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS ALL DEFERRED; UPDATE shop SET b = 10 WHERE id = 5; COMMIT;
\c
SET client_min_messages = warning;
UPDATE twin SET b = 500, a = 50 WHERE id = 5 RETURNING s, t;
\c
SET client_min_messages = warning;
UPDATE shop SET b = 500, a = 50 WHERE id = 5 RETURNING s, t;
\c
SET client_min_messages = warning;
UPDATE twin SET note = 'kept' WHERE id = 1 RETURNING s, t;
\c
SET client_min_messages = warning;
UPDATE shop SET note = 'kept' WHERE id = 1 RETURNING s, t;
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
