\set VERBOSITY terse
SET client_min_messages = warning;
CREATE EXTENSION IF NOT EXISTS pg_rowbranch;
RESET client_min_messages;
CREATE TABLE guest (id integer PRIMARY KEY, bed integer, age integer, code integer, tag text, note text);
CREATE FUNCTION times_read(tbl regclass, statement text) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE
    read_before bigint := pg_stat_get_xact_numscans(tbl);
BEGIN
    EXECUTE statement;
    RETURN pg_stat_get_xact_numscans(tbl) - read_before;
END
$$;
CREATE FUNCTION answer_to(tbl regclass, statement text, OUT answer text, OUT times_main_was_read bigint) LANGUAGE plpgsql AS $$
DECLARE
    read_before bigint := pg_stat_get_xact_numscans(tbl);
BEGIN
    BEGIN
        EXECUTE statement;
        answer := 'made';
    EXCEPTION WHEN unique_violation THEN
        GET STACKED DIAGNOSTICS answer = PG_EXCEPTION_DETAIL;
    END;
    times_main_was_read := pg_stat_get_xact_numscans(tbl) - read_before;
END
$$;
CREATE FUNCTION suits(age integer) RETURNS boolean LANGUAGE plpgsql IMMUTABLE AS 'BEGIN RETURN true; END';
CREATE OPERATOR ?? (FUNCTION = suits, RIGHTARG = integer);
CREATE DOMAIN aged AS integer CHECK (suits(VALUE));
INSERT INTO guest SELECT n, n, n, n, n, nullif(n, 50) FROM generate_series(1, 6000) AS n;
UPDATE guest SET code = 20 WHERE id = 21;
UPDATE guest SET code = 22 WHERE id = 23;
SELECT rowbranch.enable('guest');
SELECT rowbranch.create_branch('early');
UPDATE guest SET code = -code WHERE id = 22;
SELECT rowbranch.create_branch('late');
UPDATE guest SET code = -code WHERE id = 20;
UPDATE guest SET code = 23 WHERE id = 23;
UPDATE guest SET bed = 1, note = 'of main' WHERE id = 9;
UPDATE guest SET bed = 9 WHERE id = 1;
SELECT rowbranch.create_branch('newest');
SET rowbranch.branch = 'early';
UPDATE guest SET tag = 10 WHERE id = 3;
UPDATE guest SET note = 'of the branch' WHERE id IN (4, 5, 6);
UPDATE guest SET code = 21 WHERE id = 21;
SELECT rowbranch.create_branch('under', 'early');
UPDATE guest SET tag = 3 WHERE id = 3;
SET rowbranch.branch = 'late';
UPDATE guest SET note = 'of the branch' WHERE id = 8;
SET rowbranch.branch = 'newest';
UPDATE guest SET note = 'of the branch' WHERE id BETWEEN 101 AND 120;
RESET rowbranch.branch;
UPDATE guest SET note = 'of main alone' WHERE id = 7;
VACUUM ANALYZE guest;
SET enable_indexonlyscan = off;

SELECT times_read('guest', 'CREATE UNIQUE INDEX guest_bed ON guest (bed)') AS for_a_unique_index,
       times_read('guest', 'CREATE UNIQUE INDEX guest_grown ON guest (age) WHERE age > 17') AS for_a_partial_one,
       times_read('guest', 'CREATE UNIQUE INDEX guest_age ON guest (abs(age))') AS for_one_on_an_expression,
       times_read('guest', 'ALTER TABLE guest ADD CONSTRAINT aged CHECK (age > 0)') AS for_a_check,
       times_read('guest', 'ALTER TABLE guest ALTER COLUMN bed SET NOT NULL') AS for_not_null;
ALTER TABLE guest ADD CONSTRAINT coded CHECK (code <> 0) NOT VALID, ADD CONSTRAINT code_given NOT NULL code NOT VALID;
SELECT times_read('guest', 'ALTER TABLE guest VALIDATE CONSTRAINT coded') AS to_validate_a_check,
       times_read('guest', 'ALTER TABLE guest VALIDATE CONSTRAINT code_given') AS to_validate_a_not_null;
SELECT times_read('guest', 'CREATE UNIQUE INDEX guest_suited ON guest (age) WHERE suits(age)') AS of_a_function,
       times_read('guest', 'CREATE UNIQUE INDEX guest_matched ON guest (age) WHERE ?? age') AS of_an_operator,
       times_read('guest', 'CREATE UNIQUE INDEX guest_converted ON guest ((age::aged::integer))') AS of_a_domain,
       times_read('guest', 'CREATE UNIQUE INDEX guest_absolute ON guest (abs(age)) WHERE age > 0') AS of_an_expression_and_a_condition;
