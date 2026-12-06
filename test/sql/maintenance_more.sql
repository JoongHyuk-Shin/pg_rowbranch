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
CREATE TABLE things (id int PRIMARY KEY, val text NOT NULL, grp int, n int);
COMMENT ON TABLE things IS 'made before';
COMMENT ON COLUMN things.val IS 'a value';
CREATE INDEX things_n ON things (n);
INSERT INTO things SELECT k, 'v' || k % 10, k % 100, k % 100 FROM generate_series(1, 5000) k;
GRANT SELECT ON things TO bob;
CREATE TABLE things_p (id int PRIMARY KEY, val text NOT NULL, grp int, n int);
COMMENT ON TABLE things_p IS 'made before';
COMMENT ON COLUMN things_p.val IS 'a value';
CREATE INDEX things_p_n ON things_p (n);
INSERT INTO things_p SELECT k, 'v' || k % 10, k % 100, k % 100 FROM generate_series(1, 5000) k;
GRANT SELECT ON things_p TO bob;
SELECT rowbranch.enable('things');
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
SELECT coalesce(obj_description('things_p'::regclass, 'pg_class'), '-'), coalesce(col_description('things_p'::regclass, 2), '-');
\c
SET client_min_messages = warning;
SELECT coalesce(obj_description('things'::regclass, 'pg_class'), '-'), coalesce(col_description('things'::regclass, 2), '-');
\c
SET client_min_messages = warning;
REINDEX TABLE things_p;
\c
SET client_min_messages = warning;
REINDEX TABLE things;
\c
SET client_min_messages = warning;
REINDEX INDEX things_p_n;
\c
SET client_min_messages = warning;
REINDEX INDEX things_n;
\c
SET client_min_messages = warning;
REINDEX INDEX things_p_pkey;
\c
SET client_min_messages = warning;
REINDEX INDEX things_pkey;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
REINDEX TABLE things_p;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
REINDEX TABLE things;
\c
SET client_min_messages = warning;
CLUSTER things_p USING things_p_n;
\c
SET client_min_messages = warning;
CLUSTER things USING things_n;
\c
SET client_min_messages = warning;
CLUSTER things_p;
\c
SET client_min_messages = warning;
CLUSTER things;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
CLUSTER things_p USING things_p_pkey;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
CLUSTER things USING things_pkey;
\c
SET client_min_messages = warning;
CREATE STATISTICS things_p_stat (dependencies) ON grp, n FROM things_p;
\c
SET client_min_messages = warning;
CREATE STATISTICS things_stat (dependencies) ON grp, n FROM things;
\c
SET client_min_messages = warning;
CREATE STATISTICS things_p_stat (dependencies) ON grp, n FROM things_p;
\c
SET client_min_messages = warning;
CREATE STATISTICS things_stat (dependencies) ON grp, n FROM things;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
CREATE STATISTICS things_p_bob ON grp, n FROM things_p;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
CREATE STATISTICS things_bob ON grp, n FROM things;
\c
SET client_min_messages = warning;
ANALYZE things_p;
\c
SET client_min_messages = warning;
ANALYZE things;
\c
SET client_min_messages = warning;
SELECT plan_rows($$SELECT * FROM things_p WHERE grp = 7 AND n = 7$$) >= 20;
\c
SET client_min_messages = warning;
SELECT plan_rows($$SELECT * FROM things WHERE grp = 7 AND n = 7$$) >= 20;
\c
SET client_min_messages = warning;
SELECT count(*) FROM pg_index WHERE indisclustered;
\c
SET client_min_messages = warning;
ALTER TABLE things_p SET (fillfactor = 70);
\c
SET client_min_messages = warning;
ALTER TABLE things SET (fillfactor = 70);
\c
SET client_min_messages = warning;
ALTER TABLE things_p SET (autovacuum_enabled = false);
\c
SET client_min_messages = warning;
ALTER TABLE things SET (autovacuum_enabled = false);
\c
SET client_min_messages = warning;
ALTER TABLE things_p RESET (fillfactor);
\c
SET client_min_messages = warning;
ALTER TABLE things RESET (fillfactor);
\c
SET client_min_messages = warning;
ALTER TABLE things_p SET (no_such_parameter = 1);
\c
SET client_min_messages = warning;
ALTER TABLE things SET (no_such_parameter = 1);
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
ALTER TABLE things_p SET (fillfactor = 50);
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
ALTER TABLE things SET (fillfactor = 50);
\c
SET client_min_messages = warning;
ALTER TABLE things_p ALTER COLUMN val SET STATISTICS 50;
\c
SET client_min_messages = warning;
ALTER TABLE things ALTER COLUMN val SET STATISTICS 50;
\c
SET client_min_messages = warning;
ALTER INDEX things_p_n RENAME TO things_p_n2;
\c
SET client_min_messages = warning;
ALTER INDEX things_n RENAME TO things_n2;
\c
SET client_min_messages = warning;
DROP INDEX things_p_n;
\c
SET client_min_messages = warning;
DROP INDEX things_n;
\c
SET client_min_messages = warning;
CREATE INDEX things_p_n ON things_p (n);
\c
SET client_min_messages = warning;
CREATE INDEX things_n ON things (n);
\c
SET client_min_messages = warning;
DROP INDEX things_p_n2;
\c
SET client_min_messages = warning;
DROP INDEX things_n2;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
ALTER INDEX things_p_n RENAME TO things_p_bob;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
ALTER INDEX things_n RENAME TO things_bob;
\c
SET client_min_messages = warning;
ALTER INDEX things_p_pkey RENAME TO things_p_pk;
\c
SET client_min_messages = warning;
ALTER INDEX things_pkey RENAME TO things_pk;
\c
SET client_min_messages = warning;
INSERT INTO things_p VALUES (1, 'dup', 0, 0) ON CONFLICT ON CONSTRAINT things_p_pk DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO things VALUES (1, 'dup', 0, 0) ON CONFLICT ON CONSTRAINT things_pk DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO things_p VALUES (1, 'dup', 0, 0) ON CONFLICT ON CONSTRAINT things_p_pkey DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO things VALUES (1, 'dup', 0, 0) ON CONFLICT ON CONSTRAINT things_pkey DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
REINDEX INDEX things_p_pk;
\c
SET client_min_messages = warning;
REINDEX INDEX things_pk;
\c
SET client_min_messages = warning;
DROP STATISTICS things_p_stat;
\c
SET client_min_messages = warning;
DROP STATISTICS things_stat;
\c
SET client_min_messages = warning;
DROP STATISTICS things_p_stat;
\c
SET client_min_messages = warning;
DROP STATISTICS things_stat;
\c
SET client_min_messages = warning;
SELECT count(*), sum(id), min(val), max(val) FROM things_p;
\c
SET client_min_messages = warning;
SELECT count(*), sum(id), min(val), max(val) FROM things;
\c
SET client_min_messages = warning;
SELECT count(*) FROM pg_class WHERE reloptions @> ARRAY['autovacuum_enabled=false'];
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT count(*) FROM things;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO things VALUES (6000, 'f', 1, 1) RETURNING id;
\c
SET client_min_messages = warning;
DROP TABLE things_p, things;
DROP FUNCTION plan_rows(text);
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP OWNED BY bob;
DROP ROLE bob;
