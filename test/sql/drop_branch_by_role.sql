\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE acct (id int PRIMARY KEY, holder text NOT NULL, secret text);
INSERT INTO acct SELECT k, CASE WHEN k % 2 = 0 THEN 'app' ELSE 'other' END, 'SEC-A-' || CASE WHEN k % 2 = 0 THEN 'APP' ELSE 'OTH' END || '-' || k FROM generate_series(1, 6) k;
SELECT rowbranch.enable('acct');
CREATE TABLE led (id int PRIMARY KEY, holder text NOT NULL, secret text);
INSERT INTO led SELECT k, CASE WHEN k % 2 = 0 THEN 'app' ELSE 'other' END, 'SEC-L-' || CASE WHEN k % 2 = 0 THEN 'APP' ELSE 'OTH' END || '-' || k FROM generate_series(1, 6) k;
SELECT rowbranch.enable('led');
CREATE TABLE tags (id int PRIMARY KEY, code text UNIQUE, slot int, EXCLUDE USING btree (slot WITH =));
INSERT INTO tags VALUES (1, 'SEC-T-1', 1);
SELECT rowbranch.enable('tags');
SELECT rowbranch.create_branch('f', 'main');
CREATE ROLE reader;
CREATE ROLE noread;
CREATE ROLE nowrite;
CREATE ROLE inserter;
CREATE ROLE policed;
CREATE ROLE full_role;
GRANT USAGE ON SCHEMA rowbranch TO reader, noread, nowrite, inserter, policed, full_role;
GRANT EXECUTE ON FUNCTION rowbranch.diff(text), rowbranch.conflicts(text), rowbranch.merge(text) TO reader, noread, nowrite, inserter, policed, full_role;
GRANT SELECT (id, holder) ON acct, led TO reader;
GRANT SELECT ON acct, led TO nowrite;
GRANT SELECT, INSERT ON acct, led TO inserter;
GRANT SELECT, INSERT, UPDATE, DELETE ON acct, led TO policed, full_role;
ALTER TABLE led ENABLE ROW LEVEL SECURITY;
CREATE POLICY own ON led TO policed USING (holder = 'app') WITH CHECK (holder = 'app');
CREATE POLICY every ON led TO reader, nowrite, inserter, full_role USING (true) WITH CHECK (true);
GRANT EXECUTE ON FUNCTION rowbranch.drop_branch(text), rowbranch.create_branch(text, text), rowbranch.branches() TO reader, noread, nowrite, inserter, policed, full_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON tags TO policed, full_role;
CREATE ROLE blind;
GRANT USAGE ON SCHEMA rowbranch TO blind;
GRANT EXECUTE ON FUNCTION rowbranch.merge(text) TO blind;
GRANT SELECT (id), INSERT, UPDATE, DELETE ON tags TO blind;
SELECT rowbranch.create_branch('g', 'main');
SELECT rowbranch.create_branch('h', 'main');
SET rowbranch.branch = 'g';
INSERT INTO tags VALUES (2, 'SEC-T-DUP', 2);
SET rowbranch.branch = 'h';
INSERT INTO tags VALUES (4, 'SEC-T-4', 770077);
SET rowbranch.branch = 'main';
INSERT INTO tags VALUES (3, 'SEC-T-DUP', 3), (5, 'SEC-T-5', 770077);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE acct SET secret = 'SEC-A-OTH-1f' WHERE id = 1;
UPDATE acct SET secret = 'SEC-A-APP-2f' WHERE id = 2;
DELETE FROM acct WHERE id = 3;
INSERT INTO acct VALUES (7, 'other', 'SEC-A-OTH-7f'), (8, 'app', 'SEC-A-APP-8f');
UPDATE led SET secret = 'SEC-L-OTH-1f' WHERE id = 1;
UPDATE led SET secret = 'SEC-L-APP-2f' WHERE id = 2;
DELETE FROM led WHERE id = 3;
INSERT INTO led VALUES (7, 'other', 'SEC-L-OTH-7f'), (8, 'app', 'SEC-L-APP-8f');
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
SELECT rowbranch.merge('g');
\o
\c
\set VERBOSITY default
\set SHOW_CONTEXT never
SELECT rowbranch.merge('g');
\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
SET ROLE blind;
SELECT rowbranch.merge('g');
\o
\c
\set VERBOSITY default
\set SHOW_CONTEXT never
SET ROLE blind; SELECT rowbranch.merge('g');
\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
SELECT rowbranch.merge('h');
\o
\c
\set VERBOSITY default
\set SHOW_CONTEXT never
SELECT rowbranch.merge('h');
\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
SET ROLE blind;
SELECT rowbranch.merge('h');
\o
\c
\set VERBOSITY default
\set SHOW_CONTEXT never
SET ROLE blind; SELECT rowbranch.merge('h');
\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
SELECT id, holder, secret FROM acct ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, holder, secret FROM acct ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, holder, secret FROM led ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, holder, secret FROM led ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
SET ROLE reader;
SELECT rowbranch.drop_branch('f');
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
SET ROLE noread;
SELECT rowbranch.drop_branch('f');
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
SET ROLE nowrite;
SELECT rowbranch.drop_branch('f');
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
SET ROLE inserter;
SELECT rowbranch.drop_branch('f');
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
SET ROLE policed;
SELECT rowbranch.drop_branch('f');
\o
\c
SET client_min_messages = warning;
SELECT id, holder, secret FROM acct ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, holder, secret FROM acct ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, holder, secret FROM led ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, holder, secret FROM led ORDER BY id;
\c
SET client_min_messages = warning;
SELECT name FROM rowbranch.branches() ORDER BY name;
\c
SET client_min_messages = warning;
SELECT id, holder, secret FROM acct ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, holder, secret FROM led ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
SET ROLE full_role;
SELECT rowbranch.drop_branch('f');
\o
\c
SET client_min_messages = warning;
SELECT id, holder, secret FROM acct ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, holder, secret FROM led ORDER BY id;
\c
SET client_min_messages = warning;
SELECT name FROM rowbranch.branches() ORDER BY name;
\c
SET client_min_messages = warning;
DROP TABLE acct, led, tags;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP OWNED BY reader, noread, nowrite, inserter, policed, full_role, blind;
DROP ROLE reader, noread, nowrite, inserter, policed, full_role, blind;
