\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE teams_on_main (id int PRIMARY KEY, code int NOT NULL UNIQUE, name text NOT NULL);
CREATE TABLE members_on_main (id int PRIMARY KEY, team_id int, team_code int, name text NOT NULL, CONSTRAINT members_on_main_team_fk FOREIGN KEY (team_id) REFERENCES teams_on_main ON DELETE CASCADE, CONSTRAINT members_on_main_code_fk FOREIGN KEY (team_code) REFERENCES teams_on_main (code) ON UPDATE CASCADE ON DELETE SET NULL);
INSERT INTO teams_on_main SELECT k, k * 10, 'team' || k FROM generate_series(1, 6) k;
INSERT INTO members_on_main VALUES (10, 1, 10, 'a'), (20, 2, 20, 'b'), (30, 3, 30, 'c'), (40, 4, 40, 'd');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE teams (id int PRIMARY KEY, code int NOT NULL UNIQUE, name text NOT NULL);
CREATE TABLE members (id int PRIMARY KEY, team_id int, team_code int, name text NOT NULL, CONSTRAINT members_team_fk FOREIGN KEY (team_id) REFERENCES teams ON DELETE CASCADE, CONSTRAINT members_code_fk FOREIGN KEY (team_code) REFERENCES teams (code) ON UPDATE CASCADE ON DELETE SET NULL);
INSERT INTO teams SELECT k, k * 10, 'team' || k FROM generate_series(1, 6) k;
INSERT INTO members VALUES (10, 1, 10, 'a'), (20, 2, 20, 'b'), (30, 3, 30, 'c'), (40, 4, 40, 'd');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('teams');
SELECT rowbranch.enable('members');
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.enabled;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE teams_on_f (id int PRIMARY KEY, code int NOT NULL UNIQUE, name text NOT NULL);
CREATE TABLE members_on_f (id int PRIMARY KEY, team_id int, team_code int, name text NOT NULL, CONSTRAINT members_on_f_team_fk FOREIGN KEY (team_id) REFERENCES teams_on_f ON DELETE CASCADE, CONSTRAINT members_on_f_code_fk FOREIGN KEY (team_code) REFERENCES teams_on_f (code) ON UPDATE CASCADE ON DELETE SET NULL);
SET session_replication_role = replica;
INSERT INTO teams_on_f SELECT * FROM teams_on_main;
CREATE TABLE teams_on_base_of_f AS SELECT * FROM teams_on_main;
INSERT INTO members_on_f SELECT * FROM members_on_main;
CREATE TABLE members_on_base_of_f AS SELECT * FROM members_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f', 'main');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE teams_on_g (id int PRIMARY KEY, code int NOT NULL UNIQUE, name text NOT NULL);
CREATE TABLE members_on_g (id int PRIMARY KEY, team_id int, team_code int, name text NOT NULL, CONSTRAINT members_on_g_team_fk FOREIGN KEY (team_id) REFERENCES teams_on_g ON DELETE CASCADE, CONSTRAINT members_on_g_code_fk FOREIGN KEY (team_code) REFERENCES teams_on_g (code) ON UPDATE CASCADE ON DELETE SET NULL);
SET session_replication_role = replica;
INSERT INTO teams_on_g SELECT * FROM teams_on_main;
CREATE TABLE teams_on_base_of_g AS SELECT * FROM teams_on_main;
INSERT INTO members_on_g SELECT * FROM members_on_main;
CREATE TABLE members_on_base_of_g AS SELECT * FROM members_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('g', 'main');
\o
\c
SET client_min_messages = warning;
UPDATE members_on_f SET name = 'f' WHERE id = 10 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE members SET name = 'f' WHERE id = 10 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO teams_on_g VALUES (7, 70, 'g') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO teams VALUES (7, 70, 'g') RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE members_on_main ALTER COLUMN team_id TYPE bigint;
ALTER TABLE members_on_f ALTER COLUMN team_id TYPE bigint;
ALTER TABLE members_on_g ALTER COLUMN team_id TYPE bigint;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE members ALTER COLUMN team_id TYPE bigint;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE members_on_base_of_f ALTER COLUMN team_id TYPE bigint;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE members_on_base_of_g ALTER COLUMN team_id TYPE bigint;
\o
\c
SET client_min_messages = warning;
INSERT INTO members_on_f VALUES (50, 99, NULL, 'orphan');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO members VALUES (50, 99, NULL, 'orphan');
\c
SET client_min_messages = warning;
INSERT INTO members_on_f VALUES (50, 5, 50, 'f') RETURNING pg_typeof(team_id);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO members VALUES (50, 5, 50, 'f') RETURNING pg_typeof(team_id);
\c
SET client_min_messages = warning;
INSERT INTO members_on_g VALUES (51, 7, 70, 'g') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO members VALUES (51, 7, 70, 'g') RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE teams_on_main ALTER COLUMN id TYPE bigint;
ALTER TABLE teams_on_f ALTER COLUMN id TYPE bigint;
ALTER TABLE teams_on_g ALTER COLUMN id TYPE bigint;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE teams ALTER COLUMN id TYPE bigint;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE teams_on_base_of_f ALTER COLUMN id TYPE bigint;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE teams_on_base_of_g ALTER COLUMN id TYPE bigint;
\o
\c
SET client_min_messages = warning;
INSERT INTO teams_on_main VALUES (3000000000, 80, 'big') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO teams VALUES (3000000000, 80, 'big') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO members_on_main VALUES (60, 3000000000, 80, 'big') RETURNING team_id;
\c
SET client_min_messages = warning;
INSERT INTO members VALUES (60, 3000000000, 80, 'big') RETURNING team_id;
\c
SET client_min_messages = warning;
DELETE FROM teams_on_g WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM teams WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SELECT id, team_id, team_code FROM members_on_g ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT id, team_id, team_code FROM members ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE teams_on_main ALTER COLUMN code TYPE bigint;
ALTER TABLE teams_on_f ALTER COLUMN code TYPE bigint;
ALTER TABLE teams_on_g ALTER COLUMN code TYPE bigint;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE teams ALTER COLUMN code TYPE bigint;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE teams_on_base_of_f ALTER COLUMN code TYPE bigint;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE teams_on_base_of_g ALTER COLUMN code TYPE bigint;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE members_on_main ALTER COLUMN team_code TYPE bigint;
ALTER TABLE members_on_f ALTER COLUMN team_code TYPE bigint;
ALTER TABLE members_on_g ALTER COLUMN team_code TYPE bigint;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE members ALTER COLUMN team_code TYPE bigint;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE members_on_base_of_f ALTER COLUMN team_code TYPE bigint;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE members_on_base_of_g ALTER COLUMN team_code TYPE bigint;
\o
\c
SET client_min_messages = warning;
UPDATE teams_on_f SET code = 5000000000 WHERE id = 2 RETURNING code;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE teams SET code = 5000000000 WHERE id = 2 RETURNING code;
\c
SET client_min_messages = warning;
SELECT id, team_code FROM members_on_f ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, team_code FROM members ORDER BY id;
\c
SET client_min_messages = warning;
DELETE FROM teams_on_main WHERE code = 40 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM teams WHERE code = 40 RETURNING id;
\c
SET client_min_messages = warning;
SELECT id, team_id, team_code FROM members_on_main ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, team_id, team_code FROM members ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE members_on_main ALTER COLUMN team_code TYPE text;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE members ALTER COLUMN team_code TYPE text;
\o
\c
SET client_min_messages = warning;
INSERT INTO members_on_g VALUES (52, 999, NULL, 'orphan');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO members VALUES (52, 999, NULL, 'orphan');
\c
SET client_min_messages = warning;
INSERT INTO members_on_g VALUES (52, NULL, 999, 'orphan');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO members VALUES (52, NULL, 999, 'orphan');
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM teams_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM teams r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM members_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM members r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM teams_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM teams r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM members_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM members r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM teams_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM teams r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM members_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM members r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM teams_on_f b FULL JOIN teams_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'teams'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM members_on_f b FULL JOIN members_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'members'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM teams_on_g b FULL JOIN teams_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'teams'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM members_on_g b FULL JOIN members_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'members'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE teams_on_k (id int PRIMARY KEY, code int NOT NULL UNIQUE, name text NOT NULL);
CREATE TABLE members_on_k (id int PRIMARY KEY, team_id int, team_code int, name text NOT NULL, CONSTRAINT members_on_k_team_fk FOREIGN KEY (team_id) REFERENCES teams_on_k ON DELETE CASCADE, CONSTRAINT members_on_k_code_fk FOREIGN KEY (team_code) REFERENCES teams_on_k (code) ON UPDATE CASCADE ON DELETE SET NULL);
ALTER TABLE members_on_k ALTER COLUMN team_id TYPE bigint;
ALTER TABLE teams_on_k ALTER COLUMN id TYPE bigint;
ALTER TABLE teams_on_k ALTER COLUMN code TYPE bigint;
ALTER TABLE members_on_k ALTER COLUMN team_code TYPE bigint;
SET session_replication_role = replica;
INSERT INTO teams_on_k SELECT * FROM teams_on_f;
CREATE TABLE teams_on_base_of_k AS SELECT * FROM teams_on_f;
INSERT INTO members_on_k SELECT * FROM members_on_f;
CREATE TABLE members_on_base_of_k AS SELECT * FROM members_on_f;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('k', 'f');
\o
\c
SET client_min_messages = warning;
UPDATE teams_on_k SET code = code + 1 WHERE id = 5 RETURNING code;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
UPDATE teams SET code = code + 1 WHERE id = 5 RETURNING code;
\c
SET client_min_messages = warning;
DELETE FROM teams_on_k WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
DELETE FROM teams WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SELECT id, team_id, team_code FROM members_on_k ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT id, team_id, team_code FROM members ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE teams_on_m (id int PRIMARY KEY, code int NOT NULL UNIQUE, name text NOT NULL);
CREATE TABLE members_on_m (id int PRIMARY KEY, team_id int, team_code int, name text NOT NULL, CONSTRAINT members_on_m_team_fk FOREIGN KEY (team_id) REFERENCES teams_on_m ON DELETE CASCADE, CONSTRAINT members_on_m_code_fk FOREIGN KEY (team_code) REFERENCES teams_on_m (code) ON UPDATE CASCADE ON DELETE SET NULL);
ALTER TABLE members_on_m ALTER COLUMN team_id TYPE bigint;
ALTER TABLE teams_on_m ALTER COLUMN id TYPE bigint;
ALTER TABLE teams_on_m ALTER COLUMN code TYPE bigint;
ALTER TABLE members_on_m ALTER COLUMN team_code TYPE bigint;
SET session_replication_role = replica;
INSERT INTO teams_on_m SELECT * FROM teams_on_main;
CREATE TABLE teams_on_base_of_m AS SELECT * FROM teams_on_main;
INSERT INTO members_on_m SELECT * FROM members_on_main;
CREATE TABLE members_on_base_of_m AS SELECT * FROM members_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('m', 'main');
\o
\c
SET client_min_messages = warning;
INSERT INTO teams_on_m VALUES (9, 90, 'm') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO teams VALUES (9, 90, 'm') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO members_on_m VALUES (61, 9, 90, 'm') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO members VALUES (61, 9, 90, 'm') RETURNING id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM teams_on_m b FULL JOIN teams_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM members_on_m b FULL JOIN members_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
\o /dev/null
SET session_replication_role = replica;
CREATE TEMP TABLE moved_teams AS SELECT coalesce(b.id, o.id) AS id FROM teams_on_m b FULL JOIN teams_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o);
DELETE FROM teams_on_main WHERE id IN (SELECT id FROM moved_teams);
INSERT INTO teams_on_main SELECT * FROM teams_on_m WHERE id IN (SELECT id FROM moved_teams);
DELETE FROM teams_on_m;
DELETE FROM teams_on_base_of_m;
INSERT INTO teams_on_m SELECT * FROM teams_on_main;
INSERT INTO teams_on_base_of_m SELECT * FROM teams_on_main;
CREATE TEMP TABLE moved_members AS SELECT coalesce(b.id, o.id) AS id FROM members_on_m b FULL JOIN members_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o);
DELETE FROM members_on_main WHERE id IN (SELECT id FROM moved_members);
INSERT INTO members_on_main SELECT * FROM members_on_m WHERE id IN (SELECT id FROM moved_members);
DELETE FROM members_on_m;
DELETE FROM members_on_base_of_m;
INSERT INTO members_on_m SELECT * FROM members_on_main;
INSERT INTO members_on_base_of_m SELECT * FROM members_on_main;
\o
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('m');
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM teams_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM teams r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM members_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM members r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM teams_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM teams r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM members_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM members r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM teams_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM teams r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM members_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM members r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM teams_on_k r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT to_jsonb(r) FROM teams r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM members_on_k r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT to_jsonb(r) FROM members r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM teams_on_m r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SELECT to_jsonb(r) FROM teams r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM members_on_m r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SELECT to_jsonb(r) FROM members r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM teams_on_f b FULL JOIN teams_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'teams'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM members_on_f b FULL JOIN members_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'members'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM teams_on_g b FULL JOIN teams_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'teams'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM members_on_g b FULL JOIN members_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'members'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM teams_on_k b FULL JOIN teams_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'teams'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM members_on_k b FULL JOIN members_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'members'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM teams_on_m b FULL JOIN teams_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('m') WHERE tbl = 'teams'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM members_on_m b FULL JOIN members_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('m') WHERE tbl = 'members'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
DROP TABLE teams_on_main, members_on_main, teams_on_f, members_on_f, teams_on_base_of_f, members_on_base_of_f, teams_on_g, members_on_g, teams_on_base_of_g, members_on_base_of_g, teams, members, teams_on_k, members_on_k, teams_on_base_of_k, members_on_base_of_k, teams_on_m, members_on_m, teams_on_base_of_m, members_on_base_of_m;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
