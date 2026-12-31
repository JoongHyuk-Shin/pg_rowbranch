\set VERBOSITY terse
CREATE SCHEMA quay;
SET search_path = quay;
\echo == a key that the session deferred is asked about before the merge of another table
CREATE TABLE pier (id integer PRIMARY KEY, number integer UNIQUE);
CREATE TABLE boat (id integer PRIMARY KEY, pier integer CONSTRAINT boat_pier_fkey REFERENCES pier (number) DEFERRABLE, note text);
CREATE TABLE buoy (id integer PRIMARY KEY, note text);
INSERT INTO pier VALUES (1, 10), (3, 30);
INSERT INTO boat VALUES (1, NULL, 'made');
INSERT INTO buoy VALUES (1, 'made');
SELECT rowbranch.enable('pier'), rowbranch.enable('boat'), rowbranch.enable('buoy'), rowbranch.create_branch('bay');
SET rowbranch.branch = 'bay';
UPDATE buoy SET note = 'bay';
RESET rowbranch.branch;
BEGIN;
SET CONSTRAINTS ALL DEFERRED;
INSERT INTO boat VALUES (7, 77, 'of no pier');
SELECT rowbranch.merge('bay');
ROLLBACK;
SELECT rowbranch.merge('bay');

BEGIN;
SET LOCAL track_functions = 'all';
SET LOCAL rowbranch.branch = 'bay';
UPDATE buoy SET note = 'bay';
SELECT rowbranch.merge_from('main');
SELECT count(*) AS functions_that_look_for_foreign_keys FROM pg_stat_xact_user_functions WHERE funcname IN ('keys_a_parent_can_hand_over', 'refuse_keys_broken_by_taking');
ROLLBACK;
BEGIN;
SET CONSTRAINTS ALL DEFERRED;
SET LOCAL rowbranch.branch = 'bay';
INSERT INTO boat VALUES (7, 77, 'of no pier');
SELECT rowbranch.merge_from('main');
ROLLBACK;
CREATE TABLE plot (a integer, b integer, PRIMARY KEY (a, b));
CREATE TABLE shed (id integer PRIMARY KEY, a integer, b integer, FOREIGN KEY (a, b) REFERENCES plot);
INSERT INTO plot VALUES (1, 1), (1, 2), (2, 1);
INSERT INTO shed VALUES (1, 1, 1);
SELECT rowbranch.enable('plot'), rowbranch.enable('shed'), rowbranch.create_branch('yard');
SET rowbranch.branch = 'yard';
UPDATE shed SET b = 2;
SELECT rowbranch.merge_from('main');
RESET rowbranch.branch;
UPDATE shed SET a = 2;
SET rowbranch.branch = 'yard';
SELECT rowbranch.merge_from('main');
RESET rowbranch.branch;

CREATE TABLE berth (id integer PRIMARY KEY, number integer UNIQUE, boat text);
CREATE TABLE sailor (id integer PRIMARY KEY, berth integer DEFAULT 90 REFERENCES berth (number), note text);
INSERT INTO berth VALUES (1, 10, 'ann'), (2, 20, 'bob'), (3, 30, 'cy'), (9, 90, 'zoe');
INSERT INTO sailor VALUES (1, 10, 'made'), (2, 20, 'made');
SELECT rowbranch.enable('berth'), rowbranch.enable('sailor'), rowbranch.create_branch('port');
CREATE FUNCTION crew() RETURNS text LANGUAGE sql AS $$
    SELECT string_agg(concat_ws(' ', sailor.id, coalesce('of ' || boat, 'at ' || berth, 'free')), ', ' ORDER BY sailor.id) FROM sailor LEFT JOIN berth ON number = berth
$$;
CREATE FUNCTION tried(on_main text, on_port text, called_on text, VARIADIC calls text[]) RETURNS TABLE (called text, answer text) LANGUAGE plpgsql AS $$
DECLARE
    call text;
    hint text;
BEGIN
    BEGIN
        PERFORM set_config('rowbranch.branch', 'main', true);
        EXECUTE on_main;
        SET CONSTRAINTS ALL IMMEDIATE;
        SET CONSTRAINTS ALL DEFERRED;
        PERFORM set_config('rowbranch.branch', 'port', true);
        EXECUTE on_port;
        SET CONSTRAINTS ALL IMMEDIATE;
        SET CONSTRAINTS ALL DEFERRED;
        PERFORM set_config('rowbranch.branch', called_on, true);
        FOREACH call IN ARRAY calls LOOP
            BEGIN
                EXECUTE CASE WHEN call ~ '^(resolve|merge)' THEN 'SELECT rowbranch.' || call ELSE call END;
                answer := crew();
            EXCEPTION WHEN OTHERS THEN
                GET STACKED DIAGNOSTICS hint = PG_EXCEPTION_HINT;
                answer := concat_ws(' ', SQLSTATE, SQLERRM, CASE current_setting('shown.hints', true) WHEN 'on' THEN hint END);
            END;
            called := call;
            RETURN NEXT;
        END LOOP;
        RAISE EXCEPTION USING ERRCODE = 'RB000';
    EXCEPTION WHEN SQLSTATE 'RB000' THEN
        NULL;
    END;
    PERFORM set_config('rowbranch.branch', 'main', true);
END
$$;
\pset format unaligned
\pset tuples_only on
\pset fieldsep ' -> '
\set gives_it_to_cy 'UPDATE sailor SET berth = 20 WHERE id = 1; DELETE FROM berth WHERE id = 1; UPDATE berth SET number = 10 WHERE id = 3; UPDATE sailor SET berth = 10, note = ''of cy'' WHERE id = 1;'
\set keeps_ann 'DELETE FROM sailor WHERE id = 1; UPDATE berth SET boat = ''ann of here'' WHERE id = 1;'
\set moves_cy 'UPDATE berth SET number = 33 WHERE id = 3;'
\set sailor_of_port 'resolve(''port'', ''sailor'', ''{"id": 1}'', ''theirs'')'
\set sailor_of_main 'resolve(''main'', ''sailor'', ''{"id": 1}'', ''theirs'')'
\set keep_ann 'resolve(''port'', ''berth'', ''{"id": 1}'', ''mine'')'
\set keep_cy 'resolve(''port'', ''berth'', ''{"id": 3}'', ''mine'')'
\set take_ann 'resolve(''port'', ''berth'', ''{"id": 1}'', ''theirs'')'

