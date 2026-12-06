\set VERBOSITY sqlstate
CREATE FUNCTION plan_rows(query text) RETURNS float8 LANGUAGE plpgsql AS $f$
DECLARE
  plan json;
BEGIN
  EXECUTE 'EXPLAIN (FORMAT JSON) ' || query INTO plan;
  RETURN (plan -> 0 -> 'Plan' ->> 'Plan Rows')::float8;
END
$f$;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE ROLE bob;
CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL, n int);
GRANT SELECT ON items TO bob;
SELECT rowbranch.enable('items');
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO items SELECT k, 'common', k FROM generate_series(1, 10000) k;
\o
\c
\o /dev/null
ANALYZE items;
\o
\c
\o /dev/null
SET rowbranch.branch = 'f';
ANALYZE items;
\o
\c
\o /dev/null
ANALYZE items (val);
\o
\c
\o /dev/null
SET rowbranch.branch = 'f';
ANALYZE items (val);
\o
\c
\o /dev/null
VACUUM items;
\o
\c
\o /dev/null
SET rowbranch.branch = 'f';
VACUUM items;
\o
\c
\o /dev/null
VACUUM (ANALYZE) items;
\o
\c
\o /dev/null
SET rowbranch.branch = 'f';
VACUUM (ANALYZE) items;
\o
\c
SET client_min_messages = warning;
SELECT coalesce(sum(analyze_count), 0) > 0 FROM pg_stat_all_tables WHERE schemaname = 'rowbranch';
\c
SET client_min_messages = warning;
SELECT coalesce(sum(vacuum_count), 0) > 0 FROM pg_stat_all_tables WHERE schemaname = 'rowbranch';
\c
SET client_min_messages = warning;
SELECT plan_rows($$SELECT * FROM items WHERE val = 'common'$$) BETWEEN 2000 AND 50000;
\c
SET client_min_messages = warning;
\o /dev/null
COMMENT ON TABLE items IS 'the items';
\o
\c
SET client_min_messages = warning;
SELECT coalesce(obj_description('items'::regclass, 'pg_class'), '-');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT coalesce(obj_description('items'::regclass, 'pg_class'), '-');
\c
SET client_min_messages = warning;
\o /dev/null
COMMENT ON TABLE items IS NULL;
\o
\c
SET client_min_messages = warning;
SELECT coalesce(obj_description('items'::regclass, 'pg_class'), '-');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT coalesce(obj_description('items'::regclass, 'pg_class'), '-');
\c
SET client_min_messages = warning;
\o /dev/null
COMMENT ON COLUMN items.val IS 'a value';
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT col_description('items'::regclass, 2);
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION bob;
COMMENT ON TABLE items IS 'mine';
\o
\c
SET client_min_messages = warning;
SELECT count(*), min(val), max(val) FROM items;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT count(*) FROM items;
\c
SET client_min_messages = warning;
DROP TABLE items;
DROP FUNCTION plan_rows(text);
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP OWNED BY bob;
DROP ROLE bob;
