\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE SCHEMA shop_side;
CREATE TABLE shop_side.towns (id int PRIMARY KEY, name text);
INSERT INTO shop_side.towns VALUES (1, 'a'), (2, 'b'), (3, 'c');
CREATE DOMAIN shop_ref AS int;
CREATE ROLE shop_logger;
CREATE TABLE shop (id int PRIMARY KEY, code int NOT NULL UNIQUE, town_id int, note text);
INSERT INTO shop VALUES (1, 10, 1, 'a'), (2, 20, 2, 'b'), (3, 30, 3, 'c'), (5, 50, 1, 'e'), (6, 60, 2, 'f');
CREATE TABLE shop_notes (id int PRIMARY KEY, ref shop_ref REFERENCES shop (code), body text);
INSERT INTO shop_notes VALUES (1, 10, 'n1'), (2, 20, 'n2');
CREATE TABLE shop_logs (id int PRIMARY KEY, shop_id int REFERENCES shop, line text);
INSERT INTO shop_logs VALUES (1, 5, 'l1');
ALTER TABLE shop_logs OWNER TO shop_logger;
CREATE SCHEMA twin_side;
CREATE TABLE twin_side.towns (id int PRIMARY KEY, name text);
INSERT INTO twin_side.towns VALUES (1, 'a'), (2, 'b'), (3, 'c');
CREATE DOMAIN twin_ref AS int;
CREATE ROLE twin_logger;
CREATE TABLE twin (id int PRIMARY KEY, code int NOT NULL UNIQUE, town_id int, note text);
INSERT INTO twin VALUES (1, 10, 1, 'a'), (2, 20, 2, 'b'), (3, 30, 3, 'c'), (5, 50, 1, 'e'), (6, 60, 2, 'f');
CREATE TABLE twin_notes (id int PRIMARY KEY, ref twin_ref REFERENCES twin (code), body text);
INSERT INTO twin_notes VALUES (1, 10, 'n1'), (2, 20, 'n2');
CREATE TABLE twin_logs (id int PRIMARY KEY, shop_id int REFERENCES twin, line text);
INSERT INTO twin_logs VALUES (1, 5, 'l1');
ALTER TABLE twin_logs OWNER TO twin_logger;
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
ALTER TABLE twin ADD CONSTRAINT twin_town_fk FOREIGN KEY (town_id) REFERENCES twin_side.towns;
\c
SET client_min_messages = warning;
ALTER TABLE shop ADD CONSTRAINT shop_town_fk FOREIGN KEY (town_id) REFERENCES shop_side.towns;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (4, 40, 9, 'orphan');
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (4, 40, 9, 'orphan');
\c
SET client_min_messages = warning;
DROP SCHEMA twin_side CASCADE;
\c
SET client_min_messages = warning;
DROP SCHEMA shop_side CASCADE;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (4, 40, 9, 'free') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (4, 40, 9, 'free') RETURNING id;
\c
SET client_min_messages = warning;
UPDATE twin SET town_id = 8 WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop SET town_id = 8 WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin_notes VALUES (3, 999, 'orphan');
\c
SET client_min_messages = warning;
INSERT INTO shop_notes VALUES (3, 999, 'orphan');
\c
SET client_min_messages = warning;
DROP DOMAIN twin_ref CASCADE;
\c
SET client_min_messages = warning;
DROP DOMAIN shop_ref CASCADE;
\c
SET client_min_messages = warning;
DELETE FROM twin WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM shop WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM twin WHERE code = 30 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM shop WHERE code = 30 RETURNING id;
\c
SET client_min_messages = warning;
SELECT count(*) FROM twin_notes;
\c
SET client_min_messages = warning;
SELECT count(*) FROM shop_notes;
\c
SET client_min_messages = warning;
DELETE FROM twin WHERE id = 5;
\c
SET client_min_messages = warning;
DELETE FROM shop WHERE id = 5;
\c
SET client_min_messages = warning;
DROP OWNED BY twin_logger;
\c
SET client_min_messages = warning;
DROP OWNED BY shop_logger;
\c
SET client_min_messages = warning;
DELETE FROM twin WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM shop WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE twin SET id = 66 WHERE id = 6 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop SET id = 66 WHERE id = 6 RETURNING id;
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
DROP TABLE shop_notes, twin, twin_notes, shop;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP OWNED BY shop_logger, twin_logger;
DROP ROLE shop_logger, twin_logger;
