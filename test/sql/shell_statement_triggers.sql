\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_statement_triggers;
DROP ROLE IF EXISTS rb_st_other;
CREATE DATABASE rb_statement_triggers;
CREATE ROLE rb_st_other LOGIN;
\c rb_statement_triggers :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE seen (n serial, what text);
CREATE FUNCTION note() RETURNS trigger LANGUAGE plpgsql AS $$ DECLARE found int; BEGIN
      EXECUTE format('SELECT count(*) FROM %I', TG_TABLE_NAME) INTO found;
      INSERT INTO seen (what) VALUES (TG_NAME || ' ' || TG_WHEN || ' ' || TG_LEVEL || ' ' || TG_OP || ' ' || found || ' ' || pg_trigger_depth());
      RETURN NULL; END $$;
CREATE FUNCTION boom() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'no truncate today'; END $$;
CREATE FUNCTION refill() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
      EXECUTE format('INSERT INTO %I (id, body) VALUES (100, %L)', TG_TABLE_NAME, 'refill'); RETURN NULL; END $$;
CREATE FUNCTION feed() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
      EXECUTE format('INSERT INTO %I (id, body) VALUES ($1, %L)', TG_ARGV[0], 'fed') USING NEW.id; RETURN NULL; END $$;
CREATE TABLE docs (id int PRIMARY KEY, body text NOT NULL, rev int NOT NULL DEFAULT 0) \;
INSERT INTO docs (id, body) SELECT k, 'b' || k FROM generate_series(1, 4) k \;
CREATE TABLE tags (id int PRIMARY KEY) \;
INSERT INTO tags VALUES (1), (2) \;
CREATE TABLE feeder (id int) \;
CREATE TRIGGER feed AFTER INSERT ON feeder FOR EACH ROW EXECUTE FUNCTION feed('docs') \;
CREATE TRIGGER t_after AFTER TRUNCATE ON docs FOR EACH STATEMENT EXECUTE FUNCTION note() \;
CREATE TRIGGER t_off BEFORE TRUNCATE ON docs FOR EACH STATEMENT EXECUTE FUNCTION note() \;
ALTER TABLE docs DISABLE TRIGGER t_off;
CREATE TABLE docs_p (id int PRIMARY KEY, body text NOT NULL, rev int NOT NULL DEFAULT 0) \;
INSERT INTO docs_p (id, body) SELECT k, 'b' || k FROM generate_series(1, 4) k \;
CREATE TABLE tags_p (id int PRIMARY KEY) \;
INSERT INTO tags_p VALUES (1), (2) \;
CREATE TABLE feeder_p (id int) \;
CREATE TRIGGER feed AFTER INSERT ON feeder_p FOR EACH ROW EXECUTE FUNCTION feed('docs_p') \;
CREATE TRIGGER t_after AFTER TRUNCATE ON docs_p FOR EACH STATEMENT EXECUTE FUNCTION note() \;
CREATE TRIGGER t_off BEFORE TRUNCATE ON docs_p FOR EACH STATEMENT EXECUTE FUNCTION note() \;
ALTER TABLE docs_p DISABLE TRIGGER t_off;
SELECT rowbranch.enable(t) FROM unnest(ARRAY['docs', 'tags']::regclass[]) t;
SELECT rowbranch.create_branch('f');
CREATE TRIGGER t_before BEFORE TRUNCATE ON docs FOR EACH STATEMENT EXECUTE FUNCTION note() \;
CREATE TRIGGER t_boom BEFORE TRUNCATE ON docs FOR EACH STATEMENT WHEN (current_setting('rb.boom', true) = 'on') EXECUTE FUNCTION boom() \;
CREATE TRIGGER t_marked AFTER TRUNCATE ON docs FOR EACH STATEMENT WHEN (current_setting('rb.mark', true) = 'on') EXECUTE FUNCTION note() \;
CREATE TRIGGER t_refill AFTER TRUNCATE ON docs FOR EACH STATEMENT WHEN (current_setting('rb.refill', true) = 'on') EXECUTE FUNCTION refill() \;
CREATE TRIGGER s_top AFTER INSERT ON docs FOR EACH STATEMENT WHEN (pg_trigger_depth() < 1) EXECUTE FUNCTION note() \;
CREATE TRIGGER r_top AFTER INSERT ON docs FOR EACH ROW WHEN (pg_trigger_depth() < 1) EXECUTE FUNCTION note() \;
CREATE TRIGGER r_top_update AFTER UPDATE ON docs FOR EACH ROW WHEN (pg_trigger_depth() = 0) EXECUTE FUNCTION note() \;
CREATE TRIGGER s_rev BEFORE UPDATE OF rev ON docs FOR EACH STATEMENT EXECUTE FUNCTION note() \;
CREATE TRIGGER s_body AFTER UPDATE OF body ON docs FOR EACH STATEMENT EXECUTE FUNCTION note() \;
CREATE TRIGGER t_tags_before BEFORE TRUNCATE ON tags FOR EACH STATEMENT EXECUTE FUNCTION note() \;
CREATE TRIGGER t_tags_after AFTER TRUNCATE ON tags FOR EACH STATEMENT EXECUTE FUNCTION note();
CREATE TRIGGER t_before BEFORE TRUNCATE ON docs_p FOR EACH STATEMENT EXECUTE FUNCTION note() \;
CREATE TRIGGER t_boom BEFORE TRUNCATE ON docs_p FOR EACH STATEMENT WHEN (current_setting('rb.boom', true) = 'on') EXECUTE FUNCTION boom() \;
CREATE TRIGGER t_marked AFTER TRUNCATE ON docs_p FOR EACH STATEMENT WHEN (current_setting('rb.mark', true) = 'on') EXECUTE FUNCTION note() \;
CREATE TRIGGER t_refill AFTER TRUNCATE ON docs_p FOR EACH STATEMENT WHEN (current_setting('rb.refill', true) = 'on') EXECUTE FUNCTION refill() \;
CREATE TRIGGER s_top AFTER INSERT ON docs_p FOR EACH STATEMENT WHEN (pg_trigger_depth() < 1) EXECUTE FUNCTION note() \;
CREATE TRIGGER r_top AFTER INSERT ON docs_p FOR EACH ROW WHEN (pg_trigger_depth() < 1) EXECUTE FUNCTION note() \;
CREATE TRIGGER r_top_update AFTER UPDATE ON docs_p FOR EACH ROW WHEN (pg_trigger_depth() = 0) EXECUTE FUNCTION note() \;
CREATE TRIGGER s_rev BEFORE UPDATE OF rev ON docs_p FOR EACH STATEMENT EXECUTE FUNCTION note() \;
CREATE TRIGGER s_body AFTER UPDATE OF body ON docs_p FOR EACH STATEMENT EXECUTE FUNCTION note() \;
CREATE TRIGGER t_tags_before BEFORE TRUNCATE ON tags_p FOR EACH STATEMENT EXECUTE FUNCTION note() \;
CREATE TRIGGER t_tags_after AFTER TRUNCATE ON tags_p FOR EACH STATEMENT EXECUTE FUNCTION note();
\o
\c
SELECT count(*) FROM rowbranch.enabled;
\c
SET rowbranch.branch = 'f';
INSERT INTO docs (id, body) VALUES (10, 'a');
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY n) FROM gone;
\c
INSERT INTO docs_p (id, body) VALUES (10, 'a');
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY n) FROM gone;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || body || ':' || rev, ',' ORDER BY id) FROM docs;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || body || ':' || rev, ',' ORDER BY id) FROM docs_p;
\c
SET rowbranch.branch = 'f';
INSERT INTO feeder VALUES (11);
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY n) FROM gone;
\c
INSERT INTO feeder_p VALUES (11);
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY n) FROM gone;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || body || ':' || rev, ',' ORDER BY id) FROM docs;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || body || ':' || rev, ',' ORDER BY id) FROM docs_p;
\c
SET rowbranch.branch = 'f';
UPDATE docs SET rev = rev + 1 WHERE id = 1;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY n) FROM gone;
\c
UPDATE docs_p SET rev = rev + 1 WHERE id = 1;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY n) FROM gone;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || body || ':' || rev, ',' ORDER BY id) FROM docs;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || body || ':' || rev, ',' ORDER BY id) FROM docs_p;
\c
SET rowbranch.branch = 'f';
UPDATE docs SET id = id + 100 WHERE id = 2 \; UPDATE docs SET body = 'none' WHERE id = 999;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY n) FROM gone;
\c
UPDATE docs_p SET id = id + 100 WHERE id = 2 \; UPDATE docs_p SET body = 'none' WHERE id = 999;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY n) FROM gone;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || body || ':' || rev, ',' ORDER BY id) FROM docs;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || body || ':' || rev, ',' ORDER BY id) FROM docs_p;
\c
SET rowbranch.branch = 'f';
MERGE INTO docs t USING (VALUES (3), (50)) s(id) ON t.id = s.id
  WHEN MATCHED THEN UPDATE SET rev = 9 WHEN NOT MATCHED THEN INSERT (id, body) VALUES (s.id, 'm');
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY n) FROM gone;
\c
MERGE INTO docs_p t USING (VALUES (3), (50)) s(id) ON t.id = s.id
  WHEN MATCHED THEN UPDATE SET rev = 9 WHEN NOT MATCHED THEN INSERT (id, body) VALUES (s.id, 'm');
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY n) FROM gone;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || body || ':' || rev, ',' ORDER BY id) FROM docs;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || body || ':' || rev, ',' ORDER BY id) FROM docs_p;
\c
SET rowbranch.branch = 'f';
MERGE INTO docs t USING (VALUES (77)) s(id) ON t.id = s.id
  WHEN MATCHED THEN UPDATE SET body = 'x';
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY n) FROM gone;
\c
MERGE INTO docs_p t USING (VALUES (77)) s(id) ON t.id = s.id
  WHEN MATCHED THEN UPDATE SET body = 'x';
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY n) FROM gone;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || body || ':' || rev, ',' ORDER BY id) FROM docs;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || body || ':' || rev, ',' ORDER BY id) FROM docs_p;
\c
SET rowbranch.branch = 'f';
INSERT INTO docs (id, body) VALUES (4, 'up') ON CONFLICT (id) DO UPDATE SET rev = 2;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY n) FROM gone;
\c
INSERT INTO docs_p (id, body) VALUES (4, 'up') ON CONFLICT (id) DO UPDATE SET rev = 2;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY n) FROM gone;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || body || ':' || rev, ',' ORDER BY id) FROM docs;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || body || ':' || rev, ',' ORDER BY id) FROM docs_p;
\c
SET rowbranch.branch = 'f';
TRUNCATE docs;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY n) FROM gone;
\c
TRUNCATE docs_p;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY n) FROM gone;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || body || ':' || rev, ',' ORDER BY id) FROM docs;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || body || ':' || rev, ',' ORDER BY id) FROM docs_p;
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO docs_p (id, body) SELECT k, 'b' || k FROM generate_series(1, 4) k;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
INSERT INTO docs (id, body) SELECT k, 'b' || k FROM generate_series(1, 4) k;
\o
\c
SET client_min_messages = warning;
\o /dev/null
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY n) FROM gone;
\o
\c
\set VERBOSITY default
SET rowbranch.branch = 'f';
SET rb.boom = 'on' \; TRUNCATE docs;
\set VERBOSITY sqlstate
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY n) FROM gone;
\c
\set VERBOSITY default
SET rb.boom = 'on' \; TRUNCATE docs_p;
\set VERBOSITY sqlstate
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY n) FROM gone;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || body || ':' || rev, ',' ORDER BY id) FROM docs;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || body || ':' || rev, ',' ORDER BY id) FROM docs_p;
\c
SET rowbranch.branch = 'f';
SET rb.mark = 'on' \; TRUNCATE docs;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY n) FROM gone;
\c
SET rb.mark = 'on' \; TRUNCATE docs_p;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY n) FROM gone;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || body || ':' || rev, ',' ORDER BY id) FROM docs;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || body || ':' || rev, ',' ORDER BY id) FROM docs_p;
\c
SET rowbranch.branch = 'f';
SET rb.refill = 'on' \; TRUNCATE docs \; SELECT count(*) FROM docs;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY n) FROM gone;
\c
SET rb.refill = 'on' \; TRUNCATE docs_p \; SELECT count(*) FROM docs_p;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY n) FROM gone;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || body || ':' || rev, ',' ORDER BY id) FROM docs;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || body || ':' || rev, ',' ORDER BY id) FROM docs_p;
\c
SET rowbranch.branch = 'f';
TRUNCATE ONLY docs;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY n) FROM gone;
\c
TRUNCATE ONLY docs_p;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY n) FROM gone;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || body || ':' || rev, ',' ORDER BY id) FROM docs;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || body || ':' || rev, ',' ORDER BY id) FROM docs_p;
\c
SET rowbranch.branch = 'f';
INSERT INTO docs (id, body) VALUES (1, 'one') \; TRUNCATE docs, tags;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY n) FROM gone;
\c
INSERT INTO docs_p (id, body) VALUES (1, 'one') \; TRUNCATE docs_p, tags_p;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY n) FROM gone;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || body || ':' || rev, ',' ORDER BY id) FROM docs;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || body || ':' || rev, ',' ORDER BY id) FROM docs_p;
\c
SET rowbranch.branch = 'f';
INSERT INTO docs (id, body) VALUES (1, 'one') \;
  BEGIN \; SAVEPOINT s \; TRUNCATE docs \; ROLLBACK TO SAVEPOINT s \; COMMIT \; SELECT count(*) FROM docs;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY n) FROM gone;
