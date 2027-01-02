\set VERBOSITY terse
SELECT current_user AS boot, current_database() AS home \gset
CREATE ROLE regress_rb_migrator;
CREATE DATABASE regress_rb_columns;
\c regress_rb_columns :boot
\setenv PGDATABASE regress_rb_columns
CREATE EXTENSION pg_rowbranch;
GRANT USAGE ON SCHEMA rowbranch TO regress_rb_migrator;
GRANT CREATE ON SCHEMA public TO regress_rb_migrator;
CREATE FUNCTION columns_of(tbl regclass) RETURNS TABLE (name name, type text, generated "char", not_null boolean)
LANGUAGE sql AS $$
    SELECT attname, format_type(atttypid, atttypmod), attgenerated, attnotnull
      FROM pg_attribute WHERE attrelid = tbl AND attnum > 0 AND NOT attisdropped ORDER BY attnum
$$;
CREATE FUNCTION columns_not_in_step(tbl regclass) RETURNS bigint
LANGUAGE sql AS $$
    SELECT count(*)
      FROM rowbranch.enabled e
     CROSS JOIN LATERAL (VALUES (e.history, 5), (e.layer, 2), (e.layer_history, 7)) AS relation_beside(relid, fixed)
     CROSS JOIN LATERAL rowbranch.columns_out_of_step(e.relid, relation_beside.relid, relation_beside.fixed)
     WHERE e.relid = tbl
$$;
CREATE FUNCTION not_null_beside(tbl regclass) RETURNS TABLE (relation text, not_null text)
LANGUAGE sql AS $$
    SELECT substring(a.attrelid::regclass::text from '\.([a-z]+_)'), string_agg(a.attname, ', ' ORDER BY a.attnum)
      FROM rowbranch.enabled e
      JOIN pg_attribute a ON a.attrelid IN (e.history, e.layer, e.layer_history)
     WHERE e.relid = tbl AND a.attnum > 0 AND NOT a.attisdropped AND a.attnotnull AND a.attname NOT LIKE 'rb\_%'
     GROUP BY 1 ORDER BY 1
$$;

CREATE TABLE lone (id integer PRIMARY KEY, v integer NOT NULL, spare text);
INSERT INTO lone VALUES (1, 10, 'a'), (2, 20, 'b');
SELECT rowbranch.enable('lone');
UPDATE lone SET v = 11 WHERE id = 1;
ALTER TABLE lone ALTER COLUMN v TYPE bigint USING v + 1000;
ALTER TABLE lone ADD COLUMN twice bigint GENERATED ALWAYS AS (v * 2) STORED;
ALTER TABLE lone ALTER COLUMN spare TYPE varchar(20);
ALTER TABLE lone ADD COLUMN counted integer GENERATED ALWAYS AS IDENTITY;
ALTER TABLE lone SET UNLOGGED;
CREATE ACCESS METHOD regress_rb_second_heap TYPE TABLE HANDLER heap_tableam_handler;
ALTER TABLE lone SET ACCESS METHOD regress_rb_second_heap;
UPDATE lone SET v = v + 1 WHERE id = 2;
SELECT * FROM lone ORDER BY id;
SELECT columns_not_in_step('lone');
ALTER TABLE lone DROP COLUMN counted;
SELECT columns_not_in_step('lone');
ALTER TABLE lone DROP CONSTRAINT lone_pkey;
BEGIN ISOLATION LEVEL REPEATABLE READ;
ALTER TABLE lone ALTER COLUMN id TYPE bigint;
ROLLBACK;
BEGIN ISOLATION LEVEL REPEATABLE READ;
ALTER TABLE lone RENAME COLUMN spare TO rb_spare;
ROLLBACK;
SELECT * FROM columns_of('lone');
BEGIN;
ALTER TABLE lone SET ACCESS METHOD heap;
SELECT rowbranch.create_branch('inside');
UPDATE lone SET v = 99 WHERE id = 1;
COMMIT;
SET rowbranch.branch = 'inside';
SELECT id, v FROM lone ORDER BY id;
RESET rowbranch.branch;
CREATE DOMAIN positive AS bigint CHECK (VALUE > 0);
BEGIN;
UPDATE lone SET v = 50 WHERE id = 1;
ALTER TABLE lone ADD COLUMN thrice positive;
ROLLBACK;
BEGIN;
UPDATE lone SET v = 50 WHERE id = 1;
ALTER TABLE lone DROP COLUMN twice, ADD COLUMN thrice positive;
SELECT rowbranch.create_branch('remade');
UPDATE lone SET v = 99 WHERE id = 1;
COMMIT;
SET rowbranch.branch = 'remade';
SELECT id, v FROM lone ORDER BY id;
RESET rowbranch.branch;
SELECT name FROM rowbranch.branches() ORDER BY name;
SELECT rowbranch.create_branch('after');
UPDATE lone SET v = 5 WHERE id = 1;
SET rowbranch.branch = 'after';
SELECT id, v, twice FROM lone ORDER BY id;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('after');

CREATE TYPE shade AS ENUM ('dark', 'light');
CREATE CAST (integer AS date) WITHOUT FUNCTION;
CREATE TABLE alone (id integer PRIMARY KEY, n text, tone text, page xml, day integer);
INSERT INTO alone VALUES (1, '10', 'dark', NULL, 1), (2, 'none', 'light', NULL, 2), (3, 'none', 'red', NULL, 3);
SELECT rowbranch.enable('alone');
ALTER TABLE alone SET UNLOGGED;
UPDATE alone SET n = '20' WHERE id = 2;
DELETE FROM alone WHERE id = 3;
ALTER TABLE alone ALTER COLUMN n TYPE integer USING n::integer;
ALTER TABLE alone ALTER COLUMN tone TYPE shade USING tone::shade, ADD CONSTRAINT not_too_many CHECK (n < 50);
SELECT columns_not_in_step('alone');
BEGIN;
ALTER TABLE alone ALTER COLUMN page TYPE text;
SELECT rowbranch.create_branch('beside_text');
COMMIT;
UPDATE alone SET n = 21, tone = 'dark' WHERE id = 2;
SET rowbranch.branch = 'beside_text';
SELECT * FROM alone ORDER BY id;
RESET rowbranch.branch;
SELECT * FROM alone ORDER BY id;
ALTER TABLE alone ALTER COLUMN day TYPE date USING day::date;
SELECT rowbranch.drop_branch('beside_text');
ALTER TABLE alone ALTER COLUMN day TYPE date USING day::date;
SELECT id, day FROM alone ORDER BY id;
DROP CAST (integer AS date);

CREATE TABLE stock (id integer PRIMARY KEY, qty integer NOT NULL);
INSERT INTO stock VALUES (1, 10), (2, 20), (3, 30);
SELECT rowbranch.enable('stock');
SELECT rowbranch.create_branch('dev');
UPDATE stock SET qty = 21 WHERE id = 2;
SET rowbranch.branch = 'dev';
UPDATE stock SET qty = 31 WHERE id = 3;
RESET rowbranch.branch;
ALTER TABLE stock ADD COLUMN note text DEFAULT 'none', ADD COLUMN seen timestamptz NOT NULL DEFAULT '2026-01-01 00:00+00', ADD COLUMN tag varchar(10) COLLATE "C", ADD COLUMN spare integer;
ALTER TABLE stock RENAME COLUMN qty TO amount;
SELECT columns_not_in_step('stock');
UPDATE stock SET note = 'main' WHERE id = 1;
SELECT id, amount, note, seen = '2026-01-01 00:00+00' AS seen_is_the_default, tag, spare FROM stock ORDER BY id;
SET rowbranch.branch = 'dev';
SELECT id, amount, note, seen = '2026-01-01 00:00+00' AS seen_is_the_default, tag, spare FROM stock ORDER BY id;
UPDATE stock SET note = 'dev', spare = 5 WHERE id = 3;
INSERT INTO stock (id, amount) VALUES (4, 40);
\set VERBOSITY sqlstate
INSERT INTO stock (id, amount, seen) VALUES (5, 50, NULL);
\set VERBOSITY terse
SELECT id, amount, note, seen = '2026-01-01 00:00+00' AS seen_is_the_default, tag, spare FROM stock ORDER BY id;
RESET rowbranch.branch;
SELECT tbl, pk, op, new_row - 'seen' AS new_row FROM rowbranch.diff('dev') ORDER BY pk;
SELECT rowbranch.merge('dev');
SELECT id, amount, note, seen = '2026-01-01 00:00+00' AS seen_is_the_default, tag, spare FROM stock ORDER BY id;

CREATE TABLE bare (id integer PRIMARY KEY);
SELECT rowbranch.enable('bare');
SELECT rowbranch.copy_missing_value('stock', 2, 'bare', 1);
\set VERBOSITY sqlstate
SELECT rowbranch.copy_missing_value('stock', 3, layer, 4) FROM rowbranch.enabled WHERE relid = 'stock'::regclass;
\set VERBOSITY terse
SET rowbranch.branch = 'dev';
INSERT INTO bare VALUES (1);
RESET rowbranch.branch;
ALTER TABLE bare ADD COLUMN must integer NOT NULL;
SELECT * FROM columns_of('bare');

UPDATE stock SET amount = 22 WHERE id = 2;
SET rowbranch.branch = 'dev';
UPDATE stock SET amount = 32 WHERE id = 3;
RESET rowbranch.branch;
ALTER TABLE stock ALTER COLUMN amount TYPE integer USING amount + 1000;
ALTER TABLE stock ALTER COLUMN amount TYPE bigint;
ALTER TABLE stock ALTER COLUMN tag TYPE varchar(20);
ALTER TABLE stock ALTER COLUMN tag TYPE varchar(10);
ALTER TABLE stock ALTER COLUMN tag TYPE varchar(20) COLLATE "POSIX";
SELECT columns_not_in_step('stock');
SET rowbranch.branch = 'dev';
UPDATE stock SET tag = 'longer than ten' WHERE id = 3;
SELECT id, tag FROM stock WHERE tag IS NOT NULL;
RESET rowbranch.branch;
\set VERBOSITY sqlstate
DO $$ BEGIN EXECUTE (SELECT format('ALTER TABLE %s ALTER COLUMN amount TYPE numeric', layer) FROM rowbranch.enabled WHERE relid = 'stock'::regclass); END $$;
\set VERBOSITY terse
CREATE TABLE named (code varchar(10) PRIMARY KEY, v integer);
SELECT rowbranch.enable('named');
ALTER TABLE named ALTER COLUMN code TYPE text;
ALTER TABLE named ALTER COLUMN code TYPE char(10);
ALTER TABLE stock DROP COLUMN id;
ALTER TABLE stock ADD COLUMN twice integer GENERATED ALWAYS AS (amount * 2) STORED;
ALTER TABLE stock DROP COLUMN twice;
ALTER TABLE stock ADD COLUMN rb_mine integer, ADD COLUMN beyond integer DEFAULT 1;
ALTER TABLE stock RENAME COLUMN spare TO rb_spare;
ALTER TABLE stock DROP CONSTRAINT stock_pkey;
ALTER TABLE stock SET UNLOGGED;
BEGIN;
ALTER TABLE stock SET ACCESS METHOD regress_rb_second_heap;
UPDATE stock SET amount = 99 WHERE id = 1;
COMMIT;
SET session_replication_role = replica;
ALTER TABLE stock ALTER COLUMN amount TYPE integer USING amount + 1000;
ALTER TABLE stock RENAME COLUMN spare TO rb_spare;
CREATE TABLE stock_child () INHERITS (stock);
RESET session_replication_role;
BEGIN ISOLATION LEVEL REPEATABLE READ;
ALTER TABLE stock ADD COLUMN late integer;
ROLLBACK;
ALTER TABLE stock DROP COLUMN tag;
ALTER TABLE stock ADD COLUMN back integer DEFAULT 3;
SELECT * FROM columns_of('stock');
SELECT columns_not_in_step('stock');
UPDATE stock SET amount = 23 WHERE id = 2;
SET rowbranch.branch = 'dev';
UPDATE stock SET spare = 6 WHERE id = 1;
SELECT id, amount, note, spare, back FROM stock ORDER BY id;
RESET rowbranch.branch;
SELECT tbl, pk, op, new_row - 'seen' AS new_row FROM rowbranch.diff('dev') ORDER BY pk;
SELECT rowbranch.merge('dev');
SELECT id, amount, note, spare, back FROM stock ORDER BY id;

