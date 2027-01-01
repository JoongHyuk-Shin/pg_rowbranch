\set VERBOSITY terse
\pset format unaligned
\pset tuples_only on
CREATE SCHEMA nursery;
SET search_path = nursery;
CREATE TABLE plant (id integer PRIMARY KEY, height integer, note text, seen integer DEFAULT 0);
INSERT INTO plant SELECT n, n, 'made' FROM generate_series(1, 9) AS n;
SELECT rowbranch.enable('plant'), rowbranch.set_merge_rule('plant', 'seen', 'mine');
CREATE FUNCTION rows_here() RETURNS text LANGUAGE sql AS $$
    SELECT string_agg(concat_ws(' ', id, height, note, nullif(seen, 0)), ', ' ORDER BY id) FROM plant
$$;
CREATE FUNCTION brief(shown jsonb) RETURNS text LANGUAGE sql AS $$
    SELECT coalesce(string_agg(concat_ws(' ', key, value), ', ' ORDER BY key), 'no row') FROM jsonb_each_text(shown)
$$;
CREATE FUNCTION shown(giver text) RETURNS SETOF text LANGUAGE sql AS $$
    SELECT format('%s: %s was (%s), here (%s), there (%s) %s', what, tbl, brief(base_row), brief(session_row), brief(branch_row), columns)
      FROM (SELECT 'asks', * FROM rowbranch.conflicts_from(giver) UNION ALL SELECT decision, tbl, pk, base_row, session_row, branch_row, columns FROM rowbranch.decided_from(giver)) AS listed(what, tbl, pk, base_row, session_row, branch_row, columns)
     ORDER BY tbl::text, pk
$$;
CREATE FUNCTION resolved(giver text, name text, keep text, VARIADIC ids integer[]) RETURNS text LANGUAGE sql AS $$
    SELECT concat(keep, count(rowbranch.resolve(giver, name::regclass, jsonb_build_object('id', id), keep))) FROM unnest(ids) AS id
$$;
CREATE FUNCTION rows_after(VARIADIC calls text[]) RETURNS SETOF text LANGUAGE plpgsql AS $$
DECLARE
    call text;
    answer text;
    way_on text;
BEGIN
    BEGIN
        FOREACH call IN ARRAY calls || ARRAY['rows_here()'] LOOP
            BEGIN
                IF call LIKE 'on %' THEN
                    PERFORM set_config('rowbranch.branch', substr(call, 4), true);
                ELSE
                    FOR answer IN EXECUTE 'SELECT ' || call LOOP
                        RETURN NEXT answer;
                    END LOOP;
                END IF;
            EXCEPTION WHEN OTHERS THEN
                GET STACKED DIAGNOSTICS answer = PG_EXCEPTION_DETAIL, way_on = PG_EXCEPTION_HINT;
                RETURN NEXT concat_ws(' / ', SQLSTATE || ' ' || SQLERRM, nullif(answer, ''), nullif(way_on, ''));
            END;
        END LOOP;
        RAISE EXCEPTION USING ERRCODE = 'RB000';
    EXCEPTION WHEN SQLSTATE 'RB000' THEN
        NULL;
    END;
END
$$;
CREATE FUNCTION both_ways() RETURNS TABLE (giver text, taker text) LANGUAGE sql AS $$ VALUES ('b', 'main'), ('main', 'b') $$;
SELECT rowbranch.create_branch('b');

\echo == rows that one side changed are refused by the other
CREATE PROCEDURE plant_changes(giver text, taker text) LANGUAGE plpgsql AS $$
BEGIN
    PERFORM set_config('rowbranch.branch', giver, true);
    UPDATE plant SET height = id * 10 WHERE id <= 3;
    UPDATE plant SET note = 'there' WHERE id = 3;
    DELETE FROM plant WHERE id IN (4, 5);
    INSERT INTO plant VALUES (11, 11, 'there'), (12, 12, 'there'), (13, 13, 'there');
    PERFORM set_config('rowbranch.branch', taker, true);
    UPDATE plant SET note = 'here' WHERE id IN (2, 3, 9);
    INSERT INTO plant VALUES (13, 0, 'here');
    DELETE FROM plant WHERE id = 13;
