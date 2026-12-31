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

\echo == a table of a type follows the type on main too
CREATE TYPE shape AS (id integer, ref bigint);
CREATE TABLE shaped OF shape (CHECK (is_parent(ref::integer)));
INSERT INTO shaped VALUES (1, 2);
SET rowbranch.branch = 'b';
ALTER TYPE shape ALTER ATTRIBUTE ref TYPE integer CASCADE;
RESET rowbranch.branch;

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

\echo == each statement that PostgreSQL parses as an ALTER TABLE is on main, and those beside them are not
CREATE TABLE plain (id integer PRIMARY KEY);
CREATE SEQUENCE numbers;
CREATE VIEW seen AS SELECT id FROM plain;
CREATE MATERIALIZED VIEW stored AS SELECT id FROM plain;
CREATE TYPE pair AS (one integer);
CREATE FOREIGN DATA WRAPPER nowhere;
CREATE SERVER nobody FOREIGN DATA WRAPPER nowhere;
CREATE FOREIGN TABLE far (id integer) SERVER nobody;
CREATE TABLE told (id integer GENERATED ALWAYS AS IDENTITY, tag text, branch text);
CREATE FUNCTION tell() RETURNS event_trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO alter_on_a_branch.told (tag, branch) VALUES (tg_tag, current_setting('rowbranch.branch')); END $$;
CREATE EVENT TRIGGER tell ON ddl_command_end WHEN TAG IN ('ALTER TABLE', 'ALTER INDEX', 'ALTER VIEW', 'ALTER MATERIALIZED VIEW', 'ALTER FOREIGN TABLE', 'ALTER SEQUENCE', 'ALTER TYPE') EXECUTE FUNCTION tell();
SET rowbranch.branch = 'b';
ALTER TABLE plain SET (fillfactor = 90);
ALTER INDEX plain_pkey SET (fillfactor = 80);
ALTER VIEW seen SET (security_barrier);
ALTER MATERIALIZED VIEW stored SET (fillfactor = 90);
ALTER FOREIGN TABLE far ADD COLUMN more integer;
ALTER SEQUENCE numbers OWNER TO CURRENT_USER;
ALTER SEQUENCE numbers SET UNLOGGED;
ALTER TYPE pair ADD ATTRIBUTE two integer;
ALTER SEQUENCE numbers RESTART;
ALTER TYPE pair OWNER TO CURRENT_USER;
ALTER INDEX plain_pkey DEPENDS ON EXTENSION plpgsql;
SELECT tag, branch FROM told ORDER BY id;
RESET rowbranch.branch;
DROP EVENT TRIGGER tell;
DROP FOREIGN DATA WRAPPER nowhere CASCADE;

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

