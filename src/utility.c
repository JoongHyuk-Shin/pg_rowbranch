#include "postgres.h"

#include "access/htup_details.h"
#include "access/relation.h"
#include "catalog/dependency.h"
#include "catalog/namespace.h"
#include "catalog/pg_database.h"
#include "catalog/pg_type_d.h"
#include "commands/copy.h"
#include "commands/dbcommands.h"
#include "commands/defrem.h"
#include "executor/spi.h"
#include "miscadmin.h"
#include "nodes/makefuncs.h"
#include "storage/lmgr.h"
#include "tcop/utility.h"
#include "utils/rls.h"
#include "utils/acl.h"
#include "utils/array.h"
#include "utils/builtins.h"
#include "utils/guc.h"
#include "utils/lsyscache.h"
#include "utils/rel.h"
#include "utils/snapmgr.h"
#include "utils/syscache.h"

#include "alter.h"
#include "constraints.h"
#include "deferred.h"
#include "fkeys.h"
#include "identity.h"
#include "indexes.h"
#include "like.h"
#include "maintenance.h"
#include "policies.h"
#include "restore.h"
#include "triggers.h"
#include "upsert.h"
#include "utility.h"

PG_FUNCTION_INFO_V1(rowbranch_is_truncated);

typedef struct TruncateTargets
{
	bool		restart_seqs;
	List	   *views;
	List	   *datas;
	List	   *tables;
	List	   *known;
} TruncateTargets;

static ProcessUtility_hook_type prev_process_utility_hook = NULL;

Oid			rowbranch_truncating = InvalidOid;
static List *truncated_tables = NIL;
static List *unemptied_tables = NIL;

static void rowbranch_process_utility(PlannedStmt *pstmt, const char *queryString, bool readOnlyTree,
									  ProcessUtilityContext context, ParamListInfo params,
									  QueryEnvironment *queryEnv, DestReceiver *dest, QueryCompletion *qc);
static void run_utility(PlannedStmt *pstmt, const char *queryString, bool readOnlyTree,
						ProcessUtilityContext context, ParamListInfo params,
						QueryEnvironment *queryEnv, DestReceiver *dest, QueryCompletion *qc);
static void wait_for_named_tables(Node *stmt);
static List *named_tables(Node *stmt);
static List *commented_tables(CommentStmt *stmt);
static List *dropped_tables(DropStmt *stmt);
static List *referenced_tables(List *elements);
static List *table_of_member(List *names);
static List *table_of_names(List *names);
static void wait_for_table(RangeVar *relation);
static bool has_any_right(Oid relid);
static void next_process_utility(PlannedStmt *pstmt, Node *stmt, const char *queryString, bool readOnlyTree,
								 ProcessUtilityContext context, ParamListInfo params,
								 QueryEnvironment *queryEnv, DestReceiver *dest, QueryCompletion *qc);
static void run_actions(PlannedStmt *pstmt, List *actions, const char *queryString, bool readOnlyTree,
						ProcessUtilityContext context, ParamListInfo params, QueryEnvironment *queryEnv,
						DestReceiver *dest, QueryCompletion *qc);
static void run_on_storage(PlannedStmt *pstmt, Node *stmt, bool as_storage_owner, const char *queryString, bool readOnlyTree,
						   ProcessUtilityContext context, ParamListInfo params, QueryEnvironment *queryEnv,
						   DestReceiver *dest, QueryCompletion *qc);
static void create_statistics(PlannedStmt *pstmt, CreateStatsStmt *rewritten, bool existed, const char *queryString,
							  bool readOnlyTree, ProcessUtilityContext context, ParamListInfo params,
							  QueryEnvironment *queryEnv, DestReceiver *dest, QueryCompletion *qc);
static void create_branched_index(PlannedStmt *pstmt, Oid view, IndexStmt *stmt, bool is_constraint, const char *queryString,
								  bool readOnlyTree, ProcessUtilityContext context, ParamListInfo params,
								  QueryEnvironment *queryEnv, DestReceiver *dest, QueryCompletion *qc);
static bool run_plain_keys(PlannedStmt *pstmt, AlterTableStmt *stmt, const char *queryString, bool readOnlyTree,
						   ProcessUtilityContext context, ParamListInfo params, QueryEnvironment *queryEnv,
						   DestReceiver *dest, QueryCompletion *qc);
static Node *copy_of_branch(CopyStmt *stmt);
static SelectStmt *select_of_branch(Oid view, Oid data, List *attlist);
static bool truncate_branches(PlannedStmt *pstmt, TruncateStmt *stmt, const char *queryString, bool readOnlyTree,
							  ProcessUtilityContext context, ParamListInfo params, QueryEnvironment *queryEnv,
							  DestReceiver *dest, QueryCompletion *qc);
static bool has_branched(List *relations);
static void add_truncated(TruncateTargets *targets, RangeVar *relation, Oid relid, Oid data);
static void check_truncate(Oid view, Oid data, bool restart_seqs);
static void add_referencing(TruncateTargets *targets);
static void check_referencing(TruncateTargets *targets);
static List *referencing_tables(List *parents, List *known);
static Oid	user_table(Oid relid);
static void empty_branch_tables(List *datas);
static List *emptying_order(List *datas, List *keys);
static bool is_referenced_by_any(List *keys, Oid data, List *tables);
static bool references_any(List *keys, Oid data, List *tables);
static List *bookkeeping_oids(const char *sql, List *first, List *second);
static void delete_branch_rows(Oid view);
static Node *vacuum_storage(VacuumStmt *stmt);
static bool may_maintain(Oid view);
static bool is_analyzing(VacuumStmt *stmt);
static void check_analyze_columns(Oid view, List *columns);
static VacuumRelation *storage_relation(Oid relid, List *columns);
static Node *comment_on_view(CommentStmt *stmt);