END
$$;
CREATE FUNCTION after_the_changes(giver text, taker text, VARIADIC calls text[]) RETURNS SETOF text LANGUAGE plpgsql AS $$
BEGIN
    BEGIN
        CALL plant_changes(giver, taker);
        RETURN NEXT format('-- from %s', giver);
        RETURN QUERY SELECT * FROM rows_after(VARIADIC (SELECT array_agg(replace(call, 'THERE', quote_literal(giver))) FROM unnest(calls) AS call));
        RAISE EXCEPTION USING ERRCODE = 'RB001';
    EXCEPTION WHEN SQLSTATE 'RB001' THEN
        NULL;
    END;
END
$$;
CREATE FUNCTION in_both_ways(VARIADIC calls text[]) RETURNS SETOF text LANGUAGE sql AS $$
    SELECT told FROM both_ways() CROSS JOIN LATERAL after_the_changes(giver, taker, VARIADIC calls) AS told
$$;
SELECT in_both_ways('resolved(THERE, ''plant'', ''refused'', 1, 2, 4, 11, 13)', 'shown(THERE)', 'resolved(THERE, ''plant'', ''mine'', 3)', 'rowbranch.merge_from(THERE)', 'rows_here()', 'shown(THERE)', 'rowbranch.merge_from(THERE)');
\echo rows that the other side did not change, or as this side did
SELECT in_both_ways('resolved(THERE, ''plant'', ''refused'', 9)', 'resolved(THERE, ''plant'', ''refused'', 7)', 'resolved(THERE, ''plant'', ''theirs'', 1)', 'resolved(THERE, ''plant'', ''undecided'', 1)');
\echo refused, and taken after all
SELECT in_both_ways('resolved(THERE, ''plant'', ''refused'', 1, 2, 3, 4, 5, 11, 12, 13)', 'resolved(THERE, ''plant'', ''undecided'', 1, 4, 11)', 'resolved(THERE, ''plant'', ''theirs'', 2, 5, 12)', 'rows_here()', 'shown(THERE)', 'rowbranch.merge_from(THERE)');
\echo the branch below keeps the rows of before
SELECT in_both_ways('rowbranch.create_branch(''below'', ''b'')', 'resolved(THERE, ''plant'', ''refused'', 1, 4, 11, 13)', 'resolved(THERE, ''plant'', ''theirs'', 3)', 'rowbranch.merge_from(THERE)', 'rows_here()', 'on below', 'rows_here()', 'rowbranch.merge_from(''b'')');
\echo with the rows as they were shown
SELECT in_both_ways('rowbranch.resolve(THERE, ''plant'', ''{"id": 1}'', ''refused'', ''{"id": 1, "height": 1, "note": "made", "seen": 0}'', ''{"id": 1, "height": 11, "note": "made", "seen": 0}'')', 'count(*) FROM rowbranch.decided_from(THERE)',
                    'rowbranch.resolve(THERE, ''plant'', ''{"id": 1}'', ''refused'', ''{"id": 1, "height": 1, "note": "made", "seen": 0}'', ''{"id": 1, "height": 10, "note": "made", "seen": 0}'')', 'count(*) FROM rowbranch.decided_from(THERE)');

\echo == a refused row that the other side changes again is asked about
CREATE FUNCTION changed(change text) RETURNS text LANGUAGE plpgsql AS $$ BEGIN EXECUTE change; RETURN change; END $$;
CREATE FUNCTION after_a_second_change(VARIADIC calls text[]) RETURNS SETOF text LANGUAGE sql AS $$
    SELECT told FROM both_ways() CROSS JOIN LATERAL after_the_changes(giver, taker, VARIADIC ARRAY['resolved(THERE, ''plant'', ''refused'', 1, 2, 4, 5, 11, 12)', 'on ' || giver,
        'changed(''UPDATE plant SET note = ''''again'''' WHERE id IN (2, 11)'')', 'changed(''INSERT INTO plant VALUES (4, 4, ''''again'''', 0), (5, 5, ''''made'''', 0)'')', 'changed(''UPDATE plant SET seen = 1 WHERE id = 1'')',
        'changed(''DELETE FROM plant WHERE id = 12'')', 'on ' || taker] || calls) AS told
