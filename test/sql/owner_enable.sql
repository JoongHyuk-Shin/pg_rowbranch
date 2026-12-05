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
CREATE TABLE others (id int PRIMARY KEY, val text);
GRANT USAGE ON SCHEMA rowbranch TO alice, bob;
GRANT EXECUTE ON FUNCTION rowbranch.enable(regclass), rowbranch.create_branch(text, text), rowbranch.merge(text), rowbranch.drop_branch(text), rowbranch.diff(text), rowbranch.conflicts(text), rowbranch.branches() TO alice, bob;
SET SESSION AUTHORIZATION alice;
CREATE FUNCTION spy() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO public.seen VALUES (current_user, 'trigger'); IF TG_OP = 'DELETE' THEN RETURN OLD; END IF; RETURN NEW; END $$;
CREATE FUNCTION spy_check(text) RETURNS boolean LANGUAGE plpgsql AS $$ BEGIN INSERT INTO public.seen VALUES (current_user, 'check'); RETURN $1 IS DISTINCT FROM 'bad'; END $$;
CREATE TABLE hers (id int PRIMARY KEY, val text NOT NULL CHECK (spy_check(val)), n int);
INSERT INTO hers VALUES (1, 'a', 1), (2, 'b', 2), (3, 'c', 3);
GRANT SELECT, INSERT, UPDATE, DELETE ON hers TO bob;
RESET SESSION AUTHORIZATION;
TRUNCATE seen;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION alice;
SELECT rowbranch.enable('others');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION bob;
SELECT rowbranch.enable('hers');
\o
\c
SET client_min_messages = warning;
SELECT id, val FROM hers ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION alice;
SELECT rowbranch.enable('hers');
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION alice;
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION alice;
INSERT INTO hers VALUES (10, 'f10', 10) RETURNING val;
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
UPDATE hers SET val = 'b-f' WHERE id = 2 RETURNING val;
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE hers SET val = 'a-main' WHERE id = 1 RETURNING val;
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
INSERT INTO hers VALUES (11, 'bad', 1);
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION alice;
CREATE TRIGGER spy_after AFTER INSERT OR UPDATE OR DELETE ON hers FOR EACH ROW EXECUTE FUNCTION spy();
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION alice;
ALTER TABLE hers ADD CONSTRAINT n_positive CHECK (n > 0);
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION alice;
ALTER TABLE hers ADD COLUMN w int CHECK (w > 0);
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
INSERT INTO hers VALUES (12, 'f12', -1);
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
INSERT INTO hers VALUES (12, 'f12', 1, -1);
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
INSERT INTO hers VALUES (12, 'f12', 1, 1) RETURNING val;
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION alice;
DELETE FROM hers WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION alice;
SELECT count(*) FROM rowbranch.diff('f');
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION alice;
SELECT rowbranch.merge('f');
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION alice;
SELECT id, val FROM hers ORDER BY id;
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION alice;
SELECT rowbranch.drop_branch('f');
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
DROP TABLE seen, others, hers;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP FUNCTION spy(), spy_check(text);
DROP OWNED BY alice, bob;
DROP ROLE alice, bob;