CREATE TABLE made (id integer PRIMARY KEY, v integer, s integer GENERATED ALWAYS AS (v * 2) STORED, w integer GENERATED ALWAYS AS (v * 2) VIRTUAL);
INSERT INTO made VALUES (1, 10), (2, 20), (3, 30);
SELECT rowbranch.enable('made');
SELECT rowbranch.create_branch('kept');
UPDATE made SET v = 21 WHERE id = 2;
SET rowbranch.branch = 'kept';
UPDATE made SET v = 31 WHERE id = 3;
RESET rowbranch.branch;
ALTER TABLE made ALTER COLUMN s SET EXPRESSION AS (v * 3);
ALTER TABLE made ALTER COLUMN w SET EXPRESSION AS (v * 3);
ALTER TABLE made ALTER COLUMN w TYPE bigint;
ALTER TABLE made ALTER COLUMN s DROP EXPRESSION;
ALTER TABLE made RENAME COLUMN v TO base;
SET rowbranch.branch = 'kept';
SELECT * FROM made ORDER BY id;
RESET rowbranch.branch;
ALTER TABLE made DROP COLUMN base CASCADE;
SELECT columns_not_in_step('made');
SET rowbranch.branch = 'kept';
SELECT made FROM made ORDER BY id;
RESET rowbranch.branch;
CREATE TABLE ungated (id integer PRIMARY KEY, v integer, half integer GENERATED ALWAYS AS (v / 2) VIRTUAL);
INSERT INTO ungated VALUES (1, 10);
ALTER EVENT TRIGGER rowbranch_keep_in_step DISABLE;
SELECT rowbranch.enable('ungated');
ALTER EVENT TRIGGER rowbranch_keep_in_step ENABLE ALWAYS;
UPDATE ungated SET v = 20 WHERE id = 1;
SET rowbranch.branch = 'kept';
INSERT INTO ungated VALUES (2, 30);
SELECT * FROM ungated ORDER BY id;
RESET rowbranch.branch;
CREATE TABLE ended (id integer PRIMARY KEY, label text, v integer, tail text GENERATED ALWAYS AS (label || '!') VIRTUAL NOT NULL, half integer GENERATED ALWAYS AS (v / 2) VIRTUAL);
INSERT INTO ended VALUES (1, 'a', 10), (2, 'b', 20);
SELECT rowbranch.enable('ended');
UPDATE ended SET label = 'z' WHERE id = 1;
SET rowbranch.branch = 'kept';
UPDATE ended SET label = 'w' WHERE id = 2;
RESET rowbranch.branch;
ALTER TABLE ended ADD COLUMN n integer DEFAULT 4, ALTER COLUMN half SET EXPRESSION AS (v + n);
ALTER TABLE ended ALTER COLUMN tail SET EXPRESSION AS (nullif(label, 'a') || '!');
ALTER TABLE ended ALTER COLUMN tail SET EXPRESSION AS (nullif(label, 'w') || '!');
SET rowbranch.branch = 'kept';
SELECT * FROM ended ORDER BY id;
RESET rowbranch.branch;
ALTER TABLE ended ALTER COLUMN tail SET EXPRESSION AS (nullif(label, 'w') || '!'), ALTER COLUMN tail DROP NOT NULL;
SET rowbranch.branch = 'kept';
SELECT id, label, tail FROM ended ORDER BY id;
RESET rowbranch.branch;
CREATE TABLE capped (id integer PRIMARY KEY, v integer, w integer GENERATED ALWAYS AS (v) VIRTUAL, CONSTRAINT w_limit CHECK (w < 100));
INSERT INTO capped VALUES (1, 1);
SELECT rowbranch.enable('capped');
SET rowbranch.branch = 'kept';
INSERT INTO capped VALUES (2, 60);
RESET rowbranch.branch;
DO $$
BEGIN
  ALTER TABLE capped ALTER COLUMN w SET EXPRESSION AS (v * 2);
  RAISE NOTICE 'taken';
EXCEPTION WHEN check_violation OR feature_not_supported THEN
  RAISE NOTICE 'refused';
END $$;
SET rowbranch.branch = 'kept';
SELECT * FROM capped ORDER BY id;
RESET rowbranch.branch;
CREATE TABLE passed (id integer PRIMARY KEY, v integer, q integer GENERATED ALWAYS AS (v + 1) VIRTUAL NOT NULL);
INSERT INTO passed VALUES (1, 5);
SELECT rowbranch.enable('passed');
INSERT INTO passed VALUES (2, 0);
UPDATE passed SET v = 7 WHERE id = 2;
SELECT rowbranch.create_branch('late');
ALTER TABLE passed ALTER COLUMN q SET EXPRESSION AS (100 / v);
SET rowbranch.branch = 'late';
SELECT * FROM passed ORDER BY id;
RESET rowbranch.branch;
UPDATE passed SET v = 9 WHERE id = 1;
ALTER TABLE passed ALTER COLUMN q SET EXPRESSION AS (100 / (v - 5));
SELECT rowbranch.drop_branch('late');
CREATE TABLE refilled (id integer PRIMARY KEY, a integer, b integer);
INSERT INTO refilled VALUES (1, 10, 100);
SELECT rowbranch.enable('refilled');
SET rowbranch.branch = 'kept';
UPDATE refilled SET a = 11 WHERE id = 1;
RESET rowbranch.branch;
ALTER EVENT TRIGGER rowbranch_keep_in_step DISABLE;
ALTER TABLE refilled DROP COLUMN b;
ALTER TABLE refilled RENAME COLUMN a TO b;
ALTER EVENT TRIGGER rowbranch_keep_in_step ENABLE ALWAYS;
COMMENT ON TABLE refilled IS 'the next command of the database';
SET rowbranch.branch = 'kept';
SELECT * FROM refilled;
RESET rowbranch.branch;
CREATE TABLE exchanged (id integer PRIMARY KEY, a integer, b integer);
INSERT INTO exchanged VALUES (1, 10, 100);
SELECT rowbranch.enable('exchanged');
SET rowbranch.branch = 'kept';
UPDATE exchanged SET a = 11 WHERE id = 1;
RESET rowbranch.branch;
ALTER EVENT TRIGGER rowbranch_keep_in_step DISABLE;
ALTER TABLE exchanged RENAME COLUMN a TO spare;
ALTER TABLE exchanged RENAME COLUMN b TO a;
ALTER TABLE exchanged RENAME COLUMN spare TO b;
ALTER EVENT TRIGGER rowbranch_keep_in_step ENABLE ALWAYS;
COMMENT ON TABLE exchanged IS 'the next command of the database';
SET rowbranch.branch = 'kept';
SELECT * FROM exchanged;
RESET rowbranch.branch;

CREATE TABLE recast (id integer PRIMARY KEY, v integer, pair integer[] GENERATED ALWAYS AS (ARRAY[v]) VIRTUAL);
INSERT INTO recast VALUES (1, 1), (2, 2);
SELECT rowbranch.enable('recast');
SET rowbranch.branch = 'kept';
UPDATE recast SET v = 5 WHERE id = 1;
RESET rowbranch.branch;
ALTER TABLE recast ALTER COLUMN pair SET EXPRESSION AS (ARRAY[v, 2]::bigint[]::integer[]);
SET rowbranch.branch = 'kept';
SELECT * FROM recast ORDER BY id;
RESET rowbranch.branch;

CREATE TABLE summed (id integer PRIMARY KEY, v float8, more float8 GENERATED ALWAYS AS (v * 2) VIRTUAL);
INSERT INTO summed VALUES (1, 0), (2, 0);
SELECT rowbranch.enable('summed');
SET rowbranch.branch = 'kept';
UPDATE summed SET v = 0 WHERE id = 2;
RESET rowbranch.branch;
SET extra_float_digits = 0;
ALTER TABLE summed ALTER COLUMN more SET EXPRESSION AS (v + '0.30000000000000004'::float8);
RESET extra_float_digits;
SET rowbranch.branch = 'kept';
SELECT id, more = '0.30000000000000004'::float8 AS as_the_statement_says FROM summed ORDER BY id;
RESET rowbranch.branch;
SET extra_float_digits = 0;
ALTER TABLE summed ALTER COLUMN more SET EXPRESSION AS (v + '0.3'::float8);
RESET extra_float_digits;
SET rowbranch.branch = 'kept';
SELECT id, more = '0.3'::float8 AS as_the_statement_says FROM summed ORDER BY id;
RESET rowbranch.branch;

CREATE TABLE holed (id integer PRIMARY KEY, gone text, v integer NOT NULL, word varchar(5) COLLATE "C", half integer GENERATED ALWAYS AS (v / 2) VIRTUAL);
INSERT INTO holed VALUES (1, 'x', 10, 'a'), (2, 'y', 20, 'b'), (5, 'z', 50, 'e');
ALTER TABLE holed DROP COLUMN gone;
ALTER TABLE holed ADD COLUMN doubled integer GENERATED ALWAYS AS (v * 2) STORED;
SELECT rowbranch.enable('holed');
ALTER TABLE holed DROP COLUMN doubled;
SELECT columns_not_in_step('holed');
SELECT * FROM not_null_beside('holed');
SELECT rowbranch.create_branch('through');
UPDATE holed SET v = 11 WHERE id = 1;
SET rowbranch.branch = 'through';
UPDATE holed SET word = 'B' WHERE id = 2;
SELECT holed FROM holed ORDER BY id;
SELECT id FROM holed WHERE holed IS NOT NULL ORDER BY id;
\set VERBOSITY sqlstate
INSERT INTO holed (id, word) VALUES (3, 'c');
\set VERBOSITY terse
INSERT INTO holed VALUES (5, 500, 'x') ON CONFLICT (id) DO UPDATE SET v = EXCLUDED.v, word = holed.word || EXCLUDED.word RETURNING *;
INSERT INTO holed VALUES (2, 200, 'y'), (6, 60, 'f'), (6, 61, 'ff') ON CONFLICT DO NOTHING RETURNING *;
COPY holed FROM stdin;
7	70	g
\.
DELETE FROM holed WHERE id = 5 RETURNING *;
RESET rowbranch.branch;
SELECT tbl, pk, op, new_row FROM rowbranch.diff('through') ORDER BY pk;
SELECT rowbranch.merge('through');
SELECT * FROM holed ORDER BY id;
CREATE TABLE worded (gone integer, word text COLLATE "POSIX" PRIMARY KEY);
ALTER TABLE worded DROP COLUMN gone;
SELECT rowbranch.enable('worded');
SELECT columns_not_in_step('worded');

