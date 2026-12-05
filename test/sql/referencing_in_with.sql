\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, note text);
INSERT INTO shop SELECT k, 'n' || k FROM generate_series(1, 6) k;
CREATE TABLE shop_other (id int PRIMARY KEY, note text);
INSERT INTO shop_other SELECT k, 'o' || k FROM generate_series(1, 6) k;
CREATE TABLE shop_log (seq serial PRIMARY KEY, line text);
CREATE FUNCTION shop_seen() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO shop_log (line) VALUES (TG_OP || ' ' || NEW.id::text || ' ' || NEW.note || ' was ' || (SELECT string_agg(note, ',' ORDER BY id) FROM was) || ' now ' || (SELECT string_agg(note, ',' ORDER BY id) FROM now)); RETURN NULL; END $$;
CREATE TRIGGER shop_r AFTER UPDATE ON shop REFERENCING OLD TABLE AS was NEW TABLE AS now FOR EACH ROW EXECUTE FUNCTION shop_seen();
CREATE TABLE twin (id int PRIMARY KEY, note text);
INSERT INTO twin SELECT k, 'n' || k FROM generate_series(1, 6) k;
CREATE TABLE twin_other (id int PRIMARY KEY, note text);
INSERT INTO twin_other SELECT k, 'o' || k FROM generate_series(1, 6) k;
CREATE TABLE twin_log (seq serial PRIMARY KEY, line text);
CREATE FUNCTION twin_seen() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO twin_log (line) VALUES (TG_OP || ' ' || NEW.id::text || ' ' || NEW.note || ' was ' || (SELECT string_agg(note, ',' ORDER BY id) FROM was) || ' now ' || (SELECT string_agg(note, ',' ORDER BY id) FROM now)); RETURN NULL; END $$;
CREATE TRIGGER twin_r AFTER UPDATE ON twin REFERENCING OLD TABLE AS was NEW TABLE AS now FOR EACH ROW EXECUTE FUNCTION twin_seen();
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
SELECT rowbranch.enable('shop');
SELECT rowbranch.enable('shop_other');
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
DELETE FROM twin_log; INSERT INTO twin AS u VALUES (1, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id; SELECT line FROM twin_log ORDER BY seq;
\c
SET client_min_messages = warning;
DELETE FROM shop_log; INSERT INTO shop AS u VALUES (1, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id; SELECT line FROM shop_log ORDER BY seq;
\c
SET client_min_messages = warning;
DELETE FROM twin_log; WITH up AS (INSERT INTO twin AS u VALUES (2, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id) SELECT count(*) FROM up; SELECT line FROM twin_log ORDER BY seq;
\c
SET client_min_messages = warning;
DELETE FROM shop_log; WITH up AS (INSERT INTO shop AS u VALUES (2, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id) SELECT count(*) FROM up; SELECT line FROM shop_log ORDER BY seq;
\c
SET client_min_messages = warning;
DELETE FROM twin_log; WITH up AS (INSERT INTO twin AS u VALUES (3, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id) SELECT count(*) FROM up; SELECT line FROM twin_log ORDER BY seq;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM shop_log; WITH up AS (INSERT INTO shop AS u VALUES (3, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id) SELECT count(*) FROM up; SELECT line FROM shop_log ORDER BY seq;
\c
SET client_min_messages = warning;
DELETE FROM twin_log; WITH up AS (INSERT INTO twin AS u VALUES (4, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id) UPDATE twin_other SET note = 'seen' WHERE id IN (SELECT id FROM up) RETURNING id; SELECT line FROM twin_log ORDER BY seq;
\c
SET client_min_messages = warning;
DELETE FROM shop_log; WITH up AS (INSERT INTO shop AS u VALUES (4, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id) UPDATE shop_other SET note = 'seen' WHERE id IN (SELECT id FROM up) RETURNING id; SELECT line FROM shop_log ORDER BY seq;
\c
SET client_min_messages = warning;
DELETE FROM twin_log; WITH up AS (UPDATE twin SET note = 'w' WHERE id = 5 RETURNING id) SELECT count(*) FROM up; SELECT line FROM twin_log ORDER BY seq;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM shop_log; WITH up AS (UPDATE shop SET note = 'w' WHERE id = 5 RETURNING id) SELECT count(*) FROM up; SELECT line FROM shop_log ORDER BY seq;
\c
SET client_min_messages = warning;
DELETE FROM twin_log; WITH up AS (UPDATE twin SET note = 'w' WHERE id = 6 RETURNING id) UPDATE twin_other SET note = 'seen' WHERE id IN (SELECT id FROM up) RETURNING id; SELECT line FROM twin_log ORDER BY seq;
\c
SET client_min_messages = warning;
DELETE FROM shop_log; WITH up AS (UPDATE shop SET note = 'w' WHERE id = 6 RETURNING id) UPDATE shop_other SET note = 'seen' WHERE id IN (SELECT id FROM up) RETURNING id; SELECT line FROM shop_log ORDER BY seq;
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
SELECT to_jsonb(r) FROM twin_other r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shop_other r ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE shop_log, twin, twin_other, twin_log, shop, shop_other;
DROP SEQUENCE IF EXISTS shop_log_seq_seq, twin_log_seq_seq;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP FUNCTION shop_seen(), twin_seen();
