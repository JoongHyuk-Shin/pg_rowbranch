\set VERBOSITY terse
SET client_min_messages = warning;
CREATE EXTENSION IF NOT EXISTS pg_rowbranch;
RESET client_min_messages;

CREATE TABLE guard_probe (id integer PRIMARY KEY, n integer, CHECK (n > 0));
INSERT INTO guard_probe VALUES (1, 10), (2, 20);
CREATE INDEX guard_probe_n ON guard_probe (n);
SELECT rowbranch.enable('guard_probe');
SELECT rowbranch.create_branch('guard_b');

SELECT layer::oid AS gl, history::oid AS gh, layer_history::oid AS glh
  FROM rowbranch.enabled WHERE relid = 'guard_probe'::regclass \gset
SELECT oid AS gck FROM pg_catalog.pg_constraint
  WHERE conrelid = 'guard_probe'::regclass AND contype = 'c' LIMIT 1 \gset
SELECT rowbranch.copy_index('guard_probe_n', :gl::regclass, 'by_hand', false, NULL);
SELECT oid AS gcp FROM pg_catalog.pg_class WHERE relname = 'by_hand' \gset

CREATE FUNCTION pg_temp.refused(sql text) RETURNS text LANGUAGE plpgsql AS
$fn$ BEGIN EXECUTE sql; RETURN 'NOT REFUSED'; EXCEPTION WHEN others THEN RETURN sqlstate; END $fn$;

CREATE ROLE regress_rb_guard;
GRANT USAGE ON SCHEMA rowbranch TO regress_rb_guard;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA rowbranch TO regress_rb_guard;
GRANT EXECUTE ON FUNCTION pg_temp.refused(text) TO regress_rb_guard;
CREATE ROLE regress_rb_super SUPERUSER;

SET ROLE regress_rb_guard;
SELECT * FROM rowbranch.rows_as(10, 'SELECT 1', NULL, true) AS r(one integer);
SELECT rowbranch.keep_rows(10, 'SELECT 1', 'pg_catalog');
SELECT rowbranch.copy_rows('guard_probe'::regclass, '{}'::tid[], 77, 10, 'pg_catalog');
SELECT rowbranch.delete_rows_of('guard_probe'::regclass, 1);
SELECT rowbranch.alter_as_the_owner('guard_probe'::regclass, 'SELECT 1');
RESET ROLE;

SET ROLE regress_rb_super;
SELECT * FROM rowbranch.rows_as(10, 'SELECT 1', NULL, true) AS r(one integer);
SELECT rowbranch.keep_rows(10, 'SELECT 1', 'pg_catalog');
SELECT rowbranch.copy_rows('guard_probe'::regclass, '{}'::tid[], 77, 10, 'pg_catalog');
SELECT rowbranch.delete_rows_of('guard_probe'::regclass, 1);
SELECT rowbranch.alter_as_the_owner('guard_probe'::regclass, 'SELECT 1');
RESET ROLE;

