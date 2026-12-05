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
CREATE TABLE shop (id int PRIMARY KEY, a int NOT NULL, note text);
INSERT INTO shop SELECT k, k * 10, 'n' || k FROM generate_series(1, 8) k;
CREATE SEQUENCE shop_ticks;
ALTER TABLE shop ENABLE ROW LEVEL SECURITY;
CREATE POLICY shop_see ON shop FOR SELECT USING (true);
CREATE POLICY shop_add ON shop FOR INSERT WITH CHECK (a < 1000);
CREATE POLICY shop_change ON shop FOR UPDATE USING (a < 100) WITH CHECK (a < 120);
GRANT SELECT, INSERT, UPDATE ON shop TO bob;
GRANT USAGE ON SEQUENCE shop_ticks TO bob;
CREATE TABLE twin (id int PRIMARY KEY, a int NOT NULL, note text);
INSERT INTO twin SELECT k, k * 10, 'n' || k FROM generate_series(1, 8) k;
CREATE SEQUENCE twin_ticks;
ALTER TABLE twin ENABLE ROW LEVEL SECURITY;
CREATE POLICY twin_see ON twin FOR SELECT USING (true);
CREATE POLICY twin_add ON twin FOR INSERT WITH CHECK (a < 1000);
CREATE POLICY twin_change ON twin FOR UPDATE USING (a < 100) WITH CHECK (a < 120);
GRANT SELECT, INSERT, UPDATE ON twin TO bob;
GRANT USAGE ON SEQUENCE twin_ticks TO bob;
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
SET SESSION AUTHORIZATION bob; INSERT INTO twin (id, a, note) VALUES (1, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = 50 + floor(random())::int RETURNING id, a;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO shop (id, a, note) VALUES (1, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = 50 + floor(random())::int RETURNING id, a;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin (id, a, note) VALUES (2, 1, 'x') ON CONFLICT (id) DO UPDATE SET note = 'late ' || (clock_timestamp() > timestamptz '2020-01-01')::text RETURNING id, note;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO shop (id, a, note) VALUES (2, 1, 'x') ON CONFLICT (id) DO UPDATE SET note = 'late ' || (clock_timestamp() > timestamptz '2020-01-01')::text RETURNING id, note;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin (id, a, note) VALUES (3, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = nextval('twin_ticks')::int RETURNING id, a;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO shop (id, a, note) VALUES (3, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = nextval('shop_ticks')::int RETURNING id, a;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin (id, a, note) VALUES (4, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = 200 + floor(random())::int;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO shop (id, a, note) VALUES (4, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = 200 + floor(random())::int;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin (id, a, note) VALUES (30, 30, 'new') ON CONFLICT (id) DO UPDATE SET a = floor(random())::int RETURNING id, a;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO shop (id, a, note) VALUES (30, 30, 'new') ON CONFLICT (id) DO UPDATE SET a = floor(random())::int RETURNING id, a;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin (id, a, note) VALUES (5, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = twin.a + floor(random())::int, note = excluded.note RETURNING id, a, note;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO shop (id, a, note) VALUES (5, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = shop.a + floor(random())::int, note = excluded.note RETURNING id, a, note;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin (id, a, note) VALUES (5, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = 51 RETURNING id, a;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO shop (id, a, note) VALUES (5, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = 51 RETURNING id, a;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; UPDATE twin SET a = 52 + floor(random())::int WHERE id = 5 RETURNING id, a;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; UPDATE shop SET a = 52 + floor(random())::int WHERE id = 5 RETURNING id, a;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin (id, a, note) VALUES (6, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = 60 + floor(random())::int RETURNING id, a;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob; INSERT INTO shop (id, a, note) VALUES (6, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = 60 + floor(random())::int RETURNING id, a;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin (id, a, note) VALUES (7, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = nextval('twin_ticks')::int RETURNING id, a;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob; INSERT INTO shop (id, a, note) VALUES (7, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = nextval('shop_ticks')::int RETURNING id, a;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin (id, a, note) VALUES (8, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = 300 + floor(random())::int;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob; INSERT INTO shop (id, a, note) VALUES (8, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = 300 + floor(random())::int;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin (id, a, note) VALUES (31, 31, 'f new') ON CONFLICT (id) DO UPDATE SET a = floor(random())::int RETURNING id, a;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob; INSERT INTO shop (id, a, note) VALUES (31, 31, 'f new') ON CONFLICT (id) DO UPDATE SET a = floor(random())::int RETURNING id, a;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin (id, a, note) VALUES (31, 31, 'again') ON CONFLICT (id) DO UPDATE SET a = 31 + floor(random())::int, note = excluded.note RETURNING id, a, note;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob; INSERT INTO shop (id, a, note) VALUES (31, 31, 'again') ON CONFLICT (id) DO UPDATE SET a = 31 + floor(random())::int, note = excluded.note RETURNING id, a, note;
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
DROP SEQUENCE IF EXISTS shop_ticks, twin_ticks;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP FUNCTION keeper_only(integer);
DROP OWNED BY keeper, reader, bob;
DROP ROLE keeper, reader, bob;
