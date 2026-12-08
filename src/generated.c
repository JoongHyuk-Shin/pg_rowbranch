#include "postgres.h"

#include "access/htup_details.h"
#include "access/relation.h"
#include "access/xact.h"
#include "catalog/namespace.h"
#include "catalog/pg_class_d.h"
#include "commands/trigger.h"
#include "executor/executor.h"
#include "fmgr.h"
#include "nodes/makefuncs.h"
#include "nodes/nodeFuncs.h"
#include "optimizer/optimizer.h"
#include "parser/analyze.h"
#include "parser/parsetree.h"
#include "rewrite/rewriteHandler.h"
#include "rewrite/rewriteManip.h"
#include "tcop/utility.h"
#include "utils/builtins.h"
#include "utils/fmgrprotos.h"
#include "utils/jsonfuncs.h"
#include "utils/lsyscache.h"
#include "utils/rel.h"
#include "utils/resowner.h"
#include "utils/typcache.h"

#include "generated.h"

typedef struct Generation
{
	Oid			view;
	int			count;
	int		   *view_attnos;
	ExprState **exprs;
	Datum	   *values;
	bool	   *nulls;
	int		   *view_index_of_data;
	TupleTableSlot *data_slot;
	ExprContext *econtext;
} Generation;

typedef struct Shown
{
	Oid			data;
	Oid			rowtype;
	int32		rowtypmod;
	TupleDesc	rowdesc;
	int			count;
	int		   *row_index;
	char	  **names;
	ExprState **exprs;
	int		   *row_index_of_data;
	TupleTableSlot *data_slot;
	ExprContext *econtext;
} Shown;

typedef struct ViewColumns
{
	TupleDesc	datadesc;
	TupleDesc	viewdesc;
	int			varno;
} ViewColumns;

typedef struct SourceColumns
{
	Var		   *wholerow;
	RangeTblEntry *rte;
	List	   *virtuals;
	int			varno;
} SourceColumns;

typedef struct ProtectedColumns
{
	Bitmapset  *generated;
	Bitmapset  *always;
	char	  **names;
} ProtectedColumns;

static post_parse_analyze_hook_type prev_post_parse_analyze_hook = NULL;
static ProcessUtility_hook_type prev_process_utility_hook = NULL;

PG_FUNCTION_INFO_V1(rowbranch_generate);
PG_FUNCTION_INFO_V1(rowbranch_shown);

static void refuse_generated_values(ParseState *pstate, Query *query, JumbleState *jstate);
static void copy_without_generated(PlannedStmt *pstmt, const char *queryString, bool readOnlyTree,
								   ProcessUtilityContext context, ParamListInfo params,
								   QueryEnvironment *queryEnv, DestReceiver *dest, QueryCompletion *qc);
static CopyStmt *copy_columns(CopyStmt *stmt);
static void check_writes(Query *query);
static bool has_protected_columns(Oid relid, ProtectedColumns *cols);
static bool has_own_protected_columns(Relation view, ProtectedColumns *cols);
static bool has_base_protected_columns(Relation view, ProtectedColumns *cols);
static void check_insert(Query *query, List *targetList, OverridingKind override, ProtectedColumns *cols);
static void check_update(List *targetList, ProtectedColumns *cols);
static bool is_default(Query *query, TargetEntry *tle, RangeTblEntry **values, int *values_column);
static void set_default(TargetEntry *tle, RangeTblEntry *values, int values_column);
static void expand_on_result_view(Query *query);
static void expand_in_source(Query *query, Oid view_oid);
static Node *from_source(Var *var, replace_rte_variables_context *context);
static void scan_as_null(Query *query, Node *setop, AttrNumber resno);
static List *virtual_columns_of(Relation view, int varno);
static Node *on_view_columns(Node *node, ViewColumns *columns);
static Generation *prepare_generation(TriggerData *trigdata, MemoryContext cxt);
static Shown *prepare_shown(Oid data, Oid rowtype, int32 rowtypmod, MemoryContext cxt);
static void fill_data_slot(Shown *shown, Datum *values, bool *nulls);
static bool compute_virtual(Shown *shown, int only, Datum *values, bool *nulls);
static bool is_about_the_value(int sqlerrcode);
static Oid	data_table_of(Trigger *trigger, Relation view);
static int	view_index(TupleDesc viewdesc, const char *name);

void
rowbranch_generated_init(void)
{
	prev_post_parse_analyze_hook = post_parse_analyze_hook;
	post_parse_analyze_hook = refuse_generated_values;
	prev_process_utility_hook = ProcessUtility_hook;
	ProcessUtility_hook = copy_without_generated;
}

