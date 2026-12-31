\set VERBOSITY terse
\set SHOW_CONTEXT never
SET client_min_messages = warning;
CREATE EXTENSION IF NOT EXISTS pg_rowbranch;
RESET client_min_messages;
CREATE SCHEMA alter_on_a_branch;
SET search_path = alter_on_a_branch;
CREATE TABLE parent (id integer PRIMARY KEY);
CREATE TABLE ticket (id integer PRIMARY KEY, ref integer, price integer, note text);
CREATE TABLE outside (id integer, ref integer);
INSERT INTO parent VALUES (1), (2);
INSERT INTO ticket VALUES (1, 1, 10, 'one'), (2, 2, 20, 'two'), (3, 2, 30, 'three');
INSERT INTO outside VALUES (1, 2);
SELECT rowbranch.enable('parent'), rowbranch.enable('ticket');
SELECT rowbranch.create_tag('noon');
SELECT rowbranch.create_branch('b');
UPDATE ticket SET note = 'main' WHERE id IN (2, 3);
SET rowbranch.branch = 'b';
DELETE FROM parent WHERE id = 2;
INSERT INTO parent VALUES (9);
UPDATE ticket SET note = 'branch' WHERE id IN (2, 3);
RESET rowbranch.branch;
SELECT rowbranch.resolve('b', 'ticket', '{"id": 2}', 'mine');
CREATE FUNCTION parents() RETURNS text LANGUAGE plpgsql AS $$ BEGIN RETURN (SELECT string_agg(id::text, ' ' ORDER BY id) FROM parent); END $$;
CREATE FUNCTION is_parent(integer) RETURNS boolean LANGUAGE plpgsql AS $$ BEGIN RETURN EXISTS (SELECT 1 FROM alter_on_a_branch.parent WHERE id = $1); END $$;
ALTER TABLE outside ADD CONSTRAINT held_by_main CHECK (is_parent(ref)) NOT VALID, ADD CONSTRAINT broken_by_main CHECK (is_parent(ref + 7)) NOT VALID;

CREATE FUNCTION everything() RETURNS text LANGUAGE plpgsql AS $$
DECLARE
    reader text;
    found text := '';
BEGIN
    FOREACH reader IN ARRAY ARRAY['b', 'noon', 'main'] LOOP
        PERFORM set_config('rowbranch.branch', reader, true);
        found := concat_ws(E'\n', found, reader, (SELECT string_agg(t::text, ' ' ORDER BY id) FROM ticket t));
    END LOOP;
    RETURN concat_ws(E'\n', found, (SELECT string_agg(o::text, ' ') FROM outside o),
                     (SELECT string_agg(pk || op, ' ' ORDER BY pk) FROM rowbranch.diff('b')),
                     (SELECT string_agg(pk::text, ' ' ORDER BY pk) FROM rowbranch.conflicts_from('b')),
                     (SELECT string_agg(conname, ' ' ORDER BY conname) FROM pg_constraint WHERE connamespace = 'alter_on_a_branch'::regnamespace AND convalidated));
END
$$;
CREATE FUNCTION left_by(statement text, ran_on text) RETURNS text LANGUAGE plpgsql AS $$
BEGIN
    PERFORM set_config('rowbranch.branch', ran_on, true);
    EXECUTE statement;
    RAISE EXCEPTION USING ERRCODE = 'RB999', MESSAGE = everything();
EXCEPTION
    WHEN SQLSTATE 'RB999' THEN RETURN SQLERRM;
    WHEN OTHERS THEN RETURN SQLSTATE || ' ' || SQLERRM;
END
$$;
\echo == a statement leaves the same from a session on main, on a branch and on a tag
\pset format unaligned
SELECT statement, from_main, left_by(statement, 'b') = from_main AS same_from_the_branch, left_by(statement, 'noon') = from_main AS same_from_the_tag
  FROM unnest(ARRAY[$$ALTER TABLE ticket ALTER COLUMN note TYPE varchar(40) USING note || ' of ' || parents()$$,
                    'ALTER TABLE ticket ADD COLUMN twice integer GENERATED ALWAYS AS (price * 2) STORED',
                    'ALTER TABLE ticket ADD COLUMN first integer DEFAULT 1 REFERENCES parent',
                    'ALTER TABLE ticket ADD COLUMN drawn text DEFAULT parents() || left(random()::text, 0)',
                    'ALTER TABLE ticket ADD CHECK (is_parent(ref))',
                    'ALTER TABLE outside VALIDATE CONSTRAINT held_by_main',
                    'ALTER TABLE outside VALIDATE CONSTRAINT broken_by_main',
                    'ALTER TABLE outside ADD COLUMN read text DEFAULT parents()',
                    'ALTER TABLE ticket ALTER COLUMN price TYPE bigint USING 60 / (price - 30)']) WITH ORDINALITY AS run(statement, position)
 CROSS JOIN LATERAL (SELECT left_by(statement, 'main') OFFSET 0) AS main(from_main)
 ORDER BY position;
\pset format aligned

\echo == the session is on its branch again behind the statement
SET rowbranch.branch = 'b';
PREPARE read AS SELECT string_agg(id::text, ' ' ORDER BY id) AS parents FROM parent;
EXECUTE read;
ALTER TABLE outside ADD CHECK (is_parent(ref + 7));
EXECUTE read;
CREATE FUNCTION alters() RETURNS text LANGUAGE plpgsql AS $$ BEGIN ALTER TABLE outside ADD COLUMN in_a_function text DEFAULT parents(); INSERT INTO parent VALUES (10); RETURN parents(); END $$;
SELECT alters();
DO $$
BEGIN
    BEGIN
        ALTER TABLE outside ADD CHECK (is_parent(ref + 7));
    EXCEPTION WHEN check_violation THEN
        INSERT INTO parent VALUES (11);
    END;
    ALTER TABLE outside ADD COLUMN in_a_block text DEFAULT parents();
    INSERT INTO parent VALUES (12);
