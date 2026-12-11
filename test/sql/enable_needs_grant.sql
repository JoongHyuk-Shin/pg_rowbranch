\set VERBOSITY sqlstate
SET client_min_messages = warning;
\pset format unaligned
\pset footer off
CREATE EXTENSION pg_rowbranch;
CREATE ROLE rb_owner;
CREATE ROLE rb_guest;
GRANT CREATE ON SCHEMA public TO rb_owner;
SELECT has_function_privilege('public', 'rowbranch.enable(regclass)', 'EXECUTE') AS public_may_enable, has_function_privilege('public', 'rowbranch.disable(regclass)', 'EXECUTE') AS public_may_disable;
SELECT has_function_privilege('rb_owner', 'rowbranch.enable(regclass)', 'EXECUTE') AS owner_may_enable, has_function_privilege('rb_owner', 'rowbranch.disable(regclass)', 'EXECUTE') AS owner_may_disable;
SET ROLE rb_owner;
CREATE TABLE mine (id int PRIMARY KEY, v text);
INSERT INTO mine VALUES (1, 'a'), (2, 'b');
CREATE TABLE second (id int PRIMARY KEY, v text);
INSERT INTO second VALUES (1, 'a');
RESET ROLE;
CREATE TABLE theirs (id int PRIMARY KEY, v text);
INSERT INTO theirs VALUES (1, 'a');
SELECT rowbranch.enable('second') \g /dev/null
SET ROLE rb_owner;
SELECT rowbranch.enable('mine');
SELECT rowbranch.disable('second');
RESET ROLE;
GRANT USAGE ON SCHEMA rowbranch TO rb_owner, rb_guest;
SET ROLE rb_owner;
SELECT rowbranch.enable('mine');
SELECT rowbranch.disable('second');
RESET ROLE;
SELECT count(*) AS enabled_tables FROM rowbranch.enabled;
GRANT EXECUTE ON FUNCTION rowbranch.disable(regclass) TO rb_owner;
SET ROLE rb_owner;
SELECT rowbranch.enable('mine');
RESET ROLE;
SELECT count(*) AS enabled_tables FROM rowbranch.enabled;
REVOKE EXECUTE ON FUNCTION rowbranch.disable(regclass) FROM rb_owner;
GRANT EXECUTE ON FUNCTION rowbranch.enable(regclass) TO rb_owner, rb_guest;
SET ROLE rb_owner;
SELECT rowbranch.enable('mine') \g /dev/null
SELECT rowbranch.enable('theirs');
SELECT rowbranch.disable('second');
SELECT id, v FROM mine ORDER BY id;
RESET ROLE;
SET ROLE rb_guest;
SELECT rowbranch.enable('mine');
SELECT rowbranch.enable('theirs');
RESET ROLE;
SELECT count(*) AS enabled_tables FROM rowbranch.enabled;
GRANT EXECUTE ON FUNCTION rowbranch.disable(regclass) TO rb_owner, rb_guest;
SET ROLE rb_guest;
SELECT rowbranch.disable('mine');
RESET ROLE;
SET ROLE rb_owner;
SELECT rowbranch.disable('second') \g /dev/null
SELECT rowbranch.disable('mine') \g /dev/null
SELECT id, v FROM mine ORDER BY id;
RESET ROLE;
SELECT count(*) AS enabled_tables FROM rowbranch.enabled;
REVOKE EXECUTE ON FUNCTION rowbranch.enable(regclass), rowbranch.disable(regclass) FROM rb_owner, rb_guest;
REVOKE USAGE ON SCHEMA rowbranch FROM rb_owner, rb_guest;
SELECT has_function_privilege('rb_owner', 'rowbranch.enable(regclass)', 'EXECUTE') AS owner_may_enable, has_function_privilege('rb_owner', 'rowbranch.disable(regclass)', 'EXECUTE') AS owner_may_disable;
SELECT rowbranch.enable('theirs') \g /dev/null
SELECT rowbranch.disable('theirs') \g /dev/null
DROP TABLE mine, second, theirs;
REVOKE CREATE ON SCHEMA public FROM rb_owner;
DROP ROLE rb_owner;
DROP ROLE rb_guest;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
