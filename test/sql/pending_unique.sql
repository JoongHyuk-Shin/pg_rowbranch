\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, pos int NOT NULL, who text NOT NULL, CONSTRAINT shop_pos_key UNIQUE (pos) DEFERRABLE INITIALLY DEFERRED);
INSERT INTO shop SELECT k, k, 'w' || k FROM generate_series(1, 8) k;
CREATE TABLE shop_kids (id int PRIMARY KEY, pid int, CONSTRAINT shop_kids_fk FOREIGN KEY (pid) REFERENCES shop DEFERRABLE INITIALLY DEFERRED);
INSERT INTO shop_kids VALUES (10, 1), (20, 2);
CREATE TABLE shop_b (id int PRIMARY KEY, name text);
INSERT INTO shop_b VALUES (1, 'b1'), (2, 'b2');
CREATE TABLE shop_b_kids (id int PRIMARY KEY, pid int, CONSTRAINT shop_b_kids_fk FOREIGN KEY (pid) REFERENCES shop_b DEFERRABLE INITIALLY DEFERRED);
INSERT INTO shop_b_kids VALUES (10, 1);
CREATE TABLE twin (id int PRIMARY KEY, pos int NOT NULL, who text NOT NULL, CONSTRAINT twin_pos_key UNIQUE (pos) DEFERRABLE INITIALLY DEFERRED);
INSERT INTO twin SELECT k, k, 'w' || k FROM generate_series(1, 8) k;
CREATE TABLE twin_kids (id int PRIMARY KEY, pid int, CONSTRAINT twin_kids_fk FOREIGN KEY (pid) REFERENCES twin DEFERRABLE INITIALLY DEFERRED);
INSERT INTO twin_kids VALUES (10, 1), (20, 2);
CREATE TABLE twin_b (id int PRIMARY KEY, name text);
INSERT INTO twin_b VALUES (1, 'b1'), (2, 'b2');
CREATE TABLE twin_b_kids (id int PRIMARY KEY, pid int, CONSTRAINT twin_b_kids_fk FOREIGN KEY (pid) REFERENCES twin_b DEFERRABLE INITIALLY DEFERRED);
INSERT INTO twin_b_kids VALUES (10, 1);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
SELECT rowbranch.enable('shop');
SELECT rowbranch.enable('shop_kids');
SELECT rowbranch.enable('shop_b');
SELECT rowbranch.enable('shop_b_kids');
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
BEGIN; UPDATE twin SET pos = 2 WHERE id = 1; ALTER TABLE twin RENAME CONSTRAINT twin_pos_key TO twin_pos_uq; UPDATE twin SET pos = 1 WHERE id = 2; COMMIT; SELECT id, pos FROM twin WHERE id IN (1, 2) ORDER BY id;
\c
SET client_min_messages = warning;
BEGIN; UPDATE shop SET pos = 2 WHERE id = 1; ALTER TABLE shop RENAME CONSTRAINT shop_pos_key TO shop_pos_uq; UPDATE shop SET pos = 1 WHERE id = 2; COMMIT; SELECT id, pos FROM shop WHERE id IN (1, 2) ORDER BY id;
\c
SET client_min_messages = warning;
BEGIN; UPDATE twin SET pos = 4 WHERE id = 3; ALTER TABLE twin RENAME CONSTRAINT twin_pos_uq TO twin_pos_third; COMMIT;
\c
SET client_min_messages = warning;
BEGIN; UPDATE shop SET pos = 4 WHERE id = 3; ALTER TABLE shop RENAME CONSTRAINT shop_pos_uq TO shop_pos_third; COMMIT;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS twin_pos_uq IMMEDIATE; UPDATE twin SET pos = 4 WHERE id = 3;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS shop_pos_uq IMMEDIATE; UPDATE shop SET pos = 4 WHERE id = 3;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS twin_pos_third IMMEDIATE;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS shop_pos_third IMMEDIATE;
\c
SET client_min_messages = warning;
BEGIN; UPDATE twin SET pos = 6 WHERE id = 5; ALTER TABLE twin RENAME CONSTRAINT twin_pos_uq TO twin_pos_f; UPDATE twin SET pos = 5 WHERE id = 6; COMMIT; SELECT id, pos FROM twin WHERE id IN (5, 6) ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN; UPDATE shop SET pos = 6 WHERE id = 5; ALTER TABLE shop RENAME CONSTRAINT shop_pos_uq TO shop_pos_f; UPDATE shop SET pos = 5 WHERE id = 6; COMMIT; SELECT id, pos FROM shop WHERE id IN (5, 6) ORDER BY id;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS twin_pos_f IMMEDIATE; UPDATE twin SET pos = 5 WHERE id = 5;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN; SET CONSTRAINTS shop_pos_f IMMEDIATE; UPDATE shop SET pos = 5 WHERE id = 5;
\c
SET client_min_messages = warning;
ALTER TABLE twin ADD CONSTRAINT twin_who_key UNIQUE (who) DEFERRABLE;
\c
SET client_min_messages = warning;
ALTER TABLE shop ADD CONSTRAINT shop_who_key UNIQUE (who) DEFERRABLE;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS twin_who_key DEFERRED; UPDATE twin SET who = 'w8' WHERE id = 7; ALTER TABLE twin RENAME CONSTRAINT twin_who_key TO twin_who_uq; UPDATE twin SET who = 'w7' WHERE id = 8; COMMIT; SELECT id, who FROM twin WHERE id IN (7, 8) ORDER BY id;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS shop_who_key DEFERRED; UPDATE shop SET who = 'w8' WHERE id = 7; ALTER TABLE shop RENAME CONSTRAINT shop_who_key TO shop_who_uq; UPDATE shop SET who = 'w7' WHERE id = 8; COMMIT; SELECT id, who FROM shop WHERE id IN (7, 8) ORDER BY id;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS twin_who_uq DEFERRED; UPDATE twin SET who = 'w1' WHERE id = 2; ALTER TABLE twin RENAME CONSTRAINT twin_who_uq TO twin_who_late; COMMIT;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS shop_who_uq DEFERRED; UPDATE shop SET who = 'w1' WHERE id = 2; ALTER TABLE shop RENAME CONSTRAINT shop_who_uq TO shop_who_late; COMMIT;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS twin_who_uq IMMEDIATE; COMMIT; SELECT 'the rename was rolled back';
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS shop_who_uq IMMEDIATE; COMMIT; SELECT 'the rename was rolled back';
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO twin_b_kids VALUES (50, 50); ALTER TABLE twin_kids ALTER CONSTRAINT twin_kids_fk NOT DEFERRABLE; INSERT INTO twin_b VALUES (50, 'late'); COMMIT; SELECT count(*) FROM twin_b_kids WHERE id = 50;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO shop_b_kids VALUES (50, 50); ALTER TABLE shop_kids ALTER CONSTRAINT shop_kids_fk NOT DEFERRABLE; INSERT INTO shop_b VALUES (50, 'late'); COMMIT; SELECT count(*) FROM shop_b_kids WHERE id = 50;
\c
SET client_min_messages = warning;
INSERT INTO twin_kids VALUES (30, 77);
\c
SET client_min_messages = warning;
INSERT INTO shop_kids VALUES (30, 77);
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO twin_b_kids VALUES (51, 51); ALTER TABLE twin RENAME CONSTRAINT twin_pos_f TO twin_pos_g; INSERT INTO twin_b VALUES (51, 'late'); COMMIT; SELECT count(*) FROM twin_b_kids WHERE id = 51;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO shop_b_kids VALUES (51, 51); ALTER TABLE shop RENAME CONSTRAINT shop_pos_f TO shop_pos_g; INSERT INTO shop_b VALUES (51, 'late'); COMMIT; SELECT count(*) FROM shop_b_kids WHERE id = 51;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO twin_b_kids VALUES (1050, 1050); UPDATE twin SET pos = 5 WHERE id = 5; ALTER TABLE twin RENAME CONSTRAINT twin_pos_g TO twin_pos_h; UPDATE twin SET pos = 6 WHERE id = 6; INSERT INTO twin_b VALUES (1050, 'late'); COMMIT; SELECT id, pos FROM twin WHERE id IN (5, 6) ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN; INSERT INTO shop_b_kids VALUES (1050, 1050); UPDATE shop SET pos = 5 WHERE id = 5; ALTER TABLE shop RENAME CONSTRAINT shop_pos_g TO shop_pos_h; UPDATE shop SET pos = 6 WHERE id = 6; INSERT INTO shop_b VALUES (1050, 'late'); COMMIT; SELECT id, pos FROM shop WHERE id IN (5, 6) ORDER BY id;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS twin_pos_h IMMEDIATE; UPDATE twin SET pos = 4 WHERE id = 3;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS shop_pos_h IMMEDIATE; UPDATE shop SET pos = 4 WHERE id = 3;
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
SELECT to_jsonb(r) FROM twin_b r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shop_b r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM twin_b_kids r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shop_b_kids r ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE twin, twin_kids, twin_b, twin_b_kids, shop, shop_kids, shop_b, shop_b_kids;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