Datum
rowbranch_generate(PG_FUNCTION_ARGS)
{
	TriggerData *trigdata = (TriggerData *) fcinfo->context;
	Generation *gen;
	TupleTableSlot *source;
	HeapTuple	tuple;
	int			data_natts;

	if (!CALLED_AS_TRIGGER(fcinfo) || !TRIGGER_FIRED_FOR_ROW(trigdata->tg_event) ||
		!TRIGGER_FIRED_INSTEAD(trigdata->tg_event) || TRIGGER_FIRED_BY_DELETE(trigdata->tg_event))
		elog(ERROR, "rowbranch_generate must be a row-level INSTEAD OF INSERT OR UPDATE trigger");
	gen = (Generation *) fcinfo->flinfo->fn_extra;
	if (gen == NULL || gen->view != RelationGetRelid(trigdata->tg_relation))
	{
		gen = prepare_generation(trigdata, fcinfo->flinfo->fn_mcxt);
		fcinfo->flinfo->fn_extra = gen;
	}
	if (TRIGGER_FIRED_BY_INSERT(trigdata->tg_event))
	{
		source = trigdata->tg_trigslot;
		tuple = trigdata->tg_trigtuple;
	}
	else
	{
		source = trigdata->tg_newslot;
		tuple = trigdata->tg_newtuple;
	}
	if (gen->count == 0)
		return PointerGetDatum(tuple);

	slot_getallattrs(source);
	ExecClearTuple(gen->data_slot);
	data_natts = gen->data_slot->tts_tupleDescriptor->natts;
	for (int i = 0; i < data_natts; i++)
	{
		int			v = gen->view_index_of_data[i];

		gen->data_slot->tts_values[i] = v >= 0 ? source->tts_values[v] : (Datum) 0;
		gen->data_slot->tts_isnull[i] = v >= 0 ? source->tts_isnull[v] : true;
	}
	ExecStoreVirtualTuple(gen->data_slot);
	ResetExprContext(gen->econtext);
	gen->econtext->ecxt_scantuple = gen->data_slot;
	for (int g = 0; g < gen->count; g++)
		gen->values[g] = ExecEvalExprSwitchContext(gen->exprs[g], gen->econtext, &gen->nulls[g]);
	return PointerGetDatum(heap_modify_tuple_by_cols(tuple, RelationGetDescr(trigdata->tg_relation), gen->count,
													 gen->view_attnos, gen->values, gen->nulls));
}

Datum
rowbranch_shown(PG_FUNCTION_ARGS)
{
	Oid			data = PG_GETARG_OID(0);
	HeapTupleHeader row = PG_GETARG_HEAPTUPLEHEADER(1);
	Shown	   *shown = (Shown *) fcinfo->flinfo->fn_extra;
	HeapTupleData tuple;
	Datum	   *values;
	bool	   *nulls;
	bool	   *failed;
	Datum		shown_row;

	if (shown == NULL || shown->data != data || shown->rowtype != HeapTupleHeaderGetTypeId(row) ||
		shown->rowtypmod != HeapTupleHeaderGetTypMod(row))
	{
		shown = prepare_shown(data, HeapTupleHeaderGetTypeId(row), HeapTupleHeaderGetTypMod(row), fcinfo->flinfo->fn_mcxt);
		fcinfo->flinfo->fn_extra = shown;
	}
	tuple.t_len = HeapTupleHeaderGetDatumLength(row);
	ItemPointerSetInvalid(&tuple.t_self);
	tuple.t_tableOid = InvalidOid;
	tuple.t_data = row;
	values = palloc(sizeof(Datum) * shown->rowdesc->natts);
	nulls = palloc(sizeof(bool) * shown->rowdesc->natts);
	failed = palloc0(sizeof(bool) * (shown->count + 1));
	heap_deform_tuple(&tuple, shown->rowdesc, values, nulls);
	fill_data_slot(shown, values, nulls);
	if (!compute_virtual(shown, -1, values, nulls))
		for (int g = 0; g < shown->count; g++)
			failed[g] = !compute_virtual(shown, g, values, nulls);
	shown_row = datum_to_jsonb(heap_copy_tuple_as_datum(heap_form_tuple(shown->rowdesc, values, nulls), shown->rowdesc),
							   JSONTYPE_COMPOSITE, InvalidOid);
	for (int g = 0; g < shown->count; g++)
		if (failed[g])
			shown_row = DirectFunctionCall2(jsonb_delete, shown_row, CStringGetTextDatum(shown->names[g]));
	PG_RETURN_DATUM(shown_row);
}

