\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop_towns (id int PRIMARY KEY, name text);
INSERT INTO shop_towns SELECT k, 'town' || k FROM generate_series(1, 5) k;
CREATE TABLE shop (id int PRIMARY KEY, code int NOT NULL UNIQUE, town_id int, val text);
INSERT INTO shop SELECT k, k * 10, k % 5 + 1, 'v' || k FROM generate_series(1, 8) k;
CREATE TABLE shop_notes (id int PRIMARY KEY, ref int REFERENCES shop (code), body text);
INSERT INTO shop_notes VALUES (1, 10, 'n1'), (2, 20, 'n2');
CREATE TABLE twin_towns (id int PRIMARY KEY, name text);
INSERT INTO twin_towns SELECT k, 'town' || k FROM generate_series(1, 5) k;
CREATE TABLE twin (id int PRIMARY KEY, code int NOT NULL UNIQUE, town_id int, val text);
INSERT INTO twin SELECT k, k * 10, k % 5 + 1, 'v' || k FROM generate_series(1, 8) k;
CREATE TABLE twin_notes (id int PRIMARY KEY, ref int REFERENCES twin (code), body text);
INSERT INTO twin_notes VALUES (1, 10, 'n1'), (2, 20, 'n2');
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
ALTER TABLE twin ADD CONSTRAINT twin_town_fk FOREIGN KEY (town_id) REFERENCES twin_towns;
\c
SET client_min_messages = warning;
ALTER TABLE shop ADD CONSTRAINT shop_town_fk FOREIGN KEY (town_id) REFERENCES shop_towns;
\c
SET client_min_messages = warning;
ALTER TABLE twin DROP COLUMN code;
\c
SET client_min_messages = warning;
ALTER TABLE shop DROP COLUMN code;
\c
SET client_min_messages = warning;
ALTER TABLE twin_notes DROP COLUMN ref;
\c
SET client_min_messages = warning;
ALTER TABLE shop_notes DROP COLUMN ref;
\c
SET client_min_messages = warning;
DELETE FROM twin WHERE code = 10 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM shop WHERE code = 10 RETURNING id;
\c
SET client_min_messages = warning;
ALTER TABLE twin_notes ADD COLUMN ref int REFERENCES twin (code);
\c
SET client_min_messages = warning;
ALTER TABLE shop_notes ADD COLUMN ref int REFERENCES shop (code);
\c
SET client_min_messages = warning;
INSERT INTO twin_notes VALUES (5, 'again', 999);
\c
SET client_min_messages = warning;
INSERT INTO shop_notes VALUES (5, 'again', 999);
\c
SET client_min_messages = warning;
INSERT INTO twin_notes VALUES (5, 'again', 20) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shop_notes VALUES (5, 'again', 20) RETURNING id;
\c
SET client_min_messages = warning;
ALTER TABLE twin DROP COLUMN code CASCADE;
\c
SET client_min_messages = warning;
ALTER TABLE shop DROP COLUMN code CASCADE;
\c
SET client_min_messages = warning;
INSERT INTO twin_notes VALUES (6, 'no key any more', 12345) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shop_notes VALUES (6, 'no key any more', 12345) RETURNING id;
\c
SET client_min_messages = warning;
ALTER TABLE twin_towns DROP COLUMN id;
\c
SET client_min_messages = warning;
ALTER TABLE shop_towns DROP COLUMN id;
\c
SET client_min_messages = warning;
ALTER TABLE twin DROP COLUMN town_id;
\c
SET client_min_messages = warning;
ALTER TABLE shop DROP COLUMN town_id;
\c
SET client_min_messages = warning;
DELETE FROM twin_towns WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM shop_towns WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, val) VALUES (1001, 'f') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop (id, val) VALUES (1001, 'f') RETURNING id;
\c
SET client_min_messages = warning;
ALTER TABLE twin ADD COLUMN town_id int REFERENCES twin_towns;
\c
SET client_min_messages = warning;
ALTER TABLE shop ADD COLUMN town_id int REFERENCES shop_towns;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, val, town_id) VALUES (1002, 'f', 99);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop (id, val, town_id) VALUES (1002, 'f', 99);
\c
SET client_min_messages = warning;
ALTER TABLE twin_towns DROP COLUMN id CASCADE;
\c
SET client_min_messages = warning;
ALTER TABLE shop_towns DROP COLUMN id CASCADE;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, val, town_id) VALUES (1002, 'f', 99) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop (id, val, town_id) VALUES (1002, 'f', 99) RETURNING id;
\c
SET client_min_messages = warning;
SELECT count(*) FROM twin_towns;
\c
SET client_min_messages = warning;
SELECT count(*) FROM shop_towns;
\c
SET client_min_messages = warning;
SELECT id, ref FROM twin_notes ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, ref FROM shop_notes ORDER BY id;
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
DROP TABLE shop_towns, shop_notes, twin_towns, twin, twin_notes, shop;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
