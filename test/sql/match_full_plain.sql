\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE IF NOT EXISTS towns (id int, zone int, name text, PRIMARY KEY (id, zone));
INSERT INTO towns SELECT k, 1, 't' || k FROM generate_series(1, 5) k ON CONFLICT DO NOTHING;
CREATE TABLE members_on_main (id int PRIMARY KEY, town_id int, zone int, name text NOT NULL, CONSTRAINT members_on_main_town_fk FOREIGN KEY (town_id, zone) REFERENCES towns MATCH FULL);
INSERT INTO members_on_main VALUES (10, 1, 1, 'a'), (20, 2, 1, 'b'), (30, NULL, NULL, 'c');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE IF NOT EXISTS towns (id int, zone int, name text, PRIMARY KEY (id, zone));
INSERT INTO towns SELECT k, 1, 't' || k FROM generate_series(1, 5) k ON CONFLICT DO NOTHING;
CREATE TABLE members (id int PRIMARY KEY, town_id int, zone int, name text NOT NULL, CONSTRAINT members_town_fk FOREIGN KEY (town_id, zone) REFERENCES towns MATCH FULL);
INSERT INTO members VALUES (10, 1, 1, 'a'), (20, 2, 1, 'b'), (30, NULL, NULL, 'c');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('members');
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.enabled;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE IF NOT EXISTS towns (id int, zone int, name text, PRIMARY KEY (id, zone));
INSERT INTO towns SELECT k, 1, 't' || k FROM generate_series(1, 5) k ON CONFLICT DO NOTHING;
CREATE TABLE members_on_f (id int PRIMARY KEY, town_id int, zone int, name text NOT NULL, CONSTRAINT members_on_f_town_fk FOREIGN KEY (town_id, zone) REFERENCES towns MATCH FULL);
SET session_replication_role = replica;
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
CREATE TABLE IF NOT EXISTS towns (id int, zone int, name text, PRIMARY KEY (id, zone));
INSERT INTO towns SELECT k, 1, 't' || k FROM generate_series(1, 5) k ON CONFLICT DO NOTHING;
CREATE TABLE members_on_g (id int PRIMARY KEY, town_id int, zone int, name text NOT NULL, CONSTRAINT members_on_g_town_fk FOREIGN KEY (town_id, zone) REFERENCES towns MATCH FULL);
SET session_replication_role = replica;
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
INSERT INTO members_on_f VALUES (40, 3, NULL, 'half');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO members VALUES (40, 3, NULL, 'half');
\c
SET client_min_messages = warning;
INSERT INTO members_on_f VALUES (40, NULL, NULL, 'none') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO members VALUES (40, NULL, NULL, 'none') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO members_on_f VALUES (41, 3, 1, 'full') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO members VALUES (41, 3, 1, 'full') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO members_on_f VALUES (42, 9, 1, 'orphan');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO members VALUES (42, 9, 1, 'orphan');
\c
SET client_min_messages = warning;
UPDATE members_on_g SET zone = NULL WHERE id = 10;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE members SET zone = NULL WHERE id = 10;
\c
SET client_min_messages = warning;
UPDATE members_on_g SET name = 'renamed' WHERE id = 10 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE members SET name = 'renamed' WHERE id = 10 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM members_on_g WHERE id = 20 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM members WHERE id = 20 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE members_on_main SET town_id = NULL, zone = NULL WHERE id = 20 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE members SET town_id = NULL, zone = NULL WHERE id = 20 RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE members_on_main DROP CONSTRAINT members_on_main_town_fk;
ALTER TABLE members_on_f DROP CONSTRAINT members_on_f_town_fk;
ALTER TABLE members_on_g DROP CONSTRAINT members_on_g_town_fk;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE members DROP CONSTRAINT members_town_fk;
\o
\c
SET client_min_messages = warning;
INSERT INTO members_on_main VALUES (50, 9, NULL, 'half and unknown') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO members VALUES (50, 9, NULL, 'half and unknown') RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE members_on_main ADD CONSTRAINT members_on_main_town_late FOREIGN KEY (town_id, zone) REFERENCES towns MATCH FULL;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE members ADD CONSTRAINT members_town_late FOREIGN KEY (town_id, zone) REFERENCES towns MATCH FULL;
\o
\c
SET client_min_messages = warning;
DELETE FROM members_on_main WHERE id = 50 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM members WHERE id = 50 RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE members_on_main ADD CONSTRAINT members_on_main_town_late FOREIGN KEY (town_id, zone) REFERENCES towns MATCH FULL;
ALTER TABLE members_on_f ADD CONSTRAINT members_on_f_town_late FOREIGN KEY (town_id, zone) REFERENCES towns MATCH FULL;
ALTER TABLE members_on_g ADD CONSTRAINT members_on_g_town_late FOREIGN KEY (town_id, zone) REFERENCES towns MATCH FULL;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE members ADD CONSTRAINT members_town_late FOREIGN KEY (town_id, zone) REFERENCES towns MATCH FULL;
\o
\c
SET client_min_messages = warning;
INSERT INTO members_on_f VALUES (43, 2, NULL, 'half');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO members VALUES (43, 2, NULL, 'half');
\c
SET client_min_messages = warning;
INSERT INTO members_on_f VALUES (43, 2, 1, 'full') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO members VALUES (43, 2, 1, 'full') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO members_on_f VALUES (44, 8, 1, 'orphan');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO members VALUES (44, 8, 1, 'orphan');
\c
SET client_min_messages = warning;
UPDATE members_on_g SET town_id = NULL WHERE id = 10;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE members SET town_id = NULL WHERE id = 10;
\c
SET client_min_messages = warning;
UPDATE members_on_g SET town_id = NULL, zone = NULL WHERE id = 10 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE members SET town_id = NULL, zone = NULL WHERE id = 10 RETURNING id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM members_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM members r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM members_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM members r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM members_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM members r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM members_on_f b FULL JOIN members_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'members'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM members_on_g b FULL JOIN members_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'members'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE IF NOT EXISTS towns (id int, zone int, name text, PRIMARY KEY (id, zone));
INSERT INTO towns SELECT k, 1, 't' || k FROM generate_series(1, 5) k ON CONFLICT DO NOTHING;
CREATE TABLE members_on_m (id int PRIMARY KEY, town_id int, zone int, name text NOT NULL, CONSTRAINT members_on_m_town_fk FOREIGN KEY (town_id, zone) REFERENCES towns MATCH FULL);
ALTER TABLE members_on_m DROP CONSTRAINT members_on_m_town_fk;
ALTER TABLE members_on_m ADD CONSTRAINT members_on_m_town_late FOREIGN KEY (town_id, zone) REFERENCES towns MATCH FULL;
SET session_replication_role = replica;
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
INSERT INTO members_on_m VALUES (45, 4, 7, 'unknown zone');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO members VALUES (45, 4, 7, 'unknown zone');
\c
SET client_min_messages = warning;
INSERT INTO members_on_m VALUES (45, 4, 1, 'm') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO members VALUES (45, 4, 1, 'm') RETURNING id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM members_on_m b FULL JOIN members_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
\o /dev/null
SET session_replication_role = replica;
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
SELECT to_jsonb(r) FROM members_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM members r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM members_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM members r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM members_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM members r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM members_on_m r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SELECT to_jsonb(r) FROM members r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM members_on_f b FULL JOIN members_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'members'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM members_on_g b FULL JOIN members_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'members'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM members_on_m b FULL JOIN members_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('m') WHERE tbl = 'members'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
DROP TABLE towns, members_on_main, members, members_on_f, members_on_base_of_f, members_on_g, members_on_base_of_g, members_on_m, members_on_base_of_m;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
