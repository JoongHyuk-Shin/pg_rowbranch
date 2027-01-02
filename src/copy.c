#include "postgres.h"

#include "access/sysattr.h"
#include "access/table.h"
#include "access/xact.h"
#include "catalog/dependency.h"
#include "catalog/heap.h"
#include "catalog/index.h"
#include "catalog/namespace.h"
#include "catalog/pg_authid.h"
#include "catalog/pg_class.h"
#include "catalog/pg_constraint.h"
#include "catalog/pg_subscription_rel.h"
#include "commands/copy.h"
#include "commands/copyfrom_internal.h"
#include "commands/defrem.h"
#include "commands/prepare.h"
#include "commands/trigger.h"
#include "executor/executor.h"
#include "executor/spi.h"
#include "executor/tuptable.h"
#include "miscadmin.h"
#include "nodes/makefuncs.h"
#include "nodes/nodeFuncs.h"
#include "nodes/parsenodes.h"
#include "optimizer/optimizer.h"
#include "optimizer/prep.h"
#include "parser/parse_coerce.h"
#include "parser/parse_collate.h"
#include "parser/parse_expr.h"
#include "parser/parse_node.h"
#include "parser/parse_relation.h"
#include "parser/parsetree.h"
#include "rewrite/prs2lock.h"
#include "rewrite/rewriteDefine.h"
#include "storage/proc.h"
#include "tcop/utility.h"
#include "utils/acl.h"
#include "utils/builtins.h"
#include "utils/guc.h"
#include "utils/lsyscache.h"
#include "utils/plancache.h"
#include "utils/queryenvironment.h"
#include "utils/rel.h"
#include "utils/rls.h"
#include "utils/snapmgr.h"
#include "utils/syscache.h"
#include "utils/tuplestore.h"

#include "rowbranch.h"

#define COPIED_ROWS_NAME "rb_copied"

typedef struct LockSearch
{
	bool		locks_rows;
	bool		reaches_enabled_table;
} LockSearch;

typedef struct BranchLeft
{
	char	   *name;
	int			settings_level;
	LocalTransactionId transaction;
	SubTransactionId subtransaction;
} BranchLeft;

static ProcessUtility_hook_type previous_process_utility_hook = NULL;
RowbranchIndexStatement rowbranch_index_statement = {InvalidTransactionId, false};

static bool truncate_restarts_identity = false;
bool		rowbranch_rows_are_truncated = false;
bool		rowbranch_is_repacking_concurrently = false;
static BranchLeft left_ahead_of_the_library = {NULL};

static void route_copy(PlannedStmt *statement, const char *query_string, bool read_only_tree,
					   ProcessUtilityContext context, ParamListInfo params, QueryEnvironment *query_environment,
					   DestReceiver *dest, QueryCompletion *completion);
static BranchLeft leave_the_branch(AlterTableStmt *alter);
static void return_to_the_branch(BranchLeft left);
static bool resets_the_branch(Node *statement);
static Oid	table_named_by_a_concurrent_index_statement(Node *utility);
static RowbranchIndexStatement index_statement_of(Node *utility);
static bool is_concurrent(ReindexStmt *reindex);
static void refuse_while_checks_wait(Node *utility);
static void refuse_to_repack_while_checks_wait(RangeVar *table, const char *statement);
static bool repacks_concurrently(Node *utility);
static void refuse_to_repack_the_storage(Node *utility);
static void refuse_to_drop_while_checks_wait(Oid table_oid, const char *constraint_name);
static bool route_truncate(TruncateStmt *truncate, const char *branch);
static void refuse_to_freeze(CopyStmt *copy);
static Node *query_run_under_the_snapshot_of(Node *utility);
static bool may_lock_rows_of_enabled_table(Node *query);
static bool analyzed_lock_walker(Node *node, LockSearch *search);
static bool raw_lock_walker(Node *node, LockSearch *search);
static bool may_write_enabled_table(Node *query);
static bool may_reach_enabled_table(Oid relation_oid);
static List *enabled_tables_reached(TruncateStmt *truncate, bool *reaches_plain_table, List **cascaded_to);
static void delete_rows_of_the_branch(Oid table_oid, const char *branch);
static void refuse_rules(Relation table, CmdType command, const char *statement);
static Oid	relation_named(RangeVar *name);
static uint64 copy_into_the_branch(CopyStmt *copy, const char *query_string);
static void check_role_may_read_the_source(CopyStmt *copy);
static void check_role_may_insert(ParseState *parse_state, ParseNamespaceItem *table_item, Relation table, List *given_columns);
static List *condition_of(ParseState *parse_state, ParseNamespaceItem *table_item, Relation table, Node *stated_condition);
static Tuplestorestate *read_rows(CopyFromState reader, Relation table, List *condition);
static uint64 insert_rows(Relation table, Tuplestorestate *copied_rows);
static bool holds_an_enabled_partition(Oid table_oid);
static CopyStmt *copy_of_the_branch_read(CopyStmt *copy, Oid table_oid);
#if PG_VERSION_NUM >= 190000
static void keep_own_sequences_from_subscriptions(void);
#endif

void
rowbranch_install_copy_routing(void)
{
	previous_process_utility_hook = ProcessUtility_hook;
	ProcessUtility_hook = route_copy;
}

