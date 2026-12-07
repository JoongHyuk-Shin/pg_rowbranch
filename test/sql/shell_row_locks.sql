\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_row_locks;
DROP ROLE IF EXISTS rb_locker;
CREATE DATABASE rb_row_locks;
\c rb_row_locks :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL);
INSERT INTO items SELECT g, 'v' || g FROM generate_series(1, 6) g;
SELECT rowbranch.enable('items');
SELECT rowbranch.create_branch('f');
SELECT rowbranch.create_branch('g');
SET rowbranch.branch = 'f';
UPDATE items SET val = 'own' || id WHERE id IN (3, 6);
RESET rowbranch.branch;
UPDATE items SET val = 'main4' WHERE id = 4;
\o
\c
SET rowbranch.branch = 'f';
SELECT val FROM items WHERE id = 4 FOR UPDATE;
\c
SELECT string_agg(pk ->> 'id' || ':' || op, ' ' ORDER BY pk ->> 'id') FROM rowbranch.diff('f');
\c
SELECT count(*) FROM rowbranch.conflicts('f');
\c
SELECT rowbranch.merge('f');
\c
SET rowbranch.branch = 'main';
SELECT string_agg(id || '=' || val, ' ' ORDER BY id) FROM items;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'g';
UPDATE items SET val = 'g2' WHERE id = 2;
\o
\c
\o /dev/null
SELECT data_rel::oid AS data_oid FROM rowbranch.enabled WHERE user_rel = 'items'::regclass \gset
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE ROLE rb_locker;
GRANT SELECT (id), UPDATE (val) ON items TO rb_locker;
GRANT USAGE ON SCHEMA rowbranch TO rb_locker;
\o
\c
SET rowbranch.branch = 'g';
SET SESSION AUTHORIZATION rb_locker;
SELECT r.id || ':' || coalesce(r.val, 'null') FROM rowbranch.lock_row(ROW(5, 'forged')::items, :data_oid, 4, 0) r;
\c
SET rowbranch.branch = 'g';
SELECT string_agg(id || '=' || val, ' ' ORDER BY id) FROM items;
\c
SET rowbranch.branch = 'g';
REVOKE UPDATE (val) ON items FROM rb_locker;
SET SESSION AUTHORIZATION rb_locker;
SELECT rowbranch.lock_row(ROW(1, NULL)::items, :data_oid, 4, 0);
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE other (k int);
INSERT INTO other VALUES (2), (5);
GRANT SELECT ON other TO rb_locker;
GRANT UPDATE (val) ON items TO rb_locker;
SELECT rowbranch.create_branch('h');
\o
\c
SET rowbranch.branch = 'h';
SET SESSION AUTHORIZATION rb_locker;
SELECT s.id FROM (SELECT id FROM items WHERE id = 6 FOR UPDATE) s;
\c
SET rowbranch.branch = 'h';
SET SESSION AUTHORIZATION rb_locker;
SELECT s.val FROM (SELECT val FROM items WHERE id = 6 FOR UPDATE) s;
\c
SET rowbranch.branch = 'h';
SELECT string_agg(o.k || ':' || (SELECT val FROM items i WHERE i.id = o.k FOR UPDATE), ' ' ORDER BY o.k) FROM other o;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'h';
UPDATE items SET val = 'h2' WHERE id = 2;
\o
\c
SET rowbranch.branch = 'h';
BEGIN;
WITH n AS (SELECT id FROM items WHERE id = 1 FOR UPDATE) UPDATE items i SET val = 'q1' FROM n WHERE i.id = n.id RETURNING i.id;
ROLLBACK;
\c
SET rowbranch.branch = 'h';
CREATE FUNCTION pg_temp.plan_head(statement text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  line text;
BEGIN
  FOR line IN EXECUTE 'EXPLAIN (COSTS OFF) ' || statement LOOP
    RETURN array_to_string((string_to_array(line, ' '))[1:3], ' ');
  END LOOP;
  RETURN '';
END
$f$;
SELECT pg_temp.plan_head($rb$WITH n AS (SELECT id FROM items WHERE id = 1 FOR UPDATE) UPDATE items i SET val = 'q1' FROM n WHERE i.id = n.id RETURNING i.id$rb$) = 'Insert on data_' || :'data_oid' AS on_data;
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_row_locks;
DROP OWNED BY rb_locker;
DROP ROLE rb_locker;