END
$$;
CREATE PROCEDURE alters_and_commits() LANGUAGE plpgsql AS $$
BEGIN
    ALTER TABLE outside ADD COLUMN in_a_procedure text DEFAULT parents();
    COMMIT;
    INSERT INTO parent VALUES (13);
    ALTER TABLE outside ADD COLUMN behind_a_commit text DEFAULT parents();
    ROLLBACK;
    INSERT INTO parent VALUES (14);
END
$$;
CALL alters_and_commits();
ALTER TABLE outside ADD COLUMN in_a_message text DEFAULT parents()\; INSERT INTO parent VALUES (15)\; SELECT parents();
SELECT * FROM outside;
RESET rowbranch.branch;
EXECUTE read;

\echo == a plan of the branch is not used on main
CREATE FUNCTION planned_on_the_branch() RETURNS text LANGUAGE plpgsql AS $$ BEGIN RETURN (SELECT string_agg(id::text, ' ' ORDER BY id) FROM parent); END $$;
SET rowbranch.branch = 'b';
SELECT planned_on_the_branch();
ALTER TABLE outside ADD COLUMN behind_a_plan text DEFAULT planned_on_the_branch();
SELECT behind_a_plan, planned_on_the_branch() FROM outside;
RESET rowbranch.branch;

\echo == what the statement calls may not write an enabled table
CREATE FUNCTION runs(statement text) RETURNS text LANGUAGE plpgsql AS $$ BEGIN EXECUTE statement; RETURN statement; END $$;
SET rowbranch.branch = 'b';
\set VERBOSITY default
ALTER TABLE outside ADD COLUMN inserted text DEFAULT runs('INSERT INTO parent VALUES (100)');
ALTER TABLE outside ADD COLUMN merged text DEFAULT runs($$SELECT rowbranch.merge_from('b')$$);
\set VERBOSITY terse
ALTER TABLE outside ADD COLUMN copied text DEFAULT runs('COPY parent FROM PROGRAM ''echo 101''');
ALTER TABLE outside ADD COLUMN emptied text DEFAULT runs('TRUNCATE parent');
ALTER TABLE outside ADD COLUMN explained text DEFAULT runs('EXPLAIN INSERT INTO parent VALUES (102)');
ALTER TABLE outside ADD COLUMN analyzed text DEFAULT runs('EXPLAIN ANALYZE INSERT INTO parent VALUES (103)');
CREATE TABLE log (id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY, tag text);
SELECT rowbranch.enable('log');
CREATE FUNCTION write_down() RETURNS event_trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO alter_on_a_branch.log (tag) VALUES (tg_tag); END $$;
CREATE EVENT TRIGGER write_down ON ddl_command_end WHEN TAG IN ('ALTER TABLE', 'COMMENT') EXECUTE FUNCTION write_down();
COMMENT ON TABLE outside IS 'has no branches';
ALTER TABLE outside ADD COLUMN logged text;
\echo == a rename and a move to another schema check no row and stay on the branch
ALTER TABLE outside RENAME ref TO named;
ALTER TABLE outside SET SCHEMA public;
ALTER TABLE public.outside SET SCHEMA alter_on_a_branch;
SELECT id, tag FROM log ORDER BY id;
\echo == unless the function says where
ALTER FUNCTION write_down() SET rowbranch.branch = 'main';
ALTER TABLE outside ADD COLUMN logged_on_main text;
SELECT id, tag FROM log ORDER BY id;
SET rowbranch.branch = 'main';
SELECT id, tag FROM log ORDER BY id;
DROP EVENT TRIGGER write_down;

\echo == a branch set inside for the session
SET rowbranch.branch = 'b';
\set VERBOSITY default
ALTER TABLE outside ADD COLUMN moved text DEFAULT set_config('rowbranch.branch', 'main', left(random()::text, 0) <> '');
\set VERBOSITY terse
ALTER TABLE outside ADD COLUMN moved text DEFAULT set_config('rowbranch.branch', 'noon', left(random()::text, 0) <> '');
ALTER TABLE outside ADD COLUMN moved text DEFAULT set_config('rowbranch.branch', 'main', left(random()::text, 0) = '');
SHOW rowbranch.branch;

\echo == a statement that commits on its way
CREATE TABLE place (id integer PRIMARY KEY) PARTITION BY RANGE (id);
CREATE TABLE place_1 PARTITION OF place FOR VALUES FROM (0) TO (10);
CREATE TABLE place_2 PARTITION OF place FOR VALUES FROM (10) TO (20);
INSERT INTO place VALUES (1), (11);
CREATE TABLE visit (id integer PRIMARY KEY, place_id integer REFERENCES place);
INSERT INTO visit VALUES (1, 1);
SELECT rowbranch.enable('visit');
SELECT rowbranch.create_branch('v');
SET rowbranch.branch = 'v';
DELETE FROM visit;
ALTER TABLE place DETACH PARTITION place_1 CONCURRENTLY;
ALTER TABLE place DETACH PARTITION place_2 CONCURRENTLY;
SELECT count(*) AS visits_on_the_branch FROM visit;
RESET rowbranch.branch;

SELECT rowbranch.drop_branch('v'), rowbranch.drop_branch('b'), rowbranch.drop_tag('noon');
SELECT rowbranch.disable(relid) FROM rowbranch.enabled WHERE relid IN ('parent'::regclass, 'ticket'::regclass, 'log'::regclass, 'visit'::regclass);
SET client_min_messages = warning;
DROP SCHEMA alter_on_a_branch CASCADE;
