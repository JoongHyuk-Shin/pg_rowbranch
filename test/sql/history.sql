\set VERBOSITY terse
CREATE EXTENSION pg_rowbranch;
CREATE TABLE doc (id integer PRIMARY KEY, body text NOT NULL);
INSERT INTO doc VALUES (1, 'one'), (2, 'two'), (3, 'three');
SELECT rowbranch.enable('doc');
SELECT history AS doc_history, layer AS doc_layer, layer_history AS doc_layer_history
  FROM rowbranch.enabled WHERE relid = 'doc'::regclass \gset

UPDATE doc SET body = 'one v2' WHERE id = 1;
UPDATE doc SET body = 'one v3' WHERE id = 1;
UPDATE doc SET body = 'one v4' WHERE id = 1;
SELECT id, body, rb_absent FROM :doc_history ORDER BY id, rb_died_seq;

SELECT rowbranch.take_pin() AS first_pin \gset
UPDATE doc SET body = 'one v5' WHERE id = 1;
UPDATE doc SET body = 'one v6' WHERE id = 1;
UPDATE doc SET body = 'one v7' WHERE id = 1;
UPDATE doc SET body = 'one v8' WHERE id = 1;
DELETE FROM doc WHERE id = 2;
INSERT INTO doc VALUES (4, 'four');
UPDATE doc SET id = 30 WHERE id = 3;
SELECT rowbranch.as_of_sql('doc', :first_pin) AS doc_at_first_pin \gset
SELECT * FROM (:doc_at_first_pin) at_pin ORDER BY id;
SELECT id, body, rb_absent FROM :doc_history ORDER BY id, rb_died_seq;

BEGIN;
UPDATE doc SET body = 'four v2' WHERE id = 4;
UPDATE doc SET body = 'four v3' WHERE id = 4;
DELETE FROM doc WHERE id = 4;
INSERT INTO doc VALUES (4, 'four again');
COMMIT;
SELECT id, body, rb_absent FROM :doc_history WHERE id = 4 ORDER BY rb_died_seq;

BEGIN;
UPDATE doc SET body = 'one mine' WHERE id = 1;
INSERT INTO doc VALUES (5, 'five mine');
SELECT rowbranch.take_pin() AS own_pin \gset
UPDATE doc SET body = 'one later' WHERE id = 1;
DELETE FROM doc WHERE id = 5;
INSERT INTO doc VALUES (6, 'six later');
COMMIT;
SELECT rowbranch.as_of_sql('doc', :own_pin) AS doc_at_own_pin \gset
SELECT * FROM (:doc_at_own_pin) at_pin ORDER BY id;

SELECT count(*) AS records_before_rollback FROM :doc_history \gset
BEGIN;
UPDATE doc SET body = 'rolled back' WHERE id = 1;
DELETE FROM doc WHERE id = 30;
ROLLBACK;
SELECT count(*) = :records_before_rollback AS rollback_left_no_record FROM :doc_history;
SELECT * FROM (:doc_at_first_pin) at_pin ORDER BY id;
SELECT * FROM doc ORDER BY id;

INSERT INTO :doc_layer (rb_layer, id, body) VALUES (1, 1, 'layer one');
UPDATE :doc_layer SET body = 'layer one v2' WHERE rb_layer = 1 AND id = 1;
DELETE FROM :doc_layer WHERE rb_layer = 1 AND id = 1;
SELECT rb_layer, id, body, rb_dead, rb_absent FROM :doc_layer_history ORDER BY rb_layer, id, rb_died_seq;

CREATE TABLE chained (id integer PRIMARY KEY, v integer NOT NULL);
INSERT INTO chained VALUES (1, 0), (2, 0);
SELECT rowbranch.enable('chained');
CREATE FUNCTION bump_next() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    UPDATE chained SET v = v + 100 WHERE id = NEW.id + 1;
    RETURN NULL;
END
$$;
CREATE TRIGGER bump_next AFTER UPDATE ON chained FOR EACH ROW WHEN (pg_trigger_depth() = 0) EXECUTE FUNCTION bump_next();
CREATE FUNCTION touch_inserted() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    UPDATE chained SET v = v + 100 WHERE id = NEW.id;
    RETURN NULL;
END
$$;
CREATE TRIGGER a_touch_inserted AFTER INSERT ON chained FOR EACH ROW EXECUTE FUNCTION touch_inserted();
CREATE FUNCTION put_back() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO chained VALUES (OLD.id, -1);
    RETURN NULL;
END
$$;
CREATE TRIGGER a_put_back AFTER DELETE ON chained FOR EACH ROW WHEN (pg_trigger_depth() = 0) EXECUTE FUNCTION put_back();
SELECT rowbranch.take_pin() AS before_nested_writes \gset
UPDATE chained SET v = v + 1 WHERE id IN (1, 2);
INSERT INTO chained VALUES (3, 0);
SELECT * FROM chained ORDER BY id;
SELECT rowbranch.as_of_sql('chained', :before_nested_writes) AS chained_before_nested_writes \gset
SELECT * FROM (:chained_before_nested_writes) at_pin ORDER BY id;
SELECT rowbranch.take_pin() AS before_put_back \gset
DELETE FROM chained WHERE id = 1;
SELECT * FROM chained ORDER BY id;
SELECT rowbranch.as_of_sql('chained', :before_put_back) AS chained_before_put_back \gset
SELECT * FROM (:chained_before_put_back) at_pin ORDER BY id;
SELECT * FROM (:chained_before_nested_writes) at_pin ORDER BY id;

