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
ALTER TABLE twin_towns DROP CONSTRAINT twin_towns_pkey;
\c
SET client_min_messages = warning;
ALTER TABLE shop_towns DROP CONSTRAINT shop_towns_pkey;
\c
SET client_min_messages = warning;
ALTER TABLE twin DROP CONSTRAINT twin_code_key;
\c
SET client_min_messages = warning;
ALTER TABLE shop DROP CONSTRAINT shop_code_key;
\c
SET client_min_messages = warning;
ALTER TABLE twin_notes DROP CONSTRAINT twin_notes_ref_fkey, DROP CONSTRAINT twin_notes_ref_fkey;
\c
SET client_min_messages = warning;
ALTER TABLE shop_notes DROP CONSTRAINT shop_notes_ref_fkey, DROP CONSTRAINT shop_notes_ref_fkey;
\c
SET client_min_messages = warning;
INSERT INTO twin_notes VALUES (3, 999, 'orphan');
\c
SET client_min_messages = warning;
INSERT INTO shop_notes VALUES (3, 999, 'orphan');
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (1001, 10010, 99, 'f');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (1001, 10010, 99, 'f');
\c
SET client_min_messages = warning;
ALTER TABLE twin_towns DROP CONSTRAINT twin_towns_pkey CASCADE;
\c
SET client_min_messages = warning;
ALTER TABLE shop_towns DROP CONSTRAINT shop_towns_pkey CASCADE;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (1001, 10010, 99, 'f') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (1001, 10010, 99, 'f') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin_towns VALUES (1, 'again') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shop_towns VALUES (1, 'again') RETURNING id;
\c
SET client_min_messages = warning;
ALTER TABLE twin DROP CONSTRAINT twin_code_key CASCADE;
\c
SET client_min_messages = warning;
ALTER TABLE shop DROP CONSTRAINT shop_code_key CASCADE;
\c
SET client_min_messages = warning;
INSERT INTO twin_notes VALUES (3, 999, 'orphan') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shop_notes VALUES (3, 999, 'orphan') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (1002, 10, 1, 'dup code') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (1002, 10, 1, 'dup code') RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM twin WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM shop WHERE id = 2 RETURNING id;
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
