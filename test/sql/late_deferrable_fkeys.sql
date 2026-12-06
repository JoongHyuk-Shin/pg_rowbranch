\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE owners_on_main (id int PRIMARY KEY, name text NOT NULL);
CREATE TABLE pets_on_main (id int PRIMARY KEY, owner_id int, name text NOT NULL);
CREATE TABLE toys_on_main (id int PRIMARY KEY, pet_id int, name text NOT NULL);
CREATE TABLE tags_on_main (id int PRIMARY KEY, owner_id int DEFAULT 6, label text NOT NULL);
INSERT INTO owners_on_main SELECT k, 'owner' || k FROM generate_series(1, 6) k;
INSERT INTO pets_on_main VALUES (1, 1, 'p1'), (2, 2, 'p2'), (3, 3, 'p3'), (4, NULL, 'stray'), (5, 5, 'p5'), (6, 5, 'p6');
INSERT INTO toys_on_main VALUES (1, 1, 't1'), (2, 2, 't2'), (3, 3, 't3'), (4, 5, 't4'), (5, 6, 't5'), (6, NULL, 'lost');
INSERT INTO tags_on_main VALUES (1, 1, 'a'), (2, 2, 'b'), (3, 3, 'c'), (4, 4, 'd'), (5, NULL, 'e');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE owners (id int PRIMARY KEY, name text NOT NULL);
CREATE TABLE pets (id int PRIMARY KEY, owner_id int, name text NOT NULL);
CREATE TABLE toys (id int PRIMARY KEY, pet_id int, name text NOT NULL);
CREATE TABLE tags (id int PRIMARY KEY, owner_id int DEFAULT 6, label text NOT NULL);
INSERT INTO owners SELECT k, 'owner' || k FROM generate_series(1, 6) k;
INSERT INTO pets VALUES (1, 1, 'p1'), (2, 2, 'p2'), (3, 3, 'p3'), (4, NULL, 'stray'), (5, 5, 'p5'), (6, 5, 'p6');
INSERT INTO toys VALUES (1, 1, 't1'), (2, 2, 't2'), (3, 3, 't3'), (4, 5, 't4'), (5, 6, 't5'), (6, NULL, 'lost');
INSERT INTO tags VALUES (1, 1, 'a'), (2, 2, 'b'), (3, 3, 'c'), (4, 4, 'd'), (5, NULL, 'e');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('owners');
SELECT rowbranch.enable('pets');
SELECT rowbranch.enable('toys');
SELECT rowbranch.enable('tags');
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.enabled;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE owners_on_f (id int PRIMARY KEY, name text NOT NULL);
CREATE TABLE pets_on_f (id int PRIMARY KEY, owner_id int, name text NOT NULL);
CREATE TABLE toys_on_f (id int PRIMARY KEY, pet_id int, name text NOT NULL);
CREATE TABLE tags_on_f (id int PRIMARY KEY, owner_id int DEFAULT 6, label text NOT NULL);
SET session_replication_role = replica;
INSERT INTO owners_on_f SELECT * FROM owners_on_main;
CREATE TABLE owners_on_base_of_f AS SELECT * FROM owners_on_main;
INSERT INTO pets_on_f SELECT * FROM pets_on_main;
CREATE TABLE pets_on_base_of_f AS SELECT * FROM pets_on_main;
INSERT INTO toys_on_f SELECT * FROM toys_on_main;
CREATE TABLE toys_on_base_of_f AS SELECT * FROM toys_on_main;
INSERT INTO tags_on_f SELECT * FROM tags_on_main;
CREATE TABLE tags_on_base_of_f AS SELECT * FROM tags_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f', 'main');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE owners_on_g (id int PRIMARY KEY, name text NOT NULL);
CREATE TABLE pets_on_g (id int PRIMARY KEY, owner_id int, name text NOT NULL);
CREATE TABLE toys_on_g (id int PRIMARY KEY, pet_id int, name text NOT NULL);
CREATE TABLE tags_on_g (id int PRIMARY KEY, owner_id int DEFAULT 6, label text NOT NULL);
SET session_replication_role = replica;
INSERT INTO owners_on_g SELECT * FROM owners_on_main;
CREATE TABLE owners_on_base_of_g AS SELECT * FROM owners_on_main;
INSERT INTO pets_on_g SELECT * FROM pets_on_main;
CREATE TABLE pets_on_base_of_g AS SELECT * FROM pets_on_main;
INSERT INTO toys_on_g SELECT * FROM toys_on_main;
CREATE TABLE toys_on_base_of_g AS SELECT * FROM toys_on_main;
INSERT INTO tags_on_g SELECT * FROM tags_on_main;
CREATE TABLE tags_on_base_of_g AS SELECT * FROM tags_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('g', 'main');
\o
\c
SET client_min_messages = warning;
INSERT INTO toys_on_g VALUES (10, 99, 'no pet') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO toys VALUES (10, 99, 'no pet') RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE pets_on_main ADD CONSTRAINT pets_owner_fk FOREIGN KEY (owner_id) REFERENCES owners_on_main (id) DEFERRABLE INITIALLY DEFERRED;
ALTER TABLE pets_on_f ADD CONSTRAINT pets_owner_fk FOREIGN KEY (owner_id) REFERENCES owners_on_f (id) DEFERRABLE INITIALLY DEFERRED;
ALTER TABLE pets_on_g ADD CONSTRAINT pets_owner_fk FOREIGN KEY (owner_id) REFERENCES owners_on_g (id) DEFERRABLE INITIALLY DEFERRED;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE pets ADD CONSTRAINT pets_owner_fk FOREIGN KEY (owner_id) REFERENCES owners (id) DEFERRABLE INITIALLY DEFERRED;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE toys_on_main ADD CONSTRAINT toys_pet_fk FOREIGN KEY (pet_id) REFERENCES pets_on_main (id) DEFERRABLE INITIALLY IMMEDIATE;
ALTER TABLE toys_on_f ADD CONSTRAINT toys_pet_fk FOREIGN KEY (pet_id) REFERENCES pets_on_f (id) DEFERRABLE INITIALLY IMMEDIATE;
ALTER TABLE toys_on_g ADD CONSTRAINT toys_pet_fk FOREIGN KEY (pet_id) REFERENCES pets_on_g (id) DEFERRABLE INITIALLY IMMEDIATE;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE toys ADD CONSTRAINT toys_pet_fk FOREIGN KEY (pet_id) REFERENCES pets (id) DEFERRABLE INITIALLY IMMEDIATE;
\o
\c
SET client_min_messages = warning;
DELETE FROM toys_on_g WHERE id = 10 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM toys WHERE id = 10 RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE toys_on_main ADD CONSTRAINT toys_pet_fk FOREIGN KEY (pet_id) REFERENCES pets_on_main (id) DEFERRABLE INITIALLY IMMEDIATE;
ALTER TABLE toys_on_f ADD CONSTRAINT toys_pet_fk FOREIGN KEY (pet_id) REFERENCES pets_on_f (id) DEFERRABLE INITIALLY IMMEDIATE;
ALTER TABLE toys_on_g ADD CONSTRAINT toys_pet_fk FOREIGN KEY (pet_id) REFERENCES pets_on_g (id) DEFERRABLE INITIALLY IMMEDIATE;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE toys ADD CONSTRAINT toys_pet_fk FOREIGN KEY (pet_id) REFERENCES pets (id) DEFERRABLE INITIALLY IMMEDIATE;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE pets_on_main ADD CONSTRAINT pets_owner_fk FOREIGN KEY (owner_id) REFERENCES owners_on_main (id) DEFERRABLE INITIALLY DEFERRED;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE pets ADD CONSTRAINT pets_owner_fk FOREIGN KEY (owner_id) REFERENCES owners (id) DEFERRABLE INITIALLY DEFERRED;
\o
\c
SET client_min_messages = warning;
BEGIN;
INSERT INTO pets_on_main VALUES (100, 101, 'before its owner');
INSERT INTO owners_on_main VALUES (101, 'late owner');
COMMIT;
SELECT count(*) FROM pets_on_main;
\c
SET client_min_messages = warning;
BEGIN;
INSERT INTO pets VALUES (100, 101, 'before its owner');
INSERT INTO owners VALUES (101, 'late owner');
COMMIT;
SELECT count(*) FROM pets;
\c
SET client_min_messages = warning;
BEGIN;
INSERT INTO pets_on_main VALUES (102, 404, 'orphan');
COMMIT;
\c
SET client_min_messages = warning;
BEGIN;
INSERT INTO pets VALUES (102, 404, 'orphan');
COMMIT;
\c
SET client_min_messages = warning;
BEGIN;
INSERT INTO pets_on_main VALUES (103, 405, 'pending');
SET CONSTRAINTS ALL IMMEDIATE;
\c
SET client_min_messages = warning;
BEGIN;
INSERT INTO pets VALUES (103, 405, 'pending');
SET CONSTRAINTS ALL IMMEDIATE;
\c
SET client_min_messages = warning;
BEGIN;
SET CONSTRAINTS pets_owner_fk IMMEDIATE;
INSERT INTO pets_on_main VALUES (104, 406, 'at once');
\c
SET client_min_messages = warning;
BEGIN;
SET CONSTRAINTS pets_owner_fk IMMEDIATE;
INSERT INTO pets VALUES (104, 406, 'at once');
\c
SET client_min_messages = warning;
INSERT INTO toys_on_main VALUES (100, 407, 'bad');
\c
SET client_min_messages = warning;
INSERT INTO toys VALUES (100, 407, 'bad');
\c
SET client_min_messages = warning;
BEGIN;
SET CONSTRAINTS toys_pet_fk DEFERRED;
INSERT INTO toys_on_main VALUES (105, 106, 'before its pet');
INSERT INTO pets_on_main VALUES (106, NULL, 'late pet');
COMMIT;
SELECT count(*) FROM toys_on_main;
\c
SET client_min_messages = warning;
BEGIN;
SET CONSTRAINTS toys_pet_fk DEFERRED;
INSERT INTO toys VALUES (105, 106, 'before its pet');
INSERT INTO pets VALUES (106, NULL, 'late pet');
COMMIT;
SELECT count(*) FROM toys;
\c
SET client_min_messages = warning;
BEGIN;
DELETE FROM owners_on_main WHERE id = 1;
UPDATE pets_on_main SET owner_id = 2 WHERE owner_id = 1;
COMMIT;
SELECT count(*) FROM owners_on_main;
\c
SET client_min_messages = warning;
BEGIN;
DELETE FROM owners WHERE id = 1;
UPDATE pets SET owner_id = 2 WHERE owner_id = 1;
COMMIT;
SELECT count(*) FROM owners;
\c
SET client_min_messages = warning;
BEGIN;
DELETE FROM owners_on_main WHERE id = 3;
COMMIT;
\c
SET client_min_messages = warning;
BEGIN;
DELETE FROM owners WHERE id = 3;
COMMIT;
\c
SET client_min_messages = warning;
BEGIN;
SAVEPOINT s;
INSERT INTO pets_on_main VALUES (107, 408, 'rolled back');
ROLLBACK TO s;
INSERT INTO pets_on_main VALUES (108, 2, 'kept');
COMMIT;
SELECT count(*) FROM pets_on_main;
\c
SET client_min_messages = warning;
BEGIN;
SAVEPOINT s;
INSERT INTO pets VALUES (107, 408, 'rolled back');
ROLLBACK TO s;
INSERT INTO pets VALUES (108, 2, 'kept');
COMMIT;
SELECT count(*) FROM pets;
\c
SET client_min_messages = warning;
BEGIN;
INSERT INTO pets_on_f VALUES (200, 201, 'before its owner');
INSERT INTO owners_on_f VALUES (201, 'late owner');
COMMIT;
SELECT count(*) FROM pets_on_f;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN;
INSERT INTO pets VALUES (200, 201, 'before its owner');
INSERT INTO owners VALUES (201, 'late owner');
COMMIT;
SELECT count(*) FROM pets;
\c
SET client_min_messages = warning;
BEGIN;
INSERT INTO pets_on_f VALUES (202, 404, 'orphan');
COMMIT;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN;
INSERT INTO pets VALUES (202, 404, 'orphan');
COMMIT;
\c
SET client_min_messages = warning;
BEGIN;
INSERT INTO pets_on_f VALUES (203, 405, 'pending');
SET CONSTRAINTS ALL IMMEDIATE;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN;
INSERT INTO pets VALUES (203, 405, 'pending');
SET CONSTRAINTS ALL IMMEDIATE;
\c
SET client_min_messages = warning;
BEGIN;
SET CONSTRAINTS pets_owner_fk IMMEDIATE;
INSERT INTO pets_on_f VALUES (204, 406, 'at once');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN;
SET CONSTRAINTS pets_owner_fk IMMEDIATE;
INSERT INTO pets VALUES (204, 406, 'at once');
\c
SET client_min_messages = warning;
INSERT INTO toys_on_f VALUES (200, 407, 'bad');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO toys VALUES (200, 407, 'bad');
\c
SET client_min_messages = warning;
BEGIN;
SET CONSTRAINTS toys_pet_fk DEFERRED;
INSERT INTO toys_on_f VALUES (205, 206, 'before its pet');
INSERT INTO pets_on_f VALUES (206, NULL, 'late pet');
COMMIT;
SELECT count(*) FROM toys_on_f;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN;
SET CONSTRAINTS toys_pet_fk DEFERRED;
INSERT INTO toys VALUES (205, 206, 'before its pet');
INSERT INTO pets VALUES (206, NULL, 'late pet');
COMMIT;
SELECT count(*) FROM toys;
\c
SET client_min_messages = warning;
BEGIN;
DELETE FROM owners_on_f WHERE id = 1;
UPDATE pets_on_f SET owner_id = 2 WHERE owner_id = 1;
COMMIT;
SELECT count(*) FROM owners_on_f;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN;
DELETE FROM owners WHERE id = 1;
UPDATE pets SET owner_id = 2 WHERE owner_id = 1;
COMMIT;
SELECT count(*) FROM owners;
\c
SET client_min_messages = warning;
BEGIN;
DELETE FROM owners_on_f WHERE id = 3;
COMMIT;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN;
DELETE FROM owners WHERE id = 3;
COMMIT;
\c
SET client_min_messages = warning;
BEGIN;
SAVEPOINT s;
INSERT INTO pets_on_f VALUES (207, 408, 'rolled back');
ROLLBACK TO s;
INSERT INTO pets_on_f VALUES (208, 2, 'kept');
COMMIT;
SELECT count(*) FROM pets_on_f;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN;
SAVEPOINT s;
INSERT INTO pets VALUES (207, 408, 'rolled back');
ROLLBACK TO s;
INSERT INTO pets VALUES (208, 2, 'kept');
COMMIT;
SELECT count(*) FROM pets;
\c
SET client_min_messages = warning;
BEGIN;
INSERT INTO pets_on_g VALUES (300, 301, 'before its owner');
INSERT INTO owners_on_g VALUES (301, 'late owner');
COMMIT;
SELECT count(*) FROM pets_on_g;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
BEGIN;
INSERT INTO pets VALUES (300, 301, 'before its owner');
INSERT INTO owners VALUES (301, 'late owner');
COMMIT;
SELECT count(*) FROM pets;
\c
SET client_min_messages = warning;
BEGIN;
INSERT INTO pets_on_g VALUES (302, 404, 'orphan');
COMMIT;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
BEGIN;
INSERT INTO pets VALUES (302, 404, 'orphan');
COMMIT;
\c
SET client_min_messages = warning;
BEGIN;
INSERT INTO pets_on_g VALUES (303, 405, 'pending');
SET CONSTRAINTS ALL IMMEDIATE;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
BEGIN;
INSERT INTO pets VALUES (303, 405, 'pending');
SET CONSTRAINTS ALL IMMEDIATE;
\c
SET client_min_messages = warning;
BEGIN;
SET CONSTRAINTS pets_owner_fk IMMEDIATE;
INSERT INTO pets_on_g VALUES (304, 406, 'at once');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
BEGIN;
SET CONSTRAINTS pets_owner_fk IMMEDIATE;
INSERT INTO pets VALUES (304, 406, 'at once');
\c
SET client_min_messages = warning;
INSERT INTO toys_on_g VALUES (300, 407, 'bad');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO toys VALUES (300, 407, 'bad');
\c
SET client_min_messages = warning;
BEGIN;
SET CONSTRAINTS toys_pet_fk DEFERRED;
INSERT INTO toys_on_g VALUES (305, 306, 'before its pet');
INSERT INTO pets_on_g VALUES (306, NULL, 'late pet');
COMMIT;
SELECT count(*) FROM toys_on_g;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
BEGIN;
SET CONSTRAINTS toys_pet_fk DEFERRED;
INSERT INTO toys VALUES (305, 306, 'before its pet');
INSERT INTO pets VALUES (306, NULL, 'late pet');
COMMIT;
SELECT count(*) FROM toys;
\c
SET client_min_messages = warning;
BEGIN;
DELETE FROM owners_on_g WHERE id = 1;
UPDATE pets_on_g SET owner_id = 2 WHERE owner_id = 1;
COMMIT;
SELECT count(*) FROM owners_on_g;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
BEGIN;
DELETE FROM owners WHERE id = 1;
UPDATE pets SET owner_id = 2 WHERE owner_id = 1;
COMMIT;
SELECT count(*) FROM owners;
\c
SET client_min_messages = warning;
BEGIN;
DELETE FROM owners_on_g WHERE id = 3;
COMMIT;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
BEGIN;
DELETE FROM owners WHERE id = 3;
COMMIT;
\c
SET client_min_messages = warning;
BEGIN;
SAVEPOINT s;
INSERT INTO pets_on_g VALUES (307, 408, 'rolled back');
ROLLBACK TO s;
INSERT INTO pets_on_g VALUES (308, 2, 'kept');
COMMIT;
SELECT count(*) FROM pets_on_g;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
BEGIN;
SAVEPOINT s;
INSERT INTO pets VALUES (307, 408, 'rolled back');
ROLLBACK TO s;
INSERT INTO pets VALUES (308, 2, 'kept');
COMMIT;
SELECT count(*) FROM pets;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM owners_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM owners r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM pets_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM pets r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM toys_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM toys r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM tags_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM tags r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM owners_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM owners r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM pets_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM pets r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM toys_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM toys r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM tags_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM tags r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM owners_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM owners r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM pets_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM pets r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM toys_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM toys r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM tags_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM tags r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM owners_on_f b FULL JOIN owners_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'owners'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM pets_on_f b FULL JOIN pets_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'pets'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM toys_on_f b FULL JOIN toys_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'toys'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM tags_on_f b FULL JOIN tags_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'tags'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM owners_on_g b FULL JOIN owners_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'owners'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM pets_on_g b FULL JOIN pets_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'pets'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM toys_on_g b FULL JOIN toys_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'toys'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM tags_on_g b FULL JOIN tags_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'tags'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE owners_on_k (id int PRIMARY KEY, name text NOT NULL);
CREATE TABLE pets_on_k (id int PRIMARY KEY, owner_id int, name text NOT NULL);
CREATE TABLE toys_on_k (id int PRIMARY KEY, pet_id int, name text NOT NULL);
CREATE TABLE tags_on_k (id int PRIMARY KEY, owner_id int DEFAULT 6, label text NOT NULL);
ALTER TABLE pets_on_k ADD CONSTRAINT pets_owner_fk FOREIGN KEY (owner_id) REFERENCES owners_on_k (id) DEFERRABLE INITIALLY DEFERRED;
ALTER TABLE toys_on_k ADD CONSTRAINT toys_pet_fk FOREIGN KEY (pet_id) REFERENCES pets_on_k (id) DEFERRABLE INITIALLY IMMEDIATE;
SET session_replication_role = replica;
INSERT INTO owners_on_k SELECT * FROM owners_on_f;
CREATE TABLE owners_on_base_of_k AS SELECT * FROM owners_on_f;
INSERT INTO pets_on_k SELECT * FROM pets_on_f;
CREATE TABLE pets_on_base_of_k AS SELECT * FROM pets_on_f;
INSERT INTO toys_on_k SELECT * FROM toys_on_f;
CREATE TABLE toys_on_base_of_k AS SELECT * FROM toys_on_f;
INSERT INTO tags_on_k SELECT * FROM tags_on_f;
CREATE TABLE tags_on_base_of_k AS SELECT * FROM tags_on_f;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('k', 'f');
\o
\c
SET client_min_messages = warning;
BEGIN;
INSERT INTO pets_on_k VALUES (500, 501, 'k pet');
INSERT INTO owners_on_k VALUES (501, 'k owner');
COMMIT;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
BEGIN;
INSERT INTO pets VALUES (500, 501, 'k pet');
INSERT INTO owners VALUES (501, 'k owner');
COMMIT;
\c
SET client_min_messages = warning;
BEGIN;
INSERT INTO pets_on_k VALUES (502, 409, 'k orphan');
COMMIT;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
BEGIN;
INSERT INTO pets VALUES (502, 409, 'k orphan');
COMMIT;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE owners_on_m (id int PRIMARY KEY, name text NOT NULL);
CREATE TABLE pets_on_m (id int PRIMARY KEY, owner_id int, name text NOT NULL);
CREATE TABLE toys_on_m (id int PRIMARY KEY, pet_id int, name text NOT NULL);
CREATE TABLE tags_on_m (id int PRIMARY KEY, owner_id int DEFAULT 6, label text NOT NULL);
ALTER TABLE pets_on_m ADD CONSTRAINT pets_owner_fk FOREIGN KEY (owner_id) REFERENCES owners_on_m (id) DEFERRABLE INITIALLY DEFERRED;
ALTER TABLE toys_on_m ADD CONSTRAINT toys_pet_fk FOREIGN KEY (pet_id) REFERENCES pets_on_m (id) DEFERRABLE INITIALLY IMMEDIATE;
SET session_replication_role = replica;
INSERT INTO owners_on_m SELECT * FROM owners_on_main;
CREATE TABLE owners_on_base_of_m AS SELECT * FROM owners_on_main;
INSERT INTO pets_on_m SELECT * FROM pets_on_main;
CREATE TABLE pets_on_base_of_m AS SELECT * FROM pets_on_main;
INSERT INTO toys_on_m SELECT * FROM toys_on_main;
CREATE TABLE toys_on_base_of_m AS SELECT * FROM toys_on_main;
INSERT INTO tags_on_m SELECT * FROM tags_on_main;
CREATE TABLE tags_on_base_of_m AS SELECT * FROM tags_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('m', 'main');
\o
\c
SET client_min_messages = warning;
BEGIN;
INSERT INTO pets_on_m VALUES (600, 601, 'm pet');
INSERT INTO owners_on_m VALUES (601, 'm owner');
COMMIT;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
BEGIN;
INSERT INTO pets VALUES (600, 601, 'm pet');
INSERT INTO owners VALUES (601, 'm owner');
COMMIT;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM owners_on_m b FULL JOIN owners_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM pets_on_m b FULL JOIN pets_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM toys_on_m b FULL JOIN toys_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM tags_on_m b FULL JOIN tags_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
\o /dev/null
SET session_replication_role = replica;
CREATE TEMP TABLE moved_owners AS SELECT coalesce(b.id, o.id) AS id FROM owners_on_m b FULL JOIN owners_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o);
DELETE FROM owners_on_main WHERE id IN (SELECT id FROM moved_owners);
INSERT INTO owners_on_main SELECT * FROM owners_on_m WHERE id IN (SELECT id FROM moved_owners);
DELETE FROM owners_on_m;
DELETE FROM owners_on_base_of_m;
INSERT INTO owners_on_m SELECT * FROM owners_on_main;
INSERT INTO owners_on_base_of_m SELECT * FROM owners_on_main;
CREATE TEMP TABLE moved_pets AS SELECT coalesce(b.id, o.id) AS id FROM pets_on_m b FULL JOIN pets_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o);
DELETE FROM pets_on_main WHERE id IN (SELECT id FROM moved_pets);
INSERT INTO pets_on_main SELECT * FROM pets_on_m WHERE id IN (SELECT id FROM moved_pets);
DELETE FROM pets_on_m;
DELETE FROM pets_on_base_of_m;
INSERT INTO pets_on_m SELECT * FROM pets_on_main;
INSERT INTO pets_on_base_of_m SELECT * FROM pets_on_main;
CREATE TEMP TABLE moved_toys AS SELECT coalesce(b.id, o.id) AS id FROM toys_on_m b FULL JOIN toys_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o);
DELETE FROM toys_on_main WHERE id IN (SELECT id FROM moved_toys);
INSERT INTO toys_on_main SELECT * FROM toys_on_m WHERE id IN (SELECT id FROM moved_toys);
DELETE FROM toys_on_m;
DELETE FROM toys_on_base_of_m;
INSERT INTO toys_on_m SELECT * FROM toys_on_main;
INSERT INTO toys_on_base_of_m SELECT * FROM toys_on_main;
CREATE TEMP TABLE moved_tags AS SELECT coalesce(b.id, o.id) AS id FROM tags_on_m b FULL JOIN tags_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o);
DELETE FROM tags_on_main WHERE id IN (SELECT id FROM moved_tags);
INSERT INTO tags_on_main SELECT * FROM tags_on_m WHERE id IN (SELECT id FROM moved_tags);
DELETE FROM tags_on_m;
DELETE FROM tags_on_base_of_m;
INSERT INTO tags_on_m SELECT * FROM tags_on_main;
INSERT INTO tags_on_base_of_m SELECT * FROM tags_on_main;
\o
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('m');
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM owners_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM owners r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM pets_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM pets r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM toys_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM toys r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM tags_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM tags r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM owners_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM owners r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM pets_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM pets r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM toys_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM toys r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM tags_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM tags r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM owners_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM owners r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM pets_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM pets r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM toys_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM toys r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM tags_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM tags r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM owners_on_k r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT to_jsonb(r) FROM owners r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM pets_on_k r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT to_jsonb(r) FROM pets r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM toys_on_k r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT to_jsonb(r) FROM toys r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM tags_on_k r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT to_jsonb(r) FROM tags r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM owners_on_m r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SELECT to_jsonb(r) FROM owners r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM pets_on_m r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SELECT to_jsonb(r) FROM pets r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM toys_on_m r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SELECT to_jsonb(r) FROM toys r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM tags_on_m r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SELECT to_jsonb(r) FROM tags r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM owners_on_f b FULL JOIN owners_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'owners'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM pets_on_f b FULL JOIN pets_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'pets'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM toys_on_f b FULL JOIN toys_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'toys'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM tags_on_f b FULL JOIN tags_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'tags'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM owners_on_g b FULL JOIN owners_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'owners'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM pets_on_g b FULL JOIN pets_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'pets'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM toys_on_g b FULL JOIN toys_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'toys'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM tags_on_g b FULL JOIN tags_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'tags'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM owners_on_k b FULL JOIN owners_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'owners'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM pets_on_k b FULL JOIN pets_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'pets'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM toys_on_k b FULL JOIN toys_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'toys'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM tags_on_k b FULL JOIN tags_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'tags'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM owners_on_m b FULL JOIN owners_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('m') WHERE tbl = 'owners'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM pets_on_m b FULL JOIN pets_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('m') WHERE tbl = 'pets'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM toys_on_m b FULL JOIN toys_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('m') WHERE tbl = 'toys'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM tags_on_m b FULL JOIN tags_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('m') WHERE tbl = 'tags'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE pets_on_main DROP CONSTRAINT pets_owner_fk;
ALTER TABLE pets_on_f DROP CONSTRAINT pets_owner_fk;
ALTER TABLE pets_on_g DROP CONSTRAINT pets_owner_fk;
ALTER TABLE pets_on_k DROP CONSTRAINT pets_owner_fk;
ALTER TABLE pets_on_m DROP CONSTRAINT pets_owner_fk;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE pets DROP CONSTRAINT pets_owner_fk;
\o
\c
SET client_min_messages = warning;
INSERT INTO pets_on_g VALUES (700, 410, 'free again') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO pets VALUES (700, 410, 'free again') RETURNING id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM owners_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM owners r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM pets_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM pets r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM toys_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM toys r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM tags_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM tags r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM owners_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM owners r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM pets_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM pets r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM toys_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM toys r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM tags_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM tags r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM owners_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM owners r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM pets_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM pets r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM toys_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM toys r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM tags_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM tags r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM owners_on_k r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT to_jsonb(r) FROM owners r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM pets_on_k r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT to_jsonb(r) FROM pets r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM toys_on_k r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT to_jsonb(r) FROM toys r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM tags_on_k r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT to_jsonb(r) FROM tags r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM owners_on_m r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SELECT to_jsonb(r) FROM owners r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM pets_on_m r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SELECT to_jsonb(r) FROM pets r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM toys_on_m r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SELECT to_jsonb(r) FROM toys r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM tags_on_m r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SELECT to_jsonb(r) FROM tags r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM owners_on_f b FULL JOIN owners_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'owners'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM pets_on_f b FULL JOIN pets_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'pets'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM toys_on_f b FULL JOIN toys_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'toys'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM tags_on_f b FULL JOIN tags_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'tags'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM owners_on_g b FULL JOIN owners_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'owners'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM pets_on_g b FULL JOIN pets_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'pets'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM toys_on_g b FULL JOIN toys_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'toys'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM tags_on_g b FULL JOIN tags_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'tags'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM owners_on_k b FULL JOIN owners_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'owners'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM pets_on_k b FULL JOIN pets_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'pets'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM toys_on_k b FULL JOIN toys_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'toys'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM tags_on_k b FULL JOIN tags_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'tags'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM owners_on_m b FULL JOIN owners_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('m') WHERE tbl = 'owners'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM pets_on_m b FULL JOIN pets_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('m') WHERE tbl = 'pets'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM toys_on_m b FULL JOIN toys_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('m') WHERE tbl = 'toys'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM tags_on_m b FULL JOIN tags_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('m') WHERE tbl = 'tags'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
DROP TABLE owners_on_main, pets_on_main, toys_on_main, tags_on_main, owners, pets, toys, tags, owners_on_f, pets_on_f, toys_on_f, tags_on_f, owners_on_base_of_f, pets_on_base_of_f, toys_on_base_of_f, tags_on_base_of_f, owners_on_g, pets_on_g, toys_on_g, tags_on_g, owners_on_base_of_g, pets_on_base_of_g, toys_on_base_of_g, tags_on_base_of_g, owners_on_k, pets_on_k, toys_on_k, tags_on_k, owners_on_base_of_k, pets_on_base_of_k, toys_on_base_of_k, tags_on_base_of_k, owners_on_m, pets_on_m, toys_on_m, tags_on_m, owners_on_base_of_m, pets_on_base_of_m, toys_on_base_of_m, tags_on_base_of_m;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
