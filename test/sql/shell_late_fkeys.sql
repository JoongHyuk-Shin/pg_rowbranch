\set VERBOSITY sqlstate
\set SHOW_CONTEXT never
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_late_fkeys;
DROP ROLE IF EXISTS rb_lf_owner;
DROP ROLE IF EXISTS rb_lf_other;
CREATE DATABASE rb_late_fkeys;
CREATE ROLE rb_lf_owner LOGIN;
CREATE ROLE rb_lf_other LOGIN;
\c rb_late_fkeys :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
GRANT CREATE ON SCHEMA public TO rb_lf_owner;
CREATE TABLE authors (id int PRIMARY KEY, name text NOT NULL, mentor int);
CREATE TABLE books (id int PRIMARY KEY, author_id int, title text NOT NULL);
CREATE TABLE plain_tags (tag text PRIMARY KEY);
CREATE TABLE early_refs (id int PRIMARY KEY, author_id int CONSTRAINT early_refs_author REFERENCES authors);
CREATE TABLE early_books (id int PRIMARY KEY, author_id int CONSTRAINT early_books_author REFERENCES authors);
CREATE TABLE writers (id int PRIMARY KEY);
CREATE TABLE essays (id int PRIMARY KEY, writer_id int);
SET ROLE rb_lf_owner;
CREATE TABLE owned (id int PRIMARY KEY, author_id int);
RESET ROLE;
INSERT INTO authors VALUES (1, 'ann', NULL), (2, 'bob', 1);
INSERT INTO books VALUES (10, 1, 'a1');
INSERT INTO plain_tags VALUES ('x');
INSERT INTO early_refs VALUES (1, 2);
INSERT INTO writers VALUES (1);
INSERT INTO essays VALUES (1, 1);
SELECT rowbranch.enable(t) FROM unnest(ARRAY['authors', 'books', 'owned', 'writers', 'essays', 'early_books']::regclass[]) t;
SELECT rowbranch.create_branch('f');
SELECT rowbranch.create_branch('f2', 'f');
\o
\c
SET rowbranch.branch = 'f';
INSERT INTO early_books VALUES (1, 99);
\c
SET rowbranch.branch = 'main';
ALTER TABLE early_books DROP CONSTRAINT early_books_author;
SET rowbranch.branch = 'f';
INSERT INTO early_books VALUES (1, 99) RETURNING author_id;
\c
SET rowbranch.branch = 'main';
ALTER TABLE books ADD FOREIGN KEY (author_id) REFERENCES authors ON DELETE SET NULL (title);
\c
SET rowbranch.branch = 'main';
CREATE TABLE nulling_late (id int, author_id int) \; ALTER TABLE nulling_late ADD FOREIGN KEY (author_id) REFERENCES authors ON UPDATE SET NULL;
\c
SET rowbranch.branch = 'main';
CREATE TABLE deferring_late (id int, author_id int) \; ALTER TABLE deferring_late ADD FOREIGN KEY (author_id) REFERENCES authors DEFERRABLE;
\c
SET rowbranch.branch = 'main';
ALTER TABLE books ADD FOREIGN KEY (title) REFERENCES plain_tags MATCH FULL DEFERRABLE;
\c
SET rowbranch.branch = 'main';
ALTER TABLE books ADD FOREIGN KEY (author_id) REFERENCES authors NOT ENFORCED;
\c
SET rowbranch.branch = 'main';
CREATE TABLE nv_refs (id int, author_id int) \; ALTER TABLE nv_refs ADD FOREIGN KEY (author_id) REFERENCES authors NOT VALID;
\c
SET rowbranch.branch = 'main';
CREATE TABLE cascading_late (id int, author_id int) \; ALTER TABLE cascading_late ADD FOREIGN KEY (author_id) REFERENCES authors ON DELETE CASCADE;
\c
SET rowbranch.branch = 'main';
CREATE TABLE deferring (id int, author_id int REFERENCES authors INITIALLY DEFERRED);
\c
SET rowbranch.branch = 'main';
ALTER TABLE books ADD FOREIGN KEY (title) REFERENCES authors (name);
\c
SET rowbranch.branch = 'main';
ALTER TABLE books ADD FOREIGN KEY (title) REFERENCES plain_tags;
\c
SET rowbranch.branch = 'main';
CREATE TABLE parted (id int, author_id int REFERENCES authors) PARTITION BY RANGE (id);
\c
SET rowbranch.branch = 'main';
CREATE TABLE cascading (id int, author_id int REFERENCES authors ON DELETE CASCADE);
\c
SET rowbranch.branch = 'main';
CREATE TEMP TABLE scratch (author_id int REFERENCES authors);
\c
SET rowbranch.branch = 'main';
ALTER TABLE books ADD FOREIGN KEY (nope) REFERENCES authors;
\c
SET rowbranch.branch = 'main';
ALTER TABLE books ADD FOREIGN KEY (title) REFERENCES authors;
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
CREATE FUNCTION int_num_eq(int, numeric) RETURNS boolean LANGUAGE sql IMMUTABLE AS 'SELECT $1::numeric = $2';
CREATE OPERATOR === (LEFTARG = int, RIGHTARG = numeric, FUNCTION = int_num_eq);
ALTER OPERATOR FAMILY integer_ops USING btree ADD OPERATOR 3 === (int, numeric), OPERATOR 3 pg_catalog.= (numeric, numeric);
CREATE TABLE odd_refs (id int PRIMARY KEY, author_id numeric REFERENCES authors);
\set VERBOSITY sqlstate
\c
SELECT string_agg(k.name, ' ' ORDER BY k.name) FROM rowbranch.foreign_keys k;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f2';
INSERT INTO books VALUES (11, 9, 'b1');
\o
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
ALTER TABLE books ADD FOREIGN KEY (author_id) REFERENCES authors;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
ALTER TABLE books ADD CONSTRAINT books_nv FOREIGN KEY (author_id) REFERENCES authors NOT VALID;
ALTER TABLE books VALIDATE CONSTRAINT books_nv;
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'f2';
DELETE FROM books WHERE id = 11;
\c
SET rowbranch.branch = 'main';
BEGIN;
ALTER TABLE books VALIDATE CONSTRAINT books_nv;
SELECT string_agg(s.lock, ', ' ORDER BY s.lock) FROM (SELECT format('%s of %s %s', CASE l.relation WHEN e.user_rel THEN 'view' WHEN e.data_rel THEN 'data' ELSE 'base' END, e.user_rel, l.mode) AS lock FROM pg_locks l JOIN rowbranch.enabled e ON l.relation IN (e.user_rel, e.data_rel, e.base_rel) WHERE l.pid = pg_backend_pid() AND l.mode <> 'AccessShareLock') s;
COMMIT;
ALTER TABLE books DROP CONSTRAINT books_nv;
\c
SET rowbranch.branch = 'f2';
DELETE FROM books WHERE id = 11;
\c
SET rowbranch.branch = 'main';
BEGIN;
ALTER TABLE books ADD FOREIGN KEY (author_id) REFERENCES authors;
ROLLBACK;
\c
SELECT string_agg(k.name, ' ' ORDER BY k.name) FROM rowbranch.foreign_keys k;
\c
SET rowbranch.branch = 'main';
ALTER TABLE books ADD FOREIGN KEY (author_id) REFERENCES authors;
ALTER TABLE books ADD FOREIGN KEY (author_id) REFERENCES authors (id);
\c
SELECT string_agg(k.name, ' ' ORDER BY k.name) FROM rowbranch.foreign_keys k;
\c
SET rowbranch.branch = 'main';
ALTER TABLE books ADD CONSTRAINT books_author_id_fkey FOREIGN KEY (author_id) REFERENCES authors;
\c
SET rowbranch.branch = 'main';
ALTER TABLE books ADD CONSTRAINT books_author_id_fkey1 CHECK (id > 0);
\c
SET rowbranch.branch = 'f2';
INSERT INTO books VALUES (12, 9, 'b2');
\c
SET rowbranch.branch = 'main';
ALTER TABLE books DROP CONSTRAINT books_author_id_fkey;
\c
SET rowbranch.branch = 'f';
INSERT INTO books VALUES (12, 9, 'b2');
\c
SET rowbranch.branch = 'main';
ALTER TABLE books DROP CONSTRAINT books_author_id_fkey;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY default
ALTER TABLE books DROP CONSTRAINT IF EXISTS books_author_id_fkey;
\set VERBOSITY sqlstate
SELECT 'done';
\c
SET rowbranch.branch = 'main';
PREPARE gone AS DELETE FROM writers WHERE id = $1;
EXECUTE gone(99);
ALTER TABLE essays ADD CONSTRAINT essays_writer FOREIGN KEY (writer_id) REFERENCES writers;
EXECUTE gone(1);
\c
SET rowbranch.branch = 'main';
ALTER TABLE books ADD CONSTRAINT again FOREIGN KEY (author_id) REFERENCES authors;
SELECT 'done';
\c
SET rowbranch.branch = 'f';
INSERT INTO books VALUES (10, 99, 'x') ON CONFLICT (id) DO UPDATE SET author_id = 99;
\c
SET rowbranch.branch = 'main';
ALTER TABLE authors ADD CONSTRAINT mentor_fkey FOREIGN KEY (mentor) REFERENCES authors;
\c
SET rowbranch.branch = 'f';
UPDATE authors SET mentor = 7 WHERE id = 1;
\c
SET rowbranch.branch = 'f';
INSERT INTO authors VALUES (3, 'cy', NULL), (4, 'dee', 3);
\c
SET rowbranch.branch = 'f';
DELETE FROM authors WHERE id = 3;
\c rb_late_fkeys rb_lf_other
SET rowbranch.branch = 'main';
ALTER TABLE owned ADD FOREIGN KEY (author_id) REFERENCES authors;
\c rb_late_fkeys rb_lf_owner
SET rowbranch.branch = 'main';
ALTER TABLE owned ADD FOREIGN KEY (author_id) REFERENCES authors;
\c rb_late_fkeys :"boot"
SET rowbranch.branch = 'main';
GRANT REFERENCES ON authors TO rb_lf_owner;
\c rb_late_fkeys rb_lf_owner
SET rowbranch.branch = 'main';
ALTER TABLE owned ADD FOREIGN KEY (author_id) REFERENCES authors;
\c
SET rowbranch.branch = 'f';
INSERT INTO owned VALUES (1, 77);
\c rb_late_fkeys :"boot"
SET rowbranch.branch = 'main';
CREATE TABLE plain_refs (id int PRIMARY KEY, author_id int CONSTRAINT plain_refs_author REFERENCES authors);
\c rb_late_fkeys rb_lf_other
SET rowbranch.branch = 'main';
ALTER TABLE plain_refs DROP CONSTRAINT plain_refs_author;
\c rb_late_fkeys :"boot"
SET rowbranch.branch = 'main';
CREATE TABLE wide_refs (id int PRIMARY KEY, author_id bigint REFERENCES authors);
\c
SET rowbranch.branch = 'f';
INSERT INTO wide_refs VALUES (1, 77);
\c
SET rowbranch.branch = 'main';
CREATE TABLE both_refs (id int PRIMARY KEY, author_id int REFERENCES authors, tag text REFERENCES plain_tags);
SELECT count(*) FROM pg_constraint WHERE conrelid = 'both_refs'::regclass AND contype = 'f';
\c
SET rowbranch.branch = 'main';
INSERT INTO both_refs VALUES (1, 77, 'x');
\c
SET rowbranch.branch = 'main';
INSERT INTO both_refs VALUES (1, 1, 'y');
\c
SET rowbranch.branch = 'main';
ALTER TABLE early_refs DROP CONSTRAINT early_refs_author;
SET rowbranch.branch = 'f2';
DELETE FROM authors WHERE id = 2 RETURNING id;
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
SET default_transaction_read_only = on;
DROP TABLE wide_refs;
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'main';
DROP TABLE wide_refs, plain_refs;
SELECT count(*) FROM rowbranch.foreign_keys k WHERE k.name IN ('wide_refs_author_id_fkey', 'plain_refs_author');
\c
SET rowbranch.branch = 'main';
CREATE VIEW both_view AS SELECT * FROM both_refs;
\c
SET rowbranch.branch = 'main';
DROP TABLE both_refs;
\c
SELECT count(*) FROM rowbranch.foreign_keys k WHERE k.name = 'both_refs_author_id_fkey';
\c
SET client_min_messages = warning;
\o /dev/null
DROP VIEW both_view;
DROP TABLE both_refs, owned;
SELECT rowbranch.drop_branch('f2');
SELECT rowbranch.drop_branch('f');
CREATE TABLE notes (id int PRIMARY KEY, book_id int REFERENCES books);
INSERT INTO notes VALUES (1, 10);
SELECT rowbranch.enable('notes');
CREATE TABLE shelves (id int PRIMARY KEY);
CREATE TABLE slots (id int PRIMARY KEY, shelf_id int);
INSERT INTO shelves VALUES (1);
INSERT INTO slots VALUES (1, 1), (2, 7);
ALTER TABLE slots ADD CONSTRAINT slots_shelf FOREIGN KEY (shelf_id) REFERENCES shelves NOT VALID;
CREATE TABLE racks (id int PRIMARY KEY, zone int, UNIQUE (id, zone));
CREATE TABLE boxes (id int PRIMARY KEY, rack_id int, zone int);
INSERT INTO racks VALUES (1, 1), (2, 1);
INSERT INTO boxes VALUES (1, 1, 1), (2, 2, 1);
CREATE TABLE depots (id int, zone int, PRIMARY KEY (id, zone));
CREATE TABLE loads (id int PRIMARY KEY, depot_id int, zone int, note text);
INSERT INTO depots VALUES (1, 1), (2, 1);
INSERT INTO loads VALUES (1, 1, 1), (2, NULL, NULL);
SELECT rowbranch.enable(t) FROM unnest(ARRAY['shelves', 'slots', 'racks', 'boxes', 'loads']::regclass[]) t;
SELECT rowbranch.create_branch('h');
\o
\c
SET rowbranch.branch = 'h';
INSERT INTO notes VALUES (2, 50);
\c
SET rowbranch.branch = 'h';
INSERT INTO books VALUES (50, NULL, 'h50');
INSERT INTO notes VALUES (2, 50) RETURNING id;
\c
SET rowbranch.branch = 'main';
INSERT INTO notes VALUES (2, 50);
\c
SELECT count(*) FROM pg_trigger t JOIN rowbranch.enabled e ON t.tgrelid = e.data_rel WHERE e.user_rel = 'notes'::regclass AND t.tgname LIKE 'rowbranch_insert_%';
\c
SET rowbranch.branch = 'main';
ALTER TABLE slots VALIDATE CONSTRAINT slots_shelf;
\c
SET rowbranch.branch = 'h';
DELETE FROM slots WHERE id = 2;
RESET rowbranch.branch;
DELETE FROM slots WHERE id = 2;
ALTER TABLE slots VALIDATE CONSTRAINT slots_shelf;
SELECT 'done';
\c
SET rowbranch.branch = 'main';
ALTER TABLE slots DROP CONSTRAINT slots_shelf;
ALTER TABLE slots ADD CONSTRAINT slots_shelf FOREIGN KEY (shelf_id) REFERENCES shelves ON DELETE CASCADE ON UPDATE CASCADE;
\c
SET rowbranch.branch = 'h';
UPDATE shelves SET id = 5 WHERE id = 1;
SELECT shelf_id FROM slots;
DELETE FROM shelves WHERE id = 5;
SELECT count(*) FROM slots;
\c
SET rowbranch.branch = 'main';
SELECT shelf_id FROM slots;
\c
SET rowbranch.branch = 'main';
ALTER TABLE slots DROP CONSTRAINT slots_shelf;
ALTER TABLE slots ADD CONSTRAINT slots_shelf FOREIGN KEY (shelf_id) REFERENCES shelves DEFERRABLE INITIALLY DEFERRED;
\c
SET rowbranch.branch = 'h';
BEGIN;
INSERT INTO slots VALUES (10, 8);
INSERT INTO shelves VALUES (8);
COMMIT;
SELECT shelf_id FROM slots WHERE id = 10;
\c
SET rowbranch.branch = 'h';
BEGIN;
INSERT INTO slots VALUES (11, 9);
COMMIT;
\c
SET rowbranch.branch = 'h';
BEGIN;
INSERT INTO slots VALUES (11, 9);
SET CONSTRAINTS slots_shelf IMMEDIATE;
\c
SET rowbranch.branch = 'main';
ALTER TABLE slots ADD COLUMN spare int CONSTRAINT slots_spare REFERENCES shelves INITIALLY DEFERRED;
\c
SET rowbranch.branch = 'h';
BEGIN;
INSERT INTO slots VALUES (12, NULL, 20);
INSERT INTO shelves VALUES (20);
COMMIT;
SELECT spare FROM slots WHERE id = 12;
\c
SET rowbranch.branch = 'main';
ALTER TABLE slots DROP CONSTRAINT slots_spare;
ALTER TABLE slots ADD CONSTRAINT slots_spare FOREIGN KEY (spare) REFERENCES shelves DEFERRABLE;
\c
SET rowbranch.branch = 'h';
INSERT INTO slots VALUES (13, NULL, 30);
\c
SET rowbranch.branch = 'h';
BEGIN;
SET CONSTRAINTS slots_spare DEFERRED;
INSERT INTO slots VALUES (13, NULL, 30);
INSERT INTO shelves VALUES (30);
COMMIT;
SELECT spare FROM slots WHERE id = 13;
\c
SET rowbranch.branch = 'main';
ALTER TABLE slots DROP CONSTRAINT slots_shelf;
ALTER TABLE slots DROP CONSTRAINT slots_spare;
\c
SET rowbranch.branch = 'h';
BEGIN;
INSERT INTO slots VALUES (14, 99, 99);
COMMIT;
SELECT count(*) FROM slots WHERE id = 14;
\c
SELECT count(*) FROM pg_constraint WHERE conname IN ('slots_shelf', 'slots_spare');
\c
SET rowbranch.branch = 'main';
ALTER TABLE boxes ADD CONSTRAINT boxes_rack FOREIGN KEY (rack_id, zone) REFERENCES racks (id, zone) ON UPDATE SET NULL ON DELETE SET NULL (rack_id);
\c
SET rowbranch.branch = 'h';
DELETE FROM racks WHERE id = 1;
UPDATE racks SET id = 20 WHERE id = 2;
SELECT id, rack_id, zone FROM boxes ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT id, rack_id, zone FROM boxes ORDER BY id;
\c
SET rowbranch.branch = 'h';
INSERT INTO loads VALUES (3, 9, NULL);
\c
SET rowbranch.branch = 'main';
ALTER TABLE loads ADD CONSTRAINT loads_depot FOREIGN KEY (depot_id, zone) REFERENCES depots MATCH FULL;
\c
SET rowbranch.branch = 'h';
DELETE FROM loads WHERE id = 3;
\c
SET rowbranch.branch = 'main';
ALTER TABLE loads ADD CONSTRAINT loads_depot FOREIGN KEY (depot_id, zone) REFERENCES depots MATCH FULL;
\c
SELECT string_agg(k.name, ' ' ORDER BY k.name) FROM rowbranch.foreign_keys k;
\c
SET rowbranch.branch = 'h';
INSERT INTO loads VALUES (4, NULL, 1);
\c
SET rowbranch.branch = 'h';
INSERT INTO loads VALUES (4, 1, 7);
\c
SET rowbranch.branch = 'h';
UPDATE loads SET zone = NULL WHERE id = 1;
\c
SET rowbranch.branch = 'h';
INSERT INTO loads VALUES (4, NULL, NULL) RETURNING id;
UPDATE loads SET zone = NULL, depot_id = NULL WHERE id = 1 RETURNING id;
\c
SET rowbranch.branch = 'main';
DELETE FROM depots WHERE id = 1;
\c
SET rowbranch.branch = 'main';
DELETE FROM depots WHERE id = 2 RETURNING id;
\c
SET rowbranch.branch = 'h';
ALTER TABLE loads DISABLE TRIGGER ALL;
INSERT INTO loads VALUES (5, 1, NULL);
ALTER TABLE loads ENABLE TRIGGER ALL;
\c
SET rowbranch.branch = 'main';
SELECT rowbranch.merge('h');
\c
SET rowbranch.branch = 'h';
UPDATE loads SET depot_id = NULL WHERE id = 5 RETURNING id;
\c
SET rowbranch.branch = 'main';
ALTER TABLE loads DROP CONSTRAINT loads_depot;
INSERT INTO loads VALUES (6, 1, NULL), (7, 8, 8);
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('nv');
\o
\c
SET rowbranch.branch = 'main';
ALTER TABLE loads ADD CONSTRAINT loads_depot FOREIGN KEY (depot_id, zone) REFERENCES depots MATCH FULL NOT VALID;
\c
SET rowbranch.branch = 'main';
UPDATE loads SET note = 'x' WHERE id = 6;
\c
SET rowbranch.branch = 'nv';
UPDATE loads SET note = 'x' WHERE id = 6;
\c
SET rowbranch.branch = 'nv';
UPDATE loads SET note = 'x' WHERE id IN (1, 2, 7) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'nv';
INSERT INTO loads VALUES (8, 1, NULL);
\c
SET rowbranch.branch = 'nv';
DELETE FROM loads WHERE id IN (6, 7);
\c
SET rowbranch.branch = 'main';
DELETE FROM loads WHERE id IN (6, 7);
\c
SET rowbranch.branch = 'h';
INSERT INTO loads VALUES (9, NULL, NULL);
\c
SET rowbranch.branch = 'h';
ALTER TABLE loads DISABLE TRIGGER ALL;
UPDATE loads SET zone = 1 WHERE id = 9;
ALTER TABLE loads ENABLE TRIGGER ALL;
\c
SET rowbranch.branch = 'main';
ALTER TABLE loads VALIDATE CONSTRAINT loads_depot;
\c
SET rowbranch.branch = 'h';
DELETE FROM loads WHERE id = 9;
\c
SET rowbranch.branch = 'main';
ALTER TABLE loads VALIDATE CONSTRAINT loads_depot;
SELECT validated FROM rowbranch.foreign_keys WHERE name = 'loads_depot';
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.drop_branch('h');
SELECT rowbranch.drop_branch('nv');
SELECT rowbranch.enable('depots');
SELECT rowbranch.create_branch('i');
\o
\c
SET rowbranch.branch = 'i';
INSERT INTO depots VALUES (5, 5);
INSERT INTO loads VALUES (10, 5, 5) RETURNING id;
\c
SET rowbranch.branch = 'i';
INSERT INTO loads VALUES (11, 5, NULL);
\c
SET rowbranch.branch = 'main';
INSERT INTO loads VALUES (10, 5, 5);
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_late_fkeys;
DROP OWNED BY rb_lf_owner, rb_lf_other;
DROP ROLE rb_lf_owner, rb_lf_other;
