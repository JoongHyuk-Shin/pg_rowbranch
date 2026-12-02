#include "postgres.h"

#include "access/attmap.h"
#include "access/relation.h"
#include "access/sysattr.h"
#include "access/table.h"
#include "catalog/namespace.h"
#include "commands/dbcommands.h"
#include "catalog/pg_class.h"
#include "catalog/pg_collation_d.h"
#include "catalog/pg_operator_d.h"
#include "catalog/pg_type_d.h"
#include "executor/executor.h"
#include "miscadmin.h"
#include "nodes/makefuncs.h"
#include "nodes/nodeFuncs.h"
#include "optimizer/optimizer.h"
#include "parser/parse_coerce.h"
#include "parser/parse_relation.h"
#include "parser/parsetree.h"
#include "rewrite/rewriteHandler.h"
#include "rewrite/rewriteManip.h"
#include "rewrite/rowsecurity.h"
#include "utils/acl.h"
#include "utils/builtins.h"
#include "utils/rls.h"
#include "utils/syscache.h"
#include "catalog/pg_index.h"
#include "catalog/pg_proc.h"
#include "fmgr.h"
#include "utils/lsyscache.h"
#include "utils/rel.h"

#include "locks.h"
#include "policies.h"
#include "proposed.h"
#include "upsert.h"

#define MOVED_CTE "rowbranch_moved"
#define PROPOSED_CTE "rowbranch_excluded"
#define INHERITED_COLUMN "rowbranch_inherited"
#define MERGE_CHECK_COLUMN "rowbranch_merge_check"

typedef struct UpsertParts
{
	int			source_index;
	Query	   *source;
	RangeTblEntry *excluded;
	int			seen_index;
	RangeTblEntry *seen_read;
	JoinExpr   *seen_join;
} UpsertParts;

typedef struct ColumnSwap
{
	Oid			data;
	Node	  **by_attno;
	int			natts;
	int			levels_up;
} ColumnSwap;

typedef struct ColumnRefs
{
	Bitmapset  *attnos;
	int			depth;
} ColumnRefs;

typedef struct TableNames
{
	char	   *schema;
	char	   *name;
	char	   *storage_schema;
	char	   *storage_name;
} TableNames;

static void policies_for(Oid view, Oid data, CmdType command, AclMode required, Oid check_as, OnConflictExpr *conflict,
						 bool has_returning, List **quals, List **checks, bool *has_security);
static List *on_view(List *quals, Oid view, Oid data, int rt_index);
static bool rewrite_sublinks(Node *node, void *context);
static bool plan_walker(Node *node, void *context);
static bool is_lock_recheck(RangeTblEntry *rte, RangeTblEntry **candidate, Query **candidates);
static void lock_recheck_policies(Query *query, RangeTblEntry *rte, int rt_index, RangeTblEntry *candidate, Query *candidates,
								  void *context);
static List *stored_columns_only(List *quals, Oid data);
static bool is_locked_row_readable(List *quals, Oid view, Oid data);
static bool collect_columns(Node *node, ColumnRefs *refs);
static void walk_policy_reads(List *quals, Oid view, Oid data, void *context);

static List *applying_policies = NIL;
static bool view_policies(Query *query, RangeTblEntry *rte, int rt_index, Oid data, CmdType command);
static bool merge_policies(Query *query, RangeTblEntry *read, int rt_index, Oid data);
static void after_action(WithCheckOption *check, const char *action, Oid view);
static void upsert_merge_policies(Query *query, PolicyWrite *write);
static bool is_insert_of_kept(Query *query);
static Query *proposed_rows(Query *query, const char *proposed_name);
static ColumnSwap *proposed_columns(Query *query, Query *proposed, Oid view, Oid data);
static bool trigger_checks(Query *query, RangeTblEntry *target, Oid data);
static bool is_filtered(List *quals);
static void barrier(Node *subquery, RangeTblEntry *rte);
static RangeTblEntry *target_read(Query *query, Oid view, Query **level, int *rt_index);
static RangeTblEntry *first_view_read(Query *query, Oid view, Query **level, int *rt_index);
static void merge_write_policies(Query *query, PolicyWrite *write);
static bool is_key_update_of(Query *query, PolicyWrite *write);
static Query *moved_write(Query *query);
static void recheck_after_wait(Query *write, List *quals);
static void check_last_after_wait(Query *write, Node *check);
static void add_output(Query *query, Node *expr);
static List *storage_checks(List *checks, int result, Oid data, Oid view);
static RangeVar *storage_range(Oid view, Oid data);
static void rename_table(Node *expr, Oid view, Oid data);
static bool rename_walker(Node *node, void *context);
static void rename_reference(ColumnRef *ref, TableNames *names);
static bool is_field(ColumnRef *ref, int at, const char *name);
static bool binds_name(List *from, const char *name);
static void unforce_storage(Query *query, RangeTblEntry *result);
static bool is_forced_for_owner(Query *query, RangeTblEntry *rte);
static Oid	enabled_view_of(RangeVar *relation, Oid *data);
static bool upsert_parts(Query *query, Oid view, UpsertParts *parts);
static List *output_vars(Query *subquery, int rt_index, List **names);
static ColumnSwap *swap_by_name(Oid data, List *names, List *exprs);
static Node *swap_columns(Node *qual, ColumnSwap *swap);
static Node *swap_mutator(Node *node, ColumnSwap *swap);
static Node *generated_value(ColumnSwap *swap, AttrNumber attno);
static Node *on_swapped_columns(Node *node, ColumnSwap *swap);
static char *key_column(Oid data);
static JoinExpr *join_of_seen(Query *source, int seen_index);
static Var *inherited_column(Query *query, UpsertParts *parts, Node *key);
static Node *null_test(Node *arg);
static Node *row_check(Node *allowed, Oid view, bool is_using);
static void add_qual(Query *query, Node *qual);
static void add_seen_qual(UpsertParts *parts, Node *qual);
static void fence(Query *subquery);
static void add_insert_checks(Query *proposed, List *checks);
static Query *proposed_cte(Query *query, const char *name);
static WithCheckOption *storage_check(WithCheckOption *check, int result, Oid data, WCOKind kind, bool unless_dead);

PG_FUNCTION_INFO_V1(rowbranch_row_allowed);

void
rowbranch_policy_write_begin(Query *query, Oid data, PolicyWrite *write)
{
	RangeTblEntry *rte = rt_fetch(query->resultRelation, query->rtable);
	RTEPermissionInfo *perms = getRTEPermissionInfo(query->rteperminfos, rte);

	write->view = rte->relid;
	write->data = data;
	write->command = query->commandType;
	write->is_merge = query->commandType == CMD_MERGE;
	if (query->commandType == CMD_MERGE && list_length(query->mergeActionList) == 1)
		write->command = linitial_node(MergeAction, query->mergeActionList)->commandType;
	write->required = perms->requiredPerms;
	write->check_as = perms->checkAsUser;
	write->conflict = copyObject(query->onConflict);
	write->proposed_cte = NULL;
	write->is_stored_as_given = false;
}