CREATE TABLE loosened (id integer PRIMARY KEY, v integer NOT NULL, w integer, x integer);
INSERT INTO loosened VALUES (1, 10, 0, 0), (2, 20, 0, 0), (3, 30, NULL, 0);
SELECT rowbranch.enable('loosened');
SELECT * FROM not_null_beside('loosened');
ALTER TABLE loosened ALTER COLUMN v DROP NOT NULL;
SELECT * FROM not_null_beside('loosened');
UPDATE loosened SET v = NULL WHERE id = 1;
SELECT rowbranch.create_branch('nulled');
UPDATE loosened SET v = 5 WHERE id = 1;
UPDATE loosened SET w = 3 WHERE id = 3;
SET rowbranch.branch = 'nulled';
SELECT count(*) AS rows_with_null FROM loosened WHERE v IS NULL;
UPDATE loosened SET x = 1 WHERE id = 1;
UPDATE loosened SET v = NULL, x = NULL WHERE id = 2;
SELECT * FROM loosened ORDER BY id;
RESET rowbranch.branch;
ALTER TABLE loosened ALTER COLUMN w SET NOT NULL;
ALTER TABLE loosened ALTER COLUMN x SET NOT NULL;
\set VERBOSITY sqlstate
ALTER TABLE loosened ALTER COLUMN w SET NOT NULL;
ALTER TABLE loosened ALTER COLUMN x SET NOT NULL;
\set VERBOSITY terse
SELECT * FROM not_null_beside('loosened');
SET rowbranch.branch = 'nulled';
UPDATE loosened SET x = 2 WHERE id = 2;
RESET rowbranch.branch;
\set VERBOSITY sqlstate
BEGIN ISOLATION LEVEL REPEATABLE READ;
ALTER TABLE loosened ALTER COLUMN x SET NOT NULL;
ROLLBACK;
\set VERBOSITY terse
ALTER TABLE loosened ALTER COLUMN x SET NOT NULL;
SELECT * FROM not_null_beside('loosened');
SET rowbranch.branch = 'nulled';
\set VERBOSITY sqlstate
UPDATE loosened SET x = NULL WHERE id = 3;
\set VERBOSITY terse
SELECT * FROM loosened ORDER BY id;
RESET rowbranch.branch;
ALTER TABLE loosened ADD COLUMN rb_y integer, ALTER COLUMN v SET NOT NULL;
CREATE TABLE raced (id integer PRIMARY KEY, w integer);
INSERT INTO raced VALUES (1, 0);
SELECT rowbranch.enable('raced');
UPDATE raced SET w = NULL;
BEGIN;
SELECT rowbranch.create_branch('racing');
\! psql -X -q -At -v VERBOSITY=sqlstate -c "UPDATE raced SET w = 4" -c "SET lock_timeout = '300ms'" -c "ALTER TABLE raced ALTER COLUMN w SET NOT NULL"
ROLLBACK;
ALTER TABLE raced ALTER COLUMN w SET NOT NULL;
SELECT * FROM not_null_beside('raced');
CREATE TABLE emptied (id integer PRIMARY KEY, w integer, x integer, part integer GENERATED ALWAYS AS (100 / x) VIRTUAL);
INSERT INTO emptied VALUES (1, 1, 1), (2, 2, 2), (3, 3, 3);
SELECT rowbranch.enable('emptied');
SELECT rowbranch.create_branch('emptying');
SET rowbranch.branch = 'emptying';
UPDATE emptied SET w = NULL, x = 0 WHERE id = 2;
DELETE FROM emptied WHERE id = 2;
UPDATE emptied SET x = 4 WHERE id = 3;
RESET rowbranch.branch;
ALTER EVENT TRIGGER rowbranch_keep_in_step DISABLE;
ALTER TABLE emptied ALTER COLUMN w SET NOT NULL;
ALTER EVENT TRIGGER rowbranch_keep_in_step ENABLE ALWAYS;
SELECT '/tmp/rowbranch_columns_' || pg_backend_pid() AS scratch \gset
\setenv ROWBRANCH_SCRATCH :scratch
SET rowbranch.branch = 'emptying';
BEGIN;
UPDATE emptied SET w = NULL WHERE id = 3;
\! psql -X -q -At -v VERBOSITY=terse -c "COMMENT ON TABLE emptied IS 'followed late'" > $ROWBRANCH_SCRATCH.followed 2>&1 &
DO $$ BEGIN FOR attempt IN 1..100 LOOP EXIT WHEN EXISTS (SELECT 1 FROM pg_locks WHERE NOT granted); PERFORM pg_sleep(0.05); END LOOP; END $$;
COMMIT;
\! for i in $(seq 100); do test -s $ROWBRANCH_SCRATCH.followed && break; sleep 0.1; done; cat $ROWBRANCH_SCRATCH.followed; rm -f $ROWBRANCH_SCRATCH.*
UPDATE emptied SET w = 4 WHERE id = 3;
RESET rowbranch.branch;
ALTER TABLE emptied ALTER COLUMN part SET NOT NULL;
BEGIN ISOLATION LEVEL REPEATABLE READ;
ALTER TABLE emptied RENAME COLUMN w TO worth;
COMMIT;
SET rowbranch.branch = 'emptying';
UPDATE emptied SET worth = NULL WHERE id = 1;
UPDATE emptied SET x = NULL WHERE id = 1;
INSERT INTO emptied (id, worth, x) VALUES (2, 2, 2);
SELECT * FROM emptied ORDER BY id;
RESET rowbranch.branch;
ALTER TABLE emptied ALTER COLUMN part SET EXPRESSION AS (nullif(x, 4));
ALTER TABLE emptied ALTER COLUMN worth DROP NOT NULL;
SET rowbranch.branch = 'emptying';
UPDATE emptied SET worth = NULL WHERE id = 1;
RESET rowbranch.branch;
CREATE TYPE pair AS (a integer, b integer);
CREATE TABLE unproven (id integer PRIMARY KEY, w integer, x integer, p pair);
SELECT rowbranch.enable('unproven');
INSERT INTO unproven VALUES (1, NULL, 0, ROW(NULL, NULL)), (2, 0, 0, ROW(1, NULL));
SELECT rowbranch.create_branch('unproved');
SELECT rowbranch.create_tag('unproven_before');
ALTER TABLE unproven ADD CONSTRAINT unproven_w NOT NULL w NOT VALID;
UPDATE unproven SET w = 0, p = ROW(1, 1) WHERE id = 1;
SET rowbranch.branch = 'unproved';
UPDATE unproven SET w = 1 WHERE id = 1;
RESET rowbranch.branch;
ALTER TABLE unproven ALTER COLUMN x SET NOT NULL, ALTER COLUMN p SET NOT NULL;
SELECT * FROM not_null_beside('unproven');
ALTER TABLE unproven VALIDATE CONSTRAINT unproven_w;
SELECT rowbranch.drop_branch('unproved');
ALTER TABLE unproven VALIDATE CONSTRAINT unproven_w;
SELECT rowbranch.drop_tag('unproven_before');
SET rowbranch.branch = 'unproved';
ALTER TABLE unproven VALIDATE CONSTRAINT unproven_w;
RESET rowbranch.branch;
BEGIN ISOLATION LEVEL REPEATABLE READ;
ALTER TABLE unproven ALTER COLUMN x DROP NOT NULL;
COMMIT;
SELECT * FROM not_null_beside('unproven');
CREATE TABLE unproven_at_enable (id integer PRIMARY KEY, w integer);
ALTER TABLE unproven_at_enable ADD CONSTRAINT unproven_at_enable_w NOT NULL w NOT VALID;
SELECT rowbranch.enable('unproven_at_enable');
SELECT * FROM not_null_beside('unproven_at_enable');

CREATE TABLE parent (id integer, v integer);
CREATE TABLE kid (PRIMARY KEY (id)) INHERITS (parent);
INSERT INTO kid VALUES (1, 10);
SELECT rowbranch.enable('kid');
CREATE TYPE shape AS (id integer, v integer);
CREATE TABLE typed OF shape (PRIMARY KEY (id));
INSERT INTO typed VALUES (1, 10);
SELECT rowbranch.enable('typed');
SELECT rowbranch.create_branch('reached');
UPDATE kid SET v = 11;
UPDATE typed SET v = 11;
ALTER TABLE parent ADD COLUMN extra integer DEFAULT 7;
ALTER TABLE parent ALTER COLUMN v TYPE bigint;
ALTER TYPE shape ADD ATTRIBUTE more integer CASCADE;
ALTER TYPE shape RENAME ATTRIBUTE more TO much CASCADE;
ALTER TYPE shape ALTER ATTRIBUTE v TYPE bigint CASCADE;
ALTER TYPE shape ALTER ATTRIBUTE id TYPE oid CASCADE;
CREATE TYPE mood AS ENUM ('calm');
ALTER TABLE kid ADD COLUMN felt mood;
DROP TYPE mood CASCADE;
SET rowbranch.branch = 'reached';
SELECT * FROM kid;
SELECT * FROM typed;
RESET rowbranch.branch;
SELECT columns_not_in_step('kid') AS kid, columns_not_in_step('typed') AS typed;

SET ROLE regress_rb_migrator;
CREATE TABLE owned (id integer PRIMARY KEY, v integer);
INSERT INTO owned VALUES (1, 10);
SELECT rowbranch.enable('owned');
CREATE FUNCTION stamp() RETURNS text LANGUAGE plpgsql STABLE AS $$
BEGIN
    RAISE NOTICE 'the default is computed as %', current_user;
    RETURN 'stamped';
END
$$;
UPDATE owned SET v = 11;
ALTER TABLE owned ADD COLUMN mark text DEFAULT stamp();
ALTER TABLE owned RENAME COLUMN v TO amount;
ALTER TABLE owned ALTER COLUMN amount TYPE bigint;
CREATE FUNCTION weight() RETURNS integer LANGUAGE plpgsql IMMUTABLE AS $$
BEGIN
    RAISE NOTICE 'the generation expression is computed as %', current_user;
    RETURN 2;
END
$$;
CREATE TABLE weighed (id integer PRIMARY KEY, v integer, heavy integer GENERATED ALWAYS AS (v * weight()) STORED);
SELECT rowbranch.enable('weighed');
CREATE TABLE weighed_holed (id integer PRIMARY KEY, gone integer, v integer, heavy integer GENERATED ALWAYS AS (v * weight()) STORED);
ALTER TABLE weighed_holed DROP COLUMN gone;
SELECT rowbranch.enable('weighed_holed');
RESET ROLE;
SELECT columns_not_in_step('weighed_holed');
SELECT rowbranch.create_branch('weighing');
SET ROLE regress_rb_migrator;
SET rowbranch.branch = 'weighing';
INSERT INTO weighed_holed VALUES (1, 10) RETURNING *;
RESET rowbranch.branch;
RESET ROLE;
CREATE TABLE limited (id integer PRIMARY KEY, v integer);
SELECT rowbranch.enable('limited');
CREATE TABLE enabled_later (id integer PRIMARY KEY);
ALTER EVENT TRIGGER rowbranch_keep_in_step DISABLE;
ALTER TABLE limited ADD CONSTRAINT below_fifty CHECK (v < 50);
ALTER EVENT TRIGGER rowbranch_keep_in_step ENABLE ALWAYS;
SELECT rowbranch.enable('enabled_later');
SET rowbranch.branch = 'weighing';
INSERT INTO limited VALUES (1, 99);
RESET rowbranch.branch;
CREATE TABLE swapped (id integer PRIMARY KEY, a text, v integer);
INSERT INTO swapped VALUES (1, 'x', 0);
SELECT rowbranch.enable('swapped');
ALTER EVENT TRIGGER rowbranch_keep_in_step DISABLE;
ALTER TABLE swapped ALTER COLUMN a TYPE integer USING 5;
ALTER TABLE swapped DROP COLUMN a;
ALTER EVENT TRIGGER rowbranch_keep_in_step ENABLE ALWAYS;
CREATE TABLE elsewhere (i integer);
UPDATE swapped SET v = 1 WHERE id = 1;
SELECT id, v FROM swapped;
SET rowbranch.branch = 'reached';
SELECT * FROM owned;
RESET rowbranch.branch;

SELECT rowbranch.drop_branch(name) FROM rowbranch.branches() WHERE name <> 'main' ORDER BY name;
SET ROLE regress_rb_migrator;
ALTER TABLE weighed_holed ALTER COLUMN heavy SET EXPRESSION AS (v * weight() * 10);
RESET ROLE;
SELECT columns_not_in_step('weighed_holed');
SELECT rowbranch.create_branch('weighing');
SET ROLE regress_rb_migrator;
SET rowbranch.branch = 'weighing';
INSERT INTO weighed_holed VALUES (2, 20) RETURNING *;
RESET rowbranch.branch;
RESET ROLE;
SELECT rowbranch.drop_branch('weighing');
ALTER TABLE stock ALTER COLUMN amount TYPE bigint USING amount + 1000, DROP COLUMN note;
SELECT columns_not_in_step('stock');
UPDATE stock SET amount = amount + 1 WHERE id = 1;
SELECT id, amount FROM stock ORDER BY id;
CREATE TABLE untouched (id integer PRIMARY KEY, v integer, w integer);
ALTER TABLE untouched ALTER COLUMN v TYPE bigint USING v + 1, DROP COLUMN w, SET UNLOGGED;
CREATE INDEX stock_amount ON stock (amount);
ALTER TABLE stock ADD CONSTRAINT amount_is_positive CHECK (amount > 0);

CREATE TABLE stuck (id integer PRIMARY KEY, v integer);
INSERT INTO stuck VALUES (1, 10);
SELECT rowbranch.enable('stuck');
SELECT rowbranch.create_branch('one');
SELECT rowbranch.create_branch('two');
SET rowbranch.branch = 'one';
UPDATE stuck SET v = 11 WHERE id = 1;
RESET rowbranch.branch;
SELECT format('rowbranch.branch_%s', layer) AS view_of_two FROM rowbranch.branch_list WHERE name = 'two' \gset
CREATE VIEW leaning AS SELECT * FROM :view_of_two;
ALTER EVENT TRIGGER rowbranch_keep_in_step DISABLE;
ALTER TABLE stuck ADD COLUMN extra integer;
ALTER TABLE stuck DROP COLUMN extra;
ALTER EVENT TRIGGER rowbranch_keep_in_step ENABLE ALWAYS;
COMMENT ON TABLE stuck IS 'a statement of the database beside two branches';
SELECT rowbranch.drop_branch('one');
COMMENT ON TABLE stuck IS 'a statement of the database beside one branch';
\set VERBOSITY sqlstate
SELECT rowbranch.drop_branch('two');
\set VERBOSITY terse
COMMENT ON TABLE stuck IS 'a statement after a call that ended in an error';
ALTER EVENT TRIGGER rowbranch_keep_in_step DISABLE;
DROP VIEW leaning;
ALTER EVENT TRIGGER rowbranch_keep_in_step ENABLE ALWAYS;
SELECT rowbranch.drop_branch('two');
SELECT name FROM rowbranch.branches() ORDER BY name;
COMMENT ON TABLE stuck IS 'a statement of the database beside no branch';
SELECT rowbranch.create_branch('three');
SET rowbranch.branch = 'three';
UPDATE stuck SET v = 12 WHERE id = 1;
SELECT * FROM stuck;
RESET rowbranch.branch;
SELECT * FROM stuck;
SELECT rowbranch.drop_branch('three');