BEGIN;
SELECT rowbranch.pin_reserve();
ROLLBACK;
SELECT rowbranch.pin_reserve();
SELECT pins_being_taken FROM rowbranch.pin_state();
SELECT rowbranch.take_pin() > :own_pin AS took_a_later_pin;
SELECT pins_being_taken FROM rowbranch.pin_state();
SELECT rowbranch.pin_reserve();
SELECT 1 / 0;
SELECT pins_being_taken FROM rowbranch.pin_state();
SELECT newest_pin_seq = (SELECT max(seq) FROM rowbranch.pins) AS newest_pin_is_published FROM rowbranch.pin_state();

\set VERBOSITY sqlstate
SELECT rowbranch.enable('doc');
CREATE TABLE no_key (id integer);
SELECT rowbranch.enable('no_key');
CREATE TABLE reserved_name (id integer PRIMARY KEY, rb_dead boolean);
SELECT rowbranch.enable('reserved_name');
CREATE TABLE whole (id integer PRIMARY KEY) PARTITION BY RANGE (id);
CREATE TABLE piece PARTITION OF whole FOR VALUES FROM (0) TO (10);
\set VERBOSITY terse
SELECT rowbranch.enable('whole');
\set VERBOSITY sqlstate
SELECT rowbranch.enable('piece');
CREATE TABLE parent (id integer PRIMARY KEY);
CREATE TABLE child () INHERITS (parent);
SELECT rowbranch.enable('parent');
CREATE TABLE late_key (id integer PRIMARY KEY DEFERRABLE);
SELECT rowbranch.enable('late_key');
CREATE UNLOGGED TABLE quick (id integer PRIMARY KEY);
SELECT rowbranch.enable('quick');
SELECT count(*) AS enabled_tables FROM rowbranch.enabled;
\set VERBOSITY terse
SELECT rowbranch.as_of_sql('doc', 0);
SELECT rowbranch.as_of_sql('no_key', :first_pin);

SELECT rowbranch.disable('doc');
\set VERBOSITY sqlstate
SELECT rowbranch.disable('doc');
\set VERBOSITY terse
SELECT to_regclass(:'doc_history') IS NULL AS history_is_gone, to_regclass(:'doc_layer') IS NULL AS layer_is_gone;
UPDATE doc SET body = 'after disable' WHERE id = 1;
TRUNCATE doc;

CREATE TABLE gone (id integer PRIMARY KEY, body text);
SELECT rowbranch.enable('gone');
SELECT 'gone'::regclass::oid AS gone_oid, layer AS gone_layer FROM rowbranch.enabled WHERE relid = 'gone'::regclass \gset
\set VERBOSITY sqlstate
DROP TABLE :gone_layer;
\set VERBOSITY default
SELECT count(*) AS enabled_before FROM rowbranch.enabled WHERE relid = 'gone'::regclass;
DROP TABLE gone;
SELECT count(*) AS relations_left FROM pg_class WHERE relname IN ('hist_' || :gone_oid, 'layer_' || :gone_oid, 'lhist_' || :gone_oid);
SELECT count(*) AS enabled_after FROM rowbranch.enabled WHERE relid::oid = :gone_oid;

CREATE TABLE apart (id integer PRIMARY KEY);
SELECT rowbranch.enable('apart');
CREATE TABLE late_child (id integer NOT NULL, v integer NOT NULL);
\set VERBOSITY sqlstate
ALTER TABLE whole ATTACH PARTITION apart FOR VALUES FROM (10) TO (20);
CREATE TABLE born_child () INHERITS (chained);
ALTER TABLE late_child INHERIT chained;
CREATE SCHEMA regress_rb_children CREATE TABLE in_a_schema () INHERITS (public.chained);
CREATE FUNCTION imports_what_the_options_say() RETURNS fdw_handler LANGUAGE c AS 'rowbranch_test', 'imports_what_the_options_say';
CREATE FOREIGN DATA WRAPPER regress_rb_nowhere HANDLER imports_what_the_options_say;
CREATE SERVER regress_rb_nowhere FOREIGN DATA WRAPPER regress_rb_nowhere;
CREATE FOREIGN TABLE born_foreign_child () INHERITS (chained) SERVER regress_rb_nowhere;
CREATE FOREIGN TABLE late_foreign_child (id integer NOT NULL, v integer NOT NULL) SERVER regress_rb_nowhere;
ALTER FOREIGN TABLE late_foreign_child INHERIT chained;
IMPORT FOREIGN SCHEMA anywhere FROM SERVER regress_rb_nowhere INTO public OPTIONS (command 'CREATE FOREIGN TABLE imported_child () INHERITS (chained) SERVER regress_rb_nowhere');
SELECT inhrelid::regclass AS child_of_chained FROM pg_inherits WHERE inhparent = 'chained'::regclass;
DROP FOREIGN TABLE late_foreign_child;
DROP SERVER regress_rb_nowhere;
DROP FOREIGN DATA WRAPPER regress_rb_nowhere;
DROP FUNCTION imports_what_the_options_say();
INSERT INTO pg_inherits VALUES ('late_child'::regclass, 'chained'::regclass, 1, false);
UPDATE pg_attribute SET attinhcount = 1 WHERE attrelid = 'late_child'::regclass AND attnum > 0;
UPDATE pg_constraint SET coninhcount = 1 WHERE conrelid = 'late_child'::regclass;
ALTER TABLE late_child ADD COLUMN made_later integer;
ALTER TABLE late_child INHERIT parent;
ALTER TABLE late_child NO INHERIT chained;
SELECT count(*) AS children_of_chained FROM pg_inherits WHERE inhparent = 'chained'::regclass;
DROP TABLE late_child;
\set VERBOSITY terse
ALTER TABLE apart INHERIT parent;
SELECT inhparent::regclass AS parent_of_apart FROM pg_inherits WHERE inhrelid = 'apart'::regclass OR inhparent = 'apart'::regclass;
SELECT rowbranch.create_branch('aside');
SET rowbranch.branch = 'aside';
SELECT count(*) FROM parent AS rb_main;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('aside');

