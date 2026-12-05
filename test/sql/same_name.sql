\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE SCHEMA a;
CREATE SCHEMA b;
CREATE TABLE a.t (id int PRIMARY KEY, v text, code text CONSTRAINT t_code_key UNIQUE, n serial);
CREATE TABLE b.t (id int PRIMARY KEY, v text, code text CONSTRAINT t_code_key UNIQUE, n serial);
CREATE INDEX t_v_idx ON a.t (v);
CREATE INDEX t_v_idx ON b.t (v);
INSERT INTO a.t VALUES (1, 'a1', 'x');
INSERT INTO b.t VALUES (1, 'b1', 'x'), (2, 'b2', 'y');
CREATE TABLE parted (id int PRIMARY KEY, v text) PARTITION BY RANGE (id);
SELECT rowbranch.enable('a.t');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('b.t');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('parted');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TEMP TABLE scratch (id int PRIMARY KEY, v text);
SELECT rowbranch.enable('scratch');
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM parted;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE a.t SET v = 'a1f' WHERE id = 1; INSERT INTO b.t (id, v, code) VALUES (3, 'b3f', 'z'); DELETE FROM b.t WHERE id = 2;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
INSERT INTO a.t (id, v, code) VALUES (5, 'dup', 'x');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
INSERT INTO a.t (id, v, code) VALUES (5, 'a5f', 'y');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
INSERT INTO b.t (id, v, code) VALUES (6, 'dup', 'x');
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, v, code FROM a.t ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, v, code FROM b.t ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, v, code FROM a.t ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, v, code FROM b.t ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET search_path = b, a;
SELECT id, v, code FROM t ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT v FROM a.t WHERE v = 'a1f'; SELECT v FROM b.t WHERE v = 'b3f';
\c
SET client_min_messages = warning;
SELECT tbl::text, pk ->> 'id', op FROM rowbranch.diff('f') ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE INDEX t_id_v ON a.t (id, v);
CREATE INDEX t_id_v ON b.t (id, v);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE INDEX t_id_v ON b.t (v);
\o
\c
SET client_min_messages = warning;
\o /dev/null
DROP INDEX a.t_id_v;
\o
\c
SET client_min_messages = warning;
\o /dev/null
DROP INDEX a.t_id_v;
\o
\c
SET client_min_messages = warning;
\o /dev/null
DROP INDEX b.t_id_v;
\o
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('f');
\c
SET client_min_messages = warning;
SELECT id, v, code FROM a.t ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, v, code FROM b.t ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
DROP TABLE a.t;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SELECT * FROM a.t;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
INSERT INTO b.t (id, v, code) VALUES (7, 'b7f', 'w');
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, v, code FROM b.t ORDER BY id;
\c
SET client_min_messages = warning;
SELECT tbl::text, pk ->> 'id', op FROM rowbranch.diff('f') ORDER BY 1, 2;
\c
SET client_min_messages = warning;
DROP TABLE parted, b.t;
DROP SEQUENCE IF EXISTS b.t_n_seq;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP SCHEMA a, b;