SET ROLE regress_rb_guard;
SELECT 'enable' AS fn, pg_temp.refused('SELECT rowbranch.enable(''guard_probe'')') AS sqlstate;
SELECT 'disable' AS fn, pg_temp.refused('SELECT rowbranch.disable(''guard_probe'')') AS sqlstate;
SELECT 'bind_to_table' AS fn, pg_temp.refused('SELECT rowbranch.bind_to_table(' || :gh || '::regclass, ''guard_probe'')') AS sqlstate;
SELECT 'unbind_from_table' AS fn, pg_temp.refused('SELECT rowbranch.unbind_from_table(' || :gh || '::regclass)') AS sqlstate;
SELECT 'drop_beside' AS fn, pg_temp.refused('SELECT rowbranch.drop_beside(' || :gl || '::regclass, ' || :gh || '::regclass, ' || :glh || '::regclass)') AS sqlstate;
SELECT 'copy_check' AS fn, pg_temp.refused('SELECT rowbranch.copy_check(' || :gck || ', ' || :gl || '::regclass)') AS sqlstate;
SELECT 'copy_missing_value' AS fn, pg_temp.refused('SELECT rowbranch.copy_missing_value(''guard_probe'', 2, ' || :gl || '::regclass, 2)') AS sqlstate;
SELECT 'copy_generation_expression' AS fn, pg_temp.refused('SELECT rowbranch.copy_generation_expression(''guard_probe'', 2, ' || :gl || '::regclass, 2)') AS sqlstate;
SELECT 'copy_index' AS fn, pg_temp.refused('SELECT rowbranch.copy_index(''guard_probe_n'', ' || :gl || '::regclass, ''x'', true, NULL)') AS sqlstate;
SELECT 'add_layer_trigger' AS fn, pg_temp.refused('SELECT rowbranch.add_layer_trigger(' || :gl || '::regclass, ''CREATE TRIGGER t AFTER INSERT ON x FOR EACH ROW EXECUTE FUNCTION suppress_redundant_updates_trigger()'', 0)') AS sqlstate;
SELECT 'drop_layer_trigger' AS fn, pg_temp.refused('SELECT rowbranch.drop_layer_trigger(' || :gl || '::regclass, 0)') AS sqlstate;
SELECT 'change_layer_trigger' AS fn, pg_temp.refused('SELECT rowbranch.change_layer_trigger(' || :gl || '::regclass, 0, ''n'', false, ''\x00''::bytea)') AS sqlstate;
SELECT 'drop_copy' AS fn, pg_temp.refused('SELECT rowbranch.drop_copy(''guard_probe'', ' || :gcp || '::regclass)') AS sqlstate;
SELECT count(*) AS copy_survived FROM pg_catalog.pg_class WHERE relname = 'by_hand';
RESET ROLE;

SET ROLE regress_rb_guard;
SELECT rowbranch.create_branch('guard_mine');
SELECT name FROM rowbranch.branches() WHERE name IN ('guard_b', 'guard_mine') ORDER BY name;
SELECT rowbranch.drop_branch('guard_mine');
RESET ROLE;

