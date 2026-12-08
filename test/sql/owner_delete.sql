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
CREATE TABLE shop (id int PRIMARY KEY, qty int NOT NULL CHECK (keeper_only(qty)), n int);
INSERT INTO shop SELECT k, k * 10, k FROM generate_series(1, 20) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON shop TO bob;
CREATE TABLE shop_late (id int PRIMARY KEY, qty int NOT NULL, n int);
INSERT INTO shop_late SELECT k, k * 10, k FROM generate_series(1, 20) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON shop_late TO bob;
CREATE TABLE twin (id int PRIMARY KEY, qty int NOT NULL CHECK (keeper_only(qty)), n int);
INSERT INTO twin SELECT k, k * 10, k FROM generate_series(1, 20) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON twin TO bob;
CREATE TABLE twin_late (id int PRIMARY KEY, qty int NOT NULL, n int);
INSERT INTO twin_late SELECT k, k * 10, k FROM generate_series(1, 20) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON twin_late TO bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
SELECT rowbranch.enable('shop');
SELECT rowbranch.enable('shop_late');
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
ALTER TABLE twin_late ADD CONSTRAINT late_keeper CHECK (keeper_only(qty));
\c
SET client_min_messages = warning;
ALTER TABLE shop_late ADD CONSTRAINT late_keeper CHECK (keeper_only(qty));
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; DELETE FROM twin WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; DELETE FROM shop WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; DELETE FROM twin WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob; DELETE FROM shop WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; DELETE FROM twin WHERE id BETWEEN 6 AND 8;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; DELETE FROM shop WHERE id BETWEEN 6 AND 8;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; MERGE INTO twin d USING (VALUES (9)) s(id) ON d.id = s.id WHEN MATCHED THEN DELETE RETURNING d.id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob; MERGE INTO shop d USING (VALUES (9)) s(id) ON d.id = s.id WHEN MATCHED THEN DELETE RETURNING d.id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; DELETE FROM twin_late WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; DELETE FROM shop_late WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; DELETE FROM twin_late WHERE id IN (4, 5) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob; DELETE FROM shop_late WHERE id IN (4, 5) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; DELETE FROM twin USING twin_late l WHERE l.id = twin.id AND l.n = 12 RETURNING twin.id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; DELETE FROM shop USING shop_late l WHERE l.id = shop.id AND l.n = 12 RETURNING shop.id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; WITH gone AS (DELETE FROM twin WHERE id = 13 RETURNING id) SELECT count(*) FROM gone;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; WITH gone AS (DELETE FROM shop WHERE id = 13 RETURNING id) SELECT count(*) FROM gone;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; PREPARE del(int) AS DELETE FROM twin_late WHERE id = $1 RETURNING id; EXECUTE del(14); EXECUTE del(15);
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; PREPARE del(int) AS DELETE FROM shop_late WHERE id = $1 RETURNING id; EXECUTE del(14); EXECUTE del(15);
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; UPDATE twin SET n = 5 WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; UPDATE shop SET n = 5 WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin VALUES (100, 5, 5) RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO shop VALUES (100, 5, 5) RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; UPDATE twin_late SET n = 5 WHERE id = 6 RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; UPDATE shop_late SET n = 5 WHERE id = 6 RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin_late VALUES (1001, 5, 5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob; INSERT INTO shop_late VALUES (1001, 5, 5);
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin VALUES (101, 5, 5) ON CONFLICT (id) DO NOTHING;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO shop VALUES (101, 5, 5) ON CONFLICT (id) DO NOTHING;
\c
SET client_min_messages = warning;
DELETE FROM twin WHERE id = 16 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM shop WHERE id = 16 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE twin SET qty = 13 WHERE id = 17;
\c
SET client_min_messages = warning;
UPDATE shop SET qty = 13 WHERE id = 17;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (1002, 50, 5) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (1002, 50, 5) RETURNING id;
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
SELECT to_jsonb(r) FROM twin_late r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shop_late r ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE twin, twin_late, shop, shop_late;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP FUNCTION keeper_only(integer);
DROP OWNED BY keeper, reader, bob;
DROP ROLE keeper, reader, bob;
