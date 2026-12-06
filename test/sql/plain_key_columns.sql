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
ALTER TABLE twin RENAME COLUMN code TO number;
\c
SET client_min_messages = warning;
ALTER TABLE shop RENAME COLUMN code TO number;
\c
SET client_min_messages = warning;
INSERT INTO twin_notes VALUES (3, 999, 'orphan');
\c
SET client_min_messages = warning;
INSERT INTO shop_notes VALUES (3, 999, 'orphan');
\c
SET client_min_messages = warning;
INSERT INTO twin_notes VALUES (3, 30, 'n3') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shop_notes VALUES (3, 30, 'n3') RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM twin WHERE number = 30;
\c
SET client_min_messages = warning;
DELETE FROM shop WHERE number = 30;
\c
SET client_min_messages = warning;
DELETE FROM twin WHERE number = 20;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM shop WHERE number = 20;
\c
SET client_min_messages = warning;
UPDATE twin SET number = 45 WHERE id = 4 RETURNING number;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop SET number = 45 WHERE id = 4 RETURNING number;
\c
SET client_min_messages = warning;
ALTER TABLE twin ADD CONSTRAINT twin_town_fk FOREIGN KEY (town_id) REFERENCES twin_towns;
\c
SET client_min_messages = warning;
ALTER TABLE shop ADD CONSTRAINT shop_town_fk FOREIGN KEY (town_id) REFERENCES shop_towns;
\c
SET client_min_messages = warning;
ALTER TABLE twin RENAME COLUMN town_id TO town;
\c
SET client_min_messages = warning;
ALTER TABLE shop RENAME COLUMN town_id TO town;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, number, town, val) VALUES (20, 200, 99, 'x');
\c
SET client_min_messages = warning;
INSERT INTO shop (id, number, town, val) VALUES (20, 200, 99, 'x');
\c
SET client_min_messages = warning;
INSERT INTO twin (id, number, town, val) VALUES (1001, 10010, 99, 'f');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop (id, number, town, val) VALUES (1001, 10010, 99, 'f');
\c
SET client_min_messages = warning;
INSERT INTO twin (id, number, town, val) VALUES (1001, 10010, 2, 'f') RETURNING town;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop (id, number, town, val) VALUES (1001, 10010, 2, 'f') RETURNING town;
\c
SET client_min_messages = warning;
DELETE FROM twin_towns WHERE id = 3;
\c
SET client_min_messages = warning;
DELETE FROM shop_towns WHERE id = 3;
\c
SET client_min_messages = warning;
ALTER TABLE twin_towns RENAME COLUMN id TO town_no;
\c
SET client_min_messages = warning;
ALTER TABLE shop_towns RENAME COLUMN id TO town_no;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, number, town, val) VALUES (21, 210, 98, 'x');
\c
SET client_min_messages = warning;
INSERT INTO shop (id, number, town, val) VALUES (21, 210, 98, 'x');
\c
SET client_min_messages = warning;
DELETE FROM twin_towns WHERE town_no = 4;
\c
SET client_min_messages = warning;
DELETE FROM shop_towns WHERE town_no = 4;
\c
SET client_min_messages = warning;
ALTER TABLE twin_notes RENAME COLUMN ref TO number_ref;
\c
SET client_min_messages = warning;
ALTER TABLE shop_notes RENAME COLUMN ref TO number_ref;
\c
SET client_min_messages = warning;
INSERT INTO twin_notes (id, number_ref, body) VALUES (4, 998, 'orphan');
\c
SET client_min_messages = warning;
INSERT INTO shop_notes (id, number_ref, body) VALUES (4, 998, 'orphan');
\c
SET client_min_messages = warning;
UPDATE twin SET number = 11 WHERE id = 1;
\c
SET client_min_messages = warning;
UPDATE shop SET number = 11 WHERE id = 1;
\c
SET client_min_messages = warning;
DELETE FROM twin WHERE id = 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM shop WHERE id = 1;
\c
SET client_min_messages = warning;
ALTER TABLE twin DROP CONSTRAINT twin_town_fk;
\c
SET client_min_messages = warning;
ALTER TABLE shop DROP CONSTRAINT shop_town_fk;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, number, town, val) VALUES (22, 220, 97, 'free') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shop (id, number, town, val) VALUES (22, 220, 97, 'free') RETURNING id;
\c
SET client_min_messages = warning;
SELECT id, number_ref FROM twin_notes ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, number_ref FROM shop_notes ORDER BY id;
\c
SET client_min_messages = warning;
SELECT count(*) FROM twin_towns;
\c
SET client_min_messages = warning;
SELECT count(*) FROM shop_towns;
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