\echo == a child taken from the other side ends up with the parent it has there, or the merge is refused
SELECT * FROM tried(:'keeps_ann' || :'moves_cy', :'gives_it_to_cy', 'main', :'keep_ann', :'keep_cy', :'sailor_of_port', 'merge(''port'')');
SELECT * FROM tried(:'keeps_ann' || :'moves_cy', :'gives_it_to_cy', 'main', :'sailor_of_port', :'keep_ann', :'keep_cy', 'merge_from(''port'')');
SELECT * FROM tried(:'gives_it_to_cy', :'keeps_ann' || :'moves_cy', 'port', :'sailor_of_main', 'resolve(''main'', ''berth'', ''{"id": 1}'', ''mine'')', 'resolve(''main'', ''berth'', ''{"id": 3}'', ''mine'')', 'merge_from(''main'')');
SELECT * FROM tried(:'keeps_ann' || 'INSERT INTO berth VALUES (8, 88, ''dee of here'')', 'UPDATE sailor SET berth = 20 WHERE id = 1; DELETE FROM berth WHERE id = 1; INSERT INTO berth VALUES (8, 10, ''dee''); UPDATE sailor SET berth = 10, note = ''of dee'' WHERE id = 1', 'main',
                    :'keep_ann', 'resolve(''port'', ''berth'', ''{"id": 8}'', ''mine'')', :'sailor_of_port', 'merge(''port'')');
SELECT * FROM tried('DELETE FROM sailor WHERE id = 1', :'gives_it_to_cy', 'main', :'sailor_of_port', 'merge(''port'')');
SELECT * FROM tried('DELETE FROM sailor WHERE id = 1', 'UPDATE sailor SET note = ''port'' WHERE id = 1', 'main', :'sailor_of_port', 'merge(''port'')');
SELECT * FROM tried('UPDATE sailor SET berth = 20 WHERE id = 1; UPDATE berth SET number = 12 WHERE id = 1; UPDATE berth SET boat = ''cy of here'' WHERE id = 3',
                    'UPDATE sailor SET berth = 20 WHERE id = 1; DELETE FROM berth WHERE id = 3; UPDATE berth SET number = 30 WHERE id = 1; UPDATE sailor SET berth = 30, note = ''of ann'' WHERE id = 1', 'main',
                    :'keep_ann', :'keep_cy', :'sailor_of_port', 'merge(''port'')');
\echo both sides read the value, and the reference is not taken
SELECT * FROM tried('UPDATE sailor SET note = ''main'' WHERE id = 1; UPDATE berth SET boat = ''ann of here'' WHERE id = 1;' || :'moves_cy', :'gives_it_to_cy', 'main', :'keep_ann', :'keep_cy', :'sailor_of_port', 'merge(''port'')');
\echo a rule keeps the number of the new parent
SELECT rowbranch.set_merge_rule('berth', 'number', 'mine');
SELECT * FROM tried(:'keeps_ann' || :'moves_cy', :'gives_it_to_cy', 'main', :'keep_ann', :'sailor_of_port', 'merge(''port'')');
SELECT rowbranch.set_merge_rule('berth', 'number', NULL);
\echo what the hint says goes through
SELECT * FROM tried(:'keeps_ann' || :'moves_cy', :'gives_it_to_cy', 'main', :'keep_ann', :'keep_cy', :'sailor_of_port', 'UPDATE sailor SET berth = 90 WHERE id = 1', 'merge(''port'')');
SELECT * FROM tried(:'keeps_ann' || :'moves_cy', :'gives_it_to_cy', 'main', :'keep_ann', :'keep_cy', :'sailor_of_port', 'DELETE FROM sailor WHERE id = 1', 'merge(''port'')', 'resolve(''port'', ''sailor'', ''{"id": 1}'', ''mine'')', 'merge(''port'')');
SET shown.hints = on;
SELECT * FROM tried(:'keeps_ann' || :'moves_cy', :'gives_it_to_cy', 'main', :'keep_ann', :'keep_cy', :'sailor_of_port', 'merge(''port'')');
SELECT * FROM tried(:'gives_it_to_cy', :'keeps_ann' || :'moves_cy', 'port', :'sailor_of_main', 'resolve(''main'', ''berth'', ''{"id": 1}'', ''mine'')', 'resolve(''main'', ''berth'', ''{"id": 3}'', ''mine'')', 'merge_from(''main'')');
RESET shown.hints;
\echo a row in conflict that is not decided is told of first
ALTER TABLE sailor DROP CONSTRAINT sailor_berth_fkey, ADD CONSTRAINT sailor_berth_fkey FOREIGN KEY (berth) REFERENCES berth (number) ON UPDATE CASCADE;
SELECT * FROM tried('DELETE FROM sailor WHERE id = 1;' || :'moves_cy', replace(:'gives_it_to_cy', 'DELETE FROM berth', 'UPDATE berth SET number = 11'), 'main', :'sailor_of_port', 'merge(''port'')');

\echo == two rows that need each other decided first
ALTER TABLE sailor DROP CONSTRAINT sailor_berth_fkey, ADD CONSTRAINT sailor_berth_fkey FOREIGN KEY (berth) REFERENCES berth (number) DEFERRABLE INITIALLY DEFERRED;
CREATE TABLE node (id integer PRIMARY KEY, code integer UNIQUE, up integer REFERENCES node (code) DEFERRABLE INITIALLY DEFERRED);
INSERT INTO node VALUES (1, 10), (2, 20), (3, 30), (4, 40);
SELECT rowbranch.enable('node');
CREATE FUNCTION nodes() RETURNS text LANGUAGE sql AS $$
    SELECT string_agg(concat_ws(' ', a.id, 'under', coalesce(b.id::text, 'code ' || a.up)), ', ' ORDER BY a.id) FROM node a LEFT JOIN node b ON b.code = a.up WHERE a.up IS NOT NULL
