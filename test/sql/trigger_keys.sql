\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE owners_on_main (id int PRIMARY KEY, name text NOT NULL);
CREATE TABLE pets_on_main (id int PRIMARY KEY, owner_id int REFERENCES owners_on_main (id), name text NOT NULL);
INSERT INTO owners_on_main SELECT k, 'owner' || k FROM generate_series(1, 6) k;
INSERT INTO pets_on_main VALUES (1, 1, 'p1'), (2, 2, 'p2'), (3, 3, 'p3'), (4, NULL, 'stray'), (5, 5, 'p5');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE owners (id int PRIMARY KEY, name text NOT NULL);
CREATE TABLE pets (id int PRIMARY KEY, owner_id int REFERENCES owners (id), name text NOT NULL);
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
CREATE TABLE pets_on_f (id int PRIMARY KEY, owner_id int REFERENCES owners_on_f (id), name text NOT NULL);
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
BEGIN;
ALTER TABLE pets_on_main DISABLE TRIGGER ALL;
ALTER TABLE pets_on_f DISABLE TRIGGER ALL;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE pets DISABLE TRIGGER ALL;
\o
\c
SET client_min_messages = warning;
INSERT INTO pets_on_main VALUES (20, 404, 'orphan on main') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO pets VALUES (20, 404, 'orphan on main') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO pets_on_f VALUES (21, 405, 'orphan on f') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO pets VALUES (21, 405, 'orphan on f') RETURNING id;
\c
SET client_min_messages = warning;
UPDATE pets_on_f SET owner_id = 406 WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE pets SET owner_id = 406 WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM owners_on_f WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM owners WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE owners_on_main DISABLE TRIGGER ALL;
ALTER TABLE owners_on_f DISABLE TRIGGER ALL;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE owners DISABLE TRIGGER ALL;
\o
\c
SET client_min_messages = warning;
DELETE FROM owners_on_f WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM owners WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE owners_on_main SET id = 30 WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE owners SET id = 30 WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE pets_on_main ENABLE TRIGGER ALL;
ALTER TABLE pets_on_f ENABLE TRIGGER ALL;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE pets ENABLE TRIGGER ALL;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE owners_on_main ENABLE TRIGGER ALL;
ALTER TABLE owners_on_f ENABLE TRIGGER ALL;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE owners ENABLE TRIGGER ALL;
\o
\c
SET client_min_messages = warning;
INSERT INTO pets_on_main VALUES (40, 407, 'checked again');
\c
SET client_min_messages = warning;
INSERT INTO pets VALUES (40, 407, 'checked again');
\c
SET client_min_messages = warning;
INSERT INTO pets_on_main VALUES (41, 5, 'good') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO pets VALUES (41, 5, 'good') RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM owners_on_main WHERE id = 5;
\c
SET client_min_messages = warning;
DELETE FROM owners WHERE id = 5;
\c
SET client_min_messages = warning;
UPDATE pets_on_main SET name = name || '!' WHERE id IN (20, 21) RETURNING id;
\c
SET client_min_messages = warning;
UPDATE pets SET name = name || '!' WHERE id IN (20, 21) RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM owners_on_main WHERE id = 6 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM owners WHERE id = 6 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO pets_on_f VALUES (50, 407, 'checked again');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO pets VALUES (50, 407, 'checked again');
\c
SET client_min_messages = warning;
INSERT INTO pets_on_f VALUES (51, 5, 'good') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO pets VALUES (51, 5, 'good') RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM owners_on_f WHERE id = 5;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM owners WHERE id = 5;
\c
SET client_min_messages = warning;
UPDATE pets_on_f SET name = name || '!' WHERE id IN (20, 21) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE pets SET name = name || '!' WHERE id IN (20, 21) RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM owners_on_f WHERE id = 6 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM owners WHERE id = 6 RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE pets_on_main DISABLE TRIGGER USER;
ALTER TABLE pets_on_f DISABLE TRIGGER USER;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE pets DISABLE TRIGGER USER;
\o
\c
SET client_min_messages = warning;
INSERT INTO pets_on_f VALUES (60, 408, 'still checked');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO pets VALUES (60, 408, 'still checked');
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
DROP TABLE owners_on_main, pets_on_main, owners, pets, owners_on_f, pets_on_f, owners_on_base_of_f, pets_on_base_of_f;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
