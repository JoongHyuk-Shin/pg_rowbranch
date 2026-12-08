\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
SET allow_in_place_tablespaces = true;
CREATE TABLESPACE side_shop LOCATION '';
CREATE TABLESPACE side_twin LOCATION '';
\o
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
ALTER TABLE twin ALTER COLUMN val SET STORAGE EXTERNAL;
\c
SET client_min_messages = warning;
ALTER TABLE shop ALTER COLUMN val SET STORAGE EXTERNAL;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (30, repeat('abc', 4000), 1, 1); SELECT pg_column_compression(val) IS NULL, pg_column_size(val) > 11000 FROM twin WHERE id = 30;
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (30, repeat('abc', 4000), 1, 1); SELECT pg_column_compression(val) IS NULL, pg_column_size(val) > 11000 FROM shop WHERE id = 30;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (1030, repeat('abc', 4000), 1, 1); SELECT pg_column_compression(val) IS NULL, pg_column_size(val) > 11000 FROM twin WHERE id = 1030;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (1030, repeat('abc', 4000), 1, 1); SELECT pg_column_compression(val) IS NULL, pg_column_size(val) > 11000 FROM shop WHERE id = 1030;
\c
SET client_min_messages = warning;
ALTER TABLE twin ALTER COLUMN val SET STORAGE EXTENDED;
\c
SET client_min_messages = warning;
ALTER TABLE shop ALTER COLUMN val SET STORAGE EXTENDED;
\c
SET client_min_messages = warning;
ALTER TABLE twin ALTER COLUMN val SET COMPRESSION pglz;
\c
SET client_min_messages = warning;
ALTER TABLE shop ALTER COLUMN val SET COMPRESSION pglz;
\c
SET client_min_messages = warning;
ALTER TABLE twin ALTER COLUMN val SET COMPRESSION default;
\c
SET client_min_messages = warning;
ALTER TABLE shop ALTER COLUMN val SET COMPRESSION default;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (31, repeat('abc', 4000), 1, 1); SELECT pg_column_compression(val), pg_column_size(val) < 1000 FROM twin WHERE id = 31;
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (31, repeat('abc', 4000), 1, 1); SELECT pg_column_compression(val), pg_column_size(val) < 1000 FROM shop WHERE id = 31;
\c
SET client_min_messages = warning;
ALTER TABLE twin ALTER COLUMN n SET STORAGE EXTERNAL;
\c
SET client_min_messages = warning;
ALTER TABLE shop ALTER COLUMN n SET STORAGE EXTERNAL;
\c
SET client_min_messages = warning;
ALTER TABLE twin ALTER COLUMN n SET (n_distinct = 100);
\c
SET client_min_messages = warning;
ALTER TABLE shop ALTER COLUMN n SET (n_distinct = 100);
\c
SET client_min_messages = warning;
ALTER TABLE twin ALTER COLUMN n RESET (n_distinct);
\c
SET client_min_messages = warning;
ALTER TABLE shop ALTER COLUMN n RESET (n_distinct);
\c
SET client_min_messages = warning;
ALTER TABLE twin ALTER COLUMN nope SET (n_distinct = 5);
\c
SET client_min_messages = warning;
ALTER TABLE shop ALTER COLUMN nope SET (n_distinct = 5);
\c
SET client_min_messages = warning;
ALTER TABLE twin CLUSTER ON twin_n_idx;
\c
SET client_min_messages = warning;
ALTER TABLE shop CLUSTER ON shop_n_idx;
\c
SET client_min_messages = warning;
CLUSTER twin;
\c
SET client_min_messages = warning;
CLUSTER shop;
\c
SET client_min_messages = warning;
CLUSTER twin USING twin_pkey;
\c
SET client_min_messages = warning;
CLUSTER shop USING shop_pkey;
\c
SET client_min_messages = warning;
ALTER TABLE twin SET WITHOUT CLUSTER;
\c
SET client_min_messages = warning;
ALTER TABLE shop SET WITHOUT CLUSTER;
\c
SET client_min_messages = warning;
CLUSTER twin;
\c
SET client_min_messages = warning;
CLUSTER shop;
\c
SET client_min_messages = warning;
ALTER TABLE twin CLUSTER ON twin_nope;
\c
SET client_min_messages = warning;
ALTER TABLE shop CLUSTER ON shop_nope;
\c
SET client_min_messages = warning;
ALTER TABLE twin REPLICA IDENTITY FULL;
\c
SET client_min_messages = warning;
ALTER TABLE shop REPLICA IDENTITY FULL;
\c
SET client_min_messages = warning;
ALTER TABLE twin REPLICA IDENTITY USING INDEX twin_pkey;
\c
SET client_min_messages = warning;
ALTER TABLE shop REPLICA IDENTITY USING INDEX shop_pkey;
\c
SET client_min_messages = warning;
ALTER TABLE twin REPLICA IDENTITY USING INDEX twin_n_idx;
\c
SET client_min_messages = warning;
ALTER TABLE shop REPLICA IDENTITY USING INDEX shop_n_idx;
\c
SET client_min_messages = warning;
ALTER TABLE twin REPLICA IDENTITY NOTHING;
\c
SET client_min_messages = warning;
ALTER TABLE shop REPLICA IDENTITY NOTHING;
\c
SET client_min_messages = warning;
ALTER TABLE twin REPLICA IDENTITY DEFAULT;
\c
SET client_min_messages = warning;
ALTER TABLE shop REPLICA IDENTITY DEFAULT;
\c
SET client_min_messages = warning;
ALTER TABLE twin SET ACCESS METHOD heap;
\c
SET client_min_messages = warning;
ALTER TABLE shop SET ACCESS METHOD heap;
\c
SET client_min_messages = warning;
ALTER TABLE twin SET ACCESS METHOD nope;
\c
SET client_min_messages = warning;
ALTER TABLE shop SET ACCESS METHOD nope;
\c
SET client_min_messages = warning;
ALTER TABLE twin SET TABLESPACE side_twin;
\c
SET client_min_messages = warning;
ALTER TABLE shop SET TABLESPACE side_shop;
\c
SET client_min_messages = warning;
SELECT count(*) > 0 FROM pg_class c JOIN pg_tablespace s ON s.oid = c.reltablespace WHERE s.spcname = 'side_twin';
\c
SET client_min_messages = warning;
SELECT count(*) > 0 FROM pg_class c JOIN pg_tablespace s ON s.oid = c.reltablespace WHERE s.spcname = 'side_shop';
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (32, 'in the tablespace', 1, 1) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (32, 'in the tablespace', 1, 1) RETURNING id;
\c
SET client_min_messages = warning;
ALTER TABLE twin SET TABLESPACE pg_default;
\c
SET client_min_messages = warning;
ALTER TABLE shop SET TABLESPACE pg_default;
\c
SET client_min_messages = warning;
SELECT count(*) FROM pg_class c JOIN pg_tablespace s ON s.oid = c.reltablespace WHERE s.spcname = 'side_twin';
\c
SET client_min_messages = warning;
SELECT count(*) FROM pg_class c JOIN pg_tablespace s ON s.oid = c.reltablespace WHERE s.spcname = 'side_shop';
\c
SET client_min_messages = warning;
ALTER TABLE twin SET TABLESPACE nope;
\c
SET client_min_messages = warning;
ALTER TABLE shop SET TABLESPACE nope;
\c
SET client_min_messages = warning;
ALTER TABLE twin SET UNLOGGED;
\c
SET client_min_messages = warning;
ALTER TABLE shop SET UNLOGGED;
\c
SET client_min_messages = warning;
ALTER TABLE twin SET LOGGED;
\c
SET client_min_messages = warning;
ALTER TABLE shop SET LOGGED;
\c
SET client_min_messages = warning;
ALTER TABLE twin ALTER COLUMN val SET STORAGE MAIN, ALTER COLUMN n SET DEFAULT 7, SET (fillfactor = 80);
\c
SET client_min_messages = warning;
ALTER TABLE shop ALTER COLUMN val SET STORAGE MAIN, ALTER COLUMN n SET DEFAULT 7, SET (fillfactor = 80);
\c
SET client_min_messages = warning;
INSERT INTO twin (id, val) VALUES (33, 'default n') RETURNING n;
\c
SET client_min_messages = warning;
INSERT INTO shop (id, val) VALUES (33, 'default n') RETURNING n;
\c
SET client_min_messages = warning;
SET ROLE reader; ALTER TABLE twin ALTER COLUMN val SET STORAGE EXTERNAL;
\c
SET client_min_messages = warning;
SET ROLE reader; ALTER TABLE shop ALTER COLUMN val SET STORAGE EXTERNAL;
\c
SET client_min_messages = warning;
SET ROLE reader; ALTER TABLE twin REPLICA IDENTITY FULL;
\c
SET client_min_messages = warning;
SET ROLE reader; ALTER TABLE shop REPLICA IDENTITY FULL;
\c
SET client_min_messages = warning;
SET ROLE reader; CLUSTER twin USING twin_pkey;
\c
SET client_min_messages = warning;
SET ROLE reader; CLUSTER shop USING shop_pkey;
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
DROP TABLESPACE side_shop;
DROP TABLESPACE side_twin;
DROP OWNED BY keeper, reader, bob;
DROP ROLE keeper, reader, bob;
