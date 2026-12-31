\set VERBOSITY terse
\setenv PGDATABASE :DBNAME
SET TimeZone = 'UTC';
CREATE TABLE offer (
    id integer PRIMARY KEY,
    note text,
    price numeric,
    ratio float8,
    at timestamptz,
    every interval,
    raw bytea,
    during tstzrange,
    doc json,
    touched integer,
    twice integer GENERATED ALWAYS AS (touched * 2) STORED
);
INSERT INTO offer SELECT n, 'made', 1.0, 0.1, '2026-01-01 00:00+00', '1 day 2 hours', '\x01', '[2014-10-26 01:30+04,2014-10-27 00:00+03)', '{"a":  1}', 0 FROM generate_series(1, 20) AS n;
SELECT rowbranch.enable('offer');
SELECT rowbranch.set_merge_rule('offer', 'touched', 'mine');
SELECT rowbranch.create_branch('b');
CREATE TEMP TABLE listed (tbl regclass, pk jsonb, base_row jsonb, session_row jsonb, branch_row jsonb, columns text[]);
CREATE FUNCTION decided(wanted integer, keep text) RETURNS text LANGUAGE plpgsql AS $$
BEGIN
    PERFORM rowbranch.resolve('main', l.tbl, l.pk, keep, l.session_row, l.branch_row) FROM listed l WHERE l.pk = jsonb_build_object('id', wanted);
    RETURN 'decided';
EXCEPTION WHEN OTHERS THEN
    RETURN SQLSTATE;
END
$$;
CREATE FUNCTION decisions_kept() RETURNS bigint LANGUAGE sql AS 'SELECT count(*) FROM rowbranch.decisions';

\echo == two sessions: one decides with the rows it saw while another changes them
UPDATE offer SET note = 'main' WHERE id <= 2;
SET rowbranch.branch = 'b';
UPDATE offer SET note = 'b' WHERE id <= 2;
SELECT session_row AS mine, branch_row AS theirs FROM rowbranch.conflicts_from('main') WHERE pk = '{"id": 1}' \gset
\! psql -X -q -c "UPDATE offer SET note = 'main, written beside' WHERE id = 1"
\set VERBOSITY default
SELECT rowbranch.resolve('main', 'offer', '{"id": 1}', 'theirs', :'mine', :'theirs');
\set VERBOSITY terse
\echo :LAST_ERROR_SQLSTATE
SELECT note FROM offer WHERE id = 1;
SELECT session_row AS mine, branch_row AS theirs, branch_row ->> 'note' AS note FROM rowbranch.conflicts_from('main') WHERE pk = '{"id": 1}' \gset
\echo :note
SELECT rowbranch.resolve('main', 'offer', '{"id": 1}', 'theirs', :'mine', :'theirs');
SELECT note FROM offer WHERE id = 1;
INSERT INTO listed SELECT * FROM rowbranch.conflicts_from('main');
\! psql -X -q -c "SET rowbranch.branch = 'b'" -c "UPDATE offer SET note = 'b, written beside' WHERE id = 2"
SELECT decided(2, 'mine'), decisions_kept();
SELECT rowbranch.resolve('main', 'offer', '{"id": 2}', 'mine', branch_row => l.branch_row, session_row => c.session_row)
  FROM listed l JOIN rowbranch.conflicts_from('main') c USING (tbl, pk);
SELECT decisions_kept();
SELECT rowbranch.resolve('main', 'offer', '{"id": 2}', 'mine', '[1]', '[1]');

\echo == taking a decision back asks for the rows too
SELECT decided(2, 'undecided'), decisions_kept();
UPDATE listed SET session_row = jsonb_set(session_row, '{note}', '"b, written beside"');
SELECT decided(2, 'undecided'), decisions_kept();
SELECT decided(2, 'both');

\echo == a side without a row is NULL, and a row that is no longer in conflict is refused
RESET rowbranch.branch;
DELETE FROM offer WHERE id IN (3, 4);
UPDATE offer SET note = 'main' WHERE id IN (5, 6);
SET rowbranch.branch = 'b';
UPDATE offer SET note = 'b' WHERE id IN (3, 4, 5, 6);
TRUNCATE listed;
INSERT INTO listed SELECT * FROM rowbranch.conflicts_from('main');
RESET rowbranch.branch;
INSERT INTO offer (id, note) VALUES (4, 'main again');
DELETE FROM offer WHERE id = 5;
UPDATE offer SET note = 'made' WHERE id = 6;
SET rowbranch.branch = 'b';
SELECT pk, branch_row IS NULL AS was_deleted, decided((pk ->> 'id')::integer, 'mine') FROM listed WHERE pk ->> 'id' IN ('3', '4', '5', '6') ORDER BY pk;