void
rowbranch_policy_upsert_end(Query *query, PolicyWrite *write)
{
	List	   *quals;
	List	   *checks;
	bool		has_security;
	int			result = query->resultRelation;
	UpsertParts parts;
	List	   *names;
	List	   *exprs;
	ColumnSwap *proposed;
	ColumnSwap *seen;
	ColumnSwap *source = NULL;
	Query	   *source_rows;
	List	   *insert_checks = NIL;
	Var		   *inherited = NULL;
	Node	   *seen_key;

	if (result > 0 && rt_fetch(result, query->rtable)->relid == write->view &&
		(query->commandType == CMD_MERGE || is_insert_of_kept(query)))
	{
		upsert_merge_policies(query, write);
		return;
	}
	if (result <= 0 || rt_fetch(result, query->rtable)->relid != write->data)
		return;
	if (!upsert_parts(query, write->view, &parts))
	{
		if (check_enable_rls(write->data, write->check_as, false) == RLS_ENABLED)
			ereport(ERROR,
					(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
					 errmsg("row-level security of \"%s\" is not applied to this statement on a branched table",
							get_rel_name(write->view))));
		return;
	}
	parts.seen_read->securityQuals = list_make1(makeBoolConst(true, false));
	policies_for(write->view, write->data, CMD_INSERT, write->required, write->check_as, write->conflict, false, &quals,
				 &checks, &has_security);
	query->hasRowSecurity |= has_security;
	if (checks == NIL)
		return;
	source_rows = proposed_cte(query, PROPOSED_CTE);
	if (source_rows == NULL)
		elog(ERROR, "rowbranch: no proposed rows in the rewritten INSERT ... ON CONFLICT on \"%s\"", get_rel_name(write->view));
	exprs = NIL;
	foreach_node(TargetEntry, entry, source_rows->targetList)
		if (!entry->resjunk)
			exprs = lappend(exprs, entry->expr);
	proposed = swap_by_name(write->data, parts.excluded->eref->colnames, exprs);
	exprs = output_vars(rt_fetch(parts.seen_index, parts.source->rtable)->subquery, parts.seen_index, &names);
	seen = swap_by_name(write->data, names, exprs);
	seen_key = seen->by_attno[get_attnum(write->data, key_column(write->data))];
	if (seen_key == NULL)
		elog(ERROR, "rowbranch: no key column in the rewritten INSERT ... ON CONFLICT on \"%s\"", get_rel_name(write->view));
	foreach_node(WithCheckOption, check, checks)
	{
		if (check->kind == WCO_RLS_INSERT_CHECK)
			insert_checks = lappend(insert_checks, row_check(swap_columns(check->qual, proposed), write->view, false));
		else if (check->kind == WCO_RLS_CONFLICT_CHECK)
		{
			if (!write->is_stored_as_given)
				add_seen_qual(&parts, row_check(swap_columns(check->qual, seen), write->view, true));
			query->withCheckOptions = lappend(query->withCheckOptions,
											  storage_check(check, result, write->data, WCO_RLS_CONFLICT_CHECK, true));
		}
		else if (check->kind == WCO_RLS_UPDATE_CHECK && write->is_stored_as_given)
			query->withCheckOptions = lappend(query->withCheckOptions,
											  storage_check(check, result, write->data, WCO_RLS_UPDATE_CHECK, false));
		else if (check->kind == WCO_RLS_UPDATE_CHECK)
		{
			if (source == NULL)
			{
				exprs = output_vars(parts.source, parts.source_index, &names);
				source = swap_by_name(write->data, names, exprs);
				inherited = inherited_column(query, &parts, seen_key);
				fence(parts.source);
			}
			add_qual(query,
					 row_check((Node *) makeBoolExpr(OR_EXPR,
													 list_make2(null_test((Node *) inherited),
																swap_columns(check->qual, source)), -1),
							   write->view, false));
			query->withCheckOptions = lappend(query->withCheckOptions,
											  storage_check(check, result, write->data, WCO_RLS_UPDATE_CHECK, false));
		}
	}
	add_insert_checks(source_rows, insert_checks);
}

static void
upsert_merge_policies(Query *query, PolicyWrite *write)
{
	List	   *quals;
	List	   *checks;
	bool		has_security;
	Query	   *proposed;
	ColumnSwap *columns;
	List	   *insert_checks = NIL;

	rt_fetch(query->resultRelation, query->rtable)->securityQuals = list_make1(makeBoolConst(true, false));
	policies_for(write->view, write->data, CMD_INSERT, write->required, write->check_as, write->conflict, false, &quals,
				 &checks, &has_security);
	query->hasRowSecurity |= has_security;
	if (checks == NIL)
		return;
	proposed = proposed_rows(query, write->proposed_cte);
	if (proposed == NULL)
		elog(ERROR, "rowbranch: no proposed rows in the MERGE of INSERT ... ON CONFLICT on \"%s\"", get_rel_name(write->view));
	columns = proposed_columns(query, proposed, write->view, write->data);
	foreach_node(WithCheckOption, check, checks)
	{
		if (check->kind == WCO_RLS_INSERT_CHECK)
		{
			insert_checks = lappend(insert_checks, row_check(swap_columns(check->qual, columns), write->view, false));
			continue;
		}
		check->qual = linitial(on_view(list_make1(check->qual), write->view, write->data, query->resultRelation));
		if (check->kind == WCO_RLS_CONFLICT_CHECK)
		{
			check->qual = row_check(check->qual, write->view, true);
			check->kind = WCO_RLS_MERGE_UPDATE_CHECK;
		}
		else
			after_action(check, "UPDATE", write->view);
		query->withCheckOptions = lappend(query->withCheckOptions, check);
	}
	query->hasSubLinks |= checkExprHasSubLink((Node *) query->withCheckOptions);
	add_insert_checks(proposed, insert_checks);
}

static bool
is_insert_of_kept(Query *query)
{
	return query->commandType == CMD_INSERT && query->onConflict == NULL;
}

static Query *
proposed_rows(Query *query, const char *proposed_name)
{
	RangeTblEntry *source;

	if (!is_insert_of_kept(query) && llast_node(MergeAction, query->mergeActionList)->commandType != CMD_INSERT)
		return NULL;
	if (is_insert_of_kept(query) || list_length(query->mergeActionList) == 1)
		return proposed_cte(query, proposed_name);
	if (query->jointree == NULL || list_length(query->jointree->fromlist) != 1 ||
		!IsA(linitial(query->jointree->fromlist), RangeTblRef))
		return NULL;
	source = rt_fetch(linitial_node(RangeTblRef, query->jointree->fromlist)->rtindex, query->rtable);
	return source->rtekind == RTE_SUBQUERY ? source->subquery : NULL;
}

static Query *
proposed_cte(Query *query, const char *name)
{
	Query	   *proposed = NULL;

	foreach_node(CommonTableExpr, cte, query->cteList)
		if (strcmp(cte->ctename, name) == 0 && IsA(cte->ctequery, Query))
			proposed = (Query *) cte->ctequery;
	return proposed;
}

static ColumnSwap *
proposed_columns(Query *query, Query *proposed, Oid view, Oid data)
{
	List	   *names = NIL;
	List	   *exprs = NIL;
	List	   *written = is_insert_of_kept(query) ? query->targetList : llast_node(MergeAction, query->mergeActionList)->targetList;

	foreach_node(TargetEntry, entry, written)
	{
		Node	   *value = strip_implicit_coercions((Node *) entry->expr);
		RangeTblEntry *source;
		char	   *column;

		if (entry->resjunk || !IsA(value, Var) || ((Var *) value)->varlevelsup != 0)
			continue;
		source = rt_fetch(((Var *) value)->varno, query->rtable);
		if (((Var *) value)->varattno <= 0 || ((Var *) value)->varattno > list_length(source->eref->colnames))
			continue;
		column = strVal(list_nth(source->eref->colnames, ((Var *) value)->varattno - 1));
		foreach_node(TargetEntry, output, proposed->targetList)
			if (!output->resjunk && output->resname != NULL && strcmp(output->resname, column) == 0)
			{
				names = lappend(names, makeString(get_attname(view, entry->resno, false)));
				exprs = lappend(exprs, output->expr);
			}
	}
	return swap_by_name(data, names, exprs);
}

