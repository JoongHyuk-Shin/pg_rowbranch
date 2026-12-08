\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE clubs_on_main (id int PRIMARY KEY, zone int NOT NULL DEFAULT 1, name text NOT NULL, UNIQUE (id, zone));
CREATE TABLE players_on_main (id int PRIMARY KEY, club_id int, name text NOT NULL);
CREATE TABLE kits_on_main (id int PRIMARY KEY, club_id int DEFAULT 6, label text);
CREATE TABLE shirts_on_main (id int PRIMARY KEY, club_id int, zone int DEFAULT 1, label text);
CREATE TABLE caps_on_main (id int PRIMARY KEY, club_id int DEFAULT 6, zone int DEFAULT 1, label text);
INSERT INTO clubs_on_main SELECT k, 1, 'club' || k FROM generate_series(1, 6) k;
INSERT INTO players_on_main VALUES (10, 1, 'a'), (11, 1, 'b'), (20, 2, 'c'), (30, 3, 'd'), (40, 4, 'e'), (50, NULL, 'f');
INSERT INTO kits_on_main VALUES (100, 1, 'x'), (200, 2, 'y'), (300, 3, 'z'), (400, 4, 'w');
INSERT INTO shirts_on_main VALUES (1000, 5, 1, 's1'), (1001, 5, 1, 's2'), (1002, NULL, 1, 's3');
INSERT INTO caps_on_main VALUES (2000, 5, 1, 'c1'), (2001, 5, 1, 'c2');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE clubs (id int PRIMARY KEY, zone int NOT NULL DEFAULT 1, name text NOT NULL, UNIQUE (id, zone));
CREATE TABLE players (id int PRIMARY KEY, club_id int, name text NOT NULL);
CREATE TABLE kits (id int PRIMARY KEY, club_id int DEFAULT 6, label text);
CREATE TABLE shirts (id int PRIMARY KEY, club_id int, zone int DEFAULT 1, label text);
CREATE TABLE caps (id int PRIMARY KEY, club_id int DEFAULT 6, zone int DEFAULT 1, label text);
INSERT INTO clubs SELECT k, 1, 'club' || k FROM generate_series(1, 6) k;
INSERT INTO players VALUES (10, 1, 'a'), (11, 1, 'b'), (20, 2, 'c'), (30, 3, 'd'), (40, 4, 'e'), (50, NULL, 'f');
INSERT INTO kits VALUES (100, 1, 'x'), (200, 2, 'y'), (300, 3, 'z'), (400, 4, 'w');
INSERT INTO shirts VALUES (1000, 5, 1, 's1'), (1001, 5, 1, 's2'), (1002, NULL, 1, 's3');
INSERT INTO caps VALUES (2000, 5, 1, 'c1'), (2001, 5, 1, 'c2');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('clubs');
SELECT rowbranch.enable('players');
SELECT rowbranch.enable('kits');
SELECT rowbranch.enable('shirts');
SELECT rowbranch.enable('caps');
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.enabled;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE clubs_on_f (id int PRIMARY KEY, zone int NOT NULL DEFAULT 1, name text NOT NULL, UNIQUE (id, zone));
CREATE TABLE players_on_f (id int PRIMARY KEY, club_id int, name text NOT NULL);
CREATE TABLE kits_on_f (id int PRIMARY KEY, club_id int DEFAULT 6, label text);
CREATE TABLE shirts_on_f (id int PRIMARY KEY, club_id int, zone int DEFAULT 1, label text);
CREATE TABLE caps_on_f (id int PRIMARY KEY, club_id int DEFAULT 6, zone int DEFAULT 1, label text);
SET session_replication_role = replica;
INSERT INTO clubs_on_f SELECT * FROM clubs_on_main;
CREATE TABLE clubs_on_base_of_f AS SELECT * FROM clubs_on_main;
INSERT INTO players_on_f SELECT * FROM players_on_main;
CREATE TABLE players_on_base_of_f AS SELECT * FROM players_on_main;
INSERT INTO kits_on_f SELECT * FROM kits_on_main;
CREATE TABLE kits_on_base_of_f AS SELECT * FROM kits_on_main;
INSERT INTO shirts_on_f SELECT * FROM shirts_on_main;
CREATE TABLE shirts_on_base_of_f AS SELECT * FROM shirts_on_main;
INSERT INTO caps_on_f SELECT * FROM caps_on_main;
CREATE TABLE caps_on_base_of_f AS SELECT * FROM caps_on_main;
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
CREATE TABLE players_on_g (id int PRIMARY KEY, club_id int, name text NOT NULL);
CREATE TABLE kits_on_g (id int PRIMARY KEY, club_id int DEFAULT 6, label text);
CREATE TABLE shirts_on_g (id int PRIMARY KEY, club_id int, zone int DEFAULT 1, label text);
CREATE TABLE caps_on_g (id int PRIMARY KEY, club_id int DEFAULT 6, zone int DEFAULT 1, label text);
SET session_replication_role = replica;
INSERT INTO clubs_on_g SELECT * FROM clubs_on_main;
CREATE TABLE clubs_on_base_of_g AS SELECT * FROM clubs_on_main;
INSERT INTO players_on_g SELECT * FROM players_on_main;
CREATE TABLE players_on_base_of_g AS SELECT * FROM players_on_main;
INSERT INTO kits_on_g SELECT * FROM kits_on_main;
CREATE TABLE kits_on_base_of_g AS SELECT * FROM kits_on_main;
INSERT INTO shirts_on_g SELECT * FROM shirts_on_main;
CREATE TABLE shirts_on_base_of_g AS SELECT * FROM shirts_on_main;
INSERT INTO caps_on_g SELECT * FROM caps_on_main;
CREATE TABLE caps_on_base_of_g AS SELECT * FROM caps_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('g', 'main');
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE players_on_main ADD CONSTRAINT players_on_main_club_fk FOREIGN KEY (club_id) REFERENCES clubs_on_main ON UPDATE SET NULL ON DELETE SET NULL;
ALTER TABLE players_on_f ADD CONSTRAINT players_on_f_club_fk FOREIGN KEY (club_id) REFERENCES clubs_on_f ON UPDATE SET NULL ON DELETE SET NULL;
ALTER TABLE players_on_g ADD CONSTRAINT players_on_g_club_fk FOREIGN KEY (club_id) REFERENCES clubs_on_g ON UPDATE SET NULL ON DELETE SET NULL;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE players ADD CONSTRAINT players_club_fk FOREIGN KEY (club_id) REFERENCES clubs ON UPDATE SET NULL ON DELETE SET NULL;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE kits_on_main ADD CONSTRAINT kits_on_main_club_fk FOREIGN KEY (club_id) REFERENCES clubs_on_main ON UPDATE SET DEFAULT ON DELETE SET DEFAULT;
ALTER TABLE kits_on_f ADD CONSTRAINT kits_on_f_club_fk FOREIGN KEY (club_id) REFERENCES clubs_on_f ON UPDATE SET DEFAULT ON DELETE SET DEFAULT;
ALTER TABLE kits_on_g ADD CONSTRAINT kits_on_g_club_fk FOREIGN KEY (club_id) REFERENCES clubs_on_g ON UPDATE SET DEFAULT ON DELETE SET DEFAULT;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE kits ADD CONSTRAINT kits_club_fk FOREIGN KEY (club_id) REFERENCES clubs ON UPDATE SET DEFAULT ON DELETE SET DEFAULT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE shirts_on_main ADD CONSTRAINT shirts_on_main_club_fk FOREIGN KEY (club_id, zone) REFERENCES clubs_on_main (id, zone) ON DELETE SET NULL (club_id);
ALTER TABLE shirts_on_f ADD CONSTRAINT shirts_on_f_club_fk FOREIGN KEY (club_id, zone) REFERENCES clubs_on_f (id, zone) ON DELETE SET NULL (club_id);
ALTER TABLE shirts_on_g ADD CONSTRAINT shirts_on_g_club_fk FOREIGN KEY (club_id, zone) REFERENCES clubs_on_g (id, zone) ON DELETE SET NULL (club_id);
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE shirts ADD CONSTRAINT shirts_club_fk FOREIGN KEY (club_id, zone) REFERENCES clubs (id, zone) ON DELETE SET NULL (club_id);
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE caps_on_main ADD CONSTRAINT caps_on_main_club_fk FOREIGN KEY (club_id, zone) REFERENCES clubs_on_main (id, zone) ON DELETE SET DEFAULT (club_id);
ALTER TABLE caps_on_f ADD CONSTRAINT caps_on_f_club_fk FOREIGN KEY (club_id, zone) REFERENCES clubs_on_f (id, zone) ON DELETE SET DEFAULT (club_id);
ALTER TABLE caps_on_g ADD CONSTRAINT caps_on_g_club_fk FOREIGN KEY (club_id, zone) REFERENCES clubs_on_g (id, zone) ON DELETE SET DEFAULT (club_id);
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE caps ADD CONSTRAINT caps_club_fk FOREIGN KEY (club_id, zone) REFERENCES clubs (id, zone) ON DELETE SET DEFAULT (club_id);
\o
\c
SET client_min_messages = warning;
UPDATE clubs_on_f SET id = 30 WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE clubs SET id = 30 WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SELECT 'players', id, club_id, NULL::int FROM players_on_f UNION ALL SELECT 'kits', id, club_id, NULL FROM kits_on_f UNION ALL SELECT 'shirts', id, club_id, zone FROM shirts_on_f UNION ALL SELECT 'caps', id, club_id, zone FROM caps_on_f \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT 'players', id, club_id, NULL::int FROM players UNION ALL SELECT 'kits', id, club_id, NULL FROM kits UNION ALL SELECT 'shirts', id, club_id, zone FROM shirts UNION ALL SELECT 'caps', id, club_id, zone FROM caps \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE clubs_on_main SET id = 40 WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE clubs SET id = 40 WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM clubs_on_g WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM clubs WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
SELECT 'players', id, club_id, NULL::int FROM players_on_g UNION ALL SELECT 'kits', id, club_id, NULL FROM kits_on_g UNION ALL SELECT 'shirts', id, club_id, zone FROM shirts_on_g UNION ALL SELECT 'caps', id, club_id, zone FROM caps_on_g \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT 'players', id, club_id, NULL::int FROM players UNION ALL SELECT 'kits', id, club_id, NULL FROM kits UNION ALL SELECT 'shirts', id, club_id, zone FROM shirts UNION ALL SELECT 'caps', id, club_id, zone FROM caps \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE clubs_on_g SET id = id + 100 WHERE id IN (1, 2) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE clubs SET id = id + 100 WHERE id IN (1, 2) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
DELETE FROM clubs_on_g WHERE id = 6;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM clubs WHERE id = 6;
\c
SET client_min_messages = warning;
UPDATE clubs_on_g SET id = 60 WHERE id = 6;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE clubs SET id = 60 WHERE id = 6;
\c
SET client_min_messages = warning;
INSERT INTO players_on_f VALUES (60, 30, 'new') RETURNING club_id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO players VALUES (60, 30, 'new') RETURNING club_id;
\c
SET client_min_messages = warning;
INSERT INTO players_on_f VALUES (61, 3, 'old key');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO players VALUES (61, 3, 'old key');
\c
SET client_min_messages = warning;
UPDATE clubs_on_f SET id = 31 WHERE id = 30 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE clubs SET id = 31 WHERE id = 30 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shirts_on_f VALUES (1003, 31, 1, 'f') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shirts VALUES (1003, 31, 1, 'f') RETURNING id;
\c
SET client_min_messages = warning;
UPDATE clubs_on_f SET zone = 2 WHERE id = 31;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE clubs SET zone = 2 WHERE id = 31;
\c
SET client_min_messages = warning;
DELETE FROM clubs_on_main WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM clubs WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
SELECT 'players', id, club_id, NULL::int FROM players_on_main UNION ALL SELECT 'kits', id, club_id, NULL FROM kits_on_main UNION ALL SELECT 'shirts', id, club_id, zone FROM shirts_on_main UNION ALL SELECT 'caps', id, club_id, zone FROM caps_on_main \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SELECT 'players', id, club_id, NULL::int FROM players UNION ALL SELECT 'kits', id, club_id, NULL FROM kits UNION ALL SELECT 'shirts', id, club_id, zone FROM shirts UNION ALL SELECT 'caps', id, club_id, zone FROM caps \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM clubs_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM clubs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM players_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM players r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM kits_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM kits r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shirts_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shirts r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM caps_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM caps r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM clubs_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM clubs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM players_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM players r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM kits_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM kits r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shirts_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM shirts r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM caps_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM caps r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM clubs_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM clubs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM players_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM players r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM kits_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM kits r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shirts_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM shirts r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM caps_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM caps r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM clubs_on_f b FULL JOIN clubs_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'clubs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM players_on_f b FULL JOIN players_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'players'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM kits_on_f b FULL JOIN kits_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'kits'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM shirts_on_f b FULL JOIN shirts_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'shirts'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM caps_on_f b FULL JOIN caps_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'caps'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM clubs_on_g b FULL JOIN clubs_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'clubs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM players_on_g b FULL JOIN players_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'players'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM kits_on_g b FULL JOIN kits_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'kits'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM shirts_on_g b FULL JOIN shirts_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'shirts'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM caps_on_g b FULL JOIN caps_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'caps'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE clubs_on_k (id int PRIMARY KEY, zone int NOT NULL DEFAULT 1, name text NOT NULL, UNIQUE (id, zone));
CREATE TABLE players_on_k (id int PRIMARY KEY, club_id int, name text NOT NULL);
CREATE TABLE kits_on_k (id int PRIMARY KEY, club_id int DEFAULT 6, label text);
CREATE TABLE shirts_on_k (id int PRIMARY KEY, club_id int, zone int DEFAULT 1, label text);
CREATE TABLE caps_on_k (id int PRIMARY KEY, club_id int DEFAULT 6, zone int DEFAULT 1, label text);
ALTER TABLE players_on_k ADD CONSTRAINT players_on_k_club_fk FOREIGN KEY (club_id) REFERENCES clubs_on_k ON UPDATE SET NULL ON DELETE SET NULL;
ALTER TABLE kits_on_k ADD CONSTRAINT kits_on_k_club_fk FOREIGN KEY (club_id) REFERENCES clubs_on_k ON UPDATE SET DEFAULT ON DELETE SET DEFAULT;
ALTER TABLE shirts_on_k ADD CONSTRAINT shirts_on_k_club_fk FOREIGN KEY (club_id, zone) REFERENCES clubs_on_k (id, zone) ON DELETE SET NULL (club_id);
ALTER TABLE caps_on_k ADD CONSTRAINT caps_on_k_club_fk FOREIGN KEY (club_id, zone) REFERENCES clubs_on_k (id, zone) ON DELETE SET DEFAULT (club_id);
SET session_replication_role = replica;
INSERT INTO clubs_on_k SELECT * FROM clubs_on_f;
CREATE TABLE clubs_on_base_of_k AS SELECT * FROM clubs_on_f;
INSERT INTO players_on_k SELECT * FROM players_on_f;
CREATE TABLE players_on_base_of_k AS SELECT * FROM players_on_f;
INSERT INTO kits_on_k SELECT * FROM kits_on_f;
CREATE TABLE kits_on_base_of_k AS SELECT * FROM kits_on_f;
INSERT INTO shirts_on_k SELECT * FROM shirts_on_f;
CREATE TABLE shirts_on_base_of_k AS SELECT * FROM shirts_on_f;
INSERT INTO caps_on_k SELECT * FROM caps_on_f;
CREATE TABLE caps_on_base_of_k AS SELECT * FROM caps_on_f;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('k', 'f');
\o
\c
SET client_min_messages = warning;
UPDATE clubs_on_k SET id = id + 200 WHERE id IN (1, 2) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
UPDATE clubs SET id = id + 200 WHERE id IN (1, 2) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
DELETE FROM clubs_on_k WHERE id = 31;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
DELETE FROM clubs WHERE id = 31;
\c
SET client_min_messages = warning;
DELETE FROM shirts_on_k WHERE id = 1003 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
DELETE FROM shirts WHERE id = 1003 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM clubs_on_k WHERE id = 31 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
DELETE FROM clubs WHERE id = 31 RETURNING id;
\c
SET client_min_messages = warning;
SELECT 'players', id, club_id, NULL::int FROM players_on_k UNION ALL SELECT 'kits', id, club_id, NULL FROM kits_on_k UNION ALL SELECT 'shirts', id, club_id, zone FROM shirts_on_k UNION ALL SELECT 'caps', id, club_id, zone FROM caps_on_k \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT 'players', id, club_id, NULL::int FROM players UNION ALL SELECT 'kits', id, club_id, NULL FROM kits UNION ALL SELECT 'shirts', id, club_id, zone FROM shirts UNION ALL SELECT 'caps', id, club_id, zone FROM caps \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM clubs_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM clubs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM players_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM players r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM kits_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM kits r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shirts_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shirts r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM caps_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM caps r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM clubs_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM clubs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM players_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM players r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM kits_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM kits r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shirts_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM shirts r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM caps_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM caps r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM clubs_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM clubs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM players_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM players r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM kits_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM kits r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shirts_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM shirts r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM caps_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM caps r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM clubs_on_k r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT to_jsonb(r) FROM clubs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM players_on_k r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT to_jsonb(r) FROM players r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM kits_on_k r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT to_jsonb(r) FROM kits r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shirts_on_k r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT to_jsonb(r) FROM shirts r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM caps_on_k r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT to_jsonb(r) FROM caps r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM clubs_on_f b FULL JOIN clubs_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'clubs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM players_on_f b FULL JOIN players_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'players'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM kits_on_f b FULL JOIN kits_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'kits'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM shirts_on_f b FULL JOIN shirts_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'shirts'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM caps_on_f b FULL JOIN caps_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'caps'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM clubs_on_g b FULL JOIN clubs_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'clubs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM players_on_g b FULL JOIN players_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'players'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM kits_on_g b FULL JOIN kits_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'kits'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM shirts_on_g b FULL JOIN shirts_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'shirts'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM caps_on_g b FULL JOIN caps_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'caps'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM clubs_on_k b FULL JOIN clubs_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'clubs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM players_on_k b FULL JOIN players_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'players'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM kits_on_k b FULL JOIN kits_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'kits'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM shirts_on_k b FULL JOIN shirts_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'shirts'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM caps_on_k b FULL JOIN caps_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'caps'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE kits_on_main DROP CONSTRAINT kits_on_main_club_fk;
ALTER TABLE kits_on_f DROP CONSTRAINT kits_on_f_club_fk;
ALTER TABLE kits_on_g DROP CONSTRAINT kits_on_g_club_fk;
ALTER TABLE kits_on_k DROP CONSTRAINT kits_on_k_club_fk;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE kits DROP CONSTRAINT kits_club_fk;
\o
\c
SET client_min_messages = warning;
INSERT INTO kits_on_g VALUES (500, 999, 'no key any more') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO kits VALUES (500, 999, 'no key any more') RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE clubs_on_m (id int PRIMARY KEY, zone int NOT NULL DEFAULT 1, name text NOT NULL, UNIQUE (id, zone));
CREATE TABLE players_on_m (id int PRIMARY KEY, club_id int, name text NOT NULL);
CREATE TABLE kits_on_m (id int PRIMARY KEY, club_id int DEFAULT 6, label text);
CREATE TABLE shirts_on_m (id int PRIMARY KEY, club_id int, zone int DEFAULT 1, label text);
CREATE TABLE caps_on_m (id int PRIMARY KEY, club_id int DEFAULT 6, zone int DEFAULT 1, label text);
ALTER TABLE players_on_m ADD CONSTRAINT players_on_m_club_fk FOREIGN KEY (club_id) REFERENCES clubs_on_m ON UPDATE SET NULL ON DELETE SET NULL;
ALTER TABLE kits_on_m ADD CONSTRAINT kits_on_m_club_fk FOREIGN KEY (club_id) REFERENCES clubs_on_m ON UPDATE SET DEFAULT ON DELETE SET DEFAULT;
ALTER TABLE shirts_on_m ADD CONSTRAINT shirts_on_m_club_fk FOREIGN KEY (club_id, zone) REFERENCES clubs_on_m (id, zone) ON DELETE SET NULL (club_id);
ALTER TABLE caps_on_m ADD CONSTRAINT caps_on_m_club_fk FOREIGN KEY (club_id, zone) REFERENCES clubs_on_m (id, zone) ON DELETE SET DEFAULT (club_id);
ALTER TABLE kits_on_m DROP CONSTRAINT kits_on_m_club_fk;
SET session_replication_role = replica;
INSERT INTO clubs_on_m SELECT * FROM clubs_on_main;
CREATE TABLE clubs_on_base_of_m AS SELECT * FROM clubs_on_main;
INSERT INTO players_on_m SELECT * FROM players_on_main;
CREATE TABLE players_on_base_of_m AS SELECT * FROM players_on_main;
INSERT INTO kits_on_m SELECT * FROM kits_on_main;
CREATE TABLE kits_on_base_of_m AS SELECT * FROM kits_on_main;
INSERT INTO shirts_on_m SELECT * FROM shirts_on_main;
CREATE TABLE shirts_on_base_of_m AS SELECT * FROM shirts_on_main;
INSERT INTO caps_on_m SELECT * FROM caps_on_main;
CREATE TABLE caps_on_base_of_m AS SELECT * FROM caps_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('m', 'main');
\o
\c
SET client_min_messages = warning;
UPDATE clubs_on_m SET id = 10 WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
UPDATE clubs SET id = 10 WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM clubs_on_m WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
DELETE FROM clubs WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
SELECT 'players', id, club_id, NULL::int FROM players_on_m UNION ALL SELECT 'kits', id, club_id, NULL FROM kits_on_m UNION ALL SELECT 'shirts', id, club_id, zone FROM shirts_on_m UNION ALL SELECT 'caps', id, club_id, zone FROM caps_on_m \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SELECT 'players', id, club_id, NULL::int FROM players UNION ALL SELECT 'kits', id, club_id, NULL FROM kits UNION ALL SELECT 'shirts', id, club_id, zone FROM shirts UNION ALL SELECT 'caps', id, club_id, zone FROM caps \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM clubs_on_m b FULL JOIN clubs_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM players_on_m b FULL JOIN players_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM kits_on_m b FULL JOIN kits_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM shirts_on_m b FULL JOIN shirts_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM caps_on_m b FULL JOIN caps_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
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
CREATE TEMP TABLE moved_players AS SELECT coalesce(b.id, o.id) AS id FROM players_on_m b FULL JOIN players_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o);
DELETE FROM players_on_main WHERE id IN (SELECT id FROM moved_players);
INSERT INTO players_on_main SELECT * FROM players_on_m WHERE id IN (SELECT id FROM moved_players);
DELETE FROM players_on_m;
DELETE FROM players_on_base_of_m;
INSERT INTO players_on_m SELECT * FROM players_on_main;
INSERT INTO players_on_base_of_m SELECT * FROM players_on_main;
CREATE TEMP TABLE moved_kits AS SELECT coalesce(b.id, o.id) AS id FROM kits_on_m b FULL JOIN kits_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o);
DELETE FROM kits_on_main WHERE id IN (SELECT id FROM moved_kits);
INSERT INTO kits_on_main SELECT * FROM kits_on_m WHERE id IN (SELECT id FROM moved_kits);
DELETE FROM kits_on_m;
DELETE FROM kits_on_base_of_m;
INSERT INTO kits_on_m SELECT * FROM kits_on_main;
INSERT INTO kits_on_base_of_m SELECT * FROM kits_on_main;
CREATE TEMP TABLE moved_shirts AS SELECT coalesce(b.id, o.id) AS id FROM shirts_on_m b FULL JOIN shirts_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o);
DELETE FROM shirts_on_main WHERE id IN (SELECT id FROM moved_shirts);
INSERT INTO shirts_on_main SELECT * FROM shirts_on_m WHERE id IN (SELECT id FROM moved_shirts);
DELETE FROM shirts_on_m;
DELETE FROM shirts_on_base_of_m;
INSERT INTO shirts_on_m SELECT * FROM shirts_on_main;
INSERT INTO shirts_on_base_of_m SELECT * FROM shirts_on_main;
CREATE TEMP TABLE moved_caps AS SELECT coalesce(b.id, o.id) AS id FROM caps_on_m b FULL JOIN caps_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o);
DELETE FROM caps_on_main WHERE id IN (SELECT id FROM moved_caps);
INSERT INTO caps_on_main SELECT * FROM caps_on_m WHERE id IN (SELECT id FROM moved_caps);
DELETE FROM caps_on_m;
DELETE FROM caps_on_base_of_m;
INSERT INTO caps_on_m SELECT * FROM caps_on_main;
INSERT INTO caps_on_base_of_m SELECT * FROM caps_on_main;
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
SELECT to_jsonb(r) FROM players_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM players r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM kits_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM kits r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shirts_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shirts r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM caps_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM caps r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM clubs_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM clubs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM players_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM players r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM kits_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM kits r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shirts_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM shirts r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM caps_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM caps r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM clubs_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM clubs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM players_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM players r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM kits_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM kits r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shirts_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM shirts r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM caps_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM caps r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM clubs_on_k r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT to_jsonb(r) FROM clubs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM players_on_k r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT to_jsonb(r) FROM players r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM kits_on_k r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT to_jsonb(r) FROM kits r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shirts_on_k r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT to_jsonb(r) FROM shirts r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM caps_on_k r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT to_jsonb(r) FROM caps r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM clubs_on_m r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SELECT to_jsonb(r) FROM clubs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM players_on_m r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SELECT to_jsonb(r) FROM players r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM kits_on_m r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SELECT to_jsonb(r) FROM kits r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shirts_on_m r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SELECT to_jsonb(r) FROM shirts r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM caps_on_m r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SELECT to_jsonb(r) FROM caps r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM clubs_on_f b FULL JOIN clubs_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'clubs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM players_on_f b FULL JOIN players_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'players'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM kits_on_f b FULL JOIN kits_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'kits'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM shirts_on_f b FULL JOIN shirts_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'shirts'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM caps_on_f b FULL JOIN caps_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'caps'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM clubs_on_g b FULL JOIN clubs_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'clubs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM players_on_g b FULL JOIN players_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'players'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM kits_on_g b FULL JOIN kits_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'kits'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM shirts_on_g b FULL JOIN shirts_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'shirts'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM caps_on_g b FULL JOIN caps_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'caps'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM clubs_on_k b FULL JOIN clubs_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'clubs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM players_on_k b FULL JOIN players_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'players'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM kits_on_k b FULL JOIN kits_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'kits'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM shirts_on_k b FULL JOIN shirts_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'shirts'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM caps_on_k b FULL JOIN caps_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'caps'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM clubs_on_m b FULL JOIN clubs_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('m') WHERE tbl = 'clubs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM players_on_m b FULL JOIN players_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('m') WHERE tbl = 'players'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM kits_on_m b FULL JOIN kits_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('m') WHERE tbl = 'kits'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM shirts_on_m b FULL JOIN shirts_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('m') WHERE tbl = 'shirts'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM caps_on_m b FULL JOIN caps_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('m') WHERE tbl = 'caps'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
DROP TABLE clubs_on_main, players_on_main, kits_on_main, shirts_on_main, caps_on_main, clubs, players, kits, shirts, caps, clubs_on_f, players_on_f, kits_on_f, shirts_on_f, caps_on_f, clubs_on_base_of_f, players_on_base_of_f, kits_on_base_of_f, shirts_on_base_of_f, caps_on_base_of_f, clubs_on_g, players_on_g, kits_on_g, shirts_on_g, caps_on_g, clubs_on_base_of_g, players_on_base_of_g, kits_on_base_of_g, shirts_on_base_of_g, caps_on_base_of_g, clubs_on_k, players_on_k, kits_on_k, shirts_on_k, caps_on_k, clubs_on_base_of_k, players_on_base_of_k, kits_on_base_of_k, shirts_on_base_of_k, caps_on_base_of_k, clubs_on_m, players_on_m, kits_on_m, shirts_on_m, caps_on_m, clubs_on_base_of_m, players_on_base_of_m, kits_on_base_of_m, shirts_on_base_of_m, caps_on_base_of_m;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
