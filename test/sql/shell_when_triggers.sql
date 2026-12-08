\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_when_triggers;
CREATE DATABASE rb_when_triggers;
\c rb_when_triggers :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE log (tbl text, what text, id int, body text);
CREATE FUNCTION is_big(k int) RETURNS boolean LANGUAGE sql AS 'SELECT k >= 3';
CREATE FUNCTION logit() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
  INSERT INTO log VALUES (TG_TABLE_NAME, TG_NAME || ' ' || TG_OP, coalesce(NEW.id, OLD.id), coalesce(NEW.body, OLD.body)); RETURN NULL; END $$;
CREATE FUNCTION stamp() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN NEW.note := coalesce(NEW.note, '') || TG_ARGV[0]; RETURN NEW; END $$;
CREATE FUNCTION bump() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN NEW.rev := OLD.rev + 1; RETURN NEW; END $$;
CREATE TABLE items (junk int, id int PRIMARY KEY, code text UNIQUE, body text NOT NULL, rev int NOT NULL DEFAULT 0, note text,
  g int GENERATED ALWAYS AS (length(body)) STORED);
ALTER TABLE items DROP COLUMN junk;
CREATE TABLE items_f (LIKE items INCLUDING ALL);
CREATE TABLE items_main (LIKE items INCLUDING ALL);
CREATE TABLE gens (id int PRIMARY KEY, body text NOT NULL, note text, g int GENERATED ALWAYS AS (length(body)) STORED, rb_mark text);
CREATE TABLE gens_f (LIKE gens INCLUDING ALL);
INSERT INTO items (id, code, body) SELECT k, 'c' || k, 'b' || k FROM generate_series(1, 9) k;
INSERT INTO items_f SELECT id, code, body FROM items;
INSERT INTO items_main SELECT id, code, body FROM items;
INSERT INTO gens (id, body) SELECT k, 'b' || k FROM generate_series(1, 4) k;
INSERT INTO gens_f SELECT id, body FROM gens;
\set t items
CREATE TRIGGER w_whole AFTER UPDATE ON :t FOR EACH ROW WHEN (OLD.* IS DISTINCT FROM NEW.*) EXECUTE FUNCTION logit();
CREATE TRIGGER of_code AFTER UPDATE OF code ON :t FOR EACH ROW EXECUTE FUNCTION logit();
CREATE TRIGGER of_g AFTER UPDATE OF g ON :t FOR EACH ROW EXECUTE FUNCTION logit();
CREATE TRIGGER w_sql BEFORE UPDATE ON :t FOR EACH ROW WHEN (is_big(NEW.id)) EXECUTE FUNCTION stamp('+');
CREATE TRIGGER bump_body BEFORE UPDATE OF body, code ON :t FOR EACH ROW EXECUTE FUNCTION bump();
CREATE TRIGGER w_ins AFTER INSERT ON :t FOR EACH ROW WHEN (NEW.g > 3) EXECUTE FUNCTION logit();
CREATE TRIGGER w_del BEFORE DELETE ON :t FOR EACH ROW WHEN (OLD.note IS NOT NULL) EXECUTE FUNCTION logit();
\set t items_f
CREATE TRIGGER w_whole AFTER UPDATE ON :t FOR EACH ROW WHEN (OLD.* IS DISTINCT FROM NEW.*) EXECUTE FUNCTION logit();
CREATE TRIGGER of_code AFTER UPDATE OF code ON :t FOR EACH ROW EXECUTE FUNCTION logit();
CREATE TRIGGER of_g AFTER UPDATE OF g ON :t FOR EACH ROW EXECUTE FUNCTION logit();
CREATE TRIGGER w_sql BEFORE UPDATE ON :t FOR EACH ROW WHEN (is_big(NEW.id)) EXECUTE FUNCTION stamp('+');
CREATE TRIGGER bump_body BEFORE UPDATE OF body, code ON :t FOR EACH ROW EXECUTE FUNCTION bump();
CREATE TRIGGER w_ins AFTER INSERT ON :t FOR EACH ROW WHEN (NEW.g > 3) EXECUTE FUNCTION logit();
CREATE TRIGGER w_del BEFORE DELETE ON :t FOR EACH ROW WHEN (OLD.note IS NOT NULL) EXECUTE FUNCTION logit();
\set t items_main
CREATE TRIGGER w_whole AFTER UPDATE ON :t FOR EACH ROW WHEN (OLD.* IS DISTINCT FROM NEW.*) EXECUTE FUNCTION logit();
CREATE TRIGGER of_code AFTER UPDATE OF code ON :t FOR EACH ROW EXECUTE FUNCTION logit();
CREATE TRIGGER of_g AFTER UPDATE OF g ON :t FOR EACH ROW EXECUTE FUNCTION logit();
CREATE TRIGGER w_sql BEFORE UPDATE ON :t FOR EACH ROW WHEN (is_big(NEW.id)) EXECUTE FUNCTION stamp('+');
CREATE TRIGGER bump_body BEFORE UPDATE OF body, code ON :t FOR EACH ROW EXECUTE FUNCTION bump();
CREATE TRIGGER w_ins AFTER INSERT ON :t FOR EACH ROW WHEN (NEW.g > 3) EXECUTE FUNCTION logit();
CREATE TRIGGER w_del BEFORE DELETE ON :t FOR EACH ROW WHEN (OLD.note IS NOT NULL) EXECUTE FUNCTION logit();
\set t gens
CREATE TRIGGER of_g AFTER UPDATE OF g ON :t FOR EACH ROW EXECUTE FUNCTION logit();
CREATE TRIGGER w_note AFTER UPDATE ON :t FOR EACH ROW WHEN (NEW.note IS NOT NULL AND NEW IS NOT NULL) EXECUTE FUNCTION logit();
CREATE TRIGGER of_mark AFTER UPDATE OF rb_mark ON :t FOR EACH ROW EXECUTE FUNCTION logit();
\set t gens_f
CREATE TRIGGER of_g AFTER UPDATE OF g ON :t FOR EACH ROW EXECUTE FUNCTION logit();
CREATE TRIGGER w_note AFTER UPDATE ON :t FOR EACH ROW WHEN (NEW.note IS NOT NULL AND NEW IS NOT NULL) EXECUTE FUNCTION logit();
CREATE TRIGGER of_mark AFTER UPDATE OF rb_mark ON :t FOR EACH ROW EXECUTE FUNCTION logit();
SELECT rowbranch.enable(t) FROM unnest(ARRAY['items', 'gens']::regclass[]) t;
\o
\c
SELECT count(*) FROM rowbranch.enabled;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f');
\o
\c
UPDATE items_f SET code = code || 'x' WHERE id = 1 RETURNING rev, note;
\c
SET rowbranch.branch = 'f';
UPDATE items SET code = code || 'x' WHERE id = 1 RETURNING rev, note;
\c
UPDATE items_f SET code = code WHERE id = 2 RETURNING rev, note;
\c
SET rowbranch.branch = 'f';
UPDATE items SET code = code WHERE id = 2 RETURNING rev, note;
\c
UPDATE items_f SET body = body || '!' WHERE id = 3 RETURNING rev, note, g;
\c
SET rowbranch.branch = 'f';
UPDATE items SET body = body || '!' WHERE id = 3 RETURNING rev, note, g;
\c
UPDATE items_f SET note = 'n' WHERE id = 4 RETURNING rev, note;
\c
SET rowbranch.branch = 'f';
UPDATE items SET note = 'n' WHERE id = 4 RETURNING rev, note;
\c
UPDATE items_f SET note = note WHERE id = 4 RETURNING rev, note;
\c
SET rowbranch.branch = 'f';
UPDATE items SET note = note WHERE id = 4 RETURNING rev, note;
\c
UPDATE items_main SET code = code || 'x' WHERE id = 1 RETURNING rev, note;
\c
SET rowbranch.branch = 'main';
UPDATE items SET code = code || 'x' WHERE id = 1 RETURNING rev, note;
\c
UPDATE items_main SET code = code WHERE id = 2 RETURNING rev, note;
\c
SET rowbranch.branch = 'main';
UPDATE items SET code = code WHERE id = 2 RETURNING rev, note;
\c
UPDATE items_main SET body = body || '!' WHERE id = 3 RETURNING rev, note, g;
\c
SET rowbranch.branch = 'main';
UPDATE items SET body = body || '!' WHERE id = 3 RETURNING rev, note, g;
\c
UPDATE items_main SET note = 'n' WHERE id = 4 RETURNING rev, note;
\c
SET rowbranch.branch = 'main';
UPDATE items SET note = 'n' WHERE id = 4 RETURNING rev, note;
\c
UPDATE items_main SET note = note WHERE id = 4 RETURNING rev, note;
\c
SET rowbranch.branch = 'main';
UPDATE items SET note = note WHERE id = 4 RETURNING rev, note;
\c
MERGE INTO items_f USING (VALUES (5)) v(k) ON id = k WHEN MATCHED THEN UPDATE SET body = 'm' RETURNING rev, note;
\c
SET rowbranch.branch = 'f';
MERGE INTO items USING (VALUES (5)) v(k) ON id = k WHEN MATCHED THEN UPDATE SET body = 'm' RETURNING rev, note;
\c
MERGE INTO items_f USING (VALUES (6), (7)) v(k) ON id = k WHEN MATCHED AND k = 6 THEN UPDATE SET note = 'm6' WHEN MATCHED THEN UPDATE SET code = 'm7' RETURNING id, rev, note \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
MERGE INTO items USING (VALUES (6), (7)) v(k) ON id = k WHEN MATCHED AND k = 6 THEN UPDATE SET note = 'm6' WHEN MATCHED THEN UPDATE SET code = 'm7' RETURNING id, rev, note \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
UPDATE items_f SET id = id + 100 WHERE id = 8 RETURNING id, rev, note;
\c
SET rowbranch.branch = 'f';
UPDATE items SET id = id + 100 WHERE id = 8 RETURNING id, rev, note;
\c
UPDATE items_f t SET body = t.body || '?' FROM (VALUES (9)) v(k) WHERE t.id = v.k RETURNING t.rev, t.note;
\c
SET rowbranch.branch = 'f';
UPDATE items t SET body = t.body || '?' FROM (VALUES (9)) v(k) WHERE t.id = v.k RETURNING t.rev, t.note;
\c
INSERT INTO items_f (id, code, body) VALUES (20, 'c20', 'bb'), (21, 'c21', 'bbbb') RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
INSERT INTO items (id, code, body) VALUES (20, 'c20', 'bb'), (21, 'c21', 'bbbb') RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
DELETE FROM items_f WHERE id IN (2, 4, 20) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
DELETE FROM items WHERE id IN (2, 4, 20) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
UPDATE gens_f SET note = 'x' WHERE id = 1 RETURNING g;
\c
SET rowbranch.branch = 'f';
UPDATE gens SET note = 'x' WHERE id = 1 RETURNING g;
\c
UPDATE gens_f SET body = body WHERE id = 2 RETURNING g;
\c
SET rowbranch.branch = 'f';
UPDATE gens SET body = body WHERE id = 2 RETURNING g;
\c
UPDATE gens_f SET body = 'longer', note = 'y' WHERE id = 3 RETURNING g;
\c
SET rowbranch.branch = 'f';
UPDATE gens SET body = 'longer', note = 'y' WHERE id = 3 RETURNING g;
\c
UPDATE gens_f SET note = NULL WHERE id = 3 RETURNING g;
\c
SET rowbranch.branch = 'f';
UPDATE gens SET note = NULL WHERE id = 3 RETURNING g;
\c
UPDATE gens_f SET rb_mark = 'm' WHERE id = 4 RETURNING g;
\c
SET rowbranch.branch = 'f';
UPDATE gens SET rb_mark = 'm' WHERE id = 4 RETURNING g;
\c
SELECT id, code, body, rev, note, g FROM items_f ORDER BY id;
\c
SET rowbranch.branch = 'f';
SELECT id, code, body, rev, note, g FROM items ORDER BY id;
\c
SELECT id, code, body, rev, note, g FROM items_main ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT id, code, body, rev, note, g FROM items ORDER BY id;
\c
SELECT what || ' ' || id || ' ' || body || ' ' || count(*) FROM log WHERE tbl IN ('items', 'gens') GROUP BY what, id, body ORDER BY 1;
\c
SELECT what || ' ' || id || ' ' || body || ' ' || count(*) FROM log WHERE tbl IN ('items_f', 'items_main', 'gens_f') GROUP BY what, id, body ORDER BY 1;
\c
SELECT count(*) FROM log WHERE tbl = 'gens' AND what = 'of_g UPDATE';
\c
CREATE TRIGGER x BEFORE UPDATE ON items FOR EACH ROW WHEN (NEW.rb_seq > 0) EXECUTE FUNCTION stamp('x');
\c
CREATE TRIGGER x AFTER UPDATE OF rb_dead ON items FOR EACH ROW EXECUTE FUNCTION logit();
\c
SELECT count(*) FROM pg_trigger WHERE tgname = 'x';
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.drop_branch('f');
CREATE TABLE teams (id int PRIMARY KEY);
CREATE TABLE members (id int PRIMARY KEY, team_id int REFERENCES teams ON UPDATE CASCADE ON DELETE SET NULL, body text);
CREATE TABLE teams_k (id int PRIMARY KEY);
CREATE TABLE members_k (id int PRIMARY KEY, team_id int REFERENCES teams_k ON UPDATE CASCADE ON DELETE SET NULL, body text);
INSERT INTO teams VALUES (1), (2), (3);
INSERT INTO teams_k SELECT id FROM teams;
INSERT INTO members VALUES (10, 1, 'm10'), (20, 2, 'm20'), (21, 2, 'm21'), (30, 3, 'm30');
INSERT INTO members_k SELECT * FROM members;
SELECT rowbranch.enable(t) FROM unnest(ARRAY['teams', 'members']::regclass[]) t;
SELECT rowbranch.create_branch('k');
\set t members
CREATE TRIGGER of_team AFTER UPDATE OF team_id ON :t FOR EACH ROW EXECUTE FUNCTION logit();
CREATE TRIGGER of_body AFTER UPDATE OF body ON :t FOR EACH ROW EXECUTE FUNCTION logit();
CREATE TRIGGER w_null AFTER UPDATE ON :t FOR EACH ROW WHEN (NEW.team_id IS NULL) EXECUTE FUNCTION logit();
\set t members_k
CREATE TRIGGER of_team AFTER UPDATE OF team_id ON :t FOR EACH ROW EXECUTE FUNCTION logit();
CREATE TRIGGER of_body AFTER UPDATE OF body ON :t FOR EACH ROW EXECUTE FUNCTION logit();
CREATE TRIGGER w_null AFTER UPDATE ON :t FOR EACH ROW WHEN (NEW.team_id IS NULL) EXECUTE FUNCTION logit();
\o
\c
UPDATE teams_k SET id = 20 WHERE id = 2 RETURNING id;
\c
SET rowbranch.branch = 'k';
UPDATE teams SET id = 20 WHERE id = 2 RETURNING id;
\c
DELETE FROM teams_k WHERE id = 3 RETURNING id;
\c
SET rowbranch.branch = 'k';
DELETE FROM teams WHERE id = 3 RETURNING id;
\c
SELECT id, team_id, body FROM members_k ORDER BY id;
\c
SET rowbranch.branch = 'k';
SELECT id, team_id, body FROM members ORDER BY id;
\c
SELECT what || ' ' || id FROM log WHERE tbl = 'members' ORDER BY 1;
\c
SELECT what || ' ' || id FROM log WHERE tbl = 'members_k' ORDER BY 1;
\c
SELECT string_agg(what || ' ' || id, ', ' ORDER BY what, id) FROM log WHERE tbl = 'members_k';
\c :"testdb" :"boot"
DROP DATABASE rb_when_triggers;
\c :"testdb" :"boot"
SET client_min_messages = warning;
