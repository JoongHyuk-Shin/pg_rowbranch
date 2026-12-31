\set VERBOSITY terse
\set SHOW_CONTEXT never
SELECT current_user AS boot, current_database() AS home \gset
CREATE DATABASE regress_rb_drawn;
\c regress_rb_drawn :boot
CREATE EXTENSION pg_rowbranch;
CREATE FUNCTION seen(tbl regclass) RETURNS TABLE (read_on text, rows_seen text) LANGUAGE plpgsql AS $$
DECLARE
    was text := current_setting('rowbranch.branch', true);
BEGIN
    FOR read_on IN SELECT 'main' UNION ALL (SELECT name FROM rowbranch.branch_list ORDER BY layer) LOOP
        PERFORM set_config('rowbranch.branch', read_on, true);
        FOR rows_seen IN EXECUTE format('SELECT t::text FROM %s t ORDER BY id', tbl) LOOP
            RETURN NEXT;
        END LOOP;
    END LOOP;
    PERFORM set_config('rowbranch.branch', coalesce(was, ''), true);
END
$$;

\echo == a key has one value, on main, on every branch and on every tag
CREATE TABLE ticket (id numeric PRIMARY KEY, code text, seats integer, note text);
INSERT INTO ticket SELECT i, 'c' || i, i, 'n' || i FROM generate_series(1, 6) i;
SELECT rowbranch.enable('ticket');
SELECT rowbranch.create_tag('v1');
DELETE FROM ticket WHERE id = 6;
SELECT rowbranch.create_branch('b');
SET rowbranch.branch = 'b';
UPDATE ticket SET seats = 10 WHERE id = 1;
UPDATE ticket SET seats = 20 WHERE id = 2;
UPDATE ticket SET seats = 30 WHERE id = 3;
UPDATE ticket SET seats = 3 WHERE id = 3;
INSERT INTO ticket VALUES (7, 'c7', 7, 'n7'), (8.0, 'c8', 8, 'n8');
SELECT rowbranch.create_branch('n', 'b');
SET rowbranch.branch = 'n';
UPDATE ticket SET note = 'by n' WHERE id = 7;
UPDATE ticket SET code = 'by n' WHERE id = 1;
DELETE FROM ticket WHERE id = 8;
INSERT INTO ticket VALUES (8.00, 'again', 8, 'n8');
RESET rowbranch.branch;
UPDATE ticket SET note = 'by main' WHERE id = 1;
UPDATE ticket SET seats = 21 WHERE id = 2;
DELETE FROM ticket WHERE id = 5;
SELECT rowbranch.resolve('b', 'ticket', '{"id": 2}', 'mine');
CREATE TEMP TABLE before AS
    SELECT 'b' AS branch, pk, op, old_row, new_row FROM rowbranch.diff('b') UNION ALL SELECT 'n', pk, op, old_row, new_row FROM rowbranch.diff('n')
    UNION ALL SELECT 'b in conflict', pk, columns::text, NULL, NULL FROM rowbranch.conflicts('b');
ALTER TABLE ticket ADD COLUMN no serial UNIQUE, ADD COLUMN token text DEFAULT 't' || length(gen_random_uuid()::text), ADD COLUMN sold boolean DEFAULT false, ADD COLUMN at timestamptz DEFAULT now(), ADD COLUMN spare integer;
SELECT read_on, regexp_replace(rows_seen, '"[^"]* 20[^"]*"', 'now') FROM seen('ticket');
SELECT branch, pk, op, old_row, new_row FROM before
EXCEPT SELECT 'b', pk, op, old_row - '{no,token,sold,at,spare}'::text[], new_row - '{no,token,sold,at,spare}'::text[] FROM rowbranch.diff('b')
EXCEPT SELECT 'n', pk, op, old_row - '{no,token,sold,at,spare}'::text[], new_row - '{no,token,sold,at,spare}'::text[] FROM rowbranch.diff('n')
EXCEPT SELECT 'b in conflict', pk, columns::text, NULL, NULL FROM rowbranch.conflicts('b');
SELECT pk, columns FROM rowbranch.conflicts_from('b');
SET rowbranch.branch = 'b';
INSERT INTO ticket (id) VALUES (9) RETURNING no;
INSERT INTO ticket (id, no) VALUES (10, 2);
RESET rowbranch.branch;
INSERT INTO ticket (id) VALUES (11) RETURNING no;
ALTER TABLE ticket ADD COLUMN counted integer GENERATED ALWAYS AS IDENTITY;
SELECT rowbranch.merge('n');
SELECT rowbranch.merge('b');
SELECT id, code, seats, note, no, counted FROM ticket ORDER BY id;
SELECT rowbranch.drop_branch('n');
SELECT rowbranch.drop_branch('b');
SELECT rowbranch.drop_tag('v1');

