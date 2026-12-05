\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, note text);
INSERT INTO shop SELECT k, 'n' || k FROM generate_series(1, 9) k;
CREATE TABLE shop_log (seq serial PRIMARY KEY, line text);
CREATE FUNCTION shop_before() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO shop_log (line) VALUES ('before ' || TG_OP || ' ' || coalesce(OLD.id::text, '-') || ' ' || coalesce(NEW.id::text, '-')); IF TG_OP = 'DELETE' THEN RETURN OLD; END IF; RETURN NEW; END $$;
CREATE FUNCTION shop_after() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO shop_log (line) VALUES (TG_NAME || ' ' || TG_OP || ' ' || coalesce(OLD.id::text, '-') || ' ' || coalesce(NEW.id::text, '-')); RETURN NULL; END $$;
CREATE TRIGGER shop_b BEFORE INSERT OR UPDATE OR DELETE ON shop FOR EACH ROW EXECUTE FUNCTION shop_before();
CREATE TRIGGER shop_a AFTER INSERT OR UPDATE OR DELETE ON shop FOR EACH ROW EXECUTE FUNCTION shop_after();
CREATE TRIGGER shop_k AFTER UPDATE OF id ON shop FOR EACH ROW EXECUTE FUNCTION shop_after();
CREATE TABLE twin (id int PRIMARY KEY, note text);
INSERT INTO twin SELECT k, 'n' || k FROM generate_series(1, 9) k;
CREATE TABLE twin_log (seq serial PRIMARY KEY, line text);
CREATE FUNCTION twin_before() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO twin_log (line) VALUES ('before ' || TG_OP || ' ' || coalesce(OLD.id::text, '-') || ' ' || coalesce(NEW.id::text, '-')); IF TG_OP = 'DELETE' THEN RETURN OLD; END IF; RETURN NEW; END $$;
CREATE FUNCTION twin_after() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO twin_log (line) VALUES (TG_NAME || ' ' || TG_OP || ' ' || coalesce(OLD.id::text, '-') || ' ' || coalesce(NEW.id::text, '-')); RETURN NULL; END $$;
CREATE TRIGGER twin_b BEFORE INSERT OR UPDATE OR DELETE ON twin FOR EACH ROW EXECUTE FUNCTION twin_before();
CREATE TRIGGER twin_a AFTER INSERT OR UPDATE OR DELETE ON twin FOR EACH ROW EXECUTE FUNCTION twin_after();
CREATE TRIGGER twin_k AFTER UPDATE OF id ON twin FOR EACH ROW EXECUTE FUNCTION twin_after();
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
DELETE FROM twin_log; UPDATE twin SET id = 70 WHERE id = 7 RETURNING id; SELECT line FROM twin_log ORDER BY seq;
\c
SET client_min_messages = warning;
DELETE FROM shop_log; UPDATE shop SET id = 70 WHERE id = 7 RETURNING id; SELECT line FROM shop_log ORDER BY seq;
\c
SET client_min_messages = warning;
DELETE FROM twin_log; UPDATE twin SET id = 71, note = 'moved' WHERE id = 1 RETURNING id, note; SELECT line FROM twin_log ORDER BY seq;
\c
SET client_min_messages = warning;
DELETE FROM shop_log; UPDATE shop SET id = 71, note = 'moved' WHERE id = 1 RETURNING id, note; SELECT line FROM shop_log ORDER BY seq;
\c
SET client_min_messages = warning;
DELETE FROM twin_log; UPDATE twin SET id = 80 WHERE id = 8 RETURNING id; SELECT line FROM twin_log ORDER BY seq;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM shop_log; UPDATE shop SET id = 80 WHERE id = 8 RETURNING id; SELECT line FROM shop_log ORDER BY seq;
\c
SET client_min_messages = warning;
DELETE FROM twin_log; UPDATE twin SET id = id + 0 WHERE id = 9; SELECT line FROM twin_log ORDER BY seq;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM shop_log; UPDATE shop SET id = id + 0 WHERE id = 9; SELECT line FROM shop_log ORDER BY seq;
\c
SET client_min_messages = warning;
DELETE FROM twin_log; UPDATE twin SET note = 'plain' WHERE id = 2; SELECT line FROM twin_log ORDER BY seq;
\c
SET client_min_messages = warning;
DELETE FROM shop_log; UPDATE shop SET note = 'plain' WHERE id = 2; SELECT line FROM shop_log ORDER BY seq;
\c
SET client_min_messages = warning;
DELETE FROM twin_log; INSERT INTO twin VALUES (1001, 'f'); DELETE FROM twin WHERE id = 3; SELECT line FROM twin_log ORDER BY seq;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM shop_log; INSERT INTO shop VALUES (1001, 'f'); DELETE FROM shop WHERE id = 3; SELECT line FROM shop_log ORDER BY seq;
\c
SET client_min_messages = warning;
DELETE FROM twin_log; UPDATE twin SET id = 72 WHERE id = 70; SELECT line FROM twin_log ORDER BY seq;
\c
SET client_min_messages = warning;
DELETE FROM shop_log; UPDATE shop SET id = 72 WHERE id = 70; SELECT line FROM shop_log ORDER BY seq;
\c
SET client_min_messages = warning;
DELETE FROM twin_log; UPDATE twin SET id = 5 WHERE id = 4;
\c
SET client_min_messages = warning;
DELETE FROM shop_log; UPDATE shop SET id = 5 WHERE id = 4;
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
DROP FUNCTION shop_before(), shop_after(), twin_before(), twin_after();