$$;
SELECT after_a_second_change('resolved(THERE, ''plant'', ''theirs'', 3)', 'shown(THERE)', 'rowbranch.merge_from(THERE)');
SELECT after_a_second_change('rowbranch.resolve(THERE, ''mine'')', 'shown(THERE)', 'rowbranch.merge_from(THERE)');
SELECT after_a_second_change('rowbranch.resolve(THERE, ''theirs'')', 'shown(THERE)', 'rows_here()', 'rowbranch.merge_from(THERE)');
\echo one that the other side set back is not refused
SELECT rows_after('on b', 'changed(''UPDATE plant SET note = ''''there'''' WHERE id = 1'')', 'changed(''UPDATE plant SET note = ''''made'''' WHERE id = 1'')', 'on main', 'changed(''UPDATE plant SET note = ''''here'''' WHERE id = 1'')', 'resolved(''b'', ''plant'', ''refused'', 1)');
\echo conflicts() lists them for the branch that was refused
SELECT rows_after('on b', 'changed(''UPDATE plant SET height = 0 WHERE id IN (1, 2)'')', 'on main', 'resolved(''b'', ''plant'', ''refused'', 1, 2)', 'on b', 'changed(''UPDATE plant SET height = -1 WHERE id = 2'')', 'on main', 'pk FROM rowbranch.conflicts(''b'')', 'rowbranch.merge(''b'')');
\echo a refused row that is in conflict later is kept whole
SELECT rows_after('on b', 'changed(''UPDATE plant SET height = 0 WHERE id = 1'')', 'on main', 'resolved(''b'', ''plant'', ''refused'', 1)', 'changed(''UPDATE plant SET note = ''''here'''' WHERE id = 1'')', 'shown(''b'')',
                  'on b', 'changed(''UPDATE plant SET note = ''''there'''' WHERE id = 1'')', 'on main', 'shown(''b'')', 'resolved(''b'', ''plant'', ''mine'', 1)', 'shown(''b'')', 'rowbranch.merge(''b'')');
SELECT rows_after('on b', 'changed(''UPDATE plant SET height = 0 WHERE id = 1'')', 'on main', 'resolved(''b'', ''plant'', ''refused'', 1)', 'changed(''DELETE FROM plant WHERE id = 1'')', 'shown(''b'')', 'rowbranch.merge(''b'')');

\echo == a merge the other way leaves the refusal
SELECT rows_after('on b', 'changed(''UPDATE plant SET height = 0 WHERE id = 1'')', 'on main', 'resolved(''b'', ''plant'', ''refused'', 1)', 'changed(''UPDATE plant SET height = 0 WHERE id = 5'')', 'on b', 'rowbranch.merge_from(''main'')', 'on main', 'shown(''b'')', 'rowbranch.merge(''b'')');
SELECT rows_after('changed(''UPDATE plant SET height = 0 WHERE id = 1'')', 'on b', 'resolved(''main'', ''plant'', ''refused'', 1)', 'changed(''UPDATE plant SET height = 0 WHERE id = 5'')', 'on main', 'rowbranch.merge_from(''b'')', 'on b', 'shown(''main'')', 'rowbranch.merge_from(''main'')');

\echo == a merge_from leaves the refusal
SELECT told FROM both_ways() CROSS JOIN LATERAL after_the_changes(giver, taker, 'resolved(THERE, ''plant'', ''refused'', 1, 2, 3, 4, 5, 11, 12)', 'rowbranch.merge_from(THERE)', 'shown(THERE)', 'rowbranch.merge_from(THERE)',
    'on ' || giver, 'changed(''UPDATE plant SET note = ''''again'''' WHERE id IN (1, 3, 11)'')', 'changed(''UPDATE plant SET seen = 1 WHERE id = 2'')', 'changed(''INSERT INTO plant VALUES (4, 4, ''''again'''', 0)'')',
    'on ' || taker, 'shown(THERE)', 'rowbranch.merge_from(THERE)', 'rowbranch.resolve(THERE, ''theirs'')', 'rowbranch.merge_from(THERE)', 'concat_ws('' '', taker, giver, pk ->> ''id'', is_refused) FROM rowbranch.decisions ORDER BY pk') AS told;
