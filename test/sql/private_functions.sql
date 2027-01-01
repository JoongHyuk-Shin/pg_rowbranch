\set VERBOSITY terse
SET client_min_messages = warning;
CREATE EXTENSION IF NOT EXISTS pg_rowbranch;
RESET client_min_messages;

CREATE TABLE guard_probe (id integer PRIMARY KEY, n integer);
SELECT rowbranch.enable('guard_probe');
CREATE FUNCTION pg_temp.answer(call text) RETURNS text LANGUAGE plpgsql AS
$$ BEGIN EXECUTE call; RETURN 'went through'; EXCEPTION WHEN others THEN RETURN sqlstate || ' ' || sqlerrm; END $$;

CREATE ROLE regress_rb_guard;
GRANT USAGE ON SCHEMA rowbranch TO regress_rb_guard;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA rowbranch TO regress_rb_guard;
CREATE ROLE regress_rb_super SUPERUSER;

CREATE TEMP VIEW private_functions AS
SELECT p.proname, format('SELECT rowbranch.%I(%s)', p.proname, string_agg(CASE given.type
           WHEN 'record'::regtype THEN 'ROW(1)'
           WHEN 'pg_node_tree'::regtype THEN '(SELECT adbin FROM pg_attrdef LIMIT 1)'
           ELSE format('%L::%s', CASE WHEN given.type = 'regclass'::regtype THEN 'guard_probe' WHEN given.type = 'pg_snapshot'::regtype THEN '1:1:' WHEN given.type::regtype::text LIKE '%[]' THEN '{}' ELSE '1' END, given.type::regtype)
       END, ', ' ORDER BY given.place) FILTER (WHERE given.place IS NOT NULL)) AS call
  FROM pg_proc p LEFT JOIN LATERAL unnest(p.proargtypes::oid[]) WITH ORDINALITY AS given(type, place) ON true
 WHERE p.pronamespace = 'rowbranch'::regnamespace AND p.prolang = (SELECT oid FROM pg_language WHERE lanname = 'c')
   AND p.prorettype NOT IN ('trigger'::regtype, 'event_trigger'::regtype) AND p.prosrc NOT IN ('rowbranch_call_body', 'rowbranch_rows_of_body')
   AND NOT has_function_privilege('public', p.oid, 'EXECUTE')
 GROUP BY p.oid;
CREATE TEMP VIEW not_refused AS
SELECT call, answer FROM (SELECT *, pg_temp.answer(call) FROM private_functions) AS asked
 WHERE answer <> format('42501 rowbranch.%s() runs only as part of a call of the extension', proname);
GRANT SELECT ON private_functions, not_refused TO regress_rb_guard;
SELECT count(*) FROM private_functions;

BEGIN;
LOCK TABLE guard_probe IN ACCESS EXCLUSIVE MODE;
PREPARE TRANSACTION 'holds_guard_probe';
SET lock_timeout = '100ms';
SET ROLE regress_rb_guard;
SELECT * FROM not_refused ORDER BY call;
RESET ROLE;
RESET lock_timeout;
ROLLBACK PREPARED 'holds_guard_probe';

SET ROLE regress_rb_guard;
BEGIN;
SAVEPOINT refused;
SELECT rowbranch.note_rows_without_history();
ROLLBACK TO refused;
SELECT rowbranch.create_branch('guard_mine');
ROLLBACK;
CREATE FUNCTION pg_temp.through_a_definer() RETURNS text LANGUAGE sql SECURITY DEFINER AS 'SELECT rowbranch.session_branch()';
SELECT pg_temp.answer($$SELECT rowbranch.enable('guard_probe')$$), pg_temp.answer($$SELECT rowbranch.disable('guard_probe')$$),
       pg_temp.answer($$SELECT rowbranch.set_merge_rule('guard_probe', 'n', 'mine')$$);
RESET ROLE;
SELECT pg_temp.through_a_definer();