\echo == a partition is not taken off while a branch reads a row that references it
CREATE TABLE town (id integer PRIMARY KEY) PARTITION BY RANGE (id);
CREATE TABLE town_1 PARTITION OF town FOR VALUES FROM (0) TO (10);
CREATE TABLE town_2 PARTITION OF town FOR VALUES FROM (10) TO (20);
INSERT INTO town VALUES (1), (11);
CREATE TABLE plain_trip (id integer PRIMARY KEY, town_id integer REFERENCES town);
CREATE TABLE trip (id integer PRIMARY KEY, town_id integer REFERENCES town);
CREATE TABLE stay (id integer PRIMARY KEY, town_id integer REFERENCES town_2);
SELECT rowbranch.enable('trip'), rowbranch.enable('stay'), rowbranch.create_branch('w');
SET rowbranch.branch = 'w';
BEGIN ISOLATION LEVEL REPEATABLE READ;
ALTER TABLE town DETACH PARTITION town_2;
ROLLBACK;
INSERT INTO plain_trip VALUES (1, 11);
\set VERBOSITY default
ALTER TABLE town DETACH PARTITION town_2;
ALTER TABLE town DETACH PARTITION town_2 CONCURRENTLY;
DELETE FROM plain_trip;
INSERT INTO trip VALUES (1, 11);
INSERT INTO stay VALUES (1, 11);
ALTER TABLE town DETACH PARTITION town_2;
ALTER TABLE town DETACH PARTITION town_2 CONCURRENTLY;
SET rowbranch.branch = 'main';
ALTER TABLE town DETACH PARTITION town_2;
ALTER TABLE town DETACH PARTITION town_2 CONCURRENTLY;
BEGIN;
CREATE TABLE town_else PARTITION OF town DEFAULT;
ALTER TABLE town DETACH PARTITION town_2;
ROLLBACK;
BEGIN;
INSERT INTO trip VALUES (2, 11);
ALTER TABLE town DETACH PARTITION town_2;
ROLLBACK;
BEGIN ISOLATION LEVEL REPEATABLE READ;
ALTER TABLE town DETACH PARTITION town_2;
ROLLBACK;
BEGIN;
ALTER TABLE town DETACH PARTITION town_2 CONCURRENTLY;
ROLLBACK;
ALTER TABLE place DETACH PARTITION town_2;
\set VERBOSITY terse
\echo == and is taken off where no branch reads one
BEGIN;
ALTER TABLE town DETACH PARTITION town_1;
ROLLBACK;
INSERT INTO trip VALUES (2, 11);
SELECT rowbranch.create_tag('trip_on_main');
SELECT rowbranch.create_branch('late');
SELECT rowbranch.create_branch('of_w', 'w');
DELETE FROM trip;
SET rowbranch.branch = 'w';
DELETE FROM trip;
ALTER TABLE town DETACH PARTITION town_2;
SET rowbranch.branch = 'late';
DELETE FROM trip;
SET rowbranch.branch = 'w';
\set VERBOSITY default
ALTER TABLE town DETACH PARTITION town_2;
\set VERBOSITY terse
SELECT rowbranch.drop_branch('of_w');
BEGIN;
ALTER TABLE town DETACH PARTITION town_2;
ROLLBACK;
ALTER TABLE town DETACH PARTITION town_2 CONCURRENTLY;
SELECT count(*) AS partitions FROM pg_inherits WHERE inhparent = 'town'::regclass;

\echo == a partition is not put on while its rows break a key on a branch
CREATE TABLE land (id integer PRIMARY KEY);
CREATE TABLE plain_land (id integer PRIMARY KEY);
CREATE TABLE county (id integer, land_id integer REFERENCES land) PARTITION BY RANGE (id);
CREATE TABLE plain_county (id integer, land_id integer REFERENCES plain_land) PARTITION BY RANGE (id);
CREATE TABLE county_not_validated (id integer, land_id integer) PARTITION BY RANGE (id);
CREATE TABLE shire (id integer, land_id integer);
INSERT INTO land VALUES (1), (2);
INSERT INTO plain_land VALUES (1);
INSERT INTO shire VALUES (1, 2);
RESET rowbranch.branch;
SELECT rowbranch.enable('land');
SET rowbranch.branch = 'w';
BEGIN;
ALTER TABLE county ATTACH PARTITION shire FOR VALUES FROM (0) TO (10);
ROLLBACK;
DELETE FROM land WHERE id = 2;
\set VERBOSITY default
BEGIN ISOLATION LEVEL REPEATABLE READ;
ALTER TABLE county ATTACH PARTITION shire FOR VALUES FROM (0) TO (10);
ROLLBACK;
BEGIN ISOLATION LEVEL REPEATABLE READ;
ALTER TABLE shire ADD CONSTRAINT to_land FOREIGN KEY (land_id) REFERENCES land;
ROLLBACK;
ALTER TABLE plain_county ATTACH PARTITION shire FOR VALUES FROM (0) TO (10);
ALTER TABLE county ATTACH PARTITION shire FOR VALUES FROM (0) TO (10);
SET rowbranch.branch = 'main';
ALTER TABLE county ATTACH PARTITION shire FOR VALUES FROM (0) TO (10);
ALTER TABLE county ATTACH PARTITION shire DEFAULT;
\set VERBOSITY terse
\echo == and is put on where PostgreSQL asks nothing of a plain table
ALTER TABLE county_not_validated ADD CONSTRAINT not_validated FOREIGN KEY (land_id) REFERENCES land NOT VALID;
ALTER TABLE county_not_validated ATTACH PARTITION shire FOR VALUES FROM (0) TO (10);
ALTER TABLE county_not_validated DETACH PARTITION shire;
ALTER TABLE shire DROP CONSTRAINT not_validated;
DELETE FROM shire;
ALTER TABLE shire ADD CONSTRAINT valid_before FOREIGN KEY (land_id) REFERENCES land;
INSERT INTO shire VALUES (1, 2);
ALTER TABLE county ATTACH PARTITION shire FOR VALUES FROM (0) TO (10);
SELECT count(*) AS partitions FROM pg_inherits WHERE inhparent = 'county'::regclass;
\echo == nor is a table asked about that an event trigger makes for the statement
CREATE FUNCTION makes_a_table() RETURNS event_trigger LANGUAGE plpgsql AS $$ BEGIN CREATE TABLE made (id integer, land_id integer); INSERT INTO made VALUES (21, 2); END $$;
BEGIN;
CREATE EVENT TRIGGER makes_a_table ON ddl_command_start WHEN TAG IN ('ALTER TABLE') EXECUTE FUNCTION makes_a_table();
ALTER TABLE county ATTACH PARTITION made FOR VALUES FROM (20) TO (30);
SET LOCAL rowbranch.branch = 'w';
SELECT id AS without_land FROM county WHERE id > 20 AND NOT EXISTS (SELECT 1 FROM land WHERE land.id = land_id);
ROLLBACK;
\echo == a name that finds a table goes on naming it when an event trigger makes another one of that name
CREATE SCHEMA alter_ahead;
CREATE FUNCTION makes_others() RETURNS event_trigger LANGUAGE plpgsql AS $$
BEGIN
    CREATE TABLE alter_ahead.county (id integer, land_id integer) PARTITION BY RANGE (id);
    CREATE TABLE alter_ahead.isle (id integer, land_id integer);
    INSERT INTO alter_ahead.isle VALUES (21, 2);
