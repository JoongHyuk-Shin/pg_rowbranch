\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, code int UNIQUE, v_seq int, v_branch text, v_bad int, v_rows int, v_old int, v_new int, v_key int, v_id int);
INSERT INTO shop SELECT k, k * 10, k, 'b' || k, k, k, k, k, k, k FROM generate_series(1, 8) k;
CREATE TABLE shop_kids (id int PRIMARY KEY, pid int REFERENCES shop ON DELETE CASCADE, v_seq int, v_branch text);
INSERT INTO shop_kids SELECT k * 10, k, k, 'k' FROM generate_series(1, 6) k;
CREATE TABLE twin (id int PRIMARY KEY, code int UNIQUE, v_seq int, v_branch text, v_bad int, v_rows int, v_old int, v_new int, v_key int, v_id int);
INSERT INTO twin SELECT k, k * 10, k, 'b' || k, k, k, k, k, k, k FROM generate_series(1, 8) k;
CREATE TABLE twin_kids (id int PRIMARY KEY, pid int REFERENCES twin ON DELETE CASCADE, v_seq int, v_branch text);
INSERT INTO twin_kids SELECT k * 10, k, k, 'k' FROM generate_series(1, 6) k;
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
INSERT INTO twin (id, code, v_seq, v_branch) VALUES (10, 100, 1, 'x') RETURNING id, v_seq, v_branch;
\c
SET client_min_messages = warning;
INSERT INTO shop (id, code, v_seq, v_branch) VALUES (10, 100, 1, 'x') RETURNING id, v_seq, v_branch;
\c
SET client_min_messages = warning;
UPDATE twin SET code = 110 WHERE id = 10 RETURNING code;
\c
SET client_min_messages = warning;
UPDATE shop SET code = 110 WHERE id = 10 RETURNING code;
\c
SET client_min_messages = warning;
UPDATE twin SET code = 20 WHERE id = 10;
\c
SET client_min_messages = warning;
UPDATE shop SET code = 20 WHERE id = 10;
\c
SET client_min_messages = warning;
UPDATE twin SET v_seq = v_seq + 100, v_branch = 'y', v_bad = v_bad + 1 WHERE id = 1 RETURNING v_seq, v_branch, v_bad;
\c
SET client_min_messages = warning;
UPDATE shop SET v_seq = v_seq + 100, v_branch = 'y', v_bad = v_bad + 1 WHERE id = 1 RETURNING v_seq, v_branch, v_bad;
\c
SET client_min_messages = warning;
DELETE FROM twin WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM shop WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin_kids VALUES (70, 99, 1, 'k');
\c
SET client_min_messages = warning;
INSERT INTO shop_kids VALUES (70, 99, 1, 'k');
\c
SET client_min_messages = warning;
INSERT INTO twin_kids VALUES (70, 1, 7, 'k') RETURNING id, v_seq;
\c
SET client_min_messages = warning;
INSERT INTO shop_kids VALUES (70, 1, 7, 'k') RETURNING id, v_seq;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, code, v_seq) VALUES (12, 10, 5) ON CONFLICT (code) DO UPDATE SET v_seq = excluded.v_seq + 1000 RETURNING id, v_seq;
\c
SET client_min_messages = warning;
INSERT INTO shop (id, code, v_seq) VALUES (12, 10, 5) ON CONFLICT (code) DO UPDATE SET v_seq = excluded.v_seq + 1000 RETURNING id, v_seq;
\c
SET client_min_messages = warning;
SELECT id, v_seq, v_branch, v_bad, v_rows, v_old, v_new, v_key, v_id FROM twin WHERE id IN (1, 3, 10) ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, v_seq, v_branch, v_bad, v_rows, v_old, v_new, v_key, v_id FROM shop WHERE id IN (1, 3, 10) ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, pid, v_seq, v_branch FROM twin_kids WHERE id IN (30, 70) ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, pid, v_seq, v_branch FROM shop_kids WHERE id IN (30, 70) ORDER BY id;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, code, v_seq, v_branch) VALUES (11, 200, 2, 'f') RETURNING id, v_seq, v_branch;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop (id, code, v_seq, v_branch) VALUES (11, 200, 2, 'f') RETURNING id, v_seq, v_branch;
\c
SET client_min_messages = warning;
UPDATE twin SET code = 210 WHERE id = 11 RETURNING code;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop SET code = 210 WHERE id = 11 RETURNING code;
\c
SET client_min_messages = warning;
UPDATE twin SET code = 40 WHERE id = 11;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop SET code = 40 WHERE id = 11;
\c
SET client_min_messages = warning;
UPDATE twin SET v_seq = v_seq + 100, v_branch = 'z', v_key = v_key + 1 WHERE id = 5 RETURNING v_seq, v_branch, v_key;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop SET v_seq = v_seq + 100, v_branch = 'z', v_key = v_key + 1 WHERE id = 5 RETURNING v_seq, v_branch, v_key;
\c
SET client_min_messages = warning;
DELETE FROM twin WHERE id = 6 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM shop WHERE id = 6 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin_kids VALUES (80, 98, 1, 'k');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop_kids VALUES (80, 98, 1, 'k');
\c
SET client_min_messages = warning;
INSERT INTO twin_kids VALUES (80, 4, 8, 'k') RETURNING id, v_seq;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop_kids VALUES (80, 4, 8, 'k') RETURNING id, v_seq;
\c
SET client_min_messages = warning;
SELECT id, v_seq, v_branch, v_bad, v_rows, v_old, v_new, v_key, v_id FROM twin WHERE id IN (5, 6, 11) ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, v_seq, v_branch, v_bad, v_rows, v_old, v_new, v_key, v_id FROM shop WHERE id IN (5, 6, 11) ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, pid, v_seq, v_branch FROM twin_kids WHERE id IN (60, 80) ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, pid, v_seq, v_branch FROM shop_kids WHERE id IN (60, 80) ORDER BY id;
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