void
rowbranch_utility_init(void)
{
	prev_process_utility_hook = ProcessUtility_hook;
	ProcessUtility_hook = rowbranch_process_utility;
	rowbranch_restore_init();
	rowbranch_triggers_init();
	rowbranch_fkeys_init();
}

Datum
rowbranch_is_truncated(PG_FUNCTION_ARGS)
{
	PG_RETURN_BOOL(list_member_oid(PG_GETARG_BOOL(1) ? unemptied_tables : truncated_tables, PG_GETARG_OID(0)));
}

static void
rowbranch_process_utility(PlannedStmt *pstmt, const char *queryString, bool readOnlyTree,
						  ProcessUtilityContext context, ParamListInfo params,
						  QueryEnvironment *queryEnv, DestReceiver *dest, QueryCompletion *qc)
{
	TriggerDrops drops;
	KeyDrops	key_drops;
	Node	   *stmt = pstmt->utilityStmt;

	rowbranch_trigger_drops_begin(&drops);
	rowbranch_key_drops_begin(&key_drops);
	PG_TRY();
	{
		run_utility(pstmt, queryString, readOnlyTree, context, params, queryEnv, dest, qc);
	}
	PG_FINALLY();
	{
		rowbranch_key_drops_end(&key_drops);
		rowbranch_trigger_drops_end(&drops);
	}
	PG_END_TRY();
	rowbranch_forget_dropped_triggers(&drops);
	rowbranch_forget_dropped_keys(&key_drops, stmt);
}

