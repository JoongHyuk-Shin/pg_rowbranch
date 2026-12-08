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
INSERT INTO pets_on_f VALUES (10, 99, 'no owner') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO pets VALUES (10, 99, 'no owner') RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE pets_on_main ADD CONSTRAINT pets_owner_fk FOREIGN KEY (owner_id) REFERENCES owners_on_main (id) ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE pets_on_f ADD CONSTRAINT pets_owner_fk FOREIGN KEY (owner_id) REFERENCES owners_on_f (id) ON DELETE CASCADE ON UPDATE CASCADE;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE pets ADD CONSTRAINT pets_owner_fk FOREIGN KEY (owner_id) REFERENCES owners (id) ON DELETE CASCADE ON UPDATE CASCADE;
\o
\c
SET client_min_messages = warning;
DELETE FROM pets_on_f WHERE id = 10 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM pets WHERE id = 10 RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE pets_on_main ADD CONSTRAINT pets_owner_fk FOREIGN KEY (owner_id) REFERENCES owners_on_main (id) ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE pets_on_f ADD CONSTRAINT pets_owner_fk FOREIGN KEY (owner_id) REFERENCES owners_on_f (id) ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE pets_on_g ADD CONSTRAINT pets_owner_fk FOREIGN KEY (owner_id) REFERENCES owners_on_g (id) ON DELETE CASCADE ON UPDATE CASCADE;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE pets ADD CONSTRAINT pets_owner_fk FOREIGN KEY (owner_id) REFERENCES owners (id) ON DELETE CASCADE ON UPDATE CASCADE;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE pets_on_main ADD CONSTRAINT pets_owner_fk FOREIGN KEY (owner_id) REFERENCES owners_on_main (id) ON DELETE CASCADE ON UPDATE CASCADE;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE pets ADD CONSTRAINT pets_owner_fk FOREIGN KEY (owner_id) REFERENCES owners (id) ON DELETE CASCADE ON UPDATE CASCADE;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE toys_on_main ADD CONSTRAINT toys_pet_fk FOREIGN KEY (pet_id) REFERENCES pets_on_main (id) ON DELETE SET NULL;
ALTER TABLE toys_on_f ADD CONSTRAINT toys_pet_fk FOREIGN KEY (pet_id) REFERENCES pets_on_f (id) ON DELETE SET NULL;
ALTER TABLE toys_on_g ADD CONSTRAINT toys_pet_fk FOREIGN KEY (pet_id) REFERENCES pets_on_g (id) ON DELETE SET NULL;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE toys ADD CONSTRAINT toys_pet_fk FOREIGN KEY (pet_id) REFERENCES pets (id) ON DELETE SET NULL;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE tags_on_main ADD FOREIGN KEY (owner_id) REFERENCES owners_on_main (id) ON DELETE SET DEFAULT ON UPDATE CASCADE;
ALTER TABLE tags_on_f ADD FOREIGN KEY (owner_id) REFERENCES owners_on_f (id) ON DELETE SET DEFAULT ON UPDATE CASCADE;
ALTER TABLE tags_on_g ADD FOREIGN KEY (owner_id) REFERENCES owners_on_g (id) ON DELETE SET DEFAULT ON UPDATE CASCADE;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE tags ADD FOREIGN KEY (owner_id) REFERENCES owners (id) ON DELETE SET DEFAULT ON UPDATE CASCADE;
\o
\c
SET client_min_messages = warning;
INSERT INTO pets_on_main VALUES (20, 77, 'bad') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO pets VALUES (20, 77, 'bad') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO pets_on_main VALUES (21, 5, 'good') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO pets VALUES (21, 5, 'good') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO toys_on_main VALUES (20, 21, 'toy') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO toys VALUES (20, 21, 'toy') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO tags_on_main VALUES (20, 78, 'bad') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO tags VALUES (20, 78, 'bad') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO pets_on_f VALUES (30, 77, 'bad') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO pets VALUES (30, 77, 'bad') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO pets_on_f VALUES (31, 5, 'good') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO pets VALUES (31, 5, 'good') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO toys_on_f VALUES (30, 31, 'toy') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO toys VALUES (30, 31, 'toy') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO tags_on_f VALUES (30, 78, 'bad') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO tags VALUES (30, 78, 'bad') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO pets_on_g VALUES (40, 77, 'bad') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO pets VALUES (40, 77, 'bad') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO pets_on_g VALUES (41, 5, 'good') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO pets VALUES (41, 5, 'good') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO toys_on_g VALUES (40, 41, 'toy') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO toys VALUES (40, 41, 'toy') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO tags_on_g VALUES (40, 78, 'bad') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO tags VALUES (40, 78, 'bad') RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM owners_on_f WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM owners WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
SELECT (SELECT count(*) FROM owners_on_f), (SELECT count(*) FROM pets_on_f), (SELECT count(*) FROM toys_on_f WHERE pet_id IS NULL), (SELECT count(*) FROM tags_on_f WHERE owner_id = 6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT (SELECT count(*) FROM owners), (SELECT count(*) FROM pets), (SELECT count(*) FROM toys WHERE pet_id IS NULL), (SELECT count(*) FROM tags WHERE owner_id = 6);
\c
SET client_min_messages = warning;
SELECT id, pet_id FROM toys_on_f ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, pet_id FROM toys ORDER BY id;
\c
SET client_min_messages = warning;
UPDATE owners_on_g SET id = 50 WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE owners SET id = 50 WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
SELECT id, owner_id FROM pets_on_g WHERE owner_id = 50 ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT id, owner_id FROM pets WHERE owner_id = 50 ORDER BY id;
\c
SET client_min_messages = warning;
DELETE FROM owners_on_g WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM owners WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
SELECT id, owner_id FROM tags_on_g ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT id, owner_id FROM tags ORDER BY id;
\c
SET client_min_messages = warning;
DELETE FROM owners_on_g WHERE id = 6;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM owners WHERE id = 6;
\c
SET client_min_messages = warning;
UPDATE owners_on_main SET id = 20 WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE owners SET id = 20 WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
SELECT (SELECT owner_id FROM pets_on_main WHERE id = 2), (SELECT owner_id FROM tags_on_main WHERE id = 2);
\c
SET client_min_messages = warning;
SELECT (SELECT owner_id FROM pets WHERE id = 2), (SELECT owner_id FROM tags WHERE id = 2);
\c
SET client_min_messages = warning;
DELETE FROM pets_on_main WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM pets WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SELECT id, pet_id FROM toys_on_main ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, pet_id FROM toys ORDER BY id;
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
ALTER TABLE pets_on_k ADD CONSTRAINT pets_owner_fk FOREIGN KEY (owner_id) REFERENCES owners_on_k (id) ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE toys_on_k ADD CONSTRAINT toys_pet_fk FOREIGN KEY (pet_id) REFERENCES pets_on_k (id) ON DELETE SET NULL;
ALTER TABLE tags_on_k ADD FOREIGN KEY (owner_id) REFERENCES owners_on_k (id) ON DELETE SET DEFAULT ON UPDATE CASCADE;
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
DELETE FROM owners_on_k WHERE id IN (1, 2) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
DELETE FROM owners WHERE id IN (1, 2) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SELECT (SELECT count(*) FROM owners_on_k), (SELECT count(*) FROM pets_on_k), (SELECT count(*) FROM toys_on_k WHERE pet_id IS NULL), (SELECT count(*) FROM tags_on_k WHERE owner_id = 6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT (SELECT count(*) FROM owners), (SELECT count(*) FROM pets), (SELECT count(*) FROM toys WHERE pet_id IS NULL), (SELECT count(*) FROM tags WHERE owner_id = 6);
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
\o /dev/null
CREATE TABLE owners_on_m (id int PRIMARY KEY, name text NOT NULL);
CREATE TABLE pets_on_m (id int PRIMARY KEY, owner_id int, name text NOT NULL);
CREATE TABLE toys_on_m (id int PRIMARY KEY, pet_id int, name text NOT NULL);
CREATE TABLE tags_on_m (id int PRIMARY KEY, owner_id int DEFAULT 6, label text NOT NULL);
ALTER TABLE pets_on_m ADD CONSTRAINT pets_owner_fk FOREIGN KEY (owner_id) REFERENCES owners_on_m (id) ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE toys_on_m ADD CONSTRAINT toys_pet_fk FOREIGN KEY (pet_id) REFERENCES pets_on_m (id) ON DELETE SET NULL;
ALTER TABLE tags_on_m ADD FOREIGN KEY (owner_id) REFERENCES owners_on_m (id) ON DELETE SET DEFAULT ON UPDATE CASCADE;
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
INSERT INTO pets_on_m VALUES (90, 1, 'm pet') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO pets VALUES (90, 1, 'm pet') RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM owners_on_main WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM owners WHERE id = 1 RETURNING id;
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
ALTER TABLE toys_on_main DROP CONSTRAINT toys_pet_fk;
ALTER TABLE toys_on_f DROP CONSTRAINT toys_pet_fk;
ALTER TABLE toys_on_g DROP CONSTRAINT toys_pet_fk;
ALTER TABLE toys_on_k DROP CONSTRAINT toys_pet_fk;
ALTER TABLE toys_on_m DROP CONSTRAINT toys_pet_fk;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE toys DROP CONSTRAINT toys_pet_fk;
\o
\c
SET client_min_messages = warning;
DELETE FROM pets_on_g WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM pets WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SELECT id, pet_id FROM toys_on_g WHERE id = 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT id, pet_id FROM toys WHERE id = 1;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE owners_on_n (id int PRIMARY KEY, name text NOT NULL);
CREATE TABLE pets_on_n (id int PRIMARY KEY, owner_id int, name text NOT NULL);
CREATE TABLE toys_on_n (id int PRIMARY KEY, pet_id int, name text NOT NULL);
CREATE TABLE tags_on_n (id int PRIMARY KEY, owner_id int DEFAULT 6, label text NOT NULL);
ALTER TABLE pets_on_n ADD CONSTRAINT pets_owner_fk FOREIGN KEY (owner_id) REFERENCES owners_on_n (id) ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE toys_on_n ADD CONSTRAINT toys_pet_fk FOREIGN KEY (pet_id) REFERENCES pets_on_n (id) ON DELETE SET NULL;
ALTER TABLE tags_on_n ADD FOREIGN KEY (owner_id) REFERENCES owners_on_n (id) ON DELETE SET DEFAULT ON UPDATE CASCADE;
ALTER TABLE toys_on_n DROP CONSTRAINT toys_pet_fk;
SET session_replication_role = replica;
INSERT INTO owners_on_n SELECT * FROM owners_on_main;
CREATE TABLE owners_on_base_of_n AS SELECT * FROM owners_on_main;
INSERT INTO pets_on_n SELECT * FROM pets_on_main;
CREATE TABLE pets_on_base_of_n AS SELECT * FROM pets_on_main;
INSERT INTO toys_on_n SELECT * FROM toys_on_main;
CREATE TABLE toys_on_base_of_n AS SELECT * FROM toys_on_main;
INSERT INTO tags_on_n SELECT * FROM tags_on_main;
CREATE TABLE tags_on_base_of_n AS SELECT * FROM tags_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('n', 'main');
\o
\c
SET client_min_messages = warning;
INSERT INTO owners_on_n VALUES (70, 'n owner') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'n';
INSERT INTO owners VALUES (70, 'n owner') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO pets_on_n VALUES (71, 70, 'n pet') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'n';
INSERT INTO pets VALUES (71, 70, 'n pet') RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM owners_on_n WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'n';
DELETE FROM owners WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM owners_on_n b FULL JOIN owners_on_base_of_n o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM pets_on_n b FULL JOIN pets_on_base_of_n o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM toys_on_n b FULL JOIN toys_on_base_of_n o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM tags_on_n b FULL JOIN tags_on_base_of_n o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
\o /dev/null
SET session_replication_role = replica;
CREATE TEMP TABLE moved_owners AS SELECT coalesce(b.id, o.id) AS id FROM owners_on_n b FULL JOIN owners_on_base_of_n o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o);
DELETE FROM owners_on_main WHERE id IN (SELECT id FROM moved_owners);
INSERT INTO owners_on_main SELECT * FROM owners_on_n WHERE id IN (SELECT id FROM moved_owners);
DELETE FROM owners_on_n;
DELETE FROM owners_on_base_of_n;
INSERT INTO owners_on_n SELECT * FROM owners_on_main;
INSERT INTO owners_on_base_of_n SELECT * FROM owners_on_main;
CREATE TEMP TABLE moved_pets AS SELECT coalesce(b.id, o.id) AS id FROM pets_on_n b FULL JOIN pets_on_base_of_n o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o);
DELETE FROM pets_on_main WHERE id IN (SELECT id FROM moved_pets);
INSERT INTO pets_on_main SELECT * FROM pets_on_n WHERE id IN (SELECT id FROM moved_pets);
DELETE FROM pets_on_n;
DELETE FROM pets_on_base_of_n;
INSERT INTO pets_on_n SELECT * FROM pets_on_main;
INSERT INTO pets_on_base_of_n SELECT * FROM pets_on_main;
CREATE TEMP TABLE moved_toys AS SELECT coalesce(b.id, o.id) AS id FROM toys_on_n b FULL JOIN toys_on_base_of_n o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o);
DELETE FROM toys_on_main WHERE id IN (SELECT id FROM moved_toys);
INSERT INTO toys_on_main SELECT * FROM toys_on_n WHERE id IN (SELECT id FROM moved_toys);
DELETE FROM toys_on_n;
DELETE FROM toys_on_base_of_n;
INSERT INTO toys_on_n SELECT * FROM toys_on_main;
INSERT INTO toys_on_base_of_n SELECT * FROM toys_on_main;
CREATE TEMP TABLE moved_tags AS SELECT coalesce(b.id, o.id) AS id FROM tags_on_n b FULL JOIN tags_on_base_of_n o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o);
DELETE FROM tags_on_main WHERE id IN (SELECT id FROM moved_tags);
INSERT INTO tags_on_main SELECT * FROM tags_on_n WHERE id IN (SELECT id FROM moved_tags);
DELETE FROM tags_on_n;
DELETE FROM tags_on_base_of_n;
INSERT INTO tags_on_n SELECT * FROM tags_on_main;
INSERT INTO tags_on_base_of_n SELECT * FROM tags_on_main;
\o
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('n');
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
SELECT to_jsonb(r) FROM owners_on_n r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'n';
SELECT to_jsonb(r) FROM owners r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM pets_on_n r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'n';
SELECT to_jsonb(r) FROM pets r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM toys_on_n r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'n';
SELECT to_jsonb(r) FROM toys r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM tags_on_n r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'n';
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
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM owners_on_n b FULL JOIN owners_on_base_of_n o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('n') WHERE tbl = 'owners'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM pets_on_n b FULL JOIN pets_on_base_of_n o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('n') WHERE tbl = 'pets'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM toys_on_n b FULL JOIN toys_on_base_of_n o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('n') WHERE tbl = 'toys'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM tags_on_n b FULL JOIN tags_on_base_of_n o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('n') WHERE tbl = 'tags'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
DROP TABLE owners_on_main, pets_on_main, toys_on_main, tags_on_main, owners, pets, toys, tags, owners_on_f, pets_on_f, toys_on_f, tags_on_f, owners_on_base_of_f, pets_on_base_of_f, toys_on_base_of_f, tags_on_base_of_f, owners_on_g, pets_on_g, toys_on_g, tags_on_g, owners_on_base_of_g, pets_on_base_of_g, toys_on_base_of_g, tags_on_base_of_g, owners_on_k, pets_on_k, toys_on_k, tags_on_k, owners_on_base_of_k, pets_on_base_of_k, toys_on_base_of_k, tags_on_base_of_k, owners_on_m, pets_on_m, toys_on_m, tags_on_m, owners_on_base_of_m, pets_on_base_of_m, toys_on_base_of_m, tags_on_base_of_m, owners_on_n, pets_on_n, toys_on_n, tags_on_n, owners_on_base_of_n, pets_on_base_of_n, toys_on_base_of_n, tags_on_base_of_n;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
