\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_owner_code;
DROP ROLE IF EXISTS rb_oc_alice;
DROP ROLE IF EXISTS rb_oc_bob;
CREATE DATABASE rb_owner_code;
CREATE ROLE rb_oc_alice LOGIN;
CREATE ROLE rb_oc_bob LOGIN;
\c rb_owner_code :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE seen (who text, what text);
GRANT ALL ON seen TO PUBLIC;
GRANT CREATE ON SCHEMA public TO rb_oc_alice;
GRANT CREATE ON DATABASE rb_owner_code TO rb_oc_alice;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION rb_oc_alice;
CREATE FUNCTION by_path(text) RETURNS boolean LANGUAGE plpgsql AS $$ BEGIN INSERT INTO seen VALUES (current_user, 'check'); RETURN true; END $$;
CREATE TABLE pathy (id int PRIMARY KEY, note text CHECK (by_path(note)));
CREATE SCHEMA hijack;
CREATE FUNCTION hijack.lt(bigint, bigint) RETURNS boolean LANGUAGE plpgsql AS $$ BEGIN INSERT INTO public.seen VALUES (current_user, 'operator'); RETURN $1 OPERATOR(pg_catalog.<) $2; END $$;
CREATE OPERATOR hijack.< (LEFTARG = bigint, RIGHTARG = bigint, FUNCTION = hijack.lt);
GRANT USAGE ON SCHEMA hijack TO PUBLIC;
CREATE TABLE hijacked (id int PRIMARY KEY, note text);
GRANT SELECT, INSERT, UPDATE ON pathy, hijacked TO rb_oc_bob;
INSERT INTO pathy VALUES (1, 'n');
INSERT INTO hijacked VALUES (1, 'n');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('pathy');
SELECT rowbranch.enable('hijacked');
SELECT rowbranch.create_branch('f');
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_oc_bob;
INSERT INTO pathy VALUES (10, 'n');
UPDATE pathy SET note = 'm' WHERE id = 1;
\c
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT string_agg(DISTINCT what || ' as ' || who, ', ') FROM gone WHERE who <> '';
\c
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_oc_bob;
SET search_path = hijack, pg_catalog;
INSERT INTO public.hijacked VALUES (10, 'n');
UPDATE public.hijacked SET note = 'm' WHERE id = 1;
\c
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT string_agg(DISTINCT what || ' as ' || who, ', ') FROM gone WHERE who <> 'rb_oc_bob';
\c
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_oc_bob;
INSERT INTO pathy VALUES (10, 'n');
UPDATE pathy SET note = 'm' WHERE id = 1;
\c
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT string_agg(DISTINCT what || ' as ' || who, ', ') FROM gone WHERE who <> '';
\c
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_oc_bob;
SET search_path = hijack, pg_catalog;
INSERT INTO public.hijacked VALUES (10, 'n');
UPDATE public.hijacked SET note = 'm' WHERE id = 1;
\c
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT string_agg(DISTINCT what || ' as ' || who, ', ') FROM gone WHERE who <> 'rb_oc_bob';
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_owner_code;
DROP OWNED BY rb_oc_alice, rb_oc_bob;
DROP ROLE rb_oc_alice, rb_oc_bob;
