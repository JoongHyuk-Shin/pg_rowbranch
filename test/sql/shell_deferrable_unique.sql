\set VERBOSITY sqlstate
\set SHOW_CONTEXT never
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_deferrable;
CREATE DATABASE rb_deferrable;
\c rb_deferrable :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE seats (id int PRIMARY KEY, pos int NOT NULL, a int, b int);
INSERT INTO seats SELECT k, k, k, NULL FROM generate_series(1, 4) k;
SELECT rowbranch.enable('seats');
ALTER TABLE seats ADD CONSTRAINT seats_pos_key UNIQUE (pos) DEFERRABLE INITIALLY DEFERRED;
ALTER TABLE seats ADD CONSTRAINT seats_ab_key UNIQUE NULLS NOT DISTINCT (a, b) DEFERRABLE;
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE seats SET pos = 40 WHERE id = 4;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('ff', 'f');
\o
\c
SET rowbranch.branch = 'ff';
UPDATE seats SET pos = 4 WHERE id = 1 RETURNING pos;
\c
SET rowbranch.branch = 'ff';
BEGIN;
UPDATE seats SET pos = 2 WHERE id = 3;
SELECT 'still open';
COMMIT;
\c
SET rowbranch.branch = 'ff';
BEGIN;
UPDATE seats SET pos = 2 WHERE id = 3;
SET CONSTRAINTS seats_pos_key IMMEDIATE;
\c
SET rowbranch.branch = 'ff';
BEGIN;
SAVEPOINT s;
UPDATE seats SET pos = 2 WHERE id = 3;
ROLLBACK TO s;
COMMIT;
SELECT pos FROM seats WHERE id = 3;
\c
SET rowbranch.branch = 'f';
UPDATE seats SET a = 1 WHERE id = 2;
\c
SET rowbranch.branch = 'f';
UPDATE seats SET a = CASE id WHEN 1 THEN 2 ELSE 1 END WHERE id IN (1, 2);
SELECT a FROM seats WHERE id IN (1, 2) ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
UPDATE seats SET pos = 30 WHERE id = 3;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
INSERT INTO seats VALUES (5, 30, 5, NULL);
\o
\c
SET rowbranch.branch = 'main';
SELECT rowbranch.merge('f');
\c
SET rowbranch.branch = 'main';
SELECT count(*) FROM seats WHERE pos = 30;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE seats SET pos = 50 WHERE id = 5;
\o
\c
SET rowbranch.branch = 'main';
SELECT rowbranch.merge('f') > 0;
SELECT count(*) FROM seats;
\c
SET rowbranch.branch = 'main';
ALTER TABLE seats RENAME CONSTRAINT seats_pos_key TO seats_place_key;
BEGIN;
UPDATE seats SET pos = 2 WHERE id = 1;
SET CONSTRAINTS seats_place_key IMMEDIATE;
\c
SET rowbranch.branch = 'main';
BEGIN;
UPDATE seats SET pos = 2 WHERE id = 1;
ALTER TABLE seats RENAME CONSTRAINT seats_place_key TO seats_seat_key;
UPDATE seats SET pos = 1 WHERE id = 2;
COMMIT;
SELECT string_agg(id || ':' || pos, ' ' ORDER BY id) FROM seats WHERE id IN (1, 2);
\c
SET rowbranch.branch = 'main';
BEGIN;
UPDATE seats SET pos = 1 WHERE id = 1;
ALTER INDEX seats_seat_key RENAME TO seats_place_key;
UPDATE seats SET pos = 2 WHERE id = 2;
COMMIT;
SELECT string_agg(id || ':' || pos, ' ' ORDER BY id) FROM seats WHERE id IN (1, 2);
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
BEGIN;
UPDATE seats SET pos = 2 WHERE id = 1;
ALTER TABLE seats RENAME CONSTRAINT seats_place_key TO seats_seat_key;
COMMIT;
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'main';
SET CONSTRAINTS seats_seat_key IMMEDIATE;
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
BEGIN;
UPDATE seats SET pos = 2 WHERE id = 1;
ALTER TABLE seats DROP CONSTRAINT seats_place_key;
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'main';
BEGIN;
UPDATE seats SET pos = 2 WHERE id = 1;
ALTER TABLE seats DROP CONSTRAINT seats_ab_key;
\c
SET rowbranch.branch = 'main';
INSERT INTO seats VALUES (9, 2, 9, NULL) ON CONFLICT (pos) DO NOTHING;
\c
SET rowbranch.branch = 'main';
INSERT INTO seats VALUES (9, 2, 9, NULL) ON CONFLICT ON CONSTRAINT seats_place_key DO NOTHING;
\c
SET rowbranch.branch = 'main';
CREATE TABLE refs (id int PRIMARY KEY, p int);
SELECT rowbranch.enable('refs');
ALTER TABLE refs ADD FOREIGN KEY (p) REFERENCES seats (pos);
\c
SET rowbranch.branch = 'main';
SELECT rowbranch.drop_branch('ff');
SELECT rowbranch.drop_branch('f');
SELECT rowbranch.disable('seats');
SELECT conname || ':' || condeferrable || condeferred FROM pg_constraint WHERE conrelid = 'seats'::regclass AND contype = 'u' ORDER BY 1;
\c
SET rowbranch.branch = 'main';
BEGIN;
UPDATE seats SET pos = 2 WHERE id = 1;
SELECT 'open';
COMMIT;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('seats');
SELECT rowbranch.create_branch('g');
\o
\c
SET rowbranch.branch = 'g';
BEGIN;
UPDATE seats SET pos = 2 WHERE id = 1;
SELECT 'still open';
COMMIT;
\c
SET rowbranch.branch = 'g';
BEGIN;
UPDATE seats SET a = 2, b = NULL WHERE id = 3;
ROLLBACK;
\c
SET rowbranch.branch = 'g';
BEGIN;
UPDATE seats SET pos = 2 WHERE id = 1;
SET CONSTRAINTS seats_place_key IMMEDIATE;
\c
SET rowbranch.branch = 'g';
UPDATE seats SET pos = 60 WHERE id = 1;
SELECT pos FROM seats WHERE id = 1;
\c
SET rowbranch.branch = 'main';
UPDATE seats SET pos = 61 WHERE id = 1 RETURNING pos;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.drop_branch('g');
ALTER TABLE seats DROP CONSTRAINT seats_place_key;
ALTER TABLE seats DROP CONSTRAINT seats_ab_key;
ALTER TABLE seats ADD CONSTRAINT seats_pos_key UNIQUE (pos) DEFERRABLE;
\o
\c
SET rowbranch.branch = 'main';
ALTER TABLE seats DROP CONSTRAINT seats_pos_key;
UPDATE seats SET pos = 2 WHERE id = 1 RETURNING pos;
\c
SET rowbranch.branch = 'main';
SET CONSTRAINTS seats_pos_key IMMEDIATE;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE stalls (id int PRIMARY KEY, shop text, label text, pos int, CONSTRAINT stalls_key UNIQUE (shop, label) DEFERRABLE);
INSERT INTO stalls SELECT k, 's,' || k, '{' || k || '}', k FROM generate_series(1, 300) k;
SELECT rowbranch.enable('stalls');
ALTER TABLE stalls ADD CONSTRAINT stalls_pos_key UNIQUE (pos) DEFERRABLE INITIALLY DEFERRED;
SELECT rowbranch.create_branch('h');
\o
\c
SELECT count(*) FROM rowbranch.enabled e JOIN pg_index i ON i.indrelid = e.base_rel
                  WHERE e.user_rel = 'stalls'::regclass AND pg_get_indexdef(i.indexrelid) LIKE '% (rb_branch, shop, label) WHERE (NOT rb_dead)';
