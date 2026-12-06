\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE owners_on_main (id int PRIMARY KEY, name text NOT NULL);
CREATE TABLE pets_on_main (id int PRIMARY KEY, owner_id int, name text NOT NULL);
INSERT INTO owners_on_main SELECT k, 'owner' || k FROM generate_series(1, 6) k;
INSERT INTO pets_on_main VALUES (1, 1, 'p1'), (2, 2, 'p2'), (3, 3, 'p3'), (4, NULL, 'stray'), (5, 5, 'p5');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE owners (id int PRIMARY KEY, name text NOT NULL);
CREATE TABLE pets (id int PRIMARY KEY, owner_id int, name text NOT NULL);
INSERT INTO owners SELECT k, 'owner' || k FROM generate_series(1, 6) k;
INSERT INTO pets VALUES (1, 1, 'p1'), (2, 2, 'p2'), (3, 3, 'p3'), (4, NULL, 'stray'), (5, 5, 'p5');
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
CREATE TABLE owners_on_f (id int PRIMARY KEY, name text NOT NULL);
CREATE TABLE pets_on_f (id int PRIMARY KEY, owner_id int, name text NOT NULL);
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
CREATE TABLE owners_on_g (id int PRIMARY KEY, name text NOT NULL);
CREATE TABLE pets_on_g (id int PRIMARY KEY, owner_id int, name text NOT NULL);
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
INSERT INTO pets_on_f VALUES (10, 99, 'no owner') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO pets VALUES (10, 99, 'no owner') RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM owners_on_main WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM owners WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE pets_on_main ADD CONSTRAINT pets_owner_fk FOREIGN KEY (owner_id) REFERENCES owners_on_main (id) NOT VALID;
ALTER TABLE pets_on_f ADD CONSTRAINT pets_owner_fk FOREIGN KEY (owner_id) REFERENCES owners_on_f (id) NOT VALID;
ALTER TABLE pets_on_g ADD CONSTRAINT pets_owner_fk FOREIGN KEY (owner_id) REFERENCES owners_on_g (id) NOT VALID;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE pets ADD CONSTRAINT pets_owner_fk FOREIGN KEY (owner_id) REFERENCES owners (id) NOT VALID;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE pets_on_main ADD CONSTRAINT pets_owner_fk FOREIGN KEY (owner_id) REFERENCES owners_on_main (id) NOT VALID;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE pets ADD CONSTRAINT pets_owner_fk FOREIGN KEY (owner_id) REFERENCES owners (id) NOT VALID;
\o
\c
SET client_min_messages = warning;
INSERT INTO pets_on_main VALUES (20, 77, 'bad') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO pets VALUES (20, 77, 'bad') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO pets_on_main VALUES (21, 1, 'good') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO pets VALUES (21, 1, 'good') RETURNING id;
\c
SET client_min_messages = warning;
UPDATE pets_on_main SET owner_id = 78 WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE pets SET owner_id = 78 WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE pets_on_main SET name = name || '!' WHERE id = 5 RETURNING id, owner_id;
\c
SET client_min_messages = warning;
UPDATE pets SET name = name || '!' WHERE id = 5 RETURNING id, owner_id;
\c
SET client_min_messages = warning;
UPDATE pets_on_main SET owner_id = 2 WHERE id = 21 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE pets SET owner_id = 2 WHERE id = 21 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM owners_on_main WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM owners WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE owners_on_main SET id = 12 WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE owners SET id = 12 WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM owners_on_main WHERE id = 6 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM owners WHERE id = 6 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO owners_on_main VALUES (6, 'owner6 again') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO owners VALUES (6, 'owner6 again') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO pets_on_f VALUES (30, 77, 'bad') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO pets VALUES (30, 77, 'bad') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO pets_on_f VALUES (31, 1, 'good') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO pets VALUES (31, 1, 'good') RETURNING id;
\c
SET client_min_messages = warning;
UPDATE pets_on_f SET owner_id = 78 WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE pets SET owner_id = 78 WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE pets_on_f SET name = name || '!' WHERE id = 5 RETURNING id, owner_id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE pets SET name = name || '!' WHERE id = 5 RETURNING id, owner_id;
\c
SET client_min_messages = warning;
UPDATE pets_on_f SET owner_id = 2 WHERE id = 31 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE pets SET owner_id = 2 WHERE id = 31 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM owners_on_f WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM owners WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE owners_on_f SET id = 12 WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE owners SET id = 12 WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM owners_on_f WHERE id = 6 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM owners WHERE id = 6 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO owners_on_f VALUES (6, 'owner6 again') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO owners VALUES (6, 'owner6 again') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO pets_on_g VALUES (40, 77, 'bad') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO pets VALUES (40, 77, 'bad') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO pets_on_g VALUES (41, 1, 'good') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO pets VALUES (41, 1, 'good') RETURNING id;
\c
SET client_min_messages = warning;
UPDATE pets_on_g SET owner_id = 78 WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE pets SET owner_id = 78 WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE pets_on_g SET name = name || '!' WHERE id = 5 RETURNING id, owner_id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE pets SET name = name || '!' WHERE id = 5 RETURNING id, owner_id;
\c
SET client_min_messages = warning;
UPDATE pets_on_g SET owner_id = 2 WHERE id = 41 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE pets SET owner_id = 2 WHERE id = 41 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM owners_on_g WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM owners WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE owners_on_g SET id = 12 WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE owners SET id = 12 WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM owners_on_g WHERE id = 6 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM owners WHERE id = 6 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO owners_on_g VALUES (6, 'owner6 again') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO owners VALUES (6, 'owner6 again') RETURNING id;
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
BEGIN;
ALTER TABLE pets_on_main VALIDATE CONSTRAINT pets_owner_fk;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE pets VALIDATE CONSTRAINT pets_owner_fk;
\o
\c
SET client_min_messages = warning;
UPDATE pets_on_main SET owner_id = NULL WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE pets SET owner_id = NULL WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE pets_on_main VALIDATE CONSTRAINT pets_owner_fk;
ALTER TABLE pets_on_f VALIDATE CONSTRAINT pets_owner_fk;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE pets VALIDATE CONSTRAINT pets_owner_fk;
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
ALTER TABLE pets_on_main VALIDATE CONSTRAINT pets_owner_fk;
ALTER TABLE pets_on_f VALIDATE CONSTRAINT pets_owner_fk;
ALTER TABLE pets_on_g VALIDATE CONSTRAINT pets_owner_fk;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE pets VALIDATE CONSTRAINT pets_owner_fk;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE pets_on_main VALIDATE CONSTRAINT pets_owner_fk;
ALTER TABLE pets_on_f VALIDATE CONSTRAINT pets_owner_fk;
ALTER TABLE pets_on_g VALIDATE CONSTRAINT pets_owner_fk;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE pets VALIDATE CONSTRAINT pets_owner_fk;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE pets_on_main VALIDATE CONSTRAINT no_such_key;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE pets VALIDATE CONSTRAINT no_such_key;
\o
\c
SET client_min_messages = warning;
INSERT INTO pets_on_main VALUES (60, 77, 'bad') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO pets VALUES (60, 77, 'bad') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO pets_on_main VALUES (61, 1, 'good') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO pets VALUES (61, 1, 'good') RETURNING id;
\c
SET client_min_messages = warning;
UPDATE pets_on_main SET owner_id = 78 WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE pets SET owner_id = 78 WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE pets_on_main SET name = name || '!' WHERE id = 5 RETURNING id, owner_id;
\c
SET client_min_messages = warning;
UPDATE pets SET name = name || '!' WHERE id = 5 RETURNING id, owner_id;
\c
SET client_min_messages = warning;
UPDATE pets_on_main SET owner_id = 2 WHERE id = 61 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE pets SET owner_id = 2 WHERE id = 61 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM owners_on_main WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM owners WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE owners_on_main SET id = 12 WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE owners SET id = 12 WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM owners_on_main WHERE id = 6 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM owners WHERE id = 6 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO owners_on_main VALUES (6, 'owner6 again') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO owners VALUES (6, 'owner6 again') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO pets_on_f VALUES (70, 77, 'bad') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO pets VALUES (70, 77, 'bad') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO pets_on_f VALUES (71, 1, 'good') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO pets VALUES (71, 1, 'good') RETURNING id;
\c
SET client_min_messages = warning;
UPDATE pets_on_f SET owner_id = 78 WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE pets SET owner_id = 78 WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE pets_on_f SET name = name || '!' WHERE id = 5 RETURNING id, owner_id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE pets SET name = name || '!' WHERE id = 5 RETURNING id, owner_id;
\c
SET client_min_messages = warning;
UPDATE pets_on_f SET owner_id = 2 WHERE id = 71 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE pets SET owner_id = 2 WHERE id = 71 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM owners_on_f WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM owners WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE owners_on_f SET id = 12 WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE owners SET id = 12 WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM owners_on_f WHERE id = 6 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM owners WHERE id = 6 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO owners_on_f VALUES (6, 'owner6 again') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO owners VALUES (6, 'owner6 again') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO pets_on_g VALUES (80, 77, 'bad') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO pets VALUES (80, 77, 'bad') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO pets_on_g VALUES (81, 1, 'good') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO pets VALUES (81, 1, 'good') RETURNING id;
\c
SET client_min_messages = warning;
UPDATE pets_on_g SET owner_id = 78 WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE pets SET owner_id = 78 WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE pets_on_g SET name = name || '!' WHERE id = 5 RETURNING id, owner_id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE pets SET name = name || '!' WHERE id = 5 RETURNING id, owner_id;
\c
SET client_min_messages = warning;
UPDATE pets_on_g SET owner_id = 2 WHERE id = 81 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE pets SET owner_id = 2 WHERE id = 81 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM owners_on_g WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM owners WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE owners_on_g SET id = 12 WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE owners SET id = 12 WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM owners_on_g WHERE id = 6 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM owners WHERE id = 6 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO owners_on_g VALUES (6, 'owner6 again') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO owners VALUES (6, 'owner6 again') RETURNING id;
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
CREATE TABLE owners_on_h (id int PRIMARY KEY, name text NOT NULL);
CREATE TABLE pets_on_h (id int PRIMARY KEY, owner_id int, name text NOT NULL);
ALTER TABLE pets_on_h ADD CONSTRAINT pets_owner_fk FOREIGN KEY (owner_id) REFERENCES owners_on_h (id) NOT VALID;
ALTER TABLE pets_on_h VALIDATE CONSTRAINT pets_owner_fk;
ALTER TABLE pets_on_h VALIDATE CONSTRAINT pets_owner_fk;
SET session_replication_role = replica;
INSERT INTO owners_on_h SELECT * FROM owners_on_main;
CREATE TABLE owners_on_base_of_h AS SELECT * FROM owners_on_main;
INSERT INTO pets_on_h SELECT * FROM pets_on_main;
CREATE TABLE pets_on_base_of_h AS SELECT * FROM pets_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('h', 'main');
\o
\c
SET client_min_messages = warning;
INSERT INTO owners_on_h VALUES (90, 'late owner') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'h';
INSERT INTO owners VALUES (90, 'late owner') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO pets_on_h VALUES (91, 90, 'late pet') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'h';
INSERT INTO pets VALUES (91, 90, 'late pet') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO pets_on_h VALUES (92, 404, 'bad') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'h';
INSERT INTO pets VALUES (92, 404, 'bad') RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM pets_on_h WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'h';
DELETE FROM pets WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM owners_on_h WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'h';
DELETE FROM owners WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM owners_on_h b FULL JOIN owners_on_base_of_h o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM pets_on_h b FULL JOIN pets_on_base_of_h o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
\o /dev/null
SET session_replication_role = replica;
CREATE TEMP TABLE moved_owners AS SELECT coalesce(b.id, o.id) AS id FROM owners_on_h b FULL JOIN owners_on_base_of_h o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o);
DELETE FROM owners_on_main WHERE id IN (SELECT id FROM moved_owners);
INSERT INTO owners_on_main SELECT * FROM owners_on_h WHERE id IN (SELECT id FROM moved_owners);
DELETE FROM owners_on_h;
DELETE FROM owners_on_base_of_h;
INSERT INTO owners_on_h SELECT * FROM owners_on_main;
INSERT INTO owners_on_base_of_h SELECT * FROM owners_on_main;
CREATE TEMP TABLE moved_pets AS SELECT coalesce(b.id, o.id) AS id FROM pets_on_h b FULL JOIN pets_on_base_of_h o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o);
DELETE FROM pets_on_main WHERE id IN (SELECT id FROM moved_pets);
INSERT INTO pets_on_main SELECT * FROM pets_on_h WHERE id IN (SELECT id FROM moved_pets);
DELETE FROM pets_on_h;
DELETE FROM pets_on_base_of_h;
INSERT INTO pets_on_h SELECT * FROM pets_on_main;
INSERT INTO pets_on_base_of_h SELECT * FROM pets_on_main;
\o
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('h');
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE owners_on_k (id int PRIMARY KEY, name text NOT NULL);
CREATE TABLE pets_on_k (id int PRIMARY KEY, owner_id int, name text NOT NULL);
ALTER TABLE pets_on_k ADD CONSTRAINT pets_owner_fk FOREIGN KEY (owner_id) REFERENCES owners_on_k (id) NOT VALID;
ALTER TABLE pets_on_k VALIDATE CONSTRAINT pets_owner_fk;
ALTER TABLE pets_on_k VALIDATE CONSTRAINT pets_owner_fk;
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
INSERT INTO pets_on_k VALUES (95, 90, 'second pet') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO pets VALUES (95, 90, 'second pet') RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM pets_on_main WHERE id = 91 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM pets WHERE id = 91 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM owners_on_main WHERE id = 90 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM owners WHERE id = 90 RETURNING id;
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('k');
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
SELECT to_jsonb(r) FROM owners_on_h r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'h';
SELECT to_jsonb(r) FROM owners r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM pets_on_h r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'h';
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
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM owners_on_h b FULL JOIN owners_on_base_of_h o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('h') WHERE tbl = 'owners'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM pets_on_h b FULL JOIN pets_on_base_of_h o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('h') WHERE tbl = 'pets'::regclass ORDER BY (pk ->> 'id')::int;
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
\o /dev/null
BEGIN;
ALTER TABLE pets_on_main DROP CONSTRAINT pets_owner_fk;
ALTER TABLE pets_on_f DROP CONSTRAINT pets_owner_fk;
ALTER TABLE pets_on_g DROP CONSTRAINT pets_owner_fk;
ALTER TABLE pets_on_h DROP CONSTRAINT pets_owner_fk;
ALTER TABLE pets_on_k DROP CONSTRAINT pets_owner_fk;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE pets DROP CONSTRAINT pets_owner_fk;
\o
\c
SET client_min_messages = warning;
INSERT INTO pets_on_g VALUES (99, 404, 'free again') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO pets VALUES (99, 404, 'free again') RETURNING id;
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
SELECT to_jsonb(r) FROM owners_on_h r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'h';
SELECT to_jsonb(r) FROM owners r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM pets_on_h r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'h';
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
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM owners_on_h b FULL JOIN owners_on_base_of_h o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('h') WHERE tbl = 'owners'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM pets_on_h b FULL JOIN pets_on_base_of_h o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('h') WHERE tbl = 'pets'::regclass ORDER BY (pk ->> 'id')::int;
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
DROP TABLE owners_on_main, pets_on_main, owners, pets, owners_on_f, pets_on_f, owners_on_base_of_f, pets_on_base_of_f, owners_on_g, pets_on_g, owners_on_base_of_g, pets_on_base_of_g, owners_on_h, pets_on_h, owners_on_base_of_h, pets_on_base_of_h, owners_on_k, pets_on_k, owners_on_base_of_k, pets_on_base_of_k;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
