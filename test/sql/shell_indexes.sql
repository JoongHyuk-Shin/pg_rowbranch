\set VERBOSITY sqlstate
\set SHOW_CONTEXT never
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_index;
DROP ROLE IF EXISTS rb_index_maker;
DROP ROLE IF EXISTS rb_index_keeper;
DROP ROLE IF EXISTS rb_index_other;
CREATE DATABASE rb_index;
CREATE ROLE rb_index_maker LOGIN;
CREATE ROLE rb_index_keeper LOGIN;
CREATE ROLE rb_index_other LOGIN;
\c rb_index :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE SCHEMA kept AUTHORIZATION rb_index_keeper;
CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL, code text);
INSERT INTO items SELECT g, 'v' || g, 'c' || g FROM generate_series(1, 50) g;
CREATE TABLE kept.t (id int PRIMARY KEY, code text);
INSERT INTO kept.t VALUES (1, 'a'), (2, 'b');
ALTER TABLE kept.t OWNER TO rb_index_maker;
GRANT USAGE ON SCHEMA kept TO rb_index_maker, rb_index_other;
SELECT rowbranch.enable('items');
SELECT rowbranch.enable('kept.t');
\o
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
CREATE TABLE cival (id int PRIMARY KEY, c ci);
INSERT INTO cival VALUES (1, ROW('A')), (2, ROW('B'));
SELECT rowbranch.enable('cival');
SELECT rowbranch.create_branch('f');
SELECT rowbranch.create_branch('h');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE items SET val = 'on-f', code = 'cf' WHERE id = 5;
UPDATE kept.t SET code = 'fa' WHERE id = 1;
\o
\c
CREATE UNIQUE INDEX CONCURRENTLY items_c ON items (val);
\c
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (900, 'v7', 'c900');
\c
DROP INDEX items_c;
\c
SELECT coalesce(string_agg(c.relname, ',' ORDER BY c.relname), '') FROM pg_index i JOIN pg_class c ON c.oid = i.indexrelid
                   JOIN rowbranch.enabled e ON e.data_rel = i.indrelid WHERE e.user_rel = 'items'::regclass;
\c
SET rowbranch.branch = 'main';
CREATE INDEX items_s ON items (rb_seq);
\c
CREATE DOMAIN lowtext AS text CHECK (VALUE = lower(VALUE));
CREATE UNIQUE INDEX items_e ON items ((lower(val)::lowtext));
\c
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (901, 'V7', 'c901');
\c
DROP INDEX items_e;
\c
SELECT coalesce(string_agg(c.relname, ',' ORDER BY c.relname), '') FROM pg_index i JOIN pg_class c ON c.oid = i.indexrelid
                   JOIN rowbranch.enabled e ON e.data_rel = i.indrelid WHERE e.user_rel = 'items'::regclass;
\c rb_index rb_index_maker
SET rowbranch.branch = 'main';
CREATE INDEX CONCURRENTLY t_c ON kept.t (code);
\c
SET rowbranch.branch = 'main';
CREATE UNIQUE INDEX t_u ON kept.t (code);
\c
SET rowbranch.branch = 'main';
CREATE INDEX t_i ON kept.t (code);
\c
SET rowbranch.branch = 'main';
ALTER TABLE kept.t ADD CONSTRAINT t_code_key UNIQUE (code);
\c rb_index :"boot"
SELECT coalesce(string_agg(c.relname, ',' ORDER BY c.relname), '') FROM pg_index i JOIN pg_class c ON c.oid = i.indexrelid
                   JOIN rowbranch.enabled e ON e.data_rel = i.indrelid WHERE e.user_rel = 'kept.t'::regclass;
