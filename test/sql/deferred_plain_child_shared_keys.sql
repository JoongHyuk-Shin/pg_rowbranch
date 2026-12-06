\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE shop (id int PRIMARY KEY, qty int);
INSERT INTO shop SELECT k, 5 FROM generate_series(1, 100) k;
CREATE TABLE shop_kids (id int PRIMARY KEY, pid int REFERENCES shop DEFERRABLE INITIALLY DEFERRED);
INSERT INTO shop_kids SELECT k, k FROM generate_series(1, 100) k;
CREATE TABLE twin (id int PRIMARY KEY, qty int);
INSERT INTO twin SELECT k, 5 FROM generate_series(1, 100) k;
CREATE TABLE twin_kids (id int PRIMARY KEY, pid int REFERENCES twin DEFERRABLE INITIALLY DEFERRED);
INSERT INTO twin_kids SELECT k, k FROM generate_series(1, 100) k;
SELECT rowbranch.enable('shop');
\o
\c
SET client_min_messages = warning;
BEGIN; DELETE FROM twin WHERE id = 11 RETURNING id; DELETE FROM twin_kids WHERE id = 11 RETURNING id; COMMIT;
\c
SET client_min_messages = warning;
BEGIN; DELETE FROM shop WHERE id = 11 RETURNING id; DELETE FROM shop_kids WHERE id = 11 RETURNING id; COMMIT;
\c
SET client_min_messages = warning;
BEGIN; DELETE FROM twin WHERE id = 12 RETURNING id; COMMIT;
\c
SET client_min_messages = warning;
BEGIN; DELETE FROM shop WHERE id = 12 RETURNING id; COMMIT;
\c
SET client_min_messages = warning;
BEGIN; UPDATE twin SET id = 513 WHERE id = 13 RETURNING id; UPDATE twin_kids SET pid = 513 WHERE id = 13 RETURNING pid; COMMIT;
\c
SET client_min_messages = warning;
BEGIN; UPDATE shop SET id = 513 WHERE id = 13 RETURNING id; UPDATE shop_kids SET pid = 513 WHERE id = 13 RETURNING pid; COMMIT;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO twin_kids VALUES (314, 314) RETURNING id; INSERT INTO twin VALUES (314, 5) RETURNING id; COMMIT;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO shop_kids VALUES (314, 314) RETURNING id; INSERT INTO shop VALUES (314, 5) RETURNING id; COMMIT;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS ALL IMMEDIATE; DELETE FROM twin WHERE id = 15 RETURNING id;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS ALL IMMEDIATE; DELETE FROM shop WHERE id = 15 RETURNING id;
\c
SET client_min_messages = warning;
BEGIN; DELETE FROM twin WHERE id = 16 RETURNING id; SET CONSTRAINTS ALL IMMEDIATE;
\c
SET client_min_messages = warning;
BEGIN; DELETE FROM shop WHERE id = 16 RETURNING id; SET CONSTRAINTS ALL IMMEDIATE;
\c
SET client_min_messages = warning;
SELECT id FROM twin ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id FROM shop ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, pid FROM twin_kids ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, pid FROM shop_kids ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
BEGIN; DELETE FROM twin WHERE id = 41 RETURNING id; DELETE FROM twin_kids WHERE id = 41 RETURNING id; COMMIT;
\c
SET client_min_messages = warning;
BEGIN; DELETE FROM shop WHERE id = 41 RETURNING id; DELETE FROM shop_kids WHERE id = 41 RETURNING id; COMMIT;
\c
SET client_min_messages = warning;
BEGIN; DELETE FROM twin WHERE id = 42 RETURNING id; COMMIT;
\c
SET client_min_messages = warning;
BEGIN; DELETE FROM shop WHERE id = 42 RETURNING id; COMMIT;
\c
SET client_min_messages = warning;
BEGIN; DELETE FROM twin WHERE id = 43 RETURNING id; UPDATE twin_kids SET pid = 47 WHERE id = 43 RETURNING pid; COMMIT;
\c
SET client_min_messages = warning;
BEGIN; DELETE FROM shop WHERE id = 43 RETURNING id; UPDATE shop_kids SET pid = 47 WHERE id = 43 RETURNING pid; COMMIT;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO twin_kids VALUES (344, 999) RETURNING id; UPDATE twin_kids SET pid = 48 WHERE id = 344 RETURNING pid; COMMIT;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO shop_kids VALUES (344, 999) RETURNING id; UPDATE shop_kids SET pid = 48 WHERE id = 344 RETURNING pid; COMMIT;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS ALL IMMEDIATE; DELETE FROM twin WHERE id = 45 RETURNING id;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS ALL IMMEDIATE; DELETE FROM shop WHERE id = 45 RETURNING id;
\c
SET client_min_messages = warning;
BEGIN; DELETE FROM twin WHERE id = 46 RETURNING id; SET CONSTRAINTS ALL IMMEDIATE;
\c
SET client_min_messages = warning;
BEGIN; DELETE FROM shop WHERE id = 46 RETURNING id; SET CONSTRAINTS ALL IMMEDIATE;
\c
SET client_min_messages = warning;
SELECT id FROM twin ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id FROM shop ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, pid FROM twin_kids ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, pid FROM shop_kids ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE shop_kids, twin, twin_kids, shop;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