$$;
CREATE FUNCTION tried_nodes(called_on text, on_main text, on_port text, VARIADIC calls text[]) RETURNS TABLE (called text, answer text) LANGUAGE sql AS $$
    SELECT t.called, CASE WHEN t.answer ~ '^[0-9A-Z]{5} ' THEN t.answer ELSE substr(t.answer, strpos(t.answer, '; ') + 2) END FROM tried(on_main, on_port, called_on, VARIADIC calls) t
$$;
CREATE OR REPLACE FUNCTION crew() RETURNS text LANGUAGE sql AS $$
    SELECT concat_ws('; ', string_agg(concat_ws(' ', sailor.id, coalesce('of ' || boat, 'at ' || berth, 'free')), ', ' ORDER BY sailor.id), nodes()) FROM sailor LEFT JOIN berth ON number = berth
$$;
\set ring_of_one 'UPDATE node SET code = 3 WHERE id = 2; UPDATE node SET code = 2 WHERE id = 4; UPDATE node SET code = 1, up = 3 WHERE id = 1; UPDATE node SET code = 4, up = 2 WHERE id = 3'
\set ring_of_the_other 'UPDATE node SET code = 2, up = 2 WHERE id = 1; UPDATE node SET code = 3, up = 3 WHERE id = 3'
SELECT * FROM tried_nodes('port', '', :'ring_of_one', 'SELECT');
SELECT * FROM tried_nodes('main', :'ring_of_the_other', :'ring_of_one', 'resolve(''port'', ''node'', ''{"id": 1}'', ''theirs'')', 'resolve(''port'', ''node'', ''{"id": 3}'', ''theirs'')', 'merge(''port'')', 'SET CONSTRAINTS ALL IMMEDIATE');
SELECT * FROM tried_nodes('main', :'ring_of_the_other', :'ring_of_one', 'resolve(''port'', ''node'', ''{"id": 3}'', ''theirs'')', 'resolve(''port'', ''node'', ''{"id": 1}'', ''theirs'')', 'merge_from(''port'')', 'SET CONSTRAINTS ALL IMMEDIATE');
SELECT * FROM tried_nodes('port', :'ring_of_one', :'ring_of_the_other', 'resolve(''main'', ''node'', ''{"id": 1}'', ''theirs'')', 'resolve(''main'', ''node'', ''{"id": 3}'', ''theirs'')', 'merge_from(''main'')', 'SET CONSTRAINTS ALL IMMEDIATE');
\echo the row that has the value is decided the other way afterwards
\set hands_to_bob 'DELETE FROM sailor WHERE id = 1; UPDATE sailor SET berth = 90; UPDATE berth SET number = 11 WHERE id = 1; UPDATE berth SET number = 10 WHERE id = 2;'
\set hands_to_cy 'UPDATE sailor SET berth = 90; UPDATE berth SET number = 11 WHERE id = 1; UPDATE berth SET number = 21 WHERE id = 2; UPDATE berth SET number = 10 WHERE id = 3; UPDATE sailor SET berth = 10, note = ''of cy'' WHERE id = 1;'
SELECT * FROM tried(:'hands_to_bob', :'hands_to_cy', 'main', :'sailor_of_port', 'resolve(''port'', ''berth'', ''{"id": 2}'', ''theirs'')', 'merge(''port'')', 'SET CONSTRAINTS ALL IMMEDIATE');
SELECT * FROM tried(:'hands_to_bob' || :'moves_cy', :'hands_to_cy', 'main', :'sailor_of_port', 'resolve(''port'', ''berth'', ''{"id": 2}'', ''mine'')', :'keep_cy', 'merge(''port'')');
\echo a row in no conflict has the value
SELECT * FROM tried(:'hands_to_bob' || 'UPDATE berth SET boat = ''zoe of main'' WHERE id = 9', replace(:'hands_to_cy', 'number = 21 WHERE', 'boat = ''bob of port'' WHERE') || 'UPDATE berth SET boat = ''zoe of port'' WHERE id = 9', 'main', :'sailor_of_port');
SELECT * FROM tried('UPDATE sailor SET note = ''of ann'' WHERE id = 1', 'DELETE FROM sailor WHERE id = 1; UPDATE berth SET number = 11 WHERE id = 1; INSERT INTO berth VALUES (5, 10, ''eve'')', 'port', :'sailor_of_main');
\echo a key that starts immediate can be deferred too
ALTER TABLE sailor ALTER CONSTRAINT sailor_berth_fkey DEFERRABLE INITIALLY IMMEDIATE;
SELECT * FROM tried('UPDATE sailor SET note = ''of ann'' WHERE id = 1; UPDATE berth SET boat = ''cy of main'' WHERE id = 3', 'DELETE FROM sailor WHERE id = 1; UPDATE berth SET number = 11 WHERE id = 1; UPDATE berth SET number = 10, boat = ''cy of port'' WHERE id = 3', 'port', :'sailor_of_main');
ALTER TABLE sailor ALTER CONSTRAINT sailor_berth_fkey DEFERRABLE INITIALLY DEFERRED;

\echo == a row decided does not leave its children to another row
\set adds_a_sailor 'UPDATE sailor SET berth = 90; UPDATE berth SET boat = ''ann of here'' WHERE id = 1; INSERT INTO sailor VALUES (5, 10, ''of ann'')'
\set replaces_ann 'UPDATE sailor SET berth = 90; DELETE FROM berth WHERE id = 1; INSERT INTO berth VALUES (8, 10, ''dee'')'
SET shown.hints = on;
SELECT * FROM tried(:'adds_a_sailor', :'replaces_ann', 'main', :'take_ann');
RESET shown.hints;
SELECT * FROM tried(:'adds_a_sailor', :'replaces_ann', 'main', :'take_ann', 'UPDATE sailor SET berth = 90 WHERE id = 5', :'take_ann', 'merge(''port'')', 'SET CONSTRAINTS ALL IMMEDIATE');
SELECT * FROM tried(:'replaces_ann', :'adds_a_sailor', 'port', 'resolve(''main'', ''berth'', ''{"id": 1}'', ''theirs'')', 'DELETE FROM sailor WHERE id = 5', 'resolve(''main'', ''berth'', ''{"id": 1}'', ''theirs'')', 'merge_from(''main'')', 'SET CONSTRAINTS ALL IMMEDIATE');
SELECT * FROM tried('UPDATE berth SET number = 12 WHERE id = 1; UPDATE sailor SET berth = 12 WHERE id = 1', 'UPDATE sailor SET berth = 90; UPDATE berth SET number = 11 WHERE id = 1; UPDATE berth SET number = 12 WHERE id = 3', 'main',
                    :'take_ann', 'resolve(''port'', ''sailor'', ''{"id": 1}'', ''theirs'')', :'take_ann', 'merge(''port'')', 'SET CONSTRAINTS ALL IMMEDIATE');
