#include "postgres.h"

#include "access/genam.h"
#include "access/relation.h"
#include "access/sysattr.h"
#include "access/table.h"
#include "access/xact.h"
#include "catalog/indexing.h"
#include "catalog/namespace.h"
#include "catalog/pg_class.h"
#include "catalog/pg_index.h"
#include "catalog/pg_namespace.h"
#include "catalog/pg_proc.h"
#include "catalog/pg_trigger.h"
#include "catalog/pg_type.h"
#include "executor/spi.h"
#include "miscadmin.h"
#include "nodes/makefuncs.h"
#include "nodes/nodeFuncs.h"
#include "optimizer/optimizer.h"
#include "optimizer/planner.h"
#include "parser/analyze.h"
#include "parser/parse_coerce.h"
#include "parser/parse_expr.h"
#include "parser/parse_func.h"
#include "parser/parse_relation.h"
#include "parser/parse_target.h"
#include "parser/parse_type.h"
#include "parser/parser.h"
#include "parser/parsetree.h"
#include "rewrite/rewriteHandler.h"
#include "rewrite/rewriteManip.h"
#include "utils/acl.h"
#include "utils/array.h"
#include "utils/builtins.h"
#include "utils/guc.h"
#include "utils/lsyscache.h"
#include "utils/rel.h"
#include "utils/snapmgr.h"
#include "utils/syscache.h"
#include "utils/typcache.h"
#include "utils/varlena.h"

#include "current_branch.h"
#include "generated.h"
#include "identity.h"
#include "indexes.h"
#include "locks.h"
#include "upsert.h"
#include "policies.h"
#include "dead_nulls.h"
#include "same.h"
#include "writes.h"

#define TARGET_CTE "rowbranch_write_target"
#define DEFAULT_MARK "rowbranch_default"
#define OLD_MARK "rowbranch_old"
#define DELETED_MARK "rowbranch_deleted"
#define NULL_MARK "rowbranch_null"
#define INHERITED_ALIAS "rowbranch_inherited"
#define PAIRED_MARK "rowbranch_paired"
#define JOINED_MARK "rowbranch_joined"
#define BEFORE_ALIAS "rowbranch_before"
#define MULTI_ALIAS "rowbranch_multi"
#define ASSIGNED_MARK "rowbranch_assigned"
#define MOVED_CTE "rowbranch_moved"
#define MOVED_OLD "rowbranch_moved_old"
#define MOVED_NEW "rowbranch_moved_new"
#define MOVED_FROM "rowbranch_moved_from"
#define INTERNAL_PREFIX "rowbranch_"

typedef struct WriteTarget
{
	Relation	view;
	Relation	data;
	List	   *columns;
	List	   *keys;
	List	   *unique_columns;
	List	   *exclusion_columns;
	List	   *generated;
	List	   *key_columns;
	List	   *key_sources;
	List	   *referenced;
	bool		has_unvalidated_key;
	bool		has_unvalidated_full_key;
	char	   *refname;
	List	   *joined_sets;
	List	   *star_joined;
	List	   *joined_refs;
	List	   *assignments;
	Node	   *where;
	List	   *from;
	bool		is_delete;
	bool		is_merge;
	bool		is_upsert;
	bool		is_checked;
	bool		is_assigned;
	bool		is_keyed;
	bool		is_split;
	bool		has_deferred_unique;
} WriteTarget;

typedef struct ReturningMap
{
	const char *refname;
	bool		is_delete;
} ReturningMap;

typedef struct JoinedRefs
{
	WriteTarget *target;
	int			count;
	bool		is_unsupported;
	bool		is_marking;
} JoinedRefs;

typedef struct OwnerContext
{
	Oid			data;
	Oid			owner;
	Oid			view;
	Oid			view_owner;
} OwnerContext;

typedef struct ViewRow
{
	Oid			data;
	Oid			type;
	WriteTarget *target;
	PreParseColumnRefHook previous;
} ViewRow;

typedef struct TargetRefs
{
	Index		result;
	const char *relname;
	List	   *levels;
	List	   *locations;
	List	   *shadowed;
	bool		is_resolved;
} TargetRefs;

static ViewRow *view_row = NULL;
static planner_hook_type prev_planner_hook = NULL;

static PlannedStmt *plan_write(Query *parse, const char *query_string, int cursorOptions, ParamListInfo boundParams);
static bool is_write_target_scan(PlannedStmt *stmt, Index rti);
static bool is_write_target_call(Plan *plan);
static void evaluate_set_once(Query *rewritten, WriteTarget *target);
static int	multiexpr_of(Node *expr);
static bool find_multiexpr(Node *node, void *context);
static bool all_take_excluded(List *set, int sublink, WriteTarget *target);
static bool can_take_excluded(List *set, TargetEntry *entry, WriteTarget *target);
static bool is_assigned(WriteTarget *target, const char *name);
static Expr *excluded_when_seen(Query *rewritten, TargetEntry *entry, WriteTarget *target);
static Expr *seen_by_statement(Index result, int levels_up);
static Node *raw_write_of(ParseState *pstate, ParseLoc location, CmdType command);
static bool holds_qualified_ref(Node *node, void *context);
static bool find_target_refs(Node *node, void *context);
static bool is_target_shadowed(TargetRefs *refs);
static bool unqualify_refs(Node *node, void *context);
static bool holds_internal_name(Node *node, void *context);
static bool has_internal_name(Node *node);
static bool is_internal_list(List *names);
static bool is_internal(const char *name);
static Node *write_of_merge(MergeStmt *merge);
static bool calls_merge_action(Node *node, void *context);
static Query *analyzed_write(ParseState *pstate, Node *write, Query *merge);
static bool is_table_eligible(WriteTarget *target);
static bool is_statement_eligible(Query *query, WriteTarget *target);
static bool names_other_relations(Query *query, Node *node);
static void foreign_key_columns(WriteTarget *target);
static void add_key_columns(WriteTarget *target, Datum names);
static bool is_named(List *names, const char *name);
static List *referenced_columns(Oid data);
static bool has_user_triggers(Relation rel, bool with_row_triggers);
static bool has_storage_rows(Relation rel);
static bool writes_target_in_with(Query *query, WriteTarget *target);
static List *joined_multiexprs(Query *query);
static bool uses_multiexpr(Node *node, void *context);
static bool is_update_eligible(UpdateStmt *update, Query *query, WriteTarget *target);
static bool is_kept_column(Query *query, const char *name);
static bool is_key_update_eligible(UpdateStmt *update, Query *query, WriteTarget *target);
static bool is_plain_multi_assignment(MultiAssignRef *multi);
static bool names_old_or_new(Node *node, void *context);
static bool is_returning_eligible(ReturningClause *returning, Query *query, WriteTarget *target);
static int	returning_size(Node *value, WriteTarget *target);
static bool is_returning_item_eligible(ResTarget *item, Query *query, List *entries, WriteTarget *target);
static bool star_joined_refs(Query *query, List *entries, WriteTarget *target);
static bool find_joined_refs(Node *node, void *context);
static bool has_unmapped_old_or_new(Node *node, void *context);
static bool is_old_or_new(const char *name);
static bool is_default_mark(Node *value);
static List *assignments_of(UpdateStmt *update);
static Node *multi_column_value(SubLink *source, int colno, int ncolumns);
static ReturningClause *returning_of(ReturningClause *returning, WriteTarget *target, bool is_delete);
static ColumnRef *joined_mark(WriteTarget *target, ColumnRef *ref);
static bool map_old_and_new(Node *node, void *context);
static bool qualify_columns(Node *node, void *context);
static bool is_own_rows_shape(UpdateStmt *update, WriteTarget *target);
static bool holds_sublink(Node *node, void *context);
static bool names_whole_row(Node *node, void *context);
static UpdateStmt *update_of_own_rows(UpdateStmt *update, WriteTarget *target, bool is_main);
static RangeSubselect *inherited_rows(WriteTarget *target);
static void split_own_rows(InsertStmt *insert, UpdateStmt *update, WriteTarget *target);
static InsertStmt *insert_of_update(UpdateStmt *update, WriteTarget *target);
static InsertStmt *insert_of_key_update(UpdateStmt *update, WriteTarget *target);
static ReturningOption *returning_option(ReturningOptionKind option, const char *alias);
static InsertStmt *insert_of_delete(DeleteStmt *delete, WriteTarget *target);
static Node *dead_value(WriteTarget *target, const char *column);
static Node *removal_mark(WriteTarget *target);
static Node *referenced_removal_mark(WriteTarget *target);
static List *removal_set(WriteTarget *target);
static InsertStmt *insert_skeleton(WriteTarget *target);
static void finish_insert(InsertStmt *insert, SelectStmt *source, List *set, Node *where, ReturningClause *returning,
						  WriteTarget *target, const char *marker, List *from, WithClause *with);
static List *joined_assignments(List *joined, Node *where, List *from, WriteTarget *target);
static Node *paired_again(Node *where, List *from, WriteTarget *target);
static SelectStmt *joined_again(Node *where, List *from, WriteTarget *target, List *target_list);
static Node *joined_value(WriteTarget *target, Node *value);
static RangeSubselect *row_before(WriteTarget *target);
static RangeFunction *keyed_source(WriteTarget *target, Node *where, List *from, ReturningClause *returning, WithClause *with,
								   const char *marker);
static RangeVar *target_range(void);
static Node *key_constant(WriteTarget *target, Node *where, Oid type);
static bool names_key(WriteTarget *target, Node *node);
static Node *cast_to(Node *value, Oid type);
static void mark_assigned(CommonTableExpr *cte);
static void add_view_entry(Query *rewritten, Relation view);
static RangeVar *view_range(WriteTarget *target, const char *alias);
static Node *assigned_value(WriteTarget *target, const char *name, Node *value);
static Node *target_value(const char *field);
static ColumnRef *column_ref(const char *relation, const char *column);
static Node *key_equal(WriteTarget *target, const char *column, Node *left, Node *right);
static ResTarget *res_target(const char *name, Node *value);
static ResTarget *indirect(ResTarget *assignment, ResTarget *original);
static Node *pair_as_view_owner(ParseState *pstate, WriteTarget *target);
static Node *assigned_column(ParseState *pstate, WriteTarget *target, const char *column);
static Node *not_dead(WriteTarget *target);
static Query *analyze_rewritten(ParseState *pstate, ParseState *parent, Node *write, Query *query, Oid view,
								Oid data, WriteTarget *target);
static Query *analyze_as_owner(ParseState *pstate, ParseState *parent, Node *write, Query *query, Oid view,
							   Oid data, WriteTarget *target);
static void carry_own_update_permissions(Query *rewritten, Query *query, Relation view, Oid data);
static Node *view_row_of_storage(ParseState *pstate, ColumnRef *cref);
static Node *callers_old_or_new(ParseState *pstate, ViewRow *row, ColumnRef *cref);
static Node *conflict_target_column(ParseState *pstate, Oid data, const char *name, int location);
static bool has_column_named(ParseNamespaceItem *nsitem, const char *name);
static Node *checked_by_post_hook(ParseState *pstate, ColumnRef *cref, Node *node);
static Node *marked_value(ParseState *pstate, WriteTarget *target, ColumnRef *cref);
static Node *view_default(WriteTarget *target, const char *column);
static Node *old_value(WriteTarget *target, const char *column);
static Node *view_row_of(ParseState *pstate, ParseNamespaceItem *nsitem, int levels_up, Oid type, int location);
static void carry_view_permissions(Query *rewritten, Query *query, Oid view, Oid data);
static void carry_key_permissions(Query *rewritten, Query *query, Oid view, Oid data);
static bool owned_by_table_owner(Node *node, OwnerContext *context);
static RTEPermissionInfo *view_permissions(Query *query, Oid view);
static RTEPermissionInfo *view_permissions_within(Query *query, Oid view);
static void key_and_unique_columns(WriteTarget *target);
static List *with_generation_sources(Relation data, List *columns);
static Node *typed_const(const char *value, const char *type);
static Oid	relation_owner(Oid relid);
static char *callers_search_path(void);
static bool is_usable_schema(const char *name, Oid role);
static bool is_view_read_before(Query *query, Oid view);

void
rowbranch_writes_init(void)
{
	prev_planner_hook = planner_hook;
	planner_hook = plan_write;
}

static PlannedStmt *
plan_write(Query *parse, const char *query_string, int cursorOptions, ParamListInfo boundParams)
{
	PlannedStmt *plan;
	CmdType		command;
	const char *marker;
	bool		depends_on_role;
	List	   *inlined_dependencies;
	Oid			chain_source;

	depends_on_role = rowbranch_policies_before_plan(parse, boundParams, &inlined_dependencies);
	chain_source = rowbranch_prune_arms(parse);
	rowbranch_expand_virtual_columns(parse);
	if (prev_planner_hook)
		plan = prev_planner_hook(parse, query_string, cursorOptions, boundParams);
	else
		plan = standard_planner(parse, query_string, cursorOptions, boundParams);
	rowbranch_swap_serial_sequence(plan);
	plan->dependsOnRole |= depends_on_role;
	plan->invalItems = list_concat(plan->invalItems, inlined_dependencies);
	if (OidIsValid(chain_source))
		plan->relationOids = lappend_oid(plan->relationOids, chain_source);
	command = rowbranch_rewritten_command(plan);
	marker = rowbranch_rewritten_marker(plan);
	if (plan->commandType == CMD_INSERT && command != CMD_UNKNOWN)
		plan->commandType = strcmp(marker, MERGE_UPDATE_MARKER) == 0 || strcmp(marker, MERGE_DELETE_MARKER) == 0 ?
			CMD_MERGE : command;
	return plan;
}

CmdType
rowbranch_rewritten_command(PlannedStmt *stmt)
{
	const char *marker = rowbranch_rewritten_marker(stmt);

	if (marker != NULL && (strcmp(marker, UPDATE_MARKER) == 0 || strcmp(marker, MERGE_UPDATE_MARKER) == 0 ||
						   strcmp(marker, KEY_MARKER) == 0))
		return CMD_UPDATE;
	if (marker != NULL && (strcmp(marker, DELETE_MARKER) == 0 || strcmp(marker, MERGE_DELETE_MARKER) == 0))
		return CMD_DELETE;
	return CMD_UNKNOWN;
}

const char *
rowbranch_rewritten_marker(PlannedStmt *stmt)
{
	static const char *const markers[] = {UPDATE_MARKER, DELETE_MARKER, UPSERT_MARKER, INSERT_MARKER,
	MERGE_UPDATE_MARKER, MERGE_DELETE_MARKER, KEY_MARKER};
	Index		result = rowbranch_rewritten_result(stmt);
	Oid			relid;
	ListCell   *cell;

	if (result == 0)
		return NULL;
	relid = rt_fetch(result, stmt->rtable)->relid;
	foreach(cell, stmt->rtable)
	{
		RangeTblEntry *rte = lfirst_node(RangeTblEntry, cell);

		if (rte->rtekind != RTE_FUNCTION || rte->alias == NULL)
			continue;
		for (int i = 0; i < lengthof(markers); i++)
			if (strcmp(rte->alias->aliasname, markers[i]) == 0 && is_write_target_scan(stmt, foreach_current_index(cell) + 1))
				return (strcmp(markers[i], KEY_MARKER) == 0) == (get_rel_namespace(relid) != get_namespace_oid("rowbranch", true)) ?
					markers[i] : NULL;
	}
	return NULL;
}

