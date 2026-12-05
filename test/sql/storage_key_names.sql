\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, val text NOT NULL, n int);
INSERT INTO shop SELECT k, 'v' || k, k FROM generate_series(1, 8) k;
CREATE TABLE shop_kids (id int PRIMARY KEY, pid int, note text);
INSERT INTO shop_kids VALUES (10, 1, 'a'), (20, 2, 'b');
CREATE TABLE twin (id int PRIMARY KEY, val text NOT NULL, n int);
INSERT INTO twin SELECT k, 'v' || k, k FROM generate_series(1, 8) k;
CREATE TABLE twin_kids (id int PRIMARY KEY, pid int, note text);
INSERT INTO twin_kids VALUES (10, 1, 'a'), (20, 2, 'b');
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
ALTER TABLE twin_kids ADD CONSTRAINT twin_kids_rb_seq_not_null FOREIGN KEY (pid) REFERENCES twin;
\c
SET client_min_messages = warning;
ALTER TABLE shop_kids ADD CONSTRAINT shop_kids_rb_seq_not_null FOREIGN KEY (pid) REFERENCES shop;
\c
SET client_min_messages = warning;
INSERT INTO twin_kids VALUES (30, 99, 'orphan');
\c
SET client_min_messages = warning;
INSERT INTO shop_kids VALUES (30, 99, 'orphan');
\c
SET client_min_messages = warning;
INSERT INTO twin_kids VALUES (1030, 98, 'orphan');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop_kids VALUES (1030, 98, 'orphan');
\c
SET client_min_messages = warning;
INSERT INTO twin_kids VALUES (1031, 3, 'f') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop_kids VALUES (1031, 3, 'f') RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM twin WHERE id = 2;
\c
SET client_min_messages = warning;
DELETE FROM shop WHERE id = 2;
\c
SET client_min_messages = warning;
ALTER TABLE twin ADD COLUMN x int CONSTRAINT twin_rb_branch_not_null CHECK (x > 0);
\c
SET client_min_messages = warning;
ALTER TABLE shop ADD COLUMN x int CONSTRAINT shop_rb_branch_not_null CHECK (x > 0);
\c
SET client_min_messages = warning;
INSERT INTO twin (id, val, n, x) VALUES (20, 'x', 20, 0);
\c
SET client_min_messages = warning;
INSERT INTO shop (id, val, n, x) VALUES (20, 'x', 20, 0);
\c
SET client_min_messages = warning;
INSERT INTO twin (id, val, n, x) VALUES (1001, 'f', 1001, -1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop (id, val, n, x) VALUES (1001, 'f', 1001, -1);
\c
SET client_min_messages = warning;
INSERT INTO twin (id, val, n, x) VALUES (1001, 'f', 1001, 5) RETURNING x;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop (id, val, n, x) VALUES (1001, 'f', 1001, 5) RETURNING x;
\c
SET client_min_messages = warning;
ALTER TABLE twin ADD COLUMN y int CONSTRAINT twin_rb_dead_not_null NOT NULL DEFAULT 7;
\c
SET client_min_messages = warning;
ALTER TABLE shop ADD COLUMN y int CONSTRAINT shop_rb_dead_not_null NOT NULL DEFAULT 7;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, val, n, x, y) VALUES (21, 'x', 21, 1, NULL);
\c
SET client_min_messages = warning;
INSERT INTO shop (id, val, n, x, y) VALUES (21, 'x', 21, 1, NULL);
\c
SET client_min_messages = warning;
ALTER TABLE twin ADD COLUMN z int CONSTRAINT twin_rb_seq_not_null UNIQUE;
\c
SET client_min_messages = warning;
ALTER TABLE shop ADD COLUMN z int CONSTRAINT shop_rb_seq_not_null UNIQUE;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, val, n, x, y, z) VALUES (22, 'x', 22, 1, 1, 5) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shop (id, val, n, x, y, z) VALUES (22, 'x', 22, 1, 1, 5) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, val, n, x, y, z) VALUES (1002, 'f', 1002, 1, 1, 6) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop (id, val, n, x, y, z) VALUES (1002, 'f', 1002, 1, 1, 6) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, val, n, x, y, z) VALUES (1003, 'f', 1003, 1, 1, 6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop (id, val, n, x, y, z) VALUES (1003, 'f', 1003, 1, 1, 6);
\c
SET client_min_messages = warning;
ALTER TABLE twin DROP CONSTRAINT twin_rb_branch_not_null;
\c
SET client_min_messages = warning;
ALTER TABLE shop DROP CONSTRAINT shop_rb_branch_not_null;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, val, n, x, y, z) VALUES (23, 'x', 23, 0, 1, 9) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shop (id, val, n, x, y, z) VALUES (23, 'x', 23, 0, 1, 9) RETURNING id;
\c
SET client_min_messages = warning;
ALTER TABLE twin_kids DROP CONSTRAINT twin_kids_rb_seq_not_null;
\c
SET client_min_messages = warning;
ALTER TABLE shop_kids DROP CONSTRAINT shop_kids_rb_seq_not_null;
\c
SET client_min_messages = warning;
INSERT INTO twin_kids VALUES (31, 97, 'free') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shop_kids VALUES (31, 97, 'free') RETURNING id;
\c
SET client_min_messages = warning;
ALTER TABLE twin DROP CONSTRAINT twin_rb_seq_not_null;
\c
SET client_min_messages = warning;
ALTER TABLE shop DROP CONSTRAINT shop_rb_seq_not_null;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, val, n, x, y, z) VALUES (24, 'x', 24, 1, 1, 9) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shop (id, val, n, x, y, z) VALUES (24, 'x', 24, 1, 1, 9) RETURNING id;
\c
SET client_min_messages = warning;
ALTER TABLE twin ALTER COLUMN y DROP NOT NULL;
\c
SET client_min_messages = warning;
ALTER TABLE shop ALTER COLUMN y DROP NOT NULL;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, val, n, x, y, z) VALUES (25, 'x', 25, 1, NULL, 1) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shop (id, val, n, x, y, z) VALUES (25, 'x', 25, 1, NULL, 1) RETURNING id;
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