void
rowbranch_expand_virtual_columns(Query *query)
{
	foreach_node(CommonTableExpr, cte, query->cteList)
	{
		if (IsA(cte->ctequery, Query))
			rowbranch_expand_virtual_columns((Query *) cte->ctequery);
	}
	if (query->resultRelation > 0 && query->commandType != CMD_SELECT && query->commandType != CMD_UTILITY)
		expand_on_result_view(query);
}

static void
expand_on_result_view(Query *query)
{
	RangeTblEntry *rte = rt_fetch(query->resultRelation, query->rtable);
	Relation	view;
	List	   *virtuals;

	if (rte->rtekind != RTE_RELATION || rte->relkind != RELKIND_VIEW)
		return;
	view = relation_open(rte->relid, AccessShareLock);
	virtuals = virtual_columns_of(view, query->resultRelation);
	relation_close(view, AccessShareLock);
	if (virtuals == NIL)
		return;
	query->returningList = (List *) ReplaceVarsFromTargetList((Node *) query->returningList, query->resultRelation, 0, rte,
															   virtuals, query->resultRelation, REPLACEVARS_CHANGE_VARNO,
															   query->resultRelation, &query->hasSubLinks);
	foreach_node(WithCheckOption, check, query->withCheckOptions)
		check->qual = ReplaceVarsFromTargetList(check->qual, query->resultRelation, 0, rte, virtuals, query->resultRelation,
												REPLACEVARS_CHANGE_VARNO, query->resultRelation, &query->hasSubLinks);
	if (query->commandType != CMD_INSERT)
		expand_in_source(query, rte->relid);
}

static void
expand_in_source(Query *query, Oid view_oid)
{
	SourceColumns source = {0};
	RangeTblEntry *rte;
	Relation	view;

	foreach_node(TargetEntry, tle, query->targetList)
		if (tle->resjunk && tle->resname != NULL && strcmp(tle->resname, "wholerow") == 0 && IsA(tle->expr, Var))
			source.wholerow = (Var *) tle->expr;
	if (source.wholerow == NULL)
		return;
	rte = rt_fetch(source.wholerow->varno, query->rtable);
	if (rte->rtekind != RTE_SUBQUERY)
		return;
	view = relation_open(view_oid, AccessShareLock);
	source.virtuals = virtual_columns_of(view, source.wholerow->varno);
	relation_close(view, AccessShareLock);
	source.rte = rte;
	source.varno = source.wholerow->varno;
	query->targetList = (List *) replace_rte_variables((Node *) query->targetList, source.varno, 0, from_source, &source,
													   &query->hasSubLinks);
	query->jointree = (FromExpr *) replace_rte_variables((Node *) query->jointree, source.varno, 0, from_source, &source,
														 &query->hasSubLinks);
	query->mergeActionList = (List *) replace_rte_variables((Node *) query->mergeActionList, source.varno, 0, from_source,
															&source, &query->hasSubLinks);
	query->mergeJoinCondition = replace_rte_variables(query->mergeJoinCondition, source.varno, 0, from_source, &source,
													  &query->hasSubLinks);
	rte->securityQuals = (List *) replace_rte_variables((Node *) rte->securityQuals, source.varno, 0, from_source, &source,
														&query->hasSubLinks);
	foreach_node(TargetEntry, virtual, source.virtuals)
		scan_as_null(rte->subquery, (Node *) rte->subquery->setOperations, virtual->resno);
}

static void
scan_as_null(Query *query, Node *setop, AttrNumber resno)
{
	TargetEntry *scanned;

	if (setop != NULL && IsA(setop, SetOperationStmt))
	{
		scan_as_null(query, ((SetOperationStmt *) setop)->larg, resno);
		scan_as_null(query, ((SetOperationStmt *) setop)->rarg, resno);
		return;
	}
	if (setop != NULL)
	{
		Query	   *arm = rt_fetch(castNode(RangeTblRef, setop)->rtindex, query->rtable)->subquery;

		scan_as_null(arm, (Node *) arm->setOperations, resno);
		return;
	}
	scanned = get_tle_by_resno(query->targetList, resno);
	if (scanned != NULL && scanned->ressortgroupref == 0)
		scanned->expr = (Expr *) makeNullConst(exprType((Node *) scanned->expr), exprTypmod((Node *) scanned->expr),
											   exprCollation((Node *) scanned->expr));
}