static bool
upsert_parts(Query *query, Oid view, UpsertParts *parts)
{
	RangeTblEntry *source;
	int			rt_index = 0;

	memset(parts, 0, sizeof(UpsertParts));
	if (query->jointree == NULL || list_length(query->jointree->fromlist) != 1 ||
		!IsA(linitial(query->jointree->fromlist), RangeTblRef))
		return false;
	parts->source_index = linitial_node(RangeTblRef, query->jointree->fromlist)->rtindex;
	source = rt_fetch(parts->source_index, query->rtable);
	if (source->rtekind != RTE_SUBQUERY || source->subquery == NULL)
		return false;
	parts->source = source->subquery;
	foreach_node(RangeTblEntry, rte, parts->source->rtable)
	{
		rt_index++;
		if (rte->rtekind != RTE_SUBQUERY || rte->subquery == NULL)
			continue;
		foreach_node(RangeTblEntry, inner, rte->subquery->rtable)
		{
			if (inner->rtekind == RTE_CTE && strcmp(inner->ctename, PROPOSED_CTE) == 0)
				parts->excluded = rte;
			if (inner->rtekind == RTE_RELATION && inner->relid == view && rte->lateral)
			{
				parts->seen_index = rt_index;
				parts->seen_read = inner;
			}
		}
	}
	if (parts->seen_read != NULL)
		parts->seen_join = join_of_seen(parts->source, parts->seen_index);
	return parts->excluded != NULL && parts->seen_join != NULL;
}

static JoinExpr *
join_of_seen(Query *source, int seen_index)
{
	JoinExpr   *join;

	if (list_length(source->jointree->fromlist) != 1 || !IsA(linitial(source->jointree->fromlist), JoinExpr))
		return NULL;
	join = linitial_node(JoinExpr, source->jointree->fromlist);
	if (join->jointype != JOIN_LEFT || !IsA(join->rarg, RangeTblRef) || ((RangeTblRef *) join->rarg)->rtindex != seen_index)
		return NULL;
	return join;
}

static List *
output_vars(Query *subquery, int rt_index, List **names)
{
	List	   *vars = NIL;

	*names = NIL;
	foreach_node(TargetEntry, entry, subquery->targetList)
	{
		if (entry->resjunk || entry->resname == NULL)
			continue;
		*names = lappend(*names, makeString(entry->resname));
		vars = lappend(vars, makeVar(rt_index, entry->resno, exprType((Node *) entry->expr), exprTypmod((Node *) entry->expr),
									 exprCollation((Node *) entry->expr), 0));
	}
	return vars;
}

static ColumnSwap *
swap_by_name(Oid data, List *names, List *exprs)
{
	ColumnSwap *swap = palloc0(sizeof(ColumnSwap));
	ListCell   *name;
	ListCell   *expr;
	Relation	storage = table_open(data, AccessShareLock);

	swap->data = data;
	swap->natts = RelationGetNumberOfAttributes(storage);
	table_close(storage, AccessShareLock);
	swap->by_attno = palloc0(sizeof(Node *) * (swap->natts + 1));
	forboth(name, names, expr, exprs)
	{
		AttrNumber	attno = get_attnum(data, strVal(lfirst(name)));

		if (attno > 0 && attno <= swap->natts && swap->by_attno[attno] == NULL)
			swap->by_attno[attno] = lfirst(expr);
	}
	return swap;
}

static Node *
swap_columns(Node *qual, ColumnSwap *swap)
{
	swap->levels_up = 0;
	return swap_mutator(copyObject(qual), swap);
}

static Node *
swap_mutator(Node *node, ColumnSwap *swap)
{
	if (node == NULL)
		return NULL;
	if (IsA(node, Var) && ((Var *) node)->varno == 1 && ((Var *) node)->varlevelsup == swap->levels_up)
	{
		Var		   *var = (Var *) node;
		Node	   *column = NULL;

		if (var->varattno > 0 && var->varattno <= swap->natts)
			column = swap->by_attno[var->varattno] ? copyObject(swap->by_attno[var->varattno]) : generated_value(swap, var->varattno);
		if (column == NULL)
			ereport(ERROR,
					(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
					 errmsg("a row-level security policy uses the whole row or a column that INSERT ... ON CONFLICT on a branched table does not carry")));
		column = rowbranch_checked_type(column, var->vartype);
		if (swap->levels_up > 0)
			IncrementVarSublevelsUp(column, swap->levels_up, 0);
		return column;
	}
	if (IsA(node, Query))
	{
		Node	   *mutated;

		swap->levels_up++;
		mutated = (Node *) query_tree_mutator((Query *) node, swap_mutator, swap, 0);
		swap->levels_up--;
		return mutated;
	}
	return expression_tree_mutator(node, swap_mutator, swap);
}

static Node *
generated_value(ColumnSwap *swap, AttrNumber attno)
{
	Relation	storage = table_open(swap->data, AccessShareLock);
	Node	   *value = NULL;

	if (TupleDescAttr(RelationGetDescr(storage), attno - 1)->attgenerated != '\0')
		value = on_swapped_columns(build_generation_expression(storage, attno), swap);
	table_close(storage, AccessShareLock);
	return value;
}

static Node *
on_swapped_columns(Node *node, ColumnSwap *swap)
{
	AttrNumber	attno;
	Node	   *column;
	Oid			type;
	int32		typmod;
	Oid			collation;

	if (node == NULL)
		return NULL;
	if (!IsA(node, Var))
		return expression_tree_mutator(node, on_swapped_columns, swap);
	attno = ((Var *) node)->varattno;
	if (attno == TableOidAttributeNumber)
		return (Node *) makeConst(OIDOID, -1, InvalidOid, sizeof(Oid), ObjectIdGetDatum(swap->data), false, true);
	get_atttypetypmodcoll(swap->data, attno, &type, &typmod, &collation);
	column = copyObject(swap->by_attno[attno]);
	if (column != NULL)
		column = coerce_to_target_type(NULL, column, exprType(column), type, typmod, COERCION_ASSIGNMENT, COERCE_IMPLICIT_CAST, -1);
	if (column == NULL)
		elog(ERROR, "rowbranch: no column \"%s\" in the rewritten INSERT ... ON CONFLICT", get_attname(swap->data, attno, false));
	return column;
}

static char *
key_column(Oid data)
{
	Relation	storage = table_open(data, AccessShareLock);
	Oid			pk = RelationGetPrimaryKeyIndex(storage, false);
	HeapTuple	tuple = SearchSysCache1(INDEXRELID, ObjectIdGetDatum(pk));
	Form_pg_index index;
	char	   *column = NULL;

	if (!HeapTupleIsValid(tuple))
		elog(ERROR, "rowbranch: no primary key on \"%s\"", RelationGetRelationName(storage));
	index = (Form_pg_index) GETSTRUCT(tuple);
	for (int i = 0; i < index->indnkeyatts && column == NULL; i++)
		if (strcmp(get_attname(data, index->indkey.values[i], false), "rb_branch") != 0)
			column = get_attname(data, index->indkey.values[i], false);
	ReleaseSysCache(tuple);
	table_close(storage, AccessShareLock);
	return column;
}

