\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, code text NOT NULL, val text, n int, CONSTRAINT shop_code_key UNIQUE (code), CONSTRAINT shop_n_pos CHECK (n > 0));
CREATE UNIQUE INDEX shop_low_u ON shop (lower(code));
CREATE INDEX shop_n_idx ON shop (n);
INSERT INTO shop SELECT k, 'c' || k, 'V' || k, k FROM generate_series(1, 20) k;
COMMENT ON TABLE shop IS 'table of shop';
COMMENT ON COLUMN shop.val IS 'column of shop';
COMMENT ON INDEX shop_pkey IS 'key index of shop';
COMMENT ON INDEX shop_code_key IS 'code index of shop';
COMMENT ON INDEX shop_low_u IS 'low index of shop';
COMMENT ON INDEX shop_n_idx IS 'n index of shop';
COMMENT ON CONSTRAINT shop_pkey ON shop IS 'key constraint of shop';
COMMENT ON CONSTRAINT shop_code_key ON shop IS 'code constraint of shop';
COMMENT ON CONSTRAINT shop_n_pos ON shop IS 'check of shop';
ALTER INDEX shop_pkey SET (fillfactor = 70);
ALTER INDEX shop_code_key SET (fillfactor = 60);
ALTER INDEX shop_low_u SET (fillfactor = 50);
ALTER INDEX shop_n_idx SET (fillfactor = 40);
ALTER INDEX shop_low_u ALTER COLUMN 1 SET STATISTICS 500;
ALTER TABLE shop CLUSTER ON shop_n_idx;
ALTER TABLE shop ALTER COLUMN val SET STORAGE EXTERNAL;
DO $$ BEGIN EXECUTE format('ALTER TABLE shop SET (fillfactor = %s)', ascii('shop') - 40); END $$;
CREATE TABLE twin (id int PRIMARY KEY, code text NOT NULL, val text, n int, CONSTRAINT twin_code_key UNIQUE (code), CONSTRAINT twin_n_pos CHECK (n > 0));
CREATE UNIQUE INDEX twin_low_u ON twin (lower(code));
CREATE INDEX twin_n_idx ON twin (n);
INSERT INTO twin SELECT k, 'c' || k, 'V' || k, k FROM generate_series(1, 20) k;
COMMENT ON TABLE twin IS 'table of twin';
COMMENT ON COLUMN twin.val IS 'column of twin';
COMMENT ON INDEX twin_pkey IS 'key index of twin';
COMMENT ON INDEX twin_code_key IS 'code index of twin';
COMMENT ON INDEX twin_low_u IS 'low index of twin';
COMMENT ON INDEX twin_n_idx IS 'n index of twin';
COMMENT ON CONSTRAINT twin_pkey ON twin IS 'key constraint of twin';
COMMENT ON CONSTRAINT twin_code_key ON twin IS 'code constraint of twin';
COMMENT ON CONSTRAINT twin_n_pos ON twin IS 'check of twin';
ALTER INDEX twin_pkey SET (fillfactor = 70);
ALTER INDEX twin_code_key SET (fillfactor = 60);
ALTER INDEX twin_low_u SET (fillfactor = 50);
ALTER INDEX twin_n_idx SET (fillfactor = 40);
ALTER INDEX twin_low_u ALTER COLUMN 1 SET STATISTICS 500;
ALTER TABLE twin CLUSTER ON twin_n_idx;
ALTER TABLE twin ALTER COLUMN val SET STORAGE EXTERNAL;
DO $$ BEGIN EXECUTE format('ALTER TABLE twin SET (fillfactor = %s)', ascii('twin') - 40); END $$;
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
SELECT description FROM pg_description WHERE description LIKE '% of twin' ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT description FROM pg_description WHERE description LIKE '% of shop' ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT d.description, c.reloptions FROM pg_class c JOIN pg_description d ON d.objoid = c.oid AND d.classoid = 'pg_class'::regclass AND d.objsubid = 0 WHERE d.description LIKE '% index of twin' ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT d.description, c.reloptions FROM pg_class c JOIN pg_description d ON d.objoid = c.oid AND d.classoid = 'pg_class'::regclass AND d.objsubid = 0 WHERE d.description LIKE '% index of shop' ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT max(a.attstattarget) FROM pg_attribute a JOIN pg_description d ON d.objoid = a.attrelid AND d.classoid = 'pg_class'::regclass AND d.objsubid = 0 WHERE d.description = 'low index of twin';
\c
SET client_min_messages = warning;
SELECT max(a.attstattarget) FROM pg_attribute a JOIN pg_description d ON d.objoid = a.attrelid AND d.classoid = 'pg_class'::regclass AND d.objsubid = 0 WHERE d.description = 'low index of shop';
\c
SET client_min_messages = warning;
SELECT obj_description('twin'::regclass, 'pg_class'), col_description('twin'::regclass, 3);
\c
SET client_min_messages = warning;
SELECT obj_description('shop'::regclass, 'pg_class'), col_description('shop'::regclass, 3);
\c
SET client_min_messages = warning;
CLUSTER twin;
\c
SET client_min_messages = warning;
CLUSTER shop;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (30, 'c30', repeat('abc', 4000), 1); SELECT pg_column_compression(val) IS NULL, pg_column_size(val) > 11000 FROM twin WHERE id = 30;
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (30, 'c30', repeat('abc', 4000), 1); SELECT pg_column_compression(val) IS NULL, pg_column_size(val) > 11000 FROM shop WHERE id = 30;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (1030, 'c1030', repeat('abc', 4000), 1); SELECT pg_column_compression(val) IS NULL, pg_column_size(val) > 11000 FROM twin WHERE id = 1030;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (1030, 'c1030', repeat('abc', 4000), 1); SELECT pg_column_compression(val) IS NULL, pg_column_size(val) > 11000 FROM shop WHERE id = 1030;
\c
SET client_min_messages = warning;
SELECT count(*) > 0 FROM pg_class WHERE relkind = 'r' AND reloptions::text LIKE '%fillfactor=' || (ascii('twin') - 40) || '%';
\c
SET client_min_messages = warning;
SELECT count(*) > 0 FROM pg_class WHERE relkind = 'r' AND reloptions::text LIKE '%fillfactor=' || (ascii('shop') - 40) || '%';
\c
SET client_min_messages = warning;
COMMENT ON CONSTRAINT twin_n_pos ON twin IS 'late check of twin';
\c
SET client_min_messages = warning;
COMMENT ON CONSTRAINT shop_n_pos ON shop IS 'late check of shop';
\c
SET client_min_messages = warning;
COMMENT ON COLUMN twin.n IS 'late column of twin';
\c
SET client_min_messages = warning;
COMMENT ON COLUMN shop.n IS 'late column of shop';
\c
SET client_min_messages = warning;
COMMENT ON TABLE twin IS 'late table of twin';
\c
SET client_min_messages = warning;
COMMENT ON TABLE shop IS 'late table of shop';
\c
SET client_min_messages = warning;
COMMENT ON CONSTRAINT twin_nope ON twin IS 'nothing of twin';
\c
SET client_min_messages = warning;
COMMENT ON CONSTRAINT shop_nope ON shop IS 'nothing of shop';
\c
SET client_min_messages = warning;
SELECT description FROM pg_description WHERE description LIKE '% of twin' ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT description FROM pg_description WHERE description LIKE '% of shop' ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT d.description, c.reloptions FROM pg_class c JOIN pg_description d ON d.objoid = c.oid AND d.classoid = 'pg_class'::regclass AND d.objsubid = 0 WHERE d.description LIKE '% index of twin' ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT d.description, c.reloptions FROM pg_class c JOIN pg_description d ON d.objoid = c.oid AND d.classoid = 'pg_class'::regclass AND d.objsubid = 0 WHERE d.description LIKE '% index of shop' ORDER BY 1;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (31, 'C5', 'dup', 1);
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (31, 'C5', 'dup', 1);
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (32, 'c32', 'x', 0);
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (32, 'c32', 'x', 0);
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (1031, 'c1031', 'f', 1) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (1031, 'c1031', 'f', 1) RETURNING id;
\c
SET client_min_messages = warning;
UPDATE twin SET n = n + 1 WHERE id = 2 RETURNING n;
\c
SET client_min_messages = warning;
UPDATE shop SET n = n + 1 WHERE id = 2 RETURNING n;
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
