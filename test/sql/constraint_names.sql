\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE teams_on_main (id int PRIMARY KEY, name text NOT NULL, during int4range, CONSTRAINT teams_on_main_during_excl EXCLUDE USING gist (during WITH &&));
CREATE TABLE members_on_main (id int PRIMARY KEY, team_id int, name text NOT NULL, CONSTRAINT members_on_main_team_fk FOREIGN KEY (team_id) REFERENCES teams_on_main);
INSERT INTO teams_on_main SELECT k, 'team' || k, int4range(k * 10, k * 10 + 5) FROM generate_series(1, 5) k;
INSERT INTO members_on_main VALUES (10, 1, 'a'), (20, 2, 'b'), (30, 3, 'c');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE teams (id int PRIMARY KEY, name text NOT NULL, during int4range, CONSTRAINT teams_during_excl EXCLUDE USING gist (during WITH &&));
CREATE TABLE members (id int PRIMARY KEY, team_id int, name text NOT NULL, CONSTRAINT members_team_fk FOREIGN KEY (team_id) REFERENCES teams);
INSERT INTO teams SELECT k, 'team' || k, int4range(k * 10, k * 10 + 5) FROM generate_series(1, 5) k;
INSERT INTO members VALUES (10, 1, 'a'), (20, 2, 'b'), (30, 3, 'c');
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
CREATE TABLE teams_on_f (id int PRIMARY KEY, name text NOT NULL, during int4range, CONSTRAINT teams_on_f_during_excl EXCLUDE USING gist (during WITH &&));
CREATE TABLE members_on_f (id int PRIMARY KEY, team_id int, name text NOT NULL, CONSTRAINT members_on_f_team_fk FOREIGN KEY (team_id) REFERENCES teams_on_f);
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
CREATE TABLE teams_on_g (id int PRIMARY KEY, name text NOT NULL, during int4range, CONSTRAINT teams_on_g_during_excl EXCLUDE USING gist (during WITH &&));
CREATE TABLE members_on_g (id int PRIMARY KEY, team_id int, name text NOT NULL, CONSTRAINT members_on_g_team_fk FOREIGN KEY (team_id) REFERENCES teams_on_g);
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
ALTER TABLE members_on_main RENAME CONSTRAINT members_on_main_team_fk TO members_on_main_team_key;
ALTER TABLE members_on_f RENAME CONSTRAINT members_on_f_team_fk TO members_on_f_team_key;
ALTER TABLE members_on_g RENAME CONSTRAINT members_on_g_team_fk TO members_on_g_team_key;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE members RENAME CONSTRAINT members_team_fk TO members_team_key;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE members_on_main RENAME CONSTRAINT members_on_main_team_fk TO members_on_main_other;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE members RENAME CONSTRAINT members_team_fk TO members_other;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE members_on_main RENAME CONSTRAINT members_on_main_name_not_null TO members_on_main_name_nn;
ALTER TABLE members_on_f RENAME CONSTRAINT members_on_f_name_not_null TO members_on_f_name_nn;
ALTER TABLE members_on_g RENAME CONSTRAINT members_on_g_name_not_null TO members_on_g_name_nn;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE members RENAME CONSTRAINT members_name_not_null TO members_name_nn;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE teams_on_main RENAME CONSTRAINT teams_on_main_during_excl TO teams_on_main_no_overlap;
ALTER TABLE teams_on_f RENAME CONSTRAINT teams_on_f_during_excl TO teams_on_f_no_overlap;
ALTER TABLE teams_on_g RENAME CONSTRAINT teams_on_g_during_excl TO teams_on_g_no_overlap;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE teams RENAME CONSTRAINT teams_during_excl TO teams_no_overlap;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE teams_on_main RENAME CONSTRAINT teams_on_main_no_overlap TO members_on_main_pkey;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE teams RENAME CONSTRAINT teams_no_overlap TO members_pkey;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE members_on_main RENAME CONSTRAINT members_on_main_name_nn TO members_on_main_team_key;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE members RENAME CONSTRAINT members_name_nn TO members_team_key;
\o
\c
SET client_min_messages = warning;
INSERT INTO members_on_f VALUES (40, 99, 'orphan');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO members VALUES (40, 99, 'orphan');
\c
SET client_min_messages = warning;
INSERT INTO members_on_f VALUES (41, 4, NULL);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO members VALUES (41, 4, NULL);
\c
SET client_min_messages = warning;
INSERT INTO teams_on_g VALUES (9, 'nine', '[12,13)');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO teams VALUES (9, 'nine', '[12,13)');
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE members_on_main DROP CONSTRAINT members_on_main_team_fk;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE members DROP CONSTRAINT members_team_fk;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE members_on_main ALTER CONSTRAINT members_on_main_team_key DEFERRABLE INITIALLY DEFERRED;
ALTER TABLE members_on_f ALTER CONSTRAINT members_on_f_team_key DEFERRABLE INITIALLY DEFERRED;
ALTER TABLE members_on_g ALTER CONSTRAINT members_on_g_team_key DEFERRABLE INITIALLY DEFERRED;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE members ALTER CONSTRAINT members_team_key DEFERRABLE INITIALLY DEFERRED;
\o
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO members_on_main VALUES (50, 50, 'early'); INSERT INTO teams_on_main VALUES (50, 'late', NULL); COMMIT; SELECT count(*) FROM members_on_main WHERE id = 50;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO members VALUES (50, 50, 'early'); INSERT INTO teams VALUES (50, 'late', NULL); COMMIT; SELECT count(*) FROM members WHERE id = 50;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO members_on_main VALUES (51, 51, 'orphan'); COMMIT;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO members VALUES (51, 51, 'orphan'); COMMIT;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS members_on_main_team_key IMMEDIATE; INSERT INTO members_on_main VALUES (52, 52, 'orphan');
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS members_team_key IMMEDIATE; INSERT INTO members VALUES (52, 52, 'orphan');
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO members_on_f VALUES (60, 60, 'early'); INSERT INTO teams_on_f VALUES (60, 'late', NULL); COMMIT; SELECT count(*) FROM members_on_f WHERE id = 60;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN; INSERT INTO members VALUES (60, 60, 'early'); INSERT INTO teams VALUES (60, 'late', NULL); COMMIT; SELECT count(*) FROM members WHERE id = 60;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO members_on_f VALUES (61, 61, 'orphan'); COMMIT;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN; INSERT INTO members VALUES (61, 61, 'orphan'); COMMIT;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS members_on_f_team_key IMMEDIATE; INSERT INTO members_on_f VALUES (62, 62, 'orphan');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN; SET CONSTRAINTS members_team_key IMMEDIATE; INSERT INTO members VALUES (62, 62, 'orphan');
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO members_on_g VALUES (70, 70, 'early'); INSERT INTO teams_on_g VALUES (70, 'late', NULL); COMMIT; SELECT count(*) FROM members_on_g WHERE id = 70;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
BEGIN; INSERT INTO members VALUES (70, 70, 'early'); INSERT INTO teams VALUES (70, 'late', NULL); COMMIT; SELECT count(*) FROM members WHERE id = 70;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO members_on_g VALUES (71, 71, 'orphan'); COMMIT;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
BEGIN; INSERT INTO members VALUES (71, 71, 'orphan'); COMMIT;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS members_on_g_team_key IMMEDIATE; INSERT INTO members_on_g VALUES (72, 72, 'orphan');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
BEGIN; SET CONSTRAINTS members_team_key IMMEDIATE; INSERT INTO members VALUES (72, 72, 'orphan');
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE members_on_main ALTER CONSTRAINT members_on_main_team_key NOT DEFERRABLE;
ALTER TABLE members_on_f ALTER CONSTRAINT members_on_f_team_key NOT DEFERRABLE;
ALTER TABLE members_on_g ALTER CONSTRAINT members_on_g_team_key NOT DEFERRABLE;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE members ALTER CONSTRAINT members_team_key NOT DEFERRABLE;
\o
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO members_on_f VALUES (80, 80, 'early');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN; INSERT INTO members VALUES (80, 80, 'early');
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE members_on_main ALTER CONSTRAINT members_on_main_team_key DEFERRABLE;
ALTER TABLE members_on_f ALTER CONSTRAINT members_on_f_team_key DEFERRABLE;
ALTER TABLE members_on_g ALTER CONSTRAINT members_on_g_team_key DEFERRABLE;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE members ALTER CONSTRAINT members_team_key DEFERRABLE;
\o
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS ALL DEFERRED; INSERT INTO members_on_g VALUES (81, 81, 'early'); INSERT INTO teams_on_g VALUES (81, 'late', NULL); COMMIT; SELECT count(*) FROM members_on_g WHERE id = 81;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
BEGIN; SET CONSTRAINTS ALL DEFERRED; INSERT INTO members VALUES (81, 81, 'early'); INSERT INTO teams VALUES (81, 'late', NULL); COMMIT; SELECT count(*) FROM members WHERE id = 81;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE members_on_main ALTER CONSTRAINT members_on_main_nope DEFERRABLE;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE members ALTER CONSTRAINT members_nope DEFERRABLE;
\o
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
BEGIN;
ALTER TABLE members_on_main DROP CONSTRAINT members_on_main_name_nn;
ALTER TABLE members_on_f DROP CONSTRAINT members_on_f_name_nn;
ALTER TABLE members_on_g DROP CONSTRAINT members_on_g_name_nn;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE members DROP CONSTRAINT members_name_nn;
\o
\c
SET client_min_messages = warning;
INSERT INTO members_on_g VALUES (90, 1, NULL) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO members VALUES (90, 1, NULL) RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE teams_on_main DROP CONSTRAINT teams_on_main_no_overlap;
ALTER TABLE teams_on_f DROP CONSTRAINT teams_on_f_no_overlap;
ALTER TABLE teams_on_g DROP CONSTRAINT teams_on_g_no_overlap;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE teams DROP CONSTRAINT teams_no_overlap;
\o
\c
SET client_min_messages = warning;
INSERT INTO teams_on_g VALUES (9, 'nine', '[12,13)') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO teams VALUES (9, 'nine', '[12,13)') RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE members_on_main DROP CONSTRAINT members_on_main_team_key;
ALTER TABLE members_on_f DROP CONSTRAINT members_on_f_team_key;
ALTER TABLE members_on_g DROP CONSTRAINT members_on_g_team_key;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE members DROP CONSTRAINT members_team_key;
\o
\c
SET client_min_messages = warning;
INSERT INTO members_on_f VALUES (40, 99, 'orphan') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO members VALUES (40, 99, 'orphan') RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE teams_on_m (id int PRIMARY KEY, name text NOT NULL, during int4range, CONSTRAINT teams_on_m_during_excl EXCLUDE USING gist (during WITH &&));
CREATE TABLE members_on_m (id int PRIMARY KEY, team_id int, name text NOT NULL, CONSTRAINT members_on_m_team_fk FOREIGN KEY (team_id) REFERENCES teams_on_m);
ALTER TABLE members_on_m RENAME CONSTRAINT members_on_m_team_fk TO members_on_m_team_key;
ALTER TABLE members_on_m RENAME CONSTRAINT members_on_m_name_not_null TO members_on_m_name_nn;
ALTER TABLE teams_on_m RENAME CONSTRAINT teams_on_m_during_excl TO teams_on_m_no_overlap;
ALTER TABLE members_on_m ALTER CONSTRAINT members_on_m_team_key DEFERRABLE INITIALLY DEFERRED;
ALTER TABLE members_on_m ALTER CONSTRAINT members_on_m_team_key NOT DEFERRABLE;
ALTER TABLE members_on_m ALTER CONSTRAINT members_on_m_team_key DEFERRABLE;
ALTER TABLE members_on_m DROP CONSTRAINT members_on_m_name_nn;
ALTER TABLE teams_on_m DROP CONSTRAINT teams_on_m_no_overlap;
ALTER TABLE members_on_m DROP CONSTRAINT members_on_m_team_key;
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
INSERT INTO members_on_m VALUES (95, 98, 'm') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO members VALUES (95, 98, 'm') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO teams_on_m VALUES (96, 'm', '[10,12)') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO teams VALUES (96, 'm', '[10,12)') RETURNING id;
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
