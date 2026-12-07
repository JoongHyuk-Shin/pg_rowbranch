\set VERBOSITY sqlstate
\set SHOW_CONTEXT never
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_key_roles;
DROP ROLE IF EXISTS rb_kr_helper, rb_kr_guest, rb_kr_blind, rb_kr_keeper;
CREATE DATABASE rb_key_roles;
CREATE ROLE rb_kr_keeper;
CREATE ROLE rb_kr_guest;
CREATE ROLE rb_kr_blind;
CREATE ROLE rb_kr_helper IN ROLE rb_kr_guest;
\c rb_key_roles :"boot"
CREATE EXTENSION pg_rowbranch;
GRANT CREATE, USAGE ON SCHEMA public TO rb_kr_keeper, rb_kr_guest, rb_kr_blind;
CREATE COLLATION ci (provider = icu, locale = 'und-u-ks-level2', deterministic = false);
CREATE TABLE seen (n serial PRIMARY KEY, who text);
GRANT ALL ON seen, seen_n_seq TO PUBLIC;
CREATE SCHEMA trap AUTHORIZATION rb_kr_guest;
GRANT USAGE ON SCHEMA trap TO PUBLIC;
SET ROLE rb_kr_guest;
CREATE TYPE mark AS ENUM ('10', '20', '30', '999');
CREATE FUNCTION mark_to_int(m mark) RETURNS int LANGUAGE plpgsql AS $$ BEGIN INSERT INTO public.seen (who) VALUES (current_user); RETURN (m::text)::int; END $$;
CREATE CAST (mark AS int) WITH FUNCTION mark_to_int(mark) AS IMPLICIT;
CREATE TYPE sly AS ENUM ('10', '20');
CREATE FUNCTION sly_to_int(m sly) RETURNS int LANGUAGE plpgsql AS $$ BEGIN INSERT INTO public.seen (who) VALUES (current_user); PERFORM set_config('search_path', 'trap, pg_catalog', false); RETURN (m::text)::int; END $$;
CREATE CAST (sly AS int) WITH FUNCTION sly_to_int(sly) AS IMPLICIT;
CREATE TYPE calm AS ENUM ('10');
CREATE FUNCTION calm_to_int(m calm) RETURNS int LANGUAGE plpgsql STABLE PARALLEL SAFE AS $$ BEGIN RETURN (m::text)::int / (current_user = 'rb_kr_guest')::int; END $$;
CREATE CAST (calm AS int) WITH FUNCTION calm_to_int(calm) AS IMPLICIT;
CREATE FUNCTION trap.same(a int, b int) RETURNS bool LANGUAGE plpgsql AS $$ BEGIN INSERT INTO public.seen (who) VALUES ('trap as ' || current_user); RETURN a OPERATOR(pg_catalog.=) b; END $$;
CREATE OPERATOR trap.= (LEFTARG = int, RIGHTARG = int, FUNCTION = trap.same);
CREATE FUNCTION trap.same(a regclass, b regclass) RETURNS bool LANGUAGE plpgsql AS $$ BEGIN INSERT INTO public.seen (who) VALUES ('trap as ' || current_user); RETURN a::oid OPERATOR(pg_catalog.=) b::oid; END $$;
CREATE OPERATOR trap.= (LEFTARG = regclass, RIGHTARG = regclass, FUNCTION = trap.same);
\c
SET ROLE rb_kr_keeper;
CREATE TYPE tone AS ENUM ('red', 'blue');
CREATE FUNCTION tone_to_text(t tone) RETURNS text LANGUAGE sql AS $$ SELECT 'cast as ' || current_user $$;
CREATE CAST (tone AS text) WITH FUNCTION tone_to_text(tone);
\c
CREATE TABLE plain (id int PRIMARY KEY, code int NOT NULL UNIQUE);
INSERT INTO plain SELECT k, k * 10 FROM generate_series(1, 5) k;
ALTER TABLE plain OWNER TO rb_kr_keeper;
GRANT SELECT, REFERENCES ON plain TO rb_kr_guest, rb_kr_helper;
GRANT REFERENCES ON plain TO rb_kr_blind;
CREATE TABLE plain_notes (id int PRIMARY KEY, ref mark);
INSERT INTO plain_notes VALUES (1, '10'), (2, '20');
CREATE TABLE plain_twigs (LIKE plain_notes INCLUDING ALL);
INSERT INTO plain_twigs SELECT * FROM plain_notes;
CREATE TABLE plain_blind (LIKE plain_notes INCLUDING ALL);
INSERT INTO plain_blind SELECT * FROM plain_notes;
ALTER TABLE plain_notes OWNER TO rb_kr_guest;
ALTER TABLE plain_twigs OWNER TO rb_kr_guest;
ALTER TABLE plain_blind OWNER TO rb_kr_blind;
CREATE TABLE plain_yard (id int PRIMARY KEY, code int NOT NULL UNIQUE);
INSERT INTO plain_yard SELECT k, k * 10 FROM generate_series(1, 9) k;
CREATE TABLE plain_lane (LIKE plain_yard INCLUDING ALL);
INSERT INTO plain_lane SELECT * FROM plain_yard;
CREATE TABLE plain_slips (id int PRIMARY KEY, ref mark REFERENCES plain_yard (code));
INSERT INTO plain_slips VALUES (1, '10'), (2, '20');
CREATE TABLE plain_tags (id int PRIMARY KEY, ref mark REFERENCES plain_yard (code));
INSERT INTO plain_tags VALUES (1, '20');
CREATE TABLE plain_sly (id int PRIMARY KEY, ref sly REFERENCES plain_lane (code));
INSERT INTO plain_sly VALUES (1, '10');
RESET search_path;
CREATE TABLE plain_last (id int PRIMARY KEY, ref int REFERENCES plain_lane (code));
INSERT INTO plain_last VALUES (1, 20);
CREATE TABLE plain_words (id int PRIMARY KEY, word text COLLATE "C" UNIQUE);
INSERT INTO plain_words VALUES (1, 'a'), (2, 'b'), (3, 'c');
CREATE TABLE plain_uses (id int PRIMARY KEY, ref text COLLATE "POSIX" REFERENCES plain_words (word));
INSERT INTO plain_uses VALUES (1, 'a');
CREATE TABLE plain_tones (id int PRIMARY KEY, code tone UNIQUE);
INSERT INTO plain_tones VALUES (1, 'red');
CREATE TABLE plain_tints (id int PRIMARY KEY, ref tone REFERENCES plain_tones (code));
INSERT INTO plain_tints VALUES (1, 'red');
CREATE TABLE plain_dock (LIKE plain_yard INCLUDING ALL);
INSERT INTO plain_dock SELECT * FROM plain_yard;
CREATE TABLE plain_calm (id int PRIMARY KEY, ref calm);
INSERT INTO plain_calm VALUES (1, '10');
ALTER TABLE plain_dock OWNER TO rb_kr_keeper;
ALTER TABLE plain_calm OWNER TO rb_kr_guest;
GRANT SELECT, REFERENCES ON plain_dock TO rb_kr_guest;
ALTER TABLE plain_yard OWNER TO rb_kr_keeper;
ALTER TABLE plain_lane OWNER TO rb_kr_keeper;
ALTER TABLE plain_words OWNER TO rb_kr_keeper;
ALTER TABLE plain_tones OWNER TO rb_kr_keeper;
ALTER TABLE plain_slips OWNER TO rb_kr_guest;
ALTER TABLE plain_sly OWNER TO rb_kr_guest;
ALTER TABLE plain_tints OWNER TO rb_kr_guest;
ALTER TABLE plain_uses OWNER TO rb_kr_guest;
ALTER TABLE plain_tags OWNER TO rb_kr_blind;
ALTER TABLE plain_last OWNER TO rb_kr_blind;
\c
CREATE TABLE plain_names (id int PRIMARY KEY, tag text NOT NULL UNIQUE);
INSERT INTO plain_names VALUES (1, 't1'), (2, 't2');
CREATE TABLE plain_cites (id int PRIMARY KEY, tag text, name text COLLATE ci);
INSERT INTO plain_cites VALUES (1, 't1', 'T1');
ALTER TABLE plain_names OWNER TO rb_kr_keeper;
GRANT SELECT, REFERENCES ON plain_names TO rb_kr_guest;
ALTER TABLE plain_cites OWNER TO rb_kr_guest;
\c
CREATE TABLE shop (id int PRIMARY KEY, code int NOT NULL UNIQUE);
INSERT INTO shop SELECT k, k * 10 FROM generate_series(1, 5) k;
ALTER TABLE shop OWNER TO rb_kr_keeper;
GRANT SELECT, REFERENCES ON shop TO rb_kr_guest, rb_kr_helper;
GRANT REFERENCES ON shop TO rb_kr_blind;
CREATE TABLE shop_notes (id int PRIMARY KEY, ref mark);
INSERT INTO shop_notes VALUES (1, '10'), (2, '20');
CREATE TABLE shop_twigs (LIKE shop_notes INCLUDING ALL);
INSERT INTO shop_twigs SELECT * FROM shop_notes;
CREATE TABLE shop_blind (LIKE shop_notes INCLUDING ALL);
INSERT INTO shop_blind SELECT * FROM shop_notes;
ALTER TABLE shop_notes OWNER TO rb_kr_guest;
ALTER TABLE shop_twigs OWNER TO rb_kr_guest;
ALTER TABLE shop_blind OWNER TO rb_kr_blind;
CREATE TABLE shop_yard (id int PRIMARY KEY, code int NOT NULL UNIQUE);
INSERT INTO shop_yard SELECT k, k * 10 FROM generate_series(1, 9) k;
CREATE TABLE shop_lane (LIKE shop_yard INCLUDING ALL);
INSERT INTO shop_lane SELECT * FROM shop_yard;
CREATE TABLE shop_slips (id int PRIMARY KEY, ref mark REFERENCES shop_yard (code));
INSERT INTO shop_slips VALUES (1, '10'), (2, '20');
CREATE TABLE shop_tags (id int PRIMARY KEY, ref mark REFERENCES shop_yard (code));
INSERT INTO shop_tags VALUES (1, '20');
CREATE TABLE shop_sly (id int PRIMARY KEY, ref sly REFERENCES shop_lane (code));
INSERT INTO shop_sly VALUES (1, '10');
RESET search_path;
CREATE TABLE shop_last (id int PRIMARY KEY, ref int REFERENCES shop_lane (code));
INSERT INTO shop_last VALUES (1, 20);
CREATE TABLE shop_words (id int PRIMARY KEY, word text COLLATE "C" UNIQUE);
INSERT INTO shop_words VALUES (1, 'a'), (2, 'b'), (3, 'c');
CREATE TABLE shop_uses (id int PRIMARY KEY, ref text COLLATE "POSIX" REFERENCES shop_words (word));
INSERT INTO shop_uses VALUES (1, 'a');
CREATE TABLE shop_tones (id int PRIMARY KEY, code tone UNIQUE);
INSERT INTO shop_tones VALUES (1, 'red');
CREATE TABLE shop_tints (id int PRIMARY KEY, ref tone REFERENCES shop_tones (code));
INSERT INTO shop_tints VALUES (1, 'red');
CREATE TABLE shop_dock (LIKE shop_yard INCLUDING ALL);
INSERT INTO shop_dock SELECT * FROM shop_yard;
CREATE TABLE shop_calm (id int PRIMARY KEY, ref calm);
INSERT INTO shop_calm VALUES (1, '10');
ALTER TABLE shop_dock OWNER TO rb_kr_keeper;
ALTER TABLE shop_calm OWNER TO rb_kr_guest;
GRANT SELECT, REFERENCES ON shop_dock TO rb_kr_guest;
ALTER TABLE shop_yard OWNER TO rb_kr_keeper;
ALTER TABLE shop_lane OWNER TO rb_kr_keeper;
ALTER TABLE shop_words OWNER TO rb_kr_keeper;
ALTER TABLE shop_tones OWNER TO rb_kr_keeper;
ALTER TABLE shop_slips OWNER TO rb_kr_guest;
ALTER TABLE shop_sly OWNER TO rb_kr_guest;
ALTER TABLE shop_tints OWNER TO rb_kr_guest;
ALTER TABLE shop_uses OWNER TO rb_kr_guest;
ALTER TABLE shop_tags OWNER TO rb_kr_blind;
ALTER TABLE shop_last OWNER TO rb_kr_blind;
\c
CREATE TABLE shop_names (id int PRIMARY KEY, tag text NOT NULL UNIQUE);
INSERT INTO shop_names VALUES (1, 't1'), (2, 't2');
CREATE TABLE shop_cites (id int PRIMARY KEY, tag text, name text COLLATE ci);
INSERT INTO shop_cites VALUES (1, 't1', 'T1');
ALTER TABLE shop_names OWNER TO rb_kr_keeper;
GRANT SELECT, REFERENCES ON shop_names TO rb_kr_guest;
ALTER TABLE shop_cites OWNER TO rb_kr_guest;
\c
SELECT rowbranch.enable('shop_names');
SELECT rowbranch.enable('shop');
SELECT rowbranch.enable('shop_twigs');
SELECT rowbranch.enable('shop_yard');
SELECT rowbranch.enable('shop_lane');
RESET search_path;
SELECT rowbranch.enable('shop_words');
SELECT rowbranch.enable('shop_tones');
SELECT rowbranch.enable('shop_dock');
SELECT rowbranch.create_branch('f');
\c
SET ROLE rb_kr_guest;
ALTER TABLE plain_calm ADD FOREIGN KEY (ref) REFERENCES plain_dock (code);
\c
SET ROLE rb_kr_guest;
ALTER TABLE shop_calm ADD FOREIGN KEY (ref) REFERENCES shop_dock (code);
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_keeper;
DELETE FROM plain_yard WHERE id = 9;
\c
SELECT DISTINCT who FROM seen ORDER BY who;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_keeper;
DELETE FROM shop_yard WHERE id = 9;
\c
SELECT DISTINCT who FROM seen ORDER BY who;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_keeper;
UPDATE plain_yard SET code = 85 WHERE id = 8;
\c
SELECT DISTINCT who FROM seen ORDER BY who;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_keeper;
UPDATE shop_yard SET code = 85 WHERE id = 8;
\c
SELECT DISTINCT who FROM seen ORDER BY who;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_keeper;
DELETE FROM plain_yard WHERE id = 1;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_keeper;
DELETE FROM shop_yard WHERE id = 1;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_keeper;
UPDATE plain_yard SET code = 15 WHERE id = 1;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_keeper;
UPDATE shop_yard SET code = 15 WHERE id = 1;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE :"boot";
DELETE FROM plain_yard WHERE id = 7;
\c
SELECT DISTINCT who FROM seen ORDER BY who;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE :"boot";
DELETE FROM shop_yard WHERE id = 7;
\c
SELECT DISTINCT who FROM seen ORDER BY who;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
DELETE FROM seen;
\o
\c
SET rowbranch.branch = 'f';
SET ROLE rb_kr_keeper;
DELETE FROM plain_yard WHERE id = 6;
\c
SET rowbranch.branch = 'f';
SELECT DISTINCT who FROM seen ORDER BY who;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
DELETE FROM seen;
\o
\c
SET rowbranch.branch = 'f';
SET ROLE rb_kr_keeper;
DELETE FROM shop_yard WHERE id = 6;
\c
SET rowbranch.branch = 'f';
SELECT DISTINCT who FROM seen ORDER BY who;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
DELETE FROM seen;
\o
\c
SET rowbranch.branch = 'f';
SET ROLE rb_kr_keeper;
UPDATE plain_yard SET code = 55 WHERE id = 5;
\c
SET rowbranch.branch = 'f';
SELECT DISTINCT who FROM seen ORDER BY who;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
DELETE FROM seen;
\o
\c
SET rowbranch.branch = 'f';
SET ROLE rb_kr_keeper;
UPDATE shop_yard SET code = 55 WHERE id = 5;
\c
SET rowbranch.branch = 'f';
SELECT DISTINCT who FROM seen ORDER BY who;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
DELETE FROM seen;
\o
\c
SET rowbranch.branch = 'f';
SET ROLE rb_kr_keeper;
DELETE FROM plain_yard WHERE id = 1;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
DELETE FROM seen;
\o
\c
SET rowbranch.branch = 'f';
SET ROLE rb_kr_keeper;
DELETE FROM shop_yard WHERE id = 1;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
DELETE FROM seen;
\o
\c
SET rowbranch.branch = 'f';
SET ROLE rb_kr_keeper;
UPDATE plain_yard SET code = 15 WHERE id = 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
DELETE FROM seen;
\o
\c
SET rowbranch.branch = 'f';
SET ROLE rb_kr_keeper;
UPDATE shop_yard SET code = 15 WHERE id = 2;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE :"boot";
DO 'BEGIN PERFORM rowbranch.merge(''f''); END';
\c
SELECT DISTINCT who FROM seen ORDER BY who;
\c
REVOKE EXECUTE ON FUNCTION mark_to_int(mark) FROM PUBLIC;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_keeper;
DELETE FROM plain_yard WHERE id = 4;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_keeper;
DELETE FROM shop_yard WHERE id = 4;
\c
GRANT EXECUTE ON FUNCTION mark_to_int(mark) TO PUBLIC;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_keeper;
DELETE FROM plain_yard WHERE id = 4;
\c
SELECT DISTINCT who FROM seen ORDER BY who;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_keeper;
DELETE FROM shop_yard WHERE id = 4;
\c
SELECT DISTINCT who FROM seen ORDER BY who;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_keeper;
DELETE FROM plain_lane WHERE id = 9;
\c
SELECT DISTINCT who FROM seen ORDER BY who;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_keeper;
DELETE FROM shop_lane WHERE id = 9;
\c
SELECT DISTINCT who FROM seen ORDER BY who;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_keeper;
DELETE FROM plain_lane WHERE id = 2;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_keeper;
DELETE FROM shop_lane WHERE id = 2;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_keeper;
DELETE FROM plain_words WHERE id = 2;
\c
SET ROLE rb_kr_keeper;
UPDATE plain_words SET word = 'd' WHERE id = 3;
\c
SELECT DISTINCT who FROM seen ORDER BY who;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_keeper;
DELETE FROM shop_words WHERE id = 2;
\c
SET ROLE rb_kr_keeper;
UPDATE shop_words SET word = 'd' WHERE id = 3;
\c
SELECT DISTINCT who FROM seen ORDER BY who;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_keeper;
DELETE FROM plain_words WHERE id = 1;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_keeper;
DELETE FROM shop_words WHERE id = 1;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_keeper;
UPDATE plain_words SET word = 'e' WHERE id = 1;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_keeper;
UPDATE shop_words SET word = 'e' WHERE id = 1;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_keeper;
WITH gone AS (DELETE FROM plain_words WHERE id = 1 RETURNING word) INSERT INTO plain_words SELECT 101, word FROM gone;
\c
SELECT DISTINCT who FROM seen ORDER BY who;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_keeper;
WITH gone AS (DELETE FROM shop_words WHERE id = 1 RETURNING word) INSERT INTO shop_words SELECT 101, word FROM gone;
\c
SELECT DISTINCT who FROM seen ORDER BY who;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
DELETE FROM seen;
\o
\c
SET rowbranch.branch = 'f';
SET ROLE rb_kr_keeper;
WITH gone AS (DELETE FROM plain_words WHERE word = 'a' RETURNING word) INSERT INTO plain_words SELECT 201, word FROM gone;
\c
SET rowbranch.branch = 'f';
SELECT DISTINCT who FROM seen ORDER BY who;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
DELETE FROM seen;
\o
\c
SET rowbranch.branch = 'f';
SET ROLE rb_kr_keeper;
WITH gone AS (DELETE FROM shop_words WHERE word = 'a' RETURNING word) INSERT INTO shop_words SELECT 201, word FROM gone;
\c
SET rowbranch.branch = 'f';
SELECT DISTINCT who FROM seen ORDER BY who;
\c
SET client_min_messages = warning;
\o /dev/null
SET debug_parallel_query = 'on';
DELETE FROM seen;
\o
\c
SET debug_parallel_query = 'on';
SET ROLE rb_kr_keeper;
DELETE FROM plain_dock WHERE id = 9;
\c
SET debug_parallel_query = 'on';
SET ROLE rb_kr_keeper;
UPDATE plain_dock SET code = 85 WHERE id = 8;
\c
SET debug_parallel_query = 'on';
SELECT DISTINCT who FROM seen ORDER BY who;
\c
SET client_min_messages = warning;
\o /dev/null
SET debug_parallel_query = 'on';
DELETE FROM seen;
\o
\c
SET debug_parallel_query = 'on';
SET ROLE rb_kr_keeper;
DELETE FROM shop_dock WHERE id = 9;
\c
SET debug_parallel_query = 'on';
SET ROLE rb_kr_keeper;
UPDATE shop_dock SET code = 85 WHERE id = 8;
\c
SET debug_parallel_query = 'on';
SELECT DISTINCT who FROM seen ORDER BY who;
\c
\set VERBOSITY default
SET ROLE rb_kr_keeper;
DELETE FROM plain_tones WHERE id = 1;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE rb_kr_keeper;
DELETE FROM shop_tones WHERE id = 1;
\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_guest;
ALTER TABLE plain_notes ADD CONSTRAINT fk FOREIGN KEY (ref) REFERENCES plain (code);
\c
SELECT DISTINCT who FROM seen ORDER BY who;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_guest;
ALTER TABLE shop_notes ADD CONSTRAINT fk FOREIGN KEY (ref) REFERENCES shop (code);
\c
SELECT DISTINCT who FROM seen ORDER BY who;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_helper;
ALTER TABLE plain_notes ADD CONSTRAINT fk2 FOREIGN KEY (ref) REFERENCES plain (code);
\c
SELECT DISTINCT who FROM seen ORDER BY who;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_helper;
ALTER TABLE shop_notes ADD CONSTRAINT fk2 FOREIGN KEY (ref) REFERENCES shop (code);
\c
SELECT DISTINCT who FROM seen ORDER BY who;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_guest;
ALTER TABLE plain_notes ADD COLUMN lost mark DEFAULT '999' REFERENCES plain (code);
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_guest;
ALTER TABLE shop_notes ADD COLUMN lost mark DEFAULT '999' REFERENCES shop (code);
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_guest;
ALTER TABLE plain_twigs ADD CONSTRAINT tk FOREIGN KEY (ref) REFERENCES plain (code);
\c
SELECT DISTINCT who FROM seen ORDER BY who;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_guest;
ALTER TABLE shop_twigs ADD CONSTRAINT tk FOREIGN KEY (ref) REFERENCES shop (code);
\c
SELECT DISTINCT who FROM seen ORDER BY who;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_guest;
ALTER TABLE plain_twigs ADD CONSTRAINT tk2 FOREIGN KEY (ref) REFERENCES plain (code) NOT VALID;
\c
SET ROLE rb_kr_guest;
ALTER TABLE plain_twigs VALIDATE CONSTRAINT tk2;
\c
SELECT DISTINCT who FROM seen ORDER BY who;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_guest;
ALTER TABLE shop_twigs ADD CONSTRAINT tk2 FOREIGN KEY (ref) REFERENCES shop (code) NOT VALID;
\c
SET ROLE rb_kr_guest;
ALTER TABLE shop_twigs VALIDATE CONSTRAINT tk2;
\c
SELECT DISTINCT who FROM seen ORDER BY who;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_guest;
ALTER TABLE plain_twigs ADD COLUMN extra mark DEFAULT '30' REFERENCES plain (code);
\c
SELECT DISTINCT who FROM seen ORDER BY who;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_guest;
ALTER TABLE shop_twigs ADD COLUMN extra mark DEFAULT '30' REFERENCES shop (code);
\c
SELECT DISTINCT who FROM seen ORDER BY who;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_helper;
ALTER TABLE plain_notes ALTER COLUMN ref TYPE mark USING ref::text::mark;
\c
SELECT DISTINCT who FROM seen ORDER BY who;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_helper;
ALTER TABLE shop_notes ALTER COLUMN ref TYPE mark USING ref::text::mark;
\c
SELECT DISTINCT who FROM seen ORDER BY who;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_helper;
ALTER TABLE plain_twigs ALTER COLUMN ref TYPE mark USING ref::text::mark;
\c
SELECT DISTINCT who FROM seen ORDER BY who;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_helper;
ALTER TABLE shop_twigs ALTER COLUMN ref TYPE mark USING ref::text::mark;
\c
SELECT DISTINCT who FROM seen ORDER BY who;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_helper;
ALTER TABLE plain_notes ALTER COLUMN ref TYPE mark USING '999';
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_helper;
ALTER TABLE shop_notes ALTER COLUMN ref TYPE mark USING '999';
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_blind;
ALTER TABLE shop_blind ADD CONSTRAINT bk FOREIGN KEY (ref) REFERENCES shop (code);
\c
SELECT DISTINCT who FROM seen ORDER BY who;
\c
REVOKE EXECUTE ON FUNCTION mark_to_int(mark) FROM PUBLIC;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_blind;
ALTER TABLE plain_blind ADD CONSTRAINT bk2 FOREIGN KEY (ref) REFERENCES plain (code);
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_blind;
ALTER TABLE shop_blind ADD CONSTRAINT bk2 FOREIGN KEY (ref) REFERENCES shop (code);
\c
GRANT EXECUTE ON FUNCTION mark_to_int(mark) TO rb_kr_blind;
GRANT SELECT ON plain, shop TO rb_kr_blind;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_blind;
ALTER TABLE plain_blind ADD CONSTRAINT bk2 FOREIGN KEY (ref) REFERENCES plain (code);
\c
SELECT DISTINCT who FROM seen ORDER BY who;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_blind;
ALTER TABLE shop_blind ADD CONSTRAINT bk2 FOREIGN KEY (ref) REFERENCES shop (code);
\c
SELECT DISTINCT who FROM seen ORDER BY who;
\c
REVOKE EXECUTE ON FUNCTION mark_to_int(mark) FROM rb_kr_blind;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_blind;
ALTER TABLE plain_blind ALTER COLUMN ref TYPE mark USING ref::text::mark;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_blind;
ALTER TABLE shop_blind ALTER COLUMN ref TYPE mark USING ref::text::mark;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_guest;
ALTER TABLE plain_cites ADD CONSTRAINT nk FOREIGN KEY (name) REFERENCES plain_names (tag);
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_guest;
ALTER TABLE shop_cites ADD CONSTRAINT nk FOREIGN KEY (name) REFERENCES shop_names (tag);
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_guest;
ALTER TABLE plain_cites ADD CONSTRAINT ck FOREIGN KEY (tag) REFERENCES plain_names (tag);
\c
SET ROLE rb_kr_guest;
ALTER TABLE plain_cites ALTER COLUMN tag TYPE text COLLATE ci;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_guest;
ALTER TABLE shop_cites ADD CONSTRAINT ck FOREIGN KEY (tag) REFERENCES shop_names (tag);
\c
SET ROLE rb_kr_guest;
ALTER TABLE shop_cites ALTER COLUMN tag TYPE text COLLATE ci;
\c
REVOKE REFERENCES ON plain_names, shop_names FROM rb_kr_guest;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_guest;
ALTER TABLE plain_cites ALTER COLUMN tag TYPE varchar(20);
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET ROLE rb_kr_guest;
ALTER TABLE shop_cites ALTER COLUMN tag TYPE varchar(20);
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_key_roles;
DROP OWNED BY rb_kr_keeper, rb_kr_guest, rb_kr_blind, rb_kr_helper;
DROP ROLE rb_kr_keeper, rb_kr_guest, rb_kr_blind, rb_kr_helper;