CREATE TABLE retyped (id integer PRIMARY KEY, note text);
INSERT INTO retyped VALUES (1, '10');
SELECT rowbranch.enable('retyped');
ALTER EVENT TRIGGER rowbranch_keep_in_step DISABLE;
ALTER TABLE retyped ALTER COLUMN note TYPE integer USING note::integer;
ALTER EVENT TRIGGER rowbranch_keep_in_step ENABLE ALWAYS;
UPDATE retyped SET note = 7 WHERE id = 1;
DROP TABLE retyped;

CREATE TABLE logged (id text PRIMARY KEY, v integer);
INSERT INTO logged SELECT g::text, 0 FROM generate_series(1, 2000) g;
SELECT rowbranch.enable('logged');
UPDATE logged SET v = 1;
CREATE TABLE logged_by_two (tenant integer, id integer, v integer, PRIMARY KEY (tenant, id));
INSERT INTO logged_by_two SELECT 1, g, 0 FROM generate_series(1, 2000) g;
SELECT rowbranch.enable('logged_by_two');
UPDATE logged_by_two SET v = 1;
CREATE FUNCTION estimated_rows(statement text) RETURNS numeric LANGUAGE plpgsql AS $$
DECLARE
    plan json;
BEGIN
    EXECUTE 'EXPLAIN (FORMAT JSON) ' || statement INTO plan;
    RETURN (plan -> 0 -> 'Plan' ->> 'Plan Rows')::numeric;
END
$$;
SELECT 'rowbranch_storage.hist_' || 'logged'::regclass::oid AS history \gset
SELECT count(*) AS rows_of_the_history FROM :history;
SELECT estimated_rows('SELECT 1 FROM ' || :'history' || ' h WHERE h.id = ''7''') AS estimated_for_one_key_before_any_analyze;
SELECT 'rowbranch_storage.hist_' || 'logged_by_two'::regclass::oid AS history_by_two \gset
SELECT estimated_rows('SELECT 1 FROM ' || :'history_by_two' || ' h WHERE h.tenant = 1') > 1 AS the_first_column_of_a_key_of_two_is_not_estimated_at_one_row;
DROP FUNCTION estimated_rows(text);
DROP TABLE logged, logged_by_two;

CREATE ROLE regress_rb_owner;
CREATE ROLE regress_rb_member IN ROLE regress_rb_owner;
CREATE ROLE regress_rb_other;
GRANT USAGE ON SCHEMA rowbranch TO regress_rb_owner, regress_rb_member, regress_rb_other;
GRANT EXECUTE ON FUNCTION rowbranch.create_branch(text, text), rowbranch.merge(text), rowbranch.drop_branch(text) TO regress_rb_owner;
GRANT CREATE ON SCHEMA public TO regress_rb_owner;
SET ROLE regress_rb_owner;
CREATE TABLE owned (id integer PRIMARY KEY, v integer);
INSERT INTO owned VALUES (1, 10), (2, 20);
SELECT rowbranch.enable('owned');
SELECT rowbranch.enable('owned');
SELECT rowbranch.create_branch('of_the_owner');
SET rowbranch.branch = 'of_the_owner';
UPDATE owned SET v = 11 WHERE id = 1;
RESET rowbranch.branch;
SELECT rowbranch.merge('of_the_owner');
SELECT rowbranch.drop_branch('of_the_owner');
TABLE owned ORDER BY id;
CREATE FUNCTION public.owners_own() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RETURN NEW; END $$;
CREATE TRIGGER owners_own BEFORE INSERT ON owned FOR EACH ROW EXECUTE FUNCTION public.owners_own();
\set VERBOSITY sqlstate
ALTER TABLE owned DISABLE TRIGGER ALL;
\set ECHO none
SELECT format('ALTER TABLE owned DISABLE TRIGGER %I', tgname) FROM pg_trigger WHERE tgrelid = 'owned'::regclass AND tgisinternal ORDER BY tgname \gexec
SELECT format('DROP TRIGGER %I ON owned', tgname) FROM pg_trigger WHERE tgrelid = 'owned'::regclass AND tgisinternal ORDER BY tgname \gexec
\set ECHO all
\set VERBOSITY terse
ALTER TABLE owned DISABLE TRIGGER USER;
SELECT count(*) FILTER (WHERE tgisinternal AND tgenabled <> 'D') AS triggers_of_the_extension_left_on,
       count(*) FILTER (WHERE NOT tgisinternal AND tgenabled = 'D') AS triggers_of_the_owner_turned_off
  FROM pg_trigger WHERE tgrelid = 'owned'::regclass;
ALTER TABLE owned ENABLE TRIGGER USER;
SELECT rowbranch.create_branch('kept');
UPDATE owned SET v = 21 WHERE id = 2;
SET rowbranch.branch = 'kept';
SELECT v AS the_branch_reads_of_key_2 FROM owned WHERE id = 2;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('kept');
RESET ROLE;
SELECT rowbranch.create_branch('beside_switched_triggers');
ALTER EVENT TRIGGER rowbranch_keep_in_step DISABLE;
BEGIN;
ALTER TABLE owned DISABLE TRIGGER ALL;
UPDATE owned SET v = 12 WHERE id = 1;
ALTER TABLE owned ENABLE TRIGGER ALL;
COMMIT;
ALTER EVENT TRIGGER rowbranch_keep_in_step ENABLE ALWAYS;
ALTER TABLE owned ALTER COLUMN v SET STATISTICS 10, DISABLE TRIGGER ALL;
ALTER TABLE IF EXISTS no_such_table DISABLE TRIGGER ALL;
SELECT count(*) AS triggers_of_the_extension_not_firing_always FROM pg_trigger WHERE tgrelid = 'owned'::regclass AND tgisinternal AND tgenabled <> 'A';
ALTER TABLE owned ENABLE TRIGGER USER;
SET session_replication_role = replica;
UPDATE owned SET v = 22 WHERE id = 2;
RESET session_replication_role;
SET rowbranch.branch = 'beside_switched_triggers';
TABLE owned ORDER BY id;
UPDATE owned SET v = 13 WHERE id = 1;
RESET rowbranch.branch;
SELECT rowbranch.create_branch('of_a_branch', 'beside_switched_triggers');
DO $$
DECLARE
    switch text;
