\set VERBOSITY terse
\setenv PGDATABASE :DBNAME
SELECT format('CREATE TABLE %1$s (id integer PRIMARY KEY, qty integer CONSTRAINT qty_positive CHECK (qty > 0), note text CONSTRAINT note_given CHECK (note IS NOT NULL),'
              ' worth integer GENERATED ALWAYS AS (qty * 2) VIRTUAL, CONSTRAINT small_or_noted CHECK (qty BETWEEN 1 AND 100 OR note = ''large''), CONSTRAINT worth_limit CHECK (worth < 5000));'
              ' INSERT INTO %1$s SELECT n, n, ''made'' FROM generate_series(1, 9) AS n', t)
  FROM unnest(ARRAY['bound', 'plain_bound']) AS t \gexec
CREATE FUNCTION tried(statement text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE
    detail text;
    named text;
    of_table text;
    of_schema text;
    rows_written bigint;
BEGIN
    EXECUTE statement;
    GET DIAGNOSTICS rows_written = ROW_COUNT;
    RETURN format('%s written', rows_written);
EXCEPTION WHEN check_violation THEN
    GET STACKED DIAGNOSTICS detail = PG_EXCEPTION_DETAIL, named = CONSTRAINT_NAME, of_table = TABLE_NAME, of_schema = SCHEMA_NAME;
    RETURN concat_ws(' / ', SQLERRM, nullif(detail, ''), nullif(named, ''), of_schema || '.' || of_table);
END
$$;
CREATE FUNCTION on_both(statement text) RETURNS TABLE (as_on_a_plain_table boolean, on_the_branch text) LANGUAGE sql AS $$
    SELECT replace(tried(format(statement, 'plain_bound')), 'plain_bound', 'bound') = on_the_branch.outcome, on_the_branch.outcome
      FROM (SELECT tried(format(statement, 'bound'))) AS on_the_branch(outcome)
$$;
CREATE FUNCTION checks_beside(tbl regclass) RETURNS TABLE (named name, holds text) LANGUAGE sql AS $$
    SELECT c.conname, pg_get_constraintdef(c.oid)
      FROM pg_constraint c
     WHERE c.conrelid = ('rowbranch_storage.layer_' || tbl::oid)::regclass AND c.contype = 'c'
     ORDER BY c.conname
$$;
SELECT rowbranch.enable('bound');
SELECT * FROM checks_beside('bound');
SELECT rowbranch.create_branch('bounds');
SET rowbranch.branch = 'bounds';
SELECT * FROM on_both('INSERT INTO %s VALUES (10, 0, ''large'')');
SELECT * FROM on_both('UPDATE %s SET qty = 200 WHERE id = 1');
SELECT * FROM on_both('UPDATE %s SET qty = 200, note = ''large'' WHERE id = 1');
SELECT * FROM on_both('UPDATE %s SET qty = 3000 WHERE id = 1');
SELECT * FROM on_both('UPDATE %s SET id = 20, note = NULL WHERE id = 2');
SELECT * FROM on_both('INSERT INTO %s VALUES (3, 1, ''again'') ON CONFLICT (id) DO UPDATE SET qty = -3');
SELECT * FROM on_both('DELETE FROM %s WHERE id = 4');
COPY bound (id, qty, note) FROM stdin;
11	-11	copied
\.
SELECT * FROM bound WHERE id IN (1, 2, 3, 4, 10, 11, 20) ORDER BY id;
CREATE ROLE regress_rb_bound;
GRANT INSERT ON bound TO regress_rb_bound;
SET ROLE regress_rb_bound;
SELECT tried('INSERT INTO bound VALUES (12, -12, ''large'')');
RESET ROLE;

SET rowbranch.branch = 'bounds';
UPDATE bound SET note = 'large' WHERE id = 5;
SELECT rowbranch.create_branch('under', 'bounds');
UPDATE bound SET note = 'made again' WHERE id = 5;
SET rowbranch.branch = 'under';
UPDATE bound SET qty = 500 WHERE id = 5;
SELECT tried('SELECT rowbranch.merge_from(''bounds'')');
SET rowbranch.branch = 'bounds';
SELECT tried('SELECT rowbranch.merge(''under'')');
SELECT id, qty, note FROM bound WHERE id = 5;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('under');
SELECT rowbranch.drop_branch('bounds');

CREATE FUNCTION on_both_with_code(statement text) RETURNS TABLE (as_on_a_plain_table boolean, on_the_branch text) LANGUAGE plpgsql AS $$
DECLARE
    outcomes text[];
    outcome text;
    detail text;
    of_column text;
    named text;
    of_table text;
    rows_written bigint;
BEGIN
    FOREACH of_table IN ARRAY ARRAY['late', 'plain_late'] LOOP
        BEGIN
            EXECUTE format(statement, of_table);
            GET DIAGNOSTICS rows_written = ROW_COUNT;
            outcome := format('%s written', rows_written);
        EXCEPTION WHEN not_null_violation OR check_violation THEN
            GET STACKED DIAGNOSTICS detail = PG_EXCEPTION_DETAIL, of_column = COLUMN_NAME, named = CONSTRAINT_NAME, of_table = TABLE_NAME;
            outcome := concat_ws(' / ', SQLSTATE, SQLERRM, detail, nullif(of_column, ''), nullif(named, ''), of_table);
        END;
        outcomes := outcomes || replace(outcome, 'plain_late', 'late');
    END LOOP;
    RETURN QUERY SELECT outcomes[1] = outcomes[2], outcomes[1];
END
$$;
SELECT format('CREATE TABLE %1$s (id integer PRIMARY KEY, v integer, n integer, note text);'
              ' INSERT INTO %1$s VALUES (1, 1, 1), (2, NULL, 1), (3, 1, 50), (4, NULL, 1), (5, 1, 50);', t)
  FROM unnest(ARRAY['late', 'plain_late']) AS t \gexec
SELECT rowbranch.enable('late');
SELECT rowbranch.create_branch('lately');
SELECT format('ALTER TABLE %s ADD CONSTRAINT v_given NOT NULL v NOT VALID, ADD CONSTRAINT few CHECK (n < 10) NOT VALID, ADD CONSTRAINT few_enough CHECK (n < 5) NOT ENFORCED', t)
  FROM unnest(ARRAY['late', 'plain_late']) AS t \gexec
SELECT * FROM checks_beside('late');
SET rowbranch.branch = 'lately';
SELECT * FROM on_both_with_code('INSERT INTO %s VALUES (6, NULL, 1)');
SELECT * FROM on_both_with_code('INSERT INTO %s VALUES (6, NULL, 50)');
SELECT * FROM on_both_with_code('INSERT INTO %s VALUES (6, 1, 50)');
SELECT * FROM on_both_with_code('INSERT INTO %s VALUES (6, 1, 7)');
SELECT * FROM on_both_with_code('UPDATE %s SET note = ''again'' WHERE id = 2');
SELECT * FROM on_both_with_code('UPDATE %s SET note = ''again'' WHERE id = 3');
SELECT * FROM on_both_with_code('UPDATE %s SET v = 2 WHERE id = 2');
SELECT * FROM on_both_with_code('UPDATE %s SET n = 2 WHERE id = 3');
SELECT * FROM on_both_with_code('DELETE FROM %s WHERE id IN (4, 5)');
SELECT * FROM late ORDER BY id;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('lately');
DROP TABLE late, plain_late;
DROP FUNCTION on_both_with_code(text);

CREATE TABLE gains (id integer PRIMARY KEY, v integer, net cidr);
INSERT INTO gains SELECT n, n, '10.0.0.0/8' FROM generate_series(1, 6) AS n;
SELECT rowbranch.enable('gains');
BEGIN ISOLATION LEVEL REPEATABLE READ;
ALTER TABLE gains ADD CONSTRAINT not_ten CHECK (v <> 10);
COMMIT;
SELECT count(*) AS other_branches FROM rowbranch.branch_list;
SELECT rowbranch.create_branch('gaining');
SELECT rowbranch.create_tag('before_the_checks');
SET rowbranch.branch = 'gaining';
UPDATE gains SET v = 50 WHERE id = 1;
RESET rowbranch.branch;
UPDATE gains SET v = 20 WHERE id = 2;
\set VERBOSITY default
\set SHOW_CONTEXT never
ALTER TABLE gains ADD CONSTRAINT under_40 CHECK (v < 40);
ALTER TABLE gains ADD CONSTRAINT not_two CHECK (v <> 2);
\set VERBOSITY terse
ALTER TABLE gains ADD CONSTRAINT not_two CHECK (v <> 2) NOT VALID;
SELECT * FROM checks_beside('gains');
SET rowbranch.branch = 'gaining';
DELETE FROM gains WHERE id = 2;
RESET rowbranch.branch;
ALTER TABLE gains VALIDATE CONSTRAINT not_two;
ALTER TABLE gains ADD CONSTRAINT whole CHECK (gains IS DISTINCT FROM NULL), ADD CONSTRAINT of_this_table CHECK (tableoid <> 0), ADD CONSTRAINT unread CHECK (100 / (v - 2) <> 7);
SELECT * FROM checks_beside('gains');
ALTER TABLE gains DROP CONSTRAINT whole, DROP CONSTRAINT of_this_table;
BEGIN ISOLATION LEVEL REPEATABLE READ;
ALTER TABLE gains ADD CONSTRAINT under_60 CHECK (v < 60);
COMMIT;
ALTER TABLE gains DROP CONSTRAINT not_ten, ADD CONSTRAINT not_ten CHECK (v <> 1000);
ALTER TABLE gains RENAME CONSTRAINT not_two TO never_two;
ALTER TABLE gains RENAME COLUMN v TO w;
CREATE FUNCTION is_wide(net cidr) RETURNS boolean LANGUAGE sql IMMUTABLE AS 'SELECT masklen(net) < 24';
ALTER TABLE gains ADD CONSTRAINT wide CHECK (is_wide(net));
SELECT * FROM checks_beside('gains');
ALTER TABLE gains DROP CONSTRAINT wide, ALTER COLUMN net TYPE inet, ADD COLUMN x integer DEFAULT 1 CONSTRAINT x_is_one CHECK (x = 1);
SELECT * FROM checks_beside('gains');
ALTER TABLE gains DROP COLUMN w;
SELECT * FROM checks_beside('gains');
SELECT rowbranch.drop_branch('gaining');
SELECT rowbranch.drop_tag('before_the_checks');

CREATE ROLE regress_rb_checker;
CREATE FUNCTION names_the_role(v integer) RETURNS boolean LANGUAGE plpgsql AS $$
BEGIN
    IF v = 0 THEN
        RAISE EXCEPTION 'evaluated as %', current_user;
    END IF;
    RETURN true;
END
$$;
CREATE TABLE owned (id integer PRIMARY KEY, v integer);
INSERT INTO owned VALUES (1, 0), (2, 5);
ALTER TABLE owned OWNER TO regress_rb_checker;
SELECT rowbranch.enable('owned');
SELECT rowbranch.create_branch('owning');
UPDATE owned SET v = 5 WHERE id = 1;
ALTER TABLE owned ADD CONSTRAINT named CHECK (names_the_role(v));
CREATE POLICY not_zero ON owned USING (v <> 0);
ALTER TABLE owned ENABLE ROW LEVEL SECURITY, FORCE ROW LEVEL SECURITY;
ALTER TABLE owned ADD CONSTRAINT not_zero CHECK (v <> 0);
ALTER TABLE owned DISABLE ROW LEVEL SECURITY;

SELECT '/tmp/rowbranch_checks_' || pg_backend_pid() AS scratch \gset
\setenv ROWBRANCH_SCRATCH :scratch
SET rowbranch.branch = 'owning';
UPDATE owned SET v = 9 WHERE id = 1;
RESET rowbranch.branch;
ALTER TABLE owned ADD CONSTRAINT not_nine CHECK (v <> 9) NOT VALID;
BEGIN;
SELECT rowbranch.create_branch('made_beside', 'owning');
\! psql -X -q -At -v VERBOSITY=terse -c "SET rowbranch.branch = 'owning'" -c "UPDATE owned SET v = 7 WHERE id = 1" -c "SET lock_timeout = '300ms'" -c "ALTER TABLE owned VALIDATE CONSTRAINT not_nine"
COMMIT;
SET rowbranch.branch = 'made_beside';
UPDATE owned SET v = 7 WHERE id = 1;
RESET rowbranch.branch;
ALTER TABLE owned VALIDATE CONSTRAINT not_nine;
SELECT * FROM checks_beside('owned');
ALTER EVENT TRIGGER rowbranch_keep_in_step DISABLE;
ALTER TABLE owned ADD CONSTRAINT not_eight CHECK (v <> 8);
ALTER EVENT TRIGGER rowbranch_keep_in_step ENABLE ALWAYS;
SET rowbranch.branch = 'owning';
BEGIN;
UPDATE owned SET v = 8 WHERE id = 1;
\! psql -X -q -At -v VERBOSITY=terse -c "COMMENT ON TABLE owned IS 'followed late'" > $ROWBRANCH_SCRATCH.followed 2>&1 &
DO $$ BEGIN FOR attempt IN 1..100 LOOP EXIT WHEN EXISTS (SELECT 1 FROM pg_locks WHERE NOT granted); PERFORM pg_sleep(0.05); END LOOP; END $$;
COMMIT;
\! for i in $(seq 100); do test -s $ROWBRANCH_SCRATCH.followed && break; sleep 0.1; done; cat $ROWBRANCH_SCRATCH.followed; rm -f $ROWBRANCH_SCRATCH.*
RESET rowbranch.branch;
ALTER TABLE owned DROP CONSTRAINT not_eight;

CREATE FUNCTION is_let_in(integer) RETURNS boolean LANGUAGE sql STABLE AS $$ SELECT $1 < coalesce(nullif(current_setting('regress.most', true), ''), '100')::integer $$;
REVOKE EXECUTE ON FUNCTION is_let_in(integer) FROM PUBLIC;
CREATE TABLE gated (id integer PRIMARY KEY, v integer CHECK (is_let_in(v)));
INSERT INTO gated SELECT g, 50 FROM generate_series(1, 5) g;
CREATE TABLE plain_gated (LIKE gated INCLUDING ALL);
INSERT INTO plain_gated TABLE gated;
CREATE ROLE regress_rb_outside;
GRANT SELECT, UPDATE, DELETE ON gated, plain_gated TO regress_rb_outside;
SELECT rowbranch.enable('gated');
SELECT rowbranch.create_branch('gate');
SET rowbranch.branch = 'gate';
SET regress.most = 10;
SELECT t AS written, tried(format('UPDATE %s SET v = 5 WHERE id = 1', t)) AS from_a_row_the_check_now_refuses, tried(format('UPDATE %s SET v = 15 WHERE id = 2', t)) AS to_such_a_row,
       tried(format('SELECT FROM %s WHERE id = 3 FOR UPDATE', t)) AS locked, tried(format('DELETE FROM %s WHERE id = 4', t)) AS deleted
  FROM unnest(ARRAY['gated', 'plain_gated']) AS t;
SET ROLE regress_rb_outside;
DELETE FROM gated WHERE id IN (1, 5) RETURNING id;
SELECT id FROM gated WHERE id = 2 FOR UPDATE;
UPDATE gated SET v = 1 WHERE id = 2;
RESET ROLE;
RESET regress.most;
RESET rowbranch.branch;

CREATE TABLE twice_checked (id integer PRIMARY KEY, v integer);
INSERT INTO twice_checked VALUES (1, 1);
SELECT rowbranch.enable('twice_checked');
SELECT rowbranch.create_branch('breaking');
SET rowbranch.branch = 'breaking';
UPDATE twice_checked SET v = -1;
RESET rowbranch.branch;
SET enable_indexscan = off;
SET enable_bitmapscan = off;
ALTER TABLE twice_checked ADD CONSTRAINT z CHECK (v > 0), ADD CONSTRAINT c CHECK (v > 0), ADD CONSTRAINT y CHECK (v > 0), ADD CONSTRAINT b CHECK (v > 0), ADD CONSTRAINT x CHECK (v > 0);
RESET enable_bitmapscan;
RESET enable_indexscan;
SELECT rowbranch.drop_branch('breaking');
DROP TABLE twice_checked;

CREATE TABLE orders (id integer PRIMARY KEY, v integer CHECK (v > 0));
SELECT rowbranch.enable('orders');
SET track_functions = 'all';
BEGIN;
SELECT coalesce(sum(calls), 0) AS compared FROM pg_stat_xact_user_functions WHERE funcname = 'check_is_copied' \gset
ALTER TABLE orders ADD COLUMN counted integer;
SELECT sum(calls) - :compared AS compared_alone FROM pg_stat_xact_user_functions WHERE funcname = 'check_is_copied' \gset
ROLLBACK;
SELECT format('CREATE SCHEMA tenant_%1$s; CREATE TABLE tenant_%1$s.orders (id integer PRIMARY KEY, v integer CHECK (v > 0))', n) FROM generate_series(1, 5) n \gexec
BEGIN;
SELECT coalesce(sum(calls), 0) AS compared FROM pg_stat_xact_user_functions WHERE funcname = 'check_is_copied' \gset
ALTER TABLE orders ADD COLUMN counted integer;
SELECT :compared_alone > 0 AS compared, sum(calls) - :compared - :compared_alone AS more_beside_checks_of_the_same_name FROM pg_stat_xact_user_functions WHERE funcname = 'check_is_copied';
ROLLBACK;
BEGIN;
SELECT rowbranch.enable('tenant_1.orders'), rowbranch.enable('tenant_2.orders');
SELECT coalesce(sum(calls), 0) AS compared FROM pg_stat_xact_user_functions WHERE funcname = 'is_out_of_step' \gset
COMMENT ON TABLE tenant_3.orders IS 'no enabled table is out of step';
SELECT coalesce(sum(calls), 0) - :compared AS compared_whole_in_step FROM pg_stat_xact_user_functions WHERE funcname = 'is_out_of_step';
SELECT coalesce(sum(seq_scan + idx_scan), 0) AS scans FROM pg_stat_xact_sys_tables WHERE relid = 'pg_attrdef'::regclass \gset
SELECT count(*) AS out_of_step FROM rowbranch.tables_to_look_at(ARRAY(SELECT e FROM rowbranch.enabled e WHERE e.relid IN ('tenant_1.orders'::regclass, 'tenant_2.orders'::regclass)));
SELECT coalesce(sum(seq_scan + idx_scan), 0) - :scans AS reads_of_expressions_without_a_generated_column FROM pg_stat_xact_sys_tables WHERE relid = 'pg_attrdef'::regclass;
ALTER EVENT TRIGGER rowbranch_keep_in_step DISABLE;
ALTER TABLE tenant_1.orders ADD COLUMN late integer;
ALTER EVENT TRIGGER rowbranch_keep_in_step ENABLE ALWAYS;
SELECT coalesce(sum(calls), 0) AS compared FROM pg_stat_xact_user_functions WHERE funcname = 'is_out_of_step' \gset
COMMENT ON TABLE tenant_3.orders IS 'one enabled table is out of step';
SELECT sum(calls) - :compared AS compared_whole_out_of_step FROM pg_stat_xact_user_functions WHERE funcname = 'is_out_of_step';
ROLLBACK;
BEGIN;
SELECT format('ALTER TABLE tenant_%1$s.orders ADD COLUMN given integer DEFAULT 1, ADD COLUMN twice integer GENERATED ALWAYS AS (v * 2) STORED', n) FROM generate_series(1, 5) n \gexec
SET LOCAL enable_seqscan = off;
DISCARD PLANS;
CREATE TABLE without_expressions (id integer PRIMARY KEY);
CREATE FUNCTION pg_temp.expressions_read(OUT scans bigint, OUT fetched bigint) LANGUAGE sql AS $$
    SELECT seq_scan + idx_scan, seq_tup_read + idx_tup_fetch FROM pg_stat_xact_sys_tables WHERE relid = 'pg_attrdef'::regclass
$$;
SELECT rowbranch.enable('tenant_1.orders');
COMMENT ON TABLE tenant_5.orders IS 'the enabled tables are in the cache';
SELECT * FROM pg_temp.expressions_read() \gset
COMMENT ON TABLE tenant_5.orders IS 'one table with a generated column';
SELECT scans - :scans AS scans_beside_one, fetched - :fetched AS fetched_beside_one FROM pg_temp.expressions_read() \gset
SELECT rowbranch.enable('without_expressions');
COMMENT ON TABLE tenant_5.orders IS 'the enabled tables are in the cache';
SELECT * FROM pg_temp.expressions_read() \gset
COMMENT ON TABLE tenant_5.orders IS 'one more table without expressions';
SELECT scans - :scans - :scans_beside_one AS more_scans, fetched - :fetched - :fetched_beside_one AS more_expressions FROM pg_temp.expressions_read();
SELECT rowbranch.enable('tenant_2.orders'), rowbranch.enable('tenant_3.orders'), rowbranch.enable('tenant_4.orders');
COMMENT ON TABLE tenant_5.orders IS 'the enabled tables are in the cache';
SELECT * FROM pg_temp.expressions_read() \gset
COMMENT ON TABLE tenant_5.orders IS 'three more tables with a generated column';
SELECT :scans_beside_one AS scans_beside_one, scans - :scans - :scans_beside_one AS more_scans, fetched - :fetched - :fetched_beside_one AS more_expressions FROM pg_temp.expressions_read();
SET LOCAL enable_seqscan = on;
ANALYZE pg_catalog.pg_attrdef;
DISCARD PLANS;
COMMENT ON TABLE tenant_5.orders IS 'the plan is made while few tables have defaults';
SELECT * FROM pg_temp.expressions_read() \gset
COMMENT ON TABLE tenant_5.orders IS 'four tables with a generated column';
SELECT fetched - :fetched AS fetched_beside_four FROM pg_temp.expressions_read() \gset
ALTER EVENT TRIGGER rowbranch_keep_in_step DISABLE;
DO $$ BEGIN FOR n IN 1..200 LOOP EXECUTE format('CREATE TABLE not_enabled_%s (a integer DEFAULT 1, b integer DEFAULT 2)', n); END LOOP; END $$;
ALTER EVENT TRIGGER rowbranch_keep_in_step ENABLE ALWAYS;
SELECT * FROM pg_temp.expressions_read() \gset
COMMENT ON TABLE tenant_5.orders IS 'the same beside 200 tables with defaults that are not enabled';
SELECT fetched - :fetched - :fetched_beside_four AS more_expressions_beside_other_tables FROM pg_temp.expressions_read();
ROLLBACK;
RESET track_functions;
SELECT rowbranch.check_is_copied(held_by => 0, layer_check => 0) AS nothing_to_copy_from_a_dropped_check;
BEGIN;
ALTER TABLE tenant_3.orders DROP CONSTRAINT orders_v_check;
\! psql -X -q -At -v VERBOSITY=terse -c "SET lock_timeout = '300ms'" -c "ALTER TABLE orders ADD COLUMN note text" -c "CREATE TRIGGER unchanged BEFORE UPDATE ON orders FOR EACH ROW EXECUTE FUNCTION suppress_redundant_updates_trigger()" -c "ALTER TABLE orders ADD CONSTRAINT noted CHECK (note <> '')"
COMMIT;
SELECT * FROM checks_beside('orders');
DROP TABLE orders;
SELECT format('DROP TABLE tenant_%1$s.orders; DROP SCHEMA tenant_%1$s', n) FROM generate_series(1, 5) n \gexec

SELECT rowbranch.drop_branch('made_beside');
SELECT rowbranch.drop_branch('owning');
SELECT rowbranch.drop_branch('gate');

SELECT format('CREATE TABLE apart_%s (id integer PRIMARY KEY, v integer UNIQUE CHECK (v > 0))', n) FROM generate_series(1, 4) n \gexec
CREATE FUNCTION pg_temp.catalog_scans() RETURNS bigint LANGUAGE sql AS $$
    SELECT sum(seq_scan) FROM pg_stat_xact_sys_tables WHERE relid IN ('pg_class'::regclass, 'pg_attribute'::regclass, 'pg_depend'::regclass)
$$;
CREATE FUNCTION pg_temp.catalog_rows_scanned() RETURNS bigint LANGUAGE sql AS $$
    SELECT sum(seq_tup_read) FROM pg_stat_xact_sys_tables WHERE relid IN ('pg_class'::regclass, 'pg_attribute'::regclass, 'pg_depend'::regclass)
$$;
SELECT rowbranch.enable('apart_1');
DISCARD PLANS;
BEGIN;
SELECT pg_temp.catalog_rows_scanned() AS scanned \gset
COMMENT ON TABLE apart_4 IS 'the catalogs are read by their indexes';
SELECT pg_temp.catalog_rows_scanned() - :scanned < 100 AS reads_by_index;
COMMIT;
SET enable_indexscan = off;
SET enable_bitmapscan = off;
DISCARD PLANS;
BEGIN;
SELECT pg_temp.catalog_scans() AS scans \gset
COMMENT ON TABLE apart_4 IS 'no index is read';
SELECT pg_temp.catalog_scans() - :scans AS scans_beside_one \gset
COMMIT;
SELECT rowbranch.enable('apart_2'), rowbranch.enable('apart_3');
DISCARD PLANS;
BEGIN;
SELECT pg_temp.catalog_scans() AS scans \gset
COMMENT ON TABLE apart_4 IS 'the same beside two more enabled tables';
SELECT :scans_beside_one > 0 AS scanned, pg_temp.catalog_scans() - :scans - :scans_beside_one AS more_scans;
COMMIT;
RESET enable_bitmapscan;
RESET enable_indexscan;
DROP TABLE apart_1, apart_2, apart_3, apart_4;

DROP TABLE bound, plain_bound, gains, owned, gated, plain_gated;
DROP FUNCTION is_let_in(integer), tried(text), on_both(text), checks_beside(regclass), is_wide(cidr), names_the_role(integer);
DROP ROLE regress_rb_bound, regress_rb_checker, regress_rb_outside;
\set VERBOSITY default
\set SHOW_CONTEXT errors