SELECT rolname AS maker FROM pg_proc JOIN pg_roles r ON r.oid = proowner WHERE proname = 'session_branch' \gset
ALTER SCHEMA rowbranch OWNER TO regress_rb_super;
GRANT SELECT, INSERT, UPDATE, DELETE ON guard_probe TO regress_rb_guard;
SET ROLE regress_rb_guard;
SELECT rowbranch.create_branch('guard_mine');
SELECT rowbranch.create_tag('guard_tag');
SET rowbranch.branch = 'guard_mine';
INSERT INTO guard_probe VALUES (1, 10);
RESET rowbranch.branch;
SELECT rowbranch.merge('guard_mine');
SELECT * FROM guard_probe;
SELECT rowbranch.drop_tag('guard_tag');
SELECT rowbranch.drop_branch('guard_mine');
SELECT * FROM not_refused ORDER BY call;
RESET ROLE;
GRANT regress_rb_super TO regress_rb_guard;
SET ROLE regress_rb_guard;
SELECT rowbranch.session_branch() AS as_a_member_of_the_owner_of_the_schema;
RESET ROLE;
REVOKE regress_rb_super FROM regress_rb_guard;
ALTER SCHEMA rowbranch OWNER TO :"maker";
ALTER FUNCTION rowbranch.session_branch() OWNER TO regress_rb_guard;
SET ROLE regress_rb_guard;
SELECT rowbranch.session_branch() AS as_the_owner_of_the_function;
RESET ROLE;
ALTER FUNCTION rowbranch.session_branch() OWNER TO :"maker";