SELECT * FROM tried('UPDATE sailor SET berth = 90; UPDATE berth SET boat = ''ann of here'' WHERE id = 1; INSERT INTO sailor VALUES (5, 10, ''of ann'')', 'UPDATE sailor SET berth = 90; DELETE FROM berth WHERE id = 1', 'main', :'take_ann', 'UPDATE sailor SET berth = 90 WHERE id = 5', 'merge(''port'')');
SELECT * FROM tried('UPDATE berth SET boat = ''ann of here'' WHERE id = 1; UPDATE sailor SET note = ''main'' WHERE id = 1', 'DELETE FROM berth WHERE id = 1; INSERT INTO berth VALUES (8, 10, ''dee'')', 'main', :'take_ann', 'merge(''port'')');
SELECT * FROM tried(:'keeps_ann', :'gives_it_to_cy', 'main', :'sailor_of_port', :'take_ann', 'merge(''port'')', 'SET CONSTRAINTS ALL IMMEDIATE');
SET session_replication_role = replica;
SELECT * FROM tried(:'adds_a_sailor', :'replaces_ann', 'main', :'take_ann', 'merge(''port'')');
RESET session_replication_role;
\echo the key of the row decided is not given up
SELECT * FROM tried('UPDATE sailor SET berth = 90; UPDATE berth SET boat = ''ann of main'' WHERE id = 1; INSERT INTO sailor VALUES (5, 10, ''of ann'')',
                    'UPDATE sailor SET berth = 90; UPDATE berth SET number = 11, boat = ''ann of port'' WHERE id = 1; INSERT INTO berth VALUES (8, 10, ''dee'')', 'main', :'take_ann', 'merge(''port'')');

\echo == the action of the key does not take the reference of a child that was taken
ALTER TABLE sailor DROP CONSTRAINT sailor_berth_fkey, ADD CONSTRAINT sailor_berth_fkey FOREIGN KEY (berth) REFERENCES berth (number) ON DELETE SET NULL;
SELECT * FROM tried(:'keeps_ann', :'gives_it_to_cy', 'main', :'sailor_of_port', :'take_ann', 'DELETE FROM sailor WHERE id = 1', :'take_ann', 'resolve(''port'', ''sailor'', ''{"id": 1}'', ''mine'')', 'merge(''port'')');
SELECT * FROM tried(:'keeps_ann', :'gives_it_to_cy', 'main', :'sailor_of_port', 'UPDATE sailor SET berth = 90 WHERE id = 1', :'take_ann', 'merge(''port'')');
SELECT * FROM tried(:'adds_a_sailor', 'UPDATE sailor SET berth = 90; DELETE FROM berth WHERE id = 1', 'main', :'take_ann', 'merge(''port'')');
SELECT * FROM tried('UPDATE berth SET boat = ''ann of here'' WHERE id = 1; UPDATE sailor SET berth = 30 WHERE id = 2', :'gives_it_to_cy' || 'UPDATE sailor SET berth = 90 WHERE id = 2', 'main', 'resolve(''port'', ''sailor'', ''{"id": 2}'', ''theirs'')', :'take_ann');
ALTER TABLE sailor DROP CONSTRAINT sailor_berth_fkey, ADD CONSTRAINT sailor_berth_fkey FOREIGN KEY (berth) REFERENCES berth (number) ON DELETE SET DEFAULT;
SELECT * FROM tried(:'gives_it_to_cy', :'keeps_ann', 'port', :'sailor_of_main', 'resolve(''main'', ''berth'', ''{"id": 1}'', ''theirs'')', 'merge_from(''main'')');
ALTER TABLE sailor DROP CONSTRAINT sailor_berth_fkey, ADD CONSTRAINT sailor_berth_fkey FOREIGN KEY (berth) REFERENCES berth (number) DEFERRABLE INITIALLY DEFERRED;

\echo == a branch is not left with a child without a parent
\set bob_gives_way 'DELETE FROM berth WHERE id = 2; UPDATE berth SET number = 20 WHERE id = 3'
SELECT * FROM tried(:'bob_gives_way', 'DELETE FROM berth WHERE id = 3', 'port', 'resolve(''main'', ''berth'', ''{"id": 3}'', ''mine'')', 'merge_from(''main'')', 'UPDATE sailor SET berth = 90 WHERE id = 2', 'merge_from(''main'')');
SELECT * FROM tried(:'bob_gives_way', 'UPDATE berth SET number = 31 WHERE id = 3', 'port', 'resolve(''main'', ''berth'', ''{"id": 3}'', ''mine'')', 'merge_from(''main'')');
SELECT * FROM tried(:'bob_gives_way', 'UPDATE berth SET boat = ''cy of port'' WHERE id = 3', 'port', 'merge_from(''main'')');
ALTER TABLE sailor DROP CONSTRAINT sailor_berth_fkey, ADD CONSTRAINT sailor_berth_fkey FOREIGN KEY (berth) REFERENCES berth (number) NOT ENFORCED;
SELECT * FROM tried(:'bob_gives_way', 'UPDATE berth SET number = 31 WHERE id = 3', 'port', 'resolve(''main'', ''berth'', ''{"id": 3}'', ''mine'')', 'merge_from(''main'')');

