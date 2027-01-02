#!/bin/bash
set -euo pipefail
mutation=${MUTATION:-none}
source_tree=${SOURCE_TREE:-$(cd "$(dirname "$0")/.." && pwd)}
build_tree=${BUILD_TREE:-/tmp/rowbranch-build}
[ -n "${MUTATE_ONLY:-}" ] || [ -n "${DESTDIR+is_set}" ] || { echo "DESTDIR says where to install the build: a directory, or nothing for the server of pg_config itself. nothing was built" >&2; exit 2; }
rm -rf "$build_tree"
cp -r "$source_tree" "$build_tree"
find "$build_tree" -name '*.o' -delete -o -name '*.so' -delete -o -name '*.bc' -delete
cd "$build_tree"
in_function() {
  FUNCTION=$1 OLD=$2 NEW=$3 perl -0pi -e 's{(^CREATE FUNCTION rowbranch\.\Q$ENV{FUNCTION}\E\(.*?\n\$\$;)}{my $body = $1; my $places = $body =~ s/\Q$ENV{OLD}\E/$ENV{NEW}/g; print STDOUT $places + 0, "\n"; $body}mse' pg_rowbranch--0.2.sql
}

mutate() {
case "$mutation" in
  none) ;;
  ignore_pins_being_taken)
    sed -i 's/if (rowbranch_is_a_pin_reserved())/if (false)/' src/pins.c
    grep -c 'if (false)' src/pins.c ;;
  ignore_own_pin)
    sed -i 's/if (is_own_record \&\& !rowbranch_this_transaction_pinned_after(trailing_died_seq))/if (is_own_record)/' src/history.c
    grep -c 'if (is_own_record)' src/history.c ;;
  enable_takes_a_partition)
    sed -i 's/^    IF (SELECT relispartition FROM pg_class WHERE oid = tbl) THEN$/    IF false THEN/' pg_rowbranch--0.2.sql
    grep -c '^    IF false THEN$' pg_rowbranch--0.2.sql ;;
  enable_takes_a_table_with_children)
    sed -i 's/^    IF EXISTS (SELECT 1 FROM pg_inherits WHERE inhparent = tbl) THEN$/    IF false THEN/' pg_rowbranch--0.2.sql
    grep -c '^    IF false THEN$' pg_rowbranch--0.2.sql ;;
  enable_takes_a_deferrable_key)
    sed -i 's/^    IF EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = tbl AND contype = .p. AND condeferrable) THEN$/    IF false THEN/' pg_rowbranch--0.2.sql
    grep -c '^    IF false THEN$' pg_rowbranch--0.2.sql ;;
  marks_a_statement_can_write)
    OLD='strncmp(reference->eref->aliasname, mark, strlen(mark)) == 0;' NEW='strncmp(reference->eref->aliasname, mark, strlen(reference->eref->aliasname)) == 0;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  system_columns_at_the_top_level_only)
    sed -i 's/^\t\tfound = query_tree_walker((Query \*) node, system_column_walker, search, 0);$/\t\tfound = false;/' src/routing.c
    grep -c 'found = false;' src/routing.c ;;
  sample_every_row_of_a_branch)
    OLD='	if (reference->tablesample != NULL)' NEW='	if ((reference->tablesample = NULL) != NULL)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  route_foreign_key_checks)
    sed -i '/^route_planner(/,/^}$/s/^\tif (is_on_branch() \&\& (!InNoForceRLSOperation() || rowbranch_relay_is_under_way()))$/\tif (is_on_branch() \&\& true)/' src/routing.c
    grep -c 'if (is_on_branch() && true)' src/routing.c ;;
  delete_returns_a_new_row)
    sed -i 's/^\t\t\treturn_null_for(write, VAR_RETURNING_NEW, false);$/\t\t\t(void) write;/' src/routing.c
    grep -c '(void) write;' src/routing.c ;;
  insert_returns_an_old_row)
    sed -i 's/^\t\treturn_null_for(write, VAR_RETURNING_OLD, stated != NULL \&\& stated->action == ONCONFLICT_UPDATE);$/\t\t(void) write;/' src/routing.c
    grep -c '(void) write;' src/routing.c ;;
  included_columns_in_the_key_of_enable)
    sed -i '/^CREATE FUNCTION rowbranch.enable/,/^\$\$;/s/ AND k.position <= i.indnkeyatts;/;/' pg_rowbranch--0.2.sql
    echo $((5 - $(grep -c 'AND k.position <= i.indnkeyatts;' pg_rowbranch--0.2.sql))) ;;
  included_columns_in_the_key_of_the_read)
    in_function key_list ' AND k.position <= i.indnkeyatts' '' ;;
  included_columns_in_the_key_of_the_claim)
    sed -i '/^CREATE FUNCTION rowbranch.claim_of_reached_rows_sql/,/^\$\$;/s/ AND k.position <= i.indnkeyatts;/;/' pg_rowbranch--0.2.sql
    echo $((5 - $(grep -c 'AND k.position <= i.indnkeyatts;' pg_rowbranch--0.2.sql))) ;;
  included_columns_in_the_key_of_the_write)
    sed -i '/^CREATE FUNCTION rowbranch.layer_write_sql/,/^\$\$;/s/ AND k.position <= i.indnkeyatts;/;/' pg_rowbranch--0.2.sql
    echo $((5 - $(grep -c 'AND k.position <= i.indnkeyatts;' pg_rowbranch--0.2.sql))) ;;
  included_columns_in_the_key_of_the_claim_of_given_keys)
    sed -i '/^CREATE FUNCTION rowbranch.claim_of_given_rows_sql/,/^\$\$;/s/ AND k.position <= i.indnkeyatts;/;/' pg_rowbranch--0.2.sql
    echo $((5 - $(grep -c 'AND k.position <= i.indnkeyatts;' pg_rowbranch--0.2.sql))) ;;
  stored_columns_plain_beside)
    sed -i "s/WHEN 's' THEN format(' GENERATED ALWAYS AS (NULL::%s) STORED', format_type(a.atttypid, a.atttypmod))\$/WHEN 's' THEN ''/" pg_rowbranch--0.2.sql
    grep -c "WHEN 's' THEN ''\$" pg_rowbranch--0.2.sql ;;
  generation_expression_written_as_text)
    sed -i "s/^                                                WHEN 's' THEN format(' GENERATED ALWAYS AS (NULL::%s) STORED', format_type(a.atttypid, a.atttypmod))\$/                                                WHEN 's' THEN format(' GENERATED ALWAYS AS (%s) STORED', (SELECT pg_get_expr(d.adbin, d.adrelid) FROM pg_attrdef d WHERE d.adrelid = a.attrelid AND d.adnum = a.attnum))/" pg_rowbranch--0.2.sql
    grep -c "WHEN 's' THEN format(' GENERATED ALWAYS AS (%s) STORED', (SELECT pg_get_expr(d.adbin, d.adrelid) FROM pg_attrdef d WHERE d.adrelid = a.attrelid AND d.adnum = a.attnum))\$" pg_rowbranch--0.2.sql ;;
  virtual_expressions_left_as_placeholders)
    sed -i "s/ AND attgenerated <> '' ORDER BY attnum);\$/ AND attgenerated = 's' ORDER BY attnum);/" pg_rowbranch--0.2.sql
    grep -c " AND attgenerated = 's' ORDER BY attnum);\$" pg_rowbranch--0.2.sql ;;
  generation_expression_not_copied_to_the_layer)
    sed -i "s/^    PERFORM rowbranch.copy_generation_expression(tbl, placeholder_attnum, format('rowbranch_storage.%I', layer_name)::regclass, 2)\$/    PERFORM 1/" pg_rowbranch--0.2.sql
    grep -c '^    PERFORM 1$' pg_rowbranch--0.2.sql ;;
  column_numbers_of_a_copied_expression_not_moved)
    sed -i 's/^\t\tplaces->attnums\[place\] = place + 1 + fixed;$/\t\tplaces->attnums[place] = place + 1;/' src/storage.c
    grep -c 'places->attnums\[place\] = place + 1;$' src/storage.c ;;
  last_relation_made_under_its_own_name)
    sed -i -e "s/^    last_made_as constant text := 'lhist_' || tbl::oid || '_making';\$/    last_made_as constant text := 'lhist_' || tbl::oid;/" -e "/^    EXECUTE format('ALTER TABLE rowbranch_storage.%I RENAME TO %I', last_made_as, layer_history_name);\$/d" pg_rowbranch--0.2.sql
    echo $(($(grep -c "^    last_made_as constant text := 'lhist_' || tbl::oid;\$" pg_rowbranch--0.2.sql) - $(grep -c "RENAME TO %I', last_made_as, layer_history_name" pg_rowbranch--0.2.sql))) ;;
  dropped_places_of_the_table_copied)
    sed -i 's/^\t\t\trecord->tts_isnull\[FIXED_COLUMNS + column\] = true;$/\t\t\t(void) column;/' src/history.c
    grep -c '(void) column;' src/history.c ;;
  virtual_columns_plain_beside)
    sed -i "s/WHEN 'v' THEN format(' GENERATED ALWAYS AS (NULL::%s) VIRTUAL', format_type(a.atttypid, a.atttypmod))\$/WHEN 'v' THEN ''/" pg_rowbranch--0.2.sql
    grep -c "WHEN 'v' THEN ''\$" pg_rowbranch--0.2.sql ;;
  type_modifier_left_out_beside)
    sed -i "s/ELSE format('%I %s', a.attname, format_type(a.atttypid, a.atttypmod))\$/ELSE format('%I %s', a.attname, format_type(a.atttypid, NULL))/" pg_rowbranch--0.2.sql
    grep -c "ELSE format('%I %s', a.attname, format_type(a.atttypid, NULL))\$" pg_rowbranch--0.2.sql ;;
  collation_left_out_beside)
    sed -i "s/^                         || CASE WHEN a.attcollation <> 0 THEN ' COLLATE ' || a.attcollation::regcollation ELSE '' END\$/                         || ''/" pg_rowbranch--0.2.sql
    grep -c "^                         || ''\$" pg_rowbranch--0.2.sql ;;
  not_null_left_out_beside)
    sed -i "s/^                         || CASE WHEN a.attnotnull THEN ' NOT NULL' ELSE '' END\$/                         || ''/" pg_rowbranch--0.2.sql
    grep -c "^                         || ''\$" pg_rowbranch--0.2.sql ;;
  dropped_places_left_out_beside)
    sed -i '/^CREATE FUNCTION rowbranch.columns_like(/,/^\$\$;/s/^     WHERE a.attrelid = tbl AND a.attnum > 0$/     WHERE a.attrelid = tbl AND a.attnum > 0 AND NOT a.attisdropped/' pg_rowbranch--0.2.sql
    echo $((1 - $(grep -c '^     WHERE a.attrelid = tbl AND a.attnum > 0$' pg_rowbranch--0.2.sql))) ;;
  dropped_places_kept_as_columns)
    sed -i "s/^        EXECUTE format('ALTER TABLE %s DROP COLUMN %I', placeholder.beside, placeholder.attname);\$/        NULL;/" pg_rowbranch--0.2.sql
    grep -c '^        NULL;$' pg_rowbranch--0.2.sql ;;
  dropped_places_left_out_of_the_read)
    sed -i '/^      INTO table_columns, history_columns, layer_columns, under_columns, under_history_columns$/,/^     WHERE attrelid = tbl AND attnum > 0;$/s/^     WHERE attrelid = tbl AND attnum > 0;$/     WHERE attrelid = tbl AND attnum > 0 AND NOT attisdropped;/' pg_rowbranch--0.2.sql
    grep -c '^     WHERE attrelid = tbl AND attnum > 0 AND NOT attisdropped;$' pg_rowbranch--0.2.sql ;;
  leave_relations_of_a_dropped_table)
    OLD='	recordDependencyOn(&beside, &table, getExtensionOfObject(RelationRelationId, table.objectId) == get_extension_oid("pg_rowbranch", false) ?
					   DEPENDENCY_INTERNAL : DEPENDENCY_AUTO);
' NEW='	(void) table;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  take_a_free_slot_before_the_own)
    sed -i 's/^\t\tif (shared_state->slots\[slot\].database == MyDatabaseId)$/\t\tif (shared_state->slots[slot].database == InvalidOid) break; else if (shared_state->slots[slot].database == MyDatabaseId)/' src/pins.c
    grep -c 'database == InvalidOid) break; else if' src/pins.c ;;
  copy_into_a_column_of_another_type)
    sed -i 's/^\t\tif (TupleDescAttr(history_columns, column + FIXED_COLUMNS)->atttypid != TupleDescAttr(source_columns, column)->atttypid)$/\t\tif (false)/' src/history.c
    grep -c 'if (false)' src/history.c ;;
  keep_slots_of_dropped_databases)
    sed -i 's/^\t\tfree_slots_of_dropped_databases();$/\t\t(void) 0;/' src/pins.c
    grep -c '(void) 0;' src/pins.c ;;
  forget_stored_pins)
    sed -i 's/if (pg_atomic_read_u32(&pins->newest_pin_seq_loaded) == 0)/if (false)/' src/pins.c
    grep -c 'if (false)' src/pins.c ;;
  inline_sql_functions)
    sed -i 's/return may_read_a_table;/return false \&\& may_read_a_table;/' src/routing.c
    grep -c 'return false && may_read_a_table;' src/routing.c ;;
  sql_functions_of_one_value_kept_whole)
    OLD='SQLlanguageId &&
		((Form_pg_proc) GETSTRUCT(function_tuple))->proretset;' NEW='SQLlanguageId;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  rules_run_by_a_copy)
    OLD='	refuse_rules(table, CMD_INSERT, "COPY FROM");
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  rules_run_by_a_truncate)
    OLD='	refuse_rules(table, CMD_DELETE, "TRUNCATE");
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  disabled_rules_refused)
    OLD=' && rule->enabled != RULE_DISABLED &&' NEW=' &&' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  rules_of_the_other_replication_role_refused)
    OLD=' && rule->enabled != enabled_elsewhere' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  rules_of_an_origin_refused_to_a_replica)
    OLD='SessionReplicationRole == SESSION_REPLICATION_ROLE_REPLICA ? RULE_FIRES_ON_ORIGIN : RULE_FIRES_ON_REPLICA' NEW='RULE_FIRES_ON_REPLICA' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  keep_plans_across_branches)
    sed -i '/^branch_changed(/,/^}$/s/^\t\tResetPlanCache();$/\t\t(void) new_value;/' src/routing.c
    grep -c '(void) new_value;' src/routing.c ;;
  keep_plans_of_an_undone_branch)
    sed -i '/^forget_an_undone_branch(/,/^}$/s/^\tResetPlanCache();$/\t(void) 0;/' src/routing.c
    grep -c '(void) 0;' src/routing.c ;;
  texts_under_the_snapshot_of_the_statement)
    sed -i 's/^\tif (!IsInParallelMode())$/\tif (false)/' src/routing.c
    grep -c 'if (false)' src/routing.c ;;
  statements_of_another_pin)
    sed -i 's/^\t\t\tif (planned_pin != shown_pin \&\& !IsParallelWorker() \&\& !snapshot_shows_pin(query_desc->snapshot, planned_pin))$/\t\t\tif (false)/' src/routing.c
    grep -c 'if (false)' src/routing.c ;;
  texts_from_before_a_wait)
    sed -i 's/^\t\tif (generation_before == cached_reads_generation || is_pin_of_the_branch_now(built_for_pin))$/\t\tif (true)/' src/routing.c
    grep -c 'if (true)' src/routing.c ;;
  merge_beside_writers)
    in_function take_from_branch '    EXECUTE format('"'"'LOCK TABLE rowbranch.branch_%s IN SHARE ROW EXCLUSIVE MODE'"'"', merged.layer);' '    NULL;' ;;
  drop_beside_writers)
    sed -i "/^CREATE FUNCTION rowbranch.drop_branch_body(/,/^\\\$\\\$;/s/^    PERFORM rowbranch.drop_view_of_a_branch(dropped.layer);\$/    NULL;/" pg_rowbranch--0.2.sql
    grep -c '^    NULL;$' pg_rowbranch--0.2.sql ;;
  merge_holds_back_every_branch)
    in_function take_from_branch '    EXECUTE format('"'"'LOCK TABLE rowbranch.branch_%s IN SHARE ROW EXCLUSIVE MODE'"'"', merged.layer);' '    EXECUTE (SELECT string_agg(format('"'"'LOCK TABLE %s IN SHARE ROW EXCLUSIVE MODE'"'"', e.layer), '"'"'; '"'"' ORDER BY e.relid) FROM rowbranch.enabled e);' ;;
  writes_without_the_lock_of_the_branch)
    sed -i 's/^\tbranch_lock = lock_branch_for_write(lock_mode);$/\tbranch_lock = InvalidOid;/' src/routing.c
    grep -c '^	branch_lock = InvalidOid;$' src/routing.c ;;
  update_of_a_key_planned_with_the_lock_of_a_write)
    OLD='branch_lock = lock_branch_for_write(lock_mode);' NEW='branch_lock = lock_branch_for_write(RowExclusiveLock);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  kept_plan_of_an_update_of_a_key_with_the_lock_of_a_write)
    OLD='branch_lock_holder_of(branch_lock, lock_mode)' NEW='branch_lock_holder_of(branch_lock, RowExclusiveLock)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  every_write_with_the_lock_of_an_update_of_a_key)
    sed -i 's/^\tlock_mode = moves_keys ? ShareRowExclusiveLock : RowExclusiveLock;$/\tlock_mode = ShareRowExclusiveLock;/' src/routing.c
    grep -c '^	lock_mode = ShareRowExclusiveLock;$' src/routing.c ;;
  lock_of_the_branch_before_it_was_made_again)
    sed -i 's/^\t\tif (lock_relation_of_the_branch_now() == lock_oid)$/\t\tif (lock_oid != InvalidOid)/' src/routing.c
    grep -c '^		if (lock_oid != InvalidOid)$' src/routing.c ;;
  writes_on_a_branch_whose_lock_is_gone)
    sed -i 's/^\tif (!OidIsValid(lock_oid))$/\tif (false)/' src/routing.c
    grep -c '^	if (false)$' src/routing.c ;;
  locks_of_branches_left_unbound)
    sed -i "s/^    PERFORM rowbranch.bind_to_table(format('rowbranch.branch_%s', layer_id)::regclass, 'rowbranch.branch_list'::regclass);\$/    NULL;/" pg_rowbranch--0.2.sql
    grep -c '^    NULL;$' pg_rowbranch--0.2.sql ;;
  kept_statements_open_to_every_role)
    sed -i 's/^REVOKE EXECUTE ON FUNCTION rowbranch.keep_rows(oid, text, text, boolean, boolean, boolean) FROM PUBLIC;$/SELECT 1;/' pg_rowbranch--0.2.sql
    grep -c '^SELECT 1;$' pg_rowbranch--0.2.sql ;;
  names_of_kept_rows_start_again_in_every_call)
    sed -i '0,/^\tuint64\t\tkept_before = kept_rows_named;$/s//\tuint64\t\tkept_before = kept_rows_named = 0;/' src/calls.c
    grep -c '^	uint64		kept_before = kept_rows_named = 0;$' src/calls.c ;;
  kept_rows_left_to_the_end_of_the_transaction)
    sed -i '0,/^\t\trowbranch_drop_rows_kept_after(kept_before);$/s//\t\t(void) kept_before;/' src/calls.c
    grep -c '^		(void) kept_before;$' src/calls.c ;;
  generated_columns_compared)
    sed -i "s/^       AND CASE kept WHEN 'compared' THEN a.attgenerated = ''\$/       AND CASE kept WHEN 'compared' THEN a.attgenerated <> 'v'/" pg_rowbranch--0.2.sql
    grep -c "^       AND CASE kept WHEN 'compared' THEN a.attgenerated <> 'v'$" pg_rowbranch--0.2.sql ;;
  deletes_of_layer_rows_recorded)
    sed -i "s/CREATE TRIGGER rowbranch_history AFTER INSERT OR UPDATE ON rowbranch_storage.%I/CREATE TRIGGER rowbranch_history AFTER INSERT OR UPDATE OR DELETE ON rowbranch_storage.%I/" pg_rowbranch--0.2.sql
    grep -c "CREATE TRIGGER rowbranch_history AFTER INSERT OR UPDATE OR DELETE ON rowbranch_storage.%I" pg_rowbranch--0.2.sql ;;
  upserts_without_the_claim)
    OLD='		claim = claim_of_given_rows(write, table, &met, layer_write, is_policed, context);
' NEW='		(void) claim_of_given_rows(write, table, &met, layer_write, is_policed, context);
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  statement_set_over_a_tombstone)
    sed -i 's/^\t\ttaken->expr = choose_by_tombstone(tombstone_flag_of(target_index, 0, VAR_RETURNING_DEFAULT), taken->expr, of_a_row);$/\t\ttaken->expr = of_a_row;/' src/routing.c
    grep -c 'taken->expr = of_a_row;' src/routing.c ;;
  statement_condition_over_a_tombstone)
    OLD='	act_on_the_row_found(folded, stated->onConflictWhere != NULL ? (Expr *) stated->onConflictWhere : (Expr *) makeBoolConst(true, false), met, layer_write);
' NEW='	folded->onConflictWhere = stated->onConflictWhere;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  old_row_absent_after_every_upsert)
    sed -i 's/^\t\tif (!context->only_of_a_tombstone)$/\t\tif (!context->only_of_a_tombstone || true)/' src/routing.c
    grep -c 'if (!context->only_of_a_tombstone || true)' src/routing.c ;;
  old_row_of_a_tombstone_returned)
    sed -i 's/^\t\treturn (Node \*) choose_by_tombstone(tombstone_flag_of(context->target_index, context->sublevels_up, context->side),$/\t\treturn (Node *) choose_by_tombstone((Var *) makeBoolConst(false, false),/' src/routing.c
    grep -c 'return (Node \*) choose_by_tombstone((Var \*) makeBoolConst(false, false),' src/routing.c ;;
  conflicts_of_any_target_routed)
    OLD='(write->onConflict != NULL && assigns_key(write->onConflict->onConflictSet, write->resultRelation, table))' NEW='false' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  small_layer_planned_at_its_size)
    sed -i '/^\tget_relation_info_hook = plan_small_relation_as_ten_pages;$/d' src/routing.c
    echo $((1 - $(grep -c 'get_relation_info_hook = plan_small_relation_as_ten_pages;' src/routing.c))) ;;
  given_rows_computed_again_for_the_write)
    sed -i 's/^\twrite->targetList = taken;$/\t(void) taken;/' src/routing.c
    grep -c '(void) taken;' src/routing.c ;;
  changed_columns_of_any_row_type)
    sed -i 's/^\tif (HeapTupleHeaderGetTypeId(row) != seen->row_type || HeapTupleHeaderGetTypMod(row) != seen->row_typmod)$/\tif (false)/' src/changes.c
    grep -c '^	if (false)$' src/changes.c ;;
  absent_base_rows_by_a_null_key)
    sed -i "s/^    base_is_absent text := '(rb_base.rb_there IS NULL)';\$/    base_is_absent text := '(' || rowbranch.key_list(tbl, 'rb_base.%I IS NULL', ' AND ') || ')';/" pg_rowbranch--0.2.sql
    grep -c "^    base_is_absent text := '(' || rowbranch.key_list" pg_rowbranch--0.2.sql ;;
  absent_parent_rows_by_a_null_key)
    sed -i "s/^    parent_is_absent text := '(' || rowbranch.key_list(tbl, 'rb_parent.%1\$I IS NOT DISTINCT FROM NULL', ' AND ') || ')';\$/    parent_is_absent text := '(' || rowbranch.key_list(tbl, 'rb_parent.%1\$I IS NULL', ' AND ') || ')';/" pg_rowbranch--0.2.sql
    grep -c "^    parent_is_absent text := '(' || rowbranch.key_list(tbl, 'rb_parent.%1\$I IS NULL'" pg_rowbranch--0.2.sql ;;
  merge_over_an_identity_it_does_not_write)
    sed -i 's/^    IF unwritable > 0 THEN$/    IF false THEN/' pg_rowbranch--0.2.sql
    grep -c '^    IF false THEN$' pg_rowbranch--0.2.sql ;;
  updates_of_a_table_nothing_can_update)
    sed -i 's/^    IF assignments IS NOT NULL THEN$/    IF true THEN/' pg_rowbranch--0.2.sql
    grep -c '^    IF true THEN$' pg_rowbranch--0.2.sql ;;
  the_same_change_beside_a_merge_is_a_conflict)
    in_function take_from_branch 'IF changed_differently > 0 THEN' 'IF true THEN' ;;
  merge_over_rows_a_trigger_kept_out)
    in_function take_from_branch 'EXIT WHEN written = due;' 'EXIT WHEN written = due OR due >= due_before;' ;;
  texts_made_as_the_caller)
    sed -i 's/^\tSetUserIdAndSecContext(rowbranch_owner_of_the_extension_schema(), caller_security_context | SECURITY_LOCAL_USERID_CHANGE);$/\tSetUserIdAndSecContext(caller, caller_security_context | SECURITY_LOCAL_USERID_CHANGE);/' src/routing.c
    grep -c '^	SetUserIdAndSecContext(caller, caller_security_context | SECURITY_LOCAL_USERID_CHANGE);$' src/routing.c ;;
  relations_of_a_text_checked_for_the_caller)
    sed -i 's/^\t\t\tpermission->checkAsUser = rowbranch_owner_of_relation(permission->relid);$/\t\t\tpermission->checkAsUser = InvalidOid;/' src/routing.c
    grep -c '^			permission->checkAsUser = InvalidOid;$' src/routing.c ;;
  table_arm_checked_for_the_caller)
    sed -i 's/^\t\t\tpermission->checkAsUser = rowbranch_owner_of_relation(permission->relid);$/\t\t\tpermission->checkAsUser = get_rel_namespace(permission->relid) == get_namespace_oid("rowbranch", false) ? rowbranch_owner_of_relation(permission->relid) : InvalidOid;/' src/routing.c
    grep -c 'get_namespace_oid("rowbranch", false) ? rowbranch_owner_of_relation(permission->relid) : InvalidOid;$' src/routing.c ;;
  reads_without_the_entry_of_the_statement)
    sed -i 's/^\tif (reference->perminfoindex != 0)$/\tif (false)/' src/routing.c
    grep -c '^	if (false)$' src/routing.c ;;
  branch_functions_open_to_every_role)
    sed -i 's/^REVOKE EXECUTE ON FUNCTION rowbranch.create_branch(text, text), .* FROM PUBLIC;$/SELECT 1;/' pg_rowbranch--0.2.sql
    grep -c '^SELECT 1;$' pg_rowbranch--0.2.sql ;;
  statements_as_a_role_open_to_every_role)
    sed -i 's/^REVOKE EXECUTE ON FUNCTION rowbranch.rows_as(oid, text, text, boolean, boolean, boolean, boolean, text) FROM PUBLIC;$/SELECT 1;/' pg_rowbranch--0.2.sql
    grep -c '^SELECT 1;$' pg_rowbranch--0.2.sql ;;
  unchecked_functions_open_to_every_role)
    sed -i 's/^REVOKE EXECUTE ON FUNCTION rowbranch.bind_to_table(regclass, regclass), .* FROM PUBLIC;$/SELECT 1;/' pg_rowbranch--0.2.sql
    grep -c '^SELECT 1;$' pg_rowbranch--0.2.sql ;;
  statements_of_a_call_run_as_the_owner)
    sed -i 's/^\t\tSetUserIdAndSecContext(own.role_to_run_as, security_context | SECURITY_LOCAL_USERID_CHANGE);$/\t\t(void) security_context;/' src/routing.c
    grep -c '(void) security_context;' src/routing.c ;;
  relations_of_a_call_checked_for_the_caller)
    sed -i 's/^\tif (is_own)$/\tif (is_own \&\& false)/' src/routing.c
    grep -c '^	if (is_own && false)$' src/routing.c ;;
  own_mark_kept_past_its_statement)
    sed -i 's/^\tnext_statement_is_own = false;$/\t(void) is_own;/' src/routing.c
    grep -c '^	(void) is_own;$' src/routing.c ;;
  path_of_the_caller_kept_past_its_statement)
    sed -i '/^rowbranch_rows_as(/,/^}$/s/^\tAtEOXact_GUC(false, settings_level);$/\t(void) settings_level;/' src/calls.c
    grep -c '^	(void) settings_level;$' src/calls.c ;;
  path_of_the_caller_kept_past_the_kept_read)
    sed -i '/^rowbranch_keep_rows(/,/^}$/s/^\tAtEOXact_GUC(false, settings_level);$/\t(void) settings_level;/' src/calls.c
    grep -c '^	(void) settings_level;$' src/calls.c ;;
  statements_of_a_call_parsed_under_the_path_of_the_caller)
    sed -i 's/^\trowbranch_mark_next_statement_own(true, path_to_run_under, running_role, table_reads);$/\tif (path_to_run_under != NULL) (void) set_config_option("search_path", path_to_run_under, PGC_USERSET, PGC_S_SESSION, GUC_ACTION_SAVE, true, 0, false);\n\trowbranch_mark_next_statement_own(true, NULL, running_role, table_reads);/' src/calls.c
    grep -c '^	rowbranch_mark_next_statement_own(true, NULL, running_role, table_reads);$' src/calls.c ;;
  statements_of_a_call_run_under_the_path_of_their_writer)
    sed -i 's/^\tif (path_to_run_under != NULL)$/\tif (false)/' src/routing.c
    grep -c '^	if (false)$' src/routing.c ;;
  diff_read_under_the_path_of_its_writer)
    in_function diff_body 'caller_path, true, past_policies => true)' 'NULL, true, past_policies => true)' ;;
  conflicts_read_under_the_path_of_its_writer)
    in_function rows_in_conflict 'caller_path, past_policies => true, past_rights' ''"'"'pg_catalog, pg_temp'"'"', past_policies => true, past_rights' ;;
  kept_read_under_the_path_of_its_writer)
    in_function take_from_branch 'keep_rows(caller, compared.changes, caller_path,' 'keep_rows(caller, compared.changes, '"'"'pg_catalog, pg_temp'"'"',' ;;
  drop_without_the_privilege_to_delete)
    sed -i "s/^        IF NOT has_table_privilege(caller, held.relid::oid, 'DELETE') THEN\$/        IF false THEN/" pg_rowbranch--0.2.sql
    grep -c '^        IF false THEN$' pg_rowbranch--0.2.sql ;;
  calls_over_the_policies_of_the_role)
    in_function are_seen_sql 'rowbranch.passes_sql(tbl, caller, '"'"'seen'"'"', '"'"'('"'"' || shown.version || '"'"').%I'"'"')' ''"'"'true'"'"'' ;;
  merge_under_the_path_of_the_session)
    sed -i "/^CREATE FUNCTION rowbranch.merge_body(/,/^\\\$\\\$;/s/^LANGUAGE plpgsql SET rowbranch.branch = 'main' SET search_path = pg_catalog, pg_temp AS \\\$\\\$\$/LANGUAGE plpgsql SET rowbranch.branch = 'main' AS \$\$/" pg_rowbranch--0.2.sql
    grep -c "^LANGUAGE plpgsql SET rowbranch.branch = 'main' AS" pg_rowbranch--0.2.sql ;;
  create_branch_under_the_path_of_the_session)
    in_function create_branch_body 'LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS' 'LANGUAGE plpgsql AS' ;;
  history_relations_looked_up_as_the_writer)
    sed -i 's/^\thistory_oid = relation_named(trigger->tgargs\[0\]);$/\thistory_oid = DatumGetObjectId(DirectFunctionCall1(regclassin, CStringGetDatum(trigger->tgargs[0])));/' src/history.c
    grep -c '^	history_oid = DatumGetObjectId(DirectFunctionCall1(regclassin, CStringGetDatum(trigger->tgargs\[0\])));$' src/history.c ;;
  layer_writes_checked_for_the_caller)
    sed -i 's/^\tlayer_permission->checkAsUser = rowbranch_owner_of_relation(layer_oid);$/\tlayer_permission->checkAsUser = InvalidOid;/' src/routing.c
    grep -c '^	layer_permission->checkAsUser = InvalidOid;$' src/routing.c ;;
  conflict_clause_for_a_key_without_overlaps)
    sed -i "s/^        skips_taken_keys := '';\$/        skips_taken_keys := skips_taken_keys || '';/" pg_rowbranch--0.2.sql
    grep -c "^        skips_taken_keys := skips_taken_keys || '';$" pg_rowbranch--0.2.sql ;;
  inserts_over_a_parent_row_of_the_key)
    in_function merge_sql 'WHERE c.rb_new AND c.rb_parent_is_base' 'WHERE c.rb_new' ;;
  history_key_without_a_distinct_count)
    sed -i "s/ 'n_distinct', -1::real)\$/ 'n_distinct', 0::real)/" pg_rowbranch--0.2.sql
    grep -c " 'n_distinct', 0::real)\$" pg_rowbranch--0.2.sql ;;
  distinct_count_for_each_column_of_a_longer_key)
    sed -i 's/ AND i.indnkeyatts = 1;$/ AND i.indnkeyatts >= 1;/' pg_rowbranch--0.2.sql
    grep -c ' AND i.indnkeyatts >= 1;$' pg_rowbranch--0.2.sql ;;
  merge_deletes_where_the_branch_deleted_nothing)
    in_function merge_sql 'IF deletes THEN' 'IF true THEN' ;;
  merge_inserts_where_the_branch_inserted_nothing)
    sed -i 's/^    IF inserts THEN$/    IF true THEN/' pg_rowbranch--0.2.sql
    grep -c '^    IF true THEN$' pg_rowbranch--0.2.sql ;;
  merge_assigns_the_columns_no_row_changed)
    sed -i "s/^\(    assignments text := .*\), 'updated', updated);\$/\1, 'updated');/" pg_rowbranch--0.2.sql
    grep -c "^    assignments text := .*, 'updated');\$" pg_rowbranch--0.2.sql ;;
  columns_of_new_and_gone_rows_counted_as_updated)
    in_function needed_writes 'coalesce(rowbranch.changed_columns(x.rb_now, x.rb_was), '"'"''"'"'{}'"'"''"'"')' 'CASE WHEN bool_or(x.rb_gone OR x.rb_new) THEN NULL ELSE coalesce(rowbranch.changed_columns(x.rb_now, x.rb_was), '"'"''"'"'{}'"'"''"'"') END' ;;
  errors_before_the_invalidations)
    sed -i 's/^\t\t\t\tAcceptInvalidationMessages();$/\t\t\t\t(void) shown_pin;/' src/routing.c
    grep -c '^				(void) shown_pin;$' src/routing.c ;;
  kept_plans_without_the_lock_of_the_branch)
    OLD='	if (OidIsValid(branch_lock))' NEW='	if (false)' perl -0pi -e 's{(^route_write\(Query.*?\n\})}{my $body = $1; $places = $body =~ s/\Q$ENV{OLD}\E/$ENV{NEW}/g; $body}mse; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  merge_over_a_changed_parent)
    in_function merge_sql 'AND NOT c.rb_gone AND c.rb_parent_is_base AND %5$s'"'"'' 'AND NOT c.rb_gone AND c.rb_parent_is_base'"'"'' ;;
  merge_keeps_the_old_pin)
    sed -i 's/^       SET pin = new_pin, layer = new_layer,$/       SET pin = b.pin, layer = new_layer,/' pg_rowbranch--0.2.sql
    grep -c '^       SET pin = b.pin, layer = new_layer,$' pg_rowbranch--0.2.sql ;;
  rows_that_came_and_went_in_the_diff)
    sed -i 's/AND CASE WHEN l.rb_dead THEN NOT %2\$s WHEN %2\$s THEN true/AND CASE WHEN l.rb_dead THEN true WHEN %2$s THEN true/' pg_rowbranch--0.2.sql
    grep -c 'AND CASE WHEN l.rb_dead THEN true WHEN' pg_rowbranch--0.2.sql ;;
  unchanged_copies_in_the_diff)
    in_function changes_sql 'ELSE NOT rowbranch.same_values(ROW(%12$s), ROW(%13$s)) END' 'ELSE true END' ;;
  equal_values_are_no_change)
    in_function changes_sql 'ELSE NOT rowbranch.same_values(ROW(%12$s), ROW(%13$s)) END' 'ELSE NOT (ROW(%12$s)::record OPERATOR(pg_catalog.=) ROW(%13$s)::record) END' ;;
  the_same_change_is_a_conflict)
    sed -i "s/^        ', CASE WHEN %7\\\$s THEN %1\\\$s WHEN %1\\\$s THEN false ELSE .* END AS rb_parent_is_branch',\$/        ', false AS rb_parent_is_branch',/" pg_rowbranch--0.2.sql
    grep -c "^        ', false AS rb_parent_is_branch',$" pg_rowbranch--0.2.sql ;;
  disable_beside_a_branch)
    in_function disable_body 'IF EXISTS (SELECT 1 FROM rowbranch.branch_list) THEN' 'IF false THEN' ;;
  keep_plans_of_dropped_branch)
    sed -i 's/^\t\tCacheInvalidateRelcacheByRelid(PG_GETARG_OID(0));$/\t\t(void) fcinfo;/' src/routing.c
    grep -c '(void) fcinfo;' src/routing.c ;;
  keep_reads_after_relation_change)
    sed -i '/^forget_on_relation_change(Datum arg, Oid relation_oid)$/,/^}$/s/^\tforget_cached_reads();$/\t(void) arg;/' src/routing.c
    grep -c '(void) arg;' src/routing.c ;;
  keep_reads_after_abort)
    sed -i 's/^\tbool\t\tis_undone = event == XACT_EVENT_ABORT || event == XACT_EVENT_PARALLEL_ABORT || event == XACT_EVENT_PREPARE;$/\tbool\t\tis_undone = event == XACT_EVENT_PREPARE;/' src/routing.c
    grep -c 'is_undone = event == XACT_EVENT_PREPARE;' src/routing.c ;;
  keep_reads_after_prepare)
    sed -i 's/^\tbool\t\tis_undone = event == XACT_EVENT_ABORT || event == XACT_EVENT_PARALLEL_ABORT || event == XACT_EVENT_PREPARE;$/\tbool\t\tis_undone = event == XACT_EVENT_ABORT || event == XACT_EVENT_PARALLEL_ABORT;/' src/routing.c
    grep -c 'is_undone = event == XACT_EVENT_ABORT || event == XACT_EVENT_PARALLEL_ABORT;' src/routing.c ;;
  keep_reads_after_subtransaction_abort)
    sed -i 's/^\tif (event == SUBXACT_EVENT_ABORT_SUB \&\& rowbranch_pins_taken_by_this_session() != pins_taken_before_this_transaction)$/\tif (false)/' src/routing.c
    grep -c 'if (false)' src/routing.c ;;
  texts_with_the_policies_of_the_role)
    sed -i 's/^\t\treference->securityQuals = NIL;$/\t\t(void) reference;/' src/routing.c
    grep -c '(void) reference;' src/routing.c ;;
  leaky_conditions_below_the_policies_of_a_read)
    sed -i 's/^\tput_conditions_of_the_branch_first(reference);$/\t(void) reference;/' src/routing.c
    grep -c '(void) reference;' src/routing.c ;;
  leaky_conditions_below_the_policies_of_a_claim)
    sed -i '/^claim_what_the_statement_reaches(/,/^}/s/^\tput_conditions_of_the_branch_first(inherited);$/\t(void) inherited;/' src/routing.c
    grep -c '(void) inherited;' src/routing.c ;;
  conditions_of_the_policies_left_to_a_statement_asked_first)
    sed -i '/^claim_what_the_policies_leave_to_the_statement(/,/^}/s/^\tput_conditions_of_the_branch_first(inherited);$/\t(void) inherited;/' src/routing.c
    grep -c '(void) inherited;' src/routing.c ;;
  claim_without_touch)
    sed -i 's/DO UPDATE SET rb_dead = rb_claim.rb_dead WHERE %[0-9]*$s%[0-9]*$s/DO NOTHING/' pg_rowbranch--0.2.sql
    grep -c 'AS rb_inherited ON CONFLICT .* DO NOTHING' pg_rowbranch--0.2.sql ;;
  claim_after_the_statement)
    sed -i 's/if (writer != NULL && IsA(writer, ModifyTableState) && !writer->mt_done && is_claim(writer, estate))/if (false)/' src/routing.c
    grep -c 'if (false)' src/routing.c ;;
  writes_in_with_not_routed)
    sed -i 's/^\t\troute_writes_in_with(parse, &context);$/\t\t(void) reported_command;/' src/routing.c
    grep -c '(void) reported_command;' src/routing.c ;;
  update_of_a_key_leaves_the_old_key)
    sed -i '/^move_rows_to_new_keys(/,/^}/s/makeBoolConst(true, false), LAYER_DEAD_ATTNO/makeBoolConst(false, false), LAYER_DEAD_ATTNO/' src/routing.c
    grep -c 'list_make1(makeTargetEntry((Expr \*) makeBoolConst(false, false), LAYER_DEAD_ATTNO' src/routing.c ;;
  rows_of_other_layers_and_dead_rows_moved)
    sed -i '/^move_rows_to_new_keys(/,/^}/s/^\tput_own_rows_first(target, own_rows);$/\t(void) own_rows;/' src/routing.c
    grep -c '^	(void) own_rows;$' src/routing.c ;;
  rows_put_before_the_move_ends)
    sed -i 's/^\t(void) move_walker(outerPlanState(put), NULL);$/\t(void) move_walker;/' src/routing.c
    grep -c '^	(void) move_walker;$' src/routing.c ;;
  rows_put_at_the_command_of_the_move)
    OLD='estate->es_snapshot->curcid + 1;' NEW='estate->es_snapshot->curcid;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  no_command_kept_for_the_rows_put)
    OLD='	if (puts != NIL)
	{
		CommandCounterIncrement();
' NEW='	if (puts != NIL)
	{
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  rows_put_not_counted_for_explain)
    sed -i '/^put_after_the_move(/,/^}/s/^\t\tInstrStopNode(put->instrument, TupIsNull(row) ? 0.0 : 1.0);$/\t\t(void) 0;/' src/routing.c
    grep -c '^		(void) 0;$' src/routing.c ;;
  two_rows_moved_to_one_key_put_as_one)
    sed -i 's/CASE WHEN count(\*) OVER (PARTITION BY %2\$s) > 1 THEN/CASE WHEN false THEN/' pg_rowbranch--0.2.sql
    grep -c 'CASE WHEN false THEN rowbranch.taken_value(%3' pg_rowbranch--0.2.sql ;;
  row_moved_onto_an_inherited_key)
    sed -i 's/^\tput->withCheckOptions = lappend(put->withCheckOptions, key_is_free);$/\t(void) key_is_free;/' src/routing.c
    grep -c '^	(void) key_is_free;$' src/routing.c ;;
  checks_of_a_policy_left_with_the_move)
    sed -i 's/^\tcheck_as_an_inserted_row(put, write->withCheckOptions, target_index);$/\t(void) check_as_an_inserted_row;/' src/routing.c
    grep -c '^	(void) check_as_an_inserted_row;$' src/routing.c ;;
  checks_of_a_policy_kept_as_checks_of_an_update)
    sed -i 's/^\t\t\tcheck->kind = WCO_RLS_INSERT_CHECK;$/\t\t\t(void) check;/' src/routing.c
    grep -c '(void) check;$' src/routing.c ;;
  rows_hidden_by_a_policy_moved)
    sed -i 's/^\ttarget->eref = makeAlias(tells_places ? MOVED_MARK_WITH_PLACES : MOVED_MARK, target->eref->colnames);$/&\n\ttarget->securityQuals = NIL;/' src/routing.c
    grep -c '^	target->securityQuals = NIL;$' src/routing.c ;;
  update_of_a_key_reported_as_an_insert)
    sed -i 's/^\t\t\*reported_command = CMD_UPDATE;$/\t\t(void) reported_command;/' src/routing.c
    grep -c '(void) reported_command;' src/routing.c ;;
  move_counted_as_rows_of_the_statement)
    sed -i '/^move_rows_to_new_keys(/,/^}/s/^\twrite->canSetTag = false;$/\t(void) 0;/' src/routing.c
    grep -c '^	(void) 0;$' src/routing.c ;;
  update_of_a_key_without_its_query_identifier)
    sed -i 's/^\tput->queryId = write->queryId;$/\t(void) 0;/' src/routing.c
    grep -c '^	(void) 0;$' src/routing.c ;;
  with_queries_of_the_statement_not_counted_for_the_move)
    sed -i '/^move_rows_to_new_keys(/,/^}/s/^\tquery_tree_walker(write, raise_cte_levels_walker, &levels, QTW_EXAMINE_RTES_BEFORE);$/\t(void) levels;/' src/routing.c
    grep -c '^	(void) levels;$' src/routing.c ;;
  update_of_a_key_from_one_subquery_routed)
    OLD='!(assigns_key(write->targetList, write->resultRelation, table) && assigns_from_one_subquery(write))' NEW='true' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  old_values_of_a_key_update_taken_for_the_new)
    sed -i 's/^\t\tif (value->varno == context->target_index \&\& value->varreturningtype != VAR_RETURNING_OLD)$/\t\tif (value->varno == context->target_index)/' src/routing.c
    grep -c '^		if (value->varno == context->target_index)$' src/routing.c ;;
  old_value_of_a_view_taken_for_absent)
    sed -i '/^returned_value_mutator(/,/^}/{/^\tif (IsA(node, ReturningExpr))$/,/^\t\treturn returned_value_mutator/d}' src/routing.c
    echo $((2 - $(grep -c 'IsA(node, ReturningExpr)' src/routing.c))) ;;
  read_of_inherited_keys_for_a_move_routed_again)
    sed -i '/^move_rows_to_new_keys(/,/^}/s/^\tcontext->routed_reads = lappend(context->routed_reads, .*$/\t(void) key_probe;/' src/routing.c
    grep -c '^	(void) key_probe;$' src/routing.c ;;
  old_values_in_a_subquery_not_carried)
    sed -i '/^returned_value_mutator(/,/^}/s/^\t\tcontext->sublevels_up++;$/\t\t(void) 0;/' src/routing.c
    grep -c '^		(void) 0;$' src/routing.c ;;
  carried_values_computed_again_by_the_put)
    sed -i 's/^\tput->limitCount = .*$/\t(void) 0;/' src/routing.c
    grep -c '^	(void) 0;$' src/routing.c ;;
  carried_values_behind_the_key_that_is_generated)
    sed -i 's/^\t\treader->targetList = list_insert_nth(reader->targetList, list_length(rows->eref->colnames),$/\t\treader->targetList = list_insert_nth(reader->targetList, list_length(reader->targetList),/' src/routing.c
    grep -c 'list_insert_nth(reader->targetList, list_length(reader->targetList),' src/routing.c ;;
  claims_in_the_reverse_order)
    sed -i 's/^\t\t\tclaims = lappend(claims, writer);$/\t\t\tclaims = lcons(writer, claims);/' src/routing.c
    grep -c 'claims = lcons(writer, claims);' src/routing.c ;;
  copies_hidden_from_the_next_claim)
    OLD='	estate->es_snapshot->curcid = estate->es_output_cid;
	if (puts' NEW='	if (puts' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c
    OLD='			run_claim(lfirst(cell), estate, claim_command);
' NEW='			run_claim(lfirst(cell), estate, claim_command);
		estate->es_snapshot->curcid = GetCurrentCommandId(true);
' perl -0pi -e 's/\Q$ENV{OLD}\E/$ENV{NEW}/ge' src/routing.c ;;
  with_queries_of_the_statement_not_counted_for_a_claim)
    sed -i 's/^\t\t\tcount_reference(context->outer_with_queries, reference->ctename);$/\t\t\t(void) reference;/' src/routing.c
    grep -c '(void) reference;' src/routing.c ;;
  keep_command_id)
    sed -i 's/^\testate->es_snapshot->curcid = estate->es_output_cid;$/\t(void) estate;/' src/routing.c
    grep -c '(void) estate;' src/routing.c ;;
  claim_rows_twice)
    sed -i 's/^\t\tkeep_one_row_per_key(claimed_rows);$/\t\t(void) keep_one_row_per_key;/' src/routing.c
    grep -c '(void) keep_one_row_per_key;' src/routing.c ;;
  claim_through_volatile)
    OLD='reach_can_be_read && !contain_volatile_functions((Node *) reach_of(write)) &&' NEW='reach_can_be_read &&' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  texts_under_the_session_search_path)
    sed -i 's/^\t(void) set_config_option("search_path", "pg_catalog, pg_temp", .*$/\t(void) settings_level;/' src/routing.c
    grep -c '(void) settings_level;' src/routing.c ;;
  texts_read_with_temporary_tables_ahead_of_the_catalogs)
    sed -i 's/^\t(void) set_config_option("search_path", "pg_catalog, pg_temp", /\t(void) set_config_option("search_path", "pg_catalog", /' src/routing.c
    grep -c '(void) set_config_option("search_path", "pg_catalog", ' src/routing.c ;;
  write_without_table_privileges)
    sed -i 's/^\twrite->rtable = lappend(write->rtable, holder);$/\t(void) holder;/' src/routing.c
    grep -c '(void) holder;' src/routing.c ;;
  insert_over_inherited_key)
    sed -i 's/^\twrite->withCheckOptions = lappend(write->withCheckOptions, key_is_free);$/\t(void) key_is_free;/' src/routing.c
    grep -c '(void) key_is_free;' src/routing.c ;;
  insert_over_own_row)
    sed -i 's/ELSE rowbranch.taken_value(%7$L::regclass, .*) END'"'"'$/ELSE false END'"'"'/' pg_rowbranch--0.2.sql
    grep -c 'ELSE false END'"'"'$' pg_rowbranch--0.2.sql ;;
  no_guard)
    sed -i 's/^\t*!rowbranch_is_enabled_table(reference->relid))$/true)/' src/routing.c
    grep -c '^true)$' src/routing.c ;;
  copy_not_routed)
    OLD='if (branch != NULL && OidIsValid(table_oid) && (rowbranch_is_enabled_table(table_oid) ||' NEW='if (false && OidIsValid(table_oid) && (rowbranch_is_enabled_table(table_oid) ||' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  rows_copied_without_their_condition)
    sed -i 's/if (keeps_row == NULL || ExecQual(keeps_row, row_context))/if (true)/' src/copy.c
    grep -c 'if (true)' src/copy.c ;;
  rows_skipped_by_on_error_copied)
    sed -i 's/if (reader->opts.on_error == COPY_ON_ERROR_IGNORE && reader->escontext->error_occurred)/if (false)/' src/copy.c
    grep -c 'if (false)' src/copy.c ;;
  copy_without_the_insert_privilege_check)
    sed -i 's/^\tcheck_role_may_insert(parse_state, table_item, table, copy->attlist);$/\t(void) check_role_may_insert;/' src/copy.c
    grep -c '(void) check_role_may_insert;' src/copy.c ;;
  copy_without_the_source_role_check)
    sed -i 's/^\tcheck_role_may_read_the_source(copy);$/\t(void) check_role_may_read_the_source;/' src/copy.c
    grep -c '(void) check_role_may_read_the_source;' src/copy.c ;;
  copy_from_under_row_security_not_refused)
    sed -i 's/if (check_enable_rls(RelationGetRelid(table), InvalidOid, false) == RLS_ENABLED)/if (false)/' src/copy.c
    grep -c 'if (false)' src/copy.c ;;
  copied_identity_not_overriding)
    sed -i 's/ OVERRIDING SYSTEM VALUE SELECT / SELECT /' src/copy.c
    grep -c '(%s) SELECT %s FROM' src/copy.c ;;
  copy_freeze_taken_on_a_branch)
    sed -i 's/if (strcmp(option->defname, "freeze") == 0 && defGetBoolean(option))/if (false)/' src/copy.c
    grep -c 'if (false)' src/copy.c ;;
  generated_columns_in_the_condition_of_a_copy)
    sed -i 's/if (attno > 0 && TupleDescAttr(RelationGetDescr(table), attno - 1)->attgenerated)/if (false)/' src/copy.c
    grep -c 'if (false)' src/copy.c ;;
  enable_without_asking_who_owns_the_table)
    sed -i '/^require_table_of_the_caller(/,/^}$/s/^\trequire_owner(table_oid);$/\t(void) require_owner;/' src/storage.c
    grep -c '(void) require_owner;' src/storage.c ;;
  enable_as_the_caller)
    sed -i '/^call_body_for_the_owner_of(Oid table_oid, char \*body_name)$/,/^}$/s/^\tSetUserIdAndSecContext(rowbranch_owner_of_the_extension_schema(), caller_security_context | SECURITY_LOCAL_USERID_CHANGE);$/\t(void) rowbranch_owner_of_the_extension_schema;/' src/storage.c
    grep -c '(void) rowbranch_owner_of_the_extension_schema;' src/storage.c ;;
  user_triggers_on_an_enabled_table)
    sed -i 's/NULL, true, false, fires_when);$/NULL, false, false, fires_when);/' src/storage.c
    grep -c 'NULL, false, false, fires_when);' src/storage.c ;;
  triggers_not_bound_to_the_history)
    sed -i 's/^\t\trecordDependencyOn(&made, &relation, DEPENDENCY_INTERNAL);$/\t\t(void) made;/' src/storage.c
    grep -c '(void) made;' src/storage.c ;;
  enable_under_the_search_path_of_the_caller)
    sed -i '/^CREATE FUNCTION rowbranch.enable_body(/,/^DECLARE$/s/^LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp SET default_tablespace/LANGUAGE plpgsql  SET default_tablespace/' pg_rowbranch--0.2.sql
    grep -c '^LANGUAGE plpgsql  SET default_tablespace' pg_rowbranch--0.2.sql ;;
  enable_in_the_tablespace_of_the_caller)
    sed -i "s/ SET default_tablespace = '' SET default_table_access_method = heap AS / SET default_table_access_method = heap AS /" pg_rowbranch--0.2.sql
    grep -c 'pg_temp SET default_table_access_method = heap AS ' pg_rowbranch--0.2.sql ;;
  enable_with_the_access_method_of_the_caller)
    sed -i "s/ SET default_tablespace = '' SET default_table_access_method = heap AS / SET default_tablespace = '' AS /" pg_rowbranch--0.2.sql
    grep -c "SET default_tablespace = '' AS " pg_rowbranch--0.2.sql ;;
  truncate_let_through_in_replica)
    sed -i 's/add_system_trigger(table_oid, truncating, TRIGGER_FIRES_ALWAYS, beside);/add_system_trigger(table_oid, truncating, TRIGGER_FIRES_ON_ORIGIN, beside);/' src/storage.c
    grep -c 'truncating, TRIGGER_FIRES_ON_ORIGIN' src/storage.c ;;
  truncate_records_nothing)
    sed -i 's/^\t\trecord_superseded_version(recording, source, truncated, false);$/\t\t(void) recording;/' src/history.c
    grep -c '(void) recording;' src/history.c ;;
  truncate_records_the_rows_of_its_snapshot)
    sed -i 's/rows_at_the_truncation = RegisterSnapshot(GetLatestSnapshot());/rows_at_the_truncation = RegisterSnapshot(GetTransactionSnapshot());/' src/history.c
    grep -c 'rows_at_the_truncation = RegisterSnapshot(GetTransactionSnapshot());' src/history.c ;;
  truncate_records_absent_rows)
    sed -i 's/^\t\trecord_superseded_version(recording, source, truncated, false);$/\t\trecord_superseded_version(recording, source, truncated, true);/' src/history.c
    grep -c 'truncated, true);' src/history.c ;;
  truncate_reaches_the_table_from_a_branch)
    sed -i 's/^\tif (rowbranch_branch_of_the_session() != NULL)$/\tif (false)/' src/history.c
    grep -c 'if (false)' src/history.c ;;
  truncate_left_to_the_table_on_a_branch)
    sed -i '/^route_truncate(/,/^}$/s/^\tif (branch == NULL)$/\tif (true)/' src/copy.c
    grep -c 'if (true)' src/copy.c ;;
  truncate_deletes_as_the_caller)
    sed -i 's/SetUserIdAndSecContext(owner, caller_context | SECURITY_LOCAL_USERID_CHANGE);/SetUserIdAndSecContext(caller, caller_context | SECURITY_LOCAL_USERID_CHANGE);/' src/copy.c
    grep -c 'SetUserIdAndSecContext(caller, caller_context | SECURITY_LOCAL_USERID_CHANGE);' src/copy.c ;;
  truncate_under_the_policies_of_the_owner)
    sed -i 's/set_config_option("row_security", "off", /set_config_option("row_security", "on", /' src/copy.c
    grep -c '"row_security", "on"' src/copy.c ;;
  truncate_without_the_privilege)
    sed -i 's/^\t\tif (allowed != ACLCHECK_OK)$/\t\tif (false)/' src/copy.c
    grep -c 'if (false)' src/copy.c ;;
  truncate_of_a_referenced_table_on_a_branch)
    sed -i 's/^\tif (truncate->behavior != DROP_CASCADE)$/\tif (false)/' src/copy.c
    grep -c 'if (false)' src/copy.c ;;
  truncate_does_not_cascade_on_a_branch)
    sed -i 's/^\twhile (truncate->behavior == DROP_CASCADE)$/\twhile (false)/' src/copy.c
    grep -c 'while (false)' src/copy.c ;;
  truncate_takes_a_plain_table_on_a_branch)
    sed -i 's/^\tif (reaches_plain_table)$/\tif (false)/' src/copy.c
    grep -c 'if (false)' src/copy.c ;;
  truncate_skips_a_missing_table_on_a_branch)
    sed -i '/^\t\tif (!OidIsValid(named))$/{n;s/return NIL;/continue;/}' src/copy.c
    sed -n '/^\t\tif (!OidIsValid(named))$/{n;p}' src/copy.c | grep -c 'continue;' ;;
  truncate_empties_the_branch_its_trigger_went_to)
    OLD='	(void) set_config_option("rowbranch.branch", branch, PGC_USERSET, PGC_S_SESSION, GUC_ACTION_SAVE, true, 0, false);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  truncate_empties_the_branch_the_session_is_on_by_then)
    OLD='	branch = pstrdup(branch);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  truncate_restarts_a_sequence)
    sed -i 's/^\t\tif (truncate->restart_seqs \&\& getOwnedSequences(lfirst_oid(cell)) != NIL)$/\t\tif (false)/' src/copy.c
    grep -c 'if (false)' src/copy.c ;;
  enable_without_asking_whether_the_relation_exists)
    sed -i '/^require_table_of_the_caller(/,/^}$/s/^\trowbranch_require_relation(table_oid);$/\t(void) rowbranch_require_relation;/' src/storage.c
    grep -c '(void) rowbranch_require_relation;' src/storage.c ;;
  never_overwrite)
    sed -i 's/overwrite_trailing = rowbranch_no_pin_can_need(/overwrite_trailing = false \&\& rowbranch_no_pin_can_need(/' src/history.c
    grep -c 'overwrite_trailing = false &&' src/history.c ;;
  always_overwrite)
    sed -i 's/overwrite_trailing = rowbranch_no_pin_can_need(/overwrite_trailing = true || rowbranch_no_pin_can_need(/' src/history.c
    grep -c 'overwrite_trailing = true ||' src/history.c ;;
  new_value_drawn_for_each_version)
    OLD='if (TupIsNull(row_before) || !is_same_key(drawing, row, row_before))' NEW='if (true)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/draw.c ;;
  new_value_drawn_for_a_key_nobody_reads)
    OLD='		aside[nth] = leave_what_is_read(rewrite, &relations_beside[nth], relation, readers, &columns_aside[nth]);' NEW='		aside[nth] = NULL;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  branch_not_yet_committed_missed_by_a_rewrite)
    OLD='	LockRelationOid(list_oid, ShareLock);' NEW='	LockRelationOid(list_oid, AccessShareLock);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  branch_made_under_a_snapshot_older_than_a_rewrite)
    OLD='			rowbranch_refuse_snapshot_older_than_any_mark(GetTransactionSnapshot());' NEW='			(void) pins;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/pins.c ;;
  pin_numbered_ahead_of_its_snapshot)
    OLD='(		PushActiveSnapshot\(at_transaction_snapshot.*?PopActiveSnapshot\(\);\n)(		pin_seq = .*?publish_pin_seq\(pins, pin_seq\);\n)' perl -0pi -e 's/$ENV{OLD}/$places++; $2 . $1/gse; print STDOUT $places + 0, "\n" if eof' src/pins.c ;;
  rewrite_of_a_dropped_table_refuses_a_branch)
    OLD='		if (rowbranch_is_enabled_table(table_oid))
			rowbranch_refuse_snapshot_older_than_the_mark(snapshot, table_oid);' NEW='		rowbranch_refuse_snapshot_older_than_the_mark(snapshot, table_oid);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  place_where_two_branches_met_not_read)
    in_function pins_read 'WHERE b.common_pin IS NOT NULL' 'WHERE false' ;;
  main_under_the_branch_of_a_branch_not_read)
    in_function pins_read 'cardinality(b.layers_under) + 1' '1' ;;
  rows_that_were_not_there_lost_by_a_drawn_column)
    OLD='		put_back(rewrite, &relations_beside[nth], relation, aside[nth], columns_aside[nth]);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  new_value_drawn_where_main_has_one)
    OLD='				continue;
' NEW='				(void) nth;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/draw.c ;;
  filled_rows_of_a_layer_taken_for_recorded)
    OLD='	rowbranch_note_rewritten(relation_beside(&relations_beside[1], drawing->table_oid), GetCurrentCommandId(false));
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  new_column_left_empty_without_event_triggers)
    OLD='			rowbranch_follow_what_is_drawn();
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  new_column_altered_before_it_is_filled)
    OLD='	if (rowbranch_rewrite.drawing != NULL && context' NEW='	if (false && context' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  sequence_of_a_new_column_taken_for_ddl_of_a_default)
    OLD='	if (rowbranch_rewrite.drawing != NULL && context != PROCESS_UTILITY_SUBCOMMAND &&' NEW='	if (rowbranch_rewrite.drawing != NULL &&' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  constant_from_a_volatile_function_taken_for_drawn)
    OLD='	cooked = (Node *) expression_planner((Expr *) cooked);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  values_drawn_again_to_name_the_branch)
    OLD='	rowbranch_follow_what_is_drawn();
	raised = ' NEW='	raised = ' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  branch_that_a_value_was_drawn_for_not_named)
    OLD='		name_whoever_reads_the_key(drawing, raised, readers);
' NEW='		(void) raised;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  branch_of_another_key_named)
    OLD='if (!rowbranch_is_of_the_key_sought(finder, version, beside->fixed_columns) || ' NEW='if (' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  branch_that_never_had_the_row_named)
    OLD=' || tells_of_no_row(beside, row, RelationGetDescr(relation)))' NEW=')' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  new_column_filled_while_the_table_is_written)
    OLD=' || storage_of(drawing->table_oid) == drawing->stored_in)' NEW=')' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  write_of_a_default_to_main_lost)
    OLD='(relation_oid == drawing->table_oid || relation_oid == relation_beside' NEW='(relation_oid == relation_beside' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  write_of_a_default_to_a_branch_lost)
    OLD='(relation_oid == drawing->table_oid || relation_oid == relation_beside(&relations_beside[1], drawing->table_oid));' NEW='relation_oid == drawing->table_oid;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  write_of_a_default_to_another_table_refused)
    OLD='drawing->is_under_way &&
		(relation_oid == drawing->table_oid || relation_oid == relation_beside(&relations_beside[1], drawing->table_oid));' NEW='drawing->is_under_way;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  write_after_the_values_are_given_refused)
    OLD='drawing != NULL && drawing->is_under_way &&' NEW='drawing != NULL &&' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  lock_of_a_default_refused)
    OLD=' &&
		!(TRIGGER_FIRED_BY_INSERT(trigdata->tg_event) && rowbranch_is_a_copy(trigdata->tg_trigtuple)))' NEW=')' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  change_of_a_default_taken_for_a_lock)
    OLD='!(TRIGGER_FIRED_BY_INSERT(trigdata->tg_event) && rowbranch_is_a_copy(trigdata->tg_trigtuple))' NEW='!rowbranch_is_a_copy(trigdata->tg_trigtuple)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  insert_of_a_default_taken_for_a_lock)
    OLD='!(TRIGGER_FIRED_BY_INSERT(trigdata->tg_event) && rowbranch_is_a_copy(trigdata->tg_trigtuple))' NEW='!TRIGGER_FIRED_BY_INSERT(trigdata->tg_event)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  reader_of_the_key_named_for_a_write_of_a_default)
    OLD=' && !is_of_a_write_while_values_are_given(raised))' NEW=')' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  layer_emptied_while_a_new_column_gets_its_values)
    OLD='		if (rowbranch_is_getting_values(RelationGetRelid(beside)))
			rowbranch_refuse_a_write_while_values_are_given();
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  branch_dropped_with_its_rows_inside_a_rewrite)
    OLD='		rowbranch_refuse_a_write_inside_a_rewrite(RelationGetRelid(beside));
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  write_inside_the_rewrite_of_main_lost)
    OLD='is_written_anew = has_new_storage_under_way(table_oid);' NEW='is_written_anew = false;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  write_inside_the_rewrite_of_what_is_beside_lost)
    OLD='nth < RELATIONS_BESIDE && !is_written_anew;' NEW='nth < 0;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  write_inside_the_rewrite_of_an_outer_statement_lost)
    OLD='watch != NULL; watch = watch->outer)
	{
		const char *table_name;' NEW='watch != NULL; watch = NULL)
	{
		const char *table_name;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  write_to_another_table_inside_a_rewrite_refused)
    OLD='if ((relation_oid != watch->table_oid && relation_oid != watch->layer_oid) || !is_being_rewritten(' NEW='if (!is_being_rewritten(' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  write_after_a_rewrite_refused)
    OLD=' || !is_being_rewritten(watch->table_oid))' NEW=')' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  lock_on_a_branch_inside_a_rewrite_lost)
    OLD='(relation_oid != watch->table_oid && relation_oid != watch->layer_oid)' NEW='relation_oid != watch->table_oid' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  branch_named_for_a_write_inside_a_rewrite)
    OLD='(rowbranch_is_of_the_server(raised) || is_of_a_write_inside_a_rewrite(raised))' NEW='rowbranch_is_of_the_server(raised)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  write_inside_a_rewrite_recorded)
    OLD='	rowbranch_refuse_a_write_inside_a_rewrite(RelationGetRelid(source));
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  write_on_a_branch_started_inside_a_rewrite)
    OLD='			rowbranch_refuse_a_write_inside_a_rewrite(relation_oid);' NEW='			(void) relation_oid;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  write_of_no_row_inside_a_rewrite_refused)
    OLD='		if (rowbranch_is_layer(relation_oid))
			rowbranch_refuse_a_write_inside_a_rewrite(' NEW='		if (true)
			rowbranch_refuse_a_write_inside_a_rewrite(' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  action_of_a_key_inside_a_rewrite_refused)
    OLD='rowbranch_rewrite.watch != NULL && (eflags & EXEC_FLAG_EXPLAIN_ONLY) == 0 && !is_started_by_a_key(query_desc, eflags))' NEW='rowbranch_rewrite.watch != NULL && (eflags & EXEC_FLAG_EXPLAIN_ONLY) == 0)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  new_column_filled_twice_at_once)
    OLD='		if (drawing->is_under_way || ' NEW='		if (' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  new_value_drawn_beside_other_actions)
    OLD='	if (rewrite.has_others)
' NEW='	if (rewrite.has_others && !rewrite.draws)
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  new_value_drawn_with_the_rights_of_another)
    OLD='	SetUserIdAndSecContext(drawing->drawn_by, drawing->security_context);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  new_value_drawn_under_another_search_path)
    OLD='set_config_option("search_path", drawing->path,' NEW='set_config_option("search_path", namespace_search_path,' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  stable_default_refused_beside_a_drawn_one)
    OLD='	rewrite.has_others |= rewrite.draws ?' NEW='	rewrite.has_others |= rewrite.has_stable_default;
	rewrite.has_others |= rewrite.draws ?' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  rewrite_converts_what_no_branch_reads)
    OLD='is_left = is_read(beside, row, columns, readers, order);' NEW='is_left = true;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  rewrite_asks_a_tag_older_than_the_table)
    OLD='     WHERE tbl = ANY (b.tables_at_the_tag) IS NOT false
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  branch_of_a_null_named_twice)
    OLD='if (strstr(raised->message, psprintf(' NEW='if (strstr("", psprintf(' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  rewrite_converts_the_values_of_a_row_that_was_not_there)
    OLD='if (is_left && tells_of_no_row(' NEW='if (false && tells_of_no_row(' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  rows_a_branch_deleted_left_out_of_a_rewrite)
    OLD='return is_layer_read(layer, readers);' NEW='return is_layer_read(layer, readers) && !DatumGetBool(heap_getattr(row, beside->dead_attnum, columns, &is_null));' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  rewritten_rows_of_a_table_taken_for_recorded)
    OLD='		rowbranch_note_rewritten(table_oid, InvalidCommandId);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/columns.c ;;
  rewrite_marks_every_row_of_the_transaction)
    OLD='	rowbranch_note_rewritten(rowbranch_rewrite.followed, GetCurrentCommandId(false));
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  rewritten_rows_of_a_layer_taken_for_recorded)
    OLD='		if (!beside->keeps_the_past)
			rowbranch_note_rewritten' NEW='		if (false)
			rowbranch_note_rewritten' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  constraints_of_a_layer_left_on_through_a_rewrite)
    OLD='	if (rewrite->computed_again != NIL)
		make_way(rewrite);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  rewrite_names_the_first_branch)
    OLD='	while (list_length(readers) > 1)' NEW='	while (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  rewrite_names_a_branch_for_a_fault_of_the_statement)
    OLD='else if (run_apart(&rewrite, NIL, false) == NULL)' NEW='else' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  rewrite_beside_other_actions)
    OLD='	if (rewrite.has_others)
' NEW='	if (rewrite.has_others && rewrite.followed == NIL)
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  rewrite_beside_checks_left_to_the_commit)
    OLD='AfterTriggerPendingOnRel(beside_oid)' NEW='false' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  names_of_the_table_left_in_a_rewrite)
    OLD='		named->fields = list_make1(llast(named->fields));' NEW='		(void) named;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  whole_rows_read_by_a_rewrite)
    OLD='!bms_is_empty(columns_read) && bms_next_member(columns_read, -1) <= -FirstLowInvalidHeapAttributeNumber' NEW='false' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  default_kept_beside_a_rewritten_table)
    OLD='		if (rewrite->defaults_to_drop != NIL)' NEW='		if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  rewrite_takes_a_virtual_column)
    OLD=' || TupleDescAttr(RelationGetDescr(table), attnum - 1)->attgenerated == ATTRIBUTE_GENERATED_VIRTUAL)' NEW=')' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  expression_of_a_virtual_column_refused_beside_a_rewrite)
    OLD=' && TupleDescAttr(RelationGetDescr(table), attnum - 1)->attgenerated == ATTRIBUTE_GENERATED_VIRTUAL)' NEW=' && false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  new_virtual_column_taken_for_a_rewrite)
    OLD='rewrite->has_generated |= computed->generated_kind == ATTRIBUTE_GENERATED_STORED;' NEW='rewrite->has_generated = true;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  value_drawn_for_a_virtual_column)
    OLD="column->attgenerated == '\\0' ? build_column_default(drawing->table, attnum) : NULL" NEW='build_column_default(drawing->table, attnum)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/draw.c ;;
  null_drawn_for_a_domain_told_without_its_branch)
    OLD='coerce_null_to_domain(column->atttypid,' NEW='coerce_null_to_domain(getBaseType(column->atttypid),' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/draw.c ;;
  drawn_column_kept_without_its_domain)
    OLD='	hold_to_the_domains(rewrite, &beside);' NEW='	(void) hold_to_the_domains;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  rewrite_for_a_domain_shown_to_event_triggers)
    OLD='	rowbranch_quiet_event_triggers();
	for (int nth' NEW='	for (int nth' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  constraint_of_a_domain_not_asked_beside_a_table)
    OLD='rewrite->asks_a_domain = true;' NEW='(void) 0;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  constraint_of_a_domain_refused_beside_drawn_values)
    OLD='rewrite.asks_a_domain && !rewrite.draws' NEW='rewrite.asks_a_domain' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  time_of_the_statement_refused_for_a_domain)
    OLD='	rewrite.draws |= rewrite.asks_a_domain && rewrite.has_stable_default;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  missing_type_told_ahead_of_postgresql)
    OLD='(type = LookupTypeName(NULL, column->typeName, NULL, true)) != NULL && DomainHasConstraints(typeTypeId(type))' NEW='(type = LookupTypeName(NULL, column->typeName, NULL, true)) == type && DomainHasConstraints(typenameTypeId(NULL, column->typeName))' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  default_of_a_domain_not_looked_at)
    OLD='stated_default == NULL ? get_typdefault(type_oid) :' NEW='stated_default == NULL ? NULL :' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  new_constraints_put_on_a_layer_by_a_rewrite)
    OLD='	column->constraints = computed == NULL ? NIL : list_make1(computed);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  key_changed_with_using)
    OLD='	if (column->raw_default != NULL)
		rowbranch_refuse_beside_a_branch(' NEW='	if (false)
		rowbranch_refuse_beside_a_branch(' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  key_changed_across_families)
    OLD='	if (!OidIsValid(change->equality))' NEW='	if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rekey.c ;;
  elements_of_a_key_compared_across_types)
    OLD='IsPolymorphicType(key->rd_opcintype[position]) &&' NEW='false &&' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rekey.c ;;
  key_changed_to_a_collation_that_joins_keys)
    OLD='	if (change->collation != new_collation &&' NEW='	if (false &&' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rekey.c ;;
  key_changed_by_a_setting)
    OLD='contain_mutable_functions((Node *) is_the_same_key(change, 0))' NEW='false' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rekey.c ;;
  key_changed_to_another_value)
    OLD='if (is_null || !DatumGetBool(is_same))' NEW='if (false && (is_null || !DatumGetBool(is_same)))' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rekey.c ;;
  keys_of_the_table_not_asked_to_stay)
    OLD='		rowbranch_ask_every_key_to_stay(table, rewrite.key_changes, 0);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  keys_beside_the_table_not_asked_to_stay)
    OLD='			rowbranch_ask_every_key_to_stay(relation, rewrite->key_changes, beside->fixed_columns);' NEW='			(void) relation;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  key_of_a_row_that_was_not_there_left_as_it_was)
    OLD='		rowbranch_change_the_key(changer, kept, row);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  key_nobody_reads_asked_to_fit)
    OLD='!rowbranch_has_a_row_of_the_key(table, row, columns, beside->fixed_columns, now)' NEW='false' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  key_of_a_layer_loosened_by_a_rewrite)
    OLD='
               AND NOT EXISTS (SELECT 1 FROM pg_index i WHERE i.indrelid = storage.layer AND i.indisprimary AND a.attnum = ANY (i.indkey))' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  history_key_without_a_distinct_count_after_a_rewrite)
    OLD='		assume_that_keys_differ(rewrite->table_oid);' NEW='		(void) assume_that_keys_differ;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  decisions_left_behind_by_a_rewrite)
    OLD='			rowbranch_renew_the_decisions();
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  decisions_lost_where_only_the_table_is_rewritten)
    OLD='	keep_the_decisions(&rewrite);' NEW='	if (rewrite.followed != NIL)
		keep_the_decisions(&rewrite);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  decisions_put_aside_for_a_rewrite_that_is_refused)
    OLD='		let_the_server_refuse(&rewrite);' NEW='		(void) let_the_server_refuse;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  notices_of_a_rewrite_told_twice)
    OLD='	(void) set_config_option("client_min_messages", "error", PGC_USERSET, PGC_S_SESSION, GUC_ACTION_SAVE, true, 0, false);
	EventTriggerInhibitCommandCollection();' NEW='	EventTriggerInhibitCommandCollection();' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  event_triggers_of_a_rewrite_fired_twice)
    OLD='	rowbranch_quiet_event_triggers();
	(void) set_config_option("client_min_messages"' NEW='	(void) set_config_option("client_min_messages"' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  rewrite_tried_ahead_of_its_event_triggers)
    OLD='	if (is_led_by_an_event_trigger())' NEW='	if (false && is_led_by_an_event_trigger())' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  commands_of_a_trial_collected)
    OLD='	EventTriggerInhibitCommandCollection();
	PG_TRY();
	{
		AlterTable(' NEW='	EventTriggerInhibitCommandCollection();
	EventTriggerUndoInhibitCommandCollection();
	PG_TRY();
	{
		AlterTable(' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  event_triggers_looked_up_while_their_list_can_go)
    OLD='		functions = lappend_oid(functions, trigger->fnoid);' NEW='	{
		if (get_func_namespace(trigger->fnoid) != of_the_extension)
			return true;
	}' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  every_change_compared_for_a_decision_before_a_rewrite)
    in_function changes_decided_about 'changes_sql(tbl, compared.branch, true, only_where => known.is_decided)' 'changes_sql(tbl, compared.branch, true)' ;;
  every_change_of_the_source_compared_for_a_decision_before_a_rewrite)
    in_function changes_decided_about 'rb_changed WHERE %s OFFSET 0' 'rb_changed WHERE (%s) IS NOT NULL OFFSET 0' ;;
  key_of_every_change_written_again_after_a_rewrite)
    in_function changes_decided_about "ELSE format('EXISTS (SELECT 1 FROM (%s) k WHERE %s)', format(keys_kept, pair.taker, pair.giver), rowbranch.key_list(tbl, 'rowbranch.same_key(k.%1\$I, rb_changed.%1\$I)', ' AND '))" "ELSE format('EXISTS (SELECT 1 FROM (%s) k WHERE %s = %s)', format(keys_kept, pair.taker, pair.giver), rowbranch.recorded_key_sql(tbl, 'k'), rowbranch.recorded_key_sql(tbl, 'rb_changed'))" ;;
  columns_compared_again_for_each_of_their_names)
    in_function numbers_of_columns_sql 'ANY ((SELECT %s)::text[])' 'ANY (%s)' ;;
  columns_looked_up_for_each_decision)
    in_function numbers_of_columns_sql 'FROM (VALUES %s) AS rb_a(attnum, attname) WHERE' 'FROM (VALUES %s) AS rb_v(attnum, attname) JOIN pg_catalog.pg_attribute rb_a USING (attnum, attname) WHERE' ;;
  decisions_compared_twice_before_a_rewrite)
    in_function keep_the_decisions "WHEN may_be_not_seen = '{}' THEN" 'WHEN false THEN' ;;
  image_of_the_old_columns_left_in_place_by_a_rewrite)
    in_function keep_the_decisions '    UPDATE rowbranch.decisions d SET seen_image = rowbranch.image_of(ROW()) WHERE d.tbl = keep_the_decisions.tbl AND NOT d.is_written_back;
' '' ;;
  image_not_taken_again_after_a_rewrite)
    in_function renew_the_decisions ', seen_image = f.seen_image' '' ;;
  key_of_a_decision_not_written_again_after_a_rewrite)
    in_function renew_the_decisions 'SET pk = f.new_pk, ' 'SET ' ;;
  decision_out_of_force_taken_up_by_a_rewrite)
    in_function keep_the_decisions 'CASE WHEN %s THEN true ELSE false END' 'CASE WHEN %s THEN true ELSE true END' ;;
  decision_out_of_force_left_by_a_rewrite)
    in_function renew_the_decisions '    DELETE FROM rowbranch.decisions d WHERE' '    DELETE FROM rowbranch.decisions d WHERE false AND' ;;
  decision_made_during_a_rewrite_dropped)
    in_function renew_the_decisions "WHERE d.tbl = renew_the_decisions.tbl AND rowbranch.is_row_of_image(d.seen_image, ROW(), '{}');" 'WHERE d.tbl = renew_the_decisions.tbl;' ;;
  decision_made_during_a_rewrite_written_twice)
    in_function renew_the_decisions '
           AND NOT EXISTS (SELECT 1 FROM rowbranch.decisions o WHERE (o.taker, o.giver, o.tbl, o.pk) = (f.taker, f.giver, d.tbl, f.new_pk) AND o.pk <> f.pk)' '' ;;
  decisions_all_taken_back_fail_a_rewrite)
    in_function renew_the_decisions '    IF renewed IS NOT NULL THEN' '    IF true THEN' ;;
  value_not_seen_taken_for_one_seen_by_a_rewrite)
    in_function keep_the_decisions 'goes_by_the_rules => false' 'goes_by_the_rules => true' ;;
  value_not_seen_forgotten_by_the_next_rewrite)
    in_function is_decided_sql 'a.attisdropped OR' 'a.attisdropped OR NOT goes_by_the_rules OR' ;;
  dropped_column_counts_as_not_seen)
    in_function is_decided_sql 'a.attisdropped OR ' '' ;;
  value_seen_when_decided_again_still_not_seen)
    in_function decide_rows ', not_seen = EXCLUDED.not_seen' '' ;;
  value_not_seen_moved_by_using)
    OLD='	if (!bms_is_subset(columns_read,' NEW='	if (false && !bms_is_subset(columns_read,' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  using_of_the_own_column_taken_for_another)
    OLD='	if (!bms_is_subset(columns_read,' NEW='	if (true || !bms_is_subset(columns_read,' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  value_not_seen_left_by_an_expression)
    OLD='	else
		rewrite->given_other_values = lappend_int(rewrite->given_other_values, attnum);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  writes_watched_by_the_last_rewrite_alone)
    OLD='	watch->outer = rowbranch_rewrite.watch;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  merge_of_the_giver_during_a_rewrite_not_noted)
    OLD='	rowbranch_note_a_write(InvalidOid);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  decision_taken_up_by_a_key_written_alike)
    in_function renew_the_decisions ' = %1$s AND %9$s' ' = %1$s AND %9$s IS NOT NULL' ;;
  decision_taken_up_about_a_row_written_since)
    OLD='	rowbranch_note_a_write(RelationGetRelid(source));
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  row_of_the_taker_taken_for_the_one_decided_about)
    in_function changes_decided_about "THEN 'rb_parent' ELSE 'rb_now' END" "THEN 'rb_now' ELSE 'rb_parent' END" ;;
  decisions_kept_with_the_rights_to_read_the_table)
    in_function keep_the_decisions 'past_rights => true' 'past_policies => true' ;;
  decisions_renewed_with_the_rights_to_read_the_table)
    in_function renew_the_decisions 'past_rights => true' 'past_policies => true' ;;
  changes_read_again_for_each_decision_after_a_rewrite)
    in_function renew_the_decisions ' SET enable_nestloop = off' '' ;;
  decisions_kept_in_memory_after_a_rewrite)
    OLD='	rowbranch_drop_rows_kept_after(rowbranch_rewrite.rows_kept_before);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  decisions_changed_with_the_rights_of_the_extension)
    OLD='	arguments[2] = ObjectIdGetDatum(GetUserId());' NEW='	arguments[2] = ObjectIdGetDatum(rowbranch_owner_of_the_extension_schema());' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  new_type_of_a_key_that_keeps_every_value_left_to_the_gate)
    OLD='	if ((!rewrite.is_of_the_rows && !rewrite.has_generated && rewrite.key_changes == NIL && !rewrite.draws)' NEW='	if ((!rewrite.is_of_the_rows && !rewrite.has_generated && !rewrite.draws)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  new_type_of_a_key_beside_other_actions)
    OLD='		if (rewrite.has_generated || rewrite.key_changes != NIL || rewrite.draws)' NEW='		if (rewrite.has_generated || rewrite.draws)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  type_a_key_has_taken_for_a_new_one)
    OLD='	if ((is_the_same_value && now->atttypid == type_oid' NEW='	if ((false && now->atttypid == type_oid' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  rewrites_beside_a_branch_let_through)
    sed -i 's/^\trowbranch_call_as_the_owner_of_the_schema("refuse_beside_a_branch", 3, argument_types, arguments);$/\t(void) argument_types;/' src/columns.c
    grep -c '(void) argument_types;' src/columns.c ;;
  rewrites_that_keep_values_let_through)
    sed -i 's/^\tif (!rowbranch_is_enabled_table(table_oid))$/\tif (!rowbranch_is_enabled_table(table_oid) || (DatumGetInt32(OidFunctionCall0(F_PG_EVENT_TRIGGER_TABLE_REWRITE_REASON)) \& 6) == 0)/' src/columns.c
    grep -c 'F_PG_EVENT_TRIGGER_TABLE_REWRITE_REASON' src/columns.c ;;
  rows_replaced_by_a_rewrite_leave_no_mark)
    OLD='	rowbranch_mark_as_replaced(rowbranch_rewrite.followed, "ALTER TABLE");
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  rows_of_a_branch_behind_a_rewrite_taken_for_none)
    OLD='if (!is_found && died_after == NULL' NEW='if (false && died_after == NULL' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  rewrite_refused_to_a_branch_with_no_rows_in_the_table)
    OLD=' && finds_a_row(relation, GetLatestSnapshot(), index_by_layer, layer_id != 0 ? &in_the_layer : NULL, NULL))' NEW=')' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  branches_asked_for_before_a_rewrite_is_known)
    OLD='!rowbranch_is_enabled_table(rewrite.table_oid))
' NEW='!rowbranch_is_enabled_table(rewrite.table_oid) || !is_a_branch_there())
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  branches_asked_for_before_a_key_changes)
    OLD='	if ((is_the_same_value && now->atttypid == type_oid' NEW='	if (!is_a_branch_there() || (is_the_same_value && now->atttypid == type_oid' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  access_method_a_table_has_taken_for_a_rewrite)
    OLD='|= get_table_am_oid(command->name != NULL ? command->name : default_table_access_method, false) != table->rd_rel->relam;' NEW='= true;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  column_of_a_unique_index_let_go_on_a_branch)
    OLD='		refuse_a_type_not_held_on_a_branch(rewrite, attnum, type_oid);
		rewrite->is_of_the_rows' NEW='		rewrite->is_of_the_rows' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  key_column_of_a_unique_index_let_go_on_a_branch)
    OLD='	refuse_a_type_not_held_on_a_branch(rewrite, attnum, type_oid);
	rewrite->key_changes' NEW='	rewrite->key_changes' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  type_refused_under_an_index_that_is_not_unique)
    OLD='WHERE e.relid = tbl AND w.unique_among_live_rows
       AND EXISTS (SELECT 1 FROM pg_depend d' NEW='WHERE e.relid = tbl
       AND EXISTS (SELECT 1 FROM pg_depend d' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  fault_behind_a_rewrite_names_no_branch)
    OLD='	if (!names_a_reader(raised, readers) && run_apart' NEW='	if (false && run_apart' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  fault_behind_a_rewrite_names_its_branch_twice)
    OLD='	if (!names_a_reader(raised, readers) && run_apart' NEW='	if (run_apart' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  fault_behind_a_rewrite_looked_for_in_every_row)
    OLD='lengthof(relations_beside) && !rewrite->is_seen_through; nth++)' NEW='lengthof(relations_beside) && false; nth++)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  fault_of_a_copy_told_by_its_own_name)
    OLD='name < lengthof(names); name++)' NEW='name < 0; name++)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  fault_of_a_copy_tells_where_its_row_is)
    OLD='strstr(raised->detail, names[1][0]) != NULL)' NEW='false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  branch_made_in_the_transaction_of_a_rewrite)
    sed -i 's/^\tif (rowbranch_this_transaction_left_rows_without_history())$/\tif (false)/' src/pins.c
    grep -c 'if (false)' src/pins.c ;;
  rewrite_leaves_no_mark)
    sed -i '/^rowbranch_keep_a_rewrite_from_branches(/,/^}$/s/^\trows_without_history_since = GetTopTransactionId();$/\t(void) rows_without_history_since;/' src/columns.c
    grep -c '(void) rows_without_history_since;' src/columns.c ;;
  history_made_again_leaves_no_mark)
    in_function bring_in_step 'PERFORM rowbranch.note_rows_without_history();' '' ;;
  rewrite_gate_off_in_replica)
    sed -i '/^ALTER EVENT TRIGGER rowbranch_keep_rewrites_from_branches ENABLE ALWAYS;$/d' pg_rowbranch--0.2.sql
    echo $((4- $(grep -c '^ALTER EVENT TRIGGER .* ENABLE ALWAYS;$' pg_rowbranch--0.2.sql))) ;;
  column_gate_off_in_replica)
    sed -i '/^ALTER EVENT TRIGGER rowbranch_keep_in_step ENABLE ALWAYS;$/d' pg_rowbranch--0.2.sql
    echo $((4 - $(grep -c '^ALTER EVENT TRIGGER .* ENABLE ALWAYS;$' pg_rowbranch--0.2.sql))) ;;
  partition_taken_off_ahead_of_the_library_not_asked_about_in_replica)
    sed -i '/^ALTER EVENT TRIGGER rowbranch_note_a_partition_taken_off ENABLE ALWAYS;$/d' pg_rowbranch--0.2.sql
    echo $((4 - $(grep -c '^ALTER EVENT TRIGGER .* ENABLE ALWAYS;$' pg_rowbranch--0.2.sql))) ;;
  columns_followed_as_the_caller)
    sed -i '/^rowbranch_call_as_the_owner_of_the_schema(/,/^}$/s/^\tSetUserIdAndSecContext(rowbranch_owner_of_the_extension_schema(), caller_security_context | SECURITY_LOCAL_USERID_CHANGE);$/\t(void) rowbranch_owner_of_the_extension_schema;/' src/columns.c
    grep -c '(void) rowbranch_owner_of_the_extension_schema;' src/columns.c ;;
  column_gate_inside_its_own_statements)
    sed -i 's/^\tif (keeping_in_step)$/\tif (false)/' src/columns.c
    grep -c 'if (false)' src/columns.c ;;
  stored_default_not_copied)
    sed -i 's/^            PERFORM rowbranch.copy_missing_value(storage.relid, change.attnum, beside.relid, change.attnum + beside.fixed);$/            NULL;/' pg_rowbranch--0.2.sql
    grep -c '^            NULL;$' pg_rowbranch--0.2.sql ;;
  stored_default_copied_to_any_relation)
    sed -i '/^rowbranch_copy_missing_value(/,/^}$/s/^\trowbranch_require_own_storage_table(beside_oid, table_oid, NO_FIXED_COLUMN);$/\t(void) rowbranch_require_own_storage_table;/' src/storage.c
    grep -c '(void) rowbranch_require_own_storage_table;' src/storage.c ;;
  stored_default_copied_to_another_type)
    sed -i 's/^\t\tgetBaseType(TupleDescAttr(RelationGetDescr(table), table_attnum - 1)->atttypid) != TupleDescAttr(RelationGetDescr(beside), beside_attnum - 1)->atttypid)$/\t\tfalse)/' src/storage.c
    grep -c '^		false)$' src/storage.c ;;
  null_in_a_not_null_column_of_a_layer)
    in_function follow_not_null "PERFORM rowbranch.alter_as_the_owner(storage.layer, format('ALTER COLUMN %I SET NOT NULL', change.layer_name));" 'NULL;' ;;
  not_null_dropped_on_the_table_kept_on_the_layer)
    in_function follow_not_null "PERFORM rowbranch.alter_as_the_owner(storage.layer, format('ALTER COLUMN %I DROP NOT NULL', change.layer_name));" 'NULL;' ;;
  not_null_not_validated_left_to_the_merge)
    in_function checks_out_of_step "c.contype = 'n'" "c.contype = 'n' AND c.convalidated" ;;
  not_null_of_a_check_raised_as_a_check)
    OLD='raised->sqlerrcode == ERRCODE_CHECK_VIOLATION && raised' NEW='false && raised' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  not_null_asked_among_the_checks_by_name)
    sed -i 's/!rb_not_null_/rb_not_null_/' pg_rowbranch--0.2.sql src/rowbranch.h
    grep -c '"rb_not_null_"' src/rowbranch.h ;;
  null_of_a_row_a_branch_deleted_refused)
    in_function refuse_null_at_a_pin ' AND NOT l.rb_dead' '' ;;
  null_a_branch_wrote_not_refused)
    in_function refuse_null_at_a_pin 'l.rb_layer = %L AND' 'false AND l.rb_layer = %L AND' ;;
  not_null_held_by_a_check_asked_again_after_every_statement)
    in_function not_null_out_of_step 'AND NOT EXISTS (SELECT 1 FROM pg_constraint c' 'AND NOT EXISTS (SELECT 1 FROM pg_constraint c JOIN pg_class ON false' ;;
  virtual_column_computed_for_rows_a_branch_deleted)
    in_function follow_not_null "l.attgenerated = 'v'" 'false' ;;
  not_null_of_a_new_expression_not_asked)
    in_function checks_out_of_step "l.attgenerated = '' OR" 'true OR' ;;
  not_null_set_beside_a_null_at_a_pin)
    in_function follow_not_null 'PERFORM rowbranch.refuse_null_at_a_pin(storage.relid, change.layer_name);' 'NULL;' ;;
  one_value_of_a_new_column_asked_of_every_row)
    in_function follow_not_null 'change.layer_name <> ALL (filled_in_every_row)' 'true' ;;
  column_filled_before_taken_for_a_new_one)
    in_function bring_in_step "WHERE o.kind = 'added' AND a.atthasmissing" 'WHERE a.atthasmissing' ;;
  new_column_without_a_value_taken_for_filled)
    in_function bring_in_step "WHERE o.kind = 'added' AND a.atthasmissing" "WHERE o.kind = 'added'" ;;
  not_null_set_above_read_committed)
    sed -i "/^CREATE FUNCTION rowbranch.refuse_null_at_a_pin(/,/^\\\$\\\$;/s/^    IF current_setting('transaction_isolation') NOT IN ('read committed', 'read uncommitted') THEN\$/    IF false THEN/" pg_rowbranch--0.2.sql
    grep -c '^    IF false THEN$' pg_rowbranch--0.2.sql ;;
  not_null_alone_not_looked_at)
    in_function is_out_of_step 'OR EXISTS (SELECT 1 FROM rowbranch.not_null_out_of_step(storage.relid, storage.layer))' '' ;;
  not_null_followed_before_the_columns_are_in_step)
    sed -i '/^CREATE FUNCTION rowbranch.bring_in_step(/,/^\$\$;/s/^        PERFORM rowbranch.follow_columns(storage);$/        PERFORM rowbranch.follow_columns(storage); PERFORM rowbranch.follow_not_null(storage);/' pg_rowbranch--0.2.sql
    grep -c '^        PERFORM rowbranch.follow_columns(storage); PERFORM rowbranch.follow_not_null(storage);$' pg_rowbranch--0.2.sql ;;
  not_null_set_beside_a_branch_being_made)
    sed -i '/^CREATE FUNCTION rowbranch.refuse_null_at_a_pin(/,/^\$\$;/s/^    LOCK TABLE rowbranch.branch_list IN SHARE MODE;$/    NULL;/' pg_rowbranch--0.2.sql
    grep -c '^    NULL;$' pg_rowbranch--0.2.sql ;;
  not_null_kept_in_the_histories)
    sed -i "s/^        EXECUTE format('ALTER TABLE %s ALTER COLUMN %I DROP NOT NULL', loosened.beside, loosened.attname);\$/        NULL;/" pg_rowbranch--0.2.sql
    grep -c '^        NULL;$' pg_rowbranch--0.2.sql ;;
  not_null_not_valid_followed)
    sed -i 's/^                                      AND NOT unproven.convalidated$/                                      AND false/' pg_rowbranch--0.2.sql
    grep -c '^                                      AND false$' pg_rowbranch--0.2.sql ;;
  not_null_of_a_column_held_back_by_another)
    sed -i 's/^                                      AND unproven.conkey = ARRAY\[t.attnum\]$/                                      AND true/' pg_rowbranch--0.2.sql
    grep -c '^                                      AND true$' pg_rowbranch--0.2.sql ;;
  null_of_a_row_of_nulls_refused)
    sed -i 's/ WHERE at_the_pin.%I IS NOT DISTINCT FROM NULL)/ WHERE at_the_pin.%I IS NULL)/' pg_rowbranch--0.2.sql
    grep -c ' WHERE at_the_pin.%I IS NULL)' pg_rowbranch--0.2.sql ;;
  renames_followed_before_drops)
    sed -i -z "s/\(        FOR change IN SELECT string_agg(format('DROP COLUMN %I'[^\n]*\n[^\n]*\n[^\n]*\n[^\n]*\n[^\n]*\n        END LOOP;\n\)\(        FOR change IN SELECT \* FROM rowbranch.columns_out_of_step(storage.relid, beside.relid, beside.fixed) o WHERE o.kind = 'renamed' LOOP\n[^\n]*\n        END LOOP;\n        FOR change IN SELECT \* FROM rowbranch.columns_out_of_step(storage.relid, beside.relid, beside.fixed) o WHERE o.kind = 'renamed' LOOP\n[^\n]*\n        END LOOP;\n\)/\2\1/" pg_rowbranch--0.2.sql
    awk "/o.kind = 'renamed' LOOP\$/ { renames = NR } /SELECT string_agg\(format\('DROP COLUMN %I'/ { drops = NR } END { print (renames < drops) ? 1 : 0 }" pg_rowbranch--0.2.sql ;;
  renamed_columns_followed_in_one_round)
    sed -i "s/^            EXECUTE format('ALTER TABLE %s RENAME COLUMN %I TO %I', beside.relid, change.beside_name, 'rb_moving_' || change.attnum);\$/            NULL;/" pg_rowbranch--0.2.sql
    grep -c '^            NULL;$' pg_rowbranch--0.2.sql ;;
  pin_asked_before_its_rows_are_chosen)
    sed -i 's/ FROM (SELECT \* FROM (%s) rb_read_at_the_pin OFFSET 0) at_the_pin WHERE/ FROM (SELECT * FROM (%s) rb_read_at_the_pin) at_the_pin WHERE/' pg_rowbranch--0.2.sql
    grep -c ' rb_read_at_the_pin) at_the_pin WHERE' pg_rowbranch--0.2.sql ;;
  only_the_first_branch_asked_for_a_null)
    OLD='IS NOT false ORDER BY cardinality(b.layers_under), b.name LOOP' NEW='IS NOT false ORDER BY cardinality(b.layers_under), b.name LIMIT 1 LOOP' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  null_asked_of_the_rows_a_branch_reads)
    in_function refuse_null_at_a_pin 'branch.pin, NULL, true,' 'branch.pin, branch.layer, true,' ;;
  not_null_dropped_only_after_the_pins_are_asked)
    sed -i 's/^        IF NOT change.table_holds THEN$/        PERFORM rowbranch.refuse_null_at_a_pin(storage.relid, change.layer_name); IF NOT change.table_holds THEN/' pg_rowbranch--0.2.sql
    grep -c '^        PERFORM rowbranch.refuse_null_at_a_pin(storage.relid, change.layer_name); IF NOT change.table_holds THEN$' pg_rowbranch--0.2.sql ;;
  collation_of_a_new_column_not_followed)
    in_function follow_columns "CASE WHEN change.attcollation <> 0 THEN ' COLLATE ' || change.attcollation::regcollation ELSE '' END," "''," ;;
  columns_named_like_ours_followed)
    in_function columns_out_of_step "NOT t.attisdropped AND t.attname NOT LIKE 'rb\_%' THEN" 'NOT t.attisdropped THEN' ;;
  virtual_columns_not_added)
    in_function columns_out_of_step 'NOT t.attisdropped AND' "NOT t.attisdropped AND t.attgenerated = '' AND" ;;
  virtual_columns_added_as_plain_ones)
    in_function follow_columns "WHEN change.attgenerated = 'v' THEN" 'WHEN false THEN' ;;
  dropped_columns_taken_for_new_ones)
    in_function columns_out_of_step 's.attnum IS NULL AND NOT t.attisdropped AND' 's.attnum IS NULL AND' ;;
  columns_of_a_domain_added_as_they_are)
    in_function follow_columns 'format_type(below.type_oid, below.modifier)' 'format_type(a.atttypid, a.atttypmod)' ;;
  length_of_a_domain_not_followed)
    in_function follow_columns 'format_type(below.type_oid, below.modifier)' 'format_type(below.type_oid, -1)' ;;
  renamed_columns_not_followed)
    sed -i "s/^                     AND table_expression.is_that_of_beside THEN 'renamed'\$/                     AND table_expression.is_that_of_beside THEN 'other'/" pg_rowbranch--0.2.sql
    grep -c "^                     AND table_expression.is_that_of_beside THEN 'other'\$" pg_rowbranch--0.2.sql ;;
  columns_renamed_like_ours_followed)
    sed -i "s/^                WHEN t.attname NOT LIKE 'rb._%'\$/                WHEN true/" pg_rowbranch--0.2.sql
    grep -c '^                WHEN true$' pg_rowbranch--0.2.sql ;;
  dropped_columns_in_step)
    sed -i 's/^            OR t.attisdropped <> s.attisdropped$/            OR false/' pg_rowbranch--0.2.sql
    grep -c '^            OR false$' pg_rowbranch--0.2.sql ;;
  dropped_columns_not_followed)
    sed -i "s/^                WHEN t.attisdropped AND NOT s.attisdropped THEN 'dropped'\$/                WHEN t.attisdropped AND NOT s.attisdropped THEN 'other'/" pg_rowbranch--0.2.sql
    grep -c "^                WHEN t.attisdropped AND NOT s.attisdropped THEN 'other'\$" pg_rowbranch--0.2.sql ;;
  dropped_columns_given_to_an_upsert)
    sed -i '/^move_given_rows_to_with_query(/,/^}/s/^\t\tif (attribute->attisdropped || attribute->attgenerated != /\t\tif (attribute->attgenerated != /' src/routing.c
    grep -c 'if (attribute->attgenerated != ' src/routing.c ;;
  dropped_columns_moved_to_a_new_key)
    sed -i '/^values_at_the_new_key(/,/^}/s/^\t\tif (attribute->attisdropped || attribute->attgenerated != /\t\tif (attribute->attgenerated != /' src/routing.c
    grep -c 'if (attribute->attgenerated != ' src/routing.c ;;
  dropped_columns_named_by_a_copy)
    sed -i 's/^\t\tif (column->attisdropped || column->attgenerated)$/\t\tif (column->attgenerated)/' src/copy.c
    grep -c 'if (column->attgenerated)$' src/copy.c ;;
  dropped_columns_claimed)
    sed -i "/^CREATE FUNCTION rowbranch.claim_of_reached_rows_sql(/,/^\\\$\\\$;/s/^     WHERE attrelid = tbl AND attnum > 0 AND NOT attisdropped AND attgenerated = '';\$/     WHERE attrelid = tbl AND attnum > 0 AND attgenerated = '';/" pg_rowbranch--0.2.sql
    grep -c "^     WHERE attrelid = tbl AND attnum > 0 AND attgenerated = '';\$" pg_rowbranch--0.2.sql ;;
  dropped_columns_claimed_for_an_upsert)
    sed -i "/^CREATE FUNCTION rowbranch.claim_of_given_rows_sql(/,/^\\\$\\\$;/s/^     WHERE attrelid = tbl AND attnum > 0 AND NOT attisdropped AND attgenerated = '';\$/     WHERE attrelid = tbl AND attnum > 0 AND attgenerated = '';/" pg_rowbranch--0.2.sql
    grep -c "^     WHERE attrelid = tbl AND attnum > 0 AND attgenerated = '';\$" pg_rowbranch--0.2.sql ;;
  dropped_columns_of_the_given_rows)
    sed -i '/^CREATE FUNCTION rowbranch.given_columns_sql(/,/^\$\$;/s/^     WHERE a.attrelid = tbl AND a.attnum > 0 AND NOT a.attisdropped$/     WHERE a.attrelid = tbl AND a.attnum > 0/' pg_rowbranch--0.2.sql
    echo $(($(grep -c '^     WHERE a.attrelid = tbl AND a.attnum > 0$' pg_rowbranch--0.2.sql) - 1)) ;;
  dropped_columns_written)
    sed -i "/^CREATE FUNCTION rowbranch.layer_write_sql(/,/^\\\$\\\$;/s/^     WHERE attrelid = tbl AND attnum > 0 AND NOT attisdropped AND attgenerated = '';\$/     WHERE attrelid = tbl AND attnum > 0 AND attgenerated = '';/" pg_rowbranch--0.2.sql
    grep -c "^     WHERE attrelid = tbl AND attnum > 0 AND attgenerated = '';\$" pg_rowbranch--0.2.sql ;;
  dropped_columns_listed_for_a_comparison)
    sed -i 's/^     WHERE a.attrelid = tbl AND a.attnum > 0 AND NOT a.attisdropped AND (among IS NULL OR a.attname = ANY (among))$/     WHERE a.attrelid = tbl AND a.attnum > 0 AND (among IS NULL OR a.attname = ANY (among))/' pg_rowbranch--0.2.sql
    grep -c '^     WHERE a.attrelid = tbl AND a.attnum > 0 AND (among IS NULL OR a.attname = ANY (among))$' pg_rowbranch--0.2.sql ;;
  plain_columns_dropped_before_generated_ones)
    sed -i "s/, ', ' ORDER BY a.attgenerated = '') AS drops\$/, ', ' ORDER BY a.attgenerated <> '') AS drops/" pg_rowbranch--0.2.sql
    grep -c ", ', ' ORDER BY a.attgenerated <> '') AS drops\$" pg_rowbranch--0.2.sql ;;
  retyped_columns_not_followed)
    sed -i "s/ = ANY (i.indkey::smallint\[\])) THEN 'retyped'\$/ = ANY (i.indkey::smallint[])) THEN 'other'/" pg_rowbranch--0.2.sql
    grep -c " = ANY (i.indkey::smallint\[\])) THEN 'other'\$" pg_rowbranch--0.2.sql ;;
  type_change_followed_without_its_using)
    in_function columns_out_of_step ' AND rowbranch.is_cast_on_assignment(s.atttypid, t.atttypid)' '' ;;
  type_change_followed_by_a_cast_that_has_to_be_written)
    OLD='can_coerce_type(1, &from_type, &to_type, COERCION_ASSIGNMENT)' NEW='can_coerce_type(1, &from_type, &to_type, COERCION_EXPLICIT)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  type_change_followed_by_a_written_cast_without_a_function)
    OLD='AND rowbranch.is_cast_on_assignment(s.atttypid, t.atttypid)' NEW="AND (rowbranch.is_cast_on_assignment(s.atttypid, t.atttypid) OR EXISTS (SELECT 1 FROM pg_cast c WHERE c.castsource = s.atttypid AND c.casttarget = t.atttypid AND c.castmethod = 'b'))" perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  type_change_followed_by_an_implicit_cast_alone)
    OLD='can_coerce_type(1, &from_type, &to_type, COERCION_ASSIGNMENT)' NEW='can_coerce_type(1, &from_type, &to_type, COERCION_IMPLICIT)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  key_columns_retyped)
    sed -i "s/^                     AND NOT EXISTS (SELECT 1 FROM pg_index i WHERE i.indrelid = t.attrelid AND i.indisprimary AND t.attnum = ANY (i.indkey::smallint\[\])) THEN 'retyped'\$/                     AND true THEN 'retyped'/" pg_rowbranch--0.2.sql
    grep -c "^                     AND true THEN 'retyped'\$" pg_rowbranch--0.2.sql ;;
  types_of_generated_columns_not_followed)
    in_function columns_out_of_step 't.attname = s.attname AND rowbranch.is_cast' "t.attname = s.attname AND t.attgenerated = '' AND rowbranch.is_cast" ;;
  virtual_expressions_not_followed)
    sed -i "s/ = (s.atttypid, s.atttypmod, s.attcollation) THEN 'expression'\$/ = (s.atttypid, s.atttypmod, s.attcollation) THEN 'other'/" pg_rowbranch--0.2.sql
    grep -c " = (s.atttypid, s.atttypmod, s.attcollation) THEN 'other'\$" pg_rowbranch--0.2.sql ;;
  collation_of_a_retyped_column_not_followed)
    sed -i "s/^ \{76\}CASE WHEN change.attcollation <> 0 THEN ' COLLATE ' || change.attcollation::regcollation ELSE '' END));\$/                                                                            ''));/" pg_rowbranch--0.2.sql
    grep -c "^ \{76\}''));\$" pg_rowbranch--0.2.sql ;;
  refused_rewrite_of_a_relation_not_caught)
    sed -i "s/^            EXCEPTION WHEN SQLSTATE 'RB001' THEN\$/            EXCEPTION WHEN SQLSTATE 'RB002' THEN/" pg_rowbranch--0.2.sql
    grep -c "^            EXCEPTION WHEN SQLSTATE 'RB002' THEN\$" pg_rowbranch--0.2.sql ;;
  relations_beside_a_table_rewritten)
    sed -i 's/^\tif (rowbranch_is_kept_beside_a_table(table_oid))$/\tif (false)/' src/columns.c
    grep -c 'if (false)' src/columns.c ;;
  table_without_a_key_in_step)
    sed -i '/^CREATE FUNCTION rowbranch.keys_out_of_step(/,/^\$\$;/s/^           =$/           IS NOT DISTINCT FROM/' pg_rowbranch--0.2.sql
    grep -c '^           IS NOT DISTINCT FROM$' pg_rowbranch--0.2.sql ;;
  given_keys_compared_by_a_bare_operator)
    sed -i "s/format('rowbranch.same_key(rb_read.%1.I, rb_key.%1.I)', a.attname)/format('rb_read.%1\$I = rb_key.%1\$I', a.attname)/" pg_rowbranch--0.2.sql
    grep -c "format('rb_read.%1.I = rb_key.%1.I', a.attname)" pg_rowbranch--0.2.sql ;;
  inherited_keys_compared_by_a_bare_operator)
    sed -i "s/format('rowbranch.same_key(rb_inherited.%1.I, rb_row.%1.I)', a.attname)/format('rb_inherited.%1\$I = rb_row.%1\$I', a.attname)/" pg_rowbranch--0.2.sql
    grep -c "format('rb_inherited.%1.I = rb_row.%1.I', a.attname)" pg_rowbranch--0.2.sql ;;
  merged_deletes_compared_by_a_bare_operator)
    sed -i "s/^            mark, tbl, rowbranch.key_list(tbl, 'rowbranch.same_key(m.%1.I, c.%1.I)', ' AND '), is_the_row_answered_about, if_nothing_clashes);\$/            mark, tbl, rowbranch.key_list(tbl, 'm.%1\$I = c.%1\$I', ' AND '), is_the_row_answered_about, if_nothing_clashes);/" pg_rowbranch--0.2.sql
    grep -c "^            mark, tbl, rowbranch.key_list(tbl, 'm.%1.I = c.%1.I', ' AND '), is_the_row_answered_about, if_nothing_clashes);\$" pg_rowbranch--0.2.sql ;;
  merged_updates_compared_by_a_bare_operator)
    sed -i "s/^            mark, tbl, assignments, rowbranch.key_list(tbl, 'rowbranch.same_key(m.%1.I, c.%1.I)', ' AND '), is_the_row_answered_about, if_nothing_clashes);\$/            mark, tbl, assignments, rowbranch.key_list(tbl, 'm.%1\$I = c.%1\$I', ' AND '), is_the_row_answered_about, if_nothing_clashes);/" pg_rowbranch--0.2.sql
    grep -c "^            mark, tbl, assignments, rowbranch.key_list(tbl, 'm.%1.I = c.%1.I', ' AND '), is_the_row_answered_about, if_nothing_clashes);\$" pg_rowbranch--0.2.sql ;;
  parent_rows_compared_by_a_bare_operator)
    sed -i "s/rowbranch.key_list(tbl, 'rowbranch.same_key(rb_parent.%1.I, ' || changed_alias || '.%1.I)', ' AND ')/rowbranch.key_list(tbl, 'rb_parent.%1\$I = ' || changed_alias || '.%1\$I', ' AND ')/" pg_rowbranch--0.2.sql
    grep -c "rowbranch.key_list(tbl, 'rb_parent.%1.I = ' || changed_alias || '.%1.I', ' AND ')" pg_rowbranch--0.2.sql ;;
  base_rows_of_changes_compared_by_a_bare_operator)
    sed -i "s/rowbranch.key_list(tbl, 'rowbranch.same_key(rb_at_pin.%1.I, l.%1.I)', ' AND ')/rowbranch.key_list(tbl, 'rb_at_pin.%1\$I = l.%1\$I', ' AND ')/" pg_rowbranch--0.2.sql
    grep -c "rowbranch.key_list(tbl, 'rb_at_pin.%1.I = l.%1.I', ' AND ')" pg_rowbranch--0.2.sql ;;
  rows_of_a_parent_branch_compared_by_a_bare_operator)
    sed -i "s/rowbranch.key_list(tbl, 'rowbranch.same_key(rb_of_parent.%1.I, ' || changed_alias || '.%1.I)', ' AND ')/rowbranch.key_list(tbl, 'rb_of_parent.%1\$I = ' || changed_alias || '.%1\$I', ' AND ')/" pg_rowbranch--0.2.sql
    grep -c "rowbranch.key_list(tbl, 'rb_of_parent.%1.I = ' || changed_alias || '.%1.I', ' AND ')" pg_rowbranch--0.2.sql ;;
  new_columns_wait_for_a_column_that_is_there)
    sed -i '/^                       WHERE o.beside_name IS NULL$/d' pg_rowbranch--0.2.sql
    echo $((1 - $(grep -c '^                       WHERE o.beside_name IS NULL$' pg_rowbranch--0.2.sql))) ;;
  not_null_of_the_layer_kept_under_a_new_expression)
    sed -i "s/^            PERFORM rowbranch.alter_as_the_owner(beside.relid, format('ALTER COLUMN %I DROP NOT NULL', change.table_name));\$/            NULL;/" pg_rowbranch--0.2.sql
    grep -c '^            NULL;$' pg_rowbranch--0.2.sql ;;
  expressions_compared_by_their_text)
    sed -i "s/^                  OR coalesce(rowbranch.generation_expression_is_copied(tbl, t.attnum, beside, fixed), false)\$/                  OR (SELECT pg_get_expr(d.adbin, d.adrelid) FROM pg_attrdef d WHERE d.adrelid = t.attrelid AND d.adnum = t.attnum) IS NOT DISTINCT FROM (SELECT pg_get_expr(d.adbin, d.adrelid) FROM pg_attrdef d WHERE d.adrelid = s.attrelid AND d.adnum = s.attnum)/" pg_rowbranch--0.2.sql
    grep -c '^                  OR (SELECT pg_get_expr(d.adbin, d.adrelid) FROM pg_attrdef d WHERE d.adrelid = t.attrelid AND d.adnum = t.attnum) IS NOT DISTINCT FROM ' pg_rowbranch--0.2.sql ;;
  expressions_followed_by_their_text)
    sed -i "s/^            PERFORM rowbranch.copy_generation_expression(storage.relid, change.attnum, beside.relid, beside.fixed);\$/            EXECUTE format('ALTER TABLE %s ALTER COLUMN %I SET EXPRESSION AS (%s)', beside.relid, change.table_name, (SELECT pg_get_expr(d.adbin, d.adrelid) FROM pg_attrdef d WHERE d.adrelid = storage.relid AND d.adnum = change.attnum));/" pg_rowbranch--0.2.sql
    grep -c "^            EXECUTE format('ALTER TABLE %s ALTER COLUMN %I SET EXPRESSION AS (%s)', beside.relid, change.table_name, " pg_rowbranch--0.2.sql ;;
  expression_compared_without_moving_its_columns)
    OLD='	(void) move_columns_walker(expression_of_table, &fixed);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  new_columns_followed_past_one_that_is_not)
    sed -i "s/^            EXIT WHEN change.kind <> 'added';\$/            CONTINUE WHEN change.kind <> 'added';/" pg_rowbranch--0.2.sql
    grep -c "^            CONTINUE WHEN change.kind <> 'added';\$" pg_rowbranch--0.2.sql ;;
  columns_changed_beside_a_branch)
    sed -i '/^CREATE FUNCTION rowbranch.refuse_beside_a_branch(/,/^\$\$;/s/^    IF EXISTS (SELECT 1 FROM rowbranch.branch_list) THEN$/    IF false THEN/' pg_rowbranch--0.2.sql
    grep -c '^    IF false THEN$' pg_rowbranch--0.2.sql ;;
  columns_changed_above_read_committed)
    sed -i "/^CREATE FUNCTION rowbranch.refuse_beside_a_branch(/,/^\\\$\\\$;/s/^    IF current_setting('transaction_isolation') NOT IN ('read committed', 'read uncommitted') THEN\$/    IF false THEN/" pg_rowbranch--0.2.sql
    grep -c '^    IF false THEN$' pg_rowbranch--0.2.sql ;;
  key_not_kept_in_step)
    in_function is_out_of_step 'AND (EXISTS (SELECT 1 FROM rowbranch.keys_out_of_step(ARRAY[storage]))' 'AND (false' ;;
  enabled_table_made_unlogged)
    in_function bring_in_step "c.relpersistence <> 'p' LIMIT 1" 'false LIMIT 1' ;;
  enabled_table_beside_the_first_made_unlogged)
    in_function bring_in_step '(ARRAY(SELECT e.relid::oid FROM enabled e)) AND c.relpersistence' '(ARRAY(SELECT e.relid::oid FROM enabled e LIMIT 1)) AND c.relpersistence' ;;
  column_functions_open_to_every_role)
    sed -i 's/^REVOKE EXECUTE ON FUNCTION rowbranch.columns_out_of_step(regclass, regclass, integer), .* FROM PUBLIC;$/SELECT 1;/' pg_rowbranch--0.2.sql
    grep -c '^SELECT 1;$' pg_rowbranch--0.2.sql ;;
  view_of_a_dropped_branch_dropped_through_the_gate)
    sed -i "s/^    PERFORM rowbranch.drop_view_of_a_branch(dropped.layer);\$/    EXECUTE format('DROP VIEW rowbranch.branch_%s', dropped.layer);/" pg_rowbranch--0.2.sql
    grep -c "^    EXECUTE format('DROP VIEW rowbranch.branch_%s', dropped.layer);\$" pg_rowbranch--0.2.sql ;;
  gate_left_off_after_a_table_is_enabled)
    sed -i '/^rowbranch_change_behind_the_gate(/,/^}$/s/keeping_in_step = was_keeping_in_step;/keeping_in_step = was_keeping_in_step || true;/' src/columns.c
    grep -c 'keeping_in_step = was_keeping_in_step || true;' src/columns.c ;;
  gate_left_off_after_a_branch_is_dropped)
    sed -i '/^run_past_the_gate(/,/^}$/s/keeping_in_step = was_keeping_in_step;/keeping_in_step = was_keeping_in_step || true;/' src/columns.c
    grep -c 'keeping_in_step = was_keeping_in_step || true;' src/columns.c ;;
  gate_left_off_after_a_dropped_branch_ends_in_an_error)
    sed -i -z 's/PG_FINALLY();\n\t{\n\t\tkeeping_in_step = was_keeping_in_step;\n\t}\n\tPG_END_TRY();/PG_CATCH();\n\t{\n\t\tPG_RE_THROW();\n\t}\n\tPG_END_TRY();\n\tkeeping_in_step = was_keeping_in_step;/' src/columns.c
    grep -c 'PG_RE_THROW();' src/columns.c ;;
  branch_made_without_asking_the_gate_first)
    sed -i '/^CREATE FUNCTION rowbranch.create_branch(/,/^\$\$;$/ s/^    PERFORM rowbranch.keep_in_step_ahead_of_a_branch();$/    PERFORM 1;/' pg_rowbranch--0.2.sql
    grep -c '^    PERFORM 1;$' pg_rowbranch--0.2.sql ;;
  history_made_again_ahead_of_a_branch)
    in_function bring_in_step 'IF ahead_of_a_branch THEN' 'IF false THEN' ;;
  gate_asked_ahead_of_a_branch_without_its_flag)
    sed -i '/^CREATE FUNCTION rowbranch.create_branch(/,/^\$\$;$/ s/^    PERFORM rowbranch.keep_in_step_ahead_of_a_branch();$/    PERFORM rowbranch.bring_in_step(true, true);/' pg_rowbranch--0.2.sql
    grep -c '^    PERFORM rowbranch.bring_in_step(true, true);$' pg_rowbranch--0.2.sql ;;
  followed_tables_refused_ahead_of_a_branch)
    in_function bring_in_step 'IF EXISTS (SELECT 1 FROM rowbranch.keys_out_of_step(ARRAY[storage]))' 'IF ahead_of_a_branch OR EXISTS (SELECT 1 FROM rowbranch.keys_out_of_step(ARRAY[storage]))' ;;
  indexes_not_copied)
    sed -i 's/^      WHERE rowbranch.table_is_held(e.relid);$/      WHERE false;/' pg_rowbranch--0.2.sql
    grep -c '^      WHERE false;$' pg_rowbranch--0.2.sql ;;
  relations_made_again_left_without_copies)
    in_function bring_in_step 'PERFORM rowbranch.note_rows_without_history();' 'PERFORM rowbranch.note_rows_without_history(); RETURN;' ;;
  indexes_on_expressions_copied)
    in_function copies_wanted '(i.indexprs IS NULL OR (held.on_a_branch AND relation_beside.oid = layer))' '(i.indexprs IS NULL OR relation_beside.oid = layer)' ;;
  held_expressions_copied_beside_the_history)
    in_function copies_wanted '(i.indexprs IS NULL OR (held.on_a_branch AND relation_beside.oid = layer))' '(i.indexprs IS NULL OR held.on_a_branch)' ;;
  copies_kept_unique)
    sed -i 's/^\t\tcopy->unique = false;$/\t\tcopy->idxcomment = NULL;/' src/storage.c
    grep -c 'copy->idxcomment = NULL;' src/storage.c ;;
  copies_in_the_tablespace_of_the_session)
    sed -i 's/^\tcopy->reset_default_tblspc = true;$/\tcopy->idxcomment = NULL;/' src/storage.c
    grep -c 'copy->idxcomment = NULL;' src/storage.c ;;
  partial_indexes_copied)
    in_function copies_wanted '(i.indpred IS NULL OR held.on_a_branch)' 'true' ;;
  indexes_of_operator_classes_that_are_not_of_postgresql_copied)
    sed -i 's/^\tis_known = every_class_is_known(index) \&\& every_type_is_known(index);$/\tis_known = (every_class_is_known(index) || true) \&\& every_type_is_known(index);/' src/storage.c
    grep -c '(every_class_is_known(index) || true)' src/storage.c ;;
  indexes_on_columns_of_types_that_are_not_of_postgresql_copied)
    sed -i 's/^\t\tif (held->indkey.values\[place\] != 0 \&\& !is_known_type(/\t\tif (false \&\& !is_known_type(/' src/storage.c
    grep -c '	if (false && !is_known_type(' src/storage.c ;;
  indexes_on_expressions_of_types_that_are_not_of_postgresql_copied)
    sed -i 's/^\t\tif (!is_known_type(type_oid, held->indisexclusion) || (type_oid/\t\tif ((type_oid/' src/storage.c
    grep -c '^		if ((type_oid >= FirstNormalObjectId ' src/storage.c ;;
  indexes_on_expressions_cast_to_a_domain_copied)
    sed -i 's/^\t\tif (!is_known_type(type_oid, held->indisexclusion) || (type_oid.*$/\t\tif (!is_known_type(type_oid, held->indisexclusion))/' src/storage.c
    grep -c '^		if (!is_known_type(type_oid, held->indisexclusion))$' src/storage.c ;;
  unique_values_of_an_enum_not_held)
    sed -i 's/is_known = held->typtype == TYPTYPE_ENUM || is_known_object(/is_known = is_known_object(/' src/storage.c
    grep -c 'is_known = is_known_object(' src/storage.c ;;
  unique_values_of_a_domain_not_held)
    sed -i 's/^\tif (held->typtype == TYPTYPE_DOMAIN)$/\tif (false)/' src/storage.c
    grep -c '^	if (false)$' src/storage.c ;;
  exclusions_with_a_class_of_an_extension_not_held)
    sed -i 's/classes->values\[place\], held->indisexclusion)/classes->values[place], false)/' src/storage.c
    grep -c 'classes->values\[place\], false)' src/storage.c ;;
  exclusions_on_a_type_of_an_extension_not_held)
    sed -i 's/get_atttype(held->indrelid, held->indkey.values\[place\]), held->indisexclusion)/get_atttype(held->indrelid, held->indkey.values[place]), false)/' src/storage.c
    grep -c 'held->indkey.values\[place\]), false)' src/storage.c ;;
  unique_indexes_on_a_type_of_an_extension_copied)
    sed -i 's/get_atttype(held->indrelid, held->indkey.values\[place\]), held->indisexclusion)/get_atttype(held->indrelid, held->indkey.values[place]), true)/' src/storage.c
    grep -c 'held->indkey.values\[place\]), true)' src/storage.c ;;
  exclusion_of_an_enum_asked_by_the_name_of_its_operator)
    in_function same_values_sql "WHEN o.oid = 'pg_catalog.=(anyenum, anyenum)'::regoperator THEN" 'WHEN false THEN' ;;
  layer_behind_the_columns_of_a_copy)
    sed -i 's/^\t\tcopy->indexParams = lcons(layer, copy->indexParams);$/\t\tcopy->indexParams = lappend(copy->indexParams, layer);/' src/storage.c
    grep -c 'copy->indexParams = lappend(copy->indexParams, layer);' src/storage.c ;;
  layer_in_front_of_every_copy)
    sed -i 's/^\tif (excludes_by == NULL \&\& index_of_the_table->rd_rel->relam == BTREE_AM_OID \&\& get_attnum/\tif (excludes_by == NULL \&\& get_attnum/' src/storage.c
    grep -c '^	if (excludes_by == NULL && get_attnum(beside_oid, "rb_layer") != InvalidAttrNumber &&$' src/storage.c ;;
  layer_in_front_of_a_copy_with_every_column_taken)
    sed -i 's/ + list_length(copy->indexIncludingParams) < INDEX_MAX_KEYS)$/ + list_length(copy->indexIncludingParams) < INDEX_MAX_KEYS + 1)/' src/storage.c
    grep -c ' < INDEX_MAX_KEYS + 1)$' src/storage.c ;;
  column_numbers_left_out_of_the_name_of_a_copy)
    sed -i "s/concat_ws('\/', i.indkey, i.indclass, /concat_ws('\/', i.indclass, /" pg_rowbranch--0.2.sql
    grep -c "concat_ws('/', i.indclass, i.indcollation, i.indoption, CASE WHEN NOT (held.on_a_branch AND relation_beside.oid = layer) THEN c.reloptions END, i.indexprs::text,\$" pg_rowbranch--0.2.sql ;;
  operator_classes_left_out_of_the_name_of_a_copy)
    sed -i "s/i.indkey, i.indclass, i.indcollation, /i.indkey, i.indcollation, /" pg_rowbranch--0.2.sql
    grep -c "concat_ws('/', i.indkey, i.indcollation, i.indoption, CASE WHEN NOT (held.on_a_branch AND relation_beside.oid = layer) THEN c.reloptions END, i.indexprs::text,\$" pg_rowbranch--0.2.sql ;;
  collations_left_out_of_the_name_of_a_copy)
    sed -i "s/i.indclass, i.indcollation, i.indoption, /i.indclass, i.indoption, /" pg_rowbranch--0.2.sql
    grep -c "concat_ws('/', i.indkey, i.indclass, i.indoption, CASE WHEN NOT (held.on_a_branch AND relation_beside.oid = layer) THEN c.reloptions END, i.indexprs::text,\$" pg_rowbranch--0.2.sql ;;
  directions_left_out_of_the_name_of_a_copy)
    sed -i "s/i.indcollation, i.indoption, CASE WHEN NOT (held.on_a_branch AND relation_beside.oid = layer) THEN c.reloptions END, i.indexprs::text,\$/i.indcollation, CASE WHEN NOT (held.on_a_branch AND relation_beside.oid = layer) THEN c.reloptions END, i.indexprs::text,/" pg_rowbranch--0.2.sql
    grep -c "concat_ws('/', i.indkey, i.indclass, i.indcollation, CASE WHEN NOT (held.on_a_branch AND relation_beside.oid = layer) THEN c.reloptions END, i.indexprs::text,\$" pg_rowbranch--0.2.sql ;;
  storage_parameters_left_out_of_the_name_of_a_copy)
    sed -i "s/i.indoption, CASE WHEN NOT (held.on_a_branch AND relation_beside.oid = layer) THEN c.reloptions END, i.indexprs::text,\$/i.indoption, i.indexprs::text,/" pg_rowbranch--0.2.sql
    grep -c "concat_ws('/', i.indkey, i.indclass, i.indcollation, i.indoption, i.indexprs::text,\$" pg_rowbranch--0.2.sql ;;
  oid_of_the_index_in_the_name_of_a_copy)
    in_function copies_wanted "concat_ws('/', i.indkey, " "concat_ws('/', i.indexrelid, i.indkey, " ;;
  copies_wanted_for_an_index_that_is_not_valid)
    in_function copies_wanted ' AND (i.indisvalid OR rowbranch.is_held_though_not_valid(i, layer))' '' ;;
  index_let_go_once_it_is_not_valid)
    in_function copies_wanted ' OR rowbranch.is_held_though_not_valid(i, layer)' '' ;;
  index_held_by_a_copy_that_is_being_dropped)
    in_function is_held_though_not_valid 'i.indrelid = layer AND i.indisvalid AND' 'i.indrelid = layer AND' ;;
  index_held_beside_a_valid_one_like_it)
    in_function is_held_though_not_valid 'AND NOT EXISTS (SELECT 1 FROM pg_index i WHERE i.indrelid = not_valid.indrelid AND i.indisvalid AND rowbranch.copy_that_holds(i.indexrelid) = held_as)' '' ;;
  index_that_is_not_valid_looked_in)
    in_function is_found_by_what_is_stored ' AND i.indisvalid' '' ;;
  index_that_is_no_longer_live_held)
    in_function is_held_though_not_valid 'not_valid.indisready
           AND EXISTS' 'EXISTS' ;;
  index_held_before_it_is_ready)
    in_function is_held_though_not_valid 'not_valid.indisready' 'not_valid.indislive' ;;
  left_over_copy_taken_as_asked_about)
    in_function bring_in_step 'AND (i.indisunique OR i.indisexclusion)' 'AND false' ;;
  index_made_valid_by_a_reindex_not_asked_about)
    sed -i 's/^\t\tstatement.makes_anew = .*;$/\t\tstatement.makes_anew = false;/' src/copy.c
    grep -c 'statement.makes_anew = false;$' src/copy.c ;;
  index_made_in_an_earlier_transaction_not_asked_about)
    sed -i 's/^\t\tstatement.since = ReadNextTransactionId();$/\t\tstatement.since = InvalidTransactionId;/' src/copy.c
    grep -c 'statement.since = InvalidTransactionId;$' src/copy.c ;;
  index_marked_told_as_made)
    sed -i 's/(rowbranch_index_statement.makes_anew || is_written_by_the_statement(first_column))/true/' src/storage.c
    grep -c '^[[:space:]]*true;$' src/storage.c ;;
  another_row_met_by_a_claim_of_reached_rows)
    in_function claim_of_reached_rows_sql 'rowbranch.is_met_by_its_key_sql(tbl)' "'true'" ;;
  another_row_met_by_a_claim_of_given_rows)
    in_function claim_of_given_rows_sql 'rowbranch.is_met_by_its_key_sql(tbl)' "'true'" ;;
  copy_that_is_not_valid_counted_as_made)
    sed -i 's/ WHERE made.relname = wanted.named AND made.indisvalid)$/ WHERE made.relname = wanted.named)/' pg_rowbranch--0.2.sql
    grep -c ' WHERE made.relname = wanted.named)$' pg_rowbranch--0.2.sql ;;
  copies_made_ahead_of_the_drops)
    in_function copies_out_of_step 'ORDER BY 4 NULLS LAST' 'ORDER BY 4 NULLS FIRST' ;;
  every_index_beside_a_table_but_its_key_taken_for_a_copy)
    sed -i "s/ AND starts_with(copy.relname, relation_beside.relname || '_copy_')\$/ AND NOT i.indisprimary AND right(copy.relname, 4) <> '_key'/" pg_rowbranch--0.2.sql
    grep -c " AND NOT i.indisprimary AND right(copy.relname, 4) <> '_key'\$" pg_rowbranch--0.2.sql ;;
  copies_made_without_the_lock_on_the_table)
    sed -i 's/^      WHERE rowbranch.table_is_held(e.relid);$/      WHERE true;/' pg_rowbranch--0.2.sql
    grep -c '^      WHERE true;$' pg_rowbranch--0.2.sql ;;
  copies_dropped_without_the_lock_on_the_table)
    sed -i 's/^\tif (!OidIsValid(beside_oid) || !CheckRelationOidLockedByMe(table_oid, AccessExclusiveLock, true))$/\tif (!OidIsValid(beside_oid) || !OidIsValid(table_oid))/' src/storage.c
    grep -c '^	if (!OidIsValid(beside_oid) || !OidIsValid(table_oid))$' src/storage.c ;;
  copy_made_under_a_name_that_is_taken)
    sed -i 's/^\t\tOidIsValid(get_relname_relid(named, get_rel_namespace(beside_oid))))$/\t\tfalse)/' src/storage.c
    grep -c '^		false)$' src/storage.c ;;
  copy_made_beside_a_relation_outside_the_schema)
    sed -i '/^rowbranch_copy_index(/,/^}$/s/^\trowbranch_require_own_storage_table(.*);$/\t(void) rowbranch_require_own_storage_table;/' src/storage.c
    grep -c '(void) rowbranch_require_own_storage_table;' src/storage.c ;;
  copy_dropped_from_a_relation_outside_the_schema)
    sed -i '/^rowbranch_drop_copy(/,/^}$/s/^\trowbranch_require_own_storage_table(beside_oid, table_oid, NO_FIXED_COLUMN);$/\t(void) rowbranch_require_own_storage_table;/' src/storage.c
    grep -c '(void) rowbranch_require_own_storage_table;' src/storage.c ;;
  copies_left_as_they_are_behind_a_concurrent_build)
    sed -i '/^table_named_by_a_concurrent_index_statement(/,/^}$/s/^\tif (IsA(utility, IndexStmt) \&\& ((IndexStmt \*) utility)->concurrent)$/\tif (IsA(utility, IndexStmt) \&\& false)/' src/copy.c
    grep -c '^	if (IsA(utility, IndexStmt) && false)$' src/copy.c ;;
  copies_left_as_they_are_behind_a_concurrent_drop)
    sed -i 's/^\tif (IsA(utility, DropStmt) \&\& ((DropStmt \*) utility)->concurrent)$/\tif (IsA(utility, DropStmt) \&\& false)/' src/copy.c
    grep -c '^	if (IsA(utility, DropStmt) && false)$' src/copy.c ;;
  concurrent_reindex_of_a_table_taken_for_one_of_an_index)
    sed -i 's/^\t\t\treturn reindex->kind == REINDEX_OBJECT_INDEX ? IndexGetRelation(named, true) : named;$/\t\t\treturn IndexGetRelation(named, true);/' src/copy.c
    grep -c '^			return IndexGetRelation(named, true);$' src/copy.c ;;
  concurrent_reindex_of_an_index_taken_for_one_of_a_table)
    sed -i 's/^\t\t\treturn reindex->kind == REINDEX_OBJECT_INDEX ? IndexGetRelation(named, true) : named;$/\t\t\treturn named;/' src/copy.c
    grep -c '^			return named;$' src/copy.c ;;
  statement_read_behind_the_call_that_may_free_it)
    sed -i 's/^\tif (OidIsValid(table_of_a_concurrent_index_statement) \&\&$/\tif (OidIsValid(table_named_by_a_concurrent_index_statement(statement->utilityStmt)) \&\&/' src/copy.c
    grep -c '^	if (OidIsValid(table_named_by_a_concurrent_index_statement(statement->utilityStmt)) &&$' src/copy.c ;;
  catalogs_read_behind_a_statement_that_names_no_table)
    sed -i 's/^\tif (OidIsValid(table_of_a_concurrent_index_statement) \&\&$/\tif (true \&\&/' src/copy.c
    grep -c '^	if (true &&$' src/copy.c ;;
  copies_left_as_they_are_behind_a_concurrent_reindex)
    sed -i 's/^\t\t\tconcurrently = defGetBoolean(option);$/\t\t\tconcurrently = false \&\& defGetBoolean(option);/' src/copy.c
    grep -c 'concurrently = false && defGetBoolean(option);$' src/copy.c ;;
  reindex_that_is_not_concurrent_taken_for_one_that_is)
    sed -i 's/^\t\t\tconcurrently = defGetBoolean(option);$/\t\t\tconcurrently = true || defGetBoolean(option);/' src/copy.c
    grep -c 'concurrently = true || defGetBoolean(option);$' src/copy.c ;;
  copies_out_of_step_listed_as_the_caller)
    sed -i '/^copies_out_of_step(Oid table_oid, MemoryContext kept_in)$/,/^}$/s/^\tSetUserIdAndSecContext(rowbranch_owner_of_the_extension_schema(), caller_security_context | SECURITY_LOCAL_USERID_CHANGE);$/\t(void) rowbranch_owner_of_the_extension_schema;/' src/storage.c
    grep -c '^	(void) rowbranch_owner_of_the_extension_schema;$' src/storage.c ;;
  copies_brought_in_step_without_a_snapshot_of_their_transaction)
    sed -i 's/^\tEnsurePortalSnapshotExists();$/\t(void) EnsurePortalSnapshotExists;/' src/storage.c
    grep -c '^	(void) EnsurePortalSnapshotExists;$' src/storage.c ;;
  copies_brought_in_step_in_the_transaction_of_the_statement)
    sed -i 's/^\t\tstart_the_next_transaction(of_the_portal);$/\t\t(void) start_the_next_transaction;/' src/storage.c
    grep -c '^		(void) start_the_next_transaction;$' src/storage.c ;;
  copies_dropped_behind_a_concurrent_statement_as_a_plain_drop_would)
    sed -i 's/PERFORM_DELETION_CONCURRENTLY | PERFORM_DELETION_INTERNAL);$/PERFORM_DELETION_INTERNAL);/' src/storage.c
    grep -c 'performMultipleDeletions(copy_alone, DROP_RESTRICT, PERFORM_DELETION_INTERNAL);$' src/storage.c ;;
  copies_built_behind_a_concurrent_statement_as_a_plain_build_would)
    sed -i 's/^\tcopy->concurrent = concurrently;$/\tcopy->concurrent = false \&\& concurrently;/' src/storage.c
    grep -c '^	copy->concurrent = false && concurrently;$' src/storage.c ;;
  copies_brought_in_step_where_the_schema_is_left_without_the_extension)
    sed -i 's/^\t\trowbranch_is_enabled_table(table_of_a_concurrent_index_statement))$/\t\ttrue)/' src/copy.c
    grep -c '^		true)$' src/copy.c ;;
  tag_read_with_its_layer)
    sed -i 's/CASE WHEN NOT read_branch.is_tag THEN read_branch.layer END, true,$/read_branch.layer, true,/' pg_rowbranch--0.2.sql
    grep -c '^    RETURN rowbranch.read_sql(tbl, read_branch.pin, read_branch.layer, true,$' pg_rowbranch--0.2.sql ;;
  tag_written_through_the_lock_of_a_branch)
    sed -i -z 's/\tif (is_tag)\n\t\trefuse_write_on_a_tag();\n\tlock_oid = /\tlock_oid = /' src/routing.c
    grep -c '^		*refuse_write_on_a_tag();$' src/routing.c ;;
  tag_written_where_no_route_is)
    sed -i 's/^\t\t\t\tread_listed_branch(query_desc->snapshot, &listed_pin, &listed_layer, &is_tag) && is_tag)$/\t\t\t\tread_listed_branch(query_desc->snapshot, \&listed_pin, \&listed_layer, \&is_tag) \&\& false)/' src/routing.c
    grep -c '&is_tag) && false)$' src/routing.c ;;
  tags_listed_as_branches)
    sed -i 's/^    SELECT b.name, b.source FROM rowbranch.branch_list b WHERE NOT b.is_tag$/    SELECT b.name, b.source FROM rowbranch.branch_list b/' pg_rowbranch--0.2.sql
    grep -c '^    SELECT b.name, b.source FROM rowbranch.branch_list b$' pg_rowbranch--0.2.sql ;;
  tag_dropped_as_a_branch)
    in_function drop_branch_body 'IF dropped.is_tag THEN' 'IF false THEN' ;;
  tag_taken_for_a_branch_with_changes)
    sed -i 's/^    IF listed.is_tag THEN$/    IF false THEN/' pg_rowbranch--0.2.sql
    grep -c '^    IF false THEN$' pg_rowbranch--0.2.sql ;;
  branch_made_at_a_tag)
    sed -i 's/^        IF parent.is_tag THEN$/        IF false AND parent.is_tag THEN/' pg_rowbranch--0.2.sql
    grep -c '^        IF false AND parent.is_tag THEN$' pg_rowbranch--0.2.sql ;;
  tag_made_under_a_name_in_use)
    sed -i "s/^    IF tag = 'main' OR EXISTS (SELECT 1 FROM rowbranch.branch_list b WHERE b.name = tag) THEN\$/    IF false THEN/" pg_rowbranch--0.2.sql
    grep -c '^    IF false THEN$' pg_rowbranch--0.2.sql ;;
  dropped_tag_read_from_kept_texts)
    sed -i 's/^    PERFORM rowbranch.forget_plans(e.history) FROM rowbranch.enabled e;$/    PERFORM 1;/' pg_rowbranch--0.2.sql
    grep -c '^    PERFORM 1;$' pg_rowbranch--0.2.sql ;;
  dropped_tag_kept_in_the_plans_of_other_sessions)
    in_function drop_tag 'PERFORM rowbranch.forget_plans(e.history)' 'PERFORM rowbranch.forget_plans(e.layer)' ;;
  rows_written_ahead_of_enable_left_without_a_record)
    sed -i 's/^\t\t!rowbranch_this_transaction_enabled_after(RelationGetRelid(source), HeapTupleHeaderGetCmin(superseded->t_data));$/\t\ttrue;/' src/history.c
    grep -c '^		true;$' src/history.c ;;
  row_of_a_later_command_taken_for_one_ahead_of_enable)
    sed -i 's/^\t\tcommand < enabled->enabled_at;$/\t\ttrue;/' src/storage.c
    grep -c '^		true;$' src/storage.c ;;
  enable_of_an_earlier_transaction_taken_for_this_one)
    sed -i 's/^\t\tFullTransactionIdEquals(enabled->enabled_by, GetTopFullTransactionIdIfAny()) \&\&$/\t\ttrue \&\&/' src/storage.c
    grep -c '^		true &&$' src/storage.c ;;
  enable_made_again_keeps_the_command_of_the_one_undone)
    sed -i 's/^\tenabled = hash_search(tables_enabled_here, \&relation_oid, HASH_ENTER, NULL);$/\t{ bool found; enabled = hash_search(tables_enabled_here, \&relation_oid, HASH_ENTER, \&found); if (found \&\& FullTransactionIdEquals(enabled->enabled_by, GetTopFullTransactionId())) return; }/' src/storage.c
    grep -c 'bool found; enabled = hash_search(tables_enabled_here' src/storage.c ;;
  statistics_kept_of_the_layer_number_on_the_layer)
    sed -i "s/^    EXECUTE format('ALTER TABLE rowbranch_storage.%I ALTER COLUMN rb_layer SET STATISTICS 0', layer_name);\$/    PERFORM 1;/" pg_rowbranch--0.2.sql
    grep -c '^    PERFORM 1;$' pg_rowbranch--0.2.sql ;;
  statistics_kept_of_the_layer_number_on_its_history)
    sed -i "s/^    EXECUTE format('ALTER TABLE rowbranch_storage.%I ALTER COLUMN rb_layer SET STATISTICS 0', layer_history_name);\$/    PERFORM 1;/" pg_rowbranch--0.2.sql
    grep -c '^    PERFORM 1;$' pg_rowbranch--0.2.sql ;;
  a_layer_number_not_assumed_to_hold_the_layer)
    sed -i "s/^    PERFORM pg_restore_attribute_stats('schemaname', 'rowbranch_storage', 'relname', layer_name, 'attname', 'rb_layer', .*\$/    PERFORM 1;/" pg_rowbranch--0.2.sql
    grep -c '^    PERFORM 1;$' pg_rowbranch--0.2.sql ;;
  a_layer_number_not_assumed_to_hold_the_history_of_the_layer)
    sed -i "s/^    PERFORM pg_restore_attribute_stats('schemaname', 'rowbranch_storage', 'relname', layer_history_name, 'attname', 'rb_layer', .*\$/    PERFORM 1;/" pg_rowbranch--0.2.sql
    grep -c '^    PERFORM 1;$' pg_rowbranch--0.2.sql ;;
  dropped_tag_leaves_its_pin)
    sed -i '/^CREATE FUNCTION rowbranch.drop_tag(/,/^\$\$;$/ s/^    DELETE FROM rowbranch.pins WHERE seq = dropped.pin;$/    PERFORM 1;/' pg_rowbranch--0.2.sql
    grep -c '^    PERFORM 1;$' pg_rowbranch--0.2.sql ;;
  tag_made_without_asking_the_gate_first)
    sed -i '/^CREATE FUNCTION rowbranch.create_tag(/,/^\$\$;$/ s/^    PERFORM rowbranch.keep_in_step_ahead_of_a_branch();$/    PERFORM 1;/' pg_rowbranch--0.2.sql
    grep -c '^    PERFORM 1;$' pg_rowbranch--0.2.sql ;;
  included_columns_in_the_key_of_the_history)
    sed -i '/^CREATE FUNCTION rowbranch.history_body/,/^\$\$;/s/ AND k.position <= i.indnkeyatts;/;/' pg_rowbranch--0.2.sql
    echo $((5 - $(grep -c 'AND k.position <= i.indnkeyatts;' pg_rowbranch--0.2.sql))) ;;
  history_read_from_the_table_alone)
    sed -i 's/CASE WHEN %1\$s THEN (%2\$s) ELSE /CASE WHEN false THEN (%2$s) ELSE /' pg_rowbranch--0.2.sql
    grep -c 'CASE WHEN false THEN (%2\$s) ELSE ' pg_rowbranch--0.2.sql ;;
  history_shows_a_key_that_was_not_there)
    sed -i "s/^        ' AND NOT h.rb_absent AND %s',\$/        ' AND %s',/" pg_rowbranch--0.2.sql
    grep -c "^        ' AND %s',\$" pg_rowbranch--0.2.sql ;;
  history_read_as_the_owner_of_the_schema)
    sed -i 's/^    RETURN QUERY SELECT listed.c1, listed.c2, listed.c3, listed.c4 FROM rowbranch.rows_as(caller, format($/    RETURN QUERY SELECT listed.c1, listed.c2, listed.c3, listed.c4 FROM rowbranch.rows_as(current_user::regrole::oid, format(/' pg_rowbranch--0.2.sql
    grep -c 'FROM rowbranch.rows_as(current_user::regrole::oid, format($' pg_rowbranch--0.2.sql ;;
  history_passes_over_a_policy)
    in_function history_body 'rowbranch.passes_sql(tbl, caller, '"'"'seen'"'"', '"'"'rb_main.%I'"'"')' ''"'"'true'"'"'' ;;
  history_takes_any_key)
    in_function history_body "PERFORM rowbranch.refuse_a_key_of_other_columns(tbl, ARRAY[pk], 'history');" '' ;;
  resolve_takes_any_key)
    in_function decide_between 'PERFORM rowbranch.refuse_a_key_of_other_columns(tbl, pks, call);' '' ;;
  key_written_otherwise_told_as_a_row_in_no_conflict)
    in_function decide_between 'PERFORM rowbranch.refuse_a_key_written_otherwise(tbl, left_over, caller, caller_path, call);' '' ;;
  history_read_on_the_branch_of_the_session)
    in_function history_body '(SELECT * FROM %3$s rb_main) rb_main' '(SELECT * FROM %3$s) rb_main' | sed 's/^2$/1/' ;;
  history_shows_a_virtual_column_without_the_right_to_read_it)
    in_function history_body '(SELECT * FROM %3$s rb_main) rb_main' '%3$s rb_main' | sed 's/^2$/1/' ;;
  history_in_another_order)
    sed -i "s/^        ') seen ORDER BY seen.seq NULLS LAST',\$/        ') seen ORDER BY seen.seq DESC NULLS LAST',/" pg_rowbranch--0.2.sql
    grep -c "^        ') seen ORDER BY seen.seq DESC NULLS LAST',\$" pg_rowbranch--0.2.sql ;;
  pin_taken_by_the_owner_of_the_schema)
    sed -i 's/GetUserNameFromId(GetOuterUserId(), false)/GetUserNameFromId(GetUserId(), false)/' src/pins.c
    grep -c 'GetUserNameFromId(GetUserId(), false)' src/pins.c ;;
  rewrite_beside_tags_alone_refused_in_the_words_of_a_branch)
    sed -i "s/THEN 'branch' ELSE 'tag' END);\$/THEN 'branch' ELSE 'branch' END);/" pg_rowbranch--0.2.sql
    grep -c "THEN 'branch' ELSE 'branch' END);\$" pg_rowbranch--0.2.sql ;;
  function_of_the_first_release_not_found)
    OLD='ANSWERED_FOR_0_1(rowbranch_same_support)' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/first_release.c ;;
  call_in_a_database_of_the_first_release_not_told_apart)
    OLD='		if (!OidIsValid(body))
			rowbranch_refuse_a_database_of_0_1();
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  disable_beside_tags_alone_refused_in_the_words_of_a_branch)
    in_function disable_body "THEN 'branch' ELSE 'tag' END" "THEN 'branch' ELSE 'branch' END" ;;
  branches_to_drop_told_ahead_of_those_made_from_them)
    in_function names_to_drop 'ORDER BY cardinality(b.layers_under) DESC, b.name' 'ORDER BY b.name' ;;
  branches_to_drop_past_the_tenth_told)
    in_function names_to_drop ' FILTER (WHERE n.place <= 10)' '' ;;
  branches_to_drop_past_the_tenth_not_counted)
    in_function names_to_drop "CASE WHEN count(*) > 10 THEN format(' and %s more', count(*) - 10) ELSE '' END" "''" ;;
  tags_to_drop_told_as_branches)
    in_function names_to_drop ' WHERE b.is_tag = of_tags' '' ;;
  branches_to_drop_told_to_a_role_that_may_not_list_them)
    in_function names_to_drop 'IF NOT has_function_privilege(' 'IF false AND NOT has_function_privilege(' ;;
  branches_to_drop_told_by_the_right_to_list_tags)
    in_function names_to_drop "CASE WHEN of_tags THEN 'rowbranch.tags()' ELSE 'rowbranch.branches()' END" "'rowbranch.branches()'" ;;
  branches_to_drop_asked_about_the_login_role_alone)
    in_function names_to_drop "CASE current_setting('role') WHEN 'none' THEN session_user ELSE current_setting('role')::name END" 'session_user' ;;
  key_comparison_left_as_a_call)
    sed -i 's/^\tif (!IsA(request, SupportRequestSimplify))$/\tif (true)/' src/keys.c
    grep -c '^	if (true)$' src/keys.c ;;
  key_operand_relabeled_without_its_collation)
    sed -i 's/^\tif (operand != key)$/\tif (false)/' src/keys.c
    grep -c '^	if (false)$' src/keys.c ;;
  key_call_over_constants_always_true)
    sed -i 's/^\tPG_RETURN_DATUM(FunctionCall2Coll(&type->eq_opr_finfo, PG_GET_COLLATION(), PG_GETARG_DATUM(0), PG_GETARG_DATUM(1)));$/\tPG_RETURN_BOOL(true);/' src/keys.c
    grep -c '^	PG_RETURN_BOOL(true);$' src/keys.c ;;
  key_of_a_type_without_equality_given_an_operator)
    sed -i 's/^\tif (!OidIsValid(equality))$/\tif (false)/' src/keys.c
    grep -c '^	if (false)$' src/keys.c ;;
  key_of_a_polymorphic_equality_left_as_a_call)
    sed -i 's/^\top_input_types(equality, &left_type, &right_type);$/\top_input_types(equality, \&left_type, \&right_type);\n\tif (IsPolymorphicType(left_type))\n\t\tPG_RETURN_POINTER(NULL);/' src/keys.c
    grep -c '^	if (IsPolymorphicType(left_type))$' src/keys.c ;;
  key_of_a_domain_left_as_a_call)
    sed -i 's/^\tequality = lookup_type_cache(exprType(left), TYPECACHE_EQ_OPR)->eq_opr;$/\tequality = lookup_type_cache(exprType(left), TYPECACHE_EQ_OPR)->eq_opr;\n\tif (get_typtype(exprType(left)) == TYPTYPE_DOMAIN)\n\t\tPG_RETURN_POINTER(NULL);/' src/keys.c
    grep -c '^	if (get_typtype(exprType(left)) == TYPTYPE_DOMAIN)$' src/keys.c ;;
  key_call_over_constants_without_its_collation)
    sed -i 's/^\tPG_RETURN_DATUM(FunctionCall2Coll(&type->eq_opr_finfo, PG_GET_COLLATION(), PG_GETARG_DATUM(0), PG_GETARG_DATUM(1)));$/\tPG_RETURN_DATUM(FunctionCall2Coll(\&type->eq_opr_finfo, InvalidOid, PG_GETARG_DATUM(0), PG_GETARG_DATUM(1)));/' src/keys.c
    grep -c '^	PG_RETURN_DATUM(FunctionCall2Coll(&type->eq_opr_finfo, InvalidOid, PG_GETARG_DATUM(0), PG_GETARG_DATUM(1)));$' src/keys.c ;;
  superseded_rows_of_a_key_compared_by_a_bare_operator)
    sed -i "s/^        storage.history, rowbranch.key_list(tbl, 'rowbranch.same_key(h.%1.I, rb_key.%1.I)', ' AND '));\$/        storage.history, rowbranch.key_list(tbl, 'h.%1\$I = rb_key.%1\$I', ' AND '));/" pg_rowbranch--0.2.sql
    grep -c "^        storage.history, rowbranch.key_list(tbl, 'h.%1.I = rb_key.%1.I', ' AND '));\$" pg_rowbranch--0.2.sql ;;
  history_rows_of_a_key_compared_by_a_bare_operator)
    sed -i "s/'carried'), tbl, storage.history, rowbranch.key_list(tbl, 'rowbranch.same_key(h.%1.I, rb_key.%1.I)', ' AND '),\$/'carried'), tbl, storage.history, rowbranch.key_list(tbl, 'h.%1\$I = rb_key.%1\$I', ' AND '),/" pg_rowbranch--0.2.sql
    grep -c "'carried'), tbl, storage.history, rowbranch.key_list(tbl, 'h.%1.I = rb_key.%1.I', ' AND '),\$" pg_rowbranch--0.2.sql ;;
  row_now_of_a_key_compared_by_a_bare_operator)
    sed -i "s/rowbranch.key_list(tbl, 'rowbranch.same_key(rb_main.%1.I, rb_key.%1.I)', ' AND ')/rowbranch.key_list(tbl, 'rb_main.%1\$I = rb_key.%1\$I', ' AND ')/" pg_rowbranch--0.2.sql
    grep -c "rowbranch.key_list(tbl, 'rb_main.%1.I = rb_key.%1.I', ' AND ')" pg_rowbranch--0.2.sql ;;
  row_deleted_on_the_parent_read_by_its_branch)
    in_function read_sql ' u WHERE u.rb_layer = %s AND NOT u.rb_dead AND' ' u WHERE u.rb_layer = %s AND' ;;
  row_the_parent_wrote_later_read_by_its_branch)
    in_function read_sql 'rowbranch.is_inherited_sql(storage.layer_history, layers_under[level], NULL, NULL, pins[level], false, under_key)' "'true'" ;;
  row_of_the_parent_at_the_fork_not_read_once_written_again)
    in_function read_sql ' uh WHERE uh.rb_layer' ' uh WHERE false AND uh.rb_layer' ;;
  version_the_parent_wrote_after_the_fork_read_by_its_branch)
    in_function read_sql "rowbranch.after_pin_sql('uh', 'born', pins[level])" "'false'" ;;
  key_the_parent_did_not_hold_at_the_fork_read_as_a_row)
    in_function read_sql ' AND NOT uh.rb_absent' '' ;;
  row_the_parent_had_deleted_at_the_fork_read_by_its_branch)
    in_function read_sql ' AND NOT uh.rb_dead' '' ;;
  key_the_parent_wrote_after_the_fork_hides_the_row_below)
    OLD='? HIDDEN : SHOWN;' NEW='? HIDDEN : NOT_THERE;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden_keys.c ;;
  key_the_parent_held_at_the_fork_and_wrote_again_read_from_below_too)
    OLD='? HIDDEN : SHOWN;' NEW='? SHOWN : SHOWN;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden_keys.c ;;
  version_the_parent_wrote_after_the_fork_hides_the_row_below)
    OLD='	return !is_after_pin(state, record, RECORD_BORN_XID, RECORD_BORN_SEQ) && ' NEW='	return ' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden_keys.c ;;
  key_the_parent_first_wrote_after_the_fork_hides_the_row_below)
    OLD=' && !DatumGetBool(slot_getattr(record, RECORD_ABSENT, &is_null)) ? HIDDEN' NEW=' && !DatumGetBool(slot_getattr(record, RECORD_ABSENT, &is_null) * 0) ? HIDDEN' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden_keys.c ;;
  row_of_main_that_the_parent_wrote_read_too)
    in_function read_sql "above_main := above_main || ' AND '" "PERFORM above_main || ' AND '" ;;
  row_from_the_history_that_the_parent_wrote_read_too)
    in_function read_sql "above_history := above_history || ' AND '" "PERFORM above_history || ' AND '" ;;
  row_of_a_grandparent_that_the_parent_wrote_read_too)
    in_function read_sql "above_under := above_under || ' AND '" "PERFORM above_under || ' AND '" ;;
  earlier_row_of_a_grandparent_that_the_parent_wrote_read_too)
    in_function read_sql "above_under_history := above_under_history || ' AND '" "PERFORM above_under_history || ' AND '" ;;
  row_of_main_that_a_branch_wrote_read_too)
    in_function read_sql 'CASE WHEN levels = 0 AND layer_id IS NOT NULL THEN storage.layer END, layer_id' 'NULL, NULL' ;;
  row_of_main_that_a_branch_of_a_branch_wrote_read_too)
    in_function read_sql "above_main := ' AND ' || rowbranch.is_inherited_sql(NULL, NULL, storage.layer, layer_id, NULL, false, main_key);" "above_main := '';" ;;
  row_from_the_history_that_a_branch_wrote_read_too)
    in_function read_sql "above_history := ' AND ' || rowbranch.is_inherited_sql(NULL, NULL, storage.layer, layer_id, NULL, false, history_key);" "above_history := '';" ;;
  row_of_the_parent_that_a_branch_wrote_read_too)
    in_function read_sql "above_under := ' AND ' || rowbranch.is_inherited_sql(NULL, NULL, storage.layer, layer_id, NULL, false, under_key);" "above_under := '';" ;;
  earlier_row_of_the_parent_that_a_branch_wrote_read_too)
    in_function read_sql "above_under_history := ' AND ' || rowbranch.is_inherited_sql(NULL, NULL, storage.layer, layer_id, NULL, false, under_history_key);" "above_under_history := '';" ;;
  table_under_a_branch_of_a_branch_read_past_the_pin_of_its_parent)
    in_function read_sql 'pins[levels + 1], false, main_key)' 'pins[1], false, main_key)' ;;
  history_under_a_branch_of_a_branch_read_past_the_pin_of_its_parent)
    in_function read_sql "rowbranch.after_pin_sql('h', 'born', pins[levels + 1])" "rowbranch.after_pin_sql('h', 'born', pins[1])" ;;
  layers_under_a_branch_read_in_the_opposite_order)
    in_function read_sql 'FOR level IN 1 .. levels LOOP' 'FOR level IN REVERSE levels .. 1 LOOP' ;;
  branch_of_a_branch_made_without_the_layers_under_its_parent)
    sed -i 's/^        layers_of_the_source := parent.layer || parent.layers_under;$/        layers_of_the_source := ARRAY[parent.layer];/' pg_rowbranch--0.2.sql
    grep -c '^        layers_of_the_source := ARRAY\[parent.layer\];$' pg_rowbranch--0.2.sql ;;
  branch_of_a_branch_made_without_the_pins_under_its_parent)
    sed -i 's/^        pins_of_the_source := parent.pin || parent.pins_under;$/        pins_of_the_source := ARRAY[parent.pin];/' pg_rowbranch--0.2.sql
    grep -c '^        pins_of_the_source := ARRAY\[parent.pin\];$' pg_rowbranch--0.2.sql ;;
  branch_made_from_a_branch_without_locking_it)
    in_function create_branch_body 'UPDATE rowbranch.branch_list b SET name = b.name WHERE b.name = create_branch_body.source RETURNING * INTO parent;' 'SELECT * INTO parent FROM rowbranch.branch_list b WHERE b.name = create_branch_body.source;' ;;
  branch_with_branches_made_from_it_dropped)
    sed -i 's/^    IF EXISTS (SELECT 1 FROM rowbranch.branch_list b WHERE b.source = branch) THEN$/    IF false AND branch IS NOT NULL THEN/' pg_rowbranch--0.2.sql
    grep -c '^    IF false AND branch IS NOT NULL THEN$' pg_rowbranch--0.2.sql ;;
  layer_read_from_above_emptied_with_a_branch_over_it)
    sed -i 's/WHERE b.layer = l.layer OR l.layer = ANY (b.layers_under)) LOOP$/WHERE b.layer = l.layer) LOOP/' pg_rowbranch--0.2.sql
    grep -c 'WHERE b.layer = l.layer) LOOP$' pg_rowbranch--0.2.sql ;;
  layer_of_a_branch_emptied_with_a_branch_over_it)
    sed -i 's/WHERE b.layer = l.layer OR l.layer = ANY (b.layers_under)) LOOP$/WHERE l.layer = ANY (b.layers_under)) LOOP/' pg_rowbranch--0.2.sql
    grep -c 'WHERE l.layer = ANY (b.layers_under)) LOOP$' pg_rowbranch--0.2.sql ;;
  pin_read_from_above_dropped_with_a_branch_over_it)
    in_function drop_what_no_branch_reads ' OR p.seq = ANY (b.pins_under)' '' ;;
  pin_of_a_branch_dropped_with_a_branch_over_it)
    in_function drop_what_no_branch_reads 'WHERE b.pin = p.seq OR p.seq' 'WHERE p.seq' ;;
  what_a_merged_branch_read_before_kept_after_its_merge)
    in_function merge_body 'drop_what_no_branch_reads(merged.layers_under, array_remove(merged.common_pin || (merged.pin || merged.pins_under), NULL))' 'drop_what_no_branch_reads('"'"'{}'"'"', '"'"'{}'"'"')' ;;
  what_a_dropped_branch_read_from_below_kept)
    in_function drop_branch_body 'drop_what_no_branch_reads(dropped.layer || dropped.layers_under, array_remove(dropped.common_pin || (dropped.pin || dropped.pins_under), NULL))' 'drop_what_no_branch_reads(ARRAY[dropped.layer], ARRAY[dropped.pin])' ;;
  branch_of_a_branch_merged_into_main)
    sed -i "s/^    PERFORM set_config('rowbranch.branch', merged.source, true);\$/    PERFORM set_config('rowbranch.branch', 'main'::text, true);/" pg_rowbranch--0.2.sql
    grep -c "^    PERFORM set_config('rowbranch.branch', 'main'::text, true);\$" pg_rowbranch--0.2.sql ;;
  layer_emptied_by_a_merge_with_a_branch_over_it)
    sed -i 's/^    IF EXISTS (SELECT 1 FROM rowbranch.branch_list b WHERE merged.layer = ANY (b.layers_under)) THEN$/    IF false AND merged.layer IS NOT NULL THEN/' pg_rowbranch--0.2.sql
    grep -c '^    IF false AND merged.layer IS NOT NULL THEN$' pg_rowbranch--0.2.sql ;;
  merged_branch_reads_its_parent_without_the_layers_under_it)
    sed -i 's/ELSE parent.layer || parent.layers_under END,$/ELSE ARRAY[parent.layer] END,/' pg_rowbranch--0.2.sql
    grep -c 'ELSE ARRAY\[parent.layer\] END,$' pg_rowbranch--0.2.sql ;;
  merged_branch_reads_its_parent_without_the_pins_under_it)
    in_function merge_body 'ELSE parent.pin || parent.pins_under END' 'ELSE ARRAY[parent.pin] END' ;;
  null_under_a_branch_of_a_branch_looked_for_in_the_table_alone)
    in_function refuse_null_at_a_pin 'branch.layers_under, branch.pins_under,' "'{}', '{}'," ;;
  rows_claimed_by_a_branch_of_a_branch_from_the_table_alone)
    sed -i "/^CREATE FUNCTION rowbranch.claim_of_reached_rows_sql(/,/^\\\$\\\$;/s/written.layers_under, written.pins_under), key_columns,\$/'{}', '{}'), key_columns,/" pg_rowbranch--0.2.sql
    grep -c "'{}', '{}'), key_columns,\$" pg_rowbranch--0.2.sql ;;
  given_keys_claimed_by_a_branch_of_a_branch_from_the_table_alone)
    sed -i "s/written.layers_under, written.pins_under), key_columns, inherited_columns, same_key,\$/'{}', '{}'), key_columns, inherited_columns, same_key,/" pg_rowbranch--0.2.sql
    grep -c "'{}', '{}'), key_columns, inherited_columns, same_key,\$" pg_rowbranch--0.2.sql ;;
  duplicate_of_a_key_of_the_parent_taken_by_a_branch_of_a_branch)
    sed -i "s/^    inherited_read := rowbranch.read_sql(tbl, written.pin, written.layer, false, written.layers_under, written.pins_under);\$/    inherited_read := rowbranch.read_sql(tbl, written.pin, written.layer, false, '{}', '{}');/" pg_rowbranch--0.2.sql
    grep -c "^    inherited_read := rowbranch.read_sql(tbl, written.pin, written.layer, false, '{}', '{}');\$" pg_rowbranch--0.2.sql ;;
  base_of_a_branch_of_a_branch_read_from_the_table_alone)
    in_function common_point_sql 'THEN rowbranch.read_sql(tbl, of_branch.pin, NULL, true, of_branch.layers_under, of_branch.pins_under)' 'THEN rowbranch.read_sql(tbl, of_branch.pin, NULL)' ;;
  branch_of_a_branch_read_without_the_layers_under_it)
    sed -i "s/^                              read_branch.layers_under, read_branch.pins_under);\$/                              '{}', '{}');/" pg_rowbranch--0.2.sql
    grep -c "^                              '{}', '{}');\$" pg_rowbranch--0.2.sql ;;
  conflicts_of_a_branch_of_a_branch_looked_for_in_main)
    in_function changes_sql 'WHEN changed.source <> '"'"'main'"'"' THEN format('"'"'(%s)'"'"', rowbranch.branch_sql(tbl, changed.source)) END);' 'ELSE tbl::text END);' ;;
  branch_dropped_without_locking_the_branches_beside_it)
    sed -i 's/^    PERFORM rowbranch.lock_branches_of_one_branch_of_main(branch);$/    PERFORM 1;/' pg_rowbranch--0.2.sql
    grep -c '^    PERFORM 1;$' pg_rowbranch--0.2.sql ;;
  branch_merged_without_locking_the_branches_beside_it)
    in_function take_from_branch '    PERFORM rowbranch.lock_branches_of_one_branch_of_main(take_from_branch.branch);' '    PERFORM 1;' ;;
  branches_beside_locked_by_the_row_of_the_branch_itself)
    sed -i "s/^        SELECT line.name INTO first_under_main FROM line WHERE line.source = 'main';\$/        SELECT line.name INTO first_under_main FROM line WHERE line.name = branch;/" pg_rowbranch--0.2.sql
    grep -c '^        SELECT line.name INTO first_under_main FROM line WHERE line.name = branch;$' pg_rowbranch--0.2.sql ;;
  merged_branch_keeps_the_pins_it_read_under_it)
    in_function merge_body 'ELSE parent.pin || parent.pins_under END' 'ELSE b.pins_under END' ;;
  pins_a_merged_branch_read_under_it_kept_after_its_merge)
    in_function merge_body 'array_remove(merged.common_pin || (merged.pin || merged.pins_under), NULL)' 'ARRAY[merged.pin]' ;;
  layers_a_merged_branch_read_under_it_kept_after_its_merge)
    in_function merge_body 'drop_what_no_branch_reads(merged.layers_under,' 'drop_what_no_branch_reads('"'"'{}'"'"',' ;;
  plans_kept_after_a_merge_moved_the_layer)
    sed -i 's/^        PERFORM rowbranch.forget_plans(e.layer) FROM rowbranch.enabled e;$/        PERFORM 1;/' pg_rowbranch--0.2.sql
    grep -c '^        PERFORM 1;$' pg_rowbranch--0.2.sql ;;
  view_of_a_moved_layer_not_bound)
    in_function merge_body 'PERFORM rowbranch.bind_to_table(format('"'"'rowbranch.branch_%s'"'"', new_layer)::regclass, '"'"'rowbranch.branch_list'"'"'::regclass);' 'PERFORM 1;' ;;
  relations_beside_not_given_to_a_new_owner_of_the_table)
    sed -i 's/^    PERFORM rowbranch.give_to_the_owner_of(e.relid, beside.relid)$/    PERFORM 1/' pg_rowbranch--0.2.sql
    grep -c '^    PERFORM 1$' pg_rowbranch--0.2.sql ;;
  owner_of_the_schema_without_rights_on_what_it_gave_away)
    sed -i "s/^    EXECUTE format('GRANT ALL ON TABLE %s TO %s', beside, .*\$/    PERFORM 1;/" pg_rowbranch--0.2.sql
    grep -c '^    PERFORM 1;$' pg_rowbranch--0.2.sql ;;
  schema_of_the_relations_beside_open_to_every_role)
    sed -i 's/^CREATE SCHEMA rowbranch_storage;$/CREATE SCHEMA rowbranch_storage; GRANT USAGE ON SCHEMA rowbranch_storage TO PUBLIC;/' pg_rowbranch--0.2.sql
    grep -c 'GRANT USAGE ON SCHEMA rowbranch_storage TO PUBLIC;$' pg_rowbranch--0.2.sql ;;
  texts_run_without_asking_for_the_schema_of_a_table)
    sed -i 's/^\t\t\telse if (OidIsValid(own->role_to_run_as) \&\& own->table_reads != READS_PAST_RIGHTS \&\&$/\t\t\telse if (false \&\&/' src/routing.c
    grep -c 'else if (false &&$' src/routing.c ;;
  copy_of_a_unique_index_left_plain)
    sed -i 's/^\tif (unique_among_live_rows)$/\tif (false)/' src/storage.c
    grep -c '^	if (false)$' src/storage.c ;;
  dead_rows_hold_their_values)
    sed -i 's/^\t\tList	   \*conditions = list_make1(makeBoolExpr(NOT_EXPR, .*$/\t\tList	   *conditions = NIL;/' src/storage.c
    grep -c '^		List	   \*conditions = NIL;$' src/storage.c ;;
  copy_of_a_unique_index_without_its_predicate)
    sed -i 's/^\t\t\tconditions = lappend(conditions, copy->whereClause);$/\t\t\t(void) conditions;/' src/storage.c
    grep -c '^			(void) conditions;$' src/storage.c ;;
  copy_of_a_unique_index_that_tells_nulls_apart)
    sed -i 's/^\tcopy->iswithoutoverlaps = false;$/\tcopy->iswithoutoverlaps = copy->nulls_not_distinct = false;/' src/storage.c
    grep -c '^	copy->iswithoutoverlaps = copy->nulls_not_distinct = false;$' src/storage.c ;;
  copies_beside_keep_the_predicate)
    OLD='	if (for_writes && condition_of_the_index != NULL)' NEW='	if (condition_of_the_index != NULL)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  expressions_of_a_copy_read_the_places_of_the_table)
    sed -i 's/^\t\tplaces->attnums\[place\] = place + 1 + fixed_columns;$/\t\tplaces->attnums[place] = place + 1 + fixed_columns * 0;/' src/storage.c
    grep -c 'place + 1 + fixed_columns \* 0;$' src/storage.c ;;
  unique_copy_behind_a_concurrent_statement_made_without_asking)
    sed -i 's/^\t\telse if (one->unique_among_live_rows)$/\t\telse if (false)/' src/storage.c
    grep -c '^		else if (false)$' src/storage.c ;;
  inherited_values_not_checked_on_insert)
    sed -i 's/^\t\thold_unique_values(write, layer_write, context);$/\t\t(void) hold_unique_values;/' src/routing.c
    grep -c '^		(void) hold_unique_values;$' src/routing.c ;;
  inherited_values_not_checked_on_update)
    sed -i 's/^\t\t\thold_unique_values(write, layer_write, context);$/\t\t\t(void) hold_unique_values;/' src/routing.c
    grep -c '^			(void) hold_unique_values;$' src/routing.c ;;
  inherited_values_not_checked_for_moved_rows)
    sed -i 's/^\thold_unique_values(put, put, context);$/\t(void) hold_unique_values;/' src/routing.c
    grep -c '^	(void) hold_unique_values;$' src/routing.c ;;
  inherited_values_checked_ahead_of_the_write)
    sed -i 's/^\t\tvalue_is_free->kind = WCO_VIEW_CHECK;$/\t\tvalue_is_free->kind = WCO_RLS_INSERT_CHECK;/' src/routing.c
    grep -c '^		value_is_free->kind = WCO_RLS_INSERT_CHECK;$' src/routing.c ;;
  every_update_checked_against_every_unique_index)
    OLD='	if (write->commandType == CMD_UPDATE)
		return assigns_column_of(write->targetList, index_oid);
' NEW='	if (write->commandType == CMD_UPDATE)
		return true;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  update_of_a_column_under_an_expression_not_checked)
    sed -i 's/^\tpull_varattnos((Node \*) RelationGetIndexExpressions(held_by), 1, \&read_attnos);$/\t(void) RelationGetIndexExpressions;/' src/routing.c
    grep -c '^	(void) RelationGetIndexExpressions;$' src/routing.c ;;
  update_of_a_column_under_a_predicate_not_checked)
    sed -i 's/^\tpull_varattnos((Node \*) RelationGetIndexPredicate(held_by), 1, \&read_attnos);$/\t(void) RelationGetIndexPredicate;/' src/routing.c
    grep -c '^	(void) RelationGetIndexPredicate;$' src/routing.c ;;
  update_under_a_generated_column_not_checked)
    sed -i "s/^\t\tif (attno > 0 \&\& get_attgenerated(held_by->rd_index->indrelid, attno) != '\\\\0')\$/\t\tif (false)/" src/routing.c
    grep -c '^		if (false)$' src/routing.c ;;
  not_null_of_the_layer_raised_as_it_is)
    sed -i 's/^\t\traise_not_null_of_the_table(raised, holder->eref->colnames, holder->relid, query_desc->estate);$/\t\t(void) raise_not_null_of_the_table;/' src/routing.c
    grep -c '^		(void) raise_not_null_of_the_table;$' src/routing.c ;;
  row_put_on_a_branch_shown_to_a_role_that_cannot_read_the_table)
    OLD='if (raised->detail == NULL || !may_read_the_whole_table(table_oid))' NEW='if (raised->detail == NULL)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  failing_row_looked_for_where_none_was_shown)
    OLD='if (raised->detail == NULL || !may_read_the_whole_table(table_oid))' NEW='if (!may_read_the_whole_table(table_oid))' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  failing_row_of_a_check_looked_for_by_a_null)
    OLD='row = raised->sqlerrcode == ERRCODE_CHECK_VIOLATION ? GetPerTupleExprContext(estate)->ecxt_scantuple : row_with_a_null_in(raised, estate);' NEW='row = raised->column_name ? row_with_a_null_in(raised, estate) : NULL;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  failing_row_that_was_not_found_shown)
    OLD='	if (row == NULL)
		return NULL;
	return without_leading_values(psprintf(' NEW='	return without_leading_values(psprintf(' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  failing_row_of_an_upsert_not_found)
    OLD='written->ri_onConflict ? written->ri_onConflict->oc_ProjSlot : NULL' NEW='NULL' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  failing_row_looked_for_in_every_table_written)
    OLD='		if (strcmp(RelationGetRelationName(written->ri_RelationDesc), raised->table_name) != 0)
			continue;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  failing_row_shown_without_a_null_in_it)
    OLD='if (!TupIsNull(rows[nth]) && slot_attisnull(rows[nth], get_attnum(RelationGetRelid(written->ri_RelationDesc), raised->column_name)))' NEW='if (!TupIsNull(rows[nth]))' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  row_put_on_a_branch_shown_under_row_security)
    sed -i 's/^\t\tcheck_enable_rls(table_oid, InvalidOid, true) != RLS_ENABLED;$/\t\ttrue;/' src/routing.c
    grep -c '^		true;$' src/routing.c ;;
  row_put_on_a_branch_kept_from_a_role_that_reads_the_table)
    sed -i 's/^\treturn pg_class_aclcheck(table_oid, GetUserId(), ACL_SELECT) == ACLCHECK_OK \&\&$/\treturn false \&\&/' src/routing.c
    grep -c '^	return false &&$' src/routing.c ;;
  check_of_a_view_raised_with_the_row_put_on_a_branch)
    sed -i 's/^\traise_view_checks_without_the_row(write);$/\t(void) raise_view_checks_without_the_row;/' src/routing.c
    grep -c '^	(void) raise_view_checks_without_the_row;$' src/routing.c ;;
  check_of_a_view_that_has_no_condition_wrapped)
    sed -i 's/^\t\tif (check->kind != WCO_VIEW_CHECK || check->qual == NULL)$/\t\tif (check->kind != WCO_VIEW_CHECK || false)/' src/routing.c
    grep -c '^		if (check->kind != WCO_VIEW_CHECK || false)$' src/routing.c ;;
  check_of_a_view_raised_with_the_row_an_insert_put_on_a_branch)
    sed -i 's/^\traise_view_checks_without_the_row(write);$/\tif (write->commandType == CMD_UPDATE) raise_view_checks_without_the_row(write);/' src/routing.c
    grep -c '^	if (write->commandType == CMD_UPDATE) raise_view_checks_without_the_row(write);$' src/routing.c ;;
  check_of_a_view_raised_for_a_row_the_view_holds)
    sed -i 's/^\t\twhen_held->expr = (Expr \*) check->qual;$/\t\twhen_held->expr = (Expr *) makeBoolConst(false, false);/' src/routing.c
    grep -c '^		when_held->expr = (Expr \*) makeBoolConst(false, false);$' src/routing.c ;;
  errors_at_the_end_of_a_statement_raised_as_of_the_layer)
    sed -i 's/^\t\tfinish_with_the_errors_of_the_table(query_desc);$/\t\tstandard_ExecutorFinish(query_desc);/' src/routing.c
    grep -c '^		standard_ExecutorFinish(query_desc);$' src/routing.c ;;
  duplicate_of_the_layer_raised_as_it_is)
    sed -i 's/^\t\traise_unique_of_the_table(raised, holder->eref->colnames, holder->relid);$/\t\t(void) raise_unique_of_the_table;/' src/routing.c
    grep -c '^		(void) raise_unique_of_the_table;$' src/routing.c ;;
  duplicate_of_the_layer_shown_with_its_layer)
    sed -i 's/^\t\t\tdetail = without_leading_values(without_leading_values(detail, "=(", 1), "(", 1);$/\t\t\t(void) without_leading_values;/' src/routing.c
    grep -c '^			(void) without_leading_values;$' src/routing.c ;;
  failing_row_shown_with_the_columns_of_the_layer)
    OLD=', row->tts_tupleDescriptor, NULL, 64)),
								  "(", LAYER_FIXED_COLUMNS);' NEW=', row->tts_tupleDescriptor, NULL, 64)),
								  "(", 0);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  value_refused_for_a_row_outside_the_predicate)
    in_function rows_met_by_a_value_sql "' AND ', 'rb_new.rb_in'," "' AND ', 'true'," ;;
  inherited_row_outside_the_predicate_holds_its_value)
    OLD='	if (for_writes && condition_of_the_index != NULL)' NEW='	if (false && condition_of_the_index != NULL)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  nulls_of_inherited_rows_told_apart)
    OLD='                                  WHEN i.indnullsnotdistinct
                                  THEN '\''(' NEW='                                  WHEN false
                                  THEN '\''(' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  nulls_as_one_value_compared_without_an_index)
    sed -i "s/THEN '(rowbranch.same_value(rb_inherited.rb_v%1\$s, rb_new.rb_v%1\$s) OR (rb_inherited.rb_v%1\$s IS NULL AND rb_new.rb_v%1\$s IS NULL))'\$/THEN 'rb_inherited.rb_v%1\$s IS NOT DISTINCT FROM rb_new.rb_v%1\$s'/" pg_rowbranch--0.2.sql
    grep -c "THEN 'rb_inherited.rb_v%1\$s IS NOT DISTINCT FROM rb_new.rb_v%1\$s'\$" pg_rowbranch--0.2.sql ;;
  values_compared_ahead_of_the_predicate)
    sed -i 's/ PARALLEL SAFE COST 1000 SUPPORT rowbranch.same_value_support AS / PARALLEL SAFE SUPPORT rowbranch.same_value_support AS /' pg_rowbranch--0.2.sql
    grep -c ' PARALLEL SAFE SUPPORT rowbranch.same_value_support AS ' pg_rowbranch--0.2.sql ;;
  values_compared_without_reading_an_index)
    sed -i 's/ PARALLEL SAFE COST 1000 SUPPORT rowbranch.same_value_support AS / PARALLEL SAFE COST 1000 AS /' pg_rowbranch--0.2.sql
    grep -c ' PARALLEL SAFE COST 1000 AS ' pg_rowbranch--0.2.sql ;;
  values_compared_through_an_index_without_equality)
    sed -i 's/^\tif (!OidIsValid(equality) || asked->index->relam != BTREE_AM_OID ||$/\tif (asked->index->relam != BTREE_AM_OID ||/' src/keys.c
    grep -c '^	if (asked->index->relam != BTREE_AM_OID ||$' src/keys.c ;;
  values_compared_through_an_index_that_is_not_a_btree)
    sed -i 's/^\tif (!OidIsValid(equality) || asked->index->relam != BTREE_AM_OID ||$/\tif (!OidIsValid(equality) ||/' src/keys.c
    grep -c '^	if (!OidIsValid(equality) ||$' src/keys.c ;;
  values_compared_through_an_index_of_another_collation)
    sed -i 's/^\t\t(OidIsValid(asked->indexcollation) \&\& asked->indexcollation != call->inputcollid) ||$/\t\tfalse ||/' src/keys.c
    grep -c '^		false ||$' src/keys.c ;;
  values_compared_through_an_index_with_a_column_of_its_table)
    sed -i 's/^\t\tbms_is_member(asked->index->rel->relid, pull_varnos(asked->root, other)) || contain_volatile_functions(other))$/\t\tcontain_volatile_functions(other))/' src/keys.c
    grep -c '^		contain_volatile_functions(other))$' src/keys.c ;;
  values_compared_through_an_index_with_a_volatile_value)
    sed -i 's/^\t\tbms_is_member(asked->index->rel->relid, pull_varnos(asked->root, other)) || contain_volatile_functions(other))$/\t\tbms_is_member(asked->index->rel->relid, pull_varnos(asked->root, other)))/' src/keys.c
    grep -c '^		bms_is_member(asked->index->rel->relid, pull_varnos(asked->root, other)))$' src/keys.c ;;
  unique_index_asks_the_branches_about_rows_outside_its_predicate)
    in_function refuse_values_held_twice 'rowbranch.held_values_sql(held_by, true),
                                                  rowbranch' 'rowbranch.held_values_sql(held_by, false),
                                                  rowbranch' ;;
  duplicate_raised_under_the_search_path_of_the_session)
    OLD='existing text[], key_names text) RETURNS boolean
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS' NEW='existing text[], key_names text) RETURNS boolean
LANGUAGE plpgsql AS' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  primary_key_without_overlaps_not_held)
    in_function copies_wanted '(NOT i.indisprimary OR i.indisexclusion)' 'NOT i.indisprimary' ;;
  constraint_without_overlaps_held_as_a_unique_index)
    OLD='(i.indisunique AND NOT i.indisexclusion OR' NEW='(i.indisunique OR' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  unique_constraint_without_overlaps_not_held)
    in_function copies_wanted 'k.conexclop IS NOT NULL' "k.contype = 'p'" ;;
  key_without_overlaps_that_can_be_deferred_held)
    in_function copies_wanted ' AND NOT k.condeferrable' '' ;;
  key_without_overlaps_refused_for_a_type_that_is_not_of_postgresql)
    OLD='	if (held->indisunique && held->indisexclusion)' NEW='	if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  key_without_overlaps_refused_for_a_class_of_an_extension)
    OLD='classes->values[place], held->indisexclusion)' NEW='classes->values[place], held->indisexclusion && !held->indisunique)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  key_without_overlaps_under_a_class_of_nobody_taken_as_held)
    OLD='		if (!is_known_object(OperatorClassRelationId' NEW='		if (!(held->indisunique && held->indisexclusion) && !is_known_object(OperatorClassRelationId' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  copy_of_a_primary_key_made_as_one)
    OLD='	copy->primary = false;' NEW='	(void) copy->primary;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  copy_over_periods_made_unique)
    OLD='copy->unique = copy->unique && !index_of_the_table->rd_index->indisexclusion;' NEW='(void) copy->unique;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  key_without_overlaps_that_can_be_deferred_refused)
    in_function keys_over_periods_not_held ' AND i.indimmediate' '' ;;
  key_without_overlaps_dropped_meanwhile_taken_as_not_held)
    in_function keys_over_periods_not_held 'pg_relation_filenode(i.indexrelid) IS NOT NULL' 'true' ;;
  key_without_overlaps_not_held_taken_at_enable)
    in_function enable_body 'IF key_not_held IS NOT NULL THEN' 'IF false THEN' ;;
  key_without_overlaps_not_held_taken_by_an_enabled_table)
    in_function bring_in_step '    SELECT * INTO not_held FROM rowbranch.keys_over_periods_not_held(ARRAY(SELECT e.relid FROM unnest(tables) e));
    IF FOUND THEN' '    IF false THEN' ;;
  same_key_without_overlaps_refused_as_a_duplicate)
    in_function taken_value 'IF held.excludes THEN' 'IF false THEN' ;;
  empty_period_taken_on_a_branch)
    in_function free_values_sql "THEN format(' WHEN (SELECT isempty(" "THEN format(' WHEN false AND (SELECT isempty(" ;;
  empty_periods_of_one_key_refused_as_a_conflict)
    in_function taken_value 'IF held.is_empty THEN' 'IF false THEN' ;;
  empty_period_of_a_branch_not_asked_about)
    in_function refuse_values_held_twice 'IF held.is_empty IS NOT NULL THEN' 'IF false THEN' ;;
  conflict_target_over_periods_asked_as_a_key)
    OLD='met.is_the_key && is_over_periods(key_index) ? indexes : ' NEW='false && is_over_periods(key_index) ? indexes : ' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  periods_compared_by_no_operator)
    in_function same_values_sql 'c.conexclop IS NOT NULL' "c.contype = 'x'" ;;
  nulls_of_a_key_over_periods_told_apart)
    in_function rows_of_same_values_sql 'WHEN i.indisexclusion AND i.indnullsnotdistinct' 'WHEN false' ;;
  nulls_of_a_key_over_periods_told_apart_in_the_rows_of_a_branch)
    in_function refuse_values_held_twice 'rowbranch.same_values_sql(held_by)' 'rowbranch.same_values_sql(held_by, false)' ;;
  nulls_of_an_enum_in_a_key_over_periods_told_apart)
    in_function same_values_sql 'WHEN i.indnullsnotdistinct AND null_excludes_null AND o.oid' 'WHEN false AND o.oid' ;;
  nulls_looked_up_with_every_key_over_periods)
    in_function rows_of_same_values_sql 'rowbranch.same_values_sql(held_by, false)' 'rowbranch.same_values_sql(held_by)' ;;
  nulls_looked_up_for_a_key_over_periods_without_one)
    in_function rows_of_same_values_sql 'num_nulls(%2$s) > 0 AND ' '' ;;
  null_not_named_in_a_key_over_periods)
    in_function free_values_sql 'CASE WHEN num_nulls(rb_new.rb_v%1$s) = 0 THEN concat(rb_new.rb_v%1$s) END' 'concat(rb_new.rb_v%1$s)' ;;
  null_not_named_in_the_key_over_periods_in_the_way)
    in_function free_values_sql 'CASE WHEN num_nulls(rb_inherited.rb_v%1$s) = 0 THEN concat(rb_inherited.rb_v%1$s) END' 'concat(rb_inherited.rb_v%1$s)' ;;
  null_not_named_in_a_key_over_periods_of_a_branch)
    in_function refuse_values_held_twice " ELSE ''null'' END" ' END' ;;
  values_compared_without_the_collation_of_the_index)
    sed -i "s/^                                     (SELECT format(' COLLATE %I.%I', n.nspname, c.collname)\$/                                     (SELECT ''::text/" pg_rowbranch--0.2.sql
    grep -c "^                                     (SELECT ''::text\$" pg_rowbranch--0.2.sql ;;
  key_shown_to_a_role_under_row_security)
    sed -i 's/^           NOT row_security_active(t.oid)$/           true/' pg_rowbranch--0.2.sql
    grep -c '^           true$' pg_rowbranch--0.2.sql ;;
  key_shown_to_a_role_that_cannot_read_the_table)
    sed -i "s/^           AND (has_table_privilege(t.oid, 'SELECT')\$/           AND (true/" pg_rowbranch--0.2.sql
    grep -c '^           AND (true$' pg_rowbranch--0.2.sql ;;
  constraint_that_can_be_deferred_held_at_once)
    in_function free_values_sql ' AND (i.indimmediate OR read_for_deferrable_ones IS NOT NULL)' '' ;;
  constraint_that_can_be_deferred_not_asked_about)
    in_function layer_triggers_wanted 't.tgconstrindid <> 0 AND t.tgfoid' 'false AND t.tgfoid' ;;
  constraint_that_can_be_deferred_not_asked_about_under_another_key)
    in_function layer_triggers_wanted ' OR t.tgfoid = '"'"'unique_key_recheck'"'"'::regproc' '' ;;
  constraint_that_can_be_deferred_not_asked_about_by_merge_from)
    in_function take_from_source ', with_deferrable_ones => true' '' ;;
  deferrable_values_among_the_rows_of_the_branch_taken_by_merge_from)
    in_function refuse_values_inherited_too 'refuse_values_inherited_too.layer, true, layers_under' 'refuse_values_inherited_too.layer, false, layers_under' ;;
  exclusion_that_can_be_deferred_not_asked_about_by_merge_from)
    in_function free_values_sql 'asked_of.read), asked_of.another_row)' 'inherited_read), asked_of.another_row)' ;;
  exclusion_that_can_be_deferred_met_by_the_row_itself)
    in_function free_values_sql 'asked_of.read), asked_of.another_row)' 'asked_of.read))' ;;
  exclusion_with_a_predicate_that_can_be_deferred_not_asked_about_by_merge_from)
    in_function free_values_sql 'asked_of.read), asked_of.layers,' 'inherited_read), asked_of.layers,' ;;
  exclusion_with_a_predicate_that_can_be_deferred_met_by_the_row_itself)
    in_function free_values_sql "AS rb_one', asked_of.another_row)" "AS rb_one')" ;;
  copy_of_a_deferrable_constraint_compares_a_domain_of_an_enum)
    sed -i 's/rd_opcintype\[place\] == ANYENUMOID)$/rd_opcintype[place] == InvalidOid)/' src/storage.c
    grep -c 'rd_opcintype\[place\] == InvalidOid)$' src/storage.c ;;
  copy_of_a_deferrable_constraint_printed_without_its_cast)
    sed -i 's/collation_oid, COERCE_EXPLICIT_CAST, -1, false);$/collation_oid, COERCE_IMPLICIT_CAST, -1, false);/' src/storage.c
    grep -c 'collation_oid, COERCE_IMPLICIT_CAST, -1, false);$' src/storage.c ;;
  deferrable_values_with_nulls_compared_with_every_row_of_the_branch)
    in_function same_values_sql 'ARRAY[rb_inherited.rb_v%1$s] OPERATOR(pg_catalog.=) ARRAY[rb_new.rb_v%1$s]' 'true' ;;
  copy_of_a_deferrable_constraint_named_as_the_others)
    in_function copies_wanted 'AND NOT i.indimmediate THEN '"'"'deferrable'"'"'' 'AND NOT i.indimmediate THEN NULL' ;;
  copy_of_a_deferrable_constraint_asks_by_itself)
    sed -i 's/^\t\trowbranch_leave_rechecks_to_the_relay(beside_oid);$/\t\t(void) is_deferrable;/' src/storage.c
    grep -c '^		(void) is_deferrable;$' src/storage.c ;;
  copy_of_a_deferrable_constraint_asks_by_itself_after_a_change_of_type)
    sed -i 's/^\trowbranch_leave_rechecks_to_the_relay(beside_oid);$/\t(void) caller_context;/' src/storage.c
    grep -c '^	(void) caller_context;$' src/storage.c ;;
  copy_of_a_deferrable_constraint_asks_by_itself_after_a_change_of_two_types)
    OLD='	rowbranch_leave_rechecks_to_the_relay(beside_oid);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  keys_compared_by_their_first_character)
    perl -0pi -e 's/(left|right)_type\.typtype = \x27p\x27 THEN \x27\x27 ELSE format\(\x27::%s\.%I\x27, \w+\.typnamespace::regnamespace, \w+\.typname\)/$places++; "$1_type.typtype = \x27p\x27 THEN \x27\x27 ELSE \x27::\x27 || $1_type.oid::regtype"/ge; print STDOUT $places == 2 ? 1 : 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  key_not_cast_where_the_types_agree)
    perl -0pi -e 's/(left|right)_type\.typtype = \x27p\x27 THEN/$places++; "$1_type.typtype = \x27p\x27 OR $1_type.oid = " . ($1 eq "left" ? "there" : "here") . ".atttypid THEN"/ge; print STDOUT $places == 2 ? 1 : 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  storage_dropped_meanwhile_taken_for_rows)
    in_function refuse_rows_that_break_a_key 'IF pg_relation_size(storage.layer) > 0 OR pg_relation_size(storage.history) > 0 THEN' 'IF (pg_relation_size(storage.layer) > 0 OR pg_relation_size(storage.history) > 0) IS NOT false THEN' ;;
  copy_of_a_deferrable_constraint_takes_null_for_an_empty_array)
    sed -i 's/^\tforeach_node(IndexElem, element, nulls_apart)$/\tforeach_node(IndexElem, element, (List *) NIL)/' src/storage.c
    grep -c '^	foreach_node(IndexElem, element, (List \*) NIL)$' src/storage.c ;;
  copy_of_a_deferrable_constraint_tells_nulls_apart)
    sed -i 's/^\t\tif (copy->nulls_not_distinct)$/\t\tif (false)/' src/storage.c
    grep -c '^		if (false)$' src/storage.c ;;
  do_nothing_passes_over_deferrable_constraints)
    sed -i 's/foreach(cell, met->is_every_index ? RelationGetIndexList(table) : list_difference_oid(met->other_indexes, held))$/foreach(cell, list_difference_oid(met->other_indexes, held))/' src/routing.c
    grep -c '^	foreach(cell, list_difference_oid(met->other_indexes, held))$' src/routing.c ;;
  branch_made_of_values_left_to_the_commit)
    in_function create_branch_body 'PERFORM rowbranch.refuse_values_left_to_the_commit(create_branch_body.branch);' '' ;;
  branch_goes_on_from_values_left_to_the_commit)
    in_function merge_body 'PERFORM rowbranch.refuse_values_left_to_the_commit(merged.name);' '' ;;
  values_left_to_the_commit_taken_by_a_branch)
    in_function take_from_source 'PERFORM rowbranch.refuse_values_left_to_the_commit(taker.name);' '' ;;
  deferrable_values_of_open_transactions_passed_over)
    sed -i 's/^\twait_for_the_others(/\tif (false)\n\t\twait_for_the_others(/' src/deferred.c
    grep -c '^		wait_for_the_others(' src/deferred.c ;;
  deferrable_values_of_open_transactions_not_met)
    sed -i 's/^\tif (place >= 0 \&\& meets_another(/\tif (false \&\& meets_another(/' src/deferred.c
    grep -c '^	if (false && meets_another(' src/deferred.c ;;
  deferrable_values_that_meet_none_left_to_the_commit)
    sed -i 's/^\treturn rowbranch_statement.writes == KEYS_ARE_MOVED || /\treturn true || /' src/deferred.c
    grep -c '^	return true || ' src/deferred.c ;;
  deferrable_values_asked_about_while_keys_move)
    sed -i 's/^\treturn rowbranch_statement.writes == KEYS_ARE_MOVED || /\treturn /' src/deferred.c
    grep -c '^	return holds_a_value_twice(table, watched' src/deferred.c ;;
  deferrable_value_forgotten_when_its_row_changes_again)
    sed -i 's/if (old_row != NULL && !is_written_by_this_transaction(written_rows->ecxt_innertuple) && !is_changed/if (old_row != NULL \&\& !is_changed/' src/deferred.c
    grep -c 'if (old_row != NULL && !is_changed' src/deferred.c ;;
  deferrable_values_asked_at_the_snapshot_of_the_transaction)
    sed -i 's/SPI_execute_snapshot(question->plan, &row, NULL, GetLatestSnapshot()/SPI_execute_snapshot(question->plan, \&row, NULL, GetTransactionSnapshot()/' src/deferred.c
    grep -c 'question->plan, &row, NULL, GetTransactionSnapshot()' src/deferred.c ;;
  question_about_a_value_kept_for_another_role)
    sed -i 's/^\t\t(!source->dependsOnRLS || .*$/\t\ttrue;/' src/actions.c
    grep -c '^		true;$' src/actions.c ;;
  deferrable_value_asked_about_in_a_layer_left_behind)
    sed -i 's/if (event->is_of_a_layer_left_behind || !table_tuple/if (!table_tuple/' src/deferred.c
    grep -c '^	if (!table_tuple_satisfies_snapshot(event->layer, event->new_layer_row' src/deferred.c ;;
  deferrable_values_that_only_look_alike_in_the_index_met)
    sed -i 's/if (scan->xs_recheck \&\& !is_same_value(/if (false \&\& !is_same_value(/' src/deferred.c
    grep -c 'if (false && !is_same_value(' src/deferred.c ;;
  unique_copy_of_an_index_that_fills_the_keys)
    in_function copies_wanted "< current_setting('max_index_keys')::integer" '< 100' ;;
  copy_of_a_deferrable_constraint_with_more_columns_than_an_index_takes)
    in_function columns_of_a_copy ' AND t.typarray = 0)' ' AND false)' ;;
  copy_of_a_deferrable_constraint_counts_included_arrays_twice)
    in_function columns_of_a_copy '(held_by.indkey::smallint[])[0:held_by.indnkeyatts - 1]' 'held_by.indkey::smallint[]' ;;
  constraint_loses_its_copy_beside_a_branch)
    OLD='		rowbranch_note_an_index_made_again(object_oid);' NEW='		(void) object_oid;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  constraint_dropped_by_the_statement_taken_for_one_that_loses_its_copy)
    OLD='(((ObjectAccessDrop *) argument)->dropflags & PERFORM_DELETION_INTERNAL) != 0' NEW='argument != NULL' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  constraint_loses_its_copy_when_its_rows_are_written_again)
    OLD='		note_a_copy_dropped(copy.objectId);' NEW='		(void) note_a_copy_dropped;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  constraint_loses_its_copy_refused_without_a_branch)
    OLD='		if (!is_a_branch_there())' NEW='		if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  constraint_no_branch_keeps_taken_for_one_that_loses_its_copy)
    OLD='OidIsValid(get_relname_relid(copy_name, get_namespace_oid("rowbranch_storage", false)))' NEW='copy_name[0] != 0' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  unique_index_loses_its_copy_to_the_constraint_made_of_it)
    OLD='	note_the_indexes_made_deferrable(alter);' NEW='	(void) note_the_indexes_made_deferrable;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  index_made_again_never_found)
    OLD='		rowbranch_note_an_index_that_is_back(object_oid);' NEW='		(void) object_oid;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  index_made_again_looked_for_by_the_name_another_session_gave_it)
    OLD='index->name = name_given_again(index_oid);' NEW='index->name = false ? name_given_again(index_oid) : get_rel_name(index_oid);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  index_of_an_event_trigger_taken_for_the_one_made_again)
    OLD='!OidIsValid(index->index_oid) && RelationGetNamespace' NEW='RelationGetNamespace' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  index_of_another_schema_taken_for_the_one_made_again)
    OLD='RelationGetNamespace(made) == get_rel_namespace(index->table_oid) &&' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  index_of_another_name_taken_for_the_one_made_again)
    OLD='strcmp(RelationGetRelationName(made), index->name) == 0' NEW='true' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  index_made_again_inside_an_event_trigger_not_asked_about)
    OLD='!is_noted_around_the_statement(index_oid) && ' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  index_made_again_two_statements_inside_an_event_trigger_not_asked_about)
    OLD='list_concat_copy(rowbranch_rewrite.made_again, rowbranch_rewrite.made_again_around)' NEW='rowbranch_rewrite.made_again' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  index_made_again_by_reindex_noted)
    OLD='rowbranch_rewrite.is_an_alter ? note_an_index(index_oid, NULL) : NULL' NEW='note_an_index(index_oid, NULL)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  index_an_event_trigger_drops_taken_for_a_lost_one)
    in_function what_copies_are_lost_to ' OR (one.index_oid <> 0 AND i.indexrelid IS NULL)' '' ;;
  index_that_is_not_found_again_let_go)
    in_function what_copies_are_lost_to 'one.index_oid <> 0 AND ' '' ;;
  index_asked_about_behind_the_end_of_the_extension)
    OLD='if (answer == (Datum) 0)' NEW='if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  copies_of_a_table_asked_for_once_an_index)
    in_function what_copies_are_lost_to 'SELECT DISTINCT indrelid' 'SELECT indrelid' ;;
  constraint_made_again_asked_for_beside_the_first_alone)
    OLD='rowbranch_rewrite.made_again = lappend(rowbranch_rewrite.made_again, index);' NEW='if (rowbranch_rewrite.made_again == NIL) rowbranch_rewrite.made_again = list_make1(index);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  exclusion_constraint_loses_its_copy_beside_a_branch)
    in_function copy_that_holds '(i.indisunique OR i.indisexclusion)' 'i.indisunique' ;;
  unique_index_loses_its_copy_beside_a_branch)
    in_function copy_that_holds 'AND NOT i.indisprimary' 'AND NOT i.indisprimary AND EXISTS (SELECT 1 FROM pg_constraint made WHERE made.conindid = held_by)' ;;
  plain_index_taken_for_one_that_loses_its_copy)
    in_function copy_that_holds '(i.indisunique OR i.indisexclusion) AND' '' ;;
  primary_key_taken_for_one_that_loses_its_copy)
    in_function copy_that_holds 'AND NOT i.indisprimary' '' ;;
  constraint_loses_its_copy_to_a_class_without_a_word_of_it)
    in_function what_copies_are_lost_to "THEN 'class'" "THEN 'another'" ;;
  constraint_outgrows_its_copy_by_one_column)
    in_function what_copies_are_lost_to '<= rowbranch.columns_of_a_copy(' '< rowbranch.columns_of_a_copy(' ;;
  constraint_outgrows_its_copy_by_the_types_it_had_ahead_of_the_statement)
    in_function what_copies_are_lost_to 'LANGUAGE sql SET' 'LANGUAGE sql STABLE SET' ;;
  enabled_tables_joined_one_by_one)
    in_function bring_in_step 'FROM rowbranch.enabled_tables())' 'FROM rowbranch.enabled)' ;;
  enabled_tables_found_by_a_scan_of_pg_class)
    sed -i 's/ClassNameNspIndexId, true, GetActiveSnapshot(), 2, named/InvalidOid, false, GetActiveSnapshot(), 2, named/' src/storage.c
    grep -c 'InvalidOid, false, GetActiveSnapshot(), 2, named' src/storage.c ;;
  storage_no_table_is_bound_to_taken_as_that_of_an_enabled_table)
    sed -i 's/ && is_bound_in(GetActiveSnapshot(), table->layer_oid, table->table_oid))$/ \&\& OidIsValid(table->layer_oid))/' src/storage.c
    grep -c ' && OidIsValid(table->layer_oid))$' src/storage.c ;;
  tables_bound_in_another_snapshot)
    sed -i 's/is_bound_in(GetActiveSnapshot(), table->layer_oid/is_bound_in(NULL, table->layer_oid/' src/storage.c
    grep -c 'is_bound_in(NULL, table->layer_oid' src/storage.c ;;
  enabled_tables_of_another_snapshot)
    sed -i 's/ClassNameNspIndexId, true, GetActiveSnapshot(), 2, named/ClassNameNspIndexId, true, NULL, 2, named/' src/storage.c
    grep -c 'ClassNameNspIndexId, true, NULL, 2, named' src/storage.c ;;
  owners_of_storage_joined)
    in_function bring_in_step 'WHERE rowbranch.has_another_owner(beside.relid, e.relid)' 'JOIN pg_class enabled_table ON enabled_table.oid = e.relid JOIN pg_class c ON c.oid = beside.relid AND c.relowner <> enabled_table.relowner' ;;
  columns_of_enabled_tables_found_by_a_scan)
    OLD='AttributeRelidNumIndexId, true, GetActiveSnapshot(), 2, of_the_relation' NEW='InvalidOid, false, GetActiveSnapshot(), 2, of_the_relation' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  older_snapshot_asks_about_an_index_it_does_not_show)
    sed -i 's/^\t\tif (!shows_the_index(GetActiveSnapshot(), question->index_oid))$/\t\tif (false)/' src/deferred.c
    grep -c '^		if (false)$' src/deferred.c ;;
  copy_of_a_deferrable_constraint_kept_when_an_enum_becomes_its_domain)
    in_function follow_columns "k.conrelid = beside.relid AND k.contype = 'x'" 'k.conrelid = beside.relid AND false' ;;
  copy_over_periods_kept_when_an_enum_becomes_its_domain)
    in_function follow_columns "k.conrelid = beside.relid AND k.contype = 'x'" 'k.conrelid = beside.relid AND k.condeferrable' ;;
  type_of_a_period_key_refused_as_one_no_branch_holds)
    in_function refuse_to_let_go_of_values 'coalesce(k.conperiod, false)' 'false' ;;
  copy_of_a_deferrable_constraint_made_again_as_a_new_one)
    in_function follow_columns "IF made_again <> '{}' THEN" 'IF false THEN' ;;
  constraint_that_can_be_deferred_asked_about_without_a_copy)
    in_function layer_triggers_wanted ' AND EXISTS (SELECT 1 FROM rowbranch.copies_wanted(e.relid, e.history, e.layer, e.layer_history) w WHERE w.indexrelid = t.tgconstrindid AND w.unique_among_live_rows)' '' ;;
  condition_of_a_deferrable_constraint_not_watched)
    sed -i 's/^\tpull_varattnos((Node \*) RelationGetIndexPredicate(held_by), 1, &watched->columns);$/\t(void) RelationGetIndexPredicate(held_by);/' src/deferred.c
    grep -c '^	(void) RelationGetIndexPredicate(held_by);$' src/deferred.c ;;
  expressions_of_a_deferrable_constraint_not_watched)
    sed -i 's/^\tpull_varattnos((Node \*) RelationGetIndexExpressions(held_by), 1, &watched->columns);$/\t(void) RelationGetIndexExpressions(held_by);/' src/deferred.c
    grep -c '^	(void) RelationGetIndexExpressions(held_by);$' src/deferred.c ;;
  question_about_a_value_kept_when_it_is_outdated)
    sed -i 's/^\treturn SPI_plan_is_valid(plan) \&\& SearchPath/\treturn SearchPath/' src/actions.c
    grep -c '^	return SearchPathMatchesCurrentEnvironment(source->search_path) &&$' src/actions.c ;;
  copy_of_an_index_on_the_whole_row)
    OLD='                                AND concat(i.indexprs::text, i.indpred::text) !~ '\'':varattno 0 '\'',
' NEW='                                AND true,
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  copies_named_without_their_expressions)
    sed -i 's/i.indoption, CASE WHEN NOT (held.on_a_branch AND relation_beside.oid = layer) THEN c.reloptions END, i.indexprs::text,$/i.indoption, CASE WHEN NOT (held.on_a_branch AND relation_beside.oid = layer) THEN c.reloptions END,/' pg_rowbranch--0.2.sql
    grep -c 'i.indoption, CASE WHEN NOT (held.on_a_branch AND relation_beside.oid = layer) THEN c.reloptions END,$' pg_rowbranch--0.2.sql ;;
  unique_copies_named_without_their_predicate)
    OLD='i.indnullsnotdistinct, i.indpred::text, held.operators)' NEW='i.indnullsnotdistinct, held.operators)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  unique_index_made_without_asking_the_branches)
    sed -i 's/^    PERFORM rowbranch.refuse_values_held_twice(e.relid, out_of_step.to_copy)$/    PERFORM 1/' pg_rowbranch--0.2.sql
    grep -c '^    PERFORM 1$' pg_rowbranch--0.2.sql ;;
  unique_index_asks_the_tags)
    in_function refuse_values_held_twice ' WHERE NOT b.is_tag' '' ;;
  unique_index_made_above_read_committed)
    sed -i '/^CREATE FUNCTION rowbranch.refuse_values_held_twice(/,/^\$\$;$/s/^    IF current_setting(.transaction_isolation.) NOT IN (.read committed., .read uncommitted.) THEN$/    IF false THEN/' pg_rowbranch--0.2.sql
    grep -c '^    IF false THEN$' pg_rowbranch--0.2.sql ;;
  unique_index_asks_the_branches_of_a_table_just_enabled)
    in_function refuse_values_held_twice 'IF pg_relation_size(storage.layer) = 0 AND pg_relation_size(storage.history) = 0 THEN' 'IF false THEN' ;;
  inherited_layer_that_holds_a_value_twice_indexed)
    OLD='if (ARR_NDIM(DatumGetArrayTypeP(left_out)) == 0)' NEW='if (true)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  inherited_layer_left_out_read_whole)
    OLD='if (has_layers_left_out)' NEW='if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  inherited_layer_left_out_held_to_one_value)
    OLD='	of_the_rest->unique = false;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  inherited_layer_left_out_held_to_an_exclusion)
    OLD='	of_the_rest->isconstraint = false;
	of_the_rest->deferrable = false;
	of_the_rest->initdeferred = false;
	of_the_rest->excludeOpNames = NIL;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  index_of_an_inherited_layer_dropped_by_the_next_statement)
    in_function copies_out_of_step "made.relname IN (wanted.named, wanted.named || '_rest')" 'made.relname = wanted.named' ;;
  index_of_an_inherited_layer_kept_without_the_constraint)
    in_function copies_out_of_step "made.relname IN (wanted.named, wanted.named || '_rest'))" "made.relname IN (wanted.named, wanted.named || '_rest')) AND made.relname NOT LIKE '%\\_rest'" ;;
  inherited_layer_asked_with_the_rights_of_the_schema)
    in_function layers_left_out_of_a_copy 'rows_as(held.table_owner,' "rows_as((SELECT nspowner FROM pg_namespace WHERE nspname = 'rowbranch')," ;;
  inherited_layer_left_out_for_its_nulls)
    in_function layers_left_out_of_a_copy ' WHERE %3$L OR num_nulls(%2$s) = 0' '' ;;
  inherited_layer_with_two_nulls_that_are_one_value_indexed)
    in_function layers_left_out_of_a_copy '%3$L OR num_nulls(' 'num_nulls(' ;;
  inherited_layer_left_out_for_rows_deleted)
    in_function layers_left_out_of_a_copy ' AND NOT rb_all.rb_dead' '' ;;
  inherited_layer_left_out_for_rows_outside_the_predicate)
    in_function layers_left_out_of_a_copy ' WHERE rb_in)' ')' ;;
  inherited_layer_asked_for_equal_values_alone)
    in_function layers_left_out_of_a_copy 'CASE WHEN held.excludes' 'CASE WHEN false' ;;
  inherited_layer_left_out_for_a_row_beside_itself)
    in_function layers_left_out_of_a_copy ' AND rb_inherited.rb_place <> rb_new.rb_place' '' ;;
  inherited_layer_left_out_for_a_row_of_another)
    in_function layers_left_out_of_a_copy 'rb_inherited.rb_layer = rb_new.rb_layer AND ' '' ;;
  unique_index_asks_the_branches_while_they_write)
    sed -i "s/^    EXECUTE format('LOCK TABLE %s IN SHARE MODE', storage.layer);\$/    PERFORM 1;/" pg_rowbranch--0.2.sql
    grep -c '^    PERFORM 1;$' pg_rowbranch--0.2.sql ;;
  unique_index_asks_the_branches_as_the_owner_of_the_schema)
    sed -i "s/^          FROM rowbranch.rows_as(held.table_owner,\$/          FROM rowbranch.rows_as((SELECT nspowner FROM pg_namespace WHERE nspname = 'rowbranch'),/" pg_rowbranch--0.2.sql
    grep -c "^          FROM rowbranch.rows_as((SELECT nspowner FROM pg_namespace WHERE nspname = 'rowbranch'),\$" pg_rowbranch--0.2.sql ;;
  unique_index_asks_the_branches_under_the_policies_of_the_owner)
    perl -0pi -e 's/(refuse_values_held_twice\(tbl regclass, held_by regclass\) RETURNS void\nLANGUAGE plpgsql SET rowbranch\.branch = .main. SET row_security = )off/$places++; $1 . "on"/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  triggers_of_the_extension_stay_switched)
    sed -i 's/^\tif (of_the_extension)$/\tif (false)/' src/storage.c
    echo $((1 - $(grep -c 'if (of_the_extension)' src/storage.c))) ;;
  only_disabled_triggers_put_back)
    sed -i 's/->tgenabled != TRIGGER_FIRES_ALWAYS)$/->tgenabled == TRIGGER_DISABLED)/' src/storage.c
    grep -c -- '->tgenabled == TRIGGER_DISABLED)$' src/storage.c ;;
  triggers_kept_by_the_name_of_their_schema)
    sed -i 's/^\textension = get_extension_oid("pg_rowbranch", true);$/\textension = get_namespace_oid("rowbranch", true);/; s/getExtensionOfObject(ProcedureRelationId, ((Form_pg_trigger) GETSTRUCT(tuple))->tgfoid) == extension;$/get_func_namespace(((Form_pg_trigger) GETSTRUCT(tuple))->tgfoid) == extension;/' src/storage.c
    echo $(($(grep -c 'extension = get_namespace_oid("rowbranch", true);' src/storage.c) + $(grep -c 'get_func_namespace(((Form_pg_trigger) GETSTRUCT(tuple))->tgfoid) == extension;' src/storage.c) - 1)) ;;
  stopped_key_update_goes_on)
    sed -i 's/^\t\tif (count != 0 \&\& is_stopped_with_rows_to_put(query_desc))$/\t\tif (false)/' src/routing.c
    echo $((1 - $(grep -c ' is_stopped_with_rows_to_put(query_desc))$' src/routing.c))) ;;
  stopped_key_update_refused_at_its_last_row)
    sed -i 's/^\treturn !TupIsNull(next_row);$/\treturn true;/' src/routing.c
    echo $((1 - $(grep -c 'return !TupIsNull(next_row);' src/routing.c))) ;;
  copy_freeze_taken_on_main)
    sed -i 's/^\t\tif (OidIsValid(table_oid) \&\& rowbranch_is_enabled_table(table_oid) \&\& copy->is_from)$/\t\tif (branch != NULL \&\& OidIsValid(table_oid) \&\& rowbranch_is_enabled_table(table_oid) \&\& copy->is_from)/' src/copy.c
    grep -c 'if (branch != NULL && OidIsValid(table_oid) && rowbranch_is_enabled_table(table_oid) && copy->is_from)' src/copy.c ;;
  copy_refused_whatever_freeze_says)
    sed -i 's/^\t\tif (strcmp(option->defname, "freeze") == 0 \&\& defGetBoolean(option))$/\t\tif (strcmp(option->defname, "freeze") == 0)/' src/copy.c
    grep -c 'if (strcmp(option->defname, "freeze") == 0)$' src/copy.c ;;
  truncate_of_a_branch_beside_its_writers)
    sed -i '/^\trowbranch_hold_back_writers_of_the_branch();$/d' src/copy.c
    echo $((2 - $(grep -c 'rowbranch_hold_back_writers_of_the_branch();' src/copy.c))) ;;
  truncate_of_a_branch_under_the_snapshot_of_the_transaction)
    sed -i 's/NULL, NULL, GetLatestSnapshot(), InvalidSnapshot,$/NULL, NULL, InvalidSnapshot, InvalidSnapshot,/' src/copy.c
    grep -c 'NULL, NULL, InvalidSnapshot, InvalidSnapshot,$' src/copy.c ;;
  truncate_of_a_branch_leaves_the_rows_its_transaction_reads)
    sed -i 's/^\tif (IsolationUsesXactSnapshot() && SPI_execute_plan(delete_of_every_row, /\tif (false \&\& SPI_execute_plan(delete_of_every_row, /' src/copy.c
    grep -c 'if (false && SPI_execute_plan(delete_of_every_row, ' src/copy.c ;;
  statements_inside_a_key_action_not_checked)
    sed -i '/^refuse_what_is_not_routed(/,/^}$/s/^\tif (is_on_branch() \&\& !is_key_statement_of_postgres(query_desc, eflags))$/\tif (is_on_branch() \&\& !InNoForceRLSOperation())/' src/routing.c
    echo $((1 - $(grep -c 'if (is_on_branch() && !is_key_statement_of_postgres(query_desc, eflags))$' src/routing.c))) ;;
  key_statements_of_postgres_checked)
    sed -i 's/^\tif (is_on_branch() \&\& !is_key_statement_of_postgres(query_desc, eflags))$/\tif (is_on_branch())/' src/routing.c
    echo $((1 - $(grep -c 'if (is_on_branch() && !is_key_statement_of_postgres(query_desc, eflags))$' src/routing.c))) ;;
  lazy_function_reads_taken_for_key_statements)
    OLD='return !rowbranch_relay_is_under_way() && is_started_by_a_key(query_desc, eflags);' NEW='return !rowbranch_relay_is_under_way() && InNoForceRLSOperation() && (eflags & EXEC_FLAG_SKIP_TRIGGERS) != 0;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  refused_plans_kept)
    sed -i '/^refuse_reference_left_on_main(/,/^}$/{/^\tResetPlanCache();$/d}' src/routing.c
    echo $((3 - $(grep -c 'ResetPlanCache();$' src/routing.c))) ;;
  rule_statements_on_enabled_tables_run_inside_a_key_action)
    sed -i '/^\tif (is_rule_statement_of_key_action)$/{N;/refuse_rule_statement_on_enabled_table(plan);$/d}' src/routing.c
    echo $((1 - $(grep -c 'refuse_rule_statement_on_enabled_table(plan);$' src/routing.c))) ;;
  actions_of_conditional_rules_run_inside_a_key_action)
    sed -i 's/^\tbool\t\tis_rule_statement_of_key_action = is_on_branch() \&\& InNoForceRLSOperation() \&\& parse->querySource != QSRC_ORIGINAL;$/\tbool\t\tis_rule_statement_of_key_action = is_on_branch() \&\& InNoForceRLSOperation() \&\& (parse->querySource == QSRC_INSTEAD_RULE || parse->querySource == QSRC_NON_INSTEAD_RULE);/' src/routing.c
    grep -c 'parse->querySource == QSRC_INSTEAD_RULE || parse->querySource == QSRC_NON_INSTEAD_RULE);$' src/routing.c ;;
  rule_statements_that_only_read_run_inside_a_key_action)
    sed -i '/^refuse_rule_statement_on_enabled_table(/,/^}$/s/^\t\tif (reference->rtekind == RTE_RELATION \&\& rowbranch_is_enabled_table(reference->relid))$/\t\tif (reference->rtekind == RTE_RELATION \&\& reference->rellockmode == RowExclusiveLock \&\& rowbranch_is_enabled_table(reference->relid))/' src/routing.c
    grep -c 'reference->rellockmode == RowExclusiveLock && rowbranch_is_enabled_table(reference->relid))$' src/routing.c ;;
  rule_statements_refused_inside_a_key_action_on_main)
    sed -i 's/^\tbool\t\tis_rule_statement_of_key_action = is_on_branch() \&\& InNoForceRLSOperation() \&\& parse->querySource != QSRC_ORIGINAL;$/\tbool\t\tis_rule_statement_of_key_action = InNoForceRLSOperation() \&\& parse->querySource != QSRC_ORIGINAL;/' src/routing.c
    grep -c 'is_rule_statement_of_key_action = InNoForceRLSOperation() && parse->querySource != QSRC_ORIGINAL;$' src/routing.c ;;
  rule_statements_refused_outside_key_actions)
    sed -i 's/^\tbool\t\tis_rule_statement_of_key_action = is_on_branch() \&\& InNoForceRLSOperation() \&\& parse->querySource != QSRC_ORIGINAL;$/\tbool\t\tis_rule_statement_of_key_action = is_on_branch() \&\& parse->querySource != QSRC_ORIGINAL;/' src/routing.c
    grep -c 'is_rule_statement_of_key_action = is_on_branch() && parse->querySource != QSRC_ORIGINAL;$' src/routing.c ;;
  rule_conditions_left_on_main_inside_a_key_action)
    sed -i '/^\t\trefuse_reads_of_key_statement(query_desc->plannedstmt);$/d; /^\telse if (is_on_branch() \&\& query_desc->operation != CMD_SELECT)$/d' src/routing.c
    echo $((1 - $(grep -c 'refuse_reads_of_key_statement(query_desc->plannedstmt);$' src/routing.c))) ;;
  key_statement_refused_for_its_own_table)
    sed -i 's/^\t\t\t!list_member_int(rowbranch_relations_written_by(key_statement), range_table_index))$/\t\t\ttrue)/' src/routing.c
    echo $((1 - $(grep -c '!list_member_int(rowbranch_relations_written_by(key_statement), range_table_index))$' src/routing.c))) ;;
  truncate_on_main_restarts_identity)
    sed -i 's/^\tif (rowbranch_truncate_restarts_identity() \&\& getOwnedSequences(RelationGetRelid(source)) != NIL)$/\tif (false)/' src/history.c
    echo $((1 - $(grep -c 'if (rowbranch_truncate_restarts_identity() && ' src/history.c))) ;;
  truncate_on_a_branch_restarts_identity)
    sed -i 's/^\t\tif (truncate->restart_seqs \&\& getOwnedSequences(lfirst_oid(cell)) != NIL)$/\t\tif (false)/' src/copy.c
    echo $((1 - $(grep -c 'if (truncate->restart_seqs && ' src/copy.c))) ;;
  restart_identity_as_an_inner_truncate_left_it)
    sed -i 's/^\t\ttruncate_restarts_identity = restarts_identity_in_the_caller;$/\t\t(void) restarts_identity_in_the_caller;/' src/copy.c
    grep -c '(void) restarts_identity_in_the_caller;$' src/copy.c ;;
  move_noted_after_its_last_put)
    OLD='	if (TupIsNull(row))
		forget_move(put);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  move_noted_after_a_subtransaction_abort)
    sed -i 's/^\t\tforget_moves_from(GetCurrentTransactionNestLevel());$/\t\tforget_moves_from(GetCurrentTransactionNestLevel() + 1);/' src/routing.c
    grep -c 'forget_moves_from(GetCurrentTransactionNestLevel() + 1);$' src/routing.c ;;
  move_noted_after_its_transaction)
    sed -i '/^\t\tforget_moves_from(0);$/d' src/routing.c
    echo $((1 - $(grep -c 'forget_moves_from(0);$' src/routing.c))) ;;
  write_in_a_utility_statement_without_the_lock)
    sed -i 's/^\t\t\trowbranch_hold_back_writers_of_the_branch();$/\t\t\t(void) 0;/' src/copy.c
    echo $((2 - $(grep -c 'rowbranch_hold_back_writers_of_the_branch();' src/copy.c))) ;;
  write_in_a_utility_statement_under_its_snapshot)
    sed -i 's/^\t\tPushActiveSnapshot(GetTransactionSnapshot());$/\t\tPushActiveSnapshot(GetActiveSnapshot());/' src/copy.c
    grep -c 'PushActiveSnapshot(GetActiveSnapshot());$' src/copy.c ;;
  explain_without_analyze_taken_for_a_write)
    OLD='return runs_the_statement ? ((ExplainStmt *) utility)->query : NULL;' NEW='return ((ExplainStmt *) utility)->query;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  write_of_a_table_without_branches_taken_for_a_write)
    sed -i 's/^\thas_rules = ((Form_pg_class) GETSTRUCT(class_tuple))->relhasrules;$/\thas_rules = true;/' src/copy.c
    grep -c 'has_rules = true;$' src/copy.c ;;
  write_through_a_view_taken_for_no_write)
    sed -i 's/^\thas_rules = ((Form_pg_class) GETSTRUCT(class_tuple))->relhasrules;$/\thas_rules = ((Form_pg_class) GETSTRUCT(class_tuple))->relhasrules \&\& ((Form_pg_class) GETSTRUCT(class_tuple))->relkind != RELKIND_VIEW;/' src/copy.c
    grep -c 'relkind != RELKIND_VIEW;$' src/copy.c ;;
  write_of_a_table_with_rules_taken_for_no_write)
    sed -i 's/^\thas_rules = ((Form_pg_class) GETSTRUCT(class_tuple))->relhasrules;$/\thas_rules = ((Form_pg_class) GETSTRUCT(class_tuple))->relkind == RELKIND_VIEW;/' src/copy.c
    grep -c 'relkind == RELKIND_VIEW;$' src/copy.c ;;
  prepared_statement_in_a_utility_statement_taken_for_a_write)
    sed -i 's/^\t\t\t\tmay_write_enabled_table(prepared->plansource->raw_parse_tree->stmt);$/\t\t\t\ttrue;/' src/copy.c
    echo $((1 - $(grep -c 'may_write_enabled_table(prepared->plansource->raw_parse_tree->stmt);$' src/copy.c))) ;;
  prepared_write_judged_by_the_tables_it_named_when_prepared)
    sed -i 's/^\t\t\t\tmay_write_enabled_table(prepared->plansource->raw_parse_tree->stmt);$/\t\t\t\tmay_write_enabled_table((Node *) linitial(prepared->plansource->query_list));/' src/copy.c
    grep -c 'may_write_enabled_table((Node \*) linitial(prepared->plansource->query_list));$' src/copy.c ;;
  prepared_write_in_a_utility_statement_taken_for_no_write)
    sed -i 's/^\t\t\t\tmay_write_enabled_table(prepared->plansource->raw_parse_tree->stmt);$/\t\t\t\tfalse;/' src/copy.c
    echo $((1 - $(grep -c 'may_write_enabled_table(prepared->plansource->raw_parse_tree->stmt);$' src/copy.c))) ;;
  create_table_as_under_explain_taken_for_a_write)
    sed -i 's/^\t\t\treturn may_write_enabled_table(((CreateTableAsStmt \*) analyzed->utilityStmt)->query);$/\t\t\treturn true;/' src/copy.c
    echo $((1 - $(grep -c 'analyzed->utilityStmt)->query);$' src/copy.c))) ;;
  write_in_the_with_of_a_copy_taken_for_no_write)
    sed -i '/^\tif (with != NULL)$/,/^\t}$/d' src/copy.c
    echo $((1 - $(grep -c 'if (with != NULL)$' src/copy.c))) ;;
  write_in_the_with_of_create_table_as_taken_for_no_write)
    sed -i '/^\t\tforeach_node(CommonTableExpr, with_query, analyzed->cteList)$/,/^\t\t}$/d' src/copy.c
    echo $((1 - $(grep -c 'foreach_node(CommonTableExpr, with_query, analyzed->cteList)$' src/copy.c))) ;;
  moves_forgotten_at_any_subtransaction_abort)
    sed -i 's/^\t\tforget_moves_from(GetCurrentTransactionNestLevel());$/\t\tforget_moves_from(0);/' src/routing.c
    echo $(($(grep -c 'forget_moves_from(0);$' src/routing.c) - 1)) ;;
  rows_of_branches_read_under_a_move)
    sed -i '/^\tif (moves_under_way != NIL)$/,/^\t\trefuse_rows_of_branches_under_a_move(query_desc->plannedstmt);$/d' src/routing.c
    echo $((1 - $(grep -c 'refuse_rows_of_branches_under_a_move(query_desc->plannedstmt);$' src/routing.c))) ;;
  view_check_made_a_check_of_a_policy)
    sed -i 's/^\t\tif (check->kind != WCO_VIEW_CHECK)$/\t\tif (true)/' src/routing.c
    echo $((1 - $(grep -c 'if (check->kind != WCO_VIEW_CHECK)$' src/routing.c))) ;;
  trigger_functions_open_to_every_role)
    sed -i 's/, rowbranch.record_history(), rowbranch.record_truncate()//' pg_rowbranch--0.2.sql
    echo $((1 - $(grep -c 'rowbranch.record_history(), rowbranch.record_truncate()' pg_rowbranch--0.2.sql))) ;;
  update_of_a_generated_key_asked_by_key_columns)
    sed -i '/^assigns_key(/,/^}$/s/^\tBitmapset  \*made_of = columns_the_key_is_made_of(table);$/\tBitmapset  *made_of = RelationGetIndexAttrBitmap(table, INDEX_ATTR_BITMAP_PRIMARY_KEY);/' src/routing.c
    grep -c 'Bitmapset  \*made_of = RelationGetIndexAttrBitmap(table, INDEX_ATTR_BITMAP_PRIMARY_KEY);$' src/routing.c ;;
  only_the_first_generated_key_column_makes_the_key)
    sed -i '/^columns_the_key_is_made_of(/,/^}$/s/->attgenerated != .\\0.)$/->attgenerated != 0 \&\& bms_equal(made_of, key_attnos))/' src/routing.c
    grep -c 'bms_equal(made_of, key_attnos))$' src/routing.c ;;
  given_rows_without_their_generated_keys)
    OLD='	if (generated != NULL)
' NEW='	if (false)
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  moved_rows_without_their_generated_keys)
    OLD='	if (generated_of_the_key != NULL)
' NEW='	if (false)
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  given_rows_with_generated_keys_one_level_down)
    sed -i 's/^\t\tlevels.levels_added = 2;$/\t\tlevels.levels_added = 1;/' src/routing.c
    grep -c 'levels.levels_added = 1;' src/routing.c ;;
  one_claimed_row_for_each_copied_key_column)
    sed -i '/^take_rows_in_key_order(/,/^}$/s/^\t\tif (key_column == NULL)$/\t\tif (key_column == NULL)\n\t\t\tcontinue;\n\t\tif (false)/' src/routing.c
    grep -c 'if (false)' src/routing.c ;;
  enable_takes_a_column_made_from_tableoid)
    sed -i 's/^    IF rowbranch.has_column_made_from_tableoid(tbl) THEN$/    IF false THEN/' pg_rowbranch--0.2.sql
    grep -c '^    IF false THEN$' pg_rowbranch--0.2.sql ;;
  enabled_table_takes_a_column_made_from_tableoid)
    sed -i 's/^\tif (access == OAT_POST_CREATE \&\& class_oid == AttrDefaultRelationId)$/\tif (false)/' src/storage.c
    echo $((1 - $(grep -c 'if (access == OAT_POST_CREATE && class_oid == AttrDefaultRelationId)$' src/storage.c))) ;;
  restart_identity_as_a_failed_inner_truncate_left_it)
    OLD='		truncate_restarts_identity = restarts_identity_in_the_caller;' NEW='		truncate_restarts_identity = _do_rethrow ? truncate_restarts_identity : restarts_identity_in_the_caller;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  copy_to_refused_for_freeze)
    sed -i 's/ rowbranch_is_enabled_table(table_oid) \&\& copy->is_from)$/ rowbranch_is_enabled_table(table_oid))/' src/copy.c
    echo $((2 - $(grep -c 'copy->is_from)$' src/copy.c))) ;;
  truncate_on_a_branch_refused_with_no_sequence_to_restart)
    sed -i 's/^\t\tif (truncate->restart_seqs \&\& getOwnedSequences(lfirst_oid(cell)) != NIL)$/\t\tif (truncate->restart_seqs)/' src/copy.c
    grep -c 'if (truncate->restart_seqs)$' src/copy.c ;;
  key_update_in_with_says_it_sets_the_tag)
    sed -i '/^\tput->canSetTag = write->canSetTag;$/d' src/routing.c
    echo $((1 - $(grep -c 'put->canSetTag = write->canSetTag;' src/routing.c))) ;;
  truncate_of_a_branch_under_the_path_of_the_caller)
    sed -i '/^\tRestrictSearchPath();$/d' src/copy.c
    echo $((1 - $(grep -c 'RestrictSearchPath();' src/copy.c))) ;;
  write_draws_a_number_of_a_sequence)
    sed -i 's/^\t\tdied_seq = rowbranch_seq_of_a_write(newest_seq_of_the_key, !overwrite_trailing);$/\t\tdied_seq = DatumGetInt64(DirectFunctionCall1(nextval_oid, ObjectIdGetDatum(get_relname_relid("write_seq", get_namespace_oid("rowbranch", false)))));/' src/history.c
    grep -c 'DirectFunctionCall1(nextval_oid' src/history.c ;;
  branch_draws_its_pin_with_nextval)
    sed -i 's/^\t\tpin_seq = number_after_the_last_of(write_seq, newest_pin_seq(pins), SEQS_BETWEEN_PINS);$/\t\tpin_seq = SEQS_BETWEEN_PINS * DatumGetInt64(DirectFunctionCall1(nextval_oid, ObjectIdGetDatum(write_seq)));/' src/pins.c
    grep -c 'SEQS_BETWEEN_PINS \* DatumGetInt64' src/pins.c ;;
  branch_draws_its_layer_with_nextval)
    sed -i 's/^\tPG_RETURN_DATUM(DirectFunctionCall1(int84, Int64GetDatum(number_after_the_last_of(layer_seq, 0, 1))));$/\tPG_RETURN_DATUM(DirectFunctionCall1(int84, DirectFunctionCall1(nextval_oid, ObjectIdGetDatum(layer_seq))));/' src/pins.c
    grep -c 'DirectFunctionCall1(int84, DirectFunctionCall1(nextval_oid' src/pins.c ;;
  records_of_a_key_share_a_number)
    sed -i 's/ + (adds_a_record ? 1 : 0);$/;/' src/pins.c
    grep -c '^	int64		after_the_key = newest_seq_of_the_key;$' src/pins.c ;;
  record_written_over_takes_a_new_number)
    sed -i 's/ + (adds_a_record ? 1 : 0);$/ + 1;/' src/pins.c
    grep -c '^	int64		after_the_key = newest_seq_of_the_key + 1;$' src/pins.c ;;
  pins_one_number_apart)
    sed -i 's/number_after_the_last_of(write_seq, newest_pin_seq(pins), SEQS_BETWEEN_PINS);$/number_after_the_last_of(write_seq, newest_pin_seq(pins), 1);/' src/pins.c
    grep -c 'number_after_the_last_of(write_seq, newest_pin_seq(pins), 1);$' src/pins.c ;;
  write_takes_the_number_of_the_next_pin)
    sed -i 's/^\tif (seq % SEQS_BETWEEN_PINS == 0)$/\tif (false)/' src/pins.c
    echo $((1 - $(grep -c 'seq % SEQS_BETWEEN_PINS == 0' src/pins.c))) ;;
  numbers_of_pins_and_layers_read_without_a_lock)
    sed -i '/^\t\(Unl\|L\)ockRelationOid(sequence, ShareUpdateExclusiveLock);$/d' src/pins.c
    echo $((1 - $(grep -c 'LockRelationOid(sequence' src/pins.c))) ;;
  truncate_on_main_leaves_no_mark)
    sed -i 's/^\trowbranch_mark_as_replaced(RelationGetRelid(source), "TRUNCATE");$/\t(void) source;/' src/history.c
    grep -c '^	(void) source;$' src/history.c ;;
  truncate_of_the_reader_itself_passed_over)
    sed -i 's/ && !table_tuple_satisfies_snapshot(replaced, scan->slot, snapshot))$/ \&\& !TransactionIdIsCurrentTransactionId(HeapTupleHeaderGetXmin(mark->t_data)) \&\& !table_tuple_satisfies_snapshot(replaced, scan->slot, snapshot))/' src/history.c
    grep -c '!TransactionIdIsCurrentTransactionId(HeapTupleHeaderGetXmin(mark->t_data)) &&' src/history.c ;;
  second_truncate_on_main_leaves_the_mark_of_the_first)
    sed -i 's/^\t\tCatalogTupleUpdate(replaced, &mark->t_self, mark_now);$/\t\t(void) mark_now;/' src/history.c
    echo $((1 - $(grep -c 'CatalogTupleUpdate(replaced' src/history.c))) ;;
  mark_of_another_truncate_written_over_under_an_old_snapshot)
    sed -i '/^\trowbranch_refuse_snapshot_older_than_the_mark(snapshot_of_the_transaction, RelationGetRelid(source));$/d' src/history.c
    echo $((1 - $(grep -c 'older_than_the_mark(snapshot_of_the_transaction' src/history.c))) ;;
  old_snapshot_refused_on_a_branch_only)
    sed -i 's/^\trefuse_snapshot_older_than_the_rows(query_desc);$/\tif (is_on_branch()) refuse_snapshot_older_than_the_rows(query_desc);/' src/routing.c
    grep -c '^	if (is_on_branch()) refuse_snapshot_older_than_the_rows(query_desc);$' src/routing.c ;;
  common_point_not_moved_when_the_source_takes)
    in_function merge_between 'UPDATE rowbranch.branch_list b SET common_pin = rowbranch.take_pin() WHERE b.name = giver;' 'PERFORM rowbranch.take_pin();' ;;
  common_point_before_the_last_kept)
    in_function merge_between 'PERFORM rowbranch.drop_what_no_branch_reads('"'"'{}'"'"', array_remove(ARRAY[given.common_pin], NULL));' 'PERFORM 1;' ;;
  common_point_kept_when_the_branch_takes)
    in_function take_from_source ', common_pin = NULL' '' ;;
  pin_kept_when_the_branch_takes)
    in_function take_from_source 'SET pin = new_pin, layer' 'SET layer' ;;
  rows_of_the_source_kept_in_the_layer)
    in_function take_from_source ' l.rb_layer = %2$s AND NOT EXISTS (SELECT 1' ' l.rb_layer = %2$s AND false AND NOT EXISTS (SELECT 1' ;;
  rows_that_stay_left_in_the_old_layer)
    in_function take_from_source 'WHERE l.rb_layer = %s AND EXISTS (SELECT 1' 'WHERE l.rb_layer = %s AND false AND EXISTS (SELECT 1' ;;
  layer_a_branch_reads_rewritten_in_place)
    in_function take_from_source '        new_layer := rowbranch.next_layer();' '        NULL;' ;;
  history_of_the_layer_kept_when_the_branch_takes)
    in_function take_from_source 'PERFORM rowbranch.delete_rows_of(storage.layer_history, taker.layer, but_those_that_died_now => true);' 'NULL;' ;;
  history_of_the_own_transaction_dropped_when_the_branch_takes)
    in_function take_from_source ', but_those_that_died_now => true' '' ;;
  rows_the_source_took_and_gave_up_not_looked_at)
    in_function places_changed_under 'IF taker.common_pin IS NOT NULL THEN' 'IF false THEN' ;;
  what_the_branch_read_kept_when_it_takes)
    in_function take_from_source 'array_remove(taker.common_pin || (taker.pin || taker.pins_under), NULL)' ''"'"'{}'"'"'' ;;
  policies_passed_over_when_the_branch_takes)
    in_function take_from_source 'IF keeps_rows_from_the_role IS NOT NULL THEN' 'IF false THEN' ;;
  unique_values_not_checked_when_the_branch_takes)
    in_function take_from_source 'WHERE e.relid = ANY (holding)' 'WHERE false' ;;
  conflicts_passed_over_when_the_branch_takes)
    in_function take_from_source 'IF changed_differently > 0 THEN' 'IF false THEN' ;;
  source_compared_as_it_is_now_when_the_branch_takes)
    in_function take_from_source 'rowbranch.read_sql(storage.relid, new_pin, NULL, true, new_layers, new_pins_under)' 'CASE WHEN taker.source = '"'"'main'"'"' THEN format('"'"'SELECT * FROM %s'"'"', storage.relid) ELSE rowbranch.branch_sql(storage.relid, taker.source) END' ;;
  rows_under_a_moved_layer_not_looked_at)
    in_function places_changed_under 'IF taker.layers_under[level] <> new_layers[level] THEN' 'IF false THEN' ;;
  rows_changed_in_a_layer_under_it_not_looked_at)
    in_function places_changed_under 'ELSIF old_pins[level] <> new_pins[level] THEN' 'ELSIF false THEN' ;;
  rows_changed_in_main_not_looked_at)
    in_function places_changed_under 'IF old_pins[levels + 1] <> new_pins[levels + 1] THEN' 'IF false THEN' ;;
  rows_the_branch_changed_too_counted_as_taken)
    in_function count_rows_to_take 'count(*) FILTER (WHERE x.rb_parent_is_base)' 'count(*)' ;;
  deletes_taken_without_the_privilege)
    in_function require_the_rights_to_write 'IF deletes AND NOT' 'IF false AND NOT' ;;
  inserts_taken_without_the_privilege)
    in_function require_the_rights_to_write 'IF inserts AND NOT rowbranch' 'IF false AND NOT rowbranch' ;;
  caller_of_merge_from_sent_to_no_branch)
    in_function take_from_branch "CASE call WHEN 'merge_from' THEN merged.source END" 'NULL' ;;
  caller_of_merge_sent_to_a_branch)
    in_function take_from_branch "CASE call WHEN 'merge_from' THEN merged.source END" 'merged.source' ;;
  branch_told_to_call_merge_from_exchanged)
    in_function count_rows_to_take "format('merge_from(%L)', taker.source), taker.name)" "format('merge_from(%L)', taker.name), taker.source)" ;;
  updates_taken_without_the_privilege)
    in_function require_the_rights_to_write 'a.attname = ANY (updated)' false ;;
  rows_of_the_two_sides_exchanged_in_conflicts_from)
    in_function conflicts_between "', '), mine, theirs," "', '), theirs, mine," ;;
  newest_pin_not_loaded_by_a_write_after_a_restart)
    sed -i 's/^\tint64\t\tafter_the_newest_pin = newest_pin_seq(pins_of_this_database()) + 1;$/\tint64\t\tafter_the_newest_pin = (int64) pg_atomic_read_u64(\&pins_of_this_database()->newest_pin_seq) + 1;/' src/pins.c
    grep -c 'after_the_newest_pin = (int64) pg_atomic_read_u64' src/pins.c ;;
  decision_held_without_what_was_seen)
    in_function is_decided_sql ' OR rowbranch.is_row_of_image(rb_d.seen_image, %5$s.%6$s, %7$L)' ' OR rb_d.seen_image IS NOT NULL' ;;
  decision_taken_for_one_about_another_column)
    in_function is_decided_sql ' ELSE %4$s <@ rb_d.columns_decided END' ' ELSE rb_d.columns_decided IS NOT NULL END' ;;
  decision_ended_by_a_column_that_clashes_no_more)
    in_function is_decided_sql '<@ rb_d.columns_decided' '= rb_d.columns_decided' ;;
  decision_to_leave_a_row_deleted_taken_for_one_about_its_columns)
    in_function is_decided_sql ' ELSE %4$s <@' ' ELSE rb_d.columns_decided IS NULL OR %4$s <@' ;;
  decision_about_a_column_taken_for_one_to_delete_the_row)
    in_function is_decided_sql 'rb_d.was_gone_here = (%1$s.%3$s IS NOT DISTINCT FROM NULL)' 'true' ;;
  row_of_the_source_taken_for_the_one_that_is_gone_here)
    in_function is_decided_sql "CASE row_of_the_giver WHEN 'rb_now' THEN 'rb_parent' ELSE 'rb_now' END" "'rb_parent'" ;;
  columns_of_the_first_decision_kept_by_the_next)
    in_function decide_rows ', columns_decided = EXCLUDED.columns_decided' '' ;;
  row_gone_after_the_first_decision_not_noted_by_the_next)
    in_function decide_rows ', was_gone_here = EXCLUDED.was_gone_here' '' ;;
  decision_ended_by_values_that_a_rewrite_gave)
    in_function renew_the_decisions 'CASE WHEN f.clashed <@ d.columns_decided THEN f.clashing END' "'{}'" ;;
  decision_that_no_longer_counts_revived_by_a_rewrite)
    in_function renew_the_decisions 'CASE WHEN f.clashed <@ d.columns_decided THEN f.clashing END' 'f.clashing' ;;
  row_of_the_other_recorded_and_not_written)
    in_function decide_rows "IF keep IN ('mine', 'refused') THEN" "IF keep <> 'undecided' THEN" ;;
  row_of_the_other_written_when_mine_is_kept)
    in_function decide_rows 'IF keep = '"'"'theirs'"'"' AND' 'IF keep <> '"'"'undecided'"'"' AND' ;;
  decision_left_when_made_undecided)
    in_function decide_between '    IF keep = '"'"'undecided'"'"' AND' '    IF false AND' ;;
  decision_taken_back_only_while_in_conflict)
    in_function decide_between '    IF keep = '"'"'undecided'"'"' AND' '    IF keep = '"'"'undecided'"'"' AND EXISTS (SELECT 1 FROM rowbranch.conflicts_from_body(giver, caller, caller_path) c WHERE c.pk = ANY (pks)) AND' ;;
  decision_taken_back_without_the_rights)
    in_function decide_between 'NOT has_any_column_privilege(caller, tbl, '"'"'INSERT, UPDATE'"'"')' false ;;
  decision_of_two_sessions_not_joined)
    in_function decide_rows ' ON CONFLICT ON CONSTRAINT decisions_pkey DO UPDATE SET seen = EXCLUDED.seen, seen_image = EXCLUDED.seen_image, not_seen = EXCLUDED.not_seen, columns_decided = EXCLUDED.columns_decided, was_gone_here = EXCLUDED.was_gone_here' '' ;;
  row_of_the_taker_kept_as_seen)
    in_function decide_rows 'FROM %I rb_one'"'"', theirs, kept)' 'FROM %I rb_one'"'"', mine, kept)' ;;
  row_with_an_empty_column_taken_as_no_row)
    in_function rows_to_decide_sql 'WHEN x.rb_now IS DISTINCT FROM NULL AND x.rb_parent IS DISTINCT FROM NULL' 'WHEN x.rb_now IS NOT NULL AND x.rb_parent IS NOT NULL' ;;
  decision_made_without_the_rights_to_write)
    in_function decide_rows 'PERFORM rowbranch.require_the_rights_to_write(decided, caller, met.deletes, met.inserts, met.updated, format('"'"'resolve(%L)'"'"', giver), taker);' 'PERFORM 1;' ;;
  decision_made_over_the_policies_of_the_role)
    in_function decide_rows 'IF met.is_kept_from_the_role THEN' 'IF false THEN' ;;
  decision_made_beside_a_drop_of_the_branch)
    in_function branch_held_to_decide ' FOR KEY SHARE' '' ;;
  row_changed_beside_the_decision_written_over)
    in_function take_rows_of_the_other 'IF written <> due THEN' 'IF false THEN' ;;
  row_given_changed_beside_the_decision_not_told)
    in_function take_rows_of_the_other 'IF rows_shown IS NOT NULL AND NOT' 'IF false AND NOT' ;;
  row_given_deleted_beside_the_decision_not_told)
    in_function is_row_of_now ', %L::jsonb IS NULL)' ', %L::jsonb IS NULL OR true)' ;;
  row_given_told_as_changed_where_a_rule_kept_it)
    in_function take_rows_of_the_other 'IF rows_shown IS NOT NULL AND NOT rowbranch.is_row_of_now(tables[1], taker, pk, rows_shown[1], caller, caller_path) THEN' 'IF rows_shown IS NOT NULL THEN' ;;
  identity_left_apart_by_the_row_of_the_other)
    in_function take_rows_of_the_other 'a.attidentity = '"'"'a'"'"'' false ;;
  decisions_of_the_other_side_kept_after_a_merge)
    in_function merge_body ', (merged.name, merged.source))' ')' ;;
  decisions_kept_after_a_merge)
    in_function merge_body 'DELETE FROM rowbranch.decisions d WHERE (d.taker, d.giver) IN ((merged.source, merged.name), (merged.name, merged.source));' 'PERFORM 1;' ;;
  decisions_of_other_takers_dropped_by_a_merge)
    in_function merge_body 'WHERE (d.taker, d.giver) IN ((merged.source, merged.name), (merged.name, merged.source));' 'WHERE merged.name IN (d.taker, d.giver);' ;;
  decisions_of_the_other_side_kept_after_the_source_takes)
    in_function merge_between 'PERFORM rowbranch.leave_the_decisions_behind(taker, giver);' 'DELETE FROM rowbranch.decisions d WHERE (d.taker, d.giver) = (merge_between.taker, merge_between.giver);' ;;
  decisions_kept_after_the_source_takes)
    in_function merge_between 'PERFORM rowbranch.leave_the_decisions_behind(taker, giver);' 'PERFORM 1;' ;;
  decisions_of_the_other_side_kept_after_the_branch_takes)
    in_function take_from_source 'PERFORM rowbranch.leave_the_decisions_behind(taker.name, taker.source);' 'DELETE FROM rowbranch.decisions d WHERE (d.taker, d.giver) = (taker.name, taker.source);' ;;
  decisions_kept_after_the_branch_takes)
    in_function take_from_source 'PERFORM rowbranch.leave_the_decisions_behind(taker.name, taker.source);' 'PERFORM 1;' ;;
  decisions_of_a_dropped_branch_kept)
    in_function drop_branch_body 'DELETE FROM rowbranch.decisions d WHERE branch IN (d.taker, d.giver);' 'PERFORM 1;' ;;
  decided_row_listed_as_a_conflict)
    in_function conflicts_between 'WHERE CASE WHEN x.rb_seen THEN %s = %L ELSE false END' 'WHERE CASE WHEN x.rb_seen THEN true OR %s = %L ELSE false END' ;;
  decision_passed_over_when_the_source_takes)
    in_function answered_changes_sql 'IS DISTINCT FROM 0 AND NOT %s' 'IS DISTINCT FROM 0 AND (true OR %s)' ;;
  decision_passed_over_when_the_branch_takes)
    in_function count_rows_to_take 'taker.name, taker.source, caller' 'taker.source, taker.name, caller' ;;
  row_of_the_giver_written_whole_over_the_combined_one)
    in_function merge_sql 'mark, tbl, combined_assignments,' 'mark, tbl, assignments,' ;;
  clash_not_looked_for_in_the_row_as_found)
    in_function merge_sql 'AND c.rb_answer = '"'"''"'"'written'"'"''"'"' AND %5$s'"'"'' 'AND c.rb_answer = '"'"''"'"'written'"'"''"'"''"'"'' ;;
  merge_not_run_again_after_a_shortfall)
    in_function take_from_branch 'IF due >= due_before THEN' 'IF true THEN' ;;
  merge_run_again_while_a_trigger_undoes_a_row)
    in_function take_from_branch 'IF due >= due_before THEN' 'IF written = 0 AND due_before IS NOT NULL THEN' ;;
  clashing_rows_passed_over_when_the_source_takes)
    in_function answered_changes_sql 'cardinality(c.rb_clash) IS DISTINCT FROM 0' 'c.rb_clash IS NULL' ;;
  every_change_compared_before_a_refusal)
    perl -0pi -e 's/(    IF changed_differently > 0 THEN\n        RAISE EXCEPTION [^;]*take_from_source\.branch.*?)(    FOR storage IN SELECT e\.\* FROM rowbranch\.enabled e WHERE e\.relid = ANY \(changed_by_the_taker\).*?\n    END LOOP;\n)/$places++; $2 . $1/se; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  index_planned_with_more_entries_than_rows)
    OLD='			rel->tuples = Max(rel->tuples, Min(index->tuples, rel->pages));' NEW='			(void) rel;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  rows_beside_a_table_counted_by_the_pages_of_an_index)
    OLD='Min(index->tuples, rel->pages)' NEW='index->tuples' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  index_beside_a_table_planned_with_pages_that_hold_nothing)
    OLD='		index->tuples = Max(index->tuples, index->pages);' NEW='		(void) index;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  call_planned_by_old_statistics)
    OLD='	if (!plans_for_a_call && (rel == NULL || !names_one_key(root, rel, InvalidAttrNumber)))' NEW='	if (rel == NULL || !names_one_key(root, rel, InvalidAttrNumber))' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  row_looked_up_by_old_statistics)
    OLD='	if (!plans_for_a_call && (rel == NULL || !names_one_key(root, rel, InvalidAttrNumber)))' NEW='	if (!plans_for_a_call)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  other_columns_of_a_row_looked_up_by_old_statistics)
    OLD='	if (!plans_for_a_call && (rel == NULL || !names_one_key(root, rel, InvalidAttrNumber)))' NEW='	if (!plans_for_a_call && (rel == NULL || !names_one_key(root, rel, attnum)))' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  other_columns_of_a_row_looked_up_by_the_statistics_of_the_table)
    OLD='	if (plans_for_a_call || names_one_key(root, rel, attnum))' NEW='	if (true)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  rows_a_statement_writes_taken_for_rows_it_reads)
    OLD='	rel = find_base_rel_noerr(root, index_of_entry(root, entry));' NEW='	rel = find_base_rel(root, index_of_entry(root, entry));' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  versions_looked_up_by_old_statistics)
    OLD=' ? index->nkeycolumns - 1 : 0;' NEW=' ? 0 : 0;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  index_of_another_column_taken_for_the_key)
    OLD=' == RECORD_DIED_SEQ && !rowbranch_is_layer(planner_rt_fetch(rel->relid, root)->relid) ?' NEW=' == RECORD_DIED_SEQ ?' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  statistics_asked_for_where_the_extension_is_not)
    OLD='		get_rel_namespace(relation_oid) == get_namespace_oid("rowbranch_storage", true);' NEW='		get_rel_namespace(relation_oid) == get_namespace_oid("rowbranch_storage", false);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/columns.c ;;
  statistics_left_out_of_a_table_that_is_only_in_the_schema)
    OLD=' || !rowbranch_is_kept_beside_a_table(entry->relid))' NEW=' || get_rel_namespace(entry->relid) != get_namespace_oid("rowbranch_storage", true))' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  functions_planned_as_the_call_that_runs_them)
    OLD='	next_plan_is_for_a_call = false;
	rowbranch_begin_plan();' NEW='	rowbranch_begin_plan();' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  call_planned_by_old_statistics_after_a_plan_inside_it)
    OLD='	plans_for_a_call = caller_plans_for_a_call;' NEW='	(void) caller_plans_for_a_call;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  rows_of_a_layer_not_counted_as_all_in_a_call)
    OLD='	if (strcmp(get_attname(entry->relid, attnum, false), "rb_layer") == 0)' NEW='	if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  statistics_left_out_without_saying_so)
    OLD='	if (plans_for_a_call || names_one_key(root, rel, attnum))
		found->statsTuple = rowbranch_statistics_in_the_table(entry->relid, attnum);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  statistics_left_out_without_clearing_them)
    OLD='	found->statsTuple = NULL;
	if (plans_for_a_call' NEW='	if (plans_for_a_call' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  key_order_of_main_read_without_what_a_lateral_gives)
    OLD='ForwardScanDirection, false, rel->lateral_relids, 1, false)' NEW='ForwardScanDirection, false, NULL, 1, false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  key_order_of_a_layer_read_without_what_a_lateral_gives)
    OLD='order, direction, false, rel->lateral_relids, 1.0, false)' NEW='order, direction, false, NULL, 1.0, false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  rows_a_call_writes_taken_for_rows_it_reads)
    OLD='	RelOptInfo *rel = find_base_rel_noerr(root, index_of_entry(root, entry));' NEW='	RelOptInfo *rel = find_base_rel(root, index_of_entry(root, entry));' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  call_planned_with_the_rows_of_every_branch)
    OLD='	if (plans_for_a_call && entry->rtekind == RTE_RELATION && attnum == LAYER_NUMBER_ATTNO && ' NEW='	if (false && plans_for_a_call && entry->rtekind == RTE_RELATION && attnum == LAYER_NUMBER_ATTNO && ' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  statistics_of_the_table_not_given_for_what_is_beside_it)
    OLD='		found->statsTuple = rowbranch_statistics_in_the_table(entry->relid, attnum);' NEW='		found->statsTuple = NULL;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  key_beside_a_table_not_told_as_unique)
    OLD='	found->isunique = rel != NULL && is_the_key_of_one_branch(root, rel, attnum);' NEW='	found->isunique = false;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  key_asked_of_rows_a_call_writes)
    OLD='	found->isunique = rel != NULL && is_the_key_of_one_branch(root, rel, attnum);' NEW='	found->isunique = is_the_key_of_one_branch(root, rel, attnum);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  key_of_a_layer_not_told_as_unique)
    OLD='(key_columns == 1 || (key_columns == 2 && strcmp(get_attname(storage_oid, index->indexkeys[0], false), "rb_layer") == 0))' NEW='key_columns == 1' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  each_column_of_a_key_told_as_unique)
    OLD='(key_columns == 1 || (key_columns == 2 && strcmp(get_attname(storage_oid, index->indexkeys[0], false), "rb_layer") == 0))' NEW='key_columns > 0' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  clashing_rows_passed_over_when_the_branch_takes)
    in_function take_from_source '            changed_differently := changed_differently + given.clashing;
' '' ;;
  combined_row_gives_up_the_columns_of_the_branch)
    in_function combine_rows_of_the_branch "rowbranch.combined_sql('t.%1\$I', '(x.rb_was).%1\$I', '(x.rb_parent).%1\$I')," "'(x.rb_parent).%1\$I'," ;;
  combined_rows_written_over_an_identity_column)
    in_function combine_rows_of_the_branch 'a.attidentity = '"'"'a'"'"'' false ;;
  combined_rows_not_counted)
    in_function take_from_source 'beside.combined + beside.equal_to_the_source' beside.equal_to_the_source ;;
  row_that_keeps_its_reference_counted_twice)
    in_function take_from_source ' - beside.counted_with_the_source' '' ;;
  row_combined_on_both_sides_not_counted)
    in_function take_from_source 'FILTER (WHERE %2$s AND %4$s)' 'FILTER (WHERE %2$s)' ;;
  rows_the_source_has_whole_not_counted)
    in_function take_from_source 'beside.combined + beside.equal_to_the_source' beside.combined ;;
  rows_the_source_has_whole_kept_in_the_layer)
    in_function take_from_source ''"'"'(cardinality(x.rb_clash) = 0 AND NOT x.rb_only_branch AND NOT x.rb_keeps_by_rule)'"'"'' ''"'"'(false AND cardinality(x.rb_clash) = 0)'"'"'' ;;
  rows_the_source_has_whole_taken_without_the_rights)
    in_function count_rows_to_take '(x.rb_parent_is_base OR cardinality(x.rb_clash) = 0 AND NOT x.rb_only_parent)' 'x.rb_parent_is_base' ;;
  whole_row_written_when_columns_clash)
    in_function rows_to_decide_sql 'coalesce(x.rb_clash, (' 'coalesce(NULL::text[], (' ;;
  one_value_of_both_sides_a_clash_for_its_bytes)
    in_function clash_sql 'rowbranch.same_values(ROW(%1$s), ROW(%3$s))' 'record_image_eq(ROW(%1$s), ROW(%3$s))' ;;
  value_of_the_giver_a_clash_for_its_bytes)
    in_function clash_sql 'rowbranch.same_values(ROW(%3$s), ROW(%2$s))' 'record_image_eq(ROW(%3$s), ROW(%2$s))' ;;
  value_of_the_taker_a_clash_for_its_bytes)
    in_function clash_sql 'rowbranch.same_values(ROW(%1$s), ROW(%2$s))' 'record_image_eq(ROW(%1$s), ROW(%2$s))' ;;
  change_passed_over_for_the_bytes_of_the_taker)
    in_function takes_sql 'rowbranch.same_values(ROW(%1$s), ROW(%2$s)) AND' 'record_image_eq(ROW(%1$s), ROW(%2$s)) AND' ;;
  value_of_the_taker_kept_for_its_bytes)
    in_function merge_sql "rowbranch.combined_sql('m.%1\$I', '(c.rb_was).%1\$I', '(c.rb_now).%1\$I')," "replace(rowbranch.combined_sql('m.%1\$I', '(c.rb_was).%1\$I', '(c.rb_now).%1\$I'), 'rowbranch.same_values(', 'record_image_eq(')," ;;
  value_of_the_branch_kept_for_its_bytes)
    in_function combine_rows_of_the_branch "rowbranch.combined_sql('t.%1\$I', '(x.rb_was).%1\$I', '(x.rb_parent).%1\$I')," "replace(rowbranch.combined_sql('t.%1\$I', '(x.rb_was).%1\$I', '(x.rb_parent).%1\$I'), 'rowbranch.same_values(', 'record_image_eq(')," ;;
  row_of_the_parent_a_changed_one_for_its_bytes)
    in_function parent_columns_sql 'rowbranch.same_values(ROW(%5$s), ROW(%6$s))' 'record_image_eq(ROW(%5$s), ROW(%6$s))' ;;
  row_inserted_by_both_a_clash_for_its_bytes)
    in_function parent_columns_sql 'rowbranch.same_values(ROW(%5$s), ROW(%8$s))' 'record_image_eq(ROW(%5$s), ROW(%8$s))' ;;
  row_of_the_source_compared_by_its_bytes)
    in_function is_same_side_sql 'rowbranch.same_values(' 'record_image_eq(' ;;
  row_stored_otherwise_listed_as_changed)
    in_function changes_sql 'rowbranch.same_values(' 'record_image_eq(' ;;
  decision_ended_by_a_column_under_a_rule)
    in_function is_decided_sql 'rowbranch.columns_by_rule(tbl, true)' ''"'"'{}'"'"'' ;;
  decision_looked_up_by_the_key_as_the_session_shows_it)
    in_function is_decided_sql 'rowbranch.recorded_key_sql(tbl, read_as)' ''"'"'jsonb_build_object('"'"' || rowbranch.key_list(tbl, '"'"'%1$L, '"'"' || read_as || '"'"'.%1$I'"'"', '"'"', '"'"') || '"'"')'"'"'' ;;
  decision_taken_back_by_the_key_as_given)
    in_function decide_between 'array_agg(found.recorded_key) AS keys_recorded' 'array_agg(found.key_given) AS keys_recorded' ;;
  columns_written_for_their_bytes)
    OLD='!rowbranch_is_same_value(seen->values_now[column], seen->values_before[column], attribute)' NEW='!datum_image_eq(seen->values_now[column], seen->values_before[column], attribute->attbyval, attribute->attlen)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/changes.c ;;
  one_text_for_two_functions)
    OLD='return base_type != REGPROCOID && base_type != REGOPEROID;' NEW='return true;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/values.c ;;
  numbers_compared_as_the_session_shows_them)
    OLD='if (extra_float_digits < 1)' NEW='if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/values.c ;;
  times_compared_as_the_session_shows_them)
    OLD='if (DateStyle != USE_ISO_DATES)' NEW='if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/values.c ;;
  key_recorded_with_the_digits_of_the_session)
    OLD='	set_for_now("extra_float_digits", "1");
	set_for_now("timezone"' NEW='	set_for_now("timezone"' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/values.c ;;
  key_recorded_in_the_time_zone_of_the_session)
    OLD='	set_for_now("timezone", "UTC");
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/values.c ;;
  key_recorded_in_the_interval_style_of_the_session)
    OLD='	set_for_now("intervalstyle", "postgres");
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/values.c ;;
  key_recorded_in_the_bytea_output_of_the_session)
    OLD='	set_for_now("bytea_output", "hex");
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/values.c ;;
  key_recorded_with_the_dates_of_the_session)
    OLD='	set_for_now("datestyle", "ISO");
	key =' NEW='	key =' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/values.c ;;
  decision_ended_by_a_generated_column)
    OLD=' || attribute->attgenerated != '"'"'\0'"'"'' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/values.c ;;
  decision_kept_as_a_row_of_the_type_it_had)
    OLD='	HeapTupleHeaderSetTypMod(image, -1);
	ItemPointerSetInvalid(&image->t_ctid);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/values.c ;;
  decision_ended_by_a_dropped_column)
    OLD='attribute->attisdropped || attribute->attgenerated' NEW='attribute->attgenerated' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/values.c ;;
  row_of_the_session_given_not_looked_at)
    in_function decide_rows 'rowbranch.is_side_shown_sql(decided, '"'"'rb_one.'"'"' || mine, rows_shown[1])' ''"'"'true'"'"'' ;;
  row_of_the_branch_given_not_looked_at)
    in_function decide_rows 'rowbranch.is_side_shown_sql(decided, '"'"'rb_one.'"'"' || theirs, rows_shown[2])' ''"'"'true'"'"'' ;;
  decision_taken_back_without_a_look_at_the_rows_given)
    in_function decide_between 'is_policed(tbl, caller) AND rows_shown IS NULL THEN' 'is_policed(tbl, caller) THEN' ;;
  row_given_that_left_the_conflicts_refused_as_a_wrong_key)
    in_function decide_between '        IF rows_shown IS NOT NULL THEN' '        IF false THEN' ;;
  row_taken_along_refused_with_the_rows_given)
    in_function decide_between "WHERE keep = 'theirs';" "WHERE keep = 'theirs' AND rows_shown IS NULL;" ;;
  row_taken_from_another_row_than_the_one_given)
    in_function is_taken_as_shown_sql ' AND %1$s AND CASE' ' AND (true OR %1$s) AND CASE' ;;
  row_taken_and_changed_beside_the_one_given)
    in_function is_taken_as_shown_sql 'ELSE coalesce(' 'ELSE true OR coalesce(' ;;
  row_taken_in_some_columns_refused_with_the_rows_given)
    in_function is_taken_as_shown_sql ' || array_remove(ARRAY[%5$s], NULL)' '' ;;
  row_written_back_refused_with_the_rows_given)
    in_function is_taken_as_shown_sql 'coalesce(rows_shown[1], rows_shown[2])' 'rows_shown[1]' ;;
  row_deleted_since_taken_as_the_row_given)
    in_function is_side_shown_sql 'THEN %2$L::jsonb IS NULL' 'THEN true' ;;
  row_written_since_taken_as_the_deleted_one_given)
    in_function is_side_shown_sql '%3$L), false)' '%3$L), true)' ;;
  rows_given_refused_for_a_column_under_a_rule)
    in_function is_side_shown_sql 'rowbranch.columns_by_rule(tbl, true)' ''"'"'{}'"'"'::text[]' ;;
  values_given_taken_as_text_alone)
    OLD='return read_as_shown(given, ' NEW='return false && read_as_shown(given, ' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/values.c ;;
  row_listed_with_the_dates_of_the_session)
    OLD='	write_dates_in_iso();
	listed =' NEW='	listed =' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/values.c ;;
  dates_given_read_in_the_order_of_the_session)
    OLD='	set_for_now("datestyle", "ISO, YMD");
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/values.c ;;
  intervals_given_read_in_the_style_of_the_session)
    OLD='	set_for_now("intervalstyle", "sql_standard");
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/values.c ;;
  numbers_given_compared_by_their_size)
    OLD='if (strcmp(text_now, JsonbToCString(NULL, &given->root, VARSIZE(given))) == 0)' NEW='if (compareJsonbContainers(&DatumGetJsonbP(DirectFunctionCall1(jsonb_in, CStringGetDatum(text_now)))->root, &given->root) == 0)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/values.c ;;
  column_that_was_not_shown_taken_as_null)
    OLD='	if (shown == NULL)
		return false;' NEW='	if (shown == NULL)
		return is_null;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/values.c ;;
  value_emptied_since_taken_as_the_one_given)
    OLD='return shown->type == jbvNull;' NEW='return true;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/values.c ;;
  given_value_that_is_no_row_read_as_one)
    OLD='= JB_ROOT_IS_OBJECT(shown);' NEW='= true;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/values.c ;;
  column_one_side_changed_named_as_clashing)
    in_function clash_sql 'CASE WHEN NOT (rowbranch.same_values(ROW(%1$s), ROW(%2$s)) OR' 'CASE WHEN NOT (false OR' ;;
  two_empty_values_taken_as_a_clash)
    in_function clash_sql 'rowbranch.same_values(ROW(%1$s), ROW(%3$s)) OR %5$s) THEN' 'coalesce(%1$s::text = %3$s::text, false) OR %5$s) THEN' ;;
  column_under_a_rule_clashes)
    in_function clash_sql 'rowbranch.columns_by_rule(tbl, false)' 'NULL' ;;
  column_under_a_rule_given_up_by_the_branch)
    in_function take_from_source ' AND NOT x.rb_only_branch AND NOT x.rb_keeps_by_rule)' ' AND NOT x.rb_only_branch)' ;;
  columns_of_the_source_left_out_beside_a_rule)
    in_function take_from_source ' OR x.rb_keeps_by_rule))' '))' ;;
  row_deleted_beside_a_rule_combined_too)
    in_function merge_sql ' AND NOT c.rb_gone AND NOT c.rb_parent_is_base' ' AND NOT c.rb_parent_is_base' ;;
  row_changed_under_a_rule_alone_refused_to_a_delete)
    in_function both_changed_sql 'THEN %2$s WHEN %6$s THEN '"'"''"'"'{}'"'"''"'"' END' 'THEN %2$s END' ;;
  row_deleted_beside_a_rule_kept)
    in_function both_changed_sql 'WHEN %6$s THEN y.rb_gone END' 'WHEN %6$s THEN false END' ;;
  row_deleted_beside_a_rule_not_deleted_by_the_merge)
    in_function merge_sql '(c.rb_parent_is_base OR c.rb_only_branch)' 'c.rb_parent_is_base' ;;
  row_inserted_by_both_gives_up_the_column_under_a_rule)
    in_function both_changed_sql 'ELSE y.rb_new AND %6$s END' 'ELSE false END' ;;
  row_deleted_beside_a_rule_taken_without_the_right)
    in_function count_rows_to_take '(x.rb_parent_is_base OR x.rb_only_branch)' 'x.rb_parent_is_base' ;;
  rights_asked_for_a_column_kept_by_its_rule)
    in_function count_rows_to_take 'NOT x.rb_keeps_by_rule AND ' '' ;;
  rule_set_by_a_role_that_is_not_the_owner)
    in_function set_merge_rule_body ''"'"'USAGE'"'"') IS NOT TRUE THEN' ''"'"'USAGE'"'"') IS NULL THEN' ;;
  unknown_rule_set)
    in_function set_merge_rule_body "IF rule NOT IN ('mine', 'sum') THEN" 'IF false THEN' ;;
  rule_set_on_a_table_that_is_not_enabled)
    in_function set_merge_rule_body 'IF NOT EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.relid = tbl) THEN' 'IF false THEN' ;;
  rule_set_on_a_key)
    in_function set_merge_rule_body 'IF ruled.is_in_the_key THEN' 'IF false THEN' ;;
  rule_set_on_a_generated_column)
    in_function set_merge_rule_body 'IF ruled.is_generated THEN' 'IF false THEN' ;;
  rule_changed_beside_a_call_that_goes_by_it)
    in_function set_merge_rule_body 'LOCK TABLE rowbranch.merge_rule_list IN EXCLUSIVE MODE;' '' ;;
  merge_from_run_beside_a_change_of_a_rule)
    in_function merge_between 'LOCK TABLE rowbranch.merge_rule_list IN ROW SHARE MODE;' '' ;;
  merge_run_beside_a_change_of_a_rule)
    in_function merge_body 'LOCK TABLE rowbranch.merge_rule_list IN ROW SHARE MODE;' '' ;;
  resolve_run_beside_a_change_of_a_rule)
    in_function branch_held_to_decide 'LOCK TABLE rowbranch.merge_rule_list IN ROW SHARE MODE;' '' ;;
  rule_left_at_the_old_name)
    in_function follow_columns_under_a_rule '<> (n.nspname, c.relname, a.attname)' '<> (r.schema_name, r.table_name, r.column_name)' ;;
  rule_of_a_dropped_column_kept)
    in_function follow_columns_under_a_rule 'WHERE NOT EXISTS' 'WHERE false AND NOT EXISTS' ;;
  rule_dropped_by_disable)
    in_function disable_body 'DELETE FROM rowbranch.kept_beside kept WHERE kept.relid = tbl;' 'DELETE FROM rowbranch.kept_beside kept WHERE kept.relid = tbl; DELETE FROM rowbranch.merge_rule_list r WHERE r.tbl = disable_body.tbl;' ;;
  restored_rule_of_a_table_that_is_not_there)
    in_function find_the_column_of_a_rule 'CASE WHEN FOUND THEN NEW END' 'NEW' ;;
  rules_left_out_of_a_dump)
    sed -i "s/^SELECT pg_extension_config_dump('rowbranch.merge_rule_list', '');$/SELECT 1 AS not_dumped;/" pg_rowbranch--0.2.sql
    grep -c '^SELECT 1 AS not_dumped;$' pg_rowbranch--0.2.sql ;;
  rule_restored_by_the_number_it_had)
    sed -i 's/^    FOR EACH ROW EXECUTE FUNCTION rowbranch.find_the_column_of_a_rule();$/    FOR EACH ROW WHEN (NEW.tbl IS NULL) EXECUTE FUNCTION rowbranch.find_the_column_of_a_rule();/' pg_rowbranch--0.2.sql
    grep -c 'WHEN (NEW.tbl IS NULL) EXECUTE' pg_rowbranch--0.2.sql ;;
  sum_of_equal_changes_taken_for_settled)
    in_function parent_columns_sql "rowbranch.but_for_sums_sql(tbl, 'rb_parent.%I', base_column, branch_column)" "''" ;;
  policies_not_asked_about_a_sum_of_equal_changes)
    in_function changes_of_the_source_sql " || rowbranch.but_for_sums_sql(tbl, 'rb_mine.%I', 'rb_was.%I', 'rb_source.%I')" '' ;;
  column_added_up_clashes)
    in_function clash_sql ' OR %5$s) THEN' ') THEN' ;;
  column_added_up_not_seen_as_a_change_to_take)
    in_function takes_sql ' OR %5$s' '' ;;
  row_with_a_sum_to_come_taken_for_one_taken_before)
    in_function rows_taken ' AND NOT %5$s' '' ;;
  side_that_is_merged_into_adds_nothing_up)
    in_function merge_sql "'(c.rb_now).%1\$I', adds_up => true)" "'(c.rb_now).%1\$I')" ;;
  branch_that_takes_from_its_source_adds_nothing_up)
    in_function combine_rows_of_the_branch "'(x.rb_parent).%1\$I', adds_up => true)" "'(x.rb_parent).%1\$I')" ;;
  policies_not_asked_about_the_sum)
    in_function answered_changes_sql "'(c.rb_now).%1\$I', adds_up => true)" "'(c.rb_now).%1\$I')" ;;
  rows_added_up_not_held_first)
    in_function take_from_branch 'IF rows_held_first IS NOT NULL THEN' 'IF false THEN' ;;
  rows_beside_a_sum_not_held_first)
    in_function take_from_branch 'FILTER (WHERE cardinality(needed.updated) > 0) END' 'FILTER (WHERE needed.updated && rowbranch.columns_added_up(e.relid)) END' ;;
  sum_added_again_after_a_row_of_another_session)
    in_function take_from_branch 'IF asks_policies OR rows_held_first IS NOT NULL THEN' 'IF asks_policies THEN' ;;
  rows_that_a_rule_keeps_out_told_as_changed_by_another_session)
    in_function take_from_branch "THEN '09000' ELSE '40001' END" "THEN '40001' ELSE '40001' END" ;;
  rows_changed_by_another_session_told_as_kept_out_by_a_disabled_rule)
    in_function take_from_branch " AND r.ev_enabled <> 'D'" '' ;;
  sum_shown_to_the_policies_in_another_type)
    in_function combined_sql ')::%%2$s' ')' ;;
  values_that_are_no_quantities_added_up)
    in_function adds_up_sql 'NaN|[Ii]nfinity' 'x^' ;;
  change_of_the_other_side_written_and_added_again)
    in_function changes_of_a_decision_sql 'THEN coalesce((x.rb_was).%%1$I, (x.%I).%%1$I) ELSE' 'THEN (x.%I).%%1$I ELSE' ;;
  sum_of_equal_changes_not_refused)
    in_function changes_of_the_giver_sql " || rowbranch.but_for_sums_sql(tbl, 'rb_mine.%I', 'rb_was.%I', 'rb_source.%I')" '' ;;
  children_of_a_row_whose_sum_is_to_come_not_asked_about)
    in_function rows_deleted_in_a_conflict " || ' AND NOT '" " || ' AND true OR false AND '" ;;
  decision_forgets_a_column_added_up)
    in_function keep_the_decisions " AND r.rule = 'mine'" '' ;;
  column_that_adds_up_no_more_decided_by_a_rewrite)
    in_function columns_added_up " AND r.rule = 'sum'" " AND r.rule = 'sum' AND rowbranch.has_a_sum(a.atttypid)" ;;
  column_added_up_left_out_of_the_row)
    in_function columns_by_rule " AND r.rule = 'mine'" '' ;;
  column_kept_by_its_rule_added_up)
    in_function columns_added_up " AND r.rule = 'sum'" '' ;;
  sum_of_a_type_that_has_none)
    in_function has_a_sum "pg_basetype(type) = ANY ('{int2,int4,int8,numeric,float4,float8,money,interval}'::regtype[])" 'true' ;;
  sum_refused_for_a_domain)
    in_function has_a_sum 'pg_basetype(type)' 'type' ;;
  values_of_a_unique_index_added_up)
    in_function what_keeps_from_adding_up '(i.indisunique OR i.indisexclusion)' 'i.indisexclusion' ;;
  values_of_an_exclusion_constraint_added_up)
    in_function what_keeps_from_adding_up ' OR i.indisexclusion' '' ;;
  sum_refused_for_an_included_column)
    in_function what_keeps_from_adding_up '[0:i.indnkeyatts - 1]' '' ;;
  references_added_up)
    in_function what_keeps_from_adding_up "c.contype = 'f'" 'false' ;;
  sum_set_for_any_column)
    in_function set_merge_rule_body "IF rule = 'sum' AND rowbranch.what_keeps_from_adding_up(tbl, ruled.attnum) IS NOT NULL THEN" 'IF false THEN' ;;
  sum_that_cannot_be_made_passed_over_by_the_lists_and_a_merge)
    in_function held_tables 'PERFORM rowbranch.refuse_a_sum_that_cannot_be_made(storage.relid);' '' ;;
  sum_that_cannot_be_made_passed_over_beside_a_refusal)
    in_function rows_in_conflict 'PERFORM rowbranch.refuse_a_sum_that_cannot_be_made(storage.relid);' '' ;;
  sum_that_cannot_be_made_passed_over_where_a_branch_takes_from_its_source)
    in_function take_from_source 'PERFORM rowbranch.refuse_a_sum_that_cannot_be_made(storage.relid);' '' ;;
  sum_that_cannot_be_made_passed_over_where_a_row_is_resolved)
    in_function decide_between 'PERFORM rowbranch.refuse_a_sum_that_cannot_be_made(tbl);' '' ;;
  sum_that_cannot_be_made_refused_by_diff)
    in_function held_tables "IF call NOT IN ('diff', 'drop_branch') THEN" "IF call <> 'drop_branch' THEN" ;;
  sum_that_cannot_be_made_refused_by_drop_branch)
    in_function held_tables "IF call NOT IN ('diff', 'drop_branch') THEN" "IF call <> 'diff' THEN" ;;
  mine_refused_for_a_column_that_has_no_sum)
    in_function refuse_a_sum_that_cannot_be_made " AND r.rule = 'sum'" '' ;;
  check_alone_not_looked_at)
    in_function is_out_of_step 'OR EXISTS (SELECT 1 FROM rowbranch.checks_out_of_step(ARRAY[storage]))' '' ;;
  checks_kept_while_the_columns_are_followed)
    in_function bring_in_step 'PERFORM rowbranch.drop_checks_out_of_step(storage);' '' ;;
  check_gained_not_copied)
    in_function follow_checks 'PERFORM rowbranch.copy_check(gained, storage.layer);' '' ;;
  check_lost_kept_on_the_layer)
    in_function drop_checks_out_of_step 'IF drops IS NOT NULL THEN' 'IF false THEN' ;;
  rows_of_the_branches_not_asked_for_a_check)
    in_function follow_checks "c.contype = 'c' AND c.convalidated;" 'false;' ;;
  check_not_validated_left_to_the_merge)
    in_function checks_out_of_step 'c.conenforced' 'c.convalidated' ;;
  check_not_enforced_held)
    in_function checks_out_of_step ' AND c.conenforced' '' ;;
  rows_of_the_branches_asked_for_a_check_not_validated)
    in_function follow_checks " AND c.convalidated;" ';' ;;
  check_validated_kept_as_it_was_beside)
    in_function checks_out_of_step ' AND made.convalidated = held.convalidated' '' ;;
  check_of_the_whole_row_copied)
    in_function checks_out_of_step ' AND 0 < ALL (coalesce(c.conkey, '"'"'{}'"'"'))' '' ;;
  check_compared_by_its_name)
    in_function checks_out_of_step ' AND rowbranch.check_is_copied(held.oid, made.oid)' '' ;;
  check_asks_the_tags)
    in_function refuse_rows_that_break_a_check ' WHERE NOT b.is_tag' '' ;;
  check_not_asked_of_the_rows_a_branch_wrote)
    in_function refuse_rows_that_break_a_check 'ELSE rowbranch.read_sql(storage.relid, branch.pin, branch.layer, true,' 'ELSE rowbranch.read_sql(storage.relid, branch.pin, branch.layer, false,' ;;
  check_evaluated_on_rows_no_branch_reads)
    in_function refuse_rows_that_break_a_check 'AS rb_all OFFSET 0' 'AS rb_all' ;;
  check_evaluated_as_the_owner_of_the_extension)
    in_function refuse_rows_that_break_a_check 't.relowner' 'current_user::regrole::oid AS relowner' ;;
  check_asked_above_read_committed)
    in_function refuse_rows_that_break_a_check 'IF current_setting('"'"'transaction_isolation'"'"') NOT IN ('"'"'read committed'"'"', '"'"'read uncommitted'"'"') THEN' 'IF false THEN' ;;
  check_asks_the_branches_of_a_table_just_enabled)
    in_function refuse_rows_that_break_a_check 'IF pg_relation_size(storage.layer) = 0 AND pg_relation_size(storage.history) = 0 THEN' 'IF false THEN' ;;
  check_asked_beside_a_branch_being_made)
    in_function refuse_rows_that_break_a_check 'LOCK TABLE rowbranch.branch_list IN SHARE MODE;' '' ;;
  check_holds_for_a_dead_row)
    OLD='list_make2(is_dead, expression)' NEW='list_make2(copyObject(expression), expression)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  check_of_the_layer_raised_as_it_is)
    OLD='		raise_check_of_the_table(raised, holder->eref->colnames, holder->relid, query_desc->estate);
' NEW='		(void) raise_check_of_the_table;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  check_asks_the_branches_under_the_policies_of_the_owner)
    perl -0pi -e 's/(refuse_rows_that_break_a_check\(storage rowbranch\.enabled, held_by oid\) RETURNS void\nLANGUAGE plpgsql SET rowbranch\.branch = .main. SET row_security = )off/$places++; $1 . "on"/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  claims_of_locks_run_from_the_last_of_the_list)
    OLD='	foreach(cell, claims)
	{
		if (!is_claim_ahead_of_lock(lfirst(cell), estate))
			continue;' NEW='	for (int nth = list_length(claims) - 1; nth >= 0; nth--)
	{
		cell = list_nth_cell(claims, nth);
		if (!is_claim_ahead_of_lock(lfirst(cell), estate))
			continue;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  claims_of_locks_run_among_the_claims_of_writes)
    OLD='	return is_marked(exec_rt_fetch(linitial_int(((ModifyTable *) claim->ps.plan)->resultRelations), estate), LOCK_CLAIM_MARK);' NEW='	return false;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  own_rows_of_a_lock_asked_in_where)
    OLD='	locked->securityQuals = lcons(is_own_row, locked->securityQuals);
' NEW='	query->jointree->quals = query->jointree->quals == NULL ? is_own_row : (Node *) makeBoolExpr(AND_EXPR, list_make2(is_own_row, query->jointree->quals), -1);
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  policies_dropped_from_a_lock)
    OLD='locked->securityQuals = lcons(is_own_row, locked->securityQuals);' NEW='locked->securityQuals = list_make1(is_own_row);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  lock_marked_as_a_modifying_select)
    OLD='	locked->securityQuals = lcons(is_own_row, locked->securityQuals);
	table_close(table, NoLock);
' NEW='	locked->securityQuals = lcons(is_own_row, locked->securityQuals);
	table_close(table, NoLock);
	context->statement->hasModifyingCTE = true;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  claims_of_locks_run_without_a_trigger_level)
    OLD='	if (estate->es_top_eflags & EXEC_FLAG_SKIP_TRIGGERS)
		AfterTriggerBeginQuery();
' NEW='	if (false)
		AfterTriggerBeginQuery();
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  layer_of_a_lock_not_locked)
    OLD='	LockRelationOid(layer_oid, locked->rellockmode);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  keys_taken_beside_those_who_share_them)
    OLD='	if (!may_change_a_key(writer, estate))' NEW='	(void) may_change_a_key;
	if (true)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  claim_reads_a_source_the_write_reads_again)
    OLD='rowbranch_read_sources_once(write, context->outer_with_queries);' NEW='true;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  locks_read_a_source_again)
    OLD='context->depth == 0 && !rowbranch_read_sources_once(query, NIL))' NEW='false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  with_query_not_materialized_read_twice)
    OLD='	materialize_with_queries(outer_with_queries);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/sources.c ;;
  subquery_of_a_join_condition_not_read_once)
    sed -i 's/,\.mergeJoinCondition = reader->mergeJoinCondition//' src/sources.c
    grep -c '\.jointree = reader->jointree,$' src/sources.c ;;
  subquery_of_a_merge_action_not_read_once)
    sed -i 's/^\t\.mergeActionList = reader->mergeActionList};$/\t};/' src/sources.c
    grep -c '^	};$' src/sources.c ;;
  samples_drawn_once_for_the_claim_and_once_for_the_write)
    OLD='		return ((TableSampleClause *) node)->repeatable == NULL;
' NEW='		return false;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  locking_subquery_read_again_for_the_write)
    OLD='return ((Query *) node)->rowMarks != NIL || query_tree_walker((Query *) node, read_again_walker' NEW='return query_tree_walker((Query *) node, read_again_walker' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  with_queries_see_the_rows_a_claim_copied)
    OLD='	estate->es_snapshot->curcid = read->command;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  with_query_that_locks_read_as_before_its_claim)
    OLD='		read->command = InvalidCommandId;
' NEW='		;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  with_query_that_locks_read_behind_every_claim)
    OLD='		read->command = *read->command_now;
' NEW='		read->command = GetCurrentCommandId(false);
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  rows_locked_at_the_command_of_the_reader)
    OLD='	estate->es_output_cid = read->command;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  write_in_with_read_as_before_the_claims)
    OLD='	if (IsA(rows, ModifyTableState))
		read->command = node->state->es_snapshot->curcid;
	else if' NEW='	if' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  write_in_with_left_half_done_as_rows_are_copied)
    OLD='	(void) write_read_walker(&claim->ps, NULL);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  subquery_of_a_condition_not_read_once)
    OLD='		if (can_be_read_once(source, place))
' NEW='		if (false)
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/sources.c ;;
  source_that_locks_rows_read_apart)
    OLD='	if (!is_absent(source->limitCount, false)' NEW='	if (source->rowMarks != NIL || !is_absent(source->limitCount, false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/sources.c ;;
  source_with_an_offset_of_zero_read_apart)
    OLD='(is_offset && DatumGetInt64(count->constvalue) == 0)' NEW='false' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/sources.c ;;
  chance_inside_a_with_query_not_seen)
    OLD=' || query_tree_walker((Query *) node, chance_walker, context, 0)' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/sources.c ;;
  window_over_every_row_read_twice)
    OLD='return source->hasWindowFuncs && has_a_window_over_every_row(source) && !are_windows_ordered_by_a_key(source);' NEW='return false;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/sources.c ;;
  limit_in_a_with_query_of_a_subquery_read_twice)
    OLD='	if (source->cteList != NIL &&' NEW='	if (false &&' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/sources.c ;;
  aggregate_beside_a_window_read_twice)
    OLD='	if (source->hasAggs && source->groupClause == NIL)' NEW='	if (source->hasAggs && !source->hasWindowFuncs && source->groupClause == NIL)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/sources.c ;;
  aggregate_over_an_empty_grouping_read_twice)
    OLD='	if (source->hasAggs && source->groupClause == NIL)' NEW='	if (source->hasAggs && source->groupingSets == NIL && source->groupClause == NIL)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/sources.c ;;
  window_beside_a_partitioned_one_read_twice)
    OLD='		if (window->partitionClause == NIL)
			return true;
	}
	return false;' NEW='		if (window->partitionClause != NIL)
			return false;
	}
	return true;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/sources.c ;;
  group_column_taken_for_a_key)
    OLD=' && column->varno == ((RangeTblRef *) from)->rtindex)' NEW=')' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/sources.c ;;
  source_of_a_lock_moved_ahead_of_what_it_reaches)
    OLD='	reach_can_be_read = !reaches_what_a_claim_cannot_read(query, statement, context->depth);
	if (context->depth == 0 && !rowbranch_read_sources_once(query, NIL))
		reach_can_be_read = false;
' NEW='	reach_can_be_read = context->depth > 0 || rowbranch_read_sources_once(query, NIL);
	reach_can_be_read = !reaches_what_a_claim_cannot_read(query, statement, context->depth) && reach_can_be_read;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  window_over_a_key_read_apart)
    OLD=' && !are_windows_ordered_by_a_key(source);' NEW=' && (are_windows_ordered_by_a_key(source) || true);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/sources.c ;;
  source_moved_past_a_with_query_between)
    OLD='levels_above > 0 && levels_above < between->depth_of_the_source' NEW='false && levels_above' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/sources.c ;;
  source_left_behind_not_noted)
    OLD='	place->leaves_one_read_twice = true;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/sources.c ;;
  source_moved_with_the_levels_it_had)
    OLD='	IncrementVarSublevelsUp((Node *) *source, 1 - place->depth, 1);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/sources.c ;;
  source_of_an_outer_row_moved)
    OLD='		if (contain_vars_of_level((Node *) source, above))
' NEW='		if (false)
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/sources.c ;;
  source_that_writes_read_ahead_of_the_write)
    OLD=' || contain_volatile_functions((Node *) source))' NEW=')' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/sources.c ;;
  aggregates_that_keep_the_order_of_rows_read_twice)
    OLD='	if (source->hasAggs && source->groupClause' NEW='	if (false && source->groupClause' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/sources.c ;;
  claim_sees_the_rows_it_has_copied)
    OLD='	estate->es_snapshot->curcid = claim_command;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  lock_not_obtained_names_the_layer)
    OLD='			raise_lock_of_the_table(raised, holder->eref->colnames);
' NEW='			(void) raise_lock_of_the_table;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  references_moved_before_the_next_claim)
    OLD='		context->lock_claims = lappend(context->lock_claims, claim);
	}
	foreach(cell, locked_indexes)
		number_columns_as_in_the_layer(query, lfirst_int(cell));
	foreach(cell, locked_indexes)
		lock_the_layer_instead(query, lfirst_int(cell), context);
' NEW='		context->lock_claims = lappend(context->lock_claims, claim);
		number_columns_as_in_the_layer(query, lfirst_int(cell));
		lock_the_layer_instead(query, lfirst_int(cell), context);
	}
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  claim_of_a_lock_reads_a_writing_with_query)
    OLD='(depth > 0 || statement->hasModifyingCTE)' NEW='(depth > 0)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  claim_of_a_lock_reads_a_with_query_from_below)
    OLD='(depth > 0 || statement->hasModifyingCTE)' NEW='(statement->hasModifyingCTE)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  claim_of_a_lock_reads_the_level_above)
    OLD='for (int above = 1; above <= depth; above++)' NEW='for (int above = 1; above <= 0; above++)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  claim_made_for_a_grouped_level)
    OLD='	CheckSelectLocking(query, linitial_node(RowMarkClause, query->rowMarks)->strength);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  lock_taken_beside_the_lock_of_the_branch)
    OLD='	CheckSelectLocking(query, linitial_node(RowMarkClause, query->rowMarks)->strength);
	branch_lock = lock_branch_for_write(RowExclusiveLock);
' NEW='	CheckSelectLocking(query, linitial_node(RowMarkClause, query->rowMarks)->strength);
	branch_lock = InvalidOid;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  kept_plan_of_a_lock_without_the_lock_of_the_branch)
    OLD='		statement->rtable = lappend(statement->rtable, branch_lock_holder_of(branch_lock, RowExclusiveLock));' NEW='		(void) statement;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  privileges_of_a_lock_not_checked)
    OLD='permission_holder_of(locked->relid, locked->perminfoindex)' NEW='permission_holder_of(locked->relid, 0)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  claims_of_a_cursor_run_at_its_first_fetch)
    OLD='claims_as_it_starts = only_reads &&' NEW='claims_as_it_starts = false &&' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  claim_of_a_lock_reads_merge_action)
    OLD='if (merge_support_walker((Node *) reach, NULL))' NEW='if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  key_moved_beside_a_lock_of_its_rows)
    OLD='if (moves_keys && (branch_row_lock_walker((Node *) write->targetList, NULL) ||' NEW='if (moves_keys && (false ||' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  key_moved_beside_a_with_query_that_locks)
    OLD='(rowbranch_with_query_walker((Node *) write->targetList, NULL) &&' NEW='(false &&' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  key_not_moved_beside_a_lock_of_a_plain_table)
    OLD='(rowbranch_is_enabled_table(locked->relid) || rowbranch_is_layer(locked->relid))' NEW='OidIsValid(locked->relid)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  snapshot_of_a_raw_lock_not_behind_the_lock)
    OLD='search->locks_rows |= ((SelectStmt *) node)->lockingClause != NIL;' NEW='(void) search;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  snapshot_of_a_lock_not_behind_the_lock)
    OLD='search->locks_rows |= query->rowMarks != NIL;' NEW='(void) search;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  snapshot_of_a_cursor_not_behind_the_lock)
    OLD='return ((DeclareCursorStmt *) utility)->query;' NEW='return NULL;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  snapshot_of_execute_not_behind_the_lock)
    OLD='	if (IsA(utility, ExecuteStmt))
		return utility;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  snapshot_of_an_executed_lock_not_behind_the_lock)
    OLD='return prepared != NULL && expression_tree_walker(' NEW='return false && expression_tree_walker(' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  keys_of_a_branch_followed_on_the_table)
    OLD='if (is_on_branch() && (!InNoForceRLSOperation() || rowbranch_relay_is_under_way()))' NEW='if (is_on_branch() && !InNoForceRLSOperation())' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  plans_of_the_table_kept_for_a_branch)
    OLD='	if (key_plans_last_asked_for == KEY_PLANS_OF_THE_TABLE)
' NEW='	if (false)
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  plans_of_a_branch_kept_for_the_table)
    OLD='	if (key_plans_last_asked_for == KEY_PLANS_OF_A_BRANCH)
' NEW='	if (false)
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  copies_checked_against_keys)
    OLD='	rowbranch_statement.writes = ROWS_ARE_COPIED;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  truncate_checked_against_keys)
    OLD='rowbranch_writes_are_copies = true;' NEW='rowbranch_writes_are_copies = false;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  rows_taken_from_the_source_checked_one_by_one)
    OLD='rowbranch_writes_are_copies = PG_GETARG_BOOL(4);' NEW='rowbranch_writes_are_copies = false;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  key_moves_followed_as_deletes)
    OLD='		rowbranch_statement.writes = KEYS_ARE_MOVED;
' NEW='		rowbranch_statement.writes = ROWS_ARE_WRITTEN_AS_STATED;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  key_moves_not_followed)
    OLD='		rowbranch_statement.writes = KEYS_ARE_MOVED;
' NEW='		rowbranch_statement.writes = ROWS_ARE_COPIED;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  writes_left_to_the_end_not_checked)
    OLD='ExecutorFinish_hook = finish_with_the_statement_noted;' NEW='ExecutorFinish_hook = finish_with_the_errors_of_the_table;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  actions_followed_into_plain_tables)
    OLD='of_a_key_move || !rowbranch_is_enabled_table(trigger->tgconstrrelid));' NEW='of_a_key_move);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  deferrable_keys_checked_at_the_statement)
    OLD='SELECT t.relid, '"'"'relay_row'"'"', t.oid, CASE WHEN t.tgdeferrable THEN' NEW='SELECT t.relid, '"'"'relay_row'"'"', t.oid, CASE WHEN t.tgdeferrable AND NOT t.tgisinternal THEN' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  deferrable_keys_not_checked)
    OLD='FROM of_the_table t WHERE t.is_for_rows AND NOT t.is_before' NEW='FROM of_the_table t WHERE t.is_for_rows AND NOT t.is_before AND NOT (t.tgisinternal AND t.tgdeferrable)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  deferred_keys_checked_on_the_branch_of_the_session)
    OLD=' || !enter_the_branch_of(event.new_layer_row,' NEW=' || false && !enter_the_branch_of(event.new_layer_row,' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  rows_replaced_since_checked_against_keys)
    OLD='		if (table_tuple_satisfies_snapshot(event->layer, event->new_layer_row, SnapshotSelf))
' NEW='		if (true)
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  changed_key_values_not_checked)
    OLD='	if (old_row == NULL)
		return true;' NEW='	if (old_row == NULL)
		return false;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/triggers.c ;;
  updated_key_values_not_checked)
    OLD='is_asked = RI_FKey_fk_upd_check_required(' NEW='is_asked = false && RI_FKey_fk_upd_check_required(' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/triggers.c ;;
  referenced_rows_deleted_without_a_check)
    OLD='is_asked = RI_FKey_pk_upd_check_required(' NEW='is_asked = false && RI_FKey_pk_upd_check_required(' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/triggers.c ;;
  unchanged_key_values_wait_for_a_check)
    OLD='is_asked = RI_FKey_fk_upd_check_required(' NEW='is_asked = true || RI_FKey_fk_upd_check_required(' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/triggers.c ;;
  match_full_with_some_nulls_taken)
    OLD='if (null_count > 0 && null_count < key->column_count &&' NEW='if (false &&' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  referenced_rows_read_as_the_writer)
    OLD='SetUserIdAndSecContext(rowbranch_owner_of_relation(key->form->confrelid),' NEW='SetUserIdAndSecContext(caller,' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  main_read_for_a_referenced_row_of_the_branch)
    OLD=' && !(event->layer != NULL && is_row_held(event, &key, values))' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  referenced_row_of_the_branch_left_unlocked)
    OLD=' && lock_row(layer, row)' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/held.c ;;
  referenced_row_locked_without_its_newer_version)
    OLD='TUPLE_LOCK_FLAG_LOCK_UPDATE_IN_PROGRESS' NEW='0' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/held.c ;;
  row_deleted_on_the_branch_referenced)
    OLD=' && !rowbranch_is_dead(row)' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/held.c ;;
  referenced_row_of_the_branch_locked_where_all_is_read_only)
    OLD='XactReadOnly || ' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/held.c ;;
  referenced_row_of_the_branch_locked_without_the_right)
    OLD='pg_class_aclmask(table_oid, role, ACL_SELECT | ACL_UPDATE, ACLMASK_ALL) == (ACL_SELECT | ACL_UPDATE)' NEW='true' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/held.c ;;
  schema_of_a_referenced_row_of_the_branch_not_asked_about)
    OLD='object_aclcheck(NamespaceRelationId, get_rel_namespace(table_oid), role, ACL_USAGE) == ACLCHECK_OK' NEW='true' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/held.c ;;
  equality_of_a_key_called_without_the_right)
    OLD='object_aclcheck(ProcedureRelationId, get_opcode(equality), GetUserId(), ACL_EXECUTE) == ACLCHECK_OK' NEW='true' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/held.c ;;
  schema_of_the_equality_of_a_key_not_asked_about)
    OLD='		GetSysCacheOid1(OPEROID, Anum_pg_operator_oprnamespace, ObjectIdGetDatum(equality)),
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/held.c ;;
  schema_of_the_type_of_a_key_not_asked_about)
    OLD='		GetSysCacheOid1(TYPEOID, Anum_pg_type_typnamespace, ObjectIdGetDatum(left_type)),
		GetSysCacheOid1(TYPEOID, Anum_pg_type_typnamespace, ObjectIdGetDatum(right_type)),
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/held.c ;;
  key_searched_for_in_an_index_left_unfinished)
    OLD='!form->indisvalid || ' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/held.c ;;
  key_searched_for_in_an_index_newer_than_the_snapshot)
    OLD='is_newer_than_the_snapshot(index) || ' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/held.c ;;
  key_searched_for_in_an_index_of_more_columns)
    OLD='form->indnkeyatts != reference->column_count + 1 || ' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/held.c ;;
  key_searched_for_by_an_operator_the_index_lacks)
    OLD='get_op_opfamily_strategy(equality, index->rd_opfamily[place]) != BTEqualStrategyNumber || ' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/held.c ;;
  key_searched_for_past_the_snapshot)
    OLD='PushActiveSnapshot(GetTransactionSnapshot());' NEW='PushActiveSnapshot(GetLatestSnapshot());' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/held.c ;;
  key_compared_with_the_collation_of_an_index)
    OLD=' || index->rd_indcollation[place] != TupleDescAttr(RelationGetDescr(layer), column - 1)->attcollation' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/held.c ;;
  key_value_searched_for_in_its_own_type)
    OLD=' || !IsBinaryCoercible(reference->types[nth], right_type)' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/held.c ;;
  key_searched_for_in_an_index_of_every_branch)
    OLD=' || form->indkey.values[0] != LAYER_NUMBER_ATTNO' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/held.c ;;
  key_values_shown_to_whoever_writes)
    OLD='may_read_the_key(event->table, key) ?' NEW='true ?' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  disabled_keys_checked_on_a_branch)
    OLD='timing, written) && rowbranch_fires_in_the_session(trigger) &&' NEW='timing, written) && (trigger->tgisinternal || rowbranch_fires_in_the_session(trigger)) &&' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/triggers.c ;;
  triggers_of_a_deferrable_key_left_to_the_key)
    OLD='	if (OidIsValid(constraint_oid))
' NEW='	if (false)
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  rows_that_break_an_added_key_kept)
    OLD='PERFORM rowbranch.refuse_rows_that_break_a_key(k.held_by)' NEW='PERFORM k.held_by' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  keys_not_validated_asked_of_branches)
    OLD='c.convalidated AND (c.conrelid = joined.relid' NEW='true AND (c.conrelid = joined.relid' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  keys_added_later_not_followed)
    in_function is_out_of_step 'OR EXISTS (SELECT 1 FROM rowbranch.layer_triggers_out_of_step(ARRAY[storage]))' '' ;;
  key_beside_no_rows_of_a_branch_not_let_through)
    in_function refuse_rows_that_break_a_key "IF NOT has_rows THEN" "IF false THEN" ;;
  keys_asked_under_an_old_snapshot)
    in_function refuse_rows_that_break_a_key "IF current_setting('transaction_isolation') NOT IN ('read committed', 'read uncommitted') THEN" "IF false THEN" ;;
  taken_rows_not_asked_for_their_parents)
    OLD='        IF held.conrelid = ANY (changed_by_the_taker) THEN
' NEW='        IF false THEN
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  taken_rows_not_asked_for_their_children)
    OLD='        IF held.confrelid = ANY (changed_by_the_taker) THEN
' NEW='        IF false THEN
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  combined_key_columns_not_asked)
    OLD='OR cardinality(c.conkey) > 1 AND c.conrelid = ANY (changed_by_the_source))' NEW='OR false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  writes_read_by_another_write_not_checked)
    OLD='	rowbranch_statement.writes = ROWS_ARE_WRITTEN_AS_STATED;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/triggers.c ;;
  key_moves_read_by_another_write_not_followed)
    OLD='	if (rowbranch_statement.writes_as_stated)
' NEW='	if (write_of_the_statement == ROWS_ARE_WRITTEN_AS_STATED)
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  rows_written_twice_not_checked_at_the_commit)
    OLD='rowbranch_is_written_by_this_transaction(old_layer_tuple) ? GetCurrentTransactionId() :' NEW='rowbranch_is_written_by_this_transaction(old_layer_tuple) && !followed->trigger->tgdeferrable ? GetCurrentTransactionId() :' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/triggers.c ;;
  rows_written_twice_not_checked_at_the_statement)
    OLD='rowbranch_is_written_by_this_transaction(old_layer_tuple) ? GetCurrentTransactionId() :' NEW='rowbranch_is_written_by_this_transaction(old_layer_tuple) && followed->trigger->tgdeferrable ? GetCurrentTransactionId() :' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/triggers.c ;;
  cluster_beside_checks_left_to_the_commit)
    OLD='		rowbranch_refuse_while_checks_wait(table_oid, statement);' NEW='		(void) table_oid;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  cluster_refused_ahead_of_the_rights)
    OLD=' && pg_class_aclcheck(table_oid, GetUserId(), ACL_MAINTAIN) == ACLCHECK_OK)' NEW=')' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  truncate_beside_checks_left_to_the_commit)
    OLD='		rowbranch_refuse_while_checks_wait(lfirst_oid(cell), "TRUNCATE");
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  constraint_dropped_beside_checks_left_to_the_commit)
    OLD='	rowbranch_refuse_while_checks_wait(table_oid, "ALTER TABLE");
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  constraint_kept_ahead_of_the_rights)
    OLD=' || !object_ownercheck(RelationRelationId, table_oid, GetUserId()))' NEW=')' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  key_dropped_beside_checks_of_the_referenced_table)
    OLD='	rowbranch_refuse_while_checks_wait(((Form_pg_constraint) GETSTRUCT(constraint))->confrelid, "ALTER TABLE");
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  truncate_refused_ahead_of_a_read_only_transaction)
    OLD='	PreventCommandIfReadOnly("TRUNCATE TABLE");
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  constraint_kept_ahead_of_a_read_only_transaction)
    OLD='	if (XactReadOnly || !IsA(utility, AlterTableStmt))' NEW='	if (!IsA(utility, AlterTableStmt))' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  ddl_beside_a_waiting_check_refused_for_foreign_keys_alone)
    OLD='if (OidIsValid(layer_oid) && AfterTriggerPendingOnRel(layer_oid))' NEW='if (OidIsValid(layer_oid) && AfterTriggerPendingOnRel(layer_oid) && (is_beside_a_table || ({
		Relation	asked = table_open(relation_oid, AccessShareLock);
		bool		has_a_key = false;

		for (int nth = 0; asked->trigdesc != NULL && nth < asked->trigdesc->numtriggers; nth++)
			has_a_key = has_a_key || RI_FKey_trigger_type(asked->trigdesc->triggers[nth].tgfoid) != RI_TRIGGER_NONE;
		table_close(asked, NoLock);
		has_a_key;
	})))' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  storage_named_by_a_refused_drop)
    OLD='if (access == OAT_DROP && class_oid == RelationRelationId && sub_id == 0)' NEW='if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  storage_named_by_a_refused_alteration)
    OLD='	rowbranch_refuse_while_checks_wait(beside_oid, "ALTER TABLE");
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  storage_named_by_a_refused_change_of_the_owner)
    OLD='    IF rowbranch.has_pending_trigger_events(beside) THEN' NEW='    IF false THEN' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  statements_inside_an_action_taken_for_the_action)
    OLD='	relay_under_way = false;
	return is_relayed;' NEW='	return is_relayed;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  functions_inside_an_action_past_the_branch)
    OLD=' & ~SECURITY_NOFORCE_RLS' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  branch_of_a_layer_kept_past_the_statement)
    OLD='layer_last_relayed.command == command && ' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  new_branches_not_asked_for_keys_left_to_the_commit)
    OLD='    PERFORM rowbranch.refuse_keys_left_to_the_commit(create_branch_body.branch);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  takers_not_asked_for_keys_left_to_the_commit)
    OLD='        PERFORM rowbranch.refuse_keys_left_to_the_commit(taker.name, caller);
' NEW='        NULL;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  merged_branches_not_asked_for_keys_left_to_the_commit)
    in_function merge_body 'EXISTS (SELECT 1 FROM rowbranch.keys_left_to_the_commit())' 'false' ;;
  actions_of_a_merge_not_asked_for_at_its_end)
    in_function merge_body ' OR rowbranch.has_run_an_action()' '' ;;
  merged_rows_not_asked_for_their_parents)
    in_function refuse_keys_broken_by_merging 'IF held.conrelid = ANY (changed) THEN' 'IF false THEN' ;;
  merged_rows_not_asked_for_their_children)
    in_function refuse_keys_broken_by_merging 'IF held.confrelid = ANY (changed) THEN' 'IF false THEN' ;;
  merged_rows_of_a_broken_key_asked)
    in_function refuse_keys_broken_by_merging 'fk WHERE x.rb_new OR %s' 'fk WHERE true OR %s' ;;
  combined_values_not_asked_for_a_key_not_valid)
    in_function refuse_keys_broken_by_taking '%s%s) OR %s' '%s%s) OR false AND %s' ;;
  keys_of_two_owners_read_by_one)
    OLD='    IF reads_both IS NULL THEN
        referencing_rows := rowbranch.' NEW='    IF false THEN
        referencing_rows := rowbranch.' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  rows_of_a_key_read_under_forced_policies)
    in_function find_broken_key "columns, referencing_rows), 'pg_catalog, pg_temp', past_rights => true" "columns, referencing_rows), 'pg_catalog, pg_temp', past_rights => false" ;;
  owners_under_a_policy_read_keys_at_once)
    OLD=' OR rowbranch.is_policed(t.tbl, o.owner))' NEW=')' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  keys_relayed_ahead_of_every_trigger)
    OLD='CASE WHEN t.tgdeferrable THEN t.tgconstraint ELSE 0 END, t.tgname, t.tginitdeferred' NEW='CASE WHEN t.tgdeferrable THEN t.tgconstraint ELSE 0 END, (CASE WHEN t.tgisinternal THEN '"'"'0'"'"' ELSE '"'"''"'"' END || t.tgname)::name, t.tginitdeferred' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  depth_of_a_condition_read_inside_the_relay)
    OLD='(Expr *) read_depth_of_the_table(condition_of(trigger, table), NULL)' NEW='(Expr *) condition_of(trigger, table)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/triggers.c ;;
  conditions_of_triggers_not_read)
    OLD='	if (trigger->tgqual == NULL)
' NEW='	if (true)
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/triggers.c ;;
  statement_triggers_called_as_the_write_ends)
    OLD='		fire_behind_the_write(writer);
' NEW='	{
		AfterTriggerBeginQuery();
		fire_behind_the_write(writer);
		AfterTriggerEndQuery(node->state);
	}
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/triggers.c ;;
  writes_ended_twice)
    OLD='	if (TupIsNull(row) && !was_over)
' NEW='	if (TupIsNull(row))
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/triggers.c ;;
  truncate_of_a_branch_past_its_triggers)
    OLD='		rowbranch_call_truncate_triggers(lfirst_oid(cell), false);
' NEW='		(void) lfirst_oid(cell);
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  end_of_a_truncate_past_its_triggers)
    OLD='		rowbranch_call_truncate_triggers(lfirst_oid(cell), true);
' NEW='		(void) lfirst_oid(cell);
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  merges_into_main_fire_triggers)
    OLD='		rowbranch_silence_triggers(query_desc->estate);
' NEW='		;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  merges_into_a_branch_fire_triggers)
    OLD=' && !rowbranch_statement.is_of_a_merge);
}' NEW=');
}' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/triggers.c ;;
  merges_into_a_branch_fire_triggers_behind)
    OLD='	if (rowbranch_statement.is_of_a_merge)
		return false;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/triggers.c ;;
  resolves_fire_triggers)
    OLD='merge_is_under_way = takes_changes;' NEW='merge_is_under_way = merges(body_name_of(fcinfo));' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  resolves_into_main_fire_triggers)
    OLD='merge_is_under_way = takes_changes;' NEW='merge_is_under_way = merges(body_name_of(fcinfo)) || (takes_changes && rowbranch_branch_of_the_session() != NULL);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  resolves_into_a_branch_fire_triggers)
    OLD='merge_is_under_way = takes_changes;' NEW='merge_is_under_way = merges(body_name_of(fcinfo)) || (takes_changes && rowbranch_branch_of_the_session() == NULL);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  resolves_refused_where_merges_are)
    OLD='strcmp(body_name, "merge_from_body") == 0;' NEW='strcmp(body_name, "merge_from_body") == 0 || strcmp(body_name, "resolve_body") == 0;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  triggers_ahead_of_a_write_of_a_merge_fire)
    OLD='			if (!triggers->triggers[nth].tgisinternal)
				triggers->triggers[nth].tgenabled = TRIGGER_DISABLED;' NEW='			if (!triggers->triggers[nth].tgisinternal && !TRIGGER_FOR_BEFORE(triggers->triggers[nth].tgtype))
				triggers->triggers[nth].tgenabled = TRIGGER_DISABLED;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/triggers.c ;;
  statements_of_a_merge_into_a_branch_fire_triggers)
    OLD='!is_of_a_merge && has_statement_triggers(' NEW='has_statement_triggers(' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/triggers.c ;;
  merges_silence_the_actions_of_plain_tables)
    OLD='		if (triggers == NULL || !rowbranch_is_enabled_table(RelationGetRelid(written->ri_RelationDesc)))
' NEW='		if (triggers == NULL)
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/triggers.c ;;
  actions_of_a_merge_fire_no_triggers)
    OLD='	return query_desc->dest != NULL && query_desc->dest == rowbranch_destination_of_a_merge;' NEW='	return (query_desc->dest != NULL && query_desc->dest == rowbranch_destination_of_a_merge) || ((query_desc->estate->es_top_eflags & EXEC_FLAG_SKIP_TRIGGERS) != 0 && rowbranch_statement.is_of_a_merge);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  statement_triggers_of_a_merge_taken_for_fired)
    OLD='		triggers->trig_insert_before_statement = triggers->trig_update_before_statement = triggers->trig_delete_before_statement = false;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/triggers.c ;;
  rows_a_merge_carries_over_given_to_statement_triggers)
    OLD='	foreach(cell, estate->es_auxmodifytables)
		castNode(ModifyTableState, lfirst(cell))->mt_transition_capture = NULL;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/triggers.c ;;
  moved_rows_known_by_the_name_of_a_column)
    OLD='		if (tells_places)
' NEW='		if (tells_places || (!is_write_marked(leader->cteplanstate, leader->ss.ps.state, CMD_UPDATE, MOVED_MARK) &&
							 strcmp(NameStr(TupleDescAttr(row->tts_tupleDescriptor, row->tts_tupleDescriptor->natts - 1)->attname), CARRIED_NAME) == 0))
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  statements_of_a_trigger_taken_for_the_merge)
    OLD='rowbranch_rows_given != NULL && rowbranch_statement.is_of_a_merge;' NEW='rowbranch_rows_given != NULL;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  triggers_of_other_columns_called)
    OLD='	if (trigger->tgnattr == 0 || assigned == NULL)
' NEW='	if (true)
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/triggers.c ;;
  upserts_call_no_update_trigger_of_the_statement)
    OLD='		return 1 << CMD_INSERT | 1 << CMD_UPDATE;
' NEW='		return 1 << CMD_INSERT;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  values_a_trigger_sets_not_held)
    OLD='bool		assigns = rowbranch_trigger_may_assign(held_by->rd_index->indrelid);' NEW='bool		assigns = false;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  keys_moved_by_a_trigger)
    OLD='		refuse_a_key_set_by_a_trigger(event, returned);
' NEW='		(void) refuse_a_key_set_by_a_trigger;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  keys_moved_under_an_update_trigger)
    OLD='			rowbranch_refuse_to_move_keys_under_triggers(' NEW='			(void) (' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  key_moves_given_to_triggers)
    OLD='FROM of_the_table t WHERE (t.held_by IS NOT NULL AND t.tgtype & 8 = 0' NEW='FROM of_the_table t WHERE (t.is_for_rows AND NOT t.is_before' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  transition_tables_left_out_of_row_triggers)
    OLD='	refuse_rows_of_the_statement(event->table, trigger);
' NEW='	(void) refuse_rows_of_the_statement;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/triggers.c ;;
  triggers_called_whatever_the_session_replicates)
    OLD='	return trigger->tgenabled != TRIGGER_DISABLED &&
' NEW='	return trigger->tgenabled != TRIGGER_DISABLED || true ||
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/triggers.c ;;
  constraint_triggers_called_at_once)
    OLD='SELECT t.relid, '"'"'relay_row'"'"', t.oid, CASE WHEN t.tgdeferrable THEN' NEW='SELECT t.relid, '"'"'relay_row'"'"', t.oid, CASE WHEN t.tgdeferrable AND t.tgisinternal THEN' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  values_a_trigger_returns_not_written)
    OLD='	if (is_kept && returned != NULL)
' NEW='	if (false)
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  rows_a_trigger_skips_written)
    OLD='	return PointerGetDatum(is_kept ? stated : NULL);
' NEW='	return PointerGetDatum(stated);
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  rows_claimed_for_a_lock_outside_a_level)
    OLD='	if (claims_as_it_starts)
		AfterTriggerBeginQuery();
' NEW='	if (false)
		AfterTriggerBeginQuery();
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  events_of_a_layer_left_behind_lost)
    OLD='nth = list_length(layers_left_behind) - 1; nth >= 0;' NEW='nth = -1; nth >= 0;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  newer_layer_of_an_undone_merge)
    OLD='left->layer != layer_number || branch_at_the_layer(layer_number) != NULL)' NEW='left->layer != layer_number)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  layer_of_a_merge_rolled_back_followed)
    OLD='nth = list_length(layers_left_behind) - 1; nth >= 0; nth--)' NEW='nth = 0; nth < list_length(layers_left_behind); nth++)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c
    OLD='		nth = list_length(layers_left_behind);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$ENV{NEW}/ge' src/relay.c ;;
  a_second_layer_left_behind_not_followed)
    OLD='		nth = list_length(layers_left_behind);
' NEW='		break;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  keys_of_triggers_compared_as_stored)
    OLD='!datum_image_eq(stated, set,' NEW='!datumIsEqual(stated, set,' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  keys_of_a_layer_left_behind_relayed)
    OLD='		else if (!event.is_of_a_layer_left_behind)
' NEW='		else
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  merge_inside_a_write_to_the_branch)
    OLD='statement->branch_written != NULL && strcmp(statement->branch_written, branch) == 0' NEW='false' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  merge_inside_a_write_to_another_branch_refused)
    OLD='statement->branch_written != NULL && strcmp(statement->branch_written, branch) == 0' NEW='statement->branch_written != NULL' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  layer_left_behind_by_merge_not_told)
    OLD='        PERFORM rowbranch.leave_layer_behind(merged.name, merged.layer, new_layer);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  layer_left_behind_by_merge_from_not_told)
    OLD='        PERFORM rowbranch.leave_layer_behind(taker.name, taker.layer, new_layer);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  virtual_columns_of_the_old_row_in_a_condition)
    OLD='expand_generated_columns_in_expr(stringToNode(trigger->tgqual), table, PRS2_OLD_VARNO)' NEW='(Node *) stringToNode(trigger->tgqual)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/triggers.c ;;
  virtual_columns_of_the_new_row_in_a_condition)
    OLD='expand_generated_columns_in_expr(condition, table, PRS2_NEW_VARNO)' NEW='condition' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/triggers.c ;;
  generated_key_compared_as_a_trigger_returns_it)
    OLD='	Bitmapset  *key = stated_columns_of_the_key(event->table);
' NEW='	Bitmapset  *key = RelationGetIndexAttrBitmap(event->table, INDEX_ATTR_BITMAP_PRIMARY_KEY);
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  columns_of_a_generated_key_set_by_a_trigger)
    OLD='			pull_varattnos(build_generation_expression(table, attno), 1, &stated);
' NEW='			(void) 0;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  virtual_columns_a_trigger_sets_shown)
    OLD=' ? returned : without_virtual_values(returned, RelationGetDescr(event->table));' NEW=' || without_virtual_values == NULL ? returned : returned;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/triggers.c ;;
  routed_reads_forget_their_table)
    OLD='	reference->subquery = read;
' NEW='	reference->subquery = read;
	reference->relid = InvalidOid;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  claims_ask_the_checks)
    OLD='		rowbranch_ask_no_check(claim);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  deletes_ask_the_checks)
    OLD='		rowbranch_ask_no_check(writer);
' NEW='		(void) 0;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/triggers.c ;;
  copies_not_asked_for_a_conflict)
    OLD='		writer->arbiterIndexes = list_append_unique_oid(writer->arbiterIndexes, (Oid) strtoul(copies + 1, &behind, 10));
' NEW='		(void) strtoul(copies + 1, &behind, 10);
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  key_of_the_layer_asked_ahead_of_the_copies)
    OLD='		if (!index->rd_index->indisprimary)
			continue;
' NEW='		if (true)
			continue;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  rows_found_by_the_key_taken_as_met)
    OLD='WHERE rb_new.rb_in AND rb_inherited.rb_in AND %2$s) THEN true'\''' NEW='WHERE rb_new.rb_in AND rb_inherited.rb_in) THEN true'\''' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  rows_met_outside_the_predicate)
    OLD='WHERE rb_new.rb_in AND rb_inherited.rb_in AND %2$s) THEN true'\''' NEW='WHERE %2$s) THEN true'\''' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  indexes_not_in_the_target_taken_as_met)
    OLD='		if (!list_member_oid(indexes, index_of_the_check(layer_write, TEMPLATE_CHECKS_AHEAD_OF_VALUES + nth - 1, &copy_name)))
' NEW='		(void) index_of_the_check(layer_write, TEMPLATE_CHECKS_AHEAD_OF_VALUES + nth - 1, &copy_name);
		if (indexes == NIL)
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  key_taken_as_the_target_always)
    OLD='	if (met->is_the_key)
		castNode' NEW='	if (true)
		castNode' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  given_values_not_claimed)
    OLD='by_values_too ? (is_one_row' NEW='false ? (is_one_row' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  given_values_looked_up_beside_the_layer)
    OLD='CASE WHEN with_own_rows THEN written.layer END, with_own_rows,' NEW='written.layer, with_own_rows,' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  given_rows_under_one_command)
    OLD='stated == NULL || stated->action == ONCONFLICT_NOTHING ? ROWS_THAT_MEET : " "' NEW='stated == NULL ? ROWS_THAT_MEET : " "' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  command_of_a_given_row_left_to_the_statement)
    OLD='	write->state->es_output_cid = command_of_the_caller;
' NEW='	(void) command_of_the_caller;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/triggers.c ;;
  indexes_not_held_taken_as_a_target)
    OLD='		refuse_index_not_held(&met, layer_write, table);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  deferrable_targets_refused_as_the_others)
    OLD='		if (!index->rd_index->indimmediate)
' NEW='		if (false)
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  claims_ahead_of_the_order_of_indexes)
    OLD='	prepare_to_write(query_desc->planstate, estate, is_path_of_another);
	foreach(cell, estate->es_subplanstates)
		prepare_to_write(lfirst(cell), estate, is_path_of_another);
' NEW='	if (claims != NIL)
		run_claim(linitial(claims), estate, GetCurrentCommandId(true));
	prepare_to_write(query_desc->planstate, estate, is_path_of_another);
	foreach(cell, estate->es_subplanstates)
		prepare_to_write(lfirst(cell), estate, is_path_of_another);
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  upserts_taken_as_updates_of_every_column)
    OLD='	write->rteperminfos = lappend(write->rteperminfos, layer_permission);
	target = rt_fetch(target_index, write->rtable);' NEW='	if (write->commandType == CMD_INSERT && write->onConflict != NULL && write->onConflict->action == ONCONFLICT_UPDATE)
		layer_permission->updatedCols = bms_copy(layer_permission->insertedCols);
	write->rteperminfos = lappend(write->rteperminfos, layer_permission);
	target = rt_fetch(target_index, write->rtable);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  columns_of_an_upsert_not_told_to_the_statement_triggers)
    OLD='	if (rowbranch_commands_stated(writer) & 1 << CMD_UPDATE)
' NEW='	if (rowbranch_commands_stated(writer) == 1 << CMD_UPDATE)
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/triggers.c ;;
  generated_columns_of_a_row_put_back_left)
    OLD='		compute_every_generated_column(written, estate);
' NEW='		(void) 0;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  generated_columns_a_trigger_can_change_not_told_as_updated)
    OLD='may_change_any = table->trigdesc != NULL && table->trigdesc->trig_update_before_row;' NEW='may_change_any = false;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  generated_columns_told_as_updated_beside_any_row_trigger)
    OLD='Relation	table = table_open(rowbranch_table_of_the_layer(layer), NoLock);' NEW='Relation	table = table_open(RelationGetRelid(layer), NoLock);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  generated_columns_all_told_as_updated)
    OLD='		if (!bms_overlap(made_of, stated))
' NEW='		if (false)
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  claims_meet_by_the_key_alone)
    OLD='		writer->arbiterIndexes = every_index_that_holds(target->relid);' NEW='		(void) every_index_that_holds;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  merges_match_rows_the_branch_does_not_have)
    OLD='	put_own_rows_first(rt_fetch(target_index, merge->rtable), own_rows);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  merges_take_every_layer_as_without_source)
    OLD='			action->qual = make_and_qual(copyObject(own_rows), action->qual);
' NEW='			(void) own_rows;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  merges_delete_rows_of_the_layer)
    OLD='		if (action->commandType != CMD_DELETE)
			continue;
		action->commandType = CMD_UPDATE;
' NEW='		if (true)
			continue;
		action->commandType = CMD_UPDATE;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  merges_insert_without_the_conflict_clause)
    OLD='	if (has_action(merge, CMD_INSERT))
	{
		add_branch_key_checks' NEW='	if (false)
	{
		add_branch_key_checks' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  merges_open_indexes_as_they_go)
    OLD='		if (writer->resultRelInfo->ri_IndexRelationDescs == NULL)
			ExecOpenIndices(writer->resultRelInfo, true);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  merges_put_back_rows_without_their_generated_columns)
    OLD='		compute_every_generated_column(writer->resultRelInfo, estate);
		if (writer' NEW='		if (writer' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  merges_claim_no_row_the_source_joins)
    OLD='		claim = claim_of(write, table, reads_once, ' NEW='		claim = write->commandType == CMD_MERGE ? NULL : claim_of(write, table, reads_once, ' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  merges_claim_no_row_without_source)
    OLD='	if (claim_without_source != NULL)
' NEW='	if (false)
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  merges_claim_every_row_without_source)
    OLD='reaches_every_row ? NULL : (Node *) make_orclause(conditions)' NEW='NULL' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  merges_claim_rows_without_source_by_the_first_condition)
    OLD='reaches_every_row ? NULL : (Node *) make_orclause(conditions)' NEW='(Node *) linitial(conditions)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  merges_claim_for_actions_that_do_nothing)
    OLD=' != MERGE_WHEN_NOT_MATCHED_BY_SOURCE || action->commandType == CMD_NOTHING)' NEW=' != MERGE_WHEN_NOT_MATCHED_BY_SOURCE)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  merges_hold_no_inherited_value)
    OLD='	hold_unique_values(merge, layer_write, context);
' NEW='	(void) hold_unique_values;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  merges_hold_values_no_action_writes)
    OLD='		if (action->commandType == CMD_UPDATE && assigns_column_of(action->targetList, index_oid))
' NEW='		if (action->commandType == CMD_UPDATE)
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  merges_return_the_old_row_of_a_tombstone)
    OLD='	return_null_for(merge, VAR_RETURNING_OLD, true);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  merges_return_a_new_row_after_a_delete)
    OLD='	return_null_for(merge, VAR_RETURNING_NEW, true);
	merge->' NEW='	merge->' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  merges_call_a_delete_an_update)
    OLD='	merge->returningList = (List *) merge_action_mutator((Node *) merge->returningList, &named);
' NEW='	(void) merge_action_mutator;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  merges_call_a_delete_an_update_in_a_subquery)
    OLD='		subquery = query_tree_mutator((Query *) node, merge_action_mutator, context, 0);
' NEW='		subquery = (Query *) node;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  merges_name_the_action_ahead_of_hiding)
    OLD='	return_null_for(merge, VAR_RETURNING_OLD, true);
	return_null_for(merge, VAR_RETURNING_NEW, true);
	merge->returningList = (List *) merge_action_mutator((Node *) merge->returningList, &named);
' NEW='	merge->returningList = (List *) merge_action_mutator((Node *) merge->returningList, &named);
	return_null_for(merge, VAR_RETURNING_OLD, true);
	return_null_for(merge, VAR_RETURNING_NEW, true);
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  merges_check_every_row_as_updated)
    OLD='		else if (check->kind == WCO_RLS_UPDATE_CHECK)
' NEW='		else if (false)
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  merges_check_deleted_rows_as_updated)
    OLD='make_orclause(list_make3(make_notclause(action_is_an_update(DEFAULT_COLLATION_OID)),
															tombstone_flag_of(merge->resultRelation, 0, VAR_RETURNING_DEFAULT),
															check->qual))' NEW='make_orclause(list_make2(make_notclause(action_is_an_update(DEFAULT_COLLATION_OID)), check->qual))' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  merges_delete_under_the_update_policy)
    OLD='		if (deletes_alone && check->kind == WCO_RLS_MERGE_UPDATE_CHECK)
			continue;
' NEW='		if (false)
			continue;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  merges_delete_without_the_delete_policy)
    OLD='			check->kind = WCO_RLS_MERGE_UPDATE_CHECK;
' NEW='			continue;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  merges_move_keys)
    OLD=' ||
		merge_assigns_key(write, table);' NEW=';' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  merges_under_policies_that_differ)
    OLD='			return policies_do_not_tell_actions_apart(write);
' NEW='			return true;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  merges_told_to_no_statement_trigger)
    OLD='	mark_target(merge, psprintf("%s%d", MERGE_MARK, commands));
' NEW='	(void) commands;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  merges_told_as_one_command)
    OLD='atoi(target->eref->aliasname + strlen(MERGE_MARK))' NEW='1 << CMD_UPDATE' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  statement_triggers_behind_in_the_order_of_those_ahead)
    OLD='	if (commands & 1 << CMD_DELETE)
		ExecASDeleteTriggers(estate, written, MakeTransitionCaptureState(written->ri_TrigDesc, table_oid, CMD_DELETE));
	if (commands & 1 << CMD_UPDATE)
		ExecASUpdateTriggers(estate, written, MakeTransitionCaptureState(written->ri_TrigDesc, table_oid, CMD_UPDATE));
	if (commands & 1 << CMD_INSERT)
		ExecASInsertTriggers(estate, written, MakeTransitionCaptureState(written->ri_TrigDesc, table_oid, CMD_INSERT));
' NEW='	if (commands & 1 << CMD_INSERT)
		ExecASInsertTriggers(estate, written, MakeTransitionCaptureState(written->ri_TrigDesc, table_oid, CMD_INSERT));
	if (commands & 1 << CMD_UPDATE)
		ExecASUpdateTriggers(estate, written, MakeTransitionCaptureState(written->ri_TrigDesc, table_oid, CMD_UPDATE));
	if (commands & 1 << CMD_DELETE)
		ExecASDeleteTriggers(estate, written, MakeTransitionCaptureState(written->ri_TrigDesc, table_oid, CMD_DELETE));
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/triggers.c ;;
  triggers_run_inside_the_relay)
    OLD='is_inside_a_relay = rowbranch_set_relay_under_way(false);' NEW='is_inside_a_relay = rowbranch_set_relay_under_way(rowbranch_relay_is_under_way());' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/triggers.c ;;
  settings_of_a_trigger_lost)
    OLD='	if (branch_of_the_session != NULL && strcmp(branch_of_the_row, branch_of_the_session) == 0)
		return true;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  layer_triggers_made_once)
    in_function bring_in_step 'PERFORM rowbranch.follow_triggers(storage, may_add_a_key);' 'PERFORM rowbranch.follow_triggers(storage, may_add_a_key) WHERE ahead_of_a_branch OR storage <> ALL (out_of_step);' ;;
  layer_triggers_kept_without_a_use)
    OLD='            PERFORM rowbranch.drop_layer_trigger(storage.layer, t.made);
' NEW='            NULL;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  rows_of_every_command_in_one_transition_table)
    OLD='event->old_row == NULL ? CMD_INSERT : event->new_row == NULL ? CMD_DELETE : CMD_UPDATE;
	TransitionCaptureState' NEW='event->old_row == NULL ? CMD_INSERT : CMD_UPDATE;
	TransitionCaptureState' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/triggers.c ;;
  changed_row_compared_with_itself)
    OLD='rb_inherited.rb_in AND NOT (%10$s) AND' NEW='rb_inherited.rb_in AND' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  copies_of_a_dropped_column_left_until_later)
    OLD='        PERFORM rowbranch.drop_copy(storage.relid, s.to_drop)
           FROM rowbranch.copies_out_of_step(storage.relid, storage.history, storage.layer, storage.layer_history) AS s WHERE s.to_drop IS NOT NULL;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  exclusions_across_branches)
    OLD='	copy->indexParams = lcons(layer, copy->indexParams);
	copy->excludeOpNames = lcons(list_make2(makeString("pg_catalog"), makeString(by_ranges ? "&&" : "=")), copy->excludeOpNames);
' NEW='	(void) layer;
	(void) by_ranges;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  exclusions_not_held_among_a_branch_s_rows)
    OLD='	if (excludes_by != NULL)
	{' NEW='	if (false)
	{' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  hash_exclusions_without_a_copy)
    OLD='		method = "btree";
	else if' NEW='		method = NULL;
	else if' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  spgist_exclusions_without_a_copy)
    OLD='	else if (every_operator_is_of(operators, classes, GIST_AM_OID, InvalidStrategy))
' NEW='	else if (false)
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  copies_of_exclusions_dropped_as_indexes)
    OLD='	if (OidIsValid(constraint_oid))
		ObjectAddressSet' NEW='	if (false)
		ObjectAddressSet' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  exclusions_raised_with_the_names_of_the_layer)
    OLD='		raise_exclusion_of_the_table(raised, holder->eref->colnames, holder->relid);
' NEW='		(void) raise_exclusion_of_the_table;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  detail_of_an_exclusion_with_the_layer)
    OLD='			detail = without_the_layer_of_a_key(without_the_layer_of_a_key(detail, layer_names[form], " conflicts with existing key ", columns), layer_names[form], "Key ", columns);
' NEW='			(void) without_the_layer_of_a_key;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  expression_of_the_copy_named_in_an_exclusion)
    OLD='columns, strstr(without_leading_values(names, ")=(", 1), ")=("));' NEW='"", without_leading_values(names, ")=(", 1));' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  quoted_layer_left_in_the_detail_of_an_exclusion)
    OLD='form < lengthof(layer_names)' NEW='form < 2' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  quoted_layer_left_in_the_detail_of_a_unique_value)
    OLD=' || strstr(detail, "(\"rb_layer\", ") != NULL' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  inherited_rows_not_asked_for_exclusions)
    in_function free_values_sql "' FROM (%15\$s OFFSET 0) AS rb_met" "' FROM (SELECT * FROM (%15\$s) AS rb_read WHERE false) AS rb_met" ;;
  branches_not_asked_for_exclusions)
    OLD='            IF twice IS NOT NULL THEN
                RAISE EXCEPTION '\''could not create exclusion' NEW='            IF false THEN
                RAISE EXCEPTION '\''could not create exclusion' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  excluded_values_shown_to_everyone)
    OLD='detail := CASE WHEN held.shows_the_key
' NEW='detail := CASE WHEN true
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  copies_named_without_the_operators_that_exclude)
    OLD=', i.indpred::text, held.operators)' NEW=', i.indpred::text)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  value_of_a_hidden_row_in_an_exclusion_error)
    OLD='			detail = _("Key conflicts with existing key.");' NEW='			detail = detail;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  value_of_a_hidden_row_in_a_unique_error)
    OLD='		if (check_enable_rls(table_oid, InvalidOid, true) == RLS_ENABLED)
			detail = NULL;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  rows_of_an_insert_under_one_command)
    OLD='stated == NULL || stated->action == ONCONFLICT_NOTHING ? ROWS_THAT_MEET : " "' NEW='stated != NULL && stated->action == ONCONFLICT_NOTHING ? ROWS_THAT_MEET : " "' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  rows_meet_only_beside_a_claim)
    OLD='	prepare_to_write(query_desc->planstate, estate, is_path_of_another);
' NEW='	if (claims == NIL && puts == NIL)
		return;
	prepare_to_write(query_desc->planstate, estate, is_path_of_another);
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  rows_a_merge_adds_under_one_command)
    OLD='		outerPlanState(writer)->ExecProcNode = each_added_row_under_its_own_command;
' NEW='		(void) each_added_row_under_its_own_command;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  rows_a_merge_matches_under_the_command_of_an_added_one)
    OLD='	estate->es_output_cid = estate->es_snapshot->curcid;
	if (is_not_matched)' NEW='	if (is_not_matched)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  deleted_row_asked_the_update_policies)
    sed -i '/^fold_stated_conflict(/,/^}/s/^\t\tif (check->kind == WCO_RLS_CONFLICT_CHECK)$/\t\tif (false)/' src/routing.c
    grep -c '^		if (false)$' src/routing.c ;;
  row_met_asked_no_policy)
    sed -i 's/make_orclause(list_make2(tombstone_flag_of(target_index, 0, VAR_RETURNING_DEFAULT), check->qual))/makeBoolConst(true, false)/' src/routing.c
    grep -c 'check->qual = (Node \*) makeBoolConst(true, false);' src/routing.c ;;
  key_of_a_refused_merge_not_shown)
    in_function rows_told 'CASE WHEN may_be_shown THEN' 'CASE WHEN false THEN' ;;
  checks_left_to_the_commit_lost_with_their_trigger)
    OLD='            PERFORM rowbranch.change_layer_trigger(storage.layer, t.made, t.named, t.is_deferred, convert_to(t.followed || '"'"' '"'"' || t.key_asked, '"'"'UTF8'"'"') || '"'"'\x00'"'"');
' NEW='            PERFORM rowbranch.drop_layer_trigger(storage.layer, t.made);
            PERFORM rowbranch.add_layer_trigger(storage.layer, rowbranch.layer_trigger_sql(storage.layer, t.relay, t.followed, t.held_by, t.named, t.is_deferred, t.key_asked), t.held_by);
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  checks_left_to_the_commit_lost_as_a_key_stops_waiting)
    OLD='            IF t.held_by <> 0 AND' NEW='            IF false AND' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  triggers_not_dropped_beside_checks_left_to_the_commit)
    OLD='            IF t.held_by <> 0 AND' NEW='            IF' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  deferral_of_a_key_not_followed)
    OLD='		CatalogTupleUpdate(triggers, &changed->t_self, changed);
' NEW='		if (column_count == 1)
			CatalogTupleUpdate(triggers, &changed->t_self, changed);
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  deferral_of_a_key_not_told_to_the_session)
    OLD='	CacheInvalidateRelcacheByRelid(layer_oid);
	CommandCounterIncrement();
' NEW='	CommandCounterIncrement();
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  pins_begin_anew_with_the_extension)
    OLD='number_after_the_last_of(write_seq, newest_pin_seq(pins), SEQS_BETWEEN_PINS)' NEW='number_after_the_last_of(write_seq, 0, SEQS_BETWEEN_PINS)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/pins.c ;;
  newest_pin_not_kept_by_a_new_extension)
    OLD='FROM rowbranch.pin_state() WHERE newest_pin_seq > 0;' NEW='FROM rowbranch.pin_state() WHERE false;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  write_planned_before_the_permission_is_asked)
    OLD='(index == query->resultRelation || get_parse_rowmark(query, index) != NULL)' NEW='get_parse_rowmark(query, index) != NULL' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  lock_planned_before_the_permission_is_asked)
    OLD='(index == query->resultRelation || get_parse_rowmark(query, index) != NULL)' NEW='index == query->resultRelation' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  write_in_a_part_planned_before_the_permission_is_asked)
    OLD='		return query_tree_walker(query, refuse_unpermitted_write_walker, context, 0);' NEW='		return false;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  statistics_of_a_closed_table_read)
    OLD=' && pg_class_aclcheck(read->relid, GetUserId(), ACL_SELECT) == ACLCHECK_OK;' NEW=';' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  other_tables_not_asked_after_an_enable)
    OLD='		change(table_oid);
		bring_in_step(false, true);' NEW='		change(table_oid);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/columns.c ;;
  held_copy_named_by_its_settings)
    OLD='CASE WHEN NOT (held.on_a_branch AND relation_beside.oid = layer) THEN c.reloptions END' NEW='c.reloptions' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  values_compared_at_a_cost_that_compiles_the_plan)
    OLD='COST 1000 SUPPORT' NEW='COST 1000000 SUPPORT' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  table_dropped_with_the_extension)
    OLD='DEPENDENCY_INTERNAL : DEPENDENCY_AUTO' NEW='DEPENDENCY_INTERNAL : DEPENDENCY_INTERNAL' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  storage_dropped_on_its_own)
    OLD='dropped.object_type = '"'"'trigger'"'"'' NEW='dropped.object_type = '"'"'view'"'"'' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  layer_dropped_behind_the_gate)
    OLD='[history_name, layer_name, layer_history_name]) AS beside_name));' NEW='[history_name, layer_history_name]) AS beside_name));' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  history_of_the_layer_dropped_behind_the_gate)
    OLD='[history_name, layer_name, layer_history_name]) AS beside_name));' NEW='[history_name, layer_name]) AS beside_name));' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  storage_moved_on_its_own)
    OLD='recording.tgrelid NOT IN (SELECT unnest(ARRAY[e.relid, e.layer]) FROM enabled e)' NEW='false' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  branch_refused_where_the_extension_never_was)
    OLD='!creating_extension && *storage_the_branch_is_of != storage_namespace)' NEW='!creating_extension && (*storage_the_branch_is_of != storage_namespace || !OidIsValid(storage_namespace)))' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  table_of_another_extension_kept_as_its_own)
    OLD='getExtensionOfObject(RelationRelationId, table.objectId) == get_extension_oid("pg_rowbranch", false)' NEW='OidIsValid(getExtensionOfObject(RelationRelationId, table.objectId))' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  trigger_known_by_the_look_of_its_name)
    OLD='dropped.address_names[3] = '\''rowbranch_history_'\'' || dropped.objid' NEW='dropped.address_names[3] ~ '\''^rowbranch_history_[0-9]+$'\''' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  restored_storage_given_to_another_owner)
    OLD='    PERFORM rowbranch.give_to_the_owner_of(e.relid, beside.relid)
       FROM unnest(tables) e
      CROSS JOIN LATERAL unnest(ARRAY[e.history, e.layer, e.layer_history]) AS beside(relid)
      WHERE rowbranch.has_another_owner(beside.relid, e.relid)' NEW='    PERFORM rowbranch.give_to_the_owner_of(enabled_table.oid, beside.oid)
       FROM pg_class beside
       JOIN pg_class enabled_table ON enabled_table.oid = substring(beside.relname from '\''[0-9]+$'\'')::oid
      WHERE beside.relnamespace = '\''rowbranch_storage'\''::regnamespace AND beside.relkind = '\''r'\'' AND beside.relowner <> enabled_table.relowner' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  write_of_a_branch_that_went_with_the_extension)
    OLD='is_on_branch() && table_oid >= FirstNormalObjectId' NEW='false && table_oid >= FirstNormalObjectId' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  subquery_of_an_upsert_run_for_a_deleted_key)
    OLD='(Node *) make_notclause((Expr *) tombstone_flag_of(target_index, 1, VAR_RETURNING_DEFAULT)));
	expandRTE(source' NEW='NULL);
	expandRTE(source' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  database_entry_taken_by_a_new_extension)
    OLD='slot_of_this_database(false)' NEW='slot_of_this_database(true)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/pins.c ;;
  inherited_key_not_shown_in_the_error)
    OLD='format('"'"'concat(rb_row.%I)'"'"'' NEW='format('"'"'NULL::text'"'"'' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  own_key_not_shown_in_the_error)
    OLD='format('"'"'concat(excluded.%I)'"'"'' NEW='format('"'"'NULL::text'"'"'' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  restored_storage_taken_for_an_enabled_table)
    OLD='bound.deptype = '"'"'a'"'"');' NEW='bound.deptype = '"'"'a'"'"') IS NOT NULL;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  restored_storage_read_on_a_branch)
    OLD='return hash_search(bound, &beside_oid, HASH_FIND, NULL) != NULL;' NEW='return true;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  restored_storage_in_the_way_of_enable)
    OLD=''"'"'DROP TABLE %s'"'"', left_by_a_dump' NEW=''"'"'SELECT 1'"'"', left_by_a_dump' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  restored_view_in_the_way_of_a_branch)
    OLD='CREATE OR REPLACE VIEW' NEW='CREATE VIEW' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/columns.c ;;
  a_unique_value_planned_as_a_third_of_the_table)
    OLD='IsA(request, SupportRequestSelectivity)' NEW='false' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/keys.c ;;
  key_shown_by_its_cast)
    OLD='format('"'"'concat(excluded.%I)'"'"'' NEW='format('"'"'excluded.%I::text'"'"'' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  inherited_key_shown_by_its_cast)
    OLD='format('"'"'concat(rb_row.%I)'"'"'' NEW='format('"'"'rb_row.%I::text'"'"'' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  unique_value_shown_by_its_cast)
    OLD='CASE WHEN num_nulls(%1$s) = 0 THEN concat(%1$s) END' NEW='(%1$s)::text' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  null_not_named_in_a_taken_value)
    OLD='CASE WHEN num_nulls(%1$s) = 0 THEN concat(%1$s) END' NEW='concat(%1$s)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  excluded_value_shown_by_its_cast)
    in_function free_values_sql 'concat(rb_new.rb_v%1$s)' 'rb_new.rb_v%1$s::text' ;;
  subquery_of_an_upsert_run_for_every_row)
    OLD='if (contain_vars_of_level(read->subselect, 1))' NEW='if (true)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  extension_not_noted_when_the_branch_is_set)
    OLD='		setting->storage = storage_last_seen;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  source_read_again_after_a_wait)
    OLD='	if (is_on_branch())
		rowbranch_hold_sources_through_a_wait(plan, asks_again);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  source_of_a_write_in_with_read_again)
    OLD='	hold_sources_of_each(plan->subplans, plan, asks_again, NULL);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/recheck.c ;;
  source_of_a_locking_subquery_read_again)
    OLD='if (IsA(plan, SubqueryScan))' NEW='if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/recheck.c ;;
  source_without_a_match_read_again)
    OLD='	if (is_null)
		return NULL;
' NEW='	if (is_null)
		return ExecProcNode(outerPlanState(state));
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/recheck.c ;;
  first_row_of_a_source_taken_after_a_wait)
    OLD=' && !is_the_row_joined_before_the_wait(source_state, row, joined_row)' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/recheck.c ;;
  source_not_read_from_its_start)
    OLD='	if (source_rows->chgParam == NULL)
		ExecReScan(source_rows);
' NEW='	(void) source_rows;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/recheck.c ;;
  value_held_twice_not_shown)
    OLD="num_nulls(rb_v%1\$s) = 0 THEN" NEW="false THEN" perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  null_shown_as_nothing_in_a_value_held_twice)
    OLD="CASE WHEN num_nulls(rb_v%1\$s) = 0 THEN concat(rb_v%1\$s) END" NEW="concat(rb_v%1\$s)" perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  column_left_out_of_an_upsert_not_asked_of_its_domain)
    OLD='(Expr *) coerce_null_to_domain(attribute->atttypid, attribute->atttypmod, attribute->attcollation,
										  attribute->attlen, attribute->attbyval);' NEW='(Expr *) makeNullConst(attribute->atttypid, attribute->atttypmod, attribute->attcollation);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  branch_dropped_without_a_right_on_the_schema)
    OLD='IF NOT has_schema_privilege(caller,' NEW='IF false AND NOT has_schema_privilege(caller,' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  copied_row_taken_for_a_written_one)
    OLD='bms_is_member((int) HeapTupleHeaderGetCmin(layer_row->t_data), commands_that_copied.numbers)' NEW='false' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  row_copied_by_an_earlier_statement_taken_for_a_written_one)
    OLD='	if (commands_that_copied.transaction != MyProc->vxid.lxid)
	{
		bms_free' NEW='	if (true)
	{
		bms_free' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  copies_of_an_earlier_transaction_counted)
    OLD='commands_that_copied.transaction == MyProc->vxid.lxid &&' NEW='true &&' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  restricted_delete_refused_as_no_action)
    OLD=' && trigger->tgfoid != F_RI_FKEY_RESTRICT_DEL' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  restricted_update_refused_as_no_action)
    OLD=' && trigger->tgfoid != F_RI_FKEY_RESTRICT_UPD' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  extension_made_again_taken_for_the_one_of_the_branch)
    OLD='!creating_extension && *storage_the_branch_is_of != storage_namespace)' NEW='!creating_extension && OidIsValid(*storage_the_branch_is_of) && !OidIsValid(storage_namespace))' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  extension_made_after_the_branch_was_set_not_noted)
    OLD='	if (!OidIsValid(*storage_the_branch_is_of))
		*storage_the_branch_is_of = storage_last_seen;
' NEW='	if (!OidIsValid(*storage_the_branch_is_of) && !OidIsValid(storage_namespace))
		return false;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  source_of_a_user_held)
    OLD=' &&
				rt_fetch(mark->rti, statement->rtable)->relkind == RELKIND_RELATION)' NEW=')' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/recheck.c ;;
  source_node_not_registered)
    OLD='	RegisterCustomScanMethods(&source_plan_methods);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/recheck.c ;;
  source_node_shown_as_not_disabled)
    OLD='	plan->disabled_nodes = rows->disabled_nodes;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/recheck.c ;;
  changed_row_not_given_to_the_next_joined_row)
    OLD='		else if (TupIsNull(row))
			copy_row(row, changed_row);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/recheck.c ;;
  changed_row_of_an_earlier_wait_given_again)
    OLD='bms_is_member(recheck->epqParam, state->ss.ps.chgParam)' NEW='false' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/recheck.c ;;
  restricted_key_written_again_refused)
    OLD='trigger->tgfoid != F_RI_FKEY_RESTRICT_UPD || gives_up_the_key(event, trigger)' NEW='true' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  restricted_key_taken_by_another_row_let_go)
    OLD='F_RI_FKEY_RESTRICT_UPD || gives_up_the_key(event, trigger)' NEW='F_RI_FKEY_RESTRICT_UPD || !rowbranch_is_key_still_there(event->table, event->old_row, trigger->tgconstraint)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  restricted_generated_value_not_computed)
    OLD='if (columns->constr != NULL && columns->constr->has_generated_stored)
	{' NEW='if (false)
	{' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  restricted_key_not_moved_beside_an_enabled_child)
    OLD=' && trigger->tgfoid != F_RI_FKEY_RESTRICT_UPD && rowbranch_is_enabled_table(' NEW=' && rowbranch_is_enabled_table(' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  child_merged_to_another_parent)
    in_function take_from_branch 'parents_of.children_of[nth]' 'NULL' ;;
  child_left_to_another_parent)
    in_function take_from_branch 'parents_of.giving_way_of[nth]' 'NULL' ;;
  parents_giving_way_held_under_no_action_on_delete_alone)
    in_function parents_before_merging "'a' IN (held.confupdtype, held.confdeltype)" "held.confdeltype = 'a'" ;;
  parents_giving_way_locked_in_any_order)
    in_function parents_before_merging '(%s ORDER BY %s FOR UPDATE OF pk)' '(%s FOR UPDATE OF pk)' ;;
  child_added_beside_a_merge_left_to_another_parent)
    in_function parents_before_merging ' FOR UPDATE OF pk' '' ;;
  every_parent_locked_by_a_merge_into_a_branch)
    in_function parents_before_merging 'changed_parents, held.confrelid::regclass::text)' "changed_parents, format('(SELECT * FROM %s)', held.confrelid::regclass))" ;;
  parents_that_kept_their_value_looked_up)
    in_function parents_giving_way_sql 'WHERE NOT x.rb_gone AND (' 'WHERE NOT x.rb_gone AND (true OR ' ;;
  child_of_a_deleted_parent_taken_by_the_kept_one)
    in_function take_from_source ", or_where => 'x.rb_parent IS NOT DISTINCT FROM NULL'" '' ;;
  parents_compared_with_every_other_one)
    in_function parents_giving_way_sql 'rowbranch.same_key((x.rb_now)' 'rowbranch.same_value((x.rb_now)' ;;
  child_taken_along_to_another_parent)
    in_function take_from_source 'IF held.conrelid = ANY (changed_by_the_taker) AND held.confrelid = ANY (changed_by_the_source) THEN' 'IF false THEN' ;;
  child_taken_to_another_parent)
    in_function take_from_source 'IF held.confrelid = ANY (changed_by_the_taker) AND held.conrelid = ANY (changed_by_the_source) THEN' 'IF false THEN' ;;
  child_both_sides_read_refused)
    in_function children_and_parents_sql 'WHERE NOT EXISTS (' 'WHERE NOT EXISTS (SELECT 1 WHERE false) OR NOT EXISTS (' ;;
  child_both_sides_read_refused_when_taking)
    in_function take_from_source 'WHERE NOT x.rb_gone AND %s' 'WHERE NOT x.rb_gone AND (true OR %s)' ;;
  child_that_was_pointed_elsewhere_refused)
    in_function refuse_children_of_another_parent ' AND NOT %s OFFSET 0' ' AND (true OR %s) OFFSET 0' ;;
  children_of_another_parent_refused_to_a_replica)
    in_function parents_before_merging 'IF current_setting('"'"'session_replication_role'"'"') = '"'"'replica'"'"' THEN' 'IF false THEN' ;;
  key_not_enforced_asked_for_another_parent)
    in_function keys_a_parent_can_hand_over 'c.conenforced AND ' '' ;;
  branch_of_the_configuration_file_not_noted)
    OLD='	if (!OidIsValid(*storage_the_branch_is_of))
		*storage_the_branch_is_of = storage_last_seen;' NEW='	if (!OidIsValid(*storage_the_branch_is_of))
		*storage_the_branch_is_of = storage_namespace;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  branch_of_a_reload_taken_for_one_of_the_dropped_extension)
    OLD='	setting->storage = InvalidOid;
' NEW='	setting->storage = storage_last_seen;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  extension_not_made_by_a_session_on_a_branch)
    OLD=' && !creating_extension' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  unproven_key_not_asked_when_taking)
    OLD='WHERE c.contype = '\''f'\'' AND c.conenforced AND NOT c.conperiod
                   AND (c.conrelid = ANY (changed_by_the_taker)' NEW='WHERE c.contype = '\''f'\'' AND c.conenforced AND c.convalidated AND NOT c.conperiod
                   AND (c.conrelid = ANY (changed_by_the_taker)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  row_broken_before_the_taking_refused)
    OLD='IF NOT held.convalidated THEN' NEW='IF false THEN' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  dropped_column_filled_with_an_integer)
    OLD='WHERE width = attlen AND alignment = attalign::text' NEW='WHERE false' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  dropped_column_filled_with_a_null)
    OLD='SELECT coalesce((SELECT filler FROM' NEW='SELECT coalesce((SELECT '\''NULL::integer'\'' FROM' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  branch_not_reset_to_the_new_extension)
    OLD='setting->kind == VAR_RESET || ' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  branch_not_discarded_to_the_new_extension)
    OLD='->target == DISCARD_ALL' NEW='->target == DISCARD_PLANS' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  union_of_a_merge_read_again)
    OLD='		if (tells_rows_without_a_match(query))
			keep_unions_of_the_user_apart(query);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  union_in_a_with_of_a_merge_read_again)
    OLD='if (!given->cterecursive)' NEW='if (false && !given->cterecursive)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  merge_beside_its_source_in_a_with_missed)
    OLD='if (tells_rows_without_a_match(castNode(Query, given->ctequery)))' NEW='if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  condition_kept_out_of_a_union_of_a_merge)
    OLD='	if (rows->setOperations != NULL)
		return branch_read_walker((Node *) rows, NULL);
' NEW='	if (rows->setOperations != NULL && branch_read_walker((Node *) rows, NULL))
		rows->limitOffset = (Node *) makeConst(INT8OID, -1, InvalidOid, sizeof(int64), Int64GetDatum(0), false, FLOAT8PASSBYVAL);
	if (rows->setOperations != NULL)
		return rows->limitOffset != NULL;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  rows_given_follow_their_old_parent)
    OLD='!is_action(function_oid) || !act_past_the_rows_given(fired)' NEW='true' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  rows_given_on_main_follow_their_old_parent)
    OLD='		written->ri_TrigFunctions[nth].fn_addr = call_as_of_a_merge;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  no_child_follows_a_key_handed_over)
    OLD='is_done = run_action(&key, fired) == 0 || !only_asks(&key)' NEW='is_done = true' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  restricted_children_left_without_a_parent)
    OLD=' || !only_asks(&key);' NEW=' || true;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  restricted_key_handed_over_refused)
    OLD='run_action(&key, fired) == 0 || ' NEW='(run_action(&key, fired), false) || ' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  one_row_given_keeps_every_child)
    OLD='"%srowbranch.same_key(g.%s, x.%s)"' NEW='"%strue OR rowbranch.same_key(g.%s, x.%s)"' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  rows_given_with_another_value_kept)
    OLD='		appendStringInfoString(&text, " AND ");
		append_key_condition(&text, key, "g");
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  actions_of_a_merge_run_as_the_owner_of_the_extension)
    OLD='	SetUserIdAndSecContext(rowbranch_owner_of_the_extension_schema(), security_context);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  actions_of_a_merge_run_as_the_caller)
    OLD='SetUserIdAndSecContext(rowbranch_owner_of_relation(key->form->conrelid), caller_context | SECURITY_LOCAL_USERID_CHANGE | SECURITY_NOFORCE_RLS);' NEW='SetUserIdAndSecContext(caller, caller_context | SECURITY_LOCAL_USERID_CHANGE | SECURITY_NOFORCE_RLS);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  rows_given_by_main_looked_for_on_a_branch)
    OLD='makeString("rows_of_sql")), 2' NEW='makeString("branch_sql")), 2' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  rows_given_told_by_the_layer_alone)
    OLD='rows_the_giver_reads(RelationGetRelid(table))' NEW='psprintf("SELECT l.* FROM rowbranch_storage.layer_%u l JOIN rowbranch.branch_list b ON b.layer = l.rb_layer WHERE NOT l.rb_dead AND b.name = '\''%s'\''", RelationGetRelid(table), rowbranch_rows_given->branch)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  rows_given_read_as_the_branch_that_takes)
    OLD='is_marked(reference, GIVER_ARM_MARK) || list_member_ptr(' NEW='list_member_ptr(' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  table_in_the_rows_given_refused)
    OLD='is_marked(reference, PERMISSION_HOLDER_MARK) || is_marked(reference, GIVER_ARM_MARK)' NEW='is_marked(reference, PERMISSION_HOLDER_MARK)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  action_undone_by_a_rule_not_told)
    OLD='InvalidSnapshot, false, false, 0) != expected' NEW='InvalidSnapshot, false, false, 0) < 0' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  children_of_a_change_decided_against_moved)
    OLD='if (!is_key_there && !rowbranch_rows_given->leaves_some_out && ' NEW='if (!is_key_there && ' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  children_of_a_change_decided_against_left_alone)
    OLD='if (is_done && !is_key_there && (' NEW='if (false && (' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  library_not_loaded_at_start_not_told)
    OLD='	if (shared_state == NULL)' NEW='	if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/pins.c ;;
  null_key_deleted_on_a_branch_asked)
    OLD='is_asked = RI_FKey_pk_upd_check_required(followed->trigger, table, old_row, new_row);' NEW='is_asked = true;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/triggers.c ;;
  keys_of_a_take_checked_over_whole_tables)
    OLD='        has_index_beside := NOT EXISTS (' NEW='        has_index_beside := false AND NOT EXISTS (' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  keys_of_whole_tables_looked_up_one_by_one)
    OLD="    PERFORM set_config('enable_nestloop', looks_up_each_key::text, true);
" NEW="" perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  read_moved_on_by_a_lock_alone)
    OLD='	return !reads_for_a_statement || is_altered' NEW='	return true || is_altered' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  altered_table_waited_for_read_as_before)
    OLD='	return !reads_for_a_statement || is_altered' NEW='	return !reads_for_a_statement && is_altered' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  policies_asked_ahead_of_the_wait_of_a_resolve)
    perl -0pi -e '$places += s/(    IF NOT rowbranch\.hold\(tbl, keep = .theirs.\) THEN\n.*?    END IF;\n)(.*?    kept := rowbranch\.keep_rows\(.*?past_policies => true\);\n)/$2$1/s; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  ddl_waited_for_not_noticed)
    OLD='	is_changed = wait_for_the_lock(relation_oid, mode);' NEW='	is_changed = (wait_for_the_lock(relation_oid, mode), false);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  ddl_on_a_layer_waited_for_not_noticed)
    OLD='	if (is_changed)
		snapshot_is_outdated = true;
	if (relation == NULL)
' NEW='	if (false)
		snapshot_is_outdated = true;
	if (relation == NULL)
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  rows_written_beside_the_ddl_not_looked_at)
    OLD='is_changed && !IsolationUsesXactSnapshot() ? GetLatestSnapshot() : GetActiveSnapshot()' NEW='GetActiveSnapshot()' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  layer_kept_locked_while_a_table_is_waited_for)
    OLD='	relation_close(relation, AccessShareLock);
	return is_found;' NEW='	relation_close(relation, NoLock);
	return is_found;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  dropped_layer_looked_into)
    OLD='	Relation	relation = try_relation_open(relation_oid, NoLock);
	Oid			index_by_layer' NEW='	Relation	relation = relation_open(relation_oid, NoLock);
	Oid			index_by_layer' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  rows_of_every_layer_looked_at)
    OLD='in_the_layer != NULL ? 1 : 0, in_the_layer' NEW='0, in_the_layer' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  every_death_taken_for_a_later_one)
    OLD='is_found = died_after == NULL || is_after_the_pin(row, RelationGetDescr(relation), died_seq, died_xid, died_after);' NEW='is_found = true;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  death_ahead_of_the_pin_by_its_transaction_counted)
    OLD='	return !FullTransactionIdEquals(DatumGetFullTransactionId(xid), pin->xid) &&
		!Datum' NEW='	return !Datum' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  death_unfinished_at_the_pin_not_counted)
    OLD='	return !FullTransactionIdEquals(DatumGetFullTransactionId(xid), pin->xid) &&
' NEW='	return false &&
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  death_after_the_pin_told_by_the_snapshot_alone)
    OLD='columns, &is_null)) > pin->seq)' NEW='columns, &is_null)) > pin->seq && false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  tables_changed_by_the_source_not_held_first)
    OLD='           OR (by_the_source_too AND rowbranch.is_changed_under' NEW='           OR (false AND rowbranch.is_changed_under' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  table_dropped_beside_a_merge_from_the_source_kept)
    in_function take_from_source '        CONTINUE WHEN NOT rowbranch.hold(storage.relid, false);
' '        PERFORM rowbranch.hold(storage.relid, false);
' ;;
  table_renamed_beside_a_merge_from_the_source_not_held)
    in_function take_from_source '        CONTINUE WHEN NOT rowbranch.hold(storage.relid, false);
' '' ;;
  missing_pin_taken_for_no_change)
    OLD='pinned.snapshot), true) END);' NEW='pinned.snapshot), false) END);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  columns_changed_under_a_read_not_noticed)
    OLD='rowbranch_is_enabled_table(relation_oid) && !shows_the_columns(GetActiveSnapshot(), relation)' NEW='false' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  read_beside_ddl_not_run_again)
    OLD='			if (!snapshot_is_outdated)
				break;' NEW='			break;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  columns_changed_above_read_committed_not_told)
    OLD='			if (IsolationUsesXactSnapshot())
				ereport(ERROR,
						(errcode(ERRCODE_T_R' NEW='			if (IsolationUsesXactSnapshot())
				PG_RETURN_BOOL(true);
			if (false)
				ereport(ERROR,
						(errcode(ERRCODE_T_R' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  merge_above_read_committed)
    OLD='if (merges(body_name_of(fcinfo)) && IsolationUsesXactSnapshot())' NEW='if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  key_check_written_ahead_of_the_lock)
    OLD='	LockRelationOid(reference->table_oid, RowShareLock);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/held.c ;;
  plans_of_a_dropped_table_forgotten)
    OLD='	if (SearchSysCacheExists1(RELOID, ObjectIdGetDatum(PG_GETARG_OID(0))))
' NEW='	if (true)
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  table_opened_to_compare_its_generated_column)
    OLD='	expression_of_table = stored_expression(table_oid, table_attnum);' NEW='	expression_of_table = (LockRelationOid(table_oid, AccessShareLock), stored_expression(table_oid, table_attnum));' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  table_opened_to_compare_its_check)
    OLD='	PG_RETURN_BOOL(expression == NULL || copy == NULL || equal(' NEW='	PG_RETURN_BOOL(expression == NULL || copy == NULL || (LockRelationOid(table_oid, AccessShareLock), false) || equal(' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  branches_held_behind_the_storage)
    in_function bring_in_step 'NOT ahead_of_a_branch AND EXISTS (SELECT 1 FROM unnest(out_of_step) e WHERE rowbranch.is_asked_of_the_branches(e, may_add_a_key))' 'false' ;;
  branches_held_for_a_new_column)
    in_function bring_in_step ' WHERE rowbranch.is_asked_of_the_branches(e, may_add_a_key)' '' ;;
  dropped_check_compared)
    OLD='	if (!HeapTupleIsValid(constraint))
		return NULL;' NEW='	if (!HeapTupleIsValid(constraint))
		elog(ERROR, "cache lookup failed for constraint %u", constraint_oid);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  truncate_of_a_renamed_table)
    OLD='		if (rowbranch_is_enabled_table(named))
			named = RangeVarGetRelid' NEW='		if (false)
			named = RangeVarGetRelid' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  tables_of_a_deferred_key_not_held)
    in_function refuse_keys_left_to_the_commit '        PERFORM rowbranch.hold(joined, false) FROM unnest(ARRAY[held.conrelid, held.confrelid]) AS joined;
' '' ;;
  source_locked_ahead_of_the_step)
    OLD='    PERFORM rowbranch.keep_in_step_ahead_of_a_branch();
    IF create_branch_body.source <> '"'"'main'"'"' THEN
' NEW='    UPDATE rowbranch.branch_list b SET name = b.name WHERE b.name = create_branch_body.source;
    PERFORM rowbranch.keep_in_step_ahead_of_a_branch();
    IF create_branch_body.source <> '"'"'main'"'"' THEN
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  drop_locks_the_branch_ahead_of_the_tables)
    in_function drop_branch_body '        CONTINUE WHEN rowbranch.has_rows_of(storage.layer, dropped.layer) IS NOT TRUE;
' '        CONTINUE WHEN true;
' ;;
  merge_locks_the_branch_ahead_of_the_tables)
    OLD='    PERFORM rowbranch.hold_changed_tables(merge_body.branch, false, true);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  merge_from_locks_the_branch_ahead_of_the_tables)
    OLD='        PERFORM rowbranch.hold_changed_tables(giver, false, true);
' NEW='        NULL;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  merge_from_locks_the_branch_ahead_of_the_step)
    OLD='        PERFORM rowbranch.keep_in_step_ahead_of_a_branch();
        PERFORM rowbranch.hold_changed_tables(taker, true, false);
' NEW='        PERFORM rowbranch.lock_branches_of_one_branch_of_main(taker);
        PERFORM rowbranch.keep_in_step_ahead_of_a_branch();
        PERFORM rowbranch.hold_changed_tables(taker, true, false);
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  tables_below_the_changed_ones_not_held_first)
    in_function hold_changed_tables 'PERFORM rowbranch.hold_tables_below(changed_tables);' '' ;;
  conflicts_read_without_holding_the_tables_below)
    in_function rows_in_conflict 'PERFORM rowbranch.hold_tables_below(tables);' '' ;;
  conflicts_listed_with_the_columns_of_before_the_wait)
    in_function rows_in_conflict "PERFORM rowbranch.hold_tables_below(tables);
    IF call <> 'resolve' AND rowbranch.snapshot_is_outdated() THEN
        RETURN;
    END IF;" 'PERFORM rowbranch.hold_tables_below(tables);' ;;
  tables_above_a_row_decided_not_held_first)
    in_function decide_between 'PERFORM rowbranch.hold(above, false) FROM rowbranch.tables_above(tbl) AS above WHERE above <> tbl;' '' ;;
  merge_from_the_source_holds_no_table_first)
    OLD='        PERFORM rowbranch.hold_changed_tables(taker, true, false);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  diff_written_from_an_old_snapshot)
    OLD='caller, '"'"'diff'"'"') LOOP
        EXIT WHEN rowbranch.snapshot_is_outdated();
' NEW='caller, '"'"'diff'"'"') LOOP
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  conflicts_written_from_an_old_snapshot)
    in_function rows_in_conflict 'LOOP
        IF call <> '"'"'resolve'"'"' AND' 'LOOP
        IF call NOT IN ('"'"'resolve'"'"', '"'"'conflicts'"'"') AND' ;;
  conflicts_from_written_from_an_old_snapshot)
    in_function rows_in_conflict 'LOOP
        IF call <> '"'"'resolve'"'"' AND' 'LOOP
        IF call NOT IN ('"'"'resolve'"'"', '"'"'conflicts_from'"'"') AND' ;;
  history_written_from_an_old_snapshot)
    OLD='    IF rowbranch.snapshot_is_outdated() THEN
        RETURN;
    END IF;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  history_written_ahead_of_the_lock)
    OLD='    IF NOT rowbranch.hold(tbl, false) THEN
' NEW='    IF false THEN
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  resolve_written_ahead_of_the_lock)
    OLD='    IF NOT rowbranch.hold(tbl, keep = '"'"'theirs'"'"') THEN
' NEW='    IF false THEN
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  table_renamed_beside_a_merge_not_held)
    OLD='        CONTINUE WHEN NOT rowbranch.hold(storage.relid, writes_the_table);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  tables_held_inside_the_text_of_a_merge)
    OLD='    held := ARRAY(SELECT e FROM rowbranch.held_tables(merged, caller, call) e);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; s/FROM unnest\(held\) e\n     CROSS/FROM rowbranch.held_tables(merged, caller, call) e\n     CROSS/; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  layer_dropped_beside_a_drop_emptied)
    OLD='        CONTINUE WHEN NOT rowbranch.hold(storage.layer, true);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  copied_rows_stored_at_the_command_of_the_write)
    OLD='	copy_every_row(claim);
	CommandCounterIncrement();' NEW='	copy_every_row(claim);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  key_index_of_a_history_found_once)
    OLD='	if (!list_member_oid(indexes_of_the_history, target->key_index_oid))
		target->' NEW='	if (!OidIsValid(target->key_index_oid))
		target->' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  history_of_a_row_read_to_its_start)
    OLD='		if (recording->is_in_order)
			break;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  oldest_record_of_a_row_taken_for_the_last)
    OLD='index_getnext_slot(recording->lookup, ForwardScanDirection' NEW='index_getnext_slot(recording->lookup, BackwardScanDirection' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  records_of_main_not_kept_in_order)
    OLD='(%s, rb_died_seq DESC) WITH (deduplicate_items = off)'"'"', history_name' NEW='(%s)'"'"', history_name' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  records_of_the_layers_not_kept_in_order)
    OLD='current_setting('"'"'max_index_keys'"'"')::integer THEN' NEW='0 THEN' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  widest_keys_refused)
    OLD='current_setting('"'"'max_index_keys'"'"')::integer THEN' NEW='100 THEN' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  records_out_of_order_taken_as_in_order)
    OLD='		if (recording->is_in_order)
' NEW='		if (recording->is_in_order || true)
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  order_of_the_records_taken_for_a_part_of_the_key)
    in_function keys_out_of_step " || CASE WHEN count(*) < of_the_history.indnkeyatts THEN ' 4' ELSE '' END" '' ;;
  records_without_an_order_taken_for_those_of_another_key)
    in_function keys_out_of_step "CASE WHEN count(*) < of_the_history.indnkeyatts THEN ' 4' ELSE '' END" "' 4'" ;;
  records_in_order_searched_for_equal_ones)
    OLD='(%s, rb_died_seq DESC) WITH (deduplicate_items = off)'"'"', history_name' NEW='(%s, rb_died_seq DESC)'"'"', history_name' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  text_of_an_action_read_under_the_path_of_the_caller)
    OLD='	(void) set_config_option("search_path", "pg_catalog, pg_temp", PGC_USERSET, PGC_S_SESSION, GUC_ACTION_SAVE, true, 0, false);
	text = action_text(key, asked_for);' NEW='	text = action_text(key, asked_for);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  functions_of_an_action_run_under_a_fixed_path)
    OLD='rowbranch_mark_next_statement_own(true, path_of_the_caller, running_role, READS_AS_THE_ROLE);' NEW='rowbranch_mark_next_statement_own(true, NULL, running_role, READS_AS_THE_ROLE);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  action_kept_under_another_path)
    OLD='SPI_plan_is_valid(plan) && SearchPathMatchesCurrentEnvironment(source->search_path)' NEW='source != NULL && SPI_plan_is_valid(plan)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  records_of_a_layer_deleted_by_a_statement)
    OLD="PERFORM rowbranch.delete_rows_of(storage.layer_history, layer_id);" NEW="EXECUTE format('DELETE FROM %s WHERE rb_layer = %s', storage.layer_history, layer_id);" perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  rows_of_a_layer_deleted_by_a_statement)
    OLD="PERFORM rowbranch.delete_rows_of(storage.layer, layer_id);" NEW="EXECUTE format('DELETE FROM %s WHERE rb_layer = %s', storage.layer, layer_id);" perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  records_of_a_layer_not_deleted)
    OLD='(void) rowbranch_delete_record(beside, &row->t_self, GetActiveSnapshot());' NEW='continue;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  records_of_a_layer_taken_deleted_by_a_statement)
    OLD="PERFORM rowbranch.delete_rows_of(storage.layer_history, taker.layer, but_those_that_died_now => true);" NEW="EXECUTE format('DELETE FROM %s WHERE rb_layer = %s AND rb_died_xid <> pg_current_xact_id()', storage.layer_history, taker.layer);" perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  branch_left_by_pg_upgrade_reads_main)
    OLD="if (OidIsValid(layer_oid) && is_on_branch() && was_kept_beside(table_oid))" NEW="if (false)" perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  branches_made_after_pg_upgrade_refused)
    OLD=" AND b.made_in_cluster <> (SELECT system_identifier FROM pg_control_system())" NEW="" perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  table_with_the_number_of_a_dumped_one_refused)
    OLD=" && was_kept_beside(table_oid))" NEW=")" perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  branches_of_a_copied_cluster_refused)
    OLD=" AND kept.relid NOT IN (SELECT storage.relid FROM rowbranch.enabled_tables() storage)" NEW="" perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  branch_with_others_made_from_it_named_first_after_pg_upgrade)
    OLD="EXISTS (SELECT 1 FROM rowbranch.branch_list made_from_it WHERE made_from_it.source = b.name), b.layer DESC" NEW="b.layer DESC" perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  storage_left_by_pg_upgrade_not_dropped_by_disable)
    OLD="    IF NOT is_enabled AND cardinality(left_behind) = 0 THEN" NEW="    IF NOT is_enabled THEN" perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  branch_left_by_pg_upgrade_merges_nothing)
    OLD="    PERFORM rowbranch.refuse_left_behind(branch);
" NEW="" perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  branch_left_by_pg_upgrade_branched_from)
    OLD="        PERFORM rowbranch.refuse_left_behind(create_branch_body.source);
" NEW="" perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  rows_left_by_pg_upgrade_dropped_by_enable)
    OLD="    PERFORM rowbranch.refuse_left_behind(NULL);
" NEW="" perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  index_of_an_exclusion_opened_for_every_ddl)
    in_function copies_wanted 'FROM pg_constraint k WHERE' 'FROM pg_constraint k WHERE pg_relation_size(i.indexrelid) IS NOT NULL AND' ;;
  part_of_a_key_matched_in_full_let_through)
    OLD="CASE WHEN held.confmatchtype = 'f' THEN 1 ELSE cardinality(held.conkey) END," NEW="cardinality(held.conkey)," perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  tag_reads_a_table_enabled_after_it)
    OLD='IF tbl <> ALL (read_branch.tables_at_the_tag) THEN' NEW='IF false THEN' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  history_of_tags_ahead_of_enable)
    OLD='WHERE %7$s = ANY (b.tables_at_the_tag)' NEW='WHERE b.is_tag' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  null_of_a_tag_ahead_of_enable_refused)
    OLD='FROM rowbranch.branch_list b WHERE tbl = ANY (b.tables_at_the_tag) IS NOT false' NEW='FROM rowbranch.branch_list b' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  null_looked_for_at_tags_alone)
    OLD='branch_list b WHERE tbl = ANY (b.tables_at_the_tag) IS NOT false' NEW='branch_list b WHERE tbl = ANY (b.tables_at_the_tag)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  null_looked_for_at_branches_alone)
    OLD='branch_list b WHERE tbl = ANY (b.tables_at_the_tag) IS NOT false' NEW='branch_list b WHERE NOT b.is_tag' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  rows_of_a_statement_kept_from_its_triggers)
    OLD='WHERE num_nonnulls(t.tgoldtable, t.tgnewtable) > 0' NEW='WHERE t.is_for_rows AND num_nonnulls(t.tgoldtable, t.tgnewtable) > 0' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  moved_keys_put_in_the_transition_tables)
    OLD='	PG_RETURN_BOOL(rowbranch_statement.writes == ROWS_ARE_WRITTEN_AS_STATED && !rowbranch' NEW='	PG_RETURN_BOOL(rowbranch_statement.writes != ROWS_ARE_COPIED && !rowbranch' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/triggers.c ;;
  rows_of_a_dropped_branch_kept_from_the_transition_tables)
    OLD='	rowbranch_put_in_transition_tables(&event);
' NEW='	if (branch_at_the_layer(DatumGetInt32(slot_getattr(event.new_layer_row, LAYER_NUMBER_ATTNO, &(bool) {false}))) != NULL)
		rowbranch_put_in_transition_tables(&event);
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  truncate_of_the_table_recorded_from_a_branch)
    OLD='			truncated->ri_TrigDesc->triggers[nth].tgenabled = TRIGGER_DISABLED;
' NEW='			(void) TRIGGER_DISABLED;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/triggers.c ;;
  statement_triggers_told_of_no_column)
    OLD='		written->ri_extraUpdatedCols = rowbranch_columns_of_the_table(' NEW='		(void) rowbranch_columns_of_the_table(' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/triggers.c ;;
  old_rows_of_an_update_left_out)
    OLD='ExecARUpdateTriggers(estate, written, NULL, NULL, NULL, tuple_of(event->table, event->old_row), event->new_row' NEW='ExecARUpdateTriggers(estate, written, NULL, NULL, NULL, NULL, event->new_row' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/triggers.c ;;
  table_dropped_beside_a_merge_kept)
    in_function held_tables '        CONTINUE WHEN NOT rowbranch.hold(storage.relid, writes_the_table);
' '        PERFORM rowbranch.hold(storage.relid, writes_the_table);
' ;;
  key_given_again_not_compared)
    OLD='if (!datum_image_eq(' NEW='if (false && !datum_image_eq(' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  key_given_again_looked_up_as_the_role)
    OLD='	return GetSysCacheOid3(PROCNAMEARGSNSP' NEW='	return LookupFuncName(list_make2(makeString("rowbranch"), makeString("kept_key")), lengthof(argument_types), argument_types, false);
	return GetSysCacheOid3(PROCNAMEARGSNSP' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  given_columns_not_asked_of_the_role)
    OLD='->ptr_value = holder;' NEW='->ptr_value = inert_entry();' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  key_given_again_by_hand_trusted)
    OLD='	compared_table = linitial(call->args);' NEW='	return true;
	compared_table = linitial(call->args);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  key_given_again_refused_by_an_upsert)
    OLD='write->commandType == CMD_INSERT && write->onConflict != NULL)
		leave_keys' NEW='false)
		leave_keys' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  key_given_again_refused_by_a_merge)
    OLD='		if (action->commandType == CMD_UPDATE)
			leave_keys' NEW='		if (false)
			leave_keys' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  key_given_again_refused_under_a_trigger)
    OLD='(!trigger->tgisinternal && TRIGGER_FOR_UPDATE(trigger->tgtype) && rowbranch_fires_in_the_session(trigger))' NEW='false' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  keys_moved_under_an_on_update_action)
    OLD='if (is_followed_by_an_action(trigger) ||' NEW='if (' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  children_added_beside_deleted_along)
    OLD='function_oid == F_RI_FKEY_CASCADE_DEL || function_oid' NEW='function_oid' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  children_added_beside_set_to_null)
    OLD=' || function_oid == F_RI_FKEY_SETNULL_DEL' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  children_added_beside_set_to_the_default)
    OLD=' || function_oid == F_RI_FKEY_SETDEFAULT_DEL' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  children_left_behind_not_told)
    OLD='    PERFORM rowbranch.refuse_keys_broken_by_the_writes(merged.source, merged.name, caller, '"'merge again'"');
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  children_left_behind_told_ahead_of_conflicts)
    OLD='	rowbranch_keep_child(key->children, child);
' NEW='	elog(ERROR, "foreign key %u is broken", constraint);
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  rows_given_told_as_left_behind)
    OLD='has_a_new_holder ? F_RI_FKEY_RESTRICT_DEL : F_RI_FKEY_NOACTION_DEL' NEW='F_RI_FKEY_NOACTION_DEL' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  rows_given_without_a_parent_not_told)
    OLD='has_a_new_holder ? F_RI_FKEY_RESTRICT_DEL : F_RI_FKEY_NOACTION_DEL' NEW='rowbranch_is_enabled_table(trigger->tgconstrrelid) ? F_RI_FKEY_RESTRICT_DEL : F_RI_FKEY_NOACTION_DEL' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  children_in_plain_tables_asked_of_the_branch)
    OLD='has_a_new_holder = rowbranch_is_enabled_table(trigger->tgconstrrelid) &&' NEW='has_a_new_holder =' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  children_in_partitions_not_told)
    OLD='FROM %s%s x", table_name, table->rd_rel->relkind == RELKIND_PARTITIONED_TABLE ? "" : "ONLY "' NEW='FROM %s%s x", table_name, "ONLY "' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  column_named_x_told_as_the_row)
    OLD='"SELECT (x.*)::%s FROM %s%s x", table_name,' NEW='"SELECT x FROM %s%s x",' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  column_named_x_recorded_as_the_key)
    in_function recorded_key_sql '(SELECT rb_key FROM (SELECT %s) AS rb_key)' '(SELECT x FROM (SELECT %s) AS x)' ;;
  column_named_place_told_as_the_place_of_a_child)
    in_function refuse_children_of_rows_gone "ORDER BY x.rb_place), bool_and(x.rb_is_told) FILTER (WHERE x.rb_is_shown), bool_and(x.rb_is_shown)'
               ' FROM (SELECT s.*, s.rb_is_shown AND row_number() OVER (PARTITION BY s.rb_answer, s.rb_is_shown ORDER BY s.rb_place) <= 10 AS rb_is_told'
               ' FROM (SELECT y.*, %s AS rb_is_shown, row_number() OVER (ORDER BY %s) AS rb_place'" "ORDER BY x.place), bool_and(x.rb_is_told) FILTER (WHERE x.rb_is_shown), bool_and(x.rb_is_shown)'
               ' FROM (SELECT s.*, s.rb_is_shown AND row_number() OVER (PARTITION BY s.rb_answer, s.rb_is_shown ORDER BY s.place) <= 10 AS rb_is_told'
               ' FROM (SELECT y.*, %s AS rb_is_shown, row_number() OVER (ORDER BY %s) AS place'" ;;
  rows_under_a_lock_moved_by_a_merge)
    OLD='    PERFORM rowbranch.refuse_rows_under_a_lock(layer_id);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  rows_under_a_lock_moved_by_a_merge_from)
    OLD='    ELSE
        PERFORM rowbranch.refuse_rows_under_a_lock(taker.layer);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  locks_of_every_branch_told)
    OLD='dlist_container(LockUnderWay, node, each.cur)->layer == PG_GETARG_INT32(0)' NEW='dlist_container(LockUnderWay, node, each.cur) != NULL' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  children_asked_for_with_rights_their_owner_lacks)
    OLD='pg_class_aclcheck(key->form->conrelid, table->rd_rel->relowner, ACL_UPDATE) == ACLCHECK_OK' NEW='true' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  locks_told_after_their_statement)
    OLD='	LockUnderWay *lock = MemoryContextAllocZero(estate->es_query_cxt, sizeof(LockUnderWay));
' NEW='	LockUnderWay *lock = MemoryContextAllocZero(TopMemoryContext, sizeof(LockUnderWay));

	estate = memcpy(palloc(sizeof(EState)), estate, sizeof(EState));
	estate->es_query_cxt = TopMemoryContext;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  conditions_read_as_the_triggers_are_called)
    OLD='	return ExecQual(followed->condition, followed->rows);
' NEW='	return true;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/triggers.c
    OLD='	refuse_rows_of_the_statement(event->table, trigger);
' NEW='	if (!condition_holds(event->table, trigger, event->old_row, event->new_row))
		return;
	refuse_rows_of_the_statement(event->table, trigger);
' perl -0pi -e 's/\Q$ENV{OLD}\E/$ENV{NEW}/ge' src/triggers.c ;;
  replication_role_read_as_the_triggers_are_called)
    OLD='	refuse_rows_of_the_statement(event->table, trigger);
' NEW='	if (!rowbranch_fires_in_the_session(trigger))
		return;
	refuse_rows_of_the_statement(event->table, trigger);
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/triggers.c ;;
  replication_role_read_as_the_keys_are_asked)
    OLD='		else if (!event.is_of_a_layer_left_behind)
' NEW='		else if (!event.is_of_a_layer_left_behind && SessionReplicationRole != SESSION_REPLICATION_ROLE_REPLICA)
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  deferrable_triggers_called_behind_the_others)
    OLD='ELSE 0 END, t.tgname, t.tginitdeferred' NEW='ELSE 0 END, (CASE WHEN t.tgdeferrable THEN '"'"'zz_'"'"' ELSE '"'"''"'"' END || t.tgname)::name, t.tginitdeferred' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  broken_keys_of_main_not_asked)
    OLD='    PERFORM rowbranch.refuse_broken_keys(rowbranch.find_broken_key(held, '\''main'\'',' NEW='    PERFORM num_nulls(num_nulls(held,' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  keys_of_partitions_asked)
    OLD="c.contype = 'f' AND c.conparentid = 0 AND NOT c.conperiod" NEW="c.contype = 'f' AND NOT c.conperiod" perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  history_updates_published)
    OLD='	return published.pubactions.pubupdate;' NEW='	return false;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  applied_rows_kept)
    OLD='IsLogicalWorker() && rowbranch_statement.caller == NULL' NEW='false' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  rows_written_by_an_applied_row_left_out)
    OLD='IsLogicalWorker() && rowbranch_statement.caller == NULL' NEW='IsLogicalWorker()' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  rows_written_by_a_default_left_out)
    OLD='IsLogicalWorker() && rowbranch_statement.caller == NULL' NEW='IsLogicalWorker() && DatumGetInt32(pg_trigger_depth(fcinfo)) == 1' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  settings_of_a_function_of_the_caller_kept_after_a_write)
    perl -0pi -e 's/(\nrowbranch_rows_as\(.*?AtEOXact_GUC\()false/$places++; "$1true"/se; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  settings_of_a_function_of_the_caller_kept_after_a_comparison)
    perl -0pi -e 's/(\nrowbranch_keep_rows\(.*?AtEOXact_GUC\()false/$places++; "$1true"/se; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  rows_of_a_layer_read_by_the_owner_of_the_extension)
    in_function empty_layer 'PERFORM rowbranch.delete_rows_of(storage.layer, layer_id);' 'PERFORM rowbranch.delete_rows_of(storage.layer, layer_id); EXECUTE format('"'"'SELECT count(*) FROM %s WHERE rb_layer = %s'"'"', storage.layer, layer_id);' ;;
  nulls_looked_for_by_the_owner_of_the_extension)
    in_function refuse_null_at_a_pin '(SELECT c.relowner FROM pg_class c WHERE c.oid = tbl)' 'current_user::regrole' ;;
  relations_beside_a_table_altered_by_the_owner_of_the_extension)
    OLD='	SetUserIdAndSecContext(rowbranch_owner_of_relation(beside_oid), caller_context | SECURITY_RESTRICTED_OPERATION);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  parallel_plans_while_a_branch_is_passed_over)
    OLD='	if (is_a_branch_named() && !is_on_branch())
		cursor_options &= ~CURSOR_OPT_PARALLEL_OK;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  branch_passed_over_taken_by_merge_from)
    OLD='is_on_branch() ? session_branch : "main"' NEW='is_a_branch_named() ? session_branch : "main"' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  applied_branches_kept)
    OLD="c.relnamespace IN ('rowbranch'::regnamespace, 'rowbranch_storage'::regnamespace)" NEW="c.relnamespace = 'rowbranch_storage'::regnamespace" perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  applied_history_kept)
    OLD="c.relnamespace IN ('rowbranch'::regnamespace, 'rowbranch_storage'::regnamespace)" NEW="c.relnamespace = 'rowbranch'::regnamespace" perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  rows_applied_to_the_branch_of_the_database)
    OLD='if (!branch_is_set_by_a_statement && (IsLogicalWorker() || am_walsender))' NEW='if (!branch_is_set_by_a_statement && am_walsender)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  rows_copied_from_the_branch_of_the_database)
    OLD='if (!branch_is_set_by_a_statement && (IsLogicalWorker() || am_walsender))' NEW='if (!branch_is_set_by_a_statement && IsLogicalWorker())' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  branch_of_a_statement_passed_over_by_a_subscription)
    OLD='source >= PGC_S_SESSION;' NEW='false;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  partitions_taken_off_asked_as_new_keys)
    OLD='	run_the_gate(false, !takes_a_partition_off(statement));' NEW='	run_the_gate(false, !takes_a_partition_off(statement) || true);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/columns.c ;;
  storage_locked_ahead_of_its_table)
    OLD="        EXECUTE format('LOCK TABLE %s IN ACCESS EXCLUSIVE MODE', tbl);
        LOCK TABLE rowbranch.branch_list" NEW="        LOCK TABLE rowbranch.branch_list" perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  tables_locked_ahead_of_a_refusal)
    OLD="    is_locked boolean := false;
BEGIN
" NEW="    is_locked boolean := false;
BEGIN
    EXECUTE format('LOCK TABLE %s IN ACCESS EXCLUSIVE MODE', tbl);
" perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  names_changed_between_triggers_not_followed)
    OLD="('rb_renamed_' || o.made)::name" NEW='o.named' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  names_of_renamed_triggers_not_followed)
    OLD='WHERE (m.named, m.is_deferred, m.key_asked) IS DISTINCT FROM (w.named, w.is_deferred,' NEW='WHERE (m.relay, m.is_deferred, m.key_asked) IS DISTINCT FROM (w.relay, w.is_deferred,' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  rows_of_a_direct_call_not_looked_at)
    OLD='	if (!is_row_of(writer->resultRelInfo->ri_RelationDesc, written_rows->ecxt_outertuple))
		return false;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/triggers.c ;;
  trigger_of_an_ended_statement_followed)
    OLD=' || asked->flinfo->fn_mcxt != writer->ps.state->es_query_cxt' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/triggers.c ;;
  rows_of_no_table)
    OLD='	row->tts_tableOid = RelationGetRelid(table);
' NEW='	(void) table;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  columns_not_seen_by_the_look)
    in_function tables_to_look_at 'WHERE columns.differ' 'WHERE false' ;;
  name_of_a_column_not_seen_by_the_look)
    OLD='look.name = attribute->attname;' NEW='(void) attribute->attname;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  type_of_a_column_not_seen_by_the_look)
    OLD='look.type = attribute->atttypid;' NEW='(void) attribute->atttypid;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  length_of_a_column_not_seen_by_the_look)
    OLD='look.type_modifier = attribute->atttypmod;' NEW='(void) attribute->atttypmod;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  collation_of_a_column_not_seen_by_the_look)
    OLD='look.collation = attribute->attcollation;' NEW='(void) attribute->attcollation;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  generated_column_taken_for_a_plain_one_by_the_look)
    OLD='look.generated = attribute->attgenerated;' NEW='(void) attribute->attgenerated;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  dropped_column_seen_by_its_name_by_the_look)
    OLD='		if (attribute->attisdropped)
			columns' NEW='		if (false)
			columns' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  dropped_column_not_seen_by_the_look)
    OLD='columns ^= hash_bytes_uint32_extended(look.number, 1);' NEW='(void) columns;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  history_not_seen_by_the_look)
    in_function tables_to_look_at '(e.history, 5), ' '' ;;
  layer_not_seen_by_the_look)
    in_function tables_to_look_at '(e.layer, 2), ' '' ;;
  history_of_the_layer_not_seen_by_the_look)
    in_function tables_to_look_at ', (e.layer_history, 7)' '' ;;
  not_null_not_seen_by_the_look)
    in_function tables_to_look_at 'bit_xor(seen.not_null) FILTER (WHERE relation.fixed IN (0, 2)) <> 0' 'false' ;;
  not_null_of_the_histories_seen_by_the_look)
    in_function tables_to_look_at ' FILTER (WHERE relation.fixed IN (0, 2))' '' ;;
  not_null_not_validated_not_seen_by_the_look)
    in_function tables_to_look_at 'WHERE c.contype = '"'"'n'"'"' AND NOT c.convalidated' 'WHERE false' ;;
  expression_not_seen_by_the_look)
    in_function tables_to_look_at 'SELECT o.relid FROM rowbranch.expressions_out_of_step(tables) o' 'SELECT NULL::regclass' ;;
  key_not_seen_by_the_look)
    in_function tables_to_look_at 'SELECT o.relid FROM rowbranch.keys_out_of_step(tables) o' 'SELECT NULL::regclass' ;;
  checks_not_seen_by_the_look)
    in_function tables_to_look_at 'SELECT o.relid FROM rowbranch.checks_out_of_step(tables, with_not_null => false) o' 'SELECT NULL::regclass' ;;
  triggers_not_seen_by_the_look)
    in_function tables_to_look_at 'SELECT o.relid FROM rowbranch.layer_triggers_out_of_step(tables) o' 'SELECT NULL::regclass' ;;
  key_taken_from_its_included_columns)
    in_function keys_out_of_step 'WHERE k.position <= of_the_table.indnkeyatts' '' ;;
  key_left_deferrable)
    in_function keys_out_of_step ' AND of_the_table.indimmediate' '' ;;
  any_index_of_the_history_taken_for_its_key)
    in_function keys_out_of_step 'key_index.relname = '"'"'hist_'"'"' || e.relid::oid || '"'"'_key'"'"'' 'true' ;;
  checks_of_two_tables_matched_by_name)
    in_function checks_out_of_step 'made.relid = held.relid AND ' '' ;;
  checks_followed_in_no_order)
    in_function checks_out_of_step '     ORDER BY held.conname
' '' ;;
  key_of_a_table_to_itself_relayed_twice)
    in_function keys_relayed 'nullif(c.confrelid, c.conrelid)' 'c.confrelid' ;;
  keys_of_every_table_asked_for_one)
    in_function keys_not_asked_yet 'k.relid = storage.relid AND ' '' ;;
  key_relayed_for_the_other_table_too)
    in_function layer_triggers_wanted 'k.relid = t.tgrelid AND ' '' ;;
  arguments_read_of_triggers_of_any_table)
    in_function layer_triggers_made 'CASE WHEN t.tgrelid = e.layer THEN octet_length(t.tgargs) - 1 END' 'octet_length(t.tgargs) - 1' ;;
  arguments_of_no_length_read_as_empty)
    in_function layer_triggers_made 'CASE WHEN t.tgrelid = e.layer THEN octet_length(t.tgargs) - 1 END' 'greatest(octet_length(t.tgargs) - 1, 0)' ;;
  arguments_read_of_any_trigger_that_has_some)
    in_function layer_triggers_made 'CASE WHEN t.tgrelid = e.layer THEN octet_length(t.tgargs) - 1 END' 'CASE WHEN t.tgnargs > 0 THEN octet_length(t.tgargs) - 1 END' ;;
  arguments_read_ahead_of_the_layer_they_are_for)
    in_function layer_triggers_made 'CASE WHEN t.tgrelid = e.layer THEN octet_length(t.tgargs) - 1 END' 'CASE WHEN e.layer IS NOT NULL THEN octet_length(t.tgargs) - 1 END' ;;
  one_relay_for_each_trigger_ahead_of_the_row)
    in_function layer_triggers_wanted 'SELECT DISTINCT t.relid, '"'"'relay_before' 'SELECT t.relid, '"'"'relay_before' ;;
  one_relay_for_each_trigger_with_transition_tables)
    in_function layer_triggers_wanted 'SELECT DISTINCT t.relid, '"'"'relay_to' 'SELECT t.relid, '"'"'relay_to' ;;
  triggers_of_two_tables_matched)
    in_function layer_triggers_out_of_step 'rowbranch.layer_triggers_made(tables) m USING (relid, relay' '(SELECT made, relay, followed, held_by, named, is_deferred, key_asked FROM rowbranch.layer_triggers_made(tables)) m USING (relay' ;;
  storage_made_again_not_read_again)
    in_function bring_in_step 'tables := ARRAY(SELECT e FROM rowbranch.enabled_tables() e);
            SELECT e.* INTO storage FROM unnest(tables) e' 'SELECT e.* INTO storage FROM rowbranch.enabled e' ;;
  remade_storage_followed_as_it_was)
    in_function bring_in_step '
            SELECT e.* INTO storage FROM unnest(tables) e WHERE e.relid = storage.relid;' '' ;;
  table_no_longer_enabled_brought_in_step)
    in_function is_out_of_step 'WHERE e.relid = storage.relid AND e = storage' 'WHERE true' ;;
  disable_waits_for_the_referenced_table)
    in_function disable_and_follow 'CONTINUE WHEN NOT rowbranch.hold_if_free(storage.relid, storage.layer);' 'PERFORM rowbranch.hold_to_follow(storage.layer);' ;;
  tables_joined_to_a_disabled_one_left_as_they_are)
    in_function disable_and_follow 'PERFORM rowbranch.follow_triggers(storage, false);' '' ;;
  disable_taken_for_a_new_key)
    in_function disable_and_follow 'rowbranch.follow_triggers(storage, false)' 'rowbranch.follow_triggers(storage, true)' ;;
  every_table_looked_at_by_a_disable)
    in_function disable_and_follow 'PERFORM rowbranch.disable_body(tbl, shown);' 'PERFORM rowbranch.disable_body(tbl, shown); PERFORM rowbranch.bring_in_step(false, false);' ;;
  storage_followed_by_a_disable_held_without_its_table)
    sed -i 's/PG_RETURN_BOOL(ConditionalLockRelationOid(PG_GETARG_OID(0), ShareUpdateExclusiveLock) &&/PG_RETURN_BOOL(true \&\&/' src/storage.c
    grep -c 'PG_RETURN_BOOL(true &&' src/storage.c ;;
  history_dropped_ahead_of_the_layer)
    in_function disable_body 'rowbranch.drop_beside(storage.layer, storage.history, ' 'rowbranch.drop_beside(storage.history, storage.layer, ' ;;
  table_followed_without_a_hold)
    in_function bring_in_step 'PERFORM rowbranch.hold_to_follow(e.layer) FROM unnest(out_of_step) e;' '' ;;
  table_followed_as_it_was_ahead_of_the_hold)
    in_function bring_in_step 'CONTINUE WHEN NOT rowbranch.is_out_of_step(storage);' '' ;;
  storage_held_ahead_of_the_question)
    in_function bring_in_step ' WHERE rowbranch.is_out_of_step(e)' '' ;;
  table_held_in_place_of_its_storage)
    in_function bring_in_step 'rowbranch.hold_to_follow(e.layer)' 'rowbranch.hold_to_follow(e.relid)' ;;
  storage_held_in_the_order_it_is_found)
    in_function bring_in_step ' ORDER BY e.relid::oid' '' ;;
  storage_held_by_two_that_follow)
    sed -i 's/^\tLockRelationOid(PG_GETARG_OID(0), AccessExclusiveLock);$/\tLockRelationOid(PG_GETARG_OID(0), RowExclusiveLock);/' src/storage.c
    grep -c 'LockRelationOid(PG_GETARG_OID(0), RowExclusiveLock);$' src/storage.c ;;
  storage_altered_without_asking_if_it_is_there)
    OLD='	LockRelationOid(beside_oid, AccessExclusiveLock);
	if (!SearchSysCacheExists1(RELOID, ObjectIdGetDatum(beside_oid)))
		PG_RETURN_VOID();
' NEW='	LockRelationOid(beside_oid, AccessExclusiveLock);
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  storage_asked_for_ahead_of_its_lock)
    OLD='	LockRelationOid(beside_oid, AccessExclusiveLock);
	if (!SearchSysCacheExists1(RELOID, ObjectIdGetDatum(beside_oid)))
		PG_RETURN_VOID();
' NEW='	if (!SearchSysCacheExists1(RELOID, ObjectIdGetDatum(beside_oid)))
		PG_RETURN_VOID();
	LockRelationOid(beside_oid, AccessExclusiveLock);
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  following_asks_the_snapshot_of_the_transaction)
    sed -i 's/rowbranch_follows_what_is_there_now = true;/;/' src/columns.c
    grep -c '^	;$' src/columns.c ;;
  disable_asks_the_snapshot_of_the_transaction)
    sed -i 's/rowbranch_follows_what_is_there_now = true;/;/' src/storage.c
    grep -c '^	;$' src/storage.c ;;
  latest_catalogs_shown_after_following)
    sed -i 's/rowbranch_follows_what_is_there_now = followed_in_the_caller;/;/' src/columns.c
    grep -c '^		;$' src/columns.c ;;
  latest_catalogs_shown_after_enabling)
    sed -i 's/rowbranch_follows_what_is_there_now = followed_in_the_caller;/;/' src/storage.c
    grep -c '^		;$' src/storage.c ;;
  event_triggers_called_as_of_now)
    sed -i 's/^	rowbranch_follows_what_is_there_now = false;$/	;/' src/copy.c
    grep -c '^	;$' src/copy.c ;;
  dropped_table_looked_for_in_the_snapshot)
    in_function keep_what_is_beside_a_table 'AND pg_relation_filenode(tbl.oid) IS NOT NULL' '' ;;
  branches_of_a_rewrite_read_in_the_snapshot)
    sed -i 's/rowbranch_follows_what_is_there_now = true;/;/' src/rewrite.c
    grep -c '^	;$' src/rewrite.c ;;
  history_held_ahead_of_the_layer_by_a_rewrite)
    sed -i '/^hold_what_is_beside(Oid table_oid)$/,/^}$/s/relation_beside(&relations_beside\[1\], table_oid)/relation_beside(\&relations_beside[0], table_oid)/' src/rewrite.c
    grep -c 'LockRelationOid(relation_beside(&relations_beside\[0\], table_oid)' src/rewrite.c ;;
  table_asked_about_before_enable_holds_it)
    OLD='	LockRelationOid(table_oid, ShareRowExclusiveLock);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  table_not_asked_for_again_once_enable_holds_it)
    OLD='	require_table_of_the_caller(table_oid);
	name_the_caller_sees' NEW='	name_the_caller_sees' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  every_table_compared_whole_in_one_statement)
    in_function bring_in_step 'out_of_step := ARRAY(SELECT e FROM unnest(out_of_step) e WHERE' 'out_of_step := ARRAY(SELECT e FROM rowbranch.tables_to_look_at(tables) e WHERE' ;;
  triggers_of_a_remade_layer_left_to_the_next_command)
    in_function bring_in_step 'PERFORM rowbranch.follow_triggers(storage, may_add_a_key);' 'PERFORM rowbranch.follow_triggers(storage, may_add_a_key) WHERE storage = ANY (out_of_step);' ;;
  checks_of_a_remade_layer_left_to_the_next_command)
    in_function bring_in_step 'PERFORM rowbranch.follow_checks(storage);' 'PERFORM rowbranch.follow_checks(storage) WHERE storage = ANY (out_of_step);' ;;
  not_null_of_a_remade_layer_left_to_the_next_command)
    in_function bring_in_step 'PERFORM rowbranch.follow_not_null(storage, filled_in_every_row);' 'PERFORM rowbranch.follow_not_null(storage, filled_in_every_row) WHERE storage = ANY (out_of_step);' ;;
  branches_held_behind_the_storage_for_not_null)
    in_function is_asked_of_the_branches 'OR EXISTS (SELECT 1 FROM rowbranch.not_null_out_of_step(storage.relid, storage.layer) o WHERE o.table_holds)' '' ;;
  branches_held_behind_the_storage_for_another_key)
    in_function is_asked_of_the_branches 'OR EXISTS (SELECT 1 FROM rowbranch.keys_out_of_step(ARRAY[storage]))' '' ;;
  branches_held_behind_the_storage_for_a_column_not_followed)
    in_function is_asked_of_the_branches 'OR EXISTS (SELECT 1 FROM rowbranch.columns_out_of_step(storage.relid, storage.layer, 2) o WHERE o.kind = '"'other'"')' '' ;;
  expressions_of_the_look_compared_where_they_are)
    OLD='		(void) move_columns_walker(expression, &places);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  tables_opened_to_read_their_expressions)
    in_function expressions_out_of_step 'FROM unnest(tables) e))' 'FROM unnest(tables) e)) AND pg_get_expr(d.adbin, d.adrelid) IS NOT NULL' ;;
  expressions_read_for_each_table_again)
    in_function tables_to_look_at 'e.relid IN (SELECT o.relid FROM rowbranch.expressions_out_of_step(tables) o)' 'EXISTS (SELECT 1 FROM rowbranch.expressions_out_of_step(ARRAY[e]))' ;;
  expressions_read_beside_tables_without_generated_columns)
    in_function tables_to_look_at 'columns.generated AND ' '' ;;
  expressions_of_every_table_read)
    in_function expressions_out_of_step ' SET enable_seqscan = off' '' ;;
  storage_read_beside_a_table_without_expressions)
    in_function expressions_out_of_step '
         WHERE e.relid = ANY (ARRAY(SELECT t.adrelid FROM of_table t))' '' ;;
  enabled_tables_read_ahead_of_their_triggers)
    in_function bring_in_step 'WITH enabled AS MATERIALIZED (SELECT * FROM rowbranch.enabled_tables())' 'tables := ARRAY(SELECT e FROM rowbranch.enabled_tables() e); WITH enabled AS MATERIALIZED (SELECT * FROM unnest(tables))' ;;
  parent_read_on_the_branch_of_the_session)
    in_function parent_join_sql '(SELECT * FROM %s rb_main) rb_parent' '%s rb_parent' ;;
  diff_puts_rows_to_the_policies_of_main)
    in_function diff_body 'LANGUAGE plpgsql STABLE SET search_path' 'LANGUAGE plpgsql STABLE SET rowbranch.branch = '"'"'main'"'"' SET search_path' ;;
  rights_asked_for_a_table_only_locked)
    in_function require_the_rights_to_drop '        CONTINUE WHEN rowbranch.is_only_locked(held.relid, dropped, caller, caller_path);
' '' ;;
  policies_asked_of_a_table_only_locked)
    in_function take_from_branch 'NOT (rowbranch.is_policed(e.relid, caller) AND rowbranch.is_only_locked(e.relid, merged, caller, caller_path))' 'true' ;;
  changes_looked_for_under_the_policies_of_the_role)
    in_function is_only_locked 'past_policies => true' 'past_policies => false' ;;
  rights_of_the_role_passed_over_in_the_reads_of_a_call)
    OLD='own->table_reads == READS_PAST_POLICIES && !ExecCheckOneRelPerms(permission)' NEW='false' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  rows_the_policies_hide_lost_by_a_merge)
    in_function take_from_branch 'caller_path, past_policies => true) kept(changes)' 'caller_path) kept(changes)' ;;
  rows_the_policies_hide_lost_by_the_branch_that_takes)
    in_function take_from_source 'caller_path, past_policies => true);' 'caller_path);' ;;
  rows_the_policies_hide_not_counted_as_taken)
    in_function count_rows_to_take 'past_policies => true' 'past_policies => false' ;;
  reads_of_a_call_under_policies_forced_on_the_owner)
    OLD='permission->checkAsUser = BOOTSTRAP_SUPERUSERID;' NEW='permission->checkAsUser = rowbranch_owner_of_relation(permission->relid);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  insert_of_a_merge_asks_the_select_policies)
    OLD='strcmp(asked, "inserted") != 0 && strcmp(asked, "dropped") != 0' NEW='strcmp(asked, "dropped") != 0' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  merge_not_asked_of_the_policies_first)
    in_function take_from_branch 'asks_policies := EXISTS (' 'asks_policies := false AND EXISTS (' ;;
  conflict_told_behind_the_policies_by_a_merge)
    in_function take_from_branch 'IF changed_differently = 0 AND keeps_rows_from_the_role IS NOT NULL THEN' 'IF keeps_rows_from_the_role IS NOT NULL THEN' ;;
  inserted_rows_of_a_merge_asked_as_updated)
    in_function answered_changes_sql ''"'"'inserted'"'"'' ''"'"'updated to'"'"'' ;;
  deleted_rows_of_a_merge_asked_as_updated)
    in_function answered_changes_sql ''"'"'deleted'"'"'' ''"'"'updated'"'"'' ;;
  updated_rows_of_a_merge_asked_as_seen)
    in_function answered_changes_sql ''"'"'updated'"'"'' ''"'"'seen'"'"'' ;;
  rows_a_merge_does_not_write_put_to_the_policies)
    in_function answered_changes_sql '                  '"'"' WHEN NOT c.rb_parent_is_base AND c.rb_only_branch IS NOT TRUE THEN '"'"''"'"'kept'"'"''"'"''"'"'
' '' ;;
  old_row_of_a_diff_shown_past_the_policies)
    in_function diff_body 'ARRAY['"'"'x.rb_was'"'"', '"'"'x.rb_now'"'"']' 'ARRAY['"'"'x.rb_now'"'"']' ;;
  new_row_of_a_diff_shown_past_the_policies)
    in_function diff_body 'ARRAY['"'"'x.rb_was'"'"', '"'"'x.rb_now'"'"']' 'ARRAY['"'"'x.rb_was'"'"']' ;;
  base_row_of_a_conflict_shown_past_the_policies)
    in_function conflicts_body 'ARRAY['"'"'x.rb_was'"'"', ' 'ARRAY[' ;;
  branch_row_of_a_conflict_shown_past_the_policies)
    in_function conflicts_body ''"'"'x.rb_now'"'"', ' '' ;;
  parent_row_of_a_conflict_shown_past_the_policies)
    in_function conflicts_body ', '"'"'x.rb_parent'"'"']' ']' ;;
  rows_of_conflicts_from_shown_past_the_policies)
    in_function conflicts_between 'rowbranch.are_seen_sql(conflicting.relid, caller, ARRAY['"'"'y.rb_was'"'"', '"'"'y.rb_now'"'"', '"'"'y.rb_parent'"'"'])' ''"'"'true'"'"'' ;;
  versions_of_a_tag_shown_past_the_policies)
    in_function history_body 'rowbranch.passes_sql(tbl, caller, '"'"'seen'"'"', '"'"'h.%I'"'"')' ''"'"'true'"'"'' ;;
  hidden_conflict_told_to_the_role_that_resolves)
    in_function each_row_asked_about_sql 'rowbranch.are_seen_sql(tbl, caller, ARRAY['"'"'x.rb_was'"'"', '"'"'x.rb_now'"'"', '"'"'x.rb_parent'"'"'])' ''"'"'true'"'"'' ;;
  decision_on_a_deleted_row_of_the_other_asked_as_updated)
    in_function decide_rows ''"'"'deleted'"'"'' ''"'"'updated'"'"'' ;;
  decision_on_a_row_inserted_not_asked_of_the_policies)
    in_function decide_rows 'rowbranch.passes_sql(decided, caller, '"'"'inserted'"'"', '"'"'(rb_one.'"'"' || theirs || '"'"').%I'"'"')' ''"'"'true'"'"'' ;;
  decision_of_a_hidden_row_taken_back)
    in_function decide_between ' AND NOT rowbranch.is_policed(tbl, caller) AND rows_shown IS NULL THEN' ' AND rows_shown IS NULL THEN' ;;
  rows_dropped_past_the_policies)
    in_function require_the_rights_to_drop 'IF is_refused THEN' 'IF false THEN' ;;
  rows_dropped_asked_of_the_select_policies)
    in_function require_the_rights_to_drop ''"'"'dropped'"'"'' ''"'"'deleted'"'"'' ;;
  drop_puts_rows_to_the_policies_of_main)
    in_function require_the_rights_to_drop 'PERFORM set_config('"'"'rowbranch.branch'"'"', dropped.name, true);' '' ;;
  merge_from_puts_rows_to_the_policies_of_main)
    in_function take_from_source '        holds_rows := rowbranch.has_rows_of(storage.layer, taker.layer);' '        PERFORM set_config('"'"'rowbranch.branch'"'"', '"'"'main'"'"', true);
        holds_rows := rowbranch.has_rows_of(storage.layer, taker.layer);' ;;
  policies_that_read_a_system_column_guessed)
    OLD='	if (system_column_named(question, 1) != InvalidAttrNumber)' NEW='	if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  system_columns_of_a_written_table_let_through)
    OLD='	refuse_a_system_column(write, write->resultRelation);' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  partitioned_table_refused_without_saying_so)
    in_function enable_body "relkind = 'p'" 'false' ;;
  main_without_a_parent_shows_no_way_on)
    in_function branch_under_a_parent "HINT = 'Only" "DETAIL = 'Only" ;;
  rows_of_every_branch_not_told)
    OLD='	raise_reference_of_every_branch(raised);' NEW='	(void) raise_reference_of_every_branch;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  rows_of_every_branch_told_of_an_enabled_table)
    OLD='!OidIsValid(referencing) || rowbranch_is_enabled_table(referencing)' NEW='!OidIsValid(referencing)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  rows_of_every_branch_told_where_none_is_enabled)
    OLD='	if (!rowbranch_is_enabled_table(referenced))' NEW='	if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  rows_of_every_branch_told_in_a_session_on_main)
    OLD='!is_on_branch() || (raised->sqlerrcode != ERRCODE_FOREIGN' NEW='(raised->sqlerrcode != ERRCODE_FOREIGN' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  rows_of_every_branch_told_over_another_hint)
    OLD='raised->hint != NULL || raised->schema_name' NEW='raised->schema_name' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  rows_of_every_branch_asked_of_an_error_that_names_no_table)
    OLD='raised->hint != NULL || raised->schema_name == NULL || raised->table_name == NULL || raised->constraint_name == NULL)' NEW='raised->hint != NULL)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  policies_with_a_subquery_not_locked_and_expanded)
    OLD='statement->hasSubLinks |= question->hasSubLinks;' NEW='(void) statement;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  tables_of_a_policy_not_locked)
    OLD='	if (question->hasSubLinks)
' NEW='	if (false)
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  policies_lost_with_the_subquery_they_are_on)
    OLD='	rows->security_barrier = true;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  dropped_columns_left_out_of_the_rows_policies_read)
    in_function passes_sql 'rowbranch.in_place_of_a_dropped_column(a.attlen, a.attalign, a.attnum)' 'NULL' ;;
  broken_key_named_to_a_role_without_rights)
    in_function rows_told 'CASE WHEN may_be_shown THEN' 'CASE WHEN true THEN' ;;
  broken_key_named_to_a_role_under_policies)
    in_function rows_told "rowbranch.are_seen_sql(held.conrelid, told_to, ARRAY['x.rb_child'])" "'true'" ;;
  hidden_rows_of_a_broken_key_unsaid)
    in_function rows_told 'WHEN told.hides_some THEN' 'WHEN false THEN' ;;
  eleven_rows_of_a_broken_key_told)
    in_function rows_told 'LIMIT 10' 'LIMIT 11' ;;
  second_broken_key_not_told)
    in_function refuse_broken_keys 'AS f(key_broken, code, message, told, way_on, position);' 'AS f(key_broken, code, message, told, way_on, position) WHERE f.message = first_one.message;' ;;
  first_child_without_a_parent_told_at_once)
    OLD='rowbranch_rows_given != NULL && rowbranch_statement.is_of_a_merge)
			rowbranch_note_key_broken(' NEW='false)
			rowbranch_note_key_broken(' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  children_of_a_row_gone_sought_with_the_rights_of_their_owner)
    in_function find_broken_key "columns, referencing_rows), 'pg_catalog, pg_temp', past_rights => true" "columns, referencing_rows), 'pg_catalog, pg_temp', past_policies => true" ;;
  children_of_a_row_gone_told_with_the_rights_of_their_owner)
    in_function find_broken_key "referencing_owner, referencing_rows, 'pg_catalog, pg_temp', past_rights => true" "referencing_owner, referencing_rows, 'pg_catalog, pg_temp', past_policies => true" ;;
  row_told_twice_under_a_key_by_merge_from)
    in_function refuse_keys_broken_by_taking 'IF left_behind.key_broken IS NOT NULL THEN' 'IF false THEN' ;;
  row_told_twice_under_a_key_by_merge)
    in_function refuse_keys_broken_by_the_writes 'IF broken.lacks_its_parent THEN' 'IF false THEN' ;;
  key_told_of_with_none_of_its_rows_left)
    in_function refuse_keys_broken_by_the_writes 'CONTINUE WHEN NOT rowbranch.has_kept_rows(caller, broken.children);' '' ;;
  restricted_key_told_as_another)
    OLD='.is_restricted = is_restricted' NEW='.is_restricted = false' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  rows_the_branch_deleted_put_to_the_policies_of_a_drop)
    in_function require_the_rights_to_drop 'WHERE NOT x.rb_gone AND NOT %s)'"'"'' 'WHERE NOT %s)'"'"'' ;;
  virtual_column_of_the_row_of_a_branch_computed)
    in_function changes_sql ''"'"'l.%I'"'"', '"'"'carried'"'"'' ''"'"'l.%I'"'"', '"'"'all'"'"'' ;;
  virtual_column_of_the_row_in_common_computed)
    in_function changes_sql ''"'"'rb_base.%I'"'"', '"'"'carried'"'"'' ''"'"'rb_base.%I'"'"', '"'"'all'"'"'' ;;
  virtual_column_of_the_row_of_the_parent_computed)
    in_function parent_columns_sql ''"'"'rb_parent.%I'"'"', '"'"'carried'"'"'' ''"'"'rb_parent.%I'"'"', '"'"'all'"'"'' ;;
  virtual_column_of_a_row_taken_computed)
    in_function changes_of_the_source_sql ''"'"'rb_source.%I'"'"', '"'"'carried'"'"'' ''"'"'rb_source.%I'"'"', '"'"'all'"'"'' ;;
  virtual_column_of_a_row_taken_over_computed)
    in_function changes_of_the_source_sql ''"'"'rb_mine.%I'"'"', '"'"'carried'"'"'' ''"'"'rb_mine.%I'"'"', '"'"'all'"'"'' ;;
  virtual_column_of_a_row_kept_computed)
    in_function refuse_values_inherited_too ''"'"'l.%I'"'"', '"'"'carried'"'"'' ''"'"'l.%I'"'"', '"'"'all'"'"'' ;;
  virtual_column_shown_as_null)
    OLD='columns->constr->has_generated_virtual;' NEW='false;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/values.c ;;
  virtual_column_that_fails_ends_the_list)
    OLD='if (rowbranch_is_of_the_server(raised))' NEW='if (true)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/values.c ;;
  timeout_taken_as_a_virtual_column_that_fails)
    OLD='if (rowbranch_is_of_the_server(raised))' NEW='if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/values.c ;;
  virtual_column_that_fails_shown_as_null)
    OLD='return names == NULL ? listed : ' NEW='return names == NULL || listed != 0 ? listed : ' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/values.c ;;
  virtual_columns_after_one_that_fails_not_computed)
    OLD='< columns->natts; nth++)
		names[count++]' NEW='< columns->natts; nth = columns->natts)
		names[count++]' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/values.c ;;
  virtual_column_computed_without_a_subtransaction)
    perl -0pi -e 's/^\t+(BeginInternalSubTransaction\(NULL\)|ReleaseCurrentSubTransaction\(\)|RollbackAndReleaseCurrentSubTransaction\(\));\n/$places++; ""/gme; print STDOUT $places == 3 ? 1 : 0, "\n" if eof' src/values.c ;;
  virtual_columns_of_the_first_row_type_kept_for_the_next)
    OLD=' && virtual->row_type_as_read == assign_record_type_identifier(row_type, HeapTupleHeaderGetTypMod(row)))' NEW=')' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/values.c ;;
  virtual_column_computed_as_it_was_before_an_alter_table)
    OLD='virtual->row_type_as_read == assign_record_type_identifier(row_type, HeapTupleHeaderGetTypMod(row))' NEW='virtual->row->tts_tupleDescriptor->tdtypeid == row_type' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/values.c ;;
  virtual_column_with_a_collation_computed_unplanned)
    OLD='expression_planner((Expr *) build_generation_expression(table, nth + 1))' NEW='(Expr *) build_generation_expression(table, nth + 1)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/values.c ;;
  virtual_column_computed_for_a_version_of_a_tag)
    in_function history_body ''"'"'h.%I'"'"', '"'"'carried'"'"'' ''"'"'h.%I'"'"', '"'"'all'"'"'' ;;
  virtual_column_computed_for_the_row_of_main_in_the_history)
    in_function history_body ''"'"'rb_main.%I'"'"', '"'"'carried'"'"'' ''"'"'rb_main.%I'"'"', '"'"'all'"'"'' ;;
  virtual_column_of_a_version_of_a_tag_shown_as_null)
    in_function history_body 'SELECT rowbranch.row_as_seen(ROW(%s)' 'SELECT to_jsonb(ROW(%s)' ;;
  virtual_column_of_the_row_of_main_in_the_history_shown_as_null)
    in_function history_body '(SELECT rowbranch.row_as_seen(ROW(%9$s)' '(SELECT to_jsonb(ROW(%9$s)' | sed 's/^2$/1/' ;;
  policy_on_a_virtual_column_reads_null)
    OLD='expand_generated_columns_in_expr((Node *) conditions, table, 1)' NEW='(Node *) conditions' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  resolve_asks_the_policies_of_main)
    in_function decide_between '    PERFORM set_config('"'"'rowbranch.branch'"'"', taker, true);
' '' ;;
  branch_dropped_with_rows_the_snapshot_lacks)
    in_function drop_branch_body '    PERFORM rowbranch.refuse_rows_newer_than_the_snapshot(branch, dropped.layer);
' '' ;;
  rows_of_the_dropping_transaction_taken_as_newer)
    OLD='!table_tuple_satisfies_snapshot(layer_table, scan->slot, GetTransactionSnapshot())' NEW='true' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  newer_rows_of_other_branches_refuse_a_drop)
    OLD='true, latest, 1, &of_the_layer)' NEW='true, latest, 0, &of_the_layer)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  rows_of_tables_the_snapshot_lacks_dropped)
    OLD='systable_beginscan(classes, InvalidOid, false, NULL, 1' NEW='systable_beginscan(classes, InvalidOid, false, GetTransactionSnapshot(), 1' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  drop_waits_for_every_changed_table)
    in_function drop_branch_body '        CONTINUE WHEN NOT rowbranch.has_changes_read_by_a_drop(storage.relid, caller);
' '' ;;
  drop_holds_every_changed_table)
    in_function held_tables '        CONTINUE WHEN call = '"'"'drop_branch'"'"' AND NOT rowbranch.has_changes_read_by_a_drop(storage.relid, caller);
' '' ;;
  drop_without_a_right_on_the_table)
    in_function has_changes_read_by_a_drop ' OR NOT has_table_privilege(caller, tbl, '"'"'DELETE'"'"')' '' ;;
  drop_without_a_right_on_the_schema)
    in_function has_changes_read_by_a_drop ' OR NOT has_schema_privilege(caller, (SELECT c.relnamespace FROM pg_class c WHERE c.oid = tbl), '"'"'USAGE'"'"')' '' ;;
  drop_past_the_policies_of_the_role)
    in_function has_changes_read_by_a_drop 'rowbranch.is_policed(tbl, caller) OR ' '' ;;
  newer_rows_looked_for_by_every_role)
    OLD='rowbranch.refuse_rows_newer_than_the_snapshot(text, integer), rowbranch.hold(regclass' NEW='rowbranch.hold(regclass' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  drop_locks_the_branch_ahead_of_a_table_it_reads)
    in_function drop_branch_body '        PERFORM rowbranch.hold(storage.relid, false);
' '        NULL;
' ;;
  changes_of_the_source_not_asked_of_the_policies)
    in_function count_rows_to_take 'taker.name, taker.source, caller, false' 'taker.name, taker.source, 10, false' ;;
  updated_rows_of_a_merge_asked_as_seen_when_written)
    in_function answered_changes_sql ''"'"'updated to'"'"'' ''"'"'seen'"'"'' ;;
  rows_the_source_left_as_they_were_put_to_the_policies)
    in_function changes_of_the_source_sql ' WHERE NOT %9$s' ' WHERE %9$s IS NOT NULL' ;;
  writes_of_a_merge_judged_again)
    OLD='		if (OidIsValid(permission->checkAsUser))
' NEW='		if (OidIsValid(permission->checkAsUser) || (statement->resultRelation != 0 && permission == getRTEPermissionInfo(statement->rteperminfos, rt_fetch(statement->resultRelation, statement->rtable))))
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  hidden_rows_of_both_sides_answered_by_their_values)
    in_function answered_changes_sql 'CASE WHEN NOT c.rb_seen AND NOT c.rb_parent_is_base THEN' 'CASE WHEN false THEN' ;;
  hidden_rows_both_sides_deleted_in_conflict)
    in_function answered_changes_sql 'CASE WHEN c.rb_gone AND c.rb_parent_is_branch THEN' 'CASE WHEN false THEN' ;;
  hidden_rows_both_sides_deleted_counted)
    in_function take_from_branch ' WHERE c.rb_answer <> '"'"''"'"'hidden'"'"''"'"'' '' ;;
  hidden_rows_inserted_shown_to_the_expressions_of_the_table)
    in_function take_from_branch 'rowbranch.computes_from_rows(e.relid)' 'false' ;;
  hidden_rows_refused_for_a_table_without_expressions)
    in_function take_from_branch 'rowbranch.computes_from_rows(e.relid)' 'true' ;;
  hidden_rows_shown_to_a_generated_column)
    in_function computes_from_rows 'a.attgenerated <> '"'"''"'"'' 'false' ;;
  hidden_rows_shown_to_a_check)
    in_function computes_from_rows 'c.contype = '"'"'c'"'"'' 'false' ;;
  hidden_rows_shown_to_the_expression_of_an_index)
    in_function computes_from_rows 'i.indexprs IS NOT NULL OR ' '' ;;
  hidden_rows_shown_to_the_predicate_of_an_index)
    in_function computes_from_rows ' OR i.indpred IS NOT NULL' '' ;;
  hidden_rows_of_the_branch_computed_under_the_path_of_the_caller)
    in_function path_over_hidden_rows 'RETURN '"'"'pg_catalog, pg_temp'"'"';' 'RETURN caller_path;' ;;
  combined_row_asked_as_the_row_of_the_giver)
    in_function answered_changes_sql 'ELSE %5$s AND %7$s END' 'ELSE %5$s AND %6$s END' ;;
  combined_row_asked_without_its_stored_columns)
    in_function answered_changes_sql ''"'"'combined to'"'"'' ''"'"'updated to'"'"'' ;;
  row_of_the_taker_not_asked_when_combined)
    in_function answered_changes_sql 'ELSE %5$s AND %7$s END' 'ELSE %7$s END' ;;
  rights_asked_by_the_columns_of_hidden_rows_given)
    in_function take_from_branch ''"'"'x.rb_seen OR x.rb_answer = '"'"''"'"'written'"'"''"'"''"'"'' ''"'"'true'"'"'' ;;
  rights_asked_by_the_columns_of_hidden_rows_taken)
    in_function count_rows_to_take 'AND %1$s), '"'"''"'"'{}'"'"''"'"')' '), '"'"''"'"'{}'"'"''"'"')' ;;
  rights_asked_by_the_columns_of_hidden_rows_of_both)
    in_function count_rows_to_take '(x.rb_parent_is_base OR cardinality(x.rb_clash) = 0 AND NOT x.rb_only_parent) AND %1$s' '(x.rb_parent_is_base AND %1$s OR cardinality(x.rb_clash) = 0 AND NOT x.rb_only_parent)' ;;
  table_with_hidden_changes_alone_left_out_of_a_merge)
    in_function take_from_branch 'WHERE asks_policies OR needed.deletes' 'WHERE needed.deletes' ;;
  combined_rows_judged_again)
    in_function combine_rows_of_the_branch 'false, true, past_policies => true' 'false, true' ;;
  rows_changed_after_the_policies_were_asked_tried_again)
    in_function take_from_branch 'IF asks_policies OR rows_held_first IS NOT NULL THEN' 'IF rows_held_first IS NOT NULL THEN' ;;
  value_tried_on_a_branch_told_right_from_wrong)
    in_function is_only_locked 'IF NOT rowbranch.may_read(tbl, caller) THEN' 'IF false THEN' ;;
  value_tried_on_a_row_the_role_could_not_delete_told_by_a_drop)
    in_function require_the_rights_to_drop 'CASE WHEN NOT rowbranch.may_read(held.relid, caller)' 'CASE WHEN false' ;;
  policies_asked_once_more_for_the_columns_a_merge_writes)
    in_function take_from_branch ''"'"'x.rb_seen OR x.rb_answer = '"'"''"'"'written'"'"''"'"''"'"'' 'rowbranch.are_seen_sql(e.relid, caller, ARRAY['"'"'x.rb_was'"'"', '"'"'x.rb_now'"'"'])' ;;
  columns_of_a_row_that_comes_into_sight_merged_without_the_rights)
    in_function take_from_branch ''"'"'x.rb_seen OR x.rb_answer = '"'"''"'"'written'"'"''"'"''"'"'' ''"'"'x.rb_seen'"'"'' ;;
  columns_of_a_row_that_comes_into_sight_taken_without_the_rights)
    in_function count_rows_to_take ''"'"'(x.rb_seen OR x.rb_answer = '"'"''"'"'written'"'"''"'"')'"'"'' ''"'"'x.rb_seen'"'"'' ;;
  hidden_row_inserted_without_the_right_told_from_one_updated)
    in_function answered_changes_sql ' OR NOT rowbranch.may_insert(tbl, caller)' '' ;;
  right_to_delete_asked_for_rows_both_sides_deleted_hidden)
    in_function take_from_branch ''"'"'x.rb_seen OR x.rb_answer = '"'"''"'"'written'"'"''"'"''"'"'' ''"'"'x.rb_seen OR x.rb_gone OR x.rb_answer = '"'"''"'"'written'"'"''"'"''"'"'' ;;
  rows_copied_under_the_path_of_the_caller)
    in_function take_from_source 'new_layer, caller, rowbranch.path_over_hidden_rows(storage.relid, caller, caller_path))' 'new_layer, caller, caller_path)' ;;
  rows_combined_under_the_path_of_the_caller)
    in_function take_from_source 'CASE WHEN rowbranch.has_index_that_looks_names_up(storage.relid) THEN rowbranch.path_over_hidden_rows(storage.relid, caller, caller_path) ELSE caller_path END' 'caller_path' ;;
  rows_combined_under_no_path_of_the_caller)
    in_function take_from_source 'CASE WHEN rowbranch.has_index_that_looks_names_up(storage.relid) THEN rowbranch.path_over_hidden_rows(storage.relid, caller, caller_path) ELSE caller_path END' 'rowbranch.path_over_hidden_rows(storage.relid, caller, caller_path)' ;;
  rows_checked_under_the_path_of_the_caller)
    in_function refuse_values_inherited_too 'rowbranch.path_over_hidden_rows(storage.relid, caller, caller_path), false, past_policies' 'caller_path, false, past_policies' ;;
  temporary_types_found_by_the_expression_of_an_index)
    in_function path_over_hidden_rows 'IF EXISTS (SELECT 1 FROM pg_type t' 'IF false AND EXISTS (SELECT 1 FROM pg_type t' ;;
  every_index_refused_beside_temporary_types)
    in_function path_over_hidden_rows ' AND rowbranch.has_index_that_looks_names_up(tbl)' '' ;;
  domains_of_an_index_passed_over)
    in_function has_index_that_looks_names_up '= '"'"'d'"'"'' '= '"'"'none'"'"'' ;;
  stored_columns_computed_again_where_rows_are_copied)
    OLD='	ExecStoreVirtualTuple(copied);
' NEW='	ExecStoreVirtualTuple(copied);
	if (layer_table->rd_att->constr != NULL && layer_table->rd_att->constr->has_generated_stored)
	{
		extern void ExecComputeStoredGenerated(ResultRelInfo *info, EState *state, TupleTableSlot *slot, CmdType command);
		ExecComputeStoredGenerated(layer_info, estate, copied, CMD_INSERT);
	}
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  copied_rows_taken_as_there_from_the_start)
    OLD='	record_superseded_version(recording, layer_table, ' NEW='	(void) (' perl -0pi -e 's/\Q$ENV{OLD}\E(.*?), true\);/$places++; "$ENV{NEW}$1);"/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  indexes_of_copied_rows_computed_by_the_owner_of_the_extension)
    OLD='SetUserIdAndSecContext(PG_GETARG_OID(3), ' NEW='SetUserIdAndSecContext(owner, ' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  key_compared_by_names_for_a_role_with_policies)
    in_function is_read_past 'rowbranch.is_policed(tbl, caller) OR ' '' ;;
  key_compared_by_names_without_the_right_to_select)
    in_function is_read_past 'NOT has_table_privilege(caller, tbl, '"'"'SELECT'"'"') OR ' '' ;;
  key_compared_by_names_without_the_right_to_insert)
    in_function is_read_past ' OR NOT has_table_privilege(caller, tbl, '"'"'INSERT'"'"')' '' ;;
  key_compared_by_names_without_the_right_to_update)
    in_function is_read_past ' OR NOT has_table_privilege(caller, tbl, '"'"'UPDATE'"'"')' '' ;;
  key_compared_by_names_without_the_right_to_delete)
    in_function is_read_past ' OR NOT has_table_privilege(caller, tbl, '"'"'DELETE'"'"')' '' ;;
  key_compared_by_names_refused_to_every_role)
    in_function refuse_a_key_compared_by_names 'IF rowbranch.is_read_past(tbl, caller)' 'IF true' ;;
  key_compared_by_names_in_the_lists_and_a_merge)
    in_function held_tables '        END IF;
        PERFORM rowbranch.refuse_a_key_compared_by_names(storage.relid, caller);
' '        END IF;
' ;;
  branch_dropped_past_a_key_compared_by_names)
    in_function held_tables 'IF call = '"'"'drop_branch'"'"' THEN' 'IF false THEN' ;;
  key_compared_by_names_where_a_branch_takes_from_its_source)
    in_function take_from_source '        PERFORM rowbranch.refuse_a_key_compared_by_names(storage.relid, caller);
' '' ;;
  key_compared_by_names_in_the_history)
    in_function history_body '    PERFORM rowbranch.refuse_a_key_compared_by_names(tbl, caller);
' '' ;;
  key_compared_by_names_where_a_row_is_resolved)
    in_function decide_between '    PERFORM rowbranch.refuse_a_key_compared_by_names(tbl, caller);
' '' ;;
  keys_beside_a_merge_not_asked_about)
    in_function take_from_branch '     CROSS JOIN LATERAL rowbranch.refuse_keys_compared_by_names_beside(e.relid, caller, merged.source, needed.deletes, needed.inserts, needed.updated)
' '' ;;
  keys_beside_a_resolved_row_not_asked_about)
    in_function take_rows_of_the_other '        PERFORM rowbranch.refuse_keys_compared_by_names_beside(tbl, caller, taker, met.deletes, met.inserts, met.updated);
' '' ;;
  key_compared_by_names_where_every_change_is_refused)
    in_function refuse_every_change 'PERFORM rowbranch.refuse_a_key_compared_by_names(storage.relid, caller);' '' ;;
  policies_of_main_asked_where_every_row_is_decided)
    in_function decide_every_row_between "PERFORM set_config('rowbranch.branch', taker, true);" '' ;;
  key_compared_by_names_where_a_child_goes_along)
    in_function children_that_go_along '            PERFORM rowbranch.refuse_a_key_compared_by_names(held.conrelid, caller);
' '' ;;
  only_a_cascade_of_a_deletion_looks_at_the_key)
    in_function refuse_keys_compared_by_names_beside 'w.change = '"'"'deleted'"'"' AND c.confdeltype <> '"'"'a'"'"'' 'w.change = '"'"'deleted'"'"' AND c.confdeltype = '"'"'c'"'"'' ;;
  only_a_cascade_of_an_update_looks_at_the_key)
    in_function refuse_keys_compared_by_names_beside 'w.change = '"'"'updated'"'"' AND c.confupdtype <> '"'"'a'"'"'' 'w.change = '"'"'updated'"'"' AND c.confupdtype = '"'"'c'"'"'' ;;
  only_a_cascade_of_an_update_goes_on)
    in_function refuse_keys_compared_by_names_beside 'c.confupdtype NOT IN ('"'"'a'"'"', '"'"'r'"'"')' 'c.confupdtype = '"'"'c'"'"'' ;;
  every_column_taken_for_changed_of_a_referenced_table)
    in_function refuse_keys_compared_by_names_beside 'rowbranch.may_set_one_of(w.relid, w.columns, c.confkey, w.fires_triggers)
             UNION ALL' 'true
             UNION ALL' ;;
  keys_the_written_row_refers_to_not_asked_about)
    in_function refuse_keys_compared_by_names_beside 'WHERE w.change = '"'"'inserted'"'"' OR w.change = '"'"'updated'"'"' AND rowbranch.may_set_one_of(w.relid, w.columns, c.conkey, w.fires_triggers)' 'WHERE false' ;;
  keys_an_updated_row_refers_to_not_asked_about)
    in_function refuse_keys_compared_by_names_beside 'WHERE w.change = '"'"'inserted'"'"' OR w.change = '"'"'updated'"'"' AND rowbranch.may_set_one_of(w.relid, w.columns, c.conkey, w.fires_triggers)' 'WHERE w.change = '"'"'inserted'"'"'' ;;
  keys_beside_a_write_refused_to_every_role)
    in_function refuse_keys_compared_by_names_beside 'WHERE rowbranch.is_read_past(a.relid, caller)' 'WHERE true' ;;
  key_not_compared_by_a_branch_without_an_action)
    in_function refuse_keys_compared_by_names_beside '(a.acts OR taker <> '"'"'main'"'"')' 'a.acts' ;;
  key_compared_on_main_without_an_action)
    in_function refuse_keys_compared_by_names_beside '(a.acts OR taker <> '"'"'main'"'"')' 'true' ;;
  key_compared_in_a_table_that_is_not_enabled)
    in_function refuse_keys_compared_by_names_beside ' AND EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.relid = a.relid)' '' ;;
  key_that_is_the_reference_passed_over)
    in_function refuse_keys_compared_by_names_beside 'ELSIF EXISTS (' 'ELSIF false AND EXISTS (' ;;
  reference_beside_the_key_taken_for_it)
    in_function refuse_keys_compared_by_names_beside 'k.attnum = ANY (rowbranch.columns_of_the_key(reached.relid))' 'true' ;;
  reference_compared_as_another_type_passed_over)
    in_function refuse_keys_compared_by_names_beside ' OR rowbranch.is_given_to_names_by(a.atttypid, k.operator)' '' ;;
  generated_columns_taken_for_unchanged)
    in_function may_set_one_of 'a.attgenerated = '"'"'s'"'"'' 'false' ;;
  triggers_of_a_row_that_followed_passed_over)
    in_function may_set_one_of 'fires_triggers AND' 'false AND' ;;
  triggers_of_the_written_row_taken_to_run)
    in_function may_set_one_of 'fires_triggers AND' 'true AND' ;;
  cast_by_names_passed_over)
    OLD='PG_RETURN_BOOL(true);' NEW='continue;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/keys.c ;;
  operator_of_a_reference_by_names_passed_over)
    OLD='PG_RETURN_BOOL(is_operator_run_by_names(operator_oid));' NEW='PG_RETURN_BOOL(false);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/keys.c ;;
  operators_by_names_passed_over)
    OLD=' && is_written_with_names(get_opcode(member->amopopr))' NEW=' && false' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/keys.c ;;
  order_and_hash_by_names_passed_over)
    OLD=' && is_written_with_names(member->amproc)' NEW=' && false' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/keys.c ;;
  order_by_names_passed_over)
    OLD=' && is_written_with_names(member->amproc)' NEW=' && get_func_nargs(member->amproc) != 2 && is_written_with_names(member->amproc)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/keys.c ;;
  hash_by_names_passed_over)
    OLD=' && is_written_with_names(member->amproc)' NEW=' && get_func_nargs(member->amproc) != 1 && is_written_with_names(member->amproc)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/keys.c ;;
  only_the_default_classes_looked_at)
    OLD='		is_found = has_family_with_names(' NEW='		is_found = (member->amopfamily == lookup_type_cache(member->amoplefttype, TYPECACHE_BTREE_OPFAMILY)->btree_opf || member->amopfamily == lookup_type_cache(member->amoplefttype, TYPECACHE_HASH_OPFAMILY)->hash_opf) &&
			has_family_with_names(' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/keys.c ;;
  functions_for_other_types_taken_for_this_one)
    OLD='(member->amoprighttype == left_type || member->amoprighttype == right_type) && ' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/keys.c ;;
  order_of_a_range_by_names_passed_over)
    OLD='if (type->rngelemtype != NULL && ' NEW='if (false && ' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/keys.c ;;
  domain_of_a_type_compared_by_names_taken)
    OLD='base_type = getBaseType(compared_type);' NEW='base_type = compared_type;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/keys.c ;;
  elements_compared_by_names_passed_over)
    OLD='return is_compared_by_names(get_element_type(compared_type));' NEW='return false;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/keys.c ;;
  subtype_compared_by_names_passed_over)
    OLD='return is_compared_by_names(get_range_subtype(compared_type));' NEW='return false;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/keys.c ;;
  range_in_a_multirange_passed_over)
    OLD='return is_compared_by_names(get_multirange_range(compared_type));' NEW='return false;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/keys.c ;;
  attributes_compared_by_names_passed_over)
    OLD='if (get_typtype(compared_type) != TYPTYPE_COMPOSITE)' NEW='if (true)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/keys.c ;;
  dropped_attribute_taken_for_a_part_of_the_key)
    OLD='!TupleDescAttr(attributes, nth)->attisdropped && ' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/keys.c ;;
  rows_a_branch_wrote_read_as_those_of_main)
    in_function read_sql "RETURN main_rows;" "RETURN array_to_string(arms || main_rows, ' UNION ALL ');" ;;
  rows_of_main_asked_for_a_null_for_each_branch)
    in_function refuse_null_at_a_pin "branch.pins_under, 'apart')" 'branch.pins_under)' ;;
  rows_of_main_asked_of_a_check_for_each_branch)
    in_function refuse_rows_that_break_a_check 'WHEN branch.layer = ANY (near_main)' 'WHEN false' ;;
  rows_of_main_not_asked_of_a_check_beside_another_branch)
    in_function refuse_rows_that_break_a_check 'WHERE %s OFFSET 0) AS rb_same' 'WHERE %s AND false OFFSET 0) AS rb_same' ;;
  rows_a_branch_reads_apart_not_asked_of_a_check)
    in_function refuse_rows_that_break_a_check "branch.pins_under, 'apart')" "branch.pins_under, 'in_main')" ;;
  rows_the_nearest_branch_wrote_not_asked_of_a_check)
    in_function refuse_rows_that_break_a_check 'WHERE l.rb_layer = %5$s' 'WHERE false AND l.rb_layer = %5$s' ;;
  rows_written_after_the_nearest_branch_not_asked_of_a_check)
    in_function refuse_rows_that_break_a_check 'h WHERE %3$s UNION' 'h WHERE false AND %3$s UNION' ;;
  check_asked_of_the_nearest_branch_ahead_of_the_others)
    in_function refuse_rows_that_break_a_check 'ORDER BY b.name LOOP' 'ORDER BY b.layer IS DISTINCT FROM layer_compared, b.name LOOP' ;;
  rows_looked_up_by_a_key_not_yet_used)
    in_function refuse_rows_that_break_a_check 'NOT i.indcheckxmin AND ' '' ;;
  rows_looked_up_by_a_key_without_overlaps)
    in_function refuse_rows_that_break_a_check ' AND NOT i.indisexclusion' '' ;;
  keys_looked_up_as_the_session_is_set)
    in_function refuse_rows_that_break_a_check ' SET enable_indexscan = on' '' ;;
  rows_of_a_transaction_open_at_the_pin_not_counted)
    in_function branches_near_main 'c.place >= p.place OR c.not_seen_by_the_next_pin <> p.xid AND NOT pg_visible_in_snapshot(c.not_seen_by_the_next_pin, p.snapshot)' 'c.place >= p.place' ;;
  values_of_a_branch_not_looked_for_in_main)
    in_function refuse_values_held_twice 'FROM rb_new WHERE rb_new.rb_in AND EXISTS' 'FROM rb_new WHERE false AND EXISTS' ;;
  values_of_a_branch_not_looked_for_among_themselves)
    in_function refuse_values_held_twice 'FROM rb_new WHERE rb_in%4$s' 'FROM rb_new WHERE false%4$s' ;;
  values_of_main_read_for_each_branch)
    in_function refuse_values_held_twice 'IF held.finds_by_the_index AND' 'IF false AND' ;;
  values_of_main_never_read_for_each_branch)
    in_function refuse_values_held_twice 'WHEN branch.layer = ANY (near_main)' 'WHEN true' ;;
  nulls_that_are_not_distinct_not_looked_for_in_main)
    in_function refuse_values_held_twice ' AND NOT i.indnullsnotdistinct' '' ;;
  values_looked_up_in_an_index_not_yet_used)
    in_function refuse_values_held_twice 'NOT i.indcheckxmin AND ' '' ;;
  values_of_main_wrapped_in_the_predicate)
    in_function refuse_values_held_twice 'rowbranch.held_values_sql(held_by, false)' 'rowbranch.held_values_sql(held_by, true)' ;;
  expression_of_a_partial_index_looked_up_in_main)
    in_function refuse_values_held_twice ' AND (i.indpred IS NULL OR i.indexprs IS NULL)' '' ;;
  function_of_a_user_computed_by_a_lookup)
    in_function refuse_values_held_twice "'pg_proc'::regclass, " '' ;;
  operator_of_a_user_computed_by_a_lookup)
    in_function refuse_values_held_twice "'pg_operator'::regclass, " '' ;;
  domain_of_a_user_computed_by_a_lookup)
    in_function refuse_values_held_twice ", 'pg_type'::regclass" '' ;;
  lookups_left_to_the_settings_of_the_session)
    in_function refuse_values_held_twice ' SET enable_indexscan = on' '' ;;
  lookups_beside_the_joins_of_the_session)
    in_function refuse_values_held_twice ' SET enable_nestloop = on' '' ;;
  rows_written_by_the_transaction_of_the_branch_counted)
    in_function branches_near_main 'c.not_seen_by_the_next_pin <> p.xid AND ' '' ;;
  many_rows_apart_looked_up)
    in_function branches_near_main 'rows_worth_a_lookup constant integer := 8' 'rows_worth_a_lookup constant integer := 0' ;;
  small_table_looked_up)
    in_function branches_near_main 'integer := 5000' 'integer := 0' ;;
  rows_changed_in_main_not_counted)
    in_function branches_near_main 'p.held + coalesce' 'coalesce' ;;
  rows_of_a_branch_not_counted)
    in_function branches_near_main 'b.layer || b.layers_under' 'b.layers_under' ;;
  rows_of_a_parent_not_counted)
    in_function branches_near_main 'b.layer || b.layers_under' 'ARRAY[b.layer]' ;;
  own_rows_locked_after_the_copies)
    OLD='locks_own_rows && reach_is_read && !is_one_row;' NEW='false;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  own_rows_locked_after_the_copies_of_an_upsert)
    OLD='is_one_row ? CLAIM_GIVEN : CLAIM_GIVEN_WITH_OWN_ROWS' NEW='CLAIM_GIVEN' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  own_rows_met_by_a_value_locked_after_the_copies)
    OLD='is_one_row ? CLAIM_GIVEN_VALUES : CLAIM_GIVEN_VALUES_WITH_OWN_ROWS' NEW='CLAIM_GIVEN_VALUES' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  given_rows_claimed_in_another_order)
    OLD='rb_inherited ORDER BY %11$s' NEW='rb_inherited ORDER BY %11$s DESC' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  rows_claimed_in_the_order_they_are_found)
    OLD='	if (!is_one_row)
		take_rows_in_key_order' NEW='	if (false)
		take_rows_in_key_order' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  own_rows_copied_over)
    OLD='written.pins_under), key_columns,
                  CASE WHEN with_own_rows THEN is_own_row ELSE '"'"'false'"'"' END' NEW='written.pins_under), key_columns,
                  CASE WHEN with_own_rows THEN '"'"'false'"'"' ELSE '"'"'false'"'"' END' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  own_deleted_rows_not_claimed)
    OLD='AS rb_read WHERE rb_read.rb_layer = %s AND %s' NEW='AS rb_read WHERE NOT rb_read.rb_dead AND rb_read.rb_layer = %s AND %s' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  claims_wait_where_the_lock_does_not)
    OLD='row_mark->strength >= LCS_FORNOKEYUPDATE && row_mark->waitPolicy == LockWaitBlock &&' NEW='row_mark->strength >= LCS_FORNOKEYUPDATE &&' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  own_rows_read_for_a_merge_that_only_adds)
    OLD='	bool		changes_a_matched_row = false;' NEW='	bool		changes_a_matched_row = true;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  keys_a_trigger_changes_not_taken)
    OLD='event.old_row != NULL && changes_a_key(&event, returned)' NEW='false && changes_a_key(&event, returned)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  columns_that_are_not_of_a_key_taken_as_keys)
    OLD='bms_overlap(rowbranch_columns_of_the_table(assigned), RelationGetIndexAttrBitmap(table, INDEX_ATTR_BITMAP_KEY))' NEW='true' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  one_row_claimed_with_the_own_rows)
    OLD='locks_own_rows && reach_is_read && !is_one_row;' NEW='locks_own_rows && reach_is_read;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  one_given_row_claimed_with_the_own_rows)
    OLD='is_one_row ? CLAIM_GIVEN : CLAIM_GIVEN_WITH_OWN_ROWS' NEW='CLAIM_GIVEN_WITH_OWN_ROWS' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  row_written_where_its_key_was_taken)
    OLD='	take_the_key_at(*(ItemPointer) DatumGetPointer(found_at), writer->resultRelInfo, rows->state);' NEW='	(void) table_tuple_lock(writer->resultRelInfo->ri_RelationDesc, (ItemPointer) DatumGetPointer(found_at), rows->state->es_snapshot, ExecGetTriggerOldSlot(rows->state, writer->resultRelInfo), rows->state->es_output_cid, LockTupleExclusive, LockWaitBlock, TUPLE_LOCK_FLAG_FIND_LAST_VERSION, &(TM_FailureData) {0});' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  rows_a_merge_leaves_claimed)
    OLD='	if (leaves_own_rows)
		leave_own_rows_no_action_changes(claimed_rows, write);' NEW='	(void) leave_own_rows_no_action_changes;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  row_that_changes_not_preferred)
    OLD='	if (leaves_own_rows)
		prefer_a_row_that_changes(claimed_rows);' NEW='	(void) prefer_a_row_that_changes;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  rows_a_merge_always_changes_sorted_by_that)
    OLD='return action->qual != NULL || action->commandType == CMD_NOTHING;' NEW='return true;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  volatile_conditions_of_actions_read_by_the_claim)
    OLD='if (contain_volatile_functions(action->qual) || read_again_walker(action->qual, NULL))' NEW='if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  keys_shared_until_the_rows_are_written)
    OLD='if (takes_keys_of_the_rows_of(claim, estate))' NEW='if (false && takes_keys_of_the_rows_of(claim, estate))' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  keys_shared_where_a_row_leaves_its_key)
    OLD=' || is_write_marked(&writer->ps, estate, CMD_UPDATE, MOVED_MARK)' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  keys_taken_for_the_write_of_the_statement_alone)
    OLD='if (outerPlanState(of_a_with_query) == rows)' NEW='if (false && of_a_with_query != NULL)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  key_a_trigger_gave_up_refused)
    in_function layer_write_sql ' WHERE NOT rb_met.has_left' '' ;;
  value_a_trigger_gave_up_refused)
    in_function free_values_sql ' AS rb_met(has_left) WHERE NOT rb_met.has_left' ' AS rb_met(has_left)' ;;
  range_a_trigger_gave_up_refused)
    in_function free_values_sql ' AS rb_met(given, existing, has_left) WHERE NOT rb_met.has_left LIMIT 1' ' AS rb_met(given, existing, has_left) LIMIT 1' ;;
  value_of_an_expression_that_a_trigger_gave_up_refused)
    in_function free_values_sql " AS rb_met(given, existing, has_left) WHERE NOT rb_met.has_left' ELSE" " AS rb_met(given, existing, has_left)' ELSE" ;;
  row_that_never_left_taken_for_one_that_did)
    OLD='	PG_RETURN_BOOL(is_in_the_layer);' NEW='	PG_RETURN_BOOL(true);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rekey.c ;;
  row_inserted_ahead_of_what_its_trigger_wrote)
    OLD='		rowbranch_go_behind_the_triggers();' NEW='		(void) rowbranch_go_behind_the_triggers;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  hidden_row_put_in_the_way_taken_for_one_that_left)
    OLD='			is_there = is_there || !rowbranch_is_of_a_hidden_row(layer, &found->tts_tid);' NEW='			is_there = true;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rekey.c ;;
  row_added_by_a_merge_ahead_of_what_its_trigger_wrote)
    OLD='	if ((rows != each_row_under_its_own_command && rows != each_added_row_under_its_own_command) ||' NEW='	if (rows != each_row_under_its_own_command ||' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  row_an_upsert_wrote_updated_by_it_again)
    OLD='	if ((rows != each_row_under_its_own_command && rows != each_added_row_under_its_own_command) ||' NEW='	if (rows == NULL ||' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  key_another_session_gives_up_not_waited_for)
    OLD='	while (!(is_in_the_layer = has_a_row_now(layer, key, sought, &deleted_by)) && TransactionIdIsValid(deleted_by))
		XactLockTableWait(deleted_by, NULL, NULL, XLTW_None);' NEW='	is_in_the_layer = has_a_row_now(layer, key, sought, &deleted_by);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rekey.c ;;
  key_another_session_gives_up_taken_before_its_commit)
    OLD='		if (!TransactionIdIsValid(as_it_stands.xmin))' NEW='		if (rowbranch_is_dead(found) || !TransactionIdIsValid(as_it_stands.xmin))' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rekey.c ;;
  key_another_session_only_locked_waited_for)
    OLD='		else if (rowbranch_is_dead(found))' NEW='		else' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rekey.c ;;
  layer_asked_about_by_a_statement_that_writes_elsewhere)
    OLD='	if (writer == NULL ? !rowbranch_writes_are_copies || !rowbranch_is_layer(layer_oid) :' NEW='	if (writer == NULL ? false :' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rekey.c ;;
  layer_asked_about_with_a_value_of_no_key)
    OLD=' || PG_ARGISNULL(position + 1) ||
			get_fn_expr_argtype(fcinfo->flinfo, position + 1) != get_atttype(layer_oid, key->rd_index->indkey.values[position]))' NEW=')' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rekey.c ;;
  layer_of_another_branch_asked_about)
    OLD=' || !rowbranch_writes_the_branch_at(PG_GETARG_INT32(1))' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rekey.c ;;
  key_a_trigger_gave_not_answered_for)
    OLD='			bring_in_rows_met(&event, given, stated);' NEW='			(void) bring_in_rows_met;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  row_brought_in_after_the_command_that_updates_it)
    OLD='		writer->ps.state->es_output_cid = GetCurrentCommandId(true);' NEW='		(void) 0;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  row_of_the_upsert_updated_after_one_brought_in)
    OLD='		rowbranch_go_back_to_the_statement();' NEW='		(void) rowbranch_go_back_to_the_statement;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  row_the_trigger_gave_the_value_updated)
    OLD='|= !answers_with_a_row_there;' NEW='|= true;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  key_a_trigger_gave_beside_a_value_refused)
    OLD='	appendStringInfo(&mark, " %u", primary_key_index_of(layer_written_by(layer_write)));' NEW='	if (met->is_the_key)
		appendStringInfo(&mark, " %u", primary_key_index_of(layer_written_by(layer_write)));' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  deleted_row_at_the_key_taken_for_the_one_met)
    OLD='&no_row, list_make1_oid(index_oid)))
			answers_with_a_row_there' NEW='&no_row, answered_for))
			answers_with_a_row_there' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  generated_value_of_a_changed_row_not_computed)
    OLD='columns->constr->has_generated_stored)
		' NEW='false)
		' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  generated_value_taken_for_unchanged)
    OLD=' || column->attgenerated)' NEW=')' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  row_a_trigger_put_inside_a_predicate_taken_for_unchanged)
    OLD='	pull_varattnos((Node *) index->ii_Predicate, 1, &read);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  value_of_an_expression_a_trigger_changed_taken_for_unchanged)
    OLD='	pull_varattnos((Node *) index->ii_Expressions, 1, &read);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  rows_met_read_for_a_column_no_index_reads)
    OLD='		if (column == NULL || column->attgenerated)' NEW='		if (column == NULL || column->attgenerated || index->ii_Expressions != NIL)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  value_a_trigger_gave_compared_under_the_collation_of_the_column)
    in_function rows_met_sql 'WHERE c.oid = i.indcollation[k - 1]' 'WHERE false' ;;
  enum_a_trigger_gave_compared_by_a_bare_operator)
    in_function rows_met_sql "WHEN 'pg_catalog.=(anyenum, anyenum)'::regoperator THEN" 'WHEN 0 THEN' ;;
  missing_values_a_trigger_gave_compared_as_different)
    in_function rows_met_sql 'WHEN i.indnullsnotdistinct' 'WHEN false' ;;
  rows_brought_in_under_the_policies_of_the_role)
    OLD='path_of_the_caller, caller, READS_PAST_RIGHTS);' NEW='path_of_the_caller, caller, READS_AS_THE_ROLE);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  rows_brought_in_with_the_rights_of_the_role)
    OLD='path_of_the_caller, caller, READS_PAST_RIGHTS);' NEW='path_of_the_caller, caller, READS_PAST_POLICIES);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  rows_brought_in_under_another_search_path)
    OLD='			bring_in_rows_met_under(index_oid, event);
' NEW='			int			settings_level = NewGUCNestLevel();

			RestrictSearchPath();
			bring_in_rows_met_under(index_oid, event);
			AtEOXact_GUC(false, settings_level);
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  hidden_row_a_trigger_key_meets_brought_in)
    OLD='writing_role, true) != RLS_ENABLED)' NEW='writing_role, true) != RLS_ENABLED || true)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  rows_a_trigger_key_meets_read_under_the_path_of_the_caller)
    OLD='		(void) set_config_option("search_path", "pg_catalog, pg_temp", PGC_USERSET, PGC_S_SESSION, GUC_ACTION_SAVE, true, 0, false);' NEW='		(void) 0;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  other_enum_a_trigger_gives_met_by_the_bare_operator)
    in_function rows_met_sql "WHEN 'pg_catalog.<>(anyenum, anyenum)'::regoperator THEN" 'WHEN 0 THEN' ;;
  row_the_policies_show_put_in_the_way)
    OLD='if (DatumGetBool(values[0]))' NEW='if (false && DatumGetBool(values[0]))' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  virtual_column_of_a_hidden_row_computed)
    in_function rows_met_sql "a.attisdropped OR a.attgenerated = 'v'" 'a.attisdropped' ;;
  dropped_column_of_a_hidden_row_read)
    in_function rows_met_sql 'a.attisdropped OR a.attgenerated' 'a.attgenerated' ;;
  policy_that_hides_what_a_trigger_key_meets_not_named)
    OLD=' || hidden->refused_by == ASK_THE_POLICIES)' NEW=')' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden.c ;;
  rows_a_trigger_key_meets_put_to_the_policies_of_the_caller)
    OLD='			rowbranch_ask_the_policies_about(asked_about);' NEW='			rowbranch_ask_the_policies_about(caller);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  owner_of_the_view_not_taken_for_the_role_that_inserts)
    OLD='rowbranch_role_that_inserts(writer, RelationGetRelid(event->table));' NEW='GetUserId();' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  role_that_inserts_read_from_an_entry_without_privileges)
    OLD='holder->perminfoindex == 0 || ' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  rows_of_the_branch_claimed_with_the_rows_met)
    OLD=' && !is_marked(rt_fetch(locked_index, query->rtable), ONLY_INHERITED_MARK);' NEW=';' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  rows_of_the_branch_locked_with_the_rows_met)
    OLD='	if (is_marked(locked, ONLY_INHERITED_MARK))' NEW='	if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  read_kept_for_another_role)
    OLD='source->rewriteRoleId == GetUserId() && ' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  read_kept_for_columns_there_were)
    OLD='	if (kept->plan != NULL && !rowbranch_is_plan_for_now(kept->plan))' NEW='	if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  rows_no_action_of_a_merge_changes_locked_as_they_are_read)
    OLD='	if (is_chosen)
' NEW='	if (true)
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  keys_taken_to_do_nothing)
    OLD='		if (action->mas_action->commandType == CMD_NOTHING)
			continue;
		if (!may' NEW='		if (action->mas_action->commandType != CMD_NOTHING && !may' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  keys_of_matched_rows_not_taken_by_a_merge)
    OLD='		is_for_every_row &= take_keys_as_actions_are_chosen(written->ri_MergeActions[MERGE_WHEN_MATCHED], written, estate);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  keys_of_rows_without_a_source_not_taken_by_a_merge)
    OLD='		is_for_every_row &= take_keys_as_actions_are_chosen(written->ri_MergeActions[MERGE_WHEN_NOT_MATCHED_BY_SOURCE], written, estate);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  keys_of_every_row_a_merge_changes_taken)
    OLD='		if (!may_take_a_row_off_its_key(action->mas_action, written, estate))' NEW='		if (false && !may_take_a_row_off_its_key(action->mas_action, written, estate))' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  rows_of_a_merge_held_as_if_each_gave_up_its_key)
    OLD='	if (is_for_every_row)
' NEW='	if (true)
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  rows_of_a_merge_held_as_if_one_was_left_alone)
    OLD='		if (action->mas_action->commandType == CMD_NOTHING)
			continue;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  keys_an_action_of_a_merge_assigns_not_taken)
    OLD='	foreach_int(attno, action->updateColnos)
		assigned = bms_add_member(assigned, attno - FirstLowInvalidHeapAttributeNumber);
' NEW='	foreach_int(attno, action->updateColnos)
	{
		if (attno == LAYER_DEAD_ATTNO)
			assigned = bms_add_member(assigned, attno - FirstLowInvalidHeapAttributeNumber);
	}
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  generated_keys_a_merge_changes_not_taken)
    OLD='bms_copy(ExecGetExtraUpdatedCols(written, estate))' NEW='NULL' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  keys_of_rows_a_merge_deletes_not_taken)
    OLD='	return bms_is_member(LAYER_DEAD_ATTNO - FirstLowInvalidHeapAttributeNumber, assigned) || has_a_column_of_a_key(assigned, written);' NEW='	return has_a_column_of_a_key(assigned, written);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  rows_with_a_source_locked_as_without_one)
    OLD='	leave_own_rows_with_a_source(given_rows_of(castNode(Query, claim->ctequery)), is_without_source);' NEW='	(void) leave_own_rows_with_a_source;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  rows_with_a_source_left_to_the_first_claim)
    OLD='	reach->jointree = makeFromExpr(list_make1(with_source), reaches_every_row ? NULL : (Node *) make_orclause(conditions));' NEW='	reach->jointree = makeFromExpr(list_make1(with_source),
								   make_and_qual(copyObject((Node *) is_without_source), reaches_every_row ? NULL : (Node *) make_orclause(conditions)));' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  keys_not_taken_by_a_merge_that_adds)
    OLD='	if (writer->operation == CMD_MERGE)
	{
		is_for_every_row' NEW='	if (writer->operation == CMD_MERGE && rows->ExecProcNode == each_added_row_under_its_own_command)
		return;
	if (writer->operation == CMD_MERGE)
	{
		is_for_every_row' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  keys_of_rows_an_insert_meets_taken)
    OLD='	write->rteperminfos = lappend(write->rteperminfos, layer_permission);
	target = rt_fetch(target_index, write->rtable);' NEW='	if (write->commandType == CMD_INSERT && (write->onConflict == NULL || write->onConflict->action != ONCONFLICT_UPDATE))
		layer_permission->updatedCols = bms_copy(layer_permission->insertedCols);
	write->rteperminfos = lappend(write->rteperminfos, layer_permission);
	target = rt_fetch(target_index, write->rtable);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  generated_keys_of_rows_an_insert_meets_taken)
    OLD='	written->ri_extraUpdatedCols_valid = true;' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  generated_columns_of_a_row_an_insert_puts_back_left)
    OLD='	write->rteperminfos = lappend(write->rteperminfos, layer_permission);
	target = rt_fetch(target_index, write->rtable);' NEW='	if (write->commandType == CMD_INSERT && (write->onConflict == NULL || write->onConflict->action != ONCONFLICT_UPDATE))
		layer_permission->updatedCols = bms_make_singleton(LAYER_DEAD_ATTNO - FirstLowInvalidHeapAttributeNumber);
	write->rteperminfos = lappend(write->rteperminfos, layer_permission);
	target = rt_fetch(target_index, write->rtable);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  own_rows_of_a_cursor_locked_as_they_are_fetched)
    perl -0pi -e 's/(\n\} RouteContext;.*?RouteContext context = \{)NIL(\};.*?bool\t\tlocks_every_row = )/$places++; "\n\tbool\t\tis_of_a_cursor;$1.is_of_a_cursor = (cursor_options & CURSOR_OPT_FAST_PLAN) != 0$2!context->is_of_a_cursor && "/gse; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  source_read_again_for_every_row_that_waited)
    OLD='if (source_state->columns != NIL)' NEW='if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/recheck.c ;;
  value_of_a_subquery_taken_for_one_of_a_joined_row)
    OLD='!bms_overlap(plan->extParam, values_of_joined_rows)' NEW='bms_membership(plan->extParam) != BMS_MULTIPLE' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/recheck.c ;;
  volatile_condition_of_a_source_not_asked_again)
    OLD='!asks_again && ' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/recheck.c ;;
  volatile_function_in_a_subquery_of_a_condition_not_seen)
    OLD='return calls_a_volatile_function((Node *) &all_but_its_values)' NEW='return (!statement->hasSubLinks && calls_a_volatile_function((Node *) &all_but_its_values))' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/recheck.c ;;
  volatile_default_of_an_argument_not_seen)
    OLD=' || volatile_default_walker(node, NULL)' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/recheck.c ;;
  volatile_condition_of_a_subquery_in_from_not_seen)
    OLD='(Node *) &all_but_its_values' NEW='(Node *) statement->jointree' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/recheck.c ;;
  volatile_condition_of_a_subquery_among_the_values_not_seen)
    OLD=' || volatile_condition_walker((Node *) values, NULL)' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/recheck.c ;;
  volatile_function_among_the_values_taken_for_a_condition)
    OLD='(Node *) &all_but_its_values' NEW='(Node *) statement' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/recheck.c ;;
  expression_over_a_source_taken_for_a_column)
    OLD='if (!IsA(read, Var) || read->varnosyn != source)' NEW='if (!IsA(read, Var))' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/recheck.c ;;
  source_row_given_to_the_first_joined_row_only)
    OLD='		recheck->relsubs_done[source - 1] = recheck->relsubs_blocked[source - 1];' NEW='		(void) source;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/recheck.c ;;
  source_row_of_an_earlier_wait_given_again)
    OLD='	joined_row = ExecGetJunkAttribute(recheck->origslot, mark->wholeAttNo, &is_null);
' NEW='	joined_row = ExecGetJunkAttribute(recheck->origslot, mark->wholeAttNo, &is_null);
	if (!is_null)
	{
		static HeapTupleHeader earlier;

		if (earlier == NULL)
		{
			MemoryContext caller = MemoryContextSwitchTo(TopMemoryContext);

			earlier = DatumGetHeapTupleHeaderCopy(joined_row);
			MemoryContextSwitchTo(caller);
		}
		joined_row = PointerGetDatum(earlier);
	}
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/recheck.c ;;
  key_of_a_merge_refused_in_a_condition_of_the_plan)
    OLD='		refuse_a_taken_key_as_the_row_is_set(merge->onConflict);' NEW='		(void) refuse_a_taken_key_as_the_row_is_set;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  key_another_row_took_written_over_by_a_merge)
    OLD='	tombstone_flag->expr = (Expr *) revives_or_refuses;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  history_opened_for_every_row_of_a_statement)
    OLD='	rowbranch_recordings = &recordings;
' NEW='	rowbranch_recordings = NULL;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  history_opened_for_every_row_of_a_copy)
    OLD='	rowbranch_recordings = &recordings;
' NEW='	rowbranch_recordings = NULL;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  history_left_open_after_a_statement)
    OLD='		rowbranch_close_recordings(&recordings);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  history_left_open_after_a_copy)
    OLD='		rowbranch_close_recordings(&recordings);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  history_left_open_after_a_truncate)
    OLD='	close_recording(recording);
	ExecDropSingleTupleTableSlot(row);
' NEW='	ExecDropSingleTupleTableSlot(row);
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  history_left_open_after_rows_are_copied)
    OLD='	close_recording(recording);
	AtEOXact_GUC(' NEW='	AtEOXact_GUC(' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  history_left_open_as_a_cursor_opens)
    OLD='		AfterTriggerEndQuery(estate);
		rowbranch_close_recordings(&recordings);
' NEW='		AfterTriggerEndQuery(estate);
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  history_left_open_by_a_row_outside_of_a_statement)
    OLD='	if (rowbranch_recordings == NULL)
		close_recording(recording);
' NEW='	(void) recording;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  history_opened_by_a_cursor_kept_for_the_statement_around_it)
    OLD='		rowbranch_fire_after_triggers(estate);
' NEW='		AfterTriggerEndQuery(estate);
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  history_opened_by_a_nested_statement_kept_for_the_one_around_it)
    OLD='	rowbranch_recordings = &recordings;
' NEW='	if (rowbranch_recordings == NULL)
		rowbranch_recordings = &recordings;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  history_taken_as_open_after_a_statement_failed)
    OLD='	}
	PG_FINALLY();
	{
		rowbranch_end_asking(&asked);
		rowbranch_recordings = recordings.outer;
' NEW='		rowbranch_recordings = recordings.outer;
	}
	PG_FINALLY();
	{
		rowbranch_end_asking(&asked);
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  history_taken_as_open_after_a_cursor_failed)
    OLD='	}
	PG_FINALLY();
	{
		rowbranch_recordings = recordings.outer;
	}
' NEW='		rowbranch_recordings = recordings.outer;
	}
	PG_FINALLY();
	{
	}
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  history_held_open_through_ddl_between_two_rows)
    OLD='	rowbranch_close_every_recording();
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  history_held_open_through_ddl_further_down)
    OLD='recordings != NULL; recordings = recordings->outer)' NEW='recordings != NULL; recordings = NULL)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  history_closed_as_if_the_subtransaction_had_opened_it)
    OLD='	CurrentResourceOwner = recording->owner;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  history_of_one_table_taken_for_that_of_another)
    OLD='		if (recording->trigger_oid == trigger->tgoid)
' NEW='		if (recording->trigger_oid != InvalidOid)
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  history_opened_in_the_memory_of_a_row)
    OLD='MemoryContextSwitchTo(rowbranch_recordings->lasting);' NEW='MemoryContextSwitchTo(CurrentMemoryContext);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  last_record_looked_up_in_the_memory_of_a_row)
    OLD='MemoryContextSwitchTo(recording->estate->es_query_cxt);' NEW='CurrentMemoryContext;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  index_of_a_history_pinned_between_two_rows)
    OLD='	index_rescan(recording->lookup, NULL, recording->key_count, NULL, 0);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  record_of_a_history_pinned_between_two_rows)
    OLD='	ExecClearTuple(candidate);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  history_closed_while_a_row_is_recorded)
    OLD='	recording->is_in_use = true;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  values_computed_for_a_record_kept_to_the_end_of_the_statement)
    OLD='	ResetPerTupleExprContext(recording->estate);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  index_built_in_parallel_asks_as_of_now)
    OLD=' && IsolationUsesXactSnapshot() && !IsInParallelMode();' NEW=' && IsolationUsesXactSnapshot();' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  unique_values_of_a_domain_over_a_domain_not_held)
    OLD='is_known = is_known_type(held->typbasetype, of_an_extension_too);' NEW='is_known = get_typtype(held->typbasetype) != TYPTYPE_DOMAIN && is_known_type(held->typbasetype, of_an_extension_too);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  tag_goes_by_the_tables_of_an_older_snapshot)
    in_function create_tag 'taken.tables_enabled' 'ARRAY(SELECT e.relid FROM rowbranch.enabled e)' ;;
  tag_at_an_older_pin_goes_by_the_tables_of_now)
    OLD='*tables_enabled = tables_enabled_in_the_snapshot();' NEW='{PushActiveSnapshot(GetLatestSnapshot()); *tables_enabled = tables_enabled_in_the_snapshot(); PopActiveSnapshot();}' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/pins.c ;;
  question_of_a_value_looked_up_by_an_older_snapshot)
    OLD='PushActiveSnapshot(GetLatestSnapshot());' NEW='PushActiveSnapshot(GetActiveSnapshot());' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/deferred.c ;;
  truncate_copies_the_rows_it_deletes)
    OLD='	if (rowbranch_rows_are_truncated)
		mark_as_deleted(claim);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  claim_computes_stored_columns)
    OLD='	written->ri_NumGeneratedNeededI = 1;
' NEW='	written->ri_GeneratedExprsI = NULL;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  stored_columns_left_out_of_a_claim)
    OLD='	for (int attno = -1; (attno = bms_next_member(stored, attno)) >= 0;)' NEW='	for (int attno = -1; false && (attno = bms_next_member(stored, attno)) >= 0;)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  delete_computes_stored_columns)
    OLD='		compute_no_generated_column_of_a_deleted_row(writer->resultRelInfo, estate);' NEW='		(void) compute_no_generated_column_of_a_deleted_row;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  stored_columns_put_last_in_a_claim)
    OLD='		while (place < list_length(claim->targetList) && list_nth_node(TargetEntry, claim->targetList, place)->resno < carried->resno)' NEW='		while (place < list_length(claim->targetList))' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  constraint_of_a_domain_validated_for_the_relation_beside)
    OLD=" || alter->subtype == 'V'" NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  change_of_a_domain_not_kept)
    OLD='	raised = run_apart(&rewrite, NIL, true);
	if (raised == NULL)
		return;
	name_the_table(raised);' NEW='	raised = run_apart(&rewrite, NIL, false);
	if (raised == NULL)
		return;
	name_the_table(raised);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  row_beside_a_table_refused_for_the_relation_beside_it)
    OLD='	name_the_table(raised);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  relation_beside_a_table_looked_for_in_the_whole_message)
    OLD='is_about_a_row ? raised->table_name : raised->message' NEW='raised->message' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  schema_of_a_refused_domain_is_that_of_the_relation_beside)
    OLD='			raised->schema_name = get_namespace_name(get_rel_namespace(table_oid));
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  table_of_a_refused_domain_is_the_relation_beside)
    OLD='			raised->table_name = table_name;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  type_that_holds_a_domain_refused_for_a_row)
    OLD='		if (is_about_a_row)
' NEW='		if (true)
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  table_named_like_a_history_named_for_another)
    OLD='rowbranch_is_enabled_table(table_oid) ? get_rel_name(table_oid) : NULL' NEW='get_rel_name(table_oid)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  name_of_a_relation_beside_found_inside_another_name)
    OLD='			if (named > naming && (isalnum((unsigned char) named[-1]) || named[-1] == '\''_'\''))
				continue;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  name_of_a_relation_beside_looked_for_at_the_first_place)
    OLD='named != NULL; named = strstr(named + 1, beside->prefix))' NEW='named != NULL; named = NULL)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  name_of_a_relation_beside_taken_from_any_text)
    OLD='			if (!is_about_a_row && digits[strspn(digits, "0123456789")] != '\''.'\'')
				continue;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  name_of_a_relation_beside_taken_from_an_error_of_another_kind)
    OLD='	if (!is_about_a_row && raised->sqlerrcode != ERRCODE_FEATURE_NOT_SUPPORTED)
		return;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  row_of_another_schema_told_as_one_beside_a_table)
    OLD=' || strcmp(raised->schema_name, "rowbranch_storage") != 0))' NEW='))' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  error_with_a_schema_taken_for_one_with_a_table)
    OLD='is_about_a_row = raised->table_name != NULL;' NEW='is_about_a_row = raised->schema_name != NULL;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  error_with_a_table_taken_for_one_with_a_schema)
    OLD='raised->schema_name == NULL || strcmp(' NEW='strcmp(' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  history_of_a_branch_told_as_that_of_main)
    OLD='"A branch has or had such a row."' NEW='"The history kept since the table was enabled has such a row, whether or not a branch or a tag still reads it."' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  child_of_an_enabled_table_let_through)
    OLD='has_a_layer(parent_oid) ? parent_oid : InvalidOid' NEW='InvalidOid' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  enabled_table_made_a_partition)
    OLD='get_rel_relkind(parent_oid) == RELKIND_PARTITIONED_TABLE && has_a_layer(child_oid)' NEW='false' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  enabled_table_refused_as_a_child)
    OLD='get_rel_relkind(parent_oid) == RELKIND_PARTITIONED_TABLE && has_a_layer(child_oid)' NEW='has_a_layer(child_oid)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  child_of_another_parent_kept_from_leaving)
    OLD='is_found = ((Form_pg_inherits) GETSTRUCT(link))->inhparent == parent_oid;' NEW='is_found = true;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  statement_that_loads_the_library_not_asked)
    OLD='rowbranch_refuse_tables_joined_ahead_of_the_library();' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/columns.c ;;
  every_statement_asked_as_the_one_that_loads_the_library)
    OLD='if (statement_that_loaded_the_library != GetCurrentStatementStartTimestamp())' NEW='if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  child_there_before_the_library_refused)
    OLD='if (TransactionIdIsCurrentTransactionId(HeapTupleHeaderGetXmin(link->t_data)))' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  link_made_in_a_subtransaction_let_through)
    OLD='TransactionIdIsCurrentTransactionId(HeapTupleHeaderGetXmin(link->t_data))' NEW='TransactionIdEquals(HeapTupleHeaderGetXmin(link->t_data), GetTopTransactionIdIfAny())' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  child_kept_from_leaving_an_enabled_table)
    OLD='OidIsValid(enabled_oid) && inherits_from(child_oid, parent_oid)' NEW='OidIsValid(enabled_oid)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  gate_run_twice_with_event_triggers_on)
    OLD='(!event_triggers || !IsUnderPostmaster) && ' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/stand_in.c ;;
  gate_left_out_in_single_user_mode)
    OLD='(!event_triggers || !IsUnderPostmaster)' NEW='!event_triggers' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/stand_in.c ;;
  statement_that_fires_no_event_trigger_stood_in_for)
    OLD=' && command_tag_event_trigger_ok(CreateCommandTag(statement))' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/stand_in.c ;;
  comment_on_a_shared_object_stood_in_for)
    OLD='IsA(statement, CommentStmt)' NEW='false' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/stand_in.c ;;
  grant_on_a_shared_object_stood_in_for)
    OLD='IsA(statement, GrantStmt))' NEW='false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/stand_in.c ;;
  partition_taken_off_asked_as_a_new_key_without_event_triggers)
    OLD='rowbranch_run_the_gate_behind(statement);' NEW='rowbranch_run_the_gate_behind(statement ? (Node *) makeNode(CommentStmt) : NULL);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/stand_in.c ;;
  statement_in_another_taken_for_the_outer_one)
    OLD='	rowbranch_standing_in = NULL;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/stand_in.c ;;
  gate_run_while_the_extension_is_created)
    OLD='	if (!HeapTupleIsValid(gate))
		return false;' NEW='	if (!HeapTupleIsValid(gate))
		return true;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/stand_in.c ;;
  gate_disabled_by_name_run)
    OLD='((Form_pg_event_trigger) GETSTRUCT(gate))->evtenabled != TRIGGER_DISABLED' NEW='true' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/stand_in.c ;;
  gate_run_for_a_part_of_a_statement)
    OLD='	if (context != PROCESS_UTILITY_SUBCOMMAND)
		rowbranch_begin' NEW='	if (true)
		rowbranch_begin' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  gate_left_out_without_event_triggers)
    OLD='if (rowbranch_standing_in == &stand_in)' NEW='if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  statement_in_another_ends_the_standing_in)
    OLD='rowbranch_standing_in = standing_in_in_the_caller;' NEW='(void) standing_in_in_the_caller;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  table_rewritten_without_event_triggers)
    OLD='if (OidIsValid(table_oid))
			rowbranch_keep' NEW='if (false)
			rowbranch_keep' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/stand_in.c ;;
  storage_heard_of)
    OLD='if (!rowbranch_is_keeping_in_step() || !rowbranch_is_about_the_storage(statement))' NEW='if (true)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/stand_in.c ;;
  storage_heard_of_as_it_is_rewritten)
    OLD='	rowbranch_quiet_event_triggers();
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  storage_rewritten_with_nobody_standing_in)
    OLD='	if (rowbranch_is_keeping_in_step())
		rowbranch_standing_in = &stand_in;
' NEW='	(void) stand_in;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  storage_altered_by_hand_taken_for_a_statement)
    OLD='	if (rowbranch_is_keeping_in_step())
		rowbranch_standing_in' NEW='	if (true)
		rowbranch_standing_in' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  view_of_a_branch_heard_of)
    OLD='strcmp(relation->schemaname, "rowbranch") == 0' NEW='false' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/stand_in.c ;;
  statement_of_a_function_not_heard_of)
    OLD='|| !rowbranch_is_about_the_storage(statement))' NEW='|| false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/stand_in.c ;;
  own_statement_about_the_storage_not_heard_of)
    OLD='if (!rowbranch_is_keeping_in_step() || ' NEW='if (' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/stand_in.c ;;
  storage_dropped_without_event_triggers)
    OLD='if (RELKIND_HAS_STORAGE(get_rel_relkind(table_oid)))' NEW='if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/stand_in.c ;;
  table_dropped_with_its_storage_refused_without_event_triggers)
    OLD='if (RELKIND_HAS_STORAGE(get_rel_relkind(table_oid)))' NEW='if (true)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/stand_in.c ;;
  storage_the_extension_drops_kept_without_event_triggers)
    OLD=' && (((ObjectAccessDrop *) argument)->dropflags & PERFORM_DELETION_INTERNAL) == 0' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/stand_in.c ;;
  trigger_of_the_table_taken_for_that_of_the_history)
    OLD='strcmp(NameStr(form->tgname), psprintf("rowbranch_history_%u", trigger_oid)) == 0' NEW='true' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/stand_in.c ;;
  storage_dropped_with_the_extension_refused_without_event_triggers)
    OLD='	if (!is_gate_switched_on())
		return;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/stand_in.c ;;
  new_values_taken_for_a_rewrite_without_event_triggers)
    OLD='	rowbranch_standing_in = NULL;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/draw.c ;;
  statements_of_a_merge_compiled)
    OLD='run_without_compiling();
	GetUserIdAndSecContext' NEW='NewGUCNestLevel();
	GetUserIdAndSecContext' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  session_left_without_jit_after_a_merge)
    OLD='	AtEOXact_GUC(true, settings_level);
	return returned;' NEW='	(void) settings_level;
	return returned;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  session_left_without_jit_after_a_diff)
    OLD='	AtEOXact_GUC(true, settings_level);
	return (Datum) 0;' NEW='	(void) settings_level;
	return (Datum) 0;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  statements_of_a_diff_compiled)
    OLD='run_without_compiling();
	SetUserIdAndSecContext' NEW='NewGUCNestLevel();
	SetUserIdAndSecContext' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  row_copied_into_a_partition_let_through)
    OLD='source->rd_rel->relispartition && TRIGGER_FIRED_BY_INSERT(trigdata->tg_event) && rowbranch_branch_of_the_session() != NULL' NEW='false' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  row_of_main_kept_from_a_partition)
    OLD=' && rowbranch_branch_of_the_session() != NULL)' NEW=')' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  row_given_to_a_partition_let_through)
    OLD='refuse_rows_given_to_a_partition(query_desc->estate);' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  row_given_to_a_partition_by_main_refused)
    OLD='	if (!is_on_branch())
		return;
	foreach_ptr' NEW='	foreach_ptr' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  row_given_to_any_partition_refused)
    OLD='if (rowbranch_is_enabled_table(RelationGetRelid(partition->ri_RelationDesc)))' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  row_given_to_the_first_partition_alone_refused)
    OLD='foreach_ptr(ResultRelInfo, partition, estate->es_tuple_routing_result_relations)' NEW='foreach_ptr(ResultRelInfo, partition, list_truncate(list_copy(estate->es_tuple_routing_result_relations), 1))' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  row_given_to_the_last_partition_alone_refused)
    OLD='foreach_ptr(ResultRelInfo, partition, estate->es_tuple_routing_result_relations)' NEW='foreach_ptr(ResultRelInfo, partition, list_copy_tail(estate->es_tuple_routing_result_relations, list_length(estate->es_tuple_routing_result_relations) - 1))' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  restart_for_the_missing_preload_not_told)
    OLD=',
				 errhint("Add pg_rowbranch to the setting shared_preload_libraries and restart the server.")' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/pins.c ;;
  row_refused_ahead_of_the_missing_preload)
    OLD='rowbranch_require_the_preload();
		' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  key_action_on_a_partition_refused_on_a_branch)
    OLD=' && TRIGGER_FIRED_BY_INSERT(trigdata->tg_event) && rowbranch_branch' NEW=' && rowbranch_branch' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  row_moved_into_a_partition_by_a_key_action_let_through)
    perl -0pi -e 's/ && rowbranch_branch_of_the_session\(\) != NULL\)/$places++; " && rowbranch_branch_of_the_session() != NULL && ActivePortal->commandTag != CMDTAG_UPDATE)"/ge; s/#include "utils\/fmgroids.h"\n(?=#include "utils\/fmgrprotos.h")/$places++; "$&#include \"tcop\/pquery.h\"\n"/ge; s/(refuse_rows_given_to_a_partition\(EState \*estate\)\n\{\n\tif \(!is_on_branch\(\))/$places++; "$1 || DatumGetInt32(OidFunctionCall0(F_PG_TRIGGER_DEPTH)) > 0"/ge; print STDOUT $places == 3 ? 1 : 0, "\n" if $ARGV eq "src/routing.c"' src/history.c src/routing.c ;;
  rows_as_without_the_body_check)
    OLD='	rowbranch_only_the_extension_body("rows_as");' NEW='	(void) 0;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  keep_rows_without_the_body_check)
    OLD='	rowbranch_only_the_extension_body("keep_rows");' NEW='	(void) 0;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  delete_rows_of_without_the_body_check)
    OLD='	rowbranch_only_the_extension_body("delete_rows_of");' NEW='	(void) 0;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  copy_rows_without_the_body_check)
    OLD='	rowbranch_only_the_extension_body("copy_rows");' NEW='	(void) 0;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  alter_as_the_owner_without_the_body_check)
    OLD='	rowbranch_only_the_extension_body("alter_as_the_owner");' NEW='	(void) 0;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  body_check_refuses_the_owner_of_the_schema)
    OLD='GetUserId() != rowbranch_owner_of_the_extension_schema() && !superuser()' NEW='!superuser()' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  body_check_refuses_a_superuser)
    OLD='GetUserId() != rowbranch_owner_of_the_extension_schema() && !superuser()' NEW='GetUserId() != rowbranch_owner_of_the_extension_schema()' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  body_check_takes_the_owner_of_the_function)
    OLD='GetUserId() != rowbranch_owner_of_the_extension_schema() && !superuser()' NEW='GetUserId() != rowbranch_owner_of_the_extension_schema() && !superuser() && !object_ownercheck(ProcedureRelationId, LookupFuncName(list_make2(makeString("rowbranch"), makeString((char *) function_name)), -1, &(Oid) {InvalidOid}, false), GetUserId())' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  body_check_takes_a_superuser_of_the_session)
    OLD='GetUserId() != rowbranch_owner_of_the_extension_schema() && !superuser()' NEW='GetUserId() != rowbranch_owner_of_the_extension_schema() && !superuser_arg(GetSessionUserId())' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  body_check_takes_a_superuser_who_calls_through_a_definer)
    OLD='GetUserId() != rowbranch_owner_of_the_extension_schema() && !superuser()' NEW='GetUserId() != rowbranch_owner_of_the_extension_schema() && !superuser() && !superuser_arg(GetOuterUserId())' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  body_check_takes_the_owner_who_calls_through_a_definer)
    OLD='GetUserId() != rowbranch_owner_of_the_extension_schema() && !superuser()' NEW='GetUserId() != rowbranch_owner_of_the_extension_schema() && !superuser() && GetOuterUserId() != rowbranch_owner_of_the_extension_schema()' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  body_check_takes_a_member_of_the_owner_of_the_schema)
    OLD='GetUserId() != rowbranch_owner_of_the_extension_schema() && !superuser()' NEW='!is_member_of_role_nosuper(GetUserId(), rowbranch_owner_of_the_extension_schema()) && !superuser()' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  body_check_takes_a_changed_user)
    OLD='GetUserId() != rowbranch_owner_of_the_extension_schema() && !superuser()' NEW='GetUserId() != rowbranch_owner_of_the_extension_schema() && !superuser() && !InLocalUserIdChange()' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  rows_without_history_noted_ahead_of_the_body_check)
    OLD='	rowbranch_only_the_extension_body("note_rows_without_history");
	rows_without_history_since = GetTopTransactionId();' NEW='	rows_without_history_since = GetTopTransactionId();
	rowbranch_only_the_extension_body("note_rows_without_history");' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/columns.c ;;
  layer_locked_ahead_of_the_body_check)
    OLD='	rowbranch_only_the_extension_body("hold_to_follow");
	LockRelationOid(PG_GETARG_OID(0), AccessExclusiveLock);' NEW='	LockRelationOid(PG_GETARG_OID(0), AccessExclusiveLock);
	rowbranch_only_the_extension_body("hold_to_follow");' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  hold_without_the_body_check)
    OLD='	rowbranch_only_the_extension_body("hold");' NEW='	(void) 0;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  drop_copy_without_the_body_check)
    OLD='	rowbranch_only_the_extension_body("drop_copy");' NEW='	(void) 0;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  image_of_without_the_body_check)
    OLD='	rowbranch_only_the_extension_body("image_of");' NEW='	(void) 0;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/values.c ;;
  take_pin_without_the_body_check)
    OLD='	rowbranch_only_the_extension_body("take_pin");' NEW='	(void) 0;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/pins.c ;;
  actions_run_told_without_the_body_check)
    OLD='	rowbranch_only_the_extension_body("has_run_an_action");' NEW='	(void) 0;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  tables_to_ask_about_told_without_the_body_check)
    OLD='	rowbranch_only_the_extension_body("is_to_be_asked_about");' NEW='	(void) 0;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  merge_refused_beside_the_drop_of_any_relation)
    OLD='	rowbranch_only_the_extension_body("is_to_be_asked_about");' NEW='	rowbranch_only_the_extension_body("is_to_be_asked_about");
	rowbranch_require_relation(PG_GETARG_OID(0));' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  function_without_the_body_check_kept_from_public)
    OLD='rowbranch.image_of(record) FROM PUBLIC;' NEW='rowbranch.image_of(record), rowbranch.refuse_a_written_image(cstring) FROM PUBLIC;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  prune_deletes_versions_that_are_read)
    OLD='if (is_read(beside, row, columns, readers, order))' NEW='static int spared = 0; if (is_read(beside, row, columns, readers, order) && ++spared % 500 != 0)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  prune_beside_a_pin_that_is_not_committed)
    OLD='	WaitForLockers(whoever_takes_a_pin, ShareLock, false);' NEW='	(void) whoever_takes_a_pin;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  prune_holds_the_table_as_it_waits)
    OLD='get_rel_name(table_oid));
	ahead_of_the_pins = rowbranch_snapshot_ahead_of_the_pins(true,' NEW='get_rel_name(table_oid));
	LockRelationOid(table_oid, RowExclusiveLock);
	ahead_of_the_pins = rowbranch_snapshot_ahead_of_the_pins(true,' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/prune.c ;;
  prune_of_every_table_holds_them_as_it_waits)
    OLD='	PreventCommandIfReadOnly("rowbranch.prune()");
	ahead_of_the_pins =' NEW='	PreventCommandIfReadOnly("rowbranch.prune()");
	foreach_oid(table_oid, enabled_tables())
		LockRelationOid(table_oid, RowExclusiveLock);
	ahead_of_the_pins =' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/prune.c ;;
  prune_deletes_what_died_while_it_waited)
    OLD='		WaitForLockers(whoever_takes_a_pin, ShareLock, false);' NEW='	{
		WaitForLockers(whoever_takes_a_pin, ShareLock, false);
		UnregisterSnapshot(ahead_of_the_pins);
		ahead_of_the_pins = RegisterSnapshot(GetLatestSnapshot());
	}' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  prune_takes_no_notice_of_a_reserved_pin)
    OLD='seen_by_every_pin = rowbranch_is_a_pin_reserved() ? GetOldestNonRemovableTransactionId(NULL) : InvalidTransactionId;' NEW='seen_by_every_pin = InvalidTransactionId;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  prune_deletes_versions_of_its_own_transaction)
    OLD='columns, &is_null)), of_this_transaction))' NEW='columns, &is_null)), InvalidFullTransactionId))' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  prune_leaves_versions_of_branches)
    OLD='if (!beside->keeps_the_past || !holds(' NEW='if (nth != 0 || !holds(' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  prune_counts_versions_it_left)
    OLD='		if (rowbranch_delete_record(history, &row->t_self, now))
			deleted++;' NEW='		(void) rowbranch_delete_record(history, &row->t_self, now);
		deleted++;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  prune_waits_for_a_write)
    OLD='InvalidSnapshot, false, &unused, false) == TM_Ok;' NEW='InvalidSnapshot, true, &unused, false) == TM_Ok;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  write_waits_for_a_prune)
    OLD='			overwrite_trailing &= !is_being_deleted(trailing);' NEW='			(void) is_being_deleted;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  prune_by_a_role_that_does_not_own_the_table)
    OLD='	if (!object_ownercheck(RelationRelationId, table_oid, GetUserId()))' NEW='	if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/prune.c ;;
  prune_of_tables_of_other_owners)
    OLD='		if (is_there_and_owned(table_oid))' NEW='		if (is_there_and_owned(table_oid) || true)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/prune.c ;;
  prune_in_a_read_only_transaction)
    OLD='#include "rowbranch.h"
' NEW='#include "rowbranch.h"
#define PreventCommandIfReadOnly(command)
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/prune.c ;;
  prune_locks_the_history_before_the_table)
    OLD='	LockRelationOid(table_oid, RowExclusiveLock);' NEW='	LockRelationOid(table_oid, AccessShareLock);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/prune.c ;;
  prune_sees_versions_its_statement_deleted)
    OLD='	CommandCounterIncrement();
	ahead_of_the_pins' NEW='	ahead_of_the_pins' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  write_fails_over_a_version_a_prune_deleted)
    OLD='	if (put != TM_Ok && put != TM_Deleted)' NEW='	if (put != TM_Ok)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  prune_asks_who_owns_a_table_that_is_gone)
    OLD='		if (is_there_and_owned(table_oid))' NEW='		(void) is_there_and_owned;
		if (object_ownercheck(RelationRelationId, table_oid, GetUserId()))' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/prune.c ;;
  drop_tag_leaves_the_versions)
    in_function drop_tag 'PERFORM rowbranch.delete_versions_not_read()' 'PERFORM true' ;;
  drop_branch_leaves_the_versions)
    in_function drop_what_no_branch_reads 'PERFORM rowbranch.delete_versions_not_read()' 'PERFORM true' ;;
  first_merge_from_leaves_the_versions)
    in_function merge_between 'array_remove(ARRAY[given.common_pin], NULL));' 'array_remove(ARRAY[given.common_pin], NULL)) WHERE given.common_pin IS NOT NULL;' ;;
  versions_deleted_ahead_of_the_questions_about_keys)
    in_function take_from_source '    IF with_keys THEN
        PERFORM rowbranch.refuse_keys_broken_by_taking(' '    UPDATE rowbranch.branch_list b SET pin = new_pin, layers_under = new_layers, pins_under = new_pins_under, common_pin = NULL WHERE b.name = taker.name;
    PERFORM rowbranch.drop_what_no_branch_reads('"'"'{}'"'"', array_remove(taker.common_pin || (taker.pin || taker.pins_under), NULL));
    IF with_keys THEN
        PERFORM rowbranch.refuse_keys_broken_by_taking(' ;;
  version_deleted_that_a_dropped_pin_reads)
    OLD='	readers = lappend(readers, reader_of_the_pins_that_are_gone());' NEW='	(void) reader_of_the_pins_that_are_gone;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  pin_gone_as_soon_as_this_transaction_does_not_see_it)
    OLD='	TransactionId seen_by_all = GetOldestNonRemovableTransactionId(pins);' NEW='	TransactionId seen_by_all = TransactionXmin;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  pin_gone_one_transaction_too_early)
    OLD='TransactionIdPrecedes(HeapTupleHeaderGetUpdateXid(pin->t_data), seen_by_all))' NEW='TransactionIdPrecedesOrEquals(HeapTupleHeaderGetUpdateXid(pin->t_data), seen_by_all))' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  dropped_pin_reads_no_version_of_a_branch)
    OLD='is_version_read(&stamps, ANY_LAYER, order)' NEW='(layer == 0 && is_version_read(&stamps, ANY_LAYER, order))' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  dropped_pin_reads_no_version_of_main)
    OLD='is_version_read(&stamps, ANY_LAYER, order)' NEW='(layer != 0 && is_version_read(&stamps, ANY_LAYER, order))' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  dropped_tags_looked_for_ahead_of_the_readers)
    OLD='	List	   *readers = readers_of_the_branches(table_oid);
	uint64		deleted = 0;

	readers = lappend(readers, reader_of_the_pins_that_are_gone());' NEW='	Reader	   *gone = reader_of_the_pins_that_are_gone();
	List	   *readers = lappend(readers_of_the_branches(table_oid), gone);
	uint64		deleted = 0;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  drop_deletes_what_died_after_it_asked_for_open_tags)
    OLD='		if (!ConditionalLockRelationOid(table_oid, RowExclusiveLock))
			continue;' NEW='		if (!ConditionalLockRelationOid(table_oid, RowExclusiveLock))
			continue;
		UnregisterSnapshot(ahead_of_the_pins);
		ahead_of_the_pins = RegisterSnapshot(GetLatestSnapshot());' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/prune.c ;;
  drop_beside_a_pin_that_is_not_committed)
    OLD='	return others > 0;' NEW='	return false;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  drop_waits_for_a_lock)
    OLD='	if (!waits)
		return ConditionalLockRelationOid(relation_oid, RowExclusiveLock);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  drop_waits_for_a_lock_on_the_table)
    OLD='		if (!ConditionalLockRelationOid(table_oid, RowExclusiveLock))
			continue;' NEW='		LockRelationOid(table_oid, RowExclusiveLock);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/prune.c ;;
  drop_locks_the_history_before_the_table)
    perl -0pi -e '$places++ if s/ConditionalLockRelationOid\(table_oid, RowExclusiveLock\)/ConditionalLockRelationOid(table_oid, AccessShareLock)/ && s/UnlockRelationOid\(table_oid, RowExclusiveLock\)/UnlockRelationOid(table_oid, AccessShareLock)/; print STDOUT $places + 0, "\n" if eof' src/prune.c ;;
  drop_goes_on_holding_tables_it_deleted_nothing_of)
    OLD='ahead_of_the_pins, seen_by_every_pin, false) == 0)' NEW='ahead_of_the_pins, seen_by_every_pin, false) == PG_UINT64_MAX)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/prune.c ;;
  drop_goes_on_holding_a_history_it_deleted_nothing_of)
    OLD='		if (deleted_here == 0 && !waits)' NEW='				if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  drop_lets_go_of_a_history_it_deleted_of)
    OLD='		if (deleted_here == 0 && !waits)' NEW='		if (!waits)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  prune_lets_go_of_a_history_it_deleted_of)
    OLD='		if (deleted_here == 0 && !waits)' NEW='		if (deleted_here == 0 || waits)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  drop_reads_a_history_twice)
    OLD='	scan = table_beginscan(history, now, 0, NULL);' NEW='	scan = table_beginscan(history, now, 0, NULL);
	while (heap_getnext(scan, ForwardScanDirection) != NULL);
	table_rescan(scan, NULL);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  drop_reads_a_history_as_far_as_a_vacuum_saw_it)
    OLD='	while ((row = heap_getnext(scan, ForwardScanDirection)) != NULL)
	{
		TupleDesc	columns = RelationGetDescr(history);' NEW='	if (history->rd_rel->relpages > 0)
		heap_setscanlimits(scan, 0, Min((BlockNumber) history->rd_rel->relpages, RelationGetNumberOfBlocks(history)));
	while ((row = heap_getnext(scan, ForwardScanDirection)) != NULL)
	{
		TupleDesc	columns = RelationGetDescr(history);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  drop_leaves_the_records_of_inserted_rows)
    OLD='		if (rowbranch_delete_record(history,' NEW='		if (DatumGetBool(heap_getattr(row, COL_ABSENT + 1, columns, &is_null)))
			continue;
		if (rowbranch_delete_record(history,' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  horizon_taken_after_the_readers)
    OLD='scan = table_beginscan(history, now, 0, NULL);' NEW='seen_by_every_pin = TransactionIdIsValid(seen_by_every_pin) ? GetOldestNonRemovableTransactionId(history) : seen_by_every_pin;
	scan = table_beginscan(history, now, 0, NULL);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  gone_pin_with_the_snapshot_of_now)
    OLD='PointerGetDatum(PG_DETOAST_DATUM_COPY(heap_getattr(pin, 2, columns, &is_null)));' NEW='DirectFunctionCall1(pg_current_snapshot, (Datum) 0);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  write_does_not_wait_over_a_version)
    OLD='InvalidSnapshot, true, &unused, &lock_mode, update_indexes);' NEW='InvalidSnapshot, false, &unused, &lock_mode, update_indexes);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  reserved_pin_not_asked_for_by_a_drop)
    OLD='ahead_of_the_pins, seen_by_every_pin, false) == 0)' NEW='ahead_of_the_pins, InvalidTransactionId, false) == 0)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/prune.c ;;
  layer_left_out_of_what_tells_versions_apart)
    OLD='	stamps.layer = layer;' NEW='	stamps.layer = 0;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  number_of_the_start_left_out_of_what_tells_versions_apart)
    OLD='	if (memcmp(&stamps,' NEW='	order->settled_last.born_seq = stamps.born_seq;
	if (memcmp(&stamps,' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  number_of_the_end_left_out_of_what_tells_versions_apart)
    OLD='	if (memcmp(&stamps,' NEW='	order->settled_last.died_seq = stamps.died_seq;
	if (memcmp(&stamps,' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  transaction_of_the_start_left_out_of_what_tells_versions_apart)
    OLD='	if (memcmp(&stamps,' NEW='	order->settled_last.born_xid = stamps.born_xid;
	if (memcmp(&stamps,' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  transaction_of_the_end_left_out_of_what_tells_versions_apart)
    OLD='	if (memcmp(&stamps,' NEW='	order->settled_last.died_xid = stamps.died_xid;
	if (memcmp(&stamps,' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  versions_looked_for_from_the_first_pin)
    OLD='(place->layer == layer && place->pin.seq < stamps->born_seq)' NEW='false' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  gone_pin_kept_for_a_reader_of_another_database)
    OLD='GetOldestNonRemovableTransactionId(pins)' NEW='GetOldestNonRemovableTransactionId(NULL)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  versions_kept_as_if_a_pin_were_reserved)
    OLD='rowbranch_is_a_pin_reserved() ? Get' NEW='true ? Get' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  undone_drop_taken_for_a_drop)
    OLD='(infomask & HEAP_XMAX_INVALID) || ' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  pins_in_no_order)
    OLD='	qsort(order->places, order->count, sizeof(PlaceRead), by_layer_and_seq);' NEW='	(void) by_layer_and_seq;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  later_pin_taken_to_see_what_an_earlier_one_sees)
    OLD='		if (nth + 1 < order->count &&' NEW='		if (false &&' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  transaction_open_at_a_pin_taken_for_seen)
    OLD='FullTransactionIdPrecedes(stamps->died_xid, place->all_seen_before)' NEW='FullTransactionIdPrecedesOrEquals(stamps->died_xid, place->all_seen_before)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  version_read_by_a_pin_from_before_it_was_made)
    OLD='if (sees(&place->pin, stamps->born_xid) && !(' NEW='if (!(' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  version_not_read_by_a_pin_that_missed_its_end)
    OLD='!(died_ahead && sees(&place->pin, stamps->died_xid))' NEW='!died_ahead' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  pin_does_not_see_its_own_transaction)
    OLD='	return FullTransactionIdEquals(xid, pin->xid) ||
' NEW='	return
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  tag_from_before_the_enable_keeps_versions)
    in_function pins_read 'tbl = ANY (b.tables_at_the_tag) IS NOT false' 'true' ;;
  branch_from_before_the_enable_keeps_no_versions)
    in_function pins_read 'IS NOT false' "IS NOT false AND (b.is_tag OR EXISTS (SELECT 1 FROM rowbranch.enabled e JOIN pg_class c ON c.oid = e.history WHERE e.relid = tbl AND pg_visible_in_snapshot(c.xmin::text::xid8, p.snapshot)))" ;;
  empty_history_planned_as_empty)
    OLD='	if (rel->pages >= PAGES_PLANNED_AT_LEAST && ' NEW='	if (!rowbranch_is_layer(relation_oid))
		return;
	if (rel->pages >= PAGES_PLANNED_AT_LEAST && ' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  rows_compared_whatever_their_columns)
    OLD='!are_of_one_row_type(one, other) && !is_laid_out_as(other, columns)' NEW='false' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/values.c ;;
  rows_of_two_row_types_never_compared)
    OLD=' && !is_laid_out_as(other, columns)' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/values.c ;;
  rows_compared_up_to_the_shorter)
    OLD='bool		is_alike = own_columns->natts == columns->natts;

	for (int nth = 0; is_alike && nth < columns->natts; nth++)' NEW='bool		is_alike = true;

	for (int nth = 0; is_alike && nth < Min(own_columns->natts, columns->natts); nth++)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/values.c ;;
  rows_compared_whatever_the_types_of_their_columns)
    OLD='own->atttypid == column->atttypid && ' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/values.c ;;
  rows_compared_whatever_the_length_of_a_dropped_column)
    OLD=' && own->attlen == column->attlen' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/values.c ;;
  rows_compared_whatever_the_alignment_of_a_dropped_column)
    OLD=' && own->attalign == column->attalign' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/values.c ;;
  trigger_function_called_by_no_trigger)
    OLD='!CALLED_AS_TRIGGER(fcinfo) || !TRIGGER_FIRED_FOR_ROW' NEW='!TRIGGER_FIRED_FOR_ROW' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/triggers.c ;;
  trigger_function_fired_for_a_statement)
    OLD='!TRIGGER_FIRED_FOR_ROW(fired->tg_event) ||
		' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/triggers.c ;;
  trigger_function_fired_at_another_time)
    OLD='!(is_before ? TRIGGER_FIRED_BEFORE(fired->tg_event) : TRIGGER_FIRED_AFTER(fired->tg_event))' NEW='false' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/triggers.c ;;
  step_kept_by_no_event_trigger)
    OLD='!CALLED_AS_EVENT_TRIGGER(fcinfo) || strcmp' NEW='strcmp' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/columns.c ;;
  step_kept_at_another_event)
    OLD=' || strcmp(fired->event, "ddl_command_end") != 0' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/columns.c ;;
  relayed_from_a_trigger_of_a_user)
    OLD='!fired->tg_trigger->tgisinternal || ' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  relayed_from_a_delete)
    OLD='TRIGGER_FIRED_BY_DELETE(fired->tg_event) || fired->tg_trigger->tgnargs' NEW='fired->tg_trigger->tgnargs' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  relayed_with_other_arguments)
    OLD=' || fired->tg_trigger->tgnargs != 1' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  row_relayed_that_was_not_asked_for)
    OLD=' || row_asked_for(&event, trigger) == NULL' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  new_row_asked_for_by_a_key_of_the_other_side)
    OLD='	if (key_side == RI_TRIGGER_PK || event->new_row == NULL)
		return event->old_row;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  history_recorded_in_any_relation)
    OLD='	rowbranch_require_storage_table(history_oid, table_recorded_from(source), NO_FIXED_COLUMN);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  history_recorded_of_another_table)
    OLD='rowbranch_require_storage_table(history_oid, table_recorded_from(source),' NEW='rowbranch_require_storage_table(history_oid, ANY_TABLE,' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  history_recorded_of_another_layer)
    OLD='rowbranch_require_storage_table(history_oid, table_recorded_from(source),' NEW='rowbranch_require_storage_table(history_oid, RelationGetNamespace(source) == get_namespace_oid("rowbranch_storage", false) ? ANY_TABLE : RelationGetRelid(source),' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  history_recorded_of_a_table_without_a_number)
    OLD='	return OidIsValid(table_oid) ? table_oid : RelationGetRelid(source);' NEW='	return RelationGetNamespace(source) == get_namespace_oid("rowbranch_storage", false) ? table_oid : RelationGetRelid(source);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  history_recorded_in_columns_of_any_type)
    OLD='TupleDescAttr(columns, column)->atttypid == types[column]' NEW='true' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  history_found_by_an_index_of_another_table)
    OLD='	if (!list_member_oid(indexes_of_the_history, target->key_index_oid))
		ereport(' NEW='	if (false)
		ereport(' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  history_found_by_an_expression)
    OLD=' || source_attnum_of(recording, i) < 1' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  storage_table_that_is_not_there)
    OLD='	bool		is_kept;

	rowbranch_require_relation(beside_oid);
' NEW='	bool		is_kept;

' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  storage_table_of_any_schema)
    OLD='get_rel_namespace(beside_oid) == get_namespace_oid("rowbranch_storage", false) && ' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  storage_table_of_any_kind)
    OLD=' && get_rel_relkind(beside_oid) == RELKIND_RELATION' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  storage_columns_of_any_type)
    OLD=' && get_atttype(beside_oid, place) == columns[nth].type' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  storage_columns_not_there)
    OLD='is_kept = place != InvalidAttrNumber && get_atttype(' NEW='is_kept = place == InvalidAttrNumber || get_atttype(' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  storage_columns_in_any_place)
    OLD='(columns[nth].place == InvalidAttrNumber || columns[nth].place == place)' NEW='true' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  system_triggers_on_no_table)
    OLD='	rowbranch_require_relation(table_oid);
	if (array_contains_nulls(beside))' NEW='	if (array_contains_nulls(beside))' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  system_triggers_beside_null)
    OLD='if (array_contains_nulls(beside))' NEW='if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  system_triggers_beside_anything)
    OLD='		rowbranch_require_storage_table(((Oid *) ARR_DATA_PTR(beside))[nth], table_oid, NO_FIXED_COLUMN);' NEW='		(void) 0;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  anything_altered_as_its_owner)
    OLD='	rowbranch_require_storage_table(beside_oid, ANY_TABLE, NO_FIXED_COLUMN);
	alteration' NEW='	alteration' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  statements_after_the_first_left_out)
    OLD='list_length(statements) == 1 ?' NEW='statements != NIL ?' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  no_statement_taken_for_one)
    OLD='list_length(statements) == 1 ?' NEW='list_length(statements) <= 1 ?' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  statement_of_any_kind)
    OLD=' || nodeTag(statement) != expected' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  check_copied_onto_any_relation)
    OLD='rowbranch_require_own_storage_table(layer_oid, table_oid, FIRST_COLUMNS_OF_A_LAYER);
	layer' NEW='layer' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  check_of_a_domain_copied)
    OLD='if (!OidIsValid(table_oid))
		ereport' NEW='if (false)
		ereport' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  check_copied_onto_a_layer_in_use)
    OLD='if (layer->rd_refcnt != 1)' NEW='if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  check_copied_over_other_columns)
    OLD='	require_columns_beside(table, columns_read, layer, LAYER_FIXED_COLUMNS);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  index_copied_with_no_arguments)
    OLD='if (PG_ARGISNULL(0) || PG_ARGISNULL(1) || PG_ARGISNULL(2) || PG_ARGISNULL(3))' NEW='if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  index_copied_onto_any_relation)
    OLD='	rowbranch_require_own_storage_table(beside_oid, table_oid, unique_among_live_rows || excludes_by != NULL ? FIRST_COLUMNS_OF_A_LAYER : NO_FIXED_COLUMN);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  unique_index_copied_beside_no_layer)
    OLD='unique_among_live_rows || excludes_by != NULL ? FIRST' NEW='excludes_by != NULL ? FIRST' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  excluding_index_copied_beside_no_layer)
    OLD='unique_among_live_rows || excludes_by != NULL ? FIRST' NEW='unique_among_live_rows ? FIRST' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  index_copied_over_other_columns)
    OLD='	require_columns_beside(table, columns_read, beside, fixed_columns);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  index_copied_whatever_its_expressions_read)
    OLD='	add_columns_read_by(index->rd_indextuple, Anum_pg_index_indexprs, &columns_read);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  index_copied_whatever_its_predicate_reads)
    OLD='	add_columns_read_by(index->rd_indextuple, Anum_pg_index_indpred, &columns_read);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  index_columns_told_by_a_simplified_predicate)
    OLD='add_columns_read_by(index->rd_indextuple, Anum_pg_index_indpred, &columns_read)' NEW='pull_varattnos((Node *) RelationGetIndexPredicate(index), 1, &columns_read)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  columns_beside_past_the_last)
    OLD='place_beside > columns_beside->natts ||
			TupleDescAttr' NEW='place_beside <= columns_beside->natts &&
			TupleDescAttr' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  columns_beside_ahead_of_the_first)
    OLD='if (place_beside < 1 || place_beside > columns_beside->natts ||
			TupleDescAttr' NEW='if (place_beside > columns_beside->natts || place_beside >= 1 &&
			TupleDescAttr' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  columns_beside_of_other_types)
    OLD=' ||
			TupleDescAttr(columns, place - 1)->atttypid != TupleDescAttr(columns_beside, place_beside - 1)->atttypid' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  index_that_excludes_nothing_copied_to_exclude)
    OLD='if (excludes_by != NULL && list_length(copy->excludeOpNames) != list_length(copy->indexParams))' NEW='if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  deferrable_index_copied_without_a_method)
    OLD='if (is_deferrable && excludes_by == NULL)' NEW='if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  method_asked_about_null)
    OLD='array_contains_nulls(operators) || ArrayGet' NEW='ArrayGet' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  method_asked_with_too_few_classes)
    OLD=' || ArrayGetNItems(ARR_NDIM(operators), ARR_DIMS(operators)) > classes->dim1' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  rows_deleted_of_any_relation)
    OLD='	rowbranch_require_storage_table(RelationGetRelid(beside), ANY_TABLE, COLUMN_OF_THE_LAYER | (leaves_some ? COLUMNS_OF_A_DEATH : NO_FIXED_COLUMN));
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  rows_left_whatever_tells_their_death)
    OLD='COLUMN_OF_THE_LAYER | (leaves_some ? COLUMNS_OF_A_DEATH : NO_FIXED_COLUMN)' NEW='COLUMN_OF_THE_LAYER' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  rows_looked_for_in_any_relation)
    OLD='	rowbranch_require_storage_table(relation_oid, ANY_TABLE, (layer_id != 0 ? COLUMN_OF_THE_LAYER : NO_FIXED_COLUMN) | (died_after != NULL ? COLUMNS_OF_A_DEATH : NO_FIXED_COLUMN));
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  rows_of_a_layer_looked_for_without_one)
    OLD='(layer_id != 0 ? COLUMN_OF_THE_LAYER : NO_FIXED_COLUMN) | ' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  deaths_looked_for_without_their_columns)
    OLD=' | (died_after != NULL ? COLUMNS_OF_A_DEATH : NO_FIXED_COLUMN)' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  trigger_added_to_any_relation)
    OLD='	rowbranch_require_own_storage_table(layer_oid, ANY_TABLE, FIRST_COLUMNS_OF_A_LAYER);
	if (stated' NEW='	if (stated' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  trigger_added_with_a_constraint_it_does_not_state)
    OLD='if (stated->isconstraint != OidIsValid(constraint_oid))' NEW='if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  trigger_added_for_a_constraint_that_is_not_there)
    OLD='if (OidIsValid(constraint_oid) && !SearchSysCacheExists1(CONSTROID, ObjectIdGetDatum(constraint_oid)))' NEW='if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  trigger_of_another_table_dropped)
    OLD='	(void) arguments_of_the_trigger(layer_oid, trigger.objectId);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  trigger_changed_to_other_arguments)
    OLD='if (!holds_arguments(PG_GETARG_BYTEA_PP(4), arguments_of_the_trigger(layer_oid, trigger_oid)))' NEW='if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  trigger_changed_to_any_number_of_arguments)
    OLD='ends == argument_count && ' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  trigger_changed_to_an_argument_without_an_end)
    OLD=' && (length == 0 || bytes[length - 1] == '\''\0'\'')' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  row_compared_with_an_image_of_no_named_type)
    OLD='if (HeapTupleHeaderGetTypeId(row) == RECORDOID && HeapTupleHeaderGetNatts(image) != 0 && HeapTupleHeaderGetNatts(row) != 0)' NEW='if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/values.c ;;
  expression_copied_ahead_of_the_first_column)
    OLD='		beside_attnum < 1 || beside_attnum > RelationGetDescr(beside)->natts ||
		TupleDescAttr(RelationGetDescr(table), table_attnum - 1)->attgenerated ==' NEW='		beside_attnum > RelationGetDescr(beside)->natts ||
		TupleDescAttr(RelationGetDescr(table), table_attnum - 1)->attgenerated ==' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  expression_copied_past_the_last_column)
    OLD=' || beside_attnum > RelationGetDescr(beside)->natts ||
		TupleDescAttr(RelationGetDescr(table), table_attnum - 1)->attgenerated ==' NEW=' ||
		TupleDescAttr(RelationGetDescr(table), table_attnum - 1)->attgenerated ==' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  expression_copied_over_other_columns)
    OLD='	require_columns_beside(table, bms_add_member(columns_read, table_attnum - FirstLowInvalidHeapAttributeNumber), beside, fixed);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  expression_copied_into_a_column_of_another_type)
    OLD='bms_add_member(columns_read, table_attnum - FirstLowInvalidHeapAttributeNumber)' NEW='columns_read' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  rows_copied_in_any_relation)
    OLD='	rowbranch_require_storage_table(RelationGetRelid(layer_table), ANY_TABLE, FIRST_COLUMNS_OF_A_LAYER);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  rows_copied_for_a_role_that_is_not_there)
    OLD='if (!SearchSysCacheExists1(AUTHOID, PG_GETARG_DATUM(3)))' NEW='if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  row_copied_from_no_place)
    OLD='!ItemPointerIsValid(place) || ' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  row_copied_from_a_block_that_the_copies_added)
    OLD='>= blocks_ahead_of_the_copies' NEW='>= RelationGetNumberOfBlocks(layer_table)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  row_copied_from_past_the_last_block)
    OLD=' || ItemPointerGetBlockNumber(place) >= blocks_ahead_of_the_copies' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  row_copied_from_the_block_behind_the_last)
    OLD='>= blocks_ahead_of_the_copies' NEW='> blocks_ahead_of_the_copies' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  row_copied_that_is_gone)
    OLD='place, SnapshotSelf, kept)' NEW='place, SnapshotAny, kept)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  applied_row_left_out_of_any_table)
    OLD='if (schema_oid != get_namespace_oid("rowbranch", false) && schema_oid != get_namespace_oid("rowbranch_storage", false))' NEW='if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  applied_row_left_out_of_the_storage_alone)
    OLD='schema_oid != get_namespace_oid("rowbranch", false) && ' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  applied_row_left_out_of_the_schema_alone)
    OLD=' && schema_oid != get_namespace_oid("rowbranch_storage", false)' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  storage_table_of_another_table)
    OLD='(table_oid == ANY_TABLE || number_in_the_name_of(beside_oid) == table_oid)' NEW='true' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  storage_table_named_by_the_number_alone)
    OLD='return kind_and_number == NULL ? InvalidOid' NEW='return kind_and_number == NULL || kind_and_number[1 + strspn(kind_and_number + 1, "0123456789")] != 0 ? InvalidOid' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  storage_table_bound_to_another_table)
    OLD='require_own_storage_table_or_view_of_a_branch(beside.objectId, table.objectId)' NEW='require_own_storage_table_or_view_of_a_branch(beside.objectId, ANY_TABLE)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  storage_table_bound_to_no_table)
    OLD='	rowbranch_require_relation(table.objectId);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  branch_view_of_any_name)
    OLD=' && OidIsValid(number_in_the_name_of(beside_oid))' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  view_of_another_schema_taken_for_one_of_a_branch)
    OLD=' && get_rel_namespace(beside_oid) == schema_oid && OidIsValid' NEW=' && OidIsValid' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  branch_view_bound_to_any_table)
    OLD='(table_oid == ANY_TABLE || table_oid == get_relname_relid("branch_list", schema_oid))' NEW='true' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  system_triggers_beside_another_table)
    OLD='ARR_DATA_PTR(beside))[nth], table_oid, NO_FIXED_COLUMN)' NEW='ARR_DATA_PTR(beside))[nth], ANY_TABLE, NO_FIXED_COLUMN)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  check_copied_onto_another_layer)
    OLD='rowbranch_require_own_storage_table(layer_oid, table_oid, FIRST' NEW='rowbranch_require_own_storage_table(layer_oid, ANY_TABLE, FIRST' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  index_copied_beside_another_table)
    OLD='rowbranch_require_own_storage_table(beside_oid, table_oid, unique' NEW='rowbranch_require_own_storage_table(beside_oid, ANY_TABLE, unique' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  copy_dropped_beside_another_table)
    OLD='rowbranch_require_own_storage_table(beside_oid, table_oid, NO_FIXED_COLUMN);
	LockRelationOid' NEW='rowbranch_require_own_storage_table(beside_oid, ANY_TABLE, NO_FIXED_COLUMN);
	LockRelationOid' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  stored_default_copied_beside_another_table)
    OLD='rowbranch_only_the_extension_body("copy_missing_value");
	rowbranch_require_relation(table_oid);
	rowbranch_require_own_storage_table(beside_oid, table_oid,' NEW='rowbranch_only_the_extension_body("copy_missing_value");
	rowbranch_require_relation(table_oid);
	rowbranch_require_own_storage_table(beside_oid, ANY_TABLE,' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  stored_default_copied_from_no_table)
    OLD='rowbranch_only_the_extension_body("copy_missing_value");
	rowbranch_require_relation(table_oid);
' NEW='rowbranch_only_the_extension_body("copy_missing_value");
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  expression_copied_beside_another_table)
    OLD='rowbranch_only_the_extension_body("copy_generation_expression");
	rowbranch_require_relation(table_oid);
	rowbranch_require_own_storage_table(beside_oid, table_oid,' NEW='rowbranch_only_the_extension_body("copy_generation_expression");
	rowbranch_require_relation(table_oid);
	rowbranch_require_own_storage_table(beside_oid, ANY_TABLE,' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  expression_copied_from_no_table)
    OLD='rowbranch_only_the_extension_body("copy_generation_expression");
	rowbranch_require_relation(table_oid);
' NEW='rowbranch_only_the_extension_body("copy_generation_expression");
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  check_copied_of_a_constraint_that_is_not_there)
    OLD='	if (expression == NULL)
		ereport' NEW='	if (expression == NULL)
		elog(ERROR, "cache lookup failed for constraint %u", constraint_oid);
	if (false)
		ereport' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  constraint_of_any_kind_read_as_a_check)
    OLD='if (((Form_pg_constraint) GETSTRUCT(constraint))->contype != CONSTRAINT_CHECK && !is_not_null(constraint))' NEW='if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  columns_read_of_no_relation)
    OLD='	rowbranch_require_relation(PG_GETARG_OID(0));
	table = relation_open' NEW='	table = relation_open' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  key_kept_of_no_table)
    OLD='		rowbranch_require_relation(table_oid);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  values_of_no_table_asked_about_later)
    OLD='	rowbranch_require_relation(PG_GETARG_OID(0));
	if (!rowbranch_statement' NEW='	if (!rowbranch_statement' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  child_looked_for_in_no_table)
    OLD='	rowbranch_require_relation(PG_GETARG_OID(0));
	if (children' NEW='	if (children' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  rows_copied_in_no_relation)
    OLD='	rowbranch_require_relation(PG_GETARG_OID(0));
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  rows_deleted_of_no_relation)
    OLD='	rowbranch_require_relation(PG_GETARG_OID(0));
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  cast_from_a_type_that_is_not_there)
    OLD='	rowbranch_require_type(from_type);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  cast_to_a_type_that_is_not_there)
    OLD='	rowbranch_require_type(to_type);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  type_that_is_not_there_compared_by_names)
    OLD='	rowbranch_require_type(PG_GETARG_OID(0));
	PG_RETURN_BOOL' NEW='	PG_RETURN_BOOL' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/keys.c ;;
  type_that_is_not_there_given_to_names)
    OLD='	rowbranch_require_type(PG_GETARG_OID(0));
	if' NEW='	if' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/keys.c ;;
  operator_that_is_not_there_given_names)
    OLD='if (!SearchSysCacheExists1(OPEROID, ObjectIdGetDatum(operator_oid)))' NEW='if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/keys.c ;;
  rows_asked_for_with_no_arguments)
    OLD='if (PG_ARGISNULL(0) || PG_ARGISNULL(1) || PG_ARGISNULL(3) || PG_ARGISNULL(4) || PG_ARGISNULL(5) || PG_ARGISNULL(6))' NEW='if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  rows_asked_of_a_statement_that_is_no_select)
    OLD='!= SPI_OK_SELECT)
			ereport' NEW='!= SPI_OK_SELECT)
			elog(ERROR, "could not run \"%s\"", statement);
		if (false)
			ereport' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  table_altered_on_the_branch)
    OLD='if (alters_a_table && branch != NULL)' NEW='if (false && alters_a_table && branch != NULL)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  table_renamed_and_moved_on_main)
    OLD='if (alters_a_table && branch != NULL)' NEW='if ((alters_a_table || IsA(statement->utilityStmt, RenameStmt) || IsA(statement->utilityStmt, AlterObjectSchemaStmt)) && branch != NULL)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  rows_beside_rewritten_on_the_branch)
    perl -0pi -e '
      $places += s/(\tif \(alters_a_table && branch != NULL\)\n\t\tleft = leave_the_branch\([^\n]*\n)//;
      my $leaves = $1;
      $places += s/(rowbranch_rewrite_what_is_beside\(statement, query_string\);\n(?:\t\t\}\n)?)/$1$leaves/;
      print STDOUT $places == 2 ? 1 : 0, "\n" if eof' src/copy.c ;;
  session_left_on_main_by_an_alter_table)
    OLD='	if (left.name != NULL)
		return_to_the_branch(left);' NEW='	(void) return_to_the_branch;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  settings_ended_after_a_commit_on_the_way)
    OLD='MyProc->vxid.lxid != left.transaction || ' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  branch_changed_for_the_session_inside_an_alter_table)
    OLD='if (branch == NULL || strcmp(branch, left.name) != 0)' NEW='if (false && branch == NULL)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  plans_of_a_table_kept_for_another_branch)
    OLD='	if (!is_as_it_was)' NEW='	if (!is_as_it_was && !is_on_main_for_a_statement)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  another_branch_chosen_for_the_session_inside_an_alter_table)
    OLD='if (branch == NULL || strcmp(branch, left.name) != 0)' NEW='if (branch == NULL)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  main_written_inside_an_alter_table)
    OLD='if (is_on_main_for_a_statement && ' NEW='if (false && ' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  explained_write_refused_inside_an_alter_table)
    OLD='if (is_on_main_for_a_statement && (eflags & EXEC_FLAG_EXPLAIN_ONLY) == 0)' NEW='if (is_on_main_for_a_statement)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  write_carried_out_by_an_explain_let_through_inside_an_alter_table)
    OLD='if (is_on_main_for_a_statement && (eflags & EXEC_FLAG_EXPLAIN_ONLY) == 0)' NEW='if (is_on_main_for_a_statement && query_desc->instrument_options == 0 && (eflags & EXEC_FLAG_EXPLAIN_ONLY) == 0)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  main_copied_into_inside_an_alter_table)
    OLD='if (rowbranch_is_on_main_for_a_statement() && copy->is_from' NEW='if (false && copy->is_from' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  main_truncated_inside_an_alter_table)
    OLD='if (branch == NULL && !rowbranch_is_on_main_for_a_statement())' NEW='if (branch == NULL)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  main_merged_into_inside_an_alter_table)
    OLD='	if (is_on_main_for_a_statement)
		ereport(ERROR,' NEW='	if (false)
		ereport(ERROR,' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  main_that_a_function_names_refused)
    OLD='	goes_to_main_for_a_statement = false;
	if (setting == NULL)' NEW='	if (setting == NULL)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  partition_taken_off_without_asking_the_branches)
    OLD='takes_off = command->subtype == AT_DetachPartition;' NEW='takes_off = false;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/partitions.c ;;
  partition_taken_off_concurrently_without_asking_the_branches)
    OLD='takes_off = command->subtype == AT_DetachPartition;' NEW='takes_off = command->subtype == AT_DetachPartition && !castNode(PartitionCmd, command->def)->concurrent;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/partitions.c ;;
  partition_put_on_without_asking_the_branches)
    OLD='puts_on = command->subtype == AT_AttachPartition;' NEW='puts_on = false;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/partitions.c ;;
  partition_changed_from_main_without_asking_the_branches)
    OLD='partition = rowbranch_ask_ahead_of_a_change_of_partitions(' NEW='if (branch != NULL)
				partition = rowbranch_ask_ahead_of_a_change_of_partitions(' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  tags_asked_about_a_partition_taken_off)
    in_function refuse_to_take_a_partition_off "WHERE NOT b.is_tag" "WHERE true" ;;
  keys_to_the_partition_itself_asked_about)
    in_function refuse_to_take_a_partition_off "(c.conparentid <> 0 OR c.oid = held_until_now) AND " "" ;;
  partition_with_a_period_asked_about_when_taken_off)
    in_function refuse_to_take_a_partition_off " AND NOT c.conperiod" "" ;;
  partition_taken_off_at_an_old_snapshot)
    in_function refuse_to_take_a_partition_off "IF current_setting('transaction_isolation') NOT IN ('read committed', 'read uncommitted') THEN" "IF false THEN" ;;
  partition_beside_no_rows_of_a_branch_not_taken_off)
    in_function refuse_to_take_a_partition_off "CONTINUE WHEN pg_relation_size(storage.layer) = 0 AND pg_relation_size(storage.history) = 0;" "" ;;
  partition_put_on_asked_about_a_key_that_held_before)
    in_function refuse_rows_of_a_partition " AND c.oid <> ALL (valid_before)" "" ;;
  partition_put_on_asked_about_a_key_not_validated)
    in_function refuse_rows_of_a_partition " AND c.convalidated" "" ;;
  partition_with_a_period_asked_about_when_put_on)
    in_function refuse_rows_of_a_partition " AND NOT c.conperiod" "" ;;
  rows_of_the_branches_drawn_under_the_setting_of_an_event_trigger)
    OLD='	rowbranch_go_to_main_for_a_statement(drawing->table_oid, drawing->refuses_writes);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  writes_let_through_while_the_rows_of_the_branches_are_drawn)
    OLD='drawing->refuses_writes = rowbranch_is_on_main_for_a_statement();' NEW='drawing->refuses_writes = false;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  writes_of_main_refused_while_the_rows_of_the_branches_are_drawn)
    OLD='drawing->refuses_writes = rowbranch_is_on_main_for_a_statement();' NEW='drawing->refuses_writes = true;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  hint_given_for_a_write_of_the_altered_table)
    OLD='table_oid == altered_by_the_statement ? 0 : errhint' NEW='errhint' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  hint_kept_from_a_write_of_another_table)
    OLD='table_oid == altered_by_the_statement ? 0 : errhint' NEW='true ? 0 : errhint' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  branch_named_for_a_write_refused_while_its_row_is_drawn)
    OLD=' && !rowbranch_is_of_a_write_on_main_for_a_statement(raised)' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  new_branches_not_waited_for_by_a_partition_taken_off)
    in_function refuse_to_take_a_partition_off "    LOCK TABLE rowbranch.branch_list IN SHARE MODE;
" "" ;;
  branches_of_branches_not_asked_about_a_partition_taken_off)
    in_function refuse_to_take_a_partition_off "WHERE NOT b.is_tag" "WHERE NOT b.is_tag AND cardinality(b.layers_under) = 0" ;;
  partition_put_on_at_an_old_snapshot_told_as_a_key_added)
    in_function refuse_rows_of_a_partition "CASE WHEN is_put_on THEN" "CASE WHEN false THEN" ;;
  partition_with_a_key_validated_told_as_put_on)
    in_function refuse_rows_of_a_partition "CASE WHEN is_put_on THEN" "CASE WHEN true THEN" ;;
  key_of_one_partition_validated_without_asking_the_branches)
    OLD=' && !validates_a_constraint(alter))' NEW=')' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/partitions.c ;;
  key_of_one_partition_validated_beside_another_not_asked_about)
    OLD='	foreach_node(AlterTableCmd, command, alter->cmds)
	{
		if (command->subtype == AT_ValidateConstraint)
			return true;
	}
	return false;' NEW='	return linitial_node(AlterTableCmd, alter->cmds)->subtype == AT_ValidateConstraint;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/partitions.c ;;
  key_of_a_table_validated_asked_of_the_branches_twice)
    in_function refuse_rows_of_a_partition " AND c.conparentid <> 0" "" ;;
  validation_not_waited_for_by_enable)
    in_function wait_for_validations "PERFORM rowbranch.wait_for_a_validation(referencing);" "PERFORM 1;" ;;
  validation_waited_for_only_once_the_table_is_locked)
    OLD='	call_body_for_the_owner_of(table_oid, "wait_for_validations");
	LockRelationOid(table_oid, ShareRowExclusiveLock);' NEW='	LockRelationOid(table_oid, ShareRowExclusiveLock);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  key_added_while_enable_waited_not_seen)
    OLD='	LockRelationOid(table_oid, ShareRowExclusiveLock);
	call_body_for_the_owner_of(table_oid, "wait_for_validations");' NEW='	LockRelationOid(table_oid, ShareRowExclusiveLock);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  table_with_a_valid_key_waited_for_by_enable)
    in_function wait_for_validations " AND NOT c.convalidated" "" ;;
  table_with_a_key_not_enforced_waited_for_by_enable)
    in_function wait_for_validations " AND c.conenforced" "" ;;
  table_that_references_itself_locked_twice_by_enable)
    in_function wait_for_validations " AND c.conrelid <> tbl" "" ;;
  validation_of_a_table_that_is_gone_refused)
    OLD='	LockRelationOid(PG_GETARG_OID(0), ShareUpdateExclusiveLock);' NEW='	rowbranch_require_relation(PG_GETARG_OID(0));
	LockRelationOid(PG_GETARG_OID(0), ShareUpdateExclusiveLock);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  wait_for_a_validation_without_the_body_check)
    OLD='	rowbranch_only_the_extension_body("wait_for_a_validation");' NEW='	(void) 0;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  altered_table_not_told_again_behind_one_inside)
    OLD='	altered_by_the_statement = setting->altered_oid;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  key_to_a_partitioned_table_checked_at_an_old_snapshot)
    OLD='is_partitioned ? GetLatestSnapshot() : InvalidSnapshot' NEW='InvalidSnapshot' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  key_to_a_table_without_partitions_checked_at_a_new_snapshot)
    OLD='is_partitioned ? GetLatestSnapshot() : InvalidSnapshot' NEW='GetLatestSnapshot()' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  partition_taken_off_asked_about_at_the_snapshot_ahead_of_its_lock)
    perl -0pi -e '
      $places += s/(\nCREATE FUNCTION rowbranch\.refuse_to_take_a_partition_off\([^\n]*\nLANGUAGE plpgsql)/$1 STABLE/;
      $places += s/(IF cardinality\(keys\) = 0 THEN\n        RETURN;\n    END IF;\n)    LOCK TABLE rowbranch.branch_list IN SHARE MODE;\n/$1/;
      $places += s/if \(takes_off && castNode\(PartitionCmd, command->def\)->concurrent\)\n\t\task_at_the_commit\((.*?)\);\n/if (takes_off)\n\t\trefuse_to_take_off($1, InvalidOid);\n/;
      print STDOUT $places == 3 ? 1 : 0, "\n" if eof && $ARGV eq "src/partitions.c"' pg_rowbranch--0.2.sql src/partitions.c ;;
  new_branches_waited_for_by_a_partition_no_enabled_table_references)
    in_function refuse_to_take_a_partition_off "IF cardinality(keys) = 0 THEN" "IF false THEN" ;;
  partition_taken_off_asked_about_ahead_of_the_tables_that_reference_it)
    OLD='		rowbranch_partition_taken_off = lock_the_partition(castNode(PartitionCmd, command->def), altered);' NEW='		refuse_to_take_off(lock_the_partition(castNode(PartitionCmd, command->def), altered), InvalidOid);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/partitions.c ;;
  partition_taken_off_concurrently_asked_about_as_a_key_is_dropped)
    OLD='	if (takes_off && castNode(PartitionCmd, command->def)->concurrent)' NEW='	if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/partitions.c ;;
  partition_asked_about_again_behind_a_detach_that_failed)
    OLD='	asked_at_the_commit = InvalidOid;
	if (event != XACT_EVENT_PRE_COMMIT || ' NEW='	if (event != XACT_EVENT_PRE_COMMIT)
		return;
	asked_at_the_commit = InvalidOid;
	if (' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/partitions.c ;;
  partition_taken_off_concurrently_asked_about_without_a_snapshot)
    OLD='	PushActiveSnapshot(GetTransactionSnapshot());
	refuse_to_take_off(piece, InvalidOid);
	PopActiveSnapshot();' NEW='	refuse_to_take_off(piece, InvalidOid);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/partitions.c ;;
  key_that_is_being_dropped_not_asked_about)
    in_function refuse_to_take_a_partition_off "(c.conparentid <> 0 OR c.oid = held_until_now)" "c.conparentid <> 0" ;;
  key_above_the_one_that_is_being_dropped_not_asked_about)
    in_function refuse_to_take_a_partition_off "WHERE a.held_by = 0" "WHERE a.held_by = 0 AND a.key = dropped" ;;
  partition_asked_about_once_the_keys_of_its_own_partitions_are_dropped)
    OLD='	if (!OidIsValid(piece) || get_constraint_type(constraint_oid) != CONSTRAINT_FOREIGN)
		return;' NEW='	HeapTuple	held = SearchSysCache1(CONSTROID, ObjectIdGetDatum(constraint_oid));
	bool		is_of_the_piece = ((Form_pg_constraint) GETSTRUCT(held))->confrelid == piece;

	ReleaseSysCache(held);
	if (!OidIsValid(piece) || !is_of_the_piece)
		return;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; s/#include "catalog\/pg_class.h"/#include "access\/htup_details.h"\n#include "catalog\/pg_class.h"\n#include "utils\/syscache.h"/; print STDOUT $places + 0, "\n" if eof' src/partitions.c ;;
  partition_asked_about_at_each_key_that_is_dropped)
    OLD='	rowbranch_partition_taken_off = InvalidOid;
	refuse_to_take_off(piece, constraint_oid);' NEW='	refuse_to_take_off(piece, constraint_oid);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/partitions.c ;;
  partition_asked_about_as_any_constraint_is_dropped)
    OLD=' || get_constraint_type(constraint_oid) != CONSTRAINT_FOREIGN' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/partitions.c ;;
  partition_taken_off_ahead_of_the_library_not_asked_about)
    OLD='	rowbranch_ask_ahead_of_a_change_of_partitions(copyObject((AlterTableStmt *) fired->parsetree));
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/partitions.c ;;
  branch_read_by_the_alter_table_that_loads_the_library)
    OLD='	rowbranch_leave_the_branch_ahead_of_the_library((AlterTableStmt *) fired->parsetree);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/partitions.c ;;
  main_read_behind_the_alter_table_that_loads_the_library)
    OLD='	rowbranch_return_to_the_branch_left_ahead_of_the_library();
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/columns.c ;;
  branch_read_again_behind_a_statement_inside_the_one_that_loads_the_library)
    OLD='	if (rowbranch_recordings != NULL)
		return;
	left_ahead_of_the_library' NEW='	left_ahead_of_the_library' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  branch_left_ahead_of_the_library_returned_to_twice)
    OLD='	left_ahead_of_the_library = (BranchLeft) {NULL};
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  branch_left_ahead_of_the_library_returned_to_behind_a_failure)
    OLD=' || GetCurrentSubTransactionId() != left.subtransaction' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  branch_left_ahead_of_the_library_named_only_while_it_is_left)
    OLD='MemoryContextSwitchTo(TopTransactionContext);

	if (rowbranch_branch_of_the_session() != NULL)' NEW='CurrentMemoryContext;

	if (rowbranch_branch_of_the_session() != NULL)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  partition_taken_off_ahead_of_the_library_remembered_behind_the_transaction)
    OLD='	rowbranch_partition_taken_off = InvalidOid;
	asked_at_the_commit = InvalidOid;' NEW='	asked_at_the_commit = InvalidOid;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/partitions.c ;;
  change_of_partitions_looked_at_twice_where_the_library_was_there)
    OLD='rowbranch_recordings != NULL || !IsA(fired' NEW='!IsA(fired' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/partitions.c ;;
  partition_noted_by_a_call_of_the_event_trigger_function)
    OLD='!CALLED_AS_EVENT_TRIGGER(fcinfo) || ' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/partitions.c ;;
  partition_noted_at_another_event)
    OLD=' || strcmp(fired->event, "ddl_command_start") != 0' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/partitions.c ;;
  renamed_table_taken_for_one_that_an_alter_changes)
    OLD=' || !IsA(fired->parsetree, AlterTableStmt))' NEW=')' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/partitions.c ;;
  partition_taken_off_asked_about_by_a_statement_inside)
    OLD='	rowbranch_partition_taken_off = InvalidOid;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  partition_taken_off_forgotten_behind_a_statement_inside)
    OLD='		rowbranch_partition_taken_off = taken_off_in_the_caller;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  partition_taken_off_read_with_its_bounds_as_a_constraint)
    OLD=' SET constraint_exclusion = off' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  partition_taken_off_read_as_a_whole)
    in_function refuse_to_take_a_partition_off "WHERE leaf.isleaf" "WHERE leaf.relid = piece" ;;
  partition_with_no_partitions_of_its_own_read)
    in_function refuse_to_take_a_partition_off "        CONTINUE WHEN rows_of_the_piece IS NULL;
" "" ;;
  partition_taken_off_read_with_the_rights_of_its_owner)
    in_function find_broken_key "past_rights => takes_a_partition_off" "past_rights => false" ;;
  concurrent_detach_in_a_transaction_asks_the_branches_first)
    OLD='	rowbranch_refuse_a_concurrent_detach_in_a_transaction(statement->utilityStmt, context == PROCESS_UTILITY_TOPLEVEL);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  concurrent_detach_in_a_transaction_refused_ahead_of_a_read_only_one)
    OLD='if (XactReadOnly || !IsA(statement, AlterTableStmt))' NEW='if (!IsA(statement, AlterTableStmt))' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/partitions.c ;;
  table_not_enabled_called_enabled_where_a_key_is_refused)
    in_function refuse_rows_that_break_a_key "CASE WHEN EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.relid = held.conrelid) THEN" "CASE WHEN true THEN" ;;
  altered_table_named_ahead_of_its_lock)
    OLD='altered = AlterTableLookupRelation(alter, AlterTableGetLockLevel(alter->cmds));' NEW='altered = RangeVarGetRelid(alter->relation, NoLock, true);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/partitions.c ;;
  partition_named_ahead_of_its_lock)
    OLD='piece = RangeVarGetRelid(partition->name, lock, true);' NEW='piece = RangeVarGetRelid(partition->name, NoLock, true);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/partitions.c ;;
  locks_waited_for_in_a_read_only_transaction)
    OLD='alters_a_table && !XactReadOnly' NEW='alters_a_table' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  altered_table_looked_up_again_behind_an_event_trigger)
    OLD='	keep_to_what_is_locked(alter->relation, altered);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/partitions.c ;;
  partition_looked_up_again_behind_an_event_trigger)
    OLD='	keep_to_what_is_locked(partition->name, piece);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/partitions.c ;;
  names_kept_for_a_partition_put_on_alone)
    OLD='	keep_to_what_is_locked(alter->relation, altered);' NEW='	if (puts_on)
		keep_to_what_is_locked(alter->relation, altered);' perl -0pi -e '$places += s/\Q$ENV{OLD}\E/$ENV{NEW}/; $places += s/\tkeep_to_what_is_locked\(partition->name, piece\);/\tif (partition->bound != NULL)\n\t\tkeep_to_what_is_locked(partition->name, piece);/; print STDOUT $places == 2 ? 1 : 0, "\n" if eof' src/partitions.c ;;
  names_kept_for_the_next_run_of_the_statement)
    OLD='			statement = copyObject(statement);
			partition' NEW='			partition' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  writes_of_a_table_that_references_the_enabled_one_held_up)
    OLD='LockRelationOid(PG_GETARG_OID(0), ShareUpdateExclusiveLock);' NEW='LockRelationOid(PG_GETARG_OID(0), ShareRowExclusiveLock);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  partition_locked_against_changes_alone)
    OLD='ShareUpdateExclusiveLock : AccessExclusiveLock;' NEW='ShareUpdateExclusiveLock : AccessShareLock;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/partitions.c ;;
  partition_taken_off_concurrently_locked_against_readers)
    OLD='LOCKMODE	lock = partition->concurrent ? ShareUpdateExclusiveLock : AccessExclusiveLock;' NEW='LOCKMODE	lock = AccessExclusiveLock;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/partitions.c ;;
  default_partition_locked_behind_the_partition)
    OLD='	if (OidIsValid(default_partition))
		LockRelationOid(default_partition, AccessExclusiveLock);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/partitions.c ;;
  partition_waited_for_where_a_default_one_forbids_the_detach)
    OLD='	if (OidIsValid(default_partition) && partition->concurrent)
		return InvalidOid;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/partitions.c ;;
  table_waited_for_where_no_partition_can_be_put_on)
    OLD=' || get_rel_relkind(whole) != RELKIND_PARTITIONED_TABLE' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/partitions.c ;;
  partition_put_on_away_from_enabled_tables_waits_for_new_branches)
    in_function refuse_rows_of_a_partition "
        AND EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.relid = c.confrelid)" "" ;;
  one_key_of_a_partition_put_on_asked_about)
    in_function refuse_rows_of_a_partition "
       FROM pg_constraint c" "
       FROM (SELECT * FROM pg_constraint k WHERE k.contype = 'f' AND k.conrelid = piece ORDER BY k.oid LIMIT 1) c" ;;
  tables_alone_altered_on_main)
    OLD='if (alters_a_table && branch != NULL)' NEW='if (alters_a_table && branch != NULL && ((AlterTableStmt *) statement->utilityStmt)->objtype == OBJECT_TABLE)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  children_of_a_row_in_conflict_not_listed)
    in_function rows_in_conflict 'left_deleted_too => left_deleted_too) LOOP' 'left_deleted_too => left_deleted_too) WHERE false LOOP' ;;
  kept_rows_left_behind_by_conflicts)
    OLD='		SPI_finish();
		rowbranch_drop_rows_kept_after(kept_before);
' NEW='		SPI_finish();
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  merged_with_children_undecided)
    in_function decided_rows_taken_along 'IF hides_some IS NOT NULL THEN' 'IF false THEN' ;;
  children_kept_by_a_decision_deleted_by_merge)
    in_function take_from_branch 'merged, false, left_out => kept_along[array_position(tables_along, e.relid)])' 'merged, false)' ;;
  children_kept_by_a_decision_deleted_by_merge_under_policies)
    in_function take_from_branch 'merged, true, left_out => kept_along[array_position(tables_along, e.relid)])' 'merged, true)' ;;
  children_kept_by_a_decision_not_counted_by_merge)
    in_function take_from_branch 'listed := listed + changes_left_out;' 'NULL;' ;;
  children_kept_by_a_decision_not_written_on_the_branch)
    in_function take_from_source 'FROM %I a WHERE a.rb_now IS DISTINCT FROM NULL'"'" 'FROM %I a WHERE false AND a.rb_now IS DISTINCT FROM NULL'"'" ;;
  children_kept_by_a_decision_dropped_from_the_layer)
    in_function rows_kept_from_the_source_sql 'WHEN left_out IS NULL THEN' 'WHEN true THEN' ;;
  children_kept_by_a_decision_counted_as_taken)
    in_function changes_of_the_source_sql 'WHEN left_out IS NULL THEN' 'WHEN true THEN' ;;
  children_of_a_row_written_back_not_asked_about)
    in_function remember_rows_taken 'takes_rows_along boolean := EXISTS (' 'takes_rows_along boolean := false AND EXISTS (' ;;
  row_written_back_known_in_one_direction_alone)
    in_function rows_deleted_in_a_conflict 'IN ((compared.name, compared.source), (compared.source, compared.name))' '= (rows_deleted_in_a_conflict.taker, rows_deleted_in_a_conflict.giver)' ;;
  row_written_back_and_left_deleted_later_still_asks)
    in_function decide_rows 'IF met.inserts THEN' 'IF false THEN' ;;
  row_deleted_by_a_decision_not_remembered)
    in_function remember_rows_taken ' OR given.is_deleted AND takes_rows_along' '' ;;
  row_deleted_by_a_decision_forgotten_once_decided_again)
    in_function decide_rows ' AND d.is_written_back AND d.was_changed_by_the_giver IS NOT NULL;' ' AND d.is_written_back;' ;;
  row_deleted_by_a_decision_looked_for_on_the_wrong_side)
    in_function rows_deleted_beside_a_conflict "WHEN compared.name THEN 'rb_mine' ELSE 'rb_source' END" "WHEN compared.name THEN 'rb_mine' ELSE 'rb_mine' END" ;;
  row_written_back_taken_for_one_deleted_by_a_decision)
    in_function rows_deleted_beside_a_conflict 'AND %s.rb_there IS NULL' 'AND (true OR %s.rb_there IS NULL)' ;;
  children_kept_by_a_decision_lost_with_the_conflict)
    in_function rows_deleted_beside_a_conflict 'WHERE NOT d.is_written_back AND held.conrelid' 'WHERE false AND held.conrelid' ;;
  reference_kept_by_a_decision_lost_with_the_conflict)
    in_function rows_deleted_beside_a_conflict "WHERE NOT EXISTS (SELECT 1 FROM (%s) g WHERE %s OFFSET 0) OR" "WHERE false AND NOT EXISTS (SELECT 1 FROM (%s) g WHERE %s OFFSET 0) OR" ;;
  child_kept_by_a_decision_lost_once_the_other_side_has_the_row_again)
    in_function rows_deleted_beside_a_conflict "OR NOT EXISTS (SELECT 1" "OR false AND NOT EXISTS (SELECT 1" ;;
  reference_set_back_kept_by_an_old_decision)
    in_function rows_deleted_beside_a_conflict "OR NOT EXISTS (SELECT 1" "OR true OR NOT EXISTS (SELECT 1" ;;
  way_back_from_a_child_kept_not_told_by_merge)
    in_function refuse_keys_broken_by_the_writes " Where such a row was decided ''mine'' or ''refused'', rowbranch.resolve() with ''undecided'' takes that back." '' ;;
  way_back_from_a_child_kept_not_told_by_merge_from_the_source)
    in_function refuse_keys_broken_by_taking " Where such a row was decided ''mine'' or ''refused'', rowbranch.resolve() with ''undecided'' takes that back." '' ;;
  child_that_the_other_side_keeps_not_asked_about)
    in_function rows_taken_along 'asked, only_of, only_rows) LOOP' 'asked, only_of, only_rows) AS beside WHERE beside.kept_by IS NULL OR beside.kept_by = taker LOOP' ;;
  children_undecided_asked_about_beside_one_that_is_kept)
    in_function rows_taken_along 'WHEN kept_by[nth] IS NOT NULL THEN' 'WHEN false THEN' ;;
  child_decided_in_another_column_asked_about_its_reference)
    in_function rows_taken_along "ELSE 'rb_parent' END, clashing => 'rb_columns', refused_too => false) END)," "ELSE 'rb_parent' END, clashing => NULL, refused_too => false) END)," ;;
  hidden_key_cast_to_json_for_a_row_taken_already)
    in_function rows_taken 'rowbranch.changes_sql(tbl, compared, true)' 'rowbranch.changes_sql(tbl, compared, true, only_rows => pks)' ;;
  row_gone_with_another_refused)
    in_function rows_taken 'THEN x.rb_now IS NOT DISTINCT FROM NULL AND x.rb_parent IS NOT DISTINCT FROM NULL ELSE' 'THEN false ELSE' ;;
  row_changed_alike_refused)
    in_function rows_taken 'ELSE %s END AS rb_taken' 'ELSE false AND (%s) END AS rb_taken' ;;
  row_changed_in_other_columns_taken_for_one_changed_alike)
    in_function rows_taken " AND NOT rowbranch.same_values(ROW(%1\$s), ROW(%2\$s)) AND" ' AND' ;;
  row_changed_under_a_rule_taken_for_one_changed_alike)
    in_function rows_taken 'rowbranch.columns_by_rule(tbl, false)' 'NULL' ;;
  row_written_back_refused_again)
    in_function rows_taken 'x.rb_parent, %s FROM (%s) x) y' 'x.rb_parent, false AND %s FROM (%s) x) y' ;;
  row_changed_after_it_was_written_back_taken_for_taken)
    in_function rows_taken 'x.rb_parent, %s FROM (%s) x) y' 'x.rb_parent, true OR %s FROM (%s) x) y' ;;
  row_given_up_kept_without_an_error)
    in_function decide_between " t WHERE keep = 'theirs';" ' t;' ;;
  decision_left_standing_beside_a_row_taken_since)
    in_function decide_between 'd.pk = ANY (taken.recorded_keys) AND NOT d.is_written_back' 'false' ;;
  decision_dropped_by_a_role_that_only_reads)
    in_function decide_between "IF NOT has_any_column_privilege(" "IF keep = 'undecided' AND NOT has_any_column_privilege(" ;;
  decision_dropped_by_a_role_that_a_policy_lets_only_read)
    in_function decide_between 'IF taken.is_kept_from_the_role THEN' 'IF false THEN' ;;
  rows_changed_alike_told_to_a_role_that_a_policy_keeps_them_from)
    in_function rows_taken 'WHERE CASE WHEN %s THEN y.rb_taken' 'WHERE CASE WHEN true OR %s THEN y.rb_taken' ;;
  undecided_forgets_a_row_written_back)
    in_function decide_between 'd.pk = ANY (taken.keys_recorded) AND NOT d.is_written_back' 'd.pk = ANY (taken.keys_recorded)' ;;
  row_written_back_taken_for_decided)
    in_function is_decided_sql 'NOT rb_d.is_written_back AND ' '' ;;
  children_of_a_row_kept_not_asked_about_by_the_merge)
    in_function rows_deleted_in_a_conflict 'WHERE clashing IS NULL' 'WHERE false' ;;
  children_set_null_in_conflict_as_a_whole)
    in_function children_taken_along_sql 'THEN NULL::text[] ELSE %2$L END AS rb_columns' 'THEN NULL::text[] ELSE NULL::text[] END AS rb_columns' ;;
  children_deleted_by_cascade_not_asked_about)
    in_function keys_that_take_rows_along 'IN ('"'"'c'"'"', ' 'IN (' ;;
  children_set_null_not_asked_about)
    in_function keys_that_take_rows_along ''"'"'n'"'"', ' '' ;;
  children_set_default_not_asked_about)
    in_function keys_that_take_rows_along ', '"'"'d'"'"')' ')' ;;
  children_of_children_not_asked_about)
    in_function rows_taken_along 'x.rb_columns IS NULL AND %s %s' 'false AND %s %s' ;;
  children_let_go_by_both_sides_in_conflict)
    in_function children_taken_along_sql 'ELSE %6$s AND NOT %7$s END' 'ELSE %6$s END' ;;
  children_of_a_row_left_deleted_listed)
    in_function rows_deleted_in_a_conflict 'gone.side = taker AND NOT left_deleted_too' 'false' ;;
  children_of_a_child_left_deleted_listed)
    in_function rows_taken_along 'gone_on[nth] = taker AND NOT left_deleted_too' 'false' ;;
  children_of_a_row_left_deleted_refused_by_resolve)
    in_function rows_taken_along 'left_deleted_too) AS roots' 'false) AS roots' ;;
  children_of_a_child_left_deleted_refused_by_resolve)
    in_function rows_taken_along 'gone_on[nth] = taker AND NOT left_deleted_too' 'gone_on[nth] = taker' ;;
  columns_that_are_not_listed_written_by_resolve)
    in_function decide_between 'ARRAY[false, true]' 'ARRAY[true]' ;;
  children_that_reference_their_own_table_found_by_one_key)
    in_function rows_in_conflict '            only_rows := NULL;' '            NULL;' ;;
  own_clashes_of_a_child_not_listed)
    in_function clashes_of_children_sql '(%3$s || x.rb_columns)' '(x.rb_columns)' ;;
  hidden_children_passed_over_by_merge)
    in_function decided_rows_taken_along 'ELSE true END' 'ELSE false END' ;;
  children_listed_without_the_right_to_read_them)
    in_function rows_in_conflict 'IF NOT rowbranch.may_read(along.relid, caller) THEN' 'IF false THEN' ;;
  key_given_back_without_the_rows_that_followed)
    in_function refuse_rows_that_followed_the_row 'IF FOUND THEN' 'IF false THEN' ;;
  key_that_is_not_given_back_asked_about)
    in_function refuse_rows_that_followed_the_row ' AND rowbranch.is_made_of_one_of(tbl, c.confkey, given_back)' '' ;;
  generated_key_given_back_without_the_rows_that_followed)
    in_function is_made_of_one_of 'd.adnum = ANY (key)' 'false' ;;
  key_not_given_back_where_no_row_followed)
    in_function refuse_rows_that_followed_the_row ' WHERE followed.is_any;' ';' ;;
  children_of_a_child_kept_not_asked_about_by_the_merge)
    in_function rows_taken_along 'CONTINUE WHEN of_decisions AND gone_on[nth] <> giver;' 'CONTINUE WHEN of_decisions;' ;;
  children_of_a_row_that_met_under_a_rule_listed)
    in_function rows_in_conflict 'AND cardinality(x.rb_clash) IS DISTINCT FROM 0' 'AND (cardinality(x.rb_clash) IS DISTINCT FROM 0 OR x.rb_now IS NOT DISTINCT FROM NULL OR x.rb_parent IS NOT DISTINCT FROM NULL)' ;;
  rows_given_for_a_child_not_compared)
    in_function decide_rows 'IF rows_shown IS NOT NULL AND met.is_as_shown' 'IF rows_shown IS NOT NULL AND NOT EXISTS (SELECT 1 FROM rowbranch.keys_that_take_rows_along() c WHERE c.conrelid = decided) AND met.is_as_shown' ;;
  row_written_back_forgotten_when_the_giver_changes_it)
    in_function rows_deleted_in_a_conflict "AND d.was_changed_by_the_giver IS NOT NULL'," "AND d.was_changed_by_the_giver IS NOT NULL AND EXISTS (SELECT 1 FROM (' || replace(rowbranch.changes_sql(d.tbl, compared, true), '%', '%%') || ') x WHERE x.rb_parent_is_branch AND ' || rowbranch.key_list(d.tbl, 'rowbranch.same_key(x.%1\$I, k.%1\$I)', ' AND ') || ')'," ;;
  children_asked_about_after_the_decision_is_over)
    in_function rows_deleted_in_a_conflict 'NOT x.rb_parent_is_base AND NOT x.rb_parent_is_branch AND cardinality(x.rb_clash) IS DISTINCT FROM 0' 'true' ;;
  reference_compared_as_it_is_stored)
    in_function differs_in_columns_sql 'NOT rowbranch.same_values(ROW(%s), ROW(%s))' 'NOT record_image_eq(ROW(%s), ROW(%s))' ;;
  child_stored_otherwise_counted_as_changed)
    in_function has_values_of_sql 'rowbranch.same_values(ROW(%s), ROW(%s))' 'record_image_eq(ROW(%s), ROW(%s))' ;;
  row_kept_not_asked_about_a_constraint_not_valid)
    OLD='		standard_ExecutorStart(query_desc, eflags);
' NEW='		standard_ExecutorStart(query_desc, eflags);
	foreach_node(ModifyTableState, writer, query_desc->estate->es_auxmodifytables)
	{
		if (rowbranch_writes_are_copies && rowbranch_is_layer(RelationGetRelid(writer->resultRelInfo->ri_RelationDesc)))
			rowbranch_ask_no_check(writer);
	}
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  layer_named_where_a_row_kept_breaks_a_constraint)
    OLD='strncmp(raised->table_name, "layer_", strlen("layer_")) == 0)' NEW='false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  names_of_a_listed_row_not_held)
    OLD='OidIsValid(table_oid) ? relation_open(table_oid, AccessShareLock) : NULL' NEW='NULL' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/values.c ;;
  row_written_back_forgotten_by_a_rewrite)
    in_function keep_the_decisions ' AND NOT d.is_written_back' '' ;;
  row_written_back_kept_under_the_key_of_before_a_rewrite)
    in_function keep_the_decisions 'rowbranch.keep_the_rows_written_back(tbl, caller)' 'NULL' ;;
  row_written_back_forgotten_where_a_rewrite_wrote)
    OLD="strchr(rowbranch_rewrite.decisions_kept, ' ')" NEW='""' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  row_written_back_since_the_snapshot_not_renamed)
    OLD='is_asked_as_of_now = rowbranch_follows_what_is_there_now && ' NEW='is_asked_as_of_now = query_desc->operation == CMD_SELECT && rowbranch_follows_what_is_there_now && ' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  row_written_back_kept_under_the_key_of_before_a_rename)
    in_function follow_columns '    PERFORM rowbranch.rename_the_key_of_rows_written_back(storage);
' '' ;;
  decision_on_a_row_taken_along_dropped_by_a_rewrite)
    in_function changes_decided_about 'WHERE EXISTS' 'WHERE false AND EXISTS' ;;
  row_changed_by_the_giver_forgotten_by_a_rewrite)
    in_function renew_the_rows_written_back 'd.is_written_back, d.was_changed_by_the_giver' 'd.is_written_back, NOT d.was_changed_by_the_giver AS was_changed_by_the_giver' ;;
  row_set_back_compared_by_the_columns_with_a_rule_too)
    in_function is_set_back_sql 'rowbranch.columns_by_rule(tbl, false) AS without_a_rule(names)' '(SELECT NULL::text[]) AS without_a_rule(names)' ;;
  source_read_as_of_now_by_merge_from)
    in_function rows_of_the_source_sql 'CASE WHEN source_pin IS NOT NULL THEN' 'CASE WHEN false THEN' ;;
  child_written_back_for_another_row)
    in_function take_rows_of_the_other 'PERFORM rowbranch.refuse_the_row_for_another_parent(' 'PERFORM (' ;;
  child_not_written_back_while_any_other_row_has_the_value)
    in_function refuse_the_row_for_another_parent 'WHERE NOT EXISTS (' 'WHERE true OR NOT EXISTS (' ;;
  child_written_back_where_both_sides_handed_the_value_over)
    in_function refuse_the_row_for_another_parent 'WHERE NOT EXISTS (SELECT 1 FROM (SELECT * FROM (%s) pk WHERE %s) h' 'WHERE EXISTS (SELECT 1 FROM (SELECT p.* FROM (%s) pk WHERE %s) h' ;;
  child_written_back_for_a_row_that_had_another_value)
    in_function refuse_the_row_for_another_parent 'WHERE %s AND NOT %s OFFSET 0)' 'WHERE %s AND (true OR NOT %s) OFFSET 0)' ;;
  child_written_back_for_any_value_a_row_had_before)
    in_function refuse_the_row_for_another_parent 'rowbranch.same_key(o.%1$I, h.%1$I)' 'true' ;;
  child_not_written_back_where_both_sides_have_the_parent)
    in_function refuse_children_of_another_parent "rowbranch.key_list(held.confrelid, 'rowbranch.same_key(pk.%1\$I, (x.rb_parent).%1\$I)', ' AND '));" "CASE WHEN way_on IS NULL THEN rowbranch.key_list(held.confrelid, 'rowbranch.same_key(pk.%1\$I, (x.rb_parent).%1\$I)', ' AND ') ELSE 'false' END);" ;;
  reference_written_alone_not_asked_about)
    in_function refuse_the_row_for_another_parent '(x.rb_takes IS NULL OR x.rb_takes && %3$L)' 'x.rb_takes IS NULL' ;;
  reference_left_alone_asked_about_by_resolve)
    in_function refuse_the_row_for_another_parent ' OR x.rb_takes && %3$L)' ' OR true)' ;;
  child_written_back_asked_about_without_the_keys)
    in_function refuse_the_row_for_another_parent "= 'replica'" "= 'none'" ;;
  common_point_read_whole_for_a_child_written_back)
    in_function refuse_the_row_for_another_parent 'AND NOT %s OFFSET 0)' 'AND NOT %s)' ;;
  parent_of_a_child_written_back_not_held)
    in_function refuse_the_row_for_another_parent 'PERFORM rowbranch.hold(held.confrelid, false);' '' ;;
  child_not_written_back_with_the_hint_of_a_merge)
    in_function refuse_children_of_another_parent 'HINT = coalesce(way_on, ' 'HINT = coalesce(NULL, ' ;;
  child_taken_not_asked_about_after_the_merge)
    in_function take_from_branch 'parents_of.taken_of[nth]' 'NULL' ;;
  child_taken_not_asked_about_after_the_merge_from_the_source)
    in_function take_from_source 'IF rowbranch.has_references_taken(' 'IF false AND rowbranch.has_references_taken(' ;;
  child_taken_remembered_only_where_it_was_missing)
    in_function remember_rows_taken '(given.takes IS NULL OR a.attname = ANY (given.takes))' 'given.takes IS NULL' ;;
  child_taken_remembered_where_its_reference_was_not)
    in_function remember_rows_taken '(given.takes IS NULL OR a.attname = ANY (given.takes))' 'true' ;;
  child_asked_about_by_every_key_when_one_reference_was_taken)
    in_function rows_whose_reference_was_taken_sql ' AND d.columns_taken && %L' ' AND %L IS NOT NULL' ;;
  child_taken_twice_remembered_for_the_last_reference)
    in_function remember_rows_taken 'nullif(decisions.columns_taken || EXCLUDED.columns_taken' 'nullif(EXCLUDED.columns_taken' ;;
  reference_taken_forgotten_with_the_old_type_of_the_key)
    in_function renew_the_rows_written_back 'o.columns_taken, o.is_refused FROM' 'NULL::smallint[], o.is_refused FROM' ;;
  generated_reference_taken_not_remembered)
    in_function columns_of_the_reference 'AND read.refobjsubid > 0' 'AND false' ;;
  reference_taken_forgotten_when_the_other_side_takes_changes)
    in_function leave_the_decisions_behind ' AND d.columns_taken IS NULL)' ')' ;;
  row_written_back_known_as_such_after_the_other_side_took_it)
    in_function leave_the_decisions_behind 'SET was_changed_by_the_giver = NULL' 'SET was_changed_by_the_giver = d.was_changed_by_the_giver' ;;
  row_whose_reference_was_taken_counted_as_written_back)
    in_function rows_deleted_in_a_conflict 'AND d.was_changed_by_the_giver IS NOT NULL' 'AND d.is_written_back' ;;
  child_taken_counted_as_a_decision_by_merge)
    in_function take_from_branch ' AND NOT (d.is_written_back AND d.was_changed_by_the_giver IS NULL)' '' ;;
  row_written_back_forgotten_when_its_reference_is_taken)
    in_function remember_rows_taken 'coalesce(EXCLUDED.was_changed_by_the_giver, decisions.was_changed_by_the_giver)' 'EXCLUDED.was_changed_by_the_giver' ;;
  way_on_from_a_child_taken_not_told)
    in_function take_from_branch ', way_on => rowbranch.way_on_from_a_child_taken(c.conrelid, merged.source)' '' ;;
  way_on_from_a_child_taken_not_told_by_merge_from_the_source)
    in_function take_from_source ', way_on => way_on_of[nth]' '' ;;
  parents_of_the_children_taken_read_whole)
    in_function parent_of_a_child_sql ' OFFSET 0' '' ;;
  two_rows_that_need_each_other_not_decided)
    in_function refuse_the_row_for_another_parent 'CASE WHEN held.condeferrable' 'CASE WHEN false' ;;
  holder_in_conflict_decided_later_for_a_key_checked_at_once)
    in_function refuse_the_row_for_another_parent 'CASE WHEN held.condeferrable' 'CASE WHEN true' ;;
  holder_in_no_conflict_left_to_the_merge)
    in_function refuse_the_row_for_another_parent 'WHERE NOT x.rb_parent_is_base AND NOT x.rb_parent_is_branch AND cardinality(x.rb_clash) IS DISTINCT FROM 0 AND %s' 'WHERE %s' ;;
  any_conflict_leaves_a_holder_to_the_merge)
    in_function refuse_the_row_for_another_parent "rowbranch.key_list(held.confrelid, 'rowbranch.same_key(x.%1\$I, h.%1\$I)', ' AND ')" "'true'" ;;
  row_decided_leaves_its_children_to_another)
    in_function parents_before_resolving 'children_of := children_of || rowbranch.keep_parents(' 'children_of := children_of || NULL::text; PERFORM (' ;;
  row_that_keeps_its_value_asked_about_its_children)
    in_function parents_before_resolving 'deletes OR rowbranch.is_made_of_one_of(tbl, c.confkey, updated)' 'true' ;;
  row_that_is_deleted_not_asked_about_its_children)
    in_function parents_before_resolving 'deletes OR rowbranch.is_made_of_one_of(tbl, c.confkey, updated)' 'rowbranch.is_made_of_one_of(tbl, c.confkey, updated)' ;;
  row_that_is_updated_not_asked_about_its_children)
    in_function parents_before_resolving 'deletes OR rowbranch.is_made_of_one_of(tbl, c.confkey, updated)' 'deletes' ;;
  children_the_other_side_has_too_asked_about)
    in_function parents_before_resolving ', mine, kept), rowbranch.rows_of_sql(held.conrelid, giver))' ', mine, kept))' ;;
  children_of_a_row_decided_asked_about_without_the_keys)
    in_function parents_before_resolving "= 'replica'" "= 'none'" ;;
  children_of_a_row_decided_not_held)
    in_function parents_before_resolving 'PERFORM rowbranch.hold(held.conrelid, false);' '' ;;
  children_of_a_row_decided_read_as_the_branch)
    in_function take_rows_of_the_other "    PERFORM set_config('rowbranch.branch', 'main', true);
    PERFORM rowbranch.refuse_children_of_another_parent(" '    PERFORM rowbranch.refuse_children_of_another_parent(' ;;
  children_before_a_row_is_decided_read_as_the_branch)
    in_function parents_before_resolving "PERFORM set_config('rowbranch.branch', 'main', true);" '' ;;
  row_decided_with_the_hint_of_a_merge)
    in_function take_rows_of_the_other "way_on => format(" "way_on => nullif('', '') || format(" ;;
  holder_that_the_branch_alone_made_left_to_the_merge)
    in_function refuse_the_row_for_another_parent 'WHERE NOT x.rb_parent_is_base AND NOT' 'WHERE NOT' ;;
  holder_in_conflict_decided_later_only_for_a_key_that_starts_deferred)
    in_function refuse_the_row_for_another_parent 'CASE WHEN held.condeferrable' 'CASE WHEN held.condeferred' ;;
  child_both_sides_read_refused_beside_one_that_was_taken)
    in_function parents_before_resolving 'rowbranch.rows_whose_reference_was_taken_sql(held, taker, giver, rowbranch.rows_of_sql(held.conrelid, giver))' 'rowbranch.rows_of_sql(held.conrelid, giver)' ;;
  child_taken_changed_by_another_session_not_waited_for)
    in_function take_from_branch "merged.name, caller, waits_for_others => true, way_on =>" "merged.name, caller, waits_for_others => false, way_on =>" ;;
  row_decided_while_another_session_takes_its_child)
    in_function branch_held_to_decide "IF keep = 'theirs' THEN
        PERFORM 1 FROM" "IF false THEN
        PERFORM 1 FROM" ;;
  branch_held_for_a_decision_in_two_steps)
    in_function branch_held_to_decide "LOCK TABLE rowbranch.merge_rule_list IN ROW SHARE MODE;" "LOCK TABLE rowbranch.merge_rule_list IN ROW SHARE MODE;
    PERFORM 1 FROM rowbranch.branch_list b WHERE b.name = branch FOR KEY SHARE;" ;;
  child_taken_loses_its_reference_to_the_action)
    in_function parents_before_resolving 'CASE WHEN rowbranch.has_references_taken(held.conrelid, taker, giver) THEN' 'CASE WHEN false THEN' ;;
  child_taken_and_changed_since_asked_about)
    in_function parents_before_resolving 'WHERE %s AND NOT %s OFFSET 0)' 'WHERE %s AND (true OR NOT %s) OFFSET 0)' ;;
  child_taken_that_keeps_its_reference_refused)
    in_function refuse_children_that_lost_their_reference 'WHERE %s AND %s OFFSET 0)' 'WHERE %s AND (true OR %s) OFFSET 0)' ;;
  child_without_a_parent_left_on_the_branch)
    in_function refuse_keys_broken_by_taking ' OR c.confrelid = ANY (changed_by_the_source)))' '))' ;;
  key_not_enforced_asked_about_by_merge_from_the_source)
    in_function refuse_keys_broken_by_taking ' AND c.conenforced' '' ;;
  reference_with_a_period_that_is_not_enforced_refused)
    in_function refuse_a_reference_with_a_period ' AND c.conenforced' '' ;;
  child_of_a_key_with_a_period_taken)
    in_function take_rows_of_the_other 'PERFORM rowbranch.refuse_a_reference_with_a_period(tbl, met.inserts, met.updated);' '' ;;
  reference_with_a_period_written_alone_taken)
    in_function refuse_a_reference_with_a_period '(inserts OR rowbranch.is_made_of_one_of(tbl, c.conkey, updated))' 'inserts' ;;
  reference_with_a_period_left_alone_refused)
    in_function refuse_a_reference_with_a_period '(inserts OR rowbranch.is_made_of_one_of(tbl, c.conkey, updated))' 'true' ;;
  reference_with_a_period_to_a_table_not_enabled_refused)
    in_function refuse_a_reference_with_a_period 'JOIN rowbranch.enabled' 'LEFT JOIN rowbranch.enabled' ;;
  row_referenced_with_a_period_refused)
    in_function refuse_a_reference_with_a_period 'c.conrelid = tbl AND' '(c.conrelid = tbl OR c.confrelid = tbl) AND' ;;
  foreign_keys_looked_for_by_merge_from_the_source_where_there_are_none)
    in_function take_from_source 'with_keys := EXISTS (' 'with_keys := true OR EXISTS (' ;;
  keys_that_reference_a_table_taken_not_looked_for)
    in_function take_from_source " OR c.confrelid = ANY (changed_by_the_taker || changed_by_the_source)));" '));' ;;
  keys_of_a_table_taken_not_looked_for)
    in_function take_from_source '(c.conrelid = ANY (changed_by_the_taker || changed_by_the_source) OR ' '(' ;;
  checks_waiting_looked_for_in_no_table_by_merge_from_the_source)
    in_function take_from_source "WHERE c.contype = 'f' AND c.condeferrable" 'WHERE false' ;;
  checks_waiting_before_a_merge_looked_for_where_they_start_deferred)
    in_function merge_body "WHERE c.contype = 'f' AND c.condeferrable" "WHERE c.contype = 'f' AND c.condeferred" ;;
  keys_of_a_merged_table_to_itself_not_looked_for)
    in_function take_from_branch 'OR c.confrelid = ANY (changed)))' 'OR c.confrelid = ANY (changed)) AND c.conrelid <> c.confrelid)' ;;
  parent_of_a_child_written_back_read_where_the_branch_was_made)
    in_function refuse_the_row_for_another_parent 'rowbranch.common_point_sql(held.confrelid, compared)' 'rowbranch.read_sql(held.confrelid, compared.pin, NULL, true, compared.layers_under, compared.pins_under)' ;;
  generated_reference_written_back_not_asked_about)
    in_function refuse_the_row_for_another_parent 'rowbranch.columns_of_the_reference(held)' 'held.conkey' ;;
  foreign_keys_looked_for_where_there_are_none)
    in_function take_from_branch 'with_keys := EXISTS (' 'with_keys := true OR EXISTS (' ;;
  keys_that_reference_a_merged_table_not_looked_for)
    in_function take_from_branch '(c.conrelid = ANY (changed) OR c.confrelid = ANY (changed))' '(c.conrelid = ANY (changed))' ;;
  keys_of_a_merged_table_not_looked_for)
    in_function take_from_branch '(c.conrelid = ANY (changed) OR c.confrelid = ANY (changed))' '(c.confrelid = ANY (changed))' ;;
  checks_waiting_before_a_merge_looked_for_in_no_table)
    in_function merge_body "WHERE c.contype = 'f' AND c.condeferrable" 'WHERE false' ;;
  branch_given_written_by_a_statement)
    OLD='refuse_writes_of_a_branch_given(query_desc->plannedstmt);' NEW=';' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  main_written_while_its_rows_are_taken)
    OLD='else if (rowbranch_is_enabled_table(written_oid))' NEW='else if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  branch_given_not_to_be_explained_about)
    OLD='!claims_as_it_starts && (eflags & EXEC_FLAG_EXPLAIN_ONLY) == 0' NEW='!claims_as_it_starts' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  branch_given_not_to_be_locked)
    OLD='!claims_as_it_starts && (eflags & EXEC_FLAG_EXPLAIN_ONLY) == 0' NEW='(eflags & EXEC_FLAG_EXPLAIN_ONLY) == 0' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  main_copied_into_while_its_rows_are_taken)
    OLD='			rowbranch_refuse_write_of_a_branch_given(branch);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  main_truncated_while_its_rows_are_taken)
    OLD='	rowbranch_refuse_write_of_a_branch_given(NULL);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  branch_given_takes_changes_itself)
    OLD='strcmp(body_name_of(fcinfo), "merge_from_body") == 0)
		rowbranch' NEW='false)
		rowbranch' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  branch_given_forgotten_after_a_call_within)
    OLD='		branches_given = branches_given_in_the_caller;' NEW='		branches_given = NULL;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  branch_given_to_the_innermost_call_alone)
    OLD='given != NULL; given = given->outer)' NEW='given == branches_given && given != NULL; given = given->outer)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  branch_given_to_resolve_written)
    OLD='	if (takes_changes && !PG_ARGISNULL(0))' NEW='	if (merges(body_name_of(fcinfo)) && !PG_ARGISNULL(0))' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  rows_written_back_kept_as_the_owner)
    in_function keep_the_rows_written_back 'rowbranch.keep_rows(caller,' 'rowbranch.keep_rows(current_user::regrole,' ;;
  rows_written_back_renewed_as_the_owner)
    in_function renew_the_rows_written_back 'rowbranch.rows_as(caller,' 'rowbranch.rows_as(current_user::regrole,' ;;
  key_written_back_read_as_the_owner)
    in_function remember_rows_taken 'rowbranch.rows_as(caller,' 'rowbranch.rows_as(current_user::regrole,' ;;
  children_of_a_row_the_other_side_set_back_asked_about)
    in_function rows_deleted_in_a_conflict 'k.rb_changed THEN %s OR %s ELSE' 'k.rb_changed THEN %4$s ELSE' ;;
  children_of_a_row_set_back_where_it_was_written_back_asked_about)
    in_function rows_deleted_in_a_conflict 'k.rb_changed THEN %s OR %s ELSE' 'k.rb_changed THEN %5$s ELSE' ;;
  children_of_a_child_written_back_and_deleted_again_asked_about)
    in_function rows_deleted_in_a_conflict 'ELSE %6$s.rb_there IS NULL AND %5$s END' 'ELSE false END' ;;
  child_written_back_as_it_was_taken_for_set_back)
    in_function rows_deleted_in_a_conflict 'ELSE %6$s.rb_there IS NULL AND %5$s END' 'ELSE %5$s END' ;;
  row_written_back_again_known_as_before)
    in_function remember_rows_taken 'was_changed_by_the_giver = coalesce(EXCLUDED.was_changed_by_the_giver, decisions.was_changed_by_the_giver)' 'was_changed_by_the_giver = decisions.was_changed_by_the_giver' ;;
  row_written_back_remembered_after_merge)
    in_function merge_body '(merged.name, merged.source));' '(merged.name, merged.source)) AND NOT d.is_written_back;' ;;
  row_written_back_remembered_after_merge_from_the_source)
    in_function take_from_source 'PERFORM rowbranch.leave_the_decisions_behind(taker.name, taker.source);' 'DELETE FROM rowbranch.decisions d WHERE (d.taker, d.giver) IN ((taker.name, taker.source), (taker.source, taker.name)) AND NOT d.is_written_back;' ;;
  key_given_back_without_the_rows_that_were_set_null)
    in_function refuse_rows_that_followed_the_row "c.confupdtype IN ('c', 'n', 'd')" "c.confupdtype = 'c'" ;;
  open_change_of_a_child_not_waited_for)
    in_function refuse_children_of_another_parent 'IF FOUND AND waits_for_others THEN' 'IF false THEN' ;;
  open_update_of_a_child_not_waited_for)
    in_function refuse_children_of_another_parent 'FOR SHARE OF fk' 'FOR KEY SHARE OF fk' ;;
  child_left_to_the_commit_not_waited_for)
    in_function take_from_branch "IF call = 'merge' THEN" 'IF false THEN' ;;
  key_not_validated_left_to_the_commit_by_merge)
    in_function refuse_keys_broken_by_merging 'keys_left_to_the_commit() c WHERE c.conrelid = ANY (changed) OR c.confrelid = ANY (changed)' 'keys_left_to_the_commit() c WHERE c.convalidated AND (c.conrelid = ANY (changed) OR c.confrelid = ANY (changed))' ;;
  row_written_back_recorded_under_the_key_given)
    in_function remember_rows_taken "rowbranch.recorded_key_sql(remember_rows_taken.tbl, 'x')" "format('jsonb_build_object(%s)', rowbranch.key_list(remember_rows_taken.tbl, '%1\$L, x.%1\$I', ', '))" ;;
  row_written_back_recorded_with_the_path_of_the_caller)
    in_function decide_rows "'pg_catalog, pg_temp', true) AS given(recorded_key jsonb)" 'caller_path, true) AS given(recorded_key jsonb)' ;;
  tables_beside_a_child_asked_for_by_resolve)
    in_function rows_in_conflict 'caller, call, asked) LOOP' 'caller, call) LOOP' ;;
  merge_asks_unique_indexes_at_once)
    OLD='late = rowbranch_ask_unique_indexes_late(query_desc->estate, false);' NEW='late = NULL;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  merge_asks_no_unique_index_again)
    OLD='if (late_index->entries_that_met_another != NIL)' NEW='if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/late.c ;;
  merge_asks_unique_indexes_before_its_actions)
    OLD='if (!late->has_entries_to_ask_about)' NEW='if (true)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/late.c ;;
  trigger_under_a_merge_asks_late)
    OLD='check == UNIQUE_CHECK_YES && rowbranch_statement.is_part_of_a_merge;' NEW='check == UNIQUE_CHECK_YES;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/late.c ;;
  merge_puts_two_entries_without_overlaps)
    OLD='if (index_info->ii_ExclusionOps != NULL)' NEW='if (index_info->ii_ExclusionOps != NULL && !index_info->ii_WithoutOverlaps)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/late.c ;;
  merge_asks_about_rows_it_replaced)
    OLD='if (!is_row_still_there(late->table, &place_now, row))' NEW='if (is_row_still_there(late->table, &place_now, row) && false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/late.c ;;
  merge_asks_about_every_row_it_put_under_an_exclusion)
    OLD='if (meets_another(late, row))' NEW='if (true)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/late.c ;;
  merge_asks_about_no_row_it_put_under_an_exclusion)
    OLD='if (meets_another(late, row))' NEW='if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/late.c ;;
  merge_asks_about_the_place_before_its_actions)
    OLD='check_exclusion_constraint(late->table, late->index, index_info, &place_now,' NEW='check_exclusion_constraint(late->table, late->index, index_info, &entry->t_self,' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/late.c ;;
  exclusions_of_the_layer_asked_at_once)
    in_function free_values_sql '(SELECT rowbranch.values_are_asked_about_later(%13$L::regclass) OR rowbranch.taken_value(%4$L' '(SELECT rowbranch.taken_value(%4$L' ;;
  key_of_a_child_read_as_its_place)
    OLD='	place = bytes_of(PG_GETARG_HEAPTUPLEHEADER(0));
	PG_RETURN_BOOL' NEW='	{
		HeapTupleHeader given = PG_GETARG_HEAPTUPLEHEADER(0);
		bool		is_null;
		PlaceOfARow row = {.tid = *DatumGetItemPointer(GetAttributeByNum(given, 2, &is_null))};

		place = bytes_of_place(InvalidOid, &row);
	}
	PG_RETURN_BOOL' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  indexes_asked_late_held_by_the_statement_within)
    OLD='	CurrentResourceOwner = asked_late->owner;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/late.c ;;
  indexes_asked_late_without_the_lock_of_their_table)
    OLD='table_open(RelationGetRelid(table), RowExclusiveLock)' NEW='table_open(RelationGetRelid(table), NoLock)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/late.c ;;
  triggers_of_an_action_held_by_the_statement_within)
    OLD='			CurrentResourceOwner = rowbranch_statement.owner;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  indexes_asked_late_after_an_error)
    OLD='		rowbranch_leave_unique_indexes_to_the_end(late);
	}
	PG_CATCH();
	{
		rowbranch_ask_unique_indexes_at_once(late);
' NEW='		rowbranch_leave_unique_indexes_to_the_end(late);
	}
	PG_CATCH();
	{
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  child_in_a_plain_table_moved_twice)
    OLD='!rowbranch_have_values_met() && !rowbranch_is_enabled_table(trigger->tgconstrrelid)' NEW='!rowbranch_is_enabled_table(trigger->tgconstrrelid)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  value_no_row_took_moved_without_a_note)
    OLD=' && !rowbranch_have_values_met())
		return false;' NEW=')
		return false;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  children_of_a_child_moved_twice)
    OLD='if (estate->es_top_eflags & EXEC_FLAG_SKIP_TRIGGERS)' NEW='if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  children_in_partitions_not_moved)
    OLD='"UPDATE %s%s x SET ", table->rd_rel->relkind == RELKIND_PARTITIONED_TABLE ? "" : "ONLY "' NEW='"UPDATE %s%s x SET ", "ONLY "' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  default_without_a_parent_left_by_an_exchange)
    OLD=' || key.action == F_RI_FKEY_SETDEFAULT_UPD' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  children_between_two_values_asked_about)
    OLD=' && (rowbranch_rows_given->leaves_some_out || key.action == F_RI_FKEY_SETDEFAULT_UPD)' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  child_of_an_exchanged_value_moved_twice)
    OLD='	place = bytes_of_place(InvalidOid, &row);
	PG_RETURN_BOOL(hash_search(children->places, &place, HASH_FIND, NULL) != NULL);' NEW='	PG_RETURN_BOOL(true);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  child_of_an_exchanged_value_moved_twice_on_a_branch)
    OLD='	place = bytes_of(PG_GETARG_HEAPTUPLEHEADER(0));
	PG_RETURN_BOOL(hash_search(children->places, &place, HASH_FIND, NULL) != NULL);' NEW='	PG_RETURN_BOOL(true);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  child_of_a_parent_that_moved_twice_left_behind)
    OLD='	MovedParent *before = moved_before(key, fired);' NEW='	MovedParent *before = moved_before(key, fired) == NULL ? NULL : NULL;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  child_written_by_a_trigger_left_behind)
    OLD='			row->tid = header->t_ctid;' NEW='			break;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  child_added_by_a_trigger_moved)
    OLD='	GetActiveSnapshot()->curcid = rowbranch_rows_given->first_command;
	if (SPI_execute' NEW='	if (SPI_execute' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  parent_written_by_a_trigger_forgotten)
    OLD='	follow_moved_parents();
	return' NEW='	return' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  child_the_merge_moved_between_partitions_forgotten)
    OLD='		if (from.table_oid != to.table_oid)' NEW='		if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  parent_moved_between_partitions_not_refused)
    OLD='	if (place == NULL && key->column_count > 1)' NEW='	if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  child_a_trigger_moved_between_partitions_left_behind)
    OLD='	if (!follow_row(&row))' NEW='	if (!follow_row(&row) && false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  moves_of_a_parent_by_two_keys_confused)
    OLD='		return bytes_of_place(key->form->oid, row);' NEW='		return bytes_of_place(InvalidOid, row);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  parents_of_a_branch_confused)
    OLD='		append_value(&bytes, value, TupleDescCompactAttr(parent->tts_tupleDescriptor, attno - 1));' NEW='		(void) value;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  child_another_session_wrote_left_behind)
    OLD='	if (children->are_of_the_value_acted_on &&' NEW='	if (false &&' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  inherited_value_asked_about_at_once)
    OLD='		PG_RETURN_BOOL(true);
	if (given == NULL)' NEW='		PG_RETURN_BOOL(true);
	if (true)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  inherited_value_not_asked_about_again)
    OLD='list_member_oid(rowbranch_rows_given->tables_to_ask_about, PG_GETARG_OID(0))' NEW='false' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  copy_of_an_inherited_row_meets_a_value_in_a_merge)
    OLD=' && rowbranch_rows_given == NULL)))
			holding' NEW=')))
			holding' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  value_exchanged_before_the_taking_refused)
    OLD='	if (rowbranch_writes_are_copies)
		PG_RETURN_BOOL(true);' NEW='	if (rowbranch_writes_are_copies)
		PG_RETURN_BOOL(false);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  value_of_two_rows_left_by_the_taking)
    OLD='	if (!rowbranch_statement.is_part_of_a_merge)
		PG_RETURN_BOOL(false);' NEW='	if (!rowbranch_statement.is_part_of_a_merge)
		PG_RETURN_BOOL(true);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  rows_taken_before_meet_the_taking)
    OLD='IF new_layer = taker.layer OR combined_of[nth] > 0 THEN' NEW='IF new_layer = taker.layer THEN' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  rows_another_branch_reads_deleted_by_the_taking)
    in_function take_from_source 'UPDATE %1$s l SET rb_dead = true WHERE NOT l.rb_dead AND' 'DELETE FROM %1$s l WHERE' ;;
  actions_of_a_merge_ask_unique_indexes_at_once)
    OLD='		return rowbranch_statement.is_part_of_a_merge;' NEW='		return is_of_a_merge(query_desc);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  last_question_of_a_merge_left_for_later)
    OLD='		return rowbranch_statement.is_part_of_a_merge;' NEW='		return is_of_a_merge(query_desc) || rowbranch_statement.is_part_of_a_merge;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  bound_role_asked_about_no_statement)
    OLD='if ((permission->requiredPerms & RIGHTS_TO_WRITE) == 0)' NEW='if (OidIsValid(permission->relid))' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  bound_role_asked_about_the_branch_of_the_session)
    OLD='return is_marked(reference, PERMISSION_HOLDER_MARK) ? reference->alias->aliasname : "main";' NEW='return rowbranch_branch_of_the_session() != NULL ? rowbranch_branch_of_the_session() : "main";' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  bound_role_copies_into_main_only)
    OLD='	rowbranch_note_planned_for_the_branch(table_item->p_rte);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  bound_role_asked_as_the_caller_of_a_view)
    OLD='asked_roles = OidIsValid(permission->checkAsUser) && !has_the_rights_of_the_rule ?' NEW='asked_roles = false ?' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  bound_role_kept_from_tables_not_enabled)
    OLD='return rowbranch_is_enabled_table(written_oid) ? binding_that_keeps(asked_role, branch) : NULL;' NEW='return binding_that_keeps(asked_role, branch);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  bound_role_writes_what_the_extension_keeps)
    OLD='	if (rowbranch_is_kept_by_the_extension(written_oid))' NEW='	if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  bound_role_writes_an_enabled_table_through_its_parent)
    OLD='reaches_heirs ? rowbranch_enabled_table_under(permission->relid) : permission->relid;' NEW='reaches_heirs ? permission->relid : permission->relid;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  bound_role_writes_an_enabled_table_through_the_parent_of_its_parent)
    OLD='find_all_inheritors(table_oid, NoLock, NULL)' NEW='find_inheritance_children(table_oid, NoLock)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  bound_role_kept_from_the_rows_of_a_parent_alone)
    OLD='reference->inh && (permission->requiredPerms' NEW='(permission->requiredPerms' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  bound_role_kept_from_an_insert_into_a_parent)
    OLD='reference->inh && (permission->requiredPerms & (ACL_UPDATE | ACL_DELETE)) != 0;' NEW='true;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  bound_owner_kept_from_its_own_branch)
    OLD='return rowbranch_is_kept_by_the_extension(written_oid) && user == rowbranch_owner_of_relation(written_oid);' NEW='return false;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  bindings_hold_a_superuser)
    OLD='if (superuser_arg(asked_role))' NEW='if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  bindings_hold_the_named_role_only)
    OLD='OidIsValid(bound_role) && has_privs_of_role(asked_role, bound_role)' NEW='OidIsValid(bound_role) && asked_role == bound_role' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  bindings_hold_a_member_without_the_privileges)
    OLD='OidIsValid(bound_role) && has_privs_of_role(asked_role, bound_role)' NEW='OidIsValid(bound_role) && is_member_of_role(asked_role, bound_role)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  first_binding_decides_for_a_role_with_two)
    OLD='			continue;
		bound_role = role_bound_by(binding->bound);' NEW='			return has_privs_of_role(asked_role, role_bound_by(binding->bound)) ? NULL : binding;
		bound_role = role_bound_by(binding->bound);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  bound_role_truncates_any_branch)
    OLD='		rowbranch_ask_the_bindings_about_a_truncate(lfirst_oid(cell), branch);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  bound_role_truncates_main)
    OLD='	if (access == OAT_TRUNCATE && class_oid == RelationRelationId)' NEW='	if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  bound_role_truncates_what_the_extension_keeps)
    OLD='binding = binding_broken_on(asked_role, table_oid, branch);' NEW='binding = rowbranch_is_enabled_table(table_oid) ? binding_that_keeps(asked_role, branch) : NULL;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  truncate_asked_as_the_bound_owner)
    OLD='is_lookup_of_a_key(range_table) || rowbranch_rows_are_truncated)' NEW='is_lookup_of_a_key(range_table))' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  foreign_key_asked_as_the_bound_owner)
    OLD='if (asked_about == STATEMENT_OF_THE_KEY || is_lookup' NEW='if (is_lookup' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  row_locked_under_a_key_action_not_asked)
    OLD='starting = is_started_by_a_key(query_desc, eflags) ?' NEW='starting = is_started_by_a_key(query_desc, eflags) || (InNoForceRLSOperation() && only_reads) ?' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  trigger_under_a_foreign_key_not_asked)
    OLD='starting = is_started_by_a_key(query_desc, eflags) ?' NEW='starting = InNoForceRLSOperation() ?' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  function_in_sql_taken_for_a_key_action)
    OLD='starting = is_started_by_a_key(query_desc, eflags) ?' NEW='starting = InNoForceRLSOperation() && (eflags & EXEC_FLAG_SKIP_TRIGGERS) != 0 ?' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  key_statement_that_did_not_start_still_noted)
    OLD='		rowbranch_note_start_of_a_key_statement(NO_KEY_STATEMENT);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  bound_role_reaches_main_through_a_foreign_key)
    OLD='if (starting != NO_KEY_STATEMENT && !only_reads)' NEW='if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  rule_that_returns_rows_taken_for_a_read)
    OLD='if (starting != NO_KEY_STATEMENT && !only_reads)' NEW='if (starting != NO_KEY_STATEMENT && query_desc->operation != CMD_SELECT)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  role_behind_a_rule_not_noted)
    OLD='if (binding_that_keeps(asked_role, NULL) != NULL)
			rowbranch_note' NEW='if (kind == STATEMENT_OF_THE_KEY && binding_that_keeps(asked_role, NULL) != NULL)
			rowbranch_note' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  bound_role_writes_under_a_key_by_its_own_rule)
    OLD='			return STATEMENT_OF_A_RULE;' NEW='			return STATEMENT_OF_THE_KEY;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  bound_role_writes_what_the_extension_keeps_by_a_rule)
    OLD='!is_the_extension_at_work(permission->checkAsUser, permission->relid))' NEW='!rowbranch_is_kept_by_the_extension(permission->relid))' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  condition_of_a_rule_taken_for_its_statement)
    OLD='(permission->requiredPerms & RIGHTS_TO_WRITE) != 0 && !is_the_extension_at_work(permission->checkAsUser' NEW='!is_the_extension_at_work(permission->checkAsUser' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  rule_asked_as_its_owner_alone)
    OLD='has_the_rights_of_the_rule = asked_about == STATEMENT_OF_A_RULE && permission->checkAsUser == GetUserId();' NEW='has_the_rights_of_the_rule = false;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  rule_asked_as_the_caller_of_a_view)
    OLD='asked_about == STATEMENT_OF_A_RULE && permission->checkAsUser == GetUserId();' NEW='asked_about == STATEMENT_OF_A_RULE;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  rule_asked_as_the_action_of_the_key)
    OLD='binding != NULL && kind == STATEMENT_OF_THE_KEY && rowbranch' NEW='binding != NULL && rowbranch' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  key_action_behind_a_rule_not_asked_as_its_owner)
    OLD='			rowbranch_note_who_writes_by_a_rule(action);' NEW='			(void) action;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  trigger_behind_a_rule_not_asked_as_its_owner)
    OLD='		roles = roles_that_write(outer);' NEW='		roles = list_difference_oid(roles_that_write(outer), outer->writers_by_rules);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/asked.c ;;
  key_action_beside_any_rule_asked_as_its_owner)
    OLD='kind == STATEMENT_OF_A_RULE && is_referenced_by_a_key(rt_fetch(written_index, action->rtable)->relid)' NEW='kind == STATEMENT_OF_A_RULE' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  key_statement_noted_while_it_starts)
    OLD='	key_statement = NO_KEY_STATEMENT;
	if (previous' NEW='	if (previous' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  key_action_asked_of_the_last_statement_that_ended)
    OLD='	innermost = asked->outer;
}' NEW='	innermost = asked->kind == A_STATEMENT ? NULL : asked->outer;
}' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/asked.c ;;
  key_action_refused_in_a_table_not_enabled)
    OLD='kind == STATEMENT_OF_THE_KEY && rowbranch_is_enabled_table(written_oid)' NEW='kind == STATEMENT_OF_THE_KEY' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  key_action_asked_as_the_caller_of_a_view)
    OLD='OidIsValid(permission->checkAsUser) ? list_make1_oid(permission->checkAsUser) : roles_behind(asked)' NEW='roles_behind(asked)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/asked.c ;;
  key_action_asked_as_any_other_statement)
    OLD='acting != NULL ? roles_that_write(acting) : rowbranch_roles_asked()' NEW='rowbranch_roles_asked()' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/asked.c ;;
  key_action_asked_about_the_view_itself)
    OLD=' || get_rel_relkind(permission->relid) == RELKIND_VIEW' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/asked.c ;;
  key_action_not_asked_of_an_insert)
    OLD='if ((permission->requiredPerms & RIGHTS_TO_WRITE) == 0 || get_rel_relkind' NEW='if ((permission->requiredPerms & (ACL_UPDATE | ACL_DELETE)) == 0 || get_rel_relkind' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/asked.c ;;
  key_action_asked_about_what_is_read)
    OLD='if ((permission->requiredPerms & RIGHTS_TO_WRITE) == 0 || get_rel_relkind' NEW='if (get_rel_relkind' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/asked.c ;;
  key_action_asked_about_the_first_table_of_a_statement)
    OLD='			continue;
		roles = list_concat' NEW='			return NIL;
		roles = list_concat' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/asked.c ;;
  key_action_on_a_branch_asked_of_the_extension_too)
    OLD=' || rowbranch_is_kept_by_the_extension(permission->relid))' NEW=')' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/asked.c ;;
  trigger_after_a_key_action_asked_as_the_owner_of_the_table)
    OLD='		roles = roles_that_write(outer);' NEW='		roles = NIL;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/asked.c ;;
  trigger_before_a_key_action_asked_as_the_owner_of_the_table)
    OLD='		roles = roles_behind(outer);' NEW='		roles = NIL;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/asked.c ;;
  definer_function_asked_as_its_caller_under_a_key_action)
    OLD='	lends = ((Form_pg_proc) GETSTRUCT(function_tuple))->prosecdef;' NEW='	lends = false;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/asked.c ;;
  function_with_settings_taken_for_a_definer_function)
    OLD='	lends = ((Form_pg_proc) GETSTRUCT(function_tuple))->prosecdef;' NEW='	lends = true;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/asked.c ;;
  role_taken_by_a_function_asked_as_the_role_before)
    OLD='if ((asked->security_context & SECURITY_LOCAL_USERID_CHANGE) == 0)' NEW='if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/asked.c ;;
  refresh_asked_as_the_role_that_calls_it)
    OLD='if ((asked->security_context & ~outer->security_context & SECURITY_RESTRICTED_OPERATION) == 0)' NEW='if (true)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/asked.c ;;
  trigger_not_asked_about_the_rights_it_has)
    OLD='return list_append_unique_oid(roles, asked->user);' NEW='return roles != NIL ? roles : list_append_unique_oid(roles, asked->user);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/asked.c ;;
  trigger_of_the_role_that_fires_it_asked_as_that_role)
    OLD='else if (asked->user == outer->user)' NEW='else if (asked->user == outer->user && (asked->security_context & SECURITY_LOCAL_USERID_CHANGE) != 0)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/asked.c ;;
  copy_not_noted_for_its_triggers)
    OLD=' && !IsA(utility, CopyStmt)' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/asked.c ;;
  truncate_not_noted_for_its_triggers)
    OLD=' && !IsA(utility, TruncateStmt)' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/asked.c ;;
  second_role_behind_a_key_action_not_noted)
    OLD='role == user || list_member_oid(roles_noted_for(user), role)' NEW='role == user || roles_noted_for(user) != NIL' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/asked.c ;;
  key_action_of_the_same_role_noted)
    OLD='acting == NULL || acting->user == user || role == user' NEW='role == user' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/asked.c ;;
  role_noted_before_it_is_bound)
    OLD='if (binding_that_keeps(asked_role, NULL) != NULL)
			rowbranch_note' NEW='if (true)
			rowbranch_note' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  trigger_that_waited_asked_as_the_owner_of_the_table)
    OLD='asked->is_inside_a_trigger ? roles_noted_for(asked->user)' NEW='false ? roles_noted_for(asked->user)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/asked.c ;;
  statement_after_a_key_action_asked_as_a_trigger_that_waited)
    OLD='asked->is_inside_a_trigger ? roles_noted_for(asked->user)' NEW='true ? roles_noted_for(asked->user)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/asked.c ;;
  trigger_that_waited_asked_as_the_one_who_fires_it)
    OLD='fires_what_waited ? TRIGGERS_THAT_WAITED : A_STATEMENT' NEW='A_STATEMENT' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/asked.c ;;
  key_action_rolled_back_still_asked_about)
    OLD='	if (event != SUBXACT_EVENT_ABORT_SUB)' NEW='	if (true)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/asked.c ;;
  key_action_before_a_savepoint_forgotten_with_it)
    OLD='		if (stand_in->noted_in >= ended)' NEW='		if (true)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/asked.c ;;
  end_of_a_function_that_loaded_the_library_taken_for_noted)
    OLD='	if (asked == NULL)
		return;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/asked.c ;;
  key_action_in_a_released_savepoint_forgotten)
    OLD='	if (event != SUBXACT_EVENT_ABORT_SUB)' NEW='	if (event != SUBXACT_EVENT_ABORT_SUB && event != SUBXACT_EVENT_COMMIT_SUB)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/asked.c ;;
  key_action_of_a_prepared_transaction_still_asked_about)
    OLD=' || event == XACT_EVENT_PREPARE' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/asked.c ;;
  key_action_asked_about_by_triggers_of_every_owner)
    OLD='		if (stand_in->user == user)' NEW='		if (true)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/asked.c ;;
  function_that_failed_still_taken_for_running)
    OLD='	if (asked == NULL)
		return;' NEW='	if (asked == NULL || event == FHET_ABORT)
		return;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/asked.c ;;
  key_action_of_an_earlier_transaction_still_asked_about)
    OLD='		stand_ins = NIL;' NEW='		(void) stand_ins;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/asked.c ;;
  truncate_under_a_key_action_asked_as_the_owner_of_the_table)
    OLD='table_oid))
		return;
	foreach_oid(asked_role, rowbranch_roles_asked())' NEW='table_oid))
		return;
	foreach_oid(asked_role, list_make1_oid(GetUserId()))' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  call_under_a_key_action_asked_as_the_owner_of_the_table)
    OLD='	if (!is_any_role_bound())
		return;
	foreach_oid(asked_role, rowbranch_roles_asked())' NEW='	if (!is_any_role_bound())
		return;
	foreach_oid(asked_role, list_make1_oid(GetUserId()))' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  role_held_to_two_branches_told_of_one)
    OLD='binding_that_keeps(asked_role, kept_to) == NULL ? errmsg(' NEW='true ? errmsg(' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  role_held_to_two_branches_told_where_to_call)
    OLD='writes_the_session_branch && binding_that_keeps(asked_role, kept_to) == NULL;' NEW='writes_the_session_branch;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  role_not_told_whose_binding_holds_it)
    OLD='return is_not_plain ? psprintf(' NEW='return false ? psprintf(' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  bound_role_told_that_it_has_its_own_privileges)
    OLD='return is_not_plain ? psprintf(' NEW='return true ? psprintf(' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  binding_left_to_a_name_told_as_any_other)
    OLD='is_left_to_a_name = goes_by_name(binding->bound);' NEW='is_left_to_a_name = false;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  bound_role_calls_what_it_is_granted)
    OLD='	rowbranch_ask_the_bindings_about_a_call(branch_given.call);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  bound_role_prunes_a_table)
    OLD='	rowbranch_ask_the_bindings_about_a_call("prune");
	PreventCommandIfReadOnly("rowbranch.prune()");
	if' NEW='	PreventCommandIfReadOnly("rowbranch.prune()");
	if' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/prune.c ;;
  bound_role_prunes_every_table)
    OLD='	rowbranch_ask_the_bindings_about_a_call("prune");
	PreventCommandIfReadOnly("rowbranch.prune()");
	ahead' NEW='	PreventCommandIfReadOnly("rowbranch.prune()");
	ahead' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/prune.c ;;
  bound_role_unbinds_itself)
    OLD=', "bind_role", "unbind_role", "unbind_role_by_name"}' NEW=', "unbind_role_by_name"}' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  bound_role_unbinds_itself_by_name)
    OLD=', "unbind_role_by_name"}' NEW='}' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  bound_role_merges_into_any_branch)
    OLD='{"merge_from", "resolve", "resolve_rows"}' NEW='{""}' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  bound_role_merges_into_no_branch)
    OLD='!writes_the_session_branch ? NULL : branch != NULL ? branch : "main"' NEW='NULL' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  session_on_main_taken_for_one_on_no_branch)
    OLD='!writes_the_session_branch ? NULL : branch != NULL ? branch : "main"' NEW='!writes_the_session_branch ? NULL : branch' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  binding_not_seen_by_a_write_in_an_open_transaction)
    OLD='!is_a_role_bound && !is_any_role_bound()' NEW='!is_a_role_bound && bindings == NIL' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  binding_not_seen_by_a_truncate_in_an_open_transaction)
    OLD='!is_any_role_bound() || is_the_extension_at_work' NEW='bindings == NIL || is_the_extension_at_work' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  binding_not_seen_by_a_call_in_an_open_transaction)
    OLD='	if (!is_any_role_bound())
		return;
	foreach_oid(asked_role, rowbranch_roles_asked())' NEW='	if (bindings == NIL)
		return;
	foreach_oid(asked_role, rowbranch_roles_asked())' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  binding_not_told_to_sessions)
    OLD='	CacheInvalidateRelcache(((TriggerData *) fcinfo->context)->tg_relation);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  binding_not_told_by_a_replica_session)
    OLD='ALTER TABLE rowbranch.role_bindings ENABLE ALWAYS TRIGGER forget_bindings;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  bindings_of_a_new_extension_not_read)
    OLD='OidIsValid(bindings_read_from) && relation_oid != bindings_read_from' NEW='relation_oid != bindings_read_from' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  bindings_read_from_any_table_of_that_name)
    OLD='OidIsValid(list_oid) && is_of_the_extension(list_oid)' NEW='OidIsValid(list_oid)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  dropped_role_frees_the_one_made_again)
    OLD='return !SearchSysCacheExists1(AUTHOID, ObjectIdGetDatum(bound->role));' NEW='return !OidIsValid(bound->role);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  other_bindings_keep_the_name_of_then)
    in_function bind_role_body '    UPDATE rowbranch.role_bindings b SET role = rowbranch.as_bound_role(rowbranch.role_of(b.role)) WHERE NOT rowbranch.goes_by_name(b.role);
' '' ;;
  waiting_bindings_written_again_too)
    in_function bind_role_body ' WHERE NOT rowbranch.goes_by_name(b.role)' '' ;;
  binding_of_a_dropped_role_not_carried_by_pg_dump)
    OLD="pg_extension_config_dump('rowbranch.role_bindings', '')" NEW="pg_extension_config_dump('rowbranch.role_bindings', 'WHERE NOT rowbranch.goes_by_name(role)')" perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  bindings_read_by_superusers_only)
    OLD='GRANT SELECT ON rowbranch.role_bindings TO PUBLIC;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  binding_of_a_missing_role_not_listed)
    in_function bound_roles 'FROM rowbranch.role_bindings b' 'FROM rowbranch.role_bindings b JOIN pg_roles r ON r.oid = rowbranch.role_of(b.role)' ;;
  waiting_binding_listed_as_one_that_holds)
    in_function bound_roles 'rowbranch.goes_by_name(b.role)' 'false' ;;
  binding_that_holds_listed_as_a_waiting_one)
    in_function bound_roles 'rowbranch.goes_by_name(b.role)' 'true' ;;
  binding_carried_under_the_name_of_then)
    OLD='name_of_now != NULL ? name_of_now : pstrdup(bound->name_when_written)' NEW='pstrdup(bound->name_when_written)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  binding_goes_by_the_name)
    OLD='return goes_by_name(bound) ? get_role_oid(bound->name_when_written, true) : bound->role;' NEW='return get_role_oid(bound->name_when_written, true);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  binding_does_not_hold_a_role_made_after_the_restore)
    OLD='return goes_by_name(bound) ? get_role_oid(bound->name_when_written, true) : bound->role;' NEW='return bound->role;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  restored_binding_goes_by_the_name)
    OLD='make_bound_role(get_role_oid(name, true), name)' NEW='make_bound_role(InvalidOid, name)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  missing_role_stops_the_restore_of_all_bindings)
    OLD='make_bound_role(get_role_oid(name, true), name)' NEW='make_bound_role(get_role_oid(name, false), name)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  role_bound_to_two_branches)
    in_function bind_role_body '    DELETE FROM rowbranch.role_bindings b WHERE rowbranch.role_of(b.role) = bind_role_body.role;
' '' ;;
  role_bound_by_two_sessions_at_once)
    in_function bind_role_body '    LOCK TABLE rowbranch.role_bindings IN SHARE ROW EXCLUSIVE MODE;
' '' ;;
  published_binding_not_taken_back)
    OLD='ALTER TABLE rowbranch.role_bindings REPLICA IDENTITY FULL;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  superuser_bound)
    in_function bind_role_body 'IF is_superuser THEN' 'IF false THEN' ;;
  role_bound_to_a_tag)
    in_function bind_role_body 'IF is_tag THEN' 'IF false THEN' ;;
  role_bound_to_no_branch)
    in_function bind_role_body 'IF is_tag IS NULL AND' 'IF false AND' ;;
  unbinding_tells_nothing_of_a_role_not_bound)
    in_function unbind_role_body 'IF NOT FOUND THEN' 'IF false THEN' ;;
  unbinding_by_name_frees_a_role_that_is_held)
    in_function unbind_role_by_name_body 'rowbranch.goes_by_name(b.role) AND ' '' ;;
  unbinding_by_name_takes_every_waiting_binding)
    in_function unbind_role_by_name_body ' AND b.role::text = unbind_role_by_name_body.role::text' '' ;;
  unbinding_by_name_tells_nothing_of_a_name_none_has)
    in_function unbind_role_by_name_body 'IF NOT FOUND THEN' 'IF false THEN' ;;
  any_role_unbinds_by_name)
    OLD='rowbranch.unbind_role(regrole), rowbranch.unbind_role_by_name(name), ' NEW='rowbranch.unbind_role(regrole), ' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  any_role_binds)
    OLD='rowbranch.bind_role(regrole, text), rowbranch.unbind_role(regrole), rowbranch.unbind_role_by_name(name)' NEW='rowbranch.unbind_role_by_name(name)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  index_expression_for_another_role_under_the_path_of_the_caller)
    OLD='computed = looks_up_names ? under_a_safe_path(made, estate) : made;' NEW='computed = made;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  index_predicate_for_another_role_under_the_path_of_the_caller)
    OLD='shape->ii_PredicateState = looks_up_names ? under_a_safe_path(made, estate) : made;' NEW='shape->ii_PredicateState = made;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  stored_column_of_a_moved_row_for_another_role_under_the_path_of_the_caller)
    OLD='		int			settings_of_the_caller = rowbranch_enter_a_safe_path();' NEW='		int			settings_of_the_caller = NewGUCNestLevel();' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/relay.c ;;
  stored_column_of_a_copy_for_another_role_under_the_path_of_the_caller)
    OLD='		if (written->ri_GeneratedExprsI != NULL)
' NEW='		if (false)
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  stored_column_another_role_changes_under_the_path_of_the_caller)
    OLD='		if (written->ri_GeneratedExprsU != NULL)
' NEW='		if (false)
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  value_asked_for_another_role_under_the_path_of_the_caller)
    OLD='		if (is_question_about_a_value(lfirst(check)))
' NEW='		if (false)
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  index_code_for_another_role_as_the_session_keeps_it)
    OLD='(List *) rowbranch_index_code_as_it_was_made(index, Anum_pg_index_indexprs)' NEW='RelationGetIndexExpressions(index)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  path_kept_after_an_expression_for_another_role)
    OLD='	Datum		computed = ExecEvalExpr((ExprState *) asked->evalfunc_private, row_read, is_null);

	AtEOXact_GUC(false, settings_of_the_caller);
' NEW='	Datum		computed = ExecEvalExpr((ExprState *) asked->evalfunc_private, row_read, is_null);

	(void) settings_of_the_caller;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  others_waited_for_under_the_path_of_the_caller)
    OLD='rowbranch_has_the_rights_of_another_role() ? rowbranch_shape_under_a_safe_path(copy, estate) : BuildIndexInfo(copy);' NEW='BuildIndexInfo(copy);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/deferred.c ;;
  value_held_twice_asked_under_the_path_of_the_caller)
    OLD='rowbranch_has_the_rights_of_another_role() ? rowbranch_enter_a_safe_path() : NewGUCNestLevel();' NEW='NewGUCNestLevel();' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/deferred.c ;;
  path_left_as_the_caller_set_it)
    OLD='	if (!is_under_a_path_its_role_chose())
		RestrictSearchPath();' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  path_a_function_set_for_its_role_replaced)
    OLD='	if (!is_under_a_path_its_role_chose())
		RestrictSearchPath();' NEW='	RestrictSearchPath();' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  path_of_a_function_of_another_role_left)
    OLD='innermost->chosen_as == GetUserId() && ' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  path_changed_since_a_function_set_it_left)
    OLD=' && strcmp(innermost->path, namespace_search_path) == 0' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  rights_of_another_role_told_for_a_key_only)
    OLD='	return GetUserId() != GetOuterUserId() || !is_under_a_path_its_role_chose();' NEW='	return InNoForceRLSOperation();' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  path_kept_noted_after_its_function_ended)
    OLD='	if (event != FHET_START)
		path_count--;' NEW='	if (event == FHET_END)
		return;
	if (event != FHET_START)
		path_count--;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  path_kept_noted_after_its_function_failed)
    OLD='	if (event != FHET_START)
		path_count--;' NEW='	if (event == FHET_ABORT)
		return;
	if (event != FHET_START)
		path_count--;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  path_of_a_function_of_the_extension_noted)
    OLD='((Form_pg_proc) GETSTRUCT(function_tuple))->pronamespace != get_namespace_oid("rowbranch", true) && ' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  any_function_with_settings_noted)
    OLD='pg_strcasecmp(lfirst(name), "search_path") == 0' NEW='lfirst(name) != NULL' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  rows_a_merge_copies_entered_under_the_path_of_the_caller)
    OLD='	if (rowbranch_has_the_rights_of_another_role())
		rowbranch_compute_indexes_under_a_safe_path(layer_info, estate);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  code_without_a_path_refused_at_the_start_alone)
    OLD='		rowbranch_refuse_code_without_a_path_in(parse);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  code_without_a_path_refused_at_the_start_alone_under_a_path_of_the_role)
    OLD='	if (rowbranch_has_the_rights_of_another_role())
		(void) refuse_walker' NEW='	if (!is_under_a_path_its_role_chose())
		(void) refuse_walker' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  code_without_a_path_refused_by_the_planner_alone)
    OLD='	refuse_what_a_writer_cannot_compute(query_desc->planstate, query_desc->plannedstmt->permInfos);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  code_without_a_path_of_a_write_in_a_with_refused_by_the_planner_alone)
    OLD='		refuse_what_a_writer_cannot_compute(lfirst(cell), query_desc->plannedstmt->permInfos);' NEW='		;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  code_without_a_path_asked_about_a_value_at_the_end)
    OLD='	rowbranch_refuse_code_without_a_path(RelationGetRelid(event->table));
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/deferred.c ;;
  code_without_a_path_computed_by_a_merge)
    in_function take_from_source 'SELECT rowbranch.refuse_code_without_a_path_of(%s)' 'SELECT %s IS NOT NULL' ;;
  path_of_the_session_relied_on_whoever_set_it)
    OLD='return path_in_force->source < PGC_S_INTERACTIVE || ' NEW='return true || ' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  path_nobody_set_not_relied_on)
    OLD='path_in_force->source < PGC_S_INTERACTIVE || ' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  path_set_before_the_role_not_relied_on)
    OLD=' || path_in_force->srole == GetSessionUserId()' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  path_set_after_the_role_not_relied_on)
    OLD='path_in_force->srole == GetOuterUserId() || ' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  path_of_the_session_relied_on_for_another_role)
    OLD='	if (GetUserId() == GetOuterUserId())
		return is_under_the_path_of_the_session();' NEW='	if (GetUserId() == GetOuterUserId() || innermost == NULL)
		return is_under_the_path_of_the_session();' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  body_of_an_atomic_function_not_read)
    OLD='is_made_of_others = body != NULL || ' NEW='is_made_of_others = ' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  atomic_function_taken_for_one_with_a_path)
    OLD='is_found = is_first_read_of(ProcedureRelationId, function_oid, found) && (' NEW='is_found = false && (' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  aggregate_taken_for_one_function)
    OLD=' || ((Form_pg_proc) GETSTRUCT(function_tuple))->prokind == PROKIND_AGGREGATE' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  operator_in_an_atomic_function_not_read)
    OLD='is_found = lacks_a_path(get_opcode(dependency->refobjid), found);' NEW=';' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  type_in_an_atomic_function_not_read)
    OLD='is_found = find_in_the_type(dependency->refobjid, found);' NEW=';' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  view_in_an_atomic_function_not_read)
    OLD='relation->rd_rel->relkind == RELKIND_VIEW ? ' NEW='false ? ' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  functions_that_name_each_other_read_forever)
    OLD='		if (memcmp(read_before, object, sizeof(ObjectRead)) == 0)
			return false;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  code_without_a_path_in_an_expression_missed)
    OLD='find_walker(rowbranch_index_code_as_it_was_made(index, Anum_pg_index_indexprs), found)' NEW='false' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  code_without_a_path_in_a_predicate_missed)
    OLD='find_walker(rowbranch_index_code_as_it_was_made(index, Anum_pg_index_indpred), found)' NEW='false' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  code_without_a_path_in_an_exclusion_missed)
    OLD='(index->rd_index->indisunique || index->rd_index->indisexclusion)' NEW='index->rd_index->indisunique' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  code_without_a_path_in_any_index_refused)
    OLD='(index->rd_index->indisunique || index->rd_index->indisexclusion)' NEW='true' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  code_without_a_path_in_a_default_refused)
    OLD='if (TupleDescAttr(columns, computed->defval[nth].adnum - 1)->attgenerated != '"'\\0'"')' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  code_without_a_path_in_a_generated_column_missed)
    OLD='nth < computed->num_defval && !is_found' NEW='false' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  code_without_a_path_in_a_check_missed)
    OLD='nth < computed->num_check && !is_found' NEW='false' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  code_without_a_path_in_the_type_of_a_column_missed)
    OLD='is_found || find_in_the_columns(question.table_oid, &found)' NEW='is_found' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  code_without_a_path_in_a_cast_to_a_domain_missed)
    OLD='		case T_CoerceToDomain:
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  code_without_a_path_under_a_domain_over_another_missed)
    OLD=' || find_in_the_type(type->typbasetype, found)' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  code_without_a_path_in_a_range_missed)
    OLD='return find_in_the_type(get_range_subtype(type_oid), found);' NEW='return false;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  code_without_a_path_in_a_multirange_missed)
    OLD='return find_in_the_type(get_multirange_range(type_oid), found);' NEW='return false;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  code_without_a_path_in_an_array_missed)
    OLD='return find_in_the_type(type->typelem, found);' NEW='return false;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  code_without_a_path_in_a_row_missed)
    OLD='OidIsValid(type->typrelid) && ' NEW='false && ' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  answer_about_a_table_kept_forever)
    OLD='asked != NULL && asked->asked_at == asked_at' NEW='asked != NULL' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  answer_about_a_table_kept_when_a_function_changes)
    OLD='	CacheRegisterSyscacheCallback(PROCOID, note_a_changed_object, (Datum) 0);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  answer_about_a_table_kept_when_a_domain_gets_a_check)
    OLD='	CacheRegisterSyscacheCallback(CONSTROID, note_a_changed_object, (Datum) 0);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  answer_about_a_table_kept_when_it_gets_an_index)
    OLD='	CacheRegisterRelcacheCallback(note_a_changed_relation, (Datum) 0);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  temporary_objects_first_in_the_path_of_a_function)
    OLD='else if (GetUserId() == GetOuterUserId() || ' NEW='else if (true || ' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  temporary_objects_last_in_the_path_of_a_function_on_main)
    OLD=' || (rowbranch_branch_of_the_session() == NULL && !rowbranch_is_in_a_merge_or_a_resolve()))
		note_a_path' NEW=')
		note_a_path' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  temporary_objects_last_in_the_path_of_a_function_of_the_session)
    OLD='else if (GetUserId() == GetOuterUserId() || ' NEW='else if (' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  temporary_objects_last_in_the_path_of_a_function_on_a_branch_alone)
    OLD=' && !rowbranch_is_in_a_merge_or_a_resolve()' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  temporary_objects_put_last_again)
    OLD='	if (list_member(schemas, makeString("pg_temp")))
		return path;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  temporary_objects_put_behind_no_schema)
    OLD='schemas == NIL ? "pg_temp" : ' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  temporary_objects_not_named_taken_for_last)
    OLD='equal(llast(schemas), temporary) && ' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  temporary_objects_first_and_last_taken_for_last)
    OLD=' && !list_member(list_truncate(schemas, list_length(schemas) - 1), temporary)' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  path_in_force_not_asked_for_temporary_objects)
    OLD=' &&
		innermost->puts_temporary_objects_last;' NEW=';' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  path_of_the_role_of_the_session_asked_for_temporary_objects)
    OLD='	if (GetUserId() == GetOuterUserId())
		return is_under_the_path_of_the_session();' NEW='	if (GetUserId() == GetOuterUserId() && innermost == NULL)
		return is_under_the_path_of_the_session();' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  path_of_a_function_not_asked_for_temporary_objects)
    OLD='path != NULL && puts_temporary_objects_last(with_temporary_objects_last(path))' NEW='path != NULL' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  path_of_a_function_that_names_no_temporary_objects_refused)
    OLD='puts_temporary_objects_last(with_temporary_objects_last(path))' NEW='puts_temporary_objects_last(path)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  functions_not_asked_about_under_a_path_of_the_role)
    OLD='	if (rowbranch_rows_are_truncated || !rowbranch_has_the_rights_of_another_role())
		return;
	rowbranch_require' NEW='	if (rowbranch_rows_are_truncated || is_under_a_path_its_role_chose())
		return;
	rowbranch_require' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  code_without_a_path_refused_under_a_path_of_the_role)
    OLD='found->may_do_without_a_path || ' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  answer_about_a_table_kept_for_every_path)
    OLD='.may_do_without_a_path = is_under_a_path_its_role_chose()}' NEW='.may_do_without_a_path = false}' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  code_without_a_path_computed_by_a_merge_into_main)
    in_function take_from_branch '%L AND rowbranch.refuse_code_without_a_path_of(%s)' '%L IS NULL AND %s IS NULL' ;;
  code_without_a_path_refused_to_a_merge_that_deletes)
    in_function take_from_branch 'needed.inserts OR cardinality(needed.updated) > 0, e.relid::oid)' 'true, e.relid::oid)' ;;
  code_without_a_path_computed_for_an_inserted_row_of_a_merge)
    in_function take_from_branch 'needed.inserts OR cardinality(needed.updated) > 0, e.relid::oid)' 'cardinality(needed.updated) > 0, e.relid::oid)' ;;
  code_without_a_path_computed_for_an_updated_row_of_a_merge)
    in_function take_from_branch 'needed.inserts OR cardinality(needed.updated) > 0, e.relid::oid)' 'needed.inserts, e.relid::oid)' ;;
  functions_followed_from_the_middle_of_one)
    OLD='		rowbranch_watch_functions_with_settings();
	}
' NEW='	}
	rowbranch_watch_functions_with_settings();
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/module.c ;;
  code_computed_where_no_function_is_followed)
    OLD='	rowbranch_require_the_preload();
	without_a_path' NEW='	without_a_path' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  code_without_a_path_refused_to_a_truncate)
    OLD='rowbranch_rows_are_truncated || ' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  code_without_a_path_asked_about_no_table)
    OLD='	rowbranch_require_relation(PG_GETARG_OID(0));
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  path_taken_for_one_the_role_of_the_session_chose)
    OLD='path.chosen_as = GetUserId();' NEW='path.chosen_as = GetOuterUserId();' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  path_taken_for_one_the_owner_of_the_function_chose)
    OLD='		note_a_path(followed->path_on_a_branch);
	}
' NEW='		note_a_path(followed->path_on_a_branch);
	}
	if (event == FHET_START)
	{
		HeapTuple	owned = SearchSysCache1(PROCOID, ObjectIdGetDatum(function->fn_oid));

		paths_of_functions[path_count - 1].chosen_as = ((Form_pg_proc) GETSTRUCT(owned))->proowner;
		ReleaseSysCache(owned);
	}
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  functions_of_the_server_asked_about)
    OLD='if (function_oid < FirstNormalObjectId)' NEW='if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  code_without_a_path_in_a_check_not_enforced_refused)
    OLD='computed->check[nth].ccenforced && ' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  code_without_a_path_in_the_default_of_an_argument_missed)
    OLD='IsA(node, FuncExpr) && find_in_the_defaults' NEW='false && find_in_the_defaults' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  domain_in_the_result_of_a_function_missed)
    OLD='		case T_FuncExpr:
		case T_OpExpr:
' NEW='		case T_OpExpr:
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  domain_in_the_result_of_an_operator_missed)
    OLD='		case T_OpExpr:
		case T_CoerceToDomain:
' NEW='		case T_CoerceToDomain:
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  domain_in_a_value_read_from_text_missed)
    OLD='		case T_CoerceViaIO:
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  domain_in_a_value_read_from_json_missed)
    OLD='		case T_JsonExpr:
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  expressions_of_an_atomic_function_not_read)
    OLD=' || find_walker(body, found)' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  expressions_of_a_view_not_read)
    OLD=' || find_walker((Node *) get_view_query(view), found)' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  function_of_the_server_that_looks_up_a_name_under_the_path_of_the_caller)
    OLD='		found->can_look_up_names |= func_volatile(function_oid) != PROVOLATILE_IMMUTABLE;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  internal_function_that_looks_up_a_name_under_the_path_of_the_caller)
    OLD='	found->can_look_up_names = true;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  index_code_that_looks_up_no_name_as_the_session_keeps_it)
    OLD='	for (int nth = 0; nth < written->ri_NumIndices; nth++)
' NEW='	for (int nth = 0; looks_up_names && nth < written->ri_NumIndices; nth++)
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  check_option_of_a_view_asked_under_the_safe_path)
    OLD='		if (is_question_about_a_value(lfirst(check)))
' NEW='		if (true)
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  code_without_a_path_refused_to_a_merge_that_writes_nothing)
    in_function take_from_source 'IF holds_rows THEN
            PERFORM 1 FROM rowbranch.rows_as' 'IF true THEN
            PERFORM 1 FROM rowbranch.rows_as' ;;
  code_without_a_path_computed_by_a_resolve)
    in_function take_rows_of_the_other '%L AND rowbranch.refuse_code_without_a_path_of(%s)' '%L IS NULL AND %s IS NULL' ;;
  temporary_objects_first_in_the_path_of_a_function_in_a_resolve)
    OLD='	merge_is_under_way = takes_changes;' NEW='	merge_is_under_way = merges(body_name_of(fcinfo));' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  cast_a_function_of_the_server_looks_up_missed)
    OLD='find_in_the_casts_made_by(node, found)' NEW='false' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  cast_to_json_in_an_aggregate_missed)
    OLD='arguments = list_concat_copy(((Aggref *) node)->aggdirectargs, ((Aggref *) node)->args);' NEW=';' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  cast_to_json_in_a_window_missed)
    OLD='arguments = ((WindowFunc *) node)->args;' NEW=';' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  cast_to_json_in_a_constructor_missed)
    OLD='IsA(node, JsonConstructorExpr) ? list_make1_oid(JSONOID) : NIL' NEW='NIL' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  cast_to_text_beside_text_missed)
    OLD='arguments = ((OpExpr *) node)->args;' NEW=';' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  cast_to_text_in_a_function_of_the_server_missed)
    OLD='casts->targets = lappend_oid(casts->targets, TEXTOID);' NEW=';' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  cast_to_json_asked_of_every_function_of_the_server)
    OLD='else if (function->prorettype == JSONOID || function->prorettype == JSONBOID)' NEW='else if (true)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  cast_of_an_element_missed)
    OLD='if (target == JSONOID && OidIsValid(element))' NEW='if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  cast_of_a_column_of_a_row_missed)
    OLD='if (target == JSONOID && type_is_rowtype(cast_from))' NEW='if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  cast_of_a_column_of_a_record_missed)
    OLD='foreach_oid(type_oid, found->types_of_columns)' NEW='foreach_oid(type_oid, NIL)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  cast_of_any_column_asked_where_no_record_is_turned)
    OLD='foreach_oid(role_oid, found->roles_turning_records_into_json)' NEW='foreach_oid(role_oid, list_make1_oid(GetUserId()))' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  cast_of_a_column_asked_of_the_writer_alone)
    OLD='{.runs_as = role_oid,.reads_as = role_oid}' NEW='{.runs_as = GetUserId(),.reads_as = GetUserId()}' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  cast_of_a_column_nobody_names_missed)
    OLD='found->makes_columns_nobody_names && ' NEW='false && ' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  unnamed_row_behind_a_path_missed)
    OLD='(path != NULL || !is_made_of_others) && ' NEW='!is_made_of_others && ' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  row_of_a_body_that_is_read_taken_for_unnamed)
    OLD='(path != NULL || !is_made_of_others) && ' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  unnamed_row_in_an_out_parameter_missed)
    OLD='return can_be_a_record(((Form_pg_proc)' NEW='return heap_attisnull(function_tuple, Anum_pg_proc_proallargtypes, NULL) && can_be_a_record(((Form_pg_proc)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  unnamed_row_beside_another_column_missed)
    OLD='if (can_be_a_record(TupleDescAttr(columns, nth)->atttypid))' NEW='if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  unnamed_row_of_a_polymorphic_function_missed)
    OLD=' || IsPolymorphicType(type_oid)' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  every_cast_asked_where_the_columns_are_known)
    OLD='found->makes_columns_nobody_names && ' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  cast_of_a_direct_argument_missed)
    OLD='list_concat_copy(((Aggref *) node)->aggdirectargs, ((Aggref *) node)->args)' NEW='((Aggref *) node)->args' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  column_of_an_unnamed_row_missed)
    OLD='IsA(node, RowExpr) || ' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  column_read_from_json_missed)
    OLD='list_concat(types, call->funccoltypes)' NEW='types' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  column_made_by_a_function_missed)
    OLD=', exprType(call->funcexpr));' NEW=', TEXTOID);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  column_given_out_by_a_function_missed)
    OLD='IsA(node, FuncExpr) || IsA(node, OpExpr)' NEW='IsA(node, OpExpr)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  column_given_out_by_an_operator_missed)
    OLD='IsA(node, FuncExpr) || IsA(node, OpExpr)' NEW='IsA(node, FuncExpr)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  column_of_a_join_missed)
    OLD='foreach_ptr(Node, column, read->joinaliasvars)' NEW='foreach_ptr(Node, column, NIL)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  cast_in_the_step_of_an_aggregate_missed)
    OLD='steps[0] = aggregate->aggtransfn;' NEW='steps[0] = InvalidOid;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  cast_at_the_end_of_an_aggregate_missed)
    OLD='steps[1] = aggregate->aggfinalfn;' NEW='steps[1] = InvalidOid;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  cast_in_the_step_of_a_moving_aggregate_missed)
    OLD='steps[2] = aggregate->aggmtransfn;' NEW='steps[2] = InvalidOid;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  cast_in_the_step_back_of_a_moving_aggregate_missed)
    OLD='steps[3] = aggregate->aggminvtransfn;' NEW='steps[3] = InvalidOid;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  cast_at_the_end_of_a_moving_aggregate_missed)
    OLD='steps[4] = aggregate->aggmfinalfn;' NEW='steps[4] = InvalidOid;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  cast_of_the_state_of_an_aggregate_missed)
    OLD='casts->types = lappend_oid(casts->types, aggregate->aggtranstype);' NEW=';' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  cast_of_the_state_of_a_moving_aggregate_missed)
    OLD='casts->types = lappend_oid(casts->types, aggregate->aggmtranstype);' NEW=';' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  answer_about_a_table_kept_when_a_cast_is_made)
    OLD='	CacheRegisterSyscacheCallback(CASTSOURCETARGET, note_a_changed_object, (Datum) 0);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  answer_about_a_table_kept_when_a_role_changes)
    OLD='	CacheRegisterSyscacheCallback(AUTHOID, note_a_changed_object, (Datum) 0);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  answer_about_a_table_kept_when_a_role_joins_another)
    OLD='	CacheRegisterSyscacheCallback(AUTHMEMMEMROLE, note_a_changed_object, (Datum) 0);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  policy_a_body_reads_past_missed)
    OLD='find_in_the_view(relation, found) : find_in_the_policies(relation, found)' NEW='find_in_the_view(relation, found) : false' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  policy_asked_of_a_role_that_passes_it)
    OLD='has_bypassrls_privilege(reader)' NEW='false' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  policy_asked_of_the_owner_of_its_table)
    OLD='!read->rd_rel->relforcerowsecurity && ' NEW='false && ' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  policy_of_another_command_asked)
    OLD='(policy->polcmd == '"'*'"' || policy->polcmd == ACL_SELECT_CHR) && ' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  policy_of_another_role_asked)
    OLD='is_asked_of(policy, reader) && ' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  policy_under_a_view_asked_of_the_reader)
    OLD='RelationHasSecurityInvoker(view) ? found->roles.runs_as : view->rd_rel->relowner' NEW='found->roles.runs_as' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  policy_under_a_function_of_a_view_asked_of_the_owner_of_the_view)
    OLD='->proowner : found->roles.runs_as;' NEW='->proowner : found->roles.reads_as;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  policy_asked_of_the_first_role_that_reads_alone)
    OLD='memcmp(read_before, object, sizeof(ObjectRead))' NEW='memcmp(read_before, object, offsetof(ObjectRead, roles))' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  policy_under_a_view_asked_of_its_owner_always)
    OLD='RelationHasSecurityInvoker(view) ? found->roles.runs_as : view->rd_rel->relowner' NEW='view->rd_rel->relowner' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  policy_under_two_views_asked_of_the_owner_of_the_outer_one)
    OLD='RelationHasSecurityInvoker(view) ? found->roles.runs_as : ' NEW='RelationHasSecurityInvoker(view) ? found->roles.reads_as : ' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  null_of_a_tag_to_be_filled)
    in_function refuse_null_at_a_pin 'HINT = CASE WHEN branch.is_tag THEN' 'HINT = CASE WHEN false THEN' ;;
  null_at_the_pin_to_be_filled_on_the_branch)
    in_function refuse_null_at_a_pin 'WHEN NOT is_null_at_the_pin THEN' 'WHEN true THEN' ;;
  null_of_the_branch_to_be_taken_from_its_source)
    in_function refuse_null_at_a_pin 'WHEN NOT is_null_at_the_pin THEN' 'WHEN false THEN' ;;
  null_left_on_the_branch_after_taking_untold)
    in_function refuse_null_at_a_pin 'WHEN is_null_in_its_rows THEN' 'WHEN false THEN' ;;
  null_of_a_column_the_statement_makes_to_be_filled)
    in_function refuse_null_at_a_pin 'IF NOT branch.is_tag AND rowbranch.is_given_values_by_the_statement(column_name) THEN' 'IF false THEN' ;;
  null_of_a_child_told_before_that_of_its_parent)
    in_function refuse_null_at_a_pin 'ORDER BY cardinality(b.layers_under), b.name' 'ORDER BY b.name' ;;
  key_of_changed_rows_to_be_kept_by_its_parent)
    in_function refuse_rows_that_break_a_key 'is_changed_on_no_branch AND storage.relid <> held.conrelid' 'true' ;;
  rows_of_every_branch_to_be_deleted_on_one)
    in_function refuse_rows_that_break_a_key 'WHEN is_changed_on_no_branch THEN' 'WHEN false THEN' ;;
  broken_key_of_a_child_told_before_that_of_its_parent)
    in_function refuse_rows_that_break_a_key 'ORDER BY cardinality(b.layers_under), b.name' 'ORDER BY b.name' ;;
  broken_key_shown_past_the_policies_of_its_table)
    in_function refuse_rows_that_break_a_key 'c.oid IN (held.conrelid, held.confrelid) AND c.relrowsecurity' 'c.oid = held.confrelid AND c.relrowsecurity' ;;
  broken_key_shown_past_the_policies_of_the_table_it_references)
    in_function refuse_rows_that_break_a_key 'c.oid IN (held.conrelid, held.confrelid) AND c.relrowsecurity' 'c.oid = held.conrelid AND c.relrowsecurity' ;;
  broken_key_shown_where_the_owner_passes_its_own_policies)
    in_function refuse_rows_that_break_a_key '(c.relforcerowsecurity OR c.relowner <> referencing.relowner)' 'rowbranch.is_policed(c.oid, referencing.relowner)' ;;
  key_dropped_without_a_word_on_how_to_change_it)
    in_function refuse_columns_that_cannot_be_kept 'IF is_enabled THEN' 'IF false THEN' ;;
  refusal_beside_a_branch_under_another_code)
    in_function refuse_columns_that_cannot_be_kept 'THEN '\''0A000'\'' ELSE' 'THEN '\''RB400'\'' ELSE' ;;
  refusal_at_an_old_snapshot_under_another_code)
    in_function refuse_columns_that_cannot_be_kept 'OR current_setting('\''transaction_isolation'\'') NOT IN ('\''read committed'\'', '\''read uncommitted'\'')' 'OR false' ;;
  enable_beside_a_branch_refused_under_another_code)
    in_function refuse_columns_that_cannot_be_kept 'CASE WHEN is_enabled AND (' 'CASE WHEN true AND (' ;;
  columns_that_cannot_be_kept_told_as_those_beside_a_branch)
    in_function bring_in_step 'PERFORM rowbranch.refuse_columns_that_cannot_be_kept(storage.relid, storage.relid::text);' '' ;;
  way_on_told_for_values_of_a_trigger)
    OLD='(line == raised->context || (' NEW='(true || (' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  way_on_untold_for_values_of_a_row_taken)
    OLD='(raised_in_taken_value != NULL && ' NEW='(false && ' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  way_on_of_values_told_for_any_constraint)
    OLD='(raised->sqlerrcode == ERRCODE_UNIQUE_VIOLATION || raised->sqlerrcode == ERRCODE_EXCLUSION_VIOLATION) && ' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  statement_of_a_merge_left_in_the_context)
    OLD='(int) (line - raised->context), raised->context, next_line == NULL ? "" : next_line + 1' NEW='(int) strlen(raised->context), raised->context, ""' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  policies_not_asked_by_a_claim_that_reads_every_row)
    OLD='		claim_what_the_policies_leave_to_the_statement(claimed_rows, inherited, write, context);' NEW='		(void) claim_what_the_policies_leave_to_the_statement;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  source_a_policy_reads_once_not_found_by_the_claim)
    OLD='	claimed_rows->hasSubLinks |= write->hasSubLinks;
	query_tree_walker(claimed_rows, raise_cte_levels_walker, &levels, QTW_EXAMINE_RTES_BEFORE);' NEW='	claimed_rows->hasSubLinks |= write->hasSubLinks;
	(void) levels;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  taken_key_told_ahead_of_the_policies_and_the_constraints)
    OLD='	ask_for_the_key_after_the_constraints(writer->resultRelInfo, estate);' NEW='	(void) ask_for_the_key_after_the_constraints;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  taken_key_told_ahead_of_a_null)
    OLD='	ExecConstraints(question->written, row_read->ecxt_scantuple, question->estate);' NEW='	(void) question->written;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  key_asked_of_a_row_that_is_changed)
    OLD=' || !question->is_put_off)' NEW=')' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  inserted_key_asked_ahead_of_the_policies)
    OLD='write->withCheckOptions = lappend(write->withCheckOptions, key_is_free);' NEW='write->withCheckOptions = lcons(key_is_free, write->withCheckOptions);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  moved_key_asked_ahead_of_the_policies)
    OLD='put->withCheckOptions = lappend(put->withCheckOptions, key_is_free);' NEW='put->withCheckOptions = lcons(key_is_free, put->withCheckOptions);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  constraint_beside_the_key_not_asked)
    OLD='	Datum		is_met = ExecEvalExpr(question->constraint, row_read, is_null);
' NEW='	Datum		is_met = BoolGetDatum(true);

	*is_null = false;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  hidden_rows_left_in_the_layer)
    OLD='		rowbranch_take_out_the_hidden_rows(query_desc->estate);
' NEW='		(void) rowbranch_take_out_the_hidden_rows;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  hidden_rows_taken_out_by_a_statement_within)
    OLD='hidden->estate == estate && hidden->entered' NEW='hidden->entered' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden.c ;;
  hidden_row_taken_out_again_after_a_savepoint_not_told)
    OLD=' && taken_out != TM_SelfModified)' NEW=')' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden.c ;;
  hidden_row_met_by_one_index_only)
    OLD='	return is_entered_in_more(hidden, met_by, layer_row, claim, estate);' NEW='	(void) is_entered_in_more;
	return true;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden.c ;;
  hidden_row_entered_in_every_index)
    OLD='		if (!list_member_oid(indexes, RelationGetRelid(claim->ri_IndexRelationDescs[nth])))
			continue;
		if (shape' NEW='		if (shape' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden.c ;;
  hidden_row_met_past_the_target)
    OLD='	List	   *targets_met = list_difference_oid(met_by, list_difference_oid(met_by, targets));' NEW='	List	   *targets_met = list_union_oid(met_by, targets);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden.c ;;
  row_written_while_the_policies_were_asked_not_refused)
    OLD='	if (held.is_of_this_transaction && (refused_by' NEW='	if (false && (refused_by' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden.c ;;
  key_of_a_row_the_statement_deleted_in_the_way_of_do_nothing)
    OLD=' || held.is_live))' NEW=' || true))' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden.c ;;
  refusal_of_a_hidden_row_forgotten_when_it_is_met_again)
    OLD='	hidden->refused_by = Max(hidden->refused_by, refused_by);' NEW='	hidden->refused_by = refused_by;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden.c ;;
  statement_does_not_see_the_hidden_row)
    OLD='		estate->es_output_cid = COMMAND_AFTER_THAT;
' NEW='		(void) 0;
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden.c ;;
  row_that_a_policy_wrote_not_met_by_do_nothing)
    OLD='estate->es_output_cid = GetCurrentCommandId(true);' NEW='(void) 0;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden.c ;;
  rows_that_do_nothing_met_under_one_command)
    OLD='estate->es_output_cid = GetCurrentCommandId(true);' NEW='estate->es_output_cid = rowbranch_statement.command;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden.c ;;
  copy_a_policy_made_left_beside_the_claim)
    OLD='	else if (is_a_copy_made_since(layer, &held_at, estate->es_output_cid))' NEW='	else if (false && is_a_copy_made_since(layer, &held_at, estate->es_output_cid))' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden.c ;;
  row_a_policy_wrote_taken_for_a_copy)
    OLD='	return held.is_a_copy && held.written_by >= command;' NEW='	return held.is_of_this_transaction && held.written_by >= command;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden.c ;;
  hidden_row_not_taken_out_for_a_row_that_is_shown)
    OLD='		take_out(layer, &held_at, COMMAND_AFTER_THAT, hidden->estate);' NEW='		(void) 0;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden.c ;;
  key_that_is_no_target_met_by_a_hidden_row)
    OLD='is_held && !PG_GETARG_BOOL(2) && ' NEW='false && ' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden.c ;;
  key_in_the_way_of_the_row_met_by_another_index)
    OLD='(others == NIL || is_free_in(others, written, given, estate, &held_at))' NEW='true' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden.c ;;
  key_of_a_deleted_row_in_the_way)
    OLD='row_held_at(layer, &held_at).is_live' NEW='true' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden.c ;;
  policies_asked_again_about_a_hidden_row)
    OLD='	if (hidden == NULL || hidden->refused_by == ASK_THE_POLICIES)' NEW='	if (true)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden.c ;;
  first_policy_named_for_every_hidden_row)
    OLD='PG_GETARG_INT32(2) < hidden->refused_by' NEW='false' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden.c ;;
  questions_of_a_write_answered_to_anyone)
    OLD='asked->location != CALL_OF_A_BRANCH_WRITE' NEW='false' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden.c ;;
  rows_met_found_by_the_values_of_the_table)
    OLD='		list_nth_node(CaseWhen, arms, nth)->expr = (Expr *) makeBoolConst(true, false);' NEW='		(void) arms;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  policies_of_the_session_asked_for_the_owner_of_a_view)
    OLD='	return OidIsValid(permission->checkAsUser) ? permission->checkAsUser : GetUserId();' NEW='	(void) permission;
	return GetUserId();' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  policies_asked_by_an_upsert_that_does_nothing)
    OLD='	if (write->onConflict->action == ONCONFLICT_NOTHING)
		return integer_constant(NO_CHECK_IS_ASKED);' NEW='	if (write->onConflict->action == ONCONFLICT_NOTHING && write->withCheckOptions == NIL)
		return integer_constant(NO_CHECK_IS_ASKED);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  tables_a_policy_reads_for_a_claim_read_on_main)
    OLD='	context->questions_to_the_policies = lappend(context->questions_to_the_policies, refused_by);' NEW='	(void) context->questions_to_the_policies;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  subqueries_of_a_policy_not_told_to_a_claim)
    OLD='	inherited->hasSubLinks |= checkExprHasSubLink((Node *) refused_by);' NEW='	(void) inherited->hasSubLinks;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  index_a_row_was_met_by_not_told)
    OLD='CASE WHEN tells_the_index THEN format('\'', %L::oid'\'', copy.oid) END)) END' NEW='CASE WHEN tells_the_index THEN '\'', NULL::oid'\'' END)) END' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  index_on_an_expression_a_row_was_met_by_not_told)
    OLD='CASE WHEN tells_the_index THEN format('\'', %L::oid'\'', copy.oid) END),' NEW='CASE WHEN tells_the_index THEN '\'', NULL::oid'\'' END),' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  copy_of_an_inherited_row_asked_about)
    OLD='		ask_no_exclusion_again(claim->resultRelInfo, NULL);' NEW='		(void) 0;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  row_whose_key_stays_asked_about_again)
    OLD='		ask_no_exclusion_again(writer->resultRelInfo, ExecGetAllUpdatedCols(writer->resultRelInfo, estate));' NEW='		(void) 0;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  row_with_a_new_key_not_asked_about)
    OLD='		if (!bms_overlap(read, changed))' NEW='		if (true)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  row_an_upsert_inserts_beside_an_update_not_asked_about)
    OLD=' && !(rowbranch_commands_stated(writer) & 1 << CMD_INSERT) &&' NEW=' &&' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  key_that_a_trigger_gives_not_asked_about)
    OLD='		!rowbranch_trigger_may_assign(rowbranch_table_of_the_layer(writer->resultRelInfo->ri_RelationDesc)))' NEW='		true)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  absences_of_main_counted_by_an_analyze)
    in_function enable_body 'ALTER COLUMN rb_absent SET STATISTICS 0'\'', history_name)' 'ALTER COLUMN rb_absent SET STATISTICS -1'\'', history_name)' ;;
  absences_of_a_branch_counted_by_an_analyze)
    in_function enable_body 'ALTER COLUMN rb_absent SET STATISTICS 0'\'', layer_history_name)' 'ALTER COLUMN rb_absent SET STATISTICS -1'\'', layer_history_name)' ;;
  history_not_searched_for_a_row_of_another_transaction)
    OLD='if (is_own_version && !rowbranch_this_transaction_pinned_after(0))' NEW='if (!rowbranch_this_transaction_pinned_after(0))' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  history_not_searched_after_a_tag_of_this_transaction)
    OLD='if (is_own_version && !rowbranch_this_transaction_pinned_after(0))' NEW='if (is_own_version)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  table_changed_by_a_function_while_another_is_followed)
    OLD='	if (another_statement_ended)' NEW='	if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/columns.c ;;
  rows_merged_beside_rows_in_conflict)
    in_function merge_sql "' AND (SELECT clashing FROM asked) = 0'" "''" ;;
  layer_of_dead_rows_planned_as_empty)
    OLD='rel->tuples = Max(rel->tuples, rint((double)' NEW='rel->tuples = rel->pages > 0 ? rel->tuples : (rint((double)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  refused_drop_naming_the_storage)
    OLD='if (strstr(line, "rowbranch_storage.") == NULL)' NEW='if (line != NULL)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  lock_of_a_branch_held_as_a_table_that_is_read)
    OLD='holder->rtekind = RTE_SUBQUERY;' NEW='holder->rtekind = RTE_RELATION;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  calls_that_write_begun_in_a_read_only_transaction)
    OLD='	PreventCommandIfReadOnly(psprintf("rowbranch.%s()", branch_given.call));
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  merge_asks_exclusion_constraints_at_once)
    OLD='index->rd_index->indisexclusion ? index->rd_index->indimmediate :' NEW='!index->rd_index->indisexclusion &&' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/late.c ;;
  merge_asks_deferrable_exclusion_constraints_itself)
    OLD='index->rd_index->indisexclusion ? index->rd_index->indimmediate :' NEW='index->rd_index->indisexclusion ||' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/late.c ;;
  rows_a_merge_did_not_write_unsaid)
    OLD='if (way_on != NULL && rows_were_not_written)' NEW='if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  rows_left_on_no_branch_by_a_write)
    OLD='if (TupIsNull(row))
		rowbranch_refuse_rows_left_on_no_branch(' NEW='if (false)
		rowbranch_refuse_rows_left_on_no_branch(' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/triggers.c ;;
  last_row_left_on_no_branch_unseen)
    OLD='index_by_layer_of(layer), true, SnapshotSelf,' NEW='index_by_layer_of(layer), true, GetActiveSnapshot(),' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  conflicts_hidden_from_a_merge_unsaid)
    in_function take_from_branch 'bool_or(NOT rb_seen)' 'bool_or(false)' ;;
  conflicts_shown_to_a_merge_called_hidden)
    in_function take_from_branch 'bool_or(NOT rb_seen)' 'bool_or(true)' ;;
  conflicts_hidden_from_merge_from_unsaid)
    in_function count_rows_to_take 'bool_or(NOT x.rb_seen)' 'bool_or(false)' ;;
  conflicts_shown_to_merge_from_called_hidden)
    in_function count_rows_to_take 'bool_or(NOT x.rb_seen)' 'bool_or(true)' ;;
  children_in_conflict_hidden_from_a_merge_unsaid)
    in_function decided_rows_taken_along 'bool_or(NOT x.rb_seen)' 'bool_or(false)' ;;
  children_shown_by_the_policies_of_main_in_merge_from)
    in_function take_from_source "PERFORM set_config('rowbranch.branch', taker.name, true);
    FOR along" "FOR along" ;;
  rows_the_other_side_did_not_delete_left_to_the_key)
    in_function refuse_children_of_rows_gone "IF refused.why = 'left' THEN" 'IF false THEN' ;;
  child_changed_here_goes_with_its_parent)
    in_function children_of_rows_gone_sql "AND %3\$s AND NOT %4\$s THEN ''gone''" "AND NOT %4\$s THEN ''gone''" ;;
  child_kept_by_a_decision_goes_with_its_parent)
    in_function children_of_rows_gone_sql "AND %3\$s AND NOT %4\$s THEN ''gone''" "AND %3\$s THEN ''gone''" ;;
  child_kept_by_a_decision_given_to_another_row)
    in_function children_of_rows_gone_sql '> 0 AND NOT %4$s AND NOT (%5$s)' '> 0 AND NOT (%5$s)' ;;
  child_given_to_a_row_that_neither_side_chose)
    in_function children_of_rows_gone_sql '> 0 AND NOT %4$s AND NOT (%5$s)' '> 0 AND NOT %4$s' ;;
  child_given_to_a_row_that_is_not_here)
    in_function children_of_rows_gone_sql "WHEN %8\$s THEN ''given''" "WHEN true OR %8\$s THEN ''given''" ;;
  child_that_the_other_side_let_go_taken_for_one_without_a_parent)
    in_function children_of_rows_gone_sql "format('fk.%I IS NOT DISTINCT FROM NULL', a.attname)" "format('fk.%I IS DISTINCT FROM fk.%I', a.attname, a.attname)" ;;
  rows_under_a_child_that_goes_along_not_looked_at)
    in_function children_that_go_along 'IF rowbranch.has_kept_rows(caller, found) THEN
                gone_from := gone_from || relid;' 'IF false THEN
                gone_from := gone_from || relid;' ;;
  children_that_stay_written_where_no_key_is_asked)
    in_function children_that_go_along "WHERE x.rb_answer <> ''left''" 'WHERE true' ;;
  children_of_rows_gone_asked_about_without_the_keys)
    in_function refuse_children_of_rows_gone "= 'replica'" "= 'none'" ;;
  deletion_under_a_deferrable_key_refused_at_once)
    in_function refuse_children_of_rows_gone 'held.condeferrable AND' 'false AND' ;;
  deletion_under_a_deferrable_key_with_an_action_left_to_the_key)
    in_function refuse_children_of_rows_gone "held.condeferrable AND held.confdeltype = 'a'" 'held.condeferrable' ;;
  children_of_rows_gone_told_past_the_policies)
    in_function refuse_children_of_rows_gone 's.rb_is_shown AND row_number()' 'row_number()' ;;
  children_left_told_past_the_rights)
    in_function refuse_children_of_rows_gone "has_column_privilege(caller, held.conrelid, k.attnum, 'SELECT')" 'true' ;;
  children_left_not_told_to_be_hidden)
    in_function refuse_children_of_rows_gone 'CASE WHEN found.are_all_shown THEN' 'CASE WHEN true THEN' ;;
  keys_broken_by_resolve_unsaid)
    OLD='    PERFORM rowbranch.refuse_keys_broken_by_the_writes(taker, giver, caller, '"'decide the row again'"');
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  children_left_that_are_hidden_told_as_more)
    in_function refuse_children_of_rows_gone ' FILTER (WHERE x.rb_is_shown)' '' ;;
  children_that_go_along_found_without_the_path_of_the_session)
    in_function path_where_keys_are_compared 'ELSE caller_path END' "ELSE 'pg_catalog, pg_temp' END" ;;
  children_that_go_along_found_under_a_path_of_the_role)
    in_function path_where_keys_are_compared "THEN 'pg_catalog, pg_temp' ELSE" 'THEN caller_path ELSE' ;;
  children_left_told_without_the_path_of_the_session)
    in_function refuse_children_of_rows_gone 'caller_path, true) AS' "'pg_catalog, pg_temp', true) AS" ;;
  children_that_go_along_deleted_past_the_policies)
    in_function take_rows_of_the_other "AS found(is_kept boolean) WHERE found.is_kept;" "AS found(is_kept boolean) WHERE found.is_kept AND false;" ;;
  hidden_children_go_along)
    in_function take_rows_of_the_other "rowbranch.are_seen_sql(along.relid, caller, ARRAY['x.rb_was', 'x.rb_now', 'x.rb_parent'])" "'true'" ;;
  children_of_a_deletion_asked_about_by_the_snapshot)
    OLD='only_asks(key) && IsolationUsesXactSnapshot() ? GetLatestSnapshot() : InvalidSnapshot' NEW='InvalidSnapshot' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/actions.c ;;
  plans_dropped_where_the_branch_stays)
    OLD='	if (!is_as_it_was)' NEW='	if (true)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  plans_dropped_between_main_and_no_branch)
    OLD='strcmp(branch_named(session_branch), branch_named(new_value)) == 0' NEW='strcmp(session_branch, new_value) == 0' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  plans_kept_by_a_worker_that_a_function_sets_to_the_branch)
    OLD='(branch_is_set_by_a_statement == setting->is_set_by_a_statement || !(IsLogicalWorker() || am_walsender))' NEW='true' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  rows_decided_before_decided_again_with_the_rest)
    in_function decide_every_row_between 'WHERE CASE WHEN y.rb_seen THEN NOT %s ELSE false END' 'WHERE CASE WHEN y.rb_seen THEN true OR NOT %s ELSE false END' ;;
  hidden_rows_decided_with_the_rest)
    in_function decide_every_row_between 'WHERE CASE WHEN y.rb_seen THEN' 'WHERE CASE WHEN true THEN' ;;
  tables_not_held_before_every_row_is_decided)
    in_function decide_every_row_between "PERFORM rowbranch.hold_changed_tables(compared.name, from_the_source AND keep = 'refused', keep = 'theirs');" '' ;;
  deleted_rows_that_none_references_taken_for_ones_that_stay)
    in_function children_that_go_along 'tables[decided] IN (c.conrelid, c.confrelid)' 'c.confrelid = tables[decided]' ;;
  rows_compared_with_every_decision)
    in_function is_decided_sql ' END OFFSET 0)' ' END)' ;;
  every_row_left_undecided_at_once)
    in_function decide_every_row_between "keep NOT IN ('mine', 'theirs', 'refused')" "keep NOT IN ('mine', 'theirs', 'refused', 'undecided')" ;;
  every_listed_row_refused_in_no_call)
    in_function decide_every_row_between "keep NOT IN ('mine', 'theirs', 'refused')" "keep NOT IN ('mine', 'theirs')" ;;
  row_looked_for_among_the_hidden_ones)
    in_function decide_between 'only_rows => CASE WHEN NOT rowbranch.is_policed(tbl, caller) THEN left_over END' 'only_rows => left_over' ;;
  one_of_the_rows_with_the_same_key_as_json_met_by_chance)
    in_function each_row_asked_about_sql ' ORDER BY jsonb_build_object(%1$s), %5$s' ' ORDER BY jsonb_build_object(%1$s)' ;;
  value_the_branch_inherits_too_taken_by_resolve)
    in_function take_rows_of_the_other "IF taker <> 'main' THEN" 'IF false THEN' ;;
  row_put_back_after_its_deletion_was_refused_left_out)
    in_function is_still_the_row_refused_sql 'THEN %1$s IS NOT DISTINCT FROM NULL ELSE' 'THEN true ELSE' ;;
  refused_row_compared_as_one_in_conflict)
    in_function is_decided_sql 'CASE WHEN rb_d.is_refused THEN %10$s ELSE' 'CASE WHEN false THEN %10$s ELSE' ;;
  refusal_given_up_for_a_later_conflict)
    in_function decide_rows 'is_refused = rb_before.is_refused OR EXCLUDED.is_refused' 'is_refused = EXCLUDED.is_refused' ;;
  refusal_ended_by_the_merge_the_other_way)
    in_function leave_the_decisions_behind 'NOT d.is_refused AND' '(NOT d.is_refused OR d.taker = leave_the_decisions_behind.giver) AND' ;;
  hidden_row_changed_after_its_refusal_unsaid)
    in_function refuse_rows_changed_since_they_were_refused 'bool_or(NOT (%s))' 'bool_or(NOT (true OR %s))' ;;
  refusals_compared_with_every_other)
    in_function refuse_rows_changed_since_they_were_refused 'rb_d.tbl, rb_d.pk) = (%L, %L, %s, x.rb_pk)' 'rb_d.tbl, rb_d.pk IS DISTINCT FROM x.rb_pk) = (%L, %L, %s, false)' ;;
  refusal_ended_by_a_merge_from)
    in_function leave_the_decisions_behind 'NOT d.is_refused AND' '(NOT d.is_refused OR d.taker = leave_the_decisions_behind.taker) AND' ;;
  refused_change_made_again_after_the_branch_gave_left_out)
    in_function merge_between '    PERFORM rowbranch.let_go_of_the_rows_refused(taker, giver, caller, caller_path);
' '' ;;
  refused_change_made_again_after_the_branch_took_left_out)
    in_function take_from_source '    PERFORM rowbranch.let_go_of_the_rows_refused(taker.name, taker.source, caller, caller_path);
' '' ;;
  refused_change_made_again_by_the_side_that_gave_left_out)
    in_function let_go_of_the_rows_refused '(VALUES (one, other), (other, one))' '(VALUES (other, one))' ;;
  refused_change_made_again_by_the_side_that_took_left_out)
    in_function let_go_of_the_rows_refused '(VALUES (one, other), (other, one))' '(VALUES (one, other))' ;;
  refused_row_gone_let_go_in_a_table_renamed_meanwhile)
    in_function merge_between '    PERFORM rowbranch.hold(e.relid, false) FROM rowbranch.enabled_tables() e WHERE rowbranch.has_refused_rows(e.relid, taker, giver) OR rowbranch.has_refused_rows(e.relid, giver, taker);
' '' ;;
  table_of_a_row_that_was_refused_waited_for_under_the_lock_of_the_branch)
    FUNCTION=merge_between perl -0pi -e 's{(^CREATE FUNCTION rowbranch\.\Q$ENV{FUNCTION}\E\(.*?\n\$\$;)}{my $body = $1; my $places = $body =~ s/(    PERFORM rowbranch\.hold\(e\.relid, false\)[^\n]*\n)(    PERFORM rowbranch\.lock_branches[^\n]*\n)/$2$1/; print STDOUT $places + 0, "\n"; $body}mse' pg_rowbranch--0.2.sql ;;
  row_refused_by_the_session_merged_without_a_lock_on_its_table)
    in_function merge_between 'rowbranch.has_refused_rows(e.relid, taker, giver) OR ' '' ;;
  row_refused_from_the_session_merged_without_a_lock_on_its_table)
    in_function merge_between ' OR rowbranch.has_refused_rows(e.relid, giver, taker)' '' ;;
  refused_row_gone_looked_for_without_a_check_of_its_key)
    in_function let_go_of_the_rows_refused '        PERFORM rowbranch.refuse_a_key_compared_by_names(refusals.relid, caller);
' '' ;;
  refused_row_gone_looked_for_without_the_path_of_the_session)
    in_function let_go_of_the_rows_refused 'rowbranch.path_where_keys_are_compared(ARRAY[refusals.relid], caller, caller_path)' "'pg_catalog, pg_temp'" ;;
  hidden_row_that_was_refused_taken_for_gone)
    in_function let_go_of_the_rows_refused ', past_rights => true)' ')' ;;
  refused_row_let_go_while_it_is_there)
    in_function rows_refused_and_gone_sql 'AND (%s) IS NOT TRUE' 'AND (%s) IS NOT NULL' ;;
  refused_insert_made_again_left_out)
    in_function rows_refused_and_gone_sql 'AND (%s) IS NOT TRUE' 'AND NOT (%s)' ;;
  refused_deletion_made_again_left_out)
    in_function rows_refused_and_gone_sql '(rb_d.seen IS NOT NULL OR rb_d.seen_image IS NULL)' 'rb_d.seen IS NOT NULL' ;;
  refused_row_let_go_at_every_merge)
    in_function rows_refused_and_gone_sql ' AND (rb_d.seen IS NOT NULL OR rb_d.seen_image IS NULL)' '' ;;
  key_that_its_type_does_not_take_read_among_the_refused)
    in_function rows_refused_and_gone_sql 'NULL ON ERROR) IS NOT NULL ELSE' 'NULL ON ERROR) IS NOT NULL OR true ELSE' ;;
  row_taken_looked_for_among_the_refused)
    in_function rows_refused_and_gone_sql ' AND rb_d.is_refused' '' ;;
  refusal_not_kept_under_the_key_of_a_rewrite)
    in_function keep_the_rows_written_back "%s AND (d.is_written_back OR d.is_refused)'" "%s AND d.is_written_back'" ;;
  refusal_left_under_the_key_of_before_a_rewrite)
    in_function renew_the_rows_written_back '(d.is_written_back OR d.is_refused)' 'd.is_written_back' ;;
  row_refused_and_renewed_by_a_rewrite_known_as_written_back)
    in_function renew_the_rows_written_back 'o.is_written_back,' 'true,' ;;
  refusal_left_under_the_old_name_of_the_key)
    in_function rename_the_key_of_rows_written_back '(d.is_written_back OR d.is_refused)' 'd.is_written_back' ;;
  refusals_left_as_they_are_by_a_rewrite)
    in_function changes_decided_about 'WHERE rowbranch.has_refused_rows(tbl, pair.taker, pair.giver)' 'WHERE false' ;;
  refused_rows_looked_for_by_the_keys_of_before)
    in_function changes_decided_about 'coalesce(format(keys_kept, pair.taker, pair.giver), rowbranch.keys_decided_sql(tbl, pair.taker, pair.giver, false, are_refused => true))' 'rowbranch.keys_decided_sql(tbl, pair.taker, pair.giver, false, are_refused => true)' ;;
  refusals_of_a_rewrite_not_compared_dropped)
    in_function renew_the_decisions 'd.is_refused AND' 'false AND' ;;
  refusal_of_a_row_set_back_before_a_rewrite_dropped)
    in_function renew_the_decisions 'd.is_refused AND' "d.is_refused AND kept = '' AND" ;;
  refusals_in_force_listed_by_conflicts)
    in_function conflicts_body "CASE WHEN conflicting.is_refused THEN 'NOT '" "CASE WHEN false THEN 'NOT '" ;;
  refused_row_listed_beside_its_conflict)
    in_function rows_in_conflict 'CASE WHEN place IS NULL THEN found' 'CASE WHEN true THEN found' ;;
  row_the_other_side_left_alone_refused)
    in_function changes_of_the_giver_sql 'WHERE NOT %8$s AND NOT %9$s' 'WHERE NOT %9$s' ;;
  row_both_sides_made_the_same_refused)
    in_function changes_of_the_giver_sql 'WHERE NOT %8$s AND NOT %9$s' 'WHERE NOT %8$s' ;;
  row_changed_after_its_refusal_merged_as_refused)
    in_function decided_rows_taken_along "            PERFORM rowbranch.refuse_rows_changed_since_they_were_refused(relid, refused, CASE giver WHEN compared.name THEN 'rb_now' ELSE 'rb_parent' END, taker, giver, caller, caller_path);
" '' ;;
  refused_row_kept_by_the_columns_that_differ)
    in_function decided_rows_taken_along '%L::text[] AS rb_clash FROM %I x' 'CASE WHEN true THEN x.rb_clash ELSE %L::text[] END AS rb_clash FROM %I x' ;;
  refused_row_kept_beside_the_one_taken_along)
    in_function decided_rows_taken_along 'WHERE NOT EXISTS (SELECT 1 FROM %I r WHERE %s)' 'WHERE true OR NOT EXISTS (SELECT 1 FROM %I r WHERE %s)' ;;
  refused_rows_merged_for_a_role_that_does_not_see_them)
    in_function decided_rows_taken_along 'with_the_recorded_key => true), rowbranch.path_where_keys_are_compared(ARRAY[relid], caller, caller_path), past_rights => true)' 'with_the_recorded_key => true), rowbranch.path_where_keys_are_compared(ARRAY[relid], caller, caller_path))' ;;
  refused_rows_found_without_a_check_of_their_key)
    in_function decided_rows_taken_along '            PERFORM rowbranch.refuse_a_key_compared_by_names(relid, caller);
' '' ;;
  refused_rows_found_without_the_path_of_the_session)
    in_function decided_rows_taken_along 'with_the_recorded_key => true), rowbranch.path_where_keys_are_compared(ARRAY[relid], caller, caller_path)' "with_the_recorded_key => true), 'pg_catalog, pg_temp'" ;;
  rows_that_follow_a_refused_one_found_without_the_path_of_the_session)
    in_function refuse_to_change_rows_refused 'rowbranch.path_where_keys_are_compared(ARRAY[held.conrelid, held.confrelid], caller, caller_path)' "'pg_catalog, pg_temp'" ;;
  refused_insert_shown_through_the_branch)
    in_function take_from_source 'rowbranch.is_an_insert_refused_sql(), rowbranch.key_list' "'false', rowbranch.key_list" ;;
  refused_insert_left_out_of_the_rows_kept)
    in_function rows_kept_from_the_source_sql 'tbl, rowbranch.is_an_insert_refused_sql()' "tbl, 'false'" ;;
  row_never_refused_let_go)
    in_function decide_between "CASE keep WHEN 'refused' THEN rowbranch.keys_the_giver_changed_sql" "CASE WHEN true THEN rowbranch.keys_the_giver_changed_sql" ;;
  row_in_no_conflict_kept_out_by_mine)
    in_function decide_between "CASE keep WHEN 'refused' THEN rowbranch.keys_the_giver_changed_sql" "CASE WHEN keep IN ('mine', 'refused') THEN rowbranch.keys_the_giver_changed_sql" ;;
  row_in_conflict_refused_as_mine)
    in_function decide_rows "given.is_gone_here, keep = 'refused'" 'given.is_gone_here, are_refused' ;;
  row_in_conflict_refused_by_mine)
    in_function decide_rows "given.is_gone_here, keep = 'refused'" 'given.is_gone_here, true' ;;
  refusal_in_conflict_asked_what_followed_it)
    in_function decide_rows "IF keep IN ('mine', 'theirs') AND NOT are_refused AND cardinality(met.updated) > 0 THEN
            PERFORM rowbranch.refuse_rows_that_followed_the_row(decided, compared, kept, CASE keep WHEN 'mine' THEN giver ELSE taker END," "IF keep <> 'undecided' AND NOT are_refused AND cardinality(met.updated) > 0 THEN
            PERFORM rowbranch.refuse_rows_that_followed_the_row(decided, compared, kept, CASE keep WHEN 'theirs' THEN taker ELSE giver END," ;;
  row_refused_with_the_rights_to_its_clash_alone)
    in_function rows_to_decide_sql "CASE keep WHEN 'refused' THEN" 'CASE WHEN false THEN' ;;
  refusal_listed_as_mine)
    in_function word_of_the_decision_sql "CASE WHEN rb_d.is_refused THEN ''refused''" "CASE WHEN false THEN ''refused''" ;;
  refusal_listed_with_its_clash_alone)
    in_function conflicts_between "CASE said.word WHEN ''refused'' THEN" 'CASE WHEN false THEN' ;;
  refused_rows_compared_with_all_in_conflict)
    in_function rows_in_conflict "'SELECT %1\$s, z.rb_was, z.rb_now, z.rb_parent, z.rb_clash FROM (SELECT DISTINCT ON (%1\$s) z.* FROM (SELECT c.*, false AS rb_alone FROM %2\$I c UNION ALL SELECT x.*, true FROM (%3\$s) x) z ORDER BY %1\$s, z.rb_alone) z WHERE z.rb_alone'" "'SELECT z.* FROM (%3\$s) z WHERE NOT EXISTS (SELECT %1\$s FROM %2\$I z INTERSECT SELECT %1\$s)'" ;;
  row_to_decide_again_listed_with_the_word_of_before)
    in_function conflicts_between 'CASE WHEN are_decided THEN rowbranch.word_of_the_decision_sql' 'CASE WHEN true THEN rowbranch.word_of_the_decision_sql' ;;
  key_given_twice_counted_twice)
    in_function resolve_rows_body 'SELECT DISTINCT unnest(pks)' 'SELECT unnest(pks)' ;;
  key_of_another_type_cast_all_the_same)
    in_function keys_as_read_sql 'THEN pg_input_is_valid(every.pk ->> %1$L, %2$L) ELSE true END' 'THEN true ELSE true END' ;;
  list_given_for_a_key_of_one_value_cast_all_the_same)
    in_function keys_as_read_sql "''boolean''%3\$s)" "''boolean'')" ;;
  key_that_is_an_array_asked_about_as_text)
    in_function keys_as_read_sql "CASE WHEN t.typcategory NOT IN ('A', 'C') THEN" 'CASE WHEN true THEN' ;;
  decision_taken_back_by_a_key_written_otherwise)
    in_function decide_between ' WHERE found.as_listed = found.key_given' '' ;;
  keys_taken_back_compared_with_every_decision)
    in_function decide_between 'd.pk = ANY (taken.keys_recorded)' 'd.pk IN (SELECT u.pk FROM unnest(taken.keys_recorded) AS u(pk) WHERE d.tbl IS NOT NULL OFFSET 0)' ;;
  key_that_fits_no_row_passed_over)
    in_function decide_between '    IF cardinality(left_over) > 0 THEN
        pk :=' '    IF rows_shown IS NOT NULL AND cardinality(left_over) > 0 THEN
        pk :=' ;;
  keys_left_over_after_some_were_undecided_passed_over)
    in_function decide_between 'IF cardinality(left_over) = 0 THEN' 'IF cardinality(left_over) < cardinality(pks) THEN' ;;
  rows_of_the_first_look_lost_in_the_second)
    in_function decide_between 'CASE WHEN kept IS NULL THEN found_now' 'CASE WHEN true THEN found_now' ;;
  rows_of_two_looks_numbered_apart)
    in_function decide_between 'x.rb_takes, row_number() OVER () AS rb_nth FROM (TABLE' 'x.rb_takes, x.rb_nth FROM (TABLE' ;;
  rows_changed_beside_those_in_conflict_passed_over)
    in_function decide_between '                left_over := rowbranch.rows_not_kept(left_over, tbl, changed, caller, caller_path);' "                left_over := '{}';" ;;
  tables_of_the_source_not_held_first_to_refuse_its_changes)
    in_function decide_every_row_between "from_the_source AND keep = 'refused'" 'false' ;;
  only_rows_in_conflict_refused_by_the_call_for_all)
    in_function decide_every_row_between "    IF keep = 'refused' THEN
        number :=" '    IF false THEN
        number :=' ;;
  row_refused_already_counted_again)
    in_function refuse_every_change "<> ''refused''" "<> ''theirs''" ;;
  row_decided_as_mine_not_refused_by_the_call_for_all)
    in_function refuse_every_change "THEN %s <> ''refused'' ELSE" "THEN %s IS NULL ELSE" ;;
  hidden_row_refused_by_the_call_for_all)
    in_function refuse_every_change 'CASE WHEN NOT y.rb_seen THEN false WHEN' 'CASE WHEN' ;;
  rows_written_with_their_triggers_by_resolve_rows)
    OLD=' || strcmp(body_name_of(fcinfo), "resolve_rows_body") == 0' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  way_on_from_mine_not_told)
    in_function decide_between "ELSIF keep = 'mine' THEN" 'ELSIF false THEN' ;;
  way_on_from_mine_not_told_with_the_rows_given)
    in_function decide_rows "CASE keep WHEN 'mine' THEN ' ' ||" "CASE WHEN false THEN ' ' ||" ;;
  nothing_to_refuse_called_a_row_in_no_conflict)
    in_function decide_between "ELSIF keep = 'refused' THEN" 'ELSIF false THEN' ;;
  refusal_of_another_row_called_a_row_in_no_conflict)
    in_function decide_rows "            IF keep = 'refused' THEN" '            IF false THEN' ;;
  refused_row_asked_what_followed_it)
    in_function decide_rows ' AND NOT are_refused AND cardinality(met.updated) > 0' ' AND cardinality(met.updated) > 0' ;;
  row_let_go_written_at_once)
    in_function decide_rows "IF keep = 'theirs' AND NOT are_refused THEN" "IF keep = 'theirs' THEN" ;;
  rows_changed_after_their_refusal_left_by_the_call_for_the_rest)
    in_function decide_every_row_between 'CONTINUE WHEN of_the_table = 0;' 'CONTINUE WHEN of_the_table = 0 OR conflicting.is_refused;' ;;
  rows_changed_after_their_refusal_decided_as_in_conflict)
    in_function decide_every_row_between 'IF conflicting.is_refused THEN' 'IF false THEN' ;;
  refused_row_given_another_key_by_a_merge)
    in_function take_from_branch 'FROM rowbranch.keys_that_change_rows_with_an_update(tables_along, changed) c;' 'FROM rowbranch.keys_that_change_rows_with_an_update(tables_along, changed) c WHERE false;' ;;
  refused_row_given_another_key_by_a_resolve)
    in_function take_rows_of_the_other 'WHERE rowbranch.has_refused_rows(e.relid, taker, giver)), tables) c;' 'WHERE false), tables) c;' ;;
  rows_below_a_refused_row_asked_about_beside_a_decision)
    in_function rows_taken_along ', refused_too => false)' ')' ;;
  merge_stopped_for_a_reference_no_decision_keeps)
    in_function take_from_branch 'WHERE a.rb_clash @> %L::text[]' 'WHERE a.rb_clash @> %L::text[] OR true' ;;
  rows_holding_a_value_sought_under_a_later_snapshot)
    OLD='LANGUAGE c STABLE ROWS 1 COST 100' NEW='LANGUAGE c VOLATILE ROWS 1 COST 100' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  copies_made_in_any_order)
    in_function copies_out_of_step 'ORDER BY 4 NULLS LAST, 5 DESC, 1' 'ORDER BY 4 NULLS LAST, 5 DESC' ;;
  copies_for_writes_read_by_the_planner)
    OLD='	rowbranch_leave_copies_for_writes_out(rel, relation_oid);' NEW='	(void) rowbranch_leave_copies_for_writes_out;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  absences_given_a_key)
    OLD='{"rb_absent", ' NEW='{for_writes ? NULL : "rb_absent", ' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  deleted_rows_given_a_key)
    OLD='for_writes ? "rb_dead" : NULL}' NEW='NULL}' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  values_not_sought_in_the_table)
    in_function rows_holding_sql "                  i.indexrelid || ARRAY(SELECT to_regclass" "                  ARRAY(SELECT to_regclass" ;;
  values_not_sought_in_the_history)
    in_function rows_holding_sql 'w.beside = e.history OR cardinality(layers) > 0' 'w.beside <> e.history AND cardinality(layers) > 0' ;;
  values_not_sought_in_the_history_of_a_branch)
    in_function rows_holding_sql '(w.for_writes OR w.beside = e.layer)' '(w.beside IN (e.history, e.layer))' ;;
  values_not_sought_in_the_rows_of_a_branch)
    in_function rows_holding_sql '(w.for_writes OR w.beside = e.layer)' 'w.for_writes' ;;
  values_not_sought_in_the_layers_left_out)
    in_function rows_holding_sql 'w.unique_among_live_rows AND cardinality(layers) > 0' 'false' ;;
  version_of_the_same_values_told_again)
    OLD='	if (is_told(sought, *told_alike, row))' NEW='	if (false && is_told(sought, *told_alike, row))' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/stored.c ;;
  value_left_behind_by_a_row_held)
    in_function is_the_row_held_sql '%s AND record_image_eq(ROW(%s), ROW(%s))' '%s AND (true OR record_image_eq(ROW(%s), ROW(%s)))' ;;
  index_made_since_the_snapshot_asked)
    OLD='	if (!TransactionIdIsCurrentTransactionId(made_by) && XidInMVCCSnapshot' NEW='	if (false && XidInMVCCSnapshot' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/stored.c ;;
  index_made_in_the_transaction_refused)
    OLD='	if (!TransactionIdIsCurrentTransactionId(made_by) && XidInMVCCSnapshot' NEW='	if (XidInMVCCSnapshot' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/stored.c ;;
  index_replaced_since_the_statement_was_planned_refused)
    OLD='		if (!stored_in->rd_index->indisvalid)
			refuse_an_index_still_made(sought->held_by);
	}' NEW='	}
	if (!stored_in->rd_index->indisvalid)
		refuse_an_index_still_made(sought->held_by);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/stored.c ;;
  index_replaced_since_the_statement_was_planned_taken_for_a_new_one)
    OLD='	if (stored_in->rd_index->indisvalid)' NEW='	if (true)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/stored.c ;;
  copy_not_made_to_the_end_asked)
    in_function has_every_key_stored 'AND missing.to_copy = held_by' 'AND false' ;;
  copy_on_the_rows_of_the_branches_not_made_passed_over)
    in_function read_for_an_index_sql 'copy_on_the_layers IS NOT NULL' 'false' ;;
  copy_on_the_rows_of_the_branches_half_made_taken_for_a_whole_one)
    in_function read_for_an_index_sql ' AND made.indisvalid' '' ;;
  copy_on_the_rows_of_the_branches_not_made_first)
    in_function copies_out_of_step 'ORDER BY 4 NULLS LAST, 5 DESC, 1' 'ORDER BY 4 NULLS LAST, 1' ;;
  copy_made_of_versions_without_a_key)
    OLD='has_every_key = !for_writes || every_version_has_a_key(beside_oid, index_oid);' NEW='has_every_key = true || every_version_has_a_key(beside_oid, index_oid);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  copy_of_versions_without_a_key_made_beside_writes)
    OLD='	concurrently = concurrently && has_every_key;' NEW='	concurrently = concurrently;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  copy_without_some_versions_kept_through_a_rewrite)
    OLD='		rowbranch_drop_copies_without_some_versions(beside_oid);' NEW='		(void) rowbranch_drop_copies_without_some_versions;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rewrite.c ;;
  copy_without_some_versions_kept_through_a_change_that_follows)
    OLD='		rowbranch_drop_copies_without_some_versions(beside_oid);' NEW='		(void) rowbranch_drop_copies_without_some_versions;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  versions_without_keys_not_noted)
    OLD='		rowbranch_note_versions_without_keys(table_recorded_from(source), recording->copies_without_the_keys);' NEW='		(void) rowbranch_note_versions_without_keys;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  versions_of_rows_not_read_given_a_key)
    OLD='(reaches_every_row && !rowbranch_reads_every_row(table_oid))' NEW='(false && rowbranch_reads_every_row(table_oid) && reaches_every_row)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  versions_of_a_truncated_table_given_a_key)
    OLD='	recording = open_recording(trigdata->tg_trigger, source, true);' NEW='	recording = open_recording(trigdata->tg_trigger, source, false);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  versions_given_no_key_for_a_reader_of_every_row)
    OLD='(reaches_every_row && !rowbranch_reads_every_row(table_oid))' NEW='reaches_every_row' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  versions_given_no_key_of_any_index)
    OLD='		if (rowbranch_has_code_without_a_path(index, is_not_read))' NEW='		if (index->rd_indexprs != NIL || RelationGetIndexExpressions(index) != NIL)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  copy_noted_since_the_statement_was_planned_read)
    OLD='		refuse_versions_without_keys(stored_in, sought->table, sought->snapshot);' NEW='		(void) refuse_versions_without_keys;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/stored.c ;;
  cancel_taken_for_a_version_without_a_key)
    OLD='		if (rowbranch_is_of_the_server(raised))' NEW='		if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/stored.c ;;
  cancel_taken_for_a_version_that_raises_an_error)
    OLD='		if (rowbranch_is_of_the_server(raised))
			ReThrowError(raised);
		has_every_key = false;' NEW='		has_every_key = false;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  versions_with_columns_not_read_given_a_key)
    OLD='!rowbranch_is_layer(RelationGetRelid(source)) && !rowbranch_reads_every_column(table_oid)' NEW='false' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  versions_on_a_branch_given_no_key_for_columns_not_read)
    OLD='!rowbranch_is_layer(RelationGetRelid(source)) && ' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  versions_given_no_key_of_columns_that_are_read)
    OLD=' && !rowbranch_reads_the_columns_of(index, columns_not_read_of, FIXED_COLUMNS)' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  columns_not_read_told_on_a_branch)
    OLD='		if (locks_the_rows_it_meets || writes_over_rows_of(table_oid, rights_asked_for))' NEW='		if (locks_the_rows_it_meets)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  update_by_a_role_without_a_column_let_through)
    OLD=' && (asked_for->requiredPerms & (ACL_UPDATE | ACL_DELETE)) != 0)' NEW=' && (asked_for->requiredPerms & ACL_DELETE) != 0)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  insert_by_a_role_without_a_column_refused)
    OLD=' && (asked_for->requiredPerms & (ACL_UPDATE | ACL_DELETE)) != 0)' NEW=')' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  delete_from_another_table_taken_for_one_from_this)
    OLD='		if (asked_for->relid == table_oid && (asked_for->requiredPerms & (ACL_UPDATE' NEW='		if ((asked_for->requiredPerms & (ACL_UPDATE' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  row_met_by_a_role_without_a_column_told)
    OLD='		if (locks_the_rows_it_meets || writes_over_rows_of(' NEW='		if (writes_over_rows_of(' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  row_met_through_a_view_of_another_told)
    OLD='(locks_the_rows_it_meets && goes_through_a_view_of_another(rights_asked_for, ACL_INSERT))' NEW='false' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  row_met_by_a_role_that_reads_it_taken_for_one_it_does_not)
    OLD='locks_the_rows_it_meets && goes_through_a_view_of_another(rights_asked_for, ACL_INSERT)' NEW='locks_the_rows_it_meets' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  insert_that_meets_no_row_taken_for_one_that_does)
    OLD='STATED_MARK ROWS_THAT_MEET " ")' NEW='STATED_MARK ROWS_THAT_MEET)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  index_of_columns_that_are_read_refused)
    OLD='			!(found->is_given_columns_not_read && rowbranch_reads_the_columns_of(index, RelationGetRelid(table), 0)) &&
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  value_of_an_index_that_carries_columns_not_found)
    OLD='place < sought->held_by->rd_index->indnatts' NEW='place < sought->count' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/stored.c ;;
  rows_not_read_told_on_a_branch)
    OLD='	rowbranch_refuse_to_tell_rows_not_read(rowbranch_table_of_the_layer(written), rights_asked_for, is_a_merge || locks_the_rows_it_meets((ModifyTableState *) node), is_a_merge);' NEW='	(void) locks_the_rows_it_meets;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  row_a_merge_meets_told)
    OLD='is_a_merge || locks_the_rows_it_meets(' NEW='locks_the_rows_it_meets(' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  row_a_merge_meets_past_a_policy_told)
    OLD='(is_a_merge && matches_rows_a_policy_hides(table_oid, rights_asked_for))' NEW='false' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  insert_beside_a_policy_refused)
    OLD='(is_a_merge && matches_rows' NEW='(matches_rows' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  merge_that_reads_refused_beside_a_policy)
    OLD='asked_for->relid == table_oid && (asked_for->requiredPerms & ACL_SELECT) == 0' NEW='asked_for->relid == table_oid' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  two_rows_of_one_value_met_told_as_an_upsert)
    OLD='geterrcode() != ERRCODE_CARDINALITY_VIOLATION ||' NEW='true ||' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  error_of_a_subquery_told_as_one_of_a_value)
    OLD='!TupIsNull(row_met) &&
		' NEW='TupIsNull(row_met) ||
		' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  row_met_twice_by_a_function_told_as_one_of_a_value)
    OLD=' == claim->ps.state->es_output_cid;' NEW=' >= 0;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  statement_that_reads_taken_for_one_that_does_not)
    OLD='		if ((asked_for->requiredPerms & ACL_SELECT) == 0)' NEW='		if (true)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  rows_reached_with_the_rights_of_another_role_not_looked_at)
    OLD='	if (goes_through_a_view_of_another(rights_asked_for, ACL_UPDATE | ACL_DELETE))' NEW='	if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  statement_without_the_right_to_read_not_looked_at)
    OLD='	is_read_as_it_is_written = pg_class_aclcheck(table_oid, GetUserId(), ACL_SELECT) == ACLCHECK_OK;' NEW='	is_read_as_it_is_written = true;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  policies_for_one_command_not_looked_at)
    OLD='		is_read_as_it_is_written &= policy->polcmd == '\''*'\'';' NEW='		(void) policy;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/rights.c ;;
  versions_without_keys_asked_by_a_role_that_does_not_read_them)
    in_function read_for_an_index_sql 'WHERE rowbranch.reads_every_row(%L::regclass)' 'WHERE %L::regclass IS NOT NULL' ;;
  copies_without_keys_noted_for_good)
    in_function create_branch_body 'DELETE FROM rowbranch.without_keys noted WHERE noted.ctid' 'DELETE FROM rowbranch.without_keys noted WHERE false AND noted.ctid' ;;
  copies_without_keys_forgotten_beside_a_branch)
    in_function create_branch_body ' AND NOT EXISTS (SELECT 1 FROM rowbranch.branch_list b WHERE NOT b.is_tag) THEN' ' THEN' ;;
  copies_without_keys_forgotten_beside_an_open_branch)
    in_function create_branch_body 'IF pg_snapshot_xmin(pg_current_snapshot()) = pg_current_xact_id() AND ' 'IF ' ;;
  copies_without_keys_forgotten_only_without_a_tag)
    in_function create_branch_body 'NOT EXISTS (SELECT 1 FROM rowbranch.branch_list b WHERE NOT b.is_tag) THEN' 'NOT EXISTS (SELECT 1 FROM rowbranch.branch_list b) THEN' ;;
  copies_without_keys_noted_in_the_way_of_a_publication)
    OLD='ALTER TABLE rowbranch.without_keys REPLICA IDENTITY FULL;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  predicate_of_a_hidden_row_computed_for_the_layer)
    OLD='		entered.ri_IndexRelationInfo[nth]->ii_Predicate = NIL;' NEW='		(void) entered;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden.c ;;
  row_met_by_one_outside_the_predicate)
    in_function rows_met_sql "'rb_new.rb_in AND '" "''" ;;
  index_made_since_the_snapshot_told_by_no_name)
    in_function taken_value '    IF NOT FOUND THEN
        RAISE EXCEPTION '\''could not serialize' '    IF false THEN
        RAISE EXCEPTION '\''could not serialize' ;;
  catalogs_read_from_end_to_end_for_the_statement_of_a_branch)
    OLD='	rowbranch_read_catalogs_by_their_indexes();
	template_text' NEW='	template_text' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  catalogs_read_from_end_to_end_for_a_value_at_the_end)
    OLD='	rowbranch_read_catalogs_by_their_indexes();
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/deferred.c ;;
  catalogs_read_from_end_to_end_for_the_rows_an_upsert_meets)
    OLD='LANGUAGE sql STABLE SET search_path = pg_catalog, pg_temp SET enable_indexscan = on' NEW='LANGUAGE sql STABLE SET search_path = pg_catalog, pg_temp' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  catalogs_read_from_end_to_end_for_the_values_of_a_branch)
    OLD='layer_written integer DEFAULT NULL) RETURNS text
LANGUAGE sql STABLE SET enable_indexscan = on' NEW='layer_written integer DEFAULT NULL) RETURNS text
LANGUAGE sql STABLE' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  page_of_the_index_left_before_a_key_of_the_layer_is_judged)
    OLD='state->keys, side == LAYER || (state->sides[side].died_seq_in_index > 0 && !state->at_pin));' NEW='state->keys, state->sides[side].died_seq_in_index > 0 && !state->at_pin);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden_keys.c ;;
  page_once_seen_visible_believed)
    OLD='		if (side == LAYER ? !VM_ALL_VISIBLE(' NEW='		static Reader *believed_by;
		static BlockNumber believed;

		if (side == LAYER && believed_by == reader && believed == ItemPointerGetBlockNumber(place))
			;
		else if (side == LAYER && VM_ALL_VISIBLE(reader->relation, ItemPointerGetBlockNumber(place), &reader->visible_map))
		{
			believed_by = reader;
			believed = ItemPointerGetBlockNumber(place);
		}
		else if (side == LAYER ? !VM_ALL_VISIBLE(' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden_keys.c ;;
  conditions_on_a_union_moved_into_its_arms)
    OLD='	if (entry->rtekind != RTE_RELATION)
		return;
	entry->securityQuals' NEW='	if (entry->rtekind == RTE_SUBQUERY && entry->subquery->setOperations != NULL)
	{
		foreach_node(RangeTblEntry, under, entry->subquery->rtable)
		{
			Query	   *read = under->subquery;
			bool		has_sublinks = false;

			read->jointree->quals = make_and_qual(read->jointree->quals, ReplaceVarsFromTargetList(copyObject(arm->jointree->quals), 1, 0, entry,
				read->targetList, 0, REPLACEVARS_REPORT_ERROR, 0, &has_sublinks));
			read->hasSubLinks = read->hasSubLinks || checkExprHasSubLink(read->jointree->quals);
		}
		arm->jointree->quals = NULL;
	}
	if (entry->rtekind != RTE_RELATION)
		return;
	entry->securityQuals' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  sampled_keys_compared_as_they_are_stored)
    OLD='get_opcode(equality), (Datum) 0);' NEW='get_opcode(lookup_type_cache(TupleDescAttr(RelationGetDescr(index), i)->atttypid, TYPECACHE_EQ_OPR)->eq_opr), (Datum) 0);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden_keys.c ;;
  count_of_hidden_keys_open_to_every_role)
    OLD='REVOKE EXECUTE ON FUNCTION rowbranch.hidden_keys_read() FROM PUBLIC;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  hidden_keys_read_without_the_body_check)
    OLD='	rowbranch_only_the_extension_body("hidden_keys_read");' NEW='	(void) 0;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden_keys.c ;;
  count_of_hidden_keys_in_a_message)
    OLD='	of_the_statement.sets++;
' NEW='	of_the_statement.sets++;
	elog(DEBUG1, "keys hidden from the branch: " UINT64_FORMAT, held->keys->count);
' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden_keys.c ;;
  keys_read_in_order_without_an_operator_for_it)
    OLD=' && (state->keys > 1 || (OidIsValid(state->not_less[i]) && OidIsValid(state->not_more[i])))' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden_keys.c ;;
  rows_that_no_policy_shows_looked_for_by_an_index)
    OLD='	if (!is_on_branch() || IS_DUMMY_REL(rel))' NEW='	if (!is_on_branch())' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  condition_of_a_table_taken_for_a_question_of_a_read)
    OLD='	return expression_tree_walker(node, own_statement_walker, context);' NEW='	if (IsA(node, FuncExpr))
		give_the_read_its_function(&(Query) {.jointree = makeFromExpr(NIL, node)});
	return expression_tree_walker(node, own_statement_walker, context);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  question_about_a_key_not_open_to_every_role)
    OLD='GRANT EXECUTE ON FUNCTION rowbranch.is_inherited TO PUBLIC;
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' pg_rowbranch--0.2.sql ;;
  keys_held_in_more_than_the_memory_of_a_hash)
    OLD='	return get_hash_memory_limit() * (is_shared' NEW='	return 1024 * get_hash_memory_limit() * (is_shared' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden_keys.c ;;
  keys_of_several_processes_held_in_the_memory_of_one)
    OLD='(is_shared ? 1 + max_parallel_workers_per_gather : 1);' NEW='(is_shared ? 1 : 1);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden_keys.c ;;
  keys_of_one_process_held_in_the_memory_of_several)
    OLD='(is_shared ? 1 + max_parallel_workers_per_gather : 1);' NEW='(1 + max_parallel_workers_per_gather);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden_keys.c ;;
  keys_gathered_by_every_process)
    OLD='	return shared != NULL && (IsParallelWorker() || IsInParallelMode());' NEW='	return false;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/shared_sets.c ;;
  shared_keys_kept_after_a_failure)
    OLD='			let_go_of_set(held);' NEW='			held->owner = NULL;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden_keys.c ;;
  keys_gathered_as_they_are_now)
    OLD='	Snapshot	snapshot = GetActiveSnapshot();
	TableScanDesc' NEW='	SnapshotData now = *GetActiveSnapshot();
	Snapshot	snapshot = (now.curcid = GetCurrentCommandId(false), &now);
	TableScanDesc' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden_keys.c ;;
  rows_updated_in_place_not_followed)
    OLD='	if (ItemIdIsRedirected(item))' NEW='	if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden_keys.c ;;
  first_looks_taken_for_all_of_a_scan)
    OLD='(looked_in->cost_of_looking - looked_in->cost_when_last_weighed) / (state->asked - state->asked_when_last_weighed);' NEW='looked_in->cost_of_looking / state->asked;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden_keys.c ;;
  looks_of_one_scan_taken_for_those_of_the_next)
    OLD='	if (state->asked - state->asked_by_earlier_scans >= CALLS_BEFORE_A_SET_IS_WEIGHED)' NEW='	if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden_keys.c ;;
  page_of_a_branch_read_from_its_first_key)
    OLD='paths_through_only(root, rel, index);' NEW='rel->pathlist;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  keys_expected_for_the_whole_table_of_an_index)
    OLD='rows = Min(rows, rel->tuples * share_through_an_index(root, rel, path, asked_first));' NEW='(void) share_through_an_index(root, rel, path, asked_first);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  keys_expected_for_the_rows_left_by_a_branch)
    OLD='	if (asked_about->constisnull || ' NEW='	if (!IsA(scan, SeqScan) || ' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  readers_kept_after_rows_were_copied)
    OLD='state->copies_made == rowbranch_copies_made' NEW='true' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden_keys.c ;;
  keys_held_kept_after_rows_were_copied)
    OLD='held->copies_made == state->copies_made' NEW='true' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden_keys.c ;;
  shared_keys_attached_twice)
    OLD='	dsm_segment *segment = dsm_find_mapping(handle);' NEW='	dsm_segment *segment = NULL;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden_keys.c ;;
  shared_keys_left_while_another_scan_asks_them)
    OLD='		if (other->segment == segment)' NEW='		if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden_keys.c ;;
  conditions_on_a_key_forgotten_with_the_key)
    OLD='	MemoryContextSwitchTo(state->context);
	if (is_turned)' NEW='	MemoryContextSwitchTo(caller);
	if (is_turned)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden_keys.c ;;
  history_before_a_branch_given_memory)
    OLD='	if (side == LAYER || !*is_told)' NEW='	if (true)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden_keys.c ;;
  history_before_a_branch_asked_about)
    OLD='asked->per_tuple = OPERATORS_FOR_A_ROW * cpu_operator_cost;' NEW='asked->per_tuple = 2 * cpu_operator_cost;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden_keys.c ;;
  history_before_a_branch_read_in_order)
    OLD='		sort_an_arm_without_rows(root, rel, entry);' NEW='		(void) sort_an_arm_without_rows;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  layer_told_by_distance_not_sorted)
    OLD='		sort_a_layer_told_by_distance(root, rel, entry);' NEW='		(void) sort_a_layer_told_by_distance;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  history_after_a_branch_sorted)
    OLD='		rowbranch_ends_with_a_record_after(entry->relid, DatumGetInt64(pin_seq->constvalue)))' NEW='		false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  keys_past_the_statistics_forgotten)
    OLD='		if (!held->is_full)
			break;' NEW='		if (true)
			break;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden_keys.c ;;
  asking_about_keys_not_priced)
    OLD='path->total_cost += (once + of_the_rows / processes_sharing(path)) / times;' NEW='(void) of_the_rows;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  row_of_a_key_found_not_priced)
    OLD='state.form == KEY_IS_ONE_NUMBER ? 0 : ROWBRANCH_COST_OF_A_PAGE_SEEN_BEFORE;' NEW='0;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden_keys.c ;;
  keys_read_in_order_priced_as_looked_for)
    OLD='is_along(path, prices[question].first_key_column)' NEW='is_along(path, InvalidAttrNumber)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  paths_compared_before_they_are_priced)
    OLD='		rel->pathlist = rel->partial_pathlist = NIL;
		create_index_paths(root, rel);' NEW='		paths = partial_paths = NIL;
		create_index_paths(root, rel);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  paths_not_compared_once_priced)
    OLD='		keep_the_cheapest_paths(rel);' NEW='		(void) keep_the_cheapest_paths;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  page_come_back_to_not_priced)
    OLD='			charge_for_going_back_to_pages(root, rel);' NEW='			(void) charge_for_going_back_to_pages;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  keys_new_to_the_parent_taken_for_hidden)
    OLD='rowbranch_entries_counted_for_the_plan(records, records_layer) * share_new_after(records, records_layer, pin_seq)' NEW='0 * share_new_after(records, records_layer, pin_seq)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden_keys.c ;;
  few_leaves_of_a_layer_counted)
    OLD='#define LEAVES_SAMPLED_UNDER_A_PAGE 16' NEW='#define LEAVES_SAMPLED_UNDER_A_PAGE 8' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden_keys.c ;;
  collation_of_a_key_looked_for_not_counted)
    OLD='COST_OF_A_PROBE + COMPARISONS_OF_A_PROBE * state->cost_of_a_comparison;' NEW='COST_OF_A_PROBE;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden_keys.c ;;
  processes_beside_a_look_not_counted)
    OLD='#define COST_BESIDE_OTHER_PROCESSES 1.25' NEW='#define COST_BESIDE_OTHER_PROCESSES 1' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden_keys.c ;;
  keys_never_gathered_past_what_was_expected)
    OLD='Max(looked_in->cost_of_looking, to_come * of_one_look) * held' NEW='to_come * of_one_look * held' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden_keys.c ;;
  rows_expected_of_a_join_believed)
    OLD='expect_calls(innerPlan(node), -fabs(times) *' NEW='expect_calls(innerPlan(node), fabs(times) *' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  rows_expected_of_an_index_read_alone_not_told)
    OLD='		case T_IndexOnlyScan:
		case T_BitmapHeapScan:
		case T_TidScan:' NEW='		case T_BitmapHeapScan:
		case T_TidScan:' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  keys_never_gathered_inside_a_join)
    OLD='#define SHARE_OF_A_PASS_LOOKED_FOR_FIRST 0.125' NEW='#define SHARE_OF_A_PASS_LOOKED_FOR_FIRST 1000' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden_keys.c ;;
  conditions_behind_two_questions_not_looked_for)
    OLD='= level_after_the_questions(root, rel);' NEW='= Min(1, level_after_the_questions(root, rel));' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  conditions_looked_for_ahead_of_a_policy)
    OLD='			level = Min(level, clause->security_level);' NEW='			level = Max(level, clause->security_level);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  table_not_read_in_the_order_of_its_key_by_one_process)
    OLD='		rel->pathlist = lappend(rel->pathlist, create_index_path(root, index, NIL, NIL, NIL, NIL, ForwardScanDirection, false, rel->lateral_relids, 1, false));' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  table_not_read_in_the_order_of_its_key_by_several_processes)
    OLD='		if (in_parallel->parallel_workers > 0)' NEW='		if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  pages_of_a_look_for_a_key_not_priced)
    OLD='#define PAGES_OF_A_PROBE 2' NEW='#define PAGES_OF_A_PROBE 0' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden_keys.c ;;
  memory_of_several_processes_not_priced)
    OLD='is_told ? share_that_fits(price.keys[side], true) : 1;' NEW='price.share_held[side];' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden_keys.c ;;
  first_step_of_a_write_without_statistics)
    OLD='	inherited->relid = RelationGetRelid(table);' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  rows_of_every_branch_told_of_one)
    OLD='	if (is_arm && attnum == LAYER_NUMBER_ATTNO &&' NEW='	if (false && attnum == LAYER_NUMBER_ATTNO &&' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  rows_of_a_layer_counted_for_every_read)
    OLD='	if (counted->plan != plans_begun ||' NEW='	if (true ||' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden_keys.c ;;
  rows_of_a_layer_kept_from_an_earlier_plan)
    OLD='	plans_begun++;' NEW='	plans_begun = 1;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden_keys.c ;;
  keys_of_a_layer_looked_up_for_every_read)
    OLD='		if (counted->share_in_the_table < 0)' NEW='		if (true)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden_keys.c ;;
  keys_compared_in_a_plan_by_the_names_of_the_session)
    OLD='	bool		compares_by_fixed_names = rowbranch_compares_keys_by_fixed_names(table_beside(layer_oid));' NEW='	bool		compares_by_fixed_names = false;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden_keys.c ;;
  keys_compared_in_a_read_by_the_names_of_the_session)
    OLD='		state->compares_by_fixed_names = rowbranch_compares_keys_by_fixed_names(table_beside(state->sides[state->sides[LAYER].is_there ? LAYER : RECORDS].relation_oid));' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden_keys.c ;;
  keys_compared_by_fixed_names_for_every_role)
    OLD='	if (rowbranch_reads_every_row(table_oid))
		return false;
	table =' NEW='	table =' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/keys.c ;;
  rows_of_a_layer_counted_for_one_key)
    OLD='	for (int argument = FIRST_KEY_ARGUMENT; argument < list_length(arguments); argument++)
	{
		Node	   *key' NEW='	return false;
	for (int argument = FIRST_KEY_ARGUMENT; argument < list_length(arguments); argument++)
	{
		Node	   *key' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/hidden_keys.c ;;
  rows_of_a_layer_told_for_one_key)
    OLD='	if (of_the_layer == NULL || names_one_key(root, rel, InvalidAttrNumber))' NEW='	if (of_the_layer == NULL || (names_one_key(root, rel, InvalidAttrNumber) && false))' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  small_branch_not_planned_as_ten_pages)
    OLD='	rows = Max(rows, rel->tuples * PAGES_PLANNED_AT_LEAST / rel->pages);' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  small_table_planned_at_its_size)
    OLD='	else if (!is_table_arm(root->simple_rte_array[rel->relid], &planned_pin))' NEW='	else if (!is_table_arm(root->simple_rte_array[rel->relid], &planned_pin) || true)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  empty_table_planned_without_rows)
    OLD='	else if (!asks_for_a_key_to_write(root))' NEW='	else if (!asks_for_a_key_to_write(root) || true)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  small_table_read_expected_to_fill_ten_pages)
    OLD='	else if (!asks_for_a_key_to_write(root))' NEW='	else if (!asks_for_a_key_to_write(root) && false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  small_table_read_planned_at_its_size)
    OLD='		rel->pages = Max(rel->pages, PAGES_PLANNED_AT_LEAST);
		return;' NEW='		return;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  rows_to_change_expected_to_fill_ten_pages)
    OLD='		if (is_claim_of_rows && (' NEW='		if (false && is_claim_of_rows && (' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  rows_an_upsert_meets_expected_as_few)
    OLD='(writer->parent_root == NULL || writer->parent_root->parse->commandType != CMD_INSERT)' NEW='true' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  rows_claimed_not_expected)
    OLD='		expect_the_rows_claimed(root, rel, entry);' NEW='		(void) expect_the_rows_claimed;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  rows_claimed_expected_of_one_key)
    OLD='!rowbranch_is_layer(entry->relid) || names_one_key(root, rel, InvalidAttrNumber) || ' NEW='!rowbranch_is_layer(entry->relid) || ' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  rows_claimed_expected_for_each_outer_row)
    OLD=' || is_asked_for_each_outer_row(root, rel))' NEW=' || (false && is_asked_for_each_outer_row(root, rel)))' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  rows_claimed_expected_of_each_lookup)
    OLD='		if (path->param_info == NULL)
			path->rows = Max(' NEW='		if (true)
			path->rows = Max(' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  rows_claimed_of_another_table_expected)
    OLD='	return target->relid == layer_oid && is_marked_as_a_claim(target) ?' NEW='	return is_marked_as_a_claim(target) ?' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  rows_written_taken_for_claimed)
    OLD='	return target->relid == layer_oid && is_marked_as_a_claim(target) ?' NEW='	return target->relid == layer_oid ?' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  claim_planned_behind_the_move_of_keys)
    OLD='moves_keys ? with_queries_given : list_length(write->cteList)' NEW='list_length(write->cteList)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  claim_ahead_of_a_lock_planned_behind_the_with_query)
    OLD='	if (context->depth > 0)
		context->claims_ahead_of_with_queries' NEW='	if (false)
		context->claims_ahead_of_with_queries' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  values_of_every_branch_told_of_one)
    OLD='			read->tuples -= rel->tuples * ' NEW='			read->tuples -= 0 * ' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  copy_reads_an_enabled_partition_of_main)
    OLD='(!copy->is_from && holds_an_enabled_partition(table_oid))' NEW='false' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  lookup_of_a_key_asked_as_a_write)
    OLD='asked_about == STATEMENT_OF_THE_KEY || is_lookup_of_a_key(range_table) ||' NEW='asked_about == STATEMENT_OF_THE_KEY ||' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/bound.c ;;
  row_in_the_way_updated_by_do_select)
    OLD='write->onConflict->action != ONCONFLICT_NOTHING && ' NEW='false && ' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  check_not_asked_about_a_new_expression)
    OLD='	drop_checks_that_read(beside, table_attnum + fixed);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  numbers_of_the_extension_copied_by_a_subscription)
    OLD='			RemoveSubscriptionRel(InvalidOid, sequence);' NEW='			(void) sequence;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  page_of_the_history_held_between_rows)
    OLD='	table_index_fetch_end(recording->lookup->xs_heapfetch);
	recording->lookup->xs_heapfetch = table_index_fetch_begin(recording->history);
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/history.c ;;
  repacked_table_not_marked)
    OLD='sub_id == 0 && rowbranch_is_repacking_concurrently)' NEW='sub_id == 0 && false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/storage.c ;;
  call_not_read_again_after_a_repack)
    OLD='		return is_repacked_since(GetActiveSnapshot(), relation_oid);' NEW='		return false;' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/calls.c ;;
  rows_of_copy_kept_with_null_told_as_skipped)
    OLD='				reader->opts.on_error == COPY_ON_ERROR_IGNORE ?' NEW='				true ?' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  system_column_let_into_the_condition_of_copy)
    OLD='		if (attno < 0)
			ereport(ERROR,' NEW='		if (false)
			ereport(ERROR,' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  conflict_met_by_an_index_not_valid_yet)
    OLD='		if (index->rd_index->indisvalid)
			valid = lappend_oid(valid, index_oid);' NEW='		valid = lappend_oid(valid, index_oid);' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  conflict_target_without_the_not_null_of_the_table)
    OLD='	SINCE_19(get_relation_notnullatts(root, table);)
' NEW='' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/routing.c ;;
  storage_repacked_concurrently)
    OLD='	if (repacks_concurrently(statement->utilityStmt))' NEW='	if (false)' perl -0pi -e 's/\Q$ENV{OLD}\E/$places++; $ENV{NEW}/ge; print STDOUT $places + 0, "\n" if eof' src/copy.c ;;
  *) echo "unknown mutation $mutation" >&2; exit 2 ;;
esac
}
changed=$(mutate) || true
if [ "$mutation" != none ]; then
  echo "$changed"
  [ "$changed" = 1 ] || { echo "mutation $mutation changed '$changed' places, not 1"; exit 2; }
fi
[ -z "${MUTATE_ONLY:-}" ] || exit 0
make 2>&1 | grep -E ': (warning|error): ' || true
make install DESTDIR="$DESTDIR" > /dev/null
make -C test/helper install DESTDIR="$DESTDIR" > /dev/null
echo "built mutation=$mutation"
