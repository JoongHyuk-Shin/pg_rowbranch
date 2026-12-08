\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_late_key_targets;
CREATE DATABASE rb_late_key_targets;
\c rb_late_key_targets :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE kinds (id int PRIMARY KEY, label text NOT NULL);
CREATE TABLE owners (id int PRIMARY KEY, code text NOT NULL UNIQUE);
CREATE TABLE pets (id int PRIMARY KEY, owner_code text, kind_id int, name text NOT NULL);
INSERT INTO kinds VALUES (1, 'cat'), (2, 'dog'), (3, 'bird'), (4, 'fish'), (5, 'frog');
INSERT INTO owners VALUES (1, 'o1'), (2, 'o2'), (3, 'o3');
INSERT INTO pets VALUES (1, 'o1', 1, 'p1'), (2, 'o2', 2, 'p2'), (3, NULL, 3, 'p3');
SELECT rowbranch.enable('owners');
SELECT rowbranch.enable('pets');
SELECT rowbranch.create_branch('f');
SELECT rowbranch.create_branch('g');
\o
\c
SET rowbranch.branch = 'main';
ALTER TABLE pets ADD CONSTRAINT pets_kind_fk FOREIGN KEY (kind_id) REFERENCES kinds;
ALTER TABLE pets ADD CONSTRAINT pets_owner_code_fk FOREIGN KEY (owner_code) REFERENCES owners (code);
SELECT 'made';
\c
SELECT count(*) FROM pg_trigger t WHERE t.tgrelid = 'kinds'::regclass AND t.tgfoid IN ('rowbranch.check_plain_parent_rows'::regproc, 'rowbranch.refuse_plain_parent_truncate'::regproc);
\c
SET rowbranch.branch = 'main';
ALTER TABLE pets ADD FOREIGN KEY (kind_id, name) REFERENCES kinds (id, label);
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
CREATE TABLE no_pk (id int, code text UNIQUE DEFERRABLE);
CREATE TABLE late_pk (id int PRIMARY KEY DEFERRABLE);
CREATE TABLE half_uq (code text);
INSERT INTO half_uq VALUES ('a'), ('a');
\o
\c
SET client_min_messages = warning;
\o /dev/null
\set VERBOSITY default
SET rowbranch.branch = 'main';
CREATE UNIQUE INDEX CONCURRENTLY half_uq_code ON half_uq (code);
\set VERBOSITY sqlstate
\o
\c
SET rowbranch.branch = 'main';
ALTER TABLE pets ADD FOREIGN KEY (kind_id) REFERENCES no_pk;
\c
SET rowbranch.branch = 'main';
ALTER TABLE pets ADD FOREIGN KEY (kind_id) REFERENCES late_pk;
\c
SET rowbranch.branch = 'main';
ALTER TABLE pets ADD FOREIGN KEY (owner_code) REFERENCES no_pk (code);
\c
SET rowbranch.branch = 'main';
ALTER TABLE pets ADD FOREIGN KEY (owner_code) REFERENCES half_uq (code);
\c
SET rowbranch.branch = 'main';
ALTER TABLE pets ADD FOREIGN KEY (kind_id) REFERENCES kinds ON DELETE CASCADE;
\c
SET rowbranch.branch = 'main';
ALTER TABLE pets ADD FOREIGN KEY (kind_id) REFERENCES kinds DEFERRABLE;
\c
SET rowbranch.branch = 'main';
CREATE VIEW kind_view AS SELECT * FROM kinds;
ALTER TABLE pets ADD FOREIGN KEY (kind_id) REFERENCES kind_view;
\c
SET rowbranch.branch = 'main';
DELETE FROM kinds WHERE id = 1;
\c
SET rowbranch.branch = 'main';
DELETE FROM pets WHERE id = 3;
\c
SET rowbranch.branch = 'f';
DELETE FROM pets WHERE id = 3;
\c
SET rowbranch.branch = 'main';
DELETE FROM kinds WHERE id = 3;
\c
SET rowbranch.branch = 'g';
UPDATE pets SET kind_id = 1 WHERE id = 3;
\c
SET rowbranch.branch = 'main';
DELETE FROM kinds WHERE id = 3 RETURNING id;
\c
SET rowbranch.branch = 'f';
INSERT INTO pets VALUES (10, NULL, 4, 'f fish');
\c
SET rowbranch.branch = 'main';
DELETE FROM kinds WHERE id = 4;
\c
SET rowbranch.branch = 'main';
UPDATE kinds SET id = 40 WHERE id = 4;
\c
SET rowbranch.branch = 'main';
UPDATE kinds SET label = 'goldfish' WHERE id = 4 RETURNING label;
\c
SET rowbranch.branch = 'main';
TRUNCATE kinds;
\c
SET rowbranch.branch = 'main';
TRUNCATE kinds, pets;
\c
SET rowbranch.branch = 'g';
INSERT INTO pets VALUES (20, NULL, 3, 'gone kind');
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
SELECT rowbranch.create_branch('h');
\o
\c
SET rowbranch.branch = 'h';
UPDATE pets SET kind_id = 77 WHERE id = 1;
\c
SET rowbranch.branch = 'f';
UPDATE pets SET kind_id = 5 WHERE id = 2;
\c
SET rowbranch.branch = 'main';
SELECT rowbranch.merge('f');
\c
SET rowbranch.branch = 'main';
SELECT kind_id FROM pets WHERE id = 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
SELECT rowbranch.create_branch('m');
ALTER TABLE pets DISABLE TRIGGER ALL;
\o
\c
SET rowbranch.branch = 'm';
INSERT INTO pets VALUES (21, NULL, 66, 'unchecked');
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
ALTER TABLE pets ENABLE TRIGGER ALL;
\o
\c
SET rowbranch.branch = 'main';
SELECT rowbranch.merge('m');
\c
SET rowbranch.branch = 'g';
INSERT INTO owners VALUES (9, 'o9');
INSERT INTO pets VALUES (22, 'o9', 1, 'g pet');
\c
SET rowbranch.branch = 'g';
DELETE FROM owners WHERE id = 9;
\c
SET rowbranch.branch = 'main';
SELECT count(*) FROM owners WHERE code = 'o9';
\c
SET rowbranch.branch = 'main';
ALTER TABLE pets ADD COLUMN sitter text REFERENCES owners (code);
SELECT count(*) FROM rowbranch.foreign_keys WHERE name = 'pets_sitter_fkey';
\c
SET rowbranch.branch = 'g';
UPDATE pets SET sitter = 'o404' WHERE id = 1;
\c
SET rowbranch.branch = 'g';
UPDATE pets SET sitter = 'o9' WHERE id = 1 RETURNING sitter;
\c
SET rowbranch.branch = 'main';
UPDATE pets SET sitter = 'o9' WHERE id = 1;
\c
SET rowbranch.branch = 'main';
ALTER TABLE kinds RENAME TO species;
\c
SET rowbranch.branch = 'f';
INSERT INTO pets VALUES (30, NULL, 88, 'renamed');
\c
SET rowbranch.branch = 'main';
DELETE FROM species WHERE id = 1;
\c
SET rowbranch.branch = 'main';
ALTER TABLE species RENAME COLUMN id TO species_id;
\c
SET rowbranch.branch = 'f';
INSERT INTO pets VALUES (31, NULL, 89, 'renamed column');
\c
SET rowbranch.branch = 'f';
INSERT INTO pets VALUES (32, NULL, 2, 'fine') RETURNING id;
\c
SET rowbranch.branch = 'main';
DELETE FROM species WHERE species_id = 1;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
CREATE TABLE colors (id int PRIMARY KEY);
INSERT INTO colors VALUES (1), (2);
ALTER TABLE pets ADD COLUMN color int;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE pets SET color = 9 WHERE id = 1;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
UPDATE pets SET color = 1 WHERE id = 2;
\o
\c
SET rowbranch.branch = 'main';
ALTER TABLE pets ADD CONSTRAINT pets_color_fk FOREIGN KEY (color) REFERENCES colors ON DELETE RESTRICT ON UPDATE RESTRICT NOT VALID;
SELECT 'added';
\c
SET rowbranch.branch = 'main';
DELETE FROM colors WHERE id = 1;
\c
SET rowbranch.branch = 'main';
UPDATE colors SET id = CASE id WHEN 1 THEN 3 ELSE 1 END WHERE id IN (1, 2);
\c
SET rowbranch.branch = 'main';
UPDATE colors SET id = id WHERE id = 1 RETURNING id;
\c
SET rowbranch.branch = 'main';
ALTER TABLE pets VALIDATE CONSTRAINT pets_color_fk;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE pets SET color = 2 WHERE id = 1;
\o
\c
SET rowbranch.branch = 'main';
ALTER TABLE pets VALIDATE CONSTRAINT pets_color_fk;
SELECT 'validated';
\c
SET rowbranch.branch = 'main';
DROP TABLE colors;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY default
DROP TABLE colors CASCADE;
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'f';
UPDATE pets SET color = 404 WHERE id = 1 RETURNING color;
\c
SELECT count(*) FROM rowbranch.foreign_keys WHERE name = 'pets_color_fk';
\c
SET rowbranch.branch = 'main';
ALTER TABLE pets DROP CONSTRAINT pets_kind_fk;
\c
SET rowbranch.branch = 'g';
INSERT INTO pets VALUES (40, NULL, 404, 'free') RETURNING kind_id;
\c
SELECT count(*) FROM pg_trigger t WHERE t.tgrelid = 'species'::regclass AND t.tgfoid IN ('rowbranch.check_plain_parent_rows'::regproc, 'rowbranch.refuse_plain_parent_truncate'::regproc);
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.drop_branch(n) FROM unnest(ARRAY['f', 'g', 'h', 'm']) n;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
CREATE TABLE tags (id int PRIMARY KEY);
CREATE TABLE notes (id int PRIMARY KEY, tag int);
SELECT rowbranch.enable('notes');
\o
\c
SET rowbranch.branch = 'main';
ALTER TABLE notes ADD FOREIGN KEY (tag) REFERENCES tags;
\c
SELECT count(*) FROM pg_trigger t WHERE t.tgrelid = 'tags'::regclass AND t.tgfoid IN ('rowbranch.check_plain_parent_rows'::regproc, 'rowbranch.refuse_plain_parent_truncate'::regproc);
\c
SET rowbranch.branch = 'main';
DROP TABLE notes;
\c
SELECT count(*) FROM pg_trigger t WHERE t.tgrelid = 'tags'::regclass AND t.tgfoid IN ('rowbranch.check_plain_parent_rows'::regproc, 'rowbranch.refuse_plain_parent_truncate'::regproc);
\c
SET rowbranch.branch = 'main';
DELETE FROM tags;
TRUNCATE tags;
SELECT 'free';
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
CREATE TABLE marks (id int PRIMARY KEY);
CREATE TABLE marked (id int PRIMARY KEY, mark int);
INSERT INTO marks VALUES (1), (2);
SELECT rowbranch.enable('marked');
ALTER TABLE marked ADD CONSTRAINT marked_mark_fk FOREIGN KEY (mark) REFERENCES marks;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
INSERT INTO marked VALUES (1, 1);
SELECT rowbranch.enable('marks');
SELECT rowbranch.create_branch('k');
\o
\c
SELECT count(*) FROM pg_trigger t WHERE t.tgfoid IN ('rowbranch.check_plain_parent_rows'::regproc, 'rowbranch.refuse_plain_parent_truncate'::regproc);
\c
SET rowbranch.branch = 'k';
DELETE FROM marks WHERE id = 2 RETURNING id;
\c
SET rowbranch.branch = 'k';
DELETE FROM marks WHERE id = 1;
\c
SET rowbranch.branch = 'k';
INSERT INTO marked VALUES (2, 2);
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.drop_branch('k');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
CREATE TABLE sizes (id int PRIMARY KEY);
CREATE TABLE boxes (id int PRIMARY KEY, size int);
SELECT rowbranch.enable('boxes');
ALTER TABLE boxes ADD CONSTRAINT boxes_size_fk FOREIGN KEY (size) REFERENCES sizes;
\o
\c
SET rowbranch.branch = 'main';
SELECT rowbranch.disable('boxes');
\c
SET rowbranch.branch = 'main';
ALTER TABLE boxes DROP CONSTRAINT boxes_size_fk;
SELECT 'disabled' FROM rowbranch.disable('boxes');
\c
SELECT count(*) FROM pg_trigger t WHERE t.tgrelid = 'sizes'::regclass AND t.tgfoid IN ('rowbranch.check_plain_parent_rows'::regproc, 'rowbranch.refuse_plain_parent_truncate'::regproc);
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_late_key_targets;