static void
route_copy(PlannedStmt *statement, const char *query_string, bool read_only_tree,
		   ProcessUtilityContext context, ParamListInfo params, QueryEnvironment *query_environment,
		   DestReceiver *dest, QueryCompletion *completion)
{
	CopyStmt   *copy = (CopyStmt *) statement->utilityStmt;
	const char *branch = rowbranch_branch_of_the_session();
	Oid			table_of_a_concurrent_index_statement = table_named_by_a_concurrent_index_statement(statement->utilityStmt);

	bool		is_reset_of_the_branch = resets_the_branch(statement->utilityStmt);
	bool		alters_a_table = IsA(statement->utilityStmt, AlterTableStmt);
#if PG_VERSION_NUM >= 190000
	bool		changes_a_subscription = IsA(statement->utilityStmt, CreateSubscriptionStmt) || IsA(statement->utilityStmt, AlterSubscriptionStmt);
#endif
	BranchLeft	left = {NULL};
	RowbranchPartitionGainingKeys partition = {InvalidOid};
	bool		restarts_identity_in_the_caller = truncate_restarts_identity;
	bool		repacks_in_the_caller = rowbranch_is_repacking_concurrently;
	RowbranchRewrite rewrite_in_the_caller = rowbranch_rewrite;
	RowbranchIndexStatement index_statement_in_the_caller = rowbranch_index_statement;
	bool		followed_in_the_caller = rowbranch_follows_what_is_there_now;
	Oid			taken_off_in_the_caller = rowbranch_partition_taken_off;
	RowbranchRecordings recordings = {.lasting = CurrentMemoryContext,.outer = rowbranch_recordings};
	RowbranchStandIn stand_in = {0};
	int			settings_level;
	RowbranchStandIn *standing_in_in_the_caller = rowbranch_standing_in;
	Node	   *query_of_the_snapshot = branch != NULL && !IsolationUsesXactSnapshot() ? query_run_under_the_snapshot_of(statement->utilityStmt) : NULL;
	bool		may_write = query_of_the_snapshot != NULL && !IsA(query_of_the_snapshot, ExecuteStmt) && may_write_enabled_table(query_of_the_snapshot);
	bool		takes_its_snapshot_behind_the_lock = may_write || (query_of_the_snapshot != NULL && may_lock_rows_of_enabled_table(query_of_the_snapshot));

	rowbranch_close_every_recording();
	if (rowbranch_rewrite.drawing != NULL && context != PROCESS_UTILITY_SUBCOMMAND && GetCommandLogLevel(statement->utilityStmt) == LOGSTMT_DDL)
		rowbranch_follow_what_is_drawn();
	rowbranch_refuse_a_concurrent_detach_in_a_transaction(statement->utilityStmt, context == PROCESS_UTILITY_TOPLEVEL);
	refuse_while_checks_wait(statement->utilityStmt);
	if (repacks_concurrently(statement->utilityStmt))
		refuse_to_repack_the_storage(statement->utilityStmt);
	if (IsA(statement->utilityStmt, TruncateStmt) && route_truncate((TruncateStmt *) statement->utilityStmt, branch))
	{
		if (completion)
			SetQueryCompletion(completion, CMDTAG_TRUNCATE_TABLE, 0);
		return;
	}
	if (IsA(copy, CopyStmt) && copy->relation != NULL)
	{
		Oid			table_oid = RangeVarGetRelid(copy->relation, NoLock, true);

		if (OidIsValid(table_oid) && rowbranch_is_enabled_table(table_oid) && copy->is_from)
		{
			refuse_to_freeze(copy);
			rowbranch_refuse_write_of_a_branch_given(branch);
		}
		if (rowbranch_is_on_main_for_a_statement() && copy->is_from && OidIsValid(table_oid) && rowbranch_is_enabled_table(table_oid))
			rowbranch_refuse_a_write_on_main_for_a_statement(table_oid);
		if (branch != NULL && OidIsValid(table_oid) && (rowbranch_is_enabled_table(table_oid) || (!copy->is_from && holds_an_enabled_partition(table_oid))))
		{
			if (copy->is_from)
			{
				uint64		rows_copied = copy_into_the_branch(copy, query_string);

				if (completion)
					SetQueryCompletion(completion, CMDTAG_COPY, rows_copied);
				return;
			}
			statement = copyObject(statement);
			statement->utilityStmt = (Node *) copy_of_the_branch_read(copy, table_oid);
		}
	}
	if (IsA(statement->utilityStmt, TruncateStmt))
		truncate_restarts_identity = ((TruncateStmt *) statement->utilityStmt)->restart_seqs;
	if (takes_its_snapshot_behind_the_lock)
	{
		if (may_write)
			rowbranch_hold_back_writers_of_the_branch();
		else
			rowbranch_wait_for_whoever_holds_back_writers();
		PushActiveSnapshot(GetTransactionSnapshot());
	}
	if (alters_a_table && branch != NULL)
		left = leave_the_branch((AlterTableStmt *) statement->utilityStmt);
	rowbranch_follows_what_is_there_now = false;
	rowbranch_partition_taken_off = InvalidOid;
	rowbranch_recordings = &recordings;
	rowbranch_is_repacking_concurrently = repacks_concurrently(statement->utilityStmt);
	rowbranch_index_statement = index_statement_of(statement->utilityStmt);
	settings_level = rowbranch_keep_event_triggers_from_the_storage(statement->utilityStmt);
	if (context != PROCESS_UTILITY_SUBCOMMAND)
		rowbranch_begin_standing_in(&stand_in, statement->utilityStmt);
	PG_TRY();
	{
		if (alters_a_table && !XactReadOnly)
		{
			statement = copyObject(statement);
			partition = rowbranch_ask_ahead_of_a_change_of_partitions((AlterTableStmt *) statement->utilityStmt);
			rowbranch_rewrite_what_is_beside(statement, query_string);
		}
		rowbranch_run_utility(&(RowbranchUtilityCall) {.statement = statement,.query_string = query_string,.read_only_tree = read_only_tree,
							  .context = context,.params = params,.query_environment = query_environment,.dest = dest,.completion = completion,
							  .run = previous_process_utility_hook ? previous_process_utility_hook : standard_ProcessUtility});
		if (rowbranch_standing_in == &stand_in)
			rowbranch_do_what_event_triggers_do(statement->utilityStmt);
		if (alters_a_table)
		{
			rowbranch_refuse_to_lose_a_copy();
			rowbranch_ask_behind_a_change_of_partitions(partition);
			rowbranch_follow_what_is_drawn();
			rowbranch_note_the_rows_rewritten();
			rowbranch_renew_the_decisions();
		}
		rowbranch_close_recordings(&recordings);
	}
	PG_FINALLY();
	{
		rowbranch_recordings = recordings.outer;
		truncate_restarts_identity = restarts_identity_in_the_caller;
		rowbranch_is_repacking_concurrently = repacks_in_the_caller;
		rowbranch_rewrite = rewrite_in_the_caller;
		rowbranch_index_statement = index_statement_in_the_caller;
		rowbranch_standing_in = standing_in_in_the_caller;
		rowbranch_follows_what_is_there_now = followed_in_the_caller;
		rowbranch_partition_taken_off = taken_off_in_the_caller;
	}
	PG_END_TRY();
	if (settings_level > 0)
		AtEOXact_GUC(true, settings_level);
#if PG_VERSION_NUM >= 190000
	if (changes_a_subscription)
		keep_own_sequences_from_subscriptions();
#endif
	if (left.name != NULL)
		return_to_the_branch(left);
	if (is_reset_of_the_branch)
		rowbranch_tie_the_branch_to_the_extension_there_is();
	if (takes_its_snapshot_behind_the_lock)
		PopActiveSnapshot();
	if (OidIsValid(table_of_a_concurrent_index_statement) &&
		rowbranch_is_enabled_table(table_of_a_concurrent_index_statement))
		rowbranch_bring_in_copies_behind_a_concurrent_statement(table_of_a_concurrent_index_statement);
}

