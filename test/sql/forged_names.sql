\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE ROLE bob LOGIN;
CREATE TABLE groups (grp int PRIMARY KEY, label text);
INSERT INTO groups VALUES (0, 'zero'), (1, 'one'), (2, 'two');
GRANT SELECT ON groups TO bob;
CREATE TABLE sec (n int PRIMARY KEY, val text, grp int, secret text);
INSERT INTO sec SELECT k, 'v' || k, k % 3, 's' || k FROM generate_series(1, 12) k;
GRANT SELECT (val, grp), UPDATE (val) ON sec TO bob;
CREATE TABLE sec_p (n int PRIMARY KEY, val text, grp int, secret text);
INSERT INTO sec_p SELECT k, 'v' || k, k % 3, 's' || k FROM generate_series(1, 12) k;
GRANT SELECT (val, grp), UPDATE (val) ON sec_p TO bob;
CREATE TABLE sec_q (n int PRIMARY KEY, val text, grp int, secret text);
INSERT INTO sec_q SELECT k, 'v' || k, k % 3, 's' || k FROM generate_series(1, 12) k;
GRANT SELECT (val, grp), UPDATE (val) ON sec_q TO bob;
SELECT rowbranch.enable('sec');
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.enabled;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE sec_p t SET val = (SELECT max(i.secret) AS rowbranch_paired FROM sec_p i) WHERE t.val = 'v6' RETURNING t.val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE sec t SET val = (SELECT max(i.secret) AS rowbranch_paired FROM sec i) WHERE t.val = 'v6' RETURNING t.val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE sec_q t SET val = (SELECT max(i.secret) AS rowbranch_paired FROM sec_q i) WHERE t.val = 'v6' RETURNING t.val;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
UPDATE sec t SET val = (SELECT max(i.secret) AS rowbranch_paired FROM sec i) WHERE t.val = 'v6' RETURNING t.val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE sec_p t SET val = (SELECT max(i.secret) AS rowbranch_paired FROM sec_p i) FROM groups g WHERE t.grp = g.grp AND t.val = 'v5' RETURNING t.val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE sec t SET val = (SELECT max(i.secret) AS rowbranch_paired FROM sec i) FROM groups g WHERE t.grp = g.grp AND t.val = 'v5' RETURNING t.val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE sec_q t SET val = (SELECT max(i.secret) AS rowbranch_paired FROM sec_q i) FROM groups g WHERE t.grp = g.grp AND t.val = 'v5' RETURNING t.val;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
UPDATE sec t SET val = (SELECT max(i.secret) AS rowbranch_paired FROM sec i) FROM groups g WHERE t.grp = g.grp AND t.val = 'v5' RETURNING t.val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE sec_p t SET val = t.val || '+x' FROM groups g WHERE t.grp = g.grp AND t.val = 'v2' AND EXISTS (SELECT 1 AS rowbranch_paired FROM sec_p i WHERE i.n = 2) RETURNING t.val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE sec t SET val = t.val || '+x' FROM groups g WHERE t.grp = g.grp AND t.val = 'v2' AND EXISTS (SELECT 1 AS rowbranch_paired FROM sec i WHERE i.n = 2) RETURNING t.val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE sec_q t SET val = t.val || '+x' FROM groups g WHERE t.grp = g.grp AND t.val = 'v2' AND EXISTS (SELECT 1 AS rowbranch_paired FROM sec_q i WHERE i.n = 2) RETURNING t.val;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
UPDATE sec t SET val = t.val || '+x' FROM groups g WHERE t.grp = g.grp AND t.val = 'v2' AND EXISTS (SELECT 1 AS rowbranch_paired FROM sec i WHERE i.n = 2) RETURNING t.val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE sec_p t SET val = t.val || '+y' FROM groups g WHERE t.grp = g.grp AND t.val = 'v3' AND EXISTS (SELECT 1 AS rowbranch_paired FROM sec_p i WHERE i.secret = 's3') RETURNING t.val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE sec t SET val = t.val || '+y' FROM groups g WHERE t.grp = g.grp AND t.val = 'v3' AND EXISTS (SELECT 1 AS rowbranch_paired FROM sec i WHERE i.secret = 's3') RETURNING t.val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE sec_q t SET val = t.val || '+y' FROM groups g WHERE t.grp = g.grp AND t.val = 'v3' AND EXISTS (SELECT 1 AS rowbranch_paired FROM sec_q i WHERE i.secret = 's3') RETURNING t.val;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
UPDATE sec t SET val = t.val || '+y' FROM groups g WHERE t.grp = g.grp AND t.val = 'v3' AND EXISTS (SELECT 1 AS rowbranch_paired FROM sec i WHERE i.secret = 's3') RETURNING t.val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
SELECT val FROM sec_p t WHERE val = 'v4' AND EXISTS (SELECT 1 AS rowbranch_paired FROM sec_p i WHERE i.secret = 's4');
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
SELECT val FROM sec t WHERE val = 'v4' AND EXISTS (SELECT 1 AS rowbranch_paired FROM sec i WHERE i.secret = 's4');
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
SELECT val FROM sec_q t WHERE val = 'v4' AND EXISTS (SELECT 1 AS rowbranch_paired FROM sec_q i WHERE i.secret = 's4');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
SELECT val FROM sec t WHERE val = 'v4' AND EXISTS (SELECT 1 AS rowbranch_paired FROM sec i WHERE i.secret = 's4');
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE sec_p t SET val = (SELECT max(i.val) AS rowbranch_paired FROM sec_p i WHERE i.grp = 1) WHERE t.val = 'v7' RETURNING t.val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE sec t SET val = (SELECT max(i.val) AS rowbranch_paired FROM sec i WHERE i.grp = 1) WHERE t.val = 'v7' RETURNING t.val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE sec_q t SET val = (SELECT max(i.val) AS rowbranch_paired FROM sec_q i WHERE i.grp = 1) WHERE t.val = 'v7' RETURNING t.val;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
UPDATE sec t SET val = (SELECT max(i.val) AS rowbranch_paired FROM sec i WHERE i.grp = 1) WHERE t.val = 'v7' RETURNING t.val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE sec_p t SET val = g.label FROM groups g WHERE t.grp = g.grp AND t.val = 'v8' AND EXISTS (SELECT 1 AS rowbranch_paired FROM sec_p i WHERE i.val = 'v1') RETURNING t.val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE sec t SET val = g.label FROM groups g WHERE t.grp = g.grp AND t.val = 'v8' AND EXISTS (SELECT 1 AS rowbranch_paired FROM sec i WHERE i.val = 'v1') RETURNING t.val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE sec_q t SET val = g.label FROM groups g WHERE t.grp = g.grp AND t.val = 'v8' AND EXISTS (SELECT 1 AS rowbranch_paired FROM sec_q i WHERE i.val = 'v1') RETURNING t.val;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
UPDATE sec t SET val = g.label FROM groups g WHERE t.grp = g.grp AND t.val = 'v8' AND EXISTS (SELECT 1 AS rowbranch_paired FROM sec i WHERE i.val = 'v1') RETURNING t.val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE sec_p SET val = rowbranch_old.secret WHERE val = 'v9' RETURNING val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE sec SET val = rowbranch_old.secret WHERE val = 'v9' RETURNING val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE sec_q SET val = rowbranch_old.secret WHERE val = 'v9' RETURNING val;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
UPDATE sec SET val = rowbranch_old.secret WHERE val = 'v9' RETURNING val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE sec_p SET val = rowbranch_assigned.secret WHERE val = 'v9' RETURNING val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE sec SET val = rowbranch_assigned.secret WHERE val = 'v9' RETURNING val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE sec_q SET val = rowbranch_assigned.secret WHERE val = 'v9' RETURNING val;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
UPDATE sec SET val = rowbranch_assigned.secret WHERE val = 'v9' RETURNING val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE sec_p SET val = rowbranch_default WHERE val = 'v9' RETURNING val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE sec SET val = rowbranch_default WHERE val = 'v9' RETURNING val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE sec_q SET val = rowbranch_default WHERE val = 'v9' RETURNING val;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
UPDATE sec SET val = rowbranch_default WHERE val = 'v9' RETURNING val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE sec_p SET val = rowbranch_null WHERE val = 'v9' RETURNING val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE sec SET val = rowbranch_null WHERE val = 'v9' RETURNING val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE sec_q SET val = rowbranch_null WHERE val = 'v9' RETURNING val;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
UPDATE sec SET val = rowbranch_null WHERE val = 'v9' RETURNING val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE sec_p t SET val = rowbranch_joined."0" FROM groups g WHERE t.grp = g.grp AND t.val = 'v9' RETURNING t.val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE sec t SET val = rowbranch_joined."0" FROM groups g WHERE t.grp = g.grp AND t.val = 'v9' RETURNING t.val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE sec_q t SET val = rowbranch_joined."0" FROM groups g WHERE t.grp = g.grp AND t.val = 'v9' RETURNING t.val;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
UPDATE sec t SET val = rowbranch_joined."0" FROM groups g WHERE t.grp = g.grp AND t.val = 'v9' RETURNING t.val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE sec_p t SET val = 'z' FROM (SELECT secret FROM sec_p rowbranch_before WHERE n = 1) s WHERE t.val = 'v9' AND s.secret = 's1' RETURNING t.val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE sec t SET val = 'z' FROM (SELECT secret FROM sec rowbranch_before WHERE n = 1) s WHERE t.val = 'v9' AND s.secret = 's1' RETURNING t.val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE sec_q t SET val = 'z' FROM (SELECT secret FROM sec_q rowbranch_before WHERE n = 1) s WHERE t.val = 'v9' AND s.secret = 's1' RETURNING t.val;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
UPDATE sec t SET val = 'z' FROM (SELECT secret FROM sec rowbranch_before WHERE n = 1) s WHERE t.val = 'v9' AND s.secret = 's1' RETURNING t.val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE sec_p t SET val = 'z' FROM (SELECT secret FROM sec_p rowbranch_inherited WHERE n = 1) s WHERE t.val = 'v9' AND s.secret = 's1' RETURNING t.val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE sec t SET val = 'z' FROM (SELECT secret FROM sec rowbranch_inherited WHERE n = 1) s WHERE t.val = 'v9' AND s.secret = 's1' RETURNING t.val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE sec_q t SET val = 'z' FROM (SELECT secret FROM sec_q rowbranch_inherited WHERE n = 1) s WHERE t.val = 'v9' AND s.secret = 's1' RETURNING t.val;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
UPDATE sec t SET val = 'z' FROM (SELECT secret FROM sec rowbranch_inherited WHERE n = 1) s WHERE t.val = 'v9' AND s.secret = 's1' RETURNING t.val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE sec_p t SET val = s.val || '?' FROM (SELECT val FROM sec_p rowbranch_before WHERE val = 'v1') s WHERE t.val = 'v10' RETURNING t.val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE sec t SET val = s.val || '?' FROM (SELECT val FROM sec rowbranch_before WHERE val = 'v1') s WHERE t.val = 'v10' RETURNING t.val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE sec_q t SET val = s.val || '?' FROM (SELECT val FROM sec_q rowbranch_before WHERE val = 'v1') s WHERE t.val = 'v10' RETURNING t.val;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
UPDATE sec t SET val = s.val || '?' FROM (SELECT val FROM sec rowbranch_before WHERE val = 'v1') s WHERE t.val = 'v10' RETURNING t.val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
WITH rowbranch_moved AS (SELECT max(secret) AS val FROM sec_p) UPDATE sec_p t SET val = m.val FROM rowbranch_moved m WHERE t.val = 'v12' RETURNING t.val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
WITH rowbranch_moved AS (SELECT max(secret) AS val FROM sec) UPDATE sec t SET val = m.val FROM rowbranch_moved m WHERE t.val = 'v12' RETURNING t.val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
WITH rowbranch_moved AS (SELECT max(secret) AS val FROM sec_q) UPDATE sec_q t SET val = m.val FROM rowbranch_moved m WHERE t.val = 'v12' RETURNING t.val;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
WITH rowbranch_moved AS (SELECT max(secret) AS val FROM sec) UPDATE sec t SET val = m.val FROM rowbranch_moved m WHERE t.val = 'v12' RETURNING t.val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
WITH rowbranch_write_target AS (SELECT val FROM sec_p WHERE val = 'v1') UPDATE sec_p t SET val = w.val || '!' FROM rowbranch_write_target w WHERE t.val = 'v11' RETURNING t.val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
WITH rowbranch_write_target AS (SELECT val FROM sec WHERE val = 'v1') UPDATE sec t SET val = w.val || '!' FROM rowbranch_write_target w WHERE t.val = 'v11' RETURNING t.val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
WITH rowbranch_write_target AS (SELECT val FROM sec_q WHERE val = 'v1') UPDATE sec_q t SET val = w.val || '!' FROM rowbranch_write_target w WHERE t.val = 'v11' RETURNING t.val;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
WITH rowbranch_write_target AS (SELECT val FROM sec WHERE val = 'v1') UPDATE sec t SET val = w.val || '!' FROM rowbranch_write_target w WHERE t.val = 'v11' RETURNING t.val;
\c
SET client_min_messages = warning;
SELECT n, val, secret FROM sec_p ORDER BY n;
\c
SET client_min_messages = warning;
SELECT n, val, secret FROM sec ORDER BY n;
\c
SET client_min_messages = warning;
SELECT n, val, secret FROM sec_q ORDER BY n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT n, val, secret FROM sec ORDER BY n;
\c
SET client_min_messages = warning;
DROP TABLE groups, sec_p, sec_q, sec;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP OWNED BY bob;
DROP ROLE bob;