Index
rowbranch_rewritten_result(PlannedStmt *stmt)
{
	ModifyTable *modify;

	if (stmt == NULL || stmt->planTree == NULL || !IsA(stmt->planTree, ModifyTable))
		return 0;
	modify = (ModifyTable *) stmt->planTree;
	if (!modify->canSetTag || list_length(modify->resultRelations) != 1)
		return 0;
	return linitial_int(modify->resultRelations);
}

void
rowbranch_nested_writes(PlannedStmt *stmt, List **datas, List **upserts)
{
	foreach_ptr(Plan, plan, stmt->subplans)
	{
		RangeTblEntry *rte;
		FuncExpr   *call;
		Node	   *data;

		if (!is_write_target_call(plan))
			continue;
		rte = rt_fetch(((Scan *) plan)->scanrelid, stmt->rtable);
		if (rte->alias == NULL ||
			(strcmp(rte->alias->aliasname, NESTED_UPSERT_MARKER) != 0 && strcmp(rte->alias->aliasname, NESTED_INSERT_MARKER) != 0))
			continue;
		call = (FuncExpr *) linitial_node(RangeTblFunction, ((FunctionScan *) plan)->functions)->funcexpr;
		data = linitial(call->args);
		if (!IsA(data, Const) || ((Const *) data)->constisnull)
			continue;
		*datas = list_append_unique_oid(*datas, DatumGetObjectId(((Const *) data)->constvalue));
		if (strcmp(rte->alias->aliasname, NESTED_UPSERT_MARKER) == 0)
			*upserts = list_append_unique_oid(*upserts, DatumGetObjectId(((Const *) data)->constvalue));
	}
}

static bool
is_write_target_scan(PlannedStmt *stmt, Index rti)
{
	ListCell   *cell;

	foreach(cell, stmt->subplans)
	{
		Plan	   *plan = (Plan *) lfirst(cell);

		if (is_write_target_call(plan) && ((Scan *) plan)->scanrelid == rti)
			return true;
	}
	return false;
}

bool
rowbranch_is_rewritten(PlannedStmt *stmt)
{
	ListCell   *cell;

	foreach(cell, stmt->subplans)
		if (is_write_target_call((Plan *) lfirst(cell)))
			return true;
	return false;
}

static bool
is_write_target_call(Plan *plan)
{
	RangeTblFunction *function;
	Oid			funcid;
	char	   *name;

	if (plan == NULL || !IsA(plan, FunctionScan) || list_length(((FunctionScan *) plan)->functions) != 1)
		return false;
	function = linitial_node(RangeTblFunction, ((FunctionScan *) plan)->functions);
	if (!IsA(function->funcexpr, FuncExpr))
		return false;
	funcid = ((FuncExpr *) function->funcexpr)->funcid;
	name = get_func_name(funcid);
	return name != NULL && strcmp(name, "write_target") == 0 && get_func_namespace(funcid) == get_namespace_oid("rowbranch", true);
}

bool
rowbranch_is_upsert_target(Relation view, Relation data, List **keys, List **generated, List **referenced,
						   bool *has_unique)
{
	WriteTarget target = {0};
	TupleDesc	desc = RelationGetDescr(data);

	target.view = view;
	target.data = data;
	key_and_unique_columns(&target);
	*keys = target.keys;
	*generated = NIL;
	*referenced = NIL;
	*has_unique = target.unique_columns != NIL;
	if (target.keys == NIL || has_user_triggers(view, true))
		return false;
	for (int i = 0; i < desc->natts; i++)
		if (!TupleDescAttr(desc, i)->attisdropped && TupleDescAttr(desc, i)->attgenerated != '\0')
			*generated = lappend(*generated, makeString(pstrdup(NameStr(TupleDescAttr(desc, i)->attname))));
	*referenced = referenced_columns(RelationGetRelid(data));
	return true;
}

Bitmapset *
rowbranch_unique_attnos(Relation data)
{
	WriteTarget target = {0};
	List	   *checked;
	Bitmapset  *attnos = NULL;

	target.data = data;
	key_and_unique_columns(&target);
	foreign_key_columns(&target);
	checked = list_concat(list_concat(target.unique_columns, target.exclusion_columns), target.key_sources);
	foreach_node(String, column, checked)
		attnos = bms_add_member(attnos, get_attnum(RelationGetRelid(data), strVal(column)));
	return attnos;
}

Query *
rowbranch_analyze_rewritten(ParseState *pstate, InsertStmt *insert, Query *query, Oid view, Oid data)
{
	return analyze_rewritten(pstate, NULL, (Node *) insert, query, view, data, NULL);
}

Query *
rowbranch_analyze_rewritten_in(ParseState *pstate, ParseState *parent, InsertStmt *insert, Query *query, Oid view, Oid data)
{
	return analyze_rewritten(pstate, parent, (Node *) insert, query, view, data, NULL);
}

Query *
rowbranch_analyze_upsert(ParseState *pstate, ParseState *parent, InsertStmt *insert, Query *query, Relation view, Oid data,
						 List *keys, const char *refname)
{
	WriteTarget target = {0};

	target.view = view;
	target.keys = keys;
	target.refname = (char *) refname;
	target.is_upsert = true;
	return analyze_rewritten(pstate, parent, (Node *) insert, query, RelationGetRelid(view), data, &target);
}

void
rowbranch_map_old(Node *node, const char *refname)
{
	ReturningMap map = {refname, false};

	map_old_and_new(node, &map);
}

static Query *
analyze_rewritten(ParseState *pstate, ParseState *parent, Node *write, Query *query, Oid view, Oid data,
				  WriteTarget *target)
{
	Query	   *rewritten = analyze_as_owner(pstate, parent, write, query, view, data, target);

	if (target != NULL && target->is_keyed)
		add_view_entry(rewritten, target->view);
	if (IsA(write, UpdateStmt))
		carry_own_update_permissions(rewritten, query, target->view, data);
	else if (rt_fetch(rewritten->resultRelation, rewritten->rtable)->relid == view)
		carry_key_permissions(rewritten, query, view, data);
	else
		carry_view_permissions(rewritten, query, view, data);
	rewritten->queryId = query->queryId;
	return rewritten;
}

void
rowbranch_qualify_columns(Node *node, List *columns, const char *refname)
{
	WriteTarget target = {0};

	target.columns = columns;
	target.refname = (char *) refname;
	qualify_columns(node, &target);
}

void
rowbranch_rewrite_write(ParseState *pstate, Query *query, Oid data, ParseLoc location)
{
	Node	   *raw = raw_write_of(pstate, location, query->commandType);
	Query	   *original = query;
	WriteTarget target = {0};
	RangeVar   *relation;
	Node	   *write = NULL;
	Query	   *rewritten;

	if (raw == NULL || rowbranch_holds_internal_name(raw) ||
		!rowbranch_unqualify_target(raw, IsA(raw, UpdateStmt) ? ((UpdateStmt *) raw)->relation : IsA(raw, DeleteStmt) ?
									((DeleteStmt *) raw)->relation : ((MergeStmt *) raw)->relation, query))
		return;
	target.is_merge = IsA(raw, MergeStmt);
	if (target.is_merge)
		raw = write_of_merge((MergeStmt *) raw);
	if (raw == NULL)
		return;
	if (target.is_merge)
		query = analyzed_write(pstate, raw, query);
	target.view = relation_open(rt_fetch(query->resultRelation, query->rtable)->relid, NoLock);
	target.data = relation_open(data, AccessShareLock);
	target.columns = NIL;
	for (int i = 0; i < RelationGetDescr(target.view)->natts; i++)
	{
		Form_pg_attribute attr = TupleDescAttr(RelationGetDescr(target.view), i);

		if (!attr->attisdropped)
			target.columns = lappend(target.columns, makeString(pstrdup(NameStr(attr->attname))));
	}
	key_and_unique_columns(&target);
	relation = IsA(raw, UpdateStmt) ? ((UpdateStmt *) raw)->relation : ((DeleteStmt *) raw)->relation;
	target.refname = relation->alias ? relation->alias->aliasname : relation->relname;
	target.joined_refs = NIL;
	target.assignments = NIL;
	if (strcmp(target.refname, "excluded") != 0 && is_table_eligible(&target) && is_statement_eligible(query, &target))
	{
		if (IsA(raw, UpdateStmt) && is_update_eligible((UpdateStmt *) raw, query, &target))
		{
			target.is_split = is_own_rows_shape((UpdateStmt *) raw, &target);
			if (target.is_split && rowbranch_is_on_main())
				write = (Node *) update_of_own_rows((UpdateStmt *) raw, &target, true);
			else
				write = (Node *) insert_of_update((UpdateStmt *) raw, &target);
		}
		else if (IsA(raw, UpdateStmt) && is_key_update_eligible((UpdateStmt *) raw, query, &target))
			write = (Node *) insert_of_key_update((UpdateStmt *) raw, &target);
		else if (IsA(raw, DeleteStmt)
				 && !(((DeleteStmt *) raw)->whereClause != NULL && IsA(((DeleteStmt *) raw)->whereClause, CurrentOfExpr))
				 && is_returning_eligible(((DeleteStmt *) raw)->returningClause, query, &target))
			write = (Node *) insert_of_delete((DeleteStmt *) raw, &target);
	}
	if (write != NULL)
	{
		rewritten = analyze_rewritten(pstate, NULL, write, query, RelationGetRelid(target.view), data, &target);
		evaluate_set_once(rewritten, &target);
		*original = *rewritten;
	}
	relation_close(target.data, AccessShareLock);
	relation_close(target.view, NoLock);
}

static void
evaluate_set_once(Query *rewritten, WriteTarget *target)
{
	OnConflictExpr *conflict = rewritten->onConflict;

	if (conflict == NULL || conflict->action != ONCONFLICT_UPDATE || target->assignments == NIL)
		return;
	foreach_node(TargetEntry, entry, conflict->onConflictSet)
		if (!entry->resjunk && is_assigned(target, entry->resname) && multiexpr_of((Node *) entry->expr) == 0 &&
			contain_volatile_functions((Node *) entry->expr) && can_take_excluded(conflict->onConflictSet, entry, target))
			entry->expr = excluded_when_seen(rewritten, entry, target);
	foreach_node(TargetEntry, entry, conflict->onConflictSet)
	{
		SubLink    *multi = (SubLink *) entry->expr;
		Query	   *values;

		if (!entry->resjunk || !IsA(multi, SubLink) || multi->subLinkType != MULTIEXPR_SUBLINK ||
			!contain_volatile_functions((Node *) multi))
			continue;
		values = castNode(Query, multi->subselect);
		if (values->setOperations != NULL || values->hasAggs || values->hasWindowFuncs || values->hasTargetSRFs ||
			values->groupClause != NIL || values->groupingSets != NIL || values->havingQual != NULL ||
			!all_take_excluded(conflict->onConflictSet, multi->subLinkId, target))
			continue;
		foreach_node(TargetEntry, column, conflict->onConflictSet)
			if (!column->resjunk && multiexpr_of((Node *) column->expr) == multi->subLinkId)
				column->expr = excluded_when_seen(rewritten, column, target);
		values->jointree->quals = make_and_qual(values->jointree->quals,
												(Node *) make_notclause(seen_by_statement(rewritten->resultRelation, 1)));
	}
}

static int
multiexpr_of(Node *expr)
{
	int			sublink = 0;

	find_multiexpr(expr, &sublink);
	return sublink;
}

static bool
find_multiexpr(Node *node, void *context)
{
	if (node == NULL || IsA(node, Query))
		return false;
	if (IsA(node, Param) && ((Param *) node)->paramkind == PARAM_MULTIEXPR)
	{
		*(int *) context = ((Param *) node)->paramid >> 16;
		return true;
	}
	return expression_tree_walker(node, find_multiexpr, context);
}

static bool
all_take_excluded(List *set, int sublink, WriteTarget *target)
{
	bool		has_column = false;

	foreach_node(TargetEntry, entry, set)
	{
		if (entry->resjunk || multiexpr_of((Node *) entry->expr) != sublink)
			continue;
		if (!can_take_excluded(set, entry, target))
			return false;
		has_column = true;
	}
	return has_column;
}

static bool
can_take_excluded(List *set, TargetEntry *entry, WriteTarget *target)
{
	if (!is_assigned(target, entry->resname))
		return false;
	foreach_node(TargetEntry, other, set)
		if (other != entry && !other->resjunk && other->resno == entry->resno)
			return false;
	return exprType((Node *) entry->expr) == TupleDescAttr(RelationGetDescr(target->data), entry->resno - 1)->atttypid;
}

static bool
is_assigned(WriteTarget *target, const char *name)
{
	foreach_node(ResTarget, assignment, target->assignments)
		if (name != NULL && strcmp(assignment->name, name) == 0)
			return true;
	return false;
}

static Expr *
excluded_when_seen(Query *rewritten, TargetEntry *entry, WriteTarget *target)
{
	Form_pg_attribute attr = TupleDescAttr(RelationGetDescr(target->data), entry->resno - 1);
	CaseWhen   *when = makeNode(CaseWhen);
	CaseExpr   *choice = makeNode(CaseExpr);

	when->expr = seen_by_statement(rewritten->resultRelation, 0);
	when->result = (Expr *) makeVar(rewritten->onConflict->exclRelIndex, entry->resno, attr->atttypid, attr->atttypmod,
									attr->attcollation, 0);
	when->location = -1;
	choice->casetype = attr->atttypid;
	choice->casecollid = attr->attcollation;
	choice->args = list_make1(when);
	choice->defresult = entry->expr;
	choice->location = -1;
	return (Expr *) choice;
}

static Expr *
seen_by_statement(Index result, int levels_up)
{
	Oid			argtype = XIDOID;
	Oid			function = GetSysCacheOid3(PROCNAMEARGSNSP, Anum_pg_proc_oid, CStringGetDatum("seen_by_statement"),
										   PointerGetDatum(buildoidvector(&argtype, 1)),
										   ObjectIdGetDatum(get_namespace_oid("rowbranch", false)));

	if (!OidIsValid(function))
		elog(ERROR, "rowbranch: function rowbranch.seen_by_statement(xid) is missing");
	return (Expr *) makeFuncExpr(function, BOOLOID,
								 list_make1(makeVar(result, MinTransactionIdAttributeNumber, XIDOID, -1, InvalidOid, levels_up)),
								 InvalidOid, InvalidOid, COERCE_EXPLICIT_CALL);
}

bool
rowbranch_holds_internal_name(Node *raw)
{
	return holds_internal_name(raw, NULL);
}

bool
rowbranch_unqualify_target(Node *raw, RangeVar *relation, Query *query)
{
	TargetRefs	refs = {0};

	if (relation == NULL || relation->alias != NULL || query->resultRelation <= 0 || !holds_qualified_ref(raw, NULL))
		return true;
	refs.result = query->resultRelation;
	refs.relname = relation->relname;
	(void) find_target_refs((Node *) query, &refs);
	if (refs.locations == NIL && refs.shadowed == NIL)
		return true;
	refs.is_resolved = true;
	(void) unqualify_refs(raw, &refs);
	return refs.is_resolved;
}

static bool
holds_qualified_ref(Node *node, void *context)
{
	if (node == NULL)
		return false;
	if (IsA(node, ColumnRef))
		return list_length(((ColumnRef *) node)->fields) >= 3;
	return raw_expression_tree_walker(node, holds_qualified_ref, context);
}

