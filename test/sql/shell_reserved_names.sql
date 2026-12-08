\set VERBOSITY sqlstate
\set SHOW_CONTEXT never
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_reserved;
CREATE DATABASE rb_reserved;
\c rb_reserved :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE items (id int PRIMARY KEY, val text);
INSERT INTO items VALUES (1, 'a'), (2, 'b');
CREATE TABLE keyed (id int PRIMARY KEY, rb_key int, val text);
INSERT INTO keyed VALUES (1, 10, 'a'), (2, 20, 'b');
\o
\c
SELECT array_to_string(rowbranch.reserved_columns(), ' ');
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE t_rb_branch (id int PRIMARY KEY, rb_branch int, val text);
INSERT INTO t_rb_branch VALUES (1, 5, 'a');
\o
\c
SET rowbranch.branch = 'main';
SELECT rowbranch.enable('t_rb_branch');
\c
\set VERBOSITY default
SELECT rowbranch.enable('t_rb_branch');
\set VERBOSITY sqlstate
\c
SELECT relkind FROM pg_class WHERE oid = 't_rb_branch'::regclass;
SELECT count(*) FROM rowbranch.enabled WHERE user_rel = 't_rb_branch'::regclass;
SELECT id, rb_branch, val FROM t_rb_branch;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE t_rb_seq (id int PRIMARY KEY, rb_seq int, val text);
INSERT INTO t_rb_seq VALUES (1, 5, 'a');
\o
\c
SET rowbranch.branch = 'main';
SELECT rowbranch.enable('t_rb_seq');
\c
\set VERBOSITY default
SELECT rowbranch.enable('t_rb_seq');
\set VERBOSITY sqlstate
\c
SELECT relkind FROM pg_class WHERE oid = 't_rb_seq'::regclass;
SELECT count(*) FROM rowbranch.enabled WHERE user_rel = 't_rb_seq'::regclass;
SELECT id, rb_seq, val FROM t_rb_seq;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE t_rb_dead (id int PRIMARY KEY, rb_dead int, val text);
INSERT INTO t_rb_dead VALUES (1, 5, 'a');
\o
\c
SET rowbranch.branch = 'main';
SELECT rowbranch.enable('t_rb_dead');
\c
\set VERBOSITY default
SELECT rowbranch.enable('t_rb_dead');
\set VERBOSITY sqlstate
\c
SELECT relkind FROM pg_class WHERE oid = 't_rb_dead'::regclass;
SELECT count(*) FROM rowbranch.enabled WHERE user_rel = 't_rb_dead'::regclass;
SELECT id, rb_dead, val FROM t_rb_dead;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE t_rb_until (id int PRIMARY KEY, rb_until int, val text);
INSERT INTO t_rb_until VALUES (1, 5, 'a');
\o
\c
SET rowbranch.branch = 'main';
SELECT rowbranch.enable('t_rb_until');
\c
\set VERBOSITY default
SELECT rowbranch.enable('t_rb_until');
\set VERBOSITY sqlstate
\c
SELECT relkind FROM pg_class WHERE oid = 't_rb_until'::regclass;
SELECT count(*) FROM rowbranch.enabled WHERE user_rel = 't_rb_until'::regclass;
SELECT id, rb_until, val FROM t_rb_until;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE t_rb_old (id int PRIMARY KEY, rb_old int, val text);
INSERT INTO t_rb_old VALUES (1, 5, 'a');
\o
\c
SET rowbranch.branch = 'main';
SELECT rowbranch.enable('t_rb_old');
\c
\set VERBOSITY default
SELECT rowbranch.enable('t_rb_old');
\set VERBOSITY sqlstate
\c
SELECT relkind FROM pg_class WHERE oid = 't_rb_old'::regclass;
SELECT count(*) FROM rowbranch.enabled WHERE user_rel = 't_rb_old'::regclass;
SELECT id, rb_old, val FROM t_rb_old;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE t_rb_new (id int PRIMARY KEY, rb_new int, val text);
INSERT INTO t_rb_new VALUES (1, 5, 'a');
\o
\c
SET rowbranch.branch = 'main';
SELECT rowbranch.enable('t_rb_new');
\c
\set VERBOSITY default
SELECT rowbranch.enable('t_rb_new');
\set VERBOSITY sqlstate
\c
SELECT relkind FROM pg_class WHERE oid = 't_rb_new'::regclass;
SELECT count(*) FROM rowbranch.enabled WHERE user_rel = 't_rb_new'::regclass;
SELECT id, rb_new, val FROM t_rb_new;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE t_rb_was (id int PRIMARY KEY, rb_was int, val text);
INSERT INTO t_rb_was VALUES (1, 5, 'a');
\o
\c
SET rowbranch.branch = 'main';
SELECT rowbranch.enable('t_rb_was');
\c
\set VERBOSITY default
SELECT rowbranch.enable('t_rb_was');
\set VERBOSITY sqlstate
\c
SELECT relkind FROM pg_class WHERE oid = 't_rb_was'::regclass;
SELECT count(*) FROM rowbranch.enabled WHERE user_rel = 't_rb_was'::regclass;
SELECT id, rb_was, val FROM t_rb_was;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE t_rb_parent (id int PRIMARY KEY, rb_parent int, val text);
INSERT INTO t_rb_parent VALUES (1, 5, 'a');
\o
\c
SET rowbranch.branch = 'main';
SELECT rowbranch.enable('t_rb_parent');
\c
\set VERBOSITY default
SELECT rowbranch.enable('t_rb_parent');
\set VERBOSITY sqlstate
\c
SELECT relkind FROM pg_class WHERE oid = 't_rb_parent'::regclass;
SELECT count(*) FROM rowbranch.enabled WHERE user_rel = 't_rb_parent'::regclass;
SELECT id, rb_parent, val FROM t_rb_parent;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable(t) FROM unnest(ARRAY['items', 'keyed']::regclass[]) t;
SELECT rowbranch.create_branch('f');
\o
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ADD COLUMN rb_branch int;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ADD COLUMN IF NOT EXISTS rb_branch int;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ADD COLUMN extra int, ADD COLUMN rb_branch int;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items RENAME COLUMN val TO rb_branch;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ADD COLUMN rb_seq int;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ADD COLUMN IF NOT EXISTS rb_seq int;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ADD COLUMN extra int, ADD COLUMN rb_seq int;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items RENAME COLUMN val TO rb_seq;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ADD COLUMN rb_dead int;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ADD COLUMN IF NOT EXISTS rb_dead int;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ADD COLUMN extra int, ADD COLUMN rb_dead int;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items RENAME COLUMN val TO rb_dead;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ADD COLUMN rb_until int;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ADD COLUMN IF NOT EXISTS rb_until int;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ADD COLUMN extra int, ADD COLUMN rb_until int;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items RENAME COLUMN val TO rb_until;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ADD COLUMN rb_old int;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ADD COLUMN IF NOT EXISTS rb_old int;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ADD COLUMN extra int, ADD COLUMN rb_old int;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items RENAME COLUMN val TO rb_old;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ADD COLUMN rb_new int;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ADD COLUMN IF NOT EXISTS rb_new int;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ADD COLUMN extra int, ADD COLUMN rb_new int;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items RENAME COLUMN val TO rb_new;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ADD COLUMN rb_was int;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ADD COLUMN IF NOT EXISTS rb_was int;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ADD COLUMN extra int, ADD COLUMN rb_was int;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items RENAME COLUMN val TO rb_was;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ADD COLUMN rb_parent int;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ADD COLUMN IF NOT EXISTS rb_parent int;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ADD COLUMN extra int, ADD COLUMN rb_parent int;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items RENAME COLUMN val TO rb_parent;
\c
\set VERBOSITY default
ALTER TABLE items ADD COLUMN rb_old int;
\set VERBOSITY sqlstate
\c
SELECT string_agg(attname, ',' ORDER BY attnum) FROM pg_attribute WHERE attrelid = 'items'::regclass AND attnum > 0;
\c
SET rowbranch.branch = 'f';
INSERT INTO keyed VALUES (3, 30, 'f') RETURNING rb_key;
UPDATE keyed SET rb_key = rb_key + 1 WHERE id = 1 RETURNING rb_key;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ADD COLUMN rb_note text;
ALTER TABLE items RENAME COLUMN val TO rb_val;
\c
SELECT tbl, pk, op FROM rowbranch.diff('f') ORDER BY 1, pk::text;
\c
SELECT rowbranch.merge('f');
SELECT id, rb_key, val FROM keyed ORDER BY id;
\c :"testdb" :"boot"
DROP DATABASE IF EXISTS rb_reserved_words;
CREATE DATABASE rb_reserved_words;
\c rb_reserved_words :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE sample (id int PRIMARY KEY, code int UNIQUE, late int UNIQUE DEFERRABLE, part int, g int GENERATED ALWAYS AS (part + 1) STORED UNIQUE,
            v int GENERATED ALWAYS AS (part + 2) VIRTUAL, EXCLUDE USING btree (part WITH =));
CREATE UNIQUE INDEX ON sample ((code + 1)) WHERE part > 0;
CREATE TABLE sample_kids (id int PRIMARY KEY, pid int REFERENCES sample ON DELETE CASCADE ON UPDATE CASCADE,
        g int REFERENCES sample (g), late int REFERENCES sample DEFERRABLE INITIALLY DEFERRED);
CREATE TABLE sample_plain (id int PRIMARY KEY, code int REFERENCES sample (code));
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('sample');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('sample_kids');
\o
\c
SELECT count(*) > 100 AS many_words
                  FROM (SELECT DISTINCT m.found[1] AS word FROM pg_proc p CROSS JOIN LATERAL regexp_matches(p.prosrc, '[a-z_][a-z0-9_]*', 'g') m(found)
                         WHERE p.pronamespace = 'rowbranch'::regnamespace AND p.proname ~ '^(apply|book|checks|fkeys)_[0-9]+$') w
                 WHERE word <> ALL (rowbranch.reserved_columns()) AND length(word) < 60 AND word NOT IN ('id', 'code', 'part', 'turn', 'pid', 'pcode')
                   AND word NOT IN ('xmin', 'xmax', 'cmin', 'cmax', 'ctid', 'tableoid');
\c
SELECT array_agg(word ORDER BY word) AS words_not_in_columns
                  FROM (SELECT DISTINCT m.found[1] AS word FROM pg_proc p CROSS JOIN LATERAL regexp_matches(p.prosrc, '[a-z_][a-z0-9_]*', 'g') m(found)
                         WHERE p.pronamespace = 'rowbranch'::regnamespace AND p.proname ~ '^(apply|book|checks|fkeys)_[0-9]+$') w
                 WHERE word <> ALL (rowbranch.reserved_columns()) AND length(word) < 60 AND word NOT IN ('id', 'code', 'part', 'turn', 'pid', 'pcode')
                   AND word NOT IN ('xmin', 'xmax', 'cmin', 'cmax', 'ctid', 'tableoid')
                   AND NOT EXISTS (SELECT 1 FROM pg_class c WHERE c.relnamespace = 'rowbranch'::regnamespace AND c.relname ~ '^data_[0-9]+$'
                                                              AND w.word LIKE '%\_' || substr(c.relname, 6))
                   AND word NOT IN ('_', 'a', 'already', 'array_agg', 'array_length', 'b', 'bigint', 'bool_or', 'boolean', 'bound', 'branch', 'branch_id', 'branch_list', 'branch_names', 'buffered', 'c', 'c1', 'c2', 'c3', 'c4', 'c5', 'c6', 'cascade_write', 'ch', 'chain_of', 'check_latest', 'check_plain_child', 'check_plain_children', 'check_read_versions', 'checked', 'checked_', 'child', 'coalesce', 'concat_ws', 'conflicting', 'conflicts', 'constraint', 'count', 'current_branch_id', 'current_branch_name', 'current_setting', 'd', 'd2', 'data_rel', 'dead', 'defer_check', 'deferral', 'delete', 'depth', 'differ', 'does', 'draw', 'duplicate', 'e', 'enabled', 'exclusion', 'exclusion_violation', 'exist', 'existing', 'exists', 'ey', 'f', 'false', 'fk', 'foreign', 'foreign_key_violation', 'foreign_keys', 'fork_seq', 'format', 'fresh', 'from', 'g', 'generate_subscripts', 'hashint4', 'held', 'hold_kept_row', 'hold_key', 'i', 'in', 'ins', 'insert', 'int', 'integer', 'introduces_keys', 'is', 'is_copy_of_read', 'is_read_version', 'is_truncated', 'k', 'k1', 'k2', 'keeps_snapshot', 'key', 'key_detail', 'key_hash', 'l', 'late', 'layer', 'least_seq', 'max', 'n', 'n1', 'n2', 'n3', 'n4', 'n5', 'n6', 'name', 'no_action', 'none', 'not', 'null', 'nullif', 'o', 'o1', 'o2', 'o3', 'o4', 'o5', 'o6', 'of', 'oid', 'on', 'op', 'operator_named', 'or', 'p', 'parent', 'parent_on', 'pending', 'pending_changes', 'pending_one', 'pending_summary', 'pg_catalog', 'pg_trigger', 'plain_child_check_sql', 'plain_child_late_sql', 'plain_child_mode', 'postpone_check', 'present', 'q', 'q1', 'r', 'raise_key_taken', 'raise_referenced', 'rb_layer', 'rb_n', 'rb_o', 'record', 'referenced', 'regclass', 'regprocedure', 'replica', 'restrict_violation', 'restricts', 'rowbranch', 's', 'same', 'same_any', 'sample', 'sample_code_key', 'sample_expr_idx', 'sample_g_key', 'sample_kids', 'sample_kids_g_fkey', 'sample_kids_late_fkey', 'sample_kids_pid_fkey', 'sample_late_key', 'sample_part_excl', 'saved', 'session_replication_role', 'set_config', 'setting', 'skip_', 'slot', 'slots', 'still', 'string_to_array', 't', 'table', 'text', 'tgfoid', 'tgrelid', 'true', 'u', 'u1', 'unique', 'unique_violation', 'unknown', 'unnest', 'upd', 'update', 'use_column', 'user_name', 'user_schema', 'v', 'v_bad', 'v_branch', 'v_buffered', 'v_checked', 'v_dup', 'v_final_rows', 'v_fork', 'v_gone', 'v_inserted', 'v_introduces', 'v_last_fork', 'v_late', 'v_layer', 'v_rel', 'v_restricts', 'v_seq', 'v_seqs', 'v_set', 'v_updated', 'v_vacated', 'v_view', 'v_written', 'vacated', 'vals', 'value', 'value_text', 'variable_conflict', 'vars', 'violates', 'waits', 'was', 'with', 'write_', 'write_seq', 'written', 'x', 'tg_relid', 'tg_op', 'found');