static void
run_utility(PlannedStmt *pstmt, const char *queryString, bool readOnlyTree,
			ProcessUtilityContext context, ParamListInfo params,
			QueryEnvironment *queryEnv, DestReceiver *dest, QueryCompletion *qc)
{
	Node	   *stmt;
	bool		is_storage;
	Node	   *policy;
	char	   *dropped_in_use = NULL;
	RestoredObject restored;

	if (IsA(pstmt->utilityStmt, CallStmt))
		pstmt = rowbranch_swap_call_arguments(pstmt);
	stmt = pstmt->utilityStmt;
	if (context != PROCESS_UTILITY_SUBCOMMAND)
		wait_for_named_tables(stmt);
	if (IsA(stmt, AlterTableStmt))
		rowbranch_alter_not_in_use((AlterTableStmt *) stmt);
	policy = rowbranch_policy_utility(stmt, &is_storage);
	if (is_storage)
	{
		run_on_storage(pstmt, policy, true, queryString, readOnlyTree, context, params, queryEnv, dest, qc);
		return;
	}
	if (IsA(stmt, AlterSeqStmt) && context == PROCESS_UTILITY_SUBCOMMAND)
	{
		List	   *placement;
		AlterSeqStmt *linked = rowbranch_identity_link_begin((AlterSeqStmt *) stmt, &placement);

		if (linked != NULL)
		{
			run_on_storage(pstmt, (Node *) linked, true, queryString, readOnlyTree, context, params, queryEnv, dest, qc);
			rowbranch_identity_link_end(placement);
			return;
		}
	}
	if (IsA(stmt, AlterTableStmt) && rowbranch_alter_index((AlterTableStmt *) stmt, pstmt, queryString, params, queryEnv))
	{
		if (qc)
			SetQueryCompletion(qc, CMDTAG_ALTER_INDEX, 0);
		return;
	}
	if (IsA(stmt, AlterTableStmt) && context == PROCESS_UTILITY_SUBCOMMAND)
		rowbranch_like_before_keys((AlterTableStmt *) stmt, pstmt, queryString, params);
	if (IsA(stmt, AlterTableStmt) && rowbranch_identity_alter((AlterTableStmt *) stmt, pstmt, queryString, params, queryEnv, qc))
		return;
	if (IsA(stmt, AlterTableStmt))
	{
		List	   *placements;
		AlterTableStmt *restored = rowbranch_identity_restore_begin((AlterTableStmt *) stmt, &placements);

		if (restored != NULL)
		{
			next_process_utility(pstmt, (Node *) restored, queryString, readOnlyTree, context, params, queryEnv, dest, qc);
			rowbranch_identity_restore_end(restored, placements);
			return;
		}
	}
	if (IsA(stmt, AlterObjectSchemaStmt))
	{
		Oid			view = rowbranch_schema_move_of((AlterObjectSchemaStmt *) stmt);

		if (OidIsValid(view))
		{
			next_process_utility(pstmt, stmt, queryString, readOnlyTree, context, params, queryEnv, dest, qc);
			CommandCounterIncrement();
			rowbranch_schema_move_follow(view);
			return;
		}
	}
	if (IsA(stmt, AlterTableStmt))
	{
		List	   *column_keys;
		List	   *actions = rowbranch_alter_split((AlterTableStmt *) stmt, &column_keys);
		Oid			view;
		ColumnChange *change;

		if (actions != NIL)
		{
			run_actions(pstmt, actions, queryString, readOnlyTree, context, params, queryEnv, dest, qc);
			rowbranch_check_column_bases((AlterTableStmt *) stmt, column_keys);
			return;
		}
		if (rowbranch_storage_options((AlterTableStmt *) stmt, pstmt, queryString, params, queryEnv))
		{
			if (qc)
				SetQueryCompletion(qc, CMDTAG_ALTER_TABLE, 0);
			return;
		}
		view = rowbranch_constraint_view((AlterTableStmt *) stmt);
		if (OidIsValid(view))
		{
			IndexStmt  *index = rowbranch_constraint_run(view, (AlterTableStmt *) stmt, pstmt, queryString, params, queryEnv);

			if (index != NULL)
				create_branched_index(pstmt, view, index, true, queryString, readOnlyTree, context, params, queryEnv, dest, NULL);
			return;
		}
		view = rowbranch_owner_change_of((AlterTableStmt *) stmt);
		if (OidIsValid(view))
		{
			next_process_utility(pstmt, stmt, queryString, readOnlyTree, context, params, queryEnv, dest, qc);
			rowbranch_owner_follow(view);
			return;
		}
		if (rowbranch_alter_triggers((AlterTableStmt *) stmt))
		{
			if (qc)
				SetQueryCompletion(qc, CMDTAG_ALTER_TABLE, 0);
			return;
		}
		change = rowbranch_alter_begin((AlterTableStmt *) stmt);
		if (change != NULL)
		{
			rowbranch_alter_run(change, pstmt, queryString, params, queryEnv);
			rowbranch_alter_end(change);
			rowbranch_check_retyped_keys((AlterTableStmt *) stmt);
			return;
		}
		if (run_plain_keys(pstmt, (AlterTableStmt *) stmt, queryString, readOnlyTree, context, params, queryEnv, dest, qc))
			return;
	}
	if (IsA(stmt, CreateStmt))
	{
		LikeCopy   *copy = rowbranch_like_begin((CreateStmt *) stmt);

		if (copy != NULL)
		{
			LikeCopy   *outer = rowbranch_like_enter(copy);

			PG_TRY();
			{
				next_process_utility(pstmt, (Node *) rowbranch_like_statement(copy), queryString, readOnlyTree, context, params, queryEnv,
									 dest, qc);
				rowbranch_like_end(copy, pstmt, queryString, params);
			}
			PG_FINALLY();
			{
				rowbranch_like_leave(outer);
			}
			PG_END_TRY();
			return;
		}
	}
	if (IsA(stmt, CreateTrigStmt))
	{
		Oid			view;
		CreateTrigStmt *rewritten = rowbranch_create_trigger_begin((CreateTrigStmt *) stmt, &view);

		if (rewritten != NULL)
		{
			next_process_utility(pstmt, (Node *) rewritten, queryString, readOnlyTree, context, params, queryEnv, dest, qc);
			rowbranch_trigger_changed(view, rewritten->trigname, "O");
			return;
		}
		restored = rowbranch_restore_begin(stmt, context);
		next_process_utility(pstmt, stmt, queryString, readOnlyTree, context, params, queryEnv, dest, qc);
		rowbranch_restore_end(restored);
		return;
	}
	if (IsA(stmt, RenameStmt))
	{
		Oid			view;

		if (rowbranch_rename_index((RenameStmt *) stmt) || rowbranch_constraint_rename((RenameStmt *) stmt) ||
			rowbranch_rename_trigger((RenameStmt *) stmt))
		{
			if (qc)
				SetQueryCompletion(qc, CreateCommandTag(stmt), 0);
			return;
		}
		rowbranch_rename_plain_column((RenameStmt *) stmt);
		view = rowbranch_rename_column_of((RenameStmt *) stmt);
		if (OidIsValid(view))
		{
			next_process_utility(pstmt, stmt, queryString, readOnlyTree, context, params, queryEnv, dest, qc);
			rowbranch_rename_follow(view, (RenameStmt *) stmt);
			return;
		}
	}
	if (IsA(stmt, ReindexStmt))
	{
		bool		concurrently = false;
		MemoryContext entry = CurrentMemoryContext;
		List	   *storage = rowbranch_reindex_storage((ReindexStmt *) stmt, &concurrently);

		if (storage != NIL)
		{
			foreach_node(ReindexStmt, each, storage)
			{
				MemoryContextSwitchTo(entry);
				if (!ActiveSnapshotSet())
					PushActiveSnapshot(GetTransactionSnapshot());
				run_on_storage(pstmt, (Node *) each, !concurrently, queryString, readOnlyTree, context, params, queryEnv, dest, qc);
			}
			MemoryContextSwitchTo(entry);
			return;
		}
	}
	if (IsA(stmt, ClusterStmt))
	{
		ClusterStmt *rewritten = rowbranch_cluster_storage((ClusterStmt *) stmt);

		if (rewritten != NULL)
		{
			run_on_storage(pstmt, (Node *) rewritten, true, queryString, readOnlyTree, context, params, queryEnv, dest, qc);
			return;
		}
	}
	if (IsA(stmt, CreateStatsStmt))
	{
		bool		existed = false;
		CreateStatsStmt *rewritten = rowbranch_statistics_storage((CreateStatsStmt *) stmt, queryString, &existed);

		if (rewritten != NULL)
		{
			create_statistics(pstmt, rewritten, existed, queryString, readOnlyTree, context, params, queryEnv, dest, qc);
			return;
		}
	}
	if (IsA(stmt, IndexStmt))
	{
		Oid			view = rowbranch_index_view((IndexStmt *) stmt);

		if (OidIsValid(view))
		{
			create_branched_index(pstmt, view, (IndexStmt *) stmt, false, queryString, readOnlyTree, context, params, queryEnv, dest, qc);
			return;
		}
	}
	if (IsA(stmt, DropOwnedStmt) || (IsA(stmt, DropStmt) && ((DropStmt *) stmt)->removeType == OBJECT_SCHEMA))
	{
		DropReach  *reach = rowbranch_drop_reach(stmt);

		next_process_utility(pstmt, stmt, queryString, readOnlyTree, context, params, queryEnv, dest, qc);
		rowbranch_drop_reached(reach);
		return;
	}
	if (IsA(stmt, TruncateStmt) &&
		truncate_branches(pstmt, (TruncateStmt *) stmt, queryString, readOnlyTree, context, params, queryEnv, dest, qc))
		return;
	if (IsA(stmt, CopyStmt))
		stmt = copy_of_branch((CopyStmt *) stmt);
	else if (IsA(stmt, VacuumStmt))
		stmt = vacuum_storage((VacuumStmt *) stmt);
	else if (IsA(stmt, CommentStmt) && ((CommentStmt *) stmt)->objtype == OBJECT_TABLE)
		stmt = comment_on_view((CommentStmt *) stmt);
	else if (IsA(stmt, CommentStmt) && rowbranch_comment_on_index((CommentStmt *) stmt))
		stmt = NULL;
	else if (IsA(stmt, CommentStmt) && rowbranch_comment_on_constraint((CommentStmt *) stmt))
		stmt = NULL;
	else if (IsA(stmt, CommentStmt) && rowbranch_comment_on_trigger((CommentStmt *) stmt))
		stmt = NULL;
	else if (IsA(stmt, DropStmt) && ((DropStmt *) stmt)->removeType == OBJECT_INDEX)
		stmt = rowbranch_drop_indexes((DropStmt *) stmt, context == PROCESS_UTILITY_TOPLEVEL);
	else if (IsA(stmt, DropStmt) && ((DropStmt *) stmt)->removeType == OBJECT_TRIGGER)
		stmt = rowbranch_drop_trigger((DropStmt *) stmt);
	else if (IsA(stmt, DropStmt))
	{
		rowbranch_forget_plain_children((DropStmt *) stmt);
		stmt = rowbranch_drop_tables((DropStmt *) stmt, &dropped_in_use);
	}
	restored = rowbranch_restore_begin(stmt, context);
	if (stmt != NULL)
		next_process_utility(pstmt, stmt, queryString, readOnlyTree, context, params, queryEnv, dest, qc);
	else if (qc)
		SetQueryCompletion(qc, CreateCommandTag(pstmt->utilityStmt), 0);
	if (dropped_in_use != NULL)
		rowbranch_refuse_in_use(dropped_in_use, "DROP TABLE");
	rowbranch_restore_end(restored);
	if (stmt != NULL && IsA(stmt, AlterTableStmt))
		rowbranch_check_retyped_keys((AlterTableStmt *) stmt);
}