\echo == the values count, not the settings they were listed under, nor a column that never clashes
RESET rowbranch.branch;
UPDATE offer SET note = 'main' WHERE id BETWEEN 7 AND 12;
SET rowbranch.branch = 'b';
UPDATE offer SET note = 'b' WHERE id BETWEEN 7 AND 12;
TRUNCATE listed;
SET DateStyle = 'German';
SET IntervalStyle = 'iso_8601';
SET bytea_output = 'escape';
INSERT INTO listed SELECT * FROM rowbranch.conflicts_from('main') WHERE pk <> '{"id": 12}';
SET extra_float_digits = 0;
INSERT INTO listed SELECT * FROM rowbranch.conflicts_from('main') WHERE pk = '{"id": 12}';
RESET IntervalStyle;
RESET bytea_output;
SET TimeZone = 'Europe/Moscow';
SET DateStyle = 'Postgres';
RESET rowbranch.branch;
UPDATE offer SET touched = 1 WHERE id = 7;
UPDATE offer SET price = 1.00 WHERE id = 8;
UPDATE offer SET during = '[2014-10-26 01:30+03,2014-10-27 00:00+03)' WHERE id = 9;
UPDATE offer SET price = NULL WHERE id = 10;
UPDATE offer SET ratio = 0.1::float8 + 2e-17::float8 WHERE id = 12;
SET rowbranch.branch = 'b';
SELECT pk, decided((pk ->> 'id')::integer, 'mine') FROM listed ORDER BY pk;
RESET DateStyle;
SET TimeZone = 'UTC';
SET extra_float_digits = 1;

\echo == a value is read as it was listed, not as this session would write it
UPDATE offer SET every = '-1 day -02:03:04', during = '[2026-01-02 00:00+00,2026-01-04 00:00+00)', note = 'b' WHERE id BETWEEN 15 AND 18;
RESET rowbranch.branch;
UPDATE offer SET note = 'main' WHERE id BETWEEN 15 AND 18;
SET rowbranch.branch = 'b';
TRUNCATE listed;
SET DateStyle = 'SQL, DMY';
SET IntervalStyle = 'sql_standard';
INSERT INTO listed SELECT * FROM rowbranch.conflicts_from('main') WHERE pk IN ('{"id": 15}', '{"id": 16}', '{"id": 17}', '{"id": 18}');
SELECT session_row -> 'every' AS every, session_row -> 'during' AS during FROM listed WHERE pk = '{"id": 15}';
UPDATE listed SET session_row = jsonb_set(session_row, '{during}', '"[02/01/2026 00:00:00 UTC,04/01/2026 00:00:00 UTC)"') WHERE pk = '{"id": 18}';
SET DateStyle = 'SQL, MDY';
RESET IntervalStyle;
UPDATE offer SET every = '-1 day +02:03:04' WHERE id = 16;
UPDATE offer SET during = '[2026-02-01 00:00+00,2026-04-01 00:00+00)' WHERE id IN (17, 18);
SELECT pk, decided((pk ->> 'id')::integer, 'mine') FROM listed ORDER BY pk;
RESET DateStyle;

\echo == a row with a column that was not shown
TRUNCATE listed;
INSERT INTO listed SELECT * FROM rowbranch.conflicts_from('main') WHERE columns = '{note}';
SELECT decided(8, 'mine');
RESET rowbranch.branch;
ALTER TABLE offer ADD COLUMN added integer;
SET rowbranch.branch = 'b';
SELECT decided(8, 'mine');

\echo == a row taken from the other side since it was listed is taken already, and nothing in it is new to the one who decides
RESET rowbranch.branch;
CREATE TABLE crate (id integer PRIMARY KEY, place text, note text);
CREATE TABLE jar (id integer PRIMARY KEY, crate integer REFERENCES crate ON DELETE CASCADE, note text);
CREATE TABLE lid (id integer PRIMARY KEY, crate integer REFERENCES crate ON DELETE SET NULL, note text);
INSERT INTO crate SELECT n, 'made' FROM generate_series(1, 6) AS n;
INSERT INTO jar VALUES (21, 1), (22, 1);
INSERT INTO lid VALUES (31, 1);
SELECT rowbranch.enable('crate'), rowbranch.enable('jar'), rowbranch.enable('lid');
DELETE FROM crate WHERE id = 1;
UPDATE crate SET place = 'main';
SET rowbranch.branch = 'b';
UPDATE crate SET place = 'b' WHERE id < 5;
UPDATE lid SET note = 'b';
DELETE FROM crate WHERE id > 4;
TRUNCATE listed;
INSERT INTO listed SELECT * FROM rowbranch.conflicts_from('main') WHERE tbl <> 'offer'::regclass;
SELECT tbl, pk, columns, rowbranch.resolve('main', tbl, pk, 'theirs', session_row, branch_row) FROM listed WHERE tbl <> 'crate'::regclass OR pk = '{"id": 1}' ORDER BY tbl::oid, pk;
SELECT (SELECT count(*) FROM jar) AS jars, crate, note FROM lid;
RESET rowbranch.branch;
UPDATE crate SET place = 'main again' WHERE id = 3;
SET rowbranch.branch = 'b';
UPDATE crate SET place = 'main' WHERE id = 2;
UPDATE crate SET place = 'main again' WHERE id = 3;
UPDATE crate SET place = 'main', note = 'b' WHERE id = 4;
INSERT INTO crate VALUES (5, 'main', NULL), (6, 'main', 'b');
SELECT pk, decided((pk ->> 'id')::integer, 'mine') AS mine, decided((pk ->> 'id')::integer, 'theirs') AS theirs FROM listed WHERE tbl = 'crate'::regclass AND pk <> '{"id": 1}' ORDER BY pk;