static bool
find_target_refs(Node *node, void *context)
{
	TargetRefs *refs = (TargetRefs *) context;
	bool		is_found;

	if (node == NULL)
		return false;
	if (IsA(node, Var))
	{
		Var		   *var = (Var *) node;

		if (var->varlevelsup != list_length(refs->levels) - 1 || var->varno != refs->result || var->location < 0)
			return false;
		if (is_target_shadowed(refs))
			refs->shadowed = lappend_int(refs->shadowed, var->location);
		else
			refs->locations = lappend_int(refs->locations, var->location);
		return false;
	}
	if (IsA(node, Query))
	{
		refs->levels = lappend(refs->levels, node);
		is_found = query_tree_walker((Query *) node, find_target_refs, context, 0);
		refs->levels = list_delete_last(refs->levels);
		return is_found;
	}
	return expression_tree_walker(node, find_target_refs, context);
}

static bool
is_target_shadowed(TargetRefs *refs)
{
	foreach_ptr(Query, level, refs->levels)
	{
		ListCell   *cell;

		foreach(cell, level->rtable)
		{
			RangeTblEntry *rte = lfirst_node(RangeTblEntry, cell);

			if (level == linitial(refs->levels) && foreach_current_index(cell) + 1 == refs->result)
				continue;
			if (rte->eref != NULL && strcmp(rte->eref->aliasname, refs->relname) == 0)
				return true;
		}
	}
	return false;
}

static bool
unqualify_refs(Node *node, void *context)
{
	TargetRefs *refs = (TargetRefs *) context;

	if (node == NULL)
		return false;
	if (IsA(node, ColumnRef) && list_length(((ColumnRef *) node)->fields) >= 3)
	{
		ColumnRef  *ref = (ColumnRef *) node;

		if (list_member_int(refs->locations, ref->location))
			ref->fields = list_copy_tail(ref->fields, list_length(ref->fields) - 2);
		else if (list_member_int(refs->shadowed, ref->location))
			refs->is_resolved = false;
	}
	return raw_expression_tree_walker(node, unqualify_refs, context);
}

static Node *
raw_write_of(ParseState *pstate, ParseLoc location, CmdType command)
{
	List	   *statements = raw_parser(pstate->p_sourcetext, RAW_PARSE_DEFAULT);
	ListCell   *cell;

	foreach(cell, statements)
	{
		RawStmt    *raw = lfirst_node(RawStmt, cell);
		Node	   *stmt = raw->stmt;

		if (list_length(statements) > 1 && raw->stmt_location != location)
			continue;
		if (IsA(stmt, PrepareStmt))
			stmt = ((PrepareStmt *) stmt)->query;
		if (IsA(stmt, ExplainStmt))
			stmt = ((ExplainStmt *) stmt)->query;
		if ((command == CMD_UPDATE && IsA(stmt, UpdateStmt)) || (command == CMD_DELETE && IsA(stmt, DeleteStmt)) ||
			(command == CMD_MERGE && IsA(stmt, MergeStmt)))
			return copyObject(stmt);
		return NULL;
	}
	return NULL;
}

static bool
holds_internal_name(Node *node, void *context)
{
	if (node == NULL)
		return false;
	if (has_internal_name(node))
		return true;
	return raw_expression_tree_walker(node, holds_internal_name, context);
}

static bool
has_internal_name(Node *node)
{
	switch (nodeTag(node))
	{
		case T_ColumnRef:
			return is_internal_list(((ColumnRef *) node)->fields);
		case T_ResTarget:
			return is_internal(((ResTarget *) node)->name);
		case T_Alias:
			return is_internal(((Alias *) node)->aliasname) || is_internal_list(((Alias *) node)->colnames);
		case T_RangeVar:
			return is_internal(((RangeVar *) node)->relname);
		case T_JoinExpr:
			return ((JoinExpr *) node)->join_using_alias != NULL && has_internal_name((Node *) ((JoinExpr *) node)->join_using_alias);
		case T_CommonTableExpr:
			{
				CommonTableExpr *cte = (CommonTableExpr *) node;

				return is_internal(cte->ctename) || is_internal_list(cte->aliascolnames) ||
					(cte->search_clause != NULL && is_internal(cte->search_clause->search_seq_column)) ||
					(cte->cycle_clause != NULL && (is_internal(cte->cycle_clause->cycle_mark_column) ||
												   is_internal(cte->cycle_clause->cycle_path_column)));
			}
		case T_ColumnDef:
			return is_internal(((ColumnDef *) node)->colname);
		case T_RangeTableFuncCol:
			return is_internal(((RangeTableFuncCol *) node)->colname);
		case T_JsonTable:
			return ((JsonTable *) node)->alias != NULL && has_internal_name((Node *) ((JsonTable *) node)->alias);
		case T_JsonTableColumn:
			return is_internal(((JsonTableColumn *) node)->name);
		case T_ReturningOption:
			return is_internal(((ReturningOption *) node)->value);
		default:
			return false;
	}
}

static bool
is_internal_list(List *names)
{
	ListCell   *cell;

	foreach(cell, names)
		if (IsA(lfirst(cell), String) && is_internal(strVal(lfirst(cell))))
			return true;
	return false;
}

static bool
is_internal(const char *name)
{
	return name != NULL && strncmp(name, INTERNAL_PREFIX, strlen(INTERNAL_PREFIX)) == 0;
}

static Node *
write_of_merge(MergeStmt *merge)
{
	MergeWhenClause *action;
	Node	   *where;

	if (list_length(merge->mergeWhenClauses) != 1)
		return NULL;
	action = linitial_node(MergeWhenClause, merge->mergeWhenClauses);
	if (action->matchKind != MERGE_WHEN_MATCHED || (action->commandType != CMD_UPDATE && action->commandType != CMD_DELETE) ||
		(merge->returningClause != NULL &&
		 raw_expression_tree_walker((Node *) merge->returningClause->exprs, calls_merge_action, NULL)))
		return NULL;
	where = action->condition == NULL ? merge->joinCondition :
		(Node *) makeBoolExpr(AND_EXPR, list_make2(merge->joinCondition, action->condition), -1);
	if (action->commandType == CMD_UPDATE)
	{
		UpdateStmt *update = makeNode(UpdateStmt);

		update->relation = merge->relation;
		update->targetList = action->targetList;
		update->whereClause = where;
		update->fromClause = list_make1(merge->sourceRelation);
		update->returningClause = merge->returningClause;
		update->withClause = merge->withClause;
		return (Node *) update;
	}
	else
	{
		DeleteStmt *delete = makeNode(DeleteStmt);

		delete->relation = merge->relation;
		delete->usingClause = list_make1(merge->sourceRelation);
		delete->whereClause = where;
		delete->returningClause = merge->returningClause;
		delete->withClause = merge->withClause;
		return (Node *) delete;
	}
}

static bool
calls_merge_action(Node *node, void *context)
{
	if (node == NULL)
		return false;
	if (IsA(node, MergeSupportFunc))
		return true;
	return raw_expression_tree_walker(node, calls_merge_action, context);
}

static Query *
analyzed_write(ParseState *pstate, Node *write, Query *merge)
{
	ParseState *write_pstate = rowbranch_copy_hooks(pstate);
	Query	   *analyzed = transformStmt(write_pstate, copyObject(write));

	free_parsestate(write_pstate);
	analyzed->queryId = merge->queryId;
	analyzed->stmt_location = merge->stmt_location;
	analyzed->stmt_len = merge->stmt_len;
	return analyzed;
}

static bool
is_table_eligible(WriteTarget *target)
{
	TupleDesc	desc = RelationGetDescr(target->data);

	if (target->keys == NIL || has_user_triggers(target->view, true))
		return false;
	target->generated = NIL;
	for (int i = 0; i < desc->natts; i++)
	{
		Form_pg_attribute attr = TupleDescAttr(desc, i);

		if (!attr->attisdropped && attr->attgenerated != '\0')
			target->generated = lappend(target->generated, makeString(pstrdup(NameStr(attr->attname))));
	}
	foreign_key_columns(target);
	return true;
}

static bool
has_user_triggers(Relation rel, bool with_row_triggers)
{
	for (int i = 0; rel->trigdesc != NULL && i < rel->trigdesc->numtriggers; i++)
	{
		Trigger    *trigger = &rel->trigdesc->triggers[i];

		if (!trigger->tgisinternal && strncmp(trigger->tgname, "rowbranch_", 10) != 0 &&
			(with_row_triggers || !TRIGGER_FOR_ROW(trigger->tgtype)))
			return true;
	}
	return false;
}

static bool
has_storage_rows(Relation rel)
{
	for (int i = 0; rel->trigdesc != NULL && i < rel->trigdesc->numtriggers; i++)
		if (strcmp(rel->trigdesc->triggers[i].tgname, "rowbranch_rows_before") == 0)
			return true;
	return false;
}

static List *
referenced_columns(Oid data)
{
	Oid			save_userid;
	int			save_sec;
	List	   *columns = NIL;
	MemoryContext caller = CurrentMemoryContext;
	Oid			argtypes[1] = {OIDOID};
	Datum		values[1] = {ObjectIdGetDatum(data)};

	GetUserIdAndSecContext(&save_userid, &save_sec);
	SetUserIdAndSecContext(rowbranch_schema_owner(), save_sec | SECURITY_LOCAL_USERID_CHANGE);
	PG_TRY();
	{
		SPI_connect();
		SPI_execute_with_args("SELECT DISTINCT a.attname::text FROM rowbranch.foreign_keys k "
							  "CROSS JOIN LATERAL unnest(k.parent_cols) c(col) "
							  "JOIN pg_catalog.pg_attribute a ON a.attrelid = k.parent AND pg_catalog.quote_ident(a.attname) = c.col "
							  "WHERE k.parent = $1",
							  1, argtypes, values, NULL, true, 0);
		for (uint64 i = 0; i < SPI_processed; i++)
		{
			char	   *name = SPI_getvalue(SPI_tuptable->vals[i], SPI_tuptable->tupdesc, 1);
			MemoryContext spi = MemoryContextSwitchTo(caller);

			columns = lappend(columns, makeString(pstrdup(name)));
			MemoryContextSwitchTo(spi);
		}
		SPI_finish();
	}
	PG_FINALLY();
	{
		SetUserIdAndSecContext(save_userid, save_sec);
	}
	PG_END_TRY();
	return columns;
}

static void
foreign_key_columns(WriteTarget *target)
{
	Oid			data = RelationGetRelid(target->data);
	Relation	keys = table_open(get_relname_relid("foreign_keys", get_namespace_oid("rowbranch", false)), AccessShareLock);
	TupleDesc	desc = RelationGetDescr(keys);
	AttrNumber	child = get_attnum(RelationGetRelid(keys), "child");
	AttrNumber	parent = get_attnum(RelationGetRelid(keys), "parent");
	AttrNumber	child_cols = get_attnum(RelationGetRelid(keys), "child_cols");
	AttrNumber	parent_cols = get_attnum(RelationGetRelid(keys), "parent_cols");
	AttrNumber	match_full = get_attnum(RelationGetRelid(keys), "match_full");
	AttrNumber	validated = get_attnum(RelationGetRelid(keys), "validated");
	Snapshot	snapshot = RegisterSnapshot(IsInParallelMode() ? GetActiveSnapshot() : GetLatestSnapshot());
	SysScanDesc scan = systable_beginscan(keys, InvalidOid, false, snapshot, 0, NULL);
	HeapTuple	tuple;
	bool		isnull;

	target->key_columns = NIL;
	target->has_unvalidated_key = false;
	target->has_unvalidated_full_key = false;
	while (HeapTupleIsValid(tuple = systable_getnext(scan)))
	{
		if (DatumGetObjectId(heap_getattr(tuple, child, desc, &isnull)) == data)
		{
			bool		is_unvalidated = !DatumGetBool(heap_getattr(tuple, validated, desc, &isnull));

			add_key_columns(target, heap_getattr(tuple, child_cols, desc, &isnull));
			target->has_unvalidated_key |= is_unvalidated;
			target->has_unvalidated_full_key |= is_unvalidated && DatumGetBool(heap_getattr(tuple, match_full, desc, &isnull));
		}
		if (DatumGetObjectId(heap_getattr(tuple, parent, desc, &isnull)) == data)
		{
			int			before = list_length(target->key_columns);

			add_key_columns(target, heap_getattr(tuple, parent_cols, desc, &isnull));
			target->referenced = list_concat(target->referenced, list_copy_tail(target->key_columns, before));
		}
	}
	systable_endscan(scan);
	UnregisterSnapshot(snapshot);
	table_close(keys, NoLock);
	target->key_sources = with_generation_sources(target->data, list_copy(target->key_columns));
}

static void
add_key_columns(WriteTarget *target, Datum names)
{
	TupleDesc	desc = RelationGetDescr(target->data);
	Datum	   *elems;
	bool	   *nulls;
	int			count;

	deconstruct_array_builtin(DatumGetArrayTypeP(names), TEXTOID, &elems, &nulls, &count);
	for (int i = 0; i < count; i++)
	{
		char	   *name = nulls[i] ? NULL : TextDatumGetCString(elems[i]);

		for (int j = 0; name != NULL && j < desc->natts; j++)
		{
			Form_pg_attribute attr = TupleDescAttr(desc, j);

			if (!attr->attisdropped && strcmp(quote_identifier(NameStr(attr->attname)), name) == 0)
				target->key_columns = lappend(target->key_columns, makeString(pstrdup(NameStr(attr->attname))));
		}
	}
}

static bool
is_named(List *names, const char *name)
{
	ListCell   *cell;

	foreach(cell, names)
		if (strcmp(strVal(lfirst(cell)), name) == 0)
			return true;
	return false;
}

static bool
is_statement_eligible(Query *query, WriteTarget *target)
{
	List	   *multiexprs = joined_multiexprs(query);
	ListCell   *cell;

	if (writes_target_in_with(query, target))
		return false;
	target->joined_sets = NIL;
	foreach(cell, query->targetList)
	{
		TargetEntry *entry = lfirst_node(TargetEntry, cell);

		if (!entry->resjunk &&
			(names_other_relations(query, (Node *) entry->expr) || uses_multiexpr((Node *) entry->expr, multiexprs)))
			target->joined_sets = lappend(target->joined_sets, makeString(pstrdup(entry->resname)));
	}
	return true;
}

static bool
writes_target_in_with(Query *query, WriteTarget *target)
{
	ListCell   *cell;

	if (!query->hasModifyingCTE)
		return false;
	foreach(cell, query->cteList)
	{
		Query	   *inner = (Query *) lfirst_node(CommonTableExpr, cell)->ctequery;
		Oid			written;

		if (!IsA(inner, Query) || inner->commandType == CMD_SELECT || inner->resultRelation <= 0)
			continue;
		written = rt_fetch(inner->resultRelation, inner->rtable)->relid;
		if (written == RelationGetRelid(target->view) || written == RelationGetRelid(target->data) ||
			(get_rel_relkind(written) == RELKIND_VIEW && !OidIsValid(rowbranch_data_of(written))))
			return true;
	}
	return false;
}

static List *
joined_multiexprs(Query *query)
{
	List	   *ids = NIL;
	ListCell   *cell;

	foreach(cell, query->targetList)
	{
		TargetEntry *entry = lfirst_node(TargetEntry, cell);

		if (entry->resjunk && IsA(entry->expr, SubLink) && ((SubLink *) entry->expr)->subLinkType == MULTIEXPR_SUBLINK &&
			names_other_relations(query, (Node *) entry->expr))
			ids = lappend_int(ids, ((SubLink *) entry->expr)->subLinkId);
	}
	return ids;
}

static bool
uses_multiexpr(Node *node, void *context)
{
	if (node == NULL)
		return false;
	if (IsA(node, Param) && ((Param *) node)->paramkind == PARAM_MULTIEXPR)
		return list_member_int((List *) context, ((Param *) node)->paramid >> 16);
	return expression_tree_walker(node, uses_multiexpr, context);
}

