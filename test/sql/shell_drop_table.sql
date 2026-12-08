\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_drop;
DROP ROLE IF EXISTS rb_drop_keeper;
DROP ROLE IF EXISTS rb_drop_maker;
CREATE DATABASE rb_drop;
CREATE ROLE rb_drop_keeper LOGIN;
CREATE ROLE rb_drop_maker LOGIN;
\c rb_drop :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE SCHEMA kept AUTHORIZATION rb_drop_keeper;
CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL);
INSERT INTO items VALUES (1, 'a');
CREATE TABLE a_parent (id int PRIMARY KEY);
CREATE TABLE a_child (id int PRIMARY KEY, p int REFERENCES a_parent (id));
CREATE TABLE b_parent (id int PRIMARY KEY);
CREATE TABLE b_child (id int PRIMARY KEY, p int REFERENCES b_parent (id));
CREATE TABLE c_parent (id int PRIMARY KEY);
CREATE TABLE c_child (id int PRIMARY KEY, p int REFERENCES c_parent (id));
CREATE TABLE c_plain (id int PRIMARY KEY, c int REFERENCES c_child (id));
INSERT INTO a_parent VALUES (1);
INSERT INTO a_child VALUES (1, 1);
INSERT INTO b_parent VALUES (1);
INSERT INTO b_child VALUES (1, 1);
INSERT INTO c_parent VALUES (1);
INSERT INTO c_child VALUES (1, 1);
INSERT INTO c_plain VALUES (1, 1);
CREATE TABLE kept.t (id int PRIMARY KEY);
ALTER TABLE kept.t OWNER TO rb_drop_maker;
SELECT rowbranch.enable(t) FROM unnest(ARRAY['items', 'a_parent', 'a_child', 'b_parent', 'c_parent', 'c_child', 'kept.t']::regclass[]) t;
SELECT rowbranch.create_branch('f');
\o
\c
SET rowbranch.branch = 'main';
DROP VIEW items;
\c
SET rowbranch.branch = 'main';
DROP VIEW IF EXISTS items;
\c
SET rowbranch.branch = 'main';
DROP TABLE a_parent;
\c
SET rowbranch.branch = 'main';
DROP TABLE b_parent;
\c
SET rowbranch.branch = 'main';
DROP TABLE c_child;
\c
SET rowbranch.branch = 'f';
SELECT (SELECT count(*) FROM a_child) + (SELECT count(*) FROM b_parent) + (SELECT count(*) FROM c_child);
\c
\set VERBOSITY default
DROP TABLE a_parent CASCADE;
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'f';
INSERT INTO a_child VALUES (2, 99);
SELECT count(*) FROM a_child;
\c
\set VERBOSITY default
DROP TABLE b_parent CASCADE;
\set VERBOSITY sqlstate
\c
INSERT INTO b_child VALUES (2, 99);
SELECT count(*) FROM b_child;
\c
DROP TABLE c_child, c_plain;
\c
SET rowbranch.branch = 'f';
DELETE FROM c_parent WHERE id = 1;
INSERT INTO c_parent VALUES (2);
SELECT string_agg(id::text, ',') FROM c_parent;
\c rb_drop rb_drop_keeper
DROP TABLE kept.t;
\c rb_drop :"boot"
SELECT to_regclass('kept.t');
\c
DROP TABLE items, a_child;
\c
SET rowbranch.branch = 'f';
SELECT * FROM a_child;
\c
SELECT string_agg(user_rel::text, ',' ORDER BY user_rel::text) FROM rowbranch.enabled;
\c
SELECT (SELECT count(*) FROM pg_class c WHERE c.relnamespace = 'rowbranch'::regnamespace AND c.relname ~ '^(data|base)_[0-9]+$'
                  AND NOT EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE c.oid IN (e.data_rel, e.base_rel)))
             + (SELECT count(*) FROM pg_proc p WHERE p.pronamespace = 'rowbranch'::regnamespace
                  AND p.proname ~ '^(apply|book|fkeys|push|push_into|put)_[0-9]+$'
                  AND NOT EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE substring(p.proname FROM '[0-9]+$') = substr(e.data_rel::text, 16)))
             + (SELECT count(*) FROM rowbranch.foreign_keys k
                 WHERE NOT EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.data_rel = k.parent))
             + (SELECT count(*) FROM pg_trigger t WHERE t.tgfoid = 'rowbranch.check_plain_child()'::regprocedure
                  AND NOT EXISTS (SELECT 1 FROM rowbranch.foreign_keys k WHERE k.child = t.tgrelid));
\c
SELECT string_agg(concat_ws(' ', tbl, pk, op), ' | ' ORDER BY pk::text) FROM rowbranch.diff('f');
\c
SELECT rowbranch.merge('f');
\c
SELECT string_agg(id::text, ',') FROM c_parent;
\c :"testdb" :"boot"
DROP DATABASE rb_drop;
DROP ROLE rb_drop_keeper;
DROP ROLE rb_drop_maker;
\c :"testdb" :"boot"
SET client_min_messages = warning;
