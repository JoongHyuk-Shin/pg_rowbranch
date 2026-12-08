\set VERBOSITY sqlstate
\set SHOW_CONTEXT never
SELECT current_database() AS testdb, current_user AS boot \gset
\c
\o /dev/null
CREATE DATABASE drops;
\o
\c drops :"boot"
\o /dev/null
CREATE EXTENSION pg_rowbranch \;
CREATE ROLE writer \; CREATE ROLE deleter \; CREATE ROLE acct_only \; CREATE ROLE permissive \; CREATE ROLE restricted \;
CREATE ROLE select_hides \; CREATE ROLE no_delete_policy \; CREATE ROLE schemaless \; CREATE ROLE tabowner \; CREATE ROLE definer \; CREATE ROLE bypass BYPASSRLS \;
GRANT CREATE ON SCHEMA public TO tabowner \;
CREATE SCHEMA hidden \;
GRANT USAGE ON SCHEMA rowbranch TO PUBLIC \;
GRANT EXECUTE ON FUNCTION rowbranch.drop_branch(text), rowbranch.create_branch(text, text), rowbranch.branches() TO PUBLIC \;
CREATE TABLE acct (id int PRIMARY KEY, holder text NOT NULL) \;
CREATE TABLE led (id int PRIMARY KEY, holder text NOT NULL) \;
CREATE TABLE hidden.tags (id int PRIMARY KEY) \;
INSERT INTO acct SELECT k, CASE WHEN k % 2 = 0 THEN 'app' ELSE 'other' END FROM generate_series(1, 6) k \;
INSERT INTO led SELECT k, CASE WHEN k % 2 = 0 THEN 'app' ELSE 'other' END FROM generate_series(1, 6) k \;
INSERT INTO hidden.tags VALUES (1) \;
SET ROLE tabowner \;
CREATE TABLE owned (id int PRIMARY KEY, holder text NOT NULL) \;
INSERT INTO owned VALUES (1, 'app') \;
ALTER TABLE owned ENABLE ROW LEVEL SECURITY \;
RESET ROLE \;
SELECT rowbranch.enable('acct') \; SELECT rowbranch.enable('led') \; SELECT rowbranch.enable('hidden.tags') \; SELECT rowbranch.enable('owned') \;
GRANT SELECT, INSERT, UPDATE ON acct, led TO writer \;
GRANT DELETE ON acct, led TO deleter \;
GRANT SELECT, INSERT, UPDATE, DELETE ON acct TO acct_only \;
GRANT SELECT, INSERT, UPDATE, DELETE ON acct, led TO permissive, restricted, select_hides, no_delete_policy \;
GRANT DELETE ON hidden.tags TO schemaless \;
GRANT DELETE ON acct, led TO definer, bypass \;
ALTER TABLE led ENABLE ROW LEVEL SECURITY \;
CREATE POLICY delete_any ON led FOR DELETE TO deleter USING (true) \;
CREATE POLICY app_only ON led TO permissive USING (holder = 'app') \;
CREATE POLICY every ON led TO restricted USING (true) \;
CREATE POLICY not_other ON led AS RESTRICTIVE TO restricted USING (holder = 'app') \;
CREATE POLICY read_app ON led FOR SELECT TO select_hides, no_delete_policy USING (holder = 'app') \;
CREATE POLICY delete_all ON led FOR DELETE TO select_hides USING (true) \;
CREATE FUNCTION public.drop_as_definer(name text) RETURNS void LANGUAGE sql SECURITY DEFINER AS $$ SELECT rowbranch.drop_branch(name) $$ \;
ALTER FUNCTION public.drop_as_definer(text) OWNER TO definer;
\o
\c
\o /dev/null
SELECT rowbranch.create_branch('f', 'main');
\o
\c
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE acct SET holder = 'other' WHERE id = 2 \; DELETE FROM acct WHERE id = 3 \; INSERT INTO acct VALUES (7, 'app') \;
      UPDATE led SET holder = 'app' WHERE id = 4 \; INSERT INTO led VALUES (8, 'app');
