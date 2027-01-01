\set VERBOSITY terse
\pset format unaligned
\pset tuples_only on
CREATE SCHEMA club;
SET search_path = club;
CREATE TABLE member (id integer PRIMARY KEY, town text, note text, guest_of integer REFERENCES member ON DELETE CASCADE);
CREATE TABLE fee (member integer REFERENCES member ON DELETE CASCADE, year integer, paid text, PRIMARY KEY (member, year));
INSERT INTO member SELECT n, 'town', 'old', CASE WHEN n IN (7, 8) THEN 6 END FROM generate_series(1, 9) AS n;
INSERT INTO fee SELECT n, y, 'old' FROM generate_series(1, 9, 2) AS n, generate_series(1, 2) AS y;
CREATE FUNCTION tell() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN NEW.note := 'told'; RETURN NEW; END $$;
CREATE TRIGGER tells BEFORE UPDATE ON member FOR EACH ROW WHEN (NEW.town = 'there') EXECUTE FUNCTION tell();
SELECT count(rowbranch.enable(name)) FROM unnest('{member,fee}'::regclass[]) AS name;
SELECT rowbranch.create_branch('b');
CREATE FUNCTION here() RETURNS text LANGUAGE sql AS $$
    SELECT concat((SELECT string_agg(concat_ws(' ', id, nullif(town, 'town'), nullif(note, 'old')), ', ' ORDER BY id) FROM member), '; fees ', (SELECT string_agg(concat_ws(' ', member, year, nullif(paid, 'old')), ', ' ORDER BY member, year) FROM fee))
$$;
CREATE FUNCTION decided(giver text) RETURNS text LANGUAGE sql AS $$
    SELECT concat('asks ', (SELECT string_agg(concat_ws(' ', tbl, pk), ', ' ORDER BY tbl::text, pk) FROM rowbranch.conflicts_from(giver)),
                  '; decided ', (SELECT string_agg(concat_ws(' ', decision, tbl, pk), ', ' ORDER BY tbl::text, pk) FROM rowbranch.decided_from(giver)))
$$;
CREATE FUNCTION members(VARIADIC ids integer[]) RETURNS jsonb[] LANGUAGE sql AS $$ SELECT array_agg(jsonb_build_object('id', id)) FROM unnest(ids) AS id $$;
CREATE FUNCTION steps(giver text, taker text, VARIADIC steps text[]) RETURNS SETOF text LANGUAGE plpgsql AS $$
DECLARE
    step text;
    answer text;
BEGIN
    BEGIN
        PERFORM set_config('rowbranch.branch', giver, true);
        UPDATE member SET town = 'there', note = 'there' WHERE id IN (1, 2);
        UPDATE member SET note = 'there' WHERE id = 3;
        DELETE FROM member WHERE id IN (4, 5, 6);
        INSERT INTO member VALUES (10, 'there', 'there');
        UPDATE fee SET paid = 'there' WHERE member IN (1, 3);
        PERFORM set_config('rowbranch.branch', taker, true);
        UPDATE member SET town = 'here' WHERE id IN (1, 2, 6);
        UPDATE fee SET paid = 'here' WHERE member = 1 AND year = 1;
        FOREACH step IN ARRAY steps LOOP
            BEGIN
                FOR answer IN EXECUTE 'SELECT ' || replace(regexp_replace(step, '^(mine|theirs|refused|undecided): (.*)$', 'concat(''\1 '', rowbranch.resolve_rows(THERE, ''member'', members(\2), ''\1''))'), 'THERE', quote_literal(giver)) LOOP
                    RETURN NEXT answer;
                END LOOP;
            EXCEPTION WHEN OTHERS THEN
                RETURN NEXT concat(SQLSTATE, ' ', SQLERRM);
            END;
        END LOOP;
        RAISE EXCEPTION USING ERRCODE = 'RB000';
    EXCEPTION WHEN SQLSTATE 'RB000' THEN
        NULL;
    END;
END
$$;
CREATE FUNCTION in_both_ways(VARIADIC steps text[]) RETURNS SETOF text LANGUAGE sql AS $$
    SELECT told FROM (VALUES ('b', 'main'), ('main', 'b')) AS sides(giver, taker)
     CROSS JOIN LATERAL (SELECT format('-- from %s', giver) UNION ALL SELECT steps(giver, taker, VARIADIC steps)) AS listed(told)
$$;

