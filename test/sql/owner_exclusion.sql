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
SET ROLE reader; ALTER TABLE twin ADD CONSTRAINT twin_n_excl EXCLUDE (n WITH =);
\c
SET client_min_messages = warning;
SET ROLE reader; ALTER TABLE shop ADD CONSTRAINT shop_n_excl EXCLUDE (n WITH =);
\c
SET client_min_messages = warning;
SET ROLE reader; INSERT INTO twin VALUES (20, 'x', 1) RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE reader; INSERT INTO shop VALUES (20, 'x', 1) RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE reader; INSERT INTO twin VALUES (1001, 'f', 2) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE reader; INSERT INTO shop VALUES (1001, 'f', 2) RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE reader; ALTER TABLE twin ADD CONSTRAINT twin_n_part EXCLUDE (n WITH =) WHERE (n > 100);
\c
SET client_min_messages = warning;
SET ROLE reader; ALTER TABLE shop ADD CONSTRAINT shop_n_part EXCLUDE (n WITH =) WHERE (n > 100);
\c
SET client_min_messages = warning;
SET ROLE reader; ALTER TABLE twin ADD CONSTRAINT twin_val_hash EXCLUDE USING hash (val WITH =);
\c
SET client_min_messages = warning;
SET ROLE reader; ALTER TABLE shop ADD CONSTRAINT shop_val_hash EXCLUDE USING hash (val WITH =);
\c
SET client_min_messages = warning;
SET ROLE reader; ALTER TABLE twin ADD COLUMN during int4range, ADD CONSTRAINT twin_during_excl EXCLUDE USING gist (during WITH &&);
\c
SET client_min_messages = warning;
SET ROLE reader; ALTER TABLE shop ADD COLUMN during int4range, ADD CONSTRAINT shop_during_excl EXCLUDE USING gist (during WITH &&);
\c
SET client_min_messages = warning;
SET ROLE reader; SELECT count(*) FROM twin WHERE n = 1;
\c
SET client_min_messages = warning;
SET ROLE reader; SELECT count(*) FROM shop WHERE n = 1;
\c
SET client_min_messages = warning;
GRANT CREATE ON SCHEMA public TO reader;
\c
SET client_min_messages = warning;
GRANT CREATE ON SCHEMA public TO reader;
\c
SET client_min_messages = warning;
SET ROLE reader; ALTER TABLE twin ADD CONSTRAINT twin_val_excl EXCLUDE (lower(val) WITH =);
\c
SET client_min_messages = warning;
SET ROLE reader; ALTER TABLE shop ADD CONSTRAINT shop_val_excl EXCLUDE (lower(val) WITH =);
\c
SET client_min_messages = warning;
SET ROLE reader; INSERT INTO twin VALUES (21, 'V1', 50);
\c
SET client_min_messages = warning;
SET ROLE reader; INSERT INTO shop VALUES (21, 'V1', 50);
\c
SET client_min_messages = warning;
SET ROLE reader; INSERT INTO twin VALUES (1002, 'V2', 51);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE reader; INSERT INTO shop VALUES (1002, 'V2', 51);
\c
SET client_min_messages = warning;
REVOKE CREATE ON SCHEMA public FROM reader;
\c
SET client_min_messages = warning;
REVOKE CREATE ON SCHEMA public FROM reader;
\c
SET client_min_messages = warning;
SET ROLE reader; ALTER TABLE twin DROP CONSTRAINT twin_val_excl;
\c
SET client_min_messages = warning;
SET ROLE reader; ALTER TABLE shop DROP CONSTRAINT shop_val_excl;
\c
SET client_min_messages = warning;
SET ROLE reader; ALTER TABLE twin ADD CONSTRAINT twin_n_excl2 EXCLUDE (n WITH =);
\c
SET client_min_messages = warning;
SET ROLE reader; ALTER TABLE shop ADD CONSTRAINT shop_n_excl2 EXCLUDE (n WITH =);
\c
SET client_min_messages = warning;
SET ROLE reader; INSERT INTO twin VALUES (22, 'V3', 3) RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE reader; INSERT INTO shop VALUES (22, 'V3', 3) RETURNING id;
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
