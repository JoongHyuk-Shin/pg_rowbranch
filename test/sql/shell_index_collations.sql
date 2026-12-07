\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_index_collations;
CREATE DATABASE rb_index_collations;
\c rb_index_collations :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE COLLATION ci (provider = icu, locale = 'und-u-ks-level2', deterministic = false);
CREATE TABLE shop (id int PRIMARY KEY, c text, d text);
INSERT INTO shop VALUES (1, 'x', 'p'), (2, 'y', 'q');
CREATE UNIQUE INDEX shop_c_ci ON shop (c COLLATE ci);
CREATE UNIQUE INDEX shop_d_ci ON shop ((d || '') COLLATE ci);
CREATE TABLE tag (id int PRIMARY KEY, c text);
INSERT INTO tag VALUES (1, 'x');
CREATE TABLE slot (id int PRIMARY KEY, c text);
INSERT INTO slot VALUES (1, 'x');
ALTER TABLE slot ADD CONSTRAINT slot_c_x EXCLUDE USING btree (c COLLATE ci WITH =);
SELECT rowbranch.enable(t) FROM unnest(ARRAY['shop', 'tag', 'slot']::regclass[]) t;
SELECT rowbranch.create_branch('f');
\o
\c
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (1001, 'X', 'f1');
\c
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (1002, 'f2', 'P');
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (1003, 'z', 'r');
\o
\c
SET rowbranch.branch = 'main';
ALTER TABLE shop ALTER COLUMN c TYPE varchar(10) USING CASE id WHEN 1003 THEN 'Y' ELSE c END;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
INSERT INTO tag VALUES (1001, 'X');
\o
\c
SET rowbranch.branch = 'main';
CREATE UNIQUE INDEX tag_c_ci ON tag (c COLLATE ci);
\c
SET rowbranch.branch = 'f';
INSERT INTO slot VALUES (1001, 'X');
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_index_collations;