static Node *
from_source(Var *var, replace_rte_variables_context *context)
{
	SourceColumns *source = (SourceColumns *) context->callback_arg;
	Node	   *replaced;

	if (var == source->wholerow)
		return (Node *) copyObject(var);
	replaced = ReplaceVarFromTargetList(var, source->rte, source->virtuals, 0, REPLACEVARS_CHANGE_VARNO, source->varno);
	if (var->varlevelsup > 0)
		IncrementVarSublevelsUp(replaced, var->varlevelsup, 0);
	return replaced;
}

static List *
virtual_columns_of(Relation view, int varno)
{
	Oid			data_oid = InvalidOid;
	Relation	data;
	ViewColumns columns;
	List	   *virtuals = NIL;

	for (int i = 0; view->trigdesc != NULL && i < view->trigdesc->numtriggers && !OidIsValid(data_oid); i++)
		if (strcmp(view->trigdesc->triggers[i].tgname, "rowbranch_generate") == 0)
			data_oid = data_table_of(&view->trigdesc->triggers[i], view);
	if (!OidIsValid(data_oid))
		return NIL;
	data = relation_open(data_oid, AccessShareLock);
	columns.datadesc = RelationGetDescr(data);
	columns.viewdesc = RelationGetDescr(view);
	columns.varno = varno;
	for (int i = 0; i < columns.datadesc->natts; i++)
	{
		Form_pg_attribute att = TupleDescAttr(columns.datadesc, i);
		int			v = att->attisdropped ? -1 : view_index(columns.viewdesc, NameStr(att->attname));

		if (v >= 0 && att->attgenerated == ATTRIBUTE_GENERATED_VIRTUAL)
			virtuals = lappend(virtuals, makeTargetEntry((Expr *) on_view_columns(build_generation_expression(data, i + 1), &columns),
														 v + 1, NULL, false));
	}
	relation_close(data, AccessShareLock);
	return virtuals;
}

static Node *
on_view_columns(Node *node, ViewColumns *columns)
{
	Var		   *var;
	int			v;

	if (node == NULL)
		return NULL;
	if (!IsA(node, Var))
		return expression_tree_mutator(node, on_view_columns, columns);
	var = (Var *) copyObject(node);
	v = view_index(columns->viewdesc, NameStr(TupleDescAttr(columns->datadesc, var->varattno - 1)->attname));
	if (v < 0)
		elog(ERROR, "column \"%s\" of a generation expression is not in the view",
			 NameStr(TupleDescAttr(columns->datadesc, var->varattno - 1)->attname));
	var->varno = columns->varno;
	var->varnosyn = columns->varno;
	var->varattno = v + 1;
	var->varattnosyn = v + 1;
	return (Node *) var;
}

static void
refuse_generated_values(ParseState *pstate, Query *query, JumbleState *jstate)
{
	if (prev_post_parse_analyze_hook)
		prev_post_parse_analyze_hook(pstate, query, jstate);
	check_writes(query);
}

static void
copy_without_generated(PlannedStmt *pstmt, const char *queryString, bool readOnlyTree,
					   ProcessUtilityContext context, ParamListInfo params,
					   QueryEnvironment *queryEnv, DestReceiver *dest, QueryCompletion *qc)
{
	if (IsA(pstmt->utilityStmt, CopyStmt))
	{
		CopyStmt   *copy = copy_columns((CopyStmt *) pstmt->utilityStmt);

		if (copy != (CopyStmt *) pstmt->utilityStmt)
		{
			PlannedStmt *rewritten = palloc(sizeof(PlannedStmt));

			memcpy(rewritten, pstmt, sizeof(PlannedStmt));
			rewritten->utilityStmt = (Node *) copy;
			pstmt = rewritten;
		}
	}
	if (prev_process_utility_hook)
		prev_process_utility_hook(pstmt, queryString, readOnlyTree, context, params, queryEnv, dest, qc);
	else
		standard_ProcessUtility(pstmt, queryString, readOnlyTree, context, params, queryEnv, dest, qc);
}

