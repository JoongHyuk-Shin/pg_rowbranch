#include "postgres.h"

#include "access/htup_details.h"
#include "access/table.h"
#include "catalog/namespace.h"
#include "catalog/pg_proc.h"
#include "catalog/pg_type_d.h"
#include "executor/executor.h"
#include "fmgr.h"
#include "nodes/execnodes.h"
#include "nodes/makefuncs.h"
#include "rewrite/rewriteHandler.h"
#include "utils/builtins.h"
#include "utils/lsyscache.h"
#include "utils/memutils.h"
#include "utils/rel.h"
#include "utils/syscache.h"

#include "live_checks.h"
#include "proposed.h"

typedef struct LiveChecks
{
	ResultRelInfo *result;
	EState	   *estate;
	AttrNumber	dead_attnum;
	ExprState **prepared;
} LiveChecks;

typedef struct LiveCheck
{
	LiveChecks *checks;
	int			index;
} LiveCheck;

typedef struct GivenChecks
{
	Oid			relid;
	ResultRelInfo *result;
	EState	   *estate;
	TupleTableSlot *slot;
} GivenChecks;

static ExecutorStart_hook_type prev_executor_start_hook = NULL;

static void start_with_live_checks(QueryDesc *queryDesc, int eflags);
static void install_live_checks(ResultRelInfo *result, EState *estate);
static AttrNumber attnum_named(TupleDesc desc, const char *name);
static Datum check_live_row(ExprState *state, ExprContext *econtext, bool *isnull);
static void prepare_checks(LiveChecks *checks);
static GivenChecks *given_checks(FunctionCallInfo fcinfo, HeapTupleHeader row);

PG_FUNCTION_INFO_V1(rowbranch_row_checked);

void
rowbranch_live_checks_init(void)
{
	prev_executor_start_hook = ExecutorStart_hook;
	ExecutorStart_hook = start_with_live_checks;
}

static void
start_with_live_checks(QueryDesc *queryDesc, int eflags)
{
	ListCell   *cell;
	Oid			schema = InvalidOid;

	if (prev_executor_start_hook)
		prev_executor_start_hook(queryDesc, eflags);
	else
		standard_ExecutorStart(queryDesc, eflags);
	if ((eflags & EXEC_FLAG_EXPLAIN_ONLY) != 0 || queryDesc->estate == NULL)
		return;
	foreach(cell, queryDesc->estate->es_opened_result_relations)
	{
		ResultRelInfo *result = lfirst(cell);
		TupleConstr *constr = RelationGetDescr(result->ri_RelationDesc)->constr;

		if (constr == NULL || constr->num_check == 0 || result->ri_CheckConstraintExprs != NULL)
			continue;
		if (!OidIsValid(schema))
			schema = get_namespace_oid("rowbranch", true);
		if (OidIsValid(schema) && RelationGetNamespace(result->ri_RelationDesc) == schema)
			install_live_checks(result, queryDesc->estate);
	}
}

static void
install_live_checks(ResultRelInfo *result, EState *estate)
{
	TupleDesc	desc = RelationGetDescr(result->ri_RelationDesc);
	int			ncheck = desc->constr->num_check;
	AttrNumber	dead_attnum = attnum_named(desc, "rb_dead");
	MemoryContext oldcxt;
	LiveChecks *checks;

	if (dead_attnum == InvalidAttrNumber)
		return;
	oldcxt = MemoryContextSwitchTo(estate->es_query_cxt);
	result->ri_CheckConstraintExprs = palloc0_array(ExprState *, ncheck);
	if (attnum_named(desc, "rb_until") != InvalidAttrNumber)
	{
		MemoryContextSwitchTo(oldcxt);
		return;
	}
	checks = palloc0_object(LiveChecks);
	checks->result = result;
	checks->estate = estate;
	checks->dead_attnum = dead_attnum;
	for (int i = 0; i < ncheck; i++)
	{
		ExprState  *state = makeNode(ExprState);
		LiveCheck  *check = palloc0_object(LiveCheck);

		check->checks = checks;
		check->index = i;
		state->evalfunc = check_live_row;
		state->evalfunc_private = check;
		result->ri_CheckConstraintExprs[i] = state;
	}
	MemoryContextSwitchTo(oldcxt);
}

