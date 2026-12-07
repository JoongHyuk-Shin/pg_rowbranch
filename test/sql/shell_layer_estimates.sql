\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_layer_estimates;
CREATE DATABASE rb_layer_estimates;
\c rb_layer_estimates :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL) WITH (autovacuum_enabled = false);
INSERT INTO items SELECT g, 'v' || g FROM generate_series(1, 1000) g;
SELECT rowbranch.enable('items');
SELECT rowbranch.create_branch('f');
SET rowbranch.branch = 'f';
UPDATE items SET val = 'F' WHERE id <= 300;
CREATE FUNCTION estimated(query text) RETURNS bigint LANGUAGE plpgsql AS $$ DECLARE plan json; BEGIN EXECUTE 'EXPLAIN (FORMAT JSON) ' || query INTO plan; RETURN (plan->0->'Plan'->>'Plan Rows')::bigint; END $$;
\o
\c
SELECT data_rel::text AS data, regexp_replace(data_rel::text, '_[0-9]+$', '_N') AS data_rel FROM rowbranch.enabled WHERE user_rel = 'items'::regclass \gset
\echo :data_rel
\c
SET rowbranch.branch = 'main';
SELECT estimated($q$SELECT * FROM items$q$);
\c
SET rowbranch.branch = 'main';
SELECT estimated(format('SELECT * FROM %s WHERE NOT rb_dead', :'data'));
\c
SET client_min_messages = warning;
\o /dev/null
ANALYZE items;
CREATE TABLE copy WITH (autovacuum_enabled = false) AS SELECT * FROM :data;
ANALYZE copy;
\o
\c
SET rowbranch.branch = 'main';
SELECT estimated($q$SELECT * FROM items$q$);
\c
SET rowbranch.branch = 'main';
SELECT estimated($q$SELECT * FROM copy WHERE rb_branch = (SELECT 1) AND NOT rb_dead$q$);
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_layer_estimates;