\c
GRANT CREATE ON SCHEMA kept TO rb_index_maker;
\c rb_index rb_index_maker
CREATE INDEX CONCURRENTLY t_c ON kept.t (code);
\c rb_index :"boot"
SET rowbranch.branch = 'f';
SET enable_seqscan = off;
CREATE FUNCTION pg_temp.uses_t_c(statement text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  line text;
BEGIN
  FOR line IN EXECUTE 'EXPLAIN (COSTS OFF) ' || statement LOOP
    IF line ~ 'Index (Only )?Scan (using|on) t_c\M' THEN
      RETURN 'used';
    END IF;
  END LOOP;
  RETURN '';
END
$f$;
SELECT pg_temp.uses_t_c($rb$SELECT id FROM kept.t WHERE code = 'fa'$rb$) AS used;
\c rb_index rb_index_maker
DROP INDEX CONCURRENTLY kept.t_c;
\c rb_index :"boot"
REVOKE CREATE ON SCHEMA kept FROM rb_index_maker;
\c
SELECT coalesce(string_agg(c.relname, ',' ORDER BY c.relname), '') FROM pg_index i JOIN pg_class c ON c.oid = i.indexrelid
                   JOIN rowbranch.enabled e ON e.data_rel = i.indrelid WHERE e.user_rel = 'kept.t'::regclass;
\c
SET rowbranch.branch = 'main';
CREATE INDEX CONCURRENTLY branch_list ON items ((1 / (id - 5)));
\c
DROP INDEX branch_list;
\c
SELECT coalesce(string_agg(c.relname, ',' ORDER BY c.relname), '') FROM pg_index i JOIN pg_class c ON c.oid = i.indexrelid
                   JOIN rowbranch.enabled e ON e.data_rel = i.indrelid WHERE e.user_rel = 'items'::regclass;
\c
CREATE INDEX items_p ON items (val) WHERE code IS NOT NULL;
CREATE INDEX items_e ON items (upper(val));
\c
SET rowbranch.branch = 'f';
SET enable_seqscan = off;
SELECT id FROM items WHERE val = 'on-f' AND code IS NOT NULL;
SELECT id FROM items WHERE upper(val) = 'ON-F';
\c
CREATE INDEX ON items (val, code);
CREATE UNIQUE INDEX ON items (code);
\c
SELECT coalesce(string_agg(c.relname, ',' ORDER BY c.relname), '') FROM pg_index i JOIN pg_class c ON c.oid = i.indexrelid
                   JOIN rowbranch.enabled e ON e.data_rel = i.indrelid WHERE e.user_rel = 'items'::regclass;
\c
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (100, 'x', 'c7');
\c
DROP INDEX items_val_code_idx, items_code_key;
\c
SELECT coalesce(string_agg(c.relname, ',' ORDER BY c.relname), '') FROM pg_index i JOIN pg_class c ON c.oid = i.indexrelid
                   JOIN rowbranch.enabled e ON e.data_rel = i.indrelid WHERE e.user_rel = 'items'::regclass;
\c
CREATE UNIQUE INDEX items_inc ON items (code) INCLUDE (val);
\c
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (100, 'x', 'c7');
\c
BEGIN;
DROP INDEX items_inc;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (100, 'x', 'c8');
\c
SET rowbranch.branch = 'f';
PREPARE put(text) AS UPDATE items SET code = $1 WHERE id = 9;
EXECUTE put('c9b');
DROP INDEX items_inc;
EXECUTE put('c1');
SELECT code FROM items WHERE id = 9;
\c
SET rowbranch.branch = 'f';
PREPARE put(text) AS UPDATE items SET code = $1 WHERE id = 10;
EXECUTE put('c10b');
UPDATE items SET code = 'c9' WHERE id = 9;
CREATE UNIQUE INDEX items_code_u ON items (code);
EXECUTE put('c2');
\c
DROP INDEX items_code_u;
\c
SET rowbranch.branch = 'f';
UPDATE items SET code = 'c2' WHERE id = 1;
\c
\set VERBOSITY default
CREATE UNIQUE INDEX items_code_u ON items (code);
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'f';
UPDATE items SET code = 'c1' WHERE id = 1;
UPDATE items SET code = 'same' WHERE id IN (11, 12);
\c
\set VERBOSITY default
CREATE UNIQUE INDEX items_code_u ON items (code);
\set VERBOSITY sqlstate
\c
SELECT coalesce(string_agg(c.relname, ',' ORDER BY c.relname), '') FROM pg_index i JOIN pg_class c ON c.oid = i.indexrelid
                   JOIN rowbranch.enabled e ON e.data_rel = i.indrelid WHERE e.user_rel = 'items'::regclass;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE items SET code = 'c12' WHERE id = 12;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE UNIQUE INDEX items_code_u ON items (code);
\o
\c
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (200, 'x', 'c20') ON CONFLICT (code) DO UPDATE SET val = 'hit';
SELECT id, val FROM items WHERE code = 'c20';
\c
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (201, 'x', 'c21') ON CONFLICT DO NOTHING;
SELECT count(*) FROM items WHERE id = 201;
\c
SET rowbranch.branch = 'f';
UPDATE items SET code = 'm1' WHERE id = 30;
\c
UPDATE items SET code = 'm1' WHERE id = 31;
\c
SET rowbranch.branch = 'main';
SELECT rowbranch.merge('f');
\c
SELECT string_agg(id::text, ',' ORDER BY id) FROM items WHERE code = 'm1';
\c rb_index rb_index_other
SET rowbranch.branch = 'main';
CREATE INDEX t_code ON kept.t (code);
\c rb_index :"boot"
GRANT CREATE ON SCHEMA kept TO rb_index_maker;
\c rb_index rb_index_maker
CREATE UNIQUE INDEX t_code ON kept.t (code);
\c rb_index :"boot"
REVOKE CREATE ON SCHEMA kept FROM rb_index_maker;
\c rb_index rb_index_maker
SET rowbranch.branch = 'f';
INSERT INTO kept.t VALUES (3, 'b');
\c rb_index :"boot"
SELECT relowner::regrole FROM pg_class WHERE relname = 't_code';
\c rb_index rb_index_other
SET rowbranch.branch = 'main';
DROP INDEX kept.t_code;
\c rb_index rb_index_maker
SET rowbranch.branch = 'main';
DROP INDEX t_code;
\c rb_index rb_index_keeper
DROP INDEX kept.t_code;
\c rb_index :"boot"
SET rowbranch.branch = 'f';
INSERT INTO kept.t VALUES (3, 'b');
SELECT count(*) FROM kept.t WHERE code = 'b';
\c
ALTER TABLE items OWNER TO rb_index_maker;
\c rb_index rb_index_maker
DROP INDEX items_p, items_e;
\c rb_index :"boot"
SELECT coalesce(string_agg(c.relname, ',' ORDER BY c.relname), '') FROM pg_index i JOIN pg_class c ON c.oid = i.indexrelid
                   JOIN rowbranch.enabled e ON e.data_rel = i.indrelid WHERE e.user_rel = 'items'::regclass;
\c
SET rowbranch.branch = 'h';
UPDATE cival SET c = ROW('a')::ci WHERE id = 2;
\c
SET rowbranch.branch = 'main';
CREATE UNIQUE INDEX cival_c ON cival (c);
\c
SET rowbranch.branch = 'h';
UPDATE cival SET c = ROW('b')::ci WHERE id = 2;
\c
CREATE UNIQUE INDEX cival_c ON cival (c);
\c
SET rowbranch.branch = 'h';
SET search_path = pg_catalog;
INSERT INTO public.cival VALUES (3, ROW('a'));
\c
SET rowbranch.branch = 'main';
DROP INDEX branch_list_pkey;
\c
DROP INDEX CONCURRENTLY items_code_u;
\c
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (300, 'x', 'c7');
SELECT count(*) FROM items WHERE code = 'c7';
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
DELETE FROM kept.t WHERE id = 3;
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE kept.t SET code = 'a' WHERE id = 2;
SELECT rowbranch.create_branch('a_dup');
UPDATE kept.t SET code = 'b' WHERE id = 2;
\o
\c
\set VERBOSITY default
CREATE UNIQUE INDEX t_code ON kept.t (code);
\set VERBOSITY sqlstate
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE IF EXISTS rb_index_uc;
CREATE DATABASE rb_index_uc;
\c rb_index_uc :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE uc (id int PRIMARY KEY, code text, n int);
INSERT INTO uc SELECT g, 'c' || g, g FROM generate_series(1, 10) g;
CREATE TABLE pc (id int PRIMARY KEY, code text, n int);
INSERT INTO pc SELECT g, 'c' || g, g FROM generate_series(1, 10) g;
CREATE UNIQUE INDEX uc_pre ON uc (n, id);
SELECT rowbranch.enable('uc');
SELECT rowbranch.create_branch('uc_f');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'uc_f';
UPDATE uc SET code = 'c2' WHERE id = 1;
\o
\c
SET rowbranch.branch = 'main';
CREATE UNIQUE INDEX CONCURRENTLY uc_code ON uc (code);
\c
SELECT i.indisvalid FROM pg_index i JOIN pg_class c ON c.oid = i.indexrelid JOIN rowbranch.enabled e ON e.data_rel = i.indrelid
                   WHERE e.user_rel = 'uc'::regclass AND c.relname = 'uc_code';
\c
SET rowbranch.branch = 'uc_f';
UPDATE uc SET code = 'c4' WHERE id = 3;
\c
DROP INDEX uc_code;
\c
SET rowbranch.branch = 'uc_f';
UPDATE uc SET code = 'c4' WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'uc_f';
UPDATE uc SET code = 'c1' WHERE id = 1;
UPDATE uc SET code = 'c3' WHERE id = 3;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'uc_f';
UPDATE uc SET n = 100 WHERE id = 9;
RESET rowbranch.branch;
INSERT INTO uc VALUES (50, 'c50', 50);
SET rowbranch.branch = 'uc_f';
INSERT INTO uc VALUES (51, 'c5', 0);
RESET rowbranch.branch;
CREATE UNIQUE INDEX CONCURRENTLY uc_code ON uc (code);
\o
\c
DROP INDEX uc_code;
\c
SET rowbranch.branch = 'uc_f';
DELETE FROM uc WHERE id = 51;
\c
CREATE UNIQUE INDEX CONCURRENTLY uc_code ON uc (code);
\c
SELECT i.indisvalid FROM pg_index i JOIN pg_class c ON c.oid = i.indexrelid JOIN rowbranch.enabled e ON e.data_rel = i.indrelid
                   WHERE e.user_rel = 'uc'::regclass AND c.relname = 'uc_code';
\c
SET rowbranch.branch = 'uc_f';
INSERT INTO uc VALUES (52, 'c6', 0);
\c
SET rowbranch.branch = 'uc_f';
INSERT INTO uc VALUES (53, 'c7', 0) ON CONFLICT (code) DO UPDATE SET n = -7 RETURNING id, n;
\c
REINDEX INDEX CONCURRENTLY uc_code;
\c
SELECT i.indisvalid FROM pg_index i JOIN pg_class c ON c.oid = i.indexrelid JOIN rowbranch.enabled e ON e.data_rel = i.indrelid
                   WHERE e.user_rel = 'uc'::regclass AND c.relname = 'uc_code';
\c
SET rowbranch.branch = 'uc_f';
INSERT INTO uc VALUES (54, 'c8', 0);
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE other (id int PRIMARY KEY);
CREATE UNIQUE INDEX other_u ON other (id);
CREATE UNIQUE INDEX pc_code ON pc (code);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE INDEX pc_n ON pc (n);
CREATE UNIQUE INDEX pc_nd ON pc (n DESC);
CREATE UNIQUE INDEX pc_lower ON pc (lower(code));
ALTER TABLE pc ADD CONSTRAINT pc_n_key UNIQUE (n);
CREATE TABLE pc_taken ();
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE INDEX uc_n ON uc (n);
CREATE UNIQUE INDEX uc_nd ON uc (n DESC);
CREATE UNIQUE INDEX uc_lower ON uc (lower(code));
ALTER TABLE uc ADD CONSTRAINT uc_n_key UNIQUE (n);
CREATE TABLE uc_taken ();
\o
\c
SET rowbranch.branch = 'main';
ALTER TABLE uc ADD CONSTRAINT k UNIQUE USING INDEX uc_n;
\c
SET rowbranch.branch = 'main';
ALTER TABLE pc ADD CONSTRAINT k UNIQUE USING INDEX pc_n;
\c
SET rowbranch.branch = 'main';
ALTER TABLE uc ADD CONSTRAINT k UNIQUE USING INDEX uc_lower;
\c
SET rowbranch.branch = 'main';
ALTER TABLE pc ADD CONSTRAINT k UNIQUE USING INDEX pc_lower;
\c
SET rowbranch.branch = 'main';
ALTER TABLE uc ADD CONSTRAINT k UNIQUE USING INDEX uc_nd;
\c
SET rowbranch.branch = 'main';
ALTER TABLE pc ADD CONSTRAINT k UNIQUE USING INDEX pc_nd;
\c
SET rowbranch.branch = 'main';
ALTER TABLE uc ADD CONSTRAINT k UNIQUE USING INDEX other_u;
\c
SET rowbranch.branch = 'main';
ALTER TABLE pc ADD CONSTRAINT k UNIQUE USING INDEX other_u;
\c
SET rowbranch.branch = 'main';
ALTER TABLE uc ADD CONSTRAINT k UNIQUE USING INDEX uc_n_key;
\c
SET rowbranch.branch = 'main';
ALTER TABLE pc ADD CONSTRAINT k UNIQUE USING INDEX pc_n_key;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY default
ALTER TABLE uc ADD CONSTRAINT uc_taken UNIQUE USING INDEX uc_code;
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'main';
\set VERBOSITY default
ALTER TABLE pc ADD CONSTRAINT pc_taken UNIQUE USING INDEX pc_code;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
ALTER TABLE uc ADD CONSTRAINT uc_code_key UNIQUE USING INDEX uc_code;
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'uc_f';
INSERT INTO uc VALUES (55, 'c9', 0) ON CONFLICT ON CONSTRAINT uc_code_key DO UPDATE SET n = -9 RETURNING id, n;
\c
SET rowbranch.branch = 'main';
DROP INDEX uc_code_key;
\c
ALTER TABLE uc DROP CONSTRAINT uc_code_key;
\c
SET rowbranch.branch = 'main';
DROP INDEX uc_code_key;
\c
\set VERBOSITY default
ALTER TABLE uc ADD CONSTRAINT uc_pre_key UNIQUE USING INDEX uc_pre;
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'uc_f';
INSERT INTO uc VALUES (2, 'x', 2) ON CONFLICT ON CONSTRAINT uc_pre_key DO UPDATE SET code = 'pre' RETURNING id, code;
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_index;
DROP DATABASE rb_index_uc;
DROP OWNED BY rb_index_maker, rb_index_keeper, rb_index_other;
DROP ROLE rb_index_maker, rb_index_keeper, rb_index_other;
