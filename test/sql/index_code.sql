\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE ROLE alice LOGIN;
CREATE ROLE bob LOGIN;
CREATE ROLE carol LOGIN SUPERUSER;
GRANT CREATE ON SCHEMA public TO alice;
GRANT USAGE ON SCHEMA rowbranch TO alice;
GRANT EXECUTE ON FUNCTION rowbranch.create_branch(text, text), rowbranch.merge(text), rowbranch.drop_branch(text), rowbranch.diff(text), rowbranch.conflicts(text), rowbranch.branches() TO alice;
SET SESSION AUTHORIZATION alice;
CREATE FUNCTION shift(base int) RETURNS int LANGUAGE plpgsql IMMUTABLE AS $$ BEGIN RAISE NOTICE 'shift ran as <%>', current_user; RETURN base; END $$;
CREATE TABLE hers (id int PRIMARY KEY, val text NOT NULL, n int);
CREATE INDEX hers_shifted ON hers ((n + shift(100)));
INSERT INTO hers VALUES (1, 'a', 1), (2, 'b', 2), (3, 'c', 3);
GRANT SELECT, INSERT, UPDATE, DELETE ON hers TO bob;
RESET SESSION AUTHORIZATION;
SELECT rowbranch.enable('hers');
SELECT rowbranch.create_branch('f');
\o
\set VERBOSITY default
\c
\o /dev/null
SET SESSION AUTHORIZATION alice;
SET rowbranch.branch = 'main';
INSERT INTO hers VALUES (10, 'x', 10);
\o
\c
\o /dev/null
SET SESSION AUTHORIZATION bob;
SET rowbranch.branch = 'main';
INSERT INTO hers VALUES (11, 'x', 11);
\o
\c
\o /dev/null
SET SESSION AUTHORIZATION bob;
SET rowbranch.branch = 'f';
INSERT INTO hers VALUES (12, 'x', 12);
\o
\c
\o /dev/null
SET SESSION AUTHORIZATION bob;
SET rowbranch.branch = 'f';
UPDATE hers SET n = n + 1 WHERE id = 1;
\o
\c
\o /dev/null
SET SESSION AUTHORIZATION alice;
SET rowbranch.branch = 'f';
UPDATE hers SET val = 'y' WHERE id = 2;
\o
\c
\o /dev/null
SET SESSION AUTHORIZATION bob;
SET rowbranch.branch = 'f';
DELETE FROM hers WHERE id = 3;
\o
\c
\o /dev/null
SET SESSION AUTHORIZATION bob;
SET rowbranch.branch = 'main';
INSERT INTO hers VALUES (11, 'x', 11) ON CONFLICT (id) DO UPDATE SET val = 'up';
\o
\c
\o /dev/null
SET SESSION AUTHORIZATION bob;
SET rowbranch.branch = 'f';
SELECT count(*) FROM hers;
\o
\c
\o /dev/null
SET SESSION AUTHORIZATION alice;
SET rowbranch.branch = 'main';
SELECT rowbranch.merge('f');
\o
\c
\o /dev/null
SET SESSION AUTHORIZATION carol;
SET rowbranch.branch = 'main';
SELECT rowbranch.create_branch('g');
\o
\c
\o /dev/null
SET SESSION AUTHORIZATION bob;
SET rowbranch.branch = 'g';
UPDATE hers SET n = 50 WHERE id = 10;
\o
\c
\o /dev/null
SET SESSION AUTHORIZATION carol;
SET rowbranch.branch = 'main';
SELECT rowbranch.merge('g');
\o
\c
\o /dev/null
SET SESSION AUTHORIZATION carol;
SET rowbranch.branch = 'main';
SELECT rowbranch.drop_branch('g');
\o
\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
SELECT id, val, n FROM hers ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE hers;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP FUNCTION shift(integer);
DROP OWNED BY alice, bob, carol;
DROP ROLE alice, bob, carol;
