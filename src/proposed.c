#include "postgres.h"

#include "access/genam.h"
#include "access/htup_details.h"
#include "access/relation.h"
#include "access/stratnum.h"
#include "catalog/namespace.h"
#include "catalog/pg_proc.h"
#include "catalog/pg_trigger.h"
#include "catalog/pg_type_d.h"
#include "commands/trigger.h"
#include "common/hashfn.h"
#include "executor/executor.h"
#include "fmgr.h"
#include "nodes/makefuncs.h"
#include "nodes/nodeFuncs.h"
#include "pgstat.h"
#include "utils/builtins.h"
#include "utils/datum.h"
#include "utils/hsearch.h"
#include "utils/lsyscache.h"
#include "utils/memutils.h"
#include "utils/rel.h"
#include "utils/syscache.h"
#include "utils/typcache.h"

#include "proposed.h"
#include "triggers.h"
#include "upsert.h"

typedef struct ProposedRows
{
	Oid			view;
	UserTriggers *triggers;
	EState	   *estate;
	ResultRelInfo *result;
	TupleTableSlot *slot;
	bool	   *is_generated;
} ProposedRows;

typedef struct FiredEntry
{
	uint32		hash;
	List	   *rows;
} FiredEntry;

typedef struct FiredRows
{
	MemoryContext cxt;
	Oid			view;
	TupleDesc	desc;
	bool	   *is_generated;
	HTAB	   *entries;
	MemoryContextCallback callback;
	struct FiredRows *next;
} FiredRows;

typedef struct MetRow
{
	struct MetRow *next;
	int64		met;
	int64		applying;
	int64		applied;
	bool	   *nulls;
	Datum		values[FLEXIBLE_ARRAY_MEMBER];
} MetRow;

typedef struct MetEntry
{
	uint32		hash;
	MetRow	   *rows;
} MetEntry;

typedef struct MetRows
{
	MemoryContext cxt;
	MemoryContext statement;
	Oid			data;
	TupleDesc	desc;
	bool		are_nulls_equal;
	FmgrInfo   *equal;
	FmgrInfo   *hash;
	Oid		   *collations;
	HTAB	   *entries;
	Datum	   *values;
	bool	   *nulls;
	int64		arrived;
	MetRow	   *applying;
	MemoryContextCallback callback;
	struct MetRows *next;
} MetRows;

static FiredRows *fired_rows = NULL;
static MetRows *met_lists = NULL;

PG_FUNCTION_INFO_V1(rowbranch_before_insert);
PG_FUNCTION_INFO_V1(rowbranch_met_once);

static ProposedRows *proposed_rows(FunctionCallInfo fcinfo, Oid view);
static void use_only_before_insert(ProposedRows *state, Oid function, MemoryContext cxt);
static Datum fire_before_insert(PG_FUNCTION_ARGS);
static bool *generated_columns(Relation view);
static void remember_fired(ProposedRows *state, HeapTuple row);
static FiredRows *fired_rows_of(Oid view);
static FiredRows *begin_fired_rows(ProposedRows *state);
static void forget_fired_rows(void *arg);
static uint32 row_hash(FiredRows *fired, HeapTuple row);
static bool is_same_row(FiredRows *fired, HeapTuple left, HeapTuple right);
static bool is_made_by_rewrite(FunctionCallInfo fcinfo);
static MetRows *met_rows(FunctionCallInfo fcinfo, Oid index_oid, HeapTupleHeader key);
static bool is_matchable(MetRows *met);
static MetRow *met_row(MetRows *met);
static bool is_key_of(MetRows *met, MetRow *row);
static void forget_met_rows(void *arg);
static void apply_met(MetRow *row);
static void raise_met_twice(void);

Node *
rowbranch_before_insert_call(Node *row, Oid rowtype)
{
	Oid			argtypes[1] = {ANYELEMENTOID};

	return rowbranch_internal_call("before_insert", argtypes, list_make1(rowbranch_checked_type(row, rowtype)), rowtype,
								   COERCE_IMPLICIT_CAST);
}

