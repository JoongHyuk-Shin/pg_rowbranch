\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, pos int NOT NULL, who text, CONSTRAINT shop_pos_key UNIQUE (pos) DEFERRABLE INITIALLY DEFERRED);
INSERT INTO shop SELECT k, k, 'w' || k FROM generate_series(1, 8) k;
CREATE TABLE shop_kids (id int PRIMARY KEY, pid int, note text, CONSTRAINT shop_kids_fk FOREIGN KEY (pid) REFERENCES shop DEFERRABLE INITIALLY DEFERRED);
INSERT INTO shop_kids VALUES (10, 1, 'a'), (20, 2, 'b');
CREATE TABLE shop_slots (id int PRIMARY KEY, during int4range, CONSTRAINT shop_slots_apart EXCLUDE USING gist (during WITH &&) DEFERRABLE INITIALLY DEFERRED);
INSERT INTO shop_slots VALUES (1, '[1,5)'), (2, '[10,20)');
CREATE TABLE twin (id int PRIMARY KEY, pos int NOT NULL, who text, CONSTRAINT twin_pos_key UNIQUE (pos) DEFERRABLE INITIALLY DEFERRED);
INSERT INTO twin SELECT k, k, 'w' || k FROM generate_series(1, 8) k;
CREATE TABLE twin_kids (id int PRIMARY KEY, pid int, note text, CONSTRAINT twin_kids_fk FOREIGN KEY (pid) REFERENCES twin DEFERRABLE INITIALLY DEFERRED);
INSERT INTO twin_kids VALUES (10, 1, 'a'), (20, 2, 'b');
CREATE TABLE twin_slots (id int PRIMARY KEY, during int4range, CONSTRAINT twin_slots_apart EXCLUDE USING gist (during WITH &&) DEFERRABLE INITIALLY DEFERRED);
INSERT INTO twin_slots VALUES (1, '[1,5)'), (2, '[10,20)');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
SELECT rowbranch.enable('shop');
SELECT rowbranch.enable('shop_kids');
SELECT rowbranch.enable('shop_slots');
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
BEGIN; INSERT INTO twin_kids VALUES (30, 999, 'late'); ALTER TABLE twin_kids ADD COLUMN extra int;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO shop_kids VALUES (30, 999, 'late'); ALTER TABLE shop_kids ADD COLUMN extra int;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO twin_kids VALUES (30, 999, 'late'); ALTER TABLE twin_kids ADD CONSTRAINT twin_kids_note CHECK (note <> '');
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO shop_kids VALUES (30, 999, 'late'); ALTER TABLE shop_kids ADD CONSTRAINT shop_kids_note CHECK (note <> '');
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO twin_kids VALUES (30, 999, 'late'); ALTER TABLE twin_kids ALTER COLUMN note SET DEFAULT 'x';
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO shop_kids VALUES (30, 999, 'late'); ALTER TABLE shop_kids ALTER COLUMN note SET DEFAULT 'x';
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO twin_kids VALUES (30, 999, 'late'); CREATE INDEX twin_kids_note_idx ON twin_kids (note);
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO shop_kids VALUES (30, 999, 'late'); CREATE INDEX shop_kids_note_idx ON shop_kids (note);
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO twin_kids VALUES (30, 999, 'late'); ALTER TABLE twin ADD COLUMN extra int; ROLLBACK; SELECT count(*) FROM twin_kids;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO shop_kids VALUES (30, 999, 'late'); ALTER TABLE shop ADD COLUMN extra int; ROLLBACK; SELECT count(*) FROM shop_kids;
\c
SET client_min_messages = warning;
BEGIN; DELETE FROM twin WHERE id = 2; ALTER TABLE twin ADD COLUMN extra int;
\c
SET client_min_messages = warning;
BEGIN; DELETE FROM shop WHERE id = 2; ALTER TABLE shop ADD COLUMN extra int;
\c
SET client_min_messages = warning;
BEGIN; DELETE FROM twin WHERE id = 2; ALTER TABLE twin_kids ADD COLUMN extra int; ROLLBACK; SELECT count(*) FROM twin;
\c
SET client_min_messages = warning;
BEGIN; DELETE FROM shop WHERE id = 2; ALTER TABLE shop_kids ADD COLUMN extra int; ROLLBACK; SELECT count(*) FROM shop;
\c
SET client_min_messages = warning;
BEGIN; UPDATE twin SET pos = 2 WHERE id = 1; ALTER TABLE twin ALTER COLUMN who SET NOT NULL;
\c
SET client_min_messages = warning;
BEGIN; UPDATE shop SET pos = 2 WHERE id = 1; ALTER TABLE shop ALTER COLUMN who SET NOT NULL;
\c
SET client_min_messages = warning;
BEGIN; UPDATE twin SET pos = 2 WHERE id = 1; ALTER TABLE twin ADD COLUMN extra int;
\c
SET client_min_messages = warning;
BEGIN; UPDATE shop SET pos = 2 WHERE id = 1; ALTER TABLE shop ADD COLUMN extra int;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO twin_slots VALUES (3, '[2,3)'); ALTER TABLE twin_slots ADD COLUMN extra int;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO shop_slots VALUES (3, '[2,3)'); ALTER TABLE shop_slots ADD COLUMN extra int;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO twin_kids VALUES (31, 998, 'late'); ALTER TABLE twin_kids ADD COLUMN extra int;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN; INSERT INTO shop_kids VALUES (31, 998, 'late'); ALTER TABLE shop_kids ADD COLUMN extra int;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO twin_kids VALUES (30, 999, 'late'); TRUNCATE twin_kids;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO shop_kids VALUES (30, 999, 'late'); TRUNCATE shop_kids;
\c
SET client_min_messages = warning;
BEGIN; UPDATE twin SET pos = 2 WHERE id = 1; TRUNCATE twin, twin_kids;
\c
SET client_min_messages = warning;
BEGIN; UPDATE shop SET pos = 2 WHERE id = 1; TRUNCATE shop, shop_kids;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO twin_slots VALUES (3, '[2,3)'); TRUNCATE twin_slots;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO shop_slots VALUES (3, '[2,3)'); TRUNCATE shop_slots;
\c
SET client_min_messages = warning;
SELECT (SELECT count(*) FROM twin), (SELECT count(*) FROM twin_kids), (SELECT count(*) FROM twin_slots);
\c
SET client_min_messages = warning;
SELECT (SELECT count(*) FROM shop), (SELECT count(*) FROM shop_kids), (SELECT count(*) FROM shop_slots);
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO twin_kids VALUES (30, 999, 'late'); DROP TABLE twin_kids;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO shop_kids VALUES (30, 999, 'late'); DROP TABLE shop_kids;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO twin_slots VALUES (3, '[2,3)'); DROP TABLE twin_slots;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO shop_slots VALUES (3, '[2,3)'); DROP TABLE shop_slots;
\c
SET client_min_messages = warning;
SELECT count(*) FROM information_schema.columns WHERE table_name IN ('twin', 'twin_kids', 'twin_slots') AND column_name = 'extra';
\c
SET client_min_messages = warning;
SELECT count(*) FROM information_schema.columns WHERE table_name IN ('shop', 'shop_kids', 'shop_slots') AND column_name = 'extra';
\c
SET client_min_messages = warning;
SELECT (SELECT count(*) FROM twin), (SELECT count(*) FROM twin_kids), (SELECT count(*) FROM twin_slots);
\c
SET client_min_messages = warning;
SELECT (SELECT count(*) FROM shop), (SELECT count(*) FROM shop_kids), (SELECT count(*) FROM shop_slots);
\c
SET client_min_messages = warning;
INSERT INTO twin_kids VALUES (35, 5, 'f') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop_kids VALUES (35, 5, 'f') RETURNING id;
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
SELECT to_jsonb(r) FROM twin_slots r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shop_slots r ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE twin, twin_kids, twin_slots, shop, shop_kids, shop_slots;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