SELECT listed.proname, listed.args, kind.kind
  FROM (SELECT p.proname, pg_catalog.pg_get_function_identity_arguments(p.oid) AS args
          FROM pg_catalog.pg_proc p
          JOIN pg_catalog.pg_namespace s ON s.oid = p.pronamespace
          JOIN pg_catalog.pg_language l ON l.oid = p.prolang
         WHERE s.nspname = 'rowbranch' AND (l.lanname = 'c' OR p.prosecdef)) listed
  FULL JOIN (VALUES
  ('add_layer_trigger',           'extension body only'),
  ('add_system_triggers',         'extension body only'),
  ('alter_as_the_owner',          'extension body only'),
  ('as_bound_role',               'extension body only'),
  ('ask_if_inherited',            'open to every role'),
  ('bind_role',                   'documented call'),
  ('bind_to_table',               'extension body only'),
  ('bound_role_in',               'open to every role'),
  ('bound_role_out',              'open to every role'),
  ('bound_roles',                 'documented call'),
  ('branches',                    'documented call'),
  ('change_layer_trigger',        'extension body only'),
  ('changed_columns_noted',       'open to every role'),
  ('check_is_copied',             'extension body only'),
  ('conflicts',                   'documented call'),
  ('conflicts_from',              'documented call'),
  ('copy_check',                  'extension body only'),
  ('copy_generation_expression',  'extension body only'),
  ('copy_index',                  'extension body only'),
  ('copy_missing_value',          'extension body only'),
  ('copy_rows',                   'extension body only'),
  ('create_branch',               'documented call'),
  ('create_tag',                  'documented call'),
  ('decided_from',                'documented call'),
  ('delete_rows_of',              'extension body only'),
  ('delete_versions_not_read',    'extension body only'),
  ('diff',                        'documented call'),
  ('disable',                     'owns the argument'),
  ('drop_beside',                 'extension body only'),
  ('drop_branch',                 'documented call'),
  ('drop_copy',                   'extension body only'),
  ('drop_layer_trigger',          'extension body only'),
  ('drop_tag',                    'documented call'),
  ('drop_view_of_a_branch',       'extension body only'),
  ('enable',                      'owns the argument'),
  ('enabled_tables',              'extension body only'),
  ('expressions_are_copied',      'extension body only'),
  ('fires_triggers',              'open to every role'),
  ('forget_bindings',             'trigger'),
  ('forget_plans',                'extension body only'),
  ('generation_expression_is_copied', 'extension body only'),
  ('give_from',                   'extension body only'),
  ('goes_by_name',                'extension body only'),
  ('has_a_key',                   'open to every role'),
  ('has_another_owner',           'extension body only'),
  ('has_column_made_from_tableoid', 'extension body only'),
  ('has_left_its_source',         'open to every role'),
  ('has_pending_trigger_events',  'extension body only'),
  ('has_rows_died_after',         'extension body only'),
  ('has_rows_of',                 'extension body only'),
  ('has_run_an_action',           'extension body only'),
  ('hidden_keys_read',            'extension body only'),
  ('history',                     'documented call'),
  ('hold',                        'extension body only'),
  ('hold_if_free',                'extension body only'),
  ('hold_to_follow',              'extension body only'),
  ('image_of',                    'extension body only'),
  ('is_an_index_made_now',        'extension body only'),
  ('is_cast_on_assignment',       'extension body only'),
  ('is_compared_by_names',        'extension body only'),
  ('is_fired',                    'open to every role'),
  ('is_fired_by_a_key_move',      'open to every role'),
  ('is_given_to_names_by',        'extension body only'),
  ('is_given_values_by_the_statement', 'extension body only'),
  ('is_inherited',                'open to every role'),
  ('is_inherited_support',        'open to every role'),
  ('is_kept_by_known_code',       'extension body only'),
  ('is_policed',                  'open to every role'),
  ('is_row_of_image',             'open to every role'),
  ('is_row_shown',                'open to every role'),
  ('is_to_be_asked_about',        'extension body only'),
  ('keep_in_step',                'trigger'),
  ('keep_in_step_ahead_of_a_branch', 'extension body only'),
  ('keep_rewrites_from_branches', 'trigger'),
  ('keep_rows',                   'extension body only'),
  ('keys_broken',                 'extension body only'),
  ('kept_key',                    'open to every role'),
  ('key_is_in_the_way',           'open to every role'),
  ('key_under_fixed_settings',    'open to every role'),
  ('leave_applied_row_out',       'trigger'),
  ('leave_layer_behind',          'extension body only'),
  ('look_at_columns',             'extension body only'),
  ('make_view_of_a_branch',       'extension body only'),
  ('merge',                       'documented call'),
  ('merge_from',                  'documented call'),
  ('merge_rules',                 'documented call'),
  ('method_that_excludes',        'extension body only'),
  ('next_layer',                  'extension body only'),
  ('note_a_partition_taken_off',  'trigger'),
  ('note_changed_columns',        'open to every role'),
  ('note_rows_not_written',       'open to every role'),
  ('note_rows_without_history',   'extension body only'),
  ('passes_the_policies',         'open to every role'),
  ('pin_reserve',                 'extension body only'),
  ('pin_state',                   'open to every role'),
  ('prune',                       'documented call'),
  ('raise_check_of_view',         'open to every role'),
  ('record_history',              'trigger'),
  ('record_truncate',             'trigger'),
  ('reads_every_row',             'open to every role'),
  ('refuse_a_written_image',      'open to every role'),
  ('refuse_code_without_a_path_of', 'open to every role'),
  ('refuse_left_behind',          'reads the branch list'),
  ('refuse_rows_newer_than_the_snapshot', 'extension body only'),
  ('refuse_rows_under_a_lock',    'extension body only'),
  ('relay_before',                'trigger'),
  ('relay_moved_key',             'trigger'),
  ('relay_row',                   'trigger'),
  ('relay_to_transition_tables',  'trigger'),
  ('resolve',                     'documented call'),
  ('resolve_rows',                'documented call'),
  ('role_of',                     'extension body only'),
  ('row_as_listed',               'open to every role'),
  ('row_as_seen',                 'open to every role'),
  ('rows_as',                     'extension body only'),
  ('rows_holding',                'open to every role'),
  ('same_key',                    'open to every role'),
  ('same_key_support',            'open to every role'),
  ('same_value',                  'open to every role'),
  ('same_value_support',          'open to every role'),
  ('same_values',                 'open to every role'),
  ('session_branch',              'extension body only'),
  ('set_merge_rule',              'owns the argument'),
  ('snapshot_is_outdated',        'extension body only'),
  ('table_is_held',               'extension body only'),
  ('tags',                        'documented call'),
  ('take_pin',                    'extension body only'),
  ('take_pin_of_a_tag',           'extension body only'),
  ('unbind_from_table',           'extension body only'),
  ('unbind_role',                 'documented call'),
  ('unbind_role_by_name',         'documented call'),
  ('values_are_asked_about_later', 'open to every role'),
  ('wait_for_a_validation',       'extension body only'),
  ('was_a_child_of_the_row',      'open to every role')
  ) AS kind(proname, kind) ON kind.proname = listed.proname
 ORDER BY listed.proname, listed.args;

