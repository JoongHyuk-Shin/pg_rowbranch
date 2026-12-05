\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, email text UNIQUE, note text);
INSERT INTO shop SELECT k, 'u' || k || '@x', 'n' || k FROM generate_series(1, 8) k;
CREATE SEQUENCE shop_calls;
CREATE FUNCTION shop_tidy() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN PERFORM nextval('shop_calls'); NEW.email := lower(NEW.email); IF NEW.note = 'skip' THEN RETURN NULL; END IF; RETURN NEW; END $$;
CREATE TRIGGER shop_tidy BEFORE INSERT ON shop FOR EACH ROW EXECUTE FUNCTION shop_tidy();
CREATE TABLE twin (id int PRIMARY KEY, email text UNIQUE, note text);
INSERT INTO twin SELECT k, 'u' || k || '@x', 'n' || k FROM generate_series(1, 8) k;
CREATE SEQUENCE twin_calls;
CREATE FUNCTION twin_tidy() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN PERFORM nextval('twin_calls'); NEW.email := lower(NEW.email); IF NEW.note = 'skip' THEN RETURN NULL; END IF; RETURN NEW; END $$;
CREATE TRIGGER twin_tidy BEFORE INSERT ON twin FOR EACH ROW EXECUTE FUNCTION twin_tidy();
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
INSERT INTO twin VALUES (20, 'U1@X', 'x') ON CONFLICT (email) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (20, 'U1@X', 'x') ON CONFLICT (email) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (21, 'U2@X', 'x') ON CONFLICT (email) DO UPDATE SET note = 'hit ' || excluded.email RETURNING id, email, note;
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (21, 'U2@X', 'x') ON CONFLICT (email) DO UPDATE SET note = 'hit ' || excluded.email RETURNING id, email, note;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (22, 'U3@X', 'x') ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (22, 'U3@X', 'x') ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (23, 'New@X', 'x') ON CONFLICT (email) DO NOTHING RETURNING id, email;
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (23, 'New@X', 'x') ON CONFLICT (email) DO NOTHING RETURNING id, email;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (4, 'u4@x', 'skip') ON CONFLICT (id) DO UPDATE SET note = 'never' RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (4, 'u4@x', 'skip') ON CONFLICT (id) DO UPDATE SET note = 'never' RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (5, 'other@x', 'x') ON CONFLICT (id) DO UPDATE SET note = 'id hit' RETURNING id, note;
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (5, 'other@x', 'x') ON CONFLICT (id) DO UPDATE SET note = 'id hit' RETURNING id, note;
\c
SET client_min_messages = warning;
SELECT last_value FROM twin_calls;
\c
SET client_min_messages = warning;
SELECT last_value FROM shop_calls;
\c
SET client_min_messages = warning;
SELECT id, email, note FROM twin WHERE id IN (1, 2, 3, 4, 5, 20, 21, 22, 23) ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, email, note FROM shop WHERE id IN (1, 2, 3, 4, 5, 20, 21, 22, 23) ORDER BY id;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (30, 'U6@X', 'x') ON CONFLICT (email) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (30, 'U6@X', 'x') ON CONFLICT (email) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (31, 'U7@X', 'x') ON CONFLICT (email) DO UPDATE SET note = 'f hit ' || excluded.email RETURNING id, email, note;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (31, 'U7@X', 'x') ON CONFLICT (email) DO UPDATE SET note = 'f hit ' || excluded.email RETURNING id, email, note;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (32, 'Fresh@X', 'x') ON CONFLICT (email) DO NOTHING RETURNING id, email;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (32, 'Fresh@X', 'x') ON CONFLICT (email) DO NOTHING RETURNING id, email;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (8, 'u8@x', 'skip') ON CONFLICT (id) DO UPDATE SET note = 'never' RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (8, 'u8@x', 'skip') ON CONFLICT (id) DO UPDATE SET note = 'never' RETURNING id;
\c
SET client_min_messages = warning;
SELECT id, email, note FROM twin WHERE id IN (6, 7, 8, 30, 31, 32) ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, email, note FROM shop WHERE id IN (6, 7, 8, 30, 31, 32) ORDER BY id;
\c
SET client_min_messages = warning;
SELECT last_value FROM twin_calls;
\c
SET client_min_messages = warning;
SELECT last_value FROM shop_calls;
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
DROP TABLE twin, shop;
DROP SEQUENCE IF EXISTS shop_calls, twin_calls;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP FUNCTION shop_tidy(), twin_tidy();
