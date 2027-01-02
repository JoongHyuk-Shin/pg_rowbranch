\set VERBOSITY terse
\set SHOW_CONTEXT never
SELECT current_user AS boot, current_database() AS home \gset
CREATE DATABASE regress_rb_old_statistics;
\c regress_rb_old_statistics :boot
CREATE EXTENSION pg_rowbranch;
CREATE FUNCTION entries_read() RETURNS numeric LANGUAGE sql AS $$
    SELECT sum(pg_stat_get_xact_tuples_returned(oid) + pg_stat_get_xact_tuples_fetched(oid)) FROM pg_class WHERE relnamespace = 'rowbranch_storage'::regnamespace
$$;
CREATE FUNCTION statistics_of(tbl regclass, OUT beside text, OUT counts_few_rows boolean, OUT has_many_pages boolean) RETURNS SETOF record LANGUAGE sql AS $$
    SELECT split_part(c.relname, '_', 1), c.reltuples < 100, c.relpages > 50
      FROM rowbranch.enabled e JOIN pg_class c ON c.oid IN (e.layer, e.history) WHERE e.relid = tbl ORDER BY 1
$$;
CREATE PROCEDURE change_many_and(tbl regclass, call text, sees text) LANGUAGE plpgsql AS $$
DECLARE
    read_before numeric;
    of_each_row numeric;
BEGIN
    PERFORM set_config('rowbranch.branch', 'night', true);
    EXECUTE format('UPDATE %s SET weight = weight + 1 WHERE id %% 3 = 0', tbl);
    PERFORM set_config('rowbranch.branch', 'main', true);
    EXECUTE format('UPDATE %s SET weight = weight + 1 WHERE id %% 3 = 1', tbl);
    PERFORM set_config('rowbranch.branch', sees, true);
    read_before := entries_read();
    EXECUTE call;
    EXECUTE format('SELECT (entries_read() - $1) / count(*) FROM %s', tbl) INTO of_each_row USING read_before;
    RAISE NOTICE '%: %', call, CASE WHEN of_each_row < 40 THEN 'reads a few entries for each row' ELSE format('reads %s entries for each row', round(of_each_row)) END;
    ROLLBACK;
END
$$;

