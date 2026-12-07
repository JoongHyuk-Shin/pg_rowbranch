\set VERBOSITY sqlstate
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE teams (id int PRIMARY KEY, zone int NOT NULL DEFAULT 1, UNIQUE (id, zone));
CREATE TABLE members (id int PRIMARY KEY, team_id int REFERENCES teams ON UPDATE SET NULL ON DELETE SET NULL);
CREATE TABLE badges (id int PRIMARY KEY, team_id int DEFAULT 9 REFERENCES teams ON UPDATE SET DEFAULT);
CREATE TABLE cards (id int PRIMARY KEY, team_id int, zone int, FOREIGN KEY (team_id, zone) REFERENCES teams (id, zone) ON DELETE SET NULL (team_id));
INSERT INTO teams (id) VALUES (1), (2), (3), (4), (9);
INSERT INTO members VALUES (10, 1), (20, 2);
INSERT INTO badges VALUES (100, 1), (300, 3);
INSERT INTO cards VALUES (1000, 2, 1), (1001, 4, 1);
CREATE TABLE seen (what text);
CREATE FUNCTION note() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO seen VALUES (TG_ARGV[0]); RETURN NULL; END $$;
CREATE TRIGGER cards_team AFTER UPDATE OF team_id ON cards FOR EACH ROW EXECUTE FUNCTION note('team_id');
CREATE TRIGGER cards_zone AFTER UPDATE OF zone ON cards FOR EACH ROW EXECUTE FUNCTION note('zone');
\c
SET client_min_messages = warning;
SELECT rowbranch.enable(t) FROM unnest(ARRAY['teams', 'members', 'badges', 'cards']) t;
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.enabled;
\o /dev/null
SELECT rowbranch.create_branch('f');
SELECT rowbranch.create_branch('g');
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE teams SET id = 11 WHERE id = 1;
SELECT string_agg(t || id || ':' || coalesce(a::text, 'null') || coalesce('/' || b, ''), ' ' ORDER BY t, id) FROM (
  SELECT 'm' t, id, team_id a, NULL::int b FROM members UNION ALL SELECT 'b', id, team_id, NULL FROM badges
  UNION ALL SELECT 'c', id, team_id, zone FROM cards) r;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM teams WHERE id = 2;
SELECT string_agg(t || id || ':' || coalesce(a::text, 'null') || coalesce('/' || b, ''), ' ' ORDER BY t, id) FROM (
  SELECT 'm' t, id, team_id a, NULL::int b FROM members UNION ALL SELECT 'b', id, team_id, NULL FROM badges
  UNION ALL SELECT 'c', id, team_id, zone FROM cards) r;
\c
SET client_min_messages = warning;
SELECT string_agg(what, ' ') FROM seen;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT string_agg(t || id || ':' || coalesce(a::text, 'null') || coalesce('/' || b, ''), ' ' ORDER BY t, id) FROM (
  SELECT 'm' t, id, team_id a, NULL::int b FROM members UNION ALL SELECT 'b', id, team_id, NULL FROM badges
  UNION ALL SELECT 'c', id, team_id, zone FROM cards) r;
\c
SET client_min_messages = warning;
SELECT string_agg(tbl::text || (pk ->> 'id') || op, ' ' ORDER BY tbl::text, pk ->> 'id') FROM rowbranch.diff('f') WHERE tbl <> 'teams'::regclass;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE teams SET id = 99 WHERE id = 9;
UPDATE teams SET id = 33 WHERE id = 3;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT string_agg(id::text, ' ' ORDER BY id) FROM teams;
SELECT team_id FROM badges WHERE id = 300;
\c
SET client_min_messages = warning;
INSERT INTO members VALUES (12, 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT rowbranch.merge('f');
\c
SET client_min_messages = warning;
DELETE FROM members WHERE id = 12;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT rowbranch.merge('f');
SELECT string_agg(t || id || ':' || coalesce(a::text, 'null') || coalesce('/' || b, ''), ' ' ORDER BY t, id) FROM (
  SELECT 'm' t, id, team_id a, NULL::int b FROM members UNION ALL SELECT 'b', id, team_id, NULL FROM badges
  UNION ALL SELECT 'c', id, team_id, zone FROM cards) r;
\c
SET client_min_messages = warning;
INSERT INTO teams (id) VALUES (8);
INSERT INTO badges VALUES (900, 9);
SELECT rowbranch.create_branch('s') \g /dev/null
\c
SET client_min_messages = warning;
SET rowbranch.branch = 's';
UPDATE teams SET id = CASE id WHEN 9 THEN 90 ELSE 9 END WHERE id IN (8, 9);
SELECT string_agg(id || ':' || team_id, ' ' ORDER BY id) FROM badges;
\c
SET client_min_messages = warning;
DROP TABLE cards, badges, members, teams;
DROP TABLE seen;
DROP FUNCTION note();
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
