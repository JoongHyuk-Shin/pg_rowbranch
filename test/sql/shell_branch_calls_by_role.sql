\set VERBOSITY sqlstate
\set SHOW_CONTEXT never
SELECT current_database() AS testdb, current_user AS boot \gset
\c
\o /dev/null
CREATE ROLE reader \; CREATE ROLE noread \; CREATE ROLE nowrite \; CREATE ROLE inserter \; CREATE ROLE policed \;
  CREATE ROLE full_role \; CREATE ROLE colup \; CREATE ROLE app \; CREATE ROLE alice \; CREATE ROLE keyless;
\o
\c
\o /dev/null
CREATE DATABASE grants;
\o
\c grants :"boot"
\o /dev/null
CREATE EXTENSION pg_rowbranch \;
CREATE TABLE acct (id int PRIMARY KEY, holder text NOT NULL, secret text) \;
CREATE TABLE led (id int PRIMARY KEY, holder text NOT NULL, secret text) \;
INSERT INTO acct SELECT k, CASE WHEN k % 2 = 0 THEN 'app' ELSE 'other' END, 'SEC-A-' || k FROM generate_series(1, 6) k \;
INSERT INTO led SELECT k, CASE WHEN k % 2 = 0 THEN 'app' ELSE 'other' END, 'SEC-L-' || CASE WHEN k % 2 = 0 THEN 'APP' ELSE 'OTH' END || '-' || k
  FROM generate_series(1, 6) k \;
SELECT rowbranch.enable('acct') \;
SELECT rowbranch.enable('led') \;
GRANT USAGE ON SCHEMA rowbranch TO PUBLIC \;
GRANT EXECUTE ON FUNCTION rowbranch.diff(text), rowbranch.conflicts(text), rowbranch.merge(text) TO PUBLIC \;
ALTER TABLE led ENABLE ROW LEVEL SECURITY;
SELECT rowbranch.create_branch('f');
GRANT SELECT (id, holder) ON acct, led TO reader \; GRANT SELECT ON acct, led TO nowrite \; GRANT SELECT, INSERT ON acct, led TO inserter \;
      GRANT SELECT, INSERT, UPDATE, DELETE ON acct, led TO policed, full_role \;
      CREATE POLICY own ON led TO policed USING (holder = 'app') WITH CHECK (holder = 'app') \;
      CREATE POLICY every ON led TO reader, nowrite, inserter, full_role USING (true) WITH CHECK (true);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET ROLE :"boot";
UPDATE led SET secret = 'SEC-L-OTH-1f' WHERE id = 1 \;
UPDATE led SET secret = 'SEC-L-APP-2f' WHERE id = 2 \;
DELETE FROM led WHERE id = 3 \;
INSERT INTO led VALUES (7, 'other', 'SEC-L-OTH-7f'), (8, 'app', 'SEC-L-APP-8f') \;
UPDATE acct SET secret = 'SEC-A-1f' WHERE id = 1 \;
DELETE FROM acct WHERE id = 3 \;
INSERT INTO acct VALUES (7, 'other', 'SEC-A-7f');
\o
\c
SET rowbranch.branch = 'main';
SET ROLE reader;
BEGIN \; SELECT rowbranch.merge('f') \; ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE noread;
BEGIN \; SELECT rowbranch.merge('f') \; ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE nowrite;
BEGIN \; SELECT rowbranch.merge('f') \; ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE inserter;
BEGIN \; SELECT rowbranch.merge('f') \; ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE policed;
BEGIN \; SELECT rowbranch.merge('f') \; ROLLBACK;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
SET ROLE :"boot";
SELECT rowbranch.create_branch('ins');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'ins';
SET ROLE :"boot";
INSERT INTO acct VALUES (9, 'app', 'x');
\o
\c
SET rowbranch.branch = 'main';
SET ROLE inserter;
BEGIN \; SELECT rowbranch.merge('ins') \; ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE nowrite;
BEGIN \; SELECT rowbranch.merge('ins') \; ROLLBACK;
\c
SET rowbranch.branch = 'f';
SELECT id, holder, secret FROM led ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT id, holder, secret FROM led ORDER BY id;
\c
SET rowbranch.branch = 'main';
SET ROLE policed;
SELECT tbl, pk, op, new_row->>'secret' FROM rowbranch.diff('f') WHERE tbl = 'led'::regclass ORDER BY pk::text;
\c
SET rowbranch.branch = 'main';
SET ROLE nowrite;
SELECT count(*) FROM rowbranch.diff('f');
\c
SET rowbranch.branch = 'main';
SET ROLE reader;
SELECT * FROM rowbranch.diff('f');
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
SET ROLE :"boot";
UPDATE led SET secret = 'SEC-L-OTH-1m' WHERE id = 1 \; UPDATE led SET secret = 'SEC-L-APP-2m' WHERE id = 2 \;
  UPDATE led SET holder = 'other' WHERE id = 4 \; UPDATE led SET secret = 'SEC-L-APP-4f' WHERE id = 4;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET ROLE :"boot";