static void
wait_for_named_tables(Node *stmt)
{
	foreach_node(RangeVar, relation, named_tables(stmt))
		wait_for_table(relation);
}

static List *
named_tables(Node *stmt)
{
	List	   *tables = NIL;

	switch (nodeTag(stmt))
	{
		case T_AlterTableStmt:
			tables = list_make1(((AlterTableStmt *) stmt)->relation);
			foreach_node(AlterTableCmd, cmd, ((AlterTableStmt *) stmt)->cmds)
				if (cmd->def != NULL)
					tables = list_concat(tables, referenced_tables(list_make1(cmd->def)));
			break;
		case T_CreateStmt:
			tables = referenced_tables(((CreateStmt *) stmt)->tableElts);
			break;
		case T_IndexStmt:
			tables = list_make1(((IndexStmt *) stmt)->relation);
			break;
		case T_CreateTrigStmt:
			tables = list_make2(((CreateTrigStmt *) stmt)->relation, ((CreateTrigStmt *) stmt)->constrrel);
			break;
		case T_CreatePolicyStmt:
			tables = list_make1(((CreatePolicyStmt *) stmt)->table);
			break;
		case T_AlterPolicyStmt:
			tables = list_make1(((AlterPolicyStmt *) stmt)->table);
			break;
		case T_RenameStmt:
			tables = list_make1(((RenameStmt *) stmt)->relation);
			break;
		case T_AlterObjectSchemaStmt:
			tables = list_make1(((AlterObjectSchemaStmt *) stmt)->relation);
			break;
		case T_CreateStatsStmt:
			foreach_ptr(Node, from, ((CreateStatsStmt *) stmt)->relations)
				if (IsA(from, RangeVar))
					tables = lappend(tables, from);
			break;
		case T_ClusterStmt:
			tables = list_make1(((ClusterStmt *) stmt)->relation);
			break;
		case T_ReindexStmt:
			tables = list_make1(((ReindexStmt *) stmt)->relation);
			break;
		case T_VacuumStmt:
			foreach_node(VacuumRelation, vrel, ((VacuumStmt *) stmt)->rels)
				tables = lappend(tables, vrel->relation);
			break;
		case T_TruncateStmt:
			tables = list_copy(((TruncateStmt *) stmt)->relations);
			break;
		case T_CopyStmt:
			tables = list_make1(((CopyStmt *) stmt)->relation);
			break;
		case T_CommentStmt:
			tables = commented_tables((CommentStmt *) stmt);
			break;
		case T_DropStmt:
			tables = dropped_tables((DropStmt *) stmt);
			break;
		default:
			break;
	}
	return tables;
}

static List *
commented_tables(CommentStmt *stmt)
{
	switch (stmt->objtype)
	{
		case OBJECT_TABLE:
		case OBJECT_VIEW:
		case OBJECT_INDEX:
			return table_of_names(castNode(List, stmt->object));
		case OBJECT_COLUMN:
		case OBJECT_TABCONSTRAINT:
		case OBJECT_TRIGGER:
		case OBJECT_POLICY:
		case OBJECT_RULE:
			return table_of_member(castNode(List, stmt->object));
		default:
			return NIL;
	}
}

static List *
dropped_tables(DropStmt *stmt)
{
	List	   *tables = NIL;

	switch (stmt->removeType)
	{
		case OBJECT_TABLE:
		case OBJECT_VIEW:
		case OBJECT_INDEX:
			foreach_node(List, names, stmt->objects)
				tables = list_concat(tables, table_of_names(names));
			break;
		case OBJECT_TRIGGER:
		case OBJECT_POLICY:
		case OBJECT_RULE:
			foreach_node(List, names, stmt->objects)
				tables = list_concat(tables, table_of_member(names));
			break;
		default:
			break;
	}
	return tables;
}

static List *
referenced_tables(List *elements)
{
	List	   *tables = NIL;

	foreach_ptr(Node, element, elements)
	{
		if (IsA(element, Constraint) && ((Constraint *) element)->contype == CONSTR_FOREIGN)
			tables = lappend(tables, ((Constraint *) element)->pktable);
		else if (IsA(element, ColumnDef))
			tables = list_concat(tables, referenced_tables(((ColumnDef *) element)->constraints));
		else if (IsA(element, TableLikeClause))
			tables = lappend(tables, ((TableLikeClause *) element)->relation);
	}
	return tables;
}

