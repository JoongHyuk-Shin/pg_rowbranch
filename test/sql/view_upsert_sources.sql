\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, code int, tag text, CONSTRAINT shop_code UNIQUE (code));
INSERT INTO shop SELECT k, k * 10, 't' || k FROM generate_series(1, 5) k;
CREATE TABLE twin (id int PRIMARY KEY, code int, tag text, CONSTRAINT twin_code UNIQUE (code));
INSERT INTO twin SELECT k, k * 10, 't' || k FROM generate_series(1, 5) k;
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
CREATE VIEW twin_v AS SELECT * FROM twin;
\c
SET client_min_messages = warning;
CREATE VIEW shop_v AS SELECT * FROM shop;
\c
SET client_min_messages = warning;
INSERT INTO twin_v (id, code) VALUES (20, (SELECT 200)) ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shop_v (id, code) VALUES (20, (SELECT 200)) ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin_v (id, code) VALUES (1, (SELECT 999)) ON CONFLICT (id) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shop_v (id, code) VALUES (1, (SELECT 999)) ON CONFLICT (id) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin_v (id, code, tag) VALUES (2, 21, (SELECT 'sub')) ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING id, code, tag;
\c
SET client_min_messages = warning;
INSERT INTO shop_v (id, code, tag) VALUES (2, 21, (SELECT 'sub')) ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING id, code, tag;
\c
SET client_min_messages = warning;
WITH src AS (SELECT 21 AS id, 210 AS code) INSERT INTO twin_v (id, code) SELECT id, code FROM src ON CONFLICT (code) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
WITH src AS (SELECT 21 AS id, 210 AS code) INSERT INTO shop_v (id, code) SELECT id, code FROM src ON CONFLICT (code) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin_v (id, code) WITH src AS (SELECT 22 AS id, 30 AS code) SELECT id, code FROM src ON CONFLICT (code) DO UPDATE SET tag = 'with' RETURNING id, code, tag;
\c
SET client_min_messages = warning;
INSERT INTO shop_v (id, code) WITH src AS (SELECT 22 AS id, 30 AS code) SELECT id, code FROM src ON CONFLICT (code) DO UPDATE SET tag = 'with' RETURNING id, code, tag;
\c
SET client_min_messages = warning;
INSERT INTO twin_v (id, code) VALUES (1001, (SELECT 10010)) ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop_v (id, code) VALUES (1001, (SELECT 10010)) ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
WITH src AS (SELECT 4 AS id, 40 AS code) INSERT INTO twin_v (id, code, tag) SELECT id, code, 'f' FROM src ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING id, tag;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
WITH src AS (SELECT 4 AS id, 40 AS code) INSERT INTO shop_v (id, code, tag) SELECT id, code, 'f' FROM src ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING id, tag;
\c
SET client_min_messages = warning;
INSERT INTO twin_v (id, code) SELECT id + 2000, code + 20000 FROM twin WHERE id IN (SELECT 5) ON CONFLICT (code) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop_v (id, code) SELECT id + 2000, code + 20000 FROM shop WHERE id IN (SELECT 5) ON CONFLICT (code) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin_v (id, code) VALUES (23, 230) ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shop_v (id, code) VALUES (23, 230) ON CONFLICT DO NOTHING RETURNING id;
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
DROP VIEW twin_v, shop_v;
DROP TABLE twin, shop;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