END
$$;
CREATE TABLE isle (id integer, land_id integer);
BEGIN;
CREATE EVENT TRIGGER makes_others ON ddl_command_start WHEN TAG IN ('ALTER TABLE') EXECUTE FUNCTION makes_others();
SET LOCAL search_path = alter_ahead, alter_on_a_branch;
ALTER TABLE county ATTACH PARTITION isle FOR VALUES FROM (20) TO (30);
SET LOCAL search_path = alter_on_a_branch;
SELECT inhparent::regclass, inhrelid::regclass FROM pg_inherits WHERE inhrelid IN ('isle'::regclass, 'alter_ahead.isle'::regclass);
ROLLBACK;
\echo == and is looked up again where a function runs the statement again
CREATE TABLE alter_ahead.county (id integer) PARTITION BY RANGE (id);
CREATE TABLE alter_ahead.isle (id integer);
CREATE FUNCTION puts_the_isle_on() RETURNS void LANGUAGE plpgsql AS $$ BEGIN ALTER TABLE county ATTACH PARTITION isle FOR VALUES FROM (20) TO (30); END $$;
SELECT puts_the_isle_on();
SET search_path = alter_ahead, alter_on_a_branch;
SELECT puts_the_isle_on();
SET search_path = alter_on_a_branch;
SELECT inhparent::regclass, inhrelid::regclass FROM pg_inherits WHERE inhrelid IN ('isle'::regclass, 'alter_ahead.isle'::regclass) ORDER BY inhrelid::regclass::text;
\echo == nor is a partition taken off that no branch was asked about
CREATE TABLE quay (id integer PRIMARY KEY) PARTITION BY RANGE (id);
CREATE TABLE quay_1 PARTITION OF quay FOR VALUES FROM (0) TO (10);
CREATE TABLE alter_ahead.unnamed (id integer PRIMARY KEY) PARTITION BY RANGE (id);
CREATE TABLE alter_ahead.unnamed_1 PARTITION OF alter_ahead.unnamed FOR VALUES FROM (0) TO (10);
INSERT INTO alter_ahead.unnamed VALUES (1);
CREATE TABLE alter_ahead.boat (id integer PRIMARY KEY, quay_id integer REFERENCES alter_ahead.unnamed);
SELECT rowbranch.enable('alter_ahead.boat'), rowbranch.create_branch('q');
SET rowbranch.branch = 'q';
INSERT INTO alter_ahead.boat VALUES (1, 1);
CREATE FUNCTION names_others() RETURNS event_trigger LANGUAGE plpgsql AS $$
BEGIN
    IF set_config('regress.named', current_setting('regress.named', true) || '.', true) = '.' THEN
        ALTER TABLE alter_ahead.unnamed RENAME TO quay;
        ALTER TABLE alter_ahead.unnamed_1 RENAME TO quay_1;
    END IF;