static List *
table_of_member(List *names)
{
	return table_of_names(list_copy_head(names, list_length(names) - 1));
}

static List *
table_of_names(List *names)
{
	if (list_length(names) < 1 || list_length(names) > 3)
		return NIL;
	return list_make1(makeRangeVarFromNameList(names));
}

static void
wait_for_table(RangeVar *relation)
{
	Oid			relid;

	if (relation == NULL)
		return;
	if (relation->catalogname != NULL && strcmp(relation->catalogname, get_database_name(MyDatabaseId)) != 0)
		return;
	relid = RangeVarGetRelid(relation, NoLock, true);
	if (!OidIsValid(relid) || !has_any_right(relid))
		return;
	relid = RangeVarGetRelidExtended(relation, AccessShareLock, RVR_MISSING_OK, NULL, NULL);
	if (OidIsValid(relid))
		UnlockRelationOid(relid, AccessShareLock);
}

static bool
has_any_right(Oid relid)
{
	HeapTuple	tuple;
	bool		is_missing = false;
	bool		is_owner;

	if (pg_class_aclcheck_ext(relid, GetUserId(), ACL_ALL_RIGHTS_RELATION, &is_missing) == ACLCHECK_OK)
		return true;
	tuple = SearchSysCache1(RELOID, ObjectIdGetDatum(relid));
	if (!HeapTupleIsValid(tuple))
		return false;
	is_owner = has_privs_of_role(GetUserId(), ((Form_pg_class) GETSTRUCT(tuple))->relowner);
	ReleaseSysCache(tuple);
	return is_owner;
}

static void
next_process_utility(PlannedStmt *pstmt, Node *stmt, const char *queryString, bool readOnlyTree,
					 ProcessUtilityContext context, ParamListInfo params,
					 QueryEnvironment *queryEnv, DestReceiver *dest, QueryCompletion *qc)
{
	if (stmt != pstmt->utilityStmt)
	{
		PlannedStmt *rewritten = palloc(sizeof(PlannedStmt));

		memcpy(rewritten, pstmt, sizeof(PlannedStmt));
		rewritten->utilityStmt = stmt;
		pstmt = rewritten;
	}
	if (prev_process_utility_hook)
		prev_process_utility_hook(pstmt, queryString, readOnlyTree, context, params, queryEnv, dest, qc);
	else
		standard_ProcessUtility(pstmt, queryString, readOnlyTree, context, params, queryEnv, dest, qc);
}

static void
run_actions(PlannedStmt *pstmt, List *actions, const char *queryString, bool readOnlyTree,
			ProcessUtilityContext context, ParamListInfo params, QueryEnvironment *queryEnv,
			DestReceiver *dest, QueryCompletion *qc)
{
	foreach_node(AlterTableStmt, action, actions)
	{
		PlannedStmt *single = palloc(sizeof(PlannedStmt));

		memcpy(single, pstmt, sizeof(PlannedStmt));
		single->utilityStmt = (Node *) action;
		rowbranch_process_utility(single, queryString, readOnlyTree, context, params, queryEnv, dest, NULL);
		CommandCounterIncrement();
	}
	if (qc)
		SetQueryCompletion(qc, CMDTAG_ALTER_TABLE, 0);
}

static void
run_on_storage(PlannedStmt *pstmt, Node *stmt, bool as_storage_owner, const char *queryString, bool readOnlyTree,
			   ProcessUtilityContext context, ParamListInfo params, QueryEnvironment *queryEnv,
			   DestReceiver *dest, QueryCompletion *qc)
{
	Oid			save_userid;
	int			save_sec_context;

	if (!as_storage_owner)
	{
		next_process_utility(pstmt, stmt, queryString, readOnlyTree, context, params, queryEnv, dest, qc);
		return;
	}
	GetUserIdAndSecContext(&save_userid, &save_sec_context);
	SetUserIdAndSecContext(rowbranch_extension_owner(),
						   save_sec_context | SECURITY_LOCAL_USERID_CHANGE | SECURITY_RESTRICTED_OPERATION);
	next_process_utility(pstmt, stmt, queryString, readOnlyTree, context, params, queryEnv, dest, qc);
	SetUserIdAndSecContext(save_userid, save_sec_context);
}

static void
create_statistics(PlannedStmt *pstmt, CreateStatsStmt *rewritten, bool existed, const char *queryString, bool readOnlyTree,
				  ProcessUtilityContext context, ParamListInfo params, QueryEnvironment *queryEnv,
				  DestReceiver *dest, QueryCompletion *qc)
{
	Oid			caller = GetUserId();
	Oid			save_userid;
	int			save_sec_context;

	GetUserIdAndSecContext(&save_userid, &save_sec_context);
	SetUserIdAndSecContext(rowbranch_extension_owner(),
						   save_sec_context | SECURITY_LOCAL_USERID_CHANGE | SECURITY_RESTRICTED_OPERATION);
	next_process_utility(pstmt, (Node *) rewritten, queryString, readOnlyTree, context, params, queryEnv, dest, qc);
	if (!existed)
		rowbranch_statistics_owned(rewritten, caller);
	SetUserIdAndSecContext(save_userid, save_sec_context);
}

