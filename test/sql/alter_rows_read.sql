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
CREATE FUNCTION rows_read(OUT of_the_table bigint, OUT of_the_branch bigint, OUT of_versions bigint) LANGUAGE sql AS $$
    SELECT sum(s.seq_tup_read + s.idx_tup_fetch) FILTER (WHERE s.relid = e.relid),
           sum(s.seq_tup_read + s.idx_tup_fetch) FILTER (WHERE s.relid = e.layer),
           sum(s.seq_tup_read + s.idx_tup_fetch) FILTER (WHERE s.relid = e.history)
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

\c :home :boot
DROP DATABASE regress_rb_alter_rows_read;