\pset format aligned
\pset tuples_only off
\pset fieldsep '|'
\echo == a child of a key with a PERIOD is not taken
CREATE TABLE lease (id integer PRIMARY KEY, room int4range, days daterange, UNIQUE (room, days WITHOUT OVERLAPS));
CREATE TABLE guest (id integer PRIMARY KEY, room int4range, days daterange, note text, FOREIGN KEY (room, PERIOD days) REFERENCES lease (room, PERIOD days));
INSERT INTO lease VALUES (1, '[1,2)', '[2026-01-01,2026-03-01)'), (3, '[3,4)', '[2026-01-01,2026-03-01)');
INSERT INTO guest VALUES (1, '[1,2)', '[2026-01-01,2026-02-01)', 'made'), (2, '[3,4)', '[2026-01-01,2026-02-01)', 'made'), (3, '[3,4)', '[2026-01-01,2026-02-01)', 'made');
CREATE TABLE season (id integer PRIMARY KEY, room int4range, days daterange, UNIQUE (room, days WITHOUT OVERLAPS));
CREATE TABLE visit (id integer PRIMARY KEY, room int4range, days daterange, note text, FOREIGN KEY (room, PERIOD days) REFERENCES season (room, PERIOD days), FOREIGN KEY (room, PERIOD days) REFERENCES lease (room, PERIOD days) NOT ENFORCED);
INSERT INTO season VALUES (1, '[1,2)', '[2026-01-01,2026-03-01)');
INSERT INTO visit VALUES (1, '[1,2)', '[2026-01-01,2026-02-01)', 'made');
SELECT rowbranch.enable('lease'), rowbranch.enable('guest'), rowbranch.enable('visit'), rowbranch.create_branch('inn');
SET rowbranch.branch = 'inn';
UPDATE guest SET note = 'inn';
UPDATE guest SET days = '[2026-01-01,2026-01-10)' WHERE id = 3;
UPDATE visit SET note = 'inn';
UPDATE lease SET days = '[2026-01-01,2026-04-01)' WHERE id = 3;
RESET rowbranch.branch;
DELETE FROM guest WHERE id = 1;
UPDATE guest SET note = 'main' WHERE id = 2;
UPDATE guest SET days = '[2026-01-01,2026-01-20)' WHERE id = 3;
DELETE FROM visit;
UPDATE lease SET room = '[9,10)' WHERE id = 1;
UPDATE lease SET days = '[2026-01-01,2026-05-01)' WHERE id = 3;
\set VERBOSITY default
SELECT rowbranch.resolve('inn', 'guest', '{"id": 1}', 'theirs');
\set VERBOSITY terse
SELECT rowbranch.resolve('inn', 'guest', '{"id": 3}', 'theirs');
SELECT rowbranch.resolve('inn', 'visit', '{"id": 1}', 'theirs');
SELECT rowbranch.resolve('inn', 'lease', '{"id": 3}', 'theirs');
SELECT rowbranch.resolve('inn', 'guest', '{"id": 1}', 'mine'), rowbranch.resolve('inn', 'guest', '{"id": 3}', 'mine'), rowbranch.resolve('inn', 'guest', '{"id": 2}', 'theirs');
SELECT rowbranch.merge('inn');
SELECT id, note FROM guest ORDER BY id;

\echo == a key of a table to itself is asked about
CREATE TABLE root (id integer PRIMARY KEY, code integer UNIQUE, up integer REFERENCES root (code));
INSERT INTO root VALUES (1, 10), (3, 30), (5, 50);
SELECT rowbranch.enable('root'), rowbranch.create_branch('tree');
SET rowbranch.branch = 'tree';
UPDATE root SET up = 10 WHERE id = 5;
RESET rowbranch.branch;
UPDATE root SET code = 11 WHERE id = 1;
UPDATE root SET code = 10 WHERE id = 3;
SELECT rowbranch.merge('tree');

\echo == the parent had the value when the two sides last had it in common
SET rowbranch.branch = 'bay';
UPDATE pier SET number = 12 WHERE id = 1;
UPDATE pier SET number = 10 WHERE id = 3;
UPDATE boat SET pier = 10;
RESET rowbranch.branch;
SELECT rowbranch.merge_from('bay');
DELETE FROM boat;
SET rowbranch.branch = 'bay';
UPDATE boat SET pier = NULL;
UPDATE pier SET number = 31 WHERE id = 3;
UPDATE pier SET number = 10 WHERE id = 1;
UPDATE boat SET pier = 10, note = 'bay';
RESET rowbranch.branch;
SELECT rowbranch.resolve('bay', 'boat', '{"id": 1}', 'theirs');
SELECT rowbranch.merge('bay');
SELECT boat.id, pier.id AS pier FROM boat JOIN pier ON number = pier;

\echo == a row written back stays known as such when its reference is taken later
CREATE TABLE dock (id integer PRIMARY KEY, number integer UNIQUE);
CREATE TABLE ship (id integer PRIMARY KEY, dock integer REFERENCES dock (number), name text UNIQUE);
CREATE TABLE cabin (id integer PRIMARY KEY, ship text REFERENCES ship (name) ON DELETE CASCADE);
INSERT INTO dock VALUES (1, 10), (2, 20), (3, 30);
INSERT INTO ship VALUES (1, 10, 'argo');
INSERT INTO cabin VALUES (1, 'argo');
SELECT rowbranch.enable('dock'), rowbranch.enable('ship'), rowbranch.enable('cabin'), rowbranch.create_branch('sea');
SET rowbranch.branch = 'sea';
UPDATE ship SET dock = 20;
RESET rowbranch.branch;
DELETE FROM ship;
SELECT rowbranch.resolve('sea', 'ship', '{"id": 1}', 'theirs');
SELECT tbl, pk FROM rowbranch.conflicts_from('sea') ORDER BY tbl;
UPDATE ship SET dock = 30;
SET rowbranch.branch = 'sea';
UPDATE ship SET dock = NULL;
RESET rowbranch.branch;
SELECT tbl, pk, columns FROM rowbranch.conflicts_from('sea') ORDER BY tbl;
SELECT rowbranch.resolve('sea', 'ship', '{"id": 1}', 'theirs');
SELECT tbl, pk FROM rowbranch.conflicts_from('sea') ORDER BY tbl;
SET rowbranch.branch = 'sea';
UPDATE ship SET dock = 10;
RESET rowbranch.branch;
SELECT tbl, pk FROM rowbranch.conflicts_from('sea') ORDER BY tbl;