Datum
rowbranch_before_insert(PG_FUNCTION_ARGS)
{
	ProposedRows *state = fcinfo->flinfo->fn_extra;
	HeapTupleHeader given;
	HeapTupleData tuple;
	HeapTuple	row;
	bool		is_kept;

	if (!is_made_by_rewrite(fcinfo))
		ereport(ERROR,
				(errcode(ERRCODE_INSUFFICIENT_PRIVILEGE),
				 errmsg("rowbranch.before_insert runs only inside INSERT ... ON CONFLICT on a branched table")));
	given = PG_GETARG_HEAPTUPLEHEADER(0);
	if (state == NULL)
		state = fcinfo->flinfo->fn_extra = proposed_rows(fcinfo, get_typ_typrelid(HeapTupleHeaderGetTypeId(given)));
	tuple.t_len = HeapTupleHeaderGetDatumLength(given);
	ItemPointerSetInvalid(&tuple.t_self);
	tuple.t_tableOid = state->view;
	tuple.t_data = given;
	ResetPerTupleExprContext(state->estate);
	ExecStoreHeapTuple(&tuple, state->slot, false);
	state->result->ri_RelationDesc = relation_open(state->view, AccessShareLock);
	is_kept = ExecBRInsertTriggers(state->estate, state->result, state->slot);
	relation_close(state->result->ri_RelationDesc, NoLock);
	row = is_kept ? ExecCopySlotHeapTuple(state->slot) : NULL;
	ExecClearTuple(state->slot);
	if (row == NULL)
		PG_RETURN_NULL();
	remember_fired(state, row);
	PG_RETURN_DATUM(heap_copy_tuple_as_datum(row, state->slot->tts_tupleDescriptor));
}

bool
rowbranch_take_fired(Relation view, HeapTuple row)
{
	FiredRows  *fired = fired_rows_of(RelationGetRelid(view));
	FiredEntry *entry;
	uint32		hash;

	if (fired == NULL)
		return false;
	hash = row_hash(fired, row);
	entry = hash_search(fired->entries, &hash, HASH_FIND, NULL);
	if (entry == NULL)
		return false;
	foreach_ptr(HeapTupleData, kept, entry->rows)
	{
		if (!is_same_row(fired, kept, row))
			continue;
		entry->rows = foreach_delete_current(entry->rows, kept);
		heap_freetuple(kept);
		return true;
	}
	return false;
}

Node *
rowbranch_met_once_call(Node *applies, Oid index, Node *key, Node *order, bool is_triggered)
{
	Oid			argtypes[5] = {BOOLOID, OIDOID, RECORDOID, INT8OID, BOOLOID};
	Node	   *index_const = (Node *) makeConst(OIDOID, -1, InvalidOid, sizeof(Oid), ObjectIdGetDatum(index), false, true);

	return rowbranch_internal_call("met_once", argtypes,
								   list_make5(applies, index_const, key, order, makeBoolConst(is_triggered, false)), BOOLOID,
								   COERCE_IMPLICIT_CAST);
}