#if PG_VERSION_NUM >= 190000
static void
keep_own_sequences_from_subscriptions(void)
{
	const char *const own_sequences[] = {"write_seq", "layer_seq"};
	Oid			schema = get_namespace_oid("rowbranch", true);

	for (int nth = 0; OidIsValid(schema) && nth < lengthof(own_sequences); nth++)
	{
		Oid			sequence = get_relname_relid(own_sequences[nth], schema);

		if (OidIsValid(sequence))
			RemoveSubscriptionRel(InvalidOid, sequence);
	}
}
#endif

void
rowbranch_leave_the_branch_ahead_of_the_library(AlterTableStmt *alter)
{
	MemoryContext caller_context = MemoryContextSwitchTo(TopTransactionContext);

	if (rowbranch_branch_of_the_session() != NULL)
		left_ahead_of_the_library = leave_the_branch(alter);
	MemoryContextSwitchTo(caller_context);
}

void
rowbranch_return_to_the_branch_left_ahead_of_the_library(void)
{
	BranchLeft	left = left_ahead_of_the_library;

	if (rowbranch_recordings != NULL)
		return;
	left_ahead_of_the_library = (BranchLeft) {NULL};
	return_to_the_branch(left);
}

static BranchLeft
leave_the_branch(AlterTableStmt *alter)
{
	BranchLeft	left = {.name = pstrdup(rowbranch_branch_of_the_session()),.transaction = MyProc->vxid.lxid,.subtransaction = GetCurrentSubTransactionId(),.settings_level = NewGUCNestLevel()};

	rowbranch_go_to_main_for_a_statement(RangeVarGetRelid(alter->relation, NoLock, true), true);
	return left;
}

static void
return_to_the_branch(BranchLeft left)
{
	const char *branch;

	if (MyProc->vxid.lxid != left.transaction || GetCurrentSubTransactionId() != left.subtransaction)
		return;
	AtEOXact_GUC(true, left.settings_level);
	branch = rowbranch_branch_of_the_session();
	if (branch == NULL || strcmp(branch, left.name) != 0)
		ereport(ERROR,
				(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
				 errmsg("rowbranch.branch cannot be set for the session inside an ALTER TABLE from a session on branch \"%s\"", left.name),
				 errhint("Use SET LOCAL, or a SET clause of the function.")));
}

static bool
resets_the_branch(Node *statement)
{
	VariableSetStmt *setting = (VariableSetStmt *) statement;

	if (IsA(statement, DiscardStmt))
		return ((DiscardStmt *) statement)->target == DISCARD_ALL;
	return IsA(statement, VariableSetStmt) &&
		(setting->kind == VAR_RESET_ALL || ((setting->kind == VAR_RESET || setting->kind == VAR_SET_DEFAULT) && pg_strcasecmp(setting->name, "rowbranch.branch") == 0));
}

bool
rowbranch_truncate_restarts_identity(void)
{
	return truncate_restarts_identity;
}

static void
refuse_to_freeze(CopyStmt *copy)
{
	foreach_node(DefElem, option, copy->options)
	{
		if (strcmp(option->defname, "freeze") == 0 && defGetBoolean(option))
			ereport(ERROR,
					(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
					 errmsg("cannot perform COPY FREEZE into \"%s\" after rowbranch.enable()", copy->relation->relname)));
	}
}

static Node *
query_run_under_the_snapshot_of(Node *utility)
{
	if (IsA(utility, CopyStmt))
		return ((CopyStmt *) utility)->query;
	if (IsA(utility, CreateTableAsStmt))
		return ((CreateTableAsStmt *) utility)->query;
	if (IsA(utility, DeclareCursorStmt))
		return ((DeclareCursorStmt *) utility)->query;
	if (IsA(utility, ExecuteStmt))
		return utility;
	if (IsA(utility, ExplainStmt))
	{
		bool		runs_the_statement = false;

		foreach_node(DefElem, option, ((ExplainStmt *) utility)->options)
		{
			if (strcmp(option->defname, "analyze") == 0)
				runs_the_statement = defGetBoolean(option);
		}
		return runs_the_statement ? ((ExplainStmt *) utility)->query : NULL;
	}
	return NULL;
}