DROP INDEX guest_bed;
SET enable_indexscan = off;
SET enable_bitmapscan = off;
SET enable_nestloop = off;
SELECT times_read('guest', 'CREATE UNIQUE INDEX guest_bed ON guest (bed)') AS whatever_the_session_set,
       times_read('guest', 'ALTER TABLE guest ADD CONSTRAINT aged_too CHECK (age > 0)') AS for_a_check;
RESET enable_indexscan;
RESET enable_bitmapscan;
RESET enable_nestloop;
BEGIN;
SELECT pg_current_xact_id() IS NOT NULL AS runs_on;
PREPARE TRANSACTION 'older_than_the_update';
UPDATE guest SET note = 'again' WHERE id = 6000;
UPDATE guest SET note = 'and again' WHERE id = 6000;
SELECT times_read('guest', 'CREATE UNIQUE INDEX guest_bed_again ON guest (bed, id)') AS for_an_index_not_yet_used;
SELECT indcheckxmin FROM pg_index WHERE indexrelid = 'guest_bed_again'::regclass;
SELECT answer, times_main_was_read AS before_the_index_is_used FROM answer_to('guest', 'CREATE UNIQUE INDEX guest_code ON guest (code)');
BEGIN;
SET LOCAL rowbranch.branch = 'early';
UPDATE guest SET code = 23 WHERE id = 23;
SET LOCAL rowbranch.branch = 'main';
SELECT answer, times_main_was_read AS before_the_index_is_used FROM answer_to('guest', 'CREATE UNIQUE INDEX guest_code ON guest (code)');
SET LOCAL rowbranch.branch = 'late';
UPDATE guest SET code = 21 WHERE id = 21;
SET LOCAL rowbranch.branch = 'under';
UPDATE guest SET code = 23 WHERE id = 23;
SET LOCAL rowbranch.branch = 'main';
SELECT answer, times_main_was_read AS before_the_index_is_used FROM answer_to('guest', 'CREATE UNIQUE INDEX guest_code ON guest (code)');
ROLLBACK;
COMMIT PREPARED 'older_than_the_update';

\set VERBOSITY default
\set SHOW_CONTEXT never
CREATE UNIQUE INDEX guest_code ON guest (code);
SET rowbranch.branch = 'early';
UPDATE guest SET code = 23 WHERE id = 23;
RESET rowbranch.branch;
CREATE UNIQUE INDEX guest_code ON guest (code);
SET rowbranch.branch = 'late';
UPDATE guest SET code = 21 WHERE id = 21;
RESET rowbranch.branch;
CREATE UNIQUE INDEX guest_code ON guest (code);
SET rowbranch.branch = 'under';
UPDATE guest SET code = 23 WHERE id = 23;
RESET rowbranch.branch;
SELECT answer, times_main_was_read AS once_the_index_is_used FROM answer_to('guest', 'CREATE UNIQUE INDEX guest_code ON guest (code)');
CREATE UNIQUE INDEX guest_tag ON guest (tag);
SET rowbranch.branch = 'under';
DELETE FROM guest WHERE id = 10;
RESET rowbranch.branch;
SET rowbranch.branch = 'late';
UPDATE guest SET tag = 11 WHERE id = 8;
RESET rowbranch.branch;
CREATE UNIQUE INDEX guest_tag ON guest (tag);
SET rowbranch.branch = 'late';
UPDATE guest SET tag = 8 WHERE id = 8;
RESET rowbranch.branch;
CREATE UNIQUE INDEX guest_tag ON guest (tag);
SET rowbranch.branch = 'under';
UPDATE guest SET note = NULL WHERE id = 2;
RESET rowbranch.branch;
CREATE UNIQUE INDEX guest_note ON guest (note) NULLS NOT DISTINCT WHERE id IN (2, 50);

