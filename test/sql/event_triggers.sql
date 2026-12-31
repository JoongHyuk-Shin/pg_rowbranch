\set VERBOSITY terse
SELECT current_user AS boot, current_database() AS home \gset
CREATE DATABASE regress_rb_event_triggers;
\c regress_rb_event_triggers :boot
CREATE EXTENSION pg_rowbranch;
CREATE TABLE plain (id integer PRIMARY KEY, v integer);
CREATE TABLE watched (id integer PRIMARY KEY, v integer);
INSERT INTO plain VALUES (1, 1), (2, 2);
INSERT INTO watched VALUES (1, 1), (2, 2);
CREATE TABLE heard (no serial, line text);
CREATE FUNCTION hear() RETURNS event_trigger LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO heard (line) SELECT command_tag || ' ' || object_identity FROM pg_event_trigger_ddl_commands();
END
$$;
CREATE FUNCTION let_two_tables_be_rewritten() RETURNS event_trigger LANGUAGE plpgsql AS $$
BEGIN
    IF pg_event_trigger_table_rewrite_oid() NOT IN ('plain'::regclass, 'watched'::regclass) THEN
        RAISE 'rewriting % is not allowed', pg_event_trigger_table_rewrite_oid()::regclass;
    END IF;
    INSERT INTO heard (line) VALUES ('rewrite of ' || pg_event_trigger_table_rewrite_oid()::regclass);
END
$$;
CREATE FUNCTION heard_of(command text, tbl text) RETURNS text LANGUAGE plpgsql AS $$
BEGIN
    DELETE FROM heard;
    EXECUTE format(command, tbl);
    RETURN (SELECT string_agg(replace(line, tbl, 'it'), ', ' ORDER BY no) FROM heard);
END
$$;
CREATE FUNCTION makes_a_table(name text) RETURNS boolean LANGUAGE plpgsql AS $$
BEGIN
    IF to_regclass(name) IS NULL THEN
        EXECUTE format('CREATE TABLE %I (id integer)', name);
    END IF;
    RETURN true;
END
$$;
CREATE DOMAIN positive AS integer CHECK (VALUE > 0);
CREATE DOMAIN given_at AS timestamptz NOT NULL;
CREATE DOMAIN making AS integer CHECK (makes_a_table('made_' || VALUE));
CREATE EVENT TRIGGER a_rewrite ON table_rewrite EXECUTE FUNCTION let_two_tables_be_rewritten();
CREATE EVENT TRIGGER an_end ON ddl_command_end EXECUTE FUNCTION hear();

\echo == event triggers of the database hear what they hear of a plain table
SELECT heard_of('SELECT rowbranch.enable(%L)', 'watched');
CREATE TEMP TABLE commands (no serial, command text);
INSERT INTO commands (command) VALUES
    ('ALTER TABLE %I ADD COLUMN p positive DEFAULT 1'),
    ('ALTER TABLE %I ADD COLUMN g given_at DEFAULT now()'),
    ('ALTER TABLE %I ALTER COLUMN v TYPE positive'),
    ('ALTER TABLE %I ADD COLUMN twice integer GENERATED ALWAYS AS (v * 2) STORED'),
    ('ALTER TABLE %I RENAME COLUMN p TO q'),
    ('ALTER TABLE %I DROP COLUMN twice, DROP COLUMN q, DROP COLUMN g, ALTER COLUMN v TYPE integer');
SELECT command, heard_of(command, 'watched') AS heard, heard_of(command, 'plain') AS of_a_plain_table FROM commands ORDER BY no;
SELECT heard_of('SELECT rowbranch.create_branch(''b''), %L', 'watched');
SET rowbranch.branch = 'b';
INSERT INTO watched VALUES (3, 3);
RESET rowbranch.branch;
SELECT command, heard_of(command, 'watched') AS heard, heard_of(command, 'plain') AS of_a_plain_table FROM commands ORDER BY no;

\echo == and of what others change: a function that a domain calls, or a superuser in the storage
SELECT heard_of('ALTER TABLE %I ADD COLUMN m making DEFAULT 1', 'watched');
SELECT heard_of('ALTER TABLE rowbranch_storage.%I SET (fillfactor = 80)', 'hist_' || 'watched'::regclass::oid);
SELECT heard_of('SELECT rowbranch.drop_branch(''b''), %L', 'watched');
\c :home :boot
DROP DATABASE regress_rb_event_triggers;