static bool
may_lock_rows_of_enabled_table(Node *query)
{
	LockSearch	search = {false, false};

	if (IsA(query, Query) || IsA(query, ExecuteStmt))
		(void) analyzed_lock_walker(query, &search);
	else
		(void) raw_lock_walker(query, &search);
	return search.locks_rows && search.reaches_enabled_table;
}

static bool
analyzed_lock_walker(Node *node, LockSearch *search)
{
	Query	   *query = (Query *) node;

	if (node == NULL)
		return false;
	if (IsA(node, RangeTblEntry))
	{
		if (((RangeTblEntry *) node)->rtekind == RTE_RELATION)
			search->reaches_enabled_table |= may_reach_enabled_table(((RangeTblEntry *) node)->relid);
		return false;
	}
	if (IsA(node, ExecuteStmt))
	{
		PreparedStatement *prepared = FetchPreparedStatement(((ExecuteStmt *) node)->name, false);

		return prepared != NULL && expression_tree_walker((Node *) prepared->plansource->query_list, analyzed_lock_walker, search);
	}
	if (!IsA(node, Query))
		return expression_tree_walker(node, analyzed_lock_walker, search);
	if (query->commandType == CMD_UTILITY && IsA(query->utilityStmt, CreateTableAsStmt))
		return analyzed_lock_walker(((CreateTableAsStmt *) query->utilityStmt)->query, search);
	if (query->commandType == CMD_UTILITY)
		return IsA(query->utilityStmt, ExecuteStmt) && analyzed_lock_walker(query->utilityStmt, search);
	search->locks_rows |= query->rowMarks != NIL;
	return query_tree_walker(query, analyzed_lock_walker, search, QTW_EXAMINE_RTES_BEFORE);
}

static bool
raw_lock_walker(Node *node, LockSearch *search)
{
	if (node == NULL)
		return false;
	if (IsA(node, RangeVar))
		search->reaches_enabled_table |= may_reach_enabled_table(RangeVarGetRelid((RangeVar *) node, NoLock, true));
	if (IsA(node, SelectStmt))
		search->locks_rows |= ((SelectStmt *) node)->lockingClause != NIL;
	return raw_expression_tree_walker(node, raw_lock_walker, search);
}

static bool
may_write_enabled_table(Node *query)
{
	RangeVar   *written = NULL;
	WithClause *with = NULL;

	if (IsA(query, Query))
	{
		Query	   *analyzed = (Query *) query;

		if (analyzed->commandType == CMD_UTILITY && IsA(analyzed->utilityStmt, CreateTableAsStmt))
			return may_write_enabled_table(((CreateTableAsStmt *) analyzed->utilityStmt)->query);
		if (analyzed->commandType == CMD_UTILITY && IsA(analyzed->utilityStmt, ExecuteStmt))
		{
			PreparedStatement *prepared = FetchPreparedStatement(((ExecuteStmt *) analyzed->utilityStmt)->name, false);

			return prepared != NULL && prepared->plansource->raw_parse_tree != NULL &&
				may_write_enabled_table(prepared->plansource->raw_parse_tree->stmt);
		}
		if (analyzed->commandType == CMD_UTILITY)
			return false;
		if (analyzed->commandType != CMD_SELECT &&
			may_reach_enabled_table(rt_fetch(analyzed->resultRelation, analyzed->rtable)->relid))
			return true;
		foreach_node(CommonTableExpr, with_query, analyzed->cteList)
		{
			if (may_write_enabled_table(with_query->ctequery))
				return true;
		}
		return false;
	}
	if (IsA(query, InsertStmt))
	{
		written = ((InsertStmt *) query)->relation;
		with = ((InsertStmt *) query)->withClause;
	}
	else if (IsA(query, UpdateStmt))
	{
		written = ((UpdateStmt *) query)->relation;
		with = ((UpdateStmt *) query)->withClause;
	}
	else if (IsA(query, DeleteStmt))
	{
		written = ((DeleteStmt *) query)->relation;
		with = ((DeleteStmt *) query)->withClause;
	}
	else if (IsA(query, MergeStmt))
	{
		written = ((MergeStmt *) query)->relation;
		with = ((MergeStmt *) query)->withClause;
	}
	else if (IsA(query, SelectStmt))
		with = ((SelectStmt *) query)->withClause;
	else
		return true;
	if (written != NULL && may_reach_enabled_table(RangeVarGetRelid(written, NoLock, true)))
		return true;
	if (with != NULL)
	{
		foreach_node(CommonTableExpr, with_query, with->ctes)
		{
			if (may_write_enabled_table(with_query->ctequery))
				return true;
		}
	}
	return false;
}

static bool
may_reach_enabled_table(Oid relation_oid)
{
	HeapTuple	class_tuple;
	bool		has_rules;

	if (!OidIsValid(relation_oid))
		return false;
	if (rowbranch_is_enabled_table(relation_oid))
		return true;
	class_tuple = SearchSysCache1(RELOID, ObjectIdGetDatum(relation_oid));
	if (!HeapTupleIsValid(class_tuple))
		return false;
	has_rules = ((Form_pg_class) GETSTRUCT(class_tuple))->relhasrules;
	ReleaseSysCache(class_tuple);
	return has_rules;
}

static void
refuse_while_checks_wait(Node *utility)
{
#if PG_VERSION_NUM >= 190000
	if (IsA(utility, RepackStmt) && ((RepackStmt *) utility)->relation != NULL)
		refuse_to_repack_while_checks_wait(((RepackStmt *) utility)->relation->relation, ((RepackStmt *) utility)->command == REPACK_COMMAND_CLUSTER ? "CLUSTER" : "REPACK");
#else
	if (IsA(utility, ClusterStmt) && ((ClusterStmt *) utility)->relation != NULL)
		refuse_to_repack_while_checks_wait(((ClusterStmt *) utility)->relation, "CLUSTER");
#endif
	if (XactReadOnly || !IsA(utility, AlterTableStmt))
		return;
	foreach_node(AlterTableCmd, command, ((AlterTableStmt *) utility)->cmds)
	{
		if (command->subtype == AT_DropConstraint)
			refuse_to_drop_while_checks_wait(RangeVarGetRelid(((AlterTableStmt *) utility)->relation, NoLock, true), command->name);
	}
}

