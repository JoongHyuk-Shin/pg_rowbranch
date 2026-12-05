\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, code int UNIQUE, note text);
INSERT INTO shop SELECT k, k * 10, 'n' || k FROM generate_series(1, 8) k;
CREATE TABLE shop_kids (id int PRIMARY KEY, pcode int REFERENCES shop (code), note text);
INSERT INTO shop_kids VALUES (10, 10, 'a'), (20, 20, 'b'), (30, 30, 'c');
CREATE FUNCTION shop_move() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN IF NEW.note LIKE 'move%' AND NEW.note IS DISTINCT FROM OLD.note THEN NEW.code := OLD.code + 500; END IF; RETURN NEW; END $$;
CREATE TRIGGER shop_move BEFORE UPDATE ON shop FOR EACH ROW EXECUTE FUNCTION shop_move();
CREATE TABLE twin (id int PRIMARY KEY, code int UNIQUE, note text);
INSERT INTO twin SELECT k, k * 10, 'n' || k FROM generate_series(1, 8) k;
CREATE TABLE twin_kids (id int PRIMARY KEY, pcode int REFERENCES twin (code), note text);
INSERT INTO twin_kids VALUES (10, 10, 'a'), (20, 20, 'b'), (30, 30, 'c');
CREATE FUNCTION twin_move() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN IF NEW.note LIKE 'move%' AND NEW.note IS DISTINCT FROM OLD.note THEN NEW.code := OLD.code + 500; END IF; RETURN NEW; END $$;
CREATE TRIGGER twin_move BEFORE UPDATE ON twin FOR EACH ROW EXECUTE FUNCTION twin_move();
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
SELECT rowbranch.enable('shop');
SELECT rowbranch.enable('shop_kids');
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
UPDATE twin SET note = 'move' WHERE id = 1;
\c
SET client_min_messages = warning;
UPDATE shop SET note = 'move' WHERE id = 1;
\c
SET client_min_messages = warning;
UPDATE twin SET note = 'move' WHERE id = 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop SET note = 'move' WHERE id = 2;
\c
SET client_min_messages = warning;
UPDATE twin SET note = 'move' WHERE id = 5 RETURNING code;
\c
SET client_min_messages = warning;
UPDATE shop SET note = 'move' WHERE id = 5 RETURNING code;
\c
SET client_min_messages = warning;
UPDATE twin SET note = 'move' WHERE id = 6 RETURNING code;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop SET note = 'move' WHERE id = 6 RETURNING code;
\c
SET client_min_messages = warning;
INSERT INTO twin_kids VALUES (1001, 560, 'f') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop_kids VALUES (1001, 560, 'f') RETURNING id;
\c
SET client_min_messages = warning;
UPDATE twin SET note = 'move again' WHERE id = 6;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop SET note = 'move again' WHERE id = 6;
\c
SET client_min_messages = warning;
UPDATE twin SET note = 'still' WHERE id = 3 RETURNING code;
\c
SET client_min_messages = warning;
UPDATE shop SET note = 'still' WHERE id = 3 RETURNING code;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (9, 90, 'new'); UPDATE twin SET note = 'move' WHERE id = 9 RETURNING code;
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (9, 90, 'new'); UPDATE shop SET note = 'move' WHERE id = 9 RETURNING code;
\c
SET client_min_messages = warning;
DELETE FROM twin_kids WHERE id = 30 RETURNING id; UPDATE twin SET note = 'move' WHERE id = 3 RETURNING code;
\c
SET client_min_messages = warning;
DELETE FROM shop_kids WHERE id = 30 RETURNING id; UPDATE shop SET note = 'move' WHERE id = 3 RETURNING code;
\c
SET client_min_messages = warning;
UPDATE twin SET note = 'move on' WHERE id IN (1, 4);
\c
SET client_min_messages = warning;
UPDATE shop SET note = 'move on' WHERE id IN (1, 4);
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
SELECT to_jsonb(r) FROM twin_kids r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shop_kids r ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE twin, twin_kids, shop, shop_kids;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP FUNCTION shop_move(), twin_move();
