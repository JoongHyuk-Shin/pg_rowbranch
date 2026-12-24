#include "postgres.h"

#include "access/sysattr.h"
#include "catalog/pg_class.h"
#include "catalog/pg_constraint.h"
#include "catalog/pg_inherits.h"
#include "nodes/makefuncs.h"
#include "nodes/nodeFuncs.h"
#include "optimizer/optimizer.h"
#include "optimizer/tlist.h"
#include "parser/parsetree.h"
#include "rewrite/rewriteManip.h"

#include "rowbranch.h"

#define SOURCE_MARK "rb_source: rows a write on a branch reads once, as named by pg_rowbranch"
#define SOURCE_ALIAS "rb_source"

typedef struct SourcePlace
{
	Query	   *reader;
	int			depth;
	bool		leaves_one_read_twice;
} SourcePlace;

typedef struct WithQueriesBetween
{
	int			depth;
	int			depth_of_the_source;
} WithQueriesBetween;

static void materialize_with_queries(List *with_queries);
static void move_to_with_query(Query **source, SourcePlace *place);
static bool source_walker(Node *node, void *context);
static bool can_be_read_once(Query *source, SourcePlace *place);
static bool with_query_between_walker(Node *node, void *context);
static bool chance_walker(Node *node, void *context);
static bool gives_rows_by_chance(Query *source);
static bool is_absent(Node *limit, bool is_offset);
static bool has_a_window_over_every_row(Query *source);
static bool are_windows_ordered_by_a_key(Query *source);

bool
rowbranch_read_sources_once(Query *reader, List *outer_with_queries)
{
	Query		reach = {.type = T_Query,.rtable = reader->rtable,.jointree = reader->jointree,.mergeJoinCondition = reader->mergeJoinCondition,
	.mergeActionList = reader->mergeActionList};
	SourcePlace place = {0};

	materialize_with_queries(reader->cteList);
	materialize_with_queries(outer_with_queries);
	place.reader = reader;
	(void) source_walker((Node *) &reach, &place);
	return !place.leaves_one_read_twice;
}

static void
materialize_with_queries(List *with_queries)
{
	foreach_node(CommonTableExpr, with_query, with_queries)
	{
		if (with_query->ctematerialized == CTEMaterializeNever && chance_walker(with_query->ctequery, NULL))
			with_query->ctematerialized = CTEMaterializeAlways;
	}
}

static void
move_to_with_query(Query **source, SourcePlace *place)
{
	Query	   *reader = place->reader;
	CommonTableExpr *with_query = makeNode(CommonTableExpr);
	RangeTblEntry *reference = makeNode(RangeTblEntry);
	RangeTblRef *from = makeNode(RangeTblRef);
	Query	   *rows = makeNode(Query);

	foreach_node(TargetEntry, column, (*source)->targetList)
	{
		Oid			type = exprType((Node *) column->expr);
		int32		type_modifier = exprTypmod((Node *) column->expr);
		Oid			collation = exprCollation((Node *) column->expr);
		char	   *name = column->resname != NULL ? pstrdup(column->resname) : "?column?";

		if (column->resjunk)
			continue;
		with_query->ctecolnames = lappend(with_query->ctecolnames, makeString(name));
		with_query->ctecoltypes = lappend_oid(with_query->ctecoltypes, type);
		with_query->ctecoltypmods = lappend_int(with_query->ctecoltypmods, type_modifier);
		with_query->ctecolcollations = lappend_oid(with_query->ctecolcollations, collation);
		rows->targetList = lappend(rows->targetList,
								   makeTargetEntry((Expr *) makeVar(1, column->resno, type, type_modifier, collation, 0), column->resno, name, false));
	}
	IncrementVarSublevelsUp((Node *) *source, 1 - place->depth, 1);
	with_query->ctename = psprintf("%s, %d", SOURCE_MARK, list_length(reader->cteList) + 1);
	with_query->ctematerialized = CTEMaterializeAlways;
	with_query->ctequery = (Node *) *source;
	with_query->cterefcount = 1;
	with_query->location = -1;
	reader->cteList = lappend(reader->cteList, with_query);
	reference->rtekind = RTE_CTE;
	reference->ctename = with_query->ctename;
	reference->ctelevelsup = place->depth;
	reference->coltypes = with_query->ctecoltypes;
	reference->coltypmods = with_query->ctecoltypmods;
	reference->colcollations = with_query->ctecolcollations;
	reference->eref = makeAlias(SOURCE_ALIAS, with_query->ctecolnames);
	reference->inFromCl = true;
	from->rtindex = 1;
	rows->commandType = CMD_SELECT;
	rows->querySource = (*source)->querySource;
	rows->canSetTag = true;
	rows->rtable = list_make1(reference);
	rows->jointree = makeFromExpr(list_make1(from), NULL);
	*source = rows;
}