static void
refuse_to_repack_while_checks_wait(RangeVar *table, const char *statement)
{
	Oid			table_oid = RangeVarGetRelid(table, NoLock, true);

	if (OidIsValid(table_oid) && pg_class_aclcheck(table_oid, GetUserId(), ACL_MAINTAIN) == ACLCHECK_OK)
		rowbranch_refuse_while_checks_wait(table_oid, statement);
}

static bool
repacks_concurrently(Node *utility)
{
	bool		is_concurrent = false;

#if PG_VERSION_NUM >= 190000
	if (!IsA(utility, RepackStmt) || ((RepackStmt *) utility)->relation == NULL)
		return false;
	foreach_node(DefElem, option, ((RepackStmt *) utility)->params)
	{
		if (strcmp(option->defname, "concurrently") == 0)
			is_concurrent = defGetBoolean(option);
	}
#endif
	return is_concurrent;
}

static void
refuse_to_repack_the_storage(Node *utility)
{
#if PG_VERSION_NUM >= 190000
	Oid			table_oid = RangeVarGetRelid(((RepackStmt *) utility)->relation->relation, NoLock, true);
	char	   *schema = OidIsValid(table_oid) ? get_namespace_name(get_rel_namespace(table_oid)) : NULL;

	if (schema != NULL && (strcmp(schema, "rowbranch") == 0 || strcmp(schema, "rowbranch_storage") == 0))
		ereport(ERROR,
				(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
				 errmsg("REPACK (CONCURRENTLY) cannot take \"%s\", which pg_rowbranch keeps", get_rel_name(table_oid)),
				 errhint("Use REPACK without CONCURRENTLY.")));
#endif
}

static void
refuse_to_drop_while_checks_wait(Oid table_oid, const char *constraint_name)
{
	HeapTuple	constraint;

	if (!OidIsValid(table_oid) || !object_ownercheck(RelationRelationId, table_oid, GetUserId()))
		return;
	rowbranch_refuse_while_checks_wait(table_oid, "ALTER TABLE");
	constraint = SearchSysCache1(CONSTROID, ObjectIdGetDatum(get_relation_constraint_oid(table_oid, constraint_name, true)));
	if (!HeapTupleIsValid(constraint))
		return;
	rowbranch_refuse_while_checks_wait(((Form_pg_constraint) GETSTRUCT(constraint))->confrelid, "ALTER TABLE");
	ReleaseSysCache(constraint);
}

static bool
route_truncate(TruncateStmt *truncate, const char *branch)
{
	bool		reaches_plain_table = false;
	List	   *cascaded_to = NIL;
	List	   *enabled;
	ListCell   *cell;

	if (branch == NULL && !rowbranch_is_on_main_for_a_statement())
		return false;
	enabled = enabled_tables_reached(truncate, &reaches_plain_table, &cascaded_to);
	if (enabled == NIL)
		return false;
	if (branch == NULL)
		rowbranch_refuse_a_write_on_main_for_a_statement(linitial_oid(enabled));
	branch = pstrdup(branch);
	PreventCommandIfReadOnly("TRUNCATE TABLE");
	foreach(cell, enabled)
	{
		if (truncate->restart_seqs && getOwnedSequences(lfirst_oid(cell)) != NIL)
			ereport(ERROR,
					(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
					 errmsg("TRUNCATE cannot restart a sequence of \"%s\", which every branch draws from", get_rel_name(lfirst_oid(cell)))));
	}
	if (reaches_plain_table)
		ereport(ERROR,
				(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
				 errmsg("TRUNCATE from a session on branch \"%s\" cannot take a table that has no branches together with one that has", branch)));
	foreach(cell, enabled)
	{
		AclResult	allowed = pg_class_aclcheck(lfirst_oid(cell), GetUserId(), ACL_TRUNCATE);

		if (list_member_oid(cascaded_to, lfirst_oid(cell)))
			ereport(NOTICE,
					(errmsg("truncate cascades to table \"%s\"", get_rel_name(lfirst_oid(cell)))));
		if (allowed != ACLCHECK_OK)
			aclcheck_error(allowed, OBJECT_TABLE, get_rel_name(lfirst_oid(cell)));
		rowbranch_ask_the_bindings_about_a_truncate(lfirst_oid(cell), branch);
		rowbranch_refuse_while_checks_wait(lfirst_oid(cell), "TRUNCATE");
	}
	if (truncate->behavior != DROP_CASCADE)
	{
		List	   *opened = NIL;

		foreach(cell, enabled)
			opened = lappend(opened, table_open(lfirst_oid(cell), RowExclusiveLock));
		heap_truncate_check_FKs(opened, false);
		foreach(cell, opened)
			table_close(lfirst(cell), NoLock);
	}
	rowbranch_hold_back_writers_of_the_branch();
	foreach(cell, enabled)
		rowbranch_call_truncate_triggers(lfirst_oid(cell), false);
	rowbranch_writes_are_copies = true;
	rowbranch_rows_are_truncated = true;
	PG_TRY();
	{
		foreach(cell, enabled)
			delete_rows_of_the_branch(lfirst_oid(cell), branch);
	}
	PG_FINALLY();
	{
		rowbranch_rows_are_truncated = false;
		rowbranch_writes_are_copies = false;
	}
	PG_END_TRY();
	foreach(cell, enabled)
		rowbranch_call_truncate_triggers(lfirst_oid(cell), true);
	return true;
}