\echo == each word for many rows
SELECT in_both_ways('decided(THERE)', 'mine: 1, 2', 'undecided: 2', 'refused: 2, 3, 4, 10', 'decided(THERE)', 'undecided: 1, 3', 'theirs: 1, 6, 10', 'decided(THERE)', 'here()');
\echo as one call for each would have it
SELECT giver, word, CASE WHEN count(DISTINCT told) = 1 THEN 'the same: ' || min(told) ELSE string_agg(told, ' <> ') END
  FROM (VALUES ('b', 'main'), ('main', 'b')) AS sides(giver, taker)
 CROSS JOIN (VALUES ('mine', members(1, 2, 6)), ('theirs', members(1, 2, 6)), ('refused', members(1, 2, 3, 4, 5, 6, 10)), ('undecided', members(1, 2, 6))) AS said(word, pks)
 CROSS JOIN (VALUES ('SELECT FROM rowbranch.resolve_rows(THERE, ''member'', %L, %L)'), ('SELECT FROM unnest(%L::jsonb[]) AS pk, rowbranch.resolve(THERE, ''member'', pk, %L)')) AS calls(call)
 CROSS JOIN LATERAL (SELECT string_agg(told, ' ') FROM steps(giver, taker, 'mine: 1', 'refused: 2', format('count(*) > 0 FROM (' || call || ') AS calls', pks, word), 'decided(THERE)', 'here()', 'rowbranch.merge_from(THERE)', 'here()') AS told) AS ends(told)
 GROUP BY giver, word ORDER BY giver, word;

