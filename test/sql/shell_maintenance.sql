\set SHOW_CONTEXT never
SELECT current_database() AS testdb, current_user AS boot \gset
SET client_min_messages = warning;
DROP DATABASE IF EXISTS rb_maintenance;
DROP ROLE IF EXISTS dave;
DROP ROLE IF EXISTS alice;
DROP ROLE IF EXISTS bob;
DROP ROLE IF EXISTS dbo;
CREATE ROLE alice;
CREATE ROLE bob;
CREATE ROLE dave IN ROLE alice;
CREATE ROLE dbo;
CREATE DATABASE rb_maintenance OWNER dbo;
\c rb_maintenance :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL, n int);
INSERT INTO items SELECT k, 'common', k FROM generate_series(1, 2000) k;
ALTER TABLE items OWNER TO alice;
CREATE TABLE items_p (id int PRIMARY KEY, val text NOT NULL, n int);
INSERT INTO items_p SELECT k, 'common', k FROM generate_series(1, 2000) k;
ALTER TABLE items_p OWNER TO alice;
SELECT rowbranch.enable('items');
SELECT rowbranch.create_branch('f');
GRANT SELECT ON items, items_p TO bob;
\o
\c
SELECT string_agg(format('%s=%s', regexp_replace(relname, '_[0-9]+$', ''), analyze_count), ' ' ORDER BY relname) AS analyze_count
  FROM pg_stat_all_tables WHERE schemaname = 'rowbranch' AND relname ~ '^(data|base)_';
\c
ANALYZE items_p;
SELECT pg_stat_force_next_flush() AS flushed \gset
\c
ANALYZE items;
SELECT pg_stat_force_next_flush() AS flushed \gset
\c
ANALYZE items_p;
SELECT pg_stat_force_next_flush() AS flushed \gset
\c
SET rowbranch.branch = 'f';
ANALYZE items;
SELECT pg_stat_force_next_flush() AS flushed \gset
\c
SELECT string_agg(format('%s=%s', regexp_replace(relname, '_[0-9]+$', ''), analyze_count), ' ' ORDER BY relname) AS analyze_count
  FROM pg_stat_all_tables WHERE schemaname = 'rowbranch' AND relname ~ '^(data|base)_';
\c
VACUUM items_p;
SELECT pg_stat_force_next_flush() AS flushed \gset
\c
VACUUM items;
SELECT pg_stat_force_next_flush() AS flushed \gset
\c
VACUUM items_p;
SELECT pg_stat_force_next_flush() AS flushed \gset
\c
SET rowbranch.branch = 'f';
VACUUM items;
SELECT pg_stat_force_next_flush() AS flushed \gset
\c
SELECT string_agg(format('%s=%s', regexp_replace(relname, '_[0-9]+$', ''), vacuum_count), ' ' ORDER BY relname) AS vacuum_count
  FROM pg_stat_all_tables WHERE schemaname = 'rowbranch' AND relname ~ '^(data|base)_';