\echo == a key that no branch and no tag reads takes no number, and what one never had it goes on not having
CREATE TABLE parcel (id integer PRIMARY KEY, v text);
SELECT rowbranch.enable('parcel');
INSERT INTO parcel VALUES (1, 'main'), (2, 'the tag alone'), (3, 'p and the tag');
SELECT rowbranch.create_tag('v1');
DELETE FROM parcel WHERE id = 2;
SELECT rowbranch.create_branch('p');
INSERT INTO parcel VALUES (4, 'main, since p'), (5, 'nobody');
UPDATE parcel SET v = 'nobody still' WHERE id = 5;
DELETE FROM parcel WHERE id IN (3, 5);
INSERT INTO parcel VALUES (6, 'a dropped tag');
SELECT rowbranch.create_tag('gone');
DELETE FROM parcel WHERE id = 6;
SELECT rowbranch.drop_tag('gone');
SET rowbranch.branch = 'p';
INSERT INTO parcel VALUES (7, 'c alone');
SELECT rowbranch.create_branch('c', 'p');
DELETE FROM parcel WHERE id = 7;
INSERT INTO parcel VALUES (8, 'p alone');
RESET rowbranch.branch;
ALTER TABLE parcel ADD COLUMN no serial;
SELECT last_value AS numbers_given FROM parcel_no_seq;
SELECT * FROM seen('parcel');
SELECT rowbranch.drop_branch('c');
SELECT rowbranch.drop_branch('p');
SELECT rowbranch.drop_tag('v1');

\echo == what is read where two branches last met, and on main under the branch that a branch was made from
CREATE TABLE met (id integer PRIMARY KEY, v text);
INSERT INTO met VALUES (1, 'main');
SELECT rowbranch.enable('met');
SELECT rowbranch.create_branch('p');
SET rowbranch.branch = 'p';
INSERT INTO met VALUES (5, 'p');
RESET rowbranch.branch;
SELECT rowbranch.merge_from('p');
SET rowbranch.branch = 'p';
DELETE FROM met WHERE id = 5;
RESET rowbranch.branch;
DELETE FROM met WHERE id = 5;
INSERT INTO met VALUES (5, 'main again');
ALTER TABLE met ADD COLUMN no serial;
SELECT * FROM rowbranch.diff('p');
SELECT rowbranch.drop_branch('p');
CREATE TABLE under (id integer PRIMARY KEY, v text);
INSERT INTO under VALUES (1, 'main'), (2, 'c alone');
SELECT rowbranch.enable('under');
SELECT rowbranch.create_branch('p');
SELECT rowbranch.create_branch('c', 'p');
SELECT rowbranch.merge('p');
DELETE FROM under WHERE id = 2;
SELECT rowbranch.merge('p');
CREATE SEQUENCE few_drawn;
CREATE DOMAIN few AS integer DEFAULT nextval('few_drawn') CHECK (VALUE < 9);
ALTER TABLE under ADD COLUMN no serial, ADD COLUMN twice integer GENERATED ALWAYS AS (no * 2) VIRTUAL;
ALTER TABLE under ADD COLUMN own few, ADD COLUMN none few DEFAULT NULL, ALTER COLUMN twice TYPE bigint;
SELECT * FROM seen('under');
SELECT rowbranch.drop_branch('c');
SELECT rowbranch.drop_branch('p');

