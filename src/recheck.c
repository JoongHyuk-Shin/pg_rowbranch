#include "postgres.h"

#include "access/htup_details.h"
#include "catalog/pg_class.h"
#include "executor/executor.h"
#include "miscadmin.h"
#include "nodes/extensible.h"
#include "nodes/makefuncs.h"
#include "nodes/nodeFuncs.h"
#include "optimizer/optimizer.h"
#include "parser/parsetree.h"
#include "utils/fmgroids.h"
#include "utils/syscache.h"
#include "utils/typcache.h"

#include "rowbranch.h"

#define SOURCE_NODE "Rowbranch Source"
#define TARGET_NODE "Rowbranch Target"

typedef struct SourceState
{
	CustomScanState scan;
	Index		source;
	AttrNumber	whole_row;
	FmgrInfo	is_same_row;
	List	   *columns;
} SourceState;

typedef struct TargetState
{
	CustomScanState scan;
	Index		target;
	TupleTableSlot *changed_row;
} TargetState;

static bool calls_a_volatile_function(Node *node);
static bool volatile_default_walker(Node *node, void *context);
static bool volatile_condition_walker(Node *node, void *context);
static Plan *hold_sources_of(Plan *plan, PlannedStmt *statement, bool asks_again, Bitmapset *values_of_joined_rows);
static void hold_sources_of_each(List *plans, PlannedStmt *statement, bool asks_again, Bitmapset *values_of_joined_rows);
static AttrNumber whole_row_of_a_marked_source(Plan *source_rows, PlannedStmt *statement, Index *source);
static List *columns_of_the_source(Plan *source_rows, Index source);
static bool is_read_by_joined_rows(Plan *plan, PlannedStmt *statement);
static bool is_written_or_locked(Index relation, PlannedStmt *statement);
static bool has_a_union_of_the_user(PlannedStmt *statement);
static Plan *put_above(Plan *rows, List *what_it_reads, const CustomScanMethods *methods);
static Node *create_source_state(CustomScan *plan);
static Node *create_target_state(CustomScan *plan);
static void begin_node(CustomScanState *state, EState *estate, int eflags);
static TupleTableSlot *pass_on_the_next_row(PlanState *state);
static TupleTableSlot *next_row_of_the_source(CustomScanState *state);
static TupleTableSlot *row_joined_before_the_wait(SourceState *state, Datum joined_row);
static bool is_the_row_joined_before_the_wait(SourceState *state, TupleTableSlot *row, Datum joined_row);
static TupleTableSlot *next_row_of_the_target(CustomScanState *state);
static void copy_row(TupleTableSlot *to, TupleTableSlot *from);
static void end_node(CustomScanState *state);
static void rescan_source(CustomScanState *state);
static void rescan_rows(CustomScanState *state);
static void rescan_target(CustomScanState *state);

static const CustomScanMethods source_plan_methods = {.CustomName = SOURCE_NODE,.CreateCustomScanState = create_source_state};
static const CustomExecMethods source_methods = {.CustomName = SOURCE_NODE,.BeginCustomScan = begin_node,.ExecCustomScan = next_row_of_the_source,
.EndCustomScan = end_node,.ReScanCustomScan = rescan_source};
static const CustomScanMethods target_plan_methods = {.CustomName = TARGET_NODE,.CreateCustomScanState = create_target_state};
static const CustomExecMethods target_methods = {.CustomName = TARGET_NODE,.BeginCustomScan = begin_node,.ExecCustomScan = next_row_of_the_target,
.EndCustomScan = end_node,.ReScanCustomScan = rescan_target};

void
rowbranch_install_recheck_nodes(void)
{
	RegisterCustomScanMethods(&source_plan_methods);
	RegisterCustomScanMethods(&target_plan_methods);
}

void
rowbranch_hold_sources_through_a_wait(PlannedStmt *plan, bool asks_again)
{
	if (plan->rowMarks == NIL)
		return;
	plan->planTree = hold_sources_of(plan->planTree, plan, asks_again, NULL);
	hold_sources_of_each(plan->subplans, plan, asks_again, NULL);
}

bool
rowbranch_has_a_volatile_condition(Query *statement)
{
	Query		all_but_its_values = *statement;
	List	   *values = list_make3(statement->targetList, statement->mergeActionList, statement->returningList);

	all_but_its_values.targetList = all_but_its_values.mergeActionList = all_but_its_values.returningList = NIL;
	return calls_a_volatile_function((Node *) &all_but_its_values) || volatile_condition_walker((Node *) values, NULL);
}

static bool
calls_a_volatile_function(Node *node)
{
	return contain_volatile_functions(node) || volatile_default_walker(node, NULL);
}