SELECT listed.proname, listed.args, kind.kind
  FROM (SELECT p.proname, pg_catalog.pg_get_function_identity_arguments(p.oid) AS args
          FROM pg_catalog.pg_proc p
          JOIN pg_catalog.pg_namespace s ON s.oid = p.pronamespace
          JOIN pg_catalog.pg_language l ON l.oid = p.prolang
         WHERE s.nspname = 'rowbranch' AND (l.lanname = 'c' OR p.prosecdef)) listed
  FULL JOIN (VALUES
  ('add_layer_trigger',           'owns the argument'),
  ('add_system_triggers',         'caller rights'),
  ('alter_as_the_owner',          'extension body only'),
  ('bind_to_table',               'owns the argument'),
  ('branches',                    'caller rights'),
  ('change_layer_trigger',        'owns the argument'),
  ('changed_columns_noted',       'caller rights'),
  ('check_is_copied',             'caller rights'),
  ('class_of_a_constraint',       'caller rights'),
  ('conflicts',                   'caller rights'),
  ('conflicts_from',              'caller rights'),
  ('copy_check',                  'owns the argument'),
  ('copy_generation_expression',  'owns the argument'),
  ('copy_index',                  'owns the argument'),
  ('copy_missing_value',          'owns the argument'),
  ('copy_rows',                   'extension body only'),
  ('create_branch',               'caller rights'),
  ('create_tag',                  'caller rights'),
  ('delete_rows_of',              'extension body only'),
  ('diff',                        'caller rights'),
  ('disable',                     'owns the argument'),
  ('drop_beside',                 'owns the argument'),
  ('drop_branch',                 'caller rights'),
  ('drop_copy',                   'owns the argument'),
  ('drop_layer_trigger',          'owns the argument'),
  ('drop_tag',                    'caller rights'),
  ('drop_view_of_a_branch',       'caller rights'),
  ('enable',                      'owns the argument'),
  ('enabled_tables',              'caller rights'),
  ('expressions_are_copied',      'caller rights'),
  ('fires_triggers',              'caller rights'),
  ('forget_plans',                'caller rights'),
  ('generation_expression_is_copied', 'caller rights'),
  ('give_from',                   'caller rights'),
  ('has_another_owner',           'caller rights'),
  ('has_column_made_from_tableoid', 'caller rights'),
  ('has_pending_trigger_events',  'caller rights'),
  ('has_rows_died_after',         'caller rights'),
  ('has_rows_of',                 'caller rights'),
  ('history',                     'caller rights'),
  ('hold',                        'caller rights'),
  ('hold_if_free',                'caller rights'),
  ('hold_to_follow',              'caller rights'),
  ('image_of',                    'caller rights'),
  ('is_cast_on_assignment',       'caller rights'),
  ('is_compared_by_names',        'caller rights'),
  ('is_fired',                    'caller rights'),
  ('is_fired_by_a_key_move',      'caller rights'),
  ('is_given_to_names_by',        'caller rights'),
  ('is_kept_by_known_code',       'caller rights'),
  ('is_policed',                  'caller rights'),
  ('is_row_of_image',             'caller rights'),
  ('is_row_shown',                'caller rights'),
  ('keep_in_step',                'caller rights'),
  ('keep_in_step_ahead_of_a_branch', 'caller rights'),
  ('keep_rewrites_from_branches', 'caller rights'),
  ('keep_rows',                   'extension body only'),
  ('kept_key',                    'caller rights'),
  ('key_under_fixed_settings',    'caller rights'),
  ('leave_applied_row_out',       'caller rights'),
  ('leave_layer_behind',          'caller rights'),
  ('look_at_columns',             'caller rights'),
  ('make_view_of_a_branch',       'caller rights'),
  ('merge',                       'caller rights'),
  ('merge_from',                  'caller rights'),
  ('merge_rules',                 'caller rights'),
  ('method_that_excludes',        'caller rights'),
  ('next_layer',                  'caller rights'),
  ('note_changed_columns',        'caller rights'),
  ('note_rows_without_history',   'caller rights'),
  ('pin_reserve',                 'caller rights'),
  ('pin_state',                   'caller rights'),
  ('raise_check_of_view',         'caller rights'),
  ('record_history',              'caller rights'),
  ('record_truncate',             'caller rights'),
  ('refuse_a_written_image',      'caller rights'),
  ('refuse_children_left_behind', 'caller rights'),
  ('refuse_left_behind',          'caller rights'),
  ('refuse_rows_newer_than_the_snapshot', 'caller rights'),
  ('refuse_rows_under_a_lock',    'caller rights'),
  ('refuse_to_outgrow_a_copy',    'caller rights'),
  ('relay_before',                'caller rights'),
  ('relay_moved_key',             'caller rights'),
  ('relay_row',                   'caller rights'),
  ('relay_to_transition_tables',  'caller rights'),
  ('resolve',                     'caller rights'),
  ('row_as_listed',               'caller rights'),
  ('rows_as',                     'extension body only'),
  ('same_key',                    'caller rights'),
  ('same_key_support',            'caller rights'),
  ('same_value',                  'caller rights'),
  ('same_value_support',          'caller rights'),
  ('same_values',                 'caller rights'),
  ('session_branch',              'caller rights'),
  ('set_merge_rule',              'caller rights'),
  ('snapshot_is_outdated',        'caller rights'),
  ('table_is_held',               'caller rights'),
  ('tags',                        'caller rights'),
  ('take_pin',                    'caller rights'),
  ('take_pin_of_a_tag',           'caller rights'),
  ('unbind_from_table',           'owns the argument')
  ) AS kind(proname, kind) ON kind.proname = listed.proname
 ORDER BY listed.proname, listed.args;

SELECT rowbranch.drop_branch('guard_b');
SELECT rowbranch.disable('guard_probe');
DROP TABLE guard_probe;
DROP OWNED BY regress_rb_guard;
DROP ROLE regress_rb_guard;
DROP ROLE regress_rb_super;