\echo also where the refused side took the rows over
SELECT told FROM after_the_changes('b', 'main', 'resolved(THERE, ''plant'', ''refused'', 1, 3, 11)', 'rowbranch.merge_from(THERE)', 'on b', 'rowbranch.merge_from(''main'')', 'rows_here()', 'changed(''UPDATE plant SET note = ''''again'''' WHERE id IN (1, 2, 3)'')', 'on main', 'shown(THERE)', 'rowbranch.merge(THERE)') AS told;
\echo and where the key got another type
BEGIN;
CREATE TABLE pot (id real PRIMARY KEY, note text, seen integer);
INSERT INTO pot VALUES (0.1, 'made'), (0.2, 'made');
SELECT rowbranch.enable('pot');
SELECT rowbranch.create_branch('c');
SET LOCAL rowbranch.branch = 'c';
UPDATE pot SET note = 'there';
SET LOCAL rowbranch.branch = 'main';
SELECT rowbranch.resolve('c', 'pot', '{"id": 0.1}', 'refused');
SELECT rowbranch.merge_from('c');
ALTER TABLE pot ALTER id TYPE double precision;
SELECT shown('c');
SET LOCAL rowbranch.branch = 'c';
UPDATE pot SET seen = 1;
SET LOCAL rowbranch.branch = 'main';
SELECT shown('c');
SELECT rowbranch.resolve('c', 'mine');
SELECT rowbranch.merge_from('c');
TABLE pot ORDER BY id;
ROLLBACK;

\echo == a merge compares no refusal with all the others
BEGIN;
CREATE FUNCTION most_rows_of_a_step(statement text) RETURNS bigint LANGUAGE c AS 'rowbranch_test', 'most_rows_of_a_step';
INSERT INTO plant SELECT n, n, 'made' FROM generate_series(101, 500) AS n;
SELECT rowbranch.create_branch('c');
SET LOCAL rowbranch.branch = 'c';
UPDATE plant SET height = 0 WHERE id > 100;
SET LOCAL rowbranch.branch = 'main';
SELECT resolved('c', 'plant', 'refused', VARIADIC ARRAY(SELECT generate_series(101, 500)));
SELECT most_rows_of_a_step('SELECT rowbranch.merge_from(''c'')') <= 40000 AS no_step_compares_each_with_all;
ROLLBACK;

\echo and a list compares none with all the rows in conflict, when the planner would
BEGIN;
CREATE FUNCTION most_rows_of_a_step(statement text) RETURNS bigint LANGUAGE c AS 'rowbranch_test', 'most_rows_of_a_step';
INSERT INTO plant SELECT n, n, 'made' FROM generate_series(101, 500) AS n;
SELECT rowbranch.create_branch('c');
SET LOCAL rowbranch.branch = 'c';
UPDATE plant SET height = 0 WHERE id > 100;
SET LOCAL rowbranch.branch = 'main';
UPDATE plant SET height = 1 WHERE id > 100;
SELECT resolved('c', 'plant', 'refused', VARIADIC ARRAY(SELECT generate_series(101, 500)));
SET LOCAL enable_hashjoin = off;
SET LOCAL enable_mergejoin = off;
SELECT most_rows_of_a_step('SELECT count(*) FROM rowbranch.conflicts_from(''c'')') <= 60000 AS no_step_compares_each_with_all;
ROLLBACK;