static bool
names_other_relations(Query *query, Node *node)
{
	return !bms_is_empty(bms_del_member(pull_varnos_of_level(NULL, node, 0), query->resultRelation));
}

static bool
is_update_eligible(UpdateStmt *update, Query *query, WriteTarget *target)
{
	List	   *keys = with_generation_sources(target->data, list_copy(target->keys));
	bool		sets_checked = target->has_unvalidated_full_key;
	bool		sets_referenced = false;
	ListCell   *cell;

	if (update->whereClause != NULL && IsA(update->whereClause, CurrentOfExpr))
		return false;
	if (!is_returning_eligible(update->returningClause, query, target))
		return false;
	foreach(cell, update->targetList)
	{
		ResTarget  *set = lfirst_node(ResTarget, cell);
		MultiAssignRef *multi;
		ListCell   *other;

		if (set->val == NULL || (set->indirection != NIL && IsA(set->val, SetToDefault)))
			return false;
		multi = IsA(set->val, MultiAssignRef) ? (MultiAssignRef *) set->val : NULL;
		if (multi != NULL && IsA(multi->source, RowExpr) && list_length(((RowExpr *) multi->source)->args) != multi->ncolumns)
			return false;
		if (multi != NULL && !IsA(multi->source, RowExpr) &&
			!(IsA(multi->source, SubLink) && ((SubLink *) multi->source)->subLinkType == EXPR_SUBLINK))
			return false;
		foreach(other, keys)
			if (strcmp(strVal(lfirst(other)), set->name) == 0)
				return false;
		if (set->indirection == NIL && is_kept_column(query, set->name))
			continue;
		sets_checked = sets_checked || is_named(target->unique_columns, set->name) ||
			is_named(target->exclusion_columns, set->name) || is_named(target->key_sources, set->name);
		sets_referenced = sets_referenced || is_named(target->referenced, set->name);
	}
	target->is_checked = sets_checked || sets_referenced;
	target->is_assigned = sets_referenced;
	return true;
}

static bool
is_kept_column(Query *query, const char *name)
{
	ListCell   *cell;

	foreach(cell, query->targetList)
	{
		TargetEntry *entry = lfirst_node(TargetEntry, cell);
		Var		   *value = (Var *) entry->expr;

		if (entry->resjunk || entry->resname == NULL || strcmp(entry->resname, name) != 0)
			continue;
		return IsA(value, Var) && value->varno == query->resultRelation && value->varattno == entry->resno &&
			value->varlevelsup == 0;
	}
	return false;
}

static bool
is_key_update_eligible(UpdateStmt *update, Query *query, WriteTarget *target)
{
	bool		sets_key = false;
	ListCell   *cell;

	if (target->is_merge || target->generated != NIL || has_user_triggers(target->data, false) ||
		(update->whereClause != NULL && IsA(update->whereClause, CurrentOfExpr)) || is_old_or_new(target->refname))
		return false;
	if (update->returningClause != NULL &&
		(update->returningClause->options != NIL ||
		 raw_expression_tree_walker((Node *) update->returningClause->exprs, names_old_or_new, NULL)))
		return false;
	foreach(cell, query->returningList)
		if (names_other_relations(query, (Node *) lfirst_node(TargetEntry, cell)->expr))
			return false;
	foreach(cell, update->targetList)
	{
		ResTarget  *set = lfirst_node(ResTarget, cell);

		if (set->val == NULL || set->indirection != NIL || IsA(set->val, SetToDefault) ||
			(IsA(set->val, MultiAssignRef) && !is_plain_multi_assignment((MultiAssignRef *) set->val)) ||
			(target->has_unvalidated_key && is_named(target->key_columns, set->name)))
			return false;
		sets_key = sets_key || is_named(target->keys, set->name);
	}
	return sets_key;
}

static bool
is_plain_multi_assignment(MultiAssignRef *multi)
{
	if (IsA(multi->source, SubLink))
		return ((SubLink *) multi->source)->subLinkType == EXPR_SUBLINK;
	return IsA(multi->source, RowExpr) && list_length(((RowExpr *) multi->source)->args) == multi->ncolumns &&
		!IsA(list_nth(((RowExpr *) multi->source)->args, multi->colno - 1), SetToDefault);
}

static bool
names_old_or_new(Node *node, void *context)
{
	if (node == NULL)
		return false;
	if (IsA(node, ColumnRef) && IsA(linitial(((ColumnRef *) node)->fields), String) &&
		is_old_or_new(strVal(linitial(((ColumnRef *) node)->fields))))
		return true;
	return raw_expression_tree_walker(node, names_old_or_new, context);
}

static bool
is_returning_eligible(ReturningClause *returning, Query *query, WriteTarget *target)
{
	int			entries = list_length(query->returningList);
	int			known = 0;
	int			unknown = 0;
	int			position = 0;
	ListCell   *cell;

	target->star_joined = NIL;
	if (returning == NULL)
		return true;
	if (returning->options != NIL)
		return false;
	foreach(cell, returning->exprs)
	{
		int			size = returning_size(lfirst_node(ResTarget, cell)->val, target);

		if (size == -2)
			return false;
		if (size == -1)
			unknown++;
		else
			known += size;
	}
	if (unknown > 1 || known > entries || (unknown == 0 && known != entries))
		return false;
	foreach(cell, returning->exprs)
	{
		ResTarget  *item = lfirst_node(ResTarget, cell);
		int			size = returning_size(item->val, target);

		if (size == -1)
			size = entries - known;
		if (!is_returning_item_eligible(item, query, list_copy_head(list_copy_tail(query->returningList, position), size), target))
			return false;
		position += size;
	}
	return true;
}

static int
returning_size(Node *value, WriteTarget *target)
{
	ColumnRef  *ref = IsA(value, ColumnRef) ? (ColumnRef *) value : NULL;
	const char *first;

	if (ref == NULL || !IsA(llast(ref->fields), A_Star))
		return 1;
	if (list_length(ref->fields) == 1)
		return -1;
	if (list_length(ref->fields) != 2 || !IsA(linitial(ref->fields), String))
		return -2;
	first = strVal(linitial(ref->fields));
	if (strcmp(first, target->refname) == 0)
		return list_length(target->columns);
	if (is_old_or_new(first))
		return is_old_or_new(target->refname) ? -2 : list_length(target->columns);
	return -1;
}

static bool
is_returning_item_eligible(ResTarget *item, Query *query, List *entries, WriteTarget *target)
{
	ColumnRef  *ref = IsA(item->val, ColumnRef) ? (ColumnRef *) item->val : NULL;
	JoinedRefs	refs = {target, 0, false, false};
	TargetEntry *entry;

	if (ref != NULL && IsA(llast(ref->fields), A_Star))
	{
		if (list_length(ref->fields) == 2 && returning_size(item->val, target) != -1)
			return true;
		if (list_length(ref->fields) == 2)
			return star_joined_refs(query, entries, target);
		if (list_length(entries) < list_length(target->columns))
			return false;
		for (int i = 0; i < list_length(target->columns); i++)
		{
			Var		   *var = (Var *) list_nth_node(TargetEntry, entries, i)->expr;

			if (!IsA(var, Var) || var->varlevelsup != 0 || var->varno != query->resultRelation)
				return false;
		}
		return star_joined_refs(query, list_copy_tail(entries, list_length(target->columns)), target);
	}
	if (has_unmapped_old_or_new(item->val, target))
		return false;
	find_joined_refs(item->val, &refs);
	entry = linitial_node(TargetEntry, entries);
	if (refs.is_unsupported || (refs.count > 0) != names_other_relations(query, (Node *) entry->expr))
		return false;
	return refs.count == 0 || (!checkExprHasSubLink((Node *) entry->expr) && !is_old_or_new(target->refname));
}

static bool
star_joined_refs(Query *query, List *entries, WriteTarget *target)
{
	ListCell   *cell;

	if (entries != NIL && is_old_or_new(target->refname))
		return false;
	foreach(cell, entries)
	{
		TargetEntry *entry = lfirst_node(TargetEntry, cell);
		Var		   *var = IsA(entry->expr, Var) ? (Var *) entry->expr : NULL;
		Index		varno;
		AttrNumber	attno;
		RangeTblEntry *rte;

		if (var == NULL || var->varlevelsup != 0 || var->varno == query->resultRelation)
			return false;
		varno = var->varnosyn != 0 ? var->varnosyn : var->varno;
		attno = var->varnosyn != 0 ? var->varattnosyn : var->varattno;
		rte = rt_fetch(varno, query->rtable);
		if (attno <= 0 || attno > list_length(rte->eref->colnames) ||
			((rte->rtekind == RTE_JOIN || rte->rtekind == RTE_SUBQUERY) && rte->alias == NULL))
			return false;
		target->star_joined = lappend(target->star_joined,
									  column_ref(rte->eref->aliasname, strVal(list_nth(rte->eref->colnames, attno - 1))));
	}
	return true;
}

static bool
find_joined_refs(Node *node, void *context)
{
	JoinedRefs *refs = (JoinedRefs *) context;
	WriteTarget *target = refs->target;
	ColumnRef  *ref;
	const char *first;
	bool		is_joined;

	if (node == NULL || IsA(node, SubLink))
		return false;
	if (!IsA(node, ColumnRef))
		return raw_expression_tree_walker(node, find_joined_refs, context);
	ref = (ColumnRef *) node;
	first = IsA(linitial(ref->fields), String) ? strVal(linitial(ref->fields)) : NULL;
	if (first == NULL)
	{
		refs->is_unsupported = true;
		return false;
	}
	if (strcmp(first, target->refname) == 0 || (is_old_or_new(first) && list_length(ref->fields) > 1))
		return false;
	if (list_length(ref->fields) == 1)
		is_joined = !is_named(target->columns, first);
	else if (list_length(ref->fields) == 2 && IsA(lsecond(ref->fields), String) && !is_named(target->columns, first))
		is_joined = true;
	else
	{
		refs->is_unsupported = true;
		return false;
	}
	if (is_joined)
	{
		refs->count++;
		if (refs->is_marking)
			joined_mark(target, ref);
	}
	return false;
}

static bool
has_unmapped_old_or_new(Node *node, void *context)
{
	WriteTarget *target = (WriteTarget *) context;

	if (node == NULL)
		return false;
	if (IsA(node, ColumnRef))
	{
		ColumnRef  *ref = (ColumnRef *) node;
		Node	   *first = linitial(ref->fields);

		if (!IsA(first, String) || !is_old_or_new(strVal(first)))
			return false;
		return list_length(ref->fields) != 2 || !IsA(lsecond(ref->fields), String) || is_old_or_new(target->refname);
	}
	return raw_expression_tree_walker(node, has_unmapped_old_or_new, context);
}

static bool
is_old_or_new(const char *name)
{
	return strcmp(name, "old") == 0 || strcmp(name, "new") == 0;
}

static bool
qualify_columns(Node *node, void *context)
{
	WriteTarget *target = (WriteTarget *) context;

	if (node == NULL || IsA(node, SubLink))
		return false;
	if (IsA(node, ColumnRef))
	{
		ColumnRef  *ref = (ColumnRef *) node;
		ListCell   *cell;

		if (list_length(ref->fields) != 1 || !IsA(linitial(ref->fields), String))
			return false;
		foreach(cell, target->columns)
			if (strcmp(strVal(lfirst(cell)), strVal(linitial(ref->fields))) == 0)
				ref->fields = lcons(makeString(pstrdup(target->refname)), ref->fields);
		return false;
	}
	return raw_expression_tree_walker(node, qualify_columns, context);
}

static bool
is_own_rows_shape(UpdateStmt *update, WriteTarget *target)
{
	TupleDesc	desc = RelationGetDescr(target->data);
	TriggerDesc *triggers = target->data->trigdesc;

	if (target->is_merge || update->fromClause != NIL || update->withClause != NULL || update->returningClause != NULL ||
		target->key_columns != NIL || target->has_deferred_unique || target->referenced != NIL || target->exclusion_columns != NIL ||
		target->generated != NIL || target->is_assigned || target->has_unvalidated_key ||
		target->view->rd_rel->relrowsecurity || target->data->rd_rel->relrowsecurity)
		return false;
	if (triggers == NULL)
		return false;
	for (int i = 0; i < triggers->numtriggers; i++)
		if (strcmp(triggers->triggers[i].tgname, "rowbranch_book") != 0 &&
			!(target->unique_columns != NIL && (strcmp(triggers->triggers[i].tgname, "rowbranch_checks_insert") == 0 ||
												strcmp(triggers->triggers[i].tgname, "rowbranch_checks_update") == 0)))
			return false;
	for (int i = 0; i < desc->natts; i++)
	{
		Form_pg_attribute attr = TupleDescAttr(desc, i);

		if (!attr->attisdropped && (attr->attgenerated != '\0' || attr->attidentity != '\0'))
			return false;
	}
	foreach_node(ResTarget, set, update->targetList)
		if (set->indirection != NIL || set->val == NULL || IsA(set->val, MultiAssignRef) || IsA(set->val, SetToDefault))
			return false;
	if (holds_sublink(update->whereClause, NULL) || holds_sublink((Node *) update->targetList, NULL))
		return false;
	if (names_whole_row(update->whereClause, target->refname) || names_whole_row((Node *) update->targetList, target->refname))
		return false;
	return keyed_source(target, update->whereClause, NIL, NULL, NULL, UPDATE_MARKER) == NULL;
}

static bool
holds_sublink(Node *node, void *context)
{
	if (node == NULL)
		return false;
	if (IsA(node, SubLink))
		return true;
	return raw_expression_tree_walker(node, holds_sublink, context);
}

static bool
names_whole_row(Node *node, void *context)
{
	if (node == NULL)
		return false;
	if (IsA(node, ColumnRef))
	{
		List	   *fields = ((ColumnRef *) node)->fields;

		return IsA(llast(fields), A_Star) ||
			(list_length(fields) == 1 && strcmp(strVal(linitial(fields)), (const char *) context) == 0);
	}
	return raw_expression_tree_walker(node, names_whole_row, context);
}

static UpdateStmt *
update_of_own_rows(UpdateStmt *update, WriteTarget *target, bool is_main)
{
	UpdateStmt *own = makeNode(UpdateStmt);
	Node	   *own_rows = (Node *) makeA_Expr(AEXPR_OP, list_make2(makeString("pg_catalog"), makeString("=")),
											   (Node *) column_ref(target->refname, "rb_branch"), target_value("layer"), -1);
	List	   *quals = list_make2(own_rows, not_dead(target));

	own->relation = makeRangeVar("rowbranch", pstrdup(RelationGetRelationName(target->data)), -1);
	own->relation->alias = makeAlias(target->refname, NIL);
	own->targetList = lappend(copyObject(update->targetList), res_target("rb_seq", target_value("seq")));
	if (update->whereClause != NULL)
		quals = lappend(quals, copyObject(update->whereClause));
	if (is_main)
	{
		Node	   *within = (Node *) makeFuncCall(list_make2(makeString("rowbranch"), makeString("branch_id_within")),
												   list_make1(typed_const("1", "int4")), COERCE_EXPLICIT_CALL, -1);

		quals = lcons(makeA_Expr(AEXPR_OP, list_make2(makeString("pg_catalog"), makeString("=")), target_value("layer"),
								 within, -1), quals);
		target->where = update->whereClause;
		target->from = NIL;
		target->is_delete = false;
		target->assignments = assignments_of(update);
		own->withClause = makeNode(WithClause);
		own->withClause->ctes = list_make1(rowbranch_target_cte(target->data, false, target->is_checked, UPDATE_MARKER, NULL));
		own->withClause->location = -1;
	}
	else
	{
		own->returningClause = makeNode(ReturningClause);
		own->returningClause->exprs = list_make1(res_target(NULL, typed_const("1", "int4")));
	}
	own->whereClause = (Node *) makeBoolExpr(AND_EXPR, quals, -1);
	return own;
}

