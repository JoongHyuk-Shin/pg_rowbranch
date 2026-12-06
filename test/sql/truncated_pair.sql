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
TRUNCATE twin;
\c
SET client_min_messages = warning;
TRUNCATE shop;
\c
SET client_min_messages = warning;
BEGIN; TRUNCATE twin_kids, twin; ROLLBACK; SELECT (SELECT count(*) FROM twin), (SELECT count(*) FROM twin_kids);
\c
SET client_min_messages = warning;
BEGIN; TRUNCATE shop_kids, shop; ROLLBACK; SELECT (SELECT count(*) FROM shop), (SELECT count(*) FROM shop_kids);
\c
SET client_min_messages = warning;
BEGIN; TRUNCATE twin, twin_kids; ROLLBACK; SELECT (SELECT count(*) FROM twin), (SELECT count(*) FROM twin_kids);
\c
SET client_min_messages = warning;
BEGIN; TRUNCATE shop, shop_kids; ROLLBACK; SELECT (SELECT count(*) FROM shop), (SELECT count(*) FROM shop_kids);
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO twin_kids VALUES (30, 999, 'late'); TRUNCATE twin, twin_kids;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO shop_kids VALUES (30, 999, 'late'); TRUNCATE shop, shop_kids;
\c
SET client_min_messages = warning;
BEGIN; TRUNCATE twin CASCADE; ROLLBACK; SELECT (SELECT count(*) FROM twin), (SELECT count(*) FROM twin_kids);
\c
SET client_min_messages = warning;
BEGIN; TRUNCATE shop CASCADE; ROLLBACK; SELECT (SELECT count(*) FROM shop), (SELECT count(*) FROM shop_kids);
\c
SET client_min_messages = warning;
BEGIN; TRUNCATE twin, twin_kids; INSERT INTO twin VALUES (1, 1, 'again'); INSERT INTO twin_kids VALUES (11, 1, 'k'); COMMIT; SELECT (SELECT count(*) FROM twin), (SELECT count(*) FROM twin_kids);
\c
SET client_min_messages = warning;
BEGIN; TRUNCATE shop, shop_kids; INSERT INTO shop VALUES (1, 1, 'again'); INSERT INTO shop_kids VALUES (11, 1, 'k'); COMMIT; SELECT (SELECT count(*) FROM shop), (SELECT count(*) FROM shop_kids);
\c
SET client_min_messages = warning;
BEGIN; TRUNCATE twin, twin_kids; INSERT INTO twin_kids VALUES (12, 2, 'k'); COMMIT;
\c
SET client_min_messages = warning;
BEGIN; TRUNCATE shop, shop_kids; INSERT INTO shop_kids VALUES (12, 2, 'k'); COMMIT;
\c
SET client_min_messages = warning;
TRUNCATE twin, twin_kids; SELECT (SELECT count(*) FROM twin), (SELECT count(*) FROM twin_kids);
\c
SET client_min_messages = warning;
TRUNCATE shop, shop_kids; SELECT (SELECT count(*) FROM shop), (SELECT count(*) FROM shop_kids);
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
