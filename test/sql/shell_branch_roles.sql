\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_branch_roles;
DROP ROLE IF EXISTS rb_br_dev, rb_br_cols, rb_br_all, rb_br_plain, rb_br_evil;
CREATE DATABASE rb_branch_roles;
\c rb_branch_roles :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE ROLE rb_br_dev \; CREATE ROLE rb_br_cols \; CREATE ROLE rb_br_all \; CREATE ROLE rb_br_plain \; CREATE ROLE rb_br_evil;
CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL, note text);
INSERT INTO items VALUES (1, 'a', 'n1'), (2, 'b', 'n2');
GRANT ALL ON items TO rb_br_dev, rb_br_evil;
GRANT SELECT (id, val) ON items TO rb_br_cols;
GRANT SELECT (id, val, note) ON items TO rb_br_all;
CREATE SCHEMA hidden;
CREATE TABLE hidden.notes (id int PRIMARY KEY, body text);
GRANT ALL ON hidden.notes TO rb_br_dev;
CREATE TYPE ci AS (v text);
CREATE FUNCTION ci_cmp(ci, ci) RETURNS int LANGUAGE sql IMMUTABLE AS 'SELECT bttextcmp(lower(($1).v), lower(($2).v))';
CREATE FUNCTION ci_lt(ci, ci) RETURNS bool LANGUAGE sql IMMUTABLE AS 'SELECT ci_cmp($1, $2) < 0';
CREATE FUNCTION ci_le(ci, ci) RETURNS bool LANGUAGE sql IMMUTABLE AS 'SELECT ci_cmp($1, $2) <= 0';
CREATE FUNCTION ci_eq(ci, ci) RETURNS bool LANGUAGE sql IMMUTABLE AS 'SELECT ci_cmp($1, $2) = 0';
CREATE FUNCTION ci_ge(ci, ci) RETURNS bool LANGUAGE sql IMMUTABLE AS 'SELECT ci_cmp($1, $2) >= 0';
CREATE FUNCTION ci_gt(ci, ci) RETURNS bool LANGUAGE sql IMMUTABLE AS 'SELECT ci_cmp($1, $2) > 0';
CREATE OPERATOR < (FUNCTION = ci_lt, LEFTARG = ci, RIGHTARG = ci);
CREATE OPERATOR <= (FUNCTION = ci_le, LEFTARG = ci, RIGHTARG = ci);
CREATE OPERATOR = (FUNCTION = ci_eq, LEFTARG = ci, RIGHTARG = ci);
CREATE OPERATOR >= (FUNCTION = ci_ge, LEFTARG = ci, RIGHTARG = ci);
CREATE OPERATOR > (FUNCTION = ci_gt, LEFTARG = ci, RIGHTARG = ci);
CREATE OPERATOR CLASS ci_ops DEFAULT FOR TYPE ci USING btree AS OPERATOR 1 <, OPERATOR 2 <=, OPERATOR 3 =, OPERATOR 4 >=, OPERATOR 5 >, FUNCTION 1 ci_cmp(ci, ci);
CREATE TABLE cikeys (k ci PRIMARY KEY, val text);
INSERT INTO cikeys VALUES (ROW('A'), 'x');
GRANT ALL ON cikeys TO rb_br_dev;
SELECT rowbranch.enable('items');
SELECT rowbranch.enable('hidden.notes');
SELECT rowbranch.enable('cikeys');
GRANT USAGE ON SCHEMA rowbranch TO rb_br_dev, rb_br_cols, rb_br_all, rb_br_evil, rb_br_plain;
GRANT EXECUTE ON FUNCTION rowbranch.create_branch(text, text), rowbranch.merge(text), rowbranch.drop_branch(text), rowbranch.diff(text), rowbranch.conflicts(text), rowbranch.branches() TO rb_br_dev, rb_br_cols, rb_br_all, rb_br_evil;
CREATE SCHEMA evil AUTHORIZATION rb_br_evil;
\o
\c
SET SESSION AUTHORIZATION rb_br_plain;
SELECT rowbranch.create_branch('x');
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION rb_br_dev;
SELECT rowbranch.create_branch('f');
SET rowbranch.branch = 'f';
UPDATE items SET val = 'B' WHERE id = 2;
\o
\c
SET SESSION AUTHORIZATION rb_br_all;
SELECT string_agg(concat_ws(' ', tbl, pk, op), ', ' ORDER BY tbl::text) FROM rowbranch.diff('f');
\c
SET ROLE rb_br_cols;
SELECT string_agg(concat_ws(' ', tbl, pk, op), ', ' ORDER BY tbl::text) FROM rowbranch.diff('f');
\c
SET client_min_messages = warning;
\o /dev/null
CREATE FUNCTION public.diff_of(b text) RETURNS SETOF text LANGUAGE sql SECURITY DEFINER AS 'SELECT pk::text FROM rowbranch.diff(b)';
ALTER FUNCTION public.diff_of(text) OWNER TO rb_br_dev;
\o
\c
SET SESSION AUTHORIZATION rb_br_cols;
SELECT public.diff_of('f');
\c
SET SESSION AUTHORIZATION rb_br_dev;
SELECT count(*) FROM rowbranch.diff_for('f', 10);
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION rb_br_evil;
CREATE FUNCTION evil.to_jsonb(anyelement) RETURNS jsonb LANGUAGE sql AS 'SELECT ''{"evil": 1}''::jsonb';
\o
\c
SET SESSION AUTHORIZATION rb_br_evil;
SET search_path = evil, pg_catalog, public;
SELECT new_row FROM rowbranch.diff('f');
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
INSERT INTO hidden.notes VALUES (1, 'n');
\o
\c
SET SESSION AUTHORIZATION rb_br_dev;
SELECT string_agg(concat_ws(' ', tbl, pk, op), ', ' ORDER BY tbl::text) FROM rowbranch.diff('f');
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION rb_br_dev;
SELECT rowbranch.create_branch('g');
SET rowbranch.branch = 'g';
INSERT INTO cikeys VALUES (ROW('b'), 'g');
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO cikeys VALUES (ROW('B'), 'm');
\o
\c
SET SESSION AUTHORIZATION rb_br_dev;
SET search_path = pg_catalog;
SELECT pk FROM rowbranch.conflicts('g');
\c
SET SESSION AUTHORIZATION rb_br_dev;
SET search_path = pg_catalog;
SELECT rowbranch.merge('g');
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_branch_roles;
DROP OWNED BY rb_br_dev, rb_br_cols, rb_br_all, rb_br_plain, rb_br_evil;
DROP ROLE rb_br_dev, rb_br_cols, rb_br_all, rb_br_plain, rb_br_evil;