static RangeSubselect *
inherited_rows(WriteTarget *target)
{
	RangeSubselect *subselect = makeNode(RangeSubselect);
	SelectStmt *select = makeNode(SelectStmt);
	ColumnRef  *star = makeNode(ColumnRef);

	star->fields = list_make1(makeNode(A_Star));
	star->location = -1;
	select->targetList = list_make1(res_target(NULL, (Node *) star));
	select->fromClause = list_make1(view_range(target, INHERITED_ALIAS));
	subselect->subquery = (Node *) select;
	subselect->alias = makeAlias(target->refname, NIL);
	return subselect;
}

static InsertStmt *
insert_of_update(UpdateStmt *update, WriteTarget *target)
{
	InsertStmt *insert = insert_skeleton(target);
	SelectStmt *source = makeNode(SelectStmt);
	List	   *assignments = assignments_of(update);
	List	   *set = NIL;
	List	   *joined = NIL;
	ListCell   *cell;
	ListCell   *written;

	target->where = update->whereClause;
	target->from = update->fromClause;
	target->is_delete = false;
	target->assignments = assignments;
	foreach(cell, target->columns)
	{
		const char *name = strVal(lfirst(cell));
		Node	   *value = (Node *) column_ref(target->refname, name);
		ListCell   *item;

		if (is_named(target->generated, name))
			continue;
		foreach(item, assignments)
			if (strcmp(lfirst_node(ResTarget, item)->name, name) == 0)
				value = lfirst_node(ResTarget, item)->indirection != NIL ? (Node *) column_ref(ASSIGNED_MARK, name) :
					assigned_value(target, name, copyObject(lfirst_node(ResTarget, item)->val));
		source->targetList = lappend(source->targetList, res_target(NULL, value));
	}
	source->targetList = lappend(source->targetList, res_target(NULL, typed_const("false", "bool")));
	forboth(cell, assignments, written, update->targetList)
	{
		ResTarget  *assignment = lfirst_node(ResTarget, cell);
		Node	   *value = copyObject(assignment->val);
		Node	   *original = lfirst_node(ResTarget, written)->val;

		if (IsA(original, MultiAssignRef) && IsA(((MultiAssignRef *) original)->source, SubLink) &&
			!list_member(target->joined_sets, makeString(assignment->name)))
			value = copyObject(original);
		else if (is_default_mark(value) && is_named(target->generated, assignment->name))
		{
			value = (Node *) makeNode(SetToDefault);
			((SetToDefault *) value)->location = -1;
		}
		else if (is_default_mark(value))
			value = (Node *) column_ref("excluded", assignment->name);
		else if (list_member(target->joined_sets, makeString(assignment->name)))
		{
			joined = lappend(joined, indirect(res_target(assignment->name, assigned_value(target, assignment->name, value)),
											  assignment));
			continue;
		}
		set = lappend(set, indirect(res_target(assignment->name, value), assignment));
	}
	set = list_concat(set, joined_assignments(joined, update->whereClause, update->fromClause, target));
	finish_insert(insert, source, set, update->whereClause, returning_of(update->returningClause, target, false), target,
				  target->is_merge ? MERGE_UPDATE_MARKER : UPDATE_MARKER, update->fromClause, update->withClause);
	if (target->is_split)
		split_own_rows(insert, update, target);
	return insert;
}

static void
split_own_rows(InsertStmt *insert, UpdateStmt *update, WriteTarget *target)
{
	SelectStmt *source = castNode(SelectStmt, insert->selectStmt);
	CommonTableExpr *own = makeNode(CommonTableExpr);
	SelectStmt *rows = makeNode(SelectStmt);
	SelectStmt *counted = makeNode(SelectStmt);
	SubLink    *rows_link = makeNode(SubLink);
	SubLink    *counted_link = makeNode(SubLink);

	own->ctename = OWN_CTE;
	own->ctequery = (Node *) update_of_own_rows(update, target, false);
	own->location = -1;
	insert->withClause->ctes = lappend(insert->withClause->ctes, own);
	linitial(source->fromClause) = inherited_rows(target);
	rows->targetList = list_make1(res_target(NULL, (Node *) makeFuncCall(SystemFuncName("count"), NIL, COERCE_EXPLICIT_CALL, -1)));
	((FuncCall *) ((ResTarget *) linitial(rows->targetList))->val)->agg_star = true;
	rows->fromClause = list_make1(makeRangeVar(NULL, OWN_CTE, -1));
	rows_link->subLinkType = EXPR_SUBLINK;
	rows_link->subselect = (Node *) rows;
	rows_link->location = -1;
	counted->targetList = list_make1(res_target(NULL, (Node *) makeFuncCall(list_make2(makeString("rowbranch"),
																					  makeString("count_written")),
																		   list_make1(rows_link), COERCE_EXPLICIT_CALL, -1)));
	counted_link->subLinkType = EXPR_SUBLINK;
	counted_link->subselect = (Node *) counted;
	counted_link->location = -1;
	source->whereClause = (Node *) makeBoolExpr(AND_EXPR,
												list_make2(source->whereClause,
														   makeA_Expr(AEXPR_OP, list_make2(makeString("pg_catalog"), makeString(">=")),
																	  (Node *) counted_link, typed_const("0", "int8"), -1)),
												-1);
}

static List *
joined_assignments(List *joined, Node *where, List *from, WriteTarget *target)
{
	SubLink    *sublink = makeNode(SubLink);
	SelectStmt *select;
	List	   *values = NIL;
	List	   *set = NIL;
	ListCell   *cell;

	if (joined == NIL)
		return NIL;
	foreach(cell, joined)
		values = lappend(values, res_target(NULL, lfirst_node(ResTarget, cell)->val));
	select = joined_again(where, from, target, values);
	select->limitCount = typed_const("1", "int8");
	sublink->subLinkType = EXPR_SUBLINK;
	sublink->subselect = (Node *) select;
	sublink->location = -1;
	foreach(cell, joined)
	{
		MultiAssignRef *ref = makeNode(MultiAssignRef);

		ref->source = (Node *) sublink;
		ref->colno = foreach_current_index(cell) + 1;
		ref->ncolumns = list_length(joined);
		set = lappend(set, indirect(res_target(lfirst_node(ResTarget, cell)->name, (Node *) ref), lfirst_node(ResTarget, cell)));
	}
	return set;
}

static List *
assignments_of(UpdateStmt *update)
{
	List	   *assignments = NIL;
	ListCell   *cell;

	foreach(cell, update->targetList)
	{
		ResTarget  *set = lfirst_node(ResTarget, cell);
		Node	   *value = set->val;
		MultiAssignRef *multi = IsA(value, MultiAssignRef) ? (MultiAssignRef *) value : NULL;

		if (multi != NULL && IsA(multi->source, RowExpr))
			value = list_nth(((RowExpr *) multi->source)->args, multi->colno - 1);
		else if (multi != NULL)
			value = multi_column_value((SubLink *) multi->source, multi->colno, multi->ncolumns);
		if (IsA(value, SetToDefault))
			value = (Node *) column_ref(DEFAULT_MARK, set->name);
		assignments = lappend(assignments, indirect(res_target(set->name, copyObject(value)), set));
	}
	return assignments;
}

static Node *
multi_column_value(SubLink *source, int colno, int ncolumns)
{
	SubLink    *sublink = makeNode(SubLink);
	SelectStmt *select = makeNode(SelectStmt);
	RangeSubselect *values = makeNode(RangeSubselect);
	List	   *names = NIL;

	for (int i = 1; i <= ncolumns; i++)
		names = lappend(names, makeString(psprintf("rowbranch_%d", i)));
	values->subquery = copyObject(source->subselect);
	values->alias = makeAlias(MULTI_ALIAS, names);
	select->targetList = list_make1(res_target(NULL, (Node *) column_ref(MULTI_ALIAS, psprintf("rowbranch_%d", colno))));
	select->fromClause = list_make1(values);
	sublink->subLinkType = EXPR_SUBLINK;
	sublink->subselect = (Node *) select;
	sublink->location = -1;
	return (Node *) sublink;
}

static bool
is_default_mark(Node *value)
{
	return IsA(value, ColumnRef) && list_length(((ColumnRef *) value)->fields) == 2 &&
		IsA(linitial(((ColumnRef *) value)->fields), String) &&
		strcmp(strVal(linitial(((ColumnRef *) value)->fields)), DEFAULT_MARK) == 0;
}

static ReturningClause *
returning_of(ReturningClause *returning, WriteTarget *target, bool is_delete)
{
	ReturningMap map = {target->refname, is_delete};
	ReturningClause *mapped;
	ListCell   *cell;

	if (returning == NULL)
		return NULL;
	mapped = makeNode(ReturningClause);
	foreach(cell, returning->exprs)
	{
		ResTarget  *item = lfirst_node(ResTarget, cell);
		ColumnRef  *ref = IsA(item->val, ColumnRef) ? (ColumnRef *) item->val : NULL;
		JoinedRefs	refs = {target, 0, false, true};
		ListCell   *column;

		if (ref == NULL || !IsA(llast(ref->fields), A_Star))
		{
			item = copyObject(item);
			if (item->name == NULL)
				item->name = FigureColname(item->val);
			find_joined_refs(item->val, &refs);
			map_old_and_new(item->val, &map);
			mapped->exprs = lappend(mapped->exprs, item);
			continue;
		}
		if (list_length(ref->fields) == 1 || returning_size(item->val, target) != -1)
		{
			foreach(column, target->columns)
			{
				ColumnRef  *expanded = column_ref(list_length(ref->fields) == 1 ? target->refname : strVal(linitial(ref->fields)),
												  strVal(lfirst(column)));

				map_old_and_new((Node *) expanded, &map);
				mapped->exprs = lappend(mapped->exprs, res_target(NULL, (Node *) expanded));
			}
		}
		if (list_length(ref->fields) == 1 || returning_size(item->val, target) == -1)
		{
			foreach(column, target->star_joined)
				mapped->exprs = lappend(mapped->exprs, res_target(strVal(llast(lfirst_node(ColumnRef, column)->fields)),
																  (Node *) joined_mark(target, copyObject(lfirst(column)))));
		}
	}
	return mapped;
}

static ColumnRef *
joined_mark(WriteTarget *target, ColumnRef *ref)
{
	target->joined_refs = lappend(target->joined_refs, copyObject(ref));
	ref->fields = list_make2(makeString(JOINED_MARK), makeString(psprintf("%d", list_length(target->joined_refs) - 1)));
	return ref;
}

static bool
map_old_and_new(Node *node, void *context)
{
	ReturningMap *map = (ReturningMap *) context;

	if (node == NULL)
		return false;
	if (IsA(node, ColumnRef))
	{
		ColumnRef  *ref = (ColumnRef *) node;
		const char *first = IsA(linitial(ref->fields), String) ? strVal(linitial(ref->fields)) : NULL;
		const char *replacement = NULL;

		if (first == NULL || list_length(ref->fields) != 2 || !IsA(lsecond(ref->fields), String) ||
			is_old_or_new(map->refname))
			return false;
		if (strcmp(first, "old") == 0)
			replacement = map->is_delete ? DELETED_MARK : OLD_MARK;
		else if (strcmp(first, "new") == 0 && map->is_delete)
			replacement = NULL_MARK;
		if (replacement != NULL)
			ref->fields = list_make2(makeString(pstrdup(replacement)), lsecond(ref->fields));
		return false;
	}
	return raw_expression_tree_walker(node, map_old_and_new, context);
}

static InsertStmt *
insert_of_key_update(UpdateStmt *update, WriteTarget *target)
{
	InsertStmt *moved = insert_skeleton(target);
	InsertStmt *insert = makeNode(InsertStmt);
	SelectStmt *source = makeNode(SelectStmt);
	SelectStmt *rows = makeNode(SelectStmt);
	ReturningClause *computed = makeNode(ReturningClause);
	CommonTableExpr *cte = makeNode(CommonTableExpr);
	ListCell   *cell;

	target->where = update->whereClause;
	target->from = update->fromClause;
	target->is_delete = true;
	target->assignments = assignments_of(update);
	foreach(cell, target->assignments)
		if (is_named(target->joined_sets, lfirst_node(ResTarget, cell)->name))
			lfirst_node(ResTarget, cell)->val = joined_value(target, lfirst_node(ResTarget, cell)->val);
	foreach(cell, target->columns)
	{
		const char *name = strVal(lfirst(cell));
		Node	   *value = (Node *) column_ref(target->refname, name);
		ListCell   *item;

		foreach(item, update->targetList)
			if (strcmp(lfirst_node(ResTarget, item)->name, name) == 0)
				value = (Node *) column_ref(ASSIGNED_MARK, name);
		source->targetList = lappend(source->targetList, res_target(NULL, (Node *) column_ref(target->refname, name)));
		computed->exprs = lappend(computed->exprs, res_target(name, value));
		rows->targetList = lappend(rows->targetList, res_target(NULL, (Node *) column_ref(MOVED_CTE, name)));
		insert->cols = lappend(insert->cols, res_target(name, NULL));
	}
	if (!has_storage_rows(target->data))
	{
		RowExpr    *was = makeNode(RowExpr);
		char	   *from_name = MOVED_FROM;

		while (is_named(target->columns, from_name))
			from_name = psprintf("%s_", from_name);
		foreach(cell, target->columns)
			was->args = lappend(was->args, column_ref(target->refname, strVal(lfirst(cell))));
		was->row_format = COERCE_IMPLICIT_CAST;
		was->location = -1;
		computed->exprs = lappend(computed->exprs,
								  res_target(from_name, (Node *) makeFuncCall(list_make2(makeString("rowbranch"), makeString("key_moved")),
																			  list_make2(typed_const(psprintf("%u", RelationGetRelid(target->view)), "oid"), was),
																			  COERCE_IMPLICIT_CAST, -1)));
		rows->whereClause = (Node *) column_ref(MOVED_CTE, from_name);
	}
	computed->options = list_make2(returning_option(RETURNING_OPTION_OLD, MOVED_OLD),
								   returning_option(RETURNING_OPTION_NEW, MOVED_NEW));
	source->targetList = lappend(source->targetList, res_target(NULL, removal_mark(target)));
	finish_insert(moved, source, removal_set(target), update->whereClause,
				  computed, target, KEY_MARKER, update->fromClause, update->withClause);
	cte->ctename = MOVED_CTE;
	cte->ctematerialized = CTEMaterializeDefault;
	cte->ctequery = (Node *) moved;
	cte->location = -1;
	insert->withClause = moved->withClause;
	insert->withClause->ctes = lappend(insert->withClause->ctes, cte);
	moved->withClause = NULL;
	rows->fromClause = list_make1(makeRangeVar(NULL, MOVED_CTE, -1));
	insert->relation = makeRangeVar(get_namespace_name(RelationGetNamespace(target->view)),
									pstrdup(RelationGetRelationName(target->view)), -1);
	insert->relation->alias = makeAlias(target->refname, NIL);
	insert->selectStmt = (Node *) rows;
	insert->returningClause = copyObject(update->returningClause);
	insert->override = OVERRIDING_NOT_SET;
	return insert;
}

static ReturningOption *
returning_option(ReturningOptionKind option, const char *alias)
{
	ReturningOption *named = makeNode(ReturningOption);

	named->option = option;
	named->value = pstrdup(alias);
	named->location = -1;
	return named;
}