CREATE TABLE ahead (id integer PRIMARY KEY, v integer);
INSERT INTO ahead VALUES (1, 10);
SELECT rowbranch.enable('ahead');
ALTER EVENT TRIGGER rowbranch_keep_in_step DISABLE;
ALTER TABLE ahead RENAME COLUMN v TO w;
ALTER TABLE ahead ADD COLUMN extra integer;
ALTER TABLE ahead DROP COLUMN extra;
ALTER EVENT TRIGGER rowbranch_keep_in_step ENABLE ALWAYS;
SELECT rowbranch.create_branch('first');
COMMENT ON TABLE ahead IS 'another statement of the database';
SELECT rowbranch.create_branch('first');
SET rowbranch.branch = 'first';
UPDATE ahead SET w = 11 WHERE id = 1;
SELECT * FROM ahead;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('first');

CREATE TABLE caught_up (id integer PRIMARY KEY, v integer);
INSERT INTO caught_up VALUES (1, 10);
SELECT rowbranch.enable('caught_up');
ALTER EVENT TRIGGER rowbranch_keep_in_step DISABLE;
ALTER TABLE caught_up ADD COLUMN extra integer;
ALTER EVENT TRIGGER rowbranch_keep_in_step ENABLE ALWAYS;
SELECT rowbranch.create_branch('second');
SET rowbranch.branch = 'second';
UPDATE caught_up SET extra = 5 WHERE id = 1;
SELECT * FROM caught_up;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('second');

CREATE TABLE followed (id integer PRIMARY KEY, gone text, a integer, b integer, note text, v integer GENERATED ALWAYS AS (a + 1) VIRTUAL, s varchar(10) GENERATED ALWAYS AS (note) STORED);
INSERT INTO followed (id, a, b, note) SELECT n, n, 10 * n, 'n' || n FROM generate_series(1, 4) n;
ALTER TABLE followed DROP COLUMN gone;
SELECT rowbranch.enable('followed');
SELECT rowbranch.create_tag('as_it_was');
UPDATE followed SET note = 'main' WHERE id = 1;
SELECT rowbranch.create_branch('one');
SET rowbranch.branch = 'one';
UPDATE followed SET a = 0, note = 'one' WHERE id = 2;
DELETE FROM followed WHERE id = 3;
INSERT INTO followed (id, a, note) VALUES (5, 100, 'five');
SELECT rowbranch.create_branch('of_one', 'one');
SET rowbranch.branch = 'of_one';
UPDATE followed SET note = 'of one' WHERE id = 5;
RESET rowbranch.branch;
UPDATE followed SET note = 'main again' WHERE id = 4;
UPDATE followed SET b = 21, note = 'main too' WHERE id = 2;
CREATE FUNCTION answer_to(statement text) RETURNS text LANGUAGE plpgsql AS $$
BEGIN
    EXECUTE statement;
    RETURN 'done';
EXCEPTION WHEN OTHERS THEN
    RETURN SQLSTATE;
END
$$;
CREATE FUNCTION cells_of(tbl regclass) RETURNS text[] LANGUAGE plpgsql AS $$
DECLARE
    place record;
    cells text[];
BEGIN
    FOR place IN EXECUTE format('SELECT t.id, a.attname FROM %s t, pg_attribute a WHERE a.attrelid = %L::regclass AND a.attnum > 0 AND NOT a.attisdropped ORDER BY t.id, a.attnum', tbl, tbl) LOOP
        BEGIN
            EXECUTE format('SELECT $1 || concat_ws('' '', id, %2$L, pg_typeof(%2$I), %2$I) FROM %1$s WHERE id = %3$s', tbl, place.attname, place.id) INTO cells USING cells;
        EXCEPTION WHEN OTHERS THEN
            cells := cells || concat_ws(' ', place.id, place.attname, SQLSTATE);
        END;
    END LOOP;
    RETURN cells;
END
$$;
CREATE FUNCTION changes_found() RETURNS text LANGUAGE plpgsql AS $$
BEGIN
    RETURN (SELECT string_agg(concat_ws(' ', side, pk, op), ', ' ORDER BY side, pk)
              FROM (SELECT 'one', pk, op FROM rowbranch.diff('one') UNION ALL SELECT 'of one', pk, op FROM rowbranch.diff('of_one')
                     UNION ALL SELECT 'both', pk, columns::text FROM rowbranch.conflicts('one')) AS found(side, pk, op));
EXCEPTION WHEN OTHERS THEN
    RETURN SQLSTATE;
END
$$;
CREATE FUNCTION beside_plain_tables(statement text, written text DEFAULT 'UPDATE @ SET a = a + 1', OUT enabled text, OUT plain text, OUT same_cells bigint, OUT other_cells text, OUT changes text)
LANGUAGE plpgsql AS $$
DECLARE
    readers constant text[] := ARRAY['main', 'one', 'of_one', 'as_it_was'];
    changes_before constant text := changes_found();
    reader text;
    cell record;
BEGIN
    same_cells := 0;
    FOREACH reader IN ARRAY readers LOOP
        EXECUTE format('CREATE TABLE as_on_%s (LIKE followed INCLUDING ALL)', reader);
        PERFORM set_config('rowbranch.branch', reader, true);
        EXECUTE format('INSERT INTO as_on_%s (id, a, b, note) SELECT id, a, b, note FROM followed', reader);
    END LOOP;
    PERFORM set_config('rowbranch.branch', '', true);
    enabled := answer_to(replace(statement, '@', 'followed'));
    SELECT string_agg(DISTINCT nullif(answer, 'done'), ', ') INTO plain FROM unnest(readers) AS name, answer_to(replace(statement, '@', 'as_on_' || name)) AS answer;
    plain := coalesce(plain, 'done');
    changes := CASE changes_found() WHEN changes_before THEN 'as before' ELSE changes_found() END;
    FOREACH reader IN ARRAY CASE WHEN enabled = 'done' AND plain = 'done' THEN readers ELSE '{}' END LOOP
        PERFORM set_config('rowbranch.branch', reader, true);
        FOR reading IN 1..2 LOOP
            FOR cell IN SELECT * FROM unnest(cells_of('followed'), cells_of(('as_on_' || reader)::regclass)) AS cells(ours, theirs) LOOP
                same_cells := same_cells + (cell.ours IS NOT DISTINCT FROM cell.theirs)::integer;
                other_cells := nullif(concat_ws(', ', other_cells, CASE WHEN cell.ours IS DISTINCT FROM cell.theirs THEN format('%s: %s, not %s', reader, cell.ours, cell.theirs) END), '');
            END LOOP;
            EXIT WHEN reading = 2 OR reader = 'as_it_was';
            other_cells := nullif(concat_ws(', ', other_cells, CASE WHEN answer_to(replace(written, '@', 'followed')) <> answer_to(replace(written, '@', 'as_on_' || reader)) THEN reader || ' answers the write otherwise' END), '');
        END LOOP;
    END LOOP;
    RAISE SQLSTATE 'ZZ999';
EXCEPTION WHEN SQLSTATE 'ZZ999' THEN
    NULL;
END
$$;
\pset format unaligned
\pset null (none)
SELECT statement, told.* FROM (VALUES
    ('ALTER TABLE @ ADD COLUMN w bigint GENERATED ALWAYS AS (a * 2 + b) VIRTUAL'),
    ('ALTER TABLE @ ADD COLUMN w text COLLATE "C" GENERATED ALWAYS AS (note || a) VIRTUAL'),
    ('ALTER TABLE @ ADD COLUMN w integer GENERATED ALWAYS AS (b) VIRTUAL NOT NULL'),
    ('ALTER TABLE @ ADD COLUMN w integer GENERATED ALWAYS AS (a) VIRTUAL CHECK (w > 0)'),
    ('ALTER TABLE @ ADD COLUMN w integer GENERATED ALWAYS AS (a) VIRTUAL NOT NULL CHECK (w < 101)'),
    ('ALTER TABLE @ ADD COLUMN x integer DEFAULT 4, ADD COLUMN w integer GENERATED ALWAYS AS (x + a) VIRTUAL, ADD COLUMN y text, DROP COLUMN b'),
    ('ALTER TABLE @ ADD COLUMN w bigint GENERATED ALWAYS AS (b) VIRTUAL, ALTER COLUMN b TYPE bigint USING b + 1'),
    ('ALTER TABLE @ ALTER COLUMN v TYPE bigint'),
    ('ALTER TABLE @ ALTER COLUMN v TYPE text COLLATE "C", DROP COLUMN b'),
    ('ALTER TABLE @ ALTER COLUMN v TYPE date'),
    ('ALTER TABLE @ ALTER COLUMN v TYPE bigint, ALTER COLUMN v SET EXPRESSION AS (a::bigint * 3), ALTER COLUMN b TYPE bigint'),
    ('ALTER TABLE @ ALTER COLUMN s TYPE varchar(20)')) AS asked(statement), beside_plain_tables(statement) AS told;
CREATE DOMAIN five AS integer DEFAULT 5;
CREATE DOMAIN few AS five CHECK (VALUE < 9);
CREATE DOMAIN needed AS integer NOT NULL;
CREATE DOMAIN price AS numeric(6,2);
SELECT statement, told.* FROM (VALUES
    ('ALTER TABLE @ ADD COLUMN w five'),
    ('ALTER TABLE @ ADD COLUMN w five DEFAULT 3 CHECK (w > 2), ADD COLUMN x price DEFAULT 1.234, ADD COLUMN y integer DEFAULT 1, DROP COLUMN b'),
    ('ALTER TABLE @ ADD COLUMN w five NOT NULL DEFAULT NULL'),
    ('ALTER TABLE @ ADD COLUMN w few'),
    ('ALTER TABLE @ ADD COLUMN w few DEFAULT NULL, ADD COLUMN x five, ALTER COLUMN b TYPE bigint'),
    ('ALTER TABLE @ ADD COLUMN w few DEFAULT 9'),
    ('ALTER TABLE @ ADD COLUMN w needed'),
    ('ALTER TABLE @ ADD COLUMN w needed DEFAULT 1')) AS asked(statement), beside_plain_tables(statement, 'UPDATE @ SET w = 9') AS told;
SELECT * FROM beside_plain_tables('ALTER TABLE @ ADD COLUMN w integer GENERATED ALWAYS AS (100 / a) VIRTUAL', 'UPDATE @ SET a = 0 WHERE id = 1');
\pset format aligned
\pset null ''
SELECT rowbranch.drop_branch('of_one'), rowbranch.drop_branch('one'), rowbranch.drop_tag('as_it_was');
DROP TABLE followed;

CREATE VIEW copies AS
SELECT e.relid AS of_table, i.indisvalid AS valid,
       regexp_replace(regexp_replace(pg_get_indexdef(i.indexrelid), '_copy_[0-9a-f]{32}', '_copy'), '[0-9]+', 'N', 'g') AS made_as
  FROM rowbranch.enabled e
 CROSS JOIN LATERAL unnest(ARRAY[e.history, e.layer, e.layer_history]) AS beside(relid)
  JOIN pg_index i ON i.indrelid = beside.relid;
CREATE TABLE indexed (id integer PRIMARY KEY, email text UNIQUE, k integer, h integer, v integer, w integer);
CREATE INDEX indexed_k ON indexed (k DESC) INCLUDE (v) WHERE v > 0;
CREATE INDEX indexed_h ON indexed USING hash (h);
CREATE INDEX indexed_lower ON indexed (lower(email));
CREATE INDEX indexed_whole ON indexed (v) WHERE indexed IS NOT NULL;
SELECT rowbranch.enable('indexed');
SELECT made_as FROM copies WHERE of_table = 'indexed'::regclass ORDER BY made_as COLLATE "C";
SELECT rowbranch.create_branch('reader');
CREATE INDEX indexed_w ON indexed (w);
SELECT count(*), count(*) FILTER (WHERE made_as LIKE '%w)%') AS on_w FROM copies WHERE of_table = 'indexed'::regclass;
DROP INDEX indexed_w;
SELECT count(*), count(*) FILTER (WHERE made_as LIKE '%w)%') AS on_w FROM copies WHERE of_table = 'indexed'::regclass;
CREATE INDEX indexed_w ON indexed (w);
DROP INDEX CONCURRENTLY indexed_w;
SELECT count(*), count(*) FILTER (WHERE made_as LIKE '%w)%') AS on_w FROM copies WHERE of_table = 'indexed'::regclass;
SET ROLE regress_rb_migrator;
DROP INDEX CONCURRENTLY indexed_h;
RESET ROLE;
SELECT count(*) FROM copies WHERE of_table = 'indexed'::regclass;
DROP INDEX CONCURRENTLY indexed_h CASCADE;
SELECT count(*) FROM copies WHERE of_table = 'indexed'::regclass;
DROP INDEX CONCURRENTLY indexed_h, indexed_k;
SELECT count(*) FROM copies WHERE of_table = 'indexed'::regclass;
DROP INDEX CONCURRENTLY indexed_email_key;
SELECT count(*) FROM copies WHERE of_table = 'indexed'::regclass;
SELECT rowbranch.drop_branch('reader');
ALTER TABLE indexed ALTER COLUMN w TYPE bigint;
SELECT count(*) FROM copies WHERE of_table = 'indexed'::regclass;

