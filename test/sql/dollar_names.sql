\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE ROLE keeper;
CREATE SCHEMA own AUTHORIZATION keeper;
SET ROLE keeper;
CREATE TABLE own.shop ("$b$;ALTER ROLE keeper CREATEROLE;SELECT $b$" int PRIMARY KEY, n int);
CREATE TABLE own.shop_kids (id int PRIMARY KEY, pid int REFERENCES own.shop);
INSERT INTO own.shop VALUES (1, 1), (2, 2);
INSERT INTO own.shop_kids VALUES (1, 1);
CREATE TABLE own.shop_two ("$b$" int PRIMARY KEY, n int);
CREATE TABLE own.shop_two_kids (id int PRIMARY KEY, "$b$" int REFERENCES own.shop_two);
INSERT INTO own.shop_two VALUES (1, 1), (2, 2);
INSERT INTO own.shop_two_kids VALUES (1, 1);
RESET ROLE;
SET ROLE keeper;
CREATE TABLE own.twin ("$b$;ALTER ROLE keeper CREATEROLE;SELECT $b$" int PRIMARY KEY, n int);
CREATE TABLE own.twin_kids (id int PRIMARY KEY, pid int REFERENCES own.twin);
INSERT INTO own.twin VALUES (1, 1), (2, 2);
INSERT INTO own.twin_kids VALUES (1, 1);
CREATE TABLE own.twin_two ("$b$" int PRIMARY KEY, n int);
CREATE TABLE own.twin_two_kids (id int PRIMARY KEY, "$b$" int REFERENCES own.twin_two);
INSERT INTO own.twin_two VALUES (1, 1), (2, 2);
INSERT INTO own.twin_two_kids VALUES (1, 1);
RESET ROLE;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
GRANT USAGE ON SCHEMA rowbranch TO keeper;
GRANT EXECUTE ON FUNCTION rowbranch.enable(regclass) TO keeper;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET ROLE keeper; SET check_function_bodies = off; SELECT rowbranch.enable('own.shop');
\o
\c
SET client_min_messages = warning;
SELECT rolcreaterole FROM pg_roles WHERE rolname = 'keeper';
\c
SET client_min_messages = warning;
\o /dev/null
SET ROLE keeper; SET check_function_bodies = off; SELECT rowbranch.enable('own.shop_kids');
\o
\c
SET client_min_messages = warning;
SELECT rolcreaterole FROM pg_roles WHERE rolname = 'keeper';
\c
SET client_min_messages = warning;
\o /dev/null
SET ROLE keeper; SELECT rowbranch.enable('own.shop_two');
\o
\c
SET client_min_messages = warning;
SELECT rolcreaterole FROM pg_roles WHERE rolname = 'keeper';
\c
SET client_min_messages = warning;
\o /dev/null
SET ROLE keeper; SELECT rowbranch.enable('own.shop_two_kids');
\o
\c
SET client_min_messages = warning;
SELECT rolcreaterole FROM pg_roles WHERE rolname = 'keeper';
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
INSERT INTO own.twin_two_kids VALUES (5, 99);
\c
SET client_min_messages = warning;
INSERT INTO own.shop_two_kids VALUES (5, 99);
\c
SET client_min_messages = warning;
DELETE FROM own.twin_two WHERE "$b$" = 1;
\c
SET client_min_messages = warning;
DELETE FROM own.shop_two WHERE "$b$" = 1;
\c
SET client_min_messages = warning;
INSERT INTO own.twin_two VALUES (1007, 7) RETURNING "$b$";
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO own.shop_two VALUES (1007, 7) RETURNING "$b$";
\c
SET client_min_messages = warning;
INSERT INTO own.twin_two_kids VALUES (1007, 1007) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO own.shop_two_kids VALUES (1007, 1007) RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM own.twin_two WHERE "$b$" = 1007;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM own.shop_two WHERE "$b$" = 1007;
\c
SET client_min_messages = warning;
UPDATE own.twin SET n = n + 1 WHERE "$b$;ALTER ROLE keeper CREATEROLE;SELECT $b$" = 2 RETURNING n;
\c
SET client_min_messages = warning;
UPDATE own.shop SET n = n + 1 WHERE "$b$;ALTER ROLE keeper CREATEROLE;SELECT $b$" = 2 RETURNING n;
\c
SET client_min_messages = warning;
DELETE FROM own.twin WHERE "$b$;ALTER ROLE keeper CREATEROLE;SELECT $b$" = 1;
\c
SET client_min_messages = warning;
DELETE FROM own.shop WHERE "$b$;ALTER ROLE keeper CREATEROLE;SELECT $b$" = 1;
\c
SET client_min_messages = warning;
INSERT INTO own.twin_kids VALUES (1002, 2) RETURNING pid;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO own.shop_kids VALUES (1002, 2) RETURNING pid;
\c
SET client_min_messages = warning;
INSERT INTO own.twin_kids VALUES (1003, 3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO own.shop_kids VALUES (1003, 3);
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.merge('f');
\o
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM own.twin r ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM own.shop r ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM own.twin_kids r ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM own.shop_kids r ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM own.twin_two r ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM own.shop_two r ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM own.twin_two_kids r ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM own.shop_two_kids r ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT rolcreaterole FROM pg_roles WHERE rolname = 'keeper';
\c
SET client_min_messages = warning;
DROP TABLE own.twin, own.twin_kids, own.twin_two, own.twin_two_kids, own.shop, own.shop_kids, own.shop_two, own.shop_two_kids;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP SCHEMA own;
DROP OWNED BY keeper;
DROP ROLE keeper;
