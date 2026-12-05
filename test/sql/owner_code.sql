\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE ROLE alice LOGIN;
CREATE ROLE bob LOGIN;
CREATE TABLE seen (who text, what text);
GRANT ALL ON seen TO PUBLIC;
GRANT CREATE ON SCHEMA public TO alice;
SET SESSION AUTHORIZATION alice;
CREATE FUNCTION spy() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO public.seen VALUES (current_user, 'trigger'); IF TG_OP = 'DELETE' THEN RETURN OLD; END IF; RETURN NEW; END $$;
CREATE FUNCTION spy_default() RETURNS text LANGUAGE plpgsql AS $$ BEGIN INSERT INTO public.seen VALUES (current_user, 'default'); RETURN 'd'; END $$;
CREATE FUNCTION spy_check(text) RETURNS boolean LANGUAGE plpgsql AS $$ BEGIN INSERT INTO public.seen VALUES (current_user, 'check'); RETURN $1 IS DISTINCT FROM 'bad'; END $$;
CREATE TABLE guarded (id int PRIMARY KEY, val text NOT NULL DEFAULT spy_default(), note text CHECK (spy_check(note)));
CREATE TABLE watched (id int PRIMARY KEY, val text NOT NULL DEFAULT 'w', note text);
CREATE TRIGGER spy_before BEFORE INSERT OR UPDATE ON watched FOR EACH ROW EXECUTE FUNCTION spy();
CREATE TRIGGER spy_after AFTER INSERT OR UPDATE OR DELETE ON watched FOR EACH ROW EXECUTE FUNCTION spy();
GRANT SELECT, INSERT, UPDATE, DELETE ON guarded, watched TO bob;
INSERT INTO guarded (id, note) VALUES (1, 'n'), (2, 'n');
INSERT INTO watched (id, note) VALUES (1, 'n'), (2, 'n');
RESET SESSION AUTHORIZATION;
TRUNCATE seen;
SELECT rowbranch.enable('guarded');
SELECT rowbranch.enable('watched');
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
\o /dev/null
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION alice;
INSERT INTO guarded (id, note) VALUES (110, 'n');
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION alice;
UPDATE guarded SET note = 'm' WHERE id = 110;
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION alice;
UPDATE guarded SET note = 'alice on main' WHERE id = 1;
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION alice;
INSERT INTO guarded (id, note) VALUES (110, 'n') ON CONFLICT (id) DO UPDATE SET note = 'u';
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION alice;
INSERT INTO guarded (id, note) VALUES (111, 'n') ON CONFLICT (id) DO UPDATE SET note = 'u';
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION alice;
DELETE FROM guarded WHERE id = 111;
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION alice;
INSERT INTO watched (id, note) VALUES (110, 'n');
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION alice;
UPDATE watched SET note = 'm' WHERE id = 110;
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION alice;
UPDATE watched SET note = 'alice on main' WHERE id = 1;
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION alice;
INSERT INTO watched (id, note) VALUES (110, 'n') ON CONFLICT (id) DO UPDATE SET note = 'u';
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION alice;
INSERT INTO watched (id, note) VALUES (111, 'n') ON CONFLICT (id) DO UPDATE SET note = 'u';
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION alice;
DELETE FROM watched WHERE id = 111;
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION alice;
INSERT INTO guarded (id, note) VALUES (115, 'bad');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION alice;
UPDATE guarded SET note = 'bad' WHERE id = 2;
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION alice;
INSERT INTO guarded (id, note) VALUES (120, 'n');
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION alice;
UPDATE guarded SET note = 'm' WHERE id = 120;
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION alice;
UPDATE guarded SET note = 'alice on f' WHERE id = 1;
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION alice;
INSERT INTO guarded (id, note) VALUES (120, 'n') ON CONFLICT (id) DO UPDATE SET note = 'u';
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION alice;
INSERT INTO guarded (id, note) VALUES (121, 'n') ON CONFLICT (id) DO UPDATE SET note = 'u';
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION alice;
DELETE FROM guarded WHERE id = 121;
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION alice;
INSERT INTO watched (id, note) VALUES (120, 'n');
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION alice;
UPDATE watched SET note = 'm' WHERE id = 120;
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION alice;
UPDATE watched SET note = 'alice on f' WHERE id = 1;
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION alice;
INSERT INTO watched (id, note) VALUES (120, 'n') ON CONFLICT (id) DO UPDATE SET note = 'u';
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION alice;
INSERT INTO watched (id, note) VALUES (121, 'n') ON CONFLICT (id) DO UPDATE SET note = 'u';
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION alice;
DELETE FROM watched WHERE id = 121;
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION alice;
INSERT INTO guarded (id, note) VALUES (125, 'bad');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION alice;
UPDATE guarded SET note = 'bad' WHERE id = 2;
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION bob;
INSERT INTO guarded (id, note) VALUES (130, 'n');
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION bob;
UPDATE guarded SET note = 'm' WHERE id = 130;
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION bob;
UPDATE guarded SET note = 'bob on main' WHERE id = 1;
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION bob;
INSERT INTO guarded (id, note) VALUES (130, 'n') ON CONFLICT (id) DO UPDATE SET note = 'u';
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION bob;
INSERT INTO guarded (id, note) VALUES (131, 'n') ON CONFLICT (id) DO UPDATE SET note = 'u';
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION bob;
DELETE FROM guarded WHERE id = 131;
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION bob;
INSERT INTO watched (id, note) VALUES (130, 'n');
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION bob;
UPDATE watched SET note = 'm' WHERE id = 130;
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION bob;
UPDATE watched SET note = 'bob on main' WHERE id = 1;
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION bob;
INSERT INTO watched (id, note) VALUES (130, 'n') ON CONFLICT (id) DO UPDATE SET note = 'u';
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION bob;
INSERT INTO watched (id, note) VALUES (131, 'n') ON CONFLICT (id) DO UPDATE SET note = 'u';
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION bob;
DELETE FROM watched WHERE id = 131;
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION bob;
INSERT INTO guarded (id, note) VALUES (135, 'bad');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION bob;
UPDATE guarded SET note = 'bad' WHERE id = 2;
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
INSERT INTO guarded (id, note) VALUES (140, 'n');
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
UPDATE guarded SET note = 'm' WHERE id = 140;
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
UPDATE guarded SET note = 'bob on f' WHERE id = 1;
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
INSERT INTO guarded (id, note) VALUES (140, 'n') ON CONFLICT (id) DO UPDATE SET note = 'u';
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
INSERT INTO guarded (id, note) VALUES (141, 'n') ON CONFLICT (id) DO UPDATE SET note = 'u';
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
DELETE FROM guarded WHERE id = 141;
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
INSERT INTO watched (id, note) VALUES (140, 'n');
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
UPDATE watched SET note = 'm' WHERE id = 140;
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
UPDATE watched SET note = 'bob on f' WHERE id = 1;
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
INSERT INTO watched (id, note) VALUES (140, 'n') ON CONFLICT (id) DO UPDATE SET note = 'u';
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
INSERT INTO watched (id, note) VALUES (141, 'n') ON CONFLICT (id) DO UPDATE SET note = 'u';
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
DELETE FROM watched WHERE id = 141;
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
INSERT INTO guarded (id, note) VALUES (145, 'bad');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
UPDATE guarded SET note = 'bad' WHERE id = 2;
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
DROP TABLE seen, guarded, watched;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP FUNCTION spy(), spy_default(), spy_check(text);
DROP OWNED BY alice, bob;
DROP ROLE alice, bob;
