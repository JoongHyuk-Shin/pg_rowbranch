\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
DO $$ BEGIN CREATE ROLE keeper; EXCEPTION WHEN duplicate_object THEN NULL; END $$;
CREATE TABLE teams_on_main (id int PRIMARY KEY, name text, during int4range);
CREATE TABLE members_on_main (id int PRIMARY KEY, team_id int, name text, qty int);
INSERT INTO teams_on_main SELECT k, 'team' || k, int4range(k * 10, k * 10 + 5) FROM generate_series(1, 5) k;
INSERT INTO members_on_main VALUES (10, 1, 'a', 1), (20, 2, 'b', 2), (30, 3, 'c', 3);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
DO $$ BEGIN CREATE ROLE keeper; EXCEPTION WHEN duplicate_object THEN NULL; END $$;
CREATE TABLE teams (id int PRIMARY KEY, name text, during int4range);
CREATE TABLE members (id int PRIMARY KEY, team_id int, name text, qty int);
INSERT INTO teams SELECT k, 'team' || k, int4range(k * 10, k * 10 + 5) FROM generate_series(1, 5) k;
INSERT INTO members VALUES (10, 1, 'a', 1), (20, 2, 'b', 2), (30, 3, 'c', 3);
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
DO $$ BEGIN CREATE ROLE keeper; EXCEPTION WHEN duplicate_object THEN NULL; END $$;
CREATE TABLE teams_on_f (id int PRIMARY KEY, name text, during int4range);
CREATE TABLE members_on_f (id int PRIMARY KEY, team_id int, name text, qty int);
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
DO $$ BEGIN CREATE ROLE keeper; EXCEPTION WHEN duplicate_object THEN NULL; END $$;
CREATE TABLE teams_on_g (id int PRIMARY KEY, name text, during int4range);
CREATE TABLE members_on_g (id int PRIMARY KEY, team_id int, name text, qty int);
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
\o /dev/null
BEGIN;
ALTER TABLE members_on_main ALTER COLUMN name SET DEFAULT 'anon', ADD CONSTRAINT members_on_main_team_fk FOREIGN KEY (team_id) REFERENCES teams_on_main ON DELETE CASCADE;
ALTER TABLE members_on_f ALTER COLUMN name SET DEFAULT 'anon', ADD CONSTRAINT members_on_f_team_fk FOREIGN KEY (team_id) REFERENCES teams_on_f ON DELETE CASCADE;
ALTER TABLE members_on_g ALTER COLUMN name SET DEFAULT 'anon', ADD CONSTRAINT members_on_g_team_fk FOREIGN KEY (team_id) REFERENCES teams_on_g ON DELETE CASCADE;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE members ALTER COLUMN name SET DEFAULT 'anon', ADD CONSTRAINT members_team_fk FOREIGN KEY (team_id) REFERENCES teams ON DELETE CASCADE;
\o
\c
SET client_min_messages = warning;
INSERT INTO members_on_f (id, team_id, qty) VALUES (40, 99, 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO members (id, team_id, qty) VALUES (40, 99, 1);
\c
SET client_min_messages = warning;
INSERT INTO members_on_f (id, team_id, qty) VALUES (40, 4, 1) RETURNING name;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO members (id, team_id, qty) VALUES (40, 4, 1) RETURNING name;
\c
SET client_min_messages = warning;
DELETE FROM teams_on_g WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM teams WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE members_on_main ADD CONSTRAINT members_on_main_qty_pos CHECK (qty > 0) NOT VALID, ALTER COLUMN qty SET DEFAULT 5;
ALTER TABLE members_on_f ADD CONSTRAINT members_on_f_qty_pos CHECK (qty > 0) NOT VALID, ALTER COLUMN qty SET DEFAULT 5;
ALTER TABLE members_on_g ADD CONSTRAINT members_on_g_qty_pos CHECK (qty > 0) NOT VALID, ALTER COLUMN qty SET DEFAULT 5;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE members ADD CONSTRAINT members_qty_pos CHECK (qty > 0) NOT VALID, ALTER COLUMN qty SET DEFAULT 5;
\o
\c
SET client_min_messages = warning;
INSERT INTO members_on_g (id, team_id) VALUES (41, 1) RETURNING qty;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO members (id, team_id) VALUES (41, 1) RETURNING qty;
\c
SET client_min_messages = warning;
INSERT INTO members_on_g VALUES (42, 1, 'zero', 0);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO members VALUES (42, 1, 'zero', 0);
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE members_on_main VALIDATE CONSTRAINT members_on_main_qty_pos, ALTER COLUMN name SET NOT NULL;
ALTER TABLE members_on_f VALIDATE CONSTRAINT members_on_f_qty_pos, ALTER COLUMN name SET NOT NULL;
ALTER TABLE members_on_g VALIDATE CONSTRAINT members_on_g_qty_pos, ALTER COLUMN name SET NOT NULL;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE members VALIDATE CONSTRAINT members_qty_pos, ALTER COLUMN name SET NOT NULL;
\o
\c
SET client_min_messages = warning;
INSERT INTO members_on_main VALUES (43, 1, NULL, 1);
\c
SET client_min_messages = warning;
INSERT INTO members VALUES (43, 1, NULL, 1);
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE teams_on_main ADD CONSTRAINT teams_on_main_no_overlap EXCLUDE USING gist (during WITH &&), ALTER COLUMN name SET DEFAULT 'team';
ALTER TABLE teams_on_f ADD CONSTRAINT teams_on_f_no_overlap EXCLUDE USING gist (during WITH &&), ALTER COLUMN name SET DEFAULT 'team';
ALTER TABLE teams_on_g ADD CONSTRAINT teams_on_g_no_overlap EXCLUDE USING gist (during WITH &&), ALTER COLUMN name SET DEFAULT 'team';
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE teams ADD CONSTRAINT teams_no_overlap EXCLUDE USING gist (during WITH &&), ALTER COLUMN name SET DEFAULT 'team';
\o
\c
SET client_min_messages = warning;
INSERT INTO teams_on_main (id, during) VALUES (9, '[12,13)');
\c
SET client_min_messages = warning;
INSERT INTO teams (id, during) VALUES (9, '[12,13)');
\c
SET client_min_messages = warning;
INSERT INTO teams_on_main (id, during) VALUES (9, '[100,101)') RETURNING name;
\c
SET client_min_messages = warning;
INSERT INTO teams (id, during) VALUES (9, '[100,101)') RETURNING name;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE members_on_main DISABLE TRIGGER USER, ALTER COLUMN qty SET DEFAULT 6;
ALTER TABLE members_on_f DISABLE TRIGGER USER, ALTER COLUMN qty SET DEFAULT 6;
ALTER TABLE members_on_g DISABLE TRIGGER USER, ALTER COLUMN qty SET DEFAULT 6;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE members DISABLE TRIGGER USER, ALTER COLUMN qty SET DEFAULT 6;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE members_on_main ENABLE TRIGGER USER, ALTER COLUMN qty SET DEFAULT 7;
ALTER TABLE members_on_f ENABLE TRIGGER USER, ALTER COLUMN qty SET DEFAULT 7;
ALTER TABLE members_on_g ENABLE TRIGGER USER, ALTER COLUMN qty SET DEFAULT 7;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE members ENABLE TRIGGER USER, ALTER COLUMN qty SET DEFAULT 7;
\o
\c
SET client_min_messages = warning;
INSERT INTO members_on_f (id, team_id) VALUES (44, 1) RETURNING qty;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO members (id, team_id) VALUES (44, 1) RETURNING qty;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE members_on_main OWNER TO keeper, ALTER COLUMN qty SET DEFAULT 8;
ALTER TABLE members_on_f OWNER TO keeper, ALTER COLUMN qty SET DEFAULT 8;
ALTER TABLE members_on_g OWNER TO keeper, ALTER COLUMN qty SET DEFAULT 8;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE members OWNER TO keeper, ALTER COLUMN qty SET DEFAULT 8;
\o
\c
SET client_min_messages = warning;
SET ROLE keeper; INSERT INTO members_on_f (id, team_id) VALUES (45, NULL) RETURNING qty;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE keeper; INSERT INTO members (id, team_id) VALUES (45, NULL) RETURNING qty;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE members_on_main DROP CONSTRAINT members_on_main_team_fk, ADD CONSTRAINT members_on_main_team_ref FOREIGN KEY (team_id) REFERENCES teams_on_main, ALTER COLUMN name DROP NOT NULL;
ALTER TABLE members_on_f DROP CONSTRAINT members_on_f_team_fk, ADD CONSTRAINT members_on_f_team_ref FOREIGN KEY (team_id) REFERENCES teams_on_f, ALTER COLUMN name DROP NOT NULL;
ALTER TABLE members_on_g DROP CONSTRAINT members_on_g_team_fk, ADD CONSTRAINT members_on_g_team_ref FOREIGN KEY (team_id) REFERENCES teams_on_g, ALTER COLUMN name DROP NOT NULL;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE members DROP CONSTRAINT members_team_fk, ADD CONSTRAINT members_team_ref FOREIGN KEY (team_id) REFERENCES teams, ALTER COLUMN name DROP NOT NULL;
\o
\c
SET client_min_messages = warning;
DELETE FROM teams_on_f WHERE id = 4;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM teams WHERE id = 4;
\c
SET client_min_messages = warning;
INSERT INTO members_on_f VALUES (46, 1, NULL, 1) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO members VALUES (46, 1, NULL, 1) RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE members_on_main DROP CONSTRAINT members_on_main_qty_pos, DROP CONSTRAINT members_on_main_team_ref, ALTER COLUMN qty DROP DEFAULT;
ALTER TABLE members_on_f DROP CONSTRAINT members_on_f_qty_pos, DROP CONSTRAINT members_on_f_team_ref, ALTER COLUMN qty DROP DEFAULT;
ALTER TABLE members_on_g DROP CONSTRAINT members_on_g_qty_pos, DROP CONSTRAINT members_on_g_team_ref, ALTER COLUMN qty DROP DEFAULT;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE members DROP CONSTRAINT members_qty_pos, DROP CONSTRAINT members_team_ref, ALTER COLUMN qty DROP DEFAULT;
\o
\c
SET client_min_messages = warning;
INSERT INTO members_on_g (id, team_id) VALUES (47, 99) RETURNING qty;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO members (id, team_id) VALUES (47, 99) RETURNING qty;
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
DO $$ BEGIN CREATE ROLE keeper; EXCEPTION WHEN duplicate_object THEN NULL; END $$;
CREATE TABLE teams_on_m (id int PRIMARY KEY, name text, during int4range);
CREATE TABLE members_on_m (id int PRIMARY KEY, team_id int, name text, qty int);
ALTER TABLE members_on_m ALTER COLUMN name SET DEFAULT 'anon', ADD CONSTRAINT members_on_m_team_fk FOREIGN KEY (team_id) REFERENCES teams_on_m ON DELETE CASCADE;
ALTER TABLE members_on_m ADD CONSTRAINT members_on_m_qty_pos CHECK (qty > 0) NOT VALID, ALTER COLUMN qty SET DEFAULT 5;
ALTER TABLE members_on_m VALIDATE CONSTRAINT members_on_m_qty_pos, ALTER COLUMN name SET NOT NULL;
ALTER TABLE teams_on_m ADD CONSTRAINT teams_on_m_no_overlap EXCLUDE USING gist (during WITH &&), ALTER COLUMN name SET DEFAULT 'team';
ALTER TABLE members_on_m DISABLE TRIGGER USER, ALTER COLUMN qty SET DEFAULT 6;
ALTER TABLE members_on_m ENABLE TRIGGER USER, ALTER COLUMN qty SET DEFAULT 7;
ALTER TABLE members_on_m OWNER TO keeper, ALTER COLUMN qty SET DEFAULT 8;
ALTER TABLE members_on_m DROP CONSTRAINT members_on_m_team_fk, ADD CONSTRAINT members_on_m_team_ref FOREIGN KEY (team_id) REFERENCES teams_on_m, ALTER COLUMN name DROP NOT NULL;
ALTER TABLE members_on_m DROP CONSTRAINT members_on_m_qty_pos, DROP CONSTRAINT members_on_m_team_ref, ALTER COLUMN qty DROP DEFAULT;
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
INSERT INTO members_on_m VALUES (48, 98, 'm', 0) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO members VALUES (48, 98, 'm', 0) RETURNING id;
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
DROP TABLE teams_on_main, members_on_main, teams, members, teams_on_f, members_on_f, teams_on_base_of_f, members_on_base_of_f, teams_on_g, members_on_g, teams_on_base_of_g, members_on_base_of_g, teams_on_m, members_on_m, teams_on_base_of_m, members_on_base_of_m;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP OWNED BY keeper;
DROP ROLE keeper;
