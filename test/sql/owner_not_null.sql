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
CREATE TABLE shop (id int PRIMARY KEY, val text, n int, m int);
INSERT INTO shop SELECT k, 'v' || k, k, k FROM generate_series(1, 12) k;
ALTER TABLE shop OWNER TO keeper;
CREATE TABLE twin (id int PRIMARY KEY, val text, n int, m int);
INSERT INTO twin SELECT k, 'v' || k, k, k FROM generate_series(1, 12) k;
ALTER TABLE twin OWNER TO keeper;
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
SET ROLE keeper; DELETE FROM twin WHERE id = 12 RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE keeper; DELETE FROM shop WHERE id = 12 RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE keeper; ALTER TABLE twin ALTER COLUMN n SET NOT NULL;
\c
SET client_min_messages = warning;
SET ROLE keeper; ALTER TABLE shop ALTER COLUMN n SET NOT NULL;
\c
SET client_min_messages = warning;
SET ROLE keeper; INSERT INTO twin VALUES (20, 'x', NULL, 1);
\c
SET client_min_messages = warning;
SET ROLE keeper; INSERT INTO shop VALUES (20, 'x', NULL, 1);
\c
SET client_min_messages = warning;
SET ROLE keeper; INSERT INTO twin VALUES (1001, 'f', NULL, 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE keeper; INSERT INTO shop VALUES (1001, 'f', NULL, 1);
\c
SET client_min_messages = warning;
SET ROLE keeper; INSERT INTO twin VALUES (1002, 'f', 5, NULL) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE keeper; INSERT INTO shop VALUES (1002, 'f', 5, NULL) RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE keeper; ALTER TABLE twin ALTER COLUMN m SET NOT NULL;
\c
SET client_min_messages = warning;
SET ROLE keeper; ALTER TABLE shop ALTER COLUMN m SET NOT NULL;
\c
SET client_min_messages = warning;
SET ROLE keeper; UPDATE twin SET m = 7 WHERE id = 1002 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE keeper; UPDATE shop SET m = 7 WHERE id = 1002 RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE keeper; ALTER TABLE twin ALTER COLUMN m SET NOT NULL;
\c
SET client_min_messages = warning;
SET ROLE keeper; ALTER TABLE shop ALTER COLUMN m SET NOT NULL;
\c
SET client_min_messages = warning;
SET ROLE keeper; INSERT INTO twin VALUES (20, 'x', 1, NULL);
\c
SET client_min_messages = warning;
SET ROLE keeper; INSERT INTO shop VALUES (20, 'x', 1, NULL);
\c
SET client_min_messages = warning;
SET ROLE keeper; ALTER TABLE twin ALTER COLUMN n DROP NOT NULL;
\c
SET client_min_messages = warning;
SET ROLE keeper; ALTER TABLE shop ALTER COLUMN n DROP NOT NULL;
\c
SET client_min_messages = warning;
SET ROLE keeper; INSERT INTO twin VALUES (1003, 'f', NULL, 1) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE keeper; INSERT INTO shop VALUES (1003, 'f', NULL, 1) RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE keeper; ALTER TABLE twin ADD CONSTRAINT twin_val_nn NOT NULL val;
\c
SET client_min_messages = warning;
SET ROLE keeper; ALTER TABLE shop ADD CONSTRAINT shop_val_nn NOT NULL val;
\c
SET client_min_messages = warning;
SET ROLE keeper; INSERT INTO twin VALUES (21, NULL, 1, 1);
\c
SET client_min_messages = warning;
SET ROLE keeper; INSERT INTO shop VALUES (21, NULL, 1, 1);
\c
SET client_min_messages = warning;
SET ROLE keeper; ALTER TABLE twin ALTER COLUMN m TYPE bigint;
\c
SET client_min_messages = warning;
SET ROLE keeper; ALTER TABLE shop ALTER COLUMN m TYPE bigint;
\c
SET client_min_messages = warning;
SET ROLE keeper; ALTER TABLE twin ADD CONSTRAINT twin_n_nn NOT NULL n NOT VALID;
\c
SET client_min_messages = warning;
SET ROLE keeper; ALTER TABLE shop ADD CONSTRAINT shop_n_nn NOT NULL n NOT VALID;
\c
SET client_min_messages = warning;
SET ROLE keeper; ALTER TABLE twin VALIDATE CONSTRAINT twin_n_nn;
\c
SET client_min_messages = warning;
SET ROLE keeper; ALTER TABLE shop VALIDATE CONSTRAINT shop_n_nn;
\c
SET client_min_messages = warning;
SET ROLE keeper; DELETE FROM twin WHERE id = 1003 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE keeper; DELETE FROM shop WHERE id = 1003 RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE keeper; ALTER TABLE twin VALIDATE CONSTRAINT twin_n_nn;
\c
SET client_min_messages = warning;
SET ROLE keeper; ALTER TABLE shop VALIDATE CONSTRAINT shop_n_nn;
\c
SET client_min_messages = warning;
SET ROLE reader; ALTER TABLE twin ALTER COLUMN val DROP NOT NULL;
\c
SET client_min_messages = warning;
SET ROLE reader; ALTER TABLE shop ALTER COLUMN val DROP NOT NULL;
\c
SET client_min_messages = warning;
SET ROLE keeper; INSERT INTO twin VALUES (22, 'ok', 2, 2) RETURNING *;
\c
SET client_min_messages = warning;
SET ROLE keeper; INSERT INTO shop VALUES (22, 'ok', 2, 2) RETURNING *;
\c
SET client_min_messages = warning;
SET ROLE keeper; INSERT INTO twin VALUES (23, 'no', NULL, 2);
\c
SET client_min_messages = warning;
SET ROLE keeper; INSERT INTO shop VALUES (23, 'no', NULL, 2);
\c
SET client_min_messages = warning;
SET ROLE keeper; INSERT INTO twin VALUES (1004, 'ok', 2, 2) RETURNING *;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE keeper; INSERT INTO shop VALUES (1004, 'ok', 2, 2) RETURNING *;
\c
SET client_min_messages = warning;
SET ROLE keeper; INSERT INTO twin VALUES (1005, 'no', 2, NULL);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE keeper; INSERT INTO shop VALUES (1005, 'no', 2, NULL);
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