\echo a condition of a table is not taken for a question that a read of a branch asks
CREATE TABLE asked_by_a_check (id integer PRIMARY KEY);
SELECT rowbranch.enable('asked_by_a_check'), rowbranch.create_branch('asked');
SET rowbranch.branch = 'asked';
INSERT INTO asked_by_a_check VALUES (1);
RESET rowbranch.branch;
ALTER TABLE asked_by_a_check ADD CHECK (rowbranch.ask_if_inherited(NULL, 'pg_class', NULL, NULL, NULL, 1, '3', '3:3:', false, id));
SELECT rowbranch.drop_branch('asked');
DROP TABLE asked_by_a_check;

\echo a function that 0.1 declared says how to go on, and so do the calls that are left in a database of 0.1
\set VERBOSITY default
CREATE FUNCTION same_in_0_1(anycompatible, anycompatible) RETURNS boolean LANGUAGE c IMMUTABLE AS 'pg_rowbranch', 'rowbranch_same';
CREATE FUNCTION same_support_in_0_1(internal) RETURNS internal LANGUAGE c AS 'pg_rowbranch', 'rowbranch_same_support';
SELECT same_in_0_1(1, 1);
ALTER FUNCTION same_in_0_1(anycompatible, anycompatible) SUPPORT same_support_in_0_1;
SELECT same_in_0_1(n, 1) FROM guard_probe;
\set VERBOSITY terse
BEGIN;
ALTER FUNCTION rowbranch.disable_and_follow(regclass, text) RENAME TO not_in_0_1;
SELECT rowbranch.disable('guard_probe');
ROLLBACK;
DROP FUNCTION same_in_0_1(anycompatible, anycompatible), same_support_in_0_1(internal);

\echo disable() names the branches and tags only to a role that may list them
\set VERBOSITY default
\set SHOW_CONTEXT never
CREATE ROLE regress_rb_keeper;
GRANT USAGE ON SCHEMA rowbranch TO regress_rb_keeper;
GRANT CREATE ON SCHEMA public TO regress_rb_keeper;
CREATE TABLE kept_enabled (id integer PRIMARY KEY);
SELECT rowbranch.enable('kept_enabled'), rowbranch.create_branch('not told'), rowbranch.create_tag('not told either');
ALTER TABLE kept_enabled OWNER TO regress_rb_keeper;
SET ROLE regress_rb_keeper;
SELECT rowbranch.disable('kept_enabled');
RESET ROLE;
GRANT EXECUTE ON FUNCTION rowbranch.branches() TO regress_rb_keeper;
SET ROLE regress_rb_keeper;
SELECT rowbranch.disable('kept_enabled');
RESET ROLE;
SELECT rowbranch.disable('kept_enabled');
SELECT rowbranch.drop_branch('not told'), rowbranch.drop_tag('not told either');
DROP TABLE kept_enabled;
DROP OWNED BY regress_rb_keeper;
DROP ROLE regress_rb_keeper;
\set VERBOSITY terse
\set SHOW_CONTEXT errors

DROP TABLE guard_probe;
DROP VIEW not_refused, private_functions;
DROP OWNED BY regress_rb_guard;
DROP ROLE regress_rb_guard;
DROP ROLE regress_rb_super;