static AttrNumber
attnum_named(TupleDesc desc, const char *name)
{
	for (int i = 0; i < desc->natts; i++)
	{
		Form_pg_attribute attr = TupleDescAttr(desc, i);

		if (!attr->attisdropped && strcmp(NameStr(attr->attname), name) == 0)
			return attr->attnum;
	}
	return InvalidAttrNumber;
}

static Datum
check_live_row(ExprState *state, ExprContext *econtext, bool *isnull)
{
	LiveCheck  *check = state->evalfunc_private;
	LiveChecks *checks = check->checks;
	bool		dead_isnull;
	Datum		dead = slot_getattr(econtext->ecxt_scantuple, checks->dead_attnum, &dead_isnull);

	if (!dead_isnull && DatumGetBool(dead))
	{
		*isnull = false;
		return BoolGetDatum(true);
	}
	if (checks->prepared == NULL)
		prepare_checks(checks);
	if (checks->prepared[check->index] == NULL)
	{
		*isnull = false;
		return BoolGetDatum(true);
	}
	return ExecEvalExpr(checks->prepared[check->index], econtext, isnull);
}

static void
prepare_checks(LiveChecks *checks)
{
	Relation	rel = checks->result->ri_RelationDesc;
	ConstrCheck *constraints = RelationGetDescr(rel)->constr->check;
	int			ncheck = RelationGetDescr(rel)->constr->num_check;
	MemoryContext oldcxt = MemoryContextSwitchTo(checks->estate->es_query_cxt);
	ExprState **prepared = palloc0_array(ExprState *, ncheck);

	for (int i = 0; i < ncheck; i++)
	{
		Expr	   *expression;

		if (!constraints[i].ccenforced)
			continue;
		expression = stringToNode(constraints[i].ccbin);
		expression = (Expr *) expand_generated_columns_in_expr((Node *) expression, rel, 1);
		prepared[i] = ExecPrepareExpr(expression, checks->estate);
	}
	checks->prepared = prepared;
	MemoryContextSwitchTo(oldcxt);
}

Node *
rowbranch_row_checked_call(Node *row)
{
	Oid			argtypes[1] = {RECORDOID};

	return rowbranch_internal_call("row_checked", argtypes, list_make1(row), BOOLOID, COERCE_EXPLICIT_CALL);
}

Datum
rowbranch_row_checked(PG_FUNCTION_ARGS)
{
	HeapTupleHeader row = PG_GETARG_HEAPTUPLEHEADER(0);
	GivenChecks *checks = fcinfo->flinfo->fn_extra;
	HeapTupleData tuple;
	Relation	data;

	if (checks == NULL)
		checks = fcinfo->flinfo->fn_extra = given_checks(fcinfo, row);
	data = table_open(checks->relid, AccessShareLock);
	checks->result->ri_RelationDesc = data;
	tuple.t_len = HeapTupleHeaderGetDatumLength(row);
	ItemPointerSetInvalid(&tuple.t_self);
	tuple.t_tableOid = checks->relid;
	tuple.t_data = row;
	ResetPerTupleExprContext(checks->estate);
	ExecStoreHeapTuple(&tuple, checks->slot, false);
	if (data->rd_att->constr != NULL)
		ExecConstraints(checks->result, checks->slot, checks->estate);
	ExecClearTuple(checks->slot);
	table_close(data, NoLock);
	PG_RETURN_BOOL(true);
}

static GivenChecks *
given_checks(FunctionCallInfo fcinfo, HeapTupleHeader row)
{
	MemoryContext oldcxt = MemoryContextSwitchTo(fcinfo->flinfo->fn_mcxt);
	GivenChecks *checks = palloc0_object(GivenChecks);
	Relation	data;

	checks->relid = get_typ_typrelid(HeapTupleHeaderGetTypeId(row));
	if (!OidIsValid(checks->relid) || get_rel_namespace(checks->relid) != get_namespace_oid("rowbranch", false))
		elog(ERROR, "rowbranch.row_checked needs a row of a storage table");
	data = table_open(checks->relid, AccessShareLock);
	checks->estate = CreateExecutorState();
	checks->result = makeNode(ResultRelInfo);
	checks->slot = MakeSingleTupleTableSlot(CreateTupleDescCopy(RelationGetDescr(data)), &TTSOpsHeapTuple);
	MemoryContextSwitchTo(checks->estate->es_query_cxt);
	InitResultRelInfo(checks->result, data, 0, NULL, 0);
	table_close(data, NoLock);
	MemoryContextSwitchTo(oldcxt);
	return checks;
}
