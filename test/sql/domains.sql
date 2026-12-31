\set VERBOSITY terse
SET client_min_messages = warning;
CREATE EXTENSION IF NOT EXISTS pg_rowbranch;
RESET client_min_messages;
CREATE SCHEMA domains;
SET search_path = domains, public;
CREATE DOMAIN price AS integer;
CREATE DOMAIN sale_price AS price;
CREATE TABLE plain_item (id integer PRIMARY KEY, cost price, layer_1 sale_price);
CREATE TABLE item (LIKE plain_item INCLUDING ALL);
INSERT INTO item SELECT n, n * 10, n * 9 FROM generate_series(1, 4) n;
SELECT rowbranch.enable('item');
CREATE FUNCTION refused(VARIADIC statements text[]) RETURNS text LANGUAGE plpgsql AS $$
DECLARE
    statement text;
    message text;
    detail text;
    of_schema text;
    of_table text;
    of_column text;
BEGIN
    FOREACH statement IN ARRAY statements LOOP
        EXECUTE statement;
    END LOOP;
    RAISE EXCEPTION 'taken back' USING ERRCODE = 'ZZ000';
EXCEPTION
    WHEN sqlstate 'ZZ000' THEN
        RETURN 'goes through';
    WHEN OTHERS THEN
        GET STACKED DIAGNOSTICS message = MESSAGE_TEXT, detail = PG_EXCEPTION_DETAIL, of_schema = SCHEMA_NAME, of_table = TABLE_NAME, of_column = COLUMN_NAME;
        RETURN concat_ws(' | ', SQLSTATE, message, nullif(detail, ''), nullif(concat_ws('.', nullif(of_schema, ''), nullif(of_table, ''), nullif(of_column, '')), ''));
END
$$;
CREATE FUNCTION every_refusal() RETURNS TABLE (statement text, answer text) LANGUAGE sql AS $$
    SELECT asked.statement, refused(VARIADIC asked.statements)
      FROM (VALUES (1, 'ADD CHECK', ARRAY['ALTER DOMAIN price ADD CONSTRAINT positive CHECK (VALUE > 0)']),
                   (2, 'ADD CHECK NOT VALID', ARRAY['ALTER DOMAIN price ADD CONSTRAINT positive CHECK (VALUE > 0) NOT VALID']),
                   (3, 'VALIDATE', ARRAY['ALTER DOMAIN price ADD CONSTRAINT positive CHECK (VALUE > 0) NOT VALID', 'ALTER DOMAIN price VALIDATE CONSTRAINT positive']),
                   (4, 'SET NOT NULL', ARRAY['ALTER DOMAIN price SET NOT NULL'])) AS asked(place, statement, statements)
     ORDER BY asked.place
$$;
\pset format unaligned
\echo == a plain table
INSERT INTO plain_item VALUES (1, 1, -1), (2, 1, NULL);
SELECT * FROM every_refusal();
TRUNCATE plain_item;

\echo == a row that a branch has
SELECT rowbranch.create_branch('b');
SELECT * FROM every_refusal();
SET rowbranch.branch = 'b';
INSERT INTO item VALUES (5, 1, -5), (6, 1, NULL);
RESET rowbranch.branch;
SELECT * FROM every_refusal();

\echo == a row that the branch had
SET rowbranch.branch = 'b';
UPDATE item SET layer_1 = 1 WHERE id > 4;
RESET rowbranch.branch;
SELECT * FROM every_refusal();
SELECT rowbranch.drop_branch('b');
SELECT * FROM every_refusal();

\echo == a row that a tag reads, and that stays in the history without it
INSERT INTO item VALUES (7, -7, 7), (8, NULL, 8);
SELECT rowbranch.create_tag('before');
UPDATE item SET cost = 7 WHERE id > 6;
SELECT * FROM every_refusal();
SELECT rowbranch.drop_tag('before');
SELECT * FROM every_refusal();
SELECT rowbranch.disable('item');
SELECT * FROM every_refusal();