END
$$;
BEGIN;
SET LOCAL regress.named = '';
CREATE EVENT TRIGGER names_others ON ddl_command_start WHEN TAG IN ('ALTER TABLE') EXECUTE FUNCTION names_others();
SET LOCAL search_path = alter_ahead, alter_on_a_branch;
ALTER TABLE quay DETACH PARTITION quay_1;
SELECT id AS without_quay FROM boat WHERE NOT EXISTS (SELECT 1 FROM quay WHERE quay.id = quay_id);
SELECT inhrelid::regclass FROM pg_inherits WHERE inhrelid IN ('alter_ahead.quay_1'::regclass, 'alter_on_a_branch.quay_1'::regclass);
ROLLBACK;
RESET rowbranch.branch;
DROP SCHEMA alter_ahead CASCADE;

\echo == the key of one partition is asked of every branch where it is validated
CREATE TABLE hamlet (id integer, land_id integer) PARTITION BY RANGE (id);
CREATE TABLE hamlet_1 PARTITION OF hamlet FOR VALUES FROM (0) TO (10);
CREATE TABLE hamlet_2 PARTITION OF hamlet FOR VALUES FROM (10) TO (20);
ALTER TABLE hamlet ADD CONSTRAINT of_land FOREIGN KEY (land_id) REFERENCES land NOT VALID;
INSERT INTO hamlet VALUES (1, 2), (11, 1);
\set VERBOSITY default
ALTER TABLE hamlet_1 VALIDATE CONSTRAINT of_land;
BEGIN ISOLATION LEVEL REPEATABLE READ;
ALTER TABLE hamlet_1 VALIDATE CONSTRAINT of_land;
ROLLBACK;
\set VERBOSITY terse
ALTER TABLE hamlet_1 SET (fillfactor = 90), VALIDATE CONSTRAINT of_land;
ALTER TABLE hamlet_2 VALIDATE CONSTRAINT of_land;
SELECT conrelid::regclass, convalidated FROM pg_constraint WHERE conname = 'of_land' ORDER BY conrelid::regclass::text;

\echo == keys with PERIOD are left to the merge
CREATE TABLE lease (id int4range, during daterange, PRIMARY KEY (id, during WITHOUT OVERLAPS)) PARTITION BY LIST (id);
CREATE TABLE lease_1 PARTITION OF lease FOR VALUES IN ('[1,2)');
CREATE TABLE rent (id integer PRIMARY KEY, lease_id int4range, during daterange, FOREIGN KEY (lease_id, PERIOD during) REFERENCES lease (id, PERIOD during));
INSERT INTO lease VALUES ('[1,2)', '[2026-01-01,2027-01-01)');
CREATE TABLE owned (id int4range, during daterange, PRIMARY KEY (id, during WITHOUT OVERLAPS));
CREATE TABLE used (id integer, owned_id int4range, during daterange, FOREIGN KEY (owned_id, PERIOD during) REFERENCES owned (id, PERIOD during)) PARTITION BY RANGE (id);
CREATE TABLE used_1 (id integer, owned_id int4range, during daterange);
INSERT INTO owned VALUES ('[1,2)', '[2026-01-01,2027-01-01)');
INSERT INTO used_1 VALUES (1, '[1,2)', '[2026-02-01,2026-03-01)');
SELECT rowbranch.enable('rent'), rowbranch.enable('owned');
SET rowbranch.branch = 'w';
INSERT INTO rent VALUES (1, '[1,2)', '[2026-01-01,2027-01-01)');
DELETE FROM owned;
ALTER TABLE lease DETACH PARTITION lease_1;
ALTER TABLE used ATTACH PARTITION used_1 FOR VALUES FROM (0) TO (10);
RESET rowbranch.branch;