static CopyStmt *
copy_columns(CopyStmt *stmt)
{
	Oid			view;
	ProtectedColumns cols;
	Relation	rel;
	CopyStmt   *rewritten;
	ListCell   *cell;

	if (!stmt->is_from || stmt->relation == NULL)
		return stmt;
	view = RangeVarGetRelid(stmt->relation, NoLock, true);
	if (!OidIsValid(view) || !has_protected_columns(view, &cols) || bms_is_empty(cols.generated))
		return stmt;
	foreach(cell, stmt->attlist)
	{
		AttrNumber	attnum = get_attnum(view, strVal(lfirst(cell)));

		if (bms_is_member(attnum, cols.generated))
			ereport(ERROR,
					(errcode(ERRCODE_INVALID_COLUMN_REFERENCE),
					 errmsg("column \"%s\" is a generated column", strVal(lfirst(cell))),
					 errdetail("Generated columns cannot be used in COPY.")));
	}
	if (stmt->attlist != NIL)
		return stmt;
	rewritten = copyObject(stmt);
	rel = relation_open(view, AccessShareLock);
	for (int i = 0; i < RelationGetDescr(rel)->natts; i++)
	{
		Form_pg_attribute att = TupleDescAttr(RelationGetDescr(rel), i);

		if (!att->attisdropped && !bms_is_member(i + 1, cols.generated))
			rewritten->attlist = lappend(rewritten->attlist, makeString(pstrdup(NameStr(att->attname))));
	}
	relation_close(rel, AccessShareLock);
	return rewritten;
}

static void
check_writes(Query *query)
{
	ListCell   *cell;
	ProtectedColumns cols;

	if (query->commandType == CMD_UTILITY)
	{
		if (query->utilityStmt != NULL && IsA(query->utilityStmt, ExplainStmt))
			check_writes(castNode(Query, ((ExplainStmt *) query->utilityStmt)->query));
		return;
	}
	foreach(cell, query->cteList)
	{
		CommonTableExpr *cte = lfirst_node(CommonTableExpr, cell);

		if (IsA(cte->ctequery, Query))
			check_writes((Query *) cte->ctequery);
	}
	if (query->resultRelation <= 0 || query->commandType == CMD_DELETE ||
		rt_fetch(query->resultRelation, query->rtable)->rtekind != RTE_RELATION ||
		!has_protected_columns(rt_fetch(query->resultRelation, query->rtable)->relid, &cols))
		return;
	if (query->commandType == CMD_INSERT)
	{
		check_insert(query, query->targetList, query->override, &cols);
		if (query->onConflict != NULL && query->onConflict->action == ONCONFLICT_UPDATE)
			check_update(query->onConflict->onConflictSet, &cols);
	}
	else if (query->commandType == CMD_UPDATE)
		check_update(query->targetList, &cols);
	else if (query->commandType == CMD_MERGE)
	{
		foreach(cell, query->mergeActionList)
		{
			MergeAction *action = lfirst_node(MergeAction, cell);

			if (action->commandType == CMD_INSERT)
				check_insert(query, action->targetList, action->override, &cols);
			else if (action->commandType == CMD_UPDATE)
				check_update(action->targetList, &cols);
		}
	}
}

static bool
has_protected_columns(Oid relid, ProtectedColumns *cols)
{
	Relation	view;
	bool		found;

	if (get_rel_relkind(relid) != RELKIND_VIEW)
		return false;
	view = relation_open(relid, AccessShareLock);
	cols->generated = NULL;
	cols->always = NULL;
	cols->names = palloc0(sizeof(char *) * (RelationGetDescr(view)->natts + 1));
	found = has_own_protected_columns(view, cols) || has_base_protected_columns(view, cols);
	relation_close(view, AccessShareLock);
	return found;
}

static bool
has_own_protected_columns(Relation view, ProtectedColumns *cols)
{
	TupleDesc	viewdesc = RelationGetDescr(view);
	Relation	data;
	Oid			data_oid = InvalidOid;
	Trigger    *trigger = NULL;

	for (int i = 0; view->trigdesc != NULL && i < view->trigdesc->numtriggers && !OidIsValid(data_oid); i++)
	{
		trigger = &view->trigdesc->triggers[i];
		if (strcmp(trigger->tgname, "rowbranch_generate") == 0)
			data_oid = data_table_of(trigger, view);
	}
	if (!OidIsValid(data_oid))
		return false;

	data = relation_open(data_oid, AccessShareLock);
	for (int i = 0; i < RelationGetDescr(data)->natts; i++)
	{
		Form_pg_attribute att = TupleDescAttr(RelationGetDescr(data), i);
		int			v = att->attisdropped ? -1 : view_index(viewdesc, NameStr(att->attname));

		if (v >= 0 && att->attgenerated != '\0')
			cols->generated = bms_add_member(cols->generated, v + 1);
	}
	relation_close(data, AccessShareLock);
	for (int a = 1; a < trigger->tgnargs; a++)
	{
		int			v = view_index(viewdesc, trigger->tgargs[a]);

		if (v >= 0)
			cols->always = bms_add_member(cols->always, v + 1);
	}
	for (int i = 0; i < viewdesc->natts; i++)
		cols->names[i + 1] = pstrdup(NameStr(TupleDescAttr(viewdesc, i)->attname));
	return true;
}

