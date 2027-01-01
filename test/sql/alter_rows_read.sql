\set VERBOSITY terse
\set SHOW_CONTEXT never
SELECT current_user AS boot, current_database() AS home \gset
CREATE DATABASE regress_rb_alter_rows_read;
\c regress_rb_alter_rows_read :boot
CREATE EXTENSION pg_rowbranch;
CREATE TABLE shop (id integer PRIMARY KEY);
INSERT INTO shop VALUES (1);
CREATE TABLE stock (id integer PRIMARY KEY, shop integer DEFAULT 1 REFERENCES shop ON DELETE CASCADE, amount integer, note text, twice integer GENERATED ALWAYS AS (amount * 2) STORED);
INSERT INTO stock (id, amount, note) SELECT n, n, 'main' FROM generate_series(1, 3000) n;
SELECT rowbranch.enable('shop'), rowbranch.enable('stock');
SELECT rowbranch.create_branch('counted');
SET rowbranch.branch = 'counted';
UPDATE stock SET note = 'counted' WHERE id <= 2000;
RESET rowbranch.branch;
UPDATE stock SET note = 'main again' WHERE id <= 1000;
VACUUM ANALYZE;
SET rowbranch.branch = 'counted';
SELECT count(rowbranch.resolve('main', 'stock', jsonb_build_object('id', n), 'mine')) AS decided FROM generate_series(1, 3) n;
RESET rowbranch.branch;
CREATE FUNCTION rows_read(OUT of_the_table bigint, OUT of_the_branch bigint, OUT of_versions bigint, OUT columns_looked_up bigint) LANGUAGE sql AS $$
    SELECT sum(s.seq_tup_read + s.idx_tup_fetch) FILTER (WHERE s.relid = e.relid),
           sum(s.seq_tup_read + s.idx_tup_fetch) FILTER (WHERE s.relid = e.layer),
           sum(s.seq_tup_read + s.idx_tup_fetch) FILTER (WHERE s.relid = e.history),
           sum(s.seq_scan + s.idx_scan) FILTER (WHERE s.relid = 'pg_attribute'::regclass)
      FROM pg_stat_xact_all_tables s CROSS JOIN rowbranch.enabled e WHERE e.relid = 'stock'::regclass
$$;

\echo == a rewrite that the server refuses
BEGIN;
SELECT * FROM rows_read() \gset
SAVEPOINT before;
ALTER TABLE stock ALTER COLUMN amount TYPE bigint;
ROLLBACK TO before;
SELECT of_the_table - :of_the_table AS of_the_table, of_the_branch - :of_the_branch AS of_the_branch, of_versions - :of_versions AS of_versions FROM rows_read();
ROLLBACK;

\echo == what goes with a rewrite happens once
CREATE SEQUENCE times_told;
CREATE FUNCTION told() RETURNS event_trigger LANGUAGE plpgsql AS $$ BEGIN RAISE NOTICE '% of %, time %', tg_event, tg_tag, nextval('times_told'); END $$;
CREATE EVENT TRIGGER asked_first_about_a_rewrite ON table_rewrite EXECUTE FUNCTION told();
CREATE FUNCTION rewrites() RETURNS event_trigger LANGUAGE plpgsql AS $$ BEGIN ALTER TABLE stock ALTER COLUMN note TYPE varchar(100), ADD COLUMN IF NOT EXISTS amount integer; ALTER TABLE stock ADD COLUMN bin serial; END $$;
CREATE EVENT TRIGGER rewrites_behind_a_command ON ddl_command_end WHEN TAG IN ('CREATE TYPE') EXECUTE FUNCTION rewrites();
BEGIN;
CREATE TYPE sets_it_off AS (a integer);
ROLLBACK;
DROP EVENT TRIGGER asked_first_about_a_rewrite;
DROP EVENT TRIGGER rewrites_behind_a_command;
CREATE FUNCTION makes_a_type() RETURNS event_trigger LANGUAGE plpgsql AS $$ BEGIN CREATE TYPE mood AS ENUM ('glad'); END $$;
CREATE EVENT TRIGGER makes_a_type ON ddl_command_start WHEN TAG IN ('ALTER TABLE') EXECUTE FUNCTION makes_a_type();
ALTER TABLE stock ADD COLUMN mood mood DEFAULT CASE WHEN random() < 2 THEN 'glad' END::mood;
DROP EVENT TRIGGER makes_a_type;
SELECT mood, count(*) FROM stock GROUP BY mood;