static Var *
inherited_column(Query *query, UpsertParts *parts, Node *key)
{
	RangeTblEntry *source = rt_fetch(parts->source_index, query->rtable);
	Node	   *joined = add_nulling_relids(key, NULL, bms_make_singleton(parts->seen_join->rtindex));
	TargetEntry *entry = makeTargetEntry((Expr *) joined, list_length(parts->source->targetList) + 1,
										 pstrdup(INHERITED_COLUMN), false);

	parts->source->targetList = lappend(parts->source->targetList, entry);
	source->eref->colnames = lappend(source->eref->colnames, makeString(pstrdup(INHERITED_COLUMN)));
	return makeVar(parts->source_index, entry->resno, exprType(key), exprTypmod(key), exprCollation(key), 0);
}

static Node *
null_test(Node *arg)
{
	NullTest   *test = makeNode(NullTest);

	test->arg = (Expr *) copyObject(arg);
	test->nulltesttype = IS_NULL;
	test->location = -1;
	return (Node *) test;
}

static Node *
row_check(Node *allowed, Oid view, bool is_using)
{
	Oid			argtypes[3] = {BOOLOID, REGCLASSOID, BOOLOID};

	return rowbranch_internal_call("row_allowed", argtypes,
								   list_make3(allowed,
											  makeConst(REGCLASSOID, -1, InvalidOid, sizeof(Oid), ObjectIdGetDatum(view), false, true),
											  makeBoolConst(is_using, false)),
								   BOOLOID, COERCE_EXPLICIT_CALL);
}

static void
add_qual(Query *query, Node *qual)
{
	query->hasSubLinks |= checkExprHasSubLink(qual);
	query->jointree->quals = query->jointree->quals == NULL ? qual :
		(Node *) makeBoolExpr(AND_EXPR, list_make2(query->jointree->quals, qual), -1);
}

static void
add_seen_qual(UpsertParts *parts, Node *qual)
{
	parts->source->hasSubLinks |= checkExprHasSubLink(qual);
	parts->seen_join->quals = make_and_qual(parts->seen_join->quals, qual);
}

static void
fence(Query *subquery)
{
	subquery->limitOffset = (Node *) makeConst(INT8OID, -1, InvalidOid, sizeof(int64), Int64GetDatum(0), false, FLOAT8PASSBYVAL);
}

static void
add_insert_checks(Query *proposed, List *checks)
{
	CaseExpr   *checked_first;
	CaseWhen   *allowed;

	if (checks == NIL)
		return;
	proposed->hasSubLinks |= checkExprHasSubLink((Node *) checks);
	if (proposed->jointree->quals == NULL)
	{
		proposed->jointree->quals = (Node *) make_ands_explicit(checks);
		return;
	}
	checked_first = makeNode(CaseExpr);
	allowed = makeNode(CaseWhen);
	allowed->expr = make_ands_explicit(checks);
	allowed->result = (Expr *) proposed->jointree->quals;
	allowed->location = -1;
	checked_first->casetype = BOOLOID;
	checked_first->args = list_make1(allowed);
	checked_first->defresult = (Expr *) makeBoolConst(false, false);
	checked_first->location = -1;
	proposed->jointree->quals = (Node *) checked_first;
}

static WithCheckOption *
storage_check(WithCheckOption *check, int result, Oid data, WCOKind kind, bool unless_dead)
{
	WithCheckOption *mapped = copyObject(check);

	ChangeVarNodes(mapped->qual, 1, result, 0);
	if (unless_dead)
		mapped->qual = (Node *) makeBoolExpr(OR_EXPR,
											 list_make2(makeVar(result, get_attnum(data, "rb_dead"), BOOLOID, -1, InvalidOid, 0),
														mapped->qual), -1);
	mapped->kind = kind;
	return mapped;
}

Datum
rowbranch_row_allowed(PG_FUNCTION_ARGS)
{
	if (PG_ARGISNULL(0) || !PG_GETARG_BOOL(0))
		ereport(ERROR,
				(errcode(ERRCODE_INSUFFICIENT_PRIVILEGE),
				 PG_GETARG_BOOL(2) ?
				 errmsg("new row violates row-level security policy (USING expression) for table \"%s\"",
						get_rel_name(PG_GETARG_OID(1))) :
				 errmsg("new row violates row-level security policy for table \"%s\"", get_rel_name(PG_GETARG_OID(1)))));
	PG_RETURN_BOOL(true);
}

void
rowbranch_policy_write_end(Query *query, PolicyWrite *write)
{
	List	   *quals;
	List	   *checks;
	bool		has_security;
	RangeTblEntry *read;
	Query	   *level;
	int			rt_index;
	int			result = query->resultRelation;
	bool		is_key_update = result > 0 && is_key_update_of(query, write);

	if (result <= 0 || (rt_fetch(result, query->rtable)->relid != write->data && !is_key_update))
		return;
	if (write->is_merge)
	{
		merge_write_policies(query, write);
		return;
	}
	policies_for(write->view, write->data, write->command, write->required, write->check_as, NULL, false, &quals, &checks,
				 &has_security);
	query->hasRowSecurity |= has_security;
	if (quals == NIL && checks == NIL && !(is_key_update && has_security))
		return;
	read = target_read(query, write->view, &level, &rt_index);
	if (read == NULL)
		ereport(ERROR,
				(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
				 errmsg("row-level security of \"%s\" is not applied to this statement on a branched table",
						get_rel_name(write->view))));
	recheck_after_wait(is_key_update ? moved_write(query) : query, quals);
	read->securityQuals = list_concat(read->securityQuals, on_view(quals, write->view, write->data, rt_index));
	if (!is_key_update)
	{
		query->withCheckOptions = list_concat(query->withCheckOptions, storage_checks(checks, result, write->data, write->view));
		return;
	}
	if (read->securityQuals == NIL)
		read->securityQuals = list_make1(makeBoolConst(true, false));
}

static Query *
moved_write(Query *query)
{
	foreach_node(CommonTableExpr, cte, query->cteList)
		if (strcmp(cte->ctename, MOVED_CTE) == 0 && IsA(cte->ctequery, Query))
			return (Query *) cte->ctequery;
	elog(ERROR, "rowbranch: no moved rows in the rewritten key update");
	return NULL;
}

static void
recheck_after_wait(Query *write, List *quals)
{
	OnConflictExpr *conflict = write->onConflict;
	List	   *rest = NIL;
	Node	   *not_dead;
	List	   *mapped = NIL;

	if (quals == NIL)
		return;
	if (conflict == NULL || conflict->action != ONCONFLICT_UPDATE || conflict->onConflictWhere == NULL)
		elog(ERROR, "rowbranch: the rewritten write has no ON CONFLICT DO UPDATE ... WHERE");
	foreach_ptr(Node, qual, quals)
	{
		Node	   *storage_qual = copyObject(qual);

		ChangeVarNodes(storage_qual, 1, write->resultRelation, 0);
		mapped = lappend(mapped, storage_qual);
	}
	not_dead = conflict->onConflictWhere;
	if (is_andclause(not_dead))
	{
		rest = list_copy_tail(((BoolExpr *) not_dead)->args, 1);
		not_dead = linitial(((BoolExpr *) not_dead)->args);
	}
	conflict->onConflictWhere = (Node *) make_andclause(lcons(not_dead, list_concat(mapped, rest)));
	write->hasSubLinks |= checkExprHasSubLink((Node *) mapped);
}

