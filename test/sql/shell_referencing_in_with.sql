\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_referencing_in_with;
CREATE DATABASE rb_referencing_in_with;
\c rb_referencing_in_with :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE log (n serial, line text);
CREATE FUNCTION seen() RETURNS trigger LANGUAGE plpgsql AS $$ DECLARE w text := '-'; n text := '-'; BEGIN
      IF TG_OP <> 'INSERT' THEN SELECT coalesce(string_agg(id || ':' || note, ',' ORDER BY id), '') INTO w FROM was; END IF;
      IF TG_OP <> 'DELETE' THEN SELECT coalesce(string_agg(id || ':' || note, ',' ORDER BY id), '') INTO n FROM now; END IF;
      INSERT INTO log (line) VALUES (TG_NAME || ' ' || CASE WHEN TG_LEVEL = 'ROW' THEN coalesce(NEW.id, OLD.id)::text ELSE '' END
        || ' was ' || w || ' now ' || n); RETURN NULL; END $$;
CREATE TABLE shop (id int PRIMARY KEY, note text) \;
INSERT INTO shop SELECT k, 'n' || k FROM generate_series(1, 12) k \;
CREATE TABLE other (id int PRIMARY KEY, note text) \;
INSERT INTO other SELECT k, 'o' || k FROM generate_series(1, 12) k \;
CREATE TABLE stock (id int PRIMARY KEY, note text) \;
INSERT INTO stock SELECT k, 's' || k FROM generate_series(1, 4) k \;
CREATE TRIGGER ru AFTER UPDATE ON shop REFERENCING OLD TABLE AS was NEW TABLE AS now FOR EACH ROW EXECUTE FUNCTION seen() \;
CREATE TRIGGER ri AFTER INSERT ON shop REFERENCING NEW TABLE AS now FOR EACH ROW EXECUTE FUNCTION seen() \;
CREATE TRIGGER rd AFTER DELETE ON shop REFERENCING OLD TABLE AS was FOR EACH ROW EXECUTE FUNCTION seen() \;
CREATE TRIGGER su AFTER UPDATE ON stock REFERENCING OLD TABLE AS was NEW TABLE AS now FOR EACH STATEMENT EXECUTE FUNCTION seen() \;
CREATE TRIGGER si AFTER INSERT ON stock REFERENCING NEW TABLE AS now FOR EACH STATEMENT EXECUTE FUNCTION seen();
CREATE TABLE shop_p (id int PRIMARY KEY, note text) \;
INSERT INTO shop_p SELECT k, 'n' || k FROM generate_series(1, 12) k \;
CREATE TABLE other_p (id int PRIMARY KEY, note text) \;
INSERT INTO other_p SELECT k, 'o' || k FROM generate_series(1, 12) k \;
CREATE TABLE stock_p (id int PRIMARY KEY, note text) \;
INSERT INTO stock_p SELECT k, 's' || k FROM generate_series(1, 4) k \;
CREATE TRIGGER ru AFTER UPDATE ON shop_p REFERENCING OLD TABLE AS was NEW TABLE AS now FOR EACH ROW EXECUTE FUNCTION seen() \;
CREATE TRIGGER ri AFTER INSERT ON shop_p REFERENCING NEW TABLE AS now FOR EACH ROW EXECUTE FUNCTION seen() \;
CREATE TRIGGER rd AFTER DELETE ON shop_p REFERENCING OLD TABLE AS was FOR EACH ROW EXECUTE FUNCTION seen() \;
CREATE TRIGGER su AFTER UPDATE ON stock_p REFERENCING OLD TABLE AS was NEW TABLE AS now FOR EACH STATEMENT EXECUTE FUNCTION seen() \;
CREATE TRIGGER si AFTER INSERT ON stock_p REFERENCING NEW TABLE AS now FOR EACH STATEMENT EXECUTE FUNCTION seen();
SELECT rowbranch.enable(t) FROM unnest(ARRAY['shop', 'other', 'stock']::regclass[]) t;
SELECT rowbranch.create_branch('f');
\o
\c
SELECT count(*) FROM rowbranch.enabled;
\c
SET rowbranch.branch = 'main';
WITH up AS (INSERT INTO shop_p AS u VALUES (1, 'up'), (20, 'new') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id) SELECT count(*) FROM up;
\c
WITH gone AS (DELETE FROM log RETURNING n, line) SELECT string_agg(line, ' | ' ORDER BY n) FROM gone;
\c
SET rowbranch.branch = 'main';
WITH up AS (INSERT INTO shop AS u VALUES (1, 'up'), (20, 'new') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id) SELECT count(*) FROM up;
\c
WITH gone AS (DELETE FROM log RETURNING n, line) SELECT string_agg(line, ' | ' ORDER BY n) FROM gone;
\c
SET rowbranch.branch = 'main';
WITH up AS (INSERT INTO shop_p AS u VALUES (2, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id) SELECT count(*) FROM up;
\c
WITH gone AS (DELETE FROM log RETURNING n, line) SELECT string_agg(line, ' | ' ORDER BY n) FROM gone;
\c
SET rowbranch.branch = 'f';
WITH up AS (INSERT INTO shop AS u VALUES (2, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id) SELECT count(*) FROM up;
\c
WITH gone AS (DELETE FROM log RETURNING n, line) SELECT string_agg(line, ' | ' ORDER BY n) FROM gone;
\c
SET rowbranch.branch = 'main';
WITH up AS (INSERT INTO shop_p AS u VALUES (10, 'f') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id) UPDATE other_p SET note = 'seen' WHERE id IN (SELECT id FROM up) RETURNING id;
\c
WITH gone AS (DELETE FROM log RETURNING n, line) SELECT string_agg(line, ' | ' ORDER BY n) FROM gone;
\c
SET rowbranch.branch = 'f';
WITH up AS (INSERT INTO shop AS u VALUES (10, 'f') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id) UPDATE other SET note = 'seen' WHERE id IN (SELECT id FROM up) RETURNING id;
\c
WITH gone AS (DELETE FROM log RETURNING n, line) SELECT string_agg(line, ' | ' ORDER BY n) FROM gone;
\c
SET rowbranch.branch = 'main';
WITH up AS (INSERT INTO shop_p AS u VALUES (3, 'w') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id) INSERT INTO other_p SELECT id + 100, 'i' FROM up RETURNING id;
\c
WITH gone AS (DELETE FROM log RETURNING n, line) SELECT string_agg(line, ' | ' ORDER BY n) FROM gone;
\c
SET rowbranch.branch = 'main';
WITH up AS (INSERT INTO shop AS u VALUES (3, 'w') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id) INSERT INTO other SELECT id + 100, 'i' FROM up RETURNING id;
\c
WITH gone AS (DELETE FROM log RETURNING n, line) SELECT string_agg(line, ' | ' ORDER BY n) FROM gone;
\c
SET rowbranch.branch = 'main';
WITH up AS (INSERT INTO shop_p VALUES (22, 'x'), (4, 'y') ON CONFLICT (id) DO NOTHING RETURNING id) SELECT count(*) FROM up;
\c
WITH gone AS (DELETE FROM log RETURNING n, line) SELECT string_agg(line, ' | ' ORDER BY n) FROM gone;
\c
SET rowbranch.branch = 'main';
WITH up AS (INSERT INTO shop VALUES (22, 'x'), (4, 'y') ON CONFLICT (id) DO NOTHING RETURNING id) SELECT count(*) FROM up;
\c
WITH gone AS (DELETE FROM log RETURNING n, line) SELECT string_agg(line, ' | ' ORDER BY n) FROM gone;
\c
SET rowbranch.branch = 'main';
WITH a AS (UPDATE shop_p SET note = 'a' WHERE id = 7 RETURNING id), b AS (INSERT INTO shop_p AS u VALUES (8, 'b') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id) SELECT (SELECT count(*) FROM a) + (SELECT count(*) FROM b);
\c
WITH gone AS (DELETE FROM log RETURNING n, line) SELECT string_agg(line, ' | ' ORDER BY n) FROM gone;
\c
SET rowbranch.branch = 'main';
WITH a AS (UPDATE shop SET note = 'a' WHERE id = 7 RETURNING id), b AS (INSERT INTO shop AS u VALUES (8, 'b') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id) SELECT (SELECT count(*) FROM a) + (SELECT count(*) FROM b);
\c
WITH gone AS (DELETE FROM log RETURNING n, line) SELECT string_agg(line, ' | ' ORDER BY n) FROM gone;
\c
SET rowbranch.branch = 'main';
WITH a AS (INSERT INTO shop_p AS u VALUES (9, 'a') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id), b AS (INSERT INTO shop_p AS u VALUES (25, 'b') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id) SELECT (SELECT count(*) FROM a) + (SELECT count(*) FROM b);
\c
WITH gone AS (DELETE FROM log RETURNING n, line) SELECT string_agg(line, ' | ' ORDER BY n) FROM gone;
\c
SET rowbranch.branch = 'main';
WITH a AS (INSERT INTO shop AS u VALUES (9, 'a') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id), b AS (INSERT INTO shop AS u VALUES (25, 'b') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id) SELECT (SELECT count(*) FROM a) + (SELECT count(*) FROM b);
\c
WITH gone AS (DELETE FROM log RETURNING n, line) SELECT string_agg(line, ' | ' ORDER BY n) FROM gone;
\c
SET rowbranch.branch = 'main';
WITH d AS (DELETE FROM shop_p WHERE id IN (5, 11) RETURNING id) SELECT count(*) FROM d;
\c
WITH gone AS (DELETE FROM log RETURNING n, line) SELECT string_agg(line, ' | ' ORDER BY n) FROM gone;
\c
SET rowbranch.branch = 'f';
WITH d AS (DELETE FROM shop WHERE id IN (5, 11) RETURNING id) SELECT count(*) FROM d;
\c
WITH gone AS (DELETE FROM log RETURNING n, line) SELECT string_agg(line, ' | ' ORDER BY n) FROM gone;
\c
SET rowbranch.branch = 'main';
WITH m AS (MERGE INTO shop_p t USING (VALUES (6, 'm'), (24, 'm')) s(id, note) ON t.id = s.id
  WHEN MATCHED THEN UPDATE SET note = s.note WHEN NOT MATCHED THEN INSERT VALUES (s.id, s.note) RETURNING t.id) SELECT count(*) FROM m;
\c
WITH gone AS (DELETE FROM log RETURNING n, line) SELECT string_agg(line, ' | ' ORDER BY n) FROM gone;
\c
SET rowbranch.branch = 'main';
WITH m AS (MERGE INTO shop t USING (VALUES (6, 'm'), (24, 'm')) s(id, note) ON t.id = s.id
  WHEN MATCHED THEN UPDATE SET note = s.note WHEN NOT MATCHED THEN INSERT VALUES (s.id, s.note) RETURNING t.id) SELECT count(*) FROM m;
\c
WITH gone AS (DELETE FROM log RETURNING n, line) SELECT string_agg(line, ' | ' ORDER BY n) FROM gone;
\c
SET rowbranch.branch = 'main';
WITH up AS (INSERT INTO stock_p AS u VALUES (1, 'up'), (9, 'new') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id) SELECT count(*) FROM up;
\c
WITH gone AS (DELETE FROM log RETURNING n, line) SELECT string_agg(line, ' | ' ORDER BY n) FROM gone;
\c
SET rowbranch.branch = 'main';
WITH up AS (INSERT INTO stock AS u VALUES (1, 'up'), (9, 'new') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id) SELECT count(*) FROM up;
\c
WITH gone AS (DELETE FROM log RETURNING n, line) SELECT string_agg(line, ' | ' ORDER BY n) FROM gone;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.merge('f');
\o
\c
SELECT string_agg(id || ':' || note, ',' ORDER BY id) FROM shop;
\c
SELECT string_agg(id || ':' || note, ',' ORDER BY id) FROM shop_p;
\c
SELECT string_agg(id || ':' || note, ',' ORDER BY id) FROM other;
\c
SELECT string_agg(id || ':' || note, ',' ORDER BY id) FROM other_p;
\c
SELECT string_agg(id || ':' || note, ',' ORDER BY id) FROM stock;
\c
SELECT string_agg(id || ':' || note, ',' ORDER BY id) FROM stock_p;
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_referencing_in_with;
