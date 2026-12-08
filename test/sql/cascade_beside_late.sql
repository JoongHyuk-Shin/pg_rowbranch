\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE teams_on_main (id int PRIMARY KEY, code int NOT NULL UNIQUE, name text);
CREATE TABLE members_on_main (id int PRIMARY KEY, team_id int, team_code int, name text);
CREATE TABLE badges_on_main (id int PRIMARY KEY, member_id int, team_id int, label text);
INSERT INTO teams_on_main SELECT k, k * 10, 'team' || k FROM generate_series(1, 6) k;
INSERT INTO members_on_main VALUES (10, 1, 10, 'a'), (20, 2, 20, 'b'), (30, 3, 40, 'c'), (40, 4, NULL, 'd'), (50, 5, 50, 'e'), (60, 6, 60, 'f');
INSERT INTO badges_on_main VALUES (300, 30, 4, 'z'), (500, 50, 5, 'w');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE teams (id int PRIMARY KEY, code int NOT NULL UNIQUE, name text);
CREATE TABLE members (id int PRIMARY KEY, team_id int, team_code int, name text);
CREATE TABLE badges (id int PRIMARY KEY, member_id int, team_id int, label text);
INSERT INTO teams SELECT k, k * 10, 'team' || k FROM generate_series(1, 6) k;
INSERT INTO members VALUES (10, 1, 10, 'a'), (20, 2, 20, 'b'), (30, 3, 40, 'c'), (40, 4, NULL, 'd'), (50, 5, 50, 'e'), (60, 6, 60, 'f');
INSERT INTO badges VALUES (300, 30, 4, 'z'), (500, 50, 5, 'w');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('teams');
SELECT rowbranch.enable('members');
SELECT rowbranch.enable('badges');
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.enabled;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE teams_on_f (id int PRIMARY KEY, code int NOT NULL UNIQUE, name text);
CREATE TABLE members_on_f (id int PRIMARY KEY, team_id int, team_code int, name text);
CREATE TABLE badges_on_f (id int PRIMARY KEY, member_id int, team_id int, label text);
SET session_replication_role = replica;
INSERT INTO teams_on_f SELECT * FROM teams_on_main;
CREATE TABLE teams_on_base_of_f AS SELECT * FROM teams_on_main;
INSERT INTO members_on_f SELECT * FROM members_on_main;
CREATE TABLE members_on_base_of_f AS SELECT * FROM members_on_main;
INSERT INTO badges_on_f SELECT * FROM badges_on_main;
CREATE TABLE badges_on_base_of_f AS SELECT * FROM badges_on_main;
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
ALTER TABLE members_on_main ADD CONSTRAINT members_on_main_team_fk FOREIGN KEY (team_id) REFERENCES teams_on_main ON DELETE CASCADE;
ALTER TABLE members_on_f ADD CONSTRAINT members_on_f_team_fk FOREIGN KEY (team_id) REFERENCES teams_on_f ON DELETE CASCADE;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE members ADD CONSTRAINT members_team_fk FOREIGN KEY (team_id) REFERENCES teams ON DELETE CASCADE;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE members_on_main ADD CONSTRAINT members_on_main_code_fk FOREIGN KEY (team_code) REFERENCES teams_on_main (code);
ALTER TABLE members_on_f ADD CONSTRAINT members_on_f_code_fk FOREIGN KEY (team_code) REFERENCES teams_on_f (code);
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE members ADD CONSTRAINT members_code_fk FOREIGN KEY (team_code) REFERENCES teams (code);
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE badges_on_main ADD CONSTRAINT badges_on_main_member_fk FOREIGN KEY (member_id) REFERENCES members_on_main ON DELETE CASCADE;
ALTER TABLE badges_on_f ADD CONSTRAINT badges_on_f_member_fk FOREIGN KEY (member_id) REFERENCES members_on_f ON DELETE CASCADE;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE badges ADD CONSTRAINT badges_member_fk FOREIGN KEY (member_id) REFERENCES members ON DELETE CASCADE;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE badges_on_main ADD CONSTRAINT badges_on_main_team_fk FOREIGN KEY (team_id) REFERENCES teams_on_main;
ALTER TABLE badges_on_f ADD CONSTRAINT badges_on_f_team_fk FOREIGN KEY (team_id) REFERENCES teams_on_f;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE badges ADD CONSTRAINT badges_team_fk FOREIGN KEY (team_id) REFERENCES teams;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE teams_on_g (id int PRIMARY KEY, code int NOT NULL UNIQUE, name text);
CREATE TABLE members_on_g (id int PRIMARY KEY, team_id int, team_code int, name text);
CREATE TABLE badges_on_g (id int PRIMARY KEY, member_id int, team_id int, label text);
ALTER TABLE members_on_g ADD CONSTRAINT members_on_g_team_fk FOREIGN KEY (team_id) REFERENCES teams_on_g ON DELETE CASCADE;
ALTER TABLE members_on_g ADD CONSTRAINT members_on_g_code_fk FOREIGN KEY (team_code) REFERENCES teams_on_g (code);
ALTER TABLE badges_on_g ADD CONSTRAINT badges_on_g_member_fk FOREIGN KEY (member_id) REFERENCES members_on_g ON DELETE CASCADE;
ALTER TABLE badges_on_g ADD CONSTRAINT badges_on_g_team_fk FOREIGN KEY (team_id) REFERENCES teams_on_g;
SET session_replication_role = replica;
INSERT INTO teams_on_g SELECT * FROM teams_on_main;
CREATE TABLE teams_on_base_of_g AS SELECT * FROM teams_on_main;
INSERT INTO members_on_g SELECT * FROM members_on_main;
CREATE TABLE members_on_base_of_g AS SELECT * FROM members_on_main;
INSERT INTO badges_on_g SELECT * FROM badges_on_main;
CREATE TABLE badges_on_base_of_g AS SELECT * FROM badges_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('g', 'main');
\o
\c
SET client_min_messages = warning;
DELETE FROM teams_on_f WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM teams WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SELECT (SELECT count(*) FROM members_on_f), (SELECT count(*) FROM badges_on_f);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT (SELECT count(*) FROM members), (SELECT count(*) FROM badges);
\c
SET client_min_messages = warning;
DELETE FROM teams_on_g WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM teams WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM teams_on_main WHERE id = 4;
\c
SET client_min_messages = warning;
DELETE FROM teams WHERE id = 4;
\c
SET client_min_messages = warning;
DELETE FROM teams_on_main WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM teams WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE teams_on_f SET code = 55 WHERE id = 5;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE teams SET code = 55 WHERE id = 5;
\c
SET client_min_messages = warning;
DELETE FROM teams_on_main WHERE id = 6 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM teams WHERE id = 6 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM teams_on_g WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM teams WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM members_on_g WHERE id = 50 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM members WHERE id = 50 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM teams_on_g WHERE id IN (5, 6) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM teams WHERE id IN (5, 6) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SELECT (SELECT count(*) FROM teams_on_g), (SELECT count(*) FROM members_on_g), (SELECT count(*) FROM badges_on_g);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT (SELECT count(*) FROM teams), (SELECT count(*) FROM members), (SELECT count(*) FROM badges);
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
SELECT to_jsonb(r) FROM badges_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM badges r ORDER BY id;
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
SELECT to_jsonb(r) FROM badges_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM badges r ORDER BY id;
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
SELECT to_jsonb(r) FROM badges_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM badges r ORDER BY id;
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
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM badges_on_f b FULL JOIN badges_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'badges'::regclass ORDER BY (pk ->> 'id')::int;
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
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM badges_on_g b FULL JOIN badges_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'badges'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE teams_on_k (id int PRIMARY KEY, code int NOT NULL UNIQUE, name text);
CREATE TABLE members_on_k (id int PRIMARY KEY, team_id int, team_code int, name text);
CREATE TABLE badges_on_k (id int PRIMARY KEY, member_id int, team_id int, label text);
ALTER TABLE members_on_k ADD CONSTRAINT members_on_k_team_fk FOREIGN KEY (team_id) REFERENCES teams_on_k ON DELETE CASCADE;
ALTER TABLE members_on_k ADD CONSTRAINT members_on_k_code_fk FOREIGN KEY (team_code) REFERENCES teams_on_k (code);
ALTER TABLE badges_on_k ADD CONSTRAINT badges_on_k_member_fk FOREIGN KEY (member_id) REFERENCES members_on_k ON DELETE CASCADE;
ALTER TABLE badges_on_k ADD CONSTRAINT badges_on_k_team_fk FOREIGN KEY (team_id) REFERENCES teams_on_k;
SET session_replication_role = replica;
INSERT INTO teams_on_k SELECT * FROM teams_on_f;
CREATE TABLE teams_on_base_of_k AS SELECT * FROM teams_on_f;
INSERT INTO members_on_k SELECT * FROM members_on_f;
CREATE TABLE members_on_base_of_k AS SELECT * FROM members_on_f;
INSERT INTO badges_on_k SELECT * FROM badges_on_f;
CREATE TABLE badges_on_base_of_k AS SELECT * FROM badges_on_f;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('k', 'f');
\o
\c
SET client_min_messages = warning;
DELETE FROM teams_on_k WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
DELETE FROM teams WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM teams_on_k WHERE id = 4;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
DELETE FROM teams WHERE id = 4;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE teams_on_m (id int PRIMARY KEY, code int NOT NULL UNIQUE, name text);
CREATE TABLE members_on_m (id int PRIMARY KEY, team_id int, team_code int, name text);
CREATE TABLE badges_on_m (id int PRIMARY KEY, member_id int, team_id int, label text);
ALTER TABLE members_on_m ADD CONSTRAINT members_on_m_team_fk FOREIGN KEY (team_id) REFERENCES teams_on_m ON DELETE CASCADE;
ALTER TABLE members_on_m ADD CONSTRAINT members_on_m_code_fk FOREIGN KEY (team_code) REFERENCES teams_on_m (code);
ALTER TABLE badges_on_m ADD CONSTRAINT badges_on_m_member_fk FOREIGN KEY (member_id) REFERENCES members_on_m ON DELETE CASCADE;
ALTER TABLE badges_on_m ADD CONSTRAINT badges_on_m_team_fk FOREIGN KEY (team_id) REFERENCES teams_on_m;
SET session_replication_role = replica;
INSERT INTO teams_on_m SELECT * FROM teams_on_main;
CREATE TABLE teams_on_base_of_m AS SELECT * FROM teams_on_main;
INSERT INTO members_on_m SELECT * FROM members_on_main;
CREATE TABLE members_on_base_of_m AS SELECT * FROM members_on_main;
INSERT INTO badges_on_m SELECT * FROM badges_on_main;
CREATE TABLE badges_on_base_of_m AS SELECT * FROM badges_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('m', 'main');
\o
\c
SET client_min_messages = warning;
INSERT INTO teams_on_m VALUES (7, 70, 'm'), (8, 80, 'kept');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO teams VALUES (7, 70, 'm'), (8, 80, 'kept');
\c
SET client_min_messages = warning;
INSERT INTO members_on_m VALUES (70, 7, 70, 'm') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO members VALUES (70, 7, 70, 'm') RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM teams_on_m WHERE id = 7 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
DELETE FROM teams WHERE id = 7 RETURNING id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM teams_on_m b FULL JOIN teams_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM members_on_m b FULL JOIN members_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM badges_on_m b FULL JOIN badges_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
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
CREATE TEMP TABLE moved_badges AS SELECT coalesce(b.id, o.id) AS id FROM badges_on_m b FULL JOIN badges_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o);
DELETE FROM badges_on_main WHERE id IN (SELECT id FROM moved_badges);
INSERT INTO badges_on_main SELECT * FROM badges_on_m WHERE id IN (SELECT id FROM moved_badges);
DELETE FROM badges_on_m;
DELETE FROM badges_on_base_of_m;
INSERT INTO badges_on_m SELECT * FROM badges_on_main;
INSERT INTO badges_on_base_of_m SELECT * FROM badges_on_main;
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
SELECT to_jsonb(r) FROM badges_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM badges r ORDER BY id;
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
SELECT to_jsonb(r) FROM badges_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM badges r ORDER BY id;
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
SELECT to_jsonb(r) FROM badges_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM badges r ORDER BY id;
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
SELECT to_jsonb(r) FROM badges_on_k r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT to_jsonb(r) FROM badges r ORDER BY id;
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
SELECT to_jsonb(r) FROM badges_on_m r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SELECT to_jsonb(r) FROM badges r ORDER BY id;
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
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM badges_on_f b FULL JOIN badges_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'badges'::regclass ORDER BY (pk ->> 'id')::int;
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
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM badges_on_g b FULL JOIN badges_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'badges'::regclass ORDER BY (pk ->> 'id')::int;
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
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM badges_on_k b FULL JOIN badges_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'badges'::regclass ORDER BY (pk ->> 'id')::int;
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
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM badges_on_m b FULL JOIN badges_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('m') WHERE tbl = 'badges'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
DROP TABLE teams_on_main, members_on_main, badges_on_main, teams, members, badges, teams_on_f, members_on_f, badges_on_f, teams_on_base_of_f, members_on_base_of_f, badges_on_base_of_f, teams_on_g, members_on_g, badges_on_g, teams_on_base_of_g, members_on_base_of_g, badges_on_base_of_g, teams_on_k, members_on_k, badges_on_k, teams_on_base_of_k, members_on_base_of_k, badges_on_base_of_k, teams_on_m, members_on_m, badges_on_m, teams_on_base_of_m, members_on_base_of_m, badges_on_base_of_m;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
