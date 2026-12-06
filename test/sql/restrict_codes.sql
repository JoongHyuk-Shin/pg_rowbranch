\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, note text);
INSERT INTO shop VALUES (1, 'a'), (2, 'b'), (3, 'c'), (4, 'd');
CREATE TABLE shop_kids (id int PRIMARY KEY, pid int REFERENCES shop ON DELETE RESTRICT ON UPDATE RESTRICT);
INSERT INTO shop_kids VALUES (1, 1), (2, 2);
CREATE TABLE shop_stock (id int PRIMARY KEY, note text);
INSERT INTO shop_stock VALUES (1, 's'), (2, 's'), (3, 's');
CREATE TABLE shop_uses (id int PRIMARY KEY, sid int REFERENCES shop_stock ON DELETE RESTRICT ON UPDATE RESTRICT);
INSERT INTO shop_uses VALUES (1, 1), (2, 2);
CREATE TABLE shop_notes (id int PRIMARY KEY, pid int REFERENCES shop ON DELETE RESTRICT ON UPDATE RESTRICT);
INSERT INTO shop_notes VALUES (1, 3);
CREATE TABLE twin (id int PRIMARY KEY, note text);
INSERT INTO twin VALUES (1, 'a'), (2, 'b'), (3, 'c'), (4, 'd');
CREATE TABLE twin_kids (id int PRIMARY KEY, pid int REFERENCES twin ON DELETE RESTRICT ON UPDATE RESTRICT);
INSERT INTO twin_kids VALUES (1, 1), (2, 2);
CREATE TABLE twin_stock (id int PRIMARY KEY, note text);
INSERT INTO twin_stock VALUES (1, 's'), (2, 's'), (3, 's');
CREATE TABLE twin_uses (id int PRIMARY KEY, sid int REFERENCES twin_stock ON DELETE RESTRICT ON UPDATE RESTRICT);
INSERT INTO twin_uses VALUES (1, 1), (2, 2);
CREATE TABLE twin_notes (id int PRIMARY KEY, pid int REFERENCES twin ON DELETE RESTRICT ON UPDATE RESTRICT);
INSERT INTO twin_notes VALUES (1, 3);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
SELECT rowbranch.enable('shop');
SELECT rowbranch.enable('shop_kids');
SELECT rowbranch.enable('shop_uses');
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
DELETE FROM twin WHERE id = 1;
\c
SET client_min_messages = warning;
DELETE FROM shop WHERE id = 1;
\c
SET client_min_messages = warning;
DELETE FROM twin WHERE id = 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM shop WHERE id = 1;
\c
SET client_min_messages = warning;
UPDATE twin SET id = 91 WHERE id = 2;
\c
SET client_min_messages = warning;
UPDATE shop SET id = 91 WHERE id = 2;
\c
SET client_min_messages = warning;
UPDATE twin SET id = 91 WHERE id = 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop SET id = 91 WHERE id = 2;
\c
SET client_min_messages = warning;
DELETE FROM twin WHERE id = 3;
\c
SET client_min_messages = warning;
DELETE FROM shop WHERE id = 3;
\c
SET client_min_messages = warning;
DELETE FROM twin WHERE id = 3;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM shop WHERE id = 3;
\c
SET client_min_messages = warning;
UPDATE twin SET id = 93 WHERE id = 3;
\c
SET client_min_messages = warning;
UPDATE shop SET id = 93 WHERE id = 3;
\c
SET client_min_messages = warning;
UPDATE twin SET id = 93 WHERE id = 3;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop SET id = 93 WHERE id = 3;
\c
SET client_min_messages = warning;
DELETE FROM twin_stock WHERE id = 1;
\c
SET client_min_messages = warning;
DELETE FROM shop_stock WHERE id = 1;
\c
SET client_min_messages = warning;
DELETE FROM twin_stock WHERE id = 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM shop_stock WHERE id = 1;
\c
SET client_min_messages = warning;
UPDATE twin_stock SET id = 92 WHERE id = 2;
\c
SET client_min_messages = warning;
UPDATE shop_stock SET id = 92 WHERE id = 2;
\c
SET client_min_messages = warning;
UPDATE twin_stock SET id = 92 WHERE id = 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop_stock SET id = 92 WHERE id = 2;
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
SELECT to_jsonb(r) FROM twin_kids r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shop_kids r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM twin_uses r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shop_uses r ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE shop_stock, shop_notes, twin, twin_kids, twin_stock, twin_uses, twin_notes, shop, shop_kids, shop_uses;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
