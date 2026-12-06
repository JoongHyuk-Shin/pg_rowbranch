\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE owners_on_main (id int PRIMARY KEY, code text NOT NULL UNIQUE, name text NOT NULL);
CREATE TABLE pets_on_main (id int PRIMARY KEY, owner_code text, kind_id int, name text NOT NULL);
CREATE TABLE IF NOT EXISTS kinds (id int PRIMARY KEY, label text NOT NULL);
INSERT INTO kinds VALUES (1, 'cat'), (2, 'dog'), (3, 'bird') ON CONFLICT DO NOTHING;
INSERT INTO owners_on_main SELECT k, 'o' || k, 'owner' || k FROM generate_series(1, 6) k;
INSERT INTO pets_on_main VALUES (1, 'o1', 1, 'p1'), (2, 'o2', 2, 'p2'), (3, 'o3', 3, 'p3'), (4, NULL, NULL, 'stray'), (5, 'o5', 1, 'p5');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE owners (id int PRIMARY KEY, code text NOT NULL UNIQUE, name text NOT NULL);
CREATE TABLE pets (id int PRIMARY KEY, owner_code text, kind_id int, name text NOT NULL);
CREATE TABLE IF NOT EXISTS kinds (id int PRIMARY KEY, label text NOT NULL);
INSERT INTO kinds VALUES (1, 'cat'), (2, 'dog'), (3, 'bird') ON CONFLICT DO NOTHING;
INSERT INTO owners SELECT k, 'o' || k, 'owner' || k FROM generate_series(1, 6) k;
INSERT INTO pets VALUES (1, 'o1', 1, 'p1'), (2, 'o2', 2, 'p2'), (3, 'o3', 3, 'p3'), (4, NULL, NULL, 'stray'), (5, 'o5', 1, 'p5');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('owners');
SELECT rowbranch.enable('pets');
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.enabled;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE owners_on_f (id int PRIMARY KEY, code text NOT NULL UNIQUE, name text NOT NULL);
CREATE TABLE pets_on_f (id int PRIMARY KEY, owner_code text, kind_id int, name text NOT NULL);
CREATE TABLE IF NOT EXISTS kinds (id int PRIMARY KEY, label text NOT NULL);
INSERT INTO kinds VALUES (1, 'cat'), (2, 'dog'), (3, 'bird') ON CONFLICT DO NOTHING;
SET session_replication_role = replica;
INSERT INTO owners_on_f SELECT * FROM owners_on_main;
CREATE TABLE owners_on_base_of_f AS SELECT * FROM owners_on_main;
INSERT INTO pets_on_f SELECT * FROM pets_on_main;
CREATE TABLE pets_on_base_of_f AS SELECT * FROM pets_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f', 'main');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE owners_on_g (id int PRIMARY KEY, code text NOT NULL UNIQUE, name text NOT NULL);
CREATE TABLE pets_on_g (id int PRIMARY KEY, owner_code text, kind_id int, name text NOT NULL);
CREATE TABLE IF NOT EXISTS kinds (id int PRIMARY KEY, label text NOT NULL);
INSERT INTO kinds VALUES (1, 'cat'), (2, 'dog'), (3, 'bird') ON CONFLICT DO NOTHING;
SET session_replication_role = replica;
INSERT INTO owners_on_g SELECT * FROM owners_on_main;
CREATE TABLE owners_on_base_of_g AS SELECT * FROM owners_on_main;
INSERT INTO pets_on_g SELECT * FROM pets_on_main;
CREATE TABLE pets_on_base_of_g AS SELECT * FROM pets_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('g', 'main');
\o
\c
SET client_min_messages = warning;
INSERT INTO pets_on_f VALUES (10, 'o99', 9, 'bad both') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO pets VALUES (10, 'o99', 9, 'bad both') RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE pets_on_main ADD CONSTRAINT pets_kind_fk FOREIGN KEY (kind_id) REFERENCES kinds (id);
ALTER TABLE pets_on_f ADD CONSTRAINT pets_kind_fk FOREIGN KEY (kind_id) REFERENCES kinds (id);
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE pets ADD CONSTRAINT pets_kind_fk FOREIGN KEY (kind_id) REFERENCES kinds (id);
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE pets_on_main ADD CONSTRAINT pets_owner_code_fk FOREIGN KEY (owner_code) REFERENCES owners_on_main (code);
ALTER TABLE pets_on_f ADD CONSTRAINT pets_owner_code_fk FOREIGN KEY (owner_code) REFERENCES owners_on_f (code);
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE pets ADD CONSTRAINT pets_owner_code_fk FOREIGN KEY (owner_code) REFERENCES owners (code);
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
ALTER TABLE pets_on_main ADD CONSTRAINT pets_kind_fk FOREIGN KEY (kind_id) REFERENCES kinds (id);
ALTER TABLE pets_on_f ADD CONSTRAINT pets_kind_fk FOREIGN KEY (kind_id) REFERENCES kinds (id);
ALTER TABLE pets_on_g ADD CONSTRAINT pets_kind_fk FOREIGN KEY (kind_id) REFERENCES kinds (id);
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE pets ADD CONSTRAINT pets_kind_fk FOREIGN KEY (kind_id) REFERENCES kinds (id);
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE pets_on_main ADD CONSTRAINT pets_owner_code_fk FOREIGN KEY (owner_code) REFERENCES owners_on_main (code);
ALTER TABLE pets_on_f ADD CONSTRAINT pets_owner_code_fk FOREIGN KEY (owner_code) REFERENCES owners_on_f (code);
ALTER TABLE pets_on_g ADD CONSTRAINT pets_owner_code_fk FOREIGN KEY (owner_code) REFERENCES owners_on_g (code);
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE pets ADD CONSTRAINT pets_owner_code_fk FOREIGN KEY (owner_code) REFERENCES owners (code);
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE pets_on_main ADD CONSTRAINT pets_owner_code_fk FOREIGN KEY (owner_code) REFERENCES owners_on_main (code);
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE pets ADD CONSTRAINT pets_owner_code_fk FOREIGN KEY (owner_code) REFERENCES owners (code);
\o
\c
SET client_min_messages = warning;
INSERT INTO pets_on_main VALUES (20, 'o1', 9, 'bad kind');
\c
SET client_min_messages = warning;
INSERT INTO pets VALUES (20, 'o1', 9, 'bad kind');
\c
SET client_min_messages = warning;
INSERT INTO pets_on_main VALUES (20, 'o77', 1, 'bad owner');
\c
SET client_min_messages = warning;
INSERT INTO pets VALUES (20, 'o77', 1, 'bad owner');
\c
SET client_min_messages = warning;
INSERT INTO pets_on_main VALUES (20, 'o6', 2, 'good') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO pets VALUES (20, 'o6', 2, 'good') RETURNING id;
\c
SET client_min_messages = warning;
UPDATE pets_on_main SET kind_id = 8 WHERE id = 1;
\c
SET client_min_messages = warning;
UPDATE pets SET kind_id = 8 WHERE id = 1;
\c
SET client_min_messages = warning;
UPDATE pets_on_main SET owner_code = 'o78' WHERE id = 2;
\c
SET client_min_messages = warning;
UPDATE pets SET owner_code = 'o78' WHERE id = 2;
\c
SET client_min_messages = warning;
DELETE FROM owners_on_main WHERE id = 5;
\c
SET client_min_messages = warning;
DELETE FROM owners WHERE id = 5;
\c
SET client_min_messages = warning;
UPDATE owners_on_main SET code = 'x3' WHERE id = 3;
\c
SET client_min_messages = warning;
UPDATE owners SET code = 'x3' WHERE id = 3;
\c
SET client_min_messages = warning;
UPDATE owners_on_main SET code = 'x4', name = 'renamed' WHERE id = 4 RETURNING code;
\c
SET client_min_messages = warning;
UPDATE owners SET code = 'x4', name = 'renamed' WHERE id = 4 RETURNING code;
\c
SET client_min_messages = warning;
INSERT INTO pets_on_main VALUES (21, 'x4', 3, 'new code') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO pets VALUES (21, 'x4', 3, 'new code') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO owners_on_main VALUES (20, 'o1', 'dup code');
\c
SET client_min_messages = warning;
INSERT INTO owners VALUES (20, 'o1', 'dup code');
\c
SET client_min_messages = warning;
INSERT INTO pets_on_f VALUES (30, 'o1', 9, 'bad kind');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO pets VALUES (30, 'o1', 9, 'bad kind');
\c
SET client_min_messages = warning;
INSERT INTO pets_on_f VALUES (30, 'o77', 1, 'bad owner');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO pets VALUES (30, 'o77', 1, 'bad owner');
\c
SET client_min_messages = warning;
INSERT INTO pets_on_f VALUES (30, 'o6', 2, 'good') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO pets VALUES (30, 'o6', 2, 'good') RETURNING id;
\c
SET client_min_messages = warning;
UPDATE pets_on_f SET kind_id = 8 WHERE id = 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE pets SET kind_id = 8 WHERE id = 1;
\c
SET client_min_messages = warning;
UPDATE pets_on_f SET owner_code = 'o78' WHERE id = 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE pets SET owner_code = 'o78' WHERE id = 2;
\c
SET client_min_messages = warning;
DELETE FROM owners_on_f WHERE id = 5;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM owners WHERE id = 5;
\c
SET client_min_messages = warning;
UPDATE owners_on_f SET code = 'x3' WHERE id = 3;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE owners SET code = 'x3' WHERE id = 3;
\c
SET client_min_messages = warning;
UPDATE owners_on_f SET code = 'x4', name = 'renamed' WHERE id = 4 RETURNING code;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE owners SET code = 'x4', name = 'renamed' WHERE id = 4 RETURNING code;
\c
SET client_min_messages = warning;
INSERT INTO pets_on_f VALUES (31, 'x4', 3, 'new code') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO pets VALUES (31, 'x4', 3, 'new code') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO owners_on_f VALUES (30, 'o1', 'dup code');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO owners VALUES (30, 'o1', 'dup code');
\c
SET client_min_messages = warning;
INSERT INTO pets_on_g VALUES (40, 'o1', 9, 'bad kind');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO pets VALUES (40, 'o1', 9, 'bad kind');
\c
SET client_min_messages = warning;
INSERT INTO pets_on_g VALUES (40, 'o77', 1, 'bad owner');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO pets VALUES (40, 'o77', 1, 'bad owner');
\c
SET client_min_messages = warning;
INSERT INTO pets_on_g VALUES (40, 'o6', 2, 'good') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO pets VALUES (40, 'o6', 2, 'good') RETURNING id;
\c
SET client_min_messages = warning;
UPDATE pets_on_g SET kind_id = 8 WHERE id = 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE pets SET kind_id = 8 WHERE id = 1;
\c
SET client_min_messages = warning;
UPDATE pets_on_g SET owner_code = 'o78' WHERE id = 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE pets SET owner_code = 'o78' WHERE id = 2;
\c
SET client_min_messages = warning;
DELETE FROM owners_on_g WHERE id = 5;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM owners WHERE id = 5;
\c
SET client_min_messages = warning;
UPDATE owners_on_g SET code = 'x3' WHERE id = 3;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE owners SET code = 'x3' WHERE id = 3;
\c
SET client_min_messages = warning;
UPDATE owners_on_g SET code = 'x4', name = 'renamed' WHERE id = 4 RETURNING code;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE owners SET code = 'x4', name = 'renamed' WHERE id = 4 RETURNING code;
\c
SET client_min_messages = warning;
INSERT INTO pets_on_g VALUES (41, 'x4', 3, 'new code') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO pets VALUES (41, 'x4', 3, 'new code') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO owners_on_g VALUES (40, 'o1', 'dup code');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO owners VALUES (40, 'o1', 'dup code');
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
\o /dev/null
CREATE TABLE owners_on_k (id int PRIMARY KEY, code text NOT NULL UNIQUE, name text NOT NULL);
CREATE TABLE pets_on_k (id int PRIMARY KEY, owner_code text, kind_id int, name text NOT NULL);
CREATE TABLE IF NOT EXISTS kinds (id int PRIMARY KEY, label text NOT NULL);
INSERT INTO kinds VALUES (1, 'cat'), (2, 'dog'), (3, 'bird') ON CONFLICT DO NOTHING;
ALTER TABLE pets_on_k ADD CONSTRAINT pets_kind_fk FOREIGN KEY (kind_id) REFERENCES kinds (id);
ALTER TABLE pets_on_k ADD CONSTRAINT pets_owner_code_fk FOREIGN KEY (owner_code) REFERENCES owners_on_k (code);
SET session_replication_role = replica;
INSERT INTO owners_on_k SELECT * FROM owners_on_main;
CREATE TABLE owners_on_base_of_k AS SELECT * FROM owners_on_main;
INSERT INTO pets_on_k SELECT * FROM pets_on_main;
CREATE TABLE pets_on_base_of_k AS SELECT * FROM pets_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('k', 'main');
\o
\c
SET client_min_messages = warning;
INSERT INTO pets_on_k VALUES (90, 'o2', 1, 'k pet') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO pets VALUES (90, 'o2', 1, 'k pet') RETURNING id;
\c
SET client_min_messages = warning;
UPDATE pets_on_main SET owner_code = NULL WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE pets SET owner_code = NULL WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM owners_on_main WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM owners WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('k');
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE owners_on_m (id int PRIMARY KEY, code text NOT NULL UNIQUE, name text NOT NULL);
CREATE TABLE pets_on_m (id int PRIMARY KEY, owner_code text, kind_id int, name text NOT NULL);
CREATE TABLE IF NOT EXISTS kinds (id int PRIMARY KEY, label text NOT NULL);
INSERT INTO kinds VALUES (1, 'cat'), (2, 'dog'), (3, 'bird') ON CONFLICT DO NOTHING;
ALTER TABLE pets_on_m ADD CONSTRAINT pets_kind_fk FOREIGN KEY (kind_id) REFERENCES kinds (id);
ALTER TABLE pets_on_m ADD CONSTRAINT pets_owner_code_fk FOREIGN KEY (owner_code) REFERENCES owners_on_m (code);
SET session_replication_role = replica;
INSERT INTO owners_on_m SELECT * FROM owners_on_main;
CREATE TABLE owners_on_base_of_m AS SELECT * FROM owners_on_main;
INSERT INTO pets_on_m SELECT * FROM pets_on_main;
CREATE TABLE pets_on_base_of_m AS SELECT * FROM pets_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('m', 'main');
\o
\c
SET client_min_messages = warning;
INSERT INTO owners_on_m VALUES (95, 'o95', 'm owner') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO owners VALUES (95, 'o95', 'm owner') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO pets_on_m VALUES (96, 'o95', 2, 'm pet') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO pets VALUES (96, 'o95', 2, 'm pet') RETURNING id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM owners_on_m b FULL JOIN owners_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM pets_on_m b FULL JOIN pets_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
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
\o /dev/null
BEGIN;
ALTER TABLE pets_on_main DROP CONSTRAINT pets_kind_fk;
ALTER TABLE pets_on_f DROP CONSTRAINT pets_kind_fk;
ALTER TABLE pets_on_g DROP CONSTRAINT pets_kind_fk;
ALTER TABLE pets_on_k DROP CONSTRAINT pets_kind_fk;
ALTER TABLE pets_on_m DROP CONSTRAINT pets_kind_fk;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE pets DROP CONSTRAINT pets_kind_fk;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE pets_on_main DROP CONSTRAINT pets_owner_code_fk;
ALTER TABLE pets_on_f DROP CONSTRAINT pets_owner_code_fk;
ALTER TABLE pets_on_g DROP CONSTRAINT pets_owner_code_fk;
ALTER TABLE pets_on_k DROP CONSTRAINT pets_owner_code_fk;
ALTER TABLE pets_on_m DROP CONSTRAINT pets_owner_code_fk;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE pets DROP CONSTRAINT pets_owner_code_fk;
\o
\c
SET client_min_messages = warning;
INSERT INTO pets_on_g VALUES (99, 'o404', 404, 'free again') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO pets VALUES (99, 'o404', 404, 'free again') RETURNING id;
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
DROP TABLE owners_on_main, pets_on_main, kinds, owners, pets, owners_on_f, pets_on_f, owners_on_base_of_f, pets_on_base_of_f, owners_on_g, pets_on_g, owners_on_base_of_g, pets_on_base_of_g, owners_on_k, pets_on_k, owners_on_base_of_k, pets_on_base_of_k, owners_on_m, pets_on_m, owners_on_base_of_m, pets_on_base_of_m;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
