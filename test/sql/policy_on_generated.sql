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
CREATE TABLE shop (id int PRIMARY KEY, a int NOT NULL, note text, s int GENERATED ALWAYS AS (a * 2) STORED);
INSERT INTO shop (id, a, note) SELECT k, k * 10, 'n' || k FROM generate_series(1, 8) k;
ALTER TABLE shop ENABLE ROW LEVEL SECURITY;
CREATE POLICY shop_see ON shop FOR SELECT USING (true);
CREATE POLICY shop_add ON shop FOR INSERT WITH CHECK (s < 1000);
CREATE POLICY shop_change ON shop FOR UPDATE USING (s < 100) WITH CHECK (s < 120);
GRANT SELECT, INSERT, UPDATE ON shop TO bob;
CREATE TABLE twin (id int PRIMARY KEY, a int NOT NULL, note text, s int GENERATED ALWAYS AS (a * 2) STORED);
INSERT INTO twin (id, a, note) SELECT k, k * 10, 'n' || k FROM generate_series(1, 8) k;
ALTER TABLE twin ENABLE ROW LEVEL SECURITY;
CREATE POLICY twin_see ON twin FOR SELECT USING (true);
CREATE POLICY twin_add ON twin FOR INSERT WITH CHECK (s < 1000);
CREATE POLICY twin_change ON twin FOR UPDATE USING (s < 100) WITH CHECK (s < 120);
GRANT SELECT, INSERT, UPDATE ON twin TO bob;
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
SET SESSION AUTHORIZATION bob; INSERT INTO twin (id, a, note) VALUES (1, 1, 'x') ON CONFLICT (id) DO UPDATE SET note = 'hit' RETURNING id, note, s;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO shop (id, a, note) VALUES (1, 1, 'x') ON CONFLICT (id) DO UPDATE SET note = 'hit' RETURNING id, note, s;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin (id, a, note) VALUES (7, 1, 'x') ON CONFLICT (id) DO UPDATE SET note = 'hit';
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO shop (id, a, note) VALUES (7, 1, 'x') ON CONFLICT (id) DO UPDATE SET note = 'hit';
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin (id, a, note) VALUES (2, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = 70;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO shop (id, a, note) VALUES (2, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = 70;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin (id, a, note) VALUES (2, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = 55 RETURNING id, s;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO shop (id, a, note) VALUES (2, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = 55 RETURNING id, s;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin (id, a, note) VALUES (20, 600, 'big') ON CONFLICT (id) DO UPDATE SET note = 'no';
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO shop (id, a, note) VALUES (20, 600, 'big') ON CONFLICT (id) DO UPDATE SET note = 'no';
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin (id, a, note) VALUES (20, 30, 'new') ON CONFLICT (id) DO UPDATE SET note = 'no' RETURNING id, s;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO shop (id, a, note) VALUES (20, 30, 'new') ON CONFLICT (id) DO UPDATE SET note = 'no' RETURNING id, s;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; UPDATE twin SET note = 'u' WHERE id = 3 RETURNING id, s;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; UPDATE shop SET note = 'u' WHERE id = 3 RETURNING id, s;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; UPDATE twin SET note = 'u' WHERE id = 6 RETURNING id, s;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; UPDATE shop SET note = 'u' WHERE id = 6 RETURNING id, s;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin (id, a, note) VALUES (4, 1, 'x') ON CONFLICT (id) DO UPDATE SET note = 'f hit' RETURNING id, note, s;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob; INSERT INTO shop (id, a, note) VALUES (4, 1, 'x') ON CONFLICT (id) DO UPDATE SET note = 'f hit' RETURNING id, note, s;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin (id, a, note) VALUES (8, 1, 'x') ON CONFLICT (id) DO UPDATE SET note = 'f hit';
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob; INSERT INTO shop (id, a, note) VALUES (8, 1, 'x') ON CONFLICT (id) DO UPDATE SET note = 'f hit';
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin (id, a, note) VALUES (5, 1, 'x') ON CONFLICT (id) DO UPDATE SET note = 'f hit';
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob; INSERT INTO shop (id, a, note) VALUES (5, 1, 'x') ON CONFLICT (id) DO UPDATE SET note = 'f hit';
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin (id, a, note) VALUES (4, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = 59 RETURNING id, s;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob; INSERT INTO shop (id, a, note) VALUES (4, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = 59 RETURNING id, s;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin (id, a, note) VALUES (21, 31, 'f new') ON CONFLICT (id) DO UPDATE SET note = 'no' RETURNING id, s;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob; INSERT INTO shop (id, a, note) VALUES (21, 31, 'f new') ON CONFLICT (id) DO UPDATE SET note = 'no' RETURNING id, s;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin (id, a, note) VALUES (21, 31, 'f again') ON CONFLICT (id) DO UPDATE SET note = excluded.note RETURNING id, note, s;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob; INSERT INTO shop (id, a, note) VALUES (21, 31, 'f again') ON CONFLICT (id) DO UPDATE SET note = excluded.note RETURNING id, note, s;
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