static InsertStmt *
insert_of_delete(DeleteStmt *delete, WriteTarget *target)
{
	InsertStmt *insert = insert_skeleton(target);
	SelectStmt *source = makeNode(SelectStmt);
	List	   *set = removal_set(target);
	ListCell   *cell;

	target->where = delete->whereClause;
	target->from = delete->usingClause;
	target->is_delete = true;
	foreach(cell, target->columns)
		if (!is_named(target->generated, strVal(lfirst(cell))))
			source->targetList = lappend(source->targetList, res_target(NULL, dead_value(target, strVal(lfirst(cell)))));
	foreach(cell, target->columns)
		if (!is_named(target->generated, strVal(lfirst(cell))) &&
			rowbranch_is_unvalidated_not_null(target->data, strVal(lfirst(cell))))
			set = lappend(set, res_target(strVal(lfirst(cell)), (Node *) column_ref("excluded", strVal(lfirst(cell)))));
	source->targetList = lappend(source->targetList, res_target(NULL, removal_mark(target)));
	finish_insert(insert, source, set,
				  delete->whereClause, returning_of(delete->returningClause, target, true), target,
				  target->is_merge ? MERGE_DELETE_MARKER : DELETE_MARKER, delete->usingClause, delete->withClause);
	return insert;
}

static Node *
dead_value(WriteTarget *target, const char *column)
{
	Node	   *value = (Node *) column_ref(target->refname, column);
	Oid			data = RelationGetRelid(target->data);

	if (!rowbranch_is_unvalidated_not_null(target->data, column))
		return value;
	return (Node *) makeFuncCall(list_make2(makeString("rowbranch"), makeString("stand_in")),
								 list_make3(value, typed_const(psprintf("%u", data), "oid"), typed_const(column, "name")),
								 COERCE_EXPLICIT_CALL, -1);
}

static Node *
removal_mark(WriteTarget *target)
{
	List	   *args;
	ListCell   *cell;

	if (rowbranch_is_on_main())
		return referenced_removal_mark(target);
	args = list_make2(typed_const(psprintf("%u", RelationGetRelid(target->data)), "oid"), target_value("layer"));
	foreach(cell, target->keys)
		args = lappend(args, column_ref(target->refname, strVal(lfirst(cell))));
	return (Node *) makeBoolExpr(AND_EXPR,
								 list_make2(makeFuncCall(list_make2(makeString("rowbranch"), makeString("hold_removed_row")), args,
														 COERCE_EXPLICIT_CALL, -1),
											referenced_removal_mark(target)),
								 -1);
}

static Node *
referenced_removal_mark(WriteTarget *target)
{
	TupleDesc	desc = RelationGetDescr(target->data);
	char	   *function = psprintf("removed_%s", RelationGetRelationName(target->data) + strlen("data_"));
	List	   *args = list_make2(typed_const(psprintf("%u", RelationGetRelid(target->data)), "oid"), target_value("layer"));
	Oid			types[FUNC_MAX_ARGS] = {OIDOID, INT4OID};
	int			count = 2;

	for (int i = 0; i < desc->natts && count < FUNC_MAX_ARGS; i++)
	{
		Form_pg_attribute attr = TupleDescAttr(desc, i);

		if (attr->attisdropped || !is_named(target->referenced, NameStr(attr->attname)))
			continue;
		args = lappend(args, column_ref(target->refname, NameStr(attr->attname)));
		types[count++] = attr->atttypid;
	}
	if (target->referenced == NIL ||
		!SearchSysCacheExists3(PROCNAMEARGSNSP, CStringGetDatum(function), PointerGetDatum(buildoidvector(types, count)),
							   ObjectIdGetDatum(RelationGetNamespace(target->data))))
		return typed_const("true", "bool");
	return (Node *) makeFuncCall(list_make2(makeString("rowbranch"), makeString(function)), args, COERCE_EXPLICIT_CALL, -1);
}

static List *
removal_set(WriteTarget *target)
{
	return list_make2(res_target("rb_dead", typed_const("true", "bool")),
					  res_target("rb_branch", (Node *) column_ref(target->refname, "rb_branch")));
}

static InsertStmt *
insert_skeleton(WriteTarget *target)
{
	InsertStmt *insert = makeNode(InsertStmt);
	ListCell   *cell;

	insert->relation = makeRangeVar("rowbranch", pstrdup(RelationGetRelationName(target->data)), -1);
	insert->relation->alias = makeAlias(target->refname, NIL);
	foreach(cell, target->columns)
		if (!is_named(target->generated, strVal(lfirst(cell))))
			insert->cols = lappend(insert->cols, res_target(strVal(lfirst(cell)), NULL));
	insert->cols = lappend(insert->cols, res_target("rb_dead", NULL));
	insert->cols = lappend(insert->cols, res_target("rb_branch", NULL));
	insert->cols = lappend(insert->cols, res_target("rb_seq", NULL));
	insert->override = OVERRIDING_NOT_SET;
	return insert;
}

static void
finish_insert(InsertStmt *insert, SelectStmt *source, List *set, Node *where, ReturningClause *returning,
			  WriteTarget *target, const char *marker, List *from, WithClause *with)
{
	OnConflictClause *conflict = makeNode(OnConflictClause);
	InferClause *infer = makeNode(InferClause);
	RangeFunction *keyed = keyed_source(target, where, from, returning, with, marker);
	Node	   *gate;
	Node	   *recheck = where;
	ListCell   *cell;

	target->is_keyed = keyed != NULL;
	gate = (Node *) makeA_Expr(AEXPR_OP, list_make2(makeString("pg_catalog"), makeString(">")),
							   keyed != NULL ? (Node *) column_ref(TARGET_CTE, "rb_branch") : target_value("layer"),
							   typed_const("0", "int4"), -1);
	insert->withClause = makeNode(WithClause);
	insert->withClause->ctes = list_make1(rowbranch_target_cte(target->data, false, target->is_checked, marker, NULL));
	if (target->is_assigned)
		mark_assigned(linitial_node(CommonTableExpr, insert->withClause->ctes));
	insert->withClause->location = -1;
	if (with != NULL)
	{
		insert->withClause->ctes = list_concat(insert->withClause->ctes, copyObject(with->ctes));
		insert->withClause->recursive = with->recursive;
	}

	source->targetList = lappend(source->targetList,
								 res_target(NULL, keyed != NULL ? (Node *) column_ref(TARGET_CTE, "rb_branch") : target_value("layer")));
	source->targetList = lappend(source->targetList,
								 res_target(NULL, keyed != NULL ? (Node *) column_ref(TARGET_CTE, "rb_seq") : target_value("seq")));
	source->fromClause = keyed != NULL ? list_make2(target_range(), keyed) :
		lcons(view_range(target, target->refname), copyObject(from));
	source->whereClause = where ? (Node *) makeBoolExpr(AND_EXPR, list_make2(gate, copyObject(where)), -1) : gate;
	if (from != NIL && !target->is_merge)
		foreach(cell, target->keys)
			source->distinctClause = lappend(source->distinctClause, column_ref(target->refname, strVal(lfirst(cell))));
	if (from != NIL && where != NULL)
		recheck = paired_again(where, from, target);
	insert->selectStmt = (Node *) source;

	infer->indexElems = NIL;
	infer->location = -1;
	{
		IndexElem  *elem = makeNode(IndexElem);

		elem->name = "rb_branch";
		elem->ordering = SORTBY_DEFAULT;
		elem->nulls_ordering = SORTBY_NULLS_DEFAULT;
		infer->indexElems = lappend(infer->indexElems, elem);
	}
	foreach(cell, target->keys)
	{
		IndexElem  *elem = makeNode(IndexElem);

		elem->name = strVal(lfirst(cell));
		elem->ordering = SORTBY_DEFAULT;
		elem->nulls_ordering = SORTBY_NULLS_DEFAULT;
		infer->indexElems = lappend(infer->indexElems, elem);
	}
	conflict->action = ONCONFLICT_UPDATE;
	conflict->infer = infer;
	conflict->targetList = lappend(set, res_target("rb_seq", target->is_keyed ? (Node *) column_ref("excluded", "rb_seq") :
												   target_value("seq")));
	conflict->whereClause = recheck ? (Node *) makeBoolExpr(AND_EXPR, list_make2(not_dead(target), copyObject(recheck)), -1)
		: not_dead(target);
	conflict->location = -1;
	insert->onConflictClause = conflict;
	insert->returningClause = returning;
}

static RangeFunction *
keyed_source(WriteTarget *target, Node *where, List *from, ReturningClause *returning, WithClause *with, const char *marker)
{
	A_Const    *row = makeNode(A_Const);
	RangeFunction *function;
	Form_pg_attribute key;
	Node	   *value;

	if (marker == NULL || (strcmp(marker, UPDATE_MARKER) != 0 && strcmp(marker, DELETE_MARKER) != 0) || target->is_merge ||
		from != NIL || with != NULL || returning != NULL || list_length(target->keys) != 1 || target->key_columns != NIL ||
		target->unique_columns != NIL || target->exclusion_columns != NIL || target->generated != NIL ||
		target->view->rd_rel->relrowsecurity || target->data->rd_rel->relrowsecurity)
		return NULL;
	key = TupleDescAttr(RelationGetDescr(target->data), get_attnum(RelationGetRelid(target->data), strVal(linitial(target->keys))) - 1);
	value = key_constant(target, where, key->atttypid);
	if (value == NULL)
		return NULL;
	row->isnull = true;
	row->location = -1;
	function = makeNode(RangeFunction);
	function->functions = list_make1(list_make2(makeFuncCall(list_make2(makeString("rowbranch"), makeString("keyed_row")),
															  list_make3(cast_to((Node *) row, target->view->rd_rel->reltype),
																		 cast_to(value, key->atttypid),
																		 column_ref(TARGET_CTE, "rb_branch")),
															  COERCE_EXPLICIT_CALL, -1), NIL));
	function->alias = makeAlias(target->refname, NIL);
	function->lateral = true;
	return function;
}

static RangeVar *
target_range(void)
{
	RangeVar   *range = makeRangeVar(NULL, TARGET_CTE, -1);

	range->alias = makeAlias(TARGET_CTE, list_make2(makeString("rb_branch"), makeString("rb_seq")));
	return range;
}

static Node *
key_constant(WriteTarget *target, Node *where, Oid type)
{
	A_Expr	   *equal = (A_Expr *) where;
	Node	   *value;

	if (where == NULL || !IsA(where, A_Expr) || equal->kind != AEXPR_OP || list_length(equal->name) != 1 ||
		strcmp(strVal(linitial(equal->name)), "=") != 0)
		return NULL;
	if (names_key(target, equal->lexpr))
		value = equal->rexpr;
	else if (names_key(target, equal->rexpr))
		value = equal->lexpr;
	else
		return NULL;
	if (value == NULL || !IsA(value, A_Const) || ((A_Const *) value)->isnull)
		return NULL;
	if (IsA(&((A_Const *) value)->val, Integer))
		return type == INT4OID || type == INT8OID ? copyObject(value) : NULL;
	return IsA(&((A_Const *) value)->val, String) ? copyObject(value) : NULL;
}

static bool
names_key(WriteTarget *target, Node *node)
{
	ColumnRef  *ref = (ColumnRef *) node;
	const char *key = strVal(linitial(target->keys));

	if (node == NULL || !IsA(node, ColumnRef))
		return false;
	if (list_length(ref->fields) == 1)
		return IsA(linitial(ref->fields), String) && strcmp(strVal(linitial(ref->fields)), key) == 0;
	return list_length(ref->fields) == 2 && IsA(linitial(ref->fields), String) && IsA(lsecond(ref->fields), String) &&
		strcmp(strVal(linitial(ref->fields)), target->refname) == 0 && strcmp(strVal(lsecond(ref->fields)), key) == 0;
}

static Node *
cast_to(Node *value, Oid type)
{
	TypeCast   *cast = makeNode(TypeCast);

	cast->arg = value;
	cast->typeName = makeTypeNameFromOid(type, -1);
	cast->location = -1;
	return (Node *) cast;
}

static void
add_view_entry(Query *rewritten, Relation view)
{
	ListCell   *cell;

	foreach(cell, rewritten->rtable)
	{
		RangeTblEntry *rte = lfirst_node(RangeTblEntry, cell);
		ParseState *pstate;

		if (rte->rtekind != RTE_SUBQUERY || rte->subquery == NULL)
			continue;
		pstate = make_parsestate(NULL);
		pstate->p_rtable = rte->subquery->rtable;
		pstate->p_rteperminfos = rte->subquery->rteperminfos;
		addRangeTableEntryForRelation(pstate, view, AccessShareLock, NULL, false, false);
		rte->subquery->rtable = pstate->p_rtable;
		rte->subquery->rteperminfos = pstate->p_rteperminfos;
		free_parsestate(pstate);
		return;
	}
}

static Node *
paired_again(Node *where, List *from, WriteTarget *target)
{
	SubLink    *paired = makeNode(SubLink);

	paired->subLinkType = EXISTS_SUBLINK;
	paired->subselect = (Node *) joined_again(where, from, target,
											  list_make1(res_target(NULL, typed_const("1", "int4"))));
	paired->location = -1;
	return (Node *) paired;
}

static SelectStmt *
joined_again(Node *where, List *from, WriteTarget *target, List *target_list)
{
	SelectStmt *before = makeNode(SelectStmt);
	SelectStmt *after = makeNode(SelectStmt);
	SelectStmt *key_select = makeNode(SelectStmt);
	RangeSubselect *key = makeNode(RangeSubselect);
	SubLink    *paired_before = makeNode(SubLink);
	List	   *same_key = NIL;
	ListCell   *cell;

	foreach(cell, target->keys)
	{
		char	   *name = psprintf("rowbranch_key_%d", foreach_current_index(cell) + 1);

		key_select->targetList = lappend(key_select->targetList,
										 res_target(name, (Node *) column_ref(target->refname, strVal(lfirst(cell)))));
		same_key = lappend(same_key, key_equal(target, strVal(lfirst(cell)), (Node *) column_ref(target->refname, strVal(lfirst(cell))),
											   (Node *) column_ref("rowbranch_key", name)));
	}
	key->subquery = (Node *) key_select;
	key->alias = makeAlias("rowbranch_key", NIL);
	after->targetList = target_list;
	after->fromClause = lappend(copyObject(from), key);
	if (where == NULL)
		return after;

	before->targetList = list_make1(res_target(NULL, (Node *) column_ref(PAIRED_MARK, target->refname)));
	before->fromClause = list_make1(view_range(target, target->refname));
	before->whereClause = (Node *) makeBoolExpr(AND_EXPR, lappend(same_key, copyObject(where)), -1);
	paired_before->subLinkType = EXISTS_SUBLINK;
	paired_before->subselect = (Node *) before;
	paired_before->location = -1;
	after->whereClause = (Node *) makeBoolExpr(AND_EXPR, list_make2(copyObject(where), paired_before), -1);
	return after;
}

static Node *
joined_value(WriteTarget *target, Node *value)
{
	SubLink    *sublink = makeNode(SubLink);
	SelectStmt *select = joined_again(target->where, target->from, target, list_make1(res_target(NULL, copyObject(value))));

	if (target->where != NULL && !target->is_delete)
		select->fromClause = lappend(select->fromClause, row_before(target));
	select->limitCount = typed_const("1", "int8");
	sublink->subLinkType = EXPR_SUBLINK;
	sublink->subselect = (Node *) select;
	sublink->location = -1;
	return (Node *) sublink;
}

