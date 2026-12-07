\set VERBOSITY sqlstate
\c
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE ROLE alice;
CREATE ROLE bob;
CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL, n int) \;
CREATE UNIQUE INDEX items_lower_u ON items ((lower(val))) \;
CREATE INDEX items_n ON items (n) \;
INSERT INTO items SELECT k, 'v' || k, k FROM generate_series(1, 20) k \;
ALTER TABLE items OWNER TO alice;
CREATE TABLE items_p (id int PRIMARY KEY, val text NOT NULL, n int) \;
CREATE UNIQUE INDEX items_p_lower_u ON items_p ((lower(val))) \;
CREATE INDEX items_p_n ON items_p (n) \;
INSERT INTO items_p SELECT k, 'v' || k, k FROM generate_series(1, 20) k \;
ALTER TABLE items_p OWNER TO alice;
SELECT rowbranch.enable('items');
SELECT rowbranch.create_branch('f');
\o
\c
SET rowbranch.branch = 'main';
SET ROLE alice;
COMMENT ON INDEX items_p_lower_u IS 'lower of items_p';
\c
SET rowbranch.branch = 'f';
SET ROLE alice;
COMMENT ON INDEX items_lower_u IS 'lower of items';
\c
SET rowbranch.branch = 'main';
SET ROLE alice;
ALTER INDEX public.items_p_lower_u SET (fillfactor = 70);
\c
SET rowbranch.branch = 'main';
SET ROLE alice;
ALTER INDEX public.items_lower_u SET (fillfactor = 70);
\c
SET rowbranch.branch = 'main';
SET ROLE alice;
ALTER INDEX items_p_lower_u ALTER COLUMN 1 SET STATISTICS 50;
\c
SET rowbranch.branch = 'f';
SET ROLE alice;
ALTER INDEX items_lower_u ALTER COLUMN 1 SET STATISTICS 50;
\c
SET rowbranch.branch = 'main';
SET ROLE alice;
SELECT c.reloptions, a.attname, a.attstattarget FROM pg_class c
  JOIN pg_description d ON d.objoid = c.oid AND d.classoid = 'pg_class'::regclass AND d.objsubid = 0
  LEFT JOIN pg_attribute a ON a.attrelid = c.oid AND a.attstattarget IS NOT NULL WHERE d.description = 'lower of items_p';
\c
SET rowbranch.branch = 'f';
SET ROLE alice;
SELECT c.reloptions, a.attname, a.attstattarget FROM pg_class c
  JOIN pg_description d ON d.objoid = c.oid AND d.classoid = 'pg_class'::regclass AND d.objsubid = 0
  LEFT JOIN pg_attribute a ON a.attrelid = c.oid AND a.attstattarget IS NOT NULL WHERE d.description = 'lower of items';
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
SET ROLE alice;
ALTER INDEX items_p_lower_u ALTER COLUMN 2 SET STATISTICS 50;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f';
SET ROLE alice;
ALTER INDEX items_lower_u ALTER COLUMN 2 SET STATISTICS 50;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
SET ROLE alice;
ALTER INDEX items_p_lower_u ALTER COLUMN rb_branch SET STATISTICS 50;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f';
SET ROLE alice;
ALTER INDEX items_lower_u ALTER COLUMN rb_branch SET STATISTICS 50;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
SET ROLE alice;
ALTER INDEX items_p_lower_u ALTER COLUMN 2 SET STATISTICS -5;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f';
SET ROLE alice;
ALTER INDEX items_lower_u ALTER COLUMN 2 SET STATISTICS -5;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
SET ROLE alice;
ALTER INDEX items_p_pkey ALTER COLUMN 1 SET STATISTICS 50;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f';
SET ROLE alice;
ALTER INDEX items_pkey ALTER COLUMN 1 SET STATISTICS 50;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
SET ROLE alice;
ALTER INDEX items_p_lower_u ALTER COLUMN expr SET (n_distinct = 5);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f';
SET ROLE alice;
ALTER INDEX items_lower_u ALTER COLUMN expr SET (n_distinct = 5);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
SET ROLE alice;
BEGIN READ ONLY \; COMMENT ON INDEX items_p_lower_u IS 'read only';
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f';
SET ROLE alice;
BEGIN READ ONLY \; COMMENT ON INDEX items_lower_u IS 'read only';
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
SET ROLE alice;
BEGIN READ ONLY \; ALTER INDEX items_p_lower_u RESET (fillfactor);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f';
SET ROLE alice;
BEGIN READ ONLY \; ALTER INDEX items_lower_u RESET (fillfactor);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
SET ROLE bob;
COMMENT ON INDEX public.items_p_lower_u IS 'not mine';
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f';
SET ROLE bob;
COMMENT ON INDEX public.items_lower_u IS 'not mine';
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
SET ROLE bob;
ALTER INDEX items_p_lower_u OWNER TO bob;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f';
SET ROLE bob;
ALTER INDEX items_lower_u OWNER TO bob;
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'main';
SET ROLE alice;
SELECT c.reloptions, a.attname, a.attstattarget FROM pg_class c
  JOIN pg_description d ON d.objoid = c.oid AND d.classoid = 'pg_class'::regclass AND d.objsubid = 0
  LEFT JOIN pg_attribute a ON a.attrelid = c.oid AND a.attstattarget IS NOT NULL WHERE d.description = 'lower of items_p';
