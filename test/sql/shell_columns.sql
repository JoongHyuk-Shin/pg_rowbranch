\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_columns;
DROP ROLE IF EXISTS rb_columns_reader;
CREATE DATABASE rb_columns;
CREATE ROLE rb_columns_reader LOGIN;
\c rb_columns :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE teams (id int PRIMARY KEY, code int NOT NULL UNIQUE, tag int, extra int, name text, UNIQUE (tag, extra));
CREATE TABLE members (id int PRIMARY KEY, team_id int REFERENCES teams ON DELETE CASCADE, team_code int, t1 int, t2 int, name text,
          CONSTRAINT members_code_fk FOREIGN KEY (team_code) REFERENCES teams (code) ON DELETE SET NULL,
          CONSTRAINT members_pair_fk FOREIGN KEY (t1, t2) REFERENCES teams (tag, extra));
INSERT INTO teams VALUES (1, 10, 1, 1, 'a'), (2, 20, 2, 2, 'b'), (3, 30, 3, 3, 'c');
INSERT INTO members VALUES (10, 1, 10, 1, 1, 'x'), (20, 2, 20, 2, 2, 'y'), (30, 3, 30, NULL, NULL, 'z');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE p_teams (id int PRIMARY KEY, code int NOT NULL UNIQUE, tag int, extra int, name text, UNIQUE (tag, extra));
CREATE TABLE p_members (id int PRIMARY KEY, team_id int REFERENCES p_teams ON DELETE CASCADE, team_code int, t1 int, t2 int, name text,
          CONSTRAINT p_members_code_fk FOREIGN KEY (team_code) REFERENCES p_teams (code) ON DELETE SET NULL,
          CONSTRAINT p_members_pair_fk FOREIGN KEY (t1, t2) REFERENCES p_teams (tag, extra));