Datum
rowbranch_met_once(PG_FUNCTION_ARGS)
{
	MetRows    *met = fcinfo->flinfo->fn_extra;
	bool		applies = !PG_ARGISNULL(0) && PG_GETARG_BOOL(0);
	HeapTupleHeader key;
	HeapTupleData tuple;
	MetRow	   *row;
	int64		order;

	if (!is_made_by_rewrite(fcinfo))
		ereport(ERROR,
				(errcode(ERRCODE_INSUFFICIENT_PRIVILEGE),
				 errmsg("rowbranch.met_once runs only inside INSERT ... ON CONFLICT on a branched table")));
	if (PG_ARGISNULL(2))
		PG_RETURN_BOOL(applies);
	key = PG_GETARG_HEAPTUPLEHEADER(2);
	if (met == NULL)
		met = fcinfo->flinfo->fn_extra = met_rows(fcinfo, PG_GETARG_OID(1), key);
	tuple.t_len = HeapTupleHeaderGetDatumLength(key);
	ItemPointerSetInvalid(&tuple.t_self);
	tuple.t_tableOid = InvalidOid;
	tuple.t_data = key;
	heap_deform_tuple(&tuple, met->desc, met->values, met->nulls);
	if (!is_matchable(met))
		PG_RETURN_BOOL(applies);
	met->arrived++;
	order = PG_ARGISNULL(3) ? met->arrived : PG_GETARG_INT64(3);
	row = met_row(met);
	if (row->applied < order)
		raise_met_twice();
	row->met = Max(row->met, order);
	if (!applies)
		PG_RETURN_BOOL(false);
	row->applying = order;
	if (PG_GETARG_BOOL(4))
		met->applying = row;
	else
		apply_met(row);
	PG_RETURN_BOOL(true);
}

void
rowbranch_apply_met(Relation view, bool is_updated)
{
	MemoryContext statement = rowbranch_statement_context();

	for (MetRows *met = met_lists; met != NULL; met = met->next)
	{
		MetRow	   *row = met->applying;

		if (row == NULL || met->statement != statement || met->data != rowbranch_data_of(RelationGetRelid(view)))
			continue;
		met->applying = NULL;
		if (is_updated)
			apply_met(row);
	}
}

static ProposedRows *
proposed_rows(FunctionCallInfo fcinfo, Oid view_oid)
{
	MemoryContext cxt = fcinfo->flinfo->fn_mcxt;
	MemoryContext oldcxt = MemoryContextSwitchTo(cxt);
	ProposedRows *state = palloc0_object(ProposedRows);
	Relation	view = relation_open(view_oid, AccessShareLock);

	state->view = view_oid;
	state->triggers = rowbranch_view_triggers(view, cxt);
	state->is_generated = generated_columns(view);
	state->slot = MakeSingleTupleTableSlot(CreateTupleDescCopy(RelationGetDescr(view)), &TTSOpsHeapTuple);
	state->estate = CreateExecutorState();
	MemoryContextSwitchTo(state->estate->es_query_cxt);
	state->result = makeNode(ResultRelInfo);
	InitResultRelInfo(state->result, view, 0, NULL, 0);
	use_only_before_insert(state, fcinfo->flinfo->fn_oid, cxt);
	relation_close(view, NoLock);
	MemoryContextSwitchTo(oldcxt);
	return state;
}

static void
use_only_before_insert(ProposedRows *state, Oid function, MemoryContext cxt)
{
	TriggerDesc *desc = palloc0_object(TriggerDesc);
	FmgrInfo   *call = palloc0_object(FmgrInfo);

	desc->triggers = palloc0_object(Trigger);
	desc->numtriggers = 1;
	desc->trig_insert_before_row = true;
	desc->triggers[0].tgname = pstrdup("rowbranch_before");
	desc->triggers[0].tgfoid = function;
	desc->triggers[0].tgtype = TRIGGER_TYPE_ROW | TRIGGER_TYPE_BEFORE | TRIGGER_TYPE_INSERT;
	desc->triggers[0].tgenabled = TRIGGER_FIRES_ALWAYS;
	call->fn_addr = fire_before_insert;
	call->fn_oid = function;
	call->fn_stats = TRACK_FUNC_ALL;
	call->fn_mcxt = cxt;
	call->fn_extra = state;
	state->result->ri_TrigDesc = desc;
	state->result->ri_TrigFunctions = call;
	state->result->ri_TrigWhenExprs = palloc0_array(ExprState *, 1);
	state->result->ri_TrigInstrument = NULL;
}

static Datum
fire_before_insert(PG_FUNCTION_ARGS)
{
	ProposedRows *state = fcinfo->flinfo->fn_extra;

	return PointerGetDatum(rowbranch_fire_before(state->triggers, (TriggerData *) fcinfo->context));
}

