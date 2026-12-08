\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_transition_tables;
CREATE DATABASE rb_transition_tables;
\c rb_transition_tables :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE seen (n serial, what text);
CREATE FUNCTION log_tables() RETURNS trigger LANGUAGE plpgsql AS $$ DECLARE added text := ''; removed text := ''; who text := ''; BEGIN
      IF TG_OP <> 'DELETE' THEN SELECT coalesce(string_agg(id || ':' || team_id || ':' || body, ',' ORDER BY id), '') INTO added FROM new_rows; END IF;
      IF TG_OP <> 'INSERT' THEN SELECT coalesce(string_agg(id || ':' || team_id || ':' || body, ',' ORDER BY id), '') INTO removed FROM old_rows; END IF;
      IF TG_LEVEL = 'ROW' THEN who := ' ' || NEW.id; END IF;
      INSERT INTO seen (what) VALUES (TG_NAME || ' ' || TG_LEVEL || ' ' || TG_OP || who || ' [' || added || '] [' || removed || ']'); RETURN NULL; END $$;
CREATE FUNCTION note_row() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO seen (what) VALUES (TG_NAME || ' ' || TG_OP || ' ' || NEW.id); RETURN NULL; END $$;
CREATE TABLE teams (id int PRIMARY KEY) \;
CREATE TABLE docs (id int PRIMARY KEY, team_id int REFERENCES teams (id), body text NOT NULL) \;
INSERT INTO teams VALUES (1), (2) \;
INSERT INTO docs SELECT k, 1, 'b' || k FROM generate_series(1, 6) k \;
CREATE TRIGGER s_ins AFTER INSERT ON docs REFERENCING NEW TABLE AS new_rows FOR EACH STATEMENT EXECUTE FUNCTION log_tables();
CREATE TABLE teams_p (id int PRIMARY KEY) \;
CREATE TABLE docs_p (id int PRIMARY KEY, team_id int REFERENCES teams_p (id), body text NOT NULL) \;
INSERT INTO teams_p VALUES (1), (2) \;
INSERT INTO docs_p SELECT k, 1, 'b' || k FROM generate_series(1, 6) k \;
CREATE TRIGGER s_ins AFTER INSERT ON docs_p REFERENCING NEW TABLE AS new_rows FOR EACH STATEMENT EXECUTE FUNCTION log_tables();
SELECT rowbranch.enable(t) FROM unnest(ARRAY['teams', 'docs']::regclass[]) t;
SELECT rowbranch.create_branch('f');
CREATE TRIGGER r_a AFTER UPDATE ON docs FOR EACH ROW EXECUTE FUNCTION note_row() \;
CREATE TRIGGER r_b AFTER UPDATE ON docs REFERENCING OLD TABLE AS old_rows NEW TABLE AS new_rows FOR EACH ROW EXECUTE FUNCTION log_tables() \;
CREATE TRIGGER s_upd AFTER UPDATE ON docs REFERENCING OLD TABLE AS old_rows NEW TABLE AS new_rows FOR EACH STATEMENT EXECUTE FUNCTION log_tables() \;
CREATE TRIGGER s_del AFTER DELETE ON docs REFERENCING OLD TABLE AS old_rows FOR EACH STATEMENT EXECUTE FUNCTION log_tables();
CREATE TRIGGER r_a AFTER UPDATE ON docs_p FOR EACH ROW EXECUTE FUNCTION note_row() \;
CREATE TRIGGER r_b AFTER UPDATE ON docs_p REFERENCING OLD TABLE AS old_rows NEW TABLE AS new_rows FOR EACH ROW EXECUTE FUNCTION log_tables() \;
CREATE TRIGGER s_upd AFTER UPDATE ON docs_p REFERENCING OLD TABLE AS old_rows NEW TABLE AS new_rows FOR EACH STATEMENT EXECUTE FUNCTION log_tables() \;
CREATE TRIGGER s_del AFTER DELETE ON docs_p REFERENCING OLD TABLE AS old_rows FOR EACH STATEMENT EXECUTE FUNCTION log_tables();
CREATE FUNCTION storage_inserts(query text) RETURNS int LANGUAGE plpgsql AS $$ DECLARE line text; found int := 0; BEGIN FOR line IN EXECUTE 'EXPLAIN (COSTS OFF) ' || query LOOP IF strpos(line, 'Insert on data_') > 0 THEN found := found + 1; END IF; END LOOP; RETURN found; END $$;
\o
\c
SET rowbranch.branch = 'f';
SELECT storage_inserts($q$UPDATE docs SET body = body || '+' WHERE id IN (1, 2, 10)$q$);
\c
SET rowbranch.branch = 'f';
SELECT storage_inserts($q$UPDATE docs SET team_id = 2 WHERE id IN (2, 5)$q$);
\c
SET rowbranch.branch = 'f';
SELECT storage_inserts($q$UPDATE docs SET team_id = 2 WHERE id IN (3, 4) RETURNING WITH (OLD AS was) was.id$q$);
\c
SET rowbranch.branch = 'f';
SELECT storage_inserts($q$WITH w AS (DELETE FROM docs WHERE id IN (5, 11) RETURNING id) SELECT count(*) FROM w$q$);
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
INSERT INTO docs VALUES (10, 1, 'n10'), (11, 2, 'n11');
\o
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY what) || ' / ' || string_agg(split_part(what, ' ', 1), ',' ORDER BY n) FROM gone;
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO docs_p VALUES (10, 1, 'n10'), (11, 2, 'n11');
\o
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY what) || ' / ' || string_agg(split_part(what, ' ', 1), ',' ORDER BY n) FROM gone;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE docs SET body = body || '+' WHERE id IN (1, 2, 10);
\o
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY what) || ' / ' || string_agg(split_part(what, ' ', 1), ',' ORDER BY n) FROM gone;
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE docs_p SET body = body || '+' WHERE id IN (1, 2, 10);
\o
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY what) || ' / ' || string_agg(split_part(what, ' ', 1), ',' ORDER BY n) FROM gone;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE docs SET team_id = 2 WHERE id IN (2, 5);
\o
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY what) || ' / ' || string_agg(split_part(what, ' ', 1), ',' ORDER BY n) FROM gone;
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE docs_p SET team_id = 2 WHERE id IN (2, 5);
\o
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY what) || ' / ' || string_agg(split_part(what, ' ', 1), ',' ORDER BY n) FROM gone;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE docs SET team_id = 1 WHERE id IN (2, 5);
\o
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY what) || ' / ' || string_agg(split_part(what, ' ', 1), ',' ORDER BY n) FROM gone;
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE docs_p SET team_id = 1 WHERE id IN (2, 5);
\o
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY what) || ' / ' || string_agg(split_part(what, ' ', 1), ',' ORDER BY n) FROM gone;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE docs SET team_id = 2 WHERE id IN (3, 4) RETURNING WITH (OLD AS was) was.id;
\o
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY what) || ' / ' || string_agg(split_part(what, ' ', 1), ',' ORDER BY n) FROM gone;
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE docs_p SET team_id = 2 WHERE id IN (3, 4) RETURNING WITH (OLD AS was) was.id;
\o
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY what) || ' / ' || string_agg(split_part(what, ' ', 1), ',' ORDER BY n) FROM gone;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
WITH w AS (DELETE FROM docs WHERE id IN (5, 11) RETURNING id) SELECT count(*) FROM w;
\o
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY what) || ' / ' || string_agg(split_part(what, ' ', 1), ',' ORDER BY n) FROM gone;
\c
SET client_min_messages = warning;
\o /dev/null
WITH w AS (DELETE FROM docs_p WHERE id IN (5, 11) RETURNING id) SELECT count(*) FROM w;
\o
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY what) || ' / ' || string_agg(split_part(what, ' ', 1), ',' ORDER BY n) FROM gone;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
INSERT INTO docs VALUES (6, 1, 'up'), (12, 1, 'in') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body;
\o
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY what) || ' / ' || string_agg(split_part(what, ' ', 1), ',' ORDER BY n) FROM gone;
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO docs_p VALUES (6, 1, 'up'), (12, 1, 'in') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body;
\o
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY what) || ' / ' || string_agg(split_part(what, ' ', 1), ',' ORDER BY n) FROM gone;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE docs SET body = 'none' WHERE id = 99;
\o
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY what) || ' / ' || string_agg(split_part(what, ' ', 1), ',' ORDER BY n) FROM gone;
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE docs_p SET body = 'none' WHERE id = 99;
\o
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY what) || ' / ' || string_agg(split_part(what, ' ', 1), ',' ORDER BY n) FROM gone;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
MERGE INTO docs t USING (VALUES (1, NULL), (2, 'm2'), (20, 'm20')) s(id, body) ON t.id = s.id
  WHEN MATCHED AND s.body IS NULL THEN DELETE WHEN MATCHED THEN UPDATE SET body = s.body WHEN NOT MATCHED THEN INSERT VALUES (s.id, 1, s.body);
\o
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY what) || ' / ' || string_agg(split_part(what, ' ', 1), ',' ORDER BY n) FROM gone;
\c
SET client_min_messages = warning;
\o /dev/null
MERGE INTO docs_p t USING (VALUES (1, NULL), (2, 'm2'), (20, 'm20')) s(id, body) ON t.id = s.id
  WHEN MATCHED AND s.body IS NULL THEN DELETE WHEN MATCHED THEN UPDATE SET body = s.body WHEN NOT MATCHED THEN INSERT VALUES (s.id, 1, s.body);
\o
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY what) || ' / ' || string_agg(split_part(what, ' ', 1), ',' ORDER BY n) FROM gone;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || team_id || ':' || body, ',' ORDER BY id) FROM docs;
\c
SELECT string_agg(id || ':' || team_id || ':' || body, ',' ORDER BY id) FROM docs_p;
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_transition_tables;
