\set VERBOSITY sqlstate
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE towns (id int PRIMARY KEY, name text);
INSERT INTO towns VALUES (1, 'one'), (2, 'two');
CREATE TABLE teams (id int PRIMARY KEY, during int4range, CONSTRAINT teams_during_excl EXCLUDE USING gist (during WITH &&));
INSERT INTO teams VALUES (1, '[10,15)'), (2, '[20,25)');
CREATE TABLE members (id int PRIMARY KEY, team_id int CONSTRAINT members_team_fk REFERENCES teams, town_id int CONSTRAINT members_town_fk REFERENCES towns, nick text, CONSTRAINT members_id_pos CHECK (id > 0));
INSERT INTO members VALUES (10, 1, 1, 'a'), (20, 2, 2, 'b');
SELECT rowbranch.enable('teams');
SELECT rowbranch.enable('members');
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.enabled;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE members RENAME CONSTRAINT members_town_fk TO members_town_key;
\c
SET client_min_messages = warning;
\set VERBOSITY terse
SET rowbranch.branch = 'main';
DELETE FROM towns WHERE id = 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO members VALUES (30, 1, 9, 'c');
\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE members RENAME CONSTRAINT members_town_fk TO members_town_x;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE members ALTER CONSTRAINT members_town_key DEFERRABLE;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE members ALTER CONSTRAINT members_town_key NOT DEFERRABLE;
\c
SET client_min_messages = warning;
CREATE TABLE regions (id int PRIMARY KEY);
INSERT INTO regions VALUES (1), (2);
ALTER TABLE members ADD COLUMN region int;
ALTER TABLE members ADD CONSTRAINT members_region_fk FOREIGN KEY (region) REFERENCES regions;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE members RENAME CONSTRAINT members_region_fk TO members_region_key;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE members SET region = 2 WHERE id = 20 RETURNING region;
\c
SET client_min_messages = warning;
\set VERBOSITY terse
SET rowbranch.branch = 'main';
DELETE FROM regions WHERE id = 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE members SET region = 9 WHERE id = 20;
\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE members ALTER CONSTRAINT members_region_key DEFERRABLE INITIALLY DEFERRED;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE members ALTER CONSTRAINT members_region_key NOT DEFERRABLE;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE members DROP CONSTRAINT members_region_fk;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE members DROP CONSTRAINT members_region_key;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
DELETE FROM regions WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE members RENAME CONSTRAINT members_team_fk TO members_team_key;
ALTER TABLE members ALTER CONSTRAINT members_team_key DEFERRABLE INITIALLY DEFERRED;
\c
SET client_min_messages = warning;
\set VERBOSITY terse
SET rowbranch.branch = 'f';
BEGIN; INSERT INTO members VALUES (31, 7, 1, 'c'); SELECT 'inserted'; COMMIT;
\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN; SET CONSTRAINTS members_team_key IMMEDIATE; SELECT 'set'; SET CONSTRAINTS members_team_fk IMMEDIATE;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN; DELETE FROM teams WHERE id = 1; SELECT 'deleted'; INSERT INTO teams VALUES (1, '[10,15)'); COMMIT; SELECT count(*) FROM members WHERE team_id = 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
ALTER TABLE members ALTER CONSTRAINT members_team_key DEFERRABLE INITIALLY IMMEDIATE;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN; INSERT INTO members VALUES (32, 7, 1, 'c');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE members ALTER CONSTRAINT members_id_pos DEFERRABLE;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE members ALTER CONSTRAINT members_pkey NOT DEFERRABLE;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE teams ALTER CONSTRAINT teams_during_excl DEFERRABLE;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE members ALTER CONSTRAINT members_team_key NOT ENFORCED;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE members RENAME CONSTRAINT members_rb_seq_not_null TO members_seq_nn;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE members ALTER CONSTRAINT members_rb_dead_not_null NO INHERIT;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE members ADD CONSTRAINT members_nick_nn NOT NULL nick;
ALTER TABLE members RENAME CONSTRAINT members_nick_nn TO members_nick_required;
ALTER TABLE members ADD CONSTRAINT members_nick_nn CHECK (nick <> '');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO members VALUES (33, 1, 1, NULL);
\c
SET client_min_messages = warning;
\set VERBOSITY terse
SET rowbranch.branch = 'f';
INSERT INTO members VALUES (34, 1, 1, '');
\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE members DROP CONSTRAINT members_nick_required;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO members VALUES (35, 1, 1, NULL) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE teams RENAME CONSTRAINT teams_during_excl TO teams_no_overlap;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE teams RENAME CONSTRAINT teams_no_overlap TO towns;
\c
SET client_min_messages = warning;
SELECT rowbranch.create_branch('h') \g /dev/null
\c
SET client_min_messages = warning;
\set VERBOSITY terse
SET rowbranch.branch = 'h';
INSERT INTO teams VALUES (5, '[12,13)');
\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE members DROP CONSTRAINT members_town_key;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO members VALUES (37, 1, 9, 'c') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
INSERT INTO members VALUES (38, 1, 8, 'c') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
DELETE FROM towns WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE members DROP CONSTRAINT members_town_key;
\c
SET client_min_messages = notice;
\set VERBOSITY terse
SET rowbranch.branch = 'main';
ALTER TABLE members DROP CONSTRAINT IF EXISTS members_town_key;
\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
SELECT rowbranch.create_branch('k') \g /dev/null
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO members VALUES (39, 1, 7, 'c') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT rowbranch.merge('k') > 0; SELECT rowbranch.drop_branch('k');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT id FROM members WHERE town_id IN (7, 8, 9) ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO teams VALUES (6, '[60,65)');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
INSERT INTO teams VALUES (7, '[61,62)');
\c
SET client_min_messages = warning;
\set VERBOSITY terse
SET rowbranch.branch = 'main';
SELECT rowbranch.merge('f');
\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
DELETE FROM teams WHERE id = 7;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.drop_branch('h');
SELECT rowbranch.merge('f');
SELECT rowbranch.drop_branch('f');
ALTER TABLE members DROP CONSTRAINT members_team_key;
SELECT rowbranch.disable('teams');
\o
\c
SET client_min_messages = warning;
SELECT conname, contype FROM pg_constraint WHERE conrelid = 'teams'::regclass AND contype = 'x';
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT id FROM members WHERE id = 37;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE cities (id int PRIMARY KEY);
INSERT INTO cities VALUES (1), (2);
CREATE TABLE people (id int PRIMARY KEY, city_id int, name text);
ALTER TABLE people ADD CONSTRAINT people_city_fk FOREIGN KEY (city_id) REFERENCES cities NOT VALID;
COMMENT ON CONSTRAINT people_city_fk ON people IS 'the city';
SET session_replication_role = replica;
INSERT INTO people VALUES (1, 1, 'a'), (2, 2, 'b'), (3, 99, 'stray'), (4, 98, 'stray');
SET session_replication_role = origin;
SELECT rowbranch.enable('people');
SELECT rowbranch.disable('people');
\o
\c
SET client_min_messages = warning;
SELECT conname, convalidated, obj_description(oid, 'pg_constraint') FROM pg_constraint WHERE conrelid = 'people'::regclass AND contype = 'f';
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('people');
SELECT rowbranch.create_branch('p');
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
DELETE FROM people WHERE id = 3; UPDATE people SET city_id = 1 WHERE id = 4;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE people VALIDATE CONSTRAINT people_city_fk;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'p';
UPDATE people SET name = 'still stray' WHERE id = 3 RETURNING id; DELETE FROM people WHERE id IN (3, 4) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE people VALIDATE CONSTRAINT people_city_fk; ALTER TABLE people VALIDATE CONSTRAINT people_city_fk;
\c
SET client_min_messages = warning;
SELECT rowbranch.create_branch('q') \g /dev/null
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'p';
INSERT INTO people VALUES (5, 97, 'x');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'q';
INSERT INTO people VALUES (6, 96, 'x');
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.merge('p');
SELECT rowbranch.drop_branch('p');
SELECT rowbranch.drop_branch('q');
SELECT rowbranch.disable('people');
\o
\c
SET client_min_messages = warning;
SELECT conname, convalidated, obj_description(oid, 'pg_constraint') FROM pg_constraint WHERE conrelid = 'people'::regclass AND contype = 'f';
DROP TABLE members;
DROP TABLE teams, towns, regions, people, cities;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