BEGIN
    FOREACH switch IN ARRAY ARRAY['ENABLE REPLICA TRIGGER rowbranch_history', 'ENABLE TRIGGER rowbranch_history', 'ENABLE TRIGGER USER',
                                  'ENABLE TRIGGER ALL', 'DISABLE TRIGGER USER', 'DISABLE TRIGGER rowbranch_history', 'DISABLE TRIGGER ALL'] LOOP
        EXECUTE format('ALTER TABLE %s %s', (SELECT layer FROM rowbranch.enabled WHERE relid = 'owned'::regclass), switch);
        IF EXISTS (SELECT 1 FROM pg_trigger t JOIN rowbranch.enabled e ON t.tgrelid = e.layer WHERE e.relid = 'owned'::regclass AND t.tgenabled <> 'A') THEN
            RAISE EXCEPTION '% switched the trigger of the layer', switch;
        END IF;
    END LOOP;
END
$$;
SET rowbranch.branch = 'beside_switched_triggers';
UPDATE owned SET v = 14 WHERE id = 1;
SET rowbranch.branch = 'of_a_branch';
SELECT v AS the_branch_of_a_branch_reads_of_key_1 FROM owned WHERE id = 1;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('of_a_branch');
SELECT rowbranch.drop_branch('beside_switched_triggers');
CREATE TABLE never_altered (id integer PRIMARY KEY, v integer);
INSERT INTO never_altered VALUES (1, 10), (2, 20);
SELECT rowbranch.enable('never_altered');
SELECT rowbranch.take_pin() AS pin_before_truncate \gset
SET session_replication_role = replica;
TRUNCATE never_altered;
RESET session_replication_role;
SELECT rowbranch.as_of_sql('never_altered', :pin_before_truncate) AS never_altered_before_truncate \gset
SELECT * FROM (:never_altered_before_truncate) at_pin ORDER BY id;
SELECT count(*) AS rows_left_after_truncate FROM never_altered;
DROP TABLE never_altered;
SELECT history AS owned_history, layer AS owned_layer FROM rowbranch.enabled WHERE relid = 'owned'::regclass \gset
CREATE FUNCTION owners_beside_owned() RETURNS TABLE (relations_and_indexes_beside bigint, owner regrole) LANGUAGE sql AS $$
    SELECT count(*), c.relowner::regrole
      FROM rowbranch.enabled e
      JOIN pg_class c ON c.oid IN (e.history, e.layer, e.layer_history)
                      OR c.oid IN (SELECT i.indexrelid FROM pg_index i WHERE i.indrelid IN (e.history, e.layer, e.layer_history))
     WHERE e.relid = 'owned'::regclass
     GROUP BY c.relowner
$$;
SELECT * FROM owners_beside_owned();
SET ROLE regress_rb_owner;
CREATE TRIGGER of_the_owner BEFORE DELETE ON :owned_layer FOR EACH ROW EXECUTE FUNCTION public.owners_own();
RESET ROLE;
ALTER TABLE owned OWNER TO regress_rb_other;
SELECT * FROM owners_beside_owned();
ALTER TABLE owned OWNER TO regress_rb_owner;
SELECT * FROM owners_beside_owned();
DROP FUNCTION owners_beside_owned();
CREATE SCHEMA regress_rb_apart;
CREATE TABLE regress_rb_apart.kept_apart (id integer PRIMARY KEY, v integer);
INSERT INTO regress_rb_apart.kept_apart VALUES (1, 10);
SELECT rowbranch.enable('regress_rb_apart.kept_apart');
GRANT SELECT ON regress_rb_apart.kept_apart TO regress_rb_other;
GRANT EXECUTE ON FUNCTION rowbranch.history(regclass, jsonb) TO regress_rb_other;
SELECT 'regress_rb_apart.kept_apart'::regclass::oid AS kept_apart \gset
SET ROLE regress_rb_other;
SELECT count(*) AS past_read_by_a_role_that_may_not_use_the_schema_of_the_table FROM rowbranch.history(:kept_apart, '{"id": 1}');
RESET ROLE;
REVOKE EXECUTE ON FUNCTION rowbranch.history(regclass, jsonb) FROM regress_rb_other;
DROP SCHEMA regress_rb_apart CASCADE;
SET ROLE regress_rb_owner;
CREATE FUNCTION public.told(a integer, b integer) RETURNS float8 LANGUAGE plpgsql IMMUTABLE AS $$
BEGIN
    RAISE EXCEPTION 'the code of the type of a column ran as %', current_user;
