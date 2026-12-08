\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_index_code;
DROP ROLE IF EXISTS rb_ic_alice;
CREATE DATABASE rb_index_code;
CREATE ROLE rb_ic_alice LOGIN;
\c rb_index_code :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
GRANT CREATE ON SCHEMA public TO rb_ic_alice;
GRANT USAGE ON SCHEMA rowbranch TO rb_ic_alice;
GRANT EXECUTE ON FUNCTION rowbranch.diff(text), rowbranch.conflicts(text) TO rb_ic_alice;
SET SESSION AUTHORIZATION rb_ic_alice;
CREATE FUNCTION shift(base int) RETURNS int LANGUAGE plpgsql IMMUTABLE AS $$ BEGIN RAISE NOTICE 'shift ran as <%>', current_user; RETURN base; END $$;
CREATE TABLE hers (id int PRIMARY KEY, n int);
CREATE INDEX hers_shifted ON hers ((n + shift(100)));
INSERT INTO hers VALUES (1, 1);
RESET SESSION AUTHORIZATION;
SELECT rowbranch.enable('hers');
SELECT rowbranch.create_branch('f');
\o
\c
SET SESSION AUTHORIZATION rb_ic_alice;
\set VERBOSITY default
SELECT count(*) FROM rowbranch.diff('f');
\set VERBOSITY sqlstate
\c
SET SESSION AUTHORIZATION rb_ic_alice;
\set VERBOSITY default
SELECT count(*) FROM rowbranch.conflicts('f');
\set VERBOSITY sqlstate
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_index_code;
DROP OWNED BY rb_ic_alice;
DROP ROLE rb_ic_alice;
