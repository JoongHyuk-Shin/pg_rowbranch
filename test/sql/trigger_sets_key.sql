\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, code int, note text);
INSERT INTO shop SELECT k, k * 10, 'n' || k FROM generate_series(1, 8) k;
CREATE FUNCTION shop_rekey() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN IF NEW.note LIKE 'id %' THEN NEW.id := substr(NEW.note, 4)::int; END IF; RETURN NEW; END $$;
CREATE TRIGGER shop_rekey BEFORE INSERT OR UPDATE ON shop FOR EACH ROW EXECUTE FUNCTION shop_rekey();
CREATE TABLE twin (id int PRIMARY KEY, code int, note text);
INSERT INTO twin SELECT k, k * 10, 'n' || k FROM generate_series(1, 8) k;
CREATE FUNCTION twin_rekey() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN IF NEW.note LIKE 'id %' THEN NEW.id := substr(NEW.note, 4)::int; END IF; RETURN NEW; END $$;
CREATE TRIGGER twin_rekey BEFORE INSERT OR UPDATE ON twin FOR EACH ROW EXECUTE FUNCTION twin_rekey();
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
UPDATE twin SET note = 'id 2' WHERE id = 3;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop SET note = 'id 2' WHERE id = 3;
\c
SET client_min_messages = warning;
UPDATE twin SET note = 'id 30' WHERE id = 3 RETURNING id, note;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop SET note = 'id 30' WHERE id = 3 RETURNING id, note;
\c
SET client_min_messages = warning;
SELECT id, code, note FROM twin WHERE id IN (2, 3, 30) ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, code, note FROM shop WHERE id IN (2, 3, 30) ORDER BY id;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (40, 400, 'id 4');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (40, 400, 'id 4');
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (40, 400, 'id 41') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (40, 400, 'id 41') RETURNING id;
\c
SET client_min_messages = warning;
UPDATE twin SET code = 0 WHERE id = 30 RETURNING id, note;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop SET code = 0 WHERE id = 30 RETURNING id, note;
\c
SET client_min_messages = warning;
DELETE FROM twin WHERE id = 41 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM shop WHERE id = 41 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE twin SET note = 'id 6' WHERE id = 5;
\c
SET client_min_messages = warning;
UPDATE shop SET note = 'id 6' WHERE id = 5;
\c
SET client_min_messages = warning;
UPDATE twin SET note = 'id 50' WHERE id = 5 RETURNING id, note;
\c
SET client_min_messages = warning;
UPDATE shop SET note = 'id 50' WHERE id = 5 RETURNING id, note;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (60, 600, 'id 7');
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (60, 600, 'id 7');
\c
SET client_min_messages = warning;
SELECT id, code, note FROM twin WHERE id IN (5, 6, 50) ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, code, note FROM shop WHERE id IN (5, 6, 50) ORDER BY id;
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
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP FUNCTION shop_rekey(), twin_rekey();
