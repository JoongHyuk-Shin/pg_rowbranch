\set VERBOSITY sqlstate
\set SHOW_CONTEXT never
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_typed;
CREATE DATABASE rb_typed;
\c rb_typed :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TYPE shop_item AS (id int, code int, note text);
CREATE TABLE shop OF shop_item (PRIMARY KEY (id), code WITH OPTIONS UNIQUE);
INSERT INTO shop VALUES (1, 10, 'a'), (2, 20, 'b');
\o
\c
SET rowbranch.branch = 'main';
SELECT rowbranch.enable('shop');
\c
\set VERBOSITY default
SELECT rowbranch.enable('shop');
\set VERBOSITY sqlstate
\c
SELECT c.relkind, c.reloftype::regtype, (SELECT count(*) FROM rowbranch.enabled WHERE user_rel = c.oid),
                (SELECT string_agg(a.attname, ',' ORDER BY a.attnum) FROM pg_attribute a WHERE a.attrelid = c.oid AND a.attnum > 0)
           FROM pg_class c WHERE c.oid = 'shop'::regclass;
SELECT * FROM shop ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE shop NOT OF;
SELECT rowbranch.enable('shop');
SELECT rowbranch.create_branch('f');
\o
\c
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (3, 30, 'f');
UPDATE shop SET note = 'F' WHERE id = 1;
\c
SELECT rowbranch.merge('f');
SELECT * FROM shop ORDER BY id;
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_typed;