\echo == a copy beside the history leaves out the records of absent rows
CREATE TABLE member (org integer, person integer, joined integer, PRIMARY KEY (org, person) INCLUDE (joined));
CREATE INDEX member_joined ON member (joined);
CREATE INDEX member_joined_person ON member (joined) INCLUDE (person);
CREATE INDEX member_org_joined ON member (org, joined);
CREATE INDEX member_person ON member (person);
INSERT INTO member SELECT org, person, person % 50 FROM generate_series(1, 30) org, generate_series(1, 200) person;
SELECT rowbranch.enable('member');
SELECT made_as FROM copies WHERE of_table = 'member'::regclass AND made_as LIKE '%hist\_N\_copy%' ORDER BY made_as COLLATE "C";
SELECT rowbranch.create_branch('joins');
INSERT INTO member SELECT org, person, person % 50 FROM generate_series(31, 60) org, generate_series(1, 200) person;
UPDATE member SET joined = joined + 1 WHERE org = 1;
DELETE FROM member WHERE org = 2;
SET rowbranch.branch = 'joins';
INSERT INTO member SELECT 61, person, person % 50 FROM generate_series(1, 200) person;
SELECT rowbranch.create_branch('under_joins', 'joins');
INSERT INTO member SELECT org, person, person % 50 FROM generate_series(62, 90) org, generate_series(1, 200) person;
UPDATE member SET joined = joined + 1 WHERE org IN (3, 61);
DELETE FROM member WHERE org = 4;
RESET rowbranch.branch;
\set ECHO none
SELECT format('ANALYZE %s, %s, %s', history, layer, layer_history) FROM rowbranch.enabled WHERE relid = 'member'::regclass \gexec
\set ECHO all
CREATE FUNCTION read_on(branch text, condition text, OUT read_whole text, OUT read_by_an_index text, OUT searches_of_a_key_index_without_its_first_column bigint) LANGUAGE plpgsql AS $$
DECLARE
    counted text := format('SELECT concat(count(*), '' rows of '', count(DISTINCT org), '' orgs'') FROM member WHERE %s', condition);
    line text;
    is_of_a_key_index boolean := false;
BEGIN
    PERFORM set_config('rowbranch.branch', branch, true), set_config('enable_indexscan', 'off', true), set_config('enable_bitmapscan', 'off', true);
    EXECUTE counted INTO read_whole;
    PERFORM set_config('enable_indexscan', 'on', true), set_config('enable_bitmapscan', 'on', true), set_config('enable_seqscan', 'off', true);
    EXECUTE counted INTO read_by_an_index;
    searches_of_a_key_index_without_its_first_column := 0;
    FOR line IN EXECUTE 'EXPLAIN (COSTS OFF) ' || counted LOOP
        IF is_of_a_key_index AND line !~ 'Index Cond: .*\(org = ' THEN
            searches_of_a_key_index_without_its_first_column := searches_of_a_key_index_without_its_first_column + 1;
        END IF;
        is_of_a_key_index := line ~ 'Scan (using|on) l?hist_[0-9]+_key';
    END LOOP;
    PERFORM set_config('enable_seqscan', 'on', true);
END
$$;
SELECT * FROM read_on('joins', 'joined = 7');
SELECT * FROM read_on('joins', 'person = 7');
SELECT * FROM read_on('under_joins', 'joined = 7');
SELECT * FROM read_on('under_joins', 'person = 7');
SELECT rowbranch.drop_branch('under_joins'), rowbranch.drop_branch('joins');
DROP FUNCTION read_on(text, text);
DROP TABLE member;

\echo == a read by the key searches the history by the key, also where an ANALYZE found the records of absent rows alone in it
CREATE TABLE sown (id integer PRIMARY KEY, v integer);
CREATE INDEX sown_v ON sown (v);
INSERT INTO sown SELECT i, i FROM generate_series(1, 1000) i;
SELECT rowbranch.enable('sown');
SELECT rowbranch.create_tag('before_sowing'), rowbranch.create_branch('sowing');
INSERT INTO sown SELECT i, i FROM generate_series(1001, 3000) i;
SET rowbranch.branch = 'sowing';
SELECT rowbranch.create_branch('under_sowing', 'sowing');
INSERT INTO sown SELECT i, i FROM generate_series(1001, 3000) i;
RESET rowbranch.branch;
CREATE FUNCTION history_searched_on(branch text) RETURNS TABLE (history text, by_the_index text) LANGUAGE plpgsql AS $$
DECLARE
    line text;
BEGIN
    PERFORM set_config('rowbranch.branch', branch, true);
    FOR line IN EXECUTE 'EXPLAIN (COSTS OFF) SELECT v FROM sown WHERE id = 500' LOOP
        IF line ~ 'Scan .*\ml?hist_' AND line !~ 'Bitmap Heap Scan' THEN
            history := substring(line FROM '\m(l?hist)_');
            by_the_index := coalesce(substring(line FROM '(?:using|on) l?hist_[0-9]+_(key|copy)'), 'none');
            RETURN NEXT;
        END IF;
    END LOOP;
END
$$;
\set ECHO none
SELECT format('ANALYZE %s, %s', history, layer_history) FROM rowbranch.enabled WHERE relid = 'sown'::regclass \gexec
\set ECHO all
SELECT DISTINCT * FROM history_searched_on('before_sowing');
SELECT DISTINCT * FROM history_searched_on('under_sowing') ORDER BY history;
SELECT rowbranch.drop_branch('under_sowing'), rowbranch.drop_branch('sowing'), rowbranch.drop_tag('before_sowing');
DROP FUNCTION history_searched_on(text);
DROP TABLE sown;

CREATE TABLE singled (id integer PRIMARY KEY, code text, tag text, note text);
INSERT INTO singled VALUES (1, 'c1', 't1', 'x'), (2, 'c2', 't2', 'x'), (3, 'c3', 't3', 'y');
SELECT rowbranch.enable('singled');
SELECT rowbranch.create_tag('before_singled');
SELECT rowbranch.create_branch('twice');
SET rowbranch.branch = 'twice';
INSERT INTO singled VALUES (4, 'c4', 'T1', 'z'), (5, 'c4', 't5', 'v');
RESET rowbranch.branch;
UPDATE singled SET note = 'w' WHERE id = 2;
\set VERBOSITY default
\set SHOW_CONTEXT never
CREATE UNIQUE INDEX singled_code ON singled (code);
CREATE UNIQUE INDEX singled_tag ON singled (lower(tag)) WHERE id > 0;
CREATE UNIQUE INDEX singled_note ON singled (note);
CREATE UNIQUE INDEX singled_no_value ON singled (code, nullif(code, code)) NULLS NOT DISTINCT;
BEGIN ISOLATION LEVEL REPEATABLE READ;
CREATE UNIQUE INDEX singled_code ON singled (code);
ROLLBACK;
\set VERBOSITY terse
SELECT count(*) AS indexes_left_by_the_refused_statements FROM pg_index WHERE indrelid = 'singled'::regclass AND NOT indisprimary;
SET rowbranch.branch = 'twice';
UPDATE singled SET code = 'c5' WHERE id = 5;
UPDATE singled SET tag = 't4' WHERE id = 4;
UPDATE singled SET note = 'x2' WHERE id = 1;
PREPARE noted(integer, text) AS INSERT INTO singled (id, note) VALUES ($1, $2);
EXECUTE noted(6, 'n6');
RESET rowbranch.branch;
UPDATE singled SET note = '' WHERE id = 1;
UPDATE singled SET note = 'x' WHERE id = 1;
CREATE UNIQUE INDEX singled_code ON singled (code);
CREATE UNIQUE INDEX singled_tag ON singled (lower(tag)) WHERE id > 0;
CREATE UNIQUE INDEX singled_tag_below ON singled (lower(tag)) WHERE id <= 0;
CREATE UNIQUE INDEX singled_code_folded ON singled (lower(code));
CREATE UNIQUE INDEX singled_share ON singled ((100 / (id - 3))) WHERE id <> 3;
CREATE UNIQUE INDEX singled_note ON singled (note);
CREATE UNIQUE INDEX singled_tag_spared ON singled (tag) WHERE 100 / length(note) > 0;
ALTER TABLE singled ADD CONSTRAINT singled_late UNIQUE (id, code) DEFERRABLE;
CREATE FUNCTION note_of(noted singled) RETURNS text LANGUAGE sql IMMUTABLE AS $$ SELECT (noted).note $$;
CREATE UNIQUE INDEX singled_row ON singled (note_of(singled));
SELECT made_as FROM copies WHERE of_table = 'singled'::regclass ORDER BY made_as COLLATE "C";
SET rowbranch.branch = 'twice';
EXECUTE noted(7, 'n6');
EXECUTE noted(7, 'x');
INSERT INTO singled VALUES (7, 'c1', 't7', 'n7');
INSERT INTO singled VALUES (7, 'c7', 'T4', 'n7');
INSERT INTO singled VALUES (7, 'c7', 't7', 'Y');
DEALLOCATE noted;
RESET rowbranch.branch;
CREATE INDEX singled_ending ON singled (right(code, 1));
SELECT layer AS singled_layer FROM rowbranch.enabled WHERE relid = 'singled'::regclass \gset
\setenv ROWBRANCH_LAYER :singled_layer
\! (echo "SET rowbranch.branch = 'twice'; BEGIN; INSERT INTO singled VALUES (8, 'd3', 't8', 'n8'); DO \$\$ BEGIN FOR i IN 1..200 LOOP EXIT WHEN EXISTS (SELECT 1 FROM pg_locks WHERE relation = '$ROWBRANCH_LAYER'::regclass AND mode = 'ShareLock' AND NOT granted); PERFORM pg_sleep(0.05); END LOOP; END \$\$; COMMIT;") | psql -X -q > /dev/null 2>&1 &
DO $$
BEGIN
    FOR attempt IN 1..200 LOOP
        EXIT WHEN EXISTS (SELECT 1 FROM pg_locks l JOIN rowbranch.enabled e ON e.layer = l.relation
                           WHERE e.relid = 'singled'::regclass AND l.mode = 'RowExclusiveLock' AND l.pid <> pg_backend_pid());
        PERFORM pg_sleep(0.05);
    END LOOP;
END
$$;
SELECT rowbranch.refuse_values_held_twice('singled', 'singled_ending') AS asked_while_a_branch_writes;
DROP INDEX singled_ending;
CREATE TABLE fresh (id integer PRIMARY KEY, email text UNIQUE);
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT rowbranch.enable('fresh');
COMMIT;
SELECT count(*) AS unique_copies_of_a_table_enabled_above_read_committed FROM copies WHERE of_table = 'fresh'::regclass AND made_as LIKE 'CREATE UNIQUE INDEX layer\_N\_copy%';
DROP TABLE fresh;
CREATE TABLE booked (id integer PRIMARY KEY, room int4range, during daterange, UNIQUE (room, during WITHOUT OVERLAPS));
SELECT rowbranch.enable('booked');
SELECT count(*) AS copies_of_a_constraint_without_overlaps, count(*) FILTER (WHERE made_as LIKE 'CREATE UNIQUE%') AS unique_ones
  FROM copies WHERE of_table = 'booked'::regclass AND made_as LIKE '%during%';
DROP TABLE booked;
CREATE ROLE regress_rb_folder;
CREATE FUNCTION folded(v text) RETURNS text LANGUAGE plpgsql IMMUTABLE AS $$
BEGIN
    IF current_user <> 'regress_rb_folder' THEN
        RAISE EXCEPTION 'folded() ran as %', current_user;
    END IF;
    RETURN lower(v);