static void
check_last_after_wait(Query *write, Node *check)
{
	OnConflictExpr *conflict = write->onConflict;

	if (conflict == NULL || conflict->action != ONCONFLICT_UPDATE || conflict->onConflictWhere == NULL)
		elog(ERROR, "rowbranch: the rewritten write has no ON CONFLICT DO UPDATE ... WHERE");
	conflict->onConflictWhere = (Node *) make_andclause(list_make2(conflict->onConflictWhere, check));
	write->hasSubLinks |= checkExprHasSubLink(check);
}

static bool
is_key_update_of(Query *query, PolicyWrite *write)
{
	return query->commandType == CMD_INSERT && rt_fetch(query->resultRelation, query->rtable)->relid == write->view;
}

static void
merge_write_policies(Query *query, PolicyWrite *write)
{
	List	   *quals;
	List	   *checks;
	List	   *updated = NIL;
	bool		has_security;
	Query	   *level;
	int			rt_index;
	RangeTblEntry *read;
	WCOKind		before = write->command == CMD_UPDATE ? WCO_RLS_MERGE_UPDATE_CHECK : WCO_RLS_MERGE_DELETE_CHECK;

	policies_for(write->view, write->data, CMD_MERGE, write->required, write->check_as, NULL, false, &quals, &checks,
				 &has_security);
	query->hasRowSecurity |= has_security;
	if (quals == NIL && checks == NIL)
		return;
	read = target_read(query, write->view, &level, &rt_index);
	if (read == NULL || level->commandType != CMD_SELECT)
		ereport(ERROR,
				(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
				 errmsg("row-level security of \"%s\" is not applied to this statement on a branched table",
						get_rel_name(write->view))));
	recheck_after_wait(query, quals);
	read->securityQuals = list_concat(read->securityQuals, on_view(quals, write->view, write->data, rt_index));
	if (read->securityQuals == NIL)
		read->securityQuals = list_make1(makeBoolConst(true, false));
	level->hasSubLinks |= checkExprHasSubLink((Node *) read->securityQuals);
	foreach_node(WithCheckOption, check, checks)
	{
		if (check->kind == before)
		{
			add_output(level, row_check(linitial(on_view(list_make1(copyObject(check->qual)), write->view, write->data, rt_index)),
										write->view, true));
			check_last_after_wait(query, row_check(storage_check(check, query->resultRelation, write->data, check->kind, false)->qual,
												   write->view, true));
		}
		else if (check->kind == WCO_RLS_UPDATE_CHECK && write->command == CMD_UPDATE)
			updated = lappend(updated, check);
	}
	query->withCheckOptions = list_concat(query->withCheckOptions,
										  storage_checks(updated, query->resultRelation, write->data, write->view));
	query->hasSubLinks |= checkExprHasSubLink((Node *) query->withCheckOptions);
}

static void
add_output(Query *query, Node *expr)
{
	query->targetList = lappend(query->targetList, makeTargetEntry((Expr *) expr, list_length(query->targetList) + 1,
																   pstrdup(MERGE_CHECK_COLUMN), true));
	query->hasSubLinks |= checkExprHasSubLink(expr);
}

bool
rowbranch_policies_before_plan(Query *parse)
{
	bool		depends_on_role = false;
	List	   *outer = applying_policies;

	applying_policies = NIL;
	plan_walker((Node *) parse, &depends_on_role);
	applying_policies = outer;
	return depends_on_role;
}

static bool
plan_walker(Node *node, void *context)
{
	if (node == NULL)
		return false;
	if (IsA(node, Query))
	{
		Query	   *query = (Query *) node;
		RangeTblEntry *result = query->resultRelation > 0 ? rt_fetch(query->resultRelation, query->rtable) : NULL;
		int			rt_index = 0;

		unforce_storage(query, result);
		if (result != NULL && result->rtekind == RTE_RELATION && result->relkind == RELKIND_VIEW && result->perminfoindex != 0 &&
			(query->commandType == CMD_INSERT || query->commandType == CMD_UPDATE) && query->onConflict == NULL &&
			OidIsValid(rowbranch_data_of(result->relid)))
			*(bool *) context |= trigger_checks(query, result, rowbranch_data_of(result->relid));
		foreach_node(RangeTblEntry, rte, query->rtable)
		{
			Oid			data;
			RangeTblEntry *candidate;
			Query	   *candidates;

			rt_index++;
			if (is_lock_recheck(rte, &candidate, &candidates))
			{
				lock_recheck_policies(query, rte, rt_index, candidate, candidates, context);
				continue;
			}
			if (rte->rtekind != RTE_SUBQUERY || rte->relkind != RELKIND_VIEW || !OidIsValid(rte->relid) ||
				rte->subquery == NULL)
				continue;
			data = rowbranch_data_of(rte->relid);
			if (!OidIsValid(data))
				continue;
			if (rte->securityQuals == NIL && rte->perminfoindex != 0)
			{
				bool		is_target = result != NULL && result != rte && result->relid == rte->relid &&
					result->perminfoindex == rte->perminfoindex;

				*(bool *) context |= view_policies(query, rte, rt_index, data, is_target ? query->commandType : CMD_SELECT);
				if (checkExprHasSubLink((Node *) rte->securityQuals))
					walk_policy_reads(rte->securityQuals, rte->relid, data, context);
			}
			if (is_filtered(rte->securityQuals))
				barrier((Node *) rte->subquery, rte);
		}
		return query_tree_walker(query, plan_walker, context, 0);
	}
	return expression_tree_walker(node, plan_walker, context);
}

static bool
is_lock_recheck(RangeTblEntry *rte, RangeTblEntry **candidate, Query **candidates)
{
	RangeTblEntry *lock;
	RangeTblEntry *read;

	if (rte->rtekind != RTE_SUBQUERY || rte->subquery == NULL || OidIsValid(rte->relid) ||
		list_length(rte->subquery->rtable) != 1)
		return false;
	lock = linitial_node(RangeTblEntry, rte->subquery->rtable);
	if (lock->rtekind != RTE_SUBQUERY || lock->subquery == NULL || lock->alias == NULL ||
		strcmp(lock->alias->aliasname, LOCK_ALIAS) != 0 || lock->subquery->rtable == NIL)
		return false;
	read = linitial_node(RangeTblEntry, lock->subquery->rtable);
	if (read->rtekind != RTE_SUBQUERY || read->relkind != RELKIND_VIEW || read->alias == NULL ||
		strcmp(read->alias->aliasname, LOCK_CANDIDATE) != 0 || read->perminfoindex == 0 ||
		!OidIsValid(rowbranch_data_of(read->relid)))
		return false;
	*candidate = read;
	*candidates = lock->subquery;
	return true;
}