ALTER TABLE guest ADD CONSTRAINT suited CHECK (suits(age));
UPDATE guest SET age = 7007 WHERE id = 7;
CREATE OR REPLACE FUNCTION suits(age integer) RETURNS boolean LANGUAGE plpgsql IMMUTABLE AS 'BEGIN IF age = 7007 THEN RAISE EXCEPTION ''asked about a row that main alone reads''; END IF; RETURN true; END';
ALTER TABLE guest RENAME CONSTRAINT suited TO suited_by_the_rows_of_the_branches;
UPDATE guest SET age = 7 WHERE id = 7;
CREATE OR REPLACE FUNCTION suits(age integer) RETURNS boolean LANGUAGE plpgsql IMMUTABLE AS 'BEGIN RETURN age <> 1000; END';
ALTER TABLE guest RENAME CONSTRAINT suited_by_the_rows_of_the_branches TO broken_in_every_branch;
CREATE OR REPLACE FUNCTION suits(age integer) RETURNS boolean LANGUAGE plpgsql IMMUTABLE AS 'BEGIN RETURN true; END';
SET rowbranch.branch = 'late';
UPDATE guest SET age = 9008 WHERE id = 8;
RESET rowbranch.branch;
CREATE OR REPLACE FUNCTION suits(age integer) RETURNS boolean LANGUAGE plpgsql IMMUTABLE AS 'BEGIN RETURN age <> 8; END';
ALTER TABLE guest RENAME CONSTRAINT suited_by_the_rows_of_the_branches TO broken_where_the_nearest_branch_wrote;
CREATE OR REPLACE FUNCTION suits(age integer) RETURNS boolean LANGUAGE plpgsql IMMUTABLE AS 'BEGIN RETURN true; END';
SET rowbranch.branch = 'early';
UPDATE guest SET age = 9004 WHERE id = 4;
RESET rowbranch.branch;
CREATE OR REPLACE FUNCTION suits(age integer) RETURNS boolean LANGUAGE plpgsql IMMUTABLE AS 'BEGIN IF age = 9008 THEN RAISE EXCEPTION ''asked about a row of a branch named later''; END IF; RETURN age <> 9004; END';
ALTER TABLE guest RENAME CONSTRAINT suited_by_the_rows_of_the_branches TO broken_in_the_first_branch_by_name;
CREATE OR REPLACE FUNCTION suits(age integer) RETURNS boolean LANGUAGE plpgsql IMMUTABLE AS 'BEGIN RETURN true; END';
SET rowbranch.branch = 'newest';
UPDATE guest SET age = 9110 WHERE id = 110;
RESET rowbranch.branch;
CREATE OR REPLACE FUNCTION suits(age integer) RETURNS boolean LANGUAGE plpgsql IMMUTABLE AS 'BEGIN RETURN age <> 9110; END';
ALTER TABLE guest RENAME CONSTRAINT suited_by_the_rows_of_the_branches TO broken_where_a_branch_wrote;
CREATE OR REPLACE FUNCTION suits(age integer) RETURNS boolean LANGUAGE plpgsql IMMUTABLE AS 'BEGIN RETURN true; END';
UPDATE guest SET age = 9007 WHERE id = 7;
SELECT rowbranch.create_branch('last');
SET rowbranch.branch = 'last';
UPDATE guest SET note = 'of the branch' WHERE id BETWEEN 201 AND 240;
RESET rowbranch.branch;
CREATE OR REPLACE FUNCTION suits(age integer) RETURNS boolean LANGUAGE plpgsql IMMUTABLE AS 'BEGIN RETURN age <> 9007; END';
ALTER TABLE guest RENAME CONSTRAINT suited_by_the_rows_of_the_branches TO broken_where_main_wrote_later;
CREATE OR REPLACE FUNCTION suits(age integer) RETURNS boolean LANGUAGE plpgsql IMMUTABLE AS 'BEGIN RETURN true; END';
SELECT rowbranch.drop_branch('last');
ALTER TABLE guest DROP CONSTRAINT suited_by_the_rows_of_the_branches;

SET rowbranch.branch = 'early';
UPDATE guest SET note = 'one of many' WHERE id > 5800;
RESET rowbranch.branch;
DROP INDEX guest_bed;
SELECT times_read('guest', 'CREATE UNIQUE INDEX guest_bed ON guest (bed)') AS for_an_index_beside_many_rows_of_a_branch,
       times_read('guest', 'ALTER TABLE guest ADD CONSTRAINT abed CHECK (bed > 0)') AS for_a_check;
UPDATE guest SET note = 'one of many' WHERE id > 5800;
DROP INDEX guest_bed;
SELECT times_read('guest', 'CREATE UNIQUE INDEX guest_bed ON guest (bed)') AS for_an_index_after_main_wrote_many_rows,
       times_read('guest', 'ALTER TABLE guest ADD CONSTRAINT abed_again CHECK (bed > 0)') AS for_a_check;