\c
ANALYZE public.items_p (val, n);
\c
ANALYZE public.items (val, n);
\c
ANALYZE public.items_p (val, n);
\c
SET rowbranch.branch = 'f';
ANALYZE public.items (val, n);
\c
VACUUM (ANALYZE, SKIP_LOCKED) items_p, pg_class;
\c
VACUUM (ANALYZE, SKIP_LOCKED) items, pg_class;
\c
VACUUM (ANALYZE, SKIP_LOCKED) items_p, pg_class;
\c
SET rowbranch.branch = 'f';
VACUUM (ANALYZE, SKIP_LOCKED) items, pg_class;
\c
BEGIN; \; ANALYZE items_p (val); \; COMMIT;
\c
BEGIN; \; ANALYZE items (val); \; COMMIT;
\c
BEGIN; \; ANALYZE items_p (val); \; COMMIT;
\c
SET rowbranch.branch = 'f';
BEGIN; \; ANALYZE items (val); \; COMMIT;
\c
BEGIN; \; VACUUM items_p; \; COMMIT;
\c
BEGIN; \; VACUUM items; \; COMMIT;
\c
BEGIN; \; VACUUM items_p; \; COMMIT;
\c
SET rowbranch.branch = 'f';
BEGIN; \; VACUUM items; \; COMMIT;
\c
ANALYZE items_p (nope);
\c
ANALYZE items (nope);
\c
ANALYZE items_p (nope);
\c
SET rowbranch.branch = 'f';
ANALYZE items (nope);
\c
ANALYZE items_p (rb_branch);
\c
ANALYZE items (rb_branch);
\c
ANALYZE items_p (rb_branch);
\c
SET rowbranch.branch = 'f';
ANALYZE items (rb_branch);
\c
ANALYZE items_p (val, n, val);
\c
ANALYZE items (val, n, val);
\c
ANALYZE items_p (val, n, val);
\c
SET rowbranch.branch = 'f';
ANALYZE items (val, n, val);
\c
VACUUM items_p (val);
\c
VACUUM items (val);
\c
VACUUM items_p (val);
\c
SET rowbranch.branch = 'f';
VACUUM items (val);
\c
VACUUM items_p (nope);
\c
VACUUM items (nope);
\c
VACUUM items_p (nope);
\c
SET rowbranch.branch = 'f';
VACUUM items (nope);
\c
VACUUM (ANALYZE false) items_p (val);
\c
VACUUM (ANALYZE false) items (val);
\c
VACUUM (ANALYZE false) items_p (val);
\c
SET rowbranch.branch = 'f';
VACUUM (ANALYZE false) items (val);
\c
VACUUM (ANALYZE) items_p (nope);
\c
VACUUM (ANALYZE) items (nope);
\c
VACUUM (ANALYZE) items_p (nope);
\c
SET rowbranch.branch = 'f';
VACUUM (ANALYZE) items (nope);
\c
SET ROLE alice;
ANALYZE items_p;
\c
SET ROLE alice;
ANALYZE items;
\c
SET ROLE alice;
ANALYZE items_p;
\c
SET rowbranch.branch = 'f';
SET ROLE alice;
ANALYZE items;
\c
SET ROLE alice;
VACUUM (ANALYZE) items_p (val);
\c
SET ROLE alice;
VACUUM (ANALYZE) items (val);
\c
SET ROLE alice;
VACUUM (ANALYZE) items_p (val);
\c
SET rowbranch.branch = 'f';
SET ROLE alice;
VACUUM (ANALYZE) items (val);
\c
SET ROLE dave;
VACUUM items_p;
\c
SET ROLE dave;
VACUUM items;
\c
SET ROLE dave;
VACUUM items_p;
\c
SET rowbranch.branch = 'f';
SET ROLE dave;
VACUUM items;
\c
SET ROLE dbo;
ANALYZE items_p;
\c
SET ROLE dbo;
ANALYZE items;
\c
SET ROLE dbo;
ANALYZE items_p;
\c
SET rowbranch.branch = 'f';
SET ROLE dbo;
ANALYZE items;
\c
SET ROLE bob;
ANALYZE items_p;
\c
SET ROLE bob;
ANALYZE items;
\c
SET ROLE bob;
ANALYZE items_p;
\c
SET rowbranch.branch = 'f';
SET ROLE bob;
ANALYZE items;
\c
SET ROLE bob;
VACUUM items_p;
\c
SET ROLE bob;
VACUUM items;
\c
SET ROLE bob;
VACUUM items_p;
\c
SET rowbranch.branch = 'f';
SET ROLE bob;
VACUUM items;
\c
SET ROLE bob;
VACUUM (ANALYZE) items_p;
\c
SET ROLE bob;
VACUUM (ANALYZE) items;
\c
SET ROLE bob;
VACUUM (ANALYZE) items_p;
\c
SET rowbranch.branch = 'f';
SET ROLE bob;
VACUUM (ANALYZE) items;
\c
SELECT count(*) AS val_statistics FROM pg_stats WHERE schemaname = 'rowbranch' AND tablename ~ '^data_' AND attname = 'val';
\c
SET ROLE alice;
COMMENT ON TABLE items_p IS 'the items'; \; SELECT obj_description('items_p'::regclass, 'pg_class');
\c
SET ROLE alice;
COMMENT ON TABLE items IS 'the items'; \; SELECT obj_description('items'::regclass, 'pg_class');
\c
SET ROLE alice;
COMMENT ON TABLE items_p IS 'the items'; \; SELECT obj_description('items_p'::regclass, 'pg_class');
\c
SET rowbranch.branch = 'f';
SET ROLE alice;
COMMENT ON TABLE items IS 'the items'; \; SELECT obj_description('items'::regclass, 'pg_class');
\c
ALTER TABLE items_p ALTER COLUMN n TYPE bigint; \; SELECT obj_description('items_p'::regclass, 'pg_class');
\c
ALTER TABLE items ALTER COLUMN n TYPE bigint; \; SELECT obj_description('items'::regclass, 'pg_class');
\c
ALTER TABLE items_p ALTER COLUMN n TYPE bigint; \; SELECT obj_description('items_p'::regclass, 'pg_class');
\c
SET rowbranch.branch = 'f';
ALTER TABLE items ALTER COLUMN n TYPE bigint; \; SELECT obj_description('items'::regclass, 'pg_class');
\c
SET ROLE bob;
COMMENT ON TABLE items_p IS 'mine';
\c
SET ROLE bob;
COMMENT ON TABLE items IS 'mine';
\c
SET ROLE bob;
COMMENT ON TABLE items_p IS 'mine';
\c
SET rowbranch.branch = 'f';
SET ROLE bob;
COMMENT ON TABLE items IS 'mine';
\c
SET ROLE bob;
SELECT obj_description('items_p'::regclass, 'pg_class');
\c
SET ROLE bob;
SELECT obj_description('items'::regclass, 'pg_class');
\c
SET ROLE bob;
SELECT obj_description('items_p'::regclass, 'pg_class');
\c
SET rowbranch.branch = 'f';
SET ROLE bob;
SELECT obj_description('items'::regclass, 'pg_class');
\c
SET ROLE dave;
COMMENT ON TABLE items_p IS NULL; \; SELECT coalesce(obj_description('items_p'::regclass, 'pg_class'), '-');
\c
SET ROLE dave;
COMMENT ON TABLE items IS NULL; \; SELECT coalesce(obj_description('items'::regclass, 'pg_class'), '-');
\c
SET ROLE dave;
COMMENT ON TABLE items_p IS NULL; \; SELECT coalesce(obj_description('items_p'::regclass, 'pg_class'), '-');
\c
SET rowbranch.branch = 'f';
SET ROLE dave;
COMMENT ON TABLE items IS NULL; \; SELECT coalesce(obj_description('items'::regclass, 'pg_class'), '-');
\c
COMMENT ON TABLE items_p IS 'again'; \; COMMENT ON COLUMN items_p.val IS 'a value'; \; SELECT obj_description('items_p'::regclass, 'pg_class'), col_description('items_p'::regclass, 2);
\c
COMMENT ON TABLE items IS 'again'; \; COMMENT ON COLUMN items.val IS 'a value'; \; SELECT obj_description('items'::regclass, 'pg_class'), col_description('items'::regclass, 2);
\c
COMMENT ON TABLE items_p IS 'again'; \; COMMENT ON COLUMN items_p.val IS 'a value'; \; SELECT obj_description('items_p'::regclass, 'pg_class'), col_description('items_p'::regclass, 2);
\c
SET rowbranch.branch = 'f';
COMMENT ON TABLE items IS 'again'; \; COMMENT ON COLUMN items.val IS 'a value'; \; SELECT obj_description('items'::regclass, 'pg_class'), col_description('items'::regclass, 2);
\c
COMMENT ON TABLE items_p_nope IS 'x';
\c
COMMENT ON TABLE items_nope IS 'x';
\c
COMMENT ON TABLE items_p_nope IS 'x';
\c
SET rowbranch.branch = 'f';
COMMENT ON TABLE items_nope IS 'x';
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_maintenance;
DROP ROLE dave;
DROP ROLE alice;
DROP ROLE bob;
DROP ROLE dbo;