END
$$;
CREATE TYPE public.spans AS RANGE (subtype = integer, subtype_diff = public.told);
CREATE TABLE spanned (id integer PRIMARY KEY, span public.spans);
INSERT INTO spanned SELECT n, public.spans(n, n + 10) FROM generate_series(1, 20) AS n;
RESET ROLE;
ALTER EVENT TRIGGER rowbranch_keep_in_step DISABLE;
SELECT rowbranch.enable('spanned');
ALTER EVENT TRIGGER rowbranch_keep_in_step ENABLE ALWAYS;
UPDATE spanned SET span = public.spans(id, id + 20);
SELECT history AS spanned_history FROM rowbranch.enabled WHERE relid = 'spanned'::regclass \gset
ANALYZE :spanned_history;
DROP TABLE spanned;
DROP TYPE public.spans;
DROP FUNCTION public.told(integer, integer);
SET ROLE regress_rb_other;
SELECT rowbranch.enable('owned');
SELECT rowbranch.disable('owned');
\set VERBOSITY sqlstate
SELECT rowbranch.enable(NULL);
SELECT rowbranch.disable(0::oid::regclass);
\set VERBOSITY terse
RESET ROLE;
SET ROLE regress_rb_member;
SELECT rowbranch.disable('owned');
RESET ROLE;
SELECT to_regclass(:'owned_history') IS NULL AS history_is_gone, to_regclass(:'owned_layer') IS NULL AS layer_is_gone;
SELECT count(*) AS triggers_of_the_extension_left FROM pg_trigger WHERE tgrelid = 'owned'::regclass AND tgisinternal;
SET allow_in_place_tablespaces = true;
CREATE TABLESPACE regress_rb_closed LOCATION '';
RESET allow_in_place_tablespaces;
CREATE ACCESS METHOD regress_rb_heap TYPE TABLE HANDLER heap_tableam_handler;
SET ROLE regress_rb_owner;
CREATE FUNCTION public.caught(left_kind "char", right_kind "char") RETURNS boolean LANGUAGE plpgsql AS $$
BEGIN
    RAISE NOTICE 'an operator from the search_path of the caller ran inside enable()';
    RETURN left_kind OPERATOR(pg_catalog.<>) right_kind;
END
$$;
CREATE OPERATOR public.<> (LEFTARG = "char", RIGHTARG = "char", FUNCTION = public.caught);
SET search_path = public, pg_catalog;
SET default_tablespace = regress_rb_closed;
SET default_table_access_method = regress_rb_heap;
SELECT rowbranch.enable('owned');
CREATE INDEX owned_v ON owned (v) TABLESPACE pg_default;
RESET default_table_access_method;
RESET default_tablespace;
RESET search_path;
RESET ROLE;
SELECT history AS owned_history, layer AS owned_layer FROM rowbranch.enabled WHERE relid = 'owned'::regclass \gset
SELECT count(*) FILTER (WHERE c.reltablespace <> 0) AS relations_beside_in_the_tablespace_of_the_caller,
       count(*) FILTER (WHERE c.relam <> (SELECT oid FROM pg_am WHERE amname = 'heap')) AS relations_beside_of_the_access_method_of_the_caller
  FROM rowbranch.enabled e
  JOIN pg_class c ON c.oid IN (e.history, e.layer, e.layer_history)
 WHERE e.relid = 'owned'::regclass;
SELECT count(*) AS indexes_beside, count(*) FILTER (WHERE c.reltablespace <> 0) AS indexes_beside_in_the_tablespace_of_the_caller
  FROM rowbranch.enabled e
  JOIN pg_index i ON i.indrelid IN (e.history, e.layer, e.layer_history)
  JOIN pg_class c ON c.oid = i.indexrelid
 WHERE e.relid = 'owned'::regclass;
SET ROLE regress_rb_owner;
DROP TABLE owned;
RESET ROLE;
SELECT to_regclass(:'owned_history') IS NULL AS history_is_gone, to_regclass(:'owned_layer') IS NULL AS layer_is_gone;
DROP ACCESS METHOD regress_rb_heap;
DROP TABLESPACE regress_rb_closed;
DROP OWNED BY regress_rb_owner, regress_rb_member, regress_rb_other;
DROP ROLE regress_rb_owner, regress_rb_member, regress_rb_other;

CREATE TABLE started (id integer PRIMARY KEY, body text);
INSERT INTO started VALUES (1, 'committed'), (2, 'committed');
SELECT rowbranch.take_pin() AS pin_before_enable \gset
BEGIN;
UPDATE started SET body = 'written before enable' WHERE id = 1;
INSERT INTO started VALUES (3, 'written before enable');
SELECT rowbranch.enable('started');
SELECT rowbranch.take_pin() AS pin_after_enable \gset
UPDATE started SET body = 'written after the pin';
DELETE FROM started WHERE id = 3;
COMMIT;
SELECT rowbranch.as_of_sql('started', :pin_after_enable) AS started_at_pin \gset
SELECT * FROM (:started_at_pin) at_pin ORDER BY id;
SELECT rowbranch.as_of_sql('started', :pin_before_enable) AS started_when_enabled \gset
SELECT * FROM (:started_when_enabled) at_pin ORDER BY id;

CREATE TABLE touched (id integer PRIMARY KEY, body text);
CREATE FUNCTION touch_at_once() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    UPDATE touched SET body = body || ', touched' WHERE id = NEW.id;
    RETURN NULL;
END
$$;
CREATE TRIGGER a_touch_at_once AFTER INSERT ON touched FOR EACH ROW EXECUTE FUNCTION touch_at_once();
BEGIN;
SELECT rowbranch.enable('touched');
SELECT rowbranch.take_pin() AS pin_before_the_row \gset
INSERT INTO touched VALUES (1, 'inserted by the transaction that enabled');
COMMIT;
SELECT rowbranch.as_of_sql('touched', :pin_before_the_row) AS touched_at_pin \gset
SELECT * FROM (:touched_at_pin) at_pin ORDER BY id;

CREATE TABLE enabled_twice (id integer PRIMARY KEY, body text);
BEGIN;
INSERT INTO enabled_twice VALUES (1, 'written first');
SAVEPOINT before_enable;
SELECT rowbranch.enable('enabled_twice');
ROLLBACK TO before_enable;
UPDATE enabled_twice SET body = 'written before the second enable';
SELECT rowbranch.enable('enabled_twice');
SELECT rowbranch.take_pin() AS pin_after_the_second \gset
UPDATE enabled_twice SET body = 'written after the pin';
COMMIT;
SELECT rowbranch.as_of_sql('enabled_twice', :pin_after_the_second) AS enabled_twice_at_pin \gset
SELECT * FROM (:enabled_twice_at_pin) at_pin ORDER BY id;