CREATE TABLE slip (id integer PRIMARY KEY, number integer UNIQUE, note text);
CREATE TABLE skiff (id integer PRIMARY KEY, slip integer REFERENCES slip (number), note text);
INSERT INTO slip SELECT n, n FROM generate_series(1, 5000) AS n;
INSERT INTO skiff SELECT n, n, 'made' FROM generate_series(1, 5) AS n;
SELECT rowbranch.enable('slip'), rowbranch.enable('skiff'), rowbranch.create_branch('creek');
VACUUM ANALYZE slip;
UPDATE skiff SET note = 'main';
UPDATE slip SET note = 'main' WHERE id = 5000;
SET rowbranch.branch = 'creek';
DELETE FROM skiff;
SELECT count(rowbranch.resolve('main', tbl, pk, 'theirs')) AS taken FROM rowbranch.conflicts_from('main');
BEGIN;
SELECT rowbranch.merge_from('main');
SELECT seq_tup_read < 5000 AS slip_is_not_read_whole FROM pg_stat_xact_user_tables WHERE relid = 'slip'::regclass;
COMMIT;
RESET rowbranch.branch;

\echo == a row whose reference alone was taken is not one written back
INSERT INTO ship VALUES (2, NULL, 'brig');
INSERT INTO cabin VALUES (2, 'brig');
SELECT rowbranch.create_branch('strait');
SET rowbranch.branch = 'strait';
UPDATE ship SET dock = 30 WHERE id = 2;
RESET rowbranch.branch;
UPDATE ship SET dock = 20 WHERE id = 2;
DELETE FROM cabin WHERE id = 2;
SELECT rowbranch.resolve('strait', 'ship', '{"id": 2}', 'theirs');
SELECT tbl, pk FROM rowbranch.conflicts_from('strait');
SELECT rowbranch.merge('strait');
SELECT ship.id, dock, cabin.id AS cabin FROM ship LEFT JOIN cabin ON ship = name WHERE ship.id = 2;

\echo == a reference that was not taken is not asked about
CREATE TABLE pole (id integer PRIMARY KEY, number integer UNIQUE, note text);
CREATE TABLE ferry (day date PRIMARY KEY, leaves integer REFERENCES pole (number), arrives integer REFERENCES pole (number));
INSERT INTO pole VALUES (1, 10), (2, 20), (3, 30);
INSERT INTO ferry VALUES ('2026-01-01', 10);
SELECT rowbranch.enable('pole'), rowbranch.enable('ferry');
SET rowbranch.branch = 'strait';
UPDATE ferry SET leaves = NULL;
DELETE FROM pole WHERE id = 1;
UPDATE pole SET number = 10 WHERE id = 3;
UPDATE ferry SET leaves = 10, arrives = 20;
RESET rowbranch.branch;
UPDATE ferry SET arrives = 10;
UPDATE pole SET note = 'main' WHERE id = 1;
UPDATE pole SET number = 33 WHERE id = 3;
SELECT rowbranch.resolve('strait', 'pole', '{"id": 1}', 'mine'), rowbranch.resolve('strait', 'pole', '{"id": 3}', 'mine'), rowbranch.resolve('strait', 'ferry', '{"day": "2026-01-01"}', 'theirs');
SELECT rowbranch.merge('strait');
SELECT a.id AS leaves, b.id AS arrives FROM ferry JOIN pole a ON a.number = leaves JOIN pole b ON b.number = arrives;

\echo == a reference taken is asked about after the other side took changes too
UPDATE ferry SET leaves = NULL;
DELETE FROM pole WHERE id = 1;
UPDATE pole SET number = 10 WHERE id = 3;
UPDATE ferry SET leaves = 10, arrives = NULL;
SET rowbranch.branch = 'strait';
DELETE FROM ferry;
UPDATE pole SET note = 'strait' WHERE id = 1;
UPDATE pole SET number = 34 WHERE id = 3;
SELECT rowbranch.resolve('main', 'ferry', '{"day": "2026-01-01"}', 'theirs');
RESET rowbranch.branch;
SELECT rowbranch.resolve('strait', 'pole', '{"id": 1}', 'mine'), rowbranch.resolve('strait', 'pole', '{"id": 3}', 'mine');
SELECT rowbranch.merge_from('strait');
SET rowbranch.branch = 'strait';
UPDATE pole SET note = 'again' WHERE id = 1;
UPDATE pole SET number = 35 WHERE id = 3;
SELECT rowbranch.resolve('main', 'pole', '{"id": 1}', 'mine'), rowbranch.resolve('main', 'pole', '{"id": 3}', 'mine');
SELECT rowbranch.merge_from('main');
RESET rowbranch.branch;
SELECT rowbranch.create_branch('sound');
SET rowbranch.branch = 'sound';
UPDATE ferry SET leaves = NULL;
DELETE FROM pole WHERE id = 3;
UPDATE pole SET number = 10 WHERE id = 2;
UPDATE ferry SET leaves = 10, arrives = 10;
RESET rowbranch.branch;
DELETE FROM ferry;
UPDATE pole SET note = 'main' WHERE id = 3;
UPDATE pole SET number = 22 WHERE id = 2;
SELECT rowbranch.resolve('sound', 'ferry', '{"day": "2026-01-01"}', 'theirs');
SET rowbranch.branch = 'sound';
SELECT rowbranch.resolve('main', 'pole', '{"id": 2}', 'mine'), rowbranch.resolve('main', 'pole', '{"id": 3}', 'mine');
SELECT rowbranch.merge_from('main');
RESET rowbranch.branch;
UPDATE pole SET note = 'again' WHERE id = 3;
UPDATE pole SET number = 23 WHERE id = 2;
SELECT rowbranch.resolve('sound', 'pole', '{"id": 2}', 'mine'), rowbranch.resolve('sound', 'pole', '{"id": 3}', 'mine');
SELECT rowbranch.merge('sound');
\echo the other reference is taken too, and the key gets another type
UPDATE ferry SET arrives = 23;
SET rowbranch.branch = 'sound';
UPDATE ferry SET arrives = NULL;
RESET rowbranch.branch;
SELECT rowbranch.resolve('sound', 'ferry', '{"day": "2026-01-01"}', 'theirs');
ALTER TABLE ferry ALTER day TYPE timestamp;
SELECT rowbranch.merge('sound');

