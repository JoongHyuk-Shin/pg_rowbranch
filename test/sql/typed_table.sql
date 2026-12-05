\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TYPE shop_item AS (id int, code int, note text);
CREATE TABLE shop OF shop_item (PRIMARY KEY (id), code WITH OPTIONS UNIQUE);
INSERT INTO shop VALUES (1, 10, 'a'), (2, 20, 'b'), (3, 30, 'c');
CREATE TYPE twin_item AS (id int, code int, note text);
CREATE TABLE twin OF twin_item (PRIMARY KEY (id), code WITH OPTIONS UNIQUE);
INSERT INTO twin VALUES (1, 10, 'a'), (2, 20, 'b'), (3, 30, 'c');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop');
\o
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (4, 40, 'd') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (4, 40, 'd') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (5, 10, 'dup');
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (5, 10, 'dup');
\c
SET client_min_messages = warning;
UPDATE twin SET note = 'B' WHERE id = 2 RETURNING note;
\c
SET client_min_messages = warning;
UPDATE shop SET note = 'B' WHERE id = 2 RETURNING note;
\c
SET client_min_messages = warning;
ALTER TABLE twin ADD COLUMN extra int;
\c
SET client_min_messages = warning;
ALTER TABLE shop ADD COLUMN extra int;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (1001, 10010, 'f') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (1001, 10010, 'f') RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM twin WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM shop WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SELECT id, code, note FROM twin WHERE id IN (1, 2, 4) ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, code, note FROM shop WHERE id IN (1, 2, 4) ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM twin r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shop r ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE shop, twin;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP TYPE shop_item, twin_item;
