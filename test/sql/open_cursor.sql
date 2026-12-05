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
BEGIN; DECLARE c CURSOR FOR SELECT * FROM twin; FETCH 1 FROM c; ALTER TABLE twin ADD COLUMN extra int;
\c
SET client_min_messages = warning;
BEGIN; DECLARE c CURSOR FOR SELECT * FROM shop; FETCH 1 FROM c; ALTER TABLE shop ADD COLUMN extra int;
\c
SET client_min_messages = warning;
BEGIN; DECLARE c CURSOR FOR SELECT * FROM twin; FETCH 1 FROM c; CREATE INDEX twin_who_idx ON twin (who);
\c
SET client_min_messages = warning;
BEGIN; DECLARE c CURSOR FOR SELECT * FROM shop; FETCH 1 FROM c; CREATE INDEX shop_who_idx ON shop (who);
\c
SET client_min_messages = warning;
BEGIN; DECLARE c CURSOR FOR SELECT * FROM twin; FETCH 1 FROM c; TRUNCATE twin, twin_kids;
\c
SET client_min_messages = warning;
BEGIN; DECLARE c CURSOR FOR SELECT * FROM shop; FETCH 1 FROM c; TRUNCATE shop, shop_kids;
\c
SET client_min_messages = warning;
BEGIN; DECLARE c CURSOR FOR SELECT * FROM twin; FETCH 1 FROM c; CLUSTER twin USING twin_pkey;
\c
SET client_min_messages = warning;
BEGIN; DECLARE c CURSOR FOR SELECT * FROM shop; FETCH 1 FROM c; CLUSTER shop USING shop_pkey;
\c
SET client_min_messages = warning;
BEGIN; DECLARE c CURSOR FOR SELECT * FROM twin; FETCH 1 FROM c; CLOSE c; ALTER TABLE twin ADD COLUMN later int; COMMIT; SELECT 'added';
\c
SET client_min_messages = warning;
BEGIN; DECLARE c CURSOR FOR SELECT * FROM shop; FETCH 1 FROM c; CLOSE c; ALTER TABLE shop ADD COLUMN later int; COMMIT; SELECT 'added';
\c
SET client_min_messages = warning;
SELECT count(*) FROM information_schema.columns WHERE table_name = 'twin' AND column_name IN ('extra', 'later');
\c
SET client_min_messages = warning;
SELECT count(*) FROM information_schema.columns WHERE table_name = 'shop' AND column_name IN ('extra', 'later');
\c
SET client_min_messages = warning;
SELECT (SELECT count(*) FROM twin), (SELECT count(*) FROM twin_kids);
\c
SET client_min_messages = warning;
SELECT (SELECT count(*) FROM shop), (SELECT count(*) FROM shop_kids);
\c
SET client_min_messages = warning;
BEGIN; DECLARE c CURSOR FOR SELECT * FROM twin; FETCH 1 FROM c; ALTER TABLE twin ADD COLUMN extra int;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN; DECLARE c CURSOR FOR SELECT * FROM shop; FETCH 1 FROM c; ALTER TABLE shop ADD COLUMN extra int;
\c
SET client_min_messages = warning;
INSERT INTO twin_kids VALUES (35, 5, 'f') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop_kids VALUES (35, 5, 'f') RETURNING id;
\c
SET client_min_messages = warning;
BEGIN; DECLARE c CURSOR FOR SELECT * FROM twin_kids; FETCH 1 FROM c; DROP TABLE twin_kids;
\c
SET client_min_messages = warning;
BEGIN; DECLARE c CURSOR FOR SELECT * FROM shop_kids; FETCH 1 FROM c; DROP TABLE shop_kids;
\c
SET client_min_messages = warning;
SELECT count(*) FROM twin_kids WHERE id < 30;
\c
SET client_min_messages = warning;
SELECT count(*) FROM shop_kids WHERE id < 30;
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
