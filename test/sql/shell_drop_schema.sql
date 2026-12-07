\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_ds;
DROP ROLE IF EXISTS rb_ds_carol;
DROP ROLE IF EXISTS rb_ds_keeper;
DROP ROLE IF EXISTS rb_ds_dave;
CREATE DATABASE rb_ds;
CREATE ROLE rb_ds_carol LOGIN;
CREATE ROLE rb_ds_keeper LOGIN;
CREATE ROLE rb_ds_dave LOGIN;
\c rb_ds :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE SCHEMA s;
CREATE SCHEMA c AUTHORIZATION rb_ds_carol;
CREATE SCHEMA k AUTHORIZATION rb_ds_keeper;
CREATE SCHEMA m AUTHORIZATION rb_ds_keeper;
CREATE TYPE pair AS (a text, b int);
CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL);
INSERT INTO items VALUES (1, 'a');
CREATE TABLE s.things (id int PRIMARY KEY);
CREATE TABLE s.a (id int PRIMARY KEY);
CREATE TABLE s.b (id int PRIMARY KEY, a int REFERENCES s.a (id));
CREATE TABLE s.inside (id int PRIMARY KEY, t int REFERENCES s.things (id));
CREATE TABLE out_child (id int PRIMARY KEY, t int REFERENCES s.things (id));
CREATE TABLE out_plain (id int PRIMARY KEY, t int REFERENCES s.things (id));
INSERT INTO s.things VALUES (1);
INSERT INTO s.a VALUES (1);
INSERT INTO s.b VALUES (1, 1);
INSERT INTO s.inside VALUES (1, 1);
INSERT INTO out_child VALUES (1, 1);
INSERT INTO out_plain VALUES (1, 1);
CREATE TABLE c.own (id int PRIMARY KEY);
ALTER TABLE c.own OWNER TO rb_ds_carol;
INSERT INTO c.own VALUES (1);
CREATE TABLE carols (id int PRIMARY KEY);
ALTER TABLE carols OWNER TO rb_ds_carol;
CREATE TABLE k.t (id int PRIMARY KEY);
ALTER TABLE k.t OWNER TO rb_ds_dave;
INSERT INTO k.t VALUES (1);
CREATE TABLE m.t (id int PRIMARY KEY);
ALTER TABLE m.t OWNER TO rb_ds_dave;
CREATE TABLE shapes (id int PRIMARY KEY, c pair);
INSERT INTO shapes VALUES (1, ROW('x', 1));
SELECT rowbranch.enable(t) FROM unnest(ARRAY['items', 's.things', 's.a', 's.b', 'out_child', 'c.own', 'carols', 'k.t', 'm.t', 'shapes']::regclass[]) t;
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE items SET val = 'f' WHERE id = 1;
INSERT INTO s.things VALUES (2);
INSERT INTO s.b VALUES (2, 1);
INSERT INTO c.own VALUES (2);
INSERT INTO k.t VALUES (2);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE FUNCTION refuse_drop() RETURNS event_trigger LANGUAGE plpgsql AS
  $$ BEGIN IF current_setting('rb_ds.refuse', true) = 'on' THEN RAISE EXCEPTION 'refused'; END IF; END $$;
CREATE EVENT TRIGGER refuse_drop ON sql_drop EXECUTE FUNCTION refuse_drop();
\o
\c
\set VERBOSITY default
BEGIN;
SAVEPOINT a;
SET LOCAL rb_ds.refuse = 'on';
DROP SCHEMA s CASCADE;
ROLLBACK TO a;
CREATE TABLE after_rollback ();
COMMIT;
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id::text, ',' ORDER BY id) FROM s.things;
\c
\set VERBOSITY default
DROP SCHEMA s CASCADE;
\set VERBOSITY sqlstate
\c
SELECT (SELECT count(*) FROM pg_class c WHERE c.relnamespace = 'rowbranch'::regnamespace AND c.relname ~ '^(data|base)_[0-9]+$'
                  AND NOT EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE c.oid IN (e.data_rel, e.base_rel)))
             + (SELECT count(*) FROM pg_proc p WHERE p.pronamespace = 'rowbranch'::regnamespace
                  AND p.proname ~ '^(apply|book|checks|fkeys|push|push_into|put)_[0-9]+$'
                  AND NOT EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE substring(p.proname FROM '[0-9]+$') = substr(e.data_rel::text, 16)))
             + (SELECT count(*) FROM rowbranch.enabled e WHERE NOT EXISTS (SELECT 1 FROM pg_class c WHERE c.oid = e.user_rel))
             + (SELECT count(*) FROM rowbranch.foreign_keys k
                 WHERE NOT EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.data_rel = k.parent))
             + (SELECT count(*) FROM pg_trigger t WHERE t.tgfoid = 'rowbranch.check_plain_child()'::regprocedure
                  AND NOT EXISTS (SELECT 1 FROM rowbranch.foreign_keys k WHERE k.child = t.tgrelid));