static bool
volatile_default_walker(Node *node, void *context)
{
	if (node == NULL)
		return false;
	if (IsA(node, Query))
		return query_tree_walker((Query *) node, volatile_default_walker, context, 0);
	if (IsA(node, FuncExpr))
	{
		FuncExpr   *call = (FuncExpr *) node;
		HeapTuple	function = SearchSysCache1(PROCOID, ObjectIdGetDatum(call->funcid));
		List	   *arguments;

		if (!HeapTupleIsValid(function))
			elog(ERROR, "cache lookup failed for function %u", call->funcid);
		arguments = expand_function_arguments(call->args, false, call->funcresulttype, function);
		ReleaseSysCache(function);
		if (arguments != call->args)
			return calls_a_volatile_function((Node *) arguments);
	}
	return expression_tree_walker(node, volatile_default_walker, context);
}

static bool
volatile_condition_walker(Node *node, void *context)
{
	if (node == NULL)
		return false;
	if (IsA(node, Query))
		return rowbranch_has_a_volatile_condition((Query *) node);
	return expression_tree_walker(node, volatile_condition_walker, context);
}

static Plan *
hold_sources_of(Plan *plan, PlannedStmt *statement, bool asks_again, Bitmapset *values_of_joined_rows)
{
	Index		source;
	AttrNumber	whole_row;
	List	   *what_it_reads;

	if (plan == NULL)
		return NULL;
	if (is_read_by_joined_rows(plan, statement))
		return put_above(plan, list_make1_int(((Scan *) plan)->scanrelid), &target_plan_methods);
	plan->lefttree = hold_sources_of(plan->lefttree, statement, asks_again, values_of_joined_rows);
	if (IsA(plan, NestLoop))
	{
		foreach_node(NestLoopParam, value, ((NestLoop *) plan)->nestParams)
			values_of_joined_rows = bms_add_member(bms_copy(values_of_joined_rows), value->paramno);
	}
	if (!IsA(plan, MergeJoin) || !is_read_by_joined_rows(plan->righttree, statement))
		plan->righttree = hold_sources_of(plan->righttree, statement, asks_again, values_of_joined_rows);
	if (IsA(plan, SubqueryScan))
		((SubqueryScan *) plan)->subplan = hold_sources_of(((SubqueryScan *) plan)->subplan, statement, asks_again, values_of_joined_rows);
	else if (IsA(plan, Append))
		hold_sources_of_each(((Append *) plan)->appendplans, statement, asks_again, values_of_joined_rows);
	else if (IsA(plan, MergeAppend))
		hold_sources_of_each(((MergeAppend *) plan)->mergeplans, statement, asks_again, values_of_joined_rows);
	if (!IsA(plan, Append) && !IsA(plan, MergeAppend))
		return plan;
	whole_row = whole_row_of_a_marked_source(plan, statement, &source);
	if (whole_row == InvalidAttrNumber)
		return plan;
	what_it_reads = list_make2_int(source, whole_row);
	if (!asks_again && !bms_overlap(plan->extParam, values_of_joined_rows))
		what_it_reads = list_concat(what_it_reads, columns_of_the_source(plan, source));
	return put_above(plan, what_it_reads, &source_plan_methods);
}

static void
hold_sources_of_each(List *plans, PlannedStmt *statement, bool asks_again, Bitmapset *values_of_joined_rows)
{
	ListCell   *cell;

	foreach(cell, plans)
		lfirst(cell) = hold_sources_of(lfirst(cell), statement, asks_again, values_of_joined_rows);
}

static AttrNumber
whole_row_of_a_marked_source(Plan *source_rows, PlannedStmt *statement, Index *source)
{
	foreach_node(TargetEntry, column, source_rows->targetlist)
	{
		Var		   *read = (Var *) column->expr;

		if (!IsA(read, Var) || read->varnosyn == 0 || read->varattnosyn != InvalidAttrNumber)
			continue;
		foreach_node(PlanRowMark, mark, statement->rowMarks)
		{
			if (mark->rti == read->varnosyn && mark->markType == ROW_MARK_COPY &&
				rt_fetch(mark->rti, statement->rtable)->relkind == RELKIND_RELATION)
			{
				*source = mark->rti;
				return column->resno;
			}
		}
	}
	return InvalidAttrNumber;
}

static List *
columns_of_the_source(Plan *source_rows, Index source)
{
	List	   *columns = NIL;

	foreach_node(TargetEntry, column, source_rows->targetlist)
	{
		Var		   *read = (Var *) column->expr;

		if (!IsA(read, Var) || read->varnosyn != source)
			return NIL;
		columns = lappend_int(columns, read->varattnosyn);
	}
	return columns;
}