static bool
has_base_protected_columns(Relation view, ProtectedColumns *cols)
{
	Query	   *viewquery;
	int			base_index;
	ProtectedColumns base;
	ListCell   *cell;

	if (view->rd_rules == NULL || view->rd_rules->numLocks != 1 ||
		(view->trigdesc != NULL && (view->trigdesc->trig_insert_instead_row || view->trigdesc->trig_update_instead_row)))
		return false;
	viewquery = get_view_query(view);
	if (view_query_is_auto_updatable(viewquery, false) != NULL)
		return false;
	base_index = linitial_node(RangeTblRef, viewquery->jointree->fromlist)->rtindex;
	if (rt_fetch(base_index, viewquery->rtable)->rtekind != RTE_RELATION ||
		!has_protected_columns(rt_fetch(base_index, viewquery->rtable)->relid, &base))
		return false;

	foreach(cell, viewquery->targetList)
	{
		TargetEntry *tle = lfirst_node(TargetEntry, cell);
		Var		   *var = (Var *) tle->expr;

		if (tle->resjunk || !IsA(var, Var) || var->varno != base_index || var->varlevelsup != 0)
			continue;
		if (bms_is_member(var->varattno, base.generated))
			cols->generated = bms_add_member(cols->generated, tle->resno);
		if (bms_is_member(var->varattno, base.always))
			cols->always = bms_add_member(cols->always, tle->resno);
		cols->names[tle->resno] = base.names[var->varattno];
	}
	return true;
}

static void
check_insert(Query *query, List *targetList, OverridingKind override, ProtectedColumns *cols)
{
	ListCell   *cell;

	foreach(cell, targetList)
	{
		TargetEntry *tle = lfirst_node(TargetEntry, cell);
		RangeTblEntry *values;
		int			values_column;
		char	   *name;

		if (tle->resjunk || !(bms_is_member(tle->resno, cols->generated) || bms_is_member(tle->resno, cols->always)) ||
			is_default(query, tle, &values, &values_column))
			continue;
		name = cols->names[tle->resno];
		if (bms_is_member(tle->resno, cols->generated))
			ereport(ERROR,
					(errcode(ERRCODE_GENERATED_ALWAYS),
					 errmsg("cannot insert a non-DEFAULT value into column \"%s\"", name),
					 errdetail("Column \"%s\" is a generated column.", name)));
		if (override == OVERRIDING_USER_VALUE)
			set_default(tle, values, values_column);
		else if (override != OVERRIDING_SYSTEM_VALUE)
			ereport(ERROR,
					(errcode(ERRCODE_GENERATED_ALWAYS),
					 errmsg("cannot insert a non-DEFAULT value into column \"%s\"", name),
					 errdetail("Column \"%s\" is an identity column defined as GENERATED ALWAYS.", name),
					 errhint("Use OVERRIDING SYSTEM VALUE to override.")));
	}
}

static void
check_update(List *targetList, ProtectedColumns *cols)
{
	ListCell   *cell;

	foreach(cell, targetList)
	{
		TargetEntry *tle = lfirst_node(TargetEntry, cell);
		char	   *name;

		if (tle->resjunk || IsA(tle->expr, SetToDefault) ||
			!(bms_is_member(tle->resno, cols->generated) || bms_is_member(tle->resno, cols->always)))
			continue;
		name = cols->names[tle->resno];
		ereport(ERROR,
				(errcode(ERRCODE_GENERATED_ALWAYS),
				 errmsg("column \"%s\" can only be updated to DEFAULT", name),
				 errdetail(bms_is_member(tle->resno, cols->generated) ? "Column \"%s\" is a generated column."
						   : "Column \"%s\" is an identity column defined as GENERATED ALWAYS.", name)));
	}
}