BEGIN;
UPDATE guest SET note = 'written while a branch was made' WHERE id BETWEEN 5001 AND 5200;
PREPARE TRANSACTION 'open_at_the_pin';
SELECT rowbranch.create_branch('made_meanwhile');
COMMIT PREPARED 'open_at_the_pin';
DROP INDEX guest_bed;
SELECT times_read('guest', 'CREATE UNIQUE INDEX guest_bed ON guest (bed)') AS for_an_index_beside_a_write_open_at_the_branch,
       times_read('guest', 'ALTER TABLE guest ADD CONSTRAINT abed_once_more CHECK (bed > 0)') AS for_a_check;
SELECT rowbranch.drop_branch('made_meanwhile');
BEGIN;
UPDATE guest SET note = 'written ahead of a branch' WHERE id BETWEEN 5001 AND 5200;
SELECT rowbranch.create_branch('made_after_its_own_write');
COMMIT;
DROP INDEX guest_bed;
SELECT times_read('guest', 'CREATE UNIQUE INDEX guest_bed ON guest (bed)') AS for_an_index_beside_a_write_of_the_same_transaction;
SELECT rowbranch.drop_branch('made_after_its_own_write');
CREATE TABLE cot (id integer PRIMARY KEY, bed integer);
INSERT INTO cot SELECT n, n FROM generate_series(1, 4000) AS n;
SELECT rowbranch.enable('cot');
UPDATE cot SET bed = -bed WHERE id = 1;
SELECT times_read('cot', 'CREATE UNIQUE INDEX cot_bed ON cot (bed)') AS for_a_small_table;
CREATE TABLE bunk (id integer PRIMARY KEY, bed integer);
INSERT INTO bunk SELECT n, n FROM generate_series(1, 20000) AS n;
SELECT rowbranch.enable('bunk');
SET rowbranch.branch = 'early';
UPDATE bunk SET bed = -bed WHERE id = 9;
RESET rowbranch.branch;
UPDATE bunk SET bed = -bed WHERE id <= 1500;
ANALYZE;
SET enable_nestloop = off;
SELECT times_read(history, 'CREATE UNIQUE INDEX bunk_bed ON bunk (bed)') < 500 AS the_history_is_not_read_for_each_row FROM rowbranch.enabled WHERE relid = 'bunk'::regclass;
RESET enable_nestloop;
CREATE TABLE berth (id integer NOT NULL, bed integer);
INSERT INTO berth SELECT n, n FROM generate_series(1, 6000) AS n;
CREATE INDEX berth_id ON berth (id);
BEGIN;
SELECT pg_current_xact_id() IS NOT NULL AS runs_on;
PREPARE TRANSACTION 'older_than_the_key';
UPDATE berth SET bed = 0 WHERE id = 6000;
UPDATE berth SET bed = 6000 WHERE id = 6000;
ALTER TABLE berth ADD PRIMARY KEY (id);
SELECT rowbranch.enable('berth');
UPDATE berth SET bed = -bed WHERE id <= 50;
SELECT times_read('berth', 'ALTER TABLE berth ADD CONSTRAINT made CHECK (id > 0)') AS beside_a_key_not_yet_used;
COMMIT PREPARED 'older_than_the_key';
CREATE TABLE stay (guest int4range, days int4range, bed integer, PRIMARY KEY (guest, days WITHOUT OVERLAPS));
INSERT INTO stay SELECT int4range(n, n + 1), int4range(n, n + 1), n FROM generate_series(1, 6000) AS n;
SELECT rowbranch.enable('stay');
UPDATE stay SET bed = -bed WHERE bed <= 5;
SELECT times_read('stay', 'ALTER TABLE stay ADD CONSTRAINT made CHECK (bed <> 0)') AS beside_a_key_without_overlaps;
CREATE TABLE key_card (guest integer);
INSERT INTO key_card VALUES (1);
ALTER TABLE key_card ADD CONSTRAINT of_a_guest FOREIGN KEY (guest) REFERENCES guest NOT VALID;
SELECT times_read('key_card', 'ALTER TABLE key_card VALIDATE CONSTRAINT of_a_guest') AS once_and_once_for_each_branch, (SELECT count(*) FROM rowbranch.branches()) AS branches;
SELECT rowbranch.drop_branch(name) FROM unnest(ARRAY['under', 'early', 'late']) AS name;
ALTER TABLE cot ADD CONSTRAINT made CHECK (id > 0);
SELECT rowbranch.drop_branch('newest');
DROP TABLE key_card, guest, cot, bunk, berth, stay;
DROP DOMAIN aged;
DROP OPERATOR ?? (NONE, integer);
DROP FUNCTION suits(integer), times_read(regclass, text), answer_to(regclass, text);