static RangeSubselect *
row_before(WriteTarget *target)
{
	SelectStmt *locked = makeNode(SelectStmt);
	SelectStmt *inherited = makeNode(SelectStmt);
	SelectStmt *either = makeNode(SelectStmt);
	RangeSubselect *before = makeNode(RangeSubselect);
	NullTest   *has_old = makeNode(NullTest);
	List	   *same_key = NIL;
	ListCell   *cell;

	foreach(cell, target->columns)
	{
		const char *name = strVal(lfirst(cell));

		locked->targetList = lappend(locked->targetList, res_target(name, (Node *) column_ref("old", name)));
		inherited->targetList = lappend(inherited->targetList, res_target(name, (Node *) column_ref(BEFORE_ALIAS, name)));
	}
	foreach(cell, target->keys)
		same_key = lappend(same_key, key_equal(target, strVal(lfirst(cell)), (Node *) column_ref(BEFORE_ALIAS, strVal(lfirst(cell))),
											   (Node *) column_ref(target->refname, strVal(lfirst(cell)))));
	has_old->arg = (Expr *) column_ref("old", "rb_branch");
	has_old->nulltesttype = IS_NOT_NULL;
	has_old->location = -1;
	locked->whereClause = (Node *) has_old;
	has_old = copyObject(has_old);
	has_old->nulltesttype = IS_NULL;
	inherited->fromClause = list_make1(view_range(target, BEFORE_ALIAS));
	inherited->whereClause = (Node *) makeBoolExpr(AND_EXPR, lappend(same_key, has_old), -1);
	either->op = SETOP_UNION;
	either->all = true;
	either->larg = locked;
	either->rarg = inherited;
	before->subquery = (Node *) either;
	before->alias = makeAlias(target->refname, NIL);
	return before;
}

static RangeVar *
view_range(WriteTarget *target, const char *alias)
{
	RangeVar   *view = makeRangeVar(get_namespace_name(RelationGetNamespace(target->view)),
									pstrdup(RelationGetRelationName(target->view)), -1);

	view->alias = makeAlias(alias, NIL);
	view->inh = true;
	return view;
}

CommonTableExpr *
rowbranch_target_cte(Relation data, bool is_upsert, bool is_checked, const char *marker, const char *skips)
{
	SelectStmt *target_select = makeNode(SelectStmt);
	RangeFunction *function = makeNode(RangeFunction);
	CommonTableExpr *cte = makeNode(CommonTableExpr);
	ColumnRef  *star = makeNode(ColumnRef);
	TypeCast   *no_skips = makeNode(TypeCast);
	A_Const    *none = makeNode(A_Const);
	FuncCall   *call;

	none->isnull = true;
	none->location = -1;
	no_skips->arg = (Node *) none;
	no_skips->typeName = makeTypeNameFromNameList(list_make2(makeString("pg_catalog"), makeString("text")));
	no_skips->location = -1;
	call = makeFuncCall(list_make2(makeString("rowbranch"), makeString("write_target")),
						list_make3(typed_const(psprintf("%u", RelationGetRelid(data)), "oid"),
								   typed_const(is_upsert ? "true" : "false", "bool"),
								   typed_const(is_checked || (marker != NULL && (strcmp(marker, DELETE_MARKER) == 0 ||
																				 strcmp(marker, MERGE_DELETE_MARKER) == 0)) ? "true" : "false", "bool")),
						COERCE_EXPLICIT_CALL, -1);
	call->args = lappend(call->args, skips != NULL ? typed_const(skips, "text") : (Node *) no_skips);
	call->args = lappend(call->args, typed_const("false", "bool"));
	function->functions = list_make1(list_make2(call, NIL));
	if (marker != NULL)
		function->alias = makeAlias(marker, NIL);
	star->fields = list_make1(makeNode(A_Star));
	star->location = -1;
	target_select->targetList = list_make1(res_target(NULL, (Node *) star));
	target_select->fromClause = list_make1(function);
	cte->ctename = TARGET_CTE;
	cte->ctematerialized = CTEMaterializeAlways;
	cte->ctequery = (Node *) target_select;
	cte->location = -1;
	return cte;
}

static void
mark_assigned(CommonTableExpr *cte)
{
	RangeFunction *function = linitial_node(RangeFunction, castNode(SelectStmt, cte->ctequery)->fromClause);
	FuncCall   *call = linitial_node(FuncCall, (List *) linitial(function->functions));

	llast(call->args) = typed_const("true", "bool");
}

static Node *
assigned_value(WriteTarget *target, const char *name, Node *value)
{
	TupleDesc	desc = RelationGetDescr(target->data);

	if (!IsA(value, RowExpr))
		return value;
	for (int i = 0; i < desc->natts; i++)
	{
		Form_pg_attribute attr = TupleDescAttr(desc, i);
		TypeCast   *cast;

		if (attr->attisdropped || strcmp(NameStr(attr->attname), name) != 0 || !ISCOMPLEX(attr->atttypid))
			continue;
		cast = makeNode(TypeCast);
		cast->arg = value;
		cast->typeName = makeTypeNameFromOid(attr->atttypid, attr->atttypmod);
		cast->location = -1;
		return (Node *) cast;
	}
	return value;
}

Node *
rowbranch_target_value(const char *field)
{
	return target_value(field);
}

static Node *
target_value(const char *field)
{
	SubLink    *sublink = makeNode(SubLink);
	SelectStmt *select = makeNode(SelectStmt);

	select->targetList = list_make1(res_target(NULL, (Node *) column_ref(TARGET_CTE, field)));
	select->fromClause = list_make1(makeRangeVar(NULL, TARGET_CTE, -1));
	sublink->subLinkType = EXPR_SUBLINK;
	sublink->subselect = (Node *) select;
	sublink->location = -1;
	return (Node *) sublink;
}

static ColumnRef *
column_ref(const char *relation, const char *column)
{
	ColumnRef  *ref = makeNode(ColumnRef);

	ref->fields = list_make2(makeString(pstrdup(relation)), makeString(pstrdup(column)));
	ref->location = -1;
	return ref;
}

static Node *
key_equal(WriteTarget *target, const char *column, Node *left, Node *right)
{
	Oid			relid = RelationGetRelid(target->view);

	return rowbranch_equal_expr(get_atttype(relid, get_attnum(relid, column)), left, right);
}

static ResTarget *
res_target(const char *name, Node *value)
{
	ResTarget  *target = makeNode(ResTarget);

	target->name = name ? pstrdup(name) : NULL;
	target->val = value;
	target->location = -1;
	return target;
}

static ResTarget *
indirect(ResTarget *assignment, ResTarget *original)
{
	assignment->indirection = copyObject(original->indirection);
	assignment->location = original->location;
	return assignment;
}

static Node *
not_dead(WriteTarget *target)
{
	return (Node *) makeBoolExpr(NOT_EXPR, list_make1(column_ref(target->refname, "rb_dead")), -1);
}

static Query *
analyze_as_owner(ParseState *pstate, ParseState *parent, Node *write, Query *query, Oid view, Oid data,
				 WriteTarget *target)
{
	ParseState *insert_pstate = rowbranch_copy_hooks(pstate);
	RawStmt    *raw = makeNode(RawStmt);
	ViewRow		row = {data, get_rel_type_id(view), target, insert_pstate->p_pre_columnref_hook};
	ViewRow    *save_row = view_row;
	Oid			save_userid;
	int			save_sec;
	int			nestlevel;
	Query	   *rewritten;

	raw->stmt = write;
	raw->stmt_location = query->stmt_location;
	raw->stmt_len = query->stmt_len;
	insert_pstate->p_pre_columnref_hook = view_row_of_storage;
	insert_pstate->parentParseState = parent;
	nestlevel = rowbranch_keep_callers_path();
	GetUserIdAndSecContext(&save_userid, &save_sec);
	SetUserIdAndSecContext(rowbranch_schema_owner(), save_sec | SECURITY_LOCAL_USERID_CHANGE);
	view_row = &row;
	PG_TRY();
	{
		rewritten = transformTopLevelStmt(insert_pstate, raw);
	}
	PG_FINALLY();
	{
		view_row = save_row;
		SetUserIdAndSecContext(save_userid, save_sec);
	}
	PG_END_TRY();
	AtEOXact_GUC(true, nestlevel);
	free_parsestate(insert_pstate);
	return rewritten;
}

static Node *
view_row_of_storage(ParseState *pstate, ColumnRef *cref)
{
	ViewRow    *row = view_row;
	Node	   *node;
	ParseNamespaceItem *nsitem;
	int			levels_up;
	char	   *name;
	char	   *field = NULL;

	node = callers_old_or_new(pstate, row, cref);
	if (node != NULL)
		return node;
	node = marked_value(pstate, row->target, cref);
	if (node != NULL)
		return node;
	node = row->previous ? row->previous(pstate, cref) : NULL;
	if (node != NULL || list_length(cref->fields) > 2 || !IsA(linitial(cref->fields), String))
		return node;
	name = strVal(linitial(cref->fields));
	if (list_length(cref->fields) == 1)
	{
		node = row->target && !row->target->is_upsert ? conflict_target_column(pstate, row->data, name, cref->location) : NULL;
		if (node != NULL)
			return checked_by_post_hook(pstate, cref, node);
		if (colNameToVar(pstate, name, false, cref->location) != NULL)
			return NULL;
	}
	if (list_length(cref->fields) == 2 && IsA(lsecond(cref->fields), String))
		field = strVal(lsecond(cref->fields));
	nsitem = refnameNamespaceItem(pstate, NULL, name, cref->location, &levels_up);
	if (nsitem == NULL || nsitem->p_rte->rtekind != RTE_RELATION || nsitem->p_rte->relid != row->data)
		return NULL;
	if (field != NULL && scanNSItemForColumn(pstate, nsitem, levels_up, field, cref->location) != NULL)
		return NULL;
	node = view_row_of(pstate, nsitem, levels_up, row->type, cref->location);
	if (field != NULL)
		node = ParseFuncOrColumn(pstate, list_make1(makeString(field)), list_make1(node), pstate->p_last_srf, NULL, false,
								 cref->location);
	return checked_by_post_hook(pstate, cref, node);
}

static Node *
callers_old_or_new(ParseState *pstate, ViewRow *row, ColumnRef *cref)
{
	const char *mark;
	ColumnRef  *original;

	if (row->previous == NULL || row->target == NULL || cref->location < 0 || list_length(cref->fields) != 2 ||
		!IsA(linitial(cref->fields), String) || !IsA(lsecond(cref->fields), String))
		return NULL;
	mark = strVal(linitial(cref->fields));
	if (strcmp(mark, OLD_MARK) != 0 && strcmp(mark, DELETED_MARK) != 0 && strcmp(mark, NULL_MARK) != 0)
		return NULL;
	original = copyObject(cref);
	original->fields = list_make2(makeString(strcmp(mark, NULL_MARK) == 0 ? "new" : "old"), lsecond(cref->fields));
	return row->previous(pstate, original);
}

static Node *
conflict_target_column(ParseState *pstate, Oid data, const char *name, int location)
{
	int			levels_up = 0;

	for (ParseState *level = pstate; level != NULL; level = level->parentParseState, levels_up++)
	{
		ParseNamespaceItem *target_item = NULL;
		bool		has_excluded = false;
		int			matches = 0;
		ListCell   *cell;

		foreach(cell, level->p_namespace)
		{
			ParseNamespaceItem *nsitem = (ParseNamespaceItem *) lfirst(cell);

			if (!nsitem->p_cols_visible || (nsitem->p_lateral_only && !level->p_lateral_active) ||
				!has_column_named(nsitem, name))
				continue;
			matches++;
			if (nsitem == level->p_target_nsitem && nsitem->p_rte->relid == data)
				target_item = nsitem;
			else if (nsitem->p_rte->rtekind == RTE_RELATION && nsitem->p_rte->relid == data &&
					 nsitem->p_rte->relkind == RELKIND_COMPOSITE_TYPE && strcmp(nsitem->p_names->aliasname, "excluded") == 0)
				has_excluded = true;
		}
		if (matches > 0)
			return matches == 2 && target_item != NULL && has_excluded ?
				scanNSItemForColumn(pstate, target_item, levels_up, name, location) : NULL;
	}
	return NULL;
}

static bool
has_column_named(ParseNamespaceItem *nsitem, const char *name)
{
	ListCell   *cell;

	foreach(cell, nsitem->p_names->colnames)
		if (strcmp(strVal(lfirst(cell)), name) == 0)
			return true;
	return false;
}

static Node *
checked_by_post_hook(ParseState *pstate, ColumnRef *cref, Node *node)
{
	if (pstate->p_post_columnref_hook != NULL && pstate->p_post_columnref_hook(pstate, cref, node) != NULL)
		ereport(ERROR,
				(errcode(ERRCODE_AMBIGUOUS_COLUMN),
				 errmsg("column reference \"%s\" is ambiguous", NameListToString(cref->fields)),
				 parser_errposition(pstate, cref->location)));
	return node;
}

static Node *
marked_value(ParseState *pstate, WriteTarget *target, ColumnRef *cref)
{
	const char *mark;
	const char *column;

	if (target == NULL || list_length(cref->fields) != 2 || !IsA(linitial(cref->fields), String) ||
		!IsA(lsecond(cref->fields), String))
		return NULL;
	mark = strVal(linitial(cref->fields));
	column = strVal(lsecond(cref->fields));
	if (strcmp(mark, DEFAULT_MARK) == 0)
		return view_default(target, column);
	if (strcmp(mark, ASSIGNED_MARK) == 0)
		return assigned_column(pstate, target, column);
	if (strcmp(mark, PAIRED_MARK) == 0)
		return pair_as_view_owner(pstate, target);
	if (strcmp(mark, OLD_MARK) == 0)
		return transformExpr(pstate, old_value(target, column), pstate->p_expr_kind);
	if (strcmp(mark, DELETED_MARK) == 0)
		return transformExpr(pstate, (Node *) column_ref(target->refname, column), pstate->p_expr_kind);
	if (strcmp(mark, JOINED_MARK) == 0)
		return transformExpr(pstate, joined_value(target, list_nth(target->joined_refs, atoi(column))),
							 pstate->p_expr_kind);
	if (strcmp(mark, NULL_MARK) == 0)
	{
		Form_pg_attribute attr = TupleDescAttr(RelationGetDescr(target->view),
											   get_attnum(RelationGetRelid(target->view), column) - 1);

		return (Node *) makeNullConst(attr->atttypid, attr->atttypmod, attr->attcollation);
	}
	return NULL;
}

static Node *
pair_as_view_owner(ParseState *pstate, WriteTarget *target)
{
	ParseNamespaceItem *view = (ParseNamespaceItem *) linitial(pstate->p_namespace);
	RTEPermissionInfo *read = view->p_perminfo;

	if (read == NULL || read->relid != RelationGetRelid(target->view))
		elog(ERROR, "rowbranch: rewritten write lost its read of \"%s\"", RelationGetRelationName(target->view));
	read->checkAsUser = target->view->rd_rel->relowner;
	return makeBoolConst(true, false);
}

static Node *
assigned_column(ParseState *pstate, WriteTarget *target, const char *column)
{
	Form_pg_attribute attr = TupleDescAttr(RelationGetDescr(target->view),
										   get_attnum(RelationGetRelid(target->view), column) - 1);
	Node	   *value = transformExpr(pstate, (Node *) column_ref(target->refname, column), pstate->p_expr_kind);
	ListCell   *cell;

	foreach(cell, target->assignments)
	{
		ResTarget  *assignment = lfirst_node(ResTarget, cell);

		if (strcmp(assignment->name, column) != 0)
			continue;
		value = transformAssignmentIndirection(pstate, value, column, false, attr->atttypid, attr->atttypmod,
											   attr->attcollation, assignment->indirection,
											   list_head(assignment->indirection),
											   transformExpr(pstate, copyObject(assignment->val), pstate->p_expr_kind),
											   COERCION_ASSIGNMENT, assignment->location);
	}
	return value;
}