\setenv PGDATABASE :DBNAME
CREATE ROLE regress_rb_cleaner;
CREATE ROLE regress_rb_deleter;
CREATE TABLE emptied (id integer PRIMARY KEY, v text);
INSERT INTO emptied VALUES (1, 'one'), (2, 'two'), (3, 'three');
SELECT rowbranch.enable('emptied');
GRANT TRUNCATE ON emptied TO regress_rb_cleaner;
GRANT DELETE ON emptied TO regress_rb_deleter;
CREATE TABLE emptying (fired text, rows_then bigint);
CREATE FUNCTION note_emptying() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER AS $$
BEGIN
    INSERT INTO emptying SELECT TG_WHEN || ' ' || TG_OP, count(*) FROM emptied;
    RETURN OLD;
END $$;
CREATE TRIGGER a_before BEFORE TRUNCATE ON emptied FOR EACH STATEMENT EXECUTE FUNCTION note_emptying();
CREATE TRIGGER z_before BEFORE TRUNCATE ON emptied FOR EACH STATEMENT EXECUTE FUNCTION note_emptying();
CREATE TRIGGER after_it AFTER TRUNCATE ON emptied FOR EACH STATEMENT EXECUTE FUNCTION note_emptying();
CREATE TRIGGER row_deleted BEFORE DELETE ON emptied FOR EACH ROW EXECUTE FUNCTION note_emptying();
SELECT rowbranch.create_branch('before_emptying');
SET rowbranch.branch = 'before_emptying';
UPDATE emptied SET v = 'three on the branch' WHERE id = 3;
RESET rowbranch.branch;
UPDATE emptied SET v = 'two, later' WHERE id = 2;
BEGIN;
TRUNCATE emptied;
SELECT count(*) AS rows_inside_the_transaction FROM emptied;
ROLLBACK;
SELECT count(*) AS rows_after_the_rollback FROM emptied;
SET ROLE regress_rb_deleter;
TRUNCATE emptied;
RESET ROLE;
SET ROLE regress_rb_cleaner;
TRUNCATE emptied;
RESET ROLE;
TABLE emptying;
SELECT count(*) AS rows_on_main FROM emptied;
SET rowbranch.branch = 'before_emptying';
TABLE emptied ORDER BY id;
RESET rowbranch.branch;
SELECT pk, base_row, branch_row, parent_row FROM rowbranch.conflicts('before_emptying');
INSERT INTO emptied VALUES (1, 'one again');
SELECT rowbranch.create_branch('between_two');
BEGIN;
INSERT INTO emptied VALUES (9, 'nine');
UPDATE emptied SET v = 'one, changed' WHERE id = 1;
TRUNCATE emptied;
INSERT INTO emptied VALUES (11, 'eleven');
COMMIT;
TABLE emptied ORDER BY id;
SET rowbranch.branch = 'between_two';
TABLE emptied ORDER BY id;
SET rowbranch.branch = 'before_emptying';
TABLE emptied ORDER BY id;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('between_two');
SELECT rowbranch.drop_branch('before_emptying');

BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT count(*) AS rows_in_the_snapshot FROM emptied;
\! psql -X -q -At -c "UPDATE emptied SET v = 'eleven, changed after the snapshot' WHERE id = 11" -c "INSERT INTO emptied VALUES (12, 'twelve, inserted after the snapshot')" -c "SELECT rowbranch.create_branch('made_after_the_snapshot')"
TRUNCATE emptied;
COMMIT;
SELECT count(*) AS rows_on_main FROM emptied;
SET rowbranch.branch = 'made_after_the_snapshot';
TABLE emptied ORDER BY id;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('made_after_the_snapshot');

CREATE TABLE numbered (id serial PRIMARY KEY, v text);
INSERT INTO numbered (v) VALUES ('a'), ('b');
SELECT rowbranch.enable('numbered');
TRUNCATE numbered RESTART IDENTITY;
TRUNCATE emptied, numbered RESTART IDENTITY;
TRUNCATE emptied RESTART IDENTITY;
TRUNCATE numbered CONTINUE IDENTITY;
INSERT INTO numbered (v) VALUES ('c') RETURNING id;
CREATE TABLE listed (v text);
CREATE TABLE numbered_below (id serial PRIMARY KEY) INHERITS (listed);
INSERT INTO numbered_below (v) VALUES ('a'), ('b');
SELECT rowbranch.enable('numbered_below');
TRUNCATE listed RESTART IDENTITY;
INSERT INTO numbered_below (v) VALUES ('c') RETURNING id;
CREATE TABLE emptied_first (id integer);
CREATE TABLE emptied_inside (id integer);
CREATE FUNCTION empty_another() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN TRUNCATE emptied_inside; RETURN NULL; END $$;
CREATE TRIGGER empties_another BEFORE TRUNCATE ON emptied_first FOR EACH STATEMENT EXECUTE FUNCTION empty_another();
TRUNCATE emptied_first, numbered RESTART IDENTITY;
INSERT INTO numbered (v) VALUES ('d') RETURNING id;
CREATE OR REPLACE FUNCTION empty_another() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN TRUNCATE numbered_below RESTART IDENTITY; RETURN NULL; EXCEPTION WHEN feature_not_supported THEN RETURN NULL; END $$;
TRUNCATE emptied_first, numbered;
SELECT count(*) AS rows_after_an_inner_restart_was_refused_and_caught FROM numbered;
COPY numbered TO STDOUT (FREEZE);
BEGIN;
TRUNCATE numbered;
COPY numbered (v) FROM PROGRAM 'echo frozen' (FREEZE);
ROLLBACK;
COPY numbered (v) FROM PROGRAM 'echo not frozen' (FREEZE false);
SELECT v FROM numbered ORDER BY id;