static bool
is_read_by_joined_rows(Plan *plan, PlannedStmt *statement)
{
	if (!IsA(plan, IndexScan) && !IsA(plan, IndexOnlyScan) && !IsA(plan, BitmapHeapScan) && !IsA(plan, TidScan) && !IsA(plan, TidRangeScan))
		return false;
	return bms_membership(plan->extParam) == BMS_MULTIPLE && is_written_or_locked(((Scan *) plan)->scanrelid, statement) &&
		has_a_union_of_the_user(statement);
}

static bool
is_written_or_locked(Index relation, PlannedStmt *statement)
{
	foreach_node(PlanRowMark, mark, statement->rowMarks)
	{
		if (mark->rti == relation)
			return RowMarkRequiresRowShareLock(mark->markType);
	}
	return list_member_int(rowbranch_relations_written_by(statement), relation);
}

static bool
has_a_union_of_the_user(PlannedStmt *statement)
{
	foreach_node(PlanRowMark, mark, statement->rowMarks)
	{
		RangeTblEntry *entry = rt_fetch(mark->rti, statement->rtable);

		if (entry->rtekind == RTE_SUBQUERY && entry->inh && entry->relkind != RELKIND_RELATION)
			return true;
	}
	return false;
}

static Plan *
put_above(Plan *rows, List *what_it_reads, const CustomScanMethods *methods)
{
	CustomScan *held = makeNode(CustomScan);
	Plan	   *plan = &held->scan.plan;

	plan->disabled_nodes = rows->disabled_nodes;
	plan->startup_cost = rows->startup_cost;
	plan->total_cost = rows->total_cost;
	plan->plan_rows = rows->plan_rows;
	plan->plan_width = rows->plan_width;
	plan->plan_node_id = rows->plan_node_id;
	plan->extParam = bms_copy(rows->extParam);
	plan->allParam = bms_copy(rows->allParam);
	plan->lefttree = rows;
	foreach_node(TargetEntry, column, rows->targetlist)
	{
		Oid			type = exprType((Node *) column->expr);
		int32		type_modifier = exprTypmod((Node *) column->expr);
		Oid			collation = exprCollation((Node *) column->expr);
		TargetEntry *given = flatCopyTargetEntry(column);
		TargetEntry *passed_on = flatCopyTargetEntry(column);

		given->expr = (Expr *) makeVar(OUTER_VAR, column->resno, type, type_modifier, collation, 0);
		passed_on->expr = (Expr *) makeVar(INDEX_VAR, column->resno, type, type_modifier, collation, 0);
		held->custom_scan_tlist = lappend(held->custom_scan_tlist, given);
		plan->targetlist = lappend(plan->targetlist, passed_on);
	}
	held->custom_private = what_it_reads;
	held->methods = methods;
	return plan;
}

static Node *
create_source_state(CustomScan *plan)
{
	SourceState *state = palloc0_object(SourceState);

	NodeSetTag(state, T_CustomScanState);
	state->scan.methods = &source_methods;
	state->source = linitial_int(plan->custom_private);
	state->whole_row = lsecond_int(plan->custom_private);
	state->columns = list_copy_tail(plan->custom_private, 2);
	fmgr_info(F_RECORD_IMAGE_EQ, &state->is_same_row);
	return (Node *) state;
}

static Node *
create_target_state(CustomScan *plan)
{
	TargetState *state = palloc0_object(TargetState);

	NodeSetTag(state, T_CustomScanState);
	state->scan.methods = &target_methods;
	state->target = linitial_int(plan->custom_private);
	return (Node *) state;
}

static void
begin_node(CustomScanState *state, EState *estate, int eflags)
{
	PlanState  *held = &state->ss.ps;

	outerPlanState(held) = ExecInitNode(outerPlan(held->plan), estate, eflags);
	held->resultopsset = true;
	held->resultopsfixed = false;
	held->resultops = &TTSOpsVirtual;
	if (estate->es_epq_active == NULL)
		held->ExecProcNode = pass_on_the_next_row;
}

static TupleTableSlot *
pass_on_the_next_row(PlanState *state)
{
	return ExecProcNode(outerPlanState(state));
}

static TupleTableSlot *
next_row_of_the_source(CustomScanState *state)
{
	SourceState *source_state = (SourceState *) state;
	EPQState   *recheck = state->ss.ps.state->es_epq_active;
	ExecAuxRowMark *mark = recheck->relsubs_rowmark[source_state->source - 1];
	TupleTableSlot *row;
	Datum		joined_row;
	bool		is_null;

	if (mark == NULL)
		return ExecProcNode(outerPlanState(state));
	joined_row = ExecGetJunkAttribute(recheck->origslot, mark->wholeAttNo, &is_null);
	if (is_null)
		return NULL;
	if (source_state->columns != NIL)
	{
		if (recheck->relsubs_done[source_state->source - 1])
			return NULL;
		recheck->relsubs_done[source_state->source - 1] = true;
		return row_joined_before_the_wait(source_state, joined_row);
	}
	do
	{
		CHECK_FOR_INTERRUPTS();
		row = ExecProcNode(outerPlanState(state));
	} while (!TupIsNull(row) && !is_the_row_joined_before_the_wait(source_state, row, joined_row));
	return row;
}