END
$$;
CREATE TABLE cased (id integer PRIMARY KEY, email text);
INSERT INTO cased VALUES (1, 'A'), (2, 'B');
ALTER TABLE cased OWNER TO regress_rb_folder;
SELECT rowbranch.enable('cased');
SELECT rowbranch.create_branch('beside_cased');
UPDATE cased SET email = 'B2' WHERE id = 2;
SET rowbranch.branch = 'beside_cased';
UPDATE cased SET email = 'A2' WHERE id = 1;
RESET rowbranch.branch;
SELECT rowbranch.create_branch('under_cased', 'beside_cased');
CREATE UNIQUE INDEX cased_folded ON cased (folded(email));
ALTER TABLE cased ENABLE ROW LEVEL SECURITY;
ALTER TABLE cased FORCE ROW LEVEL SECURITY;
CREATE POLICY no_row ON cased USING (false);
CREATE UNIQUE INDEX cased_email ON cased (email);
SELECT rowbranch.drop_branch('under_cased');
SELECT rowbranch.drop_branch('beside_cased');
DROP TABLE cased;
DROP FUNCTION folded(text);
DROP ROLE regress_rb_folder;
CREATE FUNCTION folded_by_a_query(v text) RETURNS text LANGUAGE plpgsql IMMUTABLE PARALLEL SAFE AS $$ BEGIN RETURN (SELECT lower(v)); END $$;
CREATE TABLE built (id integer PRIMARY KEY, v text, w varchar(10));
CREATE UNIQUE INDEX built_folded ON built (folded_by_a_query(v), w);
SELECT rowbranch.enable('built');
SELECT rowbranch.create_branch('beside_built');
SET rowbranch.branch = 'beside_built';
INSERT INTO built SELECT n, 'V' || n FROM generate_series(1, 200) n;
RESET rowbranch.branch;
SET min_parallel_table_scan_size = 0;
BEGIN ISOLATION LEVEL REPEATABLE READ;
ALTER TABLE built ALTER COLUMN w TYPE varchar(20);
COMMIT;
RESET min_parallel_table_scan_size;
SELECT rowbranch.drop_branch('beside_built');
DROP TABLE built;
DROP FUNCTION folded_by_a_query(text);
CREATE TABLE folding (id integer PRIMARY KEY, v text);
CREATE TABLE exchanging (id integer PRIMARY KEY, a text, b text);
CREATE FUNCTION run_once(statement text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
    IF current_setting('test.has_run', true) = 'no' AND to_regclass('public.has_run') IS NULL THEN
        CREATE TABLE public.has_run ();
        EXECUTE statement;
    END IF;
END
$$;
CREATE FUNCTION folded_beside_ddl(v text) RETURNS text LANGUAGE plpgsql IMMUTABLE AS $$
BEGIN
    IF v = 'of the branch' THEN
        PERFORM public.run_once(current_setting('test.statement', true));
    END IF;
    RETURN lower(v);
END
$$;
SELECT rowbranch.enable('folding'), rowbranch.enable('exchanging'), rowbranch.create_branch('beside_ddl');
SET rowbranch.branch = 'beside_ddl';
INSERT INTO folding VALUES (1, 'of the branch');
INSERT INTO exchanging VALUES (1, 'written as a', 'written as b');
RESET rowbranch.branch;
SET test.has_run = 'no';
SET test.statement = 'ALTER TABLE public.exchanging RENAME a TO c; ALTER TABLE public.exchanging RENAME b TO a; ALTER TABLE public.exchanging RENAME c TO b';
CREATE UNIQUE INDEX folding_beside_ddl ON folding (folded_beside_ddl(v));
ALTER TABLE folding ADD CHECK (folded_beside_ddl(v) <> '');
SET test.statement = 'CREATE INDEX exchanging_a ON public.exchanging (a)';
CREATE UNIQUE INDEX folding_beside_an_index ON folding (folded_beside_ddl(v));
SELECT to_regclass('has_run') AS has_run, count(*) AS copies_of_the_index_made_meanwhile FROM copies WHERE of_table = 'exchanging'::regclass AND made_as LIKE '%(a)%';
SELECT rowbranch.merge('beside_ddl');
SELECT id, a, b FROM exchanging;
SELECT rowbranch.drop_branch('beside_ddl');
RESET test.has_run;
RESET test.statement;
DROP TABLE folding, exchanging, has_run;
DROP FUNCTION folded_beside_ddl(text), run_once(text);
\set VERBOSITY default
CREATE UNIQUE INDEX CONCURRENTLY singled_upper ON singled (upper(note));
SET rowbranch.branch = 'twice';
INSERT INTO singled (id, note) VALUES (70, 'not held yet');
RESET rowbranch.branch;
\set VERBOSITY terse
SELECT (SELECT indisvalid FROM pg_index WHERE indexrelid = 'singled_upper'::regclass) AS the_index_of_the_table_is_valid,
       count(*) AS copies_of_it_on_the_layer FROM copies WHERE of_table = 'singled'::regclass AND made_as LIKE '%layer\_N\_copy%upper(note)%';
DROP INDEX singled_upper;
CREATE UNIQUE INDEX CONCURRENTLY singled_pair ON singled (code, tag);
SELECT made_as, valid FROM copies WHERE of_table = 'singled'::regclass AND made_as LIKE '%code, tag)%' ORDER BY made_as COLLATE "C";
DROP INDEX singled_code;
SELECT count(*) AS copies_on_code FROM copies WHERE of_table = 'singled'::regclass AND made_as ~ '\((rb_layer, )?code\)';
SELECT rowbranch.drop_branch('twice');
SELECT rowbranch.drop_tag('before_singled');
DROP FUNCTION note_of(singled) CASCADE;
DROP TABLE singled;
CREATE TABLE parted (id integer PRIMARY KEY, code text, note text);
INSERT INTO parted VALUES (1, 'p', 'n1'), (2, 'q', 'n2'), (3, 'r', 'n3'), (6, 's', 'n6'), (7, 't', 'n7');
SELECT rowbranch.enable('parted');
SELECT rowbranch.create_branch('wrote_twice');
SET rowbranch.branch = 'wrote_twice';
UPDATE parted SET code = 'a' WHERE id IN (1, 2);
DELETE FROM parted WHERE id = 7;
UPDATE parted SET note = 'n7' WHERE id = 6;
SELECT rowbranch.create_branch('from_it', 'wrote_twice');
SET rowbranch.branch = 'from_it';
UPDATE parted SET code = 'z' WHERE id = 1;
SELECT rowbranch.create_branch('last', 'from_it');
RESET rowbranch.branch;
UPDATE parted SET note = 'n4' WHERE id = 3;
SET rowbranch.branch = 'wrote_twice';
SELECT rowbranch.merge_from('main');
UPDATE parted SET code = 'y' WHERE id = 1;
RESET rowbranch.branch;
ALTER TABLE parted ADD CONSTRAINT parted_code UNIQUE (code);
CREATE UNIQUE INDEX parted_note ON parted (note);
CREATE UNIQUE INDEX parted_no_value ON parted (nullif(code, 'a'));
CREATE UNIQUE INDEX parted_one_null ON parted (nullif(code, 'a')) NULLS NOT DISTINCT;
CREATE UNIQUE INDEX parted_inside ON parted (note) NULLS NOT DISTINCT WHERE id > 5;
ALTER TABLE parted ADD CONSTRAINT parted_apart EXCLUDE USING gist (int4range(ascii(code) * 10, ascii(code) * 10 + id) WITH &&);
ALTER TABLE parted ADD CONSTRAINT parted_notes EXCLUDE (note WITH =);
ALTER TABLE parted ADD CONSTRAINT parted_later UNIQUE (code) DEFERRABLE;
SELECT regexp_replace(made_as, '^.* USING ', '') AS made_as FROM copies WHERE of_table = 'parted'::regclass AND made_as LIKE '%rb_dead%' ORDER BY made_as COLLATE "C";
SET rowbranch.branch = 'wrote_twice';
INSERT INTO parted VALUES (4, 'y', 'n5');
SET rowbranch.branch = 'from_it';
UPDATE parted SET code = 'a' WHERE id = 1;
INSERT INTO parted VALUES (4, 'z', 'n5');
INSERT INTO parted VALUES (4, 'y', 'n5');
SELECT id, code FROM parted ORDER BY id;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('last');
SELECT rowbranch.drop_branch('from_it');
SELECT rowbranch.drop_branch('wrote_twice');
DROP TABLE parted;
CREATE TABLE inherited (id integer PRIMARY KEY, code integer);
INSERT INTO inherited SELECT n, n FROM generate_series(1, 1000) AS n;
CREATE TYPE letter AS ENUM ('a', 'p', 'q', 'y', 'z');
CREATE DOMAIN named_letter AS letter;
CREATE TABLE lettered (id integer PRIMARY KEY, code letter);
INSERT INTO lettered VALUES (1, 'p'), (2, 'q');
SELECT rowbranch.enable('inherited');
SELECT rowbranch.enable('lettered');
SELECT rowbranch.create_branch('source');
SET rowbranch.branch = 'source';
UPDATE inherited SET code = CASE WHEN id > 2 THEN -id ELSE 0 END;
UPDATE lettered SET code = 'a';
SELECT rowbranch.create_branch('reader', 'source');
SET rowbranch.branch = 'reader';
UPDATE inherited SET code = 1 WHERE id = 1;
UPDATE lettered SET code = 'z' WHERE id = 1;
RESET rowbranch.branch;
INSERT INTO inherited VALUES (1001, 1001);
SET rowbranch.branch = 'source';
SELECT rowbranch.merge_from('main');
UPDATE inherited SET code = -1 WHERE id = 1;
UPDATE lettered SET code = 'y' WHERE id = 1;
RESET rowbranch.branch;
ALTER TABLE inherited ADD CONSTRAINT inherited_code UNIQUE (code);
ALTER TABLE lettered ADD CONSTRAINT lettered_code UNIQUE (code) DEFERRABLE;
ALTER TABLE lettered ALTER COLUMN code TYPE named_letter;
SET rowbranch.branch = 'reader';
BEGIN;
SELECT seq_tup_read + idx_tup_fetch AS read_before FROM pg_stat_xact_all_tables WHERE relid = ('rowbranch_storage.layer_' || 'inherited'::regclass::oid)::regclass \gset
INSERT INTO inherited VALUES (1002, 1002);
SELECT seq_tup_read + idx_tup_fetch - :read_before < 100 AS rows_of_the_source_are_not_read_whole FROM pg_stat_xact_all_tables WHERE relid = ('rowbranch_storage.layer_' || 'inherited'::regclass::oid)::regclass;
COMMIT;
UPDATE lettered SET code = 'a' WHERE id = 1;
RESET rowbranch.branch;
ALTER TABLE inherited DROP CONSTRAINT inherited_code;
SELECT count(*) AS copies_left FROM copies WHERE of_table = 'inherited'::regclass AND made_as LIKE '%\_copy%';
SELECT rowbranch.drop_branch('reader');
SELECT rowbranch.drop_branch('source');
DROP TABLE inherited, lettered;
DROP DOMAIN named_letter;
DROP TYPE letter;
CREATE TABLE wide (id integer PRIMARY KEY, c1 integer, c2 integer, c3 integer, c4 integer, c5 integer, c6 integer, c7 integer, c8 integer, c9 integer, c10 integer, c11 integer, c12 integer, c13 integer, c14 integer, c15 integer, c16 integer, c17 integer, c18 integer, c19 integer, c20 integer, c21 integer, c22 integer, c23 integer, c24 integer, c25 integer, c26 integer, c27 integer, c28 integer, c29 integer, c30 integer, c31 integer, c32 integer);
CREATE INDEX wide_all ON wide (c1, c2, c3, c4, c5, c6, c7, c8, c9, c10, c11, c12, c13, c14, c15, c16, c17, c18, c19, c20, c21, c22, c23, c24, c25, c26, c27, c28, c29, c30, c31, c32);
SELECT rowbranch.enable('wide');
SELECT count(*) FROM copies WHERE of_table = 'wide'::regclass;
SELECT format('CREATE UNIQUE INDEX wide_once ON wide (%s DESC)', string_agg('c' || i, ', ' ORDER BY i)) FROM generate_series(1, 32) AS i \gexec
SELECT count(*), count(*) FILTER (WHERE made_as LIKE 'CREATE UNIQUE INDEX layer\_N\_copy%') AS unique_copies_that_cannot_lead_with_the_layer FROM copies WHERE of_table = 'wide'::regclass;
SELECT '/tmp/rowbranch_columns_' || pg_backend_pid() AS scratch \gset
\setenv ROWBRANCH_SCRATCH :scratch
CREATE FUNCTION sessions_holding(held regclass, in_mode text) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE
    holding bigint;
BEGIN
    FOR attempt IN 1..200 LOOP
        SELECT count(*) INTO holding FROM pg_locks WHERE relation = held AND mode = in_mode AND granted AND pid <> pg_backend_pid();
        EXIT WHEN holding > 0;
        PERFORM pg_sleep(0.05);
    END LOOP;
    RETURN holding;
END
$$;
CREATE TYPE mood AS ENUM ('low', 'high');
CREATE FUNCTION backwards(integer, integer) RETURNS integer LANGUAGE sql IMMUTABLE AS 'SELECT btint4cmp($2, $1)';
CREATE OPERATOR CLASS backwards_ops FOR TYPE integer USING btree AS OPERATOR 1 >, OPERATOR 2 >=, OPERATOR 3 =, OPERATOR 4 <=, OPERATOR 5 <, FUNCTION 1 backwards(integer, integer);
CREATE DOMAIN handle AS name;
CREATE TABLE shaped (id integer PRIMARY KEY, a text, b text, m mood, h handle, ms mood[]);
CREATE VIEW copies_of_shaped AS
SELECT made_as, valid FROM copies WHERE of_table = 'shaped'::regclass AND made_as LIKE '%\_copy ON %';
CREATE INDEX shaped_a ON shaped (a);
CREATE INDEX shaped_b ON shaped (b);
CREATE INDEX shaped_a_pattern ON shaped (a text_pattern_ops);
CREATE INDEX shaped_a_c ON shaped (a COLLATE "C");
CREATE INDEX shaped_a_desc ON shaped (a DESC);
CREATE INDEX shaped_a_loose ON shaped (a) WITH (fillfactor = 70);
CREATE INDEX shaped_a_again ON shaped (a);
CREATE INDEX shaped_m ON shaped (m);
CREATE INDEX shaped_id_backwards ON shaped (id backwards_ops);
CREATE INDEX shaped_h ON shaped (h);
CREATE UNIQUE INDEX shaped_m_once ON shaped ((CASE WHEN id < 0 THEN m END));
CREATE INDEX shaped_ms ON shaped (ms);
CREATE UNIQUE INDEX shaped_ms_once ON shaped ((CASE WHEN id < 0 THEN ms END));
CREATE UNIQUE INDEX shaped_h_once ON shaped ((CASE WHEN id < 0 THEN a END::handle));
INSERT INTO shaped VALUES (1, 'twice', 'twice'), (2, 'twice', 'twice');
SELECT rowbranch.enable('shaped');
SELECT made_as FROM copies_of_shaped WHERE made_as LIKE 'CREATE INDEX hist%' OR made_as LIKE 'CREATE UNIQUE%' ORDER BY made_as COLLATE "C";
SELECT rowbranch.copy_index('shaped_a', 'shaped', 'made_by_hand', false, NULL);
BEGIN;
LOCK TABLE shaped IN ACCESS EXCLUSIVE MODE;
SELECT rowbranch.drop_copy('shaped', 'shaped_a');
ROLLBACK;
SELECT history AS shaped_history, layer AS shaped_layer, layer_history AS shaped_layer_history FROM rowbranch.enabled WHERE relid = 'shaped'::regclass \gset
CREATE INDEX made_by_hand ON :shaped_history (id, b);
ALTER TABLE shaped ADD COLUMN c integer;
SELECT count(*) AS made_by_hand FROM copies WHERE of_table = 'shaped'::regclass AND made_as LIKE '%made\_by\_hand%';
ALTER INDEX shaped_b SET (fillfactor = 50);
CREATE INDEX shaped_c ON shaped (c);
REINDEX (CONCURRENTLY false) INDEX shaped_c;
SELECT count(*) AS copies_on_b FROM copies_of_shaped WHERE made_as ~ '\((rb_layer, )?b\)';
ALTER EVENT TRIGGER rowbranch_keep_in_step DISABLE;
CREATE INDEX shaped_id ON shaped (id);
ALTER EVENT TRIGGER rowbranch_keep_in_step ENABLE ALWAYS;
CREATE UNIQUE INDEX CONCURRENTLY shaped_b_a ON shaped (b, a);
CREATE TABLE beside_the_point (id integer PRIMARY KEY);
SELECT count(*) AS copies_on_id FROM copies_of_shaped WHERE made_as ~ '\((rb_layer, )?id\)';
REINDEX INDEX CONCURRENTLY shaped_a;
SELECT count(*) AS copies_on_id, count(*) FILTER (WHERE valid) AS valid FROM copies_of_shaped WHERE made_as ~ '\((rb_layer, )?id\)';
SELECT count(*) AS copies_on_b_and_a FROM copies_of_shaped WHERE made_as ~ 'b, a\)';
CREATE INDEX CONCURRENTLY shaped_id_b ON shaped (id, b);
SELECT count(*) AS copies_on_id_and_b, count(*) FILTER (WHERE valid) AS valid FROM copies_of_shaped WHERE made_as ~ 'id, b\)';
SET ROLE regress_rb_migrator;
CREATE TABLE of_the_migrator (id integer PRIMARY KEY, k integer);
SELECT rowbranch.enable('of_the_migrator');
CREATE INDEX CONCURRENTLY of_the_migrator_k ON of_the_migrator (k);
RESET ROLE;
SELECT count(*) AS copies_of_the_migrator FROM copies WHERE of_table = 'of_the_migrator'::regclass AND made_as LIKE '%\_copy ON %';
\setenv ROWBRANCH_BESIDE :shaped_history,:shaped_layer,:shaped_layer_history
\! (echo "BEGIN; LOCK TABLE $ROWBRANCH_BESIDE IN ACCESS SHARE MODE;"; for i in $(seq 600); do test -e $ROWBRANCH_SCRATCH.readers_go && break; sleep 0.05; done) | psql -X -q > /dev/null 2>&1 &
SELECT sessions_holding(:'shaped_layer_history', 'AccessShareLock') AS sessions_reading_the_relations_beside;
SET lock_timeout = '300ms';
DROP INDEX CONCURRENTLY shaped_b;
SELECT count(*) AS indexes_left FROM pg_class WHERE relname = 'shaped_b';
SELECT count(*) AS copies_on_b, count(*) FILTER (WHERE valid) AS valid FROM copies_of_shaped WHERE made_as ~ '\((rb_layer, )?b\)';
CREATE TABLE passing_the_gate ();
RESET lock_timeout;
\! touch $ROWBRANCH_SCRATCH.readers_go
REINDEX TABLE CONCURRENTLY shaped;
SELECT count(*) AS copies_on_b FROM copies_of_shaped WHERE made_as ~ '\((rb_layer, )?b\)';
\! (echo "BEGIN; LOCK TABLE $ROWBRANCH_BESIDE IN ROW EXCLUSIVE MODE;"; for i in $(seq 600); do test -e $ROWBRANCH_SCRATCH.writers_go && break; sleep 0.05; done) | psql -X -q > /dev/null 2>&1 &
SELECT sessions_holding(:'shaped_layer_history', 'RowExclusiveLock') AS sessions_writing_the_relations_beside;
SET lock_timeout = '300ms';
CREATE INDEX CONCURRENTLY shaped_b_id ON shaped (b, id);
RESET lock_timeout;
SELECT count(*) AS indexes_made FROM pg_index WHERE indexrelid = 'shaped_b_id'::regclass AND indisvalid;
SELECT count(*) AS copies_on_b_and_id, count(*) FILTER (WHERE valid) AS valid FROM copies_of_shaped WHERE made_as ~ 'b, id\)';
\! touch $ROWBRANCH_SCRATCH.writers_go
REINDEX INDEX CONCURRENTLY shaped_b_id;
SELECT count(*) AS copies_on_b_and_id, count(*) FILTER (WHERE valid) AS valid FROM copies_of_shaped WHERE made_as ~ 'b, id\)';
\! rm -f $ROWBRANCH_SCRATCH.*
CREATE PROCEDURE rolls_back(x integer) LANGUAGE plpgsql AS $$ BEGIN INSERT INTO beside_the_point VALUES (x); ROLLBACK; END $$;
CALL rolls_back($1) \bind 2 \g
SELECT count(*) AS rows_beside_the_point FROM beside_the_point;

SELECT evtname, evtevent, evtenabled FROM pg_event_trigger WHERE evtname LIKE 'rowbranch%' ORDER BY evtname;
\set VERBOSITY sqlstate
DROP TABLE :shaped_layer;
\set VERBOSITY terse
DROP TABLE :shaped_history, :shaped_layer, :shaped_layer_history CASCADE;
ALTER EVENT TRIGGER rowbranch_keep_in_step DISABLE;
DROP TABLE :shaped_layer CASCADE;
DROP TABLE :shaped_layer_history CASCADE;
ALTER EVENT TRIGGER rowbranch_keep_in_step ENABLE ALWAYS;
ALTER TABLE :shaped_layer_history SET SCHEMA public;
CREATE TABLE rowbranch_storage.hist_1 (id integer);
DROP TABLE rowbranch_storage.hist_1;
CREATE TABLE every_width (id integer PRIMARY KEY, a text, b float8[], c boolean, d smallint, e integer, f bigint, g uuid, h interval, i timetz, j name, k macaddr, l macaddr8, m tid, n circle, o box, last text);
INSERT INTO every_width (id, last) VALUES (1, 'one'), (2, 'two');
DO $$ BEGIN EXECUTE (SELECT 'ALTER TABLE every_width ' || string_agg(format('DROP COLUMN %I', name), ', ') FROM unnest(string_to_array('abcdefghijklmno', NULL)) AS name); END $$;
CREATE FUNCTION is_not_two(checked every_width) RETURNS boolean STABLE LANGUAGE plpgsql AS $$ BEGIN RETURN checked.last <> 'two'; END $$;
CREATE VIEW all_but_two WITH (security_barrier) AS SELECT * FROM every_width e WHERE is_not_two(e);
SELECT rowbranch.enable('every_width');
SELECT rowbranch.create_branch('above_the_widths');
SET rowbranch.branch = 'above_the_widths';
INSERT INTO every_width VALUES (3, 'three');
SELECT rowbranch.create_branch('of_every_width', 'above_the_widths');
SET rowbranch.branch = 'of_every_width';
UPDATE all_but_two SET last = last || ' changed';
UPDATE every_width e SET last = last || ' again' WHERE e IS NOT NULL AND id <> 2;
SELECT * FROM all_but_two ORDER BY id FOR UPDATE;
DELETE FROM all_but_two;
TABLE every_width;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('of_every_width'), rowbranch.drop_branch('above_the_widths');
SELECT rowbranch.disable('every_width');
DROP TABLE every_width CASCADE;

INSERT INTO shaped (id, b) VALUES (-1, 77);
\c -
SET rowbranch.branch = 'gone_with_the_extension';
\! psql -Xqc "DROP EXTENSION pg_rowbranch CASCADE" 2> /dev/null
UPDATE shaped SET b = 78 WHERE id = -1;
\! psql -Xqc "CREATE EXTENSION pg_rowbranch"
UPDATE shaped SET b = 78 WHERE id = -1;
\! psql -Xqc "DROP EXTENSION pg_rowbranch"
RESET rowbranch.branch;
SELECT id, b FROM shaped WHERE id = -1;
SELECT count(*) AS triggers_left FROM pg_trigger WHERE tgrelid = 'shaped'::regclass AND tgname LIKE 'rowbranch%';
CREATE EXTENSION pg_rowbranch;
SET rowbranch.branch = 'dropped_by_its_session';
DROP EXTENSION pg_rowbranch;
CREATE EXTENSION pg_rowbranch;
SELECT id, b FROM shaped WHERE id = -1;
SET rowbranch.branch = 'dropped_by_its_session';
SELECT id, b FROM shaped WHERE id = -1;
RESET rowbranch.branch;
ALTER SYSTEM SET rowbranch.branch = 'of_the_file';
SELECT pg_reload_conf();
\! until [ "$(psql -XAtqc 'SHOW rowbranch.branch')" = of_the_file ]; do sleep 0.1; done
SHOW rowbranch.branch;
\! PGOPTIONS='-c rowbranch.branch=main' psql -Xqc "DROP EXTENSION pg_rowbranch" -c "CREATE EXTENSION pg_rowbranch"
SELECT id, b FROM shaped WHERE id = -1;
\c -
SELECT count(*) > 0 AS has_read_a_catalog FROM pg_class;
\! PGOPTIONS='-c rowbranch.branch=main' psql -Xqc "DROP EXTENSION pg_rowbranch"
SELECT id, b FROM shaped WHERE id = -1;
ALTER SYSTEM RESET rowbranch.branch;
SELECT pg_reload_conf();
\! until [ "$(psql -XAtqc 'SHOW rowbranch.branch')" = '' ]; do sleep 0.1; done
\c -
CREATE EXTENSION pg_rowbranch;
SELECT id, b FROM shaped WHERE id = -1;
\! psql -Xqc "DROP EXTENSION pg_rowbranch" -c "ALTER SYSTEM SET rowbranch.branch = 'of_the_file'" -c "SELECT pg_reload_conf()" > /dev/null
\! until [ "$(psql -XAtqc 'SHOW rowbranch.branch')" = of_the_file ]; do sleep 0.1; done
SELECT id, b FROM shaped WHERE id = -1;
ALTER SYSTEM RESET rowbranch.branch;
SELECT pg_reload_conf();
\! until [ "$(psql -XAtqc 'SHOW rowbranch.branch')" = '' ]; do sleep 0.1; done
\c -
CREATE EXTENSION pg_rowbranch;
ALTER ROLE CURRENT_USER SET rowbranch.branch = 'of_the_role';
\c -
\! PGOPTIONS='-c rowbranch.branch=main' psql -Xqc "DROP EXTENSION pg_rowbranch" -c "CREATE EXTENSION pg_rowbranch"
SELECT id, b FROM shaped WHERE id = -1;
RESET rowbranch.branch;
SELECT id, b FROM shaped WHERE id = -1;
\! PGOPTIONS='-c rowbranch.branch=main' psql -Xqc "DROP EXTENSION pg_rowbranch" -c "CREATE EXTENSION pg_rowbranch"
SELECT id, b FROM shaped WHERE id = -1;
DISCARD ALL;
SELECT id, b FROM shaped WHERE id = -1;
ALTER ROLE CURRENT_USER RESET rowbranch.branch;
DROP EXTENSION pg_rowbranch;
\c -
SET rowbranch.branch = 'of_another_database';
SELECT id, b FROM shaped WHERE id = -1;
\! psql -Xqc "CREATE EXTENSION pg_rowbranch"
SELECT id, b FROM shaped WHERE id = -1;
\! psql -Xqc "DROP EXTENSION pg_rowbranch"
SELECT id, b FROM shaped WHERE id = -1;
RESET rowbranch.branch;
CREATE INDEX CONCURRENTLY beside_the_point_id ON beside_the_point (id);
CREATE EXTENSION pg_rowbranch;
SELECT last_value = newest_pin_seq AS number_kept_on_disk FROM rowbranch.write_seq, rowbranch.pin_state();
CREATE TABLE made_anew (id integer PRIMARY KEY, n integer);
INSERT INTO made_anew VALUES (1, 1);
DO $$ BEGIN EXECUTE (SELECT string_agg(format('CREATE TABLE rowbranch_storage.%s (left_by integer)', beside || 'made_anew'::regclass::oid), ';') FROM unnest(ARRAY['hist_', 'layer_', 'lhist_']) AS beside); END $$;
CREATE VIEW rowbranch.branch_1 AS SELECT true AS writes_wait_here;
DO $$ BEGIN EXECUTE format('ALTER TABLE rowbranch_storage.hist_%s OWNER TO regress_rb_migrator', 'made_anew'::regclass::oid); END $$;
CREATE TABLE of_any_kind ();
SELECT relowner::regrole AS owner_the_dump_gave FROM pg_class WHERE relname = 'hist_' || 'made_anew'::regclass::oid;
SELECT count(*) AS taken_as_enabled FROM rowbranch.enabled;
SET rowbranch.branch = 'of_the_dumped_database';
SELECT n FROM made_anew;
RESET rowbranch.branch;
SELECT rowbranch.enable('made_anew');
CREATE TABLE of_another_extension (id integer PRIMARY KEY);
ALTER EXTENSION plpgsql ADD TABLE of_another_extension;
SELECT rowbranch.enable('of_another_extension');
ALTER TABLE of_another_extension ALTER COLUMN id TYPE bigint;
SELECT rowbranch.disable('of_another_extension');
ALTER EXTENSION plpgsql DROP TABLE of_another_extension;
CREATE TRIGGER rowbranch_history_1 AFTER INSERT ON of_another_extension FOR EACH ROW EXECUTE FUNCTION tsvector_update_trigger();
DROP TRIGGER rowbranch_history_1 ON of_another_extension;
SELECT rowbranch.create_branch('made_before');
UPDATE made_anew SET n = 2;
SELECT rowbranch.create_branch('made_after');
SET rowbranch.branch = 'made_before';
SELECT n FROM made_anew;
SET rowbranch.branch = 'made_after';
SELECT n FROM made_anew;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('made_after'), rowbranch.drop_branch('made_before');
CREATE FUNCTION pass_through() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN RETURN new; END';
CREATE TABLE changed_unseen (what text PRIMARY KEY, seen text, unseen text);
INSERT INTO changed_unseen VALUES
    ('name', NULL, 'ALTER TABLE %1$s RENAME word TO words'),
    ('type', NULL, 'ALTER TABLE %1$s ALTER word TYPE char(5) COLLATE "C"'),
    ('length', NULL, 'ALTER TABLE %1$s ALTER word TYPE varchar(9) COLLATE "C"'),
    ('collation', NULL, 'ALTER TABLE %1$s ALTER word TYPE varchar(5) COLLATE "POSIX"'),
    ('not generated beside', NULL, 'ALTER TABLE rowbranch_storage.hist_%2$s ALTER twice DROP EXPRESSION'),
    ('added and dropped', NULL, 'ALTER TABLE %1$s ADD gone integer; ALTER TABLE %1$s DROP gone'),
    ('dropped', NULL, 'ALTER TABLE %1$s DROP word'),
    ('history', NULL, 'ALTER TABLE rowbranch_storage.hist_%2$s RENAME word TO words'),
    ('layer', NULL, 'ALTER TABLE rowbranch_storage.layer_%2$s RENAME word TO words'),
    ('history of the layer', NULL, 'ALTER TABLE rowbranch_storage.lhist_%2$s RENAME word TO words'),
    ('expression', NULL, 'ALTER TABLE %1$s ALTER twice SET EXPRESSION AS (id + id)'),
    ('not null', NULL, 'ALTER TABLE %1$s ALTER word SET NOT NULL'),
    ('not null beside', 'ALTER TABLE rowbranch_storage.hist_%2$s ALTER word SET NOT NULL', 'ALTER TABLE %1$s ALTER word SET NOT NULL'),
    ('not null no longer validated', 'ALTER TABLE %1$s ALTER word SET NOT NULL', 'ALTER TABLE %1$s ALTER word DROP NOT NULL, ADD NOT NULL word NOT VALID'),
    ('key', NULL, 'ALTER TABLE %1$s DROP CONSTRAINT %1$s_pkey'),
    ('deferrable key', NULL, 'ALTER TABLE %1$s DROP CONSTRAINT %1$s_pkey, ADD PRIMARY KEY (id) DEFERRABLE'),
    ('another key', 'ALTER TABLE %1$s ADD other integer NOT NULL', 'ALTER TABLE %1$s DROP CONSTRAINT %1$s_pkey, ADD PRIMARY KEY (other)'),
    ('check', NULL, 'ALTER TABLE %1$s ADD CONSTRAINT bounded CHECK (id > 0)'),
    ('check under its old name', 'ALTER TABLE %1$s ADD CONSTRAINT bounded CHECK (id > 0)', 'ALTER TABLE %1$s DROP CONSTRAINT bounded, ADD CONSTRAINT bounded CHECK (id > 1)'),
    ('triggers', NULL, 'CREATE TRIGGER one BEFORE INSERT ON %1$s FOR EACH ROW EXECUTE FUNCTION pass_through(); CREATE TRIGGER two BEFORE UPDATE ON %1$s FOR EACH ROW EXECUTE FUNCTION pass_through()'),
    ('triggers with rows', NULL, 'CREATE TRIGGER one AFTER INSERT ON %1$s REFERENCING NEW TABLE AS given EXECUTE FUNCTION pass_through(); CREATE TRIGGER two AFTER DELETE ON %1$s REFERENCING OLD TABLE AS taken EXECUTE FUNCTION pass_through()'),
    ('foreign key to itself', NULL, 'ALTER TABLE %1$s ADD FOREIGN KEY (id) REFERENCES %1$s'),
    ('nothing', NULL, 'COMMENT ON TABLE %1$s IS ''as it was''');
CREATE VIEW looked_at AS
SELECT what, EXISTS (SELECT 1 FROM rowbranch.tables_to_look_at(ARRAY(SELECT e FROM rowbranch.enabled e)) AS found WHERE found.relid = named.tbl) AS is_looked_at
  FROM changed_unseen CROSS JOIN LATERAL (SELECT replace('changed ' || what, ' ', '_')::regclass) AS named(tbl);
DO $$
DECLARE
    changed changed_unseen;
    tbl text;
BEGIN
    FOR changed IN SELECT * FROM changed_unseen LOOP
        tbl := replace('changed ' || changed.what, ' ', '_');
        EXECUTE format('CREATE TABLE %s (id integer PRIMARY KEY, word varchar(5) COLLATE "C", twice integer GENERATED ALWAYS AS (id * 2) STORED)', tbl);
        PERFORM rowbranch.enable(tbl::regclass);
        IF changed.seen IS NOT NULL THEN
            EXECUTE format(changed.seen, tbl, tbl::regclass::oid);
        END IF;
    END LOOP;
    ALTER EVENT TRIGGER rowbranch_keep_in_step DISABLE;
    FOR changed IN SELECT * FROM changed_unseen LOOP
        tbl := replace('changed ' || changed.what, ' ', '_');
        EXECUTE format(changed.unseen, tbl, tbl::regclass::oid);
    END LOOP;
    ALTER EVENT TRIGGER rowbranch_keep_in_step ENABLE ALWAYS;
END
$$;
SELECT * FROM looked_at WHERE NOT is_looked_at ORDER BY what COLLATE "C";
DELETE FROM changed_unseen WHERE what IN ('key', 'deferrable key');
DROP TABLE changed_key, changed_deferrable_key;
SELECT * FROM looked_at WHERE is_looked_at ORDER BY what COLLATE "C";

\echo == a refused statement says how to go on, and that way goes through
CREATE TABLE filled (id integer PRIMARY KEY, note text);
INSERT INTO filled VALUES (1, 'a'), (2, 'b');
SELECT rowbranch.enable('filled');
ALTER TABLE filled ADD COLUMN w integer;
SELECT rowbranch.create_tag('before_filled'), rowbranch.create_branch('filling'), rowbranch.create_branch('beneath_filling', 'filling');
UPDATE filled SET w = 1;
SET rowbranch.branch = 'filling';
UPDATE filled SET note = 'c' WHERE id = 2;
INSERT INTO filled VALUES (3, 'd');
RESET rowbranch.branch;
\set VERBOSITY default
\set SHOW_CONTEXT never
ALTER TABLE filled ALTER COLUMN w SET NOT NULL;
SELECT rowbranch.drop_tag('before_filled');
ALTER TABLE filled ALTER COLUMN w SET NOT NULL;
SET rowbranch.branch = 'filling';
SELECT rowbranch.merge_from('main');
ALTER TABLE filled ALTER COLUMN w SET NOT NULL;
ALTER TABLE filled ADD COLUMN after_w integer GENERATED ALWAYS AS (w + 1) STORED;
ALTER TABLE filled ALTER COLUMN after_w SET NOT NULL;
ALTER TABLE filled DROP COLUMN after_w;
UPDATE filled SET w = 3 WHERE w IS NULL;
ALTER TABLE filled ALTER COLUMN w SET NOT NULL;
SET rowbranch.branch = 'beneath_filling';
SELECT rowbranch.merge_from('filling');
RESET rowbranch.branch;
ALTER TABLE filled ALTER COLUMN w SET NOT NULL;
ALTER TABLE filled DROP CONSTRAINT filled_pkey;
\echo :LAST_ERROR_SQLSTATE
ALTER TABLE filled ADD COLUMN rb_w integer;
ALTER TABLE filled ADD COLUMN rb_w serial;
ALTER TABLE filled DROP CONSTRAINT filled_pkey, ADD PRIMARY KEY (id, w);
CREATE TABLE keyless (id integer);
SELECT rowbranch.enable('keyless');
\echo :LAST_ERROR_SQLSTATE
SELECT rowbranch.drop_branch('beneath_filling'), rowbranch.drop_branch('filling');
BEGIN ISOLATION LEVEL REPEATABLE READ;
ALTER TABLE filled ADD COLUMN rb_w integer;
\echo :LAST_ERROR_SQLSTATE
ROLLBACK;
ALTER TABLE filled DROP CONSTRAINT filled_pkey;
\echo :LAST_ERROR_SQLSTATE
ALTER TABLE filled ADD COLUMN rb_w integer;
ALTER TABLE filled DROP CONSTRAINT filled_pkey, ADD PRIMARY KEY (id, w);
\set SHOW_CONTEXT errors
\set VERBOSITY terse
\c :home :boot
DROP DATABASE regress_rb_columns;
DROP ROLE regress_rb_migrator;