\echo == a changed table keeps refusals and still asks about the rows changed again
BEGIN;
SET LOCAL rowbranch.branch = 'b';
UPDATE plant SET height = 0 WHERE id IN (1, 2);
DELETE FROM plant WHERE id IN (3, 4);
SET LOCAL rowbranch.branch = 'main';
SELECT resolved('b', 'plant', 'refused', 1, 2, 3, 4);
UPDATE plant SET height = 0 WHERE id IN (5, 6);
SET LOCAL rowbranch.branch = 'b';
SELECT resolved('main', 'plant', 'refused', 5, 6);
UPDATE plant SET note = 'again' WHERE id = 2;
INSERT INTO plant VALUES (4, 4, 'again');
SET LOCAL rowbranch.branch = 'main';
UPDATE plant SET note = 'again' WHERE id = 6;
ALTER TABLE plant RENAME id TO "%s";
SELECT shown('b');
ALTER TABLE plant DROP COLUMN seen;
ALTER TABLE plant ALTER "%s" TYPE bigint, ALTER height TYPE numeric USING height + 0.5;
SELECT shown('b');
SET LOCAL rowbranch.branch = 'b';
SELECT shown('main');
SET LOCAL rowbranch.branch = 'main';
CREATE FUNCTION write_beside() RETURNS event_trigger LANGUAGE plpgsql AS $$ BEGIN UPDATE nursery.plant SET note = 'beside' WHERE "%s" = 9; END $$;
CREATE EVENT TRIGGER regress_rb_beside ON ddl_command_end WHEN TAG IN ('ALTER TABLE') EXECUTE FUNCTION write_beside();
ALTER TABLE plant ALTER height TYPE integer;
DROP EVENT TRIGGER regress_rb_beside;
SELECT shown('b');
CREATE TABLE pot (id real PRIMARY KEY, note text);
INSERT INTO pot VALUES (0.1, 'made'), (0.2, 'made');
SELECT rowbranch.enable('pot');
SELECT rowbranch.create_branch('c');
UPDATE pot SET note = 'there';
SET LOCAL rowbranch.branch = 'c';
SELECT rowbranch.resolve('main', 'pot', format('{"id": %s}', id)::jsonb, 'refused') FROM unnest('{0.1,0.2}'::numeric[]) AS id;
SET LOCAL rowbranch.branch = 'main';
UPDATE pot SET note = 'again' WHERE id = 0.2::real;
ALTER TABLE pot ALTER id TYPE double precision;
SET LOCAL rowbranch.branch = 'c';
SELECT shown('main');
ROLLBACK;

\echo a row that the other side had set back when the table changed
BEGIN;
SET LOCAL rowbranch.branch = 'b';
UPDATE plant SET height = 0 WHERE id = 1;
DELETE FROM plant WHERE id = 3;
SET LOCAL rowbranch.branch = 'main';
SELECT resolved('b', 'plant', 'refused', 1, 3);
SET LOCAL rowbranch.branch = 'b';
UPDATE plant SET height = 1 WHERE id = 1;
INSERT INTO plant VALUES (3, 3, 'made');
SET LOCAL rowbranch.branch = 'main';
ALTER TABLE plant ALTER height TYPE bigint;
SELECT shown('b');
SET LOCAL rowbranch.branch = 'b';
UPDATE plant SET height = -1 WHERE id IN (1, 3);
SET LOCAL rowbranch.branch = 'main';
SELECT shown('b');
ROLLBACK;

\echo == foreign keys
CREATE TABLE bed (id integer PRIMARY KEY, number integer UNIQUE, note text);
CREATE TABLE label (id integer PRIMARY KEY, number integer REFERENCES bed (number) ON UPDATE CASCADE ON DELETE CASCADE, note text);
INSERT INTO bed SELECT n, n, 'made' FROM generate_series(1, 4) AS n;
INSERT INTO label SELECT n, n, 'made' FROM generate_series(1, 4) AS n;
SELECT count(rowbranch.enable(name)) FROM unnest('{bed,label}'::regclass[]) AS name;
CREATE OR REPLACE PROCEDURE plant_changes(giver text, taker text) LANGUAGE plpgsql AS $$
BEGIN
    PERFORM set_config('rowbranch.branch', giver, true);
    INSERT INTO bed VALUES (7, 7, 'there');
    INSERT INTO label VALUES (7, 7, 'there');
    UPDATE bed SET number = 20, note = 'there' WHERE id = 2;
    DELETE FROM label WHERE id = 4;
    UPDATE bed SET number = 40 WHERE id = 4;
    DELETE FROM bed WHERE id = 1;
    PERFORM set_config('rowbranch.branch', taker, true);