\echo == a tag or a branch made under a snapshot from before the statement
\setenv PGDATABASE :DBNAME
CREATE TABLE crate (id integer PRIMARY KEY, v text);
CREATE TABLE dropped (id integer PRIMARY KEY);
SELECT rowbranch.enable('crate');
SELECT rowbranch.enable('dropped');
SELECT rowbranch.create_branch('p');
INSERT INTO crate VALUES (1, 'main'), (2, 'main');
SELECT rowbranch.pin_reserve();
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT * FROM crate;
\! psql -X -q -c "DELETE FROM crate WHERE id = 2" -c "ALTER TABLE dropped ADD COLUMN no serial" -c "DROP TABLE dropped"
SELECT rowbranch.create_tag('held');
COMMIT;
SELECT * FROM seen('crate');
SELECT rowbranch.pin_reserve();
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT 1 AS snapshot_taken;
\! psql -X -q -c "DELETE FROM crate WHERE id = 1" -c "ALTER TABLE crate ADD COLUMN no serial"
SELECT rowbranch.create_branch('late');
ROLLBACK;
SELECT rowbranch.drop_tag('held');
SELECT rowbranch.drop_branch('p');

\echo == what is written before and after it in one transaction is recorded, for the branch made from the branch too
CREATE TABLE step (id integer PRIMARY KEY, v text);
INSERT INTO step SELECT i, 'v' || i FROM generate_series(1, 4) i;
SELECT rowbranch.enable('step');
SELECT rowbranch.create_branch('b');
SET rowbranch.branch = 'b';
UPDATE step SET v = 'b' WHERE id = 4;
INSERT INTO step VALUES (5, 'b alone');
RESET rowbranch.branch;
SELECT rowbranch.create_branch('n', 'b');
BEGIN;
UPDATE step SET v = 'before' WHERE id = 1;
SET LOCAL rowbranch.branch = 'b';
UPDATE step SET v = 'b before' WHERE id = 2;
SELECT rowbranch.create_tag('between');
ALTER TABLE step ADD COLUMN no serial;
UPDATE step SET v = v || ', after' WHERE id IN (2, 3, 4);
SELECT rowbranch.create_branch('m', 'b');
UPDATE step SET v = v || ', later' WHERE id IN (2, 3);
SET LOCAL rowbranch.branch = 'main';
UPDATE step SET v = v || ', after' WHERE id IN (1, 4);
COMMIT;
SELECT * FROM seen('step');
BEGIN;
ALTER TABLE step ADD COLUMN undone serial;
ROLLBACK;
SELECT * FROM seen('step') WHERE rows_seen LIKE '(1,%';
SELECT rowbranch.drop_tag('between');
CREATE FUNCTION starting_state() RETURNS text LANGUAGE sql AS $$ SELECT 'open' $$;
ALTER TABLE step ADD COLUMN state text DEFAULT starting_state();
ALTER TABLE step ADD COLUMN ready boolean DEFAULT true, ADD COLUMN turn serial;

\echo == DDL that an event trigger runs before the statement has ended, no event triggers, and DDL in the default
CREATE TABLE to_run (command text);
CREATE FUNCTION run_it() RETURNS event_trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    stated text;
BEGIN
    DELETE FROM public.to_run RETURNING command INTO stated;
    IF stated IS NOT NULL THEN
        EXECUTE stated;
    END IF;
