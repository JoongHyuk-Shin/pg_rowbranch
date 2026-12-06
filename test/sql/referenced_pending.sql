\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, pos int NOT NULL, who text);
INSERT INTO shop SELECT k, k, 'w' || k FROM generate_series(1, 8) k;
CREATE TABLE shop_kids (id int PRIMARY KEY, pid int, note text, CONSTRAINT shop_kids_fk FOREIGN KEY (pid) REFERENCES shop DEFERRABLE INITIALLY DEFERRED);
INSERT INTO shop_kids VALUES (10, 1, 'a'), (20, 2, 'b');
CREATE TABLE twin (id int PRIMARY KEY, pos int NOT NULL, who text);
INSERT INTO twin SELECT k, k, 'w' || k FROM generate_series(1, 8) k;
CREATE TABLE twin_kids (id int PRIMARY KEY, pid int, note text, CONSTRAINT twin_kids_fk FOREIGN KEY (pid) REFERENCES twin DEFERRABLE INITIALLY DEFERRED);
INSERT INTO twin_kids VALUES (10, 1, 'a'), (20, 2, 'b');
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
BEGIN; DELETE FROM twin WHERE id = 2; ALTER TABLE twin_kids ALTER CONSTRAINT twin_kids_fk DEFERRABLE INITIALLY IMMEDIATE; COMMIT;
\c
SET client_min_messages = warning;
BEGIN; DELETE FROM shop WHERE id = 2; ALTER TABLE shop_kids ALTER CONSTRAINT shop_kids_fk DEFERRABLE INITIALLY IMMEDIATE; COMMIT;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO twin_kids VALUES (29, 990, 'x'); INSERT INTO twin VALUES (990, 990, 'p'); COMMIT; SELECT count(*) FROM twin_kids;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO shop_kids VALUES (29, 990, 'x'); INSERT INTO shop VALUES (990, 990, 'p'); COMMIT; SELECT count(*) FROM shop_kids;
\c
SET client_min_messages = warning;
BEGIN; DELETE FROM twin WHERE id = 3; ALTER TABLE twin_kids ALTER CONSTRAINT twin_kids_fk DEFERRABLE INITIALLY IMMEDIATE; COMMIT; SELECT 'changed';
\c
SET client_min_messages = warning;
BEGIN; DELETE FROM shop WHERE id = 3; ALTER TABLE shop_kids ALTER CONSTRAINT shop_kids_fk DEFERRABLE INITIALLY IMMEDIATE; COMMIT; SELECT 'changed';
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO twin_kids VALUES (30, 999, 'x');
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO shop_kids VALUES (30, 999, 'x');
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS twin_kids_fk DEFERRED; DELETE FROM twin WHERE id = 4; ALTER TABLE twin_kids ALTER CONSTRAINT twin_kids_fk DEFERRABLE INITIALLY DEFERRED; COMMIT; SELECT 'changed';
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS shop_kids_fk DEFERRED; DELETE FROM shop WHERE id = 4; ALTER TABLE shop_kids ALTER CONSTRAINT shop_kids_fk DEFERRABLE INITIALLY DEFERRED; COMMIT; SELECT 'changed';
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO twin_kids VALUES (31, 998, 'x'); INSERT INTO twin VALUES (998, 998, 'p'); COMMIT; SELECT count(*) FROM twin_kids;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO shop_kids VALUES (31, 998, 'x'); INSERT INTO shop VALUES (998, 998, 'p'); COMMIT; SELECT count(*) FROM shop_kids;
\c
SET client_min_messages = warning;
BEGIN; DELETE FROM twin WHERE id = 1; ALTER TABLE twin_kids ALTER CONSTRAINT twin_kids_fk DEFERRABLE INITIALLY IMMEDIATE; DELETE FROM twin_kids WHERE id = 10; COMMIT; SELECT count(*) FROM twin;
\c
SET client_min_messages = warning;
BEGIN; DELETE FROM shop WHERE id = 1; ALTER TABLE shop_kids ALTER CONSTRAINT shop_kids_fk DEFERRABLE INITIALLY IMMEDIATE; DELETE FROM shop_kids WHERE id = 10; COMMIT; SELECT count(*) FROM shop;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS ALL DEFERRED; DELETE FROM twin WHERE id = 2; ALTER TABLE twin_kids ALTER CONSTRAINT twin_kids_fk DEFERRABLE INITIALLY DEFERRED; COMMIT;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN; SET CONSTRAINTS ALL DEFERRED; DELETE FROM shop WHERE id = 2; ALTER TABLE shop_kids ALTER CONSTRAINT shop_kids_fk DEFERRABLE INITIALLY DEFERRED; COMMIT;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO twin_kids VALUES (32, 997, 'x');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN; INSERT INTO shop_kids VALUES (32, 997, 'x');
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (50, 50, 'f') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (50, 50, 'f') RETURNING id;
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