static TupleTableSlot *
row_joined_before_the_wait(SourceState *state, Datum joined_row)
{
	ExprContext *per_row = state->scan.ss.ps.ps_ExprContext;
	TupleTableSlot *given = state->scan.ss.ps.ps_ResultTupleSlot;
	MemoryContext caller;
	HeapTupleHeader whole_row;
	HeapTupleData tuple;
	TupleDesc	columns_of_the_table;

	ExecClearTuple(given);
	ResetExprContext(per_row);
	caller = MemoryContextSwitchTo(per_row->ecxt_per_tuple_memory);
	whole_row = DatumGetHeapTupleHeader(joined_row);
	MemoryContextSwitchTo(caller);
	tuple.t_len = HeapTupleHeaderGetDatumLength(whole_row);
	ItemPointerSetInvalid(&tuple.t_self);
	tuple.t_tableOid = InvalidOid;
	tuple.t_data = whole_row;
	columns_of_the_table = lookup_rowtype_tupdesc(HeapTupleHeaderGetTypeId(whole_row), HeapTupleHeaderGetTypMod(whole_row));
	foreach_int(column, state->columns)
	{
		int			place = foreach_current_index(column);

		if (column == InvalidAttrNumber)
		{
			given->tts_values[place] = PointerGetDatum(whole_row);
			given->tts_isnull[place] = false;
		}
		else
			given->tts_values[place] = heap_getattr(&tuple, column, columns_of_the_table, &given->tts_isnull[place]);
	}
	ReleaseTupleDesc(columns_of_the_table);
	return ExecStoreVirtualTuple(given);
}

static bool
is_the_row_joined_before_the_wait(SourceState *state, TupleTableSlot *row, Datum joined_row)
{
	ExprContext *per_row = state->scan.ss.ps.ps_ExprContext;
	MemoryContext caller;
	bool		is_null;
	bool		is_same;
	Datum		whole_row = slot_getattr(row, state->whole_row, &is_null);

	ResetExprContext(per_row);
	caller = MemoryContextSwitchTo(per_row->ecxt_per_tuple_memory);
	is_same = !is_null && DatumGetBool(FunctionCall2(&state->is_same_row, whole_row, joined_row));
	MemoryContextSwitchTo(caller);
	return is_same;
}

static TupleTableSlot *
next_row_of_the_target(CustomScanState *state)
{
	TargetState *target_state = (TargetState *) state;
	EState	   *estate = state->ss.ps.state;
	TupleTableSlot *row = estate->es_epq_active->relsubs_slot[target_state->target - 1];

	if (!TupIsNull(row) && TupIsNull(target_state->changed_row))
	{
		if (target_state->changed_row == NULL)
		{
			MemoryContext caller = MemoryContextSwitchTo(estate->es_query_cxt);

			target_state->changed_row = ExecInitExtraTupleSlot(estate, row->tts_tupleDescriptor, row->tts_ops);
			MemoryContextSwitchTo(caller);
		}
		copy_row(target_state->changed_row, row);
	}
	return ExecProcNode(outerPlanState(state));
}

static void
copy_row(TupleTableSlot *to, TupleTableSlot *from)
{
	ExecCopySlot(to, from);
	to->tts_tableOid = from->tts_tableOid;
	to->tts_tid = from->tts_tid;
}

static void
end_node(CustomScanState *state)
{
	ExecEndNode(outerPlanState(state));
}

static void
rescan_source(CustomScanState *state)
{
	EPQState   *recheck = state->ss.ps.state->es_epq_active;
	Index		source = ((SourceState *) state)->source;

	if (recheck != NULL)
		recheck->relsubs_done[source - 1] = recheck->relsubs_blocked[source - 1];
	rescan_rows(state);
}

static void
rescan_rows(CustomScanState *state)
{
	PlanState  *source_rows = outerPlanState(state);

	if (source_rows->chgParam == NULL)
		ExecReScan(source_rows);
}

static void
rescan_target(CustomScanState *state)
{
	TupleTableSlot *changed_row = ((TargetState *) state)->changed_row;

	if (!TupIsNull(changed_row))
	{
		EPQState   *recheck = state->ss.ps.state->es_epq_active;
		TupleTableSlot *row = recheck->relsubs_slot[((TargetState *) state)->target - 1];

		if (bms_is_member(recheck->epqParam, state->ss.ps.chgParam))
			ExecClearTuple(changed_row);
		else if (TupIsNull(row))
			copy_row(row, changed_row);
	}
	rescan_rows(state);
}