static void
lock_recheck_policies(Query *query, RangeTblEntry *rte, int rt_index, RangeTblEntry *candidate, Query *candidates,
					  void *context)
{
	RTEPermissionInfo *perms = getRTEPermissionInfo(candidates->rteperminfos, candidate);
	Oid			data = rowbranch_data_of(candidate->relid);
	List	   *quals;
	List	   *checks;
	bool		has_security;

	if (rte->securityQuals != NIL)
		return;
	policies_for(candidate->relid, data, CMD_SELECT, perms->requiredPerms, perms->checkAsUser, NULL, false, &quals, &checks,
				 &has_security);
	query->hasRowSecurity |= has_security;
	*(bool *) context |= has_security;
	quals = stored_columns_only(quals, data);
	if (!is_locked_row_readable(quals, candidate->relid, data))
		return;
	rte->securityQuals = on_view(quals, candidate->relid, data, rt_index);
	if (checkExprHasSubLink((Node *) rte->securityQuals))
	{
		query->hasSubLinks = true;
		walk_policy_reads(rte->securityQuals, candidate->relid, data, context);
	}
	if (is_filtered(rte->securityQuals))
		barrier((Node *) rte->subquery, rte);
}

static List *
stored_columns_only(List *quals, Oid data)
{
	Relation	storage = table_open(data, AccessShareLock);
	List	   *expanded = NIL;

	foreach_ptr(Node, qual, quals)
		expanded = lappend(expanded, expand_generated_columns_in_expr(qual, storage, 1));
	table_close(storage, AccessShareLock);
	return expanded;
}

static bool
is_locked_row_readable(List *quals, Oid view, Oid data)
{
	ColumnRefs	refs = {NULL, 0};
	Oid			user = GetUserId();
	int			member = -1;

	if (pg_class_aclcheck(view, user, ACL_SELECT) == ACLCHECK_OK)
		return true;
	collect_columns((Node *) quals, &refs);
	while ((member = bms_next_member(refs.attnos, member)) >= 0)
	{
		AttrNumber	attno = member + FirstLowInvalidHeapAttributeNumber;
		AttrNumber	view_attno;

		if (attno <= 0)
			return false;
		view_attno = get_attnum(view, get_attname(data, attno, false));
		if (view_attno == InvalidAttrNumber || pg_attribute_aclcheck(view, view_attno, user, ACL_SELECT) != ACLCHECK_OK)
			return false;
	}
	return true;
}

static bool
collect_columns(Node *node, ColumnRefs *refs)
{
	bool		found;

	if (node == NULL)
		return false;
	if (IsA(node, Var))
	{
		if (((Var *) node)->varno == 1 && ((Var *) node)->varlevelsup == refs->depth)
			refs->attnos = bms_add_member(refs->attnos, ((Var *) node)->varattno - FirstLowInvalidHeapAttributeNumber);
		return false;
	}
	if (!IsA(node, Query))
		return expression_tree_walker(node, collect_columns, refs);
	refs->depth++;
	found = query_tree_walker((Query *) node, collect_columns, refs, 0);
	refs->depth--;
	return found;
}

static void
walk_policy_reads(List *quals, Oid view, Oid data, void *context)
{
	if (list_member_oid(applying_policies, data))
		ereport(ERROR, (errcode(ERRCODE_INVALID_OBJECT_DEFINITION),
						errmsg("infinite recursion detected in policy for relation \"%s\"", get_rel_name(view))));
	applying_policies = lappend_oid(applying_policies, data);
	expression_tree_walker((Node *) quals, plan_walker, context);
	applying_policies = list_delete_last(applying_policies);
}

static void
unforce_storage(Query *query, RangeTblEntry *result)
{
	List	   *kept = NIL;
	char	   *storage;

	foreach_node(RangeTblEntry, rte, query->rtable)
		if (rte->securityQuals != NIL && is_forced_for_owner(query, rte))
			rte->securityQuals = NIL;
	if (result == NULL || query->withCheckOptions == NIL || !is_forced_for_owner(query, result))
		return;
	storage = get_rel_name(result->relid);
	foreach_node(WithCheckOption, check, query->withCheckOptions)
		if (check->kind == WCO_VIEW_CHECK || check->relname == NULL || strcmp(check->relname, storage) != 0)
			kept = lappend(kept, check);
	query->withCheckOptions = kept;
}

static bool
is_forced_for_owner(Query *query, RangeTblEntry *rte)
{
	HeapTuple	tuple;
	Form_pg_class form;
	bool		is_forced;
	RTEPermissionInfo *perms;

	if (rte->rtekind != RTE_RELATION || rte->perminfoindex == 0)
		return false;
	tuple = SearchSysCache1(RELOID, ObjectIdGetDatum(rte->relid));
	if (!HeapTupleIsValid(tuple))
		return false;
	form = (Form_pg_class) GETSTRUCT(tuple);
	is_forced = form->relrowsecurity && form->relforcerowsecurity && strncmp(NameStr(form->relname), "data_", 5) == 0 &&
		form->relnamespace == get_namespace_oid("rowbranch", true);
	ReleaseSysCache(tuple);
	if (!is_forced)
		return false;
	perms = getRTEPermissionInfo(query->rteperminfos, rte);
	return object_ownercheck(RelationRelationId, rte->relid, OidIsValid(perms->checkAsUser) ? perms->checkAsUser : GetUserId());
}

static bool
view_policies(Query *query, RangeTblEntry *rte, int rt_index, Oid data, CmdType command)
{
	RTEPermissionInfo *perms = getRTEPermissionInfo(query->rteperminfos, rte);
	List	   *quals;
	List	   *checks;
	bool		has_security;

	if (command == CMD_MERGE)
		return merge_policies(query, rte, rt_index, data);
	policies_for(rte->relid, data, command, perms->requiredPerms, perms->checkAsUser, NULL, false, &quals, &checks,
				 &has_security);
	query->hasRowSecurity |= has_security;
	rte->securityQuals = on_view(quals, rte->relid, data, rt_index);
	query->hasSubLinks |= checkExprHasSubLink((Node *) rte->securityQuals);
	return has_security;
}

static bool
merge_policies(Query *query, RangeTblEntry *read, int rt_index, Oid data)
{
	RTEPermissionInfo *perms = getRTEPermissionInfo(query->rteperminfos, read);
	List	   *quals;
	List	   *checks;
	bool		has_security;

	policies_for(read->relid, data, CMD_MERGE, perms->requiredPerms, perms->checkAsUser, NULL, query->returningList != NIL,
				 &quals, &checks, &has_security);
	query->hasRowSecurity |= has_security;
	read->securityQuals = on_view(quals, read->relid, data, rt_index);
	foreach_node(WithCheckOption, check, checks)
	{
		check->qual = linitial(on_view(list_make1(check->qual), read->relid, data, query->resultRelation));
		if (check->kind == WCO_RLS_INSERT_CHECK || check->kind == WCO_RLS_UPDATE_CHECK)
			after_action(check, check->kind == WCO_RLS_INSERT_CHECK ? "INSERT" : "UPDATE", read->relid);
		query->withCheckOptions = lappend(query->withCheckOptions, check);
	}
	query->hasSubLinks |= checkExprHasSubLink((Node *) read->securityQuals) ||
		checkExprHasSubLink((Node *) query->withCheckOptions);
	return has_security;
}

static void
after_action(WithCheckOption *check, const char *action, Oid view)
{
	MergeSupportFunc *current = makeNode(MergeSupportFunc);
	OpExpr	   *is_action;

	current->msftype = TEXTOID;
	current->msfcollid = DEFAULT_COLLATION_OID;
	current->location = -1;
	is_action = (OpExpr *) make_opclause(TextEqualOperator, BOOLOID, false, (Expr *) current,
										 (Expr *) makeConst(TEXTOID, -1, DEFAULT_COLLATION_OID, -1,
															CStringGetTextDatum(action), false, false),
										 InvalidOid, DEFAULT_COLLATION_OID);
	set_opfuncid(is_action);
	check->qual = (Node *) makeBoolExpr(OR_EXPR,
										list_make2(makeBoolExpr(NOT_EXPR, list_make1(is_action), -1),
												   row_check(check->qual, view, false)), -1);
	check->kind = WCO_VIEW_CHECK;
	check->cascaded = false;
}

