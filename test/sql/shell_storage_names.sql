\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_storage_names;
CREATE DATABASE rb_storage_names;
\c rb_storage_names :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE shop (id int PRIMARY KEY, n int);
INSERT INTO shop SELECT k, k FROM generate_series(1, 5) k;
CREATE TABLE early (id int PRIMARY KEY, n int, CONSTRAINT early_rb_seq_not_null CHECK (n > 0));
CREATE TABLE stock (id int PRIMARY KEY, n int);
INSERT INTO stock SELECT k, k FROM generate_series(1, 5) k;
CREATE TABLE stock_kids (id int PRIMARY KEY, pid int);
INSERT INTO stock_kids VALUES (10, 1);
SELECT rowbranch.enable('shop');
SELECT rowbranch.enable('early');
SELECT rowbranch.enable('stock');
SELECT rowbranch.enable('stock_kids');
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE shop ADD CONSTRAINT shop_rb_seq_not_null EXCLUDE USING btree (n WITH =);
\o
\c
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (100, 2);
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE shop RENAME CONSTRAINT shop_rb_seq_not_null TO shop_rb_dead_not_null;
\o
\c
INSERT INTO shop VALUES (101, 3);
\c
ALTER TABLE shop DROP CONSTRAINT shop_rb_dead_not_null;
INSERT INTO shop VALUES (101, 3) RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE shop ADD CONSTRAINT shop_small CHECK (n < 1000);
\o
\c
ALTER TABLE shop RENAME CONSTRAINT shop_small TO shop_rb_branch_not_null;
\c
INSERT INTO shop VALUES (102, 5000);
\c
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (103, 5000);
\c
ALTER TABLE shop DROP CONSTRAINT shop_rb_branch_not_null;
INSERT INTO shop VALUES (104, 5000) RETURNING id;
\c
ALTER TABLE shop DROP CONSTRAINT shop_rb_branch_not_null;
\c
INSERT INTO early VALUES (1, 0);
\c
SET rowbranch.branch = 'f';
INSERT INTO early VALUES (2, 0);
\c
ALTER TABLE early DROP CONSTRAINT early_rb_seq_not_null1;
\c
ALTER TABLE early VALIDATE CONSTRAINT early_rb_seq_not_null;
ALTER TABLE early DROP CONSTRAINT early_rb_seq_not_null;
INSERT INTO early VALUES (3, 0) RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE stock_kids ADD CONSTRAINT stock_kids_rb_seq_not_null FOREIGN KEY (pid) REFERENCES stock;
\o
\c
SET rowbranch.branch = 'f';
INSERT INTO stock_kids VALUES (11, 99);
\c
ALTER TABLE stock_kids ADD COLUMN w int CONSTRAINT stock_kids_rb_seq_not_null CHECK (w > 0);
\c
ALTER TABLE stock_kids DROP CONSTRAINT stock_kids_rb_seq_not_null;
SET rowbranch.branch = 'f';
INSERT INTO stock_kids VALUES (12, 99) RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE stock ADD COLUMN x int CONSTRAINT stock_rb_branch_not_null CHECK (x > 0);
ALTER TABLE stock ADD COLUMN y int CONSTRAINT stock_rb_dead_not_null NOT NULL DEFAULT 7;
\o
\c
INSERT INTO stock (id, n, x) VALUES (100, 1, 0);
\c
SET rowbranch.branch = 'f';
INSERT INTO stock (id, n, x, y) VALUES (101, 1, 1, NULL);
\c
ALTER TABLE stock DROP CONSTRAINT stock_rb_branch_not_null;
ALTER TABLE stock ALTER COLUMN y DROP NOT NULL;
SET rowbranch.branch = 'f';
INSERT INTO stock (id, n, x, y) VALUES (102, 1, 0, NULL) RETURNING id;
\c
SELECT count(*) FILTER (WHERE a.attnotnull), count(*) FROM rowbranch.enabled e, pg_attribute a
            WHERE a.attrelid IN (e.data_rel, e.base_rel) AND a.attname IN ('rb_branch', 'rb_seq', 'rb_dead', 'rb_until');
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_storage_names;
