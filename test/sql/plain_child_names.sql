\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, note text);
INSERT INTO shop VALUES (1, 'a'), (2, 'b');
CREATE TABLE shop_kids (id int PRIMARY KEY, pid int CONSTRAINT shop_kids_fk REFERENCES shop, qid int);
INSERT INTO shop_kids VALUES (1, 1, 1);
CREATE TABLE twin (id int PRIMARY KEY, note text);
INSERT INTO twin VALUES (1, 'a'), (2, 'b');
CREATE TABLE twin_kids (id int PRIMARY KEY, pid int CONSTRAINT twin_kids_fk REFERENCES twin, qid int);
INSERT INTO twin_kids VALUES (1, 1, 1);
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
ALTER TABLE twin_kids RENAME CONSTRAINT twin_kids_fk TO twin_kids_fk2;
\c
SET client_min_messages = warning;
ALTER TABLE shop_kids RENAME CONSTRAINT shop_kids_fk TO shop_kids_fk2;
\c
SET client_min_messages = warning;
INSERT INTO twin_kids VALUES (2, 9, 1);
\c
SET client_min_messages = warning;
INSERT INTO shop_kids VALUES (2, 9, 1);
\c
SET client_min_messages = warning;
DELETE FROM twin WHERE id = 1;
\c
SET client_min_messages = warning;
DELETE FROM shop WHERE id = 1;
\c
SET client_min_messages = warning;
ALTER TABLE twin_kids ADD CONSTRAINT aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa1 FOREIGN KEY (qid) REFERENCES twin;
\c
SET client_min_messages = warning;
ALTER TABLE shop_kids ADD CONSTRAINT aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa1 FOREIGN KEY (qid) REFERENCES shop;
\c
SET client_min_messages = warning;
ALTER TABLE twin_kids ADD CONSTRAINT aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa2 FOREIGN KEY (qid) REFERENCES twin;
\c
SET client_min_messages = warning;
ALTER TABLE shop_kids ADD CONSTRAINT aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa2 FOREIGN KEY (qid) REFERENCES shop;
\c
SET client_min_messages = warning;
INSERT INTO twin_kids VALUES (3, 1, 9);
\c
SET client_min_messages = warning;
INSERT INTO shop_kids VALUES (3, 1, 9);
\c
SET client_min_messages = warning;
ALTER TABLE twin_kids DROP CONSTRAINT aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa2;
\c
SET client_min_messages = warning;
ALTER TABLE shop_kids DROP CONSTRAINT aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa2;
\c
SET client_min_messages = warning;
INSERT INTO twin_kids VALUES (4, 2, 9);
\c
SET client_min_messages = warning;
INSERT INTO shop_kids VALUES (4, 2, 9);
\c
SET client_min_messages = warning;
ALTER TABLE twin_kids DROP CONSTRAINT aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa1;
\c
SET client_min_messages = warning;
ALTER TABLE shop_kids DROP CONSTRAINT aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa1;
\c
SET client_min_messages = warning;
INSERT INTO twin_kids VALUES (5, 2, 9);
\c
SET client_min_messages = warning;
INSERT INTO shop_kids VALUES (5, 2, 9);
\c
SET client_min_messages = warning;
ALTER TABLE twin_kids DROP CONSTRAINT twin_kids_fk2;
\c
SET client_min_messages = warning;
ALTER TABLE shop_kids DROP CONSTRAINT shop_kids_fk2;
\c
SET client_min_messages = warning;
INSERT INTO twin_kids VALUES (6, 9, 9);
\c
SET client_min_messages = warning;
INSERT INTO shop_kids VALUES (6, 9, 9);
\c
SET client_min_messages = warning;
SELECT id, pid, qid FROM twin_kids ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, pid, qid FROM shop_kids ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, note FROM twin ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, note FROM shop ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE shop_kids, twin, twin_kids, shop;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