static void
create_branched_index(PlannedStmt *pstmt, Oid view, IndexStmt *stmt, bool is_constraint, const char *queryString,
					  bool readOnlyTree, ProcessUtilityContext context, ParamListInfo params,
					  QueryEnvironment *queryEnv, DestReceiver *dest, QueryCompletion *qc)
{
	char	   *name = NULL;
	IndexStmt  *rewritten = rowbranch_index_begin(view, stmt, context == PROCESS_UTILITY_TOPLEVEL, queryString, &name);
	Oid			save_userid;
	int			save_sec_context;

	if (rewritten == NULL || rewritten->concurrent)
	{
		if (rewritten != NULL)
			rowbranch_index_build_concurrently(view, rewritten, queryString);
		if (qc)
			SetQueryCompletion(qc, CMDTAG_CREATE_INDEX, 0);
		return;
	}
	GetUserIdAndSecContext(&save_userid, &save_sec_context);
	SetUserIdAndSecContext(rowbranch_extension_owner(),
						   save_sec_context | SECURITY_LOCAL_USERID_CHANGE | SECURITY_RESTRICTED_OPERATION);
	next_process_utility(pstmt, (Node *) rewritten, queryString, readOnlyTree, context, params, queryEnv, dest, qc);
	SetUserIdAndSecContext(save_userid, save_sec_context);
	rowbranch_index_end(view, rewritten, name, is_constraint, stmt->initdeferred ? 'd' : stmt->deferrable ? 'i' : 'n');
}

static bool
run_plain_keys(PlannedStmt *pstmt, AlterTableStmt *stmt, const char *queryString, bool readOnlyTree,
			   ProcessUtilityContext context, ParamListInfo params, QueryEnvironment *queryEnv,
			   DestReceiver *dest, QueryCompletion *qc)
{
	List	   *keys;
	Oid			relid;
	AlterTableStmt *rest = rowbranch_plain_keys_split(stmt, &keys, &relid);
	List	   *drops = rowbranch_plain_drops_begin(stmt, relid);

	rowbranch_plain_unique_drops(stmt, relid);
	if (keys == NIL && drops == NIL)
		return false;
	if (rest != NULL)
		next_process_utility(pstmt, (Node *) rest, queryString, readOnlyTree, context, params, queryEnv, dest, qc);
	else if (qc)
		SetQueryCompletion(qc, CMDTAG_ALTER_TABLE, 0);
	rowbranch_plain_drops_end(drops);
	if (keys != NIL)
		rowbranch_plain_keys_run(relid, keys);
	rowbranch_check_retyped_keys(stmt);
	return true;
}

static Node *
copy_of_branch(CopyStmt *stmt)
{
	CopyStmt   *rewritten;
	Oid			view;
	Oid			data;

	if (stmt->relation == NULL)
		return (Node *) stmt;
	view = RangeVarGetRelid(stmt->relation, NoLock, true);
	if (!OidIsValid(view))
		return (Node *) stmt;
	data = rowbranch_data_of(view);
	if (!OidIsValid(data))
		return (Node *) stmt;
	if (stmt->is_from && check_enable_rls(data, InvalidOid, false) == RLS_ENABLED)
		ereport(ERROR,
				(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
				 errmsg("COPY FROM not supported with row-level security"),
				 errhint("Use INSERT statements instead.")));
	if (stmt->is_from)
		return (Node *) stmt;
	rewritten = copyObject(stmt);
	rewritten->query = (Node *) select_of_branch(view, data, stmt->attlist);
	rewritten->relation = NULL;
	rewritten->attlist = NIL;
	return (Node *) rewritten;
}

static SelectStmt *
select_of_branch(Oid view, Oid data, List *attlist)
{
	Relation	rel = relation_open(view, AccessShareLock);
	TupleDesc	desc = RelationGetDescr(rel);
	SelectStmt *select = makeNode(SelectStmt);

	foreach_int(attnum, CopyGetAttnums(desc, rel, attlist))
	{
		char	   *name = pstrdup(NameStr(TupleDescAttr(desc, attnum - 1)->attname));
		AttrNumber	stored = get_attnum(data, name);
		ColumnRef  *column = makeNode(ColumnRef);
		ResTarget  *target = makeNode(ResTarget);

		if (stored != InvalidAttrNumber && get_attgenerated(data, stored) != '\0')
		{
			if (attlist == NIL)
				continue;
			ereport(ERROR,
					(errcode(ERRCODE_INVALID_COLUMN_REFERENCE),
					 errmsg("column \"%s\" is a generated column", name),
					 errdetail("Generated columns cannot be used in COPY.")));
		}
		column->fields = list_make1(makeString(name));
		column->location = -1;
		target->val = (Node *) column;
		target->location = -1;
		select->targetList = lappend(select->targetList, target);
	}
	select->fromClause = list_make1(makeRangeVar(get_namespace_name(RelationGetNamespace(rel)),
												 pstrdup(RelationGetRelationName(rel)), -1));
	relation_close(rel, NoLock);
	return select;
}

static bool
truncate_branches(PlannedStmt *pstmt, TruncateStmt *stmt, const char *queryString, bool readOnlyTree,
				  ProcessUtilityContext context, ParamListInfo params, QueryEnvironment *queryEnv,
				  DestReceiver *dest, QueryCompletion *qc)
{
	TruncateTargets targets = {0};
	EState	   *estate;

	if (!has_branched(stmt->relations))
		return false;
	PreventCommandIfReadOnly("TRUNCATE TABLE");
	targets.restart_seqs = stmt->restart_seqs;
	foreach_node(RangeVar, relation, stmt->relations)
	{
		Oid			relid = RangeVarGetRelid(relation, NoLock, false);

		add_truncated(&targets, relation, relid, rowbranch_data_of(relid));
	}
	if (targets.views == NIL)
		return false;
	if (stmt->behavior == DROP_CASCADE)
		add_referencing(&targets);
	else
		check_referencing(&targets);
	estate = rowbranch_truncate_begin(targets.views);
	if (targets.tables != NIL)
	{
		TruncateStmt *rest = copyObject(stmt);

		rest->relations = targets.tables;
		next_process_utility(pstmt, (Node *) rest, queryString, readOnlyTree, context, params, queryEnv, dest, NULL);
	}
	empty_branch_tables(targets.datas);
	rowbranch_truncate_end(estate);
	if (qc)
		SetQueryCompletion(qc, CMDTAG_TRUNCATE_TABLE, 0);
	return true;
}

