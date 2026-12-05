\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, code int UNIQUE, a int, b int, c int, d int, f int, g int, h int, i int, j int, k int, l int, m int, n int, o int, p int, q int, s int, t int, u int, v int, w int, x int, y int, z int, rec int, key int, cnt int, seq int, branch text, lvl int, UNIQUE (a, b));
INSERT INTO shop SELECT gs, gs * 10, gs, gs, gs, gs, gs, gs, gs, gs, gs, gs, gs, gs, gs, gs, gs, gs, gs, gs, gs, gs, gs, gs, gs, gs, gs, gs, gs, gs, 'b', gs FROM generate_series(1, 8) gs;
CREATE TABLE shop_kids (id int PRIMARY KEY, pid int REFERENCES shop, pcode int REFERENCES shop (code), a int, b int, k int, n int, up int REFERENCES shop_kids, FOREIGN KEY (a, b) REFERENCES shop (a, b));
INSERT INTO shop_kids SELECT gs * 10, gs, gs * 10, gs, gs, gs, gs, NULL FROM generate_series(1, 6) gs;
CREATE TABLE twin (id int PRIMARY KEY, code int UNIQUE, a int, b int, c int, d int, f int, g int, h int, i int, j int, k int, l int, m int, n int, o int, p int, q int, s int, t int, u int, v int, w int, x int, y int, z int, rec int, key int, cnt int, seq int, branch text, lvl int, UNIQUE (a, b));
INSERT INTO twin SELECT gs, gs * 10, gs, gs, gs, gs, gs, gs, gs, gs, gs, gs, gs, gs, gs, gs, gs, gs, gs, gs, gs, gs, gs, gs, gs, gs, gs, gs, gs, gs, 'b', gs FROM generate_series(1, 8) gs;
CREATE TABLE twin_kids (id int PRIMARY KEY, pid int REFERENCES twin, pcode int REFERENCES twin (code), a int, b int, k int, n int, up int REFERENCES twin_kids, FOREIGN KEY (a, b) REFERENCES twin (a, b));
INSERT INTO twin_kids SELECT gs * 10, gs, gs * 10, gs, gs, gs, gs, NULL FROM generate_series(1, 6) gs;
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
ALTER TABLE twin ADD COLUMN e int;
\c
SET client_min_messages = warning;
ALTER TABLE shop ADD COLUMN e int;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, code, a, b, e, k, n) VALUES (10, 100, 10, 10, 1, 1, 1) RETURNING id, e, k, n;
\c
SET client_min_messages = warning;
INSERT INTO shop (id, code, a, b, e, k, n) VALUES (10, 100, 10, 10, 1, 1, 1) RETURNING id, e, k, n;
\c
SET client_min_messages = warning;
UPDATE twin SET code = 110, e = e + 1, i = 5, s = 6, t = 7, rec = 8, key = 9 WHERE id = 10 RETURNING code, e, i, s, t, rec, key;
\c
SET client_min_messages = warning;
UPDATE shop SET code = 110, e = e + 1, i = 5, s = 6, t = 7, rec = 8, key = 9 WHERE id = 10 RETURNING code, e, i, s, t, rec, key;
\c
SET client_min_messages = warning;
UPDATE twin SET code = 20 WHERE id = 10;
\c
SET client_min_messages = warning;
UPDATE shop SET code = 20 WHERE id = 10;
\c
SET client_min_messages = warning;
UPDATE twin SET a = 2, b = 2 WHERE id = 10;
\c
SET client_min_messages = warning;
UPDATE shop SET a = 2, b = 2 WHERE id = 10;
\c
SET client_min_messages = warning;
DELETE FROM twin WHERE id = 2;
\c
SET client_min_messages = warning;
DELETE FROM shop WHERE id = 2;
\c
SET client_min_messages = warning;
DELETE FROM twin WHERE id = 8 RETURNING id, e, cnt, seq, branch, lvl;
\c
SET client_min_messages = warning;
DELETE FROM shop WHERE id = 8 RETURNING id, e, cnt, seq, branch, lvl;
\c
SET client_min_messages = warning;
INSERT INTO twin_kids (id, pid, pcode, a, b) VALUES (70, 99, 10, 1, 1);
\c
SET client_min_messages = warning;
INSERT INTO shop_kids (id, pid, pcode, a, b) VALUES (70, 99, 10, 1, 1);
\c
SET client_min_messages = warning;
INSERT INTO twin_kids (id, pid, pcode, a, b, k, n) VALUES (70, 1, 10, 1, 1, 7, 7) RETURNING id, k, n;
\c
SET client_min_messages = warning;
INSERT INTO shop_kids (id, pid, pcode, a, b, k, n) VALUES (70, 1, 10, 1, 1, 7, 7) RETURNING id, k, n;
\c
SET client_min_messages = warning;
UPDATE twin_kids SET k = k + 1, up = 10 WHERE id = 20 RETURNING k, up;
\c
SET client_min_messages = warning;
UPDATE shop_kids SET k = k + 1, up = 10 WHERE id = 20 RETURNING k, up;
\c
SET client_min_messages = warning;
DELETE FROM twin_kids WHERE id = 10;
\c
SET client_min_messages = warning;
DELETE FROM shop_kids WHERE id = 10;
\c
SET client_min_messages = warning;
DELETE FROM twin WHERE id = 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM shop WHERE id = 2;
\c
SET client_min_messages = warning;
DELETE FROM twin WHERE id = 7 RETURNING id, e, cnt, seq, branch, lvl;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM shop WHERE id = 7 RETURNING id, e, cnt, seq, branch, lvl;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, code, a, b, e, k, n) VALUES (11, 200, 11, 11, 2, 2, 2) RETURNING id, e, k, n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop (id, code, a, b, e, k, n) VALUES (11, 200, 11, 11, 2, 2, 2) RETURNING id, e, k, n;
\c
SET client_min_messages = warning;
UPDATE twin SET code = 210, e = 3, i = 5, s = 6, t = 7, rec = 8, key = 9 WHERE id = 11 RETURNING code, e, i, s, t, rec, key;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop SET code = 210, e = 3, i = 5, s = 6, t = 7, rec = 8, key = 9 WHERE id = 11 RETURNING code, e, i, s, t, rec, key;
\c
SET client_min_messages = warning;
UPDATE twin SET code = 40 WHERE id = 11;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop SET code = 40 WHERE id = 11;
\c
SET client_min_messages = warning;
INSERT INTO twin_kids (id, pid, pcode, a, b) VALUES (80, 98, 10, 1, 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop_kids (id, pid, pcode, a, b) VALUES (80, 98, 10, 1, 1);
\c
SET client_min_messages = warning;
INSERT INTO twin_kids (id, pid, pcode, a, b, k, n) VALUES (80, 5, 50, 5, 5, 8, 8) RETURNING id, k, n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop_kids (id, pid, pcode, a, b, k, n) VALUES (80, 5, 50, 5, 5, 8, 8) RETURNING id, k, n;
\c
SET client_min_messages = warning;
UPDATE twin_kids SET k = k + 1, up = 60 WHERE id = 50 RETURNING k, up;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop_kids SET k = k + 1, up = 60 WHERE id = 50 RETURNING k, up;
\c
SET client_min_messages = warning;
DELETE FROM twin_kids WHERE id = 60;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM shop_kids WHERE id = 60;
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