static bool *
generated_columns(Relation view)
{
	TupleDesc	desc = RelationGetDescr(view);
	bool	   *is_generated = palloc0_array(bool, desc->natts);
	Oid			data = rowbranch_data_of(RelationGetRelid(view));

	if (!OidIsValid(data))
		elog(ERROR, "\"%s\" is not a branched table", RelationGetRelationName(view));
	for (int i = 0; i < desc->natts; i++)
	{
		Form_pg_attribute attr = TupleDescAttr(desc, i);

		is_generated[i] = attr->attisdropped || get_attgenerated(data, get_attnum(data, NameStr(attr->attname))) != '\0';
	}
	return is_generated;
}

static void
remember_fired(ProposedRows *state, HeapTuple row)
{
	FiredRows  *fired = fired_rows_of(state->view);
	FiredEntry *entry;
	MemoryContext oldcxt;
	uint32		hash;
	bool		found;

	if (fired == NULL)
		fired = begin_fired_rows(state);
	hash = row_hash(fired, row);
	entry = hash_search(fired->entries, &hash, HASH_ENTER, &found);
	oldcxt = MemoryContextSwitchTo(fired->cxt);
	entry->rows = lappend(found ? entry->rows : NIL, heap_copytuple(row));
	MemoryContextSwitchTo(oldcxt);
}

static FiredRows *
fired_rows_of(Oid view)
{
	MemoryContext cxt = rowbranch_statement_context();
	FiredRows  *fired = fired_rows;

	while (fired != NULL && (fired->cxt != cxt || fired->view != view))
		fired = fired->next;
	return fired;
}

static FiredRows *
begin_fired_rows(ProposedRows *state)
{
	MemoryContext cxt = rowbranch_statement_context();
	HASHCTL		ctl = {.keysize = sizeof(uint32), .entrysize = sizeof(FiredEntry)};
	MemoryContext oldcxt;
	FiredRows  *fired;

	if (cxt == NULL)
		elog(ERROR, "rowbranch.before_insert was called outside a statement");
	oldcxt = MemoryContextSwitchTo(cxt);
	fired = palloc0_object(FiredRows);
	fired->cxt = cxt;
	fired->view = state->view;
	fired->desc = CreateTupleDescCopy(state->slot->tts_tupleDescriptor);
	fired->is_generated = palloc_array(bool, fired->desc->natts);
	memcpy(fired->is_generated, state->is_generated, sizeof(bool) * fired->desc->natts);
	ctl.hcxt = cxt;
	fired->entries = hash_create("rowbranch fired rows", 64, &ctl, HASH_ELEM | HASH_BLOBS | HASH_CONTEXT);
	fired->callback.func = forget_fired_rows;
	fired->callback.arg = fired;
	MemoryContextRegisterResetCallback(cxt, &fired->callback);
	MemoryContextSwitchTo(oldcxt);
	fired->next = fired_rows;
	fired_rows = fired;
	return fired;
}

static void
forget_fired_rows(void *arg)
{
	FiredRows **link = &fired_rows;

	while (*link != NULL && *link != arg)
		link = &(*link)->next;
	if (*link != NULL)
		*link = (*link)->next;
}

static uint32
row_hash(FiredRows *fired, HeapTuple row)
{
	uint32		hash = 0;

	for (int i = 0; i < fired->desc->natts; i++)
	{
		Form_pg_attribute attr = TupleDescAttr(fired->desc, i);
		Datum		value;
		bool		isnull;

		if (fired->is_generated[i])
			continue;
		value = heap_getattr(row, i + 1, fired->desc, &isnull);
		hash = hash_combine(hash, isnull ? 0 : datum_image_hash(value, attr->attbyval, attr->attlen));
	}
	return hash;
}