static bool
has_branched(List *relations)
{
	foreach_node(RangeVar, relation, relations)
	{
		Oid			relid = RangeVarGetRelid(relation, NoLock, true);

		if (OidIsValid(relid) && OidIsValid(rowbranch_data_of(relid)))
			return true;
	}
	return false;
}

static void
add_truncated(TruncateTargets *targets, RangeVar *relation, Oid relid, Oid data)
{
	Oid			stored = OidIsValid(data) ? data : relid;

	if (list_member_oid(targets->known, stored))
		return;
	targets->known = lappend_oid(targets->known, stored);
	if (!OidIsValid(data))
	{
		targets->tables = lappend(targets->tables, relation);
		return;
	}
	check_truncate(relid, data, targets->restart_seqs);
	targets->views = lappend_oid(targets->views, relid);
	targets->datas = lappend_oid(targets->datas, data);
}

static void
check_truncate(Oid view, Oid data, bool restart_seqs)
{
	AclResult	aclresult = pg_class_aclcheck(view, GetUserId(), ACL_TRUNCATE);

	if (aclresult != ACLCHECK_OK)
		aclcheck_error(aclresult, OBJECT_TABLE, get_rel_name(view));
	rowbranch_check_unused(view, data, RowExclusiveLock, "TRUNCATE");
	if (restart_seqs && (getOwnedSequences(data) != NIL || getOwnedSequences(view) != NIL))
		ereport(ERROR,
				(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
				 errmsg("cannot restart the sequences of \"%s\"", get_rel_name(view)),
				 errdetail("Every branch of a branched table draws from the same sequences.")));
}

static void
add_referencing(TruncateTargets *targets)
{
	List	   *found;

	while ((found = referencing_tables(targets->datas, targets->known)) != NIL)
	{
		foreach_oid(stored, found)
		{
			Oid			relid = user_table(stored);

			ereport(NOTICE,
					(errmsg("truncate cascades to table \"%s\"", get_rel_name(relid))));
			add_truncated(targets, makeRangeVar(get_namespace_name(get_rel_namespace(relid)), get_rel_name(relid), -1),
						  relid, rowbranch_data_of(relid));
		}
	}
}

static void
check_referencing(TruncateTargets *targets)
{
	if (referencing_tables(targets->datas, targets->known) == NIL)
		return;
	foreach_oid(data, targets->datas)
	{
		List	   *found = referencing_tables(list_make1_oid(data), targets->known);
		char	   *name;

		if (found == NIL)
			continue;
		name = get_rel_name(user_table(linitial_oid(found)));
		ereport(ERROR,
				(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
				 errmsg("cannot truncate a table referenced in a foreign key constraint"),
				 errdetail("Table \"%s\" references \"%s\".", name, get_rel_name(user_table(data))),
				 errhint("Truncate table \"%s\" at the same time, or use TRUNCATE ... CASCADE.", name)));
	}
}

static List *
referencing_tables(List *parents, List *known)
{
	return bookkeeping_oids("SELECT coalesce(array_agg(DISTINCT k.child::oid ORDER BY k.child::oid), '{}') FROM rowbranch.foreign_keys k "
							"WHERE k.parent::oid = ANY ($1) AND k.child::oid <> ALL ($2) "
							"AND (EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.data_rel = k.child) "
							"OR EXISTS (SELECT 1 FROM pg_trigger t WHERE t.tgrelid = k.child "
							"AND t.tgfoid = 'rowbranch.check_plain_child()'::regprocedure))", parents, known);
}

static Oid
user_table(Oid relid)
{
	Oid			argtypes[1] = {OIDOID};
	Datum		args[1];

	args[0] = ObjectIdGetDatum(relid);
	return DatumGetObjectId(rowbranch_bookkeeping("SELECT coalesce((SELECT e.user_rel::oid FROM rowbranch.enabled e "
												  "WHERE e.data_rel::oid = $1), $1)", 1, argtypes, args));
}

static void
empty_branch_tables(List *datas)
{
	List	   *outer_truncated = truncated_tables;
	List	   *outer_unemptied = unemptied_tables;
	List	   *keys = bookkeeping_oids("SELECT coalesce(array_agg(ARRAY[k.child::oid, k.parent::oid]), '{}') FROM rowbranch.foreign_keys k "
									"WHERE k.child::oid = ANY ($1) AND k.parent::oid = ANY ($2) AND k.child <> k.parent", datas, datas);
	List	   *order = emptying_order(datas, keys);
	List	   *emptied = NIL;

	truncated_tables = datas;
	unemptied_tables = list_copy(order);
	PG_TRY();
	{
		foreach_oid(data, order)
		{
			unemptied_tables = list_delete_oid(unemptied_tables, data);
			delete_branch_rows(user_table(data));
			if (references_any(keys, data, emptied))
				delete_branch_rows(user_table(data));
			emptied = lappend_oid(emptied, data);
		}
	}
	PG_FINALLY();
	{
		truncated_tables = outer_truncated;
		unemptied_tables = outer_unemptied;
	}
	PG_END_TRY();
}

static List *
emptying_order(List *datas, List *keys)
{
	List	   *left = list_copy(datas);
	List	   *order = NIL;

	while (left != NIL)
	{
		Oid			next = linitial_oid(left);

		foreach_oid(data, left)
		{
			if (!is_referenced_by_any(keys, data, left))
			{
				next = data;
				break;
			}
		}
		order = lappend_oid(order, next);
		left = list_delete_oid(left, next);
	}
	return order;
}

static bool
is_referenced_by_any(List *keys, Oid data, List *tables)
{
	for (int i = 0; i < list_length(keys); i += 2)
	{
		if (list_nth_oid(keys, i + 1) == data && list_member_oid(tables, list_nth_oid(keys, i)))
			return true;
	}
	return false;
}

static bool
references_any(List *keys, Oid data, List *tables)
{
	for (int i = 0; i < list_length(keys); i += 2)
	{
		if (list_nth_oid(keys, i) == data && list_member_oid(tables, list_nth_oid(keys, i + 1)))
			return true;
	}
	return false;
}

