\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE ROLE keeper;
CREATE ROLE reader;
CREATE ROLE bob LOGIN;
GRANT CREATE, USAGE ON SCHEMA public TO keeper;
CREATE FUNCTION keeper_only(v int) RETURNS boolean LANGUAGE sql IMMUTABLE AS 'SELECT v <> 13';
REVOKE EXECUTE ON FUNCTION keeper_only(int) FROM PUBLIC;
CREATE TABLE shop (id int PRIMARY KEY, val text NOT NULL, n int, grp int);
INSERT INTO shop SELECT k, 'v' || k, k, k % 5 FROM generate_series(1, 20) k;
CREATE TABLE twin (id int PRIMARY KEY, val text NOT NULL, n int, grp int);
INSERT INTO twin SELECT k, 'v' || k, k, k % 5 FROM generate_series(1, 20) k;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
SELECT rowbranch.enable('shop');
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.enabled;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
CREATE INDEX twin_n_idx ON twin (n);
\c
SET client_min_messages = warning;
CREATE INDEX shop_n_idx ON shop (n);
\c
SET client_min_messages = warning;
COMMENT ON INDEX twin_n_idx IS 'by n of twin';
\c
SET client_min_messages = warning;
COMMENT ON INDEX shop_n_idx IS 'by n of shop';
\c
SET client_min_messages = warning;
SELECT count(*) FROM pg_description WHERE description = 'by n of twin' AND classoid = 'pg_class'::regclass;
\c
SET client_min_messages = warning;
SELECT count(*) FROM pg_description WHERE description = 'by n of shop' AND classoid = 'pg_class'::regclass;
\c
SET client_min_messages = warning;
ALTER INDEX twin_n_idx SET (fillfactor = 80);
\c
SET client_min_messages = warning;
ALTER INDEX shop_n_idx SET (fillfactor = 80);
\c
SET client_min_messages = warning;
SELECT c.reloptions FROM pg_class c JOIN pg_description d ON d.objoid = c.oid AND d.classoid = 'pg_class'::regclass AND d.objsubid = 0 WHERE d.description = 'by n of twin';
\c
SET client_min_messages = warning;
SELECT c.reloptions FROM pg_class c JOIN pg_description d ON d.objoid = c.oid AND d.classoid = 'pg_class'::regclass AND d.objsubid = 0 WHERE d.description = 'by n of shop';
\c
SET client_min_messages = warning;
ALTER INDEX twin_n_idx RESET (fillfactor);
\c
SET client_min_messages = warning;
ALTER INDEX shop_n_idx RESET (fillfactor);
\c
SET client_min_messages = warning;
SELECT c.reloptions FROM pg_class c JOIN pg_description d ON d.objoid = c.oid AND d.classoid = 'pg_class'::regclass AND d.objsubid = 0 WHERE d.description = 'by n of twin';
\c
SET client_min_messages = warning;
SELECT c.reloptions FROM pg_class c JOIN pg_description d ON d.objoid = c.oid AND d.classoid = 'pg_class'::regclass AND d.objsubid = 0 WHERE d.description = 'by n of shop';
\c
SET client_min_messages = warning;
ALTER INDEX IF EXISTS twin_nope SET (fillfactor = 80);
\c
SET client_min_messages = warning;
ALTER INDEX IF EXISTS shop_nope SET (fillfactor = 80);
\c
SET client_min_messages = warning;
ALTER INDEX twin_nope SET (fillfactor = 80);
\c
SET client_min_messages = warning;
ALTER INDEX shop_nope SET (fillfactor = 80);
\c
SET client_min_messages = warning;
COMMENT ON INDEX twin_nope IS 'nothing';
\c
SET client_min_messages = warning;
COMMENT ON INDEX shop_nope IS 'nothing';
\c
SET client_min_messages = warning;
COMMENT ON INDEX twin_pkey IS 'the key of twin';
\c
SET client_min_messages = warning;
COMMENT ON INDEX shop_pkey IS 'the key of shop';
\c
SET client_min_messages = warning;
ALTER INDEX twin_pkey SET (fillfactor = 70);
\c
SET client_min_messages = warning;
ALTER INDEX shop_pkey SET (fillfactor = 70);
\c
SET client_min_messages = warning;
SELECT c.reloptions FROM pg_class c JOIN pg_description d ON d.objoid = c.oid AND d.classoid = 'pg_class'::regclass AND d.objsubid = 0 WHERE d.description = 'the key of twin';
\c
SET client_min_messages = warning;
SELECT c.reloptions FROM pg_class c JOIN pg_description d ON d.objoid = c.oid AND d.classoid = 'pg_class'::regclass AND d.objsubid = 0 WHERE d.description = 'the key of shop';
\c
SET client_min_messages = warning;
CREATE INDEX twin_sum_idx ON twin ((n + grp));
\c
SET client_min_messages = warning;
CREATE INDEX shop_sum_idx ON shop ((n + grp));
\c
SET client_min_messages = warning;
ALTER INDEX twin_sum_idx ALTER COLUMN 1 SET STATISTICS 100;
\c
SET client_min_messages = warning;
ALTER INDEX shop_sum_idx ALTER COLUMN 1 SET STATISTICS 100;
\c
SET client_min_messages = warning;
ALTER INDEX twin_n_idx ALTER COLUMN 1 SET STATISTICS 100;
\c
SET client_min_messages = warning;
ALTER INDEX shop_n_idx ALTER COLUMN 1 SET STATISTICS 100;
\c
SET client_min_messages = warning;
ALTER INDEX twin_n_idx SET TABLESPACE pg_default;
\c
SET client_min_messages = warning;
ALTER INDEX shop_n_idx SET TABLESPACE pg_default;
\c
SET client_min_messages = warning;
ALTER INDEX twin_n_idx RENAME TO twin_n2_idx;
\c
SET client_min_messages = warning;
ALTER INDEX shop_n_idx RENAME TO shop_n2_idx;
\c
SET client_min_messages = warning;
SELECT c.reloptions FROM pg_class c JOIN pg_description d ON d.objoid = c.oid AND d.classoid = 'pg_class'::regclass AND d.objsubid = 0 WHERE d.description = 'by n of twin';
\c
SET client_min_messages = warning;
SELECT c.reloptions FROM pg_class c JOIN pg_description d ON d.objoid = c.oid AND d.classoid = 'pg_class'::regclass AND d.objsubid = 0 WHERE d.description = 'by n of shop';
\c
SET client_min_messages = warning;
ALTER INDEX twin_n2_idx SET (fillfactor = 60);
\c
SET client_min_messages = warning;
ALTER INDEX shop_n2_idx SET (fillfactor = 60);
\c
SET client_min_messages = warning;
SELECT c.reloptions FROM pg_class c JOIN pg_description d ON d.objoid = c.oid AND d.classoid = 'pg_class'::regclass AND d.objsubid = 0 WHERE d.description = 'by n of twin';
\c
SET client_min_messages = warning;
SELECT c.reloptions FROM pg_class c JOIN pg_description d ON d.objoid = c.oid AND d.classoid = 'pg_class'::regclass AND d.objsubid = 0 WHERE d.description = 'by n of shop';
\c
SET client_min_messages = warning;
SET ROLE reader; COMMENT ON INDEX twin_pkey IS 'not mine';
\c
SET client_min_messages = warning;
SET ROLE reader; COMMENT ON INDEX shop_pkey IS 'not mine';
\c
SET client_min_messages = warning;
SET ROLE reader; ALTER INDEX twin_pkey SET (fillfactor = 50);
\c
SET client_min_messages = warning;
SET ROLE reader; ALTER INDEX shop_pkey SET (fillfactor = 50);
\c
SET client_min_messages = warning;
COMMENT ON INDEX twin_n2_idx IS NULL;
\c
SET client_min_messages = warning;
COMMENT ON INDEX shop_n2_idx IS NULL;
\c
SET client_min_messages = warning;
SELECT count(*) FROM pg_description WHERE description = 'by n of twin';
\c
SET client_min_messages = warning;
SELECT count(*) FROM pg_description WHERE description = 'by n of shop';
\c
SET client_min_messages = warning;
REINDEX INDEX twin_n2_idx;
\c
SET client_min_messages = warning;
REINDEX INDEX shop_n2_idx;
\c
SET client_min_messages = warning;
DROP INDEX twin_n2_idx;
\c
SET client_min_messages = warning;
DROP INDEX shop_n2_idx;
\c
SET client_min_messages = warning;
COMMENT ON INDEX twin_n2_idx IS 'gone';
\c
SET client_min_messages = warning;
COMMENT ON INDEX shop_n2_idx IS 'gone';
\c
SET client_min_messages = warning;
INSERT INTO twin (id, val, n, grp) VALUES (901, 'end', 1, 1) RETURNING id, val, n, grp;
\c
SET client_min_messages = warning;
INSERT INTO shop (id, val, n, grp) VALUES (901, 'end', 1, 1) RETURNING id, val, n, grp;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, val, n, grp) VALUES (1901, 'end f', 2, 2) RETURNING id, val, n, grp;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop (id, val, n, grp) VALUES (1901, 'end f', 2, 2) RETURNING id, val, n, grp;
\c
SET client_min_messages = warning;
UPDATE twin SET val = val || '!', n = n + 1 WHERE id IN (2, 901) RETURNING id, val, n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE shop SET val = val || '!', n = n + 1 WHERE id IN (2, 901) RETURNING id, val, n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE twin SET val = val || '!' WHERE id = 1901 RETURNING id, val;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop SET val = val || '!' WHERE id = 1901 RETURNING id, val;
\c
SET client_min_messages = warning;
DELETE FROM twin WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM shop WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.merge('f');
\o
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM twin r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shop r ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE twin, shop;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP FUNCTION keeper_only(integer);
DROP OWNED BY keeper, reader, bob;
DROP ROLE keeper, reader, bob;
