\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, code int, tag text UNIQUE);
INSERT INTO shop VALUES (1, 10, 'm1'), (2, 20, 'm2'), (3, 30, 'm3'), (4, 40, 'm4');
CREATE TABLE shop_log (seq serial PRIMARY KEY, line text);
CREATE FUNCTION shop_after() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO shop_log (line) VALUES ('after ' || TG_OP || ' ' || NEW.id::text || ' ' || NEW.tag); RETURN NULL; END $$;
CREATE TRIGGER shop_a AFTER INSERT OR UPDATE ON shop FOR EACH ROW EXECUTE FUNCTION shop_after();
CREATE TABLE twin (id int PRIMARY KEY, code int, tag text UNIQUE);
INSERT INTO twin VALUES (1, 10, 'm1'), (2, 20, 'm2'), (3, 30, 'm3'), (4, 40, 'm4');
CREATE TABLE twin_log (seq serial PRIMARY KEY, line text);
CREATE FUNCTION twin_after() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO twin_log (line) VALUES ('after ' || TG_OP || ' ' || NEW.id::text || ' ' || NEW.tag); RETURN NULL; END $$;
CREATE TRIGGER twin_a AFTER INSERT OR UPDATE ON twin FOR EACH ROW EXECUTE FUNCTION twin_after();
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
DELETE FROM twin_log; WITH a AS (INSERT INTO twin VALUES (1120, 120, 'm3') ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO twin VALUES (1121, 121, 'z') ON CONFLICT (id) DO NOTHING RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM shop_log; WITH a AS (INSERT INTO shop VALUES (1120, 120, 'm3') ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO shop VALUES (1121, 121, 'z') ON CONFLICT (id) DO NOTHING RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b);
\c
SET client_min_messages = warning;
DELETE FROM twin_log; WITH a AS (INSERT INTO twin VALUES (130, 130, 'm2') ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO twin VALUES (131, 131, 'y') ON CONFLICT (id) DO NOTHING RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b);
\c
SET client_min_messages = warning;
DELETE FROM shop_log; WITH a AS (INSERT INTO shop VALUES (130, 130, 'm2') ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO shop VALUES (131, 131, 'y') ON CONFLICT (id) DO NOTHING RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b);
\c
SET client_min_messages = warning;
DELETE FROM twin_log; WITH a AS (INSERT INTO twin VALUES (1140, 140, 'f1') ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO twin VALUES (1141, 141, 'f2') ON CONFLICT (id) DO NOTHING RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b); SELECT line FROM twin_log ORDER BY line;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM shop_log; WITH a AS (INSERT INTO shop VALUES (1140, 140, 'f1') ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO shop VALUES (1141, 141, 'f2') ON CONFLICT (id) DO NOTHING RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b); SELECT line FROM shop_log ORDER BY line;
\c
SET client_min_messages = warning;
DELETE FROM twin_log; WITH a AS (INSERT INTO twin VALUES (150, 150, 'k1') ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING id), b AS (INSERT INTO twin VALUES (1, 11, 'k2') ON CONFLICT (id) DO UPDATE SET tag = excluded.tag || '!' RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b); SELECT line FROM twin_log ORDER BY line;
\c
SET client_min_messages = warning;
DELETE FROM shop_log; WITH a AS (INSERT INTO shop VALUES (150, 150, 'k1') ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING id), b AS (INSERT INTO shop VALUES (1, 11, 'k2') ON CONFLICT (id) DO UPDATE SET tag = excluded.tag || '!' RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b); SELECT line FROM shop_log ORDER BY line;
\c
SET client_min_messages = warning;
DELETE FROM twin_log; WITH a AS (INSERT INTO twin VALUES (2, 0, 'u1') ON CONFLICT (id) DO UPDATE SET code = twin.code + 1 RETURNING id), b AS (INSERT INTO twin VALUES (3, 0, 'u2') ON CONFLICT (id) DO UPDATE SET code = twin.code + 1 RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b); SELECT line FROM twin_log ORDER BY line;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM shop_log; WITH a AS (INSERT INTO shop VALUES (2, 0, 'u1') ON CONFLICT (id) DO UPDATE SET code = shop.code + 1 RETURNING id), b AS (INSERT INTO shop VALUES (3, 0, 'u2') ON CONFLICT (id) DO UPDATE SET code = shop.code + 1 RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b); SELECT line FROM shop_log ORDER BY line;
\c
SET client_min_messages = warning;
DELETE FROM twin_log; WITH a AS (INSERT INTO twin VALUES (160, 160, 'same') ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO twin VALUES (161, 161, 'same') ON CONFLICT (id) DO NOTHING RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b);
\c
SET client_min_messages = warning;
DELETE FROM shop_log; WITH a AS (INSERT INTO shop VALUES (160, 160, 'same') ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO shop VALUES (161, 161, 'same') ON CONFLICT (id) DO NOTHING RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b);
\c
SET client_min_messages = warning;
DELETE FROM twin_log; WITH a AS (INSERT INTO twin VALUES (1160, 160, 'same2') ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO twin VALUES (1161, 161, 'same2') ON CONFLICT (id) DO NOTHING RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM shop_log; WITH a AS (INSERT INTO shop VALUES (1160, 160, 'same2') ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO shop VALUES (1161, 161, 'same2') ON CONFLICT (id) DO NOTHING RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b);
\c
SET client_min_messages = warning;
SELECT id, code, tag FROM twin WHERE id IN (1, 130, 131, 150, 160, 161) ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, code, tag FROM shop WHERE id IN (1, 130, 131, 150, 160, 161) ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, code, tag FROM twin WHERE id IN (2, 3, 1120, 1121, 1140, 1141, 1160, 1161) ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, code, tag FROM shop WHERE id IN (2, 3, 1120, 1121, 1140, 1141, 1160, 1161) ORDER BY id;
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
DROP FUNCTION shop_after(), twin_after();