static List *
bookkeeping_oids(const char *sql, List *first, List *second)
{
	Oid			argtypes[2] = {OIDARRAYOID, OIDARRAYOID};
	List	   *sets[2] = {first, second};
	Datum		args[2];
	Datum	   *elems;
	int			count;
	List	   *oids = NIL;

	for (int i = 0; i < 2; i++)
	{
		Datum	   *members = palloc(sizeof(Datum) * Max(list_length(sets[i]), 1));
		int			filled = 0;

		foreach_oid(member, sets[i])
			members[filled++] = ObjectIdGetDatum(member);
		args[i] = PointerGetDatum(construct_array_builtin(members, filled, OIDOID));
	}
	deconstruct_array_builtin(DatumGetArrayTypeP(rowbranch_bookkeeping(sql, 2, argtypes, args)), OIDOID, &elems, NULL, &count);
	for (int i = 0; i < count; i++)
		oids = lappend_oid(oids, DatumGetObjectId(elems[i]));
	return oids;
}

static void
delete_branch_rows(Oid view)
{
	Relation	rel = relation_open(view, RowExclusiveLock);
	char	   *sql = psprintf("DELETE FROM %s",
							   quote_qualified_identifier(get_namespace_name(RelationGetNamespace(rel)),
														  RelationGetRelationName(rel)));
	Oid			owner = rel->rd_rel->relowner;
	Oid			save_userid;
	int			save_sec_context;
	int			save_nestlevel;
	int			written;

	relation_close(rel, NoLock);
	GetUserIdAndSecContext(&save_userid, &save_sec_context);
	SetUserIdAndSecContext(owner, save_sec_context | SECURITY_RESTRICTED_OPERATION);
	save_nestlevel = NewGUCNestLevel();
	RestrictSearchPath();
	if (SPI_connect() != SPI_OK_CONNECT)
		elog(ERROR, "SPI_connect failed");
	rowbranch_truncating = view;
	PG_TRY();
	{
		written = SPI_execute(sql, false, 0);
	}
	PG_FINALLY();
	{
		rowbranch_truncating = InvalidOid;
	}
	PG_END_TRY();
	if (written != SPI_OK_DELETE && written != SPI_OK_INSERT)
		elog(ERROR, "could not delete the rows of \"%s\" on the session's branch", get_rel_name(view));
	SPI_finish();
	AtEOXact_GUC(false, save_nestlevel);
	SetUserIdAndSecContext(save_userid, save_sec_context);
}

static Node *
vacuum_storage(VacuumStmt *stmt)
{
	List	   *rels = NIL;
	bool		changed = false;
	VacuumStmt *rewritten;

	foreach_node(VacuumRelation, vrel, stmt->rels)
	{
		Oid			view = vrel->relation != NULL ? RangeVarGetRelid(vrel->relation, NoLock, true) : InvalidOid;
		Oid			data = OidIsValid(view) ? rowbranch_data_of(view) : InvalidOid;

		if (!OidIsValid(data) || !may_maintain(view))
		{
			rels = lappend(rels, vrel);
			continue;
		}
		if (is_analyzing(stmt))
			check_analyze_columns(view, vrel->va_cols);
		rels = lappend(rels, storage_relation(data, vrel->va_cols));
		rels = lappend(rels, storage_relation(base_of(data), vrel->va_cols));
		changed = true;
	}
	if (!changed)
		return (Node *) stmt;
	rewritten = copyObject(stmt);
	rewritten->rels = rels;
	return (Node *) rewritten;
}

static bool
may_maintain(Oid view)
{
	return object_ownercheck(DatabaseRelationId, MyDatabaseId, GetUserId()) ||
		pg_class_aclcheck(view, GetUserId(), ACL_MAINTAIN) == ACLCHECK_OK;
}

static bool
is_analyzing(VacuumStmt *stmt)
{
	bool		analyze = !stmt->is_vacuumcmd;

	foreach_node(DefElem, option, stmt->options)
	{
		if (stmt->is_vacuumcmd && strcmp(option->defname, "analyze") == 0)
			analyze = defGetBoolean(option);
	}
	return analyze;
}

static void
check_analyze_columns(Oid view, List *columns)
{
	Bitmapset  *seen = NULL;

	foreach_node(String, column, columns)
	{
		AttrNumber	attnum = get_attnum(view, strVal(column));

		if (attnum <= 0)
			ereport(ERROR,
					(errcode(ERRCODE_UNDEFINED_COLUMN),
					 errmsg("column \"%s\" of relation \"%s\" does not exist", strVal(column), get_rel_name(view))));
		if (bms_is_member(attnum, seen))
			ereport(ERROR,
					(errcode(ERRCODE_DUPLICATE_COLUMN),
					 errmsg("column \"%s\" of relation \"%s\" appears more than once", strVal(column), get_rel_name(view))));
		seen = bms_add_member(seen, attnum);
	}
}

static VacuumRelation *
storage_relation(Oid relid, List *columns)
{
	RangeVar   *relation = makeRangeVar(get_namespace_name(get_rel_namespace(relid)), get_rel_name(relid), -1);

	return makeVacuumRelation(relation, relid, columns);
}

static Node *
comment_on_view(CommentStmt *stmt)
{
	Oid			view = RangeVarGetRelid(makeRangeVarFromNameList(castNode(List, stmt->object)), NoLock, true);
	CommentStmt *rewritten;

	if (!OidIsValid(view) || !OidIsValid(rowbranch_data_of(view)))
		return (Node *) stmt;
	if (!object_ownercheck(RelationRelationId, view, GetUserId()))
		aclcheck_error(ACLCHECK_NOT_OWNER, OBJECT_TABLE, get_rel_name(view));
	rewritten = copyObject(stmt);
	rewritten->objtype = OBJECT_VIEW;
	return (Node *) rewritten;
}