\echo == rows kept beside a table that were many once and are few as the statistics are made
CREATE TABLE crate (id integer, label text PRIMARY KEY, route integer, weight integer);
CREATE INDEX ON crate (route);
INSERT INTO crate SELECT n, (SELECT string_agg(md5(n::text || i), '') FROM generate_series(1, 50) i), n % 10, 0 FROM generate_series(1, 4000) n;
SELECT rowbranch.enable('crate'), rowbranch.create_branch('day');
SET rowbranch.branch = 'day';
UPDATE crate SET weight = 1;
RESET rowbranch.branch;
UPDATE crate SET weight = 2;
SELECT rowbranch.create_branch('night');
SET rowbranch.branch = 'night';
UPDATE crate SET weight = 3 WHERE id IN (3, 6, 9);
RESET rowbranch.branch;
UPDATE crate SET weight = 3 WHERE id IN (1, 4, 7);
SELECT rowbranch.drop_branch('day');
VACUUM ANALYZE;
SELECT * FROM statistics_of('crate');
SELECT pg_clear_attribute_stats('public', 'crate', 'label', false);
CALL change_many_and('crate', $$SELECT rowbranch.merge_from('main')$$, 'night');
SELECT rowbranch.prune() > 0 AS deletes_versions;
VACUUM ANALYZE;
SELECT * FROM statistics_of('crate');
CALL change_many_and('crate', $$SELECT rowbranch.merge_from('main')$$, 'night');
CALL change_many_and('crate', $$SELECT rowbranch.merge('night')$$, 'main');
CALL change_many_and('crate', $$SELECT count(*) FROM rowbranch.conflicts('night')$$, 'main');
CREATE FUNCTION first_read_of(statement text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE
    node json;
BEGIN
    EXECUTE 'EXPLAIN (FORMAT JSON) ' || statement INTO node;
    node := node -> 0 -> 'Plan';
    WHILE node -> 'Plans' IS NOT NULL LOOP
        node := node -> 'Plans' -> 0;
    END LOOP;
    RETURN node ->> 'Node Type';
END
$$;
SELECT first_read_of(format('SELECT DISTINCT label FROM %s WHERE rb_died_seq > 0', history)) AS read_of_the_whole_history FROM rowbranch.enabled WHERE relid = 'crate'::regclass;
SELECT rowbranch.drop_branch('night'), rowbranch.disable('crate');
DROP TABLE crate;

\echo == an index of many pages beside one of the few rows a branch has changed since
CREATE TABLE slot (id integer PRIMARY KEY, weight integer);
INSERT INTO slot SELECT n, 0 FROM generate_series(1, 20000) n;
SELECT rowbranch.enable('slot'), rowbranch.create_branch('day');
SET rowbranch.branch = 'day';
UPDATE slot SET weight = 1;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('day');
VACUUM ANALYZE;
SELECT rowbranch.create_branch('night');
SET rowbranch.branch = 'night';
UPDATE slot SET weight = 2 WHERE id = 3;
RESET rowbranch.branch;
VACUUM ANALYZE;
DO $$
DECLARE
    read_before bigint := pg_stat_get_xact_tuples_returned('slot'::regclass);
BEGIN
    PERFORM FROM rowbranch.conflicts('night');
    RAISE NOTICE '%', CASE WHEN pg_stat_get_xact_tuples_returned('slot'::regclass) - read_before < 1000 THEN 'reads a few rows of the table' ELSE 'reads the whole table' END;
END
$$;
SELECT rowbranch.drop_branch('night'), rowbranch.disable('slot');
DROP TABLE slot;

\echo == a branch of a few rows among many branches that have as many
CREATE TABLE stall (id integer PRIMARY KEY, label text, weight integer);
INSERT INTO stall SELECT n, repeat('x', 1000), 0 FROM generate_series(1, 10000) n;
SELECT rowbranch.enable('stall');
DO $$
BEGIN
    FOR n IN 1..30 LOOP
        PERFORM rowbranch.create_branch('stall ' || n), set_config('rowbranch.branch', 'stall ' || n, true);
        UPDATE stall SET weight = 1 WHERE id % 200 = n;
    END LOOP;
END
$$;
VACUUM ANALYZE;
DO $$
DECLARE
    read_before bigint := pg_stat_get_xact_tuples_returned('stall'::regclass);
BEGIN
    PERFORM FROM rowbranch.conflicts('stall 7');
    RAISE NOTICE '%', CASE WHEN pg_stat_get_xact_tuples_returned('stall'::regclass) - read_before < 1000 THEN 'reads a few rows of the table' ELSE 'reads the whole table' END;
END
$$;
SELECT layer AS stall_layer FROM rowbranch.enabled WHERE relid = 'stall'::regclass \gset
SELECT * FROM rowbranch.rows_as(current_user::regrole, format('WITH written AS (INSERT INTO %1$s SELECT * FROM %1$s WHERE false RETURNING rb_layer) SELECT count(*) FROM written WHERE rb_layer = 7', :'stall_layer'), 'public', false)
    AS of_the_rows_a_call_writes(number bigint);
SELECT count(rowbranch.drop_branch('stall ' || n)) AS dropped FROM generate_series(1, 30) n;
SELECT rowbranch.disable('stall');
DROP TABLE stall;

\echo == branches that have all changed the one row as the statistics are made
CREATE TABLE parcel (id integer PRIMARY KEY, route integer, weight integer);
CREATE INDEX ON parcel (route);
CREATE INDEX ON parcel USING brin (id);
CREATE INDEX ON parcel USING brin (weight);
INSERT INTO parcel SELECT n, n % 10, 0 FROM generate_series(1, 9000) n;
SELECT rowbranch.enable('parcel'), rowbranch.create_branch('day');
SET rowbranch.branch = 'day';
UPDATE parcel SET weight = 1;
RESET rowbranch.branch;
UPDATE parcel SET weight = 2;
SELECT rowbranch.create_branch('night'), count(rowbranch.create_branch('shift ' || n)) AS shifts FROM generate_series(1, 14) n;
DO $$
BEGIN
    FOR n IN 1..14 LOOP
        PERFORM set_config('rowbranch.branch', 'shift ' || n, true);
        UPDATE parcel SET weight = n WHERE id = 3;
    END LOOP;
END
$$;
SET rowbranch.branch = 'night';
UPDATE parcel SET weight = 3 WHERE id = 3;
RESET rowbranch.branch;
UPDATE parcel SET weight = 3 WHERE id = 1;
SELECT rowbranch.drop_branch('day');
SELECT rowbranch.prune() > 0 AS deletes_versions;
VACUUM ANALYZE;
SELECT * FROM statistics_of('parcel');
CALL change_many_and('parcel', $$SELECT rowbranch.merge_from('main')$$, 'night');
CALL change_many_and('parcel', $$SELECT rowbranch.merge('night')$$, 'main');
CALL change_many_and('parcel', $$SELECT count(*) FROM rowbranch.conflicts('night')$$, 'main');

SET rowbranch.branch = 'night';
UPDATE parcel SET weight = 4 WHERE id % 3 = 0;
SELECT rowbranch.create_branch('late', 'night');
SET rowbranch.branch = 'late';
UPDATE parcel SET weight = 4 WHERE id % 3 = 2;
\c
SET rowbranch.branch = 'night';
DO $$
DECLARE
    read_before numeric := entries_read();
BEGIN
    PERFORM rowbranch.merge('late');
    RAISE NOTICE 'the first merge of a session: %', CASE WHEN entries_read() - read_before < 40 * 9000 THEN 'reads a few entries for each row' ELSE 'reads many entries for each row' END;
END
$$;

\echo == one column of a key of two is not expected to tell a row
CREATE TABLE pallet (bay integer, place integer, weight integer, PRIMARY KEY (bay, place));
INSERT INTO pallet SELECT n % 2, n, 0 FROM generate_series(1, 9000) n;
SELECT rowbranch.enable('pallet');
SET rowbranch.branch = 'night';
UPDATE pallet SET weight = 1;
RESET rowbranch.branch;
CREATE TABLE place (id integer PRIMARY KEY);
INSERT INTO place SELECT n FROM generate_series(1, 1000) n;
VACUUM ANALYZE;
DO $$
BEGIN
    PERFORM FROM rowbranch.rows_as(current_user::regrole, (SELECT format('SELECT count(*) FROM %s l JOIN public.place p ON p.id = l.place WHERE l.bay = 1', layer) FROM rowbranch.enabled WHERE relid = 'pallet'::regclass),
                                   'public', false) AS pallets(number bigint);
    RAISE NOTICE '%', CASE WHEN pg_stat_get_xact_numscans('place_pkey'::regclass) < 100 THEN 'reads the places once' ELSE 'looks up the place of each pallet' END;
END
$$;
DO $$
DECLARE
    read_before bigint := pg_stat_get_xact_tuples_returned('place'::regclass);
BEGIN
    PERFORM FROM rowbranch.rows_as(current_user::regrole, (SELECT format('SELECT count(*) FROM %s l JOIN public.place p ON p.id = l.bay WHERE l.place = 7', layer) FROM rowbranch.enabled WHERE relid = 'pallet'::regclass),
                                   'public', false) AS pallets(number bigint);
    RAISE NOTICE '%', CASE WHEN pg_stat_get_xact_tuples_returned('place'::regclass) = read_before THEN 'looks for the place of the one pallet' ELSE 'reads every place' END;
END
$$;

\echo == a function that a CHECK constraint calls goes by the statistics, also inside a merge
CREATE TABLE guest (id integer PRIMARY KEY, is_known boolean);
CREATE TABLE visit (id integer PRIMARY KEY, guest integer, weight integer);
CREATE INDEX ON visit (guest);
CREATE TABLE door (id integer PRIMARY KEY, weight integer);
INSERT INTO guest SELECT n, true FROM generate_series(0, 999) n;
INSERT INTO visit SELECT n, n % 3000, 0 FROM generate_series(1, 9000) n;
INSERT INTO door SELECT n, 0 FROM generate_series(1, 100) n;
CREATE FUNCTION visits_of(asked integer) RETURNS bigint LANGUAGE plpgsql AS $$
BEGIN
    RETURN (SELECT count(*) FROM public.visit v JOIN public.guest g ON g.id = v.id % 1000 WHERE v.guest = asked AND g.is_known);
END
$$;
ALTER TABLE door ADD CHECK (weight = 0 OR visits_of(id) > 0);
SELECT rowbranch.enable('guest'), rowbranch.enable('visit'), rowbranch.enable('door');
SET rowbranch.branch = 'night';
UPDATE guest SET is_known = true;
UPDATE visit SET weight = 1;
SELECT rowbranch.create_branch('later', 'night');
SET rowbranch.branch = 'later';
UPDATE door SET weight = 1;
SET rowbranch.branch = 'night';
VACUUM ANALYZE;
DO $$
DECLARE
    read_before numeric := entries_read();
BEGIN
    PERFORM rowbranch.merge('later');
    RAISE NOTICE '%', CASE WHEN entries_read() - read_before < 50000 THEN 'reads a few entries for each door' ELSE 'reads every guest for each door' END;
END
$$;

\c :home :boot
DROP DATABASE regress_rb_old_statistics;