static List *
enabled_tables_reached(TruncateStmt *truncate, bool *reaches_plain_table, List **cascaded_to)
{
	List	   *reached = NIL;
	List	   *enabled = NIL;
	int			named_count;
	ListCell   *cell;

	foreach(cell, truncate->relations)
	{
		Oid			named = RangeVarGetRelid(lfirst_node(RangeVar, cell), NoLock, true);

		if (rowbranch_is_enabled_table(named))
			named = RangeVarGetRelid(lfirst_node(RangeVar, cell), RowExclusiveLock, true);
		if (!OidIsValid(named))
			return NIL;
		reached = list_append_unique_oid(reached, named);
	}
	named_count = list_length(reached);
	while (truncate->behavior == DROP_CASCADE)
	{
		List	   *referencing = heap_truncate_find_FKs(reached);

		if (referencing == NIL)
			break;
		reached = list_concat_unique_oid(reached, referencing);
	}
	foreach(cell, reached)
	{
		if (rowbranch_is_enabled_table(lfirst_oid(cell)))
			enabled = lappend_oid(enabled, lfirst_oid(cell));
		else
			*reaches_plain_table = true;
	}
	*cascaded_to = list_copy_tail(reached, named_count);
	return enabled;
}

static void
delete_rows_of_the_branch(Oid table_oid, const char *branch)
{
	char	   *delete_every_row = psprintf("DELETE FROM ONLY %s",
											quote_qualified_identifier(get_namespace_name(get_rel_namespace(table_oid)), get_rel_name(table_oid)));
	Relation	table = table_open(table_oid, RowExclusiveLock);
	Oid			owner = table->rd_rel->relowner;
	Oid			caller;
	int			caller_context;
	int			settings = NewGUCNestLevel();
	SPIPlanPtr	delete_of_every_row;

	refuse_rules(table, CMD_DELETE, "TRUNCATE");
	table_close(table, NoLock);
	GetUserIdAndSecContext(&caller, &caller_context);
	SetUserIdAndSecContext(owner, caller_context | SECURITY_LOCAL_USERID_CHANGE);
	RestrictSearchPath();
	(void) set_config_option("rowbranch.branch", branch, PGC_USERSET, PGC_S_SESSION, GUC_ACTION_SAVE, true, 0, false);
	(void) set_config_option("row_security", "off", PGC_USERSET, PGC_S_SESSION, GUC_ACTION_SAVE, true, 0, false);
	if (SPI_connect() != SPI_OK_CONNECT)
		elog(ERROR, "SPI_connect failed");
	delete_of_every_row = SPI_prepare(delete_every_row, 0, NULL);
	if (SPI_execute_snapshot(delete_of_every_row, NULL, NULL, GetLatestSnapshot(), InvalidSnapshot,
							 false, true, 0) != SPI_OK_DELETE)
		elog(ERROR, "could not delete the rows of the branch");
	if (IsolationUsesXactSnapshot() && SPI_execute_plan(delete_of_every_row, NULL, NULL, false, 0) != SPI_OK_DELETE)
		elog(ERROR, "could not delete the rows of the branch that the transaction reads");
	SPI_finish();
	AtEOXact_GUC(true, settings);
	SetUserIdAndSecContext(caller, caller_context);
}

static void
refuse_rules(Relation table, CmdType command, const char *statement)
{
	char		enabled_elsewhere = SessionReplicationRole == SESSION_REPLICATION_ROLE_REPLICA ? RULE_FIRES_ON_ORIGIN : RULE_FIRES_ON_REPLICA;

	for (int number = 0; table->rd_rules != NULL && number < table->rd_rules->numLocks; number++)
	{
		RewriteRule *rule = table->rd_rules->rules[number];

		if (rule->event == command && rule->enabled != RULE_DISABLED && rule->enabled != enabled_elsewhere)
			ereport(ERROR,
					(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
					 errmsg("%s on a branch cannot pass over a rule of \"%s\"", statement, RelationGetRelationName(table))));
	}
}

static Oid
table_named_by_a_concurrent_index_statement(Node *utility)
{
	if (IsA(utility, IndexStmt) && ((IndexStmt *) utility)->concurrent)
		return relation_named(((IndexStmt *) utility)->relation);
	if (IsA(utility, DropStmt) && ((DropStmt *) utility)->concurrent)
		return IndexGetRelation(relation_named(makeRangeVarFromNameList(linitial_node(List, ((DropStmt *) utility)->objects))), true);
	if (IsA(utility, ReindexStmt) && ((ReindexStmt *) utility)->relation != NULL)
	{
		ReindexStmt *reindex = (ReindexStmt *) utility;
		Oid			named = relation_named(reindex->relation);

		if (is_concurrent(reindex))
			return reindex->kind == REINDEX_OBJECT_INDEX ? IndexGetRelation(named, true) : named;
	}
	return InvalidOid;
}

static RowbranchIndexStatement
index_statement_of(Node *utility)
{
	RowbranchIndexStatement statement = {InvalidTransactionId, false};

	if (IsA(utility, IndexStmt) && ((IndexStmt *) utility)->concurrent)
		statement.since = ReadNextTransactionId();
	else if (IsA(utility, ReindexStmt))
	{
		ReindexStmt *reindex = (ReindexStmt *) utility;

		statement.makes_anew = !is_concurrent(reindex) || (reindex->kind == REINDEX_OBJECT_INDEX && !get_index_isvalid(relation_named(reindex->relation)));
		if (statement.makes_anew)
			statement.since = ReadNextTransactionId();
	}
	return statement;
}

static bool
is_concurrent(ReindexStmt *reindex)
{
	bool		concurrently = false;

	foreach_node(DefElem, option, reindex->params)
	{
		if (strcmp(option->defname, "concurrently") == 0)
			concurrently = defGetBoolean(option);
	}
	return concurrently;
}

static Oid
relation_named(RangeVar *name)
{
	if (name->schemaname != NULL)
		return get_relname_relid(name->relname, get_namespace_oid(name->schemaname, true));
	return RelnameGetRelid(name->relname);
}