static Node *
view_default(WriteTarget *target, const char *column)
{
	AttrNumber	attnum = get_attnum(RelationGetRelid(target->view), column);
	Form_pg_attribute attr = TupleDescAttr(RelationGetDescr(target->view), attnum - 1);
	Node	   *value = build_column_default(target->view, attnum);

	if (value != NULL)
		return value;
	return coerce_null_to_domain(attr->atttypid, attr->atttypmod, attr->attcollation, attr->attlen, attr->attbyval);
}

static Node *
old_value(WriteTarget *target, const char *column)
{
	CaseExpr   *choice = makeNode(CaseExpr);
	CaseWhen   *inherited = makeNode(CaseWhen);
	NullTest   *no_old_row = makeNode(NullTest);
	SubLink    *sublink = makeNode(SubLink);
	SelectStmt *select = makeNode(SelectStmt);
	RangeVar   *view = view_range(target, INHERITED_ALIAS);
	List	   *same_key = NIL;
	ListCell   *cell;

	foreach(cell, target->keys)
		same_key = lappend(same_key, key_equal(target, strVal(lfirst(cell)), (Node *) column_ref(INHERITED_ALIAS, strVal(lfirst(cell))),
											   (Node *) column_ref(target->refname, strVal(lfirst(cell)))));
	select->targetList = list_make1(res_target(NULL, (Node *) column_ref(INHERITED_ALIAS, column)));
	select->fromClause = list_make1(view);
	select->whereClause = list_length(same_key) == 1 ? linitial(same_key) : (Node *) makeBoolExpr(AND_EXPR, same_key, -1);
	sublink->subLinkType = EXPR_SUBLINK;
	sublink->subselect = (Node *) select;
	sublink->location = -1;
	no_old_row->arg = (Expr *) column_ref("old", "rb_branch");
	no_old_row->nulltesttype = IS_NULL;
	no_old_row->location = -1;
	inherited->expr = (Expr *) no_old_row;
	inherited->result = (Expr *) sublink;
	inherited->location = -1;
	choice->args = list_make1(inherited);
	if (target->is_upsert)
	{
		CaseWhen   *tombstone = makeNode(CaseWhen);
		A_Const    *none = makeNode(A_Const);

		none->isnull = true;
		none->location = -1;
		tombstone->expr = (Expr *) column_ref("old", "rb_dead");
		tombstone->result = (Expr *) none;
		tombstone->location = -1;
		choice->args = lappend(choice->args, tombstone);
	}
	choice->defresult = (Expr *) column_ref("old", column);
	choice->location = -1;
	return (Node *) choice;
}

static Node *
view_row_of(ParseState *pstate, ParseNamespaceItem *nsitem, int levels_up, Oid type, int location)
{
	TupleDesc	desc = lookup_rowtype_tupdesc(type, -1);
	RowExpr    *row = makeNode(RowExpr);

	for (int i = 0; i < desc->natts; i++)
	{
		Form_pg_attribute attr = TupleDescAttr(desc, i);
		Node	   *field = scanNSItemForColumn(pstate, nsitem, levels_up, NameStr(attr->attname), location);

		if (field == NULL)
			elog(ERROR, "rowbranch: column \"%s\" of the view has no storage column", NameStr(attr->attname));
		row->args = lappend(row->args, field);
	}
	ReleaseTupleDesc(desc);
	row->row_typeid = type;
	row->row_format = COERCE_IMPLICIT_CAST;
	row->colnames = NIL;
	row->location = location;
	return (Node *) row;
}

static void
carry_view_permissions(Query *rewritten, Query *query, Oid view, Oid data)
{
	RTEPermissionInfo *original = view_permissions(query, view);
	RTEPermissionInfo *source = NULL;
	OwnerContext context = {data, relation_owner(data), view, relation_owner(view)};
	ListCell   *cell;

	owned_by_table_owner((Node *) rewritten, &context);
	foreach(cell, rewritten->rtable)
	{
		RangeTblEntry *rte = lfirst_node(RangeTblEntry, cell);

		if (rte->rtekind == RTE_SUBQUERY && rte->subquery != NULL && source == NULL)
			source = view_permissions_within(rte->subquery, view);
	}
	if (source == NULL || original == NULL)
		elog(ERROR, "rowbranch: rewritten write lost the permissions of its view");
	source->requiredPerms = original->requiredPerms;
	if (OidIsValid(original->checkAsUser))
		source->checkAsUser = original->checkAsUser;
	source->selectedCols = bms_copy(original->selectedCols);
	source->insertedCols = bms_copy(original->insertedCols);
	source->updatedCols = bms_copy(original->updatedCols);
}

static void
carry_own_update_permissions(Query *rewritten, Query *query, Relation view, Oid data)
{
	RTEPermissionInfo *original = view_permissions(query, RelationGetRelid(view));
	OwnerContext context = {data, relation_owner(data), RelationGetRelid(view), relation_owner(RelationGetRelid(view))};
	ParseState *pstate = make_parsestate(NULL);
	ParseNamespaceItem *nsitem;

	if (original == NULL)
		elog(ERROR, "rowbranch: rewritten write lost the permissions of its view");
	owned_by_table_owner((Node *) rewritten, &context);
	pstate->p_rtable = rewritten->rtable;
	pstate->p_rteperminfos = rewritten->rteperminfos;
	nsitem = addRangeTableEntryForRelation(pstate, view, AccessShareLock, NULL, false, false);
	rewritten->rtable = pstate->p_rtable;
	rewritten->rteperminfos = pstate->p_rteperminfos;
	free_parsestate(pstate);
	nsitem->p_perminfo->requiredPerms = original->requiredPerms;
	if (OidIsValid(original->checkAsUser))
		nsitem->p_perminfo->checkAsUser = original->checkAsUser;
	nsitem->p_perminfo->selectedCols = bms_copy(original->selectedCols);
	nsitem->p_perminfo->insertedCols = bms_copy(original->insertedCols);
	nsitem->p_perminfo->updatedCols = bms_copy(original->updatedCols);
}

static void
carry_key_permissions(Query *rewritten, Query *query, Oid view, Oid data)
{
	RTEPermissionInfo *original = view_permissions(query, view);
	RTEPermissionInfo *written = getRTEPermissionInfo(rewritten->rteperminfos, rt_fetch(rewritten->resultRelation, rewritten->rtable));
	OwnerContext context = {data, relation_owner(data), view, relation_owner(view)};
	ListCell   *cell;

	if (original == NULL)
		elog(ERROR, "rowbranch: rewritten write lost the permissions of its view");
	owned_by_table_owner((Node *) rewritten, &context);
	foreach(cell, rewritten->cteList)
	{
		CommonTableExpr *cte = lfirst_node(CommonTableExpr, cell);
		ListCell   *entry;

		if (strcmp(cte->ctename, MOVED_CTE) != 0)
			continue;
		foreach(entry, castNode(Query, cte->ctequery)->rtable)
		{
			RangeTblEntry *rte = lfirst_node(RangeTblEntry, entry);
			RTEPermissionInfo *read = rte->rtekind == RTE_SUBQUERY && rte->subquery != NULL ?
				view_permissions_within(rte->subquery, view) : NULL;

			if (read != NULL)
				read->checkAsUser = context.view_owner;
		}
	}
	written->requiredPerms = original->requiredPerms;
	if (OidIsValid(original->checkAsUser))
		written->checkAsUser = original->checkAsUser;
	written->selectedCols = bms_copy(original->selectedCols);
	written->insertedCols = bms_copy(original->insertedCols);
	written->updatedCols = bms_copy(original->updatedCols);
}

static bool
owned_by_table_owner(Node *node, OwnerContext *context)
{
	if (node == NULL)
		return false;
	if (IsA(node, Query))
	{
		Query	   *query = (Query *) node;
		bool		is_before = is_view_read_before(query, context->view);
		ListCell   *cell;

		foreach(cell, query->rteperminfos)
		{
			RTEPermissionInfo *perms = lfirst_node(RTEPermissionInfo, cell);

			if (perms->relid == context->data)
				perms->checkAsUser = context->owner;
			else if (is_before && perms->relid == context->view)
				perms->checkAsUser = context->view_owner;
		}
		return query_tree_walker(query, owned_by_table_owner, context, 0);
	}
	return expression_tree_walker(node, owned_by_table_owner, context);
}

static RTEPermissionInfo *
view_permissions_within(Query *query, Oid view)
{
	RTEPermissionInfo *found = view_permissions(query, view);
	ListCell   *cell;

	foreach(cell, query->rtable)
	{
		RangeTblEntry *rte = lfirst_node(RangeTblEntry, cell);

		if (found == NULL && rte->rtekind == RTE_SUBQUERY && rte->subquery != NULL)
			found = view_permissions_within(rte->subquery, view);
	}
	return found;
}

static RTEPermissionInfo *
view_permissions(Query *query, Oid view)
{
	ListCell   *cell;

	foreach(cell, query->rtable)
	{
		RangeTblEntry *rte = lfirst_node(RangeTblEntry, cell);

		if (rte->rtekind == RTE_RELATION && rte->relid == view && rte->perminfoindex != 0)
			return getRTEPermissionInfo(query->rteperminfos, rte);
	}
	return NULL;
}

static void
key_and_unique_columns(WriteTarget *target)
{
	List	   *indexes = RelationGetIndexList(target->data);
	ListCell   *cell;

	target->keys = NIL;
	target->unique_columns = NIL;
	target->exclusion_columns = NIL;
	target->has_deferred_unique = false;
	foreach(cell, indexes)
	{
		Relation	index = index_open(lfirst_oid(cell), AccessShareLock);
		Form_pg_index form = index->rd_index;

		for (int i = 0; form->indisexclusion && i < form->indnkeyatts; i++)
		{
			AttrNumber	attnum = form->indkey.values[i];

			if (attnum > 0)
				target->exclusion_columns = lappend(target->exclusion_columns,
													makeString(pstrdup(NameStr(TupleDescAttr(RelationGetDescr(target->data), attnum - 1)->attname))));
		}
		if (form->indisexclusion)
			target->exclusion_columns = list_concat(target->exclusion_columns, rowbranch_index_code_columns(RelationGetRelid(index)));
		for (int i = 0; form->indisunique && i < form->indnatts; i++)
		{
			AttrNumber	attnum = form->indkey.values[i];
			char	   *name;

			if (attnum <= 0)
				continue;
			name = pstrdup(NameStr(TupleDescAttr(RelationGetDescr(target->data), attnum - 1)->attname));
			if (strcmp(name, "rb_branch") == 0)
				continue;
			if (form->indisprimary)
				target->keys = lappend(target->keys, makeString(name));
			else
				target->unique_columns = lappend(target->unique_columns, makeString(name));
		}
		if (form->indisunique && !form->indisprimary)
			target->has_deferred_unique |= !form->indimmediate;
		if (form->indisunique && !form->indisprimary)
			target->unique_columns = list_concat(target->unique_columns, rowbranch_index_code_columns(RelationGetRelid(index)));
		target->has_deferred_unique |= rowbranch_index_is_deferred_unique(index);
		for (int i = 1, deferred = rowbranch_index_is_deferred_unique(index); deferred && i < form->indnkeyatts; i++)
			target->unique_columns = lappend(target->unique_columns,
											 makeString(pstrdup(NameStr(TupleDescAttr(RelationGetDescr(target->data),
																					  form->indkey.values[i] - 1)->attname))));
		index_close(index, AccessShareLock);
	}
	target->unique_columns = with_generation_sources(target->data, target->unique_columns);
	target->exclusion_columns = with_generation_sources(target->data, target->exclusion_columns);
}

static List *
with_generation_sources(Relation data, List *columns)
{
	TupleDesc	desc = RelationGetDescr(data);
	List	   *sources = NIL;

	foreach_node(String, column, columns)
	{
		AttrNumber	attnum = get_attnum(RelationGetRelid(data), strVal(column));

		if (TupleDescAttr(desc, attnum - 1)->attgenerated == '\0')
			continue;
		foreach_node(Var, var, pull_var_clause(TupleDescGetDefault(desc, attnum), 0))
			if (var->varattno > 0)
				sources = lappend(sources, makeString(pstrdup(NameStr(TupleDescAttr(desc, var->varattno - 1)->attname))));
	}
	return list_concat(columns, sources);
}

static Node *
typed_const(const char *value, const char *type)
{
	TypeCast   *cast = makeNode(TypeCast);

	cast->arg = makeStringConst(pstrdup(value), -1);
	cast->typeName = makeTypeNameFromNameList(list_make2(makeString("pg_catalog"), makeString(pstrdup(type))));
	cast->location = -1;
	return (Node *) cast;
}

Oid
rowbranch_schema_owner(void)
{
	HeapTuple	tuple = SearchSysCache1(NAMESPACEOID, ObjectIdGetDatum(get_namespace_oid("rowbranch", false)));
	Oid			owner;

	if (!HeapTupleIsValid(tuple))
		elog(ERROR, "cache lookup failed for schema rowbranch");
	owner = ((Form_pg_namespace) GETSTRUCT(tuple))->nspowner;
	ReleaseSysCache(tuple);
	return owner;
}

int
rowbranch_keep_callers_path(void)
{
	char	   *path = callers_search_path();
	int			nestlevel = NewGUCNestLevel();

	(void) set_config_option("search_path", path, PGC_USERSET, PGC_S_SESSION, GUC_ACTION_SAVE, true, 0, false);
	pfree(path);
	return nestlevel;
}

static char *
callers_search_path(void)
{
	char	   *names = pstrdup(namespace_search_path);
	Oid			caller = GetUserId();
	List	   *elements;
	StringInfoData path;

	if (!SplitIdentifierString(names, ',', &elements))
		elog(ERROR, "invalid list syntax in search_path");
	initStringInfo(&path);
	foreach_ptr(char, element, elements)
	{
		char	   *name = strcmp(element, "$user") == 0 ? GetUserNameFromId(caller, true) : element;

		if (name != NULL && (strcmp(name, "pg_temp") == 0 || is_usable_schema(name, caller)))
			appendStringInfo(&path, "%s%s", path.len > 0 ? ", " : "", quote_identifier(name));
	}
	list_free(elements);
	pfree(names);
	return path.data;
}

static bool
is_usable_schema(const char *name, Oid role)
{
	Oid			schema = get_namespace_oid(name, true);

	return OidIsValid(schema) && object_aclcheck(NamespaceRelationId, schema, role, ACL_USAGE) == ACLCHECK_OK;
}

static bool
is_view_read_before(Query *query, Oid view)
{
	ListCell   *cell;

	foreach(cell, query->rtable)
	{
		RangeTblEntry *rte = lfirst_node(RangeTblEntry, cell);

		if (rte->rtekind == RTE_RELATION && rte->relid == view && rte->alias != NULL &&
			strcmp(rte->alias->aliasname, BEFORE_ALIAS) == 0)
			return true;
	}
	return false;
}

static Oid
relation_owner(Oid relid)
{
	HeapTuple	tuple = SearchSysCache1(RELOID, ObjectIdGetDatum(relid));
	Oid			owner;

	if (!HeapTupleIsValid(tuple))
		elog(ERROR, "cache lookup failed for relation %u", relid);
	owner = ((Form_pg_class) GETSTRUCT(tuple))->relowner;
	ReleaseSysCache(tuple);
	return owner;
}
