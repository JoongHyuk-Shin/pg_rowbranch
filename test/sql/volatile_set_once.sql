\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, code int);
INSERT INTO shop VALUES (1, 1), (2, 2), (3, 3);
CREATE TABLE shop_x (id int PRIMARY KEY, code int, EXCLUDE USING btree (code WITH =));
INSERT INTO shop_x VALUES (1, 1), (2, 2), (3, 3);
CREATE TABLE shop_u (id int PRIMARY KEY, code int, UNIQUE (code));
INSERT INTO shop_u VALUES (1, 1), (2, 2), (3, 3);
CREATE SEQUENCE shop_s;
CREATE TABLE twin (id int PRIMARY KEY, code int);
INSERT INTO twin VALUES (1, 1), (2, 2), (3, 3);
CREATE TABLE twin_x (id int PRIMARY KEY, code int, EXCLUDE USING btree (code WITH =));
INSERT INTO twin_x VALUES (1, 1), (2, 2), (3, 3);
CREATE TABLE twin_u (id int PRIMARY KEY, code int, UNIQUE (code));
INSERT INTO twin_u VALUES (1, 1), (2, 2), (3, 3);
CREATE SEQUENCE twin_s;
CREATE TABLE fork (id int PRIMARY KEY, code int);
INSERT INTO fork VALUES (1, 1), (2, 2), (3, 3);
CREATE TABLE fork_x (id int PRIMARY KEY, code int, EXCLUDE USING btree (code WITH =));
INSERT INTO fork_x VALUES (1, 1), (2, 2), (3, 3);
CREATE TABLE fork_u (id int PRIMARY KEY, code int, UNIQUE (code));
INSERT INTO fork_u VALUES (1, 1), (2, 2), (3, 3);
CREATE SEQUENCE fork_s;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
SELECT rowbranch.enable('shop');
SELECT rowbranch.enable('shop_x');
SELECT rowbranch.enable('shop_u');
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
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE shop SET code = code + 10 WHERE id = 1;
UPDATE shop_x SET code = code + 10 WHERE id = 1;
UPDATE shop_u SET code = code + 10 WHERE id = 1;
\o
\c
SET client_min_messages = warning;
ALTER SEQUENCE twin_s RESTART WITH 100; UPDATE twin SET code = nextval('twin_s') WHERE id = 1 RETURNING code; SELECT last_value FROM twin_s; SELECT code FROM twin WHERE id = 1;
\c
SET client_min_messages = warning;
ALTER SEQUENCE shop_s RESTART WITH 100; UPDATE shop SET code = nextval('shop_s') WHERE id = 1 RETURNING code; SELECT last_value FROM shop_s; SELECT code FROM shop WHERE id = 1;
\c
SET client_min_messages = warning;
ALTER SEQUENCE twin_s RESTART WITH 200; UPDATE twin SET code = nextval('twin_s') WHERE id = 2 RETURNING code; SELECT last_value FROM twin_s; SELECT code FROM twin WHERE id = 2;
\c
SET client_min_messages = warning;
ALTER SEQUENCE shop_s RESTART WITH 200; UPDATE shop SET code = nextval('shop_s') WHERE id = 2 RETURNING code; SELECT last_value FROM shop_s; SELECT code FROM shop WHERE id = 2;
\c
SET client_min_messages = warning;
ALTER SEQUENCE twin_s RESTART WITH 300; UPDATE twin SET code = nextval('twin_s') WHERE id = 1; SELECT last_value FROM twin_s; SELECT code FROM twin WHERE id = 1;
\c
SET client_min_messages = warning;
ALTER SEQUENCE shop_s RESTART WITH 300; UPDATE shop SET code = nextval('shop_s') WHERE id = 1; SELECT last_value FROM shop_s; SELECT code FROM shop WHERE id = 1;
\c
SET client_min_messages = warning;
ALTER SEQUENCE twin_s RESTART WITH 400; UPDATE twin SET code = nextval('twin_s') WHERE id = 3; SELECT last_value FROM twin_s; SELECT code FROM twin WHERE id = 3;
\c
SET client_min_messages = warning;
ALTER SEQUENCE shop_s RESTART WITH 400; UPDATE shop SET code = nextval('shop_s') WHERE id = 3; SELECT last_value FROM shop_s; SELECT code FROM shop WHERE id = 3;
\c
SET client_min_messages = warning;
ALTER SEQUENCE twin_s RESTART WITH 100; UPDATE twin_x SET code = nextval('twin_s') WHERE id = 1 RETURNING code; SELECT last_value FROM twin_s; SELECT code FROM twin_x WHERE id = 1;
\c
SET client_min_messages = warning;
ALTER SEQUENCE shop_s RESTART WITH 100; UPDATE shop_x SET code = nextval('shop_s') WHERE id = 1 RETURNING code; SELECT last_value FROM shop_s; SELECT code FROM shop_x WHERE id = 1;
\c
SET client_min_messages = warning;
ALTER SEQUENCE twin_s RESTART WITH 200; UPDATE twin_x SET code = nextval('twin_s') WHERE id = 2 RETURNING code; SELECT last_value FROM twin_s; SELECT code FROM twin_x WHERE id = 2;
\c
SET client_min_messages = warning;
ALTER SEQUENCE shop_s RESTART WITH 200; UPDATE shop_x SET code = nextval('shop_s') WHERE id = 2 RETURNING code; SELECT last_value FROM shop_s; SELECT code FROM shop_x WHERE id = 2;
\c
SET client_min_messages = warning;
ALTER SEQUENCE twin_s RESTART WITH 300; UPDATE twin_x SET code = nextval('twin_s') WHERE id = 1; SELECT last_value FROM twin_s; SELECT code FROM twin_x WHERE id = 1;
\c
SET client_min_messages = warning;
ALTER SEQUENCE shop_s RESTART WITH 300; UPDATE shop_x SET code = nextval('shop_s') WHERE id = 1; SELECT last_value FROM shop_s; SELECT code FROM shop_x WHERE id = 1;
\c
SET client_min_messages = warning;
ALTER SEQUENCE twin_s RESTART WITH 400; UPDATE twin_x SET code = nextval('twin_s') WHERE id = 3; SELECT last_value FROM twin_s; SELECT code FROM twin_x WHERE id = 3;
\c
SET client_min_messages = warning;
ALTER SEQUENCE shop_s RESTART WITH 400; UPDATE shop_x SET code = nextval('shop_s') WHERE id = 3; SELECT last_value FROM shop_s; SELECT code FROM shop_x WHERE id = 3;
\c
SET client_min_messages = warning;
ALTER SEQUENCE twin_s RESTART WITH 100; UPDATE twin_u SET code = nextval('twin_s') WHERE id = 1 RETURNING code; SELECT last_value FROM twin_s; SELECT code FROM twin_u WHERE id = 1;
\c
SET client_min_messages = warning;
ALTER SEQUENCE shop_s RESTART WITH 100; UPDATE shop_u SET code = nextval('shop_s') WHERE id = 1 RETURNING code; SELECT last_value FROM shop_s; SELECT code FROM shop_u WHERE id = 1;
\c
SET client_min_messages = warning;
ALTER SEQUENCE twin_s RESTART WITH 200; UPDATE twin_u SET code = nextval('twin_s') WHERE id = 2 RETURNING code; SELECT last_value FROM twin_s; SELECT code FROM twin_u WHERE id = 2;
\c
SET client_min_messages = warning;
ALTER SEQUENCE shop_s RESTART WITH 200; UPDATE shop_u SET code = nextval('shop_s') WHERE id = 2 RETURNING code; SELECT last_value FROM shop_s; SELECT code FROM shop_u WHERE id = 2;
\c
SET client_min_messages = warning;
ALTER SEQUENCE twin_s RESTART WITH 300; UPDATE twin_u SET code = nextval('twin_s') WHERE id = 1; SELECT last_value FROM twin_s; SELECT code FROM twin_u WHERE id = 1;
\c
SET client_min_messages = warning;
ALTER SEQUENCE shop_s RESTART WITH 300; UPDATE shop_u SET code = nextval('shop_s') WHERE id = 1; SELECT last_value FROM shop_s; SELECT code FROM shop_u WHERE id = 1;
\c
SET client_min_messages = warning;
ALTER SEQUENCE twin_s RESTART WITH 400; UPDATE twin_u SET code = nextval('twin_s') WHERE id = 3; SELECT last_value FROM twin_s; SELECT code FROM twin_u WHERE id = 3;
\c
SET client_min_messages = warning;
ALTER SEQUENCE shop_s RESTART WITH 400; UPDATE shop_u SET code = nextval('shop_s') WHERE id = 3; SELECT last_value FROM shop_s; SELECT code FROM shop_u WHERE id = 3;
\c
SET client_min_messages = warning;
ALTER SEQUENCE twin_s RESTART WITH 500; UPDATE twin SET code = nextval('twin_s'); SELECT last_value FROM twin_s; SELECT count(*), min(code), max(code) FROM twin;
\c
SET client_min_messages = warning;
ALTER SEQUENCE shop_s RESTART WITH 500; UPDATE shop SET code = nextval('shop_s'); SELECT last_value FROM shop_s; SELECT count(*), min(code), max(code) FROM shop;
\c
SET client_min_messages = warning;
ALTER SEQUENCE twin_s RESTART WITH 500; UPDATE twin_x SET code = nextval('twin_s'); SELECT last_value FROM twin_s; SELECT count(*), min(code), max(code) FROM twin_x;
\c
SET client_min_messages = warning;
ALTER SEQUENCE shop_s RESTART WITH 500; UPDATE shop_x SET code = nextval('shop_s'); SELECT last_value FROM shop_s; SELECT count(*), min(code), max(code) FROM shop_x;
\c
SET client_min_messages = warning;
ALTER SEQUENCE twin_s RESTART WITH 500; UPDATE twin_u SET code = nextval('twin_s'); SELECT last_value FROM twin_s; SELECT count(*), min(code), max(code) FROM twin_u;
\c
SET client_min_messages = warning;
ALTER SEQUENCE shop_s RESTART WITH 500; UPDATE shop_u SET code = nextval('shop_s'); SELECT last_value FROM shop_s; SELECT count(*), min(code), max(code) FROM shop_u;
\c
SET client_min_messages = warning;
ALTER SEQUENCE fork_s RESTART WITH 100; UPDATE fork SET code = nextval('fork_s') WHERE id = 1 RETURNING code; SELECT last_value FROM fork_s; SELECT code FROM fork WHERE id = 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
ALTER SEQUENCE shop_s RESTART WITH 100; UPDATE shop SET code = nextval('shop_s') WHERE id = 1 RETURNING code; SELECT last_value FROM shop_s; SELECT code FROM shop WHERE id = 1;
\c
SET client_min_messages = warning;
ALTER SEQUENCE fork_s RESTART WITH 200; UPDATE fork SET code = nextval('fork_s') WHERE id = 2 RETURNING code; SELECT last_value FROM fork_s; SELECT code FROM fork WHERE id = 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
ALTER SEQUENCE shop_s RESTART WITH 200; UPDATE shop SET code = nextval('shop_s') WHERE id = 2 RETURNING code; SELECT last_value FROM shop_s; SELECT code FROM shop WHERE id = 2;
\c
SET client_min_messages = warning;
ALTER SEQUENCE fork_s RESTART WITH 300; UPDATE fork SET code = nextval('fork_s') WHERE id = 1; SELECT last_value FROM fork_s; SELECT code FROM fork WHERE id = 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
ALTER SEQUENCE shop_s RESTART WITH 300; UPDATE shop SET code = nextval('shop_s') WHERE id = 1; SELECT last_value FROM shop_s; SELECT code FROM shop WHERE id = 1;
\c
SET client_min_messages = warning;
ALTER SEQUENCE fork_s RESTART WITH 400; UPDATE fork SET code = nextval('fork_s') WHERE id = 3; SELECT last_value FROM fork_s; SELECT code FROM fork WHERE id = 3;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
ALTER SEQUENCE shop_s RESTART WITH 400; UPDATE shop SET code = nextval('shop_s') WHERE id = 3; SELECT last_value FROM shop_s; SELECT code FROM shop WHERE id = 3;
\c
SET client_min_messages = warning;
ALTER SEQUENCE fork_s RESTART WITH 100; UPDATE fork_x SET code = nextval('fork_s') WHERE id = 1 RETURNING code; SELECT last_value FROM fork_s; SELECT code FROM fork_x WHERE id = 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
ALTER SEQUENCE shop_s RESTART WITH 100; UPDATE shop_x SET code = nextval('shop_s') WHERE id = 1 RETURNING code; SELECT last_value FROM shop_s; SELECT code FROM shop_x WHERE id = 1;
\c
SET client_min_messages = warning;
ALTER SEQUENCE fork_s RESTART WITH 200; UPDATE fork_x SET code = nextval('fork_s') WHERE id = 2 RETURNING code; SELECT last_value FROM fork_s; SELECT code FROM fork_x WHERE id = 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
ALTER SEQUENCE shop_s RESTART WITH 200; UPDATE shop_x SET code = nextval('shop_s') WHERE id = 2 RETURNING code; SELECT last_value FROM shop_s; SELECT code FROM shop_x WHERE id = 2;
\c
SET client_min_messages = warning;
ALTER SEQUENCE fork_s RESTART WITH 300; UPDATE fork_x SET code = nextval('fork_s') WHERE id = 1; SELECT last_value FROM fork_s; SELECT code FROM fork_x WHERE id = 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
ALTER SEQUENCE shop_s RESTART WITH 300; UPDATE shop_x SET code = nextval('shop_s') WHERE id = 1; SELECT last_value FROM shop_s; SELECT code FROM shop_x WHERE id = 1;
\c
SET client_min_messages = warning;
ALTER SEQUENCE fork_s RESTART WITH 400; UPDATE fork_x SET code = nextval('fork_s') WHERE id = 3; SELECT last_value FROM fork_s; SELECT code FROM fork_x WHERE id = 3;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
ALTER SEQUENCE shop_s RESTART WITH 400; UPDATE shop_x SET code = nextval('shop_s') WHERE id = 3; SELECT last_value FROM shop_s; SELECT code FROM shop_x WHERE id = 3;
\c
SET client_min_messages = warning;
ALTER SEQUENCE fork_s RESTART WITH 100; UPDATE fork_u SET code = nextval('fork_s') WHERE id = 1 RETURNING code; SELECT last_value FROM fork_s; SELECT code FROM fork_u WHERE id = 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
ALTER SEQUENCE shop_s RESTART WITH 100; UPDATE shop_u SET code = nextval('shop_s') WHERE id = 1 RETURNING code; SELECT last_value FROM shop_s; SELECT code FROM shop_u WHERE id = 1;
\c
SET client_min_messages = warning;
ALTER SEQUENCE fork_s RESTART WITH 200; UPDATE fork_u SET code = nextval('fork_s') WHERE id = 2 RETURNING code; SELECT last_value FROM fork_s; SELECT code FROM fork_u WHERE id = 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
ALTER SEQUENCE shop_s RESTART WITH 200; UPDATE shop_u SET code = nextval('shop_s') WHERE id = 2 RETURNING code; SELECT last_value FROM shop_s; SELECT code FROM shop_u WHERE id = 2;
\c
SET client_min_messages = warning;
ALTER SEQUENCE fork_s RESTART WITH 300; UPDATE fork_u SET code = nextval('fork_s') WHERE id = 1; SELECT last_value FROM fork_s; SELECT code FROM fork_u WHERE id = 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
ALTER SEQUENCE shop_s RESTART WITH 300; UPDATE shop_u SET code = nextval('shop_s') WHERE id = 1; SELECT last_value FROM shop_s; SELECT code FROM shop_u WHERE id = 1;
\c
SET client_min_messages = warning;
ALTER SEQUENCE fork_s RESTART WITH 400; UPDATE fork_u SET code = nextval('fork_s') WHERE id = 3; SELECT last_value FROM fork_s; SELECT code FROM fork_u WHERE id = 3;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
ALTER SEQUENCE shop_s RESTART WITH 400; UPDATE shop_u SET code = nextval('shop_s') WHERE id = 3; SELECT last_value FROM shop_s; SELECT code FROM shop_u WHERE id = 3;
\c
SET client_min_messages = warning;
ALTER SEQUENCE fork_s RESTART WITH 500; UPDATE fork SET code = nextval('fork_s'); SELECT last_value FROM fork_s; SELECT count(*), min(code), max(code) FROM fork;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
ALTER SEQUENCE shop_s RESTART WITH 500; UPDATE shop SET code = nextval('shop_s'); SELECT last_value FROM shop_s; SELECT count(*), min(code), max(code) FROM shop;
\c
SET client_min_messages = warning;
ALTER SEQUENCE fork_s RESTART WITH 500; UPDATE fork_x SET code = nextval('fork_s'); SELECT last_value FROM fork_s; SELECT count(*), min(code), max(code) FROM fork_x;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
ALTER SEQUENCE shop_s RESTART WITH 500; UPDATE shop_x SET code = nextval('shop_s'); SELECT last_value FROM shop_s; SELECT count(*), min(code), max(code) FROM shop_x;
\c
SET client_min_messages = warning;
ALTER SEQUENCE fork_s RESTART WITH 500; UPDATE fork_u SET code = nextval('fork_s'); SELECT last_value FROM fork_s; SELECT count(*), min(code), max(code) FROM fork_u;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
ALTER SEQUENCE shop_s RESTART WITH 500; UPDATE shop_u SET code = nextval('shop_s'); SELECT last_value FROM shop_s; SELECT count(*), min(code), max(code) FROM shop_u;
\c
SET client_min_messages = warning;
DROP TABLE twin, twin_x, twin_u, fork, fork_x, fork_u, shop, shop_x, shop_u;
DROP SEQUENCE IF EXISTS shop_s, twin_s, fork_s;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
