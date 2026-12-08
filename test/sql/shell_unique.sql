\set VERBOSITY sqlstate
\set SHOW_CONTEXT never
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_unique;
CREATE DATABASE rb_unique;
\c rb_unique :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE DOMAIN lowtext AS text CHECK (VALUE = lower(VALUE));
CREATE TABLE coerced (id int PRIMARY KEY, v text);
CREATE UNIQUE INDEX ON coerced ((lower(v)::lowtext));
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('coerced');
\o
\c
SELECT count(*) FROM rowbranch.enabled WHERE user_rel = 'coerced'::regclass;
\c
SET client_min_messages = warning;
\o /dev/null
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
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE pairs (id int PRIMARY KEY, a int, b text, UNIQUE (a, b));
INSERT INTO pairs VALUES (1, 1, 'x'), (2, 1, NULL);
CREATE TABLE nnd (id int PRIMARY KEY, v text UNIQUE NULLS NOT DISTINCT);
INSERT INTO nnd VALUES (1, NULL), (2, 'v');
CREATE TABLE idx (id int PRIMARY KEY, v text, w int);
CREATE UNIQUE INDEX idx_v ON idx (v COLLATE "C") INCLUDE (w);
INSERT INTO idx VALUES (1, 'a', 0), (2, 'b', 0);
CREATE TABLE cival (id int PRIMARY KEY, c ci UNIQUE);
INSERT INTO cival VALUES (1, ROW('A'));
CREATE TABLE slots (id int PRIMARY KEY, v text UNIQUE);
INSERT INTO slots SELECT k, 'v' || k FROM generate_series(1, 4) k;
CREATE TABLE stamped (id int PRIMARY KEY, code int UNIQUE, pos int, a int, b int, note text, s int GENERATED ALWAYS AS (a * 2) STORED UNIQUE, UNIQUE (pos) DEFERRABLE);
CREATE UNIQUE INDEX stamped_b ON stamped ((b % 100)) WHERE b > 0;
INSERT INTO stamped (id, code, pos, a, b) SELECT k, k * 10, k, k, k FROM generate_series(1, 6) k;
CREATE FUNCTION stamp() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN IF NEW.note LIKE 'code %' THEN NEW.code := substr(NEW.note, 6); ELSIF NEW.note LIKE 'pos %' THEN NEW.pos := substr(NEW.note, 5); ELSIF NEW.note LIKE 'a %' THEN NEW.a := substr(NEW.note, 3); ELSIF NEW.note LIKE 'b %' THEN NEW.b := substr(NEW.note, 3); END IF; RETURN NEW; END $$;
CREATE TRIGGER stamp BEFORE INSERT OR UPDATE ON stamped FOR EACH ROW EXECUTE FUNCTION stamp();
SELECT rowbranch.enable(t) FROM unnest(ARRAY['pairs', 'nnd', 'idx', 'cival', 'slots', 'stamped']::regclass[]) t;
SELECT rowbranch.create_branch('f');
SELECT rowbranch.create_branch('h');
\o
\c
SELECT count(*) FROM rowbranch.enabled;
\c
SELECT regexp_replace(pg_get_indexdef('rowbranch.idx_v'::regclass), 'data_[0-9]+', 'data_N') AS indexdef;
\c
SET rowbranch.branch = 'f';
INSERT INTO pairs VALUES (3, 1, 'x');
\c
SET rowbranch.branch = 'f';
INSERT INTO pairs VALUES (3, 1, NULL);
SELECT count(*) FROM pairs WHERE b IS NULL;
\c
SET rowbranch.branch = 'h';
INSERT INTO nnd VALUES (3, NULL);
\c
SET rowbranch.branch = 'h';
DELETE FROM nnd WHERE id = 1;
INSERT INTO nnd VALUES (3, NULL);
SELECT id FROM nnd WHERE v IS NULL;
\c
SET rowbranch.branch = 'main';
INSERT INTO nnd VALUES (4, NULL);
\c
SET rowbranch.branch = 'f';
SET search_path = pg_catalog;
INSERT INTO public.cival VALUES (2, ROW('a'));
\c
SET rowbranch.branch = 'f';
UPDATE idx SET w = 1 WHERE id = 1;
INSERT INTO idx VALUES (3, 'b', 0);
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE idx SET v = 'b2' WHERE id = 2;
\o
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || v, ' ' ORDER BY id) FROM idx;
\c
SET rowbranch.branch = 'f';
INSERT INTO idx VALUES (4, 'b', 0);
\c
INSERT INTO idx VALUES (9, 'b', 0);
SELECT id FROM idx WHERE v = 'b';
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE idx SET v = 'z' WHERE id = 1;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('g', 'f');
\o
\c
SET rowbranch.branch = 'g';
INSERT INTO idx VALUES (5, 'a', 0);
SELECT id FROM idx WHERE v = 'a';
\c
SET rowbranch.branch = 'g';
INSERT INTO idx VALUES (6, 'z', 0);
\c
SET rowbranch.branch = 'g';
UPDATE idx SET v = 'b' WHERE id = 5;
\c
SET rowbranch.branch = 'g';
UPDATE idx SET id = 20 WHERE id = 2;
INSERT INTO idx VALUES (7, 'b', 0);
\c
SET rowbranch.branch = 'g';
SELECT string_agg(id || v, ' ' ORDER BY id) FROM idx;
\c
SELECT rowbranch.merge('f');
\c
SELECT string_agg(id || v, ' ' ORDER BY id) FROM idx;
\c
SET rowbranch.branch = 'g';
SELECT string_agg(id || v, ' ' ORDER BY id) FROM idx;
\c
SET rowbranch.branch = 'f';
INSERT INTO idx VALUES (8, 'b', 0);
\c
SET rowbranch.branch = 'g';
INSERT INTO idx VALUES (8, 'a', 0);
\c
SET rowbranch.branch = 'h';
UPDATE stamped SET note = 'code 20' WHERE id = 3;
\c
SET rowbranch.branch = 'h';
UPDATE stamped SET note = 'a 2' WHERE id = 3;
\c
SET rowbranch.branch = 'h';
UPDATE stamped SET note = 'b 102' WHERE id = 3;
\c
SET rowbranch.branch = 'h';
UPDATE stamped SET note = 'pos 2' WHERE id = 3;
\c
SET rowbranch.branch = 'main';
UPDATE stamped SET note = 'pos 2' WHERE id = 3;
\c
\set VERBOSITY default
SET rowbranch.branch = 'h';
BEGIN \; SET CONSTRAINTS ALL DEFERRED \; UPDATE stamped SET note = 'pos 2' WHERE id = 3 \; SELECT pos FROM stamped WHERE id = 3;
COMMIT;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
BEGIN \; SET CONSTRAINTS ALL DEFERRED \; UPDATE stamped SET note = 'pos 2' WHERE id = 3 \; SELECT pos FROM stamped WHERE id = 3;
COMMIT;
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'h';
UPDATE stamped SET note = 'code 30' WHERE id = 3;
UPDATE stamped SET note = 'code 300' WHERE id = 3;
UPDATE stamped SET note = 'code 20' WHERE id = 3;
\c
SET rowbranch.branch = 'h';
UPDATE stamped SET note = CASE id WHEN 5 THEN 'code 20' ELSE 'x' END WHERE id > 3;
\c
SET rowbranch.branch = 'h';
BEGIN;
UPDATE stamped SET pos = NULL WHERE id = 6;
UPDATE stamped SET note = 'pos 1' WHERE id = 6;
\c
SET rowbranch.branch = 'h';
UPDATE stamped SET note = 'code 200', pos = 200 WHERE id = 2;
UPDATE stamped SET note = 'code 20' WHERE id = 4;
UPDATE stamped SET note = 'pos 2' WHERE id = 5;
SELECT string_agg(id || ':' || code || ':' || pos, ' ' ORDER BY id) FROM stamped;
\c
UPDATE stamped SET note = 'pos ' || 7 - id WHERE id IN (3, 4);
SELECT string_agg(id || ':' || pos, ' ' ORDER BY id) FROM stamped;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('p');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'p';
UPDATE slots SET v = v WHERE id IN (1, 2);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('q', 'p');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'q';
UPDATE slots SET v = 'tmp' WHERE id = 1;
UPDATE slots SET v = 'v1' WHERE id = 2;
UPDATE slots SET v = 'v2' WHERE id = 1;
\o
\c
SELECT rowbranch.merge('q');
\c
SET rowbranch.branch = 'p';
SELECT string_agg(id || v, ' ' ORDER BY id) FROM slots;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('r', 'p');
INSERT INTO slots VALUES (20, 'v9');
SELECT rowbranch.merge('p');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'r';
INSERT INTO slots VALUES (30, 'v9');
\o
\c
\set VERBOSITY default
SELECT rowbranch.merge('r');
\set VERBOSITY sqlstate
\c
SELECT count(*) FROM rowbranch.conflicts('r');
\c
SET rowbranch.branch = 'p';
SELECT string_agg(id || v, ' ' ORDER BY id) FROM slots;
\c
SELECT count(*) FROM rowbranch.diff('r');
\c
SET rowbranch.branch = 'r';
UPDATE slots SET v = 'v8' WHERE id = 30;
RESET rowbranch.branch;
SELECT rowbranch.merge('r');
\c
SET rowbranch.branch = 'p';
SELECT string_agg(id || v, ' ' ORDER BY id) FROM slots;
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_unique;
