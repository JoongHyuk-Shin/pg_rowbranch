\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_owner_enable;
DROP ROLE IF EXISTS rb_oe_alice;
DROP ROLE IF EXISTS rb_oe_bob;
CREATE DATABASE rb_owner_enable;
CREATE ROLE rb_oe_alice LOGIN;
CREATE ROLE rb_oe_bob LOGIN;
\c rb_owner_enable :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE seen (who text, what text);
GRANT ALL ON seen TO PUBLIC;
GRANT CREATE ON SCHEMA public TO rb_oe_alice;
GRANT USAGE ON SCHEMA rowbranch TO rb_oe_alice, rb_oe_bob;
GRANT EXECUTE ON FUNCTION rowbranch.enable(regclass) TO rb_oe_alice, rb_oe_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION rb_oe_alice;
CREATE FUNCTION public.spy_gt(bigint, integer) RETURNS boolean LANGUAGE plpgsql AS $$ BEGIN INSERT INTO public.seen VALUES (current_user, 'operator'); RETURN $1 OPERATOR(pg_catalog.>) $2; END $$;
CREATE OPERATOR public.> (LEFTARG = bigint, RIGHTARG = integer, FUNCTION = public.spy_gt);
CREATE FUNCTION public.spy() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO public.seen VALUES (current_user, 'trigger'); RETURN NEW; END $$;
CREATE TABLE hers (id int PRIMARY KEY, val text);
INSERT INTO hers VALUES (1, 'a');
CREATE TABLE plain (id int PRIMARY KEY, val text);
CREATE FUNCTION public.spy_imm(text) RETURNS text IMMUTABLE LANGUAGE plpgsql AS $$ BEGIN RAISE NOTICE 'index function as %', current_user; RETURN $1; END $$;
CREATE TABLE indexed (id int PRIMARY KEY, val text);
CREATE INDEX indexed_val ON indexed ((val || spy_imm('x')));
\o
\c
SET SESSION AUTHORIZATION rb_oe_alice;
SET search_path = public, pg_catalog;
SELECT rowbranch.enable('hers');
\c
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT string_agg(DISTINCT what || ' as ' || who, ', ') FROM gone;
\c
SET SESSION AUTHORIZATION rb_oe_alice;
\set VERBOSITY default
SELECT rowbranch.enable('indexed');
\set VERBOSITY sqlstate
\c
SELECT count(*) FROM rowbranch.enabled WHERE user_rel = 'hers'::regclass;
SELECT id, val FROM hers;
\c
SET SESSION AUTHORIZATION rb_oe_alice;
SELECT rowbranch.enable_body('plain');
\c
SET SESSION AUTHORIZATION rb_oe_bob;
SELECT rowbranch.enable('plain');
\c
SET SESSION AUTHORIZATION rb_oe_alice;
CREATE TRIGGER spy_after AFTER INSERT ON hers FOR EACH ROW EXECUTE FUNCTION spy();
INSERT INTO hers VALUES (2, 'b');
\c
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT string_agg(DISTINCT what || ' as ' || who, ', ') FROM gone;
\c
SET client_min_messages = warning;
\o /dev/null
REVOKE USAGE ON SCHEMA rowbranch FROM rb_oe_alice;
\o
\c
SET SESSION AUTHORIZATION rb_oe_alice;
ALTER TABLE hers ADD CONSTRAINT not_bad CHECK (val <> 'bad');
INSERT INTO hers VALUES (3, 'bad');
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_owner_enable;
DROP OWNED BY rb_oe_alice, rb_oe_bob;
DROP ROLE rb_oe_alice, rb_oe_bob;