\c
SELECT count(*) FROM rowbranch.enabled e JOIN pg_index i ON i.indrelid = e.base_rel
                  WHERE e.user_rel = 'stalls'::regclass AND pg_get_indexdef(i.indexrelid) LIKE '% (rb_branch, pos) WHERE (NOT rb_dead)';
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE stalls SET shop = 'm' || id, label = 'm', pos = pos + 1000 WHERE id <= 10;
\o
\c
SET rowbranch.branch = 'h';
INSERT INTO stalls VALUES (401, 's,3', '{3}', 401);
\c
SET rowbranch.branch = 'h';
BEGIN;
INSERT INTO stalls VALUES (401, 's,401', '{401}', 3);
SELECT 'open';
COMMIT;
\c
SET rowbranch.branch = 'h';
INSERT INTO stalls VALUES (402, 'm3', 'm', 1003) RETURNING id;
\c
SET rowbranch.branch = 'main';
UPDATE stalls SET shop = CASE id WHEN 300 THEN 's,50' ELSE shop || '!' END, label = CASE id WHEN 300 THEN '{50}' ELSE label END WHERE id <> 50;
\c
SET rowbranch.branch = 'main';
UPDATE stalls SET shop = label, label = shop;
SELECT count(DISTINCT (shop, label)) FROM stalls;
\c
SET rowbranch.branch = 'h';
UPDATE stalls SET shop = label, label = shop;
SELECT count(DISTINCT (shop, label)) FROM stalls;
\c
SET rowbranch.branch = 'main';
UPDATE stalls SET shop = NULL, label = 'x' WHERE id <= 5;
SELECT count(*) FROM stalls WHERE label = 'x';
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE stalls DROP CONSTRAINT stalls_pos_key;
ALTER TABLE stalls RENAME COLUMN label TO sign;
\o
\c
SELECT count(*) FROM rowbranch.enabled e JOIN pg_index i ON i.indrelid = e.base_rel
                  WHERE e.user_rel = 'stalls'::regclass AND pg_get_indexdef(i.indexrelid) LIKE '% (rb_branch, pos) WHERE (NOT rb_dead)';
\c
SELECT count(*) FROM rowbranch.enabled e JOIN pg_index i ON i.indrelid = e.base_rel
                  WHERE e.user_rel = 'stalls'::regclass AND pg_get_indexdef(i.indexrelid) LIKE '% (rb_branch, shop, sign) WHERE (NOT rb_dead)';
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_deferrable;