\echo == keys
SELECT in_both_ways('''twice '' || rowbranch.resolve_rows(THERE, ''member'', ''{"{\"id\": 1}","{\"id\": 1.0}","{\"id\": 2}"}'', ''mine'')', '''none '' || rowbranch.resolve_rows(THERE, ''member'', ''{}'', ''mine'')', '''null '' || rowbranch.resolve_rows(THERE, ''member'', NULL, ''mine'')');
\echo one that does not fit stops the call
SELECT told FROM unnest('{mine,theirs,refused,undecided}'::text[]) WITH ORDINALITY AS said(word, nth)
 CROSS JOIN LATERAL steps('b', 'main', VARIADIC (SELECT array_agg(format('rowbranch.resolve_rows(THERE, ''member'', ARRAY[''{"id": 1}'', %L]::jsonb[], %L)', pk, word) ORDER BY place)
                                                        FROM unnest(ARRAY['{"id": 77}', '{"id": "two"}', '{"id": [1]}', '{"id": "1"}', '{"id": 1, "town": "here"}', '2', NULL]) WITH ORDINALITY AS given(pk, place)) || 'decided(THERE)'::text) WITH ORDINALITY AS answers(told, place) ORDER BY nth, place;
SELECT in_both_ways('mine: 1', 'undecided: 1, 77', 'refused: 2, 3, 77', 'decided(THERE)', 'undecided: 1, 2', 'decided(THERE)');
SELECT steps('b', 'main', 'mine: 1', 'rowbranch.resolve_rows(THERE, ''member'', ARRAY[''{"id": "1"}''::jsonb], ''undecided'')', 'decided(THERE)');
SELECT steps('b', 'main', 'mine: 1, 3', 'rowbranch.resolve_rows(THERE, ''member'', members(1), ''reject'')', 'rowbranch.resolve_rows(''c'', ''member'', members(1), ''mine'')', 'rowbranch.resolve_rows(THERE, ''pg_class'', ''{}'', ''mine'')', 'decided(THERE)');

\echo many are taken back without a comparison of each with all
BEGIN;
CREATE FUNCTION most_rows_of_a_step(statement text) RETURNS bigint LANGUAGE c AS 'rowbranch_test', 'most_rows_of_a_step';
INSERT INTO member SELECT n, 'town', 'old' FROM generate_series(101, 500) AS n;
SELECT rowbranch.create_branch('c');
UPDATE member SET town = 'here' WHERE id > 100;
SET LOCAL rowbranch.branch = 'c';
UPDATE member SET town = 'there' WHERE id > 100;
SET LOCAL enable_hashjoin = off;
SET LOCAL enable_mergejoin = off;
SELECT rowbranch.resolve('main', 'mine');
SELECT most_rows_of_a_step(format('SELECT rowbranch.resolve_rows(''main'', ''member'', %L, ''undecided'')', ARRAY(SELECT jsonb_build_object('id', n) FROM generate_series(101, 500) AS n))) <= 60000 AS no_step_compares_each_with_all;
SELECT count(*) FROM rowbranch.decided_from('main');
ROLLBACK;

\echo == rows that reference each other
SELECT in_both_ways('theirs: 1, 2, 6, 7, 8', 'decided(THERE)', 'here()');
SELECT in_both_ways('theirs: 6', 'theirs: 7, 8', 'decided(THERE)', 'here()');
SELECT in_both_ways('mine: 6', 'decided(THERE)', 'mine: 7, 8', 'decided(THERE)', 'rowbranch.merge_from(THERE)', 'here()');
SELECT in_both_ways('refused: 7', 'theirs: 6', 'theirs: 6, 7, 8', 'decided(THERE)');
\echo one in conflict and one left deleted with the row it references
BEGIN;
SET LOCAL rowbranch.branch = 'b';
UPDATE member SET note = 'there' WHERE id IN (1, 2, 6);
SET LOCAL rowbranch.branch = 'main';
UPDATE member SET note = 'here' WHERE id IN (1, 2);
DELETE FROM member WHERE id = 6;
SELECT decided('b');
SELECT rowbranch.resolve_rows('b', 'member', members(6), 'mine');
SELECT decided('b');
SELECT rowbranch.resolve_rows('b', 'member', members(1, 2, 7, 8), 'mine'), decided('b');
SELECT rowbranch.resolve_rows('b', 'member', members(1, 2, 6, 7, 8), 'theirs'), decided('b'), here();
ROLLBACK;
\echo of two tables
SELECT in_both_ways('refused: 1, 2, 3, 4, 5, 6, 7, 8, 10', 'rowbranch.resolve_rows(THERE, ''fee'', (SELECT array_agg(jsonb_build_object(''member'', m, ''year'', y)) FROM unnest(''{1,3,5}''::integer[]) AS m, generate_series(1, 2) AS y), ''refused'')', 'decided(THERE)', 'rowbranch.merge_from(THERE)', 'here()');

\echo == every change refused in one call
SELECT in_both_ways('count(*) FROM rowbranch.diff(''b'') WHERE THERE = ''b''', 'mine: 1', 'rowbranch.resolve_rows(THERE, ''fee'', ''{"{\"member\": 1, \"year\": 1}"}'', ''mine'')', 'refused: 3', 'rowbranch.resolve(THERE, ''refused'')', 'decided(THERE)', 'rowbranch.resolve(THERE, ''refused'')', 'undecided: 3, 10', 'rowbranch.merge_from(THERE)', 'here()', 'rowbranch.resolve(THERE, ''refused'')');

\echo == a role that sees some of the rows and writes one of the tables
CREATE ROLE regress_rb_steward;
GRANT USAGE ON SCHEMA club, rowbranch TO regress_rb_steward;
GRANT SELECT, INSERT, UPDATE, DELETE ON member TO regress_rb_steward;
GRANT SELECT ON fee TO regress_rb_steward;
CREATE POLICY seen ON member USING (id < 4);
ALTER TABLE member ENABLE ROW LEVEL SECURITY;
SELECT in_both_ways('set_config(''role'', ''regress_rb_steward'', true)', 'refused: 1');
GRANT EXECUTE ON FUNCTION rowbranch.resolve_rows(text, regclass, jsonb[], text), rowbranch.resolve(text, text), rowbranch.conflicts_from(text), rowbranch.decided_from(text) TO regress_rb_steward;
SELECT in_both_ways('set_config(''role'', ''regress_rb_steward'', true)', 'refused: 1, 4', 'refused: 1, 3', 'undecided: 3', 'theirs: 1, 2', 'rowbranch.resolve_rows(THERE, ''fee'', ''{"{\"member\": 1, \"year\": 1}"}'', ''refused'')', 'rowbranch.resolve(THERE, ''refused'')', 'decided(THERE)');
GRANT UPDATE, DELETE ON fee TO regress_rb_steward;
SELECT in_both_ways('set_config(''role'', ''regress_rb_steward'', true)', 'rowbranch.resolve(THERE, ''refused'')', 'decided(THERE)');
\echo bound to another branch
SELECT rowbranch.create_branch('own');
SELECT rowbranch.bind_role('regress_rb_steward', 'own');
SELECT in_both_ways('set_config(''role'', ''regress_rb_steward'', true)', 'mine: 1');
SELECT rowbranch.unbind_role('regress_rb_steward'), rowbranch.drop_branch('own');
DROP OWNED BY regress_rb_steward;
DROP ROLE regress_rb_steward;

\echo == a key that is an array
CREATE TABLE seat (place integer[] PRIMARY KEY, is_held boolean);
INSERT INTO seat VALUES ('{1,2}', false);
SELECT rowbranch.enable('seat');
SET rowbranch.branch = 'b';
UPDATE seat SET is_held = true;
RESET rowbranch.branch;
SELECT rowbranch.resolve_rows('b', 'seat', '{"{\"place\": [3, 4]}"}', 'undecided');

SELECT rowbranch.drop_branch('b'), count(*) FROM rowbranch.decisions;
RESET search_path;
SET client_min_messages = warning;
DROP SCHEMA club CASCADE;
