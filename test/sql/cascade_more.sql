\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE teams_on_main (id int PRIMARY KEY, name text NOT NULL);
CREATE TABLE members_on_main (id int PRIMARY KEY, team_id int REFERENCES teams_on_main ON DELETE SET NULL ON UPDATE CASCADE, name text NOT NULL);
CREATE TABLE badges_on_main (id int PRIMARY KEY, team_id int DEFAULT 1 REFERENCES teams_on_main ON DELETE SET DEFAULT ON UPDATE CASCADE, label text);
INSERT INTO teams_on_main SELECT k, 'team' || k FROM generate_series(1, 5) k;
INSERT INTO members_on_main VALUES (10, 1, 'a'), (11, 1, 'b'), (20, 2, 'c'), (30, 3, 'd'), (40, 4, 'e'), (50, NULL, 'f');
INSERT INTO badges_on_main VALUES (100, 1, 'x'), (200, 2, 'y'), (300, 3, 'z'), (400, 4, 'w');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE teams (id int PRIMARY KEY, name text NOT NULL);
CREATE TABLE members (id int PRIMARY KEY, team_id int REFERENCES teams ON DELETE SET NULL ON UPDATE CASCADE, name text NOT NULL);
CREATE TABLE badges (id int PRIMARY KEY, team_id int DEFAULT 1 REFERENCES teams ON DELETE SET DEFAULT ON UPDATE CASCADE, label text);
INSERT INTO teams SELECT k, 'team' || k FROM generate_series(1, 5) k;
INSERT INTO members VALUES (10, 1, 'a'), (11, 1, 'b'), (20, 2, 'c'), (30, 3, 'd'), (40, 4, 'e'), (50, NULL, 'f');
INSERT INTO badges VALUES (100, 1, 'x'), (200, 2, 'y'), (300, 3, 'z'), (400, 4, 'w');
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
CREATE TABLE teams_on_f (id int PRIMARY KEY, name text NOT NULL);
CREATE TABLE members_on_f (id int PRIMARY KEY, team_id int REFERENCES teams_on_f ON DELETE SET NULL ON UPDATE CASCADE, name text NOT NULL);
CREATE TABLE badges_on_f (id int PRIMARY KEY, team_id int DEFAULT 1 REFERENCES teams_on_f ON DELETE SET DEFAULT ON UPDATE CASCADE, label text);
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
CREATE TABLE teams_on_g (id int PRIMARY KEY, name text NOT NULL);
CREATE TABLE members_on_g (id int PRIMARY KEY, team_id int REFERENCES teams_on_g ON DELETE SET NULL ON UPDATE CASCADE, name text NOT NULL);
CREATE TABLE badges_on_g (id int PRIMARY KEY, team_id int DEFAULT 1 REFERENCES teams_on_g ON DELETE SET DEFAULT ON UPDATE CASCADE, label text);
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
DELETE FROM teams_on_f WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM teams WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE teams_on_f SET id = 30 WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE teams SET id = 30 WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE teams_on_main SET id = 40 WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE teams SET id = 40 WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM teams_on_g WHERE id = 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM teams WHERE id = 1;
\c
SET client_min_messages = warning;
UPDATE badges_on_g SET team_id = 5 WHERE id = 100 RETURNING team_id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE badges SET team_id = 5 WHERE id = 100 RETURNING team_id;
\c
SET client_min_messages = warning;
DELETE FROM teams_on_g WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM teams WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM teams_on_g WHERE id = 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM teams WHERE id = 2;
\c
SET client_min_messages = warning;
UPDATE teams_on_g SET id = id + 100 RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE teams SET id = id + 100 RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
INSERT INTO members_on_f VALUES (60, 30, 'new') RETURNING team_id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO members VALUES (60, 30, 'new') RETURNING team_id;
\c
SET client_min_messages = warning;
INSERT INTO members_on_f VALUES (61, 3, 'old key');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO members VALUES (61, 3, 'old key');
\c
SET client_min_messages = warning;
UPDATE teams_on_f SET id = 31 WHERE id = 30 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE teams SET id = 31 WHERE id = 30 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM teams_on_main WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM teams WHERE id = 5 RETURNING id;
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
CREATE TABLE teams_on_k (id int PRIMARY KEY, name text NOT NULL);
CREATE TABLE members_on_k (id int PRIMARY KEY, team_id int REFERENCES teams_on_k ON DELETE SET NULL ON UPDATE CASCADE, name text NOT NULL);
CREATE TABLE badges_on_k (id int PRIMARY KEY, team_id int DEFAULT 1 REFERENCES teams_on_k ON DELETE SET DEFAULT ON UPDATE CASCADE, label text);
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
DELETE FROM teams_on_k WHERE id = 31 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
DELETE FROM teams WHERE id = 31 RETURNING id;
\c
SET client_min_messages = warning;
SELECT id, team_id FROM members_on_k WHERE id IN (30, 60) UNION ALL SELECT id, team_id FROM badges_on_k WHERE id = 300 \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT id, team_id FROM members WHERE id IN (30, 60) UNION ALL SELECT id, team_id FROM badges WHERE id = 300 \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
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
SELECT rowbranch.merge('g');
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
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM teams_on_f b FULL JOIN teams_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM members_on_f b FULL JOIN members_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM badges_on_f b FULL JOIN badges_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
\o /dev/null
SET session_replication_role = replica;
CREATE TEMP TABLE moved_teams AS SELECT coalesce(b.id, o.id) AS id FROM teams_on_f b FULL JOIN teams_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o);
DELETE FROM teams_on_main WHERE id IN (SELECT id FROM moved_teams);
INSERT INTO teams_on_main SELECT * FROM teams_on_f WHERE id IN (SELECT id FROM moved_teams);
DELETE FROM teams_on_f;
DELETE FROM teams_on_base_of_f;
INSERT INTO teams_on_f SELECT * FROM teams_on_main;
INSERT INTO teams_on_base_of_f SELECT * FROM teams_on_main;
CREATE TEMP TABLE moved_members AS SELECT coalesce(b.id, o.id) AS id FROM members_on_f b FULL JOIN members_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o);
DELETE FROM members_on_main WHERE id IN (SELECT id FROM moved_members);
INSERT INTO members_on_main SELECT * FROM members_on_f WHERE id IN (SELECT id FROM moved_members);
DELETE FROM members_on_f;
DELETE FROM members_on_base_of_f;
INSERT INTO members_on_f SELECT * FROM members_on_main;
INSERT INTO members_on_base_of_f SELECT * FROM members_on_main;
CREATE TEMP TABLE moved_badges AS SELECT coalesce(b.id, o.id) AS id FROM badges_on_f b FULL JOIN badges_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o);
DELETE FROM badges_on_main WHERE id IN (SELECT id FROM moved_badges);
INSERT INTO badges_on_main SELECT * FROM badges_on_f WHERE id IN (SELECT id FROM moved_badges);
DELETE FROM badges_on_f;
DELETE FROM badges_on_base_of_f;
INSERT INTO badges_on_f SELECT * FROM badges_on_main;
INSERT INTO badges_on_base_of_f SELECT * FROM badges_on_main;
\o
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('f');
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
DROP TABLE teams_on_main, members_on_main, badges_on_main, teams, members, badges, teams_on_f, members_on_f, badges_on_f, teams_on_base_of_f, members_on_base_of_f, badges_on_base_of_f, teams_on_g, members_on_g, badges_on_g, teams_on_base_of_g, members_on_base_of_g, badges_on_base_of_g, teams_on_k, members_on_k, badges_on_k, teams_on_base_of_k, members_on_base_of_k, badges_on_base_of_k;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