\c
SET rowbranch.branch = 'f';
SET ROLE alice;
SELECT c.reloptions, a.attname, a.attstattarget FROM pg_class c
  JOIN pg_description d ON d.objoid = c.oid AND d.classoid = 'pg_class'::regclass AND d.objsubid = 0
  LEFT JOIN pg_attribute a ON a.attrelid = c.oid AND a.attstattarget IS NOT NULL WHERE d.description = 'lower of items';
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
DROP INDEX items_p_n;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
SET ROLE alice;
COMMENT ON INDEX items_p_n IS 'dropped meanwhile';
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
DROP INDEX items_n;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
SET ROLE alice;
COMMENT ON INDEX items_n IS 'dropped meanwhile';
\o
\c
SELECT count(*) FROM pg_description WHERE description = 'dropped meanwhile';
\c
\o /dev/null
SET allow_in_place_tablespaces = true;
CREATE TABLESPACE side LOCATION '';
RESET allow_in_place_tablespaces;
GRANT CREATE ON TABLESPACE side TO alice;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE alice;
COMMENT ON INDEX items_p_pkey IS 'key of items_p' \; ALTER INDEX items_p_pkey SET (fillfactor = 80) \;
  ALTER INDEX items_p_pkey SET TABLESPACE side \; ALTER INDEX items_p_lower_u SET TABLESPACE side;
\c
SET rowbranch.branch = 'main';
SET ROLE alice;
COMMENT ON INDEX items_pkey IS 'key of items' \; ALTER INDEX items_pkey SET (fillfactor = 80) \;
  ALTER INDEX items_pkey SET TABLESPACE side \; ALTER INDEX items_lower_u SET TABLESPACE side;
\c
\o /dev/null
SELECT rowbranch.drop_branch('f');
SELECT rowbranch.disable('items');
\o
\c
SET rowbranch.branch = 'main';
SET ROLE alice;
SELECT c.relname, obj_description(c.oid, 'pg_class'), c.reloptions, t.spcname,
  (SELECT string_agg(a.attname || '=' || a.attstattarget, ',') FROM pg_attribute a WHERE a.attrelid = c.oid AND a.attstattarget IS NOT NULL)
  FROM pg_index i JOIN pg_class c ON c.oid = i.indexrelid LEFT JOIN pg_tablespace t ON t.oid = c.reltablespace
  WHERE i.indrelid = 'items_p'::regclass ORDER BY 1;
\c
SET rowbranch.branch = 'main';
SET ROLE alice;
SELECT c.relname, obj_description(c.oid, 'pg_class'), c.reloptions, t.spcname,
  (SELECT string_agg(a.attname || '=' || a.attstattarget, ',') FROM pg_attribute a WHERE a.attrelid = c.oid AND a.attstattarget IS NOT NULL)
  FROM pg_index i JOIN pg_class c ON c.oid = i.indexrelid LEFT JOIN pg_tablespace t ON t.oid = c.reltablespace
  WHERE i.indrelid = 'items'::regclass ORDER BY 1;
\c
SET client_min_messages = warning;
DROP TABLE items, items_p;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP TABLESPACE side;
DROP OWNED BY alice, bob;
DROP ROLE alice, bob;
