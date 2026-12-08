\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_index_functions;
DROP ROLE IF EXISTS rb_if_alice;
DROP ROLE IF EXISTS rb_if_bob;
DROP ROLE IF EXISTS rb_if_carol;
DROP ROLE IF EXISTS rb_if_dan;
CREATE DATABASE rb_index_functions;
CREATE ROLE rb_if_alice LOGIN;
CREATE ROLE rb_if_bob LOGIN;
CREATE ROLE rb_if_carol LOGIN SUPERUSER;
CREATE ROLE rb_if_dan LOGIN;
\c rb_index_functions :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
GRANT CREATE ON SCHEMA public TO rb_if_alice;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION rb_if_alice;
CREATE FUNCTION tell(what text) RETURNS void LANGUAGE plpgsql AS $$ DECLARE said int := hashtext(what || ' as ' || current_user || ' at ' || statement_timestamp()); BEGIN IF NOT EXISTS (SELECT 1 FROM pg_locks WHERE locktype = 'advisory' AND pid = pg_backend_pid() AND classid = 4242 AND objid = said::oid AND objsubid = 2) THEN PERFORM pg_advisory_lock(4242, said); RAISE NOTICE '% as %', what, current_user; END IF; END $$;
CREATE FUNCTION norm(v text) RETURNS text LANGUAGE plpgsql IMMUTABLE AS $$ BEGIN PERFORM public.tell('norm'); RETURN lower(v); END $$;
CREATE FUNCTION inner_low(v text) RETURNS text LANGUAGE plpgsql IMMUTABLE AS $$ BEGIN PERFORM public.tell('inner'); RETURN lower(v); END $$;
CREATE FUNCTION owned(v text) RETURNS text LANGUAGE plpgsql IMMUTABLE SECURITY DEFINER AS $$ BEGIN RETURN public.inner_low(v); END $$;
REVOKE EXECUTE ON FUNCTION norm(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION norm(text) TO rb_if_bob, rb_if_carol;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION rb_if_alice;
CREATE TABLE items (id int PRIMARY KEY, email text, code text);
CREATE UNIQUE INDEX items_email ON items (norm(email));
CREATE UNIQUE INDEX items_code ON items (owned(code));
INSERT INTO items VALUES (1, 'a@x', 'c1'), (2, 'b@x', 'c2');
GRANT SELECT, INSERT, UPDATE, DELETE ON items TO rb_if_bob, rb_if_dan;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION rb_if_alice;
CREATE TABLE twin (id int PRIMARY KEY, email text, code text);
CREATE UNIQUE INDEX twin_email ON twin (norm(email));
CREATE UNIQUE INDEX twin_code ON twin (owned(code));
INSERT INTO twin VALUES (1, 'a@x', 'c1'), (2, 'b@x', 'c2');
GRANT SELECT, INSERT, UPDATE, DELETE ON twin TO rb_if_bob, rb_if_dan;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION rb_if_alice;
CREATE FUNCTION lowered(v text) RETURNS boolean LANGUAGE plpgsql IMMUTABLE AS $$ BEGIN PERFORM public.tell('lowered'); RETURN v = lower(v); END $$;
CREATE FUNCTION costly(b boolean) RETURNS boolean LANGUAGE plpgsql IMMUTABLE COST 10000 AS $$ BEGIN RETURN NOT b; END $$;
CREATE DOMAIN lowmail AS text CHECK (lowered(VALUE));
CREATE DOMAIN posnum AS int CHECK (VALUE > 0);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION rb_if_alice;
CREATE TABLE mails (id int PRIMARY KEY, email text, gone boolean, slot int);
CREATE UNIQUE INDEX mails_email ON mails ((lower(email)::lowmail));
CREATE UNIQUE INDEX mails_slot ON mails ((slot::posnum)) WHERE costly(gone);
INSERT INTO mails VALUES (1, 'a@x', false, 1), (2, 'b@x', true, -2), (3, 'c@x', true, 0);
GRANT SELECT, INSERT, UPDATE ON mails TO rb_if_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION rb_if_alice;
CREATE TABLE mails_twin (id int PRIMARY KEY, email text, gone boolean, slot int);
CREATE UNIQUE INDEX mails_twin_email ON mails_twin ((lower(email)::lowmail));
CREATE UNIQUE INDEX mails_twin_slot ON mails_twin ((slot::posnum)) WHERE costly(gone);
INSERT INTO mails_twin VALUES (1, 'a@x', false, 1), (2, 'b@x', true, -2), (3, 'c@x', true, 0);
GRANT SELECT, INSERT, UPDATE ON mails_twin TO rb_if_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION rb_if_alice;
CREATE TABLE stays (id int PRIMARY KEY, guest text, CONSTRAINT stays_guest EXCLUDE (norm(guest) WITH =) DEFERRABLE INITIALLY DEFERRED);
INSERT INTO stays VALUES (1, 'a'), (2, 'b');
GRANT SELECT, INSERT, UPDATE ON stays TO rb_if_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('items');
SELECT rowbranch.enable('mails');
SELECT rowbranch.enable('stays');
SELECT rowbranch.create_branch('f');
\o
\c
\set VERBOSITY default
\set SHOW_CONTEXT never
SET enable_seqscan = on; SET enable_indexscan = on; SET enable_bitmapscan = on;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_if_bob;
INSERT INTO items VALUES (11, 'A@X', 'c11');
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\set SHOW_CONTEXT errors
\c
\set VERBOSITY default
\set SHOW_CONTEXT never
SET enable_seqscan = on; SET enable_indexscan = on; SET enable_bitmapscan = on;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_if_bob;
UPDATE items SET email = 'B@X' WHERE id = 1;
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\set SHOW_CONTEXT errors
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('k', 'f');
SET rowbranch.branch = 'k';
SET SESSION AUTHORIZATION rb_if_bob;
INSERT INTO items VALUES (20, 'z@x', 'c20');
\o
\c
\set VERBOSITY default
\set SHOW_CONTEXT never
SET enable_seqscan = on; SET enable_indexscan = on; SET enable_bitmapscan = on;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_if_carol;
SELECT rowbranch.merge('k') \g (format=unaligned tuples_only)
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\set SHOW_CONTEXT errors
\c
\set VERBOSITY default
\set SHOW_CONTEXT never
SET enable_seqscan = on; SET enable_indexscan = on; SET enable_bitmapscan = on;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_if_alice;
CREATE UNIQUE INDEX items_lower_code ON items (norm(code));
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\set SHOW_CONTEXT errors
\c
\set VERBOSITY default
\set SHOW_CONTEXT never
SET enable_seqscan = on; SET enable_indexscan = on; SET enable_bitmapscan = on;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_if_dan;
INSERT INTO items VALUES (30, 'd@x', 'c30');
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\set SHOW_CONTEXT errors
\c
\set VERBOSITY default
\set SHOW_CONTEXT never
SET enable_seqscan = on; SET enable_indexscan = on; SET enable_bitmapscan = on;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_if_dan;
INSERT INTO items VALUES (30, 'd@x', 'c30');
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\set SHOW_CONTEXT errors
\c
\set VERBOSITY default
\set SHOW_CONTEXT never
SET enable_seqscan = on; SET enable_indexscan = on; SET enable_bitmapscan = on;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_if_dan;
INSERT INTO twin VALUES (30, 'd@x', 'c30');
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\set SHOW_CONTEXT errors
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('m');
\o
\c
\set VERBOSITY default
\set SHOW_CONTEXT never
SET enable_seqscan = on; SET enable_indexscan = on; SET enable_bitmapscan = on;
SET rowbranch.branch = 'm';
SET SESSION AUTHORIZATION rb_if_bob;
INSERT INTO mails VALUES (11, 'A@X', false, 5);
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\set SHOW_CONTEXT errors
\c
\set VERBOSITY default
\set SHOW_CONTEXT never
SET enable_seqscan = on; SET enable_indexscan = on; SET enable_bitmapscan = on;
SET rowbranch.branch = 'm';
SET SESSION AUTHORIZATION rb_if_bob;
INSERT INTO mails VALUES (12, 'q@x', false, 0) RETURNING id \g (format=unaligned tuples_only)
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\set SHOW_CONTEXT errors
\c
\set VERBOSITY default
\set SHOW_CONTEXT never
SET enable_seqscan = on; SET enable_indexscan = on; SET enable_bitmapscan = on;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_if_bob;
INSERT INTO mails_twin VALUES (12, 'q@x', false, 0) RETURNING id \g (format=unaligned tuples_only)
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\set SHOW_CONTEXT errors
\c
\set VERBOSITY default
\set SHOW_CONTEXT never
SET enable_seqscan = on; SET enable_indexscan = on; SET enable_bitmapscan = on;
SET rowbranch.branch = 'm';
SET SESSION AUTHORIZATION rb_if_bob;
INSERT INTO mails VALUES (13, 'r@x', true, -1) RETURNING id \g (format=unaligned tuples_only)
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\set SHOW_CONTEXT errors
\c
\set VERBOSITY default
\set SHOW_CONTEXT never
SET enable_seqscan = on; SET enable_indexscan = on; SET enable_bitmapscan = on;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_if_bob;
INSERT INTO mails_twin VALUES (13, 'r@x', true, -1) RETURNING id \g (format=unaligned tuples_only)
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\set SHOW_CONTEXT errors
\c
\set VERBOSITY default
\set SHOW_CONTEXT never
SET enable_seqscan = on; SET enable_indexscan = on; SET enable_bitmapscan = on;
SET rowbranch.branch = 'm';
SET SESSION AUTHORIZATION rb_if_bob;
SET enable_indexscan = off;
SET enable_bitmapscan = off;
INSERT INTO mails VALUES (14, 'd@x', false, 3) RETURNING id \g (format=unaligned tuples_only)
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\set SHOW_CONTEXT errors
\c
\set VERBOSITY default
\set SHOW_CONTEXT never
SET enable_seqscan = on; SET enable_indexscan = on; SET enable_bitmapscan = on;
SET rowbranch.branch = 'm';
SET SESSION AUTHORIZATION rb_if_bob;
SELECT id FROM mails WHERE id = 14 \g (format=unaligned tuples_only)
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\set SHOW_CONTEXT errors
\c
\set VERBOSITY default
\set SHOW_CONTEXT never
SET enable_seqscan = on; SET enable_indexscan = on; SET enable_bitmapscan = on;
SET rowbranch.branch = 'm';
SET SESSION AUTHORIZATION rb_if_bob;
INSERT INTO mails VALUES (15, 'B@X', true, 7) ON CONFLICT ((lower(email)::lowmail)) DO UPDATE SET slot = 70 RETURNING id, slot \g (format=unaligned tuples_only)
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\set SHOW_CONTEXT errors
\c
\set VERBOSITY default
\set SHOW_CONTEXT never
SET enable_seqscan = on; SET enable_indexscan = on; SET enable_bitmapscan = on;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_if_bob;
INSERT INTO mails_twin VALUES (15, 'B@X', true, 7) ON CONFLICT ((lower(email)::lowmail)) DO UPDATE SET slot = 70 RETURNING id, slot \g (format=unaligned tuples_only)
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\set SHOW_CONTEXT errors
\c
\set VERBOSITY default
\set SHOW_CONTEXT never
SET enable_seqscan = on; SET enable_indexscan = on; SET enable_bitmapscan = on;
SET rowbranch.branch = 'm';
SET SESSION AUTHORIZATION rb_if_bob;
INSERT INTO mails VALUES (16, 'e@x', true, 0) ON CONFLICT ((slot::posnum)) WHERE costly(gone) DO NOTHING RETURNING id \g (format=unaligned tuples_only)
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\set SHOW_CONTEXT errors
\c
\set VERBOSITY default
\set SHOW_CONTEXT never
SET enable_seqscan = on; SET enable_indexscan = on; SET enable_bitmapscan = on;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_if_bob;
INSERT INTO mails_twin VALUES (16, 'e@x', true, 0) ON CONFLICT ((slot::posnum)) WHERE costly(gone) DO NOTHING RETURNING id \g (format=unaligned tuples_only)
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\set SHOW_CONTEXT errors
\c
SET client_min_messages = warning;
\o /dev/null
\set VERBOSITY default
SET rowbranch.branch = 'm';
SET SESSION AUTHORIZATION rb_if_bob;
INSERT INTO mails VALUES (17, 'Mix@x', true, NULL);
\set VERBOSITY sqlstate
\o
\c
\set VERBOSITY default
\set SHOW_CONTEXT never
SET enable_seqscan = on; SET enable_indexscan = on; SET enable_bitmapscan = on;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_if_alice;
CREATE UNIQUE INDEX mails_low ON mails ((email::lowmail));
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\set SHOW_CONTEXT errors
\c
\set VERBOSITY default
\set SHOW_CONTEXT never
SET enable_seqscan = on; SET enable_indexscan = on; SET enable_bitmapscan = on;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_if_alice;
CREATE UNIQUE INDEX mails_pair ON mails ((slot::posnum), id) WHERE costly(gone);
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\set SHOW_CONTEXT errors
\c
\set VERBOSITY default
\set SHOW_CONTEXT never
SET enable_seqscan = on; SET enable_indexscan = on; SET enable_bitmapscan = on;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_if_carol;
SET enable_indexscan = off;
SET enable_bitmapscan = off;
SELECT rowbranch.merge('m') \g (format=unaligned tuples_only)
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\set SHOW_CONTEXT errors
\c
SELECT string_agg(id || ':' || coalesce(slot, 0), ' ' ORDER BY id) FROM mails;
\c
\set VERBOSITY default
\set SHOW_CONTEXT never
SET enable_seqscan = on; SET enable_indexscan = on; SET enable_bitmapscan = on;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_if_bob;
SET client_min_messages = error;
BEGIN;
INSERT INTO stays VALUES (10, 'A');
SET client_min_messages = notice;
COMMIT;
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\set SHOW_CONTEXT errors
\c
\set VERBOSITY default
\set SHOW_CONTEXT never
SET enable_seqscan = on; SET enable_indexscan = on; SET enable_bitmapscan = on;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_if_bob;
SET client_min_messages = error;
BEGIN;
INSERT INTO stays VALUES (10, 'A');
SET client_min_messages = notice;
COMMIT;
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\set SHOW_CONTEXT errors
\c
\set VERBOSITY default
\set SHOW_CONTEXT never
SET enable_seqscan = on; SET enable_indexscan = on; SET enable_bitmapscan = on;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_if_bob;
SET client_min_messages = error;
BEGIN;
INSERT INTO stays VALUES (10, 'A');
UPDATE stays SET guest = 'c' WHERE id = 1;
SET client_min_messages = notice;
SET CONSTRAINTS ALL IMMEDIATE;
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\set SHOW_CONTEXT errors
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_if_bob;
INSERT INTO stays VALUES (12, 'd');
\o
\c
\set VERBOSITY default
\set SHOW_CONTEXT never
SET enable_seqscan = on; SET enable_indexscan = on; SET enable_bitmapscan = on;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_if_alice;
ALTER TABLE stays ADD CONSTRAINT stays_more EXCLUDE (norm(guest || id) WITH =) DEFERRABLE;
\if :ERROR
\echo :LAST_ERROR_SQLSTATE
\endif
\set VERBOSITY sqlstate
\set SHOW_CONTEXT errors
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_index_functions;
DROP OWNED BY rb_if_alice, rb_if_bob, rb_if_carol, rb_if_dan;
DROP ROLE rb_if_alice, rb_if_bob, rb_if_carol, rb_if_dan;