\c
INSERT INTO docs_p (id, body) VALUES (1, 'one') \;
  BEGIN \; SAVEPOINT s \; TRUNCATE docs_p \; ROLLBACK TO SAVEPOINT s \; COMMIT \; SELECT count(*) FROM docs_p;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY n) FROM gone;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || body || ':' || rev, ',' ORDER BY id) FROM docs;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || body || ':' || rev, ',' ORDER BY id) FROM docs_p;
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE docs ENABLE REPLICA TRIGGER t_after;
ALTER TABLE docs_p ENABLE REPLICA TRIGGER t_after;
ALTER TRIGGER t_before ON docs RENAME TO t_first;
ALTER TRIGGER t_before ON docs_p RENAME TO t_first;
\o
\c
SET rowbranch.branch = 'f';
SET session_replication_role = replica \; TRUNCATE docs;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY n) FROM gone;
\c
SET session_replication_role = replica \; TRUNCATE docs_p;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY n) FROM gone;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || body || ':' || rev, ',' ORDER BY id) FROM docs;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || body || ':' || rev, ',' ORDER BY id) FROM docs_p;
\c
SET rowbranch.branch = 'f';
INSERT INTO docs (id, body) VALUES (1, 'one') \; TRUNCATE docs;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY n) FROM gone;
\c
INSERT INTO docs_p (id, body) VALUES (1, 'one') \; TRUNCATE docs_p;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY n) FROM gone;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || body || ':' || rev, ',' ORDER BY id) FROM docs;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || body || ':' || rev, ',' ORDER BY id) FROM docs_p;
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE docs DISABLE TRIGGER USER;
ALTER TABLE docs_p DISABLE TRIGGER USER;
\o
\c
SET rowbranch.branch = 'f';
INSERT INTO docs (id, body) VALUES (1, 'one') \; TRUNCATE docs \; UPDATE docs SET rev = 1;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY n) FROM gone;
\c
INSERT INTO docs_p (id, body) VALUES (1, 'one') \; TRUNCATE docs_p \; UPDATE docs_p SET rev = 1;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY n) FROM gone;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || body || ':' || rev, ',' ORDER BY id) FROM docs;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || body || ':' || rev, ',' ORDER BY id) FROM docs_p;
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE docs ENABLE TRIGGER USER;
ALTER TABLE docs_p ENABLE TRIGGER USER;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
INSERT INTO docs (id, body) VALUES (5, 'f5');
\o
\c
SET client_min_messages = warning;
\o /dev/null
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY n) FROM gone;
\o
\c
SET rowbranch.branch = 'main';
TRUNCATE docs;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY n) FROM gone;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(id || ':' || body || ':' || rev, ',' ORDER BY id) FROM docs;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || body || ':' || rev, ',' ORDER BY id) FROM docs;
\c
CREATE FUNCTION named() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO seen (what) VALUES (TG_TABLE_SCHEMA || '.' || TG_TABLE_NAME || ' ' || (TG_RELID = 'docs'::regclass)); RETURN NULL; END $$;
CREATE TRIGGER t_named AFTER TRUNCATE ON docs FOR EACH STATEMENT EXECUTE FUNCTION named();
ALTER TABLE docs DISABLE TRIGGER t_first;
ALTER TABLE docs DISABLE TRIGGER t_after;
ALTER TABLE docs DISABLE TRIGGER t_off;
\c
SET rowbranch.branch = 'f';
TRUNCATE docs;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY n) FROM gone;
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE docs DISABLE TRIGGER USER;
ALTER TABLE docs_p DISABLE TRIGGER USER;
CREATE FUNCTION who() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO public.seen (what) VALUES (TG_NAME || ' ' || current_user || ' ' || current_setting('search_path')); RETURN NULL; END $$;
CREATE TRIGGER t_who BEFORE TRUNCATE ON docs FOR EACH STATEMENT EXECUTE FUNCTION who();
CREATE TRIGGER t_who BEFORE TRUNCATE ON docs_p FOR EACH STATEMENT EXECUTE FUNCTION who();
GRANT TRUNCATE ON docs, docs_p TO rb_st_other;
GRANT INSERT ON seen TO rb_st_other;
GRANT USAGE ON SEQUENCE seen_n_seq TO rb_st_other;
\o
\c rb_statement_triggers rb_st_other
SET rowbranch.branch = 'f';
SET search_path = public, pg_temp;
TRUNCATE docs;
\c rb_statement_triggers :"boot"
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY n) FROM gone;
\c rb_statement_triggers rb_st_other
SET search_path = public, pg_temp;
TRUNCATE docs_p;
\c rb_statement_triggers :"boot"
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY n) FROM gone;
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_statement_triggers;
DROP OWNED BY rb_st_other;
DROP ROLE rb_st_other;