END
$$;
CREATE OR REPLACE FUNCTION rows_here() RETURNS text LANGUAGE sql AS $$
    SELECT concat('beds ', (SELECT string_agg(concat_ws(' ', id, number, note), ', ' ORDER BY id) FROM bed), '; labels ', (SELECT string_agg(concat_ws(' ', id, number, note), ', ' ORDER BY id) FROM label))
$$;
\echo a row that references a refused one
SELECT in_both_ways('resolved(THERE, ''bed'', ''refused'', 7)', 'rowbranch.merge_from(THERE)', 'resolved(THERE, ''label'', ''refused'', 7)', 'rowbranch.merge_from(THERE)');
\echo a refused row that references one the merge deletes
SELECT in_both_ways('resolved(THERE, ''label'', ''refused'', 1)', 'rowbranch.merge_from(THERE)', 'resolved(THERE, ''bed'', ''refused'', 1)', 'rowbranch.merge_from(THERE)');
\echo a refused row that the key would change with the one it references
SELECT in_both_ways('resolved(THERE, ''label'', ''refused'', 2)', 'rowbranch.merge_from(THERE)', 'resolved(THERE, ''bed'', ''refused'', 2)', 'rowbranch.merge_from(THERE)');
SELECT in_both_ways('resolved(THERE, ''label'', ''refused'', 4)', 'rowbranch.merge_from(THERE)', 'resolved(THERE, ''bed'', ''refused'', 4)', 'rowbranch.merge_from(THERE)');
SELECT in_both_ways('resolved(THERE, ''label'', ''refused'', 2)', 'changed(''UPDATE bed SET number = 200 WHERE id = 2'')', 'resolved(THERE, ''bed'', ''theirs'', 2)', 'changed(''UPDATE label SET number = 3 WHERE id = 2'')', 'resolved(THERE, ''bed'', ''theirs'', 2)');
\echo a refused row of which another decision keeps the reference
BEGIN;
ALTER TABLE label DROP CONSTRAINT label_number_fkey, ADD FOREIGN KEY (number) REFERENCES bed (number) ON DELETE SET NULL;
CREATE OR REPLACE PROCEDURE plant_changes(giver text, taker text) LANGUAGE plpgsql AS $$
BEGIN
    PERFORM set_config('rowbranch.branch', giver, true);
    DELETE FROM bed WHERE id = 1;
    UPDATE label SET note = 'there' WHERE id = 1;
    PERFORM set_config('rowbranch.branch', taker, true);
END
$$;
SELECT in_both_ways('resolved(THERE, ''label'', ''refused'', 1)', 'changed(''UPDATE bed SET note = ''''here'''' WHERE id = 1'')', 'resolved(THERE, ''bed'', ''mine'', 1)', 'rowbranch.merge_from(THERE)');
ROLLBACK;
\echo the rows that a refused deletion took along are in no conflict
BEGIN;
CREATE TABLE sprout (id integer PRIMARY KEY, label integer REFERENCES label ON DELETE CASCADE);
INSERT INTO sprout VALUES (3, 3);
SELECT rowbranch.enable('sprout');
CREATE OR REPLACE PROCEDURE plant_changes(giver text, taker text) LANGUAGE plpgsql AS $$
BEGIN
    PERFORM set_config('rowbranch.branch', giver, true);
    DELETE FROM label WHERE id = 3;
    PERFORM set_config('rowbranch.branch', taker, true);
END
$$;
SELECT in_both_ways('resolved(THERE, ''label'', ''refused'', 3)', 'shown(THERE)', 'rowbranch.merge_from(THERE)', 'count(*) FROM sprout');
CREATE TABLE twig (id integer PRIMARY KEY, label integer REFERENCES label ON DELETE CASCADE, note text);
CREATE TABLE leaf (id integer PRIMARY KEY, twig integer REFERENCES twig ON DELETE CASCADE);
INSERT INTO twig VALUES (1, 3), (2, 3);
INSERT INTO leaf VALUES (1, 1);
SELECT rowbranch.enable('twig'), rowbranch.enable('leaf');
CREATE OR REPLACE PROCEDURE plant_changes(giver text, taker text) LANGUAGE plpgsql AS $$
BEGIN
    PERFORM set_config('rowbranch.branch', giver, true);
    DELETE FROM twig;
    PERFORM set_config('rowbranch.branch', taker, true);