static bool
is_same_row(FiredRows *fired, HeapTuple left, HeapTuple right)
{
	for (int i = 0; i < fired->desc->natts; i++)
	{
		Form_pg_attribute attr = TupleDescAttr(fired->desc, i);
		Datum		left_value;
		Datum		right_value;
		bool		left_null;
		bool		right_null;

		if (fired->is_generated[i])
			continue;
		left_value = heap_getattr(left, i + 1, fired->desc, &left_null);
		right_value = heap_getattr(right, i + 1, fired->desc, &right_null);
		if (left_null != right_null ||
			(!left_null && !datum_image_eq(left_value, right_value, attr->attbyval, attr->attlen)))
			return false;
	}
	return true;
}

Node *
rowbranch_internal_call(const char *name, const Oid *argtypes, List *args, Oid rettype, CoercionForm form)
{
	Oid			function = GetSysCacheOid3(PROCNAMEARGSNSP, Anum_pg_proc_oid, CStringGetDatum(name),
										   PointerGetDatum(buildoidvector(argtypes, list_length(args))),
										   ObjectIdGetDatum(get_namespace_oid("rowbranch", false)));

	if (!OidIsValid(function))
		elog(ERROR, "function rowbranch.%s does not exist", name);
	foreach_ptr(Node, arg, args)
	{
		Oid			declared = argtypes[foreach_current_index(arg)];
		Oid			given = exprType(arg);

		if (declared == RECORDOID || declared == ANYELEMENTOID ? !type_is_rowtype(given) : given != declared)
			elog(ERROR, "function rowbranch.%s takes %s as argument %d, not %s", name, format_type_be(declared),
				 foreach_current_index(arg) + 1, format_type_be(given));
	}
	return (Node *) makeFuncExpr(function, rettype, args, InvalidOid, InvalidOid, form);
}

Node *
rowbranch_checked_type(Node *value, Oid type)
{
	if (exprType(value) != type)
		elog(ERROR, "rowbranch: a value of type %s stands where %s is expected", format_type_be(exprType(value)), format_type_be(type));
	return value;
}

static bool
is_made_by_rewrite(FunctionCallInfo fcinfo)
{
	FuncExpr   *call = (FuncExpr *) fcinfo->flinfo->fn_expr;

	return call != NULL && IsA(call, FuncExpr) && call->funcformat == COERCE_IMPLICIT_CAST;
}

static MetRows *
met_rows(FunctionCallInfo fcinfo, Oid index_oid, HeapTupleHeader key)
{
	MemoryContext oldcxt = MemoryContextSwitchTo(fcinfo->flinfo->fn_mcxt);
	MetRows    *met = palloc0_object(MetRows);
	HASHCTL		ctl = {.keysize = sizeof(uint32), .entrysize = sizeof(MetEntry), .hcxt = fcinfo->flinfo->fn_mcxt};
	Relation	index = index_open(index_oid, AccessShareLock);
	int			nkeys = index->rd_index->indnkeyatts - 1;

	met->cxt = fcinfo->flinfo->fn_mcxt;
	met->statement = rowbranch_statement_context();
	met->data = index->rd_index->indrelid;
	met->desc = lookup_rowtype_tupdesc_copy(HeapTupleHeaderGetTypeId(key), HeapTupleHeaderGetTypMod(key));
	if (met->desc->natts != nkeys)
		elog(ERROR, "rowbranch.met_once got %d values for index \"%s\"", met->desc->natts, RelationGetRelationName(index));
	met->are_nulls_equal = index->rd_index->indnullsnotdistinct;
	met->equal = palloc0_array(FmgrInfo, nkeys);
	met->hash = palloc0_array(FmgrInfo, nkeys);
	met->collations = palloc_array(Oid, nkeys);
	met->values = palloc_array(Datum, nkeys);
	met->nulls = palloc_array(bool, nkeys);
	for (int i = 0; i < nkeys; i++)
	{
		Oid			type = index->rd_opcintype[i + 1];
		Oid			equality = get_opfamily_member(index->rd_opfamily[i + 1], type, type, BTEqualStrategyNumber);
		RegProcedure left;
		RegProcedure right;

		if (!OidIsValid(equality))
			elog(ERROR, "no equality operator for key %d of index \"%s\"", i + 2, RelationGetRelationName(index));
		fmgr_info_cxt(get_opcode(equality), &met->equal[i], met->cxt);
		if (OidIsValid(lookup_type_cache(TupleDescAttr(met->desc, i)->atttypid, TYPECACHE_HASH_PROC)->hash_proc) &&
			get_op_hash_functions(equality, &left, &right))
			fmgr_info_cxt(left, &met->hash[i], met->cxt);
		met->collations[i] = index->rd_indcollation[i + 1];
	}
	met->entries = hash_create("rowbranch met rows", 64, &ctl, HASH_ELEM | HASH_BLOBS | HASH_CONTEXT);
	met->callback.func = forget_met_rows;
	met->callback.arg = met;
	MemoryContextRegisterResetCallback(met->cxt, &met->callback);
	met->next = met_lists;
	met_lists = met;
	index_close(index, NoLock);
	MemoryContextSwitchTo(oldcxt);
	return met;
}

