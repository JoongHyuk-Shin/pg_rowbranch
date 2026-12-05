\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TYPE shop_mark AS ENUM ('10', '20', '30', '40');
CREATE FUNCTION shop_num(m shop_mark) RETURNS int LANGUAGE sql IMMUTABLE AS $$ SELECT (m::text)::int $$;
CREATE CAST (shop_mark AS int) WITH FUNCTION shop_num(shop_mark) AS IMPLICIT;
CREATE TABLE shop (id shop_mark PRIMARY KEY, note text);
INSERT INTO shop VALUES ('10', 'a'), ('20', 'b');
CREATE TYPE twin_mark AS ENUM ('10', '20', '30', '40');
CREATE FUNCTION twin_num(m twin_mark) RETURNS int LANGUAGE sql IMMUTABLE AS $$ SELECT (m::text)::int $$;
CREATE CAST (twin_mark AS int) WITH FUNCTION twin_num(twin_mark) AS IMPLICIT;
CREATE TABLE twin (id twin_mark PRIMARY KEY, note text);
INSERT INTO twin VALUES ('10', 'a'), ('20', 'b');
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
INSERT INTO twin VALUES ('30', 'c') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES ('30', 'c') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES ('40', 'd') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES ('40', 'd') RETURNING id;
\c
SET client_min_messages = warning;
UPDATE twin SET note = 'A' WHERE id = '10' RETURNING id, note;
\c
SET client_min_messages = warning;
UPDATE shop SET note = 'A' WHERE id = '10' RETURNING id, note;
\c
SET client_min_messages = warning;
UPDATE twin SET note = 'B' WHERE id = '20' RETURNING id, note;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop SET note = 'B' WHERE id = '20' RETURNING id, note;
\c
SET client_min_messages = warning;
DELETE FROM twin WHERE id = '30' RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM shop WHERE id = '30' RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES ('10', 'dup');
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES ('10', 'dup');
\c
SET client_min_messages = warning;
SELECT id + 1 FROM twin WHERE id = '20';
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id + 1 FROM shop WHERE id = '20';
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES ('30', 'again') ON CONFLICT (id) DO UPDATE SET note = 'up' RETURNING id, note;
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES ('30', 'again') ON CONFLICT (id) DO UPDATE SET note = 'up' RETURNING id, note;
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
DROP CAST (shop_mark AS integer);
DROP CAST (twin_mark AS integer);
DROP FUNCTION shop_num(shop_mark), twin_num(twin_mark);
DROP TYPE shop_mark, twin_mark;