\echo == a row written back is one no more after the other side took it
INSERT INTO ship VALUES (3, 10, 'clio');
INSERT INTO cabin VALUES (3, 'clio');
SELECT rowbranch.create_branch('gulf');
SET rowbranch.branch = 'gulf';
UPDATE ship SET dock = 20 WHERE id = 3;
RESET rowbranch.branch;
DELETE FROM ship WHERE id = 3;
SELECT rowbranch.resolve('gulf', 'ship', '{"id": 3}', 'theirs');
SELECT rowbranch.resolve('gulf', 'cabin', '{"id": 3}', 'theirs');
SET rowbranch.branch = 'gulf';
SELECT rowbranch.merge_from('main');
UPDATE ship SET dock = NULL WHERE id = 3;
RESET rowbranch.branch;
UPDATE ship SET dock = 30 WHERE id = 3;
DELETE FROM cabin WHERE id = 3;
SELECT tbl, pk FROM rowbranch.conflicts_from('gulf');

\echo == a generated reference is asked about
CREATE TABLE dial (id integer PRIMARY KEY, spot integer UNIQUE, note text);
CREATE TABLE hand (id integer PRIMARY KEY, turns integer, spot integer GENERATED ALWAYS AS (turns % 10) STORED REFERENCES dial (spot));
INSERT INTO dial VALUES (1, 1), (2, 2), (3, 3), (4, 4), (5, 5);
INSERT INTO hand VALUES (1, 1), (2, 4);
SELECT rowbranch.enable('dial'), rowbranch.enable('hand'), rowbranch.create_branch('clock');
SET rowbranch.branch = 'clock';
UPDATE hand SET turns = CASE id WHEN 1 THEN 12 END;
DELETE FROM dial WHERE id = 4;
UPDATE dial SET spot = 4 WHERE id = 5;
UPDATE hand SET turns = 24 WHERE id = 2;
RESET rowbranch.branch;
UPDATE hand SET turns = 3;
UPDATE dial SET spot = 9 WHERE id = 2;
UPDATE dial SET spot = 2 WHERE id = 1;
UPDATE dial SET note = 'main' WHERE id = 4;
UPDATE dial SET spot = 6 WHERE id = 5;
SELECT rowbranch.resolve('clock', 'hand', '{"id": 1}', 'theirs');
SELECT rowbranch.resolve('clock', 'hand', '{"id": 1}', 'mine'), rowbranch.resolve('clock', 'hand', '{"id": 2}', 'theirs');
SELECT rowbranch.resolve('clock', 'dial', '{"id": 4}', 'mine'), rowbranch.resolve('clock', 'dial', '{"id": 5}', 'mine');
SELECT rowbranch.merge('clock');

\echo == a merge takes away no row that its owner decided to keep
ALTER TABLE sailor DROP CONSTRAINT sailor_berth_fkey, ADD CONSTRAINT sailor_berth_fkey FOREIGN KEY (berth) REFERENCES berth (number) ON UPDATE CASCADE ON DELETE CASCADE;
CREATE TABLE bag (id integer PRIMARY KEY, sailor integer REFERENCES sailor ON DELETE CASCADE);
CREATE TABLE pass (id integer PRIMARY KEY, berth integer REFERENCES berth (number) ON UPDATE CASCADE ON DELETE SET NULL);
SELECT rowbranch.enable('bag'), rowbranch.enable('pass'), rowbranch.drop_branch('port');
INSERT INTO sailor VALUES (3, 10, 'made');
INSERT INTO bag VALUES (1, 1), (3, 3);
INSERT INTO pass VALUES (1, 10);
SELECT rowbranch.create_branch('port');
CREATE OR REPLACE FUNCTION crew() RETURNS text LANGUAGE sql AS $$
    SELECT concat_ws('; ', (SELECT string_agg(concat_ws(' ', sailor.id, 'of', boat), ', ' ORDER BY sailor.id) FROM sailor LEFT JOIN berth ON number = berth),
                     (SELECT 'bags ' || string_agg(id::text, ' ' ORDER BY id) FROM bag), (SELECT 'pass of ' || coalesce(boat, 'none') FROM pass LEFT JOIN berth ON number = berth),
                     (SELECT 'asked about ' || string_agg(tbl::text || ' ' || (pk ->> 'id'), ', ' ORDER BY tbl::oid, pk) FROM rowbranch.conflicts_from(CASE current_setting('rowbranch.branch') WHEN 'port' THEN 'main' ELSE 'port' END)))
