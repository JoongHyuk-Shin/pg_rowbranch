\set VERBOSITY terse
\set SHOW_CONTEXT never
SELECT current_user AS boot, current_database() AS home \gset
CREATE DATABASE regress_rb_recording;
\c regress_rb_recording :boot
CREATE EXTENSION pg_rowbranch;
CREATE TABLE kept (id integer PRIMARY KEY, v text);
CREATE TABLE other (id integer PRIMARY KEY, v text);
CREATE TABLE plain (id integer PRIMARY KEY, v text);
SELECT rowbranch.enable('kept'), rowbranch.enable('other');
SELECT history AS kept_history FROM rowbranch.enabled WHERE relid = 'kept'::regclass \gset
SELECT history AS other_history, layer_history AS other_layer_history FROM rowbranch.enabled WHERE relid = 'other'::regclass \gset
CREATE FUNCTION recorded(history regclass) RETURNS text LANGUAGE plpgsql AS $$
DECLARE
    records text;
BEGIN
    EXECUTE format('SELECT string_agg(concat(CASE WHEN rb_absent THEN ''no '' END, id, '':'', v), '', '' ORDER BY id, rb_died_seq) FROM %s', history) INTO records;
    RETURN records;
END
$$;

\echo == a statement that writes two tables, one of them in three places
INSERT INTO kept SELECT i, 'k' || i FROM generate_series(1, 5) i;
INSERT INTO other SELECT i, 'o' || i FROM generate_series(1, 5) i;
SELECT rowbranch.create_tag('written');
WITH gone AS (DELETE FROM kept WHERE id = 1 RETURNING id),
     moved AS (UPDATE other SET v = v || ' moved' WHERE id IN (1, 2) RETURNING id),
     changed AS (UPDATE kept SET id = 20 WHERE id = 2 RETURNING id)
INSERT INTO kept SELECT 100 + id, 'from moved' FROM moved;
SELECT recorded(:'kept_history');
SELECT recorded(:'other_history');

\echo == what a trigger does between two rows of the statement that fired it
CREATE TABLE asked (statement text, undone boolean);
CREATE FUNCTION do_what_is_asked() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    step record;
BEGIN
    FOR step IN SELECT * FROM asked LOOP
        BEGIN
            EXECUTE step.statement;
            IF step.undone THEN
                RAISE EXCEPTION 'undone';
            END IF;
        EXCEPTION WHEN raise_exception THEN
            NULL;
        END;
    END LOOP;
    RETURN NULL;
END
$$;
CREATE TRIGGER kept_asks AFTER UPDATE ON kept FOR EACH ROW WHEN (NEW.id = 4) EXECUTE FUNCTION do_what_is_asked();
INSERT INTO asked VALUES ('INSERT INTO other VALUES (6, ''undone'')', true);
UPDATE kept SET v = 'a' || id;
UPDATE asked SET statement = 'INSERT INTO kept VALUES (6, ''nested'')', undone = false;
SELECT rowbranch.create_tag('a');
UPDATE kept SET v = 'b' || id;
UPDATE asked SET statement = format('CREATE INDEX of_the_middle ON %s (v)', :'kept_history');
SELECT rowbranch.create_tag('b');
UPDATE kept SET v = 'c' || id;
SET enable_seqscan = off;
SELECT count(*) AS records_in_the_index FROM :kept_history WHERE v > '';
RESET enable_seqscan;
SELECT count(v) AS records FROM :kept_history;
UPDATE asked SET statement = format('REINDEX TABLE %s', :'kept_history'), undone = true;
SELECT rowbranch.create_tag('c');
UPDATE kept SET v = 'd' || id;
CREATE FUNCTION write_the_plain_table() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO plain VALUES (NEW.id, NEW.v);
    RETURN NULL;
