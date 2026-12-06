\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_late_triggers;
DROP ROLE IF EXISTS rb_lt_other;
CREATE DATABASE rb_late_triggers;
CREATE ROLE rb_lt_other LOGIN;
\c rb_late_triggers :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE seen (what text);
GRANT ALL ON seen TO PUBLIC;
CREATE FUNCTION note() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO public.seen VALUES (TG_NAME || ' ' || TG_LEVEL || ' ' || TG_OP); IF TG_LEVEL = 'ROW' AND TG_OP = 'DELETE' THEN RETURN OLD; END IF; RETURN NEW; END $$;
CREATE FUNCTION tag() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN NEW.val := NEW.val || TG_ARGV[0]; RETURN NEW; END $$;
CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL, n int);
INSERT INTO items VALUES (1, 'a', 1), (2, 'b', 2), (3, 'c', 3);
CREATE TABLE plain (id int PRIMARY KEY, val text NOT NULL, n int);
INSERT INTO plain VALUES (1, 'a', 1), (2, 'b', 2), (3, 'c', 3);
CREATE TRIGGER sleeper BEFORE INSERT ON items FOR EACH ROW EXECUTE FUNCTION tag('-z');
ALTER TABLE items DISABLE TRIGGER sleeper;
CREATE TABLE kinds (id int PRIMARY KEY);
INSERT INTO kinds VALUES (1);
CREATE TABLE owners (id int PRIMARY KEY);
INSERT INTO owners VALUES (1), (2);
CREATE TABLE pets (id int PRIMARY KEY, owner int REFERENCES owners, kind int REFERENCES kinds, n int);
INSERT INTO pets VALUES (1, 1, 1, 0), (7, 2, 1, 0);
CREATE TRIGGER pet_note AFTER INSERT ON pets FOR EACH ROW EXECUTE FUNCTION note();
ALTER TABLE pets DISABLE TRIGGER pet_note;
CREATE TABLE tags (id int PRIMARY KEY, owner int REFERENCES owners);
INSERT INTO tags VALUES (1, 1);
CREATE TABLE collars (id int PRIMARY KEY, owner int REFERENCES owners ON DELETE CASCADE);
INSERT INTO collars VALUES (1, 1);
SELECT rowbranch.enable(t) FROM unnest(ARRAY['items', 'owners', 'pets', 'collars']::regclass[]) t;
SELECT rowbranch.create_branch('f');
GRANT ALL ON items TO rb_lt_other;
CREATE VIEW owners_v AS SELECT * FROM owners;
\o
\c
CREATE TRIGGER st_after AFTER UPDATE ON items FOR EACH STATEMENT EXECUTE FUNCTION note();
CREATE TRIGGER st_after AFTER UPDATE ON plain FOR EACH STATEMENT EXECUTE FUNCTION note();
\c
SET rowbranch.branch = 'f';
UPDATE items SET n = n + 1 WHERE id IN (1, 2);
\c
WITH gone AS (DELETE FROM seen RETURNING what) SELECT string_agg(what, ',' ORDER BY what) FROM gone;
\c
UPDATE plain SET n = n + 1 WHERE id IN (1, 2);
\c
WITH gone AS (DELETE FROM seen RETURNING what) SELECT string_agg(what, ',' ORDER BY what) FROM gone;
\c
SET rowbranch.branch = 'f';
UPDATE items SET n = 0 WHERE id = 99;
\c
WITH gone AS (DELETE FROM seen RETURNING what) SELECT string_agg(what, ',' ORDER BY what) FROM gone;
\c
SELECT count(*) FROM pg_trigger WHERE tgname = 'st_after' AND tgrelid = 'items'::regclass;
SELECT tgenabled FROM pg_trigger WHERE tgname = 'st_after' AND tgrelid = (SELECT data_rel FROM rowbranch.enabled WHERE user_rel = 'items'::regclass);
SELECT triggers FROM rowbranch.enabled WHERE user_rel = 'items'::regclass;
\c
DROP TRIGGER st_after ON items;
DROP TRIGGER st_after ON plain;
\c
SET rowbranch.branch = 'f';
UPDATE items SET n = n + 1 WHERE id = 1;
\c
WITH gone AS (DELETE FROM seen RETURNING what) SELECT string_agg(what, ',' ORDER BY what) FROM gone;
\c
CREATE CONSTRAINT TRIGGER w AFTER UPDATE ON items DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION note();
\c
SET rowbranch.branch = 'f';
UPDATE items SET n = n + 1 WHERE id = 1;
\c
WITH gone AS (DELETE FROM seen RETURNING what) SELECT string_agg(what, ',' ORDER BY what) FROM gone;
\c
DROP TRIGGER w ON items;
\c
SET rowbranch.branch = 'main';
CREATE TRIGGER w INSTEAD OF UPDATE ON items FOR EACH ROW EXECUTE FUNCTION note();
\c
SET rowbranch.branch = 'main';
CREATE TRIGGER w INSTEAD OF UPDATE ON plain FOR EACH ROW EXECUTE FUNCTION note();
\c
SELECT count(*) FROM pg_trigger WHERE tgname = 'w';
SELECT triggers FROM rowbranch.enabled WHERE user_rel = 'items'::regclass;
\c
\set VERBOSITY default
CREATE TRIGGER sleeper BEFORE UPDATE ON items FOR EACH ROW EXECUTE FUNCTION note();
\set VERBOSITY sqlstate
\c
ALTER TABLE items ENABLE TRIGGER sleeper;
\c
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (10, 'x', 0) RETURNING val;
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items DISABLE TRIGGER ALL;
SELECT rowbranch.create_branch('h');
\o
\c
SET rowbranch.branch = 'main';
INSERT INTO items VALUES (20, 'p', 0) RETURNING val;
\c
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (21, 'q', 0) RETURNING val;
\c
SET rowbranch.branch = 'h';
INSERT INTO items VALUES (22, 'r', 0) RETURNING val;
\c
ALTER TABLE items ENABLE TRIGGER USER;
\c
SET rowbranch.branch = 'h';
INSERT INTO items VALUES (23, 's', 0) RETURNING val;
\c
ALTER TABLE items DISABLE TRIGGER USER;
\c
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (24, 't', 0) RETURNING val;
\c
ALTER TABLE items ENABLE TRIGGER ALL;
\c
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (25, 'u', 0) RETURNING val;
\c
ALTER TABLE items ENABLE REPLICA TRIGGER sleeper;
\c
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (26, 'v', 0) RETURNING val;
\c
SELECT triggers FROM rowbranch.enabled WHERE user_rel = 'items'::regclass;
\c
ALTER TABLE items ENABLE ALWAYS TRIGGER sleeper;
\c
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (27, 'w', 0) RETURNING val;
\c
SELECT triggers FROM rowbranch.enabled WHERE user_rel = 'items'::regclass;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items DISABLE TRIGGER sleeper, ENABLE ROW LEVEL SECURITY;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items DISABLE TRIGGER nope;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items DISABLE TRIGGER rowbranch_write;
\c rb_late_triggers rb_lt_other
SET rowbranch.branch = 'main';
ALTER TABLE items DISABLE TRIGGER sleeper;
\c
SET rowbranch.branch = 'main';
DROP TRIGGER sleeper ON items;
\c rb_late_triggers :"boot"
ALTER TRIGGER sleeper ON items RENAME TO awake;
\c
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (28, 'x', 0) RETURNING val;
\c
SELECT triggers FROM rowbranch.enabled WHERE user_rel = 'items'::regclass;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items DISABLE TRIGGER sleeper;
\c
SET rowbranch.branch = 'main';
DROP TRIGGER sleeper ON items;
\c
CREATE TRIGGER namer AFTER INSERT ON items FOR EACH ROW EXECUTE FUNCTION note();
ALTER TRIGGER namer ON items RENAME TO renamed;
\c
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (29, 'y', 0);
\c
WITH gone AS (DELETE FROM seen RETURNING what) SELECT string_agg(what, ',' ORDER BY what) FROM gone;
\c
\set VERBOSITY default
ALTER TRIGGER renamed ON items RENAME TO awake;
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'main';
ALTER TRIGGER renamed ON items RENAME TO awake;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TRIGGER p1 AFTER INSERT ON plain FOR EACH ROW EXECUTE FUNCTION note();
CREATE TRIGGER p2 AFTER INSERT ON plain FOR EACH ROW EXECUTE FUNCTION note();
\o
\c
SET rowbranch.branch = 'main';
ALTER TRIGGER p1 ON plain RENAME TO p2;
\c
SET rowbranch.branch = 'main';
ALTER TRIGGER nope ON items RENAME TO x;
\c
SET rowbranch.branch = 'main';
ALTER TRIGGER nope ON plain RENAME TO x;
\c rb_late_triggers rb_lt_other
SET rowbranch.branch = 'main';
ALTER TRIGGER awake ON items RENAME TO other;
\c rb_late_triggers :"boot"
SET rowbranch.branch = 'main';
ALTER TRIGGER awake ON items RENAME TO rowbranch_x;
\c
DROP TRIGGER renamed ON items;
DROP TRIGGER p1 ON plain;
DROP TRIGGER p2 ON plain;
ALTER TRIGGER awake ON items RENAME TO sleeper;
ALTER TABLE items ENABLE TRIGGER sleeper;
\c
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (11, 'y', 0) RETURNING val;
\c
SELECT triggers FROM rowbranch.enabled WHERE user_rel = 'items'::regclass;
\c
ALTER TABLE items DISABLE TRIGGER sleeper;
CREATE OR REPLACE TRIGGER sleeper BEFORE INSERT ON items FOR EACH ROW EXECUTE FUNCTION tag('-r');
\c
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (12, 'w', 0) RETURNING val;
\c
ALTER TABLE items ADD COLUMN extra int;
\c
SET rowbranch.branch = 'f';
INSERT INTO items (id, val) VALUES (13, 'v') RETURNING val;
\c
ALTER TABLE items DISABLE TRIGGER sleeper;
ALTER TABLE items DROP COLUMN extra;
\c
SET rowbranch.branch = 'f';
INSERT INTO items (id, val) VALUES (14, 'u') RETURNING val;
\c
ALTER TABLE items ENABLE TRIGGER sleeper;
ALTER TABLE items ALTER COLUMN n TYPE bigint;
\c
SET rowbranch.branch = 'f';
INSERT INTO items (id, val) VALUES (15, 't') RETURNING val;
\c
DROP TRIGGER sleeper ON items;
\c
SET rowbranch.branch = 'f';
INSERT INTO items (id, val) VALUES (16, 's') RETURNING val;
\c
SELECT count(*) FROM pg_trigger WHERE tgname = 'sleeper';
SELECT triggers FROM rowbranch.enabled WHERE user_rel = 'items'::regclass;
SELECT count(*) FROM pg_trigger WHERE tgname IN ('rowbranch_before', 'rowbranch_rows_before', 'rowbranch_rows_after', 'rowbranch_rows_begin', 'rowbranch_rows_end');
\c
SET rowbranch.branch = 'main';
DROP TRIGGER IF EXISTS sleeper ON items;
\c
ALTER TABLE pets DISABLE TRIGGER ALL;
\c
SET rowbranch.branch = 'f';
INSERT INTO pets VALUES (2, 9, 1, 0) RETURNING id;
\c
SET rowbranch.branch = 'main';
INSERT INTO pets VALUES (3, 1, 8, 0) RETURNING id;
\c
ALTER TABLE pets ENABLE TRIGGER ALL;
\c
SET rowbranch.branch = 'f';
INSERT INTO pets VALUES (4, 9, 1, 0);
\c
SET rowbranch.branch = 'main';
INSERT INTO pets VALUES (5, 1, 8, 0);
\c
SET rowbranch.branch = 'f';
UPDATE pets SET n = 1 WHERE id = 2 RETURNING id;
\c
SET rowbranch.branch = 'main';
UPDATE pets SET n = 1 WHERE id = 3 RETURNING id;
\c
ALTER TABLE pets DISABLE TRIGGER USER;
\c
SET rowbranch.branch = 'f';
INSERT INTO pets VALUES (6, 9, 1, 0);
\c
SET rowbranch.branch = 'main';
INSERT INTO pets VALUES (6, 1, 8, 0);
\c
ALTER TABLE pets ENABLE TRIGGER USER;
\c
SET rowbranch.branch = 'f';
INSERT INTO pets VALUES (8, 1, 1, 0);
\c
WITH gone AS (DELETE FROM seen RETURNING what) SELECT string_agg(what, ',' ORDER BY what) FROM gone;
\c
SET rowbranch.branch = 'main';
DELETE FROM owners WHERE id = 1;
\c
SET rowbranch.branch = 'f';
DELETE FROM owners_v WHERE id = 1;
\c
ALTER TABLE owners DISABLE TRIGGER ALL;
\c
SET rowbranch.branch = 'main';
DELETE FROM owners WHERE id = 1 RETURNING id;
\c
SET rowbranch.branch = 'f';
DELETE FROM owners_v WHERE id = 1 RETURNING id;
\c
SET rowbranch.branch = 'main';
SELECT count(*) FROM collars;
\c
SET rowbranch.branch = 'f';
SELECT count(*) FROM collars;
\c
ALTER TABLE owners ENABLE TRIGGER ALL;
\c
SET rowbranch.branch = 'main';
DELETE FROM owners WHERE id = 2;
\c
SET rowbranch.branch = 'f';
DELETE FROM owners_v WHERE id = 2;
\c
CREATE TRIGGER late BEFORE INSERT ON items FOR EACH ROW EXECUTE FUNCTION tag('!');
DROP TABLE items;
SELECT count(*) FROM rowbranch.enabled WHERE user_rel::text = 'items';
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_late_triggers;
DROP OWNED BY rb_lt_other;
DROP ROLE rb_lt_other;