END
$$;
CREATE EVENT TRIGGER a_first ON ddl_command_end WHEN TAG IN ('ALTER TABLE') EXECUTE FUNCTION run_it();
INSERT INTO to_run VALUES ('DROP SEQUENCE public.step_plain_seq CASCADE');
ALTER TABLE step ADD COLUMN plain serial;
CREATE ROLE regress_rb_drawer;
GRANT USAGE ON SCHEMA rowbranch TO regress_rb_drawer;
CREATE SCHEMA own AUTHORIZATION regress_rb_drawer;
SET ROLE regress_rb_drawer;
SET search_path = own, public;
CREATE FUNCTION own.who() RETURNS text LANGUAGE plpgsql AS $$ BEGIN RETURN format('%s with %s', current_user, current_setting('search_path')); END $$;
CREATE TABLE own.vault (id integer PRIMARY KEY, held text);
INSERT INTO own.vault VALUES (1, 'one'), (2, 'two');
ALTER TABLE own.vault ENABLE ROW LEVEL SECURITY;
ALTER TABLE own.vault FORCE ROW LEVEL SECURITY;
SELECT rowbranch.enable('own.vault');
RESET ROLE;
SET rowbranch.branch = 'b';
INSERT INTO own.vault VALUES (3, 'three');
UPDATE own.vault SET held = 'b' WHERE id = 2;
RESET rowbranch.branch;
INSERT INTO to_run VALUES ('CREATE TABLE public.noted (id integer)');
SET ROLE regress_rb_drawer;
ALTER TABLE vault ADD COLUMN by text DEFAULT who();
RESET ROLE;
RESET search_path;
SELECT * FROM seen('own.vault') WHERE read_on IN ('main', 'b');
DROP EVENT TRIGGER a_first;
BEGIN;
ALTER EVENT TRIGGER rowbranch_keep_in_step DISABLE;
ALTER TABLE step ADD COLUMN off serial;
ALTER EVENT TRIGGER rowbranch_keep_in_step ENABLE ALWAYS;
COMMIT;
SELECT * FROM seen('step');
CREATE SEQUENCE calls;
CREATE FUNCTION makes_a_table() RETURNS integer LANGUAGE plpgsql AS $$ BEGIN IF nextval('calls') = 1 THEN CREATE TABLE made (id integer); END IF; RETURN 1; END $$;
ALTER TABLE step ADD COLUMN made integer DEFAULT makes_a_table();
ALTER SEQUENCE calls RESTART;
CREATE TABLE only_on_b (id integer PRIMARY KEY);
SELECT rowbranch.enable('only_on_b');
SET rowbranch.branch = 'b';
INSERT INTO only_on_b VALUES (1);
RESET rowbranch.branch;
ALTER TABLE only_on_b ADD COLUMN made integer DEFAULT makes_a_table();

\echo == a default that writes, once the rows of main have their values and the key of a branch gets its own
CREATE TABLE tally (id integer PRIMARY KEY, v text);
CREATE TABLE beside_it (id integer PRIMARY KEY, v text);
INSERT INTO tally VALUES (1, 'main'), (2, 'main');
INSERT INTO beside_it VALUES (1, 'main');
SELECT rowbranch.enable('tally');
SELECT rowbranch.enable('beside_it');
SET rowbranch.branch = 'b';
INSERT INTO tally VALUES (3, 'b alone');
RESET rowbranch.branch;
CREATE SEQUENCE drawn;
CREATE FUNCTION at_the_third(run_on text, stated text) RETURNS integer LANGUAGE plpgsql AS $$
DECLARE
    nth integer := nextval('drawn');
BEGIN
    IF nth % 3 = 0 THEN
        PERFORM set_config('rowbranch.branch', run_on, true);
        EXECUTE stated;
        PERFORM set_config('rowbranch.branch', '', true);
    END IF;
    RETURN nth;