static bool
is_default(Query *query, TargetEntry *tle, RangeTblEntry **values, int *values_column)
{
	Var		   *var;
	ListCell   *row;

	*values = NULL;
	*values_column = 0;
	if (IsA(tle->expr, SetToDefault))
		return true;
	if (!IsA(tle->expr, Var) || ((Var *) tle->expr)->varlevelsup != 0)
		return false;
	var = (Var *) tle->expr;
	if (rt_fetch(var->varno, query->rtable)->rtekind != RTE_VALUES)
		return false;
	*values = rt_fetch(var->varno, query->rtable);
	*values_column = var->varattno;
	foreach(row, (*values)->values_lists)
		if (!IsA(list_nth((List *) lfirst(row), var->varattno - 1), SetToDefault))
			return false;
	return true;
}

static void
set_default(TargetEntry *tle, RangeTblEntry *values, int values_column)
{
	SetToDefault *def;
	ListCell   *row;

	if (values == NULL)
	{
		def = makeNode(SetToDefault);
		def->typeId = exprType((Node *) tle->expr);
		def->typeMod = exprTypmod((Node *) tle->expr);
		def->collation = exprCollation((Node *) tle->expr);
		def->location = -1;
		tle->expr = (Expr *) def;
		return;
	}
	foreach(row, values->values_lists)
	{
		def = makeNode(SetToDefault);
		def->typeId = list_nth_oid(values->coltypes, values_column - 1);
		def->typeMod = list_nth_int(values->coltypmods, values_column - 1);
		def->collation = list_nth_oid(values->colcollations, values_column - 1);
		def->location = -1;
		lfirst(list_nth_cell((List *) lfirst(row), values_column - 1)) = def;
	}
}

static Generation *
prepare_generation(TriggerData *trigdata, MemoryContext cxt)
{
	TupleDesc	viewdesc = RelationGetDescr(trigdata->tg_relation);
	Oid			data_oid = data_table_of(trigdata->tg_trigger, trigdata->tg_relation);
	MemoryContext oldcxt;
	Relation	rel;
	TupleDesc	datadesc;
	Generation *gen;

	if (!OidIsValid(data_oid))
		elog(ERROR, "rowbranch_generate on view \"%s\" does not name its data table",
			 RelationGetRelationName(trigdata->tg_relation));

	oldcxt = MemoryContextSwitchTo(cxt);
	rel = relation_open(data_oid, AccessShareLock);
	datadesc = RelationGetDescr(rel);
	gen = palloc0(sizeof(Generation));
	gen->view = RelationGetRelid(trigdata->tg_relation);
	gen->view_attnos = palloc(sizeof(int) * viewdesc->natts);
	gen->exprs = palloc(sizeof(ExprState *) * viewdesc->natts);
	gen->values = palloc(sizeof(Datum) * viewdesc->natts);
	gen->nulls = palloc(sizeof(bool) * viewdesc->natts);
	gen->view_index_of_data = palloc(sizeof(int) * datadesc->natts);
	for (int i = 0; i < datadesc->natts; i++)
	{
		Form_pg_attribute att = TupleDescAttr(datadesc, i);
		int			v = att->attisdropped ? -1 : view_index(viewdesc, NameStr(att->attname));

		gen->view_index_of_data[i] = v;
		if (v >= 0 && att->attgenerated == ATTRIBUTE_GENERATED_STORED)
		{
			Expr	   *expr = (Expr *) build_generation_expression(rel, i + 1);

			gen->exprs[gen->count] = ExecInitExpr(expression_planner(expr), NULL);
			gen->view_attnos[gen->count] = v + 1;
			gen->count++;
		}
	}
	gen->data_slot = MakeSingleTupleTableSlot(CreateTupleDescCopy(datadesc), &TTSOpsVirtual);
	gen->econtext = CreateStandaloneExprContext();
	relation_close(rel, NoLock);
	MemoryContextSwitchTo(oldcxt);
	return gen;
}