static bool
trigger_checks(Query *query, RangeTblEntry *target, Oid data)
{
	RTEPermissionInfo *perms = getRTEPermissionInfo(query->rteperminfos, target);
	CmdType		command = perms->requiredPerms & ACL_INSERT ? CMD_INSERT : CMD_UPDATE;
	WCOKind		kind = command == CMD_INSERT ? WCO_RLS_INSERT_CHECK : WCO_RLS_UPDATE_CHECK;
	List	   *quals;
	List	   *checks;
	bool		has_security;

	policies_for(target->relid, data, command, perms->requiredPerms, perms->checkAsUser, NULL, false, &quals,
				 &checks, &has_security);
	query->hasRowSecurity |= has_security;
	foreach_node(WithCheckOption, check, checks)
	{
		if (check->kind != kind)
			continue;
		check->qual = row_check(linitial(on_view(list_make1(check->qual), target->relid, data, query->resultRelation)),
								target->relid, false);
		check->kind = WCO_VIEW_CHECK;
		check->cascaded = false;
		query->hasSubLinks |= checkExprHasSubLink(check->qual);
		query->withCheckOptions = lappend(query->withCheckOptions, check);
	}
	return has_security;
}

static bool
is_filtered(List *quals)
{
	foreach_ptr(Node, qual, quals)
		if (!IsA(qual, Const) || ((Const *) qual)->constisnull || !DatumGetBool(((Const *) qual)->constvalue))
			return true;
	return false;
}

static void
barrier(Node *subquery, RangeTblEntry *rte)
{
	Query	   *query = (Query *) subquery;

	rte->security_barrier = true;
	if (query->setOperations == NULL)
		return;
	foreach_node(RangeTblEntry, arm, query->rtable)
		if (arm->rtekind == RTE_SUBQUERY && arm->subquery != NULL)
			barrier((Node *) arm->subquery, arm);
}

Node *
rowbranch_policy_utility(Node *stmt, bool *is_storage)
{
	Oid			data;
	Oid			view;

	*is_storage = false;
	if (IsA(stmt, AlterTableStmt))
	{
		AlterTableStmt *alter = (AlterTableStmt *) stmt;
		AlterTableStmt *rewritten;

		if (alter->cmds == NIL)
			return stmt;
		foreach_node(AlterTableCmd, cmd, alter->cmds)
			if (cmd->subtype != AT_EnableRowSecurity && cmd->subtype != AT_DisableRowSecurity &&
				cmd->subtype != AT_ForceRowSecurity && cmd->subtype != AT_NoForceRowSecurity)
				return stmt;
		view = enabled_view_of(alter->relation, &data);
		if (!OidIsValid(view))
			return stmt;
		rewritten = copyObject(alter);
		rewritten->relation = storage_range(view, data);
		rewritten->objtype = OBJECT_TABLE;
		*is_storage = true;
		return (Node *) rewritten;
	}
	if (IsA(stmt, CreatePolicyStmt))
	{
		CreatePolicyStmt *rewritten;

		view = enabled_view_of(((CreatePolicyStmt *) stmt)->table, &data);
		if (!OidIsValid(view))
			return stmt;
		rewritten = copyObject((CreatePolicyStmt *) stmt);
		rewritten->table = storage_range(view, data);
		rename_table(rewritten->qual, view, data);
		rename_table(rewritten->with_check, view, data);
		*is_storage = true;
		return (Node *) rewritten;
	}
	if (IsA(stmt, AlterPolicyStmt))
	{
		AlterPolicyStmt *rewritten;

		view = enabled_view_of(((AlterPolicyStmt *) stmt)->table, &data);
		if (!OidIsValid(view))
			return stmt;
		rewritten = copyObject((AlterPolicyStmt *) stmt);
		rewritten->table = storage_range(view, data);
		rename_table(rewritten->qual, view, data);
		rename_table(rewritten->with_check, view, data);
		*is_storage = true;
		return (Node *) rewritten;
	}
	if (IsA(stmt, RenameStmt) && ((RenameStmt *) stmt)->renameType == OBJECT_POLICY)
	{
		RenameStmt *rewritten;

		view = enabled_view_of(((RenameStmt *) stmt)->relation, &data);
		if (!OidIsValid(view))
			return stmt;
		rewritten = copyObject((RenameStmt *) stmt);
		rewritten->relation = storage_range(view, data);
		*is_storage = true;
		return (Node *) rewritten;
	}
	if (IsA(stmt, DropStmt) && ((DropStmt *) stmt)->removeType == OBJECT_POLICY && list_length(((DropStmt *) stmt)->objects) == 1)
	{
		DropStmt   *rewritten;
		List	   *names = linitial(((DropStmt *) stmt)->objects);
		RangeVar   *relation;
		RangeVar   *storage;

		if (list_length(names) < 2)
			return stmt;
		relation = makeRangeVarFromNameList(list_truncate(list_copy(names), list_length(names) - 1));
		view = enabled_view_of(relation, &data);
		if (!OidIsValid(view))
			return stmt;
		storage = storage_range(view, data);
		rewritten = copyObject((DropStmt *) stmt);
		rewritten->objects = list_make1(list_make3(makeString(storage->schemaname), makeString(storage->relname),
												   copyObject(llast(names))));
		*is_storage = true;
		return (Node *) rewritten;
	}
	return stmt;
}

static Oid
enabled_view_of(RangeVar *relation, Oid *data)
{
	Oid			view = RangeVarGetRelid(relation, NoLock, true);

	*data = OidIsValid(view) ? rowbranch_data_of(view) : InvalidOid;
	if (!OidIsValid(*data))
		return InvalidOid;
	if (!object_ownercheck(RelationRelationId, view, GetUserId()))
		aclcheck_error(ACLCHECK_NOT_OWNER, OBJECT_TABLE, get_rel_name(view));
	return view;
}

static RangeVar *
storage_range(Oid view, Oid data)
{
	return makeRangeVar(get_namespace_name(get_rel_namespace(data)), get_rel_name(data), -1);
}

static void
rename_table(Node *expr, Oid view, Oid data)
{
	TableNames	names;

	names.schema = get_namespace_name(get_rel_namespace(view));
	names.name = get_rel_name(view);
	names.storage_schema = get_namespace_name(get_rel_namespace(data));
	names.storage_name = get_rel_name(data);
	rename_walker(expr, &names);
}

static bool
rename_walker(Node *node, void *context)
{
	TableNames *names = (TableNames *) context;

	if (node == NULL)
		return false;
	if (IsA(node, ColumnRef))
	{
		rename_reference((ColumnRef *) node, names);
		return false;
	}
	if (IsA(node, SelectStmt) && binds_name(((SelectStmt *) node)->fromClause, names->name))
		return false;
	return raw_expression_tree_walker(node, rename_walker, context);
}

