\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_owner_casts;
DROP ROLE IF EXISTS rb_oca_texter;
CREATE DATABASE rb_owner_casts;
CREATE ROLE rb_oca_texter LOGIN;
\c rb_owner_casts :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE SEQUENCE cast_calls;
GRANT ALL ON cast_calls TO PUBLIC;
GRANT CREATE ON SCHEMA public TO rb_oca_texter;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION rb_oca_texter;
CREATE TYPE mark AS ENUM ('10', '20', '30', '999');
CREATE FUNCTION mark_text(m mark) RETURNS text LANGUAGE plpgsql AS $$ BEGIN PERFORM nextval('public.cast_calls'); RETURN textin(enum_out(m)); END $$;
CREATE CAST (mark AS text) WITH FUNCTION mark_text(mark);
CREATE TABLE marked (id int PRIMARY KEY, m mark, note text);
CREATE TABLE unique_marks (id int PRIMARY KEY, m mark UNIQUE);
CREATE TABLE excluded_marks (id int PRIMARY KEY, m mark, EXCLUDE USING hash (m WITH =));
CREATE TABLE ref_marks (id int PRIMARY KEY, m mark REFERENCES unique_marks (m));
INSERT INTO marked VALUES (1, '10', 'a'), (2, '20', 'b');
INSERT INTO unique_marks VALUES (1, '10');
INSERT INTO excluded_marks VALUES (1, '10');
CREATE TABLE based_marks (id int PRIMARY KEY, note text);
INSERT INTO based_marks VALUES (1, 'a'), (2, 'b');
CREATE TABLE late_refs (id int PRIMARY KEY, m mark);
CREATE TABLE typed_marks (id int PRIMARY KEY, t text UNIQUE);
INSERT INTO typed_marks VALUES (1, 'a');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable(t) FROM unnest(ARRAY['marked', 'unique_marks', 'excluded_marks', 'ref_marks', 'based_marks', 'late_refs', 'typed_marks']::regclass[]) t;
SELECT rowbranch.create_branch('f');
DELETE FROM based_marks;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
DELETE FROM based_marks WHERE id = 2;
INSERT INTO late_refs VALUES (1, '30');
INSERT INTO typed_marks VALUES (2, 'b');
\o
\c
SELECT count(*) FROM rowbranch.enabled;
\c
SELECT '10'::mark::text;
\c
SELECT 'the cast ran' FROM cast_calls WHERE is_called;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT setval('cast_calls', 1, false);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
INSERT INTO marked VALUES (1001, '999', 'f1'), (1002, '999', 'f2');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT 'the cast ran' FROM cast_calls WHERE is_called;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT setval('cast_calls', 1, false);
\o
\c
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_oca_texter;
CREATE UNIQUE INDEX marked_m ON marked (m);
\c
SELECT 'the cast ran' FROM cast_calls WHERE is_called;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT setval('cast_calls', 1, false);
\o
\c
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_oca_texter;
ALTER TABLE marked ADD CONSTRAINT marked_m_key UNIQUE (m);
\c
SELECT 'the cast ran' FROM cast_calls WHERE is_called;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT setval('cast_calls', 1, false);
\o
\c
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_oca_texter;
ALTER TABLE marked ADD COLUMN n mark DEFAULT '10' UNIQUE;
\c
SELECT 'the cast ran' FROM cast_calls WHERE is_called;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT setval('cast_calls', 1, false);
\o
\c
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_oca_texter;
ALTER TABLE typed_marks ALTER COLUMN t TYPE mark USING '10'::mark;
\c
SELECT 'the cast ran' FROM cast_calls WHERE is_called;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT setval('cast_calls', 1, false);
\o
\c
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_oca_texter;
ALTER TABLE late_refs ADD FOREIGN KEY (m) REFERENCES unique_marks (m);
\c
SELECT 'the cast ran' FROM cast_calls WHERE is_called;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT setval('cast_calls', 1, false);
\o
\c
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_oca_texter;
ALTER TABLE based_marks ADD COLUMN n mark DEFAULT '10' UNIQUE;
\c
SELECT 'the cast ran' FROM cast_calls WHERE is_called;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT setval('cast_calls', 1, false);
\o
\c
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_oca_texter;
INSERT INTO unique_marks VALUES (2, '10');
\c
SELECT 'the cast ran' FROM cast_calls WHERE is_called;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT setval('cast_calls', 1, false);
\o
\c
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_oca_texter;
INSERT INTO excluded_marks VALUES (2, '10');
\c
SELECT 'the cast ran' FROM cast_calls WHERE is_called;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT setval('cast_calls', 1, false);
\o
\c
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_oca_texter;
INSERT INTO ref_marks VALUES (1, '30');
\c
SELECT 'the cast ran' FROM cast_calls WHERE is_called;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT setval('cast_calls', 1, false);
\o
\c
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_oca_texter;
INSERT INTO ref_marks VALUES (2, '10');
DELETE FROM unique_marks WHERE id = 1;
\c
SELECT 'the cast ran' FROM cast_calls WHERE is_called;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT setval('cast_calls', 1, false);
\o
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_owner_casts;
DROP OWNED BY rb_oca_texter;
DROP ROLE rb_oca_texter;
