\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_column_kinds;
DROP ROLE IF EXISTS rb_column_kinds_other;
CREATE DATABASE rb_column_kinds;
CREATE ROLE rb_column_kinds_other LOGIN;
\c rb_column_kinds :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE lg (id int PRIMARY KEY);
INSERT INTO lg VALUES (1), (2);
CREATE TABLE it (id int PRIMARY KEY, n int);
INSERT INTO it VALUES (1, 1), (2, 2), (3, 3);
CREATE TABLE plain_p (id int PRIMARY KEY);
CREATE TABLE lp (id int PRIMARY KEY);
INSERT INTO lp VALUES (1), (2), (3);
CREATE TABLE pc (id int PRIMARY KEY);
INSERT INTO pc VALUES (1), (2);
CREATE TABLE gx (id int PRIMARY KEY, n int, s int GENERATED ALWAYS AS (n * 2) STORED);
INSERT INTO gx (id, n) VALUES (1, 1), (2, 2), (3, 3);
SELECT rowbranch.enable('lg');
SELECT rowbranch.enable('it');
SELECT rowbranch.enable('lp');
SELECT rowbranch.enable('gx');
\o
\c
SELECT count(*) FROM rowbranch.enabled;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f');
SELECT rowbranch.create_branch('g');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
DELETE FROM it WHERE id IN (1, 3);
UPDATE it SET n = 20 WHERE id = 2;
DELETE FROM lp WHERE id = 3;
\o
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM it WHERE id IN (2, 3);
INSERT INTO lg VALUES (3);
INSERT INTO lp VALUES (4);
\o
\c
SET rowbranch.branch = 'main';
ALTER TABLE it ADD COLUMN d int DEFAULT 7 UNIQUE;
\c
SET rowbranch.branch = 'main';
ALTER TABLE it ADD COLUMN d int UNIQUE NULLS NOT DISTINCT;
\c
SET rowbranch.branch = 'main';
ALTER TABLE it ADD COLUMN r int DEFAULT 3 REFERENCES lg;
\c
SELECT string_agg(attname, ',' ORDER BY attnum) FROM pg_attribute WHERE attrelid = 'it'::regclass AND attnum > 0;
\c
ALTER TABLE it ADD COLUMN d int UNIQUE;
\c
SET rowbranch.branch = 'f';
SELECT id, d IS NULL FROM it;
\c
ALTER TABLE it ADD COLUMN r int DEFAULT 2 REFERENCES lg;
\c
SET rowbranch.branch = 'f';
SELECT id, r FROM it;
\c
SELECT conname FROM pg_constraint WHERE conrelid = 'it'::regclass AND conname <> 'it_pkey';
SELECT name FROM rowbranch.foreign_keys;
\c
SET client_min_messages = warning;
ALTER TABLE it ADD COLUMN IF NOT EXISTS d int UNIQUE;
ALTER TABLE it ADD COLUMN IF NOT EXISTS r int DEFAULT 9 REFERENCES lg;
SELECT count(*) FROM pg_constraint WHERE conrelid = 'it'::regclass AND conname <> 'it_pkey';
SELECT count(*) FROM rowbranch.foreign_keys;
\c
SET rowbranch.branch = 'main';
ALTER TABLE it ADD COLUMN c int UNIQUE DEFERRABLE;
SELECT deferral FROM rowbranch.index_names WHERE user_name = 'it_c_key';
SELECT count(*) FROM pg_constraint WHERE conname = 'it_c_key';
ALTER TABLE it DROP COLUMN c;
SELECT count(*) FROM pg_constraint WHERE conname = 'it_c_key';
\c
SET rowbranch.branch = 'main';
ALTER TABLE it ADD COLUMN c int UNIQUE NOT ENFORCED;
\c
SET rowbranch.branch = 'main';
ALTER TABLE it ADD COLUMN c int REFERENCES lg NOT ENFORCED;
\c
SET rowbranch.branch = 'f';
BEGIN;
ALTER TABLE it ADD COLUMN c int REFERENCES lg ON UPDATE SET NULL;
UPDATE it SET c = 1 WHERE id = 2;
UPDATE lg SET id = 10 WHERE id = 1;
SELECT id, c IS NULL FROM it;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
ALTER TABLE gx ADD FOREIGN KEY (s) REFERENCES lg ON UPDATE SET NULL;
\c
SET rowbranch.branch = 'main';
ALTER TABLE it ADD COLUMN c int DEFAULT 5 REFERENCES plain_p;
\c
SET rowbranch.branch = 'f';
BEGIN;
ALTER TABLE it ADD COLUMN c int REFERENCES plain_p;
INSERT INTO it (id, n, c) VALUES (99, 9, 7);
ROLLBACK;
\c rb_column_kinds rb_column_kinds_other
SET rowbranch.branch = 'main';
ALTER TABLE it ADD COLUMN c int UNIQUE;
\c
SET rowbranch.branch = 'main';
ALTER TABLE it ADD COLUMN c int GENERATED ALWAYS AS (n) STORED;
\c rb_column_kinds :"boot"
ALTER TABLE it ADD COLUMN a int REFERENCES lg, ADD COLUMN b text UNIQUE, ADD COLUMN g int GENERATED ALWAYS AS (n + 1) STORED;
\c
SET rowbranch.branch = 'f';
INSERT INTO it (id, n, a, b) VALUES (5, 5, 1, 'x') RETURNING id, g;
\c
SET rowbranch.branch = 'f';
INSERT INTO it (id, n, a) VALUES (6, 6, 9);
\c
SET rowbranch.branch = 'f';
INSERT INTO it (id, n, b) VALUES (6, 6, 'x');
\c
INSERT INTO it (id, n, b) VALUES (6, 6, 'x') RETURNING b;
\c
SET rowbranch.branch = 'f';
UPDATE it SET g = 1 WHERE id = 5;
\c
SELECT string_agg((pk ->> 'id') || ':' || op, ',' ORDER BY pk ->> 'id') FROM rowbranch.diff('f') WHERE tbl = 'it'::regclass;
\c
SELECT old_row ->> 'g', new_row ->> 'g' FROM rowbranch.diff('f') WHERE pk ->> 'id' = '2';
\c
ALTER TABLE it ADD COLUMN m int CONSTRAINT it_m_check CHECK (m > 0) CHECK (m < 10), ADD COLUMN w int CHECK (w > n), ADD COLUMN z int CHECK (true);
\c
SELECT string_agg(c.conname, ' ' ORDER BY c.conname) FROM pg_constraint c JOIN rowbranch.enabled e ON c.conrelid = e.data_rel WHERE e.user_rel = 'it'::regclass AND c.contype = 'c';
\c
SET rowbranch.branch = 'main';
ALTER TABLE it ADD COLUMN u int CHECK (u > 0) CONSTRAINT it_u_check CHECK (u < 10);
\c
SET rowbranch.branch = 'f';
INSERT INTO it (id, n, m) VALUES (7, 7, 0);
\c
SET rowbranch.branch = 'f';
ALTER TABLE it DROP CONSTRAINT it_m_check1;
INSERT INTO it (id, n, m) VALUES (7, 7, 50) RETURNING m;
\c
CREATE TABLE it_copy (LIKE it INCLUDING CONSTRAINTS);
\c
SELECT string_agg(conname, ' ' ORDER BY conname) FROM pg_constraint WHERE conrelid = 'it_copy'::regclass AND contype = 'c';
\c
SET rowbranch.branch = 'main';
ALTER TABLE pc ADD COLUMN p int DEFAULT 3 REFERENCES lp;
\c
SET rowbranch.branch = 'main';
ALTER TABLE pc ADD COLUMN p int REFERENCES lp DEFERRABLE;
\c
SET rowbranch.branch = 'main';
ALTER TABLE pc ADD COLUMN p int REFERENCES lp ON DELETE CASCADE;
\c
SELECT string_agg(attname, ',' ORDER BY attnum) FROM pg_attribute WHERE attrelid = 'pc'::regclass AND attnum > 0;
\c
ALTER TABLE pc ADD COLUMN p int DEFAULT 1 REFERENCES lp, ADD COLUMN p2 int REFERENCES lp (id);
SELECT string_agg(name, ' ' ORDER BY name) FROM rowbranch.foreign_keys WHERE child = 'pc'::regclass;
\c
SET rowbranch.branch = 'f';
DELETE FROM lp WHERE id = 1;
\c
SET rowbranch.branch = 'main';
UPDATE pc SET p2 = 4 WHERE id = 1;
\c
UPDATE pc SET p2 = 2 WHERE id = 1 RETURNING p2;
\c
SET client_min_messages = warning;
ALTER TABLE pc ADD COLUMN IF NOT EXISTS p int REFERENCES lp;
SELECT count(*) FROM rowbranch.foreign_keys WHERE child = 'pc'::regclass;
\c
ALTER TABLE pc DROP CONSTRAINT pc_p_fkey;
\c
SET rowbranch.branch = 'f';
DELETE FROM lp WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'g';
UPDATE gx SET n = 20 WHERE id = 2;
\o
\c
ALTER TABLE gx ADD COLUMN v int GENERATED ALWAYS AS (n * 3) VIRTUAL, ADD COLUMN w int GENERATED ALWAYS AS (n + 1);
\c
SET rowbranch.branch = 'g';
SELECT string_agg(id || ':' || v || ':' || w, ' ' ORDER BY id) FROM gx;
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE gx SET n = 10 WHERE id = 1;
\o
\c
SELECT string_agg((pk ->> 'id') || ':' || op || ':' || coalesce(old_row ->> 'v', '-') || '/' || coalesce(old_row ->> 's', '-') || '>' || coalesce(new_row ->> 'v', '-') || '/' || coalesce(new_row ->> 's', '-'), ',' ORDER BY pk ->> 'id') FROM rowbranch.diff('g') WHERE tbl = 'gx'::regclass;
\c
SET rowbranch.branch = 'g';
UPDATE gx SET v = 1 WHERE id = 3;
\c
SET rowbranch.branch = 'g';
INSERT INTO gx (id, n, v) VALUES (4, 4, DEFAULT) RETURNING v, w;
\c
ALTER TABLE gx ALTER COLUMN v SET EXPRESSION AS (n * 4);
ALTER TABLE gx ALTER COLUMN s SET EXPRESSION AS (n + 1000);
\c
SET rowbranch.branch = 'g';
SELECT string_agg(id || ':' || v || ':' || s, ' ' ORDER BY id) FROM gx;
\c
SELECT string_agg(id || ':' || v || ':' || s, ' ' ORDER BY id) FROM gx;
\c
SELECT string_agg((pk ->> 'id') || ':' || op || ':' || coalesce(old_row ->> 'v', '-') || '/' || coalesce(old_row ->> 's', '-') || '>' || coalesce(new_row ->> 'v', '-') || '/' || coalesce(new_row ->> 's', '-'), ',' ORDER BY pk ->> 'id') FROM rowbranch.diff('g') WHERE tbl = 'gx'::regclass;
\c
BEGIN;
ALTER TABLE gx ADD CONSTRAINT gx_v CHECK (v < 100), ALTER COLUMN v SET EXPRESSION AS (n + y), ADD COLUMN y int DEFAULT 1;
SELECT string_agg(id || ':' || v, ' ' ORDER BY id) FROM gx;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
ALTER TABLE gx ALTER COLUMN v DROP EXPRESSION;
\c
SET rowbranch.branch = 'main';
ALTER TABLE gx ALTER COLUMN n SET EXPRESSION AS (1);
\c rb_column_kinds rb_column_kinds_other
SET rowbranch.branch = 'main';
ALTER TABLE gx ALTER COLUMN s DROP EXPRESSION;
\c rb_column_kinds :"boot"
ALTER TABLE gx ALTER COLUMN s DROP EXPRESSION;
\c
SET rowbranch.branch = 'g';
UPDATE gx SET s = 7 WHERE id = 3 RETURNING s;
INSERT INTO gx (id, n) VALUES (5, 5) RETURNING s IS NULL;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.merge('g');
\o
\c
SELECT string_agg(id || ':' || n || ':' || coalesce(s::text, '-') || ':' || v, ' ' ORDER BY id) FROM gx;
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_column_kinds;
DROP OWNED BY rb_column_kinds_other;
DROP ROLE rb_column_kinds_other;
