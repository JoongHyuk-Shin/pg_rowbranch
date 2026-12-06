\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_forged_names;
DROP ROLE IF EXISTS rb_forger;
CREATE DATABASE rb_forged_names;
CREATE ROLE rb_forger;
\c rb_forged_names :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE groups (grp int PRIMARY KEY, label text);
INSERT INTO groups VALUES (0, 'zero'), (1, 'one'), (2, 'two');
GRANT SELECT ON groups TO rb_forger;
CREATE TABLE sec (n int PRIMARY KEY, val text, grp int, secret text) \;
INSERT INTO sec SELECT k, 'v' || k, k % 3, 's' || k FROM generate_series(1, 12) k \;
GRANT SELECT (n, val, grp), INSERT (n, val), UPDATE (val) ON sec TO rb_forger;
CREATE TABLE sec_p (n int PRIMARY KEY, val text, grp int, secret text) \;
INSERT INTO sec_p SELECT k, 'v' || k, k % 3, 's' || k FROM generate_series(1, 12) k \;
GRANT SELECT (n, val, grp), INSERT (n, val), UPDATE (val) ON sec_p TO rb_forger;
CREATE TABLE sec_q (n int PRIMARY KEY, val text, grp int, secret text) \;
INSERT INTO sec_q SELECT k, 'v' || k, k % 3, 's' || k FROM generate_series(1, 12) k \;
GRANT SELECT (n, val, grp), INSERT (n, val), UPDATE (val) ON sec_q TO rb_forger;
SELECT rowbranch.enable('sec');
SELECT rowbranch.create_branch('f');
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_forger;
INSERT INTO sec AS t (n, val) VALUES (2, 'x') ON CONFLICT (n) DO UPDATE SET val = (SELECT max(i.secret) AS rowbranch_paired FROM sec i) RETURNING t.val;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_forger;
INSERT INTO sec_p AS t (n, val) VALUES (2, 'x') ON CONFLICT (n) DO UPDATE SET val = (SELECT max(i.secret) AS rowbranch_paired FROM sec_p i) RETURNING t.val;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_forger;
UPDATE sec t SET val = 'k' FROM groups rowbranch_key WHERE t.grp = rowbranch_key.grp AND t.val = 'v4' RETURNING t.val;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_forger;
UPDATE sec_p t SET val = 'k' FROM groups rowbranch_key WHERE t.grp = rowbranch_key.grp AND t.val = 'v4' RETURNING t.val;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_forger;
INSERT INTO sec AS t (n, val) VALUES (2, 'x') ON CONFLICT (n) DO UPDATE SET val = (SELECT max(i.secret) AS rowbranch_paired FROM sec i) RETURNING t.val;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_forger;
INSERT INTO sec_q AS t (n, val) VALUES (2, 'x') ON CONFLICT (n) DO UPDATE SET val = (SELECT max(i.secret) AS rowbranch_paired FROM sec_q i) RETURNING t.val;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_forger;
UPDATE sec t SET val = 'k' FROM groups rowbranch_key WHERE t.grp = rowbranch_key.grp AND t.val = 'v4' RETURNING t.val;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_forger;
UPDATE sec_q t SET val = 'k' FROM groups rowbranch_key WHERE t.grp = rowbranch_key.grp AND t.val = 'v4' RETURNING t.val;
\c
\set QUIET off
INSERT INTO sec_p SELECT k, 'm', 0, 'm' FROM generate_series(100, 100) AS rowbranch_update_key(k);
\set QUIET on
\c
SELECT n, val FROM sec ORDER BY n;
\c
SET rowbranch.branch = 'f';
SELECT n, val FROM sec ORDER BY n;
\c
SELECT n, val FROM sec_p WHERE n < 100 ORDER BY n;
\c
SELECT n, val FROM sec_q ORDER BY n;
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_forged_names;
DROP OWNED BY rb_forger;
DROP ROLE rb_forger;
