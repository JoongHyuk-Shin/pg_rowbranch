\set VERBOSITY sqlstate
\set SHOW_CONTEXT never
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_key_type;
DROP ROLE IF EXISTS rb_kt_owner;
CREATE DATABASE rb_key_type;
CREATE ROLE rb_kt_owner LOGIN;
\c rb_key_type :"boot"
CREATE EXTENSION pg_rowbranch;
CREATE TABLE a (id int PRIMARY KEY, code text NOT NULL UNIQUE, n int);
INSERT INTO a VALUES (2, 'ab', 1), (8, 'x8', 1);
CREATE FUNCTION public.tripled(x int) RETURNS bigint LANGUAGE plpgsql AS $$ BEGIN IF current_user <> 'rb_kt_owner' THEN RAISE EXCEPTION 'ran as %', current_user; END IF; RETURN x * 3; END $$;
ALTER TABLE a OWNER TO rb_kt_owner;
CREATE TABLE b (id int PRIMARY KEY, code text UNIQUE);
INSERT INTO b VALUES (10, 'pa'), (11, 'pb');
SELECT rowbranch.enable('a');
SELECT rowbranch.enable('b');
SELECT rowbranch.create_branch('f');
\c
SET rowbranch.branch = 'f';
INSERT INTO a VALUES (3, 'ac', 1);
\c
SET rowbranch.branch = 'main';
ALTER TABLE a ALTER COLUMN id TYPE int USING id / 2;
\c
SET rowbranch.branch = 'main';
ALTER TABLE a ALTER COLUMN code TYPE varchar(1) USING left(code, 1);
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE a SET n = 5 WHERE id = 2;
\o
\c
SET rowbranch.branch = 'main';
ALTER TABLE a ALTER COLUMN id TYPE bigint USING id + n;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(format('%s:%s:%s', id, code, n), ',' ORDER BY id) FROM a;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(format('%s:%s:%s', id, code, n), ',' ORDER BY id) FROM a;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
DELETE FROM a WHERE id = 8;
\o
\c rb_key_type rb_kt_owner
ALTER TABLE a ALTER COLUMN id TYPE bigint USING tripled(id);
\c rb_key_type :"boot"
SET rowbranch.branch = 'main';
SELECT string_agg(format('%s:%s:%s', id, code, n), ',' ORDER BY id) FROM a;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(format('%s:%s:%s', id, code, n), ',' ORDER BY id) FROM a;
\c
SET rowbranch.branch = 'f';
SELECT op, pk FROM rowbranch.diff('f') ORDER BY (pk ->> 'id')::bigint;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
INSERT INTO a VALUES (3000000000, 'big', 1);
DELETE FROM a WHERE id = 3000000000;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
INSERT INTO a VALUES (3000000000, 'big', 1);
DELETE FROM a WHERE id = 3000000000;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('h');
INSERT INTO a VALUES (3000000000, 'big', 1);
DELETE FROM a WHERE id = 3000000000;
\o
\c
\o /dev/null
SELECT base_rel FROM rowbranch.enabled WHERE user_rel = 'a'::regclass \gset
\o
\c
SELECT count(*) FROM :base_rel WHERE id = 3000000000;
\c rb_key_type rb_kt_owner
ALTER TABLE a ALTER COLUMN id TYPE int;
\c rb_key_type :"boot"
SET rowbranch.branch = 'f';
SELECT pg_typeof(id) FROM a WHERE id = 6;
\c
SELECT rowbranch.merge('f');
\c
SET rowbranch.branch = 'main';
SELECT string_agg(format('%s:%s:%s', id, code, n), ',' ORDER BY id) FROM a;
\c
SELECT rowbranch.drop_branch('f');
SELECT rowbranch.drop_branch('h');
SELECT rowbranch.create_branch('g');
UPDATE b SET code = 'zz' WHERE id = 11;
\c
SET rowbranch.branch = 'g';
UPDATE b SET code = 'qq' WHERE id = 11;
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
ALTER TABLE b ALTER COLUMN code TYPE varchar(1) USING left(code, 1);
\set VERBOSITY sqlstate
\c
SELECT rowbranch.drop_branch('g');
CREATE TABLE p (id int PRIMARY KEY, code int NOT NULL UNIQUE);
INSERT INTO p SELECT k, k * 10 FROM generate_series(1, 4) k;
CREATE TABLE c (id int PRIMARY KEY, pid int REFERENCES p ON DELETE CASCADE, pcode int REFERENCES p (code) ON UPDATE CASCADE ON DELETE SET NULL, up int REFERENCES c);
INSERT INTO c VALUES (1, 1, 10, NULL), (2, 2, 20, 3), (3, 3, 30, NULL);
CREATE TABLE towns (id int PRIMARY KEY);
INSERT INTO towns VALUES (1);
CREATE TABLE t (id int PRIMARY KEY, town int REFERENCES towns);
SELECT rowbranch.enable('p');
SELECT rowbranch.enable('c');
SELECT rowbranch.enable('t');
ALTER TABLE c OWNER TO rb_kt_owner;
GRANT REFERENCES ON p TO rb_kt_owner;
SELECT rowbranch.create_branch('k');
\c rb_key_type rb_kt_owner
ALTER TABLE c ALTER COLUMN pid TYPE bigint;
\c rb_key_type :"boot"
SET rowbranch.branch = 'k';
SELECT pg_typeof(pid) FROM c WHERE id = 1;
\c
ALTER TABLE p ALTER COLUMN id TYPE bigint;
\c
SET rowbranch.branch = 'k';
INSERT INTO p VALUES (3000000000, 50);
INSERT INTO c VALUES (4, 3000000000, 50, NULL) RETURNING pid;
\c
SET rowbranch.branch = 'k';
INSERT INTO c VALUES (5, 99, NULL, NULL);
\c
ALTER TABLE p ALTER COLUMN code TYPE bigint;
ALTER TABLE c ALTER COLUMN pcode TYPE bigint;
\c
SET rowbranch.branch = 'k';
UPDATE p SET code = 5000000000 WHERE id = 2;
\c
SET rowbranch.branch = 'k';
SELECT string_agg(format('%s:%s:%s:%s', id, pid, pcode, up), ',' ORDER BY id) FROM c;
\c
SET rowbranch.branch = 'k';
INSERT INTO c VALUES (5, NULL, 6000000000, NULL);
\c
SET rowbranch.branch = 'main';
DELETE FROM p WHERE id = 1;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(format('%s:%s:%s:%s', id, pid, pcode, up), ',' ORDER BY id) FROM c;
\c
ALTER TABLE c ALTER COLUMN up TYPE bigint;
\c
SET rowbranch.branch = 'main';
INSERT INTO c VALUES (6, 2, NULL, 77);
\c
SET rowbranch.branch = 'main';
INSERT INTO c VALUES (6, 2, NULL, 3) RETURNING up;
\c
SET rowbranch.branch = 'main';
ALTER TABLE c ALTER COLUMN pcode TYPE text;
\c
SET rowbranch.branch = 'main';
SELECT pg_typeof(pcode) FROM c WHERE id = 2;
\c
SET rowbranch.branch = 'main';
ALTER TABLE p ALTER COLUMN code TYPE text;
\c
ALTER TABLE t ALTER COLUMN town TYPE bigint;
\c
SET rowbranch.branch = 'k';
INSERT INTO t VALUES (1, 9);
\c
SET rowbranch.branch = 'k';
INSERT INTO t VALUES (1, 1) RETURNING pg_typeof(town);
\c
SET rowbranch.branch = 'main';
DELETE FROM towns;
\c
SET rowbranch.branch = 'main';
ALTER TABLE t ALTER COLUMN town TYPE text;
\c
SET rowbranch.branch = 'main';
ALTER TABLE t ALTER COLUMN town TYPE int USING town + 1;
\c
SET rowbranch.branch = 'k';
SELECT town, pg_typeof(town) FROM t;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('n');
\o
\c
SET rowbranch.branch = 'n';
INSERT INTO c VALUES (7, 98, NULL, NULL);
\c
SET rowbranch.branch = 'n';
DELETE FROM p WHERE id = 2;
\c
SET rowbranch.branch = 'n';
SELECT string_agg(format('%s:%s:%s:%s', id, pid, pcode, up), ',' ORDER BY id) FROM c;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.merge('k');
\o
\c
SET rowbranch.branch = 'main';
SELECT string_agg(format('%s:%s:%s:%s', id, pid, pcode, up), ',' ORDER BY id) FROM c;
\c
SELECT rowbranch.drop_branch('k');
SELECT rowbranch.drop_branch('n');
CREATE TABLE zones (id int PRIMARY KEY);
INSERT INTO zones SELECT generate_series(1, 6);
CREATE TABLE m (id int PRIMARY KEY, code int NOT NULL UNIQUE, zone int);
INSERT INTO m SELECT k, k * 10, k % 5 + 1 FROM generate_series(1, 8) k;
CREATE TABLE notes (id int PRIMARY KEY, ref int REFERENCES m (code));
INSERT INTO notes VALUES (1, 10), (2, 20);
CREATE TABLE top (id int, ref int);
CREATE TABLE kid (FOREIGN KEY (ref) REFERENCES m (code)) INHERITS (top);
INSERT INTO kid VALUES (1, 10);
CREATE TYPE ref_type AS (id int, ref int);
CREATE TABLE typed OF ref_type (FOREIGN KEY (ref) REFERENCES m (code));
INSERT INTO typed VALUES (1, 10);
CREATE SCHEMA gone;
CREATE TABLE gone.notes (ref int REFERENCES m (code));
ALTER TABLE notes OWNER TO rb_kt_owner;
SELECT rowbranch.enable('m');
GRANT REFERENCES ON m TO rb_kt_owner;
DROP SCHEMA gone CASCADE;
ALTER TABLE m ADD CONSTRAINT m_zone_fk FOREIGN KEY (zone) REFERENCES zones;
SELECT rowbranch.create_branch('w');
\c
SET rowbranch.branch = 'w';
INSERT INTO m VALUES (100, 1000, 6);
\c
SET rowbranch.branch = 'main';
ALTER TABLE m ALTER COLUMN code TYPE bigint;
\c
SET rowbranch.branch = 'main';
INSERT INTO notes VALUES (3, 99);
\c
SET rowbranch.branch = 'w';
DELETE FROM m WHERE id = 2;
\c
SET rowbranch.branch = 'w';
DELETE FROM m WHERE id = 8 RETURNING pg_typeof(code);
\c
SET rowbranch.branch = 'main';
ALTER TABLE m ALTER COLUMN zone TYPE bigint;
\c
SET rowbranch.branch = 'main';
DELETE FROM zones WHERE id = 6;
\c
SET rowbranch.branch = 'w';
INSERT INTO m VALUES (101, 1010, 99);
\c
SET rowbranch.branch = 'w';
INSERT INTO m VALUES (101, 1010, 2) RETURNING pg_typeof(zone);
\c rb_key_type rb_kt_owner
ALTER TABLE notes ALTER COLUMN ref TYPE bigint;
\c rb_key_type :"boot"
SET rowbranch.branch = 'main';
ALTER TABLE zones ALTER COLUMN id TYPE bigint;
\c
SET rowbranch.branch = 'main';
INSERT INTO notes VALUES (3, 99);
\c
SET rowbranch.branch = 'main';
DELETE FROM zones WHERE id = 2;
\c
SELECT (SELECT pg_typeof(code) || ' ' || pg_typeof(zone) FROM m LIMIT 1), (SELECT pg_typeof(ref) FROM notes LIMIT 1), (SELECT pg_typeof(id) FROM zones LIMIT 1), (SELECT pg_typeof(ref) FROM kid), (SELECT pg_typeof(ref) FROM typed);
\c
SET rowbranch.branch = 'main';
ALTER TABLE m ALTER COLUMN code TYPE text;
\c
SET rowbranch.branch = 'main';
ALTER TABLE m ALTER COLUMN zone TYPE text;
\c
SET rowbranch.branch = 'main';
ALTER TABLE notes ALTER COLUMN ref TYPE text;
\c
SET rowbranch.branch = 'main';
ALTER TABLE zones ALTER COLUMN id TYPE text;
\c
SET rowbranch.branch = 'main';
ALTER TABLE top ALTER COLUMN ref TYPE text;
\c
SET rowbranch.branch = 'main';
ALTER TYPE ref_type ALTER ATTRIBUTE ref TYPE text CASCADE;
\c
SET rowbranch.branch = 'main';
ALTER TABLE m ALTER COLUMN code TYPE numeric USING code + 1;
\c
SET rowbranch.branch = 'main';
ALTER TABLE m ALTER COLUMN zone TYPE int USING zone + 10;
\c
SET rowbranch.branch = 'main';
ALTER TABLE zones ALTER COLUMN id TYPE int USING id + 10;
\c
SET rowbranch.branch = 'main';
ALTER TABLE top ALTER COLUMN ref TYPE int USING ref + 1;
\c rb_key_type rb_kt_owner
ALTER TABLE notes ALTER COLUMN ref TYPE int USING ref + 1;
\c rb_key_type :"boot"
SET rowbranch.branch = 'main';
ALTER TABLE m ALTER COLUMN zone TYPE bigint USING CASE id WHEN 100 THEN 99 ELSE zone END;
\c
SET rowbranch.branch = 'main';
ALTER TABLE zones ALTER COLUMN id TYPE bigint USING CASE id WHEN 6 THEN 7 ELSE id END;
\c
SELECT (SELECT pg_typeof(code) || ' ' || pg_typeof(zone) FROM m LIMIT 1), (SELECT pg_typeof(ref) FROM notes LIMIT 1), (SELECT pg_typeof(id) FROM zones LIMIT 1), (SELECT pg_typeof(ref) FROM kid), (SELECT pg_typeof(ref) FROM typed);
\c
SET rowbranch.branch = 'w';
SELECT code, zone FROM m WHERE id = 100;
\c rb_key_type rb_kt_owner
ALTER TABLE notes ALTER COLUMN ref TYPE bigint USING ref + 10;
\c rb_key_type :"boot"
SELECT string_agg(ref::text, ',' ORDER BY id) FROM notes;
\c
SET rowbranch.branch = 'w';
DELETE FROM m WHERE id = 3;
\c
CREATE TYPE word AS ENUM ('10', '11');
CREATE FUNCTION word_number(w word) RETURNS bigint LANGUAGE plpgsql AS $$ BEGIN IF current_user <> 'rb_kt_owner' THEN RAISE EXCEPTION 'ran as %', current_user; END IF; RETURN w::text::bigint; END $$;
CREATE CAST (word AS bigint) WITH FUNCTION word_number(word) AS IMPLICIT;
CREATE TABLE words (ref bigint REFERENCES m (code));
INSERT INTO words VALUES (10);
ALTER TABLE words OWNER TO rb_kt_owner;
\c rb_key_type rb_kt_owner
ALTER TABLE words ALTER COLUMN ref TYPE word USING '11';
ALTER TABLE words ALTER COLUMN ref TYPE word USING '10';
SELECT ref, pg_typeof(ref) FROM words;
\c rb_key_type :"boot"
DROP TABLE words;
\c
SET rowbranch.branch = 'main';
ALTER TABLE notes ALTER COLUMN ref TYPE text, ADD COLUMN again bigint REFERENCES m (code);
\c rb_key_type rb_kt_owner
ALTER TABLE notes ALTER COLUMN ref TYPE text, DROP CONSTRAINT notes_ref_fkey;
\c rb_key_type :"boot"
SELECT (SELECT pg_typeof(code) || ' ' || pg_typeof(zone) FROM m LIMIT 1), (SELECT pg_typeof(ref) FROM notes LIMIT 1), (SELECT pg_typeof(id) FROM zones LIMIT 1), (SELECT pg_typeof(ref) FROM kid), (SELECT pg_typeof(ref) FROM typed);
\c
ALTER TABLE m DROP CONSTRAINT m_zone_fk;
UPDATE m SET zone = 77 WHERE id = 1;
ALTER TABLE m ADD CONSTRAINT m_zone_late FOREIGN KEY (zone) REFERENCES zones NOT VALID;
\c
SET rowbranch.branch = 'main';
ALTER TABLE m ALTER COLUMN zone TYPE text;
\c
SET rowbranch.branch = 'main';
ALTER TABLE m ALTER COLUMN zone TYPE int;
\c
SET rowbranch.branch = 'main';
INSERT INTO m VALUES (9, 90, 88);
\c
SELECT (SELECT pg_typeof(code) || ' ' || pg_typeof(zone) FROM m LIMIT 1), (SELECT pg_typeof(ref) FROM notes LIMIT 1), (SELECT pg_typeof(id) FROM zones LIMIT 1), (SELECT pg_typeof(ref) FROM kid), (SELECT pg_typeof(ref) FROM typed);
\c
CREATE TABLE pairs (a int, b int, PRIMARY KEY (a, b));
INSERT INTO pairs VALUES (1, 2), (11, 12), (2, 2);
ALTER TABLE m ADD COLUMN a int, ADD COLUMN b int;
UPDATE m SET a = 1, b = 2 WHERE id = 1;
ALTER TABLE m ADD CONSTRAINT m_pair_fk FOREIGN KEY (a, b) REFERENCES pairs;
\c
SET rowbranch.branch = 'main';
ALTER TABLE m ALTER COLUMN a TYPE bigint USING a + 10;
\c
SET rowbranch.branch = 'main';
ALTER TABLE m ALTER COLUMN a TYPE bigint USING a + 10, ALTER COLUMN b TYPE bigint USING b + 10;
\c
SET rowbranch.branch = 'main';
ALTER TABLE m ALTER COLUMN a TYPE int USING a + 1, ALTER COLUMN b TYPE int USING b + 1;
\c
SET rowbranch.branch = 'main';
SELECT a, b, pg_typeof(a), pg_typeof(b) FROM m WHERE id = 1;
\c
SET rowbranch.branch = 'main';
ALTER TABLE c ALTER COLUMN up TYPE text;
\c
SET rowbranch.branch = 'main';
ALTER TABLE c ALTER COLUMN id TYPE text, ALTER COLUMN up TYPE text;
\c
SET rowbranch.branch = 'main';
INSERT INTO c VALUES ('x', NULL, NULL, 'y');
\c
SET rowbranch.branch = 'main';
SELECT pg_typeof(id), pg_typeof(up) FROM c LIMIT 1;
\c
SELECT rowbranch.merge('w');
SELECT string_agg(format('%s:%s:%s', id, code, zone), ',' ORDER BY id) FROM m;
\c
SELECT rowbranch.drop_branch('w');
CREATE TABLE hp (id numeric PRIMARY KEY);
INSERT INTO hp VALUES (1);
CREATE TABLE hc (id int PRIMARY KEY, ref numeric REFERENCES hp);
INSERT INTO hc VALUES (1, 1);
SELECT rowbranch.enable('hp');
SELECT rowbranch.enable('hc');
\c
ALTER TABLE hc ALTER COLUMN ref TYPE int;
\c
SELECT rowbranch.holds_by(k, true), rowbranch.holds_by(k, false) FROM rowbranch.foreign_keys k WHERE k.name = 'hc_ref_fkey';
\c
ALTER TABLE hp ALTER COLUMN id TYPE int;
\c
SELECT rowbranch.holds_by(k, true), rowbranch.holds_by(k, false) FROM rowbranch.foreign_keys k WHERE k.name = 'hc_ref_fkey';
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_key_type;
DROP OWNED BY rb_kt_owner;
DROP ROLE rb_kt_owner;