UPDATE led SET secret = 'SEC-L-APP-4f' WHERE id = 4;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE :"boot";
SELECT pk FROM rowbranch.conflicts('f') WHERE tbl = 'led'::regclass ORDER BY pk::text;
\c
SET rowbranch.branch = 'main';
SET ROLE policed;
SELECT pk, branch_row->>'secret' FROM rowbranch.conflicts('f') WHERE tbl = 'led'::regclass ORDER BY pk::text;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
SET ROLE :"boot";
UPDATE led SET secret = 'SEC-L-OTH-1f', holder = 'app' WHERE id = 1 \; UPDATE led SET secret = 'SEC-L-APP-2f' WHERE id = 2 \;
  UPDATE led SET holder = 'app' WHERE id = 4;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET ROLE :"boot";
UPDATE led SET holder = 'app' WHERE id = 1;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE full_role;
SELECT rowbranch.merge('f');
\c
SET rowbranch.branch = 'main';
SELECT id, holder, secret FROM led ORDER BY id;
\c :"testdb" :"boot"
\o /dev/null
CREATE DATABASE columns;
\o
\c columns :"boot"
\o /dev/null
CREATE EXTENSION pg_rowbranch \;
CREATE TABLE acct (id int PRIMARY KEY, holder text NOT NULL, secret text) \;
CREATE TABLE led (id int PRIMARY KEY, holder text NOT NULL, secret text) \;
INSERT INTO acct SELECT k, CASE WHEN k % 2 = 0 THEN 'app' ELSE 'other' END, 'SEC-A-' || k FROM generate_series(1, 6) k \;
INSERT INTO led SELECT k, CASE WHEN k % 2 = 0 THEN 'app' ELSE 'other' END, 'SEC-L-' || CASE WHEN k % 2 = 0 THEN 'APP' ELSE 'OTH' END || '-' || k
  FROM generate_series(1, 6) k \;
SELECT rowbranch.enable('acct') \;
SELECT rowbranch.enable('led') \;
GRANT USAGE ON SCHEMA rowbranch TO PUBLIC \;
GRANT EXECUTE ON FUNCTION rowbranch.diff(text), rowbranch.conflicts(text), rowbranch.merge(text) TO PUBLIC \;
ALTER TABLE led ENABLE ROW LEVEL SECURITY;
SELECT rowbranch.create_branch('f') \; SELECT rowbranch.create_branch('g') \; SELECT rowbranch.create_branch('h') \;
  SELECT rowbranch.create_branch('d');
GRANT SELECT, UPDATE (secret) ON acct TO colup \; GRANT SELECT (holder, secret), UPDATE ON acct TO keyless;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET ROLE :"boot";
UPDATE acct SET secret = 'changed' WHERE id IN (1, 2);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'g';
SET ROLE :"boot";
UPDATE acct SET holder = 'moved' WHERE id = 1;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'h';
SET ROLE :"boot";
UPDATE acct SET secret = 'by key' WHERE id = 1;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'd';
SET ROLE :"boot";
DELETE FROM acct WHERE id = 3;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE colup;
BEGIN \; SELECT rowbranch.merge('f') \; ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE colup;
BEGIN \; SELECT rowbranch.merge('g') \; ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE keyless;
BEGIN \; SELECT rowbranch.merge('h') \; ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE colup;
BEGIN \; SELECT rowbranch.merge('d') \; ROLLBACK;
\c :"testdb" :"boot"
\o /dev/null
CREATE DATABASE policies;
\o
\c policies :"boot"
\o /dev/null
CREATE EXTENSION pg_rowbranch \;
CREATE TABLE acct (id int PRIMARY KEY, holder text NOT NULL, secret text) \;
CREATE TABLE led (id int PRIMARY KEY, holder text NOT NULL, secret text) \;
INSERT INTO acct SELECT k, CASE WHEN k % 2 = 0 THEN 'app' ELSE 'other' END, 'SEC-A-' || k FROM generate_series(1, 6) k \;
INSERT INTO led SELECT k, CASE WHEN k % 2 = 0 THEN 'app' ELSE 'other' END, 'SEC-L-' || CASE WHEN k % 2 = 0 THEN 'APP' ELSE 'OTH' END || '-' || k
  FROM generate_series(1, 6) k \;
SELECT rowbranch.enable('acct') \;
SELECT rowbranch.enable('led') \;
GRANT USAGE ON SCHEMA rowbranch TO PUBLIC \;
GRANT EXECUTE ON FUNCTION rowbranch.diff(text), rowbranch.conflicts(text), rowbranch.merge(text) TO PUBLIC \;
ALTER TABLE led ENABLE ROW LEVEL SECURITY;
SELECT rowbranch.create_branch('mine') \; SELECT rowbranch.create_branch('ins') \; SELECT rowbranch.create_branch('moves') \;
  SELECT rowbranch.create_branch('dels') \; SELECT rowbranch.create_branch('seen') \; SELECT rowbranch.create_branch('takes') \;
  SELECT rowbranch.create_branch('edit');
