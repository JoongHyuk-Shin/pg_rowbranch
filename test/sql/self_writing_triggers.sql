\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, note text);
INSERT INTO shop SELECT k, 'n' || k FROM generate_series(1, 16) k;
CREATE TABLE shop_log (seq serial PRIMARY KEY, line text);
CREATE FUNCTION shop_touch() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO shop_log (line) VALUES ('before ' || TG_OP || ' ' || OLD.id::text || ' ' || NEW.note); IF NEW.note = 'touch' THEN UPDATE shop SET note = 'touched by ' || OLD.id::text WHERE id = OLD.id + 1; END IF; IF NEW.note = 'drop' THEN DELETE FROM shop WHERE id = OLD.id + 1; END IF; RETURN NEW; END $$;
CREATE FUNCTION shop_after() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO shop_log (line) VALUES ('after ' || TG_OP || ' ' || coalesce(OLD.id::text, '-') || ' ' || coalesce(NEW.note, '-')); RETURN NULL; END $$;
CREATE TRIGGER shop_b BEFORE UPDATE ON shop FOR EACH ROW EXECUTE FUNCTION shop_touch();
CREATE TRIGGER shop_a AFTER INSERT OR UPDATE OR DELETE ON shop FOR EACH ROW EXECUTE FUNCTION shop_after();
CREATE TABLE twin (id int PRIMARY KEY, note text);
INSERT INTO twin SELECT k, 'n' || k FROM generate_series(1, 16) k;
CREATE TABLE twin_log (seq serial PRIMARY KEY, line text);
CREATE FUNCTION twin_touch() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO twin_log (line) VALUES ('before ' || TG_OP || ' ' || OLD.id::text || ' ' || NEW.note); IF NEW.note = 'touch' THEN UPDATE twin SET note = 'touched by ' || OLD.id::text WHERE id = OLD.id + 1; END IF; IF NEW.note = 'drop' THEN DELETE FROM twin WHERE id = OLD.id + 1; END IF; RETURN NEW; END $$;
CREATE FUNCTION twin_after() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO twin_log (line) VALUES ('after ' || TG_OP || ' ' || coalesce(OLD.id::text, '-') || ' ' || coalesce(NEW.note, '-')); RETURN NULL; END $$;
CREATE TRIGGER twin_b BEFORE UPDATE ON twin FOR EACH ROW EXECUTE FUNCTION twin_touch();
CREATE TRIGGER twin_a AFTER INSERT OR UPDATE OR DELETE ON twin FOR EACH ROW EXECUTE FUNCTION twin_after();
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
SELECT rowbranch.enable('shop');
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.enabled;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
DELETE FROM twin_log; UPDATE twin SET note = 'still' WHERE id = 15 RETURNING id; SELECT line FROM twin_log ORDER BY seq;
\c
SET client_min_messages = warning;
DELETE FROM shop_log; UPDATE shop SET note = 'still' WHERE id = 15 RETURNING id; SELECT line FROM shop_log ORDER BY seq;
\c
SET client_min_messages = warning;
DELETE FROM twin_log; UPDATE twin SET note = 'touch' WHERE id = 1 RETURNING id; SELECT line FROM twin_log ORDER BY seq;
\c
SET client_min_messages = warning;
DELETE FROM shop_log; UPDATE shop SET note = 'touch' WHERE id = 1 RETURNING id; SELECT line FROM shop_log ORDER BY seq;
\c
SET client_min_messages = warning;
DELETE FROM twin_log; UPDATE twin SET note = 'touch' WHERE id = 7 RETURNING id; SELECT line FROM twin_log ORDER BY seq;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM shop_log; UPDATE shop SET note = 'touch' WHERE id = 7 RETURNING id; SELECT line FROM shop_log ORDER BY seq;
\c
SET client_min_messages = warning;
DELETE FROM twin_log; UPDATE twin SET note = 'drop' WHERE id = 3 RETURNING id; SELECT line FROM twin_log ORDER BY seq;
\c
SET client_min_messages = warning;
DELETE FROM shop_log; UPDATE shop SET note = 'drop' WHERE id = 3 RETURNING id; SELECT line FROM shop_log ORDER BY seq;
\c
SET client_min_messages = warning;
DELETE FROM twin_log; UPDATE twin SET note = 'drop' WHERE id = 9 RETURNING id; SELECT line FROM twin_log ORDER BY seq;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM shop_log; UPDATE shop SET note = 'drop' WHERE id = 9 RETURNING id; SELECT line FROM shop_log ORDER BY seq;
\c
SET client_min_messages = warning;
DELETE FROM twin_log; UPDATE twin SET note = 'touch' WHERE id IN (5, 13); SELECT line FROM twin_log ORDER BY line;
\c
SET client_min_messages = warning;
DELETE FROM shop_log; UPDATE shop SET note = 'touch' WHERE id IN (5, 13); SELECT line FROM shop_log ORDER BY line;
\c
SET client_min_messages = warning;
DELETE FROM twin_log; UPDATE twin SET id = 111, note = 'touch' WHERE id = 11 RETURNING id; SELECT line FROM twin_log ORDER BY seq;
\c
SET client_min_messages = warning;
DELETE FROM shop_log; UPDATE shop SET id = 111, note = 'touch' WHERE id = 11 RETURNING id; SELECT line FROM shop_log ORDER BY seq;
\c
SET client_min_messages = warning;
SELECT id, note FROM twin WHERE id IN (1, 2, 3, 4, 5, 6, 11, 12, 13, 14, 15, 111) ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, note FROM shop WHERE id IN (1, 2, 3, 4, 5, 6, 11, 12, 13, 14, 15, 111) ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, note FROM twin WHERE id IN (7, 8, 9, 10) ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, note FROM shop WHERE id IN (7, 8, 9, 10) ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.merge('f');
\o
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM twin r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shop r ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE shop_log, twin, twin_log, shop;
DROP SEQUENCE IF EXISTS shop_log_seq_seq, twin_log_seq_seq;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP FUNCTION shop_touch(), shop_after(), twin_touch(), twin_after();
