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
SELECT tbl, pk, op, old_row, new_row FROM rowbranch.diff('f') ORDER BY tbl::text, pk::text;
\c
SET client_min_messages = warning;
SET ROLE reader;
SELECT tbl, pk, op, old_row, new_row FROM rowbranch.diff('f') ORDER BY tbl::text, pk::text;
\c
SET client_min_messages = warning;
SET ROLE noread;
SELECT tbl, pk, op, old_row, new_row FROM rowbranch.diff('f') ORDER BY tbl::text, pk::text;
\c
SET client_min_messages = warning;
SET ROLE nowrite;
SELECT tbl, pk, op, old_row, new_row FROM rowbranch.diff('f') ORDER BY tbl::text, pk::text;
\c
SET client_min_messages = warning;
SET ROLE inserter;
SELECT tbl, pk, op, old_row, new_row FROM rowbranch.diff('f') ORDER BY tbl::text, pk::text;
\c
SET client_min_messages = warning;
SET ROLE policed;
SELECT tbl, pk, op, old_row, new_row FROM rowbranch.diff('f') ORDER BY tbl::text, pk::text;
\c
SET client_min_messages = warning;
SET ROLE full_role;
SELECT tbl, pk, op, old_row, new_row FROM rowbranch.diff('f') ORDER BY tbl::text, pk::text;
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
BEGIN;
SET ROLE reader;
SELECT rowbranch.merge('f');
\c
SET client_min_messages = warning;
BEGIN;
SET ROLE noread;
SELECT rowbranch.merge('f');
\c
SET client_min_messages = warning;
BEGIN;
SET ROLE nowrite;
SELECT rowbranch.merge('f');
\c
SET client_min_messages = warning;
BEGIN;
SET ROLE inserter;
SELECT rowbranch.merge('f');
\c
SET client_min_messages = warning;
BEGIN;
SET ROLE policed;
SELECT rowbranch.merge('f');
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
UPDATE acct SET secret = 'SEC-A-OTH-1m' WHERE id = 1;
UPDATE acct SET secret = 'SEC-A-APP-2m' WHERE id = 2;
UPDATE led SET secret = 'SEC-L-OTH-1m' WHERE id = 1;
UPDATE led SET secret = 'SEC-L-APP-2m' WHERE id = 2;
\o
\c
SET client_min_messages = warning;
SELECT tbl, pk, base_row, branch_row, parent_row FROM rowbranch.conflicts('f') ORDER BY tbl::text, pk::text;
\c
SET client_min_messages = warning;
SET ROLE reader;
SELECT tbl, pk, base_row, branch_row, parent_row FROM rowbranch.conflicts('f') ORDER BY tbl::text, pk::text;
\c
SET client_min_messages = warning;
SET ROLE noread;
SELECT tbl, pk, base_row, branch_row, parent_row FROM rowbranch.conflicts('f') ORDER BY tbl::text, pk::text;
\c
SET client_min_messages = warning;
SET ROLE nowrite;
SELECT tbl, pk, base_row, branch_row, parent_row FROM rowbranch.conflicts('f') ORDER BY tbl::text, pk::text;
\c
SET client_min_messages = warning;
SET ROLE inserter;
SELECT tbl, pk, base_row, branch_row, parent_row FROM rowbranch.conflicts('f') ORDER BY tbl::text, pk::text;
\c
SET client_min_messages = warning;
SET ROLE policed;
SELECT tbl, pk, base_row, branch_row, parent_row FROM rowbranch.conflicts('f') ORDER BY tbl::text, pk::text;
\c
SET client_min_messages = warning;
SET ROLE full_role;
SELECT tbl, pk, base_row, branch_row, parent_row FROM rowbranch.conflicts('f') ORDER BY tbl::text, pk::text;
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE acct SET secret = 'SEC-A-OTH-1f' WHERE id = 1;
UPDATE acct SET secret = 'SEC-A-APP-2f' WHERE id = 2;
UPDATE led SET secret = 'SEC-L-OTH-1f' WHERE id = 1;
UPDATE led SET secret = 'SEC-L-APP-2f' WHERE id = 2;
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, holder, secret FROM acct ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, holder, secret FROM led ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE full_role;
SELECT rowbranch.merge('f');
\c
SET client_min_messages = warning;
SELECT id, holder, secret FROM acct ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, holder, secret FROM led ORDER BY id;
\c
SET client_min_messages = warning;
SELECT tbl, pk, op, old_row, new_row FROM rowbranch.diff('f') ORDER BY tbl::text, pk::text;
\c
SET client_min_messages = warning;
DROP TABLE acct, led;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP OWNED BY reader, noread, nowrite, inserter, policed, full_role;
DROP ROLE reader, noread, nowrite, inserter, policed, full_role;