CREATE TABLE referenced (id integer PRIMARY KEY);
INSERT INTO referenced VALUES (1);
CREATE TABLE referencing (id integer PRIMARY KEY, referenced_id integer REFERENCES referenced);
INSERT INTO referencing VALUES (1, 1);
SELECT rowbranch.enable('referencing');
SELECT rowbranch.create_branch('with_referencing');
TRUNCATE referenced;
TRUNCATE referenced CASCADE;
SELECT (SELECT count(*) FROM referenced) AS referenced_rows, (SELECT count(*) FROM referencing) AS referencing_rows;
SET rowbranch.branch = 'with_referencing';
TABLE referencing;
RESET rowbranch.branch;

CREATE TABLE above (id integer PRIMARY KEY, v text);
CREATE TABLE below (PRIMARY KEY (id)) INHERITS (above);
INSERT INTO below VALUES (1, 'one');
SELECT rowbranch.enable('below');
SELECT rowbranch.create_branch('with_below');
SET rowbranch.branch = 'with_below';
TRUNCATE above;
RESET rowbranch.branch;
SELECT count(*) AS rows_of_below_on_main FROM below;
TRUNCATE above;
SELECT count(*) AS rows_of_below_on_main FROM below;
SET rowbranch.branch = 'with_below';
TABLE below;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('with_below');
SELECT rowbranch.drop_branch('with_referencing');
DROP TABLE emptied, emptying, numbered, referencing, referenced, below, above;
DROP FUNCTION note_emptying();
DROP TABLE numbered_below, listed, emptied_first, emptied_inside;
DROP FUNCTION empty_another();
DROP ROLE regress_rb_cleaner, regress_rb_deleter;

CREATE TABLE own_numbers (id bigint GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY, v text);
SELECT rowbranch.enable('own_numbers');
SELECT rowbranch.create_branch('with_own_numbers');
\c -
INSERT INTO own_numbers (id, v) VALUES (100, 'a');
UPDATE own_numbers SET v = 'b' WHERE id = 100;
SELECT rowbranch.create_tag('of_own_numbers');
SELECT lastval();
INSERT INTO own_numbers (v) VALUES ('c');
SELECT lastval();
UPDATE own_numbers SET v = 'd';
SELECT lastval() AS after_an_update;
SELECT rowbranch.create_branch('of_other_numbers');
SELECT lastval() AS after_a_branch_is_made;
SET rowbranch.branch = 'with_own_numbers';
INSERT INTO own_numbers (v) VALUES ('e');
UPDATE own_numbers SET id = 50 WHERE v = 'e';
SELECT lastval() AS after_writes_on_a_branch;
RESET rowbranch.branch;
SELECT rowbranch.merge('with_own_numbers');
SELECT lastval() AS after_a_merge;
SELECT rowbranch.drop_branch('with_own_numbers');
SELECT rowbranch.drop_branch('of_other_numbers');
SELECT rowbranch.drop_tag('of_own_numbers');

CREATE TABLE turned (id integer PRIMARY KEY, v text);
INSERT INTO turned VALUES (1, 'first');
SELECT rowbranch.enable('turned');
SELECT history AS turned_history FROM rowbranch.enabled WHERE relid = 'turned'::regclass \gset
SELECT rowbranch.create_tag('turned_before');
UPDATE turned SET v = 'second' WHERE id = 1;
SELECT rowbranch.pin_reserve();
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT v FROM turned;
\! psql -X -q -At -c "UPDATE turned SET v = 'third' WHERE id = 1" -c "UPDATE turned SET v = 'fourth' WHERE id = 1" -c "UPDATE turned SET v = 'fifth' WHERE id = 1"
SELECT rowbranch.create_tag('turned_held');
COMMIT;
SET rowbranch.branch = 'turned_held';
SELECT * FROM turned;
RESET rowbranch.branch;
UPDATE turned SET v = 'sixth' WHERE id = 1;
UPDATE :turned_history SET rb_died_seq = rb_died_seq + 4294967294 WHERE v = 'fifth';
UPDATE turned SET v = 'seventh' WHERE id = 1;
UPDATE :turned_history SET rb_died_seq = rb_died_seq - 4294967294 WHERE v = 'fifth';
UPDATE turned SET v = 'seventh' WHERE id = 1;
UPDATE turned SET v = 'eighth' WHERE id = 1;
SELECT rb_died_seq % 4294967296 AS nth_after_its_pin, v FROM :turned_history ORDER BY rb_died_seq;
SELECT rowbranch.drop_tag(name) FROM rowbranch.tags() WHERE name LIKE 'turned%';
DROP TABLE own_numbers, turned;