\echo == a composite and an array of the domain are refused without a look at the rows, as for a plain table
CREATE TYPE offer AS (asked price, given integer);
ALTER TABLE item ADD COLUMN asked integer[];
SELECT rowbranch.enable('item');
SELECT rowbranch.create_branch('retyped');
ALTER TABLE item ALTER COLUMN asked TYPE price[];
SELECT * FROM every_refusal();
SELECT rowbranch.drop_branch('retyped');
ALTER TABLE item DROP COLUMN asked;
CREATE TABLE hist_1259 (id integer PRIMARY KEY, made offer);
SELECT refused('ALTER DOMAIN price SET NOT NULL');
DROP TABLE hist_1259;
CREATE DOMAIN hist_price AS integer;
ALTER TABLE item ADD COLUMN asked integer[];
SELECT rowbranch.create_branch('retyped');
ALTER TABLE item ALTER COLUMN asked TYPE hist_price[];
SELECT refused('ALTER DOMAIN hist_price SET NOT NULL');
SELECT rowbranch.drop_branch('retyped');
ALTER TABLE item DROP COLUMN asked;

\echo == a table, a column and an error of the user that hold the name of a relation beside an enabled table
CREATE FUNCTION refused_beside_item(statement text) RETURNS text LANGUAGE sql AS $$
    SELECT replace(refused(statement), 'item'::regclass::oid::text, '<oid>')
$$;
CREATE PROCEDURE run_for_item(statement text) LANGUAGE plpgsql AS $$ BEGIN EXECUTE format(statement, 'item'::regclass::oid); END $$;
CALL run_for_item('CREATE TABLE hist_%s AS SELECT NULL::price AS cost');
SELECT refused_beside_item('ALTER DOMAIN price SET NOT NULL');
CALL run_for_item('DROP TABLE hist_%s');
CALL run_for_item('CREATE TABLE my_hist_%s (made offer)');
SELECT refused_beside_item('ALTER DOMAIN price SET NOT NULL');
CALL run_for_item('DROP TABLE my_hist_%s');
CALL run_for_item('CREATE TABLE shelf (id integer PRIMARY KEY, hist_%s price)');
SELECT rowbranch.enable('shelf');
INSERT INTO shelf VALUES (1, NULL);
DELETE FROM shelf;
SELECT refused_beside_item('ALTER DOMAIN price SET NOT NULL');
DROP TABLE shelf;
CREATE FUNCTION raises(value integer, naming text) RETURNS boolean LANGUAGE plpgsql AS $$
BEGIN
    IF naming = 'schema' THEN
        RAISE EXCEPTION 'raised with a schema' USING SCHEMA = 'rowbranch_storage';
    ELSIF naming = 'table' THEN
        RAISE EXCEPTION 'raised with a table' USING TABLE = 'hist_1';
    ELSIF naming = 'column' THEN
        RAISE EXCEPTION 'raised for hist_%.c', 'item'::regclass::oid;
    END IF;
    RAISE EXCEPTION 'raised for layer_%', 'item'::regclass::oid USING ERRCODE = 'feature_not_supported';
END
$$;
SELECT refused_beside_item(format('ALTER DOMAIN price ADD CHECK (raises(VALUE, %L))', naming)) FROM unnest(ARRAY['schema', 'table', 'column', 'relation']) AS naming;
DROP FUNCTION raises(integer, text), refused_beside_item(text);
DROP PROCEDURE run_for_item(text);

\echo == what goes through is kept
SELECT rowbranch.create_branch('kept');
ALTER DOMAIN price ADD CONSTRAINT positive CHECK (VALUE > 0);
SET rowbranch.branch = 'kept';
INSERT INTO item VALUES (9, -9, 9);
INSERT INTO item VALUES (9, 9, 9);
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('kept');
\pset format aligned

\echo == a refused DROP names the column of the table alone
CREATE DOMAIN weight AS integer;
CREATE TABLE parcel (id integer PRIMARY KEY, weighs weight);
SELECT rowbranch.enable('parcel');
\set VERBOSITY default
DROP DOMAIN weight;
\set VERBOSITY terse
DROP TABLE parcel;
DROP DOMAIN weight;
DROP TABLE item, plain_item;
DROP TYPE offer;
DROP DOMAIN sale_price, price, hist_price;
DROP FUNCTION every_refusal(), refused(text[]);
DROP SCHEMA domains;
