\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_rewritten_kinds;
CREATE DATABASE rb_rewritten_kinds;
\c rb_rewritten_kinds :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE seen (what text);
CREATE FUNCTION note() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO seen VALUES (TG_NAME || ' ' || TG_OP || ' ' || pg_trigger_depth() || ' ' || (SELECT count(*) FROM seen)); IF TG_LEVEL = 'ROW' AND TG_OP = 'DELETE' THEN RETURN OLD; END IF; RETURN NEW; END $$;
CREATE FUNCTION refuse() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'refused'; END $$;
CREATE TABLE teams (id int PRIMARY KEY, name text NOT NULL) \;
CREATE TABLE members (id int PRIMARY KEY, team_id int REFERENCES teams (id), val text NOT NULL) \;
CREATE TABLE sized (id int PRIMARY KEY, val text NOT NULL, len int GENERATED ALWAYS AS (length(val)) STORED) \;
CREATE TABLE counted (id int PRIMARY KEY, val text NOT NULL) \;
CREATE TRIGGER noted_before BEFORE UPDATE OR DELETE ON counted FOR EACH STATEMENT EXECUTE FUNCTION note() \;
CREATE TRIGGER noted_after AFTER UPDATE OR DELETE ON counted FOR EACH STATEMENT EXECUTE FUNCTION note() \;
CREATE TRIGGER row_before BEFORE UPDATE OR DELETE ON counted FOR EACH ROW EXECUTE FUNCTION note() \;
CREATE TRIGGER row_after AFTER UPDATE OR DELETE ON counted FOR EACH ROW EXECUTE FUNCTION note() \;
CREATE TABLE strict (id int PRIMARY KEY, team_id int REFERENCES teams (id)) \;
CREATE TRIGGER refused AFTER UPDATE ON strict FOR EACH ROW EXECUTE FUNCTION refuse() \;
INSERT INTO strict VALUES (1, NULL) \;
INSERT INTO teams VALUES (1, 't1'), (2, 't2'), (3, 't3'), (4, 't4') \;
INSERT INTO members VALUES (1, 1, 'v1'), (2, 1, 'v2'), (3, 2, 'v3') \;
INSERT INTO sized SELECT k, 'v' || k FROM generate_series(1, 4) k \;
INSERT INTO counted SELECT k, 'v' || k FROM generate_series(1, 4) k;
CREATE TABLE teams_p (id int PRIMARY KEY, name text NOT NULL) \;
CREATE TABLE members_p (id int PRIMARY KEY, team_id int REFERENCES teams_p (id), val text NOT NULL) \;
CREATE TABLE sized_p (id int PRIMARY KEY, val text NOT NULL, len int GENERATED ALWAYS AS (length(val)) STORED) \;
CREATE TABLE counted_p (id int PRIMARY KEY, val text NOT NULL) \;
CREATE TRIGGER noted_before BEFORE UPDATE OR DELETE ON counted_p FOR EACH STATEMENT EXECUTE FUNCTION note() \;
CREATE TRIGGER noted_after AFTER UPDATE OR DELETE ON counted_p FOR EACH STATEMENT EXECUTE FUNCTION note() \;
CREATE TRIGGER row_before BEFORE UPDATE OR DELETE ON counted_p FOR EACH ROW EXECUTE FUNCTION note() \;
CREATE TRIGGER row_after AFTER UPDATE OR DELETE ON counted_p FOR EACH ROW EXECUTE FUNCTION note() \;
CREATE TABLE strict_p (id int PRIMARY KEY, team_id int REFERENCES teams_p (id)) \;
CREATE TRIGGER refused AFTER UPDATE ON strict_p FOR EACH ROW EXECUTE FUNCTION refuse() \;
INSERT INTO strict_p VALUES (1, NULL) \;
INSERT INTO teams_p VALUES (1, 't1'), (2, 't2'), (3, 't3'), (4, 't4') \;
INSERT INTO members_p VALUES (1, 1, 'v1'), (2, 1, 'v2'), (3, 2, 'v3') \;
INSERT INTO sized_p SELECT k, 'v' || k FROM generate_series(1, 4) k \;
INSERT INTO counted_p SELECT k, 'v' || k FROM generate_series(1, 4) k;
CREATE TABLE loose (id int PRIMARY KEY, team_id int) \; INSERT INTO loose VALUES (1, 99);
ALTER TABLE loose ADD FOREIGN KEY (team_id) REFERENCES teams NOT VALID;
SELECT rowbranch.enable(t) FROM unnest(ARRAY['teams', 'members', 'sized', 'counted', 'strict', 'loose']::regclass[]) t;
SELECT rowbranch.create_branch('f');
CREATE FUNCTION plan_of(query text) RETURNS SETOF text LANGUAGE plpgsql AS $$ DECLARE line text; BEGIN FOR line IN EXECUTE 'EXPLAIN (COSTS OFF) ' || query LOOP RETURN NEXT regexp_replace(line, '_[0-9]{4,}', '_N', 'g'); END LOOP; END $$;
\o
\c
SET rowbranch.branch = 'f';
SELECT plan_of($q$UPDATE teams SET name = name || '!' WHERE id = 1$q$) AS "QUERY PLAN";
\c
SET rowbranch.branch = 'f';
SELECT plan_of($q$DELETE FROM teams WHERE id = 4$q$) AS "QUERY PLAN";
\c
SET rowbranch.branch = 'f';
SELECT plan_of($q$UPDATE members SET val = val || '!' WHERE id = 1$q$) AS "QUERY PLAN";
\c
SET rowbranch.branch = 'f';
SELECT plan_of($q$DELETE FROM members WHERE id = 1$q$) AS "QUERY PLAN";
\c
SET rowbranch.branch = 'f';
SELECT plan_of($q$UPDATE sized SET val = val || '!' WHERE id = 1$q$) AS "QUERY PLAN";
\c
SET rowbranch.branch = 'f';
SELECT plan_of($q$DELETE FROM sized WHERE id = 1$q$) AS "QUERY PLAN";
\c
SET rowbranch.branch = 'f';
SELECT plan_of($q$UPDATE counted SET val = val || '!' WHERE id = 1$q$) AS "QUERY PLAN";
\c
SET rowbranch.branch = 'f';
SELECT plan_of($q$DELETE FROM counted WHERE id = 1$q$) AS "QUERY PLAN";
\c
SET rowbranch.branch = 'f';
SELECT plan_of($q$UPDATE members SET team_id = 2 WHERE id = 1$q$) AS "QUERY PLAN";
\c
SET rowbranch.branch = 'f';
SELECT plan_of($q$UPDATE teams SET id = 5 WHERE id = 4$q$) AS "QUERY PLAN";
\c
SET rowbranch.branch = 'f';
DELETE FROM teams WHERE id = 1;
\c
SET rowbranch.branch = 'main';
DELETE FROM teams_p WHERE id = 1;
\c
SET rowbranch.branch = 'main';
DELETE FROM teams WHERE id = 1;
\c
SET rowbranch.branch = 'main';
DELETE FROM teams_p WHERE id = 1;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE members SET team_id = 3 WHERE id = 3;
\o
\c
SET rowbranch.branch = 'f';
DELETE FROM teams WHERE id = 3;
\c
SET rowbranch.branch = 'main';
DELETE FROM teams WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
DELETE FROM members WHERE team_id = 2;
\o
\c
SET rowbranch.branch = 'f';
DELETE FROM teams WHERE id = 2 RETURNING id;
\c
SET rowbranch.branch = 'f';
UPDATE teams SET name = 'one' WHERE id = 1 RETURNING name;
\c
SET rowbranch.branch = 'f';
UPDATE sized SET val = 'longer' WHERE id = 2 RETURNING len;
\c
SET rowbranch.branch = 'f';
UPDATE sized SET val = val || '+' WHERE id = 2 RETURNING val, len;
\c
SET rowbranch.branch = 'f';
SELECT len FROM sized WHERE id = 2;
\c
SELECT len FROM sized WHERE id = 2;
\c
SET rowbranch.branch = 'f';
SELECT plan_of($q$UPDATE sized SET val = 'abcd', len = DEFAULT WHERE id = 3$q$) AS "QUERY PLAN";
\c
SET rowbranch.branch = 'f';
UPDATE sized SET val = 'abcd', len = DEFAULT WHERE id = 3 RETURNING *;
\c
UPDATE sized_p SET val = 'abcd', len = DEFAULT WHERE id = 3 RETURNING *;
\c
SET rowbranch.branch = 'main';
SELECT plan_of($q$UPDATE sized SET val = 'abcd', len = DEFAULT WHERE id = 3$q$) AS "QUERY PLAN";
\c
SET rowbranch.branch = 'main';
UPDATE sized SET val = 'abcd', len = DEFAULT WHERE id = 3 RETURNING *;
\c
UPDATE sized_p SET val = 'abcd', len = DEFAULT WHERE id = 3 RETURNING *;
\c
SET client_min_messages = warning;
\o /dev/null
WITH gone AS (DELETE FROM seen RETURNING what) SELECT string_agg(what, ',' ORDER BY what) FROM gone;
\o
\c
UPDATE counted_p SET val = val || '!' WHERE id = 2;
\c
WITH gone AS (DELETE FROM seen RETURNING what) SELECT string_agg(what, ',' ORDER BY what) FROM gone;
\c
SET rowbranch.branch = 'f';
UPDATE counted SET val = val || '!' WHERE id = 2;
\c
WITH gone AS (DELETE FROM seen RETURNING what) SELECT string_agg(what, ',' ORDER BY what) FROM gone;
\c
UPDATE counted SET val = val || '!' WHERE id = 2;
\c
WITH gone AS (DELETE FROM seen RETURNING what) SELECT string_agg(what, ',' ORDER BY what) FROM gone;
\c
UPDATE counted_p SET val = 'x' WHERE id = 99;
\c
WITH gone AS (DELETE FROM seen RETURNING what) SELECT string_agg(what, ',' ORDER BY what) FROM gone;
\c
SET rowbranch.branch = 'f';
UPDATE counted SET val = 'x' WHERE id = 99;
\c
WITH gone AS (DELETE FROM seen RETURNING what) SELECT string_agg(what, ',' ORDER BY what) FROM gone;
\c
UPDATE counted SET val = 'x' WHERE id = 99;
\c
WITH gone AS (DELETE FROM seen RETURNING what) SELECT string_agg(what, ',' ORDER BY what) FROM gone;
\c
UPDATE counted_p SET val = 'x' WHERE false;
\c
WITH gone AS (DELETE FROM seen RETURNING what) SELECT string_agg(what, ',' ORDER BY what) FROM gone;
\c
SET rowbranch.branch = 'f';
UPDATE counted SET val = 'x' WHERE false;
\c
WITH gone AS (DELETE FROM seen RETURNING what) SELECT string_agg(what, ',' ORDER BY what) FROM gone;
\c
UPDATE counted SET val = 'x' WHERE false;
\c
WITH gone AS (DELETE FROM seen RETURNING what) SELECT string_agg(what, ',' ORDER BY what) FROM gone;
\c
DELETE FROM counted_p WHERE id = 3;
\c
WITH gone AS (DELETE FROM seen RETURNING what) SELECT string_agg(what, ',' ORDER BY what) FROM gone;
\c
SET rowbranch.branch = 'f';
DELETE FROM counted WHERE id = 3;
\c
WITH gone AS (DELETE FROM seen RETURNING what) SELECT string_agg(what, ',' ORDER BY what) FROM gone;
\c
DELETE FROM counted WHERE id = 3;
\c
WITH gone AS (DELETE FROM seen RETURNING what) SELECT string_agg(what, ',' ORDER BY what) FROM gone;
\c
DELETE FROM counted_p WHERE id = 99;
\c
WITH gone AS (DELETE FROM seen RETURNING what) SELECT string_agg(what, ',' ORDER BY what) FROM gone;
\c
SET rowbranch.branch = 'f';
DELETE FROM counted WHERE id = 99;
\c
WITH gone AS (DELETE FROM seen RETURNING what) SELECT string_agg(what, ',' ORDER BY what) FROM gone;
\c
DELETE FROM counted WHERE id = 99;
\c
WITH gone AS (DELETE FROM seen RETURNING what) SELECT string_agg(what, ',' ORDER BY what) FROM gone;
\c
MERGE INTO counted_p t USING (VALUES (2)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = t.val || 'm';
\c
WITH gone AS (DELETE FROM seen RETURNING what) SELECT string_agg(what, ',' ORDER BY what) FROM gone;
\c
SET rowbranch.branch = 'f';
MERGE INTO counted t USING (VALUES (2)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = t.val || 'm';
\c
WITH gone AS (DELETE FROM seen RETURNING what) SELECT string_agg(what, ',' ORDER BY what) FROM gone;
\c
MERGE INTO counted t USING (VALUES (2)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = t.val || 'm';
\c
WITH gone AS (DELETE FROM seen RETURNING what) SELECT string_agg(what, ',' ORDER BY what) FROM gone;
\c
MERGE INTO counted_p t USING (VALUES (99)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = 'x';
\c
WITH gone AS (DELETE FROM seen RETURNING what) SELECT string_agg(what, ',' ORDER BY what) FROM gone;
\c
SET rowbranch.branch = 'f';
MERGE INTO counted t USING (VALUES (99)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = 'x';
\c
WITH gone AS (DELETE FROM seen RETURNING what) SELECT string_agg(what, ',' ORDER BY what) FROM gone;
\c
MERGE INTO counted t USING (VALUES (99)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = 'x';
\c
WITH gone AS (DELETE FROM seen RETURNING what) SELECT string_agg(what, ',' ORDER BY what) FROM gone;
\c
MERGE INTO counted_p t USING (VALUES (4)) s(id) ON t.id = s.id WHEN MATCHED THEN DELETE;
\c
WITH gone AS (DELETE FROM seen RETURNING what) SELECT string_agg(what, ',' ORDER BY what) FROM gone;
\c
SET rowbranch.branch = 'f';
MERGE INTO counted t USING (VALUES (4)) s(id) ON t.id = s.id WHEN MATCHED THEN DELETE;
\c
WITH gone AS (DELETE FROM seen RETURNING what) SELECT string_agg(what, ',' ORDER BY what) FROM gone;
\c
MERGE INTO counted t USING (VALUES (4)) s(id) ON t.id = s.id WHEN MATCHED THEN DELETE;
\c
WITH gone AS (DELETE FROM seen RETURNING what) SELECT string_agg(what, ',' ORDER BY what) FROM gone;
\c
SET rowbranch.branch = 'f';
SELECT plan_of($q$MERGE INTO counted t USING (VALUES (2)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = 'x'$q$) AS "QUERY PLAN";
\c
SET rowbranch.branch = 'f';
TRUNCATE counted;
\c
WITH gone AS (DELETE FROM seen RETURNING what) SELECT string_agg(what, ',' ORDER BY what) FROM gone;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('g');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'g';
UPDATE counted SET val = 'g' WHERE id = 1;
\o
\c
SET client_min_messages = warning;
\o /dev/null
WITH gone AS (DELETE FROM seen RETURNING what) SELECT string_agg(what, ',' ORDER BY what) FROM gone;
\o
\c
SELECT rowbranch.merge('g');
\c
WITH gone AS (DELETE FROM seen RETURNING what) SELECT string_agg(what, ',' ORDER BY what) FROM gone;
\c
SELECT val FROM counted WHERE id = 1;
\c
SET rowbranch.branch = 'f';
UPDATE strict SET team_id = 98 WHERE id = 1;
\c
SET rowbranch.branch = 'f';
UPDATE strict SET team_id = 1 WHERE id = 1;
\c
SET rowbranch.branch = 'main';
UPDATE strict_p SET team_id = 98 WHERE id = 1;
\c
SET rowbranch.branch = 'main';
UPDATE strict_p SET team_id = 1 WHERE id = 1;
\c
SET rowbranch.branch = 'f';
WITH w AS (INSERT INTO teams VALUES (60, 't') RETURNING id) UPDATE members SET team_id = w.id FROM w WHERE members.id = 2 RETURNING team_id;
WITH w AS (INSERT INTO teams VALUES (61, 't') RETURNING id) UPDATE members SET id = 20, team_id = w.id FROM w WHERE members.id = 1 RETURNING members.id, team_id;
\c
SET rowbranch.branch = 'f';
UPDATE loose SET team_id = 99 WHERE id = 1 RETURNING id;
UPDATE loose SET id = 20, team_id = 99 WHERE id = 1 RETURNING id;
\c
SET rowbranch.branch = 'main';
UPDATE strict SET team_id = 98 WHERE id = 1;
\c
SET rowbranch.branch = 'main';
UPDATE strict SET team_id = 1 WHERE id = 1;
\c
SET rowbranch.branch = 'main';
UPDATE strict_p SET team_id = 98 WHERE id = 1;
\c
SET rowbranch.branch = 'main';
UPDATE strict_p SET team_id = 1 WHERE id = 1;
\c
SET rowbranch.branch = 'main';
WITH w AS (INSERT INTO teams VALUES (60, 't') RETURNING id) UPDATE members SET team_id = w.id FROM w WHERE members.id = 2 RETURNING team_id;
WITH w AS (INSERT INTO teams VALUES (61, 't') RETURNING id) UPDATE members SET id = 20, team_id = w.id FROM w WHERE members.id = 1 RETURNING members.id, team_id;
\c
SET rowbranch.branch = 'main';
UPDATE loose SET team_id = 99 WHERE id = 1 RETURNING id;
UPDATE loose SET id = 20, team_id = 99 WHERE id = 1 RETURNING id;
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_rewritten_kinds;