\echo == the rows of the branches get their values on main under whatever setting an event trigger leaves
CREATE TABLE drawn_for (id integer PRIMARY KEY);
CREATE TABLE side (id integer PRIMARY KEY);
SELECT rowbranch.enable('drawn_for'), rowbranch.enable('side');
SET rowbranch.branch = 'b';
INSERT INTO drawn_for VALUES (1);
CREATE FUNCTION writes_side() RETURNS text LANGUAGE plpgsql AS $$ BEGIN INSERT INTO side SELECT coalesce(max(id), 0) + 1 FROM side; RETURN 'wrote'; END $$;
CREATE FUNCTION turn_to_the_branch() RETURNS event_trigger LANGUAGE plpgsql AS $$ BEGIN SET LOCAL rowbranch.branch = 'b'; END $$;
\set VERBOSITY default
ALTER TABLE drawn_for ADD COLUMN drawn text DEFAULT writes_side();
ALTER TABLE drawn_for ADD COLUMN drawn text DEFAULT runs('INSERT INTO drawn_for VALUES (2)');
\echo == a write of the altered table is told as one behind another ALTER TABLE inside too
CREATE FUNCTION alters_side_and_writes() RETURNS event_trigger LANGUAGE plpgsql SET search_path = alter_on_a_branch AS $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid = 'side'::regclass AND attname = 'drawn') THEN
        ALTER TABLE side ADD COLUMN drawn text DEFAULT parents();
        INSERT INTO drawn_for VALUES (3);
    END IF;
END
$$;
CREATE EVENT TRIGGER alters_side_and_writes ON ddl_command_end WHEN TAG IN ('ALTER TABLE') EXECUTE FUNCTION alters_side_and_writes();
BEGIN;
INSERT INTO side VALUES (1);
ALTER TABLE drawn_for ADD COLUMN plain text;
ROLLBACK;
DROP EVENT TRIGGER alters_side_and_writes;
\set VERBOSITY terse
CREATE EVENT TRIGGER a_turn_to_the_branch ON ddl_command_end WHEN TAG IN ('ALTER TABLE') EXECUTE FUNCTION turn_to_the_branch();
ALTER TABLE drawn_for ADD COLUMN drawn text DEFAULT writes_side();
BEGIN;
ALTER TABLE drawn_for ADD COLUMN drawn text DEFAULT parents();
SELECT parents() AS parents_of_the_branch, * FROM drawn_for;
ROLLBACK;
SET rowbranch.branch = 'main';
BEGIN;
ALTER TABLE drawn_for ADD COLUMN drawn text DEFAULT parents();
SELECT * FROM drawn_for;
ROLLBACK;
BEGIN;
ALTER TABLE drawn_for ADD COLUMN drawn text DEFAULT writes_side();
SELECT count(*) AS written_on_the_branch FROM side;
SET LOCAL rowbranch.branch = 'main';
SELECT count(*) AS written_on_main FROM side;
ROLLBACK;
DROP EVENT TRIGGER a_turn_to_the_branch;
RESET rowbranch.branch;

\echo == a partition whose policies hide its rows from its owner is not taken off either
CREATE ROLE regress_rb_harbour;
GRANT CREATE, USAGE ON SCHEMA alter_on_a_branch TO regress_rb_harbour;
SET ROLE regress_rb_harbour;
CREATE TABLE port (id integer PRIMARY KEY) PARTITION BY RANGE (id);
CREATE TABLE port_1 PARTITION OF port FOR VALUES FROM (0) TO (10);
INSERT INTO port VALUES (1);
CREATE TABLE ship (id integer PRIMARY KEY, port_id integer REFERENCES port);
RESET ROLE;
SELECT rowbranch.enable('ship'), rowbranch.create_branch('s');
SET rowbranch.branch = 's';
INSERT INTO ship VALUES (1, 1);
ALTER TABLE port_1 ENABLE ROW LEVEL SECURITY, FORCE ROW LEVEL SECURITY;
REVOKE ALL ON port_1 FROM regress_rb_harbour;
ALTER TABLE port DETACH PARTITION port_1;
RESET rowbranch.branch;

SELECT count(rowbranch.drop_branch(name)) AS branches FROM (SELECT name FROM rowbranch.branches() WHERE name <> 'main' ORDER BY parent = 'main') AS made;
SELECT count(rowbranch.drop_tag(name)) AS tags FROM rowbranch.tags();
SELECT count(rowbranch.disable(relid)) AS tables FROM rowbranch.enabled WHERE relid IN (SELECT oid FROM pg_class WHERE relnamespace = 'alter_on_a_branch'::regnamespace);
SET client_min_messages = warning;
DROP SCHEMA alter_on_a_branch CASCADE;
DROP ROLE regress_rb_harbour;