\c
SELECT string_agg(DISTINCT regexp_replace(p.proname, '_[0-9]+$', ''), ' ') FROM pg_proc p
                   WHERE p.pronamespace = 'rowbranch'::regnamespace AND p.proname ~ '^(apply|book|checks|fkeys)_[0-9]+$';
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, code int UNIQUE, part int, turn int, _ int DEFAULT -1, a int DEFAULT -1, already int DEFAULT -1, array_agg int DEFAULT -1, array_length int DEFAULT -1, b int DEFAULT -1, "bigint" int DEFAULT -1, bool_or int DEFAULT -1, "boolean" int DEFAULT -1, bound int DEFAULT -1, branch int DEFAULT -1, branch_id int DEFAULT -1, branch_list int DEFAULT -1, branch_names int DEFAULT -1, buffered int DEFAULT -1, c int DEFAULT -1, c1 int DEFAULT -1, c2 int DEFAULT -1, c3 int DEFAULT -1, c4 int DEFAULT -1, c5 int DEFAULT -1, c6 int DEFAULT -1, cascade_write int DEFAULT -1, ch int DEFAULT -1, chain_of int DEFAULT -1, check_latest int DEFAULT -1, check_plain_child int DEFAULT -1, check_plain_children int DEFAULT -1, check_read_versions int DEFAULT -1, checked int DEFAULT -1, checked_ int DEFAULT -1, child int DEFAULT -1, "coalesce" int DEFAULT -1, concat_ws int DEFAULT -1, conflicting int DEFAULT -1, conflicts int DEFAULT -1, "constraint" int DEFAULT -1, count int DEFAULT -1, current_branch_id int DEFAULT -1, current_branch_name int DEFAULT -1, current_setting int DEFAULT -1, d int DEFAULT -1, d2 int DEFAULT -1, data_rel int DEFAULT -1, dead int DEFAULT -1, defer_check int DEFAULT -1, deferral int DEFAULT -1, delete int DEFAULT -1, depth int DEFAULT -1, differ int DEFAULT -1, does int DEFAULT -1, draw int DEFAULT -1, duplicate int DEFAULT -1, e int DEFAULT -1, enabled int DEFAULT -1, exclusion int DEFAULT -1, exclusion_violation int DEFAULT -1, exist int DEFAULT -1, existing int DEFAULT -1, "exists" int DEFAULT -1, ey int DEFAULT -1, f int DEFAULT -1, "false" int DEFAULT -1, fk int DEFAULT -1, "foreign" int DEFAULT -1, foreign_key_violation int DEFAULT -1, foreign_keys int DEFAULT -1, fork_seq int DEFAULT -1, format int DEFAULT -1, fresh int DEFAULT -1, "from" int DEFAULT -1, g int DEFAULT -1, generate_subscripts int DEFAULT -1, hashint4 int DEFAULT -1, held int DEFAULT -1, hold_kept_row int DEFAULT -1, hold_key int DEFAULT -1, i int DEFAULT -1, "in" int DEFAULT -1, ins int DEFAULT -1, insert int DEFAULT -1, "int" int DEFAULT -1, "integer" int DEFAULT -1, introduces_keys int DEFAULT -1, "is" int DEFAULT -1, is_copy_of_read int DEFAULT -1, is_read_version int DEFAULT -1, is_truncated int DEFAULT -1, k int DEFAULT -1, k1 int DEFAULT -1, k2 int DEFAULT -1, keeps_snapshot int DEFAULT -1, key int DEFAULT -1, key_detail int DEFAULT -1, key_hash int DEFAULT -1, l int DEFAULT -1, late int DEFAULT -1, layer int DEFAULT -1, least_seq int DEFAULT -1, max int DEFAULT -1, n int DEFAULT -1, n1 int DEFAULT -1, n2 int DEFAULT -1, n3 int DEFAULT -1, n4 int DEFAULT -1, n5 int DEFAULT -1, n6 int DEFAULT -1, name int DEFAULT -1, no_action int DEFAULT -1, "none" int DEFAULT -1, "not" int DEFAULT -1, "null" int DEFAULT -1, "nullif" int DEFAULT -1, o int DEFAULT -1, o1 int DEFAULT -1, o2 int DEFAULT -1, o3 int DEFAULT -1, o4 int DEFAULT -1, o5 int DEFAULT -1, o6 int DEFAULT -1, of int DEFAULT -1, oid int DEFAULT -1, "on" int DEFAULT -1, op int DEFAULT -1, operator_named int DEFAULT -1, "or" int DEFAULT -1, p int DEFAULT -1, parent int DEFAULT -1, parent_on int DEFAULT -1, pending int DEFAULT -1, pending_changes int DEFAULT -1, pending_one int DEFAULT -1, pending_summary int DEFAULT -1, pg_catalog int DEFAULT -1, pg_trigger int DEFAULT -1, plain_child_check_sql int DEFAULT -1, plain_child_late_sql int DEFAULT -1, plain_child_mode int DEFAULT -1, postpone_check int DEFAULT -1, present int DEFAULT -1, q int DEFAULT -1, q1 int DEFAULT -1, r int DEFAULT -1, raise_key_taken int DEFAULT -1, raise_referenced int DEFAULT -1, rb_layer int DEFAULT -1, rb_n int DEFAULT -1, rb_o int DEFAULT -1, record int DEFAULT -1, referenced int DEFAULT -1, regclass int DEFAULT -1, regprocedure int DEFAULT -1, replica int DEFAULT -1, restrict_violation int DEFAULT -1, restricts int DEFAULT -1, rowbranch int DEFAULT -1, s int DEFAULT -1, same int DEFAULT -1, same_any int DEFAULT -1, sample int DEFAULT -1, sample_code_key int DEFAULT -1, sample_expr_idx int DEFAULT -1, sample_g_key int DEFAULT -1, sample_kids int DEFAULT -1, sample_kids_g_fkey int DEFAULT -1, sample_kids_late_fkey int DEFAULT -1, sample_kids_pid_fkey int DEFAULT -1, sample_late_key int DEFAULT -1, sample_part_excl int DEFAULT -1, saved int DEFAULT -1, session_replication_role int DEFAULT -1, set_config int DEFAULT -1, setting int DEFAULT -1, skip_ int DEFAULT -1, slot int DEFAULT -1, slots int DEFAULT -1, still int DEFAULT -1, string_to_array int DEFAULT -1, t int DEFAULT -1, "table" int DEFAULT -1, text int DEFAULT -1, tgfoid int DEFAULT -1, tgrelid int DEFAULT -1, "true" int DEFAULT -1, u int DEFAULT -1, u1 int DEFAULT -1, "unique" int DEFAULT -1, unique_violation int DEFAULT -1, unknown int DEFAULT -1, unnest int DEFAULT -1, upd int DEFAULT -1, update int DEFAULT -1, use_column int DEFAULT -1, user_name int DEFAULT -1, user_schema int DEFAULT -1, v int DEFAULT -1, v_bad int DEFAULT -1, v_branch int DEFAULT -1, v_buffered int DEFAULT -1, v_checked int DEFAULT -1, v_dup int DEFAULT -1, v_final_rows int DEFAULT -1, v_fork int DEFAULT -1, v_gone int DEFAULT -1, v_inserted int DEFAULT -1, v_introduces int DEFAULT -1, v_last_fork int DEFAULT -1, v_late int DEFAULT -1, v_layer int DEFAULT -1, v_rel int DEFAULT -1, v_restricts int DEFAULT -1, v_seq int DEFAULT -1, v_seqs int DEFAULT -1, v_set int DEFAULT -1, v_updated int DEFAULT -1, v_vacated int DEFAULT -1, v_view int DEFAULT -1, v_written int DEFAULT -1, vacated int DEFAULT -1, vals int DEFAULT -1, value int DEFAULT -1, value_text int DEFAULT -1, variable_conflict int DEFAULT -1, vars int DEFAULT -1, violates int DEFAULT -1, waits int DEFAULT -1, was int DEFAULT -1, "with" int DEFAULT -1, write_ int DEFAULT -1, write_seq int DEFAULT -1, written int DEFAULT -1, x int DEFAULT -1, tg_relid int DEFAULT -1, tg_op int DEFAULT -1, found int DEFAULT -1, EXCLUDE USING btree (part WITH =),
              EXCLUDE USING btree (turn WITH =) DEFERRABLE INITIALLY DEFERRED);
INSERT INTO shop (id, code, part, turn) SELECT k, k * 10, k, k FROM generate_series(1, 12) k;
CREATE TABLE shop_kids (id int PRIMARY KEY, pid int REFERENCES shop ON DELETE CASCADE ON UPDATE CASCADE, pcode int REFERENCES shop (code), _ int DEFAULT -1, a int DEFAULT -1, already int DEFAULT -1, array_agg int DEFAULT -1, array_length int DEFAULT -1, b int DEFAULT -1, "bigint" int DEFAULT -1, bool_or int DEFAULT -1, "boolean" int DEFAULT -1, bound int DEFAULT -1, branch int DEFAULT -1, branch_id int DEFAULT -1, branch_list int DEFAULT -1, branch_names int DEFAULT -1, buffered int DEFAULT -1, c int DEFAULT -1, c1 int DEFAULT -1, c2 int DEFAULT -1, c3 int DEFAULT -1, c4 int DEFAULT -1, c5 int DEFAULT -1, c6 int DEFAULT -1, cascade_write int DEFAULT -1, ch int DEFAULT -1, chain_of int DEFAULT -1, check_latest int DEFAULT -1, check_plain_child int DEFAULT -1, check_plain_children int DEFAULT -1, check_read_versions int DEFAULT -1, checked int DEFAULT -1, checked_ int DEFAULT -1, child int DEFAULT -1, "coalesce" int DEFAULT -1, concat_ws int DEFAULT -1, conflicting int DEFAULT -1, conflicts int DEFAULT -1, "constraint" int DEFAULT -1, count int DEFAULT -1, current_branch_id int DEFAULT -1, current_branch_name int DEFAULT -1, current_setting int DEFAULT -1, d int DEFAULT -1, d2 int DEFAULT -1, data_rel int DEFAULT -1, dead int DEFAULT -1, defer_check int DEFAULT -1, deferral int DEFAULT -1, delete int DEFAULT -1, depth int DEFAULT -1, differ int DEFAULT -1, does int DEFAULT -1, draw int DEFAULT -1, duplicate int DEFAULT -1, e int DEFAULT -1, enabled int DEFAULT -1, exclusion int DEFAULT -1, exclusion_violation int DEFAULT -1, exist int DEFAULT -1, existing int DEFAULT -1, "exists" int DEFAULT -1, ey int DEFAULT -1, f int DEFAULT -1, "false" int DEFAULT -1, fk int DEFAULT -1, "foreign" int DEFAULT -1, foreign_key_violation int DEFAULT -1, foreign_keys int DEFAULT -1, fork_seq int DEFAULT -1, format int DEFAULT -1, fresh int DEFAULT -1, "from" int DEFAULT -1, g int DEFAULT -1, generate_subscripts int DEFAULT -1, hashint4 int DEFAULT -1, held int DEFAULT -1, hold_kept_row int DEFAULT -1, hold_key int DEFAULT -1, i int DEFAULT -1, "in" int DEFAULT -1, ins int DEFAULT -1, insert int DEFAULT -1, "int" int DEFAULT -1, "integer" int DEFAULT -1, introduces_keys int DEFAULT -1, "is" int DEFAULT -1, is_copy_of_read int DEFAULT -1, is_read_version int DEFAULT -1, is_truncated int DEFAULT -1, k int DEFAULT -1, k1 int DEFAULT -1, k2 int DEFAULT -1, keeps_snapshot int DEFAULT -1, key int DEFAULT -1, key_detail int DEFAULT -1, key_hash int DEFAULT -1, l int DEFAULT -1, late int DEFAULT -1, layer int DEFAULT -1, least_seq int DEFAULT -1, max int DEFAULT -1, n int DEFAULT -1, n1 int DEFAULT -1, n2 int DEFAULT -1, n3 int DEFAULT -1, n4 int DEFAULT -1, n5 int DEFAULT -1, n6 int DEFAULT -1, name int DEFAULT -1, no_action int DEFAULT -1, "none" int DEFAULT -1, "not" int DEFAULT -1, "null" int DEFAULT -1, "nullif" int DEFAULT -1, o int DEFAULT -1, o1 int DEFAULT -1, o2 int DEFAULT -1, o3 int DEFAULT -1, o4 int DEFAULT -1, o5 int DEFAULT -1, o6 int DEFAULT -1, of int DEFAULT -1, oid int DEFAULT -1, "on" int DEFAULT -1, op int DEFAULT -1, operator_named int DEFAULT -1, "or" int DEFAULT -1, p int DEFAULT -1, parent int DEFAULT -1, parent_on int DEFAULT -1, pending int DEFAULT -1, pending_changes int DEFAULT -1, pending_one int DEFAULT -1, pending_summary int DEFAULT -1, pg_catalog int DEFAULT -1, pg_trigger int DEFAULT -1, plain_child_check_sql int DEFAULT -1, plain_child_late_sql int DEFAULT -1, plain_child_mode int DEFAULT -1, postpone_check int DEFAULT -1, present int DEFAULT -1, q int DEFAULT -1, q1 int DEFAULT -1, r int DEFAULT -1, raise_key_taken int DEFAULT -1, raise_referenced int DEFAULT -1, rb_layer int DEFAULT -1, rb_n int DEFAULT -1, rb_o int DEFAULT -1, record int DEFAULT -1, referenced int DEFAULT -1, regclass int DEFAULT -1, regprocedure int DEFAULT -1, replica int DEFAULT -1, restrict_violation int DEFAULT -1, restricts int DEFAULT -1, rowbranch int DEFAULT -1, s int DEFAULT -1, same int DEFAULT -1, same_any int DEFAULT -1, sample int DEFAULT -1, sample_code_key int DEFAULT -1, sample_expr_idx int DEFAULT -1, sample_g_key int DEFAULT -1, sample_kids int DEFAULT -1, sample_kids_g_fkey int DEFAULT -1, sample_kids_late_fkey int DEFAULT -1, sample_kids_pid_fkey int DEFAULT -1, sample_late_key int DEFAULT -1, sample_part_excl int DEFAULT -1, saved int DEFAULT -1, session_replication_role int DEFAULT -1, set_config int DEFAULT -1, setting int DEFAULT -1, skip_ int DEFAULT -1, slot int DEFAULT -1, slots int DEFAULT -1, still int DEFAULT -1, string_to_array int DEFAULT -1, t int DEFAULT -1, "table" int DEFAULT -1, text int DEFAULT -1, tgfoid int DEFAULT -1, tgrelid int DEFAULT -1, "true" int DEFAULT -1, u int DEFAULT -1, u1 int DEFAULT -1, "unique" int DEFAULT -1, unique_violation int DEFAULT -1, unknown int DEFAULT -1, unnest int DEFAULT -1, upd int DEFAULT -1, update int DEFAULT -1, use_column int DEFAULT -1, user_name int DEFAULT -1, user_schema int DEFAULT -1, v int DEFAULT -1, v_bad int DEFAULT -1, v_branch int DEFAULT -1, v_buffered int DEFAULT -1, v_checked int DEFAULT -1, v_dup int DEFAULT -1, v_final_rows int DEFAULT -1, v_fork int DEFAULT -1, v_gone int DEFAULT -1, v_inserted int DEFAULT -1, v_introduces int DEFAULT -1, v_last_fork int DEFAULT -1, v_late int DEFAULT -1, v_layer int DEFAULT -1, v_rel int DEFAULT -1, v_restricts int DEFAULT -1, v_seq int DEFAULT -1, v_seqs int DEFAULT -1, v_set int DEFAULT -1, v_updated int DEFAULT -1, v_vacated int DEFAULT -1, v_view int DEFAULT -1, v_written int DEFAULT -1, vacated int DEFAULT -1, vals int DEFAULT -1, value int DEFAULT -1, value_text int DEFAULT -1, variable_conflict int DEFAULT -1, vars int DEFAULT -1, violates int DEFAULT -1, waits int DEFAULT -1, was int DEFAULT -1, "with" int DEFAULT -1, write_ int DEFAULT -1, write_seq int DEFAULT -1, written int DEFAULT -1, x int DEFAULT -1, tg_relid int DEFAULT -1, tg_op int DEFAULT -1, found int DEFAULT -1);
INSERT INTO shop_kids (id, pid, pcode) SELECT k * 10, k, NULL FROM generate_series(1, 8) k UNION ALL VALUES (99, 9, 100);
CREATE TABLE shop_plain (id int PRIMARY KEY, code int REFERENCES shop (code));
INSERT INTO shop_plain VALUES (1, 110);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE twin (id int PRIMARY KEY, code int UNIQUE, part int, turn int, _ int DEFAULT -1, a int DEFAULT -1, already int DEFAULT -1, array_agg int DEFAULT -1, array_length int DEFAULT -1, b int DEFAULT -1, "bigint" int DEFAULT -1, bool_or int DEFAULT -1, "boolean" int DEFAULT -1, bound int DEFAULT -1, branch int DEFAULT -1, branch_id int DEFAULT -1, branch_list int DEFAULT -1, branch_names int DEFAULT -1, buffered int DEFAULT -1, c int DEFAULT -1, c1 int DEFAULT -1, c2 int DEFAULT -1, c3 int DEFAULT -1, c4 int DEFAULT -1, c5 int DEFAULT -1, c6 int DEFAULT -1, cascade_write int DEFAULT -1, ch int DEFAULT -1, chain_of int DEFAULT -1, check_latest int DEFAULT -1, check_plain_child int DEFAULT -1, check_plain_children int DEFAULT -1, check_read_versions int DEFAULT -1, checked int DEFAULT -1, checked_ int DEFAULT -1, child int DEFAULT -1, "coalesce" int DEFAULT -1, concat_ws int DEFAULT -1, conflicting int DEFAULT -1, conflicts int DEFAULT -1, "constraint" int DEFAULT -1, count int DEFAULT -1, current_branch_id int DEFAULT -1, current_branch_name int DEFAULT -1, current_setting int DEFAULT -1, d int DEFAULT -1, d2 int DEFAULT -1, data_rel int DEFAULT -1, dead int DEFAULT -1, defer_check int DEFAULT -1, deferral int DEFAULT -1, delete int DEFAULT -1, depth int DEFAULT -1, differ int DEFAULT -1, does int DEFAULT -1, draw int DEFAULT -1, duplicate int DEFAULT -1, e int DEFAULT -1, enabled int DEFAULT -1, exclusion int DEFAULT -1, exclusion_violation int DEFAULT -1, exist int DEFAULT -1, existing int DEFAULT -1, "exists" int DEFAULT -1, ey int DEFAULT -1, f int DEFAULT -1, "false" int DEFAULT -1, fk int DEFAULT -1, "foreign" int DEFAULT -1, foreign_key_violation int DEFAULT -1, foreign_keys int DEFAULT -1, fork_seq int DEFAULT -1, format int DEFAULT -1, fresh int DEFAULT -1, "from" int DEFAULT -1, g int DEFAULT -1, generate_subscripts int DEFAULT -1, hashint4 int DEFAULT -1, held int DEFAULT -1, hold_kept_row int DEFAULT -1, hold_key int DEFAULT -1, i int DEFAULT -1, "in" int DEFAULT -1, ins int DEFAULT -1, insert int DEFAULT -1, "int" int DEFAULT -1, "integer" int DEFAULT -1, introduces_keys int DEFAULT -1, "is" int DEFAULT -1, is_copy_of_read int DEFAULT -1, is_read_version int DEFAULT -1, is_truncated int DEFAULT -1, k int DEFAULT -1, k1 int DEFAULT -1, k2 int DEFAULT -1, keeps_snapshot int DEFAULT -1, key int DEFAULT -1, key_detail int DEFAULT -1, key_hash int DEFAULT -1, l int DEFAULT -1, late int DEFAULT -1, layer int DEFAULT -1, least_seq int DEFAULT -1, max int DEFAULT -1, n int DEFAULT -1, n1 int DEFAULT -1, n2 int DEFAULT -1, n3 int DEFAULT -1, n4 int DEFAULT -1, n5 int DEFAULT -1, n6 int DEFAULT -1, name int DEFAULT -1, no_action int DEFAULT -1, "none" int DEFAULT -1, "not" int DEFAULT -1, "null" int DEFAULT -1, "nullif" int DEFAULT -1, o int DEFAULT -1, o1 int DEFAULT -1, o2 int DEFAULT -1, o3 int DEFAULT -1, o4 int DEFAULT -1, o5 int DEFAULT -1, o6 int DEFAULT -1, of int DEFAULT -1, oid int DEFAULT -1, "on" int DEFAULT -1, op int DEFAULT -1, operator_named int DEFAULT -1, "or" int DEFAULT -1, p int DEFAULT -1, parent int DEFAULT -1, parent_on int DEFAULT -1, pending int DEFAULT -1, pending_changes int DEFAULT -1, pending_one int DEFAULT -1, pending_summary int DEFAULT -1, pg_catalog int DEFAULT -1, pg_trigger int DEFAULT -1, plain_child_check_sql int DEFAULT -1, plain_child_late_sql int DEFAULT -1, plain_child_mode int DEFAULT -1, postpone_check int DEFAULT -1, present int DEFAULT -1, q int DEFAULT -1, q1 int DEFAULT -1, r int DEFAULT -1, raise_key_taken int DEFAULT -1, raise_referenced int DEFAULT -1, rb_layer int DEFAULT -1, rb_n int DEFAULT -1, rb_o int DEFAULT -1, record int DEFAULT -1, referenced int DEFAULT -1, regclass int DEFAULT -1, regprocedure int DEFAULT -1, replica int DEFAULT -1, restrict_violation int DEFAULT -1, restricts int DEFAULT -1, rowbranch int DEFAULT -1, s int DEFAULT -1, same int DEFAULT -1, same_any int DEFAULT -1, sample int DEFAULT -1, sample_code_key int DEFAULT -1, sample_expr_idx int DEFAULT -1, sample_g_key int DEFAULT -1, sample_kids int DEFAULT -1, sample_kids_g_fkey int DEFAULT -1, sample_kids_late_fkey int DEFAULT -1, sample_kids_pid_fkey int DEFAULT -1, sample_late_key int DEFAULT -1, sample_part_excl int DEFAULT -1, saved int DEFAULT -1, session_replication_role int DEFAULT -1, set_config int DEFAULT -1, setting int DEFAULT -1, skip_ int DEFAULT -1, slot int DEFAULT -1, slots int DEFAULT -1, still int DEFAULT -1, string_to_array int DEFAULT -1, t int DEFAULT -1, "table" int DEFAULT -1, text int DEFAULT -1, tgfoid int DEFAULT -1, tgrelid int DEFAULT -1, "true" int DEFAULT -1, u int DEFAULT -1, u1 int DEFAULT -1, "unique" int DEFAULT -1, unique_violation int DEFAULT -1, unknown int DEFAULT -1, unnest int DEFAULT -1, upd int DEFAULT -1, update int DEFAULT -1, use_column int DEFAULT -1, user_name int DEFAULT -1, user_schema int DEFAULT -1, v int DEFAULT -1, v_bad int DEFAULT -1, v_branch int DEFAULT -1, v_buffered int DEFAULT -1, v_checked int DEFAULT -1, v_dup int DEFAULT -1, v_final_rows int DEFAULT -1, v_fork int DEFAULT -1, v_gone int DEFAULT -1, v_inserted int DEFAULT -1, v_introduces int DEFAULT -1, v_last_fork int DEFAULT -1, v_late int DEFAULT -1, v_layer int DEFAULT -1, v_rel int DEFAULT -1, v_restricts int DEFAULT -1, v_seq int DEFAULT -1, v_seqs int DEFAULT -1, v_set int DEFAULT -1, v_updated int DEFAULT -1, v_vacated int DEFAULT -1, v_view int DEFAULT -1, v_written int DEFAULT -1, vacated int DEFAULT -1, vals int DEFAULT -1, value int DEFAULT -1, value_text int DEFAULT -1, variable_conflict int DEFAULT -1, vars int DEFAULT -1, violates int DEFAULT -1, waits int DEFAULT -1, was int DEFAULT -1, "with" int DEFAULT -1, write_ int DEFAULT -1, write_seq int DEFAULT -1, written int DEFAULT -1, x int DEFAULT -1, tg_relid int DEFAULT -1, tg_op int DEFAULT -1, found int DEFAULT -1, EXCLUDE USING btree (part WITH =),
              EXCLUDE USING btree (turn WITH =) DEFERRABLE INITIALLY DEFERRED);
