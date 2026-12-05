\set VERBOSITY sqlstate
SELECT current_user AS boot \gset
\c
SET client_min_messages = warning;
\o /dev/null
CREATE ROLE guest;
GRANT CREATE, USAGE ON SCHEMA public TO guest;
CREATE TABLE seen (n serial PRIMARY KEY, who text, what text);
GRANT ALL ON seen, seen_n_seq TO PUBLIC;
CREATE TABLE towns (code int PRIMARY KEY, name text);
INSERT INTO towns VALUES (10, 'a'), (20, 'b'), (30, 'c');
GRANT SELECT, REFERENCES ON towns TO guest;
SET ROLE guest;
CREATE TYPE mark AS ENUM ('10', '20', '30', '999');
CREATE FUNCTION mark_to_int(m mark) RETURNS int LANGUAGE plpgsql AS $$ BEGIN INSERT INTO public.seen (who, what) VALUES (current_user, 'the cast of the key'); RETURN (m::text)::int; END $$;
CREATE CAST (mark AS int) WITH FUNCTION mark_to_int(mark) AS IMPLICIT;
CREATE FUNCTION seen_positive(q int) RETURNS boolean LANGUAGE plpgsql AS $$ BEGIN INSERT INTO public.seen (who, what) VALUES (current_user, 'the function of the CHECK constraint'); RETURN q > 0; END $$;
CREATE TABLE old (id int PRIMARY KEY, ref mark, qty int CHECK (seen_positive(qty)));
INSERT INTO old VALUES (1, '10', 1), (2, '20', 2);
ALTER TABLE old ADD CONSTRAINT old_fk FOREIGN KEY (ref) REFERENCES towns NOT VALID;
RESET ROLE;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
GRANT USAGE ON SCHEMA rowbranch TO guest;
\o
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET ROLE guest; SELECT rowbranch.enable('old');
\o
\c
SET client_min_messages = warning;
SELECT DISTINCT what || ' ran as ' || CASE who WHEN :'boot' THEN 'the bootstrap role' ELSE who END FROM seen WHERE who <> 'guest' ORDER BY 1;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET ROLE guest; ALTER TABLE old VALIDATE CONSTRAINT old_fk;
\o
\c
SET client_min_messages = warning;
SELECT DISTINCT what || ' ran as ' || CASE who WHEN :'boot' THEN 'the bootstrap role' ELSE who END FROM seen WHERE who <> 'guest' ORDER BY 1;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET ROLE guest; SELECT rowbranch.disable('old');
\o
\c
SET client_min_messages = warning;
SELECT DISTINCT what || ' ran as ' || CASE who WHEN :'boot' THEN 'the bootstrap role' ELSE who END FROM seen WHERE who <> 'guest' ORDER BY 1;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM seen;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET ROLE guest; INSERT INTO old VALUES (4, '10', 4); DELETE FROM old WHERE id = 2;
\o
\c
SET client_min_messages = warning;
SELECT DISTINCT what || ' ran as ' || CASE who WHEN :'boot' THEN 'the bootstrap role' ELSE who END FROM seen WHERE who <> 'guest' ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT c.relkind, k.convalidated FROM pg_class c JOIN pg_constraint k ON k.conrelid = c.oid AND k.conname = 'old_fk' WHERE c.oid = 'old'::regclass;
\c
SET client_min_messages = warning;
\o /dev/null
SET ROLE guest; INSERT INTO old VALUES (9, '999', 9);
\o
\c
SET client_min_messages = warning;
SELECT id, ref, qty FROM old ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE seen, towns, old;
DROP SEQUENCE IF EXISTS seen_n_seq;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP CAST (mark AS integer);
DROP FUNCTION mark_to_int(mark), seen_positive(integer);
DROP TYPE mark;
DROP OWNED BY guest;
DROP ROLE guest;