static bool
is_matchable(MetRows *met)
{
	for (int i = 0; i < met->desc->natts && !met->are_nulls_equal; i++)
		if (met->nulls[i])
			return false;
	return true;
}

static MetRow *
met_row(MetRows *met)
{
	uint32		hash = 0;
	MetEntry   *entry;
	MetRow	   *row;
	MemoryContext oldcxt;
	bool		found;

	for (int i = 0; i < met->desc->natts; i++)
		if (!met->nulls[i] && OidIsValid(met->hash[i].fn_oid))
			hash = hash_combine(hash, DatumGetUInt32(FunctionCall1Coll(&met->hash[i], met->collations[i], met->values[i])));
	entry = hash_search(met->entries, &hash, HASH_ENTER, &found);
	if (!found)
		entry->rows = NULL;
	for (row = entry->rows; row != NULL; row = row->next)
		if (is_key_of(met, row))
			return row;
	oldcxt = MemoryContextSwitchTo(met->cxt);
	row = palloc0(offsetof(MetRow, values) + (sizeof(Datum) + sizeof(bool)) * met->desc->natts);
	row->nulls = (bool *) &row->values[met->desc->natts];
	for (int i = 0; i < met->desc->natts; i++)
	{
		Form_pg_attribute attr = TupleDescAttr(met->desc, i);

		row->nulls[i] = met->nulls[i];
		row->values[i] = met->nulls[i] ? (Datum) 0 : datumCopy(met->values[i], attr->attbyval, attr->attlen);
	}
	row->applied = PG_INT64_MAX;
	row->next = entry->rows;
	entry->rows = row;
	MemoryContextSwitchTo(oldcxt);
	return row;
}

static bool
is_key_of(MetRows *met, MetRow *row)
{
	for (int i = 0; i < met->desc->natts; i++)
	{
		if (met->nulls[i] != row->nulls[i])
			return false;
		if (!met->nulls[i] && !DatumGetBool(FunctionCall2Coll(&met->equal[i], met->collations[i], met->values[i], row->values[i])))
			return false;
	}
	return true;
}

static void
forget_met_rows(void *arg)
{
	MetRows   **link = &met_lists;

	while (*link != NULL && *link != arg)
		link = &(*link)->next;
	if (*link != NULL)
		*link = (*link)->next;
}

static void
apply_met(MetRow *row)
{
	if (row->applying < row->met)
		raise_met_twice();
	row->applied = Min(row->applied, row->applying);
}

static void
raise_met_twice(void)
{
	ereport(ERROR,
			(errcode(ERRCODE_CARDINALITY_VIOLATION),
			 errmsg("%s command cannot affect row a second time", "ON CONFLICT DO UPDATE"),
			 errhint("Ensure that no rows proposed for insertion within the same command have duplicate constrained values.")));
}