\o
\c
SET row_security = on;
BEGIN;
SET ROLE writer;
SELECT rowbranch.drop_branch('f');
ROLLBACK;
\c
SET row_security = on;
BEGIN;
SET ROLE deleter;
SELECT rowbranch.drop_branch('f');
ROLLBACK;
\c
SET row_security = on;
BEGIN;
SET ROLE definer;
SELECT rowbranch.drop_branch('f');
ROLLBACK;
\c
SET row_security = on;
BEGIN;
SET ROLE acct_only;
SELECT rowbranch.drop_branch('f');
ROLLBACK;
\c
SET row_security = on;
BEGIN;
SET ROLE permissive;
SELECT rowbranch.drop_branch('f');
ROLLBACK;
\c
SET row_security = off;
BEGIN;
SET ROLE permissive;
SELECT rowbranch.drop_branch('f');
ROLLBACK;
\c
SET row_security = off;
BEGIN;
SET ROLE bypass;
SELECT rowbranch.drop_branch('f');
ROLLBACK;
\c
SET row_security = on;
BEGIN;
SET ROLE restricted;
SELECT rowbranch.drop_branch('f');
ROLLBACK;
\c
\set VERBOSITY default
SET ROLE writer;
SELECT rowbranch.drop_branch('f');
\set VERBOSITY sqlstate
\c
\o /dev/null
SET rowbranch.branch = 'f';
INSERT INTO led VALUES (9, 'other');
\o
\c
SET row_security = on;
BEGIN;
SET ROLE permissive;
SELECT rowbranch.drop_branch('f');
ROLLBACK;
\c
SET row_security = on;
BEGIN;
SET ROLE restricted;
SELECT rowbranch.drop_branch('f');
ROLLBACK;
\c
SET row_security = on;
BEGIN;
SET ROLE select_hides;
SELECT rowbranch.drop_branch('f');
ROLLBACK;
\c
SET row_security = on;
BEGIN;
SET ROLE no_delete_policy;
SELECT rowbranch.drop_branch('f');
ROLLBACK;
\c
\set VERBOSITY default
SET ROLE permissive;
SELECT rowbranch.drop_branch('f');
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || holder, ' ' ORDER BY id) FROM led;
\c
SELECT string_agg(name, ' ' ORDER BY name) FROM rowbranch.branches();
\c
\o /dev/null
SELECT rowbranch.create_branch('only_acct', 'main');
\o
\c
\o /dev/null
SET rowbranch.branch = 'only_acct';
UPDATE acct SET holder = 'app' WHERE id = 1;
\o
\c
SET row_security = on;
BEGIN;
SET ROLE acct_only;
SELECT rowbranch.drop_branch('only_acct');
ROLLBACK;
\c
SET row_security = on;
BEGIN;
SET ROLE writer;
SELECT rowbranch.drop_branch('only_acct');
ROLLBACK;
\c
\o /dev/null
SELECT rowbranch.create_branch('deleted_led', 'main');
\o
\c
\o /dev/null
SET rowbranch.branch = 'deleted_led';
DELETE FROM led WHERE id = 1;
\o
\c
SET row_security = on;
BEGIN;
SET ROLE permissive;
SELECT rowbranch.drop_branch('deleted_led');
ROLLBACK;
\c
SET row_security = on;
BEGIN;
SET ROLE writer;
SELECT rowbranch.drop_branch('deleted_led');
ROLLBACK;
\c
\o /dev/null
SELECT rowbranch.create_branch('empty', 'main');
\o
\c
SET row_security = on;
BEGIN;
SET ROLE schemaless;
SELECT rowbranch.drop_branch('empty');
ROLLBACK;
\c
\o /dev/null
SELECT rowbranch.create_branch('tagged', 'main');
\o
\c
\o /dev/null
SET rowbranch.branch = 'tagged';
INSERT INTO hidden.tags VALUES (2);
\o
\c
SET row_security = on;
BEGIN;
SET ROLE schemaless;
SELECT rowbranch.drop_branch('tagged');
ROLLBACK;
\c
\o /dev/null
SELECT rowbranch.create_branch('parent', 'main');
\o
\c
\o /dev/null
SELECT rowbranch.create_branch('child', 'parent');
\o
\c
\o /dev/null
SET rowbranch.branch = 'parent';
INSERT INTO acct VALUES (10, 'app');
\o
\c
SET row_security = on;
BEGIN;
SET ROLE writer;
SELECT rowbranch.drop_branch('parent');
ROLLBACK;
\c
SET row_security = on;
BEGIN;
SET ROLE deleter;
SELECT rowbranch.drop_branch('parent');
ROLLBACK;
\c
\o /dev/null
SELECT rowbranch.create_branch('by_owner', 'main');
\o
\c
\o /dev/null
SET rowbranch.branch = 'by_owner';
INSERT INTO owned VALUES (2, 'other');
\o
\c
SET row_security = on;
BEGIN;
SET ROLE tabowner;
SELECT rowbranch.drop_branch('by_owner');
ROLLBACK;
\c
SET row_security = on;
BEGIN;
SET ROLE writer;
SELECT rowbranch.drop_branch('by_owner');
ROLLBACK;
\c
SET ROLE writer;
SELECT public.drop_as_definer('only_acct');
SELECT string_agg(name, ' ' ORDER BY name) FROM rowbranch.branches();
\c
SET ROLE deleter;
SELECT rowbranch.drop_branch('f');
SELECT count(*) FROM rowbranch.branches() WHERE name = 'f';
\c
SELECT string_agg(id || holder, ' ' ORDER BY id) FROM led;
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE drops;
DROP OWNED BY writer, deleter, acct_only, permissive, restricted, select_hides, no_delete_policy, schemaless, tabowner, definer, bypass;
DROP ROLE writer, deleter, acct_only, permissive, restricted, select_hides, no_delete_policy, schemaless, tabowner, definer, bypass;
