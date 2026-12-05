\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE ROLE keeper;
CREATE ROLE guest;
GRANT CREATE, USAGE ON SCHEMA public TO keeper, guest;
CREATE TABLE seen (n serial PRIMARY KEY, who text);
GRANT ALL ON seen, seen_n_seq TO PUBLIC;
SET ROLE guest;
CREATE TYPE mark AS ENUM ('10', '20', '30', '40', '999');
CREATE FUNCTION mark_to_int(m mark) RETURNS int LANGUAGE plpgsql AS $$ BEGIN INSERT INTO public.seen (who) VALUES (current_user); RETURN (m::text)::int; END $$;
CREATE CAST (mark AS int) WITH FUNCTION mark_to_int(mark) AS IMPLICIT;
RESET ROLE;
CREATE TABLE shop (id int PRIMARY KEY, code int NOT NULL UNIQUE, note text);
INSERT INTO shop SELECT k, k * 10, 'n' || k FROM generate_series(1, 5) k;
ALTER TABLE shop OWNER TO keeper;
GRANT SELECT, REFERENCES ON shop TO guest;
CREATE TABLE shop_notes (id int PRIMARY KEY, ref mark, body text);
INSERT INTO shop_notes VALUES (1, '10', 'a'), (2, '20', 'b');
ALTER TABLE shop_notes OWNER TO guest;
CREATE TABLE twin (id int PRIMARY KEY, code int NOT NULL UNIQUE, note text);
INSERT INTO twin SELECT k, k * 10, 'n' || k FROM generate_series(1, 5) k;
ALTER TABLE twin OWNER TO keeper;
GRANT SELECT, REFERENCES ON twin TO guest;
CREATE TABLE twin_notes (id int PRIMARY KEY, ref mark, body text);
INSERT INTO twin_notes VALUES (1, '10', 'a'), (2, '20', 'b');
ALTER TABLE twin_notes OWNER TO guest;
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
SET ROLE guest; DELETE FROM seen; ALTER TABLE twin_notes ADD CONSTRAINT twin_notes_fk FOREIGN KEY (ref) REFERENCES twin (code); SELECT DISTINCT who FROM seen ORDER BY who;
\c
SET client_min_messages = warning;
SET ROLE guest; DELETE FROM seen; ALTER TABLE shop_notes ADD CONSTRAINT shop_notes_fk FOREIGN KEY (ref) REFERENCES shop (code); SELECT DISTINCT who FROM seen ORDER BY who;
\c
SET client_min_messages = warning;
SET ROLE guest; INSERT INTO twin_notes VALUES (3, '30', 'c') RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE guest; INSERT INTO shop_notes VALUES (3, '30', 'c') RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE guest; INSERT INTO twin_notes VALUES (4, '999', 'orphan');
\c
SET client_min_messages = warning;
SET ROLE guest; INSERT INTO shop_notes VALUES (4, '999', 'orphan');
\c
SET client_min_messages = warning;
SET ROLE guest; INSERT INTO twin_notes VALUES (5, '20', 'f') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE guest; INSERT INTO shop_notes VALUES (5, '20', 'f') RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE keeper; DELETE FROM twin WHERE id = 1;
\c
SET client_min_messages = warning;
SET ROLE keeper; DELETE FROM shop WHERE id = 1;
\c
SET client_min_messages = warning;
SET ROLE guest; UPDATE twin_notes SET ref = '40' WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE guest; UPDATE shop_notes SET ref = '40' WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE keeper; DELETE FROM seen; DELETE FROM twin WHERE id = 5 RETURNING id; SELECT DISTINCT who FROM seen ORDER BY who;
\c
SET client_min_messages = warning;
SET ROLE keeper; DELETE FROM seen; DELETE FROM shop WHERE id = 5 RETURNING id; SELECT DISTINCT who FROM seen ORDER BY who;
\c
SET client_min_messages = warning;
SET ROLE keeper; DELETE FROM seen; UPDATE twin SET code = 15 WHERE id = 1 RETURNING id; SELECT DISTINCT who FROM seen ORDER BY who;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE keeper; DELETE FROM seen; UPDATE shop SET code = 15 WHERE id = 1 RETURNING id; SELECT DISTINCT who FROM seen ORDER BY who;
\c
SET client_min_messages = warning;
SET ROLE keeper; DELETE FROM seen; UPDATE twin SET code = 45 WHERE id = 4;
\c
SET client_min_messages = warning;
SET ROLE keeper; DELETE FROM seen; UPDATE shop SET code = 45 WHERE id = 4;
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
DROP TABLE seen, shop_notes, twin, twin_notes, shop;
DROP SEQUENCE IF EXISTS seen_n_seq;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP CAST (mark AS integer);
DROP FUNCTION mark_to_int(mark);
DROP TYPE mark;
DROP OWNED BY keeper, guest;
DROP ROLE keeper, guest;
