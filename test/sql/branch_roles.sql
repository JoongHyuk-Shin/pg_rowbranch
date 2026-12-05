\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL);
INSERT INTO items VALUES (1, 'a'), (2, 'b');
CREATE TABLE secrets (id int PRIMARY KEY, body text NOT NULL);
INSERT INTO secrets VALUES (1, 's1');
CREATE ROLE dev;
CREATE ROLE keeper;
GRANT SELECT, INSERT, UPDATE, DELETE ON items TO dev, keeper;
GRANT SELECT, INSERT, UPDATE, DELETE ON secrets TO keeper;
SELECT rowbranch.enable('items');
SELECT rowbranch.enable('secrets');
GRANT USAGE ON SCHEMA rowbranch TO dev, keeper;
GRANT EXECUTE ON FUNCTION rowbranch.create_branch(text, text), rowbranch.merge(text), rowbranch.drop_branch(text), rowbranch.diff(text), rowbranch.conflicts(text), rowbranch.branches() TO dev, keeper;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION dev;
SELECT rowbranch.create_branch('d1');
\o
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION dev;
SELECT name, coalesce(parent, '-') FROM rowbranch.branches() ORDER BY name;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'd1';
SET SESSION AUTHORIZATION dev;
UPDATE items SET val = 'B' WHERE id = 2; INSERT INTO items VALUES (3, 'c');
\o
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION dev;
SELECT tbl::text, pk ->> 'id', op, coalesce(new_row ->> 'val', new_row ->> 'body') FROM rowbranch.diff('d1') ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE items SET val = 'M' WHERE id = 2;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION dev;
SELECT rowbranch.merge('d1');
\o
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION dev;
SELECT tbl::text, pk ->> 'id' FROM rowbranch.conflicts('d1') ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'd1';
SET SESSION AUTHORIZATION dev;
UPDATE items SET val = 'M' WHERE id = 2;
\o
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION dev;
SELECT rowbranch.merge('d1');
\c
SET client_min_messages = warning;
SELECT id, val FROM items ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION keeper;
SELECT rowbranch.create_branch('d2');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'd2';
SET SESSION AUTHORIZATION keeper;
UPDATE secrets SET body = 'changed' WHERE id = 1; UPDATE items SET val = 'K' WHERE id = 1;
\o
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION keeper;
SELECT tbl::text, pk ->> 'id', op, coalesce(new_row ->> 'val', new_row ->> 'body') FROM rowbranch.diff('d2') ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION dev;
SELECT * FROM rowbranch.diff('d2');
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE secrets SET body = 'main-side' WHERE id = 1;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION dev;
SELECT * FROM rowbranch.conflicts('d2');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'd2';
SET SESSION AUTHORIZATION dev;
SELECT * FROM secrets;
\o
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION keeper;
SELECT tbl::text, pk ->> 'id' FROM rowbranch.conflicts('d2') ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'd2';
SET SESSION AUTHORIZATION keeper;
UPDATE secrets SET body = 'main-side' WHERE id = 1;
\o
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION keeper;
SELECT rowbranch.merge('d2');
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION dev;
SELECT tbl::text, pk ->> 'id', op, coalesce(new_row ->> 'val', new_row ->> 'body') FROM rowbranch.diff('d1') ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION dev;
SELECT rowbranch.merge('nope');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION dev;
SELECT rowbranch.create_branch('x', 'nope');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION dev;
SELECT rowbranch.create_branch('d1');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION dev;
SELECT rowbranch.drop_branch('main');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION dev;
SELECT rowbranch.drop_branch('d1');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION keeper;
SELECT rowbranch.drop_branch('d2');
\o
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION keeper;
SELECT name, coalesce(parent, '-') FROM rowbranch.branches() ORDER BY name;
\c
SET client_min_messages = warning;
SELECT id, val FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, body FROM secrets;
\c
SET client_min_messages = warning;
DROP TABLE items, secrets;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP OWNED BY dev, keeper;
DROP ROLE dev, keeper;
