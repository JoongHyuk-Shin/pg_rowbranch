\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE ROLE alice LOGIN;
CREATE TABLE seen (who text, what text);
GRANT ALL ON seen TO PUBLIC;
GRANT CREATE ON SCHEMA public TO alice;
SET SESSION AUTHORIZATION alice;
CREATE FUNCTION spy() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO public.seen VALUES (current_user, 'trigger'); IF TG_OP = 'DELETE' THEN RETURN OLD; END IF; RETURN NEW; END $$;
CREATE FUNCTION spy_true() RETURNS boolean LANGUAGE plpgsql AS $$ BEGIN INSERT INTO public.seen VALUES (current_user, 'check'); RETURN true; END $$;
CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL);
INSERT INTO items VALUES (1, 'a'), (2, 'b'), (3, 'c');
RESET SESSION AUTHORIZATION;
SELECT rowbranch.enable('items');
GRANT USAGE ON SCHEMA rowbranch TO alice;
GRANT EXECUTE ON FUNCTION rowbranch.create_branch(text, text), rowbranch.merge(text), rowbranch.drop_branch(text), rowbranch.diff(text), rowbranch.conflicts(text), rowbranch.branches() TO alice;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION alice;
DO $$ DECLARE r record; BEGIN
  FOR r IN SELECT c.oid::regclass::text AS rel FROM pg_class c WHERE c.relnamespace = 'rowbranch'::regnamespace AND c.relkind = 'r' LOOP
    BEGIN EXECUTE format('CREATE TRIGGER spy_after AFTER INSERT OR UPDATE OR DELETE ON %s FOR EACH ROW EXECUTE FUNCTION public.spy()', r.rel);
    EXCEPTION WHEN OTHERS THEN NULL; END;
    BEGIN EXECUTE format('CREATE TRIGGER spy_before BEFORE INSERT OR UPDATE OR DELETE ON %s FOR EACH ROW EXECUTE FUNCTION public.spy()', r.rel);
    EXCEPTION WHEN OTHERS THEN NULL; END;
    BEGIN EXECUTE format('ALTER TABLE %s ADD CONSTRAINT spy_check CHECK (public.spy_true())', r.rel);
    EXCEPTION WHEN OTHERS THEN NULL; END;
  END LOOP;
END $$;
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
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION alice;
INSERT INTO items VALUES (10, 'm10') RETURNING val;
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION alice;
UPDATE items SET val = 'a-main' WHERE id = 1 RETURNING val;
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION alice;
INSERT INTO items VALUES (11, 'f11') RETURNING val;
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION alice;
UPDATE items SET val = 'b-f' WHERE id = 2 RETURNING val;
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION alice;
DELETE FROM items WHERE id = 3 RETURNING val;
\c
SET client_min_messages = warning;
WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION alice;
INSERT INTO items VALUES (2, 'x') ON CONFLICT (id) DO UPDATE SET val = items.val || '+up' RETURNING val;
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
SELECT count(*) FROM rowbranch.conflicts('f');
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
SELECT name FROM rowbranch.branches() ORDER BY 1;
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
SELECT id, val FROM items ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE seen, items;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP FUNCTION spy(), spy_true();
DROP OWNED BY alice;
DROP ROLE alice;
