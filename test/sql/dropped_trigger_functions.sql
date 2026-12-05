\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, note text);
INSERT INTO shop SELECT k, 'n' || k FROM generate_series(1, 8) k;
CREATE TABLE shop_log (seq serial PRIMARY KEY, line text);
CREATE FUNCTION shop_before() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO shop_log (line) VALUES ('before ' || TG_OP || ' ' || TG_LEVEL); RETURN NEW; END $$;
CREATE FUNCTION shop_after() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO shop_log (line) VALUES ('after ' || TG_OP || ' ' || TG_LEVEL); RETURN NULL; END $$;
CREATE TRIGGER shop_b BEFORE INSERT OR UPDATE ON shop FOR EACH ROW EXECUTE FUNCTION shop_before();
CREATE TRIGGER shop_a AFTER INSERT OR UPDATE OR DELETE ON shop FOR EACH ROW EXECUTE FUNCTION shop_after();
CREATE TRIGGER shop_s AFTER INSERT ON shop FOR EACH STATEMENT EXECUTE FUNCTION shop_after();
CREATE TABLE twin (id int PRIMARY KEY, note text);
INSERT INTO twin SELECT k, 'n' || k FROM generate_series(1, 8) k;
CREATE TABLE twin_log (seq serial PRIMARY KEY, line text);
CREATE FUNCTION twin_before() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO twin_log (line) VALUES ('before ' || TG_OP || ' ' || TG_LEVEL); RETURN NEW; END $$;
CREATE FUNCTION twin_after() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO twin_log (line) VALUES ('after ' || TG_OP || ' ' || TG_LEVEL); RETURN NULL; END $$;
CREATE TRIGGER twin_b BEFORE INSERT OR UPDATE ON twin FOR EACH ROW EXECUTE FUNCTION twin_before();
CREATE TRIGGER twin_a AFTER INSERT OR UPDATE OR DELETE ON twin FOR EACH ROW EXECUTE FUNCTION twin_after();
CREATE TRIGGER twin_s AFTER INSERT ON twin FOR EACH STATEMENT EXECUTE FUNCTION twin_after();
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
COMMENT ON TRIGGER twin_b ON twin IS 'twin before';
\c
SET client_min_messages = warning;
COMMENT ON TRIGGER shop_b ON shop IS 'shop before';
\c
SET client_min_messages = warning;
SELECT count(*) FROM pg_description WHERE description = 'twin before';
\c
SET client_min_messages = warning;
SELECT count(*) FROM pg_description WHERE description = 'shop before';
\c
SET client_min_messages = warning;
DELETE FROM twin_log; INSERT INTO twin VALUES (9, 'n9') RETURNING id; SELECT line FROM twin_log ORDER BY seq;
\c
SET client_min_messages = warning;
DELETE FROM shop_log; INSERT INTO shop VALUES (9, 'n9') RETURNING id; SELECT line FROM shop_log ORDER BY seq;
\c
SET client_min_messages = warning;
DROP FUNCTION twin_after();
\c
SET client_min_messages = warning;
DROP FUNCTION shop_after();
\c
SET client_min_messages = warning;
DROP FUNCTION twin_after() CASCADE;
\c
SET client_min_messages = warning;
DROP FUNCTION shop_after() CASCADE;
\c
SET client_min_messages = warning;
DELETE FROM twin_log; INSERT INTO twin VALUES (10, 'n10') RETURNING id; SELECT line FROM twin_log ORDER BY seq;
\c
SET client_min_messages = warning;
DELETE FROM shop_log; INSERT INTO shop VALUES (10, 'n10') RETURNING id; SELECT line FROM shop_log ORDER BY seq;
\c
SET client_min_messages = warning;
DELETE FROM twin_log; UPDATE twin SET note = 'f' WHERE id = 2 RETURNING id; SELECT line FROM twin_log ORDER BY seq;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM shop_log; UPDATE shop SET note = 'f' WHERE id = 2 RETURNING id; SELECT line FROM shop_log ORDER BY seq;
\c
SET client_min_messages = warning;
DELETE FROM twin_log; DELETE FROM twin WHERE id = 3 RETURNING id; SELECT line FROM twin_log ORDER BY seq;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM shop_log; DELETE FROM shop WHERE id = 3 RETURNING id; SELECT line FROM shop_log ORDER BY seq;
\c
SET client_min_messages = warning;
DROP FUNCTION twin_before() CASCADE;
\c
SET client_min_messages = warning;
DROP FUNCTION shop_before() CASCADE;
\c
SET client_min_messages = warning;
DELETE FROM twin_log; UPDATE twin SET note = 'm' WHERE id = 4 RETURNING id; SELECT line FROM twin_log ORDER BY seq;
\c
SET client_min_messages = warning;
DELETE FROM shop_log; UPDATE shop SET note = 'm' WHERE id = 4 RETURNING id; SELECT line FROM shop_log ORDER BY seq;
\c
SET client_min_messages = warning;
DELETE FROM twin_log; INSERT INTO twin VALUES (1011, 'f11') RETURNING id; SELECT line FROM twin_log ORDER BY seq;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM shop_log; INSERT INTO shop VALUES (1011, 'f11') RETURNING id; SELECT line FROM shop_log ORDER BY seq;
\c
SET client_min_messages = warning;
CREATE FUNCTION twin_after() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO twin_log (line) VALUES ('again ' || TG_OP || ' ' || TG_LEVEL); RETURN NULL; END $$; CREATE TRIGGER twin_a AFTER UPDATE ON twin FOR EACH ROW EXECUTE FUNCTION twin_after();
\c
SET client_min_messages = warning;
CREATE FUNCTION shop_after() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO shop_log (line) VALUES ('again ' || TG_OP || ' ' || TG_LEVEL); RETURN NULL; END $$; CREATE TRIGGER shop_a AFTER UPDATE ON shop FOR EACH ROW EXECUTE FUNCTION shop_after();
\c
SET client_min_messages = warning;
DELETE FROM twin_log; UPDATE twin SET note = 'again' WHERE id = 5 RETURNING id; SELECT line FROM twin_log ORDER BY seq;
\c
SET client_min_messages = warning;
DELETE FROM shop_log; UPDATE shop SET note = 'again' WHERE id = 5 RETURNING id; SELECT line FROM shop_log ORDER BY seq;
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
DROP FUNCTION twin_after(), shop_after();