GRANT SELECT, INSERT, UPDATE, DELETE ON acct, led TO app, keyless \;
      CREATE POLICY own ON led TO app USING (holder = current_user) WITH CHECK (holder = current_user) \;
      CREATE POLICY ins_any ON led FOR INSERT TO app WITH CHECK (holder IN ('app', 'shared')) \;
      CREATE POLICY reads ON led FOR SELECT TO keyless USING (holder = 'app') \;
      CREATE POLICY writes ON led FOR UPDATE TO keyless USING (true) WITH CHECK (true);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'mine';
SET ROLE :"boot";
UPDATE led SET secret = 'mine' WHERE id = 2 \; DELETE FROM led WHERE id = 4 \; INSERT INTO led VALUES (8, 'app', 'new');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'ins';
SET ROLE :"boot";
INSERT INTO led VALUES (9, 'other', 'theirs');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'moves';
SET ROLE :"boot";
UPDATE led SET holder = 'shared' WHERE id = 2;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'dels';
SET ROLE :"boot";
DELETE FROM led WHERE id = 5;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'takes';
SET ROLE :"boot";
UPDATE led SET holder = 'app' WHERE id = 5;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'edit';
SET ROLE :"boot";
UPDATE led SET secret = 'edited' WHERE id = 2;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE app;
BEGIN \; SELECT rowbranch.merge('mine') \; ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE app;
BEGIN \; SELECT rowbranch.merge('ins') \; ROLLBACK;
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
SET ROLE app;
SELECT rowbranch.merge('ins');
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'main';
SET ROLE app;
BEGIN \; SELECT rowbranch.merge('moves') \; ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE app;
BEGIN \; SELECT rowbranch.merge('dels') \; ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE app;
BEGIN \; SELECT rowbranch.merge('takes') \; ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE keyless;
BEGIN \; SELECT rowbranch.merge('takes') \; ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE keyless;
BEGIN \; SELECT rowbranch.merge('moves') \; ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE keyless;
BEGIN \; SELECT rowbranch.merge('edit') \; ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE app;
SET row_security = off \; SELECT rowbranch.merge('mine');
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'seen';
SET ROLE :"boot";
UPDATE led SET holder = 'app' WHERE id = 1 \; UPDATE led SET holder = 'other' WHERE id = 2;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE app;
SELECT count(*) FROM rowbranch.diff('seen') WHERE tbl = 'led'::regclass;
\c
SET rowbranch.branch = 'main';
SET ROLE :"boot";
SELECT count(*) FROM rowbranch.diff('seen') WHERE tbl = 'led'::regclass;
\c :"testdb" :"boot"
\o /dev/null
CREATE DATABASE owned;
\o
\c owned :"boot"
\o /dev/null
CREATE EXTENSION pg_rowbranch \; CREATE TABLE note (id int PRIMARY KEY, holder text) \; ALTER TABLE note OWNER TO alice \;
  INSERT INTO note VALUES (1, 'x'), (2, 'y') \; GRANT USAGE ON SCHEMA rowbranch TO alice \;
  GRANT EXECUTE ON FUNCTION rowbranch.diff(text), rowbranch.merge(text) TO alice;
SET ROLE alice \; SELECT rowbranch.enable('note') \; ALTER TABLE note ENABLE ROW LEVEL SECURITY \;
      CREATE POLICY none ON note USING (false) WITH CHECK (false);
RESET ROLE;
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET ROLE :"boot";
UPDATE note SET holder = 'z' WHERE id = 1 \; INSERT INTO note VALUES (3, 'w');
\o
\c
SET rowbranch.branch = 'main';
SET ROLE alice;
SELECT count(*) FROM rowbranch.diff('f');
\c
SET rowbranch.branch = 'main';
SET ROLE alice;
SELECT rowbranch.merge('f');
\c :"testdb" :"boot"
\o /dev/null
CREATE DATABASE keys;
\o
\c keys :"boot"
\o /dev/null
CREATE EXTENSION pg_rowbranch \; CREATE TABLE par (id int PRIMARY KEY) \; CREATE TABLE kid (id int PRIMARY KEY, par_id int REFERENCES par) \;
  INSERT INTO par VALUES (1), (2), (5) \; SELECT rowbranch.enable('par') \; SELECT rowbranch.enable('kid') \;
  GRANT USAGE ON SCHEMA rowbranch TO keyless \; GRANT EXECUTE ON FUNCTION rowbranch.merge(text) TO keyless \;
  GRANT INSERT ON kid TO keyless;
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET ROLE :"boot";
INSERT INTO kid VALUES (1, 5);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
SET ROLE :"boot";
DELETE FROM par WHERE id = 5;
\o
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
SET ROLE keyless;
SELECT rowbranch.merge('f');
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
SET ROLE :"boot";
SELECT rowbranch.merge('f');
\set VERBOSITY sqlstate
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE grants;
DROP DATABASE columns;
DROP DATABASE policies;
DROP DATABASE owned;
DROP DATABASE keys;
DROP OWNED BY reader, noread, nowrite, inserter, policed, full_role, colup, app, alice, keyless;
DROP ROLE reader, noread, nowrite, inserter, policed, full_role, colup, app, alice, keyless;
