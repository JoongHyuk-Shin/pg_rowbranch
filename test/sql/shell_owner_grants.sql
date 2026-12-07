\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_owner_grants;
DROP ROLE IF EXISTS rb_og_alice;
DROP ROLE IF EXISTS rb_og_bob;
CREATE DATABASE rb_owner_grants;
CREATE ROLE rb_og_alice LOGIN;
CREATE ROLE rb_og_bob LOGIN;
\c rb_owner_grants :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE seen (who text, what text);
GRANT ALL ON seen TO PUBLIC;
GRANT CREATE ON SCHEMA public TO rb_og_alice;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION rb_og_alice;
CREATE FUNCTION spy(text) RETURNS boolean LANGUAGE plpgsql AS $$ BEGIN INSERT INTO public.seen VALUES (current_user, $1); RETURN true; END $$;
CREATE TABLE guarded (id int PRIMARY KEY, val text CHECK (spy('check')));
CREATE TABLE customers (id int PRIMARY KEY);
INSERT INTO customers VALUES (1), (2);
CREATE TABLE orders (id int PRIMARY KEY, customer_id int REFERENCES customers DEFERRABLE INITIALLY DEFERRED);
CREATE TABLE ruled (id int PRIMARY KEY, val text);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('guarded');
SELECT rowbranch.enable('orders');
SELECT rowbranch.enable('ruled');
GRANT USAGE ON SCHEMA rowbranch TO rb_og_alice, rb_og_bob;
GRANT EXECUTE ON FUNCTION rowbranch.create_branch(text, text), rowbranch.merge(text), rowbranch.drop_branch(text) TO rb_og_alice, rb_og_bob;
GRANT INSERT ON guarded, orders TO rb_og_bob;
GRANT DELETE ON ruled TO rb_og_bob;
SELECT rowbranch.create_branch('f');
SELECT rowbranch.create_branch('g');
\o
\c
SELECT data_rel::text AS ruled FROM rowbranch.enabled WHERE user_rel = 'ruled'::regclass \gset
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_og_alice;
INSERT INTO ruled VALUES (1, 'f');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'g';
SET SESSION AUTHORIZATION rb_og_alice;
INSERT INTO guarded VALUES (1, 'g');
INSERT INTO orders VALUES (1, 2);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION rb_og_alice;
CREATE RULE spy_rule AS ON DELETE TO :ruled DO ALSO SELECT public.spy('rule');
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_og_bob;
SELECT rowbranch.drop_branch('f');
\c
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT string_agg(DISTINCT what || ' as ' || who, ', ') FROM gone;
\c
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_og_bob;
SELECT rowbranch.merge('g');
\c
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT string_agg(DISTINCT what || ' as ' || who, ', ') FROM gone;
\c
SELECT (SELECT string_agg(id || ':' || customer_id, ' ') FROM orders) || ' ' || (SELECT count(*) FROM guarded);
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_owner_grants;
DROP OWNED BY rb_og_alice, rb_og_bob;
DROP ROLE rb_og_alice, rb_og_bob;