\echo == a role learns nothing about a row its policies hide
RESET rowbranch.branch;
UPDATE offer SET note = 'main' WHERE id IN (13, 14);
UPDATE offer SET price = 77 WHERE id IN (13, 14);
SET rowbranch.branch = 'b';
UPDATE offer SET note = 'b' WHERE id IN (13, 14);
TRUNCATE listed;
INSERT INTO listed SELECT * FROM rowbranch.conflicts_from('main') WHERE pk IN ('{"id": 13}', '{"id": 14}');
CREATE ROLE regress_rb_guesser;
GRANT USAGE ON SCHEMA rowbranch TO regress_rb_guesser;
GRANT EXECUTE ON FUNCTION rowbranch.resolve(text, regclass, jsonb, text, jsonb, jsonb) TO regress_rb_guesser;
GRANT SELECT (id, note, ratio, at, every, raw, during, doc, touched, twice, added), UPDATE ON offer TO regress_rb_guesser;
GRANT SELECT ON listed TO regress_rb_guesser;
ALTER TABLE offer ENABLE ROW LEVEL SECURITY;
CREATE POLICY changes_all ON offer FOR UPDATE TO regress_rb_guesser USING (true);
CREATE POLICY reads_some ON offer FOR SELECT TO regress_rb_guesser USING (id <> 14);
CREATE FUNCTION guessed(wanted integer, price_guessed integer) RETURNS text LANGUAGE plpgsql AS $$
BEGIN
    PERFORM rowbranch.resolve('main', l.tbl, l.pk, 'mine', l.session_row, jsonb_set(l.branch_row, '{price}', to_jsonb(price_guessed))) FROM listed l WHERE l.pk = jsonb_build_object('id', wanted);
    RETURN 'decided';
EXCEPTION WHEN OTHERS THEN
    RETURN SQLSTATE || ' ' || SQLERRM;
END
$$;
SET ROLE regress_rb_guesser;
SELECT guess, guessed(13, guess) FROM unnest(ARRAY[76, 77]) AS guess;
RESET ROLE;
GRANT SELECT ON offer TO regress_rb_guesser;
SET ROLE regress_rb_guesser;
SELECT id, guess, guessed(id, guess) FROM unnest(ARRAY[14, 13]) AS id, unnest(ARRAY[76, 77]) AS guess;
RESET ROLE;

RESET rowbranch.branch;
SELECT rowbranch.drop_branch('b');
DROP FUNCTION decided(integer, text), decisions_kept(), guessed(integer, integer);
DROP TABLE listed, offer, jar, lid, crate;
DROP OWNED BY regress_rb_guesser;
DROP ROLE regress_rb_guesser;