static uint64
copy_into_the_branch(CopyStmt *copy, const char *query_string)
{
	ParseState *parse_state = make_parsestate(NULL);
	Relation	table;
	ParseNamespaceItem *table_item;
	List	   *condition;
	CopyFromState reader;
	Tuplestorestate *copied_rows;
	uint64		rows_copied;

	parse_state->p_sourcetext = query_string;
	check_role_may_read_the_source(copy);
	table = table_openrv(copy->relation, RowExclusiveLock);
	refuse_rules(table, CMD_INSERT, "COPY FROM");
	table_item = addRangeTableEntryForRelation(parse_state, table, RowExclusiveLock, NULL, false, false);
	condition = condition_of(parse_state, table_item, table, copy->whereClause);
	check_role_may_insert(parse_state, table_item, table, copy->attlist);
	if (check_enable_rls(RelationGetRelid(table), InvalidOid, false) == RLS_ENABLED)
		ereport(ERROR,
				(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
				 errmsg("COPY FROM not supported with row-level security"),
				 errhint("Use INSERT statements instead.")));
	reader = BeginCopyFrom(parse_state, table, NULL, copy->filename, copy->is_program, NULL, copy->attlist,
						   copy->options);
	copied_rows = read_rows(reader, table, condition);
	EndCopyFrom(reader);
	rows_copied = insert_rows(table, copied_rows);
	tuplestore_end(copied_rows);
	table_close(table, NoLock);
	free_parsestate(parse_state);
	return rows_copied;
}

static void
check_role_may_read_the_source(CopyStmt *copy)
{
	if (copy->filename == NULL)
		return;
	if (copy->is_program && !has_privs_of_role(GetUserId(), ROLE_PG_EXECUTE_SERVER_PROGRAM))
		ereport(ERROR,
				(errcode(ERRCODE_INSUFFICIENT_PRIVILEGE),
				 errmsg("permission denied to COPY to or from an external program"),
				 errdetail("Only roles with privileges of the \"%s\" role may COPY to or from an external program.",
						   "pg_execute_server_program"),
				 errhint("Anyone can COPY to stdout or from stdin. psql's \\copy command also works for anyone.")));
	if (!copy->is_program && !has_privs_of_role(GetUserId(), ROLE_PG_READ_SERVER_FILES))
		ereport(ERROR,
				(errcode(ERRCODE_INSUFFICIENT_PRIVILEGE),
				 errmsg("permission denied to COPY from a file"),
				 errdetail("Only roles with privileges of the \"%s\" role may COPY from a file.",
						   "pg_read_server_files"),
				 errhint("Anyone can COPY to stdout or from stdin. psql's \\copy command also works for anyone.")));
}

static List *
condition_of(ParseState *parse_state, ParseNamespaceItem *table_item, Relation table, Node *stated_condition)
{
	Node	   *condition;
	Bitmapset  *columns_read = NULL;
	int			column = -1;

	if (stated_condition == NULL)
		return NIL;
	addNSItemToQuery(parse_state, table_item, false, true, true);
	condition = transformExpr(parse_state, stated_condition, EXPR_KIND_COPY_WHERE);
	condition = coerce_to_boolean(parse_state, condition, "WHERE");
	assign_expr_collations(parse_state, condition);
	pull_varattnos(condition, 1, &columns_read);
	if (bms_is_member(0 - FirstLowInvalidHeapAttributeNumber, columns_read))
		columns_read = bms_add_range(columns_read, 1 - FirstLowInvalidHeapAttributeNumber,
									 RelationGetNumberOfAttributes(table) - FirstLowInvalidHeapAttributeNumber);
	while ((column = bms_next_member(columns_read, column)) >= 0)
	{
		AttrNumber	attno = column + FirstLowInvalidHeapAttributeNumber;

#if PG_VERSION_NUM >= 190000
		if (attno < 0)
			ereport(ERROR,
					(errcode(ERRCODE_INVALID_COLUMN_REFERENCE),
					 errmsg("system columns are not supported in COPY FROM WHERE conditions"),
					 errdetail("Column \"%s\" is a system column.",
							   get_attname(RelationGetRelid(table), attno, false))));
#endif
		if (attno > 0 && TupleDescAttr(RelationGetDescr(table), attno - 1)->attgenerated)
			ereport(ERROR,
					(errcode(ERRCODE_INVALID_COLUMN_REFERENCE),
					 errmsg("generated columns are not supported in COPY FROM WHERE conditions"),
					 errdetail("Column \"%s\" is a generated column.",
							   get_attname(RelationGetRelid(table), attno, false))));
	}
	condition = eval_const_expressions(NULL, condition);
	condition = (Node *) canonicalize_qual((Expr *) condition, false);
	return make_ands_implicit((Expr *) condition);
}

static void
check_role_may_insert(ParseState *parse_state, ParseNamespaceItem *table_item, Relation table, List *given_columns)
{
	RTEPermissionInfo *permission = table_item->p_perminfo;
	ListCell   *cell;

	rowbranch_note_planned_for_the_branch(table_item->p_rte);
	permission->requiredPerms = ACL_INSERT;
	foreach(cell, CopyGetAttnums(RelationGetDescr(table), table, given_columns))
		permission->insertedCols = bms_add_member(permission->insertedCols,
												  lfirst_int(cell) - FirstLowInvalidHeapAttributeNumber);
	ExecCheckPermissions(parse_state->p_rtable, list_make1(permission), true);
}

