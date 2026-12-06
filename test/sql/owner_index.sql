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
CREATE TABLE shop (id int PRIMARY KEY, val text NOT NULL, n int);
INSERT INTO shop SELECT k, 'v' || k, k FROM generate_series(1, 8) k;
ALTER TABLE shop OWNER TO reader;
CREATE TABLE twin (id int PRIMARY KEY, val text NOT NULL, n int);
INSERT INTO twin SELECT k, 'v' || k, k FROM generate_series(1, 8) k;
ALTER TABLE twin OWNER TO reader;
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
SET ROLE reader; CREATE UNIQUE INDEX twin_n_u ON twin (n);
\c
SET client_min_messages = warning;
SET ROLE reader; CREATE UNIQUE INDEX shop_n_u ON shop (n);
\c
SET client_min_messages = warning;
SET ROLE reader; CREATE INDEX twin_n_i ON twin (n);
\c
SET client_min_messages = warning;
SET ROLE reader; CREATE INDEX shop_n_i ON shop (n);
\c
SET client_min_messages = warning;
SET ROLE reader; CREATE INDEX CONCURRENTLY twin_n_c ON twin (n);
\c
SET client_min_messages = warning;
SET ROLE reader; CREATE INDEX CONCURRENTLY shop_n_c ON shop (n);
\c
SET client_min_messages = warning;
SET ROLE reader; CREATE UNIQUE INDEX CONCURRENTLY twin_n_uc ON twin (n);
\c
SET client_min_messages = warning;
SET ROLE reader; CREATE UNIQUE INDEX CONCURRENTLY shop_n_uc ON shop (n);
\c
SET client_min_messages = warning;
SET ROLE reader; CREATE UNIQUE INDEX IF NOT EXISTS twin_n_e ON twin (lower(val)) WHERE n > 0;
\c
SET client_min_messages = warning;
SET ROLE reader; CREATE UNIQUE INDEX IF NOT EXISTS shop_n_e ON shop (lower(val)) WHERE n > 0;
\c
SET client_min_messages = warning;
SET ROLE reader; INSERT INTO twin VALUES (20, 'x', 1) RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE reader; INSERT INTO shop VALUES (20, 'x', 1) RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE reader; INSERT INTO twin VALUES (1001, 'f', 1) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE reader; INSERT INTO shop VALUES (1001, 'f', 1) RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE reader; INSERT INTO twin VALUES (21, 'X', 2) RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE reader; INSERT INTO shop VALUES (21, 'X', 2) RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE reader; ALTER TABLE twin ADD CONSTRAINT twin_val_key UNIQUE (val);
\c
SET client_min_messages = warning;
SET ROLE reader; ALTER TABLE shop ADD CONSTRAINT shop_val_key UNIQUE (val);
\c
SET client_min_messages = warning;
SET ROLE reader; INSERT INTO twin VALUES (22, 'v1', 5);
\c
SET client_min_messages = warning;
SET ROLE reader; INSERT INTO shop VALUES (22, 'v1', 5);
\c
SET client_min_messages = warning;
SET ROLE reader; ALTER TABLE twin DROP CONSTRAINT twin_val_key;
\c
SET client_min_messages = warning;
SET ROLE reader; ALTER TABLE shop DROP CONSTRAINT shop_val_key;
\c
SET client_min_messages = warning;
SET ROLE keeper; CREATE INDEX twin_k ON twin (n);
\c
SET client_min_messages = warning;
SET ROLE keeper; CREATE INDEX shop_k ON shop (n);
\c
SET client_min_messages = warning;
GRANT CREATE ON SCHEMA public TO reader;
\c
SET client_min_messages = warning;
GRANT CREATE ON SCHEMA public TO reader;
\c
SET client_min_messages = warning;
SET ROLE reader; CREATE UNIQUE INDEX twin_val_u ON twin (lower(val), n);
\c
SET client_min_messages = warning;
SET ROLE reader; CREATE UNIQUE INDEX shop_val_u ON shop (lower(val), n);
\c
SET client_min_messages = warning;
SET ROLE reader; INSERT INTO twin VALUES (23, 'V2', 2);
\c
SET client_min_messages = warning;
SET ROLE reader; INSERT INTO shop VALUES (23, 'V2', 2);
\c
SET client_min_messages = warning;
SET ROLE reader; INSERT INTO twin VALUES (1002, 'F', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE reader; INSERT INTO shop VALUES (1002, 'F', 1);
\c
SET client_min_messages = warning;
SET ROLE reader; DROP INDEX twin_val_u;
\c
SET client_min_messages = warning;
SET ROLE reader; DROP INDEX shop_val_u;
\c
SET client_min_messages = warning;
SET ROLE reader; INSERT INTO twin VALUES (24, 'V2', 2) RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE reader; INSERT INTO shop VALUES (24, 'V2', 2) RETURNING id;
\c
SET client_min_messages = warning;
REVOKE CREATE ON SCHEMA public FROM reader;
\c
SET client_min_messages = warning;
REVOKE CREATE ON SCHEMA public FROM reader;
\c
SET client_min_messages = warning;
SET ROLE reader; CREATE INDEX twin_n_z ON twin (n);
\c
SET client_min_messages = warning;
SET ROLE reader; CREATE INDEX shop_n_z ON shop (n);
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
