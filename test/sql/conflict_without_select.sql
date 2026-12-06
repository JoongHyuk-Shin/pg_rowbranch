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
CREATE TABLE shop (id int PRIMARY KEY, during int4range, code int UNIQUE, note text DEFAULT 'd', CONSTRAINT shop_apart EXCLUDE USING gist (during WITH &&));
INSERT INTO shop VALUES (1, '[1,5)', 10, 'a'), (2, '[10,20)', 20, 'b');
GRANT INSERT ON shop TO bob;
CREATE TABLE shop_cols (id int PRIMARY KEY, code int, note text DEFAULT 'd', CONSTRAINT shop_cols_code_key UNIQUE (code));
INSERT INTO shop_cols VALUES (1, 10, 'a'), (2, 20, 'b');
GRANT INSERT (id, code), SELECT (code) ON shop_cols TO bob;
CREATE TABLE twin (id int PRIMARY KEY, during int4range, code int UNIQUE, note text DEFAULT 'd', CONSTRAINT twin_apart EXCLUDE USING gist (during WITH &&));
INSERT INTO twin VALUES (1, '[1,5)', 10, 'a'), (2, '[10,20)', 20, 'b');
GRANT INSERT ON twin TO bob;
CREATE TABLE twin_cols (id int PRIMARY KEY, code int, note text DEFAULT 'd', CONSTRAINT twin_cols_code_key UNIQUE (code));
INSERT INTO twin_cols VALUES (1, 10, 'a'), (2, 20, 'b');
GRANT INSERT (id, code), SELECT (code) ON twin_cols TO bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
SELECT rowbranch.enable('shop');
SELECT rowbranch.enable('shop_cols');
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
SET SESSION AUTHORIZATION bob; INSERT INTO twin VALUES (9, '[90,95)', 90, 'bob');
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO shop VALUES (9, '[90,95)', 90, 'bob');
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin_cols (id, code) VALUES (9, 90);
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO shop_cols (id, code) VALUES (9, 90);
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin VALUES (3, '[30,40)', 30, 'bob') ON CONFLICT DO NOTHING;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO shop VALUES (3, '[30,40)', 30, 'bob') ON CONFLICT DO NOTHING;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin VALUES (4, '[12,13)', 40, 'bob') ON CONFLICT DO NOTHING;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO shop VALUES (4, '[12,13)', 40, 'bob') ON CONFLICT DO NOTHING;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin VALUES (1, '[50,60)', 50, 'bob') ON CONFLICT DO NOTHING;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO shop VALUES (1, '[50,60)', 50, 'bob') ON CONFLICT DO NOTHING;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin VALUES (4, '[60,70)', 40, 'bob') ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO shop VALUES (4, '[60,70)', 40, 'bob') ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin_cols (id, code) VALUES (3, 30) ON CONFLICT ON CONSTRAINT twin_cols_code_key DO NOTHING;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO shop_cols (id, code) VALUES (3, 30) ON CONFLICT ON CONSTRAINT shop_cols_code_key DO NOTHING;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin_cols (id, code) VALUES (4, 10) ON CONFLICT ON CONSTRAINT twin_cols_code_key DO NOTHING;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO shop_cols (id, code) VALUES (4, 10) ON CONFLICT ON CONSTRAINT shop_cols_code_key DO NOTHING;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin_cols (id, code) VALUES (4, 40) ON CONFLICT (code) DO NOTHING;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO shop_cols (id, code) VALUES (4, 40) ON CONFLICT (code) DO NOTHING;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin_cols (id, code, note) VALUES (5, 50, 'no') ON CONFLICT ON CONSTRAINT twin_cols_code_key DO NOTHING;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO shop_cols (id, code, note) VALUES (5, 50, 'no') ON CONFLICT ON CONSTRAINT shop_cols_code_key DO NOTHING;
\c
SET client_min_messages = warning;
SELECT id, code, note FROM twin_cols WHERE id IN (3, 4, 5) ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, code, note FROM shop_cols WHERE id IN (3, 4, 5) ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin VALUES (5, '[70,80)', 70, 'bob') ON CONFLICT DO NOTHING;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob; INSERT INTO shop VALUES (5, '[70,80)', 70, 'bob') ON CONFLICT DO NOTHING;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin VALUES (6, '[2,3)', 60, 'bob') ON CONFLICT DO NOTHING;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob; INSERT INTO shop VALUES (6, '[2,3)', 60, 'bob') ON CONFLICT DO NOTHING;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin_cols (id, code) VALUES (7, 20) ON CONFLICT ON CONSTRAINT twin_cols_code_key DO NOTHING;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob; INSERT INTO shop_cols (id, code) VALUES (7, 20) ON CONFLICT ON CONSTRAINT shop_cols_code_key DO NOTHING;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin_cols (id, code) VALUES (8, 80) ON CONFLICT ON CONSTRAINT twin_cols_code_key DO NOTHING;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob; INSERT INTO shop_cols (id, code) VALUES (8, 80) ON CONFLICT ON CONSTRAINT shop_cols_code_key DO NOTHING;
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
SELECT to_jsonb(r) FROM twin_cols r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shop_cols r ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE twin, twin_cols, shop, shop_cols;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP FUNCTION keeper_only(integer);
DROP OWNED BY keeper, reader, bob;
DROP ROLE keeper, reader, bob;