\echo == a virtual column that cannot be computed for a row is left out of that row, and the others are shown
CREATE TABLE bill (gone text, id integer PRIMARY KEY, amount integer, each integer GENERATED ALWAYS AS (amount / share) VIRTUAL, share integer, twice integer GENERATED ALWAYS AS (amount * 2) VIRTUAL);
ALTER TABLE bill DROP COLUMN gone;
INSERT INTO bill (id, amount, share) VALUES (1, 10, 0), (2, 20, 2), (3, 30, 3), (4, 40, 0);
SELECT rowbranch.enable('bill');
SELECT rowbranch.create_tag('billed');
SELECT rowbranch.create_branch('b');
SET rowbranch.branch = 'b';
UPDATE bill SET share = 5 WHERE id = 1;
UPDATE bill SET share = 0 WHERE id = 2;
DELETE FROM bill WHERE id = 3;
INSERT INTO bill (id, amount, share) VALUES (5, 50, 0);
RESET rowbranch.branch;
SELECT each FROM bill;
SELECT pk, op, old_row, new_row FROM rowbranch.diff('b') ORDER BY pk ->> 'id';
SELECT pk FROM rowbranch.diff('b') WHERE new_row ->> 'each' = '2';
UPDATE bill SET share = 4 WHERE id IN (1, 2);
SELECT pk, base_row, branch_row, parent_row FROM rowbranch.conflicts('b') ORDER BY pk ->> 'id';
SELECT pk, base_row, session_row, branch_row FROM rowbranch.conflicts_from('b') ORDER BY pk ->> 'id';
SELECT id, h.tag, h.row_seen FROM unnest(ARRAY[1, 3, 4]) AS id, rowbranch.history('bill', jsonb_build_object('id', id)) AS h;
CREATE ROLE regress_rb_reader;
GRANT USAGE ON SCHEMA rowbranch TO regress_rb_reader;
GRANT EXECUTE ON FUNCTION rowbranch.history(regclass, jsonb) TO regress_rb_reader;
GRANT SELECT (id, amount, share, each) ON bill TO regress_rb_reader;
SET ROLE regress_rb_reader;
SELECT row_seen FROM rowbranch.history('bill', '{"id": 1}');
RESET ROLE;
GRANT SELECT (twice) ON bill TO regress_rb_reader;
SET ROLE regress_rb_reader;
SELECT row_seen FROM rowbranch.history('bill', '{"id": 1}');
RESET ROLE;
DROP OWNED BY regress_rb_reader;
DROP ROLE regress_rb_reader;
SELECT rowbranch.resolve('b', tbl, pk, 'theirs', session_row, branch_row) FROM rowbranch.conflicts_from('b');
SELECT rowbranch.merge('b');
SELECT id, amount, share FROM bill ORDER BY id;
SELECT rowbranch.drop_tag('billed'), rowbranch.drop_branch('b');

\echo == so is one that a function written in SQL computes, and a timeout inside one ends the statement
CREATE TABLE stay (id integer PRIMARY KEY, begins timestamp, lasts interval, weight bigint, note text,
    in_2026 boolean GENERATED ALWAYS AS (((begins + interval '0' + interval '0' + interval '0' + interval '0' + interval '0' + interval '0'
        + interval '0' + interval '0' + interval '0' + interval '0' + interval '0'), lasts) OVERLAPS (timestamp '2026-01-01', interval '1 year')) VIRTUAL,
    is_heavy boolean GENERATED ALWAYS AS (factorial(weight) > 100) VIRTUAL);
INSERT INTO stay (id, begins, lasts, weight) VALUES (1, '2026-03-01', '1 day', 1), (2, '2026-03-01', '300000 years', 9), (3, '2026-03-01', '1 day', 32000);
SELECT rowbranch.enable('stay');
SELECT rowbranch.create_branch('b');
SET rowbranch.branch = 'b';
UPDATE stay SET note = 'b' WHERE id < 3;
SELECT rowbranch.create_branch('over_b', 'b');
SET rowbranch.branch = 'over_b';
UPDATE stay SET note = 'over b' WHERE id = 3;
RESET rowbranch.branch;
SELECT new_row FROM rowbranch.diff('b') ORDER BY pk ->> 'id';
SET statement_timeout = '100ms';
SELECT pk FROM rowbranch.diff('over_b');
RESET statement_timeout;

\echo == a call that is given rows of two tables computes the columns of each
SELECT rowbranch.row_as_listed(rows[nth]) FROM generate_series(1, 3) AS nth,
       (SELECT ARRAY[ROW(1, 10, NULL, 5, NULL)::bill, ROW(2, NULL, NULL, 3, NULL, NULL, NULL)::stay, ROW(3, 10, NULL, 0, NULL)::bill]::record[] AS rows OFFSET 0) AS given;
SELECT rowbranch.drop_branch('over_b'), rowbranch.drop_branch('b');

\echo == a call that is given a row again after an ALTER TABLE computes the column as it is now, and a collation in one is followed
CREATE TABLE fare (id integer, code text, label text GENERATED ALWAYS AS (upper(code COLLATE "C")) VIRTUAL, price integer GENERATED ALWAYS AS (id * 2) VIRTUAL);
INSERT INTO fare VALUES (1, 'child');
DO $$
DECLARE
    given record;
    listed jsonb;
BEGIN
    FOR nth IN 1..2 LOOP
        SELECT * INTO given FROM (SELECT f AS fare FROM fare f) read;
        listed := rowbranch.row_as_listed(given.fare);
        RAISE NOTICE '%', listed;
        EXECUTE 'ALTER TABLE fare ALTER COLUMN price SET EXPRESSION AS (id * 100)';
    END LOOP;
END
$$;
DROP TABLE bill, stay, fare;
RESET TimeZone;
RESET extra_float_digits;
\set VERBOSITY default