static void
rename_reference(ColumnRef *ref, TableNames *names)
{
	int			count = list_length(ref->fields);
	int			at = -1;

	if (count == 4 && is_field(ref, 0, get_database_name(MyDatabaseId)) && is_field(ref, 1, names->schema) &&
		is_field(ref, 2, names->name))
		at = 1;
	else if (count == 3 && is_field(ref, 0, names->schema) && is_field(ref, 1, names->name))
		at = 0;
	if (at >= 0)
	{
		list_nth_cell(ref->fields, at)->ptr_value = makeString(pstrdup(names->storage_schema));
		list_nth_cell(ref->fields, at + 1)->ptr_value = makeString(pstrdup(names->storage_name));
	}
	else if ((count == 2 || count == 3) && is_field(ref, 0, names->name))
		linitial(ref->fields) = makeString(pstrdup(names->storage_name));
}

static bool
is_field(ColumnRef *ref, int at, const char *name)
{
	Node	   *field = list_nth(ref->fields, at);

	return name != NULL && IsA(field, String) && strcmp(strVal(field), name) == 0;
}

static bool
binds_name(List *from, const char *name)
{
	foreach_ptr(Node, item, from)
	{
		Alias	   *alias = NULL;

		if (IsA(item, RangeVar))
		{
			RangeVar   *range = (RangeVar *) item;

			if (strcmp(range->alias != NULL ? range->alias->aliasname : range->relname, name) == 0)
				return true;
			continue;
		}
		if (IsA(item, JoinExpr) &&
			binds_name(list_make2(((JoinExpr *) item)->larg, ((JoinExpr *) item)->rarg), name))
			return true;
		if (IsA(item, JoinExpr))
			alias = ((JoinExpr *) item)->alias;
		else if (IsA(item, RangeSubselect))
			alias = ((RangeSubselect *) item)->alias;
		else if (IsA(item, RangeFunction))
			alias = ((RangeFunction *) item)->alias;
		if (alias != NULL && strcmp(alias->aliasname, name) == 0)
			return true;
	}
	return false;
}

static void
policies_for(Oid view, Oid data, CmdType command, AclMode required, Oid check_as, OnConflictExpr *conflict,
			 bool has_returning, List **quals, List **checks, bool *has_security)
{
	Query	   *probe = makeNode(Query);
	RangeTblEntry *rte = makeNode(RangeTblEntry);
	RTEPermissionInfo *perms = makeNode(RTEPermissionInfo);
	Relation	storage = table_open(data, AccessShareLock);
	bool		has_sublinks = false;

	rte->rtekind = RTE_RELATION;
	rte->relid = data;
	rte->relkind = RELKIND_RELATION;
	rte->rellockmode = AccessShareLock;
	rte->perminfoindex = 1;
	rte->inh = true;
	perms->relid = data;
	perms->inh = true;
	perms->requiredPerms = required;
	perms->checkAsUser = check_as;
	probe->commandType = command;
	probe->rtable = list_make1(rte);
	probe->rteperminfos = list_make1(perms);
	probe->resultRelation = command == CMD_SELECT ? 0 : 1;
	probe->onConflict = conflict;
	probe->returningList = has_returning ? list_make1(makeTargetEntry((Expr *) makeBoolConst(true, false), 1, NULL, false)) : NIL;
	get_row_security_policies(probe, rte, 1, quals, checks, has_security, &has_sublinks);
	table_close(storage, AccessShareLock);
	foreach_node(WithCheckOption, check, *checks)
		check->relname = get_rel_name(view);
	if (has_sublinks)
	{
		rewrite_sublinks((Node *) *quals, NULL);
		rewrite_sublinks((Node *) *checks, NULL);
	}
}

static bool
rewrite_sublinks(Node *node, void *context)
{
	if (node == NULL)
		return false;
	if (IsA(node, SubLink))
	{
		SubLink    *sublink = (SubLink *) node;

		AcquireRewriteLocks((Query *) sublink->subselect, true, false);
		sublink->subselect = (Node *) linitial_node(Query, QueryRewrite((Query *) sublink->subselect));
		return rewrite_sublinks(sublink->testexpr, context);
	}
	return expression_tree_walker(node, rewrite_sublinks, context);
}

static List *
on_view(List *quals, Oid view, Oid data, int rt_index)
{
	Relation	viewrel = relation_open(view, AccessShareLock);
	Relation	storage = table_open(data, AccessShareLock);
	AttrMap    *map = build_attrmap_by_name(RelationGetDescr(viewrel), RelationGetDescr(storage), true);
	List	   *mapped = NIL;
	ListCell   *cell;

	foreach(cell, quals)
	{
		bool		has_whole_row = false;
		Node	   *qual = map_variable_attnos(lfirst(cell), 1, 0, map, InvalidOid, &has_whole_row);

		if (has_whole_row)
			ereport(ERROR,
					(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
					 errmsg("a row-level security policy of \"%s\" uses the whole row, which branched tables do not support",
							RelationGetRelationName(viewrel))));
		if (rt_index != 1)
			ChangeVarNodes(qual, 1, rt_index, 0);
		mapped = lappend(mapped, qual);
	}
	table_close(storage, AccessShareLock);
	relation_close(viewrel, AccessShareLock);
	return mapped;
}

static RangeTblEntry *
target_read(Query *query, Oid view, Query **level, int *rt_index)
{
	RangeTblEntry *read = NULL;

	foreach_node(RangeTblEntry, rte, query->rtable)
		if (read == NULL && rte->rtekind == RTE_SUBQUERY && rte->subquery != NULL)
			read = first_view_read(rte->subquery, view, level, rt_index);
	foreach_node(CommonTableExpr, cte, query->cteList)
		if (read == NULL && strcmp(cte->ctename, MOVED_CTE) == 0 && IsA(cte->ctequery, Query))
			read = first_view_read((Query *) cte->ctequery, view, level, rt_index);
	return read;
}

static RangeTblEntry *
first_view_read(Query *query, Oid view, Query **level, int *rt_index)
{
	Node	   *first;
	RangeTblEntry *rte;

	if (query->jointree == NULL || query->jointree->fromlist == NIL)
		return NULL;
	first = linitial(query->jointree->fromlist);
	while (IsA(first, JoinExpr))
		first = ((JoinExpr *) first)->larg;
	if (!IsA(first, RangeTblRef))
		return NULL;
	rte = rt_fetch(((RangeTblRef *) first)->rtindex, query->rtable);
	if (rte->rtekind == RTE_RELATION && rte->relid == view)
	{
		*level = query;
		*rt_index = ((RangeTblRef *) first)->rtindex;
		return rte;
	}
	if (rte->rtekind == RTE_SUBQUERY && rte->subquery != NULL)
		return first_view_read(rte->subquery, view, level, rt_index);
	return NULL;
}

static List *
storage_checks(List *checks, int result, Oid data, Oid view)
{
	List	   *mapped = NIL;
	AttrNumber	dead = get_attnum(data, "rb_dead");

	foreach_node(WithCheckOption, check, checks)
	{
		Node	   *qual = copyObject(check->qual);
		Var		   *is_dead = makeVar(result, dead, BOOLOID, -1, InvalidOid, 0);
		WithCheckOption *on_insert;

		ChangeVarNodes(qual, 1, result, 0);
		qual = (Node *) makeBoolExpr(OR_EXPR, list_make2(is_dead, qual), -1);
		check->qual = qual;
		check->kind = WCO_RLS_UPDATE_CHECK;
		on_insert = copyObject(check);
		on_insert->kind = WCO_RLS_INSERT_CHECK;
		mapped = lappend(lappend(mapped, check), on_insert);
	}
	return mapped;
}