INSERT INTO twin (id, code, part, turn) SELECT k, k * 10, k, k FROM generate_series(1, 12) k;
CREATE TABLE twin_kids (id int PRIMARY KEY, pid int REFERENCES twin ON DELETE CASCADE ON UPDATE CASCADE, pcode int REFERENCES twin (code), _ int DEFAULT -1, a int DEFAULT -1, already int DEFAULT -1, array_agg int DEFAULT -1, array_length int DEFAULT -1, b int DEFAULT -1, "bigint" int DEFAULT -1, bool_or int DEFAULT -1, "boolean" int DEFAULT -1, bound int DEFAULT -1, branch int DEFAULT -1, branch_id int DEFAULT -1, branch_list int DEFAULT -1, branch_names int DEFAULT -1, buffered int DEFAULT -1, c int DEFAULT -1, c1 int DEFAULT -1, c2 int DEFAULT -1, c3 int DEFAULT -1, c4 int DEFAULT -1, c5 int DEFAULT -1, c6 int DEFAULT -1, cascade_write int DEFAULT -1, ch int DEFAULT -1, chain_of int DEFAULT -1, check_latest int DEFAULT -1, check_plain_child int DEFAULT -1, check_plain_children int DEFAULT -1, check_read_versions int DEFAULT -1, checked int DEFAULT -1, checked_ int DEFAULT -1, child int DEFAULT -1, "coalesce" int DEFAULT -1, concat_ws int DEFAULT -1, conflicting int DEFAULT -1, conflicts int DEFAULT -1, "constraint" int DEFAULT -1, count int DEFAULT -1, current_branch_id int DEFAULT -1, current_branch_name int DEFAULT -1, current_setting int DEFAULT -1, d int DEFAULT -1, d2 int DEFAULT -1, data_rel int DEFAULT -1, dead int DEFAULT -1, defer_check int DEFAULT -1, deferral int DEFAULT -1, delete int DEFAULT -1, depth int DEFAULT -1, differ int DEFAULT -1, does int DEFAULT -1, draw int DEFAULT -1, duplicate int DEFAULT -1, e int DEFAULT -1, enabled int DEFAULT -1, exclusion int DEFAULT -1, exclusion_violation int DEFAULT -1, exist int DEFAULT -1, existing int DEFAULT -1, "exists" int DEFAULT -1, ey int DEFAULT -1, f int DEFAULT -1, "false" int DEFAULT -1, fk int DEFAULT -1, "foreign" int DEFAULT -1, foreign_key_violation int DEFAULT -1, foreign_keys int DEFAULT -1, fork_seq int DEFAULT -1, format int DEFAULT -1, fresh int DEFAULT -1, "from" int DEFAULT -1, g int DEFAULT -1, generate_subscripts int DEFAULT -1, hashint4 int DEFAULT -1, held int DEFAULT -1, hold_kept_row int DEFAULT -1, hold_key int DEFAULT -1, i int DEFAULT -1, "in" int DEFAULT -1, ins int DEFAULT -1, insert int DEFAULT -1, "int" int DEFAULT -1, "integer" int DEFAULT -1, introduces_keys int DEFAULT -1, "is" int DEFAULT -1, is_copy_of_read int DEFAULT -1, is_read_version int DEFAULT -1, is_truncated int DEFAULT -1, k int DEFAULT -1, k1 int DEFAULT -1, k2 int DEFAULT -1, keeps_snapshot int DEFAULT -1, key int DEFAULT -1, key_detail int DEFAULT -1, key_hash int DEFAULT -1, l int DEFAULT -1, late int DEFAULT -1, layer int DEFAULT -1, least_seq int DEFAULT -1, max int DEFAULT -1, n int DEFAULT -1, n1 int DEFAULT -1, n2 int DEFAULT -1, n3 int DEFAULT -1, n4 int DEFAULT -1, n5 int DEFAULT -1, n6 int DEFAULT -1, name int DEFAULT -1, no_action int DEFAULT -1, "none" int DEFAULT -1, "not" int DEFAULT -1, "null" int DEFAULT -1, "nullif" int DEFAULT -1, o int DEFAULT -1, o1 int DEFAULT -1, o2 int DEFAULT -1, o3 int DEFAULT -1, o4 int DEFAULT -1, o5 int DEFAULT -1, o6 int DEFAULT -1, of int DEFAULT -1, oid int DEFAULT -1, "on" int DEFAULT -1, op int DEFAULT -1, operator_named int DEFAULT -1, "or" int DEFAULT -1, p int DEFAULT -1, parent int DEFAULT -1, parent_on int DEFAULT -1, pending int DEFAULT -1, pending_changes int DEFAULT -1, pending_one int DEFAULT -1, pending_summary int DEFAULT -1, pg_catalog int DEFAULT -1, pg_trigger int DEFAULT -1, plain_child_check_sql int DEFAULT -1, plain_child_late_sql int DEFAULT -1, plain_child_mode int DEFAULT -1, postpone_check int DEFAULT -1, present int DEFAULT -1, q int DEFAULT -1, q1 int DEFAULT -1, r int DEFAULT -1, raise_key_taken int DEFAULT -1, raise_referenced int DEFAULT -1, rb_layer int DEFAULT -1, rb_n int DEFAULT -1, rb_o int DEFAULT -1, record int DEFAULT -1, referenced int DEFAULT -1, regclass int DEFAULT -1, regprocedure int DEFAULT -1, replica int DEFAULT -1, restrict_violation int DEFAULT -1, restricts int DEFAULT -1, rowbranch int DEFAULT -1, s int DEFAULT -1, same int DEFAULT -1, same_any int DEFAULT -1, sample int DEFAULT -1, sample_code_key int DEFAULT -1, sample_expr_idx int DEFAULT -1, sample_g_key int DEFAULT -1, sample_kids int DEFAULT -1, sample_kids_g_fkey int DEFAULT -1, sample_kids_late_fkey int DEFAULT -1, sample_kids_pid_fkey int DEFAULT -1, sample_late_key int DEFAULT -1, sample_part_excl int DEFAULT -1, saved int DEFAULT -1, session_replication_role int DEFAULT -1, set_config int DEFAULT -1, setting int DEFAULT -1, skip_ int DEFAULT -1, slot int DEFAULT -1, slots int DEFAULT -1, still int DEFAULT -1, string_to_array int DEFAULT -1, t int DEFAULT -1, "table" int DEFAULT -1, text int DEFAULT -1, tgfoid int DEFAULT -1, tgrelid int DEFAULT -1, "true" int DEFAULT -1, u int DEFAULT -1, u1 int DEFAULT -1, "unique" int DEFAULT -1, unique_violation int DEFAULT -1, unknown int DEFAULT -1, unnest int DEFAULT -1, upd int DEFAULT -1, update int DEFAULT -1, use_column int DEFAULT -1, user_name int DEFAULT -1, user_schema int DEFAULT -1, v int DEFAULT -1, v_bad int DEFAULT -1, v_branch int DEFAULT -1, v_buffered int DEFAULT -1, v_checked int DEFAULT -1, v_dup int DEFAULT -1, v_final_rows int DEFAULT -1, v_fork int DEFAULT -1, v_gone int DEFAULT -1, v_inserted int DEFAULT -1, v_introduces int DEFAULT -1, v_last_fork int DEFAULT -1, v_late int DEFAULT -1, v_layer int DEFAULT -1, v_rel int DEFAULT -1, v_restricts int DEFAULT -1, v_seq int DEFAULT -1, v_seqs int DEFAULT -1, v_set int DEFAULT -1, v_updated int DEFAULT -1, v_vacated int DEFAULT -1, v_view int DEFAULT -1, v_written int DEFAULT -1, vacated int DEFAULT -1, vals int DEFAULT -1, value int DEFAULT -1, value_text int DEFAULT -1, variable_conflict int DEFAULT -1, vars int DEFAULT -1, violates int DEFAULT -1, waits int DEFAULT -1, was int DEFAULT -1, "with" int DEFAULT -1, write_ int DEFAULT -1, write_seq int DEFAULT -1, written int DEFAULT -1, x int DEFAULT -1, tg_relid int DEFAULT -1, tg_op int DEFAULT -1, found int DEFAULT -1);
INSERT INTO twin_kids (id, pid, pcode) SELECT k * 10, k, NULL FROM generate_series(1, 8) k UNION ALL VALUES (99, 9, 100);
CREATE TABLE twin_plain (id int PRIMARY KEY, code int REFERENCES twin (code));
INSERT INTO twin_plain VALUES (1, 110);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop_kids');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f');
\o
\c
SET rowbranch.branch = 'main';
INSERT INTO shop (id, code, part, v_seq) VALUES (11, 110, 11, 4) ON CONFLICT (id) DO UPDATE SET v_seq = excluded.v_seq RETURNING id, v_seq, v_branch;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (id, code, part, v_seq) VALUES (11, 110, 11, 4) ON CONFLICT (id) DO UPDATE SET v_seq = excluded.v_seq RETURNING id, v_seq, v_branch;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop (id, code, part) VALUES (21, 210, 21) RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (id, code, part) VALUES (21, 210, 21) RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop (id, code, part) VALUES (31, 120, 31);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (id, code, part) VALUES (31, 120, 31);
\c
SET rowbranch.branch = 'main';
INSERT INTO shop (id, code, part) VALUES (31, 310, 12);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (id, code, part) VALUES (31, 310, 12);
\c
SET rowbranch.branch = 'main';
INSERT INTO shop (id, code, turn) VALUES (31, 310, 12);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (id, code, turn) VALUES (31, 310, 12);
\c
SET rowbranch.branch = 'main';
UPDATE shop SET code = code + 5 WHERE id = 21 RETURNING code;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET code = code + 5 WHERE id = 21 RETURNING code;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET code = 120 WHERE id = 21;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET code = 120 WHERE id = 21;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET v_seq = v_seq + 3, v_branch = v_seq + v_branch, found = 9 WHERE id = 2 RETURNING v_seq, v_branch, found;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET v_seq = v_seq + 3, v_branch = v_seq + v_branch, found = 9 WHERE id = 2 RETURNING v_seq, v_branch, found;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET id = id + 100 WHERE id = 3 RETURNING id, v_seq, v_last_fork;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET id = id + 100 WHERE id = 3 RETURNING id, v_seq, v_last_fork;
\c
SET rowbranch.branch = 'main';
WITH moved AS (UPDATE shop SET id = id + 100, part = part + 100 WHERE id IN (1, 2) RETURNING id, part) SELECT * FROM moved ORDER BY id;
\c
SET rowbranch.branch = 'main';
WITH moved AS (UPDATE twin SET id = id + 100, part = part + 100 WHERE id IN (1, 2) RETURNING id, part) SELECT * FROM moved ORDER BY id;
\c
SET rowbranch.branch = 'main';
DELETE FROM shop WHERE id = 4 RETURNING id, v_written;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin WHERE id = 4 RETURNING id, v_written;
\c
SET rowbranch.branch = 'main';
DELETE FROM shop WHERE id = 11;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin WHERE id = 11;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET code = 5 WHERE id = 11;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET code = 5 WHERE id = 11;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop (id, code, v_seq) VALUES (41, 215, 6) ON CONFLICT (code) DO UPDATE SET v_seq = excluded.v_seq + shop.v_seq RETURNING id, v_seq;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (id, code, v_seq) VALUES (41, 215, 6) ON CONFLICT (code) DO UPDATE SET v_seq = excluded.v_seq + twin.v_seq RETURNING id, v_seq;
\c
SET rowbranch.branch = 'main';
MERGE INTO shop t USING (VALUES (21), (51)) k(n) ON t.id = k.n WHEN MATCHED THEN UPDATE SET e = t.e + k.n WHEN NOT MATCHED THEN INSERT (id, code) VALUES (k.n, -k.n) RETURNING t.id, t.e \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
MERGE INTO twin t USING (VALUES (21), (51)) k(n) ON t.id = k.n WHEN MATCHED THEN UPDATE SET e = t.e + k.n WHEN NOT MATCHED THEN INSERT (id, code) VALUES (k.n, -k.n) RETURNING t.id, t.e \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
INSERT INTO shop_kids (id, pid) VALUES (91, 999);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin_kids (id, pid) VALUES (91, 999);
\c
SET rowbranch.branch = 'main';
INSERT INTO shop_kids (id, pid) VALUES (91, 21) RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin_kids (id, pid) VALUES (91, 21) RETURNING *;
\c
SET rowbranch.branch = 'main';
UPDATE shop_kids SET pid = 999, v_rel = v_rel + 1 WHERE id = 91;
\c
SET rowbranch.branch = 'main';
UPDATE twin_kids SET pid = 999, v_rel = v_rel + 1 WHERE id = 91;
\c
SET rowbranch.branch = 'main';
UPDATE shop_kids SET v_rel = v_rel + 1 WHERE id = 91 RETURNING v_rel;
\c
SET rowbranch.branch = 'main';
UPDATE twin_kids SET v_rel = v_rel + 1 WHERE id = 91 RETURNING v_rel;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop (id, code, part, v_seq) VALUES (15, 150, 15, 4) ON CONFLICT (id) DO UPDATE SET v_seq = excluded.v_seq RETURNING id, v_seq, v_branch;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (id, code, part, v_seq) VALUES (15, 150, 15, 4) ON CONFLICT (id) DO UPDATE SET v_seq = excluded.v_seq RETURNING id, v_seq, v_branch;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop (id, code, part) VALUES (25, 250, 25) RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (id, code, part) VALUES (25, 250, 25) RETURNING *;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop (id, code, part) VALUES (35, 120, 35);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (id, code, part) VALUES (35, 120, 35);
\c
SET rowbranch.branch = 'f';
INSERT INTO shop (id, code, part) VALUES (35, 350, 12);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (id, code, part) VALUES (35, 350, 12);
\c
SET rowbranch.branch = 'f';
INSERT INTO shop (id, code, turn) VALUES (35, 350, 12);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (id, code, turn) VALUES (35, 350, 12);
\c
SET rowbranch.branch = 'f';
UPDATE shop SET code = code + 5 WHERE id = 25 RETURNING code;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET code = code + 5 WHERE id = 25 RETURNING code;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET code = 120 WHERE id = 25;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET code = 120 WHERE id = 25;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET v_seq = v_seq + 3, v_branch = v_seq + v_branch, found = 9 WHERE id = 6 RETURNING v_seq, v_branch, found;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET v_seq = v_seq + 3, v_branch = v_seq + v_branch, found = 9 WHERE id = 6 RETURNING v_seq, v_branch, found;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET id = id + 100 WHERE id = 7 RETURNING id, v_seq, v_last_fork;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET id = id + 100 WHERE id = 7 RETURNING id, v_seq, v_last_fork;
\c
SET rowbranch.branch = 'f';
WITH moved AS (UPDATE shop SET id = id + 100, part = part + 100 WHERE id IN (5, 6) RETURNING id, part) SELECT * FROM moved ORDER BY id;
\c
SET rowbranch.branch = 'main';
WITH moved AS (UPDATE twin SET id = id + 100, part = part + 100 WHERE id IN (5, 6) RETURNING id, part) SELECT * FROM moved ORDER BY id;
\c
SET rowbranch.branch = 'f';
DELETE FROM shop WHERE id = 8 RETURNING id, v_written;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin WHERE id = 8 RETURNING id, v_written;
\c
SET rowbranch.branch = 'f';
DELETE FROM shop WHERE id = 11;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin WHERE id = 11;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET code = 5 WHERE id = 11;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET code = 5 WHERE id = 11;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop (id, code, v_seq) VALUES (45, 255, 6) ON CONFLICT (code) DO UPDATE SET v_seq = excluded.v_seq + shop.v_seq RETURNING id, v_seq;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (id, code, v_seq) VALUES (45, 255, 6) ON CONFLICT (code) DO UPDATE SET v_seq = excluded.v_seq + twin.v_seq RETURNING id, v_seq;
\c
SET rowbranch.branch = 'f';
MERGE INTO shop t USING (VALUES (25), (55)) k(n) ON t.id = k.n WHEN MATCHED THEN UPDATE SET e = t.e + k.n WHEN NOT MATCHED THEN INSERT (id, code) VALUES (k.n, -k.n) RETURNING t.id, t.e \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
MERGE INTO twin t USING (VALUES (25), (55)) k(n) ON t.id = k.n WHEN MATCHED THEN UPDATE SET e = t.e + k.n WHEN NOT MATCHED THEN INSERT (id, code) VALUES (k.n, -k.n) RETURNING t.id, t.e \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
INSERT INTO shop_kids (id, pid) VALUES (95, 999);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin_kids (id, pid) VALUES (95, 999);
\c
SET rowbranch.branch = 'f';
INSERT INTO shop_kids (id, pid) VALUES (95, 25) RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin_kids (id, pid) VALUES (95, 25) RETURNING *;
\c
SET rowbranch.branch = 'f';
UPDATE shop_kids SET pid = 999, v_rel = v_rel + 1 WHERE id = 95;
\c
SET rowbranch.branch = 'main';
UPDATE twin_kids SET pid = 999, v_rel = v_rel + 1 WHERE id = 95;
\c
SET rowbranch.branch = 'f';
UPDATE shop_kids SET v_rel = v_rel + 1 WHERE id = 95 RETURNING v_rel;
\c
SET rowbranch.branch = 'main';
UPDATE twin_kids SET v_rel = v_rel + 1 WHERE id = 95 RETURNING v_rel;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET v_seq = 3 WHERE id = 10 RETURNING id, v_seq;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET v_seq = 3 WHERE id = 10 RETURNING id, v_seq;
\c
SET rowbranch.branch = 'f';
WITH gone AS (DELETE FROM shop WHERE id IN (9, 10) RETURNING id) SELECT * FROM gone ORDER BY id;
\c
SET rowbranch.branch = 'main';
WITH gone AS (DELETE FROM twin WHERE id IN (9, 10) RETURNING id) SELECT * FROM gone ORDER BY id;
\c
SET rowbranch.branch = 'f';
SELECT id, code, v_seq, v_branch, found FROM shop WHERE id = 2;
\c
SET rowbranch.branch = 'f';
SELECT id, v_seq FROM shop WHERE id IN (3, 4) ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT rowbranch.merge('f') > 0;
\c
SET rowbranch.branch = 'main';
SELECT * FROM shop ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT * FROM twin ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT * FROM shop_kids ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT * FROM twin_kids ORDER BY id;
\c :"testdb" :"boot"
DROP DATABASE IF EXISTS rb_reserved_key;
CREATE DATABASE rb_reserved_key;
\c rb_reserved_key :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (v_seq int PRIMARY KEY, code int UNIQUE, n int, g int GENERATED ALWAYS AS (n + 1) STORED UNIQUE, v int GENERATED ALWAYS AS (v_seq + n) VIRTUAL);
INSERT INTO shop SELECT k, k * 10, k FROM generate_series(1, 9) k;
CREATE TABLE shop_kids (id int PRIMARY KEY, v_seq int REFERENCES shop ON DELETE CASCADE ON UPDATE CASCADE, n int);
INSERT INTO shop_kids SELECT k, k, k FROM generate_series(1, 6) k;
CREATE TABLE shop_plain (id int PRIMARY KEY, g int REFERENCES shop (g));
INSERT INTO shop_plain VALUES (1, 10);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE twin (v_seq int PRIMARY KEY, code int UNIQUE, n int, g int GENERATED ALWAYS AS (n + 1) STORED UNIQUE, v int GENERATED ALWAYS AS (v_seq + n) VIRTUAL);
INSERT INTO twin SELECT k, k * 10, k FROM generate_series(1, 9) k;
CREATE TABLE twin_kids (id int PRIMARY KEY, v_seq int REFERENCES twin ON DELETE CASCADE ON UPDATE CASCADE, n int);
INSERT INTO twin_kids SELECT k, k, k FROM generate_series(1, 6) k;
CREATE TABLE twin_plain (id int PRIMARY KEY, g int REFERENCES twin (g));
INSERT INTO twin_plain VALUES (1, 10);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop_kids');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f');
\o
\c
SET rowbranch.branch = 'main';
INSERT INTO shop (v_seq, code, n) VALUES (11, 110, 21) RETURNING v_seq, g, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (v_seq, code, n) VALUES (11, 110, 21) RETURNING v_seq, g, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop (v_seq, code, n) VALUES (1, 1, 81) ON CONFLICT (v_seq) DO UPDATE SET n = excluded.n RETURNING v_seq, n, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (v_seq, code, n) VALUES (1, 1, 81) ON CONFLICT (v_seq) DO UPDATE SET n = excluded.n RETURNING v_seq, n, v;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET v_seq = 8 WHERE v_seq = 1;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET v_seq = 8 WHERE v_seq = 1;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET v_seq = v_seq + 100 WHERE v_seq = 2 RETURNING v_seq, v;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET v_seq = v_seq + 100 WHERE v_seq = 2 RETURNING v_seq, v;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET n = n + 50 WHERE v_seq = 11 RETURNING v_seq, g, v;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET n = n + 50 WHERE v_seq = 11 RETURNING v_seq, g, v;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET n = n + 50 WHERE v_seq = 9;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET n = n + 50 WHERE v_seq = 9;
\c
SET rowbranch.branch = 'main';
DELETE FROM shop WHERE v_seq = 3 RETURNING v_seq, v;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin WHERE v_seq = 3 RETURNING v_seq, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop_kids VALUES (31, 999, 1);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin_kids VALUES (31, 999, 1);
\c
SET rowbranch.branch = 'main';
UPDATE shop_kids SET v_seq = 11 WHERE id = 1 RETURNING v_seq;
\c
SET rowbranch.branch = 'main';
UPDATE twin_kids SET v_seq = 11 WHERE id = 1 RETURNING v_seq;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop (v_seq, code, n) VALUES (14, 140, 24) RETURNING v_seq, g, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (v_seq, code, n) VALUES (14, 140, 24) RETURNING v_seq, g, v;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop (v_seq, code, n) VALUES (4, 1, 84) ON CONFLICT (v_seq) DO UPDATE SET n = excluded.n RETURNING v_seq, n, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (v_seq, code, n) VALUES (4, 1, 84) ON CONFLICT (v_seq) DO UPDATE SET n = excluded.n RETURNING v_seq, n, v;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET v_seq = 8 WHERE v_seq = 4;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET v_seq = 8 WHERE v_seq = 4;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET v_seq = v_seq + 100 WHERE v_seq = 5 RETURNING v_seq, v;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET v_seq = v_seq + 100 WHERE v_seq = 5 RETURNING v_seq, v;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET n = n + 50 WHERE v_seq = 14 RETURNING v_seq, g, v;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET n = n + 50 WHERE v_seq = 14 RETURNING v_seq, g, v;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET n = n + 50 WHERE v_seq = 9;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET n = n + 50 WHERE v_seq = 9;
\c
SET rowbranch.branch = 'f';
DELETE FROM shop WHERE v_seq = 6 RETURNING v_seq, v;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin WHERE v_seq = 6 RETURNING v_seq, v;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop_kids VALUES (34, 999, 1);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin_kids VALUES (34, 999, 1);
\c
SET rowbranch.branch = 'f';
UPDATE shop_kids SET v_seq = 14 WHERE id = 4 RETURNING v_seq;
\c
SET rowbranch.branch = 'main';
UPDATE twin_kids SET v_seq = 14 WHERE id = 4 RETURNING v_seq;
\c
SET rowbranch.branch = 'f';
SELECT v_seq, code, n, g, v FROM shop WHERE v_seq IN (1, 2, 3) ORDER BY 1;
\c
SET rowbranch.branch = 'main';
SELECT rowbranch.merge('f') > 0;
\c
SET rowbranch.branch = 'main';
SELECT * FROM shop ORDER BY v_seq;
\c
SET rowbranch.branch = 'main';
SELECT * FROM twin ORDER BY v_seq;
\c
SET rowbranch.branch = 'main';
SELECT * FROM shop_kids ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT * FROM twin_kids ORDER BY id;
\c :"testdb" :"boot"
DROP DATABASE IF EXISTS rb_reserved_key;
CREATE DATABASE rb_reserved_key;
\c rb_reserved_key :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (v_branch int PRIMARY KEY, code int UNIQUE, n int, g int GENERATED ALWAYS AS (n + 1) STORED UNIQUE, v int GENERATED ALWAYS AS (v_branch + n) VIRTUAL);
INSERT INTO shop SELECT k, k * 10, k FROM generate_series(1, 9) k;
CREATE TABLE shop_kids (id int PRIMARY KEY, v_branch int REFERENCES shop ON DELETE CASCADE ON UPDATE CASCADE, n int);
INSERT INTO shop_kids SELECT k, k, k FROM generate_series(1, 6) k;
CREATE TABLE shop_plain (id int PRIMARY KEY, g int REFERENCES shop (g));
INSERT INTO shop_plain VALUES (1, 10);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE twin (v_branch int PRIMARY KEY, code int UNIQUE, n int, g int GENERATED ALWAYS AS (n + 1) STORED UNIQUE, v int GENERATED ALWAYS AS (v_branch + n) VIRTUAL);
INSERT INTO twin SELECT k, k * 10, k FROM generate_series(1, 9) k;
CREATE TABLE twin_kids (id int PRIMARY KEY, v_branch int REFERENCES twin ON DELETE CASCADE ON UPDATE CASCADE, n int);
INSERT INTO twin_kids SELECT k, k, k FROM generate_series(1, 6) k;
CREATE TABLE twin_plain (id int PRIMARY KEY, g int REFERENCES twin (g));
INSERT INTO twin_plain VALUES (1, 10);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop_kids');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f');
\o
\c
SET rowbranch.branch = 'main';
INSERT INTO shop (v_branch, code, n) VALUES (11, 110, 21) RETURNING v_branch, g, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (v_branch, code, n) VALUES (11, 110, 21) RETURNING v_branch, g, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop (v_branch, code, n) VALUES (1, 1, 81) ON CONFLICT (v_branch) DO UPDATE SET n = excluded.n RETURNING v_branch, n, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (v_branch, code, n) VALUES (1, 1, 81) ON CONFLICT (v_branch) DO UPDATE SET n = excluded.n RETURNING v_branch, n, v;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET v_branch = 8 WHERE v_branch = 1;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET v_branch = 8 WHERE v_branch = 1;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET v_branch = v_branch + 100 WHERE v_branch = 2 RETURNING v_branch, v;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET v_branch = v_branch + 100 WHERE v_branch = 2 RETURNING v_branch, v;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET n = n + 50 WHERE v_branch = 11 RETURNING v_branch, g, v;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET n = n + 50 WHERE v_branch = 11 RETURNING v_branch, g, v;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET n = n + 50 WHERE v_branch = 9;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET n = n + 50 WHERE v_branch = 9;
\c
SET rowbranch.branch = 'main';
DELETE FROM shop WHERE v_branch = 3 RETURNING v_branch, v;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin WHERE v_branch = 3 RETURNING v_branch, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop_kids VALUES (31, 999, 1);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin_kids VALUES (31, 999, 1);
\c
SET rowbranch.branch = 'main';
UPDATE shop_kids SET v_branch = 11 WHERE id = 1 RETURNING v_branch;
\c
SET rowbranch.branch = 'main';
UPDATE twin_kids SET v_branch = 11 WHERE id = 1 RETURNING v_branch;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop (v_branch, code, n) VALUES (14, 140, 24) RETURNING v_branch, g, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (v_branch, code, n) VALUES (14, 140, 24) RETURNING v_branch, g, v;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop (v_branch, code, n) VALUES (4, 1, 84) ON CONFLICT (v_branch) DO UPDATE SET n = excluded.n RETURNING v_branch, n, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (v_branch, code, n) VALUES (4, 1, 84) ON CONFLICT (v_branch) DO UPDATE SET n = excluded.n RETURNING v_branch, n, v;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET v_branch = 8 WHERE v_branch = 4;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET v_branch = 8 WHERE v_branch = 4;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET v_branch = v_branch + 100 WHERE v_branch = 5 RETURNING v_branch, v;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET v_branch = v_branch + 100 WHERE v_branch = 5 RETURNING v_branch, v;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET n = n + 50 WHERE v_branch = 14 RETURNING v_branch, g, v;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET n = n + 50 WHERE v_branch = 14 RETURNING v_branch, g, v;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET n = n + 50 WHERE v_branch = 9;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET n = n + 50 WHERE v_branch = 9;
\c
SET rowbranch.branch = 'f';
DELETE FROM shop WHERE v_branch = 6 RETURNING v_branch, v;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin WHERE v_branch = 6 RETURNING v_branch, v;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop_kids VALUES (34, 999, 1);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin_kids VALUES (34, 999, 1);
\c
SET rowbranch.branch = 'f';
UPDATE shop_kids SET v_branch = 14 WHERE id = 4 RETURNING v_branch;
\c
SET rowbranch.branch = 'main';
UPDATE twin_kids SET v_branch = 14 WHERE id = 4 RETURNING v_branch;
\c
SET rowbranch.branch = 'f';
SELECT v_branch, code, n, g, v FROM shop WHERE v_branch IN (1, 2, 3) ORDER BY 1;
\c
SET rowbranch.branch = 'main';
SELECT rowbranch.merge('f') > 0;
\c
SET rowbranch.branch = 'main';
SELECT * FROM shop ORDER BY v_branch;
\c
SET rowbranch.branch = 'main';
SELECT * FROM twin ORDER BY v_branch;
\c
SET rowbranch.branch = 'main';
SELECT * FROM shop_kids ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT * FROM twin_kids ORDER BY id;
\c :"testdb" :"boot"
DROP DATABASE IF EXISTS rb_reserved_key;
CREATE DATABASE rb_reserved_key;
\c rb_reserved_key :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (v_last_fork int PRIMARY KEY, code int UNIQUE, n int, g int GENERATED ALWAYS AS (n + 1) STORED UNIQUE, v int GENERATED ALWAYS AS (v_last_fork + n) VIRTUAL);
INSERT INTO shop SELECT k, k * 10, k FROM generate_series(1, 9) k;
CREATE TABLE shop_kids (id int PRIMARY KEY, v_last_fork int REFERENCES shop ON DELETE CASCADE ON UPDATE CASCADE, n int);
INSERT INTO shop_kids SELECT k, k, k FROM generate_series(1, 6) k;
CREATE TABLE shop_plain (id int PRIMARY KEY, g int REFERENCES shop (g));
INSERT INTO shop_plain VALUES (1, 10);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE twin (v_last_fork int PRIMARY KEY, code int UNIQUE, n int, g int GENERATED ALWAYS AS (n + 1) STORED UNIQUE, v int GENERATED ALWAYS AS (v_last_fork + n) VIRTUAL);
INSERT INTO twin SELECT k, k * 10, k FROM generate_series(1, 9) k;
CREATE TABLE twin_kids (id int PRIMARY KEY, v_last_fork int REFERENCES twin ON DELETE CASCADE ON UPDATE CASCADE, n int);
INSERT INTO twin_kids SELECT k, k, k FROM generate_series(1, 6) k;
CREATE TABLE twin_plain (id int PRIMARY KEY, g int REFERENCES twin (g));
INSERT INTO twin_plain VALUES (1, 10);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop_kids');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f');
\o
\c
SET rowbranch.branch = 'main';
INSERT INTO shop (v_last_fork, code, n) VALUES (11, 110, 21) RETURNING v_last_fork, g, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (v_last_fork, code, n) VALUES (11, 110, 21) RETURNING v_last_fork, g, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop (v_last_fork, code, n) VALUES (1, 1, 81) ON CONFLICT (v_last_fork) DO UPDATE SET n = excluded.n RETURNING v_last_fork, n, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (v_last_fork, code, n) VALUES (1, 1, 81) ON CONFLICT (v_last_fork) DO UPDATE SET n = excluded.n RETURNING v_last_fork, n, v;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET v_last_fork = 8 WHERE v_last_fork = 1;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET v_last_fork = 8 WHERE v_last_fork = 1;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET v_last_fork = v_last_fork + 100 WHERE v_last_fork = 2 RETURNING v_last_fork, v;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET v_last_fork = v_last_fork + 100 WHERE v_last_fork = 2 RETURNING v_last_fork, v;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET n = n + 50 WHERE v_last_fork = 11 RETURNING v_last_fork, g, v;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET n = n + 50 WHERE v_last_fork = 11 RETURNING v_last_fork, g, v;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET n = n + 50 WHERE v_last_fork = 9;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET n = n + 50 WHERE v_last_fork = 9;
\c
SET rowbranch.branch = 'main';
DELETE FROM shop WHERE v_last_fork = 3 RETURNING v_last_fork, v;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin WHERE v_last_fork = 3 RETURNING v_last_fork, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop_kids VALUES (31, 999, 1);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin_kids VALUES (31, 999, 1);
\c
SET rowbranch.branch = 'main';
UPDATE shop_kids SET v_last_fork = 11 WHERE id = 1 RETURNING v_last_fork;
\c
SET rowbranch.branch = 'main';
UPDATE twin_kids SET v_last_fork = 11 WHERE id = 1 RETURNING v_last_fork;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop (v_last_fork, code, n) VALUES (14, 140, 24) RETURNING v_last_fork, g, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (v_last_fork, code, n) VALUES (14, 140, 24) RETURNING v_last_fork, g, v;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop (v_last_fork, code, n) VALUES (4, 1, 84) ON CONFLICT (v_last_fork) DO UPDATE SET n = excluded.n RETURNING v_last_fork, n, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (v_last_fork, code, n) VALUES (4, 1, 84) ON CONFLICT (v_last_fork) DO UPDATE SET n = excluded.n RETURNING v_last_fork, n, v;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET v_last_fork = 8 WHERE v_last_fork = 4;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET v_last_fork = 8 WHERE v_last_fork = 4;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET v_last_fork = v_last_fork + 100 WHERE v_last_fork = 5 RETURNING v_last_fork, v;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET v_last_fork = v_last_fork + 100 WHERE v_last_fork = 5 RETURNING v_last_fork, v;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET n = n + 50 WHERE v_last_fork = 14 RETURNING v_last_fork, g, v;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET n = n + 50 WHERE v_last_fork = 14 RETURNING v_last_fork, g, v;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET n = n + 50 WHERE v_last_fork = 9;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET n = n + 50 WHERE v_last_fork = 9;
\c
SET rowbranch.branch = 'f';
DELETE FROM shop WHERE v_last_fork = 6 RETURNING v_last_fork, v;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin WHERE v_last_fork = 6 RETURNING v_last_fork, v;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop_kids VALUES (34, 999, 1);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin_kids VALUES (34, 999, 1);
\c
SET rowbranch.branch = 'f';
UPDATE shop_kids SET v_last_fork = 14 WHERE id = 4 RETURNING v_last_fork;
\c
SET rowbranch.branch = 'main';
UPDATE twin_kids SET v_last_fork = 14 WHERE id = 4 RETURNING v_last_fork;
\c
SET rowbranch.branch = 'f';
SELECT v_last_fork, code, n, g, v FROM shop WHERE v_last_fork IN (1, 2, 3) ORDER BY 1;
\c
SET rowbranch.branch = 'main';
SELECT rowbranch.merge('f') > 0;
\c
SET rowbranch.branch = 'main';
SELECT * FROM shop ORDER BY v_last_fork;
\c
SET rowbranch.branch = 'main';
SELECT * FROM twin ORDER BY v_last_fork;
\c
SET rowbranch.branch = 'main';
SELECT * FROM shop_kids ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT * FROM twin_kids ORDER BY id;
\c :"testdb" :"boot"
DROP DATABASE IF EXISTS rb_reserved_key;
CREATE DATABASE rb_reserved_key;
\c rb_reserved_key :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (v_written int PRIMARY KEY, code int UNIQUE, n int, g int GENERATED ALWAYS AS (n + 1) STORED UNIQUE, v int GENERATED ALWAYS AS (v_written + n) VIRTUAL);
INSERT INTO shop SELECT k, k * 10, k FROM generate_series(1, 9) k;
CREATE TABLE shop_kids (id int PRIMARY KEY, v_written int REFERENCES shop ON DELETE CASCADE ON UPDATE CASCADE, n int);
INSERT INTO shop_kids SELECT k, k, k FROM generate_series(1, 6) k;
CREATE TABLE shop_plain (id int PRIMARY KEY, g int REFERENCES shop (g));
INSERT INTO shop_plain VALUES (1, 10);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE twin (v_written int PRIMARY KEY, code int UNIQUE, n int, g int GENERATED ALWAYS AS (n + 1) STORED UNIQUE, v int GENERATED ALWAYS AS (v_written + n) VIRTUAL);
INSERT INTO twin SELECT k, k * 10, k FROM generate_series(1, 9) k;
CREATE TABLE twin_kids (id int PRIMARY KEY, v_written int REFERENCES twin ON DELETE CASCADE ON UPDATE CASCADE, n int);
INSERT INTO twin_kids SELECT k, k, k FROM generate_series(1, 6) k;
CREATE TABLE twin_plain (id int PRIMARY KEY, g int REFERENCES twin (g));
INSERT INTO twin_plain VALUES (1, 10);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop_kids');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f');
\o
\c
SET rowbranch.branch = 'main';
INSERT INTO shop (v_written, code, n) VALUES (11, 110, 21) RETURNING v_written, g, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (v_written, code, n) VALUES (11, 110, 21) RETURNING v_written, g, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop (v_written, code, n) VALUES (1, 1, 81) ON CONFLICT (v_written) DO UPDATE SET n = excluded.n RETURNING v_written, n, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (v_written, code, n) VALUES (1, 1, 81) ON CONFLICT (v_written) DO UPDATE SET n = excluded.n RETURNING v_written, n, v;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET v_written = 8 WHERE v_written = 1;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET v_written = 8 WHERE v_written = 1;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET v_written = v_written + 100 WHERE v_written = 2 RETURNING v_written, v;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET v_written = v_written + 100 WHERE v_written = 2 RETURNING v_written, v;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET n = n + 50 WHERE v_written = 11 RETURNING v_written, g, v;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET n = n + 50 WHERE v_written = 11 RETURNING v_written, g, v;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET n = n + 50 WHERE v_written = 9;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET n = n + 50 WHERE v_written = 9;
\c
SET rowbranch.branch = 'main';
DELETE FROM shop WHERE v_written = 3 RETURNING v_written, v;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin WHERE v_written = 3 RETURNING v_written, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop_kids VALUES (31, 999, 1);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin_kids VALUES (31, 999, 1);
\c
SET rowbranch.branch = 'main';
UPDATE shop_kids SET v_written = 11 WHERE id = 1 RETURNING v_written;
\c
SET rowbranch.branch = 'main';
UPDATE twin_kids SET v_written = 11 WHERE id = 1 RETURNING v_written;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop (v_written, code, n) VALUES (14, 140, 24) RETURNING v_written, g, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (v_written, code, n) VALUES (14, 140, 24) RETURNING v_written, g, v;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop (v_written, code, n) VALUES (4, 1, 84) ON CONFLICT (v_written) DO UPDATE SET n = excluded.n RETURNING v_written, n, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (v_written, code, n) VALUES (4, 1, 84) ON CONFLICT (v_written) DO UPDATE SET n = excluded.n RETURNING v_written, n, v;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET v_written = 8 WHERE v_written = 4;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET v_written = 8 WHERE v_written = 4;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET v_written = v_written + 100 WHERE v_written = 5 RETURNING v_written, v;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET v_written = v_written + 100 WHERE v_written = 5 RETURNING v_written, v;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET n = n + 50 WHERE v_written = 14 RETURNING v_written, g, v;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET n = n + 50 WHERE v_written = 14 RETURNING v_written, g, v;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET n = n + 50 WHERE v_written = 9;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET n = n + 50 WHERE v_written = 9;
\c
SET rowbranch.branch = 'f';
DELETE FROM shop WHERE v_written = 6 RETURNING v_written, v;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin WHERE v_written = 6 RETURNING v_written, v;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop_kids VALUES (34, 999, 1);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin_kids VALUES (34, 999, 1);
\c
SET rowbranch.branch = 'f';
UPDATE shop_kids SET v_written = 14 WHERE id = 4 RETURNING v_written;
\c
SET rowbranch.branch = 'main';
UPDATE twin_kids SET v_written = 14 WHERE id = 4 RETURNING v_written;
\c
SET rowbranch.branch = 'f';
SELECT v_written, code, n, g, v FROM shop WHERE v_written IN (1, 2, 3) ORDER BY 1;
\c
SET rowbranch.branch = 'main';
SELECT rowbranch.merge('f') > 0;
\c
SET rowbranch.branch = 'main';
SELECT * FROM shop ORDER BY v_written;
\c
SET rowbranch.branch = 'main';
SELECT * FROM twin ORDER BY v_written;
\c
SET rowbranch.branch = 'main';
SELECT * FROM shop_kids ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT * FROM twin_kids ORDER BY id;
\c :"testdb" :"boot"
DROP DATABASE IF EXISTS rb_reserved_key;
CREATE DATABASE rb_reserved_key;
\c rb_reserved_key :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (v_rel int PRIMARY KEY, code int UNIQUE, n int, g int GENERATED ALWAYS AS (n + 1) STORED UNIQUE, v int GENERATED ALWAYS AS (v_rel + n) VIRTUAL);
INSERT INTO shop SELECT k, k * 10, k FROM generate_series(1, 9) k;
CREATE TABLE shop_kids (id int PRIMARY KEY, v_rel int REFERENCES shop ON DELETE CASCADE ON UPDATE CASCADE, n int);
INSERT INTO shop_kids SELECT k, k, k FROM generate_series(1, 6) k;
CREATE TABLE shop_plain (id int PRIMARY KEY, g int REFERENCES shop (g));
INSERT INTO shop_plain VALUES (1, 10);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE twin (v_rel int PRIMARY KEY, code int UNIQUE, n int, g int GENERATED ALWAYS AS (n + 1) STORED UNIQUE, v int GENERATED ALWAYS AS (v_rel + n) VIRTUAL);
INSERT INTO twin SELECT k, k * 10, k FROM generate_series(1, 9) k;
CREATE TABLE twin_kids (id int PRIMARY KEY, v_rel int REFERENCES twin ON DELETE CASCADE ON UPDATE CASCADE, n int);
INSERT INTO twin_kids SELECT k, k, k FROM generate_series(1, 6) k;
CREATE TABLE twin_plain (id int PRIMARY KEY, g int REFERENCES twin (g));
INSERT INTO twin_plain VALUES (1, 10);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop_kids');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f');
\o
\c
SET rowbranch.branch = 'main';
INSERT INTO shop (v_rel, code, n) VALUES (11, 110, 21) RETURNING v_rel, g, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (v_rel, code, n) VALUES (11, 110, 21) RETURNING v_rel, g, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop (v_rel, code, n) VALUES (1, 1, 81) ON CONFLICT (v_rel) DO UPDATE SET n = excluded.n RETURNING v_rel, n, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (v_rel, code, n) VALUES (1, 1, 81) ON CONFLICT (v_rel) DO UPDATE SET n = excluded.n RETURNING v_rel, n, v;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET v_rel = 8 WHERE v_rel = 1;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET v_rel = 8 WHERE v_rel = 1;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET v_rel = v_rel + 100 WHERE v_rel = 2 RETURNING v_rel, v;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET v_rel = v_rel + 100 WHERE v_rel = 2 RETURNING v_rel, v;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET n = n + 50 WHERE v_rel = 11 RETURNING v_rel, g, v;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET n = n + 50 WHERE v_rel = 11 RETURNING v_rel, g, v;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET n = n + 50 WHERE v_rel = 9;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET n = n + 50 WHERE v_rel = 9;
\c
SET rowbranch.branch = 'main';
DELETE FROM shop WHERE v_rel = 3 RETURNING v_rel, v;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin WHERE v_rel = 3 RETURNING v_rel, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop_kids VALUES (31, 999, 1);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin_kids VALUES (31, 999, 1);
\c
SET rowbranch.branch = 'main';
UPDATE shop_kids SET v_rel = 11 WHERE id = 1 RETURNING v_rel;
\c
SET rowbranch.branch = 'main';
UPDATE twin_kids SET v_rel = 11 WHERE id = 1 RETURNING v_rel;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop (v_rel, code, n) VALUES (14, 140, 24) RETURNING v_rel, g, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (v_rel, code, n) VALUES (14, 140, 24) RETURNING v_rel, g, v;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop (v_rel, code, n) VALUES (4, 1, 84) ON CONFLICT (v_rel) DO UPDATE SET n = excluded.n RETURNING v_rel, n, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (v_rel, code, n) VALUES (4, 1, 84) ON CONFLICT (v_rel) DO UPDATE SET n = excluded.n RETURNING v_rel, n, v;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET v_rel = 8 WHERE v_rel = 4;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET v_rel = 8 WHERE v_rel = 4;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET v_rel = v_rel + 100 WHERE v_rel = 5 RETURNING v_rel, v;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET v_rel = v_rel + 100 WHERE v_rel = 5 RETURNING v_rel, v;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET n = n + 50 WHERE v_rel = 14 RETURNING v_rel, g, v;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET n = n + 50 WHERE v_rel = 14 RETURNING v_rel, g, v;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET n = n + 50 WHERE v_rel = 9;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET n = n + 50 WHERE v_rel = 9;
\c
SET rowbranch.branch = 'f';
DELETE FROM shop WHERE v_rel = 6 RETURNING v_rel, v;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin WHERE v_rel = 6 RETURNING v_rel, v;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop_kids VALUES (34, 999, 1);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin_kids VALUES (34, 999, 1);
\c
SET rowbranch.branch = 'f';
UPDATE shop_kids SET v_rel = 14 WHERE id = 4 RETURNING v_rel;
\c
SET rowbranch.branch = 'main';
UPDATE twin_kids SET v_rel = 14 WHERE id = 4 RETURNING v_rel;
\c
SET rowbranch.branch = 'f';
SELECT v_rel, code, n, g, v FROM shop WHERE v_rel IN (1, 2, 3) ORDER BY 1;
\c
SET rowbranch.branch = 'main';
SELECT rowbranch.merge('f') > 0;
\c
SET rowbranch.branch = 'main';
SELECT * FROM shop ORDER BY v_rel;
\c
SET rowbranch.branch = 'main';
SELECT * FROM twin ORDER BY v_rel;
\c
SET rowbranch.branch = 'main';
SELECT * FROM shop_kids ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT * FROM twin_kids ORDER BY id;
\c :"testdb" :"boot"
DROP DATABASE IF EXISTS rb_reserved_key;
CREATE DATABASE rb_reserved_key;
\c rb_reserved_key :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (v_bad int PRIMARY KEY, code int UNIQUE, n int, g int GENERATED ALWAYS AS (n + 1) STORED UNIQUE, v int GENERATED ALWAYS AS (v_bad + n) VIRTUAL);
INSERT INTO shop SELECT k, k * 10, k FROM generate_series(1, 9) k;
CREATE TABLE shop_kids (id int PRIMARY KEY, v_bad int REFERENCES shop ON DELETE CASCADE ON UPDATE CASCADE, n int);
INSERT INTO shop_kids SELECT k, k, k FROM generate_series(1, 6) k;
CREATE TABLE shop_plain (id int PRIMARY KEY, g int REFERENCES shop (g));
INSERT INTO shop_plain VALUES (1, 10);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE twin (v_bad int PRIMARY KEY, code int UNIQUE, n int, g int GENERATED ALWAYS AS (n + 1) STORED UNIQUE, v int GENERATED ALWAYS AS (v_bad + n) VIRTUAL);
INSERT INTO twin SELECT k, k * 10, k FROM generate_series(1, 9) k;
CREATE TABLE twin_kids (id int PRIMARY KEY, v_bad int REFERENCES twin ON DELETE CASCADE ON UPDATE CASCADE, n int);
INSERT INTO twin_kids SELECT k, k, k FROM generate_series(1, 6) k;
CREATE TABLE twin_plain (id int PRIMARY KEY, g int REFERENCES twin (g));
INSERT INTO twin_plain VALUES (1, 10);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop_kids');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f');
\o
\c
SET rowbranch.branch = 'main';
INSERT INTO shop (v_bad, code, n) VALUES (11, 110, 21) RETURNING v_bad, g, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (v_bad, code, n) VALUES (11, 110, 21) RETURNING v_bad, g, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop (v_bad, code, n) VALUES (1, 1, 81) ON CONFLICT (v_bad) DO UPDATE SET n = excluded.n RETURNING v_bad, n, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (v_bad, code, n) VALUES (1, 1, 81) ON CONFLICT (v_bad) DO UPDATE SET n = excluded.n RETURNING v_bad, n, v;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET v_bad = 8 WHERE v_bad = 1;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET v_bad = 8 WHERE v_bad = 1;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET v_bad = v_bad + 100 WHERE v_bad = 2 RETURNING v_bad, v;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET v_bad = v_bad + 100 WHERE v_bad = 2 RETURNING v_bad, v;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET n = n + 50 WHERE v_bad = 11 RETURNING v_bad, g, v;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET n = n + 50 WHERE v_bad = 11 RETURNING v_bad, g, v;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET n = n + 50 WHERE v_bad = 9;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET n = n + 50 WHERE v_bad = 9;
\c
SET rowbranch.branch = 'main';
DELETE FROM shop WHERE v_bad = 3 RETURNING v_bad, v;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin WHERE v_bad = 3 RETURNING v_bad, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop_kids VALUES (31, 999, 1);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin_kids VALUES (31, 999, 1);
\c
SET rowbranch.branch = 'main';
UPDATE shop_kids SET v_bad = 11 WHERE id = 1 RETURNING v_bad;
\c
SET rowbranch.branch = 'main';
UPDATE twin_kids SET v_bad = 11 WHERE id = 1 RETURNING v_bad;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop (v_bad, code, n) VALUES (14, 140, 24) RETURNING v_bad, g, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (v_bad, code, n) VALUES (14, 140, 24) RETURNING v_bad, g, v;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop (v_bad, code, n) VALUES (4, 1, 84) ON CONFLICT (v_bad) DO UPDATE SET n = excluded.n RETURNING v_bad, n, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (v_bad, code, n) VALUES (4, 1, 84) ON CONFLICT (v_bad) DO UPDATE SET n = excluded.n RETURNING v_bad, n, v;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET v_bad = 8 WHERE v_bad = 4;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET v_bad = 8 WHERE v_bad = 4;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET v_bad = v_bad + 100 WHERE v_bad = 5 RETURNING v_bad, v;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET v_bad = v_bad + 100 WHERE v_bad = 5 RETURNING v_bad, v;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET n = n + 50 WHERE v_bad = 14 RETURNING v_bad, g, v;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET n = n + 50 WHERE v_bad = 14 RETURNING v_bad, g, v;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET n = n + 50 WHERE v_bad = 9;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET n = n + 50 WHERE v_bad = 9;
\c
SET rowbranch.branch = 'f';
DELETE FROM shop WHERE v_bad = 6 RETURNING v_bad, v;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin WHERE v_bad = 6 RETURNING v_bad, v;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop_kids VALUES (34, 999, 1);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin_kids VALUES (34, 999, 1);
\c
SET rowbranch.branch = 'f';
UPDATE shop_kids SET v_bad = 14 WHERE id = 4 RETURNING v_bad;
\c
SET rowbranch.branch = 'main';
UPDATE twin_kids SET v_bad = 14 WHERE id = 4 RETURNING v_bad;
\c
SET rowbranch.branch = 'f';
SELECT v_bad, code, n, g, v FROM shop WHERE v_bad IN (1, 2, 3) ORDER BY 1;
\c
SET rowbranch.branch = 'main';
SELECT rowbranch.merge('f') > 0;
\c
SET rowbranch.branch = 'main';
SELECT * FROM shop ORDER BY v_bad;
\c
SET rowbranch.branch = 'main';
SELECT * FROM twin ORDER BY v_bad;
\c
SET rowbranch.branch = 'main';
SELECT * FROM shop_kids ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT * FROM twin_kids ORDER BY id;
\c :"testdb" :"boot"
DROP DATABASE IF EXISTS rb_reserved_key;
CREATE DATABASE rb_reserved_key;
\c rb_reserved_key :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (e int PRIMARY KEY, code int UNIQUE, n int, g int GENERATED ALWAYS AS (n + 1) STORED UNIQUE, v int GENERATED ALWAYS AS (e + n) VIRTUAL);
INSERT INTO shop SELECT k, k * 10, k FROM generate_series(1, 9) k;
CREATE TABLE shop_kids (id int PRIMARY KEY, e int REFERENCES shop ON DELETE CASCADE ON UPDATE CASCADE, n int);
INSERT INTO shop_kids SELECT k, k, k FROM generate_series(1, 6) k;
CREATE TABLE shop_plain (id int PRIMARY KEY, g int REFERENCES shop (g));
INSERT INTO shop_plain VALUES (1, 10);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE twin (e int PRIMARY KEY, code int UNIQUE, n int, g int GENERATED ALWAYS AS (n + 1) STORED UNIQUE, v int GENERATED ALWAYS AS (e + n) VIRTUAL);
INSERT INTO twin SELECT k, k * 10, k FROM generate_series(1, 9) k;
CREATE TABLE twin_kids (id int PRIMARY KEY, e int REFERENCES twin ON DELETE CASCADE ON UPDATE CASCADE, n int);
INSERT INTO twin_kids SELECT k, k, k FROM generate_series(1, 6) k;
CREATE TABLE twin_plain (id int PRIMARY KEY, g int REFERENCES twin (g));
INSERT INTO twin_plain VALUES (1, 10);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop_kids');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f');
\o
\c
SET rowbranch.branch = 'main';
INSERT INTO shop (e, code, n) VALUES (11, 110, 21) RETURNING e, g, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (e, code, n) VALUES (11, 110, 21) RETURNING e, g, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop (e, code, n) VALUES (1, 1, 81) ON CONFLICT (e) DO UPDATE SET n = excluded.n RETURNING e, n, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (e, code, n) VALUES (1, 1, 81) ON CONFLICT (e) DO UPDATE SET n = excluded.n RETURNING e, n, v;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET e = 8 WHERE e = 1;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET e = 8 WHERE e = 1;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET e = e + 100 WHERE e = 2 RETURNING e, v;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET e = e + 100 WHERE e = 2 RETURNING e, v;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET n = n + 50 WHERE e = 11 RETURNING e, g, v;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET n = n + 50 WHERE e = 11 RETURNING e, g, v;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET n = n + 50 WHERE e = 9;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET n = n + 50 WHERE e = 9;
\c
SET rowbranch.branch = 'main';
DELETE FROM shop WHERE e = 3 RETURNING e, v;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin WHERE e = 3 RETURNING e, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop_kids VALUES (31, 999, 1);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin_kids VALUES (31, 999, 1);
\c
SET rowbranch.branch = 'main';
UPDATE shop_kids SET e = 11 WHERE id = 1 RETURNING e;
\c
SET rowbranch.branch = 'main';
UPDATE twin_kids SET e = 11 WHERE id = 1 RETURNING e;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop (e, code, n) VALUES (14, 140, 24) RETURNING e, g, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (e, code, n) VALUES (14, 140, 24) RETURNING e, g, v;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop (e, code, n) VALUES (4, 1, 84) ON CONFLICT (e) DO UPDATE SET n = excluded.n RETURNING e, n, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (e, code, n) VALUES (4, 1, 84) ON CONFLICT (e) DO UPDATE SET n = excluded.n RETURNING e, n, v;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET e = 8 WHERE e = 4;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET e = 8 WHERE e = 4;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET e = e + 100 WHERE e = 5 RETURNING e, v;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET e = e + 100 WHERE e = 5 RETURNING e, v;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET n = n + 50 WHERE e = 14 RETURNING e, g, v;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET n = n + 50 WHERE e = 14 RETURNING e, g, v;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET n = n + 50 WHERE e = 9;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET n = n + 50 WHERE e = 9;
\c
SET rowbranch.branch = 'f';
DELETE FROM shop WHERE e = 6 RETURNING e, v;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin WHERE e = 6 RETURNING e, v;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop_kids VALUES (34, 999, 1);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin_kids VALUES (34, 999, 1);
\c
SET rowbranch.branch = 'f';
UPDATE shop_kids SET e = 14 WHERE id = 4 RETURNING e;
\c
SET rowbranch.branch = 'main';
UPDATE twin_kids SET e = 14 WHERE id = 4 RETURNING e;
\c
SET rowbranch.branch = 'f';
SELECT e, code, n, g, v FROM shop WHERE e IN (1, 2, 3) ORDER BY 1;
\c
SET rowbranch.branch = 'main';
SELECT rowbranch.merge('f') > 0;
\c
SET rowbranch.branch = 'main';
SELECT * FROM shop ORDER BY e;
\c
SET rowbranch.branch = 'main';
SELECT * FROM twin ORDER BY e;
\c
SET rowbranch.branch = 'main';
SELECT * FROM shop_kids ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT * FROM twin_kids ORDER BY id;
\c :"testdb" :"boot"
DROP DATABASE IF EXISTS rb_reserved_key;
CREATE DATABASE rb_reserved_key;
\c rb_reserved_key :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (found int PRIMARY KEY, code int UNIQUE, n int, g int GENERATED ALWAYS AS (n + 1) STORED UNIQUE, v int GENERATED ALWAYS AS (found + n) VIRTUAL);
INSERT INTO shop SELECT k, k * 10, k FROM generate_series(1, 9) k;
CREATE TABLE shop_kids (id int PRIMARY KEY, found int REFERENCES shop ON DELETE CASCADE ON UPDATE CASCADE, n int);
INSERT INTO shop_kids SELECT k, k, k FROM generate_series(1, 6) k;
CREATE TABLE shop_plain (id int PRIMARY KEY, g int REFERENCES shop (g));
INSERT INTO shop_plain VALUES (1, 10);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE twin (found int PRIMARY KEY, code int UNIQUE, n int, g int GENERATED ALWAYS AS (n + 1) STORED UNIQUE, v int GENERATED ALWAYS AS (found + n) VIRTUAL);
INSERT INTO twin SELECT k, k * 10, k FROM generate_series(1, 9) k;
CREATE TABLE twin_kids (id int PRIMARY KEY, found int REFERENCES twin ON DELETE CASCADE ON UPDATE CASCADE, n int);
INSERT INTO twin_kids SELECT k, k, k FROM generate_series(1, 6) k;
CREATE TABLE twin_plain (id int PRIMARY KEY, g int REFERENCES twin (g));
INSERT INTO twin_plain VALUES (1, 10);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop_kids');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f');
\o
\c
SET rowbranch.branch = 'main';
INSERT INTO shop (found, code, n) VALUES (11, 110, 21) RETURNING found, g, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (found, code, n) VALUES (11, 110, 21) RETURNING found, g, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop (found, code, n) VALUES (1, 1, 81) ON CONFLICT (found) DO UPDATE SET n = excluded.n RETURNING found, n, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (found, code, n) VALUES (1, 1, 81) ON CONFLICT (found) DO UPDATE SET n = excluded.n RETURNING found, n, v;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET found = 8 WHERE found = 1;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET found = 8 WHERE found = 1;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET found = found + 100 WHERE found = 2 RETURNING found, v;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET found = found + 100 WHERE found = 2 RETURNING found, v;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET n = n + 50 WHERE found = 11 RETURNING found, g, v;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET n = n + 50 WHERE found = 11 RETURNING found, g, v;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET n = n + 50 WHERE found = 9;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET n = n + 50 WHERE found = 9;
\c
SET rowbranch.branch = 'main';
DELETE FROM shop WHERE found = 3 RETURNING found, v;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin WHERE found = 3 RETURNING found, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop_kids VALUES (31, 999, 1);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin_kids VALUES (31, 999, 1);
\c
SET rowbranch.branch = 'main';
UPDATE shop_kids SET found = 11 WHERE id = 1 RETURNING found;
\c
SET rowbranch.branch = 'main';
UPDATE twin_kids SET found = 11 WHERE id = 1 RETURNING found;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop (found, code, n) VALUES (14, 140, 24) RETURNING found, g, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (found, code, n) VALUES (14, 140, 24) RETURNING found, g, v;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop (found, code, n) VALUES (4, 1, 84) ON CONFLICT (found) DO UPDATE SET n = excluded.n RETURNING found, n, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (found, code, n) VALUES (4, 1, 84) ON CONFLICT (found) DO UPDATE SET n = excluded.n RETURNING found, n, v;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET found = 8 WHERE found = 4;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET found = 8 WHERE found = 4;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET found = found + 100 WHERE found = 5 RETURNING found, v;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET found = found + 100 WHERE found = 5 RETURNING found, v;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET n = n + 50 WHERE found = 14 RETURNING found, g, v;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET n = n + 50 WHERE found = 14 RETURNING found, g, v;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET n = n + 50 WHERE found = 9;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET n = n + 50 WHERE found = 9;
\c
SET rowbranch.branch = 'f';
DELETE FROM shop WHERE found = 6 RETURNING found, v;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin WHERE found = 6 RETURNING found, v;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop_kids VALUES (34, 999, 1);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin_kids VALUES (34, 999, 1);
\c
SET rowbranch.branch = 'f';
UPDATE shop_kids SET found = 14 WHERE id = 4 RETURNING found;
\c
SET rowbranch.branch = 'main';
UPDATE twin_kids SET found = 14 WHERE id = 4 RETURNING found;
\c
SET rowbranch.branch = 'f';
SELECT found, code, n, g, v FROM shop WHERE found IN (1, 2, 3) ORDER BY 1;
\c
SET rowbranch.branch = 'main';
SELECT rowbranch.merge('f') > 0;
\c
SET rowbranch.branch = 'main';
SELECT * FROM shop ORDER BY found;
\c
SET rowbranch.branch = 'main';
SELECT * FROM twin ORDER BY found;
\c
SET rowbranch.branch = 'main';
SELECT * FROM shop_kids ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT * FROM twin_kids ORDER BY id;
\c :"testdb" :"boot"
DROP DATABASE IF EXISTS rb_reserved_key;
CREATE DATABASE rb_reserved_key;
\c rb_reserved_key :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (vars int PRIMARY KEY, code int UNIQUE, n int, g int GENERATED ALWAYS AS (n + 1) STORED UNIQUE, v int GENERATED ALWAYS AS (vars + n) VIRTUAL);
INSERT INTO shop SELECT k, k * 10, k FROM generate_series(1, 9) k;
CREATE TABLE shop_kids (id int PRIMARY KEY, vars int REFERENCES shop ON DELETE CASCADE ON UPDATE CASCADE, n int);
INSERT INTO shop_kids SELECT k, k, k FROM generate_series(1, 6) k;
CREATE TABLE shop_plain (id int PRIMARY KEY, g int REFERENCES shop (g));
INSERT INTO shop_plain VALUES (1, 10);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE twin (vars int PRIMARY KEY, code int UNIQUE, n int, g int GENERATED ALWAYS AS (n + 1) STORED UNIQUE, v int GENERATED ALWAYS AS (vars + n) VIRTUAL);
INSERT INTO twin SELECT k, k * 10, k FROM generate_series(1, 9) k;
CREATE TABLE twin_kids (id int PRIMARY KEY, vars int REFERENCES twin ON DELETE CASCADE ON UPDATE CASCADE, n int);
INSERT INTO twin_kids SELECT k, k, k FROM generate_series(1, 6) k;
CREATE TABLE twin_plain (id int PRIMARY KEY, g int REFERENCES twin (g));
INSERT INTO twin_plain VALUES (1, 10);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop_kids');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f');
\o
\c
SET rowbranch.branch = 'main';
INSERT INTO shop (vars, code, n) VALUES (11, 110, 21) RETURNING vars, g, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (vars, code, n) VALUES (11, 110, 21) RETURNING vars, g, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop (vars, code, n) VALUES (1, 1, 81) ON CONFLICT (vars) DO UPDATE SET n = excluded.n RETURNING vars, n, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (vars, code, n) VALUES (1, 1, 81) ON CONFLICT (vars) DO UPDATE SET n = excluded.n RETURNING vars, n, v;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET vars = 8 WHERE vars = 1;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET vars = 8 WHERE vars = 1;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET vars = vars + 100 WHERE vars = 2 RETURNING vars, v;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET vars = vars + 100 WHERE vars = 2 RETURNING vars, v;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET n = n + 50 WHERE vars = 11 RETURNING vars, g, v;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET n = n + 50 WHERE vars = 11 RETURNING vars, g, v;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET n = n + 50 WHERE vars = 9;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET n = n + 50 WHERE vars = 9;
\c
SET rowbranch.branch = 'main';
DELETE FROM shop WHERE vars = 3 RETURNING vars, v;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin WHERE vars = 3 RETURNING vars, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop_kids VALUES (31, 999, 1);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin_kids VALUES (31, 999, 1);
\c
SET rowbranch.branch = 'main';
UPDATE shop_kids SET vars = 11 WHERE id = 1 RETURNING vars;
\c
SET rowbranch.branch = 'main';
UPDATE twin_kids SET vars = 11 WHERE id = 1 RETURNING vars;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop (vars, code, n) VALUES (14, 140, 24) RETURNING vars, g, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (vars, code, n) VALUES (14, 140, 24) RETURNING vars, g, v;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop (vars, code, n) VALUES (4, 1, 84) ON CONFLICT (vars) DO UPDATE SET n = excluded.n RETURNING vars, n, v;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (vars, code, n) VALUES (4, 1, 84) ON CONFLICT (vars) DO UPDATE SET n = excluded.n RETURNING vars, n, v;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET vars = 8 WHERE vars = 4;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET vars = 8 WHERE vars = 4;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET vars = vars + 100 WHERE vars = 5 RETURNING vars, v;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET vars = vars + 100 WHERE vars = 5 RETURNING vars, v;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET n = n + 50 WHERE vars = 14 RETURNING vars, g, v;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET n = n + 50 WHERE vars = 14 RETURNING vars, g, v;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET n = n + 50 WHERE vars = 9;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET n = n + 50 WHERE vars = 9;
\c
SET rowbranch.branch = 'f';
DELETE FROM shop WHERE vars = 6 RETURNING vars, v;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin WHERE vars = 6 RETURNING vars, v;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop_kids VALUES (34, 999, 1);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin_kids VALUES (34, 999, 1);
\c
SET rowbranch.branch = 'f';
UPDATE shop_kids SET vars = 14 WHERE id = 4 RETURNING vars;
\c
SET rowbranch.branch = 'main';
UPDATE twin_kids SET vars = 14 WHERE id = 4 RETURNING vars;
\c
SET rowbranch.branch = 'f';
SELECT vars, code, n, g, v FROM shop WHERE vars IN (1, 2, 3) ORDER BY 1;
\c
SET rowbranch.branch = 'main';
SELECT rowbranch.merge('f') > 0;
\c
SET rowbranch.branch = 'main';
SELECT * FROM shop ORDER BY vars;
\c
SET rowbranch.branch = 'main';
SELECT * FROM twin ORDER BY vars;
\c
SET rowbranch.branch = 'main';
SELECT * FROM shop_kids ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT * FROM twin_kids ORDER BY id;
\c :"testdb" :"boot"
DROP DATABASE IF EXISTS rb_reserved_odd;
CREATE DATABASE rb_reserved_odd;
\c rb_reserved_odd :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop1 (id int PRIMARY KEY, "$b$" int UNIQUE, g int GENERATED ALWAYS AS ("$b$" + 1) STORED UNIQUE);
INSERT INTO shop1 SELECT k, k * 10 FROM generate_series(1, 6) k;
CREATE TABLE shop1_kids (id int PRIMARY KEY, "$b$" int REFERENCES shop1 ("$b$"));
INSERT INTO shop1_kids VALUES (1, 50);
CREATE TABLE shop1_plain (id int PRIMARY KEY, g int REFERENCES shop1 (g));
INSERT INTO shop1_plain VALUES (1, 61);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE twin1 (id int PRIMARY KEY, "$b$" int UNIQUE, g int GENERATED ALWAYS AS ("$b$" + 1) STORED UNIQUE);
INSERT INTO twin1 SELECT k, k * 10 FROM generate_series(1, 6) k;
CREATE TABLE twin1_kids (id int PRIMARY KEY, "$b$" int REFERENCES twin1 ("$b$"));
INSERT INTO twin1_kids VALUES (1, 50);
CREATE TABLE twin1_plain (id int PRIMARY KEY, g int REFERENCES twin1 (g));
INSERT INTO twin1_plain VALUES (1, 61);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop1');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop1_kids');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop2 (id int PRIMARY KEY, "$1" int UNIQUE, g int GENERATED ALWAYS AS ("$1" + 1) STORED UNIQUE);
INSERT INTO shop2 SELECT k, k * 10 FROM generate_series(1, 6) k;
CREATE TABLE shop2_kids (id int PRIMARY KEY, "$1" int REFERENCES shop2 ("$1"));
INSERT INTO shop2_kids VALUES (1, 50);
CREATE TABLE shop2_plain (id int PRIMARY KEY, g int REFERENCES shop2 (g));
INSERT INTO shop2_plain VALUES (1, 61);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE twin2 (id int PRIMARY KEY, "$1" int UNIQUE, g int GENERATED ALWAYS AS ("$1" + 1) STORED UNIQUE);
INSERT INTO twin2 SELECT k, k * 10 FROM generate_series(1, 6) k;
CREATE TABLE twin2_kids (id int PRIMARY KEY, "$1" int REFERENCES twin2 ("$1"));
INSERT INTO twin2_kids VALUES (1, 50);
CREATE TABLE twin2_plain (id int PRIMARY KEY, g int REFERENCES twin2 (g));
INSERT INTO twin2_plain VALUES (1, 61);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop2');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop2_kids');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop3 (id int PRIMARY KEY, "chain_of(v_branch," int UNIQUE, g int GENERATED ALWAYS AS ("chain_of(v_branch," + 1) STORED UNIQUE);
INSERT INTO shop3 SELECT k, k * 10 FROM generate_series(1, 6) k;
CREATE TABLE shop3_kids (id int PRIMARY KEY, "chain_of(v_branch," int REFERENCES shop3 ("chain_of(v_branch,"));
INSERT INTO shop3_kids VALUES (1, 50);
CREATE TABLE shop3_plain (id int PRIMARY KEY, g int REFERENCES shop3 (g));
INSERT INTO shop3_plain VALUES (1, 61);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE twin3 (id int PRIMARY KEY, "chain_of(v_branch," int UNIQUE, g int GENERATED ALWAYS AS ("chain_of(v_branch," + 1) STORED UNIQUE);
INSERT INTO twin3 SELECT k, k * 10 FROM generate_series(1, 6) k;
CREATE TABLE twin3_kids (id int PRIMARY KEY, "chain_of(v_branch," int REFERENCES twin3 ("chain_of(v_branch,"));
INSERT INTO twin3_kids VALUES (1, 50);
CREATE TABLE twin3_plain (id int PRIMARY KEY, g int REFERENCES twin3 (g));
INSERT INTO twin3_plain VALUES (1, 61);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop3');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop3_kids');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop4 (id int PRIMARY KEY, "a%1$s%L" int UNIQUE, g int GENERATED ALWAYS AS ("a%1$s%L" + 1) STORED UNIQUE);
INSERT INTO shop4 SELECT k, k * 10 FROM generate_series(1, 6) k;
CREATE TABLE shop4_kids (id int PRIMARY KEY, "a%1$s%L" int REFERENCES shop4 ("a%1$s%L"));
INSERT INTO shop4_kids VALUES (1, 50);
CREATE TABLE shop4_plain (id int PRIMARY KEY, g int REFERENCES shop4 (g));
INSERT INTO shop4_plain VALUES (1, 61);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE twin4 (id int PRIMARY KEY, "a%1$s%L" int UNIQUE, g int GENERATED ALWAYS AS ("a%1$s%L" + 1) STORED UNIQUE);
INSERT INTO twin4 SELECT k, k * 10 FROM generate_series(1, 6) k;
CREATE TABLE twin4_kids (id int PRIMARY KEY, "a%1$s%L" int REFERENCES twin4 ("a%1$s%L"));
INSERT INTO twin4_kids VALUES (1, 50);
CREATE TABLE twin4_plain (id int PRIMARY KEY, g int REFERENCES twin4 (g));
INSERT INTO twin4_plain VALUES (1, 61);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop4');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop4_kids');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop5 (id int PRIMARY KEY, "it's" int UNIQUE, g int GENERATED ALWAYS AS ("it's" + 1) STORED UNIQUE);
INSERT INTO shop5 SELECT k, k * 10 FROM generate_series(1, 6) k;
CREATE TABLE shop5_kids (id int PRIMARY KEY, "it's" int REFERENCES shop5 ("it's"));
INSERT INTO shop5_kids VALUES (1, 50);
CREATE TABLE shop5_plain (id int PRIMARY KEY, g int REFERENCES shop5 (g));
INSERT INTO shop5_plain VALUES (1, 61);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE twin5 (id int PRIMARY KEY, "it's" int UNIQUE, g int GENERATED ALWAYS AS ("it's" + 1) STORED UNIQUE);
INSERT INTO twin5 SELECT k, k * 10 FROM generate_series(1, 6) k;
CREATE TABLE twin5_kids (id int PRIMARY KEY, "it's" int REFERENCES twin5 ("it's"));
INSERT INTO twin5_kids VALUES (1, 50);
CREATE TABLE twin5_plain (id int PRIMARY KEY, g int REFERENCES twin5 (g));
INSERT INTO twin5_plain VALUES (1, 61);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop5');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop5_kids');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop6 (id int PRIMARY KEY, "back\slash" int UNIQUE, g int GENERATED ALWAYS AS ("back\slash" + 1) STORED UNIQUE);
INSERT INTO shop6 SELECT k, k * 10 FROM generate_series(1, 6) k;
CREATE TABLE shop6_kids (id int PRIMARY KEY, "back\slash" int REFERENCES shop6 ("back\slash"));
INSERT INTO shop6_kids VALUES (1, 50);
CREATE TABLE shop6_plain (id int PRIMARY KEY, g int REFERENCES shop6 (g));
INSERT INTO shop6_plain VALUES (1, 61);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE twin6 (id int PRIMARY KEY, "back\slash" int UNIQUE, g int GENERATED ALWAYS AS ("back\slash" + 1) STORED UNIQUE);
INSERT INTO twin6 SELECT k, k * 10 FROM generate_series(1, 6) k;
CREATE TABLE twin6_kids (id int PRIMARY KEY, "back\slash" int REFERENCES twin6 ("back\slash"));
INSERT INTO twin6_kids VALUES (1, 50);
CREATE TABLE twin6_plain (id int PRIMARY KEY, g int REFERENCES twin6 (g));
INSERT INTO twin6_plain VALUES (1, 61);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop6');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop6_kids');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop7 (id int PRIMARY KEY, "two
lines" int UNIQUE, g int GENERATED ALWAYS AS ("two
lines" + 1) STORED UNIQUE);
INSERT INTO shop7 SELECT k, k * 10 FROM generate_series(1, 6) k;
CREATE TABLE shop7_kids (id int PRIMARY KEY, "two
lines" int REFERENCES shop7 ("two
lines"));
INSERT INTO shop7_kids VALUES (1, 50);
CREATE TABLE shop7_plain (id int PRIMARY KEY, g int REFERENCES shop7 (g));
INSERT INTO shop7_plain VALUES (1, 61);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE twin7 (id int PRIMARY KEY, "two
lines" int UNIQUE, g int GENERATED ALWAYS AS ("two
lines" + 1) STORED UNIQUE);
INSERT INTO twin7 SELECT k, k * 10 FROM generate_series(1, 6) k;
CREATE TABLE twin7_kids (id int PRIMARY KEY, "two
lines" int REFERENCES twin7 ("two
lines"));
INSERT INTO twin7_kids VALUES (1, 50);
CREATE TABLE twin7_plain (id int PRIMARY KEY, g int REFERENCES twin7 (g));
INSERT INTO twin7_plain VALUES (1, 61);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop7');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop7_kids');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f');
\o
\c
SET rowbranch.branch = 'main';
INSERT INTO shop1 VALUES (11, 110) RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin1 VALUES (11, 110) RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop1 VALUES (21, 50);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin1 VALUES (21, 50);
\c
SET rowbranch.branch = 'main';
DELETE FROM shop1 WHERE id = 2 RETURNING *;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin1 WHERE id = 2 RETURNING *;
\c
SET rowbranch.branch = 'main';
DELETE FROM shop1 WHERE id = 5;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin1 WHERE id = 5;
\c
SET rowbranch.branch = 'main';
DELETE FROM shop1 WHERE id = 6;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin1 WHERE id = 6;
\c
SET rowbranch.branch = 'main';
UPDATE shop1 SET id = id + 100 WHERE id = 1 RETURNING *;
\c
SET rowbranch.branch = 'main';
UPDATE twin1 SET id = id + 100 WHERE id = 1 RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop1_kids VALUES (91, 999);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin1_kids VALUES (91, 999);
\c
SET rowbranch.branch = 'main';
INSERT INTO shop1_kids VALUES (91, 110) RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin1_kids VALUES (91, 110) RETURNING *;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop1 VALUES (13, 130) RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin1 VALUES (13, 130) RETURNING *;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop1 VALUES (23, 50);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin1 VALUES (23, 50);
\c
SET rowbranch.branch = 'f';
DELETE FROM shop1 WHERE id = 4 RETURNING *;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin1 WHERE id = 4 RETURNING *;
\c
SET rowbranch.branch = 'f';
DELETE FROM shop1 WHERE id = 5;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin1 WHERE id = 5;
\c
SET rowbranch.branch = 'f';
DELETE FROM shop1 WHERE id = 6;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin1 WHERE id = 6;
\c
SET rowbranch.branch = 'f';
UPDATE shop1 SET id = id + 100 WHERE id = 3 RETURNING *;
\c
SET rowbranch.branch = 'main';
UPDATE twin1 SET id = id + 100 WHERE id = 3 RETURNING *;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop1_kids VALUES (93, 999);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin1_kids VALUES (93, 999);
\c
SET rowbranch.branch = 'f';
INSERT INTO shop1_kids VALUES (93, 130) RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin1_kids VALUES (93, 130) RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop2 VALUES (11, 110) RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin2 VALUES (11, 110) RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop2 VALUES (21, 50);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin2 VALUES (21, 50);
\c
SET rowbranch.branch = 'main';
DELETE FROM shop2 WHERE id = 2 RETURNING *;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin2 WHERE id = 2 RETURNING *;
\c
SET rowbranch.branch = 'main';
DELETE FROM shop2 WHERE id = 5;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin2 WHERE id = 5;
\c
SET rowbranch.branch = 'main';
DELETE FROM shop2 WHERE id = 6;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin2 WHERE id = 6;
\c
SET rowbranch.branch = 'main';
UPDATE shop2 SET id = id + 100 WHERE id = 1 RETURNING *;
\c
SET rowbranch.branch = 'main';
UPDATE twin2 SET id = id + 100 WHERE id = 1 RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop2_kids VALUES (91, 999);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin2_kids VALUES (91, 999);
\c
SET rowbranch.branch = 'main';
INSERT INTO shop2_kids VALUES (91, 110) RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin2_kids VALUES (91, 110) RETURNING *;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop2 VALUES (13, 130) RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin2 VALUES (13, 130) RETURNING *;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop2 VALUES (23, 50);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin2 VALUES (23, 50);
\c
SET rowbranch.branch = 'f';
DELETE FROM shop2 WHERE id = 4 RETURNING *;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin2 WHERE id = 4 RETURNING *;
\c
SET rowbranch.branch = 'f';
DELETE FROM shop2 WHERE id = 5;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin2 WHERE id = 5;
\c
SET rowbranch.branch = 'f';
DELETE FROM shop2 WHERE id = 6;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin2 WHERE id = 6;
\c
SET rowbranch.branch = 'f';
UPDATE shop2 SET id = id + 100 WHERE id = 3 RETURNING *;
\c
SET rowbranch.branch = 'main';
UPDATE twin2 SET id = id + 100 WHERE id = 3 RETURNING *;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop2_kids VALUES (93, 999);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin2_kids VALUES (93, 999);
\c
SET rowbranch.branch = 'f';
INSERT INTO shop2_kids VALUES (93, 130) RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin2_kids VALUES (93, 130) RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop3 VALUES (11, 110) RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin3 VALUES (11, 110) RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop3 VALUES (21, 50);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin3 VALUES (21, 50);
\c
SET rowbranch.branch = 'main';
DELETE FROM shop3 WHERE id = 2 RETURNING *;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin3 WHERE id = 2 RETURNING *;
\c
SET rowbranch.branch = 'main';
DELETE FROM shop3 WHERE id = 5;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin3 WHERE id = 5;
\c
SET rowbranch.branch = 'main';
DELETE FROM shop3 WHERE id = 6;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin3 WHERE id = 6;
\c
SET rowbranch.branch = 'main';
UPDATE shop3 SET id = id + 100 WHERE id = 1 RETURNING *;
\c
SET rowbranch.branch = 'main';
UPDATE twin3 SET id = id + 100 WHERE id = 1 RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop3_kids VALUES (91, 999);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin3_kids VALUES (91, 999);
\c
SET rowbranch.branch = 'main';
INSERT INTO shop3_kids VALUES (91, 110) RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin3_kids VALUES (91, 110) RETURNING *;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop3 VALUES (13, 130) RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin3 VALUES (13, 130) RETURNING *;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop3 VALUES (23, 50);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin3 VALUES (23, 50);
\c
SET rowbranch.branch = 'f';
DELETE FROM shop3 WHERE id = 4 RETURNING *;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin3 WHERE id = 4 RETURNING *;
\c
SET rowbranch.branch = 'f';
DELETE FROM shop3 WHERE id = 5;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin3 WHERE id = 5;
\c
SET rowbranch.branch = 'f';
DELETE FROM shop3 WHERE id = 6;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin3 WHERE id = 6;
\c
SET rowbranch.branch = 'f';
UPDATE shop3 SET id = id + 100 WHERE id = 3 RETURNING *;
\c
SET rowbranch.branch = 'main';
UPDATE twin3 SET id = id + 100 WHERE id = 3 RETURNING *;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop3_kids VALUES (93, 999);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin3_kids VALUES (93, 999);
\c
SET rowbranch.branch = 'f';
INSERT INTO shop3_kids VALUES (93, 130) RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin3_kids VALUES (93, 130) RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop4 VALUES (11, 110) RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin4 VALUES (11, 110) RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop4 VALUES (21, 50);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin4 VALUES (21, 50);
\c
SET rowbranch.branch = 'main';
DELETE FROM shop4 WHERE id = 2 RETURNING *;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin4 WHERE id = 2 RETURNING *;
\c
SET rowbranch.branch = 'main';
DELETE FROM shop4 WHERE id = 5;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin4 WHERE id = 5;
\c
SET rowbranch.branch = 'main';
DELETE FROM shop4 WHERE id = 6;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin4 WHERE id = 6;
\c
SET rowbranch.branch = 'main';
UPDATE shop4 SET id = id + 100 WHERE id = 1 RETURNING *;
\c
SET rowbranch.branch = 'main';
UPDATE twin4 SET id = id + 100 WHERE id = 1 RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop4_kids VALUES (91, 999);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin4_kids VALUES (91, 999);
\c
SET rowbranch.branch = 'main';
INSERT INTO shop4_kids VALUES (91, 110) RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin4_kids VALUES (91, 110) RETURNING *;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop4 VALUES (13, 130) RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin4 VALUES (13, 130) RETURNING *;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop4 VALUES (23, 50);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin4 VALUES (23, 50);
\c
SET rowbranch.branch = 'f';
DELETE FROM shop4 WHERE id = 4 RETURNING *;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin4 WHERE id = 4 RETURNING *;
\c
SET rowbranch.branch = 'f';
DELETE FROM shop4 WHERE id = 5;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin4 WHERE id = 5;
\c
SET rowbranch.branch = 'f';
DELETE FROM shop4 WHERE id = 6;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin4 WHERE id = 6;
\c
SET rowbranch.branch = 'f';
UPDATE shop4 SET id = id + 100 WHERE id = 3 RETURNING *;
\c
SET rowbranch.branch = 'main';
UPDATE twin4 SET id = id + 100 WHERE id = 3 RETURNING *;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop4_kids VALUES (93, 999);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin4_kids VALUES (93, 999);
\c
SET rowbranch.branch = 'f';
INSERT INTO shop4_kids VALUES (93, 130) RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin4_kids VALUES (93, 130) RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop5 VALUES (11, 110) RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin5 VALUES (11, 110) RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop5 VALUES (21, 50);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin5 VALUES (21, 50);
\c
SET rowbranch.branch = 'main';
DELETE FROM shop5 WHERE id = 2 RETURNING *;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin5 WHERE id = 2 RETURNING *;
\c
SET rowbranch.branch = 'main';
DELETE FROM shop5 WHERE id = 5;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin5 WHERE id = 5;
\c
SET rowbranch.branch = 'main';
DELETE FROM shop5 WHERE id = 6;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin5 WHERE id = 6;
\c
SET rowbranch.branch = 'main';
UPDATE shop5 SET id = id + 100 WHERE id = 1 RETURNING *;
\c
SET rowbranch.branch = 'main';
UPDATE twin5 SET id = id + 100 WHERE id = 1 RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop5_kids VALUES (91, 999);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin5_kids VALUES (91, 999);
\c
SET rowbranch.branch = 'main';
INSERT INTO shop5_kids VALUES (91, 110) RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin5_kids VALUES (91, 110) RETURNING *;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop5 VALUES (13, 130) RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin5 VALUES (13, 130) RETURNING *;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop5 VALUES (23, 50);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin5 VALUES (23, 50);
\c
SET rowbranch.branch = 'f';
DELETE FROM shop5 WHERE id = 4 RETURNING *;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin5 WHERE id = 4 RETURNING *;
\c
SET rowbranch.branch = 'f';
DELETE FROM shop5 WHERE id = 5;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin5 WHERE id = 5;
\c
SET rowbranch.branch = 'f';
DELETE FROM shop5 WHERE id = 6;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin5 WHERE id = 6;
\c
SET rowbranch.branch = 'f';
UPDATE shop5 SET id = id + 100 WHERE id = 3 RETURNING *;
\c
SET rowbranch.branch = 'main';
UPDATE twin5 SET id = id + 100 WHERE id = 3 RETURNING *;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop5_kids VALUES (93, 999);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin5_kids VALUES (93, 999);
\c
SET rowbranch.branch = 'f';
INSERT INTO shop5_kids VALUES (93, 130) RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin5_kids VALUES (93, 130) RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop6 VALUES (11, 110) RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin6 VALUES (11, 110) RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop6 VALUES (21, 50);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin6 VALUES (21, 50);
\c
SET rowbranch.branch = 'main';
DELETE FROM shop6 WHERE id = 2 RETURNING *;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin6 WHERE id = 2 RETURNING *;
\c
SET rowbranch.branch = 'main';
DELETE FROM shop6 WHERE id = 5;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin6 WHERE id = 5;
\c
SET rowbranch.branch = 'main';
DELETE FROM shop6 WHERE id = 6;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin6 WHERE id = 6;
\c
SET rowbranch.branch = 'main';
UPDATE shop6 SET id = id + 100 WHERE id = 1 RETURNING *;
\c
SET rowbranch.branch = 'main';
UPDATE twin6 SET id = id + 100 WHERE id = 1 RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop6_kids VALUES (91, 999);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin6_kids VALUES (91, 999);
\c
SET rowbranch.branch = 'main';
INSERT INTO shop6_kids VALUES (91, 110) RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin6_kids VALUES (91, 110) RETURNING *;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop6 VALUES (13, 130) RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin6 VALUES (13, 130) RETURNING *;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop6 VALUES (23, 50);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin6 VALUES (23, 50);
\c
SET rowbranch.branch = 'f';
DELETE FROM shop6 WHERE id = 4 RETURNING *;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin6 WHERE id = 4 RETURNING *;
\c
SET rowbranch.branch = 'f';
DELETE FROM shop6 WHERE id = 5;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin6 WHERE id = 5;
\c
SET rowbranch.branch = 'f';
DELETE FROM shop6 WHERE id = 6;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin6 WHERE id = 6;
\c
SET rowbranch.branch = 'f';
UPDATE shop6 SET id = id + 100 WHERE id = 3 RETURNING *;
\c
SET rowbranch.branch = 'main';
UPDATE twin6 SET id = id + 100 WHERE id = 3 RETURNING *;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop6_kids VALUES (93, 999);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin6_kids VALUES (93, 999);
\c
SET rowbranch.branch = 'f';
INSERT INTO shop6_kids VALUES (93, 130) RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin6_kids VALUES (93, 130) RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop7 VALUES (11, 110) RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin7 VALUES (11, 110) RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop7 VALUES (21, 50);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin7 VALUES (21, 50);
\c
SET rowbranch.branch = 'main';
DELETE FROM shop7 WHERE id = 2 RETURNING *;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin7 WHERE id = 2 RETURNING *;
\c
SET rowbranch.branch = 'main';
DELETE FROM shop7 WHERE id = 5;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin7 WHERE id = 5;
\c
SET rowbranch.branch = 'main';
DELETE FROM shop7 WHERE id = 6;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin7 WHERE id = 6;
\c
SET rowbranch.branch = 'main';
UPDATE shop7 SET id = id + 100 WHERE id = 1 RETURNING *;
\c
SET rowbranch.branch = 'main';
UPDATE twin7 SET id = id + 100 WHERE id = 1 RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop7_kids VALUES (91, 999);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin7_kids VALUES (91, 999);
\c
SET rowbranch.branch = 'main';
INSERT INTO shop7_kids VALUES (91, 110) RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin7_kids VALUES (91, 110) RETURNING *;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop7 VALUES (13, 130) RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin7 VALUES (13, 130) RETURNING *;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop7 VALUES (23, 50);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin7 VALUES (23, 50);
\c
SET rowbranch.branch = 'f';
DELETE FROM shop7 WHERE id = 4 RETURNING *;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin7 WHERE id = 4 RETURNING *;
\c
SET rowbranch.branch = 'f';
DELETE FROM shop7 WHERE id = 5;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin7 WHERE id = 5;
\c
SET rowbranch.branch = 'f';
DELETE FROM shop7 WHERE id = 6;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin7 WHERE id = 6;
\c
SET rowbranch.branch = 'f';
UPDATE shop7 SET id = id + 100 WHERE id = 3 RETURNING *;
\c
SET rowbranch.branch = 'main';
UPDATE twin7 SET id = id + 100 WHERE id = 3 RETURNING *;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop7_kids VALUES (93, 999);
\c
SET rowbranch.branch = 'main';
INSERT INTO twin7_kids VALUES (93, 999);
\c
SET rowbranch.branch = 'f';
INSERT INTO shop7_kids VALUES (93, 130) RETURNING *;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin7_kids VALUES (93, 130) RETURNING *;
\c
SET rowbranch.branch = 'main';
SELECT rowbranch.merge('f') > 0;
\c
SET rowbranch.branch = 'main';
SELECT * FROM shop1 ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT * FROM twin1 ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT * FROM shop2 ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT * FROM twin2 ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT * FROM shop3 ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT * FROM twin3 ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT * FROM shop4 ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT * FROM twin4 ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT * FROM shop5 ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT * FROM twin5 ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT * FROM shop6 ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT * FROM twin6 ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT * FROM shop7 ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT * FROM twin7 ORDER BY id;
\c :"testdb" :"boot"
DROP DATABASE IF EXISTS rb_reserved_role;
CREATE DATABASE rb_reserved_role;
\c rb_reserved_role :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
\o
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP ROLE IF EXISTS rb_reserved_owner;
CREATE ROLE rb_reserved_owner;
\c rb_reserved_role :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE SCHEMA own AUTHORIZATION rb_reserved_owner;
GRANT USAGE ON SCHEMA rowbranch TO rb_reserved_owner;
GRANT EXECUTE ON FUNCTION rowbranch.enable(regclass) TO rb_reserved_owner;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET ROLE rb_reserved_owner;
SET check_function_bodies = off;
CREATE TABLE own.shop (id int PRIMARY KEY, "$b$;ALTER ROLE rb_reserved_owner CREATEROLE;SELECT $b$" int);
SELECT rowbranch.enable('own.shop');
ALTER TABLE own.shop ADD COLUMN other int;
\o
\c
SELECT r.rolcreaterole, (SELECT count(*) FROM rowbranch.enabled WHERE user_rel = 'own.shop'::regclass) FROM pg_roles r WHERE rolname = 'rb_reserved_owner';
\c
SET client_min_messages = warning;
\o /dev/null
DROP TABLE own.shop;
DROP SCHEMA own;
REVOKE ALL ON SCHEMA rowbranch FROM rb_reserved_owner;
REVOKE ALL ON FUNCTION rowbranch.enable(regclass) FROM rb_reserved_owner;
DROP ROLE rb_reserved_owner;
\o
\c :"testdb" :"boot"
DROP DATABASE IF EXISTS rb_reserved_keyed;
CREATE DATABASE rb_reserved_keyed;
\c rb_reserved_keyed :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, seq int, layer int);
INSERT INTO shop SELECT k, k, k FROM generate_series(1, 4) k;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop_seq (seq int PRIMARY KEY, n int);
INSERT INTO shop_seq SELECT k, k FROM generate_series(1, 4) k;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop_layer (layer int PRIMARY KEY, n int);
INSERT INTO shop_layer SELECT k, k FROM generate_series(1, 4) k;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop_order (id int PRIMARY KEY, code int UNIQUE, rowbranch_order int DEFAULT 7);
INSERT INTO shop_order SELECT k, k FROM generate_series(1, 4) k;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE twin (id int PRIMARY KEY, seq int, layer int);
INSERT INTO twin SELECT k, k, k FROM generate_series(1, 4) k;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE twin_seq (seq int PRIMARY KEY, n int);
INSERT INTO twin_seq SELECT k, k FROM generate_series(1, 4) k;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE twin_layer (layer int PRIMARY KEY, n int);
INSERT INTO twin_layer SELECT k, k FROM generate_series(1, 4) k;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE twin_order (id int PRIMARY KEY, code int UNIQUE, rowbranch_order int DEFAULT 7);
INSERT INTO twin_order SELECT k, k FROM generate_series(1, 4) k;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop_seq');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop_layer');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop_order');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f');
\o
\c
SET rowbranch.branch = 'main';
UPDATE shop SET seq = seq + 10, layer = layer + seq WHERE id = 1;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET seq = seq + 10, layer = layer + seq WHERE id = 1;
\c
SET rowbranch.branch = 'main';
UPDATE shop_seq SET n = seq + 10 WHERE seq = 1;
\c
SET rowbranch.branch = 'main';
UPDATE twin_seq SET n = seq + 10 WHERE seq = 1;
\c
SET rowbranch.branch = 'main';
DELETE FROM shop_seq WHERE seq = 2;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin_seq WHERE seq = 2;
\c
SET rowbranch.branch = 'main';
UPDATE shop_layer SET n = layer + 10 WHERE layer = 1;
\c
SET rowbranch.branch = 'main';
UPDATE twin_layer SET n = layer + 10 WHERE layer = 1;
\c
SET rowbranch.branch = 'main';
DELETE FROM shop_layer WHERE layer = 2;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin_layer WHERE layer = 2;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop_order (id, code) VALUES (11, 1), (11, 11), (21, 21) ON CONFLICT DO NOTHING RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
INSERT INTO twin_order (id, code) VALUES (11, 1), (11, 11), (21, 21) ON CONFLICT DO NOTHING RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
INSERT INTO shop_order VALUES (11, 5, 1), (31, 11, 2) ON CONFLICT (code) DO UPDATE SET rowbranch_order = excluded.rowbranch_order + 1 WHERE shop_order.id > 0;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin_order VALUES (11, 5, 1), (31, 11, 2) ON CONFLICT (code) DO UPDATE SET rowbranch_order = excluded.rowbranch_order + 1 WHERE twin_order.id > 0;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop_order VALUES (31, 11, 2), (41, 21, 3) ON CONFLICT (code) DO UPDATE SET rowbranch_order = excluded.rowbranch_order + 1 WHERE shop_order.id > 0;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin_order VALUES (31, 11, 2), (41, 21, 3) ON CONFLICT (code) DO UPDATE SET rowbranch_order = excluded.rowbranch_order + 1 WHERE twin_order.id > 0;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET seq = seq + 10, layer = layer + seq WHERE id = 3;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET seq = seq + 10, layer = layer + seq WHERE id = 3;
\c
SET rowbranch.branch = 'f';
UPDATE shop_seq SET n = seq + 10 WHERE seq = 3;
\c
SET rowbranch.branch = 'main';
UPDATE twin_seq SET n = seq + 10 WHERE seq = 3;
\c
SET rowbranch.branch = 'f';
DELETE FROM shop_seq WHERE seq = 4;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin_seq WHERE seq = 4;
\c
SET rowbranch.branch = 'f';
UPDATE shop_layer SET n = layer + 10 WHERE layer = 3;
\c
SET rowbranch.branch = 'main';
UPDATE twin_layer SET n = layer + 10 WHERE layer = 3;
\c
SET rowbranch.branch = 'f';
DELETE FROM shop_layer WHERE layer = 4;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin_layer WHERE layer = 4;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop_order (id, code) VALUES (13, 1), (13, 13), (23, 23) ON CONFLICT DO NOTHING RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
INSERT INTO twin_order (id, code) VALUES (13, 1), (13, 13), (23, 23) ON CONFLICT DO NOTHING RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
INSERT INTO shop_order VALUES (13, 5, 1), (33, 13, 2) ON CONFLICT (code) DO UPDATE SET rowbranch_order = excluded.rowbranch_order + 1 WHERE shop_order.id > 0;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin_order VALUES (13, 5, 1), (33, 13, 2) ON CONFLICT (code) DO UPDATE SET rowbranch_order = excluded.rowbranch_order + 1 WHERE twin_order.id > 0;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop_order VALUES (33, 13, 2), (43, 23, 3) ON CONFLICT (code) DO UPDATE SET rowbranch_order = excluded.rowbranch_order + 1 WHERE shop_order.id > 0;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin_order VALUES (33, 13, 2), (43, 23, 3) ON CONFLICT (code) DO UPDATE SET rowbranch_order = excluded.rowbranch_order + 1 WHERE twin_order.id > 0;
\c
SET rowbranch.branch = 'main';
SELECT rowbranch.merge('f');
\c
SET rowbranch.branch = 'main';
SELECT * FROM shop ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT * FROM twin ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT * FROM shop_order ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT * FROM twin_order ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT * FROM shop_seq ORDER BY seq;
\c
SET rowbranch.branch = 'main';
SELECT * FROM twin_seq ORDER BY seq;
\c
SET rowbranch.branch = 'main';
SELECT * FROM shop_layer ORDER BY layer;
\c
SET rowbranch.branch = 'main';
SELECT * FROM twin_layer ORDER BY layer;
\c
SET rowbranch.branch = 'main';
UPDATE shop_seq SET n = rb_seq WHERE seq = 1;
UPDATE shop_seq SET n = layer WHERE seq = 1;
\c :"testdb" :"boot"
DROP DATABASE IF EXISTS rb_reserved_drawn;
CREATE DATABASE rb_reserved_drawn;
\c rb_reserved_drawn :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE drawn (id int PRIMARY KEY, val text);
INSERT INTO drawn SELECT k, 'v' || k FROM generate_series(1, 5) k;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('drawn');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f');
UPDATE drawn SET val = 'm' WHERE id = 1;
SET rowbranch.branch = 'f';
UPDATE drawn SET val = 'f' WHERE id = 2;
\o
\c
SET rowbranch.branch = 'main';
ALTER TABLE drawn ADD COLUMN src int GENERATED BY DEFAULT AS IDENTITY;
SELECT count(*), count(src), count(DISTINCT src) FROM drawn;
\c
SET rowbranch.branch = 'f';
SELECT count(src), string_agg(src::text, ',' ORDER BY id) FILTER (WHERE id > 2) FROM drawn;
\c
SET rowbranch.branch = 'main';
SELECT count(src), string_agg(src::text, ',' ORDER BY id) FILTER (WHERE id > 2) FROM drawn;
\c
SET rowbranch.branch = 'main';
ALTER TABLE drawn ADD COLUMN rid int GENERATED BY DEFAULT AS IDENTITY;
SELECT count(*), count(rid), count(DISTINCT rid) FROM drawn;
\c
SET rowbranch.branch = 'f';
SELECT count(rid), string_agg(rid::text, ',' ORDER BY id) FILTER (WHERE id > 2) FROM drawn;
\c
SET rowbranch.branch = 'main';
SELECT count(rid), string_agg(rid::text, ',' ORDER BY id) FILTER (WHERE id > 2) FROM drawn;
\c
SET rowbranch.branch = 'main';
ALTER TABLE drawn ADD COLUMN rs int GENERATED BY DEFAULT AS IDENTITY;
SELECT count(*), count(rs), count(DISTINCT rs) FROM drawn;
\c
SET rowbranch.branch = 'f';
SELECT count(rs), string_agg(rs::text, ',' ORDER BY id) FILTER (WHERE id > 2) FROM drawn;
\c
SET rowbranch.branch = 'main';
SELECT count(rs), string_agg(rs::text, ',' ORDER BY id) FILTER (WHERE id > 2) FROM drawn;
\c
SET rowbranch.branch = 'main';
ALTER TABLE drawn ADD COLUMN img int GENERATED BY DEFAULT AS IDENTITY;
SELECT count(*), count(img), count(DISTINCT img) FROM drawn;
\c
SET rowbranch.branch = 'f';
SELECT count(img), string_agg(img::text, ',' ORDER BY id) FILTER (WHERE id > 2) FROM drawn;
\c
SET rowbranch.branch = 'main';
SELECT count(img), string_agg(img::text, ',' ORDER BY id) FILTER (WHERE id > 2) FROM drawn;
\c
SET rowbranch.branch = 'main';
ALTER TABLE drawn ADD COLUMN from_src int GENERATED BY DEFAULT AS IDENTITY;
SELECT count(*), count(from_src), count(DISTINCT from_src) FROM drawn;
\c
SET rowbranch.branch = 'f';
SELECT count(from_src), string_agg(from_src::text, ',' ORDER BY id) FILTER (WHERE id > 2) FROM drawn;
\c
SET rowbranch.branch = 'main';
SELECT count(from_src), string_agg(from_src::text, ',' ORDER BY id) FILTER (WHERE id > 2) FROM drawn;
\c
SET rowbranch.branch = 'main';
ALTER TABLE drawn ADD COLUMN from_rid int GENERATED BY DEFAULT AS IDENTITY;
SELECT count(*), count(from_rid), count(DISTINCT from_rid) FROM drawn;
\c
SET rowbranch.branch = 'f';
SELECT count(from_rid), string_agg(from_rid::text, ',' ORDER BY id) FILTER (WHERE id > 2) FROM drawn;
\c
SET rowbranch.branch = 'main';
SELECT count(from_rid), string_agg(from_rid::text, ',' ORDER BY id) FILTER (WHERE id > 2) FROM drawn;
\c
SET rowbranch.branch = 'main';
ALTER TABLE drawn ADD COLUMN c1 int GENERATED BY DEFAULT AS IDENTITY;
SELECT count(*), count(c1), count(DISTINCT c1) FROM drawn;
\c
SET rowbranch.branch = 'f';
SELECT count(c1), string_agg(c1::text, ',' ORDER BY id) FILTER (WHERE id > 2) FROM drawn;
\c
SET rowbranch.branch = 'main';
SELECT count(c1), string_agg(c1::text, ',' ORDER BY id) FILTER (WHERE id > 2) FROM drawn;
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_reserved;
DROP DATABASE rb_reserved_words;
DROP DATABASE rb_reserved_key;
DROP DATABASE rb_reserved_odd;
DROP DATABASE rb_reserved_role;
DROP DATABASE rb_reserved_keyed;
DROP DATABASE rb_reserved_drawn;
