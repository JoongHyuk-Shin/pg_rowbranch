\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, val text NOT NULL, n int);
INSERT INTO shop SELECT k, 'v' || k, k FROM generate_series(1, 8) k;
CREATE TABLE twin (id int PRIMARY KEY, val text NOT NULL, n int);
INSERT INTO twin SELECT k, 'v' || k, k FROM generate_series(1, 8) k;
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
ALTER TABLE twin DROP CONSTRAINT twin_rb_seq_not_null;
\c
SET client_min_messages = warning;
ALTER TABLE shop DROP CONSTRAINT shop_rb_seq_not_null;
\c
SET client_min_messages = warning;
ALTER TABLE twin DROP CONSTRAINT twin_rb_branch_not_null;
\c
SET client_min_messages = warning;
ALTER TABLE shop DROP CONSTRAINT shop_rb_branch_not_null;
\c
SET client_min_messages = warning;
ALTER TABLE twin DROP CONSTRAINT twin_rb_dead_not_null;
\c
SET client_min_messages = warning;
ALTER TABLE shop DROP CONSTRAINT shop_rb_dead_not_null;
\c
SET client_min_messages = warning;
ALTER TABLE twin DROP CONSTRAINT IF EXISTS twin_rb_seq_not_null;
\c
SET client_min_messages = warning;
ALTER TABLE shop DROP CONSTRAINT IF EXISTS shop_rb_seq_not_null;
\c
SET client_min_messages = warning;
ALTER TABLE twin VALIDATE CONSTRAINT twin_rb_seq_not_null;
\c
SET client_min_messages = warning;
ALTER TABLE shop VALIDATE CONSTRAINT shop_rb_seq_not_null;
\c
SET client_min_messages = warning;
ALTER TABLE twin RENAME CONSTRAINT twin_rb_dead_not_null TO twin_other;
\c
SET client_min_messages = warning;
ALTER TABLE shop RENAME CONSTRAINT shop_rb_dead_not_null TO shop_other;
\c
SET client_min_messages = warning;
COMMENT ON CONSTRAINT twin_rb_branch_not_null ON twin IS 'nothing';
\c
SET client_min_messages = warning;
COMMENT ON CONSTRAINT shop_rb_branch_not_null ON shop IS 'nothing';
\c
SET client_min_messages = warning;
ALTER TABLE twin ALTER CONSTRAINT twin_rb_seq_not_null NO INHERIT;
\c
SET client_min_messages = warning;
ALTER TABLE shop ALTER CONSTRAINT shop_rb_seq_not_null NO INHERIT;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (10, 'a', 10) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (10, 'a', 10) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (1001, 'f', 1001) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (1001, 'f', 1001) RETURNING id;
\c
SET client_min_messages = warning;
ALTER TABLE twin ADD CONSTRAINT twin_rb_dead_not_null CHECK (n > 0);
\c
SET client_min_messages = warning;
ALTER TABLE shop ADD CONSTRAINT shop_rb_dead_not_null CHECK (n > 0);
\c
SET client_min_messages = warning;
ALTER TABLE twin ADD CONSTRAINT twin_rb_seq_not_null NOT NULL n;
\c
SET client_min_messages = warning;
ALTER TABLE shop ADD CONSTRAINT shop_rb_seq_not_null NOT NULL n;
\c
SET client_min_messages = warning;
ALTER TABLE twin ADD CONSTRAINT twin_rb_branch_not_null UNIQUE (n);
\c
SET client_min_messages = warning;
ALTER TABLE shop ADD CONSTRAINT shop_rb_branch_not_null UNIQUE (n);
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (20, 'x', 0);
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (20, 'x', 0);
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (21, 'x', NULL);
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (21, 'x', NULL);
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (22, 'x', 1);
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (22, 'x', 1);
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (1002, 'f', 0);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (1002, 'f', 0);
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (1003, 'f', NULL);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (1003, 'f', NULL);
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (1004, 'f', 1001);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (1004, 'f', 1001);
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (1005, 'f', 1005) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (1005, 'f', 1005) RETURNING id;
\c
SET client_min_messages = warning;
ALTER TABLE twin RENAME CONSTRAINT twin_rb_dead_not_null TO twin_n_pos;
\c
SET client_min_messages = warning;
ALTER TABLE shop RENAME CONSTRAINT shop_rb_dead_not_null TO shop_n_pos;
\c
SET client_min_messages = warning;
ALTER TABLE twin DROP CONSTRAINT twin_n_pos;
\c
SET client_min_messages = warning;
ALTER TABLE shop DROP CONSTRAINT shop_n_pos;
\c
SET client_min_messages = warning;
ALTER TABLE twin DROP CONSTRAINT twin_rb_seq_not_null;
\c
SET client_min_messages = warning;
ALTER TABLE shop DROP CONSTRAINT shop_rb_seq_not_null;
\c
SET client_min_messages = warning;
ALTER TABLE twin DROP CONSTRAINT twin_rb_branch_not_null;
\c
SET client_min_messages = warning;
ALTER TABLE shop DROP CONSTRAINT shop_rb_branch_not_null;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (23, 'x', 0) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (23, 'x', 0) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (24, 'x', NULL) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (24, 'x', NULL) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (25, 'x', 1) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (25, 'x', 1) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (1006, 'f', NULL) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (1006, 'f', NULL) RETURNING id;
\c
SET client_min_messages = warning;
UPDATE twin SET val = val || '!' WHERE id = 3 RETURNING val;
\c
SET client_min_messages = warning;
UPDATE shop SET val = val || '!' WHERE id = 3 RETURNING val;
\c
SET client_min_messages = warning;
DELETE FROM twin WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM shop WHERE id = 4 RETURNING id;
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