INSERT INTO p_teams VALUES (1, 10, 1, 1, 'a'), (2, 20, 2, 2, 'b'), (3, 30, 3, 3, 'c');
INSERT INTO p_members VALUES (10, 1, 10, 1, 1, 'x'), (20, 2, 20, 2, 2, 'y'), (30, 3, 30, NULL, NULL, 'z');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL, note text, code text UNIQUE, rank int DEFAULT 1);
INSERT INTO items VALUES (1, 'a', 'n1', 'c1'), (2, 'b', 'n2', 'c2');
CREATE VIEW before_vals AS SELECT id, val FROM items;
CREATE VIEW before_notes AS SELECT id, note FROM items;
CREATE TABLE calc (id int GENERATED ALWAYS AS IDENTITY PRIMARY KEY, a int NOT NULL, twice int GENERATED ALWAYS AS (a * 2) STORED, b int);
INSERT INTO calc (a, b) VALUES (10, 1);
CREATE TABLE authors (id int PRIMARY KEY, name text NOT NULL, born int);
CREATE TABLE books (id int PRIMARY KEY, author_id int REFERENCES authors (id), title text, pages int);
INSERT INTO authors VALUES (1, 'ann', 1970);
INSERT INTO books VALUES (10, 1, 't', 100);
SELECT rowbranch.enable(t) FROM unnest(ARRAY['items', 'calc', 'authors', 'books', 'teams', 'members']::regclass[]) t;
CREATE VIEW after_vals AS SELECT id, upper(val) AS val FROM items;
CREATE VIEW over_after AS SELECT count(*) AS n FROM after_vals;
GRANT SELECT (id, val) ON items TO rb_columns_reader WITH GRANT OPTION;
GRANT SELECT ON before_vals TO rb_columns_reader;
ALTER TABLE items ALTER COLUMN val SET DEFAULT 'dflt';
ALTER TABLE items ALTER COLUMN rank SET DEFAULT 2;
COMMENT ON COLUMN items.val IS 'the value';
CREATE TABLE seen (n int);
CREATE FUNCTION count_insert() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO seen VALUES (1); RETURN NULL; END $$;
CREATE TRIGGER count_insert AFTER INSERT ON items FOR EACH STATEMENT EXECUTE FUNCTION count_insert();
SELECT rowbranch.create_branch('f');
SELECT rowbranch.create_branch('kf');
\o
\c
SELECT 'after_vals'::regclass::oid AS after_vals_oid \gset
\c
SELECT 'items'::regclass::oid AS items_oid \gset
\c rb_columns rb_columns_reader
\set VERBOSITY default
SET rowbranch.branch = 'main';
ALTER TABLE items ADD COLUMN x int;
\set VERBOSITY sqlstate
\c rb_columns :"boot"
SET rowbranch.branch = 'main';
ALTER TABLE items ADD COLUMN u int PRIMARY KEY;
\c
BEGIN;
ALTER TABLE items ADD COLUMN s serial;
SELECT count(DISTINCT s) FROM items;
ROLLBACK;
\c
BEGIN;
ALTER TABLE items ADD COLUMN g int GENERATED ALWAYS AS (id) VIRTUAL;
SELECT count(*) FILTER (WHERE g = id) = count(*) FROM items;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items DROP COLUMN id;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items DROP COLUMN rb_seq;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items DROP COLUMN nope;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ADD COLUMN x int, ENABLE ROW LEVEL SECURITY;
\c
BEGIN;
ALTER TABLE books DROP COLUMN author_id;
SELECT count(*) FROM rowbranch.foreign_keys WHERE name = 'books_author_id_fkey';
ROLLBACK;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items DROP COLUMN note;
\c
SELECT string_agg(attname, ',' ORDER BY attnum) FROM pg_attribute WHERE attrelid = 'items'::regclass AND attnum > 0;
SELECT count(*) FROM before_notes;
\c
ALTER TABLE items ADD COLUMN qty int NOT NULL DEFAULT 7;
\c
SELECT 'items'::regclass::oid = :items_oid AS same_oid;
\c
SET rowbranch.branch = 'f';
SELECT id, val, qty FROM items ORDER BY id;
\c
SET rowbranch.branch = 'f';
INSERT INTO items (id) VALUES (3) RETURNING val, qty, rank;
\c
SELECT count(*) FROM seen;
\c
SET rowbranch.branch = 'f';
INSERT INTO items (id, code) VALUES (4, 'c1');
\c
ALTER TABLE items DROP COLUMN note CASCADE;
\c
SELECT to_regclass('before_notes') IS NULL;
\c
SELECT 'after_vals'::regclass::oid = :after_vals_oid AS same_oid;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(val, ',' ORDER BY id) FROM after_vals;
SELECT n FROM over_after;
SELECT string_agg(val, ',' ORDER BY id) FROM before_vals;
\c
SELECT string_agg(attname, ',' ORDER BY attnum) FROM pg_attribute WHERE attrelid = 'items'::regclass AND attnum > 0;
\c rb_columns rb_columns_reader
SET rowbranch.branch = 'f';
SELECT string_agg(val, ',' ORDER BY id) FROM items;
GRANT SELECT (val) ON items TO PUBLIC;
\c
SET rowbranch.branch = 'f';
SELECT qty FROM items;
\c
SET rowbranch.branch = 'f';
SELECT count(*) FROM before_vals;
\c rb_columns :"boot"
SET rowbranch.branch = 'f';
INSERT INTO items (id) VALUES (5) RETURNING val, rank;
\c
SELECT col_description('items'::regclass, 2);
SELECT count(*) FROM seen;
\c
SET rowbranch.branch = 'f';
INSERT INTO items (id, code) VALUES (6, 'c2');
\c
ALTER TABLE items DROP COLUMN code;
\c
SET rowbranch.branch = 'f';
INSERT INTO items (id) VALUES (6);
SELECT count(*) FROM items;
\c
SELECT string_agg(pk ->> 'id' || ':' || op || ':' || new_row::text, ' ' ORDER BY pk ->> 'id') FROM rowbranch.diff('f');
\c
SELECT rowbranch.merge('f');
\c
SET rowbranch.branch = 'main';
SELECT count(*) FROM items;
\c
ALTER TABLE calc ADD COLUMN c int DEFAULT 3;
\c
SET rowbranch.branch = 'f';
INSERT INTO calc (a) VALUES (20) RETURNING a, twice, c;
\c
SET rowbranch.branch = 'f';
INSERT INTO calc (id, a) VALUES (99, 1);
\c
SET rowbranch.branch = 'main';
ALTER TABLE calc DROP COLUMN a;
\c
ALTER TABLE calc DROP COLUMN b;
\c
SET rowbranch.branch = 'f';
UPDATE calc SET a = 5 WHERE a = 20 RETURNING twice, c;
\c
SET rowbranch.branch = 'f';
INSERT INTO calc (a) VALUES (1) RETURNING id > 1;
\c
SET client_min_messages = warning;
ALTER TABLE calc DROP COLUMN a CASCADE;
\c
SET rowbranch.branch = 'f';
INSERT INTO calc (c) VALUES (8) RETURNING c;
\c
SELECT count(*) FROM pg_trigger WHERE tgrelid = 'calc'::regclass AND tgname = 'rowbranch_generate';
\c
SET rowbranch.branch = 'f';
INSERT INTO calc (id, c) VALUES (99, 1);
\c
ALTER TABLE authors ADD COLUMN alive boolean NOT NULL DEFAULT true;
ALTER TABLE books DROP COLUMN pages;
ALTER TABLE authors DROP COLUMN born;
\c
SET rowbranch.branch = 'f';
INSERT INTO books VALUES (11, 99, 'x');
\c
SET rowbranch.branch = 'f';
DELETE FROM authors WHERE id = 1;
\c
SET rowbranch.branch = 'f';
INSERT INTO books VALUES (12, 1, 'y');
SELECT string_agg(id || ':' || title, ',' ORDER BY id) FROM books;
\c
SELECT 'authors'::regclass::oid AS authors_oid \gset
\c
BEGIN;
ALTER TABLE authors DROP COLUMN alive;
ROLLBACK;
\c
SELECT 'authors'::regclass::oid = :authors_oid AS same_oid;
\c
SET rowbranch.branch = 'f';
SELECT id, name, alive FROM authors;
\c
\set VERBOSITY default
\set SHOW_CONTEXT never
ALTER TABLE teams DROP COLUMN code;
\set SHOW_CONTEXT errors
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
ALTER TABLE p_teams DROP COLUMN code;
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'main';
ALTER TABLE teams DROP COLUMN name CASCADE, DROP COLUMN code;
\c
SET rowbranch.branch = 'main';
ALTER TABLE p_teams DROP COLUMN name CASCADE, DROP COLUMN code;
\c
\set VERBOSITY default
ALTER TABLE teams DROP COLUMN code CASCADE;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
ALTER TABLE p_teams DROP COLUMN code CASCADE;
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'kf';
INSERT INTO members VALUES (40, 1, 999, NULL, NULL, 'o') RETURNING team_code;
\c
SET rowbranch.branch = 'main';
ALTER TABLE members DROP CONSTRAINT members_code_fk;
\c
SET rowbranch.branch = 'kf';
INSERT INTO members VALUES (41, 99, 1, NULL, NULL, 'o');
\c
SET rowbranch.branch = 'kf';
INSERT INTO members VALUES (41, 1, 1, 9, 9, 'o');
\c
SET rowbranch.branch = 'kf';
DELETE FROM teams WHERE id = 3;
SELECT string_agg(id::text, ',' ORDER BY id) FROM members;
\c
ALTER TABLE members DROP COLUMN t2;
\c
SET rowbranch.branch = 'kf';
INSERT INTO members VALUES (42, 1, 5, 77, 'p') RETURNING t1;
\c
SET rowbranch.branch = 'main';
ALTER TABLE members DROP CONSTRAINT members_pair_fk;
\c
SET rowbranch.branch = 'kf';
INSERT INTO teams VALUES (8, 1, 1, 'dup');
\c
ALTER TABLE members DROP COLUMN team_id;
\c
SET rowbranch.branch = 'kf';
DELETE FROM teams WHERE id = 1;
SELECT string_agg(id::text, ',' ORDER BY id) FROM members;
\c
SET rowbranch.branch = 'main';
ALTER TABLE members DROP CONSTRAINT members_team_id_fkey;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('kl', 'kf');
\o
\c
SET rowbranch.branch = 'kl';
DELETE FROM teams WHERE id = 2;
INSERT INTO members VALUES (43, 999, 999, 'q');
SELECT count(*) FROM members;
\c
SELECT rowbranch.merge('kf');
\c
SET rowbranch.branch = 'main';
SELECT string_agg(id || ':' || coalesce(team_code, 0) || ':' || coalesce(t1, 0), ',' ORDER BY id) FROM members;
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE IF EXISTS rb_columns_plain;
CREATE DATABASE rb_columns_plain;
\c rb_columns_plain :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE yards (id int PRIMARY KEY, code int UNIQUE);
INSERT INTO yards VALUES (1, 10);
CREATE SCHEMA gone;
CREATE TABLE gone.yard_notes (id int PRIMARY KEY, ref int REFERENCES yards (code));
CREATE TABLE gone.yard_towns (id int PRIMARY KEY);
INSERT INTO gone.yard_towns VALUES (1);
CREATE TABLE ports (id int PRIMARY KEY, code int UNIQUE);
INSERT INTO ports VALUES (1, 10), (2, 20);
CREATE TABLE port_notes (id int PRIMARY KEY, ref int REFERENCES ports (code));
INSERT INTO port_notes VALUES (1, 10);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE depots_towns (id int PRIMARY KEY, name text, "Zip" int, part int, UNIQUE ("Zip", part));
INSERT INTO depots_towns SELECT k, 'town' || k, k, k FROM generate_series(1, 4) k;
CREATE TABLE depots (id int PRIMARY KEY, code int UNIQUE, tag int UNIQUE, town_id int, zip int, part int);
INSERT INTO depots SELECT k, k * 10, k * 100, k, k, k FROM generate_series(1, 4) k;
CREATE TABLE depots_notes (id int PRIMARY KEY, ref int REFERENCES depots (code), "Tag" int REFERENCES depots (tag));
INSERT INTO depots_notes VALUES (1, 10, 100), (2, 20, 200);
CREATE TABLE depots_base (id int, ref int);
CREATE TABLE depots_kid () INHERITS (depots_base);
CREATE TABLE depots_own (ref int) INHERITS (depots_base);
ALTER TABLE depots_own ADD FOREIGN KEY (ref) REFERENCES depots (code);
ALTER TABLE depots_kid ADD FOREIGN KEY (ref) REFERENCES depots (code);
INSERT INTO depots_kid VALUES (1, 30);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE p_depots_towns (id int PRIMARY KEY, name text, "Zip" int, part int, UNIQUE ("Zip", part));
INSERT INTO p_depots_towns SELECT k, 'town' || k, k, k FROM generate_series(1, 4) k;
CREATE TABLE p_depots (id int PRIMARY KEY, code int UNIQUE, tag int UNIQUE, town_id int, zip int, part int);
INSERT INTO p_depots SELECT k, k * 10, k * 100, k, k, k FROM generate_series(1, 4) k;
CREATE TABLE p_depots_notes (id int PRIMARY KEY, ref int REFERENCES p_depots (code), "Tag" int REFERENCES p_depots (tag));
INSERT INTO p_depots_notes VALUES (1, 10, 100), (2, 20, 200);
CREATE TABLE p_depots_base (id int, ref int);
CREATE TABLE p_depots_kid () INHERITS (p_depots_base);
CREATE TABLE p_depots_own (ref int) INHERITS (p_depots_base);
ALTER TABLE p_depots_own ADD FOREIGN KEY (ref) REFERENCES p_depots (code);
ALTER TABLE p_depots_kid ADD FOREIGN KEY (ref) REFERENCES p_depots (code);
INSERT INTO p_depots_kid VALUES (1, 30);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable(t) FROM unnest(ARRAY['depots', 'yards', 'ports']::regclass[]) t;
SELECT rowbranch.create_branch('df');
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE depots ADD CONSTRAINT depots_town_fk FOREIGN KEY (town_id) REFERENCES depots_towns;
ALTER TABLE depots ADD CONSTRAINT depots_zip_fk FOREIGN KEY (zip, part) REFERENCES depots_towns ("Zip", part);
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE p_depots ADD CONSTRAINT p_depots_town_fk FOREIGN KEY (town_id) REFERENCES p_depots_towns;
ALTER TABLE p_depots ADD CONSTRAINT p_depots_zip_fk FOREIGN KEY (zip, part) REFERENCES p_depots_towns ("Zip", part);
\o
\c
BEGIN \; ALTER TABLE p_depots_notes DROP COLUMN ref \; ROLLBACK;
\c
\set SHOW_CONTEXT never
SET rowbranch.branch = 'main';
BEGIN \; ALTER TABLE depots_notes DROP COLUMN ref \; ROLLBACK;
\set SHOW_CONTEXT errors
\c
\set VERBOSITY default
INSERT INTO p_depots_notes VALUES (9, 999, NULL);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
\set SHOW_CONTEXT never
SET rowbranch.branch = 'main';
INSERT INTO depots_notes VALUES (9, 999, NULL);
\set SHOW_CONTEXT errors
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
ALTER TABLE p_depots_notes DROP COLUMN ref, DROP CONSTRAINT p_depots_notes_ref_fkey;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
\set SHOW_CONTEXT never
SET rowbranch.branch = 'main';
ALTER TABLE depots_notes DROP COLUMN ref, DROP CONSTRAINT depots_notes_ref_fkey;
\set SHOW_CONTEXT errors
\set VERBOSITY sqlstate
\c
ALTER TABLE p_depots_notes DROP COLUMN ref, DROP COLUMN "Tag";
\c
\set SHOW_CONTEXT never
SET rowbranch.branch = 'main';
ALTER TABLE depots_notes DROP COLUMN ref, DROP COLUMN "Tag";
\set SHOW_CONTEXT errors
\c
DELETE FROM p_depots WHERE id = 1 RETURNING id;
\c
\set SHOW_CONTEXT never
SET rowbranch.branch = 'df';
DELETE FROM depots WHERE id = 1 RETURNING id;
\set SHOW_CONTEXT errors
\c
\set VERBOSITY default
ALTER TABLE p_depots_notes DROP CONSTRAINT p_depots_notes_ref_fkey;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
\set SHOW_CONTEXT never
SET rowbranch.branch = 'main';
ALTER TABLE depots_notes DROP CONSTRAINT depots_notes_ref_fkey;
\set SHOW_CONTEXT errors
\set VERBOSITY sqlstate
\c
ALTER TABLE p_depots_notes ADD COLUMN ref int REFERENCES p_depots (code) \; ALTER TABLE p_depots_notes DROP CONSTRAINT p_depots_notes_ref_fkey, DROP COLUMN ref, ADD COLUMN ref int REFERENCES p_depots (code);
\c
\set SHOW_CONTEXT never
SET rowbranch.branch = 'main';
ALTER TABLE depots_notes ADD COLUMN ref int REFERENCES depots (code) \; ALTER TABLE depots_notes DROP CONSTRAINT depots_notes_ref_fkey, DROP COLUMN ref, ADD COLUMN ref int REFERENCES depots (code);
\set SHOW_CONTEXT errors
\c
\set VERBOSITY default
INSERT INTO p_depots_notes VALUES (9, 999);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
\set SHOW_CONTEXT never
SET rowbranch.branch = 'main';
INSERT INTO depots_notes VALUES (9, 999);
\set SHOW_CONTEXT errors
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
BEGIN \; ALTER TABLE ONLY p_depots_base DROP COLUMN ref \; DELETE FROM p_depots WHERE id = 3 \; ROLLBACK;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
\set SHOW_CONTEXT never
SET rowbranch.branch = 'main';
BEGIN \; ALTER TABLE ONLY depots_base DROP COLUMN ref \; DELETE FROM depots WHERE id = 3 \; ROLLBACK;
\set SHOW_CONTEXT errors
\set VERBOSITY sqlstate
\c
ALTER TABLE p_depots_base DROP COLUMN ref;
\c
\set SHOW_CONTEXT never
SET rowbranch.branch = 'main';
ALTER TABLE depots_base DROP COLUMN ref;
\set SHOW_CONTEXT errors
\c
\set VERBOSITY default
INSERT INTO p_depots_own VALUES (1, 999);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
\set SHOW_CONTEXT never
SET rowbranch.branch = 'main';
INSERT INTO depots_own VALUES (1, 999);
\set SHOW_CONTEXT errors
\set VERBOSITY sqlstate
\c
ALTER TABLE p_depots_own DROP COLUMN ref;
\c
\set SHOW_CONTEXT never
SET rowbranch.branch = 'main';
ALTER TABLE depots_own DROP COLUMN ref;
\set SHOW_CONTEXT errors
\c
DELETE FROM p_depots WHERE id = 3 RETURNING id;
\c
\set SHOW_CONTEXT never
SET rowbranch.branch = 'df';
DELETE FROM depots WHERE id = 3 RETURNING id;
\set SHOW_CONTEXT errors
\c
\set VERBOSITY default
ALTER TABLE p_depots DROP COLUMN code;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
\set SHOW_CONTEXT never
SET rowbranch.branch = 'main';
ALTER TABLE depots DROP COLUMN code;
\set SHOW_CONTEXT errors
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
ALTER TABLE p_depots DROP COLUMN code CASCADE;
\set VERBOSITY sqlstate
\c
\set SHOW_CONTEXT never
SET rowbranch.branch = 'main';
\set VERBOSITY default
ALTER TABLE depots DROP COLUMN code CASCADE;
\set VERBOSITY sqlstate
\set SHOW_CONTEXT errors
\c
INSERT INTO p_depots_notes VALUES (9, 999) RETURNING ref;
\c
\set SHOW_CONTEXT never
SET rowbranch.branch = 'main';
INSERT INTO depots_notes VALUES (9, 999) RETURNING ref;
\set SHOW_CONTEXT errors
\c
\set VERBOSITY default
ALTER TABLE p_depots_towns DROP COLUMN name, DROP COLUMN id;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
\set SHOW_CONTEXT never
SET rowbranch.branch = 'main';
ALTER TABLE depots_towns DROP COLUMN name, DROP COLUMN id;
\set SHOW_CONTEXT errors
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
INSERT INTO p_depots (id, town_id) VALUES (9, 99);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
\set SHOW_CONTEXT never
SET rowbranch.branch = 'df';
INSERT INTO depots (id, town_id) VALUES (9, 99);
\set SHOW_CONTEXT errors
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
ALTER TABLE p_depots_towns DROP COLUMN part CASCADE, DROP COLUMN "Zip";
\set VERBOSITY sqlstate
\c
\set SHOW_CONTEXT never
SET rowbranch.branch = 'main';
\set VERBOSITY default
ALTER TABLE depots_towns DROP COLUMN part CASCADE, DROP COLUMN "Zip";
\set VERBOSITY sqlstate
\set SHOW_CONTEXT errors
\c
INSERT INTO p_depots (id, zip, part) VALUES (9, 99, 99) RETURNING id;
\c
\set SHOW_CONTEXT never
SET rowbranch.branch = 'df';
INSERT INTO depots (id, zip, part) VALUES (9, 99, 99) RETURNING id;
\set SHOW_CONTEXT errors
\c
\set VERBOSITY default
INSERT INTO p_depots (id, town_id) VALUES (10, 99);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
\set SHOW_CONTEXT never
SET rowbranch.branch = 'df';
INSERT INTO depots (id, town_id) VALUES (10, 99);
\set SHOW_CONTEXT errors
\set VERBOSITY sqlstate
\c
ALTER TABLE p_depots DROP COLUMN town_id;
\c
\set SHOW_CONTEXT never
SET rowbranch.branch = 'main';
ALTER TABLE depots DROP COLUMN town_id;
\set SHOW_CONTEXT errors
\c
DELETE FROM p_depots_towns WHERE id = 4 RETURNING id;
\c
\set SHOW_CONTEXT never
SET rowbranch.branch = 'main';
DELETE FROM depots_towns WHERE id = 4 RETURNING id;
\set SHOW_CONTEXT errors
\c
ALTER TABLE p_depots ADD COLUMN town_id int REFERENCES p_depots_towns;
\c
\set SHOW_CONTEXT never
SET rowbranch.branch = 'main';
ALTER TABLE depots ADD COLUMN town_id int REFERENCES depots_towns;
\set SHOW_CONTEXT errors
\c
\set VERBOSITY default
INSERT INTO p_depots (id, town_id) VALUES (10, 99);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
\set SHOW_CONTEXT never
SET rowbranch.branch = 'df';
INSERT INTO depots (id, town_id) VALUES (10, 99);
\set SHOW_CONTEXT errors
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
ALTER TABLE p_depots_towns DROP COLUMN id CASCADE;
\set VERBOSITY sqlstate
\c
\set SHOW_CONTEXT never
SET rowbranch.branch = 'main';
\set VERBOSITY default
ALTER TABLE depots_towns DROP COLUMN id CASCADE;
\set VERBOSITY sqlstate
\set SHOW_CONTEXT errors
\c
INSERT INTO p_depots (id, town_id) VALUES (10, 99) RETURNING id;
\c
\set SHOW_CONTEXT never
SET rowbranch.branch = 'df';
INSERT INTO depots (id, town_id) VALUES (10, 99) RETURNING id;
\set SHOW_CONTEXT errors
\c
TRUNCATE p_depots_towns \; SELECT count(*) FROM p_depots_towns;
\c
\set SHOW_CONTEXT never
SET rowbranch.branch = 'main';
TRUNCATE depots_towns \; SELECT count(*) FROM depots_towns;
\set SHOW_CONTEXT errors
\c
SELECT count(*) FROM rowbranch.foreign_keys k WHERE k.name LIKE 'depots%';
\c
SELECT rowbranch.merge('df');
\c
SELECT string_agg(id::text, ',' ORDER BY id) FROM depots;
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE yards ADD COLUMN town_id int REFERENCES gone.yard_towns;
SET client_min_messages = warning;
DROP SCHEMA gone CASCADE;
\o
\c
ALTER TABLE yards DROP COLUMN code;
ALTER TABLE yards DROP COLUMN town_id;
INSERT INTO yards VALUES (2) RETURNING id;
SELECT count(*) FROM rowbranch.foreign_keys k WHERE k.name LIKE 'yard%';
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_columns;
DROP DATABASE rb_columns_plain;
DROP OWNED BY rb_columns_reader;
DROP ROLE rb_columns_reader;