END
$$;
CREATE TABLE locked (id integer PRIMARY KEY);
INSERT INTO locked SELECT generate_series(1, 200);
SELECT rowbranch.enable('locked');
\set VERBOSITY default
BEGIN;
ALTER TABLE tally ADD COLUMN no integer DEFAULT at_the_third('main', 'DELETE FROM tally WHERE id = 1');
ROLLBACK;
\set VERBOSITY terse
BEGIN;
ALTER TABLE tally ADD COLUMN no integer DEFAULT at_the_third('b', 'UPDATE tally SET v = ''written'' WHERE id = 1');
ROLLBACK;
SET rowbranch.branch = 'b';
DO $$ BEGIN FOR nth IN 1..200 LOOP PERFORM FROM locked WHERE id = nth FOR UPDATE; END LOOP; END $$;
RESET rowbranch.branch;
BEGIN;
ALTER TABLE tally ADD COLUMN no integer DEFAULT at_the_third('b', 'INSERT INTO tally (id, v, no) VALUES (4, ''written'', 0)');
ROLLBACK;
ALTER TABLE tally ADD COLUMN locks integer DEFAULT at_the_third('b', 'SELECT FROM tally WHERE id = 1 FOR UPDATE');
ALTER TABLE tally ADD COLUMN writes integer DEFAULT at_the_third('b', 'UPDATE beside_it SET v = ''written''');
SELECT * FROM seen('tally') WHERE read_on IN ('main', 'b');
SELECT * FROM seen('beside_it') WHERE read_on IN ('main', 'b');
CREATE EVENT TRIGGER a_first ON ddl_command_end WHEN TAG IN ('ALTER TABLE') EXECUTE FUNCTION run_it();
INSERT INTO to_run VALUES ('CREATE TABLE public.given (); DELETE FROM public.tally WHERE id = 1');
ALTER TABLE tally ADD COLUMN no serial;
DROP EVENT TRIGGER a_first;
SELECT * FROM seen('tally') WHERE read_on IN ('main', 'b');
SELECT rowbranch.create_branch('giver');
SET rowbranch.branch = 'giver';
INSERT INTO tally VALUES (4, 'giver', 0, 0, 0);
SELECT rowbranch.create_branch('taker', 'giver');
RESET rowbranch.branch;
SELECT rowbranch.merge('giver');
ALTER SEQUENCE drawn RESTART;
ALTER TABLE tally ADD COLUMN late integer DEFAULT at_the_third('taker', 'SELECT rowbranch.merge_from(''giver'')');
SELECT * FROM seen('tally') WHERE read_on = 'taker';
SELECT rowbranch.drop_branch('taker');
SELECT rowbranch.drop_branch('giver');

\echo == a value that breaks a constraint on a branch alone, and what is refused
CREATE SEQUENCE counter;
CREATE FUNCTION until_two() RETURNS integer LANGUAGE sql AS $$ SELECT nullif(least(nextval('counter'), 3), 3)::integer $$;
CREATE DOMAIN needed AS timestamptz NOT NULL;
CREATE TABLE lot (id integer PRIMARY KEY, v text);
INSERT INTO lot VALUES (1, 'v1');
SELECT rowbranch.enable('lot');
UPDATE lot SET v = 'main' WHERE id = 1;
INSERT INTO lot VALUES (4, 'v4');
SELECT rowbranch.create_branch('late');
DELETE FROM lot WHERE id = 4;
SET rowbranch.branch = 'b';
INSERT INTO lot VALUES (8, 'b');
RESET rowbranch.branch;
CREATE SEQUENCE lots;
CREATE FUNCTION not_the_second() RETURNS integer LANGUAGE sql AS $$ SELECT 1 / (nextval('lots') - 2)::integer $$;
\set VERBOSITY default
ALTER TABLE lot ADD COLUMN no integer DEFAULT not_the_second();
ALTER TABLE lot ADD COLUMN no serial CHECK (1 / (no - 3) < 1);
ALTER TABLE own.vault ADD COLUMN held_by integer DEFAULT until_two() NOT NULL;
ALTER TABLE only_on_b ADD COLUMN no serial, ADD COLUMN made_at needed;
ALTER TABLE step ADD COLUMN more serial, DROP COLUMN v;
ALTER TABLE step ADD COLUMN more serial, ALTER COLUMN v TYPE varchar(40);
ALTER TABLE step ADD COLUMN more serial, ALTER COLUMN nowhere TYPE integer;
ALTER TABLE step ADD COLUMN made_at needed DEFAULT now(), ALTER COLUMN v TYPE varchar(40);
ALTER TABLE step ADD COLUMN made_at needed DEFAULT now();
SELECT count(*), count(*) FILTER (WHERE rows_seen ~ ' 20[0-9]+ ') AS with_a_time FROM seen('step');
\set VERBOSITY terse
ALTER TABLE step ADD COLUMN noted_at timestamptz DEFAULT now(), ADD COLUMN ranked few DEFAULT 1;
ALTER TABLE step ADD COLUMN more serial GENERATED ALWAYS AS (id) VIRTUAL;
BEGIN ISOLATION LEVEL REPEATABLE READ;
ALTER TABLE step ADD COLUMN more serial;
ROLLBACK;
SELECT rowbranch.drop_branch(name) FROM rowbranch.branch_list ORDER BY layer DESC;
\c :home :boot
DROP DATABASE regress_rb_drawn;
DROP ROLE regress_rb_drawer;
