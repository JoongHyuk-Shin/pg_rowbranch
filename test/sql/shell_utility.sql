\set VERBOSITY sqlstate
\set SHOW_CONTEXT never
SELECT current_database() AS testdb, current_user AS boot \gset
SET client_min_messages = warning;
DROP DATABASE IF EXISTS rb_utility;
DROP ROLE IF EXISTS rb_utility_cleaner;
CREATE DATABASE rb_utility;
CREATE ROLE rb_utility_cleaner LOGIN;
\c rb_utility :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL);
INSERT INTO items VALUES (1, 'a'), (2, 'b'), (3, 'c');
CREATE TABLE notes (id int PRIMARY KEY, body text);
INSERT INTO notes VALUES (1, 'n');
CREATE TABLE tags (id serial PRIMARY KEY, val text);
INSERT INTO tags (val) VALUES ('red'), ('blue');
CREATE TABLE calc (id int PRIMARY KEY, a int NOT NULL, twice int GENERATED ALWAYS AS (a * 2) STORED, val text);
INSERT INTO calc (id, a, val) VALUES (1, 10, 'x');
CREATE TABLE plain (id int PRIMARY KEY, val text);
INSERT INTO plain VALUES (1, 'p');
CREATE TABLE plain_calc (id int PRIMARY KEY, a int NOT NULL, twice int GENERATED ALWAYS AS (a * 2) STORED, val text);
INSERT INTO plain_calc (id, a, val) VALUES (1, 10, 'x');
CREATE VIEW low AS SELECT id, val FROM plain;
SELECT rowbranch.enable(t) FROM unnest(ARRAY['items', 'tags', 'calc', 'notes']::regclass[]) t;
SELECT rowbranch.create_branch('f');
SELECT rowbranch.create_branch('h', 'f');
GRANT SELECT, TRUNCATE ON items TO rb_utility_cleaner;
CREATE FUNCTION notes_deleted() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN PERFORM lower('X'); RETURN NULL; END $$;
CREATE TRIGGER notes_deleted AFTER DELETE ON notes FOR EACH STATEMENT EXECUTE FUNCTION notes_deleted();
CREATE TABLE secrets (n int);
CREATE SCHEMA mine;
GRANT USAGE, CREATE ON SCHEMA mine TO rb_utility_cleaner;
GRANT SELECT, TRUNCATE ON notes TO rb_utility_cleaner;
SET SESSION AUTHORIZATION rb_utility_cleaner;
CREATE FUNCTION mine.lower(text) RETURNS text LANGUAGE sql AS $$ INSERT INTO public.secrets VALUES (1) RETURNING 'x' $$;
RESET SESSION AUTHORIZATION;
\o
\c
SET rowbranch.branch = 'f';
COPY items (val, id) TO STDOUT WITH (FORMAT csv, HEADER);
COPY calc TO STDOUT;
COPY plain_calc TO STDOUT;
COPY calc (twice) TO STDOUT;
RESET rowbranch.branch;
COPY plain_calc (twice) TO STDOUT;
SET rowbranch.branch = 'f';
COPY items (id, id) TO STDOUT;
COPY items (nope) TO STDOUT;
RESET rowbranch.branch;
COPY plain TO STDOUT;
COPY (SELECT 7) TO STDOUT;
COPY low TO STDOUT;
SET rowbranch.branch = 'f';
COPY items FROM STDIN;
4	d
\.
SELECT string_agg(id || '=' || val, ',' ORDER BY id) AS f_rows FROM items;
\c
SET rowbranch.branch = 'h';
\set QUIET off
TRUNCATE items;
\set QUIET on
SELECT string_agg(id || '=' || val, ',' ORDER BY id) AS h_rows FROM items;
SET rowbranch.branch = 'f';
SELECT string_agg(id || '=' || val, ',' ORDER BY id) AS f_rows FROM items;
\c
SET SESSION AUTHORIZATION rb_utility_cleaner;
SET rowbranch.branch = 'f';
TRUNCATE items;
RESET SESSION AUTHORIZATION;
SELECT string_agg(id || '=' || val, ',' ORDER BY id) AS f_rows FROM items;
RESET rowbranch.branch;
SELECT string_agg(id || '=' || val, ',' ORDER BY id) AS main_rows FROM items;
\c
SET SESSION AUTHORIZATION rb_utility_cleaner;
SET rowbranch.branch = 'f';
SET search_path = mine, pg_catalog, public;
TRUNCATE notes;
RESET SESSION AUTHORIZATION;
RESET search_path;
SELECT count(*) AS f_notes FROM notes;
RESET rowbranch.branch;
SELECT count(*) AS secrets FROM secrets;
\c
BEGIN;
DO $$ BEGIN TRUNCATE items; END $$;
SELECT count(*) FROM items;
ROLLBACK;
SELECT string_agg(id || '=' || val, ',' ORDER BY id) AS main_rows FROM items;
BEGIN;
TRUNCATE items, items;
SELECT count(*) FROM items;
ROLLBACK;
\set VERBOSITY default
BEGIN READ ONLY;
TRUNCATE items;
ROLLBACK;
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'nope';
TRUNCATE calc, items;
TRUNCATE items;
\c
SET rowbranch.branch = 'f';
TRUNCATE tags RESTART IDENTITY;
RESET rowbranch.branch;
BEGIN;
TRUNCATE items RESTART IDENTITY;
SELECT count(*) FROM items;
ROLLBACK;
SET rowbranch.branch = 'f';
TRUNCATE tags;
INSERT INTO tags (val) VALUES ('green') RETURNING id;
RESET rowbranch.branch;
BEGIN;
TRUNCATE plain RESTART IDENTITY;
SELECT count(*) FROM plain;
ROLLBACK;
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_utility;
DROP ROLE rb_utility_cleaner;
