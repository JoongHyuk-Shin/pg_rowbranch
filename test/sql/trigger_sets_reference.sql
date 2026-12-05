\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, note text);
INSERT INTO shop SELECT k, 'n' || k FROM generate_series(1, 9) k;
CREATE TABLE shop_kids (id int PRIMARY KEY, pid int REFERENCES shop, b int NOT NULL, during int4range, note text, r int GENERATED ALWAYS AS (b + 0) STORED REFERENCES shop, CONSTRAINT shop_kids_apart EXCLUDE USING gist (during WITH &&));
INSERT INTO shop_kids (id, pid, b, during, note) SELECT k, k, k, int4range(k * 10, k * 10 + 5), 'n' || k FROM generate_series(1, 6) k;
CREATE FUNCTION shop_kids_set() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN IF NEW.note LIKE 'pid %' THEN NEW.pid := substr(NEW.note, 5)::int; END IF; IF NEW.note LIKE 'src %' THEN NEW.b := substr(NEW.note, 5)::int; END IF; IF NEW.note LIKE 'at %' THEN NEW.during := int4range(substr(NEW.note, 4)::int, substr(NEW.note, 4)::int + 5); END IF; RETURN NEW; END $$;
CREATE TRIGGER shop_kids_set BEFORE INSERT OR UPDATE ON shop_kids FOR EACH ROW EXECUTE FUNCTION shop_kids_set();
CREATE TABLE twin (id int PRIMARY KEY, note text);
INSERT INTO twin SELECT k, 'n' || k FROM generate_series(1, 9) k;
CREATE TABLE twin_kids (id int PRIMARY KEY, pid int REFERENCES twin, b int NOT NULL, during int4range, note text, r int GENERATED ALWAYS AS (b + 0) STORED REFERENCES twin, CONSTRAINT twin_kids_apart EXCLUDE USING gist (during WITH &&));
INSERT INTO twin_kids (id, pid, b, during, note) SELECT k, k, k, int4range(k * 10, k * 10 + 5), 'n' || k FROM generate_series(1, 6) k;
CREATE FUNCTION twin_kids_set() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN IF NEW.note LIKE 'pid %' THEN NEW.pid := substr(NEW.note, 5)::int; END IF; IF NEW.note LIKE 'src %' THEN NEW.b := substr(NEW.note, 5)::int; END IF; IF NEW.note LIKE 'at %' THEN NEW.during := int4range(substr(NEW.note, 4)::int, substr(NEW.note, 4)::int + 5); END IF; RETURN NEW; END $$;
CREATE TRIGGER twin_kids_set BEFORE INSERT OR UPDATE ON twin_kids FOR EACH ROW EXECUTE FUNCTION twin_kids_set();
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
UPDATE twin_kids SET note = 'pid 99' WHERE id = 1;
\c
SET client_min_messages = warning;
UPDATE shop_kids SET note = 'pid 99' WHERE id = 1;
\c
SET client_min_messages = warning;
UPDATE twin_kids SET note = 'pid 2' WHERE id = 1 RETURNING pid;
\c
SET client_min_messages = warning;
UPDATE shop_kids SET note = 'pid 2' WHERE id = 1 RETURNING pid;
\c
SET client_min_messages = warning;
UPDATE twin_kids SET note = 'src 98' WHERE id = 1;
\c
SET client_min_messages = warning;
UPDATE shop_kids SET note = 'src 98' WHERE id = 1;
\c
SET client_min_messages = warning;
UPDATE twin_kids SET note = 'src 3' WHERE id = 1 RETURNING r;
\c
SET client_min_messages = warning;
UPDATE shop_kids SET note = 'src 3' WHERE id = 1 RETURNING r;
\c
SET client_min_messages = warning;
UPDATE twin_kids SET note = 'at 22' WHERE id = 3;
\c
SET client_min_messages = warning;
UPDATE shop_kids SET note = 'at 22' WHERE id = 3;
\c
SET client_min_messages = warning;
UPDATE twin_kids SET note = 'at 300' WHERE id = 3 RETURNING during;
\c
SET client_min_messages = warning;
UPDATE shop_kids SET note = 'at 300' WHERE id = 3 RETURNING during;
\c
SET client_min_messages = warning;
INSERT INTO twin_kids (id, pid, b, during, note) VALUES (7, 1, 1, '[700,705)', 'pid 97');
\c
SET client_min_messages = warning;
INSERT INTO shop_kids (id, pid, b, during, note) VALUES (7, 1, 1, '[700,705)', 'pid 97');
\c
SET client_min_messages = warning;
UPDATE twin_kids SET note = 'pid 96' WHERE id = 4;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop_kids SET note = 'pid 96' WHERE id = 4;
\c
SET client_min_messages = warning;
UPDATE twin_kids SET note = 'pid 8' WHERE id = 4 RETURNING pid;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop_kids SET note = 'pid 8' WHERE id = 4 RETURNING pid;
\c
SET client_min_messages = warning;
UPDATE twin_kids SET note = 'src 95' WHERE id = 4;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop_kids SET note = 'src 95' WHERE id = 4;
\c
SET client_min_messages = warning;
UPDATE twin_kids SET note = 'src 9' WHERE id = 4 RETURNING r;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop_kids SET note = 'src 9' WHERE id = 4 RETURNING r;
\c
SET client_min_messages = warning;
UPDATE twin_kids SET note = 'at 52' WHERE id = 4;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop_kids SET note = 'at 52' WHERE id = 4;
\c
SET client_min_messages = warning;
UPDATE twin_kids SET note = 'at 400' WHERE id = 4 RETURNING during;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop_kids SET note = 'at 400' WHERE id = 4 RETURNING during;
\c
SET client_min_messages = warning;
INSERT INTO twin_kids (id, pid, b, during, note) VALUES (8, 1, 1, '[800,805)', 'at 61');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop_kids (id, pid, b, during, note) VALUES (8, 1, 1, '[800,805)', 'at 61');
\c
SET client_min_messages = warning;
INSERT INTO twin_kids (id, pid, b, during, note) VALUES (8, 1, 1, '[800,805)', 'src 94');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop_kids (id, pid, b, during, note) VALUES (8, 1, 1, '[800,805)', 'src 94');
\c
SET client_min_messages = warning;
INSERT INTO twin_kids (id, pid, b, during, note) VALUES (8, 1, 1, '[800,805)', 'pid 9') RETURNING pid;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop_kids (id, pid, b, during, note) VALUES (8, 1, 1, '[800,805)', 'pid 9') RETURNING pid;
\c
SET client_min_messages = warning;
DELETE FROM twin WHERE id = 2;
\c
SET client_min_messages = warning;
DELETE FROM shop WHERE id = 2;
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
DROP FUNCTION shop_kids_set(), twin_kids_set();
