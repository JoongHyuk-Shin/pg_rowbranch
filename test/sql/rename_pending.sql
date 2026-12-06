\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, name text);
CREATE TABLE shop_kids (id int PRIMARY KEY, pid int, CONSTRAINT shop_kids_fk FOREIGN KEY (pid) REFERENCES shop DEFERRABLE INITIALLY DEFERRED);
INSERT INTO shop SELECT k, 'p' || k FROM generate_series(1, 5) k;
INSERT INTO shop_kids VALUES (10, 1), (20, 2);
CREATE TABLE twin (id int PRIMARY KEY, name text);
CREATE TABLE twin_kids (id int PRIMARY KEY, pid int, CONSTRAINT twin_kids_fk FOREIGN KEY (pid) REFERENCES twin DEFERRABLE INITIALLY DEFERRED);
INSERT INTO twin SELECT k, 'p' || k FROM generate_series(1, 5) k;
INSERT INTO twin_kids VALUES (10, 1), (20, 2);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
SELECT rowbranch.enable('shop');
SELECT rowbranch.enable('shop_kids');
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
BEGIN; INSERT INTO twin_kids VALUES (50, 50); ALTER TABLE twin_kids RENAME CONSTRAINT twin_kids_fk TO twin_kids_ref; INSERT INTO twin VALUES (50, 'late'); COMMIT; SELECT count(*) FROM twin_kids WHERE id = 50;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO shop_kids VALUES (50, 50); ALTER TABLE shop_kids RENAME CONSTRAINT shop_kids_fk TO shop_kids_ref; INSERT INTO shop VALUES (50, 'late'); COMMIT; SELECT count(*) FROM shop_kids WHERE id = 50;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO twin_kids VALUES (51, 51); COMMIT;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO shop_kids VALUES (51, 51); COMMIT;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS twin_kids_ref IMMEDIATE; INSERT INTO twin_kids VALUES (52, 52);
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS shop_kids_ref IMMEDIATE; INSERT INTO shop_kids VALUES (52, 52);
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS twin_kids_fk IMMEDIATE;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS shop_kids_fk IMMEDIATE;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO twin_kids VALUES (53, 53); ALTER TABLE twin_kids RENAME CONSTRAINT twin_kids_ref TO twin_kids_third; COMMIT;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO shop_kids VALUES (53, 53); ALTER TABLE shop_kids RENAME CONSTRAINT shop_kids_ref TO shop_kids_third; COMMIT;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS twin_kids_ref IMMEDIATE; COMMIT; SELECT 'the rename was rolled back';
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS shop_kids_ref IMMEDIATE; COMMIT; SELECT 'the rename was rolled back';
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO twin_kids VALUES (1050, 1050); ALTER TABLE twin_kids RENAME CONSTRAINT twin_kids_ref TO twin_kids_f; INSERT INTO twin VALUES (1050, 'late'); COMMIT; SELECT count(*) FROM twin_kids WHERE id = 1050;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN; INSERT INTO shop_kids VALUES (1050, 1050); ALTER TABLE shop_kids RENAME CONSTRAINT shop_kids_ref TO shop_kids_f; INSERT INTO shop VALUES (1050, 'late'); COMMIT; SELECT count(*) FROM shop_kids WHERE id = 1050;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS twin_kids_f IMMEDIATE; INSERT INTO twin_kids VALUES (1051, 1051);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN; SET CONSTRAINTS shop_kids_f IMMEDIATE; INSERT INTO shop_kids VALUES (1051, 1051);
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO twin_kids VALUES (54, 54); INSERT INTO twin_kids VALUES (55, 5); ALTER TABLE twin_kids RENAME CONSTRAINT twin_kids_f TO twin_kids_g; DELETE FROM twin_kids WHERE id = 54; COMMIT; SELECT id FROM twin_kids WHERE id IN (54, 55);
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO shop_kids VALUES (54, 54); INSERT INTO shop_kids VALUES (55, 5); ALTER TABLE shop_kids RENAME CONSTRAINT shop_kids_f TO shop_kids_g; DELETE FROM shop_kids WHERE id = 54; COMMIT; SELECT id FROM shop_kids WHERE id IN (54, 55);
\c
SET client_min_messages = warning;
BEGIN; UPDATE twin_kids SET pid = 3 WHERE id = 20; ALTER TABLE twin_kids RENAME CONSTRAINT twin_kids_g TO twin_kids_h; ALTER TABLE twin_kids RENAME CONSTRAINT twin_kids_h TO twin_kids_i; COMMIT; SELECT pid FROM twin_kids WHERE id = 20;
\c
SET client_min_messages = warning;
BEGIN; UPDATE shop_kids SET pid = 3 WHERE id = 20; ALTER TABLE shop_kids RENAME CONSTRAINT shop_kids_g TO shop_kids_h; ALTER TABLE shop_kids RENAME CONSTRAINT shop_kids_h TO shop_kids_i; COMMIT; SELECT pid FROM shop_kids WHERE id = 20;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO twin_kids VALUES (56, 56); ALTER TABLE twin_kids ALTER CONSTRAINT twin_kids_i NOT DEFERRABLE;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO shop_kids VALUES (56, 56); ALTER TABLE shop_kids ALTER CONSTRAINT shop_kids_i NOT DEFERRABLE;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO twin_kids VALUES (57, 57); ALTER TABLE twin_kids RENAME CONSTRAINT twin_kids_i TO twin_kids_pkey;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO shop_kids VALUES (57, 57); ALTER TABLE shop_kids RENAME CONSTRAINT shop_kids_i TO shop_kids_pkey;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS twin_kids_i IMMEDIATE; INSERT INTO twin_kids VALUES (58, 58);
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS shop_kids_i IMMEDIATE; INSERT INTO shop_kids VALUES (58, 58);
\c
SET client_min_messages = warning;
ALTER TABLE twin_kids DROP CONSTRAINT twin_kids_i;
\c
SET client_min_messages = warning;
ALTER TABLE shop_kids DROP CONSTRAINT shop_kids_i;
\c
SET client_min_messages = warning;
INSERT INTO twin_kids VALUES (59, 59) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shop_kids VALUES (59, 59) RETURNING id;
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
DROP TABLE twin, twin_kids, shop, shop_kids;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