\c
SET rowbranch.branch = 'f';
INSERT INTO out_child VALUES (2, 99);
INSERT INTO out_plain VALUES (2, 99);
SELECT count(*) FROM out_child, out_plain;
\c
DROP OWNED BY rb_ds_carol CASCADE;
\c
SELECT to_regclass('c.own'), to_regclass('carols');
\c
SELECT (SELECT count(*) FROM pg_class c WHERE c.relnamespace = 'rowbranch'::regnamespace AND c.relname ~ '^(data|base)_[0-9]+$'
                  AND NOT EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE c.oid IN (e.data_rel, e.base_rel)))
             + (SELECT count(*) FROM pg_proc p WHERE p.pronamespace = 'rowbranch'::regnamespace
                  AND p.proname ~ '^(apply|book|checks|fkeys|push|push_into|put)_[0-9]+$'
                  AND NOT EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE substring(p.proname FROM '[0-9]+$') = substr(e.data_rel::text, 16)))
             + (SELECT count(*) FROM rowbranch.enabled e WHERE NOT EXISTS (SELECT 1 FROM pg_class c WHERE c.oid = e.user_rel))
             + (SELECT count(*) FROM rowbranch.foreign_keys k
                 WHERE NOT EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.data_rel = k.parent))
             + (SELECT count(*) FROM pg_trigger t WHERE t.tgfoid = 'rowbranch.check_plain_child()'::regprocedure
                  AND NOT EXISTS (SELECT 1 FROM rowbranch.foreign_keys k WHERE k.child = t.tgrelid));
\c rb_ds rb_ds_keeper
DROP SCHEMA k CASCADE;
\c rb_ds :"boot"
SELECT to_regclass('k.t');
\c
SELECT (SELECT count(*) FROM pg_class c WHERE c.relnamespace = 'rowbranch'::regnamespace AND c.relname ~ '^(data|base)_[0-9]+$'
                  AND NOT EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE c.oid IN (e.data_rel, e.base_rel)))
             + (SELECT count(*) FROM pg_proc p WHERE p.pronamespace = 'rowbranch'::regnamespace
                  AND p.proname ~ '^(apply|book|checks|fkeys|push|push_into|put)_[0-9]+$'
                  AND NOT EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE substring(p.proname FROM '[0-9]+$') = substr(e.data_rel::text, 16)))
             + (SELECT count(*) FROM rowbranch.enabled e WHERE NOT EXISTS (SELECT 1 FROM pg_class c WHERE c.oid = e.user_rel))
             + (SELECT count(*) FROM rowbranch.foreign_keys k
                 WHERE NOT EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.data_rel = k.parent))
             + (SELECT count(*) FROM pg_trigger t WHERE t.tgfoid = 'rowbranch.check_plain_child()'::regprocedure
                  AND NOT EXISTS (SELECT 1 FROM rowbranch.foreign_keys k WHERE k.child = t.tgrelid));
\c
DROP OWNED BY rb_ds_keeper CASCADE;
\c
SELECT to_regclass('m.t');
\c
SELECT (SELECT count(*) FROM pg_class c WHERE c.relnamespace = 'rowbranch'::regnamespace AND c.relname ~ '^(data|base)_[0-9]+$'
                  AND NOT EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE c.oid IN (e.data_rel, e.base_rel)))
             + (SELECT count(*) FROM pg_proc p WHERE p.pronamespace = 'rowbranch'::regnamespace
                  AND p.proname ~ '^(apply|book|checks|fkeys|push|push_into|put)_[0-9]+$'
                  AND NOT EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE substring(p.proname FROM '[0-9]+$') = substr(e.data_rel::text, 16)))
             + (SELECT count(*) FROM rowbranch.enabled e WHERE NOT EXISTS (SELECT 1 FROM pg_class c WHERE c.oid = e.user_rel))
             + (SELECT count(*) FROM rowbranch.foreign_keys k
                 WHERE NOT EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.data_rel = k.parent))
             + (SELECT count(*) FROM pg_trigger t WHERE t.tgfoid = 'rowbranch.check_plain_child()'::regprocedure
                  AND NOT EXISTS (SELECT 1 FROM rowbranch.foreign_keys k WHERE k.child = t.tgrelid));
\c
SELECT string_agg(concat_ws(' ', tbl, pk, op), ' | ' ORDER BY tbl::text, pk::text) FROM rowbranch.diff('f');
\c
SELECT rowbranch.merge('f');
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
INSERT INTO shapes VALUES (2, ROW('y', 2));
CREATE FUNCTION rows_in(rel regclass) RETURNS bigint LANGUAGE plpgsql AS
        $$ DECLARE n bigint; BEGIN EXECUTE format('SELECT count(*) FROM %s', rel) INTO n; RETURN n; END $$;
\o
\c
\set VERBOSITY terse
DROP TYPE pair CASCADE;
\set VERBOSITY sqlstate
\c
SELECT rows_in(e.data_rel) FROM rowbranch.enabled e WHERE NOT EXISTS (SELECT 1 FROM pg_class c WHERE c.oid = e.user_rel);
\c
\set VERBOSITY terse
DROP EXTENSION pg_rowbranch CASCADE;
\set VERBOSITY sqlstate
\c :"testdb" :"boot"
DROP DATABASE rb_ds;
DROP ROLE rb_ds_carol;
DROP ROLE rb_ds_keeper;
DROP ROLE rb_ds_dave;
\c :"testdb" :"boot"
SET client_min_messages = warning;