CREATE TABLE beside_a_truncate (id integer PRIMARY KEY, v text);
INSERT INTO beside_a_truncate VALUES (1, 'one'), (2, 'two');
SELECT rowbranch.enable('beside_a_truncate');
SELECT rowbranch.create_branch('older');
SELECT rowbranch.create_tag('older_tag');
SET rowbranch.branch = 'older';
UPDATE beside_a_truncate SET v = 'one of the branch' WHERE id = 1;
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT 1 AS snapshot_taken;
\! psql -X -q -At -c "BEGIN" -c "TRUNCATE beside_a_truncate" -c "ROLLBACK"
SAVEPOINT before_the_truncate;
TABLE beside_a_truncate ORDER BY id;
ROLLBACK TO before_the_truncate;
\! psql -X -q -At -c "SET lock_timeout = '10s'" -c "TRUNCATE beside_a_truncate"
SAVEPOINT after_the_truncate;
TABLE beside_a_truncate ORDER BY id;
ROLLBACK TO after_the_truncate;
DELETE FROM beside_a_truncate WHERE id = 2;
ROLLBACK TO after_the_truncate;
SET LOCAL rowbranch.branch = 'older_tag';
TABLE beside_a_truncate ORDER BY id;
ROLLBACK TO after_the_truncate;
SET LOCAL rowbranch.branch = 'main';
SELECT op, new_row FROM rowbranch.diff('older');
ROLLBACK;
TABLE beside_a_truncate ORDER BY id;
RESET rowbranch.branch;
INSERT INTO beside_a_truncate VALUES (3, 'three');
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT 1 AS snapshot_taken;
SAVEPOINT released;
TRUNCATE beside_a_truncate;
RELEASE released;
SET LOCAL rowbranch.branch = 'older';
TABLE beside_a_truncate ORDER BY id;
COMMIT;
INSERT INTO beside_a_truncate VALUES (4, 'four');
SELECT rowbranch.create_branch('later_than_a_truncate');
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT 1 AS snapshot_taken;
\! psql -X -q -At -c "SET lock_timeout = '10s'" -c "TRUNCATE beside_a_truncate"
SAVEPOINT after_the_truncate;
SET LOCAL rowbranch.branch = 'later_than_a_truncate';
TABLE beside_a_truncate ORDER BY id;
ROLLBACK TO after_the_truncate;
TRUNCATE beside_a_truncate;
ROLLBACK;
SET rowbranch.branch = 'later_than_a_truncate';
TABLE beside_a_truncate ORDER BY id;
RESET rowbranch.branch;
INSERT INTO beside_a_truncate VALUES (5, 'five');
SELECT rowbranch.create_branch('at_five');
CREATE FUNCTION rows_at_five() RETURNS bigint LANGUAGE plpgsql STABLE SET rowbranch.branch = 'at_five' AS $$ BEGIN RETURN (SELECT count(*) FROM beside_a_truncate); END $$;
CREATE FUNCTION empty_it() RETURNS text LANGUAGE plpgsql AS $$ BEGIN TRUNCATE beside_a_truncate; RETURN 'emptied'; END $$;
SELECT empty_it(), rows_at_five();
BEGIN;
DECLARE beside_two_truncates CURSOR FOR SELECT n, CASE WHEN n = 2 THEN rows_at_five() END AS rows_at_five FROM generate_series(1, 2) AS n;
FETCH beside_two_truncates;
\! psql -X -q -At -c "SET lock_timeout = '10s'" -c "TRUNCATE beside_a_truncate"
TRUNCATE beside_a_truncate;
FETCH beside_two_truncates;
ROLLBACK;
BEGIN;
TRUNCATE beside_a_truncate;
TRUNCATE beside_a_truncate;
SELECT rows_at_five();
COMMIT;
DROP FUNCTION rows_at_five(), empty_it();
SELECT rowbranch.drop_branch('at_five');
SELECT rowbranch.drop_branch('later_than_a_truncate');
SELECT rowbranch.drop_tag('older_tag');
SELECT rowbranch.drop_branch('older');
DROP TABLE beside_a_truncate;
CREATE TABLE reindexed (id integer PRIMARY KEY, v text);
INSERT INTO reindexed VALUES (1, 'one'), (2, 'two'), (3, 'three'), (4, 'four');
SELECT rowbranch.enable('reindexed'), rowbranch.create_branch('beside_a_reindex'), rowbranch.create_tag('before_a_reindex');
UPDATE reindexed SET v = 'main' WHERE id = 1;
SET rowbranch.branch = 'beside_a_reindex';
UPDATE reindexed SET v = 'branch' WHERE id = 3;
RESET rowbranch.branch;
REINDEX SCHEMA CONCURRENTLY rowbranch_storage;
UPDATE reindexed SET v = 'main again' WHERE id IN (1, 2);
SET rowbranch.branch = 'beside_a_reindex';
UPDATE reindexed SET v = 'branch again' WHERE id IN (3, 4);
SELECT * FROM reindexed ORDER BY id;
SET rowbranch.branch = 'before_a_reindex';
SELECT * FROM reindexed ORDER BY id;
RESET rowbranch.branch;
SELECT rowbranch.merge('beside_a_reindex');
SELECT * FROM reindexed ORDER BY id;
SELECT rowbranch.drop_branch('beside_a_reindex'), rowbranch.drop_tag('before_a_reindex');
DROP TABLE reindexed;
SET client_min_messages = error;
CREATE PUBLICATION of_every_table FOR ALL TABLES;
RESET client_min_messages;
CREATE TABLE published (id integer PRIMARY KEY, v text, doubled integer GENERATED ALWAYS AS (id * 2) STORED);
CREATE TABLE published_by_a_made_key (n integer, id integer GENERATED ALWAYS AS (n + 1) STORED PRIMARY KEY);
INSERT INTO published VALUES (1, 'one'), (2, 'two');
SELECT rowbranch.enable('published'), rowbranch.enable('published_by_a_made_key'), rowbranch.create_tag('of_the_published');
SELECT rowbranch.create_branch('merged_beside_a_publication'), rowbranch.create_branch('dropped_beside_a_publication');
UPDATE published SET v = 'main' WHERE id = 1;
SET rowbranch.branch = 'dropped_beside_a_publication';
UPDATE published SET v = 'dropped' WHERE id = 2;
SET rowbranch.branch = 'merged_beside_a_publication';
UPDATE published SET v = 'merged' WHERE id = 2;
SELECT rowbranch.merge_from('main');
RESET rowbranch.branch;
SELECT rowbranch.merge('merged_beside_a_publication');
SELECT rowbranch.drop_branch('merged_beside_a_publication'), rowbranch.drop_branch('dropped_beside_a_publication'), rowbranch.drop_tag('of_the_published');
UPDATE published SET v = 'main again' WHERE id = 1;
SELECT * FROM published ORDER BY id;
DROP PUBLICATION of_every_table;
DROP TABLE published, published_by_a_made_key;