static Tuplestorestate *
read_rows(CopyFromState reader, Relation table, List *condition)
{
	EState	   *estate = CreateExecutorState();
	ExprContext *row_context = GetPerTupleExprContext(estate);
	MemoryContext caller_context = CurrentMemoryContext;
	TupleTableSlot *row = MakeSingleTupleTableSlot(RelationGetDescr(table), &TTSOpsVirtual);
	Tuplestorestate *copied_rows = tuplestore_begin_heap(false, false, work_mem);
	ExprState  *keeps_row = condition == NIL ? NULL : ExecInitQual(condition, NULL);
	ErrorContextCallback line_of_input = {.callback = CopyFromErrorCallback,.arg = reader,.previous = error_context_stack};

	error_context_stack = &line_of_input;
	for (;;)
	{
		bool		has_row;

		CHECK_FOR_INTERRUPTS();
		ResetPerTupleExprContext(estate);
		ExecClearTuple(row);
		MemoryContextSwitchTo(GetPerTupleMemoryContext(estate));
		has_row = NextCopyFrom(reader, row_context, row->tts_values, row->tts_isnull);
		MemoryContextSwitchTo(caller_context);
		if (!has_row)
			break;
		if (reader->opts.on_error == COPY_ON_ERROR_IGNORE && reader->escontext->error_occurred)
		{
			reader->escontext->error_occurred = false;
			if (reader->opts.reject_limit > 0 && reader->num_errors > reader->opts.reject_limit)
				ereport(ERROR,
						(errcode(ERRCODE_INVALID_TEXT_REPRESENTATION),
						 errmsg("skipped more than REJECT_LIMIT (%" PRId64 ") rows due to data type incompatibility",
								reader->opts.reject_limit)));
			continue;
		}
		ExecStoreVirtualTuple(row);
		row->tts_tableOid = RelationGetRelid(table);
		row_context->ecxt_scantuple = row;
		if (keeps_row == NULL || ExecQual(keeps_row, row_context))
			tuplestore_puttupleslot(copied_rows, row);
	}
	error_context_stack = line_of_input.previous;
	if (reader->opts.on_error != COPY_ON_ERROR_STOP && reader->num_errors > 0 &&
		reader->opts.log_verbosity >= COPY_LOG_VERBOSITY_DEFAULT)
		ereport(NOTICE,
				reader->opts.on_error == COPY_ON_ERROR_IGNORE ?
				errmsg_plural("%" PRIu64 " row was skipped due to data type incompatibility",
							  "%" PRIu64 " rows were skipped due to data type incompatibility",
							  reader->num_errors, reader->num_errors) :
				errmsg_plural("in %" PRIu64 " row, columns were set to null due to data type incompatibility",
							  "in %" PRIu64 " rows, columns were set to null due to data type incompatibility",
							  reader->num_errors, reader->num_errors));
	ExecDropSingleTupleTableSlot(row);
	FreeExecutorState(estate);
	return copied_rows;
}

static uint64
insert_rows(Relation table, Tuplestorestate *copied_rows)
{
	TupleDesc	columns = RelationGetDescr(table);
	EphemeralNamedRelation named = palloc0(sizeof(EphemeralNamedRelationData));
	StringInfoData column_names;
	StringInfoData insert;
	uint64		rows_inserted;

	initStringInfo(&column_names);
	for (int attno = 1; attno <= columns->natts; attno++)
	{
		Form_pg_attribute column = TupleDescAttr(columns, attno - 1);

		if (column->attisdropped || column->attgenerated)
			continue;
		appendStringInfo(&column_names, "%s%s", column_names.len > 0 ? ", " : "", quote_identifier(NameStr(column->attname)));
	}
	initStringInfo(&insert);
	appendStringInfo(&insert, "INSERT INTO %s (%s) OVERRIDING SYSTEM VALUE SELECT %s FROM " COPIED_ROWS_NAME,
					 quote_qualified_identifier(get_namespace_name(RelationGetNamespace(table)),
												RelationGetRelationName(table)),
					 column_names.data, column_names.data);
	named->md.name = COPIED_ROWS_NAME;
	named->md.reliddesc = RelationGetRelid(table);
	named->md.tupdesc = NULL;
	named->md.enrtype = ENR_NAMED_TUPLESTORE;
	named->md.enrtuples = tuplestore_tuple_count(copied_rows);
	named->reldata = copied_rows;
	SPI_connect();
	if (SPI_register_relation(named) != SPI_OK_REL_REGISTER)
		elog(ERROR, "could not name the copied rows for a statement");
	if (SPI_execute(insert.data, false, 0) != SPI_OK_INSERT)
		elog(ERROR, "could not run \"%s\"", insert.data);
	rows_inserted = SPI_processed;
	SPI_finish();
	return rows_inserted;
}

static bool
holds_an_enabled_partition(Oid table_oid)
{
	return get_rel_relkind(table_oid) == RELKIND_PARTITIONED_TABLE && rowbranch_is_enabled_table(rowbranch_enabled_table_under(table_oid));
}

static CopyStmt *
copy_of_the_branch_read(CopyStmt *copy, Oid table_oid)
{
	Relation	table = table_open(table_oid, AccessShareLock);
	TupleDesc	columns = RelationGetDescr(table);
	CopyStmt   *copy_of_read = copyObject(copy);
	SelectStmt *read = makeNode(SelectStmt);
	RangeVar   *read_from = makeRangeVar(get_namespace_name(RelationGetNamespace(table)),
										 pstrdup(RelationGetRelationName(table)), -1);
	ListCell   *cell;

	foreach(cell, CopyGetAttnums(columns, table, copy->attlist))
	{
		ColumnRef  *column = makeNode(ColumnRef);
		ResTarget  *target = makeNode(ResTarget);

		column->fields = list_make1(makeString(pstrdup(NameStr(TupleDescAttr(columns, lfirst_int(cell) - 1)->attname))));
		column->location = -1;
		target->val = (Node *) column;
		target->location = -1;
		read->targetList = lappend(read->targetList, target);
	}
	read_from->inh = table->rd_rel->relkind == RELKIND_PARTITIONED_TABLE;
	read->fromClause = list_make1(read_from);
	table_close(table, NoLock);
	copy_of_read->relation = NULL;
	copy_of_read->attlist = NIL;
	copy_of_read->query = (Node *) read;
	return copy_of_read;
}