static bool
source_walker(Node *node, void *context)
{
	SourcePlace *place = context;

	if (node == NULL)
		return false;
	if (IsA(node, RangeTblEntry))
	{
		RangeTblEntry *source = (RangeTblEntry *) node;

		if (source->rtekind == RTE_SUBQUERY && can_be_read_once(source->subquery, place))
			move_to_with_query(&source->subquery, place);
		return false;
	}
	if (IsA(node, SubLink))
	{
		Query	   *source = castNode(Query, ((SubLink *) node)->subselect);

		if (can_be_read_once(source, place))
			move_to_with_query(&source, place);
		((SubLink *) node)->subselect = (Node *) source;
	}
	if (IsA(node, Query))
	{
		place->depth++;
		(void) query_tree_walker((Query *) node, source_walker, context, QTW_EXAMINE_RTES_BEFORE);
		place->depth--;
		return false;
	}
	return expression_tree_walker(node, source_walker, context);
}

static bool
can_be_read_once(Query *source, SourcePlace *place)
{
	WithQueriesBetween between = {.depth_of_the_source = place->depth};

	if (!gives_rows_by_chance(source) || contain_volatile_functions((Node *) source))
		return false;
	for (int above = 1; above <= place->depth; above++)
	{
		if (contain_vars_of_level((Node *) source, above))
			return false;
	}
	if (!query_tree_walker(source, with_query_between_walker, &between, QTW_EXAMINE_RTES_BEFORE))
		return true;
	place->leaves_one_read_twice = true;
	return false;
}

static bool
with_query_between_walker(Node *node, void *context)
{
	WithQueriesBetween *between = context;
	bool		is_found;

	if (node == NULL)
		return false;
	if (IsA(node, RangeTblEntry))
	{
		RangeTblEntry *reference = (RangeTblEntry *) node;
		int			levels_above = (int) reference->ctelevelsup - between->depth;

		return reference->rtekind == RTE_CTE && levels_above > 0 && levels_above < between->depth_of_the_source;
	}
	if (!IsA(node, Query))
		return expression_tree_walker(node, with_query_between_walker, context);
	between->depth++;
	is_found = query_tree_walker((Query *) node, with_query_between_walker, context, QTW_EXAMINE_RTES_BEFORE);
	between->depth--;
	return is_found;
}

static bool
chance_walker(Node *node, void *context)
{
	if (node == NULL)
		return false;
	if (!IsA(node, Query))
		return expression_tree_walker(node, chance_walker, context);
	return gives_rows_by_chance((Query *) node) || query_tree_walker((Query *) node, chance_walker, context, 0);
}

static bool
gives_rows_by_chance(Query *source)
{
	if (source->cteList != NIL && query_tree_walker(source, chance_walker, NULL, 0))
		return true;
	if (!is_absent(source->limitCount, false) || !is_absent(source->limitOffset, true))
		return true;
	if (source->hasAggs && source->groupClause == NIL)
		return true;
	return source->hasWindowFuncs && has_a_window_over_every_row(source) && !are_windows_ordered_by_a_key(source);
}

static bool
is_absent(Node *limit, bool is_offset)
{
	Const	   *count = (Const *) eval_const_expressions(NULL, limit);

	return count == NULL || (IsA(count, Const) && (count->constisnull || (is_offset && DatumGetInt64(count->constvalue) == 0)));
}

static bool
has_a_window_over_every_row(Query *source)
{
	foreach_node(WindowClause, window, source->windowClause)
	{
		if (window->partitionClause == NIL)
			return true;
	}
	return false;
}

static bool
are_windows_ordered_by_a_key(Query *source)
{
	Node	   *from = list_length(source->jointree->fromlist) == 1 ? linitial(source->jointree->fromlist) : NULL;
	RangeTblEntry *read;
	Bitmapset  *key;
	Oid			constraint_oid;

	if (from == NULL || !IsA(from, RangeTblRef))
		return false;
	read = rt_fetch(((RangeTblRef *) from)->rtindex, source->rtable);
	if (read->rtekind != RTE_RELATION || (read->inh && read->relkind == RELKIND_RELATION && has_subclass(read->relid)))
		return false;
	key = get_primary_key_attnos(read->relid, false, &constraint_oid);
	if (key == NULL)
		return false;
	foreach_node(WindowClause, window, source->windowClause)
	{
		Bitmapset  *ordered = NULL;

		foreach_node(SortGroupClause, order, window->orderClause)
		{
			Var		   *column = (Var *) get_sortgroupclause_expr(order, source->targetList);

			if (IsA(column, Var) && column->varno == ((RangeTblRef *) from)->rtindex)
				ordered = bms_add_member(ordered, column->varattno - FirstLowInvalidHeapAttributeNumber);
		}
		if (!bms_is_subset(key, ordered))
			return false;
	}
	return true;
}