static Shown *
prepare_shown(Oid data, Oid rowtype, int32 rowtypmod, MemoryContext cxt)
{
	MemoryContext oldcxt = MemoryContextSwitchTo(cxt);
	Relation	rel = relation_open(data, AccessShareLock);
	TupleDesc	datadesc = RelationGetDescr(rel);
	TupleDesc	given = lookup_rowtype_tupdesc(rowtype, rowtypmod);
	Shown	   *shown = palloc0(sizeof(Shown));

	shown->data = data;
	shown->rowtype = rowtype;
	shown->rowtypmod = rowtypmod;
	shown->rowdesc = CreateTupleDescCopy(given);
	ReleaseTupleDesc(given);
	shown->row_index = palloc(sizeof(int) * datadesc->natts);
	shown->names = palloc(sizeof(char *) * datadesc->natts);
	shown->exprs = palloc(sizeof(ExprState *) * datadesc->natts);
	shown->row_index_of_data = palloc(sizeof(int) * datadesc->natts);
	for (int i = 0; i < datadesc->natts; i++)
	{
		Form_pg_attribute att = TupleDescAttr(datadesc, i);
		int			r = att->attisdropped ? -1 : view_index(shown->rowdesc, NameStr(att->attname));

		shown->row_index_of_data[i] = r;
		if (r < 0 || att->attgenerated != ATTRIBUTE_GENERATED_VIRTUAL)
			continue;
		if (TupleDescAttr(shown->rowdesc, r)->atttypid != att->atttypid)
			elog(ERROR, "column \"%s\" of \"%s\" does not have the type of the row given to rowbranch.shown",
				 NameStr(att->attname), RelationGetRelationName(rel));
		shown->exprs[shown->count] = ExecInitExpr(expression_planner((Expr *) build_generation_expression(rel, i + 1)), NULL);
		shown->row_index[shown->count] = r;
		shown->names[shown->count] = pstrdup(NameStr(att->attname));
		shown->count++;
	}
	shown->data_slot = MakeSingleTupleTableSlot(CreateTupleDescCopy(datadesc), &TTSOpsVirtual);
	shown->econtext = CreateStandaloneExprContext();
	relation_close(rel, NoLock);
	MemoryContextSwitchTo(oldcxt);
	return shown;
}

static void
fill_data_slot(Shown *shown, Datum *values, bool *nulls)
{
	TupleTableSlot *slot = shown->data_slot;

	ExecClearTuple(slot);
	for (int i = 0; i < slot->tts_tupleDescriptor->natts; i++)
	{
		int			r = shown->row_index_of_data[i];

		slot->tts_values[i] = r >= 0 ? values[r] : (Datum) 0;
		slot->tts_isnull[i] = r >= 0 ? nulls[r] : true;
	}
	ExecStoreVirtualTuple(slot);
	shown->econtext->ecxt_scantuple = slot;
}

static bool
compute_virtual(Shown *shown, int only, Datum *values, bool *nulls)
{
	MemoryContext cxt = CurrentMemoryContext;
	ResourceOwner owner = CurrentResourceOwner;
	volatile bool computed = true;

	BeginInternalSubTransaction(NULL);
	MemoryContextSwitchTo(cxt);
	PG_TRY();
	{
		for (int g = 0; g < shown->count; g++)
		{
			if (only < 0 || g == only)
				values[shown->row_index[g]] = ExecEvalExpr(shown->exprs[g], shown->econtext, &nulls[shown->row_index[g]]);
		}
		ReleaseCurrentSubTransaction();
		MemoryContextSwitchTo(cxt);
		CurrentResourceOwner = owner;
	}
	PG_CATCH();
	{
		ErrorData  *edata;

		MemoryContextSwitchTo(cxt);
		edata = CopyErrorData();
		FlushErrorState();
		RollbackAndReleaseCurrentSubTransaction();
		MemoryContextSwitchTo(cxt);
		CurrentResourceOwner = owner;
		if (!is_about_the_value(edata->sqlerrcode))
			ReThrowError(edata);
		FreeErrorData(edata);
		if (only >= 0)
			nulls[shown->row_index[only]] = true;
		computed = false;
	}
	PG_END_TRY();
	return computed;
}

static bool
is_about_the_value(int sqlerrcode)
{
	int			category = ERRCODE_TO_CATEGORY(sqlerrcode);

	return category != ERRCODE_INSUFFICIENT_RESOURCES && category != ERRCODE_OPERATOR_INTERVENTION &&
		category != ERRCODE_SYSTEM_ERROR && category != ERRCODE_INTERNAL_ERROR;
}

static Oid
data_table_of(Trigger *trigger, Relation view)
{
	Oid			schema = get_namespace_oid("rowbranch", true);
	char	   *function;

	if (!OidIsValid(schema) || trigger->tgnargs < 1 || get_func_namespace(trigger->tgfoid) != schema)
		return InvalidOid;
	function = get_func_name(trigger->tgfoid);
	if (function == NULL || strcmp(function, "generate") != 0)
		return InvalidOid;
	return get_relname_relid(trigger->tgargs[0], schema);
}

static int
view_index(TupleDesc viewdesc, const char *name)
{
	for (int i = 0; i < viewdesc->natts; i++)
	{
		Form_pg_attribute att = TupleDescAttr(viewdesc, i);

		if (!att->attisdropped && strcmp(NameStr(att->attname), name) == 0)
			return i;
	}
	return -1;
}