END
$$;
ALTER TABLE kept DISABLE TRIGGER kept_asks;
CREATE TRIGGER kept_writes AFTER UPDATE ON kept FOR EACH ROW WHEN (NEW.id = 4) EXECUTE FUNCTION write_the_plain_table();
CREATE TRIGGER plain_asks AFTER INSERT ON plain FOR EACH ROW EXECUTE FUNCTION do_what_is_asked();
UPDATE asked SET statement = 'DROP INDEX rowbranch_storage.of_the_middle', undone = false;
SELECT rowbranch.create_tag('d');
UPDATE kept SET v = 'e' || id;
SELECT recorded(:'kept_history');
SELECT recorded(:'other_history');

\echo == a cursor opened and closed by a trigger, on a branch
SELECT rowbranch.create_branch('locking');
CREATE FUNCTION lock_a_row() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    of_the_branch CURSOR FOR SELECT * FROM other WHERE id = 3 FOR UPDATE;
    locked other;
BEGIN
    OPEN of_the_branch;
    FETCH of_the_branch INTO locked;
    CLOSE of_the_branch;
    RETURN NULL;
END
$$;
DROP TRIGGER plain_asks ON plain;
CREATE TRIGGER plain_locks AFTER UPDATE ON plain FOR EACH ROW EXECUTE FUNCTION lock_a_row();
SET rowbranch.branch = 'locking';
UPDATE plain SET v = 'locks';
RESET rowbranch.branch;
SELECT recorded(:'other_layer_history');
SELECT rowbranch.drop_branch('locking');
SELECT rowbranch.drop_tag(name) FROM rowbranch.tags();
DROP TABLE kept, other, plain;

\echo == the history is searched for a row that another transaction wrote, and for one of this transaction once it has taken a branch or a tag
\setenv PGDATABASE regress_rb_recording
CREATE TABLE searched (id integer PRIMARY KEY, v text);
SELECT rowbranch.enable('searched');
SELECT history AS searched_history, history || '_key' AS searched_key FROM rowbranch.enabled WHERE relid = 'searched'::regclass \gset
INSERT INTO searched VALUES (1, 'first'), (2, 'first');
SELECT rowbranch.create_tag('at_first');
UPDATE searched SET v = 'second';
SELECT rowbranch.create_tag('at_second');
BEGIN;
SELECT pg_stat_get_xact_numscans(:'searched_key'::regclass) AS searches \gset before_
UPDATE searched SET v = 'third' WHERE id = 1;
\! psql -X -q -c "UPDATE searched SET v = 'of another transaction' WHERE id = 2"
UPDATE searched SET v = 'fourth';
SELECT pg_stat_get_xact_numscans(:'searched_key'::regclass) - :before_searches AS searches_for_two_rows_of_others_and_one_of_its_own;
SELECT rowbranch.create_tag('at_fourth');
UPDATE searched SET v = 'fifth';
UPDATE searched SET v = 'sixth';
COMMIT;
SELECT recorded(:'searched_history');
SET rowbranch.branch = 'at_first';
SELECT * FROM searched ORDER BY id, v;
SET rowbranch.branch = 'at_second';
SELECT * FROM searched ORDER BY id, v;
SET rowbranch.branch = 'at_fourth';
SELECT * FROM searched ORDER BY id, v;
RESET rowbranch.branch;
SELECT * FROM searched ORDER BY id, v;
SELECT rowbranch.drop_tag('at_first'), rowbranch.drop_tag('at_second'), rowbranch.drop_tag('at_fourth');
DROP TABLE searched;

\echo == a cursor on a branch whose row cannot be recorded
CREATE TABLE unrecorded (id integer PRIMARY KEY, v text);
INSERT INTO unrecorded VALUES (1, 'one'), (3, 'three');
SELECT rowbranch.enable('unrecorded');
SELECT layer_history AS unrecorded_history FROM rowbranch.enabled WHERE relid = 'unrecorded'::regclass \gset
CREATE INDEX fails_at_three ON :unrecorded_history ((1 / (id - 3)));
SELECT rowbranch.create_branch('failing');
CREATE FUNCTION lock_or_say_why_not() RETURNS text LANGUAGE plpgsql AS $$
DECLARE
    of_the_branch CURSOR FOR SELECT * FROM unrecorded WHERE id = 3 FOR UPDATE;
    locked unrecorded;