$$;
\pset format unaligned
\pset tuples_only on
\set ann_leaves 'DELETE FROM berth WHERE id = 1'
\set ann_is_renamed 'UPDATE berth SET boat = ''anna'' WHERE id = 1'
\set cy_takes_10 'UPDATE berth SET number = 11 WHERE id = 1; UPDATE berth SET number = 10 WHERE id = 3; UPDATE sailor SET berth = 10 WHERE berth = 11; UPDATE pass SET berth = 10'
\set keep_sailor 'resolve(''port'', ''sailor'', ''{"id": 1}'', ''mine'')'
\set keep_bag 'resolve(''port'', ''bag'', ''{"id": 1}'', ''mine'')'
\set keep_pass 'resolve(''port'', ''pass'', ''{"id": 1}'', ''mine'')'
\set keep_all 'SELECT count(rowbranch.resolve(''port'', tbl, pk, ''mine'')) FROM rowbranch.conflicts_from(''port'')'
\set port_brings_ann_back 'SET LOCAL rowbranch.branch = port; INSERT INTO berth VALUES (1, 77, ''ann''); SET LOCAL rowbranch.branch = main'
SELECT * FROM tried(:'cy_takes_10', :'ann_leaves', 'main', :'keep_sailor', :'keep_bag', :'keep_pass', 'resolve(''port'', ''sailor'', ''{"id": 3}'', ''theirs'')', :'take_ann', 'merge(''port'')');
\echo the referenced row is decided first
SELECT * FROM tried(:'cy_takes_10', :'ann_leaves', 'main', :'take_ann', 'merge(''port'')', :'keep_all', 'merge(''port'')');
SELECT * FROM tried(:'ann_leaves', :'cy_takes_10', 'port', replace(:'take_ann', 'port', 'main'), 'merge_from(''main'')', replace(:'keep_all', 'port', 'main'), 'merge_from(''main'')');
\echo the other side writes it again
SELECT * FROM tried(:'cy_takes_10', :'ann_leaves', 'main', :'take_ann', :'port_brings_ann_back', :'keep_ann', 'merge(''port'')');
\echo the session deletes it without a decision
SELECT * FROM tried(:'cy_takes_10', :'ann_leaves', 'main', :'keep_sailor', :'keep_bag', :'keep_pass', :'ann_leaves', 'merge(''port'')');
SELECT * FROM tried(:'cy_takes_10', :'ann_leaves', 'main', :'keep_pass', :'ann_leaves', 'merge(''port'')');
SELECT * FROM tried(:'cy_takes_10', :'ann_leaves', 'main', :'keep_sailor', :'keep_bag', :'ann_leaves', :'port_brings_ann_back', :'keep_ann', 'merge(''port'')');
\echo the row kept would have no parent
\set ann_has_10_again 'UPDATE berth SET number = 12 WHERE id = 3; UPDATE berth SET number = 10 WHERE id = 1; UPDATE sailor SET berth = 10 WHERE berth = 12; UPDATE pass SET berth = 10'
\set give_both_up 'SELECT rowbranch.resolve(''port'', ''sailor'', ''{"id": 1}'', ''undecided''), rowbranch.resolve(''port'', ''bag'', ''{"id": 1}'', ''undecided'')'
SET shown.hints = 'on';
SELECT * FROM tried(:'cy_takes_10', :'ann_leaves', 'main', :'keep_sailor', :'keep_bag', :'ann_has_10_again', 'merge(''port'')', :'give_both_up', 'merge(''port'')');
SELECT * FROM tried(:'ann_leaves', :'cy_takes_10', 'port', replace(:'keep_sailor', 'port', 'main'), replace(:'keep_bag', 'port', 'main'), :'ann_has_10_again', 'merge_from(''main'')', replace(:'give_both_up', 'port', 'main'), 'merge_from(''main'')');
RESET shown.hints;
\echo the other side decided to keep it
SELECT * FROM tried(:'ann_leaves', :'ann_is_renamed', 'main', 'SET LOCAL rowbranch.branch = port; SELECT rowbranch.resolve(''main'', ''sailor'', ''{"id": 1}'', ''mine''); SET LOCAL rowbranch.branch = main', :'keep_ann', 'merge(''port'')', :'keep_sailor', 'merge(''port'')');
\echo a reference that is set back follows the side that changed it
SELECT * FROM tried('UPDATE pass SET berth = 30', 'UPDATE pass SET berth = NULL', 'main', :'keep_pass', 'UPDATE pass SET berth = 10', 'merge(''port'')');

\echo == a row that this side already took from the other can be decided for it again
\set take_all 'SELECT count(rowbranch.resolve(''port'', tbl, pk, ''theirs'')) FROM rowbranch.conflicts_from(''port'')'
SELECT * FROM tried(:'ann_is_renamed', :'ann_leaves', 'main', :'take_all', :'take_ann', :'keep_sailor', 'merge(''port'')');
SELECT * FROM tried(:'ann_leaves', :'ann_is_renamed', 'port', 'SELECT count(rowbranch.resolve(''main'', tbl, pk, ''theirs'')) FROM (SELECT tbl, pk FROM rowbranch.conflicts_from(''main'') ORDER BY tbl::oid DESC) AS last_first', 'merge_from(''main'')');
\echo the referenced row is written back
SELECT * FROM tried(:'ann_leaves', :'ann_is_renamed', 'main', :'take_all', :'sailor_of_port', 'UPDATE sailor SET note = ''again'' WHERE id = 1', :'sailor_of_port');
\echo a row written back is not one decided to be kept
SELECT * FROM tried(:'ann_leaves', :'ann_is_renamed', 'main', :'take_ann', :'sailor_of_port', :'keep_all', 'SET LOCAL rowbranch.branch = port; DELETE FROM berth WHERE id = 1; SET LOCAL rowbranch.branch = main', 'UPDATE berth SET boat = ''ann'' WHERE id = 1', 'merge(''port'')');
\echo one never was in conflict
SELECT * FROM tried('UPDATE sailor SET note = ''main'' WHERE id = 2', 'UPDATE sailor SET berth = 30 WHERE id = 2; UPDATE sailor SET note = ''port'' WHERE id = 3', 'main', :'sailor_of_port', replace(:'sailor_of_port', '1', '2'), replace(:'sailor_of_port', '1', '3'));
SELECT rowbranch.set_merge_rule('sailor', 'note', 'mine');
SELECT * FROM tried('UPDATE sailor SET note = ''both''', 'UPDATE sailor SET note = ''both''', 'main', :'sailor_of_port');
SELECT rowbranch.set_merge_rule('sailor', 'note', NULL);
\echo both sides changed it alike
CREATE ROLE regress_rb_mate;
GRANT USAGE ON SCHEMA quay, rowbranch TO regress_rb_mate;
GRANT EXECUTE ON FUNCTION rowbranch.conflicts_from(text), rowbranch.resolve(text, regclass, jsonb, text) TO regress_rb_mate;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA quay TO regress_rb_mate;
CREATE POLICY all_but_one ON sailor TO regress_rb_mate USING (id <> 1);
ALTER TABLE sailor ENABLE ROW LEVEL SECURITY;
SELECT * FROM tried('UPDATE sailor SET note = ''both''', 'UPDATE sailor SET note = ''both''', 'main', :'sailor_of_port', 'SET LOCAL ROLE regress_rb_mate', :'sailor_of_port', replace(:'sailor_of_port', '1', '2'));
ALTER TABLE sailor DISABLE ROW LEVEL SECURITY;
DROP POLICY all_but_one ON sailor;
DROP OWNED BY regress_rb_mate;
DROP ROLE regress_rb_mate;
\pset tuples_only off
\pset format aligned

SELECT count(rowbranch.drop_branch(name)) FROM rowbranch.branches() WHERE name IN ('port', 'inn', 'bay', 'tree', 'sea', 'creek', 'clock', 'yard', 'strait', 'sound', 'gulf');
SELECT count(rowbranch.disable(relid)) FROM rowbranch.enabled WHERE relid IN (SELECT oid FROM pg_class WHERE relnamespace = 'quay'::regnamespace);
RESET search_path;
SET client_min_messages = warning;
DROP SCHEMA quay CASCADE;
RESET client_min_messages;
\set VERBOSITY default
