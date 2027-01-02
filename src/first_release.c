#include "postgres.h"

#include "fmgr.h"

#include "rowbranch.h"

#define ANSWERED_FOR_0_1(name) \
PG_FUNCTION_INFO_V1(name); \
Datum \
name(PG_FUNCTION_ARGS) \
{ \
	rowbranch_refuse_a_database_of_0_1(); \
}

ANSWERED_FOR_0_1(rowbranch_as_writer)
ANSWERED_FOR_0_1(rowbranch_before)
ANSWERED_FOR_0_1(rowbranch_before_insert)
ANSWERED_FOR_0_1(rowbranch_begin)
ANSWERED_FOR_0_1(rowbranch_bound_at)
ANSWERED_FOR_0_1(rowbranch_bound_of)
ANSWERED_FOR_0_1(rowbranch_branch_id_within)
ANSWERED_FOR_0_1(rowbranch_cascade)
ANSWERED_FOR_0_1(rowbranch_chain_changed)
ANSWERED_FOR_0_1(rowbranch_chain_layers)
ANSWERED_FOR_0_1(rowbranch_chain_levels)
ANSWERED_FOR_0_1(rowbranch_check_definition)
ANSWERED_FOR_0_1(rowbranch_check_fired)
ANSWERED_FOR_0_1(rowbranch_check_key_types)
ANSWERED_FOR_0_1(rowbranch_check_latest)
ANSWERED_FOR_0_1(rowbranch_check_queued)
ANSWERED_FOR_0_1(rowbranch_check_read_versions)
ANSWERED_FOR_0_1(rowbranch_claim_key)
ANSWERED_FOR_0_1(rowbranch_collect)
ANSWERED_FOR_0_1(rowbranch_configuration_loaded)
ANSWERED_FOR_0_1(rowbranch_conflicts)
ANSWERED_FOR_0_1(rowbranch_copy_of_read)
ANSWERED_FOR_0_1(rowbranch_count_written)
ANSWERED_FOR_0_1(rowbranch_current_branch_id)
ANSWERED_FOR_0_1(rowbranch_defer_keys)
ANSWERED_FOR_0_1(rowbranch_defer_plain_keys)
ANSWERED_FOR_0_1(rowbranch_diff)
ANSWERED_FOR_0_1(rowbranch_differ)
ANSWERED_FOR_0_1(rowbranch_differ_support)
ANSWERED_FOR_0_1(rowbranch_draw)
ANSWERED_FOR_0_1(rowbranch_drop_branch)
ANSWERED_FOR_0_1(rowbranch_exclusion_recheck)
ANSWERED_FOR_0_1(rowbranch_exclusion_suspect)
ANSWERED_FOR_0_1(rowbranch_finish)
ANSWERED_FOR_0_1(rowbranch_fire_always)
ANSWERED_FOR_0_1(rowbranch_fire_queued)
ANSWERED_FOR_0_1(rowbranch_generate)
ANSWERED_FOR_0_1(rowbranch_hold_kept_row)
ANSWERED_FOR_0_1(rowbranch_hold_key)
ANSWERED_FOR_0_1(rowbranch_hold_removed_row)
ANSWERED_FOR_0_1(rowbranch_hold_row)
ANSWERED_FOR_0_1(rowbranch_index_terms)
ANSWERED_FOR_0_1(rowbranch_infix_resolves)
ANSWERED_FOR_0_1(rowbranch_is_key_shown)
ANSWERED_FOR_0_1(rowbranch_is_truncated)
ANSWERED_FOR_0_1(rowbranch_keeps_snapshot)
ANSWERED_FOR_0_1(rowbranch_key_hash)
ANSWERED_FOR_0_1(rowbranch_key_moved)
ANSWERED_FOR_0_1(rowbranch_keyed_row)
ANSWERED_FOR_0_1(rowbranch_layer_at)
ANSWERED_FOR_0_1(rowbranch_least_seq)
ANSWERED_FOR_0_1(rowbranch_level_of)
ANSWERED_FOR_0_1(rowbranch_lock_row)
ANSWERED_FOR_0_1(rowbranch_merge)
ANSWERED_FOR_0_1(rowbranch_met_once)
ANSWERED_FOR_0_1(rowbranch_name_constraints)
ANSWERED_FOR_0_1(rowbranch_next_identity)
ANSWERED_FOR_0_1(rowbranch_note_write)
ANSWERED_FOR_0_1(rowbranch_operator_named)
ANSWERED_FOR_0_1(rowbranch_operator_named_support)
ANSWERED_FOR_0_1(rowbranch_operator_sql)
ANSWERED_FOR_0_1(rowbranch_passing_as)
ANSWERED_FOR_0_1(rowbranch_pending)
ANSWERED_FOR_0_1(rowbranch_pending_changes)
ANSWERED_FOR_0_1(rowbranch_pending_summary)
ANSWERED_FOR_0_1(rowbranch_place_sequence)
ANSWERED_FOR_0_1(rowbranch_postpone_check)
ANSWERED_FOR_0_1(rowbranch_read_version)
ANSWERED_FOR_0_1(rowbranch_referenced_keys)
ANSWERED_FOR_0_1(rowbranch_reserved_columns)
ANSWERED_FOR_0_1(rowbranch_row_allowed)
ANSWERED_FOR_0_1(rowbranch_row_checked)
ANSWERED_FOR_0_1(rowbranch_run_code_as)
ANSWERED_FOR_0_1(rowbranch_same)
ANSWERED_FOR_0_1(rowbranch_same_any)
ANSWERED_FOR_0_1(rowbranch_same_any_support)
ANSWERED_FOR_0_1(rowbranch_same_support)
ANSWERED_FOR_0_1(rowbranch_seen_by_statement)
ANSWERED_FOR_0_1(rowbranch_serial_sequence)
ANSWERED_FOR_0_1(rowbranch_shown)
ANSWERED_FOR_0_1(rowbranch_stand_in)
ANSWERED_FOR_0_1(rowbranch_storage_rows)
ANSWERED_FOR_0_1(rowbranch_swap_row_types)
ANSWERED_FOR_0_1(rowbranch_unique_contended)
ANSWERED_FOR_0_1(rowbranch_unique_wait)
ANSWERED_FOR_0_1(rowbranch_vacate_key)
ANSWERED_FOR_0_1(rowbranch_value_text)
ANSWERED_FOR_0_1(rowbranch_view_conflict)
ANSWERED_FOR_0_1(rowbranch_write_statement)
ANSWERED_FOR_0_1(rowbranch_writing_role)

void
rowbranch_refuse_a_database_of_0_1(void)
{
	ereport(ERROR,
			(errcode(ERRCODE_OBJECT_NOT_IN_PREREQUISITE_STATE),
			 errmsg("this database uses pg_rowbranch 0.1 and the server has the library of 0.2, which cannot read its branches"),
			 errhint("Install 0.1.2 again and restart the server. Then merge what is to be kept, drop every branch, call rowbranch.disable() for every enabled table and run DROP EXTENSION, before 0.2 is installed. With CASCADE it drops the enabled tables.")));
}