BEGIN
    OPEN of_the_branch;
    FETCH of_the_branch INTO locked;
    RETURN 'locked';
EXCEPTION WHEN division_by_zero THEN
    RETURN SQLERRM;
END
$$;
SET rowbranch.branch = 'failing';
SELECT lock_or_say_why_not();
SET work_mem = '3MB';
UPDATE unrecorded SET v = 'after' WHERE id = 1;
SELECT * FROM unrecorded ORDER BY id;
RESET work_mem;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('failing');
DROP TABLE unrecorded;

\echo == the history and its indexes are opened once for a statement
CREATE TABLE counted (id integer PRIMARY KEY, v text);
SELECT rowbranch.enable('counted');
SELECT history AS counted_history FROM rowbranch.enabled WHERE relid = 'counted'::regclass \gset
CREATE INDEX by_block ON :counted_history USING brin (rb_died_seq);
CREATE FUNCTION blocks_read_of_the_index() RETURNS bigint LANGUAGE sql AS $$
    SELECT pg_stat_get_blocks_fetched('rowbranch_storage.by_block'::regclass)
$$;
SELECT pg_stat_force_next_flush();
SELECT blocks_read_of_the_index() AS blocks \gset before_
INSERT INTO counted SELECT i, 'c' || i FROM generate_series(1, 1000) i;
SELECT pg_stat_force_next_flush();
SELECT blocks_read_of_the_index() AS blocks \gset inserted_
COPY counted (id) FROM PROGRAM 'seq 1001 2000';
SELECT pg_stat_force_next_flush();
SELECT blocks_read_of_the_index() AS blocks \gset copied_
SELECT :inserted_blocks - :before_blocks < 1500 AS once_for_an_insert, :copied_blocks - :inserted_blocks < 1500 AS once_for_a_copy;

\echo == what an index computes for a record is freed with the row
CREATE INDEX of_an_expression ON :counted_history (length(upper(v)));
CREATE TABLE memory (bytes bigint);
CREATE FUNCTION note_memory() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO memory SELECT sum(total_bytes) FROM pg_backend_memory_contexts WHERE name = 'ExprContext';
    RETURN NULL;
END
$$;
CREATE TRIGGER counted_notes AFTER UPDATE ON counted FOR EACH ROW WHEN (NEW.id IN (1, 1000)) EXECUTE FUNCTION note_memory();
UPDATE counted SET v = repeat('x', 10000) WHERE id <= 1000;
UPDATE counted SET v = 'short' WHERE id <= 1000;
SELECT count(*), max(bytes) - min(bytes) < 1000000 AS is_level FROM memory;

\echo == an index of the history whose expression runs a utility statement
CREATE FUNCTION change_a_setting() RETURNS void LANGUAGE plpgsql AS $$ BEGIN SET LOCAL work_mem = '2MB'; END $$;
CREATE FUNCTION in_lower_case(v text) RETURNS text LANGUAGE plpgsql IMMUTABLE AS $$ BEGIN PERFORM public.change_a_setting(); RETURN lower(v); END $$;
CREATE INDEX of_a_function ON :counted_history (in_lower_case(v));
SELECT rowbranch.create_tag('before');
UPDATE counted SET v = 'Again' WHERE id <= 3;
INSERT INTO counted VALUES (3001, 'New'), (3002, 'New');
SELECT count(*) FROM :counted_history WHERE id IN (1, 2, 3, 3001, 3002);
SELECT rowbranch.drop_tag('before');
DROP TABLE counted;
\c :home
DROP DATABASE regress_rb_recording;
