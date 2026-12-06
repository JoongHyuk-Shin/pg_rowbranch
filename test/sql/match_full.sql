\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE clubs_on_main (id int PRIMARY KEY, zone int NOT NULL DEFAULT 1, name text NOT NULL, UNIQUE (id, zone));
CREATE TABLE shirts_on_main (id int PRIMARY KEY, club_id int, zone int, label text, CONSTRAINT shirts_on_main_club_fk FOREIGN KEY (club_id, zone) REFERENCES clubs_on_main (id, zone) MATCH FULL ON DELETE SET NULL);
INSERT INTO clubs_on_main SELECT k, 1, 'club' || k FROM generate_series(1, 6) k;
INSERT INTO shirts_on_main VALUES (1000, 5, 1, 's1'), (1001, 5, 1, 's2'), (1002, NULL, NULL, 's3');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE clubs (id int PRIMARY KEY, zone int NOT NULL DEFAULT 1, name text NOT NULL, UNIQUE (id, zone));
CREATE TABLE shirts (id int PRIMARY KEY, club_id int, zone int, label text, CONSTRAINT shirts_club_fk FOREIGN KEY (club_id, zone) REFERENCES clubs (id, zone) MATCH FULL ON DELETE SET NULL);
INSERT INTO clubs SELECT k, 1, 'club' || k FROM generate_series(1, 6) k;
INSERT INTO shirts VALUES (1000, 5, 1, 's1'), (1001, 5, 1, 's2'), (1002, NULL, NULL, 's3');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('clubs');
SELECT rowbranch.enable('shirts');
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.enabled;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE clubs_on_f (id int PRIMARY KEY, zone int NOT NULL DEFAULT 1, name text NOT NULL, UNIQUE (id, zone));
CREATE TABLE shirts_on_f (id int PRIMARY KEY, club_id int, zone int, label text, CONSTRAINT shirts_on_f_club_fk FOREIGN KEY (club_id, zone) REFERENCES clubs_on_f (id, zone) MATCH FULL ON DELETE SET NULL);
SET session_replication_role = replica;
INSERT INTO clubs_on_f SELECT * FROM clubs_on_main;
CREATE TABLE clubs_on_base_of_f AS SELECT * FROM clubs_on_main;
INSERT INTO shirts_on_f SELECT * FROM shirts_on_main;
CREATE TABLE shirts_on_base_of_f AS SELECT * FROM shirts_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f', 'main');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE clubs_on_g (id int PRIMARY KEY, zone int NOT NULL DEFAULT 1, name text NOT NULL, UNIQUE (id, zone));
CREATE TABLE shirts_on_g (id int PRIMARY KEY, club_id int, zone int, label text, CONSTRAINT shirts_on_g_club_fk FOREIGN KEY (club_id, zone) REFERENCES clubs_on_g (id, zone) MATCH FULL ON DELETE SET NULL);
SET session_replication_role = replica;
INSERT INTO clubs_on_g SELECT * FROM clubs_on_main;
CREATE TABLE clubs_on_base_of_g AS SELECT * FROM clubs_on_main;
INSERT INTO shirts_on_g SELECT * FROM shirts_on_main;
CREATE TABLE shirts_on_base_of_g AS SELECT * FROM shirts_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('g', 'main');
\o
\c
SET client_min_messages = warning;
INSERT INTO shirts_on_f VALUES (1003, 3, NULL, 'half');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shirts VALUES (1003, 3, NULL, 'half');
\c
SET client_min_messages = warning;
INSERT INTO shirts_on_f VALUES (1003, NULL, 1, 'half');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shirts VALUES (1003, NULL, 1, 'half');
\c
SET client_min_messages = warning;
INSERT INTO shirts_on_f VALUES (1003, NULL, NULL, 'none') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shirts VALUES (1003, NULL, NULL, 'none') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shirts_on_f VALUES (1004, 3, 1, 'full') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shirts VALUES (1004, 3, 1, 'full') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shirts_on_f VALUES (1005, 9, 1, 'orphan');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shirts VALUES (1005, 9, 1, 'orphan');
\c
SET client_min_messages = warning;
UPDATE shirts_on_g SET zone = NULL WHERE id = 1000;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE shirts SET zone = NULL WHERE id = 1000;
\c
SET client_min_messages = warning;
DELETE FROM clubs_on_g WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM clubs WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
SELECT id, club_id, zone FROM shirts_on_g ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT id, club_id, zone FROM shirts ORDER BY id;
\c
SET client_min_messages = warning;
UPDATE clubs_on_main SET zone = 2 WHERE id = 5;
\c
SET client_min_messages = warning;
UPDATE clubs SET zone = 2 WHERE id = 5;
\c
SET client_min_messages = warning;
UPDATE clubs_on_main SET zone = 2 WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE clubs SET zone = 2 WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE shirts_on_main DROP CONSTRAINT shirts_on_main_club_fk;
ALTER TABLE shirts_on_f DROP CONSTRAINT shirts_on_f_club_fk;
ALTER TABLE shirts_on_g DROP CONSTRAINT shirts_on_g_club_fk;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE shirts DROP CONSTRAINT shirts_club_fk;
\o
\c
SET client_min_messages = warning;
INSERT INTO shirts_on_main VALUES (1007, 9, NULL, 'half and unknown') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shirts VALUES (1007, 9, NULL, 'half and unknown') RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE shirts_on_main ADD CONSTRAINT shirts_on_main_club_late FOREIGN KEY (club_id, zone) REFERENCES clubs_on_main (id, zone) MATCH FULL ON UPDATE CASCADE ON DELETE CASCADE;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE shirts ADD CONSTRAINT shirts_club_late FOREIGN KEY (club_id, zone) REFERENCES clubs (id, zone) MATCH FULL ON UPDATE CASCADE ON DELETE CASCADE;
\o
\c
SET client_min_messages = warning;
DELETE FROM shirts_on_main WHERE id = 1007 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM shirts WHERE id = 1007 RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE shirts_on_main ADD CONSTRAINT shirts_on_main_club_late FOREIGN KEY (club_id, zone) REFERENCES clubs_on_main (id, zone) MATCH FULL ON UPDATE CASCADE ON DELETE CASCADE;
ALTER TABLE shirts_on_f ADD CONSTRAINT shirts_on_f_club_late FOREIGN KEY (club_id, zone) REFERENCES clubs_on_f (id, zone) MATCH FULL ON UPDATE CASCADE ON DELETE CASCADE;
ALTER TABLE shirts_on_g ADD CONSTRAINT shirts_on_g_club_late FOREIGN KEY (club_id, zone) REFERENCES clubs_on_g (id, zone) MATCH FULL ON UPDATE CASCADE ON DELETE CASCADE;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE shirts ADD CONSTRAINT shirts_club_late FOREIGN KEY (club_id, zone) REFERENCES clubs (id, zone) MATCH FULL ON UPDATE CASCADE ON DELETE CASCADE;
\o
\c
SET client_min_messages = warning;
UPDATE clubs_on_f SET zone = 3 WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE clubs SET zone = 3 WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shirts_on_f VALUES (1006, 2, NULL, 'half');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shirts VALUES (1006, 2, NULL, 'half');
\c
SET client_min_messages = warning;
DELETE FROM clubs_on_f WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM clubs WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
SELECT id, club_id, zone FROM shirts_on_f ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, club_id, zone FROM shirts ORDER BY id;
\c
SET client_min_messages = warning;
UPDATE shirts_on_main SET club_id = NULL WHERE id = 1000;
\c
SET client_min_messages = warning;
UPDATE shirts SET club_id = NULL WHERE id = 1000;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM clubs_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM clubs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shirts_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shirts r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM clubs_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM clubs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shirts_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM shirts r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM clubs_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM clubs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shirts_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM shirts r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM clubs_on_f b FULL JOIN clubs_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'clubs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM shirts_on_f b FULL JOIN shirts_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'shirts'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM clubs_on_g b FULL JOIN clubs_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'clubs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM shirts_on_g b FULL JOIN shirts_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'shirts'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE clubs_on_m (id int PRIMARY KEY, zone int NOT NULL DEFAULT 1, name text NOT NULL, UNIQUE (id, zone));
CREATE TABLE shirts_on_m (id int PRIMARY KEY, club_id int, zone int, label text, CONSTRAINT shirts_on_m_club_fk FOREIGN KEY (club_id, zone) REFERENCES clubs_on_m (id, zone) MATCH FULL ON DELETE SET NULL);
ALTER TABLE shirts_on_m DROP CONSTRAINT shirts_on_m_club_fk;
ALTER TABLE shirts_on_m ADD CONSTRAINT shirts_on_m_club_late FOREIGN KEY (club_id, zone) REFERENCES clubs_on_m (id, zone) MATCH FULL ON UPDATE CASCADE ON DELETE CASCADE;
SET session_replication_role = replica;
INSERT INTO clubs_on_m SELECT * FROM clubs_on_main;
CREATE TABLE clubs_on_base_of_m AS SELECT * FROM clubs_on_main;
INSERT INTO shirts_on_m SELECT * FROM shirts_on_main;
CREATE TABLE shirts_on_base_of_m AS SELECT * FROM shirts_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('m', 'main');
\o
\c
SET client_min_messages = warning;
INSERT INTO shirts_on_m VALUES (1008, 1, 7, 'unknown zone');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO shirts VALUES (1008, 1, 7, 'unknown zone');
\c
SET client_min_messages = warning;
INSERT INTO shirts_on_m VALUES (1008, 1, 1, 'm') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO shirts VALUES (1008, 1, 1, 'm') RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM clubs_on_m WHERE id = 6 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
DELETE FROM clubs WHERE id = 6 RETURNING id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM clubs_on_m b FULL JOIN clubs_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM shirts_on_m b FULL JOIN shirts_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
\o /dev/null
SET session_replication_role = replica;
CREATE TEMP TABLE moved_clubs AS SELECT coalesce(b.id, o.id) AS id FROM clubs_on_m b FULL JOIN clubs_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o);
DELETE FROM clubs_on_main WHERE id IN (SELECT id FROM moved_clubs);
INSERT INTO clubs_on_main SELECT * FROM clubs_on_m WHERE id IN (SELECT id FROM moved_clubs);
DELETE FROM clubs_on_m;
DELETE FROM clubs_on_base_of_m;
INSERT INTO clubs_on_m SELECT * FROM clubs_on_main;
INSERT INTO clubs_on_base_of_m SELECT * FROM clubs_on_main;
CREATE TEMP TABLE moved_shirts AS SELECT coalesce(b.id, o.id) AS id FROM shirts_on_m b FULL JOIN shirts_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o);
DELETE FROM shirts_on_main WHERE id IN (SELECT id FROM moved_shirts);
INSERT INTO shirts_on_main SELECT * FROM shirts_on_m WHERE id IN (SELECT id FROM moved_shirts);
DELETE FROM shirts_on_m;
DELETE FROM shirts_on_base_of_m;
INSERT INTO shirts_on_m SELECT * FROM shirts_on_main;
INSERT INTO shirts_on_base_of_m SELECT * FROM shirts_on_main;
\o
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('m');
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM clubs_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM clubs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shirts_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shirts r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM clubs_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM clubs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shirts_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM shirts r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM clubs_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM clubs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shirts_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM shirts r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM clubs_on_m r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SELECT to_jsonb(r) FROM clubs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shirts_on_m r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SELECT to_jsonb(r) FROM shirts r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM clubs_on_f b FULL JOIN clubs_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'clubs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM shirts_on_f b FULL JOIN shirts_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'shirts'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM clubs_on_g b FULL JOIN clubs_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'clubs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM shirts_on_g b FULL JOIN shirts_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'shirts'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM clubs_on_m b FULL JOIN clubs_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('m') WHERE tbl = 'clubs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM shirts_on_m b FULL JOIN shirts_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('m') WHERE tbl = 'shirts'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
DROP TABLE clubs_on_main, shirts_on_main, clubs, shirts, clubs_on_f, shirts_on_f, clubs_on_base_of_f, shirts_on_base_of_f, clubs_on_g, shirts_on_g, clubs_on_base_of_g, shirts_on_base_of_g, clubs_on_m, shirts_on_m, clubs_on_base_of_m, shirts_on_base_of_m;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