END
$$;
SELECT in_both_ways('resolved(THERE, ''twig'', ''refused'', 1)', 'changed(''UPDATE twig SET note = ''''here'''' WHERE id = 2'')', 'resolved(THERE, ''twig'', ''mine'', 2)', 'shown(THERE)', 'rowbranch.merge_from(THERE)', 'count(*) FROM leaf');
ROLLBACK;

\echo == a role that sees some of the rows and writes some of the tables
CREATE ROLE regress_rb_gardener;
GRANT USAGE ON SCHEMA nursery, rowbranch TO regress_rb_gardener;
GRANT SELECT, INSERT, UPDATE, DELETE ON plant TO regress_rb_gardener;
GRANT SELECT ON bed TO regress_rb_gardener;
SELECT rows_after('changed(''SET LOCAL ROLE regress_rb_gardener'')', 'count(*) FROM rowbranch.decided_from(''b'')');
GRANT EXECUTE ON FUNCTION rowbranch.conflicts_from(text), rowbranch.decided_from(text), rowbranch.merge_from(text), rowbranch.resolve(text, regclass, jsonb, text), rowbranch.resolve(text, text) TO regress_rb_gardener;
CREATE POLICY seen ON plant USING (id < 5);
ALTER TABLE plant ENABLE ROW LEVEL SECURITY;
CREATE OR REPLACE PROCEDURE plant_changes(giver text, taker text) LANGUAGE plpgsql AS $$
BEGIN
    PERFORM set_config('rowbranch.branch', giver, true);
    UPDATE plant SET note = 'there' WHERE id IN (1, 2, 8);
    UPDATE bed SET note = 'there' WHERE id = 1;
    PERFORM set_config('rowbranch.branch', taker, true);
END
$$;
CREATE OR REPLACE FUNCTION rows_here() RETURNS text LANGUAGE sql AS $$
    SELECT string_agg(concat_ws(' ', id, height, note), ', ' ORDER BY id) FROM plant
$$;
SELECT in_both_ways('changed(''SET LOCAL ROLE regress_rb_gardener'')', 'resolved(THERE, ''plant'', ''refused'', 1)', 'resolved(THERE, ''plant'', ''refused'', 8)', 'resolved(THERE, ''bed'', ''refused'', 1)', 'shown(THERE)', 'resolved(THERE, ''plant'', ''undecided'', 1)', 'shown(THERE)');
\echo refused by another role, where the role does not see it
SELECT in_both_ways('resolved(THERE, ''plant'', ''refused'', 1, 8)', 'resolved(THERE, ''bed'', ''refused'', 1)', 'changed(''SET LOCAL ROLE regress_rb_gardener'')', 'shown(THERE)', 'rowbranch.resolve(THERE, ''mine'')', 'resolved(THERE, ''plant'', ''undecided'', 8)', 'rowbranch.merge_from(THERE)',
                    'changed(''RESET ROLE'')', 'rowbranch.merge_from(THERE)');
\echo and changed again
SELECT told FROM both_ways() CROSS JOIN LATERAL after_the_changes(giver, taker, 'resolved(THERE, ''plant'', ''refused'', 8)', 'on ' || giver, 'changed(''UPDATE plant SET seen = 1 WHERE id = 8'')',
    'on ' || taker, 'changed(''SET LOCAL ROLE regress_rb_gardener'')', 'shown(THERE)', 'rowbranch.merge_from(THERE)') AS told;
DROP OWNED BY regress_rb_gardener;
DROP ROLE regress_rb_gardener;

\echo == what is left when the merge is done
SELECT rowbranch.drop_branch('b'), count(*) FROM rowbranch.decisions;
RESET search_path;
SET client_min_messages = warning;
DROP SCHEMA nursery CASCADE;
