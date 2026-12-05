\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, code int NOT NULL UNIQUE, slot int, note text, CONSTRAINT shop_slot_key UNIQUE (slot) DEFERRABLE);
INSERT INTO shop SELECT k, k * 10, k, 'n' || k FROM generate_series(1, 8) k;
CREATE FUNCTION shop_recode() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN IF NEW.note LIKE 'code %' THEN NEW.code := substr(NEW.note, 6)::int; END IF; IF NEW.note LIKE 'slot %' THEN NEW.slot := substr(NEW.note, 6)::int; END IF; RETURN NEW; END $$;
CREATE TRIGGER shop_recode BEFORE INSERT OR UPDATE ON shop FOR EACH ROW EXECUTE FUNCTION shop_recode();
CREATE TABLE twin (id int PRIMARY KEY, code int NOT NULL UNIQUE, slot int, note text, CONSTRAINT twin_slot_key UNIQUE (slot) DEFERRABLE);
INSERT INTO twin SELECT k, k * 10, k, 'n' || k FROM generate_series(1, 8) k;
CREATE FUNCTION twin_recode() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN IF NEW.note LIKE 'code %' THEN NEW.code := substr(NEW.note, 6)::int; END IF; IF NEW.note LIKE 'slot %' THEN NEW.slot := substr(NEW.note, 6)::int; END IF; RETURN NEW; END $$;
CREATE TRIGGER twin_recode BEFORE INSERT OR UPDATE ON twin FOR EACH ROW EXECUTE FUNCTION twin_recode();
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
UPDATE twin SET note = 'code 20' WHERE id = 3;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop SET note = 'code 20' WHERE id = 3;
\c
SET client_min_messages = warning;
UPDATE twin SET note = 'code 300' WHERE id = 3 RETURNING code;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop SET note = 'code 300' WHERE id = 3 RETURNING code;
\c
SET client_min_messages = warning;
UPDATE twin SET note = 'slot 2' WHERE id = 4;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop SET note = 'slot 2' WHERE id = 4;
\c
SET client_min_messages = warning;
UPDATE twin SET note = 'slot 40' WHERE id = 4 RETURNING slot;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop SET note = 'slot 40' WHERE id = 4 RETURNING slot;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (9, 90, 9, 'code 10');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (9, 90, 9, 'code 10');
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (9, 90, 9, 'code 900') RETURNING code;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (9, 90, 9, 'code 900') RETURNING code;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS twin_slot_key DEFERRED; UPDATE twin SET note = 'slot 1' WHERE id = 9; COMMIT;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN; SET CONSTRAINTS shop_slot_key DEFERRED; UPDATE shop SET note = 'slot 1' WHERE id = 9; COMMIT;
\c
SET client_min_messages = warning;
UPDATE twin SET note = 'code 10' WHERE id = 5;
\c
SET client_min_messages = warning;
UPDATE shop SET note = 'code 10' WHERE id = 5;
\c
SET client_min_messages = warning;
UPDATE twin SET note = 'slot 1' WHERE id = 6;
\c
SET client_min_messages = warning;
UPDATE shop SET note = 'slot 1' WHERE id = 6;
\c
SET client_min_messages = warning;
UPDATE twin SET note = 'code 600' WHERE id = 6 RETURNING code;
\c
SET client_min_messages = warning;
UPDATE shop SET note = 'code 600' WHERE id = 6 RETURNING code;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS twin_slot_key DEFERRED; UPDATE twin SET note = 'slot 2' WHERE id = 6; COMMIT;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS shop_slot_key DEFERRED; UPDATE shop SET note = 'slot 2' WHERE id = 6; COMMIT;
\c
SET client_min_messages = warning;
UPDATE twin SET note = 'slot 60' WHERE id = 6 RETURNING slot;
\c
SET client_min_messages = warning;
UPDATE shop SET note = 'slot 60' WHERE id = 6 RETURNING slot;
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
DROP FUNCTION shop_recode(), twin_recode();