\echo == a rewrite beside decisions
CREATE FUNCTION calls_of(function name) RETURNS bigint LANGUAGE sql AS $$ SELECT coalesce(sum(calls), 0)::bigint FROM pg_stat_xact_user_functions WHERE funcname = function $$;
SET track_functions = 'all';
BEGIN;
SELECT calls_of('same_values') AS compared, calls_of('is_row_of_image') AS compared_with_the_rows_seen, calls_of('key_under_fixed_settings') AS keyed, columns_looked_up FROM rows_read() \gset
ALTER TABLE stock ALTER COLUMN note TYPE varchar(100);
SELECT calls_of('same_values') - :compared < 1000 AS compares_the_rows_decided_alone, calls_of('is_row_of_image') - :compared_with_the_rows_seen < 1000 AS so_with_the_rows_seen, calls_of('key_under_fixed_settings') - :keyed < 4000 AS writes_the_key_of_a_changed_row_once;
SELECT columns_looked_up - :columns_looked_up AS columns_looked_up_beside_three FROM rows_read() \gset
ROLLBACK;
SET rowbranch.branch = 'counted';
SELECT rowbranch.resolve('main', 'mine') AS decided_too;
RESET rowbranch.branch;
BEGIN;
SELECT calls_of('is_row_of_image') AS compared_with_the_rows_seen, calls_of('same_values') AS compared, columns_looked_up FROM rows_read() \gset
ALTER TABLE stock ALTER COLUMN note TYPE varchar(100);
SELECT calls_of('is_row_of_image') - :compared_with_the_rows_seen AS compared_with_the_rows_seen, calls_of('same_values') - :compared < 100000 AS compares_the_columns_of_a_row_once, columns_looked_up - :columns_looked_up - :columns_looked_up_beside_three < 100 AS looks_up_no_columns_for_each_decision FROM rows_read();
COMMIT;
RESET track_functions;
SET rowbranch.branch = 'counted';
SELECT count(*) AS still_decided FROM rowbranch.decided_from('main');
RESET rowbranch.branch;

\echo == a new column with one value in every row
BEGIN;
SELECT * FROM rows_read() \gset
ALTER TABLE stock ADD COLUMN shelf varchar(10) NOT NULL DEFAULT 'top';
SELECT of_the_table - :of_the_table AS of_the_table, of_versions - :of_versions AS of_versions FROM rows_read();
SET LOCAL rowbranch.branch = 'counted';
SELECT shelf, count(*) FROM stock GROUP BY shelf;
UPDATE stock SET shelf = NULL WHERE id = 1;
ROLLBACK;
BEGIN ISOLATION LEVEL REPEATABLE READ;
ALTER TABLE stock ADD COLUMN shelf varchar(10) NOT NULL DEFAULT 'top';
ROLLBACK;
BEGIN;
ALTER TABLE stock ADD COLUMN shelf varchar(10) DEFAULT 'top';
SET LOCAL rowbranch.branch = 'counted';
UPDATE stock SET shelf = NULL WHERE id = 1;
SET LOCAL rowbranch.branch = 'main';
ALTER TABLE stock ALTER COLUMN shelf TYPE varchar(20), ALTER COLUMN shelf SET NOT NULL;
ROLLBACK;

\c :home :boot
DROP DATABASE regress_rb_alter_rows_read;
