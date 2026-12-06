\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, note text);
INSERT INTO shop SELECT k, 'n' || k FROM generate_series(1, 8) k;
CREATE TABLE shop_kids (id int PRIMARY KEY, pid int, note text, CONSTRAINT shop_kids_fk FOREIGN KEY (pid) REFERENCES shop DEFERRABLE INITIALLY DEFERRED);
INSERT INTO shop_kids VALUES (10, 1, 'a'), (20, 2, 'b'), (30, 3, 'c');
CREATE TABLE twin (id int PRIMARY KEY, note text);
INSERT INTO twin SELECT k, 'n' || k FROM generate_series(1, 8) k;
CREATE TABLE twin_kids (id int PRIMARY KEY, pid int, note text, CONSTRAINT twin_kids_fk FOREIGN KEY (pid) REFERENCES twin DEFERRABLE INITIALLY DEFERRED);
INSERT INTO twin_kids VALUES (10, 1, 'a'), (20, 2, 'b'), (30, 3, 'c');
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
BEGIN; DELETE FROM twin WHERE id = 1; ALTER TABLE twin_kids ALTER COLUMN pid TYPE bigint;
\c
SET client_min_messages = warning;
BEGIN; DELETE FROM shop WHERE id = 1; ALTER TABLE shop_kids ALTER COLUMN pid TYPE bigint;
\c
SET client_min_messages = warning;
SELECT (SELECT count(*) FROM twin), (SELECT count(*) FROM twin_kids k WHERE NOT EXISTS (SELECT 1 FROM twin p WHERE p.id = k.pid));
\c
SET client_min_messages = warning;
SELECT (SELECT count(*) FROM shop), (SELECT count(*) FROM shop_kids k WHERE NOT EXISTS (SELECT 1 FROM shop p WHERE p.id = k.pid));
\c
SET client_min_messages = warning;
BEGIN; DELETE FROM twin WHERE id = 2; ALTER TABLE twin_kids ADD COLUMN extra int; COMMIT;
\c
SET client_min_messages = warning;
BEGIN; DELETE FROM shop WHERE id = 2; ALTER TABLE shop_kids ADD COLUMN extra int; COMMIT;
\c
SET client_min_messages = warning;
BEGIN; DELETE FROM twin WHERE id = 3; ALTER TABLE twin_kids ALTER COLUMN note TYPE varchar(40); COMMIT;
\c
SET client_min_messages = warning;
BEGIN; DELETE FROM shop WHERE id = 3; ALTER TABLE shop_kids ALTER COLUMN note TYPE varchar(40); COMMIT;
\c
SET client_min_messages = warning;
BEGIN; DELETE FROM twin WHERE id = 1; ALTER TABLE twin_kids RENAME COLUMN note TO memo; COMMIT;
\c
SET client_min_messages = warning;
BEGIN; DELETE FROM shop WHERE id = 1; ALTER TABLE shop_kids RENAME COLUMN note TO memo; COMMIT;
\c
SET client_min_messages = warning;
BEGIN; DELETE FROM twin WHERE id = 2; ALTER TABLE twin_kids DROP COLUMN note; COMMIT;
\c
SET client_min_messages = warning;
BEGIN; DELETE FROM shop WHERE id = 2; ALTER TABLE shop_kids DROP COLUMN note; COMMIT;
\c
SET client_min_messages = warning;
BEGIN; DELETE FROM twin WHERE id = 3; CREATE INDEX twin_kids_note_idx ON twin_kids (note); COMMIT;
\c
SET client_min_messages = warning;
BEGIN; DELETE FROM shop WHERE id = 3; CREATE INDEX shop_kids_note_idx ON shop_kids (note); COMMIT;
\c
SET client_min_messages = warning;
SELECT (SELECT count(*) FROM twin), (SELECT count(*) FROM twin_kids k WHERE NOT EXISTS (SELECT 1 FROM twin p WHERE p.id = k.pid));
\c
SET client_min_messages = warning;
SELECT (SELECT count(*) FROM shop), (SELECT count(*) FROM shop_kids k WHERE NOT EXISTS (SELECT 1 FROM shop p WHERE p.id = k.pid));
\c
SET client_min_messages = warning;
SELECT string_agg(column_name || ' ' || data_type, ', ' ORDER BY ordinal_position) FROM information_schema.columns WHERE table_name = 'twin_kids';
\c
SET client_min_messages = warning;
SELECT string_agg(column_name || ' ' || data_type, ', ' ORDER BY ordinal_position) FROM information_schema.columns WHERE table_name = 'shop_kids';
\c
SET client_min_messages = warning;
BEGIN; DELETE FROM twin WHERE id = 4; ALTER TABLE twin_kids ALTER COLUMN pid TYPE bigint; COMMIT; SELECT 'changed';
\c
SET client_min_messages = warning;
BEGIN; DELETE FROM shop WHERE id = 4; ALTER TABLE shop_kids ALTER COLUMN pid TYPE bigint; COMMIT; SELECT 'changed';
\c
SET client_min_messages = warning;
BEGIN; DELETE FROM twin WHERE id = 5; ALTER TABLE twin_kids ADD COLUMN extra int; COMMIT; SELECT 'added';
\c
SET client_min_messages = warning;
BEGIN; DELETE FROM shop WHERE id = 5; ALTER TABLE shop_kids ADD COLUMN extra int; COMMIT; SELECT 'added';
\c
SET client_min_messages = warning;
INSERT INTO twin_kids (id, pid) VALUES (40, 999);
\c
SET client_min_messages = warning;
INSERT INTO shop_kids (id, pid) VALUES (40, 999);
\c
SET client_min_messages = warning;
SELECT (SELECT count(*) FROM twin), (SELECT count(*) FROM twin_kids k WHERE NOT EXISTS (SELECT 1 FROM twin p WHERE p.id = k.pid));
\c
SET client_min_messages = warning;
SELECT (SELECT count(*) FROM shop), (SELECT count(*) FROM shop_kids k WHERE NOT EXISTS (SELECT 1 FROM shop p WHERE p.id = k.pid));
\c
SET client_min_messages = warning;
BEGIN; DELETE FROM twin WHERE id = 6; INSERT INTO twin VALUES (6, 'back'); COMMIT; SELECT 'kept';
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN; DELETE FROM shop WHERE id = 6; INSERT INTO shop VALUES (6, 'back'); COMMIT; SELECT 'kept';
\c
SET client_min_messages = warning;
INSERT INTO twin_kids (id, pid) VALUES (50, 998);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop_kids (id, pid) VALUES (50, 998);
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
