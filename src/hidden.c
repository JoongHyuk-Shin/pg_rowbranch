#include "postgres.h"

#include "access/table.h"
#include "access/tableam.h"
#include "access/xact.h"
#include "catalog/pg_type_d.h"
#include "executor/executor.h"
#include "executor/instrument.h"
#include "fmgr.h"
#include "lib/ilist.h"
#include "miscadmin.h"
#include "nodes/makefuncs.h"
#include "nodes/nodeFuncs.h"
#include "storage/lmgr.h"
#include "utils/array.h"
#include "utils/hsearch.h"
#include "utils/lsyscache.h"
#include "utils/memutils.h"
#include "utils/regproc.h"
#include "utils/rel.h"
#include "utils/snapmgr.h"

#include "rowbranch.h"

PG_FUNCTION_INFO_V1(rowbranch_key_is_in_the_way);
PG_FUNCTION_INFO_V1(rowbranch_passes_the_policies);

#define COMMAND_NO_READ_SEES ((CommandId) 0xFFFFFFF0)
#define COMMAND_AFTER_THAT (COMMAND_NO_READ_SEES + 1)
#define ASK_THE_POLICIES (-1)

typedef struct PlaceInALayer
{
	Oid			layer_oid;
	BlockNumber block;
	uint32		offset;
} PlaceInALayer;

typedef struct HiddenRow
{
	PlaceInALayer place;
	dlist_node	node;
	EState	   *estate;
	ResultRelInfo *claim;
	List	   *entered;
	int			refused_by;
	MemoryContextCallback at_the_end;
} HiddenRow;

typedef struct RowHeld
{
	bool		is_live;
	bool		is_of_this_transaction;
	bool		is_a_copy;
	CommandId	written_by;
} RowHeld;

static dlist_head rows_put = DLIST_STATIC_INIT(rows_put);
static HTAB *rows_put_by_place = NULL;

static List *indexes_that_meet(TupleTableSlot *row, PlanState *rows, Oid key_index);
static List *indexes_listed_in(TupleTableSlot *row, PlanState *rows, const char *column_name, Oid key_index);
static bool is_put_in_the_way(List *met_by, TupleTableSlot *layer_row, int refused_by, ResultRelInfo *claim, EState *estate);
static bool is_put_and_entered_in(List *indexes, TupleTableSlot *layer_row, ResultRelInfo *claim, EState *estate);
static ResultRelInfo in_the_indexes_it_is_met_by(ResultRelInfo *claim, List *indexes, EState *estate);
static bool is_beaten_in(List *indexes, TupleTableSlot *layer_row, ResultRelInfo *claim, EState *estate);
static bool is_entered_in_more(HiddenRow *hidden, List *met_by, TupleTableSlot *layer_row, ResultRelInfo *claim, EState *estate);
static bool is_held_by_a_row_written_since(ItemPointer place, int refused_by, ResultRelInfo *claim, EState *estate);
static void note_the_hidden_row(ItemPointer place, List *entered, int refused_by, ResultRelInfo *claim, EState *estate);
static void forget_the_hidden_row(void *hidden_row);
static void make_way_for(TupleTableSlot *row, ResultRelInfo *claim, EState *estate);
static void take_out(Relation layer, ItemPointer place, CommandId command, EState *estate);
static ResultRelInfo *claim_fed_by(PlanState *rows);
static HiddenRow *row_put_at(Relation layer, ItemPointer place);
static PlaceInALayer place_of(Relation layer, ItemPointer place);
static bool is_free_in(List *indexes, ResultRelInfo *written, TupleTableSlot *layer_row, EState *estate, ItemPointer held_at);
static TupleTableSlot *store_in_the_slot_of_the_layer(ResultRelInfo *claim, TupleTableSlot *row);
static RowHeld row_held_at(Relation layer, ItemPointer place);
static bool is_a_copy_made_since(Relation layer, ItemPointer place, CommandId command);
static Expr *call_of_a_branch_write(const char *function_name, List *arguments);
static Expr *relation_named(Oid relation_oid);
static ModifyTableState *writer_that_asks(FunctionCallInfo call, Oid layer_oid);
static TupleTableSlot *slot_of_the_given(HeapTupleHeader given, Relation layer, HeapTuple row);

TupleTableSlot *
rowbranch_each_row_to_claim(PlanState *rows)
{
	AttrNumber	refused_by_attno = ExecFindJunkAttributeInTlist(rows->plan->targetlist, REFUSED_BY_NAME);
	bool		is_met_by_an_upsert = AttributeNumberIsValid(refused_by_attno);
	TupleTableSlot *row;
	bool		is_left;

	do
	{
		bool		is_shown = true;
		Datum		refused_by = 0;

		if (rows->instrument)
			InstrStartNode(rows->instrument);
		row = rows->ExecProcNodeReal(rows);
		if (rows->instrument)
			InstrStopNode(rows->instrument, TupIsNull(row) ? 0.0 : 1.0);
		if (TupIsNull(row))
			return row;
		(void) slot_getattr(row, LAYER_DEAD_ATTNO, &is_left);
		if (is_met_by_an_upsert)
			refused_by = slot_getattr(row, refused_by_attno, &is_shown);
		if (!is_shown || (!is_left && (is_met_by_an_upsert || !dlist_is_empty(&rows_put))))
		{
			ResultRelInfo *claim = claim_fed_by(rows);
			MemoryContext caller_context;

			ResetPerTupleExprContext(rows->state);
			caller_context = MemoryContextSwitchTo(GetPerTupleMemoryContext(rows->state));
			if (is_shown)
				make_way_for(row, claim, rows->state);
			else
				is_left = is_put_in_the_way(indexes_that_meet(row, rows, RelationGetPrimaryKeyIndex(claim->ri_RelationDesc, false)),
											store_in_the_slot_of_the_layer(claim, row), DatumGetInt32(refused_by), claim, rows->state);
			MemoryContextSwitchTo(caller_context);
		}
	} while (is_left);
	return is_met_by_an_upsert ? store_in_the_slot_of_the_layer(claim_fed_by(rows), row) : row;
}

void
rowbranch_put_in_the_way(TupleTableSlot *layer_row, Oid met_by, ModifyTableState *writer)
{
	Oid			key_index = RelationGetPrimaryKeyIndex(writer->resultRelInfo->ri_RelationDesc, false);
	bool		is_updated = ((ModifyTable *) writer->ps.plan)->onConflictAction == ONCONFLICT_UPDATE;

	layer_row->tts_tableOid = RelationGetRelid(writer->resultRelInfo->ri_RelationDesc);
	(void) is_put_in_the_way(list_append_unique_oid(list_make1_oid(met_by), key_index), layer_row, is_updated ? ASK_THE_POLICIES : NO_CHECK_IS_ASKED, writer->resultRelInfo, writer->ps.state);
}

static bool
is_put_in_the_way(List *met_by, TupleTableSlot *layer_row, int refused_by, ResultRelInfo *claim, EState *estate)
{
	Relation	layer = claim->ri_RelationDesc;
	Oid			key_index = RelationGetPrimaryKeyIndex(layer, false);
	ResultRelInfo entered = in_the_indexes_it_is_met_by(claim, met_by, estate);
	ItemPointerData held_at;
	HiddenRow  *hidden;

	while (is_free_in(met_by, &entered, layer_row, estate, &held_at))
	{
		if (!is_put_and_entered_in(met_by, layer_row, claim, estate))
			continue;
		note_the_hidden_row(&layer_row->tts_tid, met_by, refused_by, claim, estate);
		return true;
	}
	if (is_free_in(list_make1_oid(key_index), claim, layer_row, estate, &held_at))
		return false;
	hidden = row_put_at(layer, &held_at);
	if (hidden == NULL)
		return is_held_by_a_row_written_since(&held_at, refused_by, claim, estate);
	hidden->refused_by = Max(hidden->refused_by, refused_by);
	return is_entered_in_more(hidden, met_by, layer_row, claim, estate);
}

static List *
indexes_that_meet(TupleTableSlot *row, PlanState *rows, Oid key_index)
{
	List	   *targets = indexes_listed_in(row, rows, TARGETS_NAME, key_index);
	List	   *met_by = indexes_listed_in(row, rows, MET_BY_NAME, key_index);
	List	   *targets_met = list_difference_oid(met_by, list_difference_oid(met_by, targets));

	return list_append_unique_oid(targets_met, key_index);
}

static List *
indexes_listed_in(TupleTableSlot *row, PlanState *rows, const char *column_name, Oid key_index)
{
	AttrNumber	named = ExecFindJunkAttributeInTlist(rows->plan->targetlist, column_name);
	List	   *indexes = NIL;
	Datum	   *listed;
	bool	   *is_the_key;
	bool		is_null;
	int			count;

	if (!AttributeNumberIsValid(named))
		return list_make1_oid(key_index);
	deconstruct_array_builtin(DatumGetArrayTypeP(slot_getattr(row, named, &is_null)), OIDOID, &listed, &is_the_key, &count);
	for (int nth = 0; nth < count; nth++)
		indexes = list_append_unique_oid(indexes, is_the_key[nth] || !OidIsValid(DatumGetObjectId(listed[nth])) ? key_index : DatumGetObjectId(listed[nth]));
	return indexes;
}

static bool
is_put_and_entered_in(List *indexes, TupleTableSlot *layer_row, ResultRelInfo *claim, EState *estate)
{
	Relation	layer = claim->ri_RelationDesc;
	uint32		token = SpeculativeInsertionLockAcquire(GetCurrentTransactionId());
	bool		is_beaten;

	table_tuple_insert_speculative(layer, layer_row, COMMAND_NO_READ_SEES, 0, NULL, token);
	is_beaten = is_beaten_in(indexes, layer_row, claim, estate);
	table_tuple_complete_speculative(layer, layer_row, token, !is_beaten);
	SpeculativeInsertionLockRelease(GetCurrentTransactionId());
	return !is_beaten;
}

static bool
is_beaten_in(List *indexes, TupleTableSlot *layer_row, ResultRelInfo *claim, EState *estate)
{
	ResultRelInfo entered = in_the_indexes_it_is_met_by(claim, indexes, estate);
	bool		is_beaten = false;

	(void) ExecInsertIndexTuples(&entered, layer_row, estate, false, true, &is_beaten, indexes, false);
	return is_beaten;
}

static ResultRelInfo
in_the_indexes_it_is_met_by(ResultRelInfo *claim, List *indexes, EState *estate)
{
	ResultRelInfo entered = *claim;

	entered.ri_IndexRelationDescs = palloc0_array(Relation, claim->ri_NumIndices);
	entered.ri_IndexRelationInfo = palloc0_array(IndexInfo *, claim->ri_NumIndices);
	for (int nth = 0; nth < claim->ri_NumIndices; nth++)
	{
		IndexInfo  *shape = claim->ri_IndexRelationInfo[nth];

		if (!list_member_oid(indexes, RelationGetRelid(claim->ri_IndexRelationDescs[nth])))
			continue;
		if (shape->ii_Expressions != NIL && shape->ii_ExpressionsState == NIL)
			shape->ii_ExpressionsState = ExecPrepareExprList(shape->ii_Expressions, estate);
		entered.ri_IndexRelationDescs[nth] = claim->ri_IndexRelationDescs[nth];
		entered.ri_IndexRelationInfo[nth] = palloc_object(IndexInfo);
		*entered.ri_IndexRelationInfo[nth] = *shape;
		entered.ri_IndexRelationInfo[nth]->ii_Predicate = NIL;
		entered.ri_IndexRelationInfo[nth]->ii_PredicateState = NULL;
	}
	return entered;
}

static bool
is_entered_in_more(HiddenRow *hidden, List *met_by, TupleTableSlot *layer_row, ResultRelInfo *claim, EState *estate)
{
	List	   *more = list_difference_oid(met_by, hidden->entered);
	MemoryContext caller_context;

	if (hidden->entered == NIL || more == NIL)
		return true;
	caller_context = MemoryContextSwitchTo(hidden->estate->es_query_cxt);
	hidden->entered = list_concat_copy(hidden->entered, more);
	MemoryContextSwitchTo(caller_context);
	ItemPointerSet(&layer_row->tts_tid, hidden->place.block, hidden->place.offset);
	return !is_beaten_in(more, layer_row, claim, estate);
}

static bool
is_held_by_a_row_written_since(ItemPointer place, int refused_by, ResultRelInfo *claim, EState *estate)
{
	RowHeld		held = row_held_at(claim->ri_RelationDesc, place);

	if (held.is_of_this_transaction && (refused_by != NO_CHECK_IS_ASKED || held.is_live))
		note_the_hidden_row(place, NIL, refused_by, claim, estate);
	return held.is_of_this_transaction;
}

static void
note_the_hidden_row(ItemPointer place, List *entered, int refused_by, ResultRelInfo *claim, EState *estate)
{
	PlaceInALayer noted_at = place_of(claim->ri_RelationDesc, place);
	HiddenRow  *hidden;
	MemoryContext caller_context;

	if (rows_put_by_place == NULL)
	{
		HASHCTL		shape = {.keysize = sizeof(PlaceInALayer),.entrysize = sizeof(HiddenRow),.hcxt = TopMemoryContext};

		rows_put_by_place = hash_create("pg_rowbranch hidden rows", 64, &shape, HASH_ELEM | HASH_BLOBS | HASH_CONTEXT);
	}
	hidden = hash_search(rows_put_by_place, &noted_at, HASH_ENTER, NULL);
	hidden->estate = estate;
	hidden->claim = claim;
	hidden->refused_by = refused_by;
	hidden->at_the_end.func = forget_the_hidden_row;
	hidden->at_the_end.arg = hidden;
	dlist_push_tail(&rows_put, &hidden->node);
	caller_context = MemoryContextSwitchTo(estate->es_query_cxt);
	hidden->entered = list_copy(entered);
	MemoryContextRegisterResetCallback(estate->es_query_cxt, &hidden->at_the_end);
	MemoryContextSwitchTo(caller_context);
}

static void
forget_the_hidden_row(void *hidden_row)
{
	HiddenRow  *hidden = hidden_row;
	PlaceInALayer noted_at = hidden->place;

	dlist_delete(&hidden->node);
	(void) hash_search(rows_put_by_place, &noted_at, HASH_REMOVE, NULL);
}

static void
make_way_for(TupleTableSlot *row, ResultRelInfo *claim, EState *estate)
{
	Relation	layer = claim->ri_RelationDesc;
	ItemPointerData held_at;
	HiddenRow  *hidden;

	if (is_free_in(list_make1_oid(RelationGetPrimaryKeyIndex(layer, false)), claim, store_in_the_slot_of_the_layer(claim, row), estate, &held_at))
		return;
	CommandCounterIncrement();
	hidden = row_put_at(layer, &held_at);
	if (hidden != NULL && hidden->entered != NIL)
		take_out(layer, &held_at, COMMAND_AFTER_THAT, hidden->estate);
	else if (is_a_copy_made_since(layer, &held_at, estate->es_output_cid))
		take_out(layer, &held_at, GetCurrentCommandId(true), estate);
	CommandCounterIncrement();
}

void
rowbranch_take_out_the_hidden_rows(EState *estate)
{
	dlist_iter	each;

	if (dlist_is_empty(&rows_put))
		return;
	CommandCounterIncrement();
	dlist_foreach(each, &rows_put)
	{
		HiddenRow  *hidden = dlist_container(HiddenRow, node, each.cur);

		if (hidden->estate == estate && hidden->entered != NIL)
		{
			ItemPointerData place;

			ItemPointerSet(&place, hidden->place.block, hidden->place.offset);
			take_out(hidden->claim->ri_RelationDesc, &place, COMMAND_AFTER_THAT, estate);
		}
	}
}

bool
rowbranch_is_of_a_hidden_row(Relation layer, ItemPointer place)
{
	return row_put_at(layer, place) != NULL;
}

static void
take_out(Relation layer, ItemPointer place, CommandId command, EState *estate)
{
	TM_FailureData unused;
	TM_Result	taken_out = table_tuple_delete(layer, place, command, estate->es_snapshot, InvalidSnapshot, true, &unused, false);

	if (taken_out != TM_Ok && taken_out != TM_SelfModified)
		elog(ERROR, "a row put in \"%s\" is not there to be taken out", RelationGetRelationName(layer));
}

static ResultRelInfo *
claim_fed_by(PlanState *rows)
{
	ListCell   *cell;

	foreach(cell, rows->state->es_subplanstates)
	{
		ModifyTableState *writer = (ModifyTableState *) lfirst(cell);

		if (writer == NULL || !IsA(writer, ModifyTableState) || outerPlanState(writer) != rows)
			continue;
		if (writer->resultRelInfo->ri_IndexRelationDescs == NULL)
			ExecOpenIndices(writer->resultRelInfo, true);
		return writer->resultRelInfo;
	}
	elog(ERROR, "the rows of a claim belong to no claim");
}

static HiddenRow *
row_put_at(Relation layer, ItemPointer place)
{
	PlaceInALayer noted_at;

	if (dlist_is_empty(&rows_put))
		return NULL;
	noted_at = place_of(layer, place);
	return hash_search(rows_put_by_place, &noted_at, HASH_FIND, NULL);
}

static PlaceInALayer
place_of(Relation layer, ItemPointer place)
{
	return (PlaceInALayer) {RelationGetRelid(layer), ItemPointerGetBlockNumberNoCheck(place), ItemPointerGetOffsetNumberNoCheck(place)};
}

static bool
is_free_in(List *indexes, ResultRelInfo *written, TupleTableSlot *layer_row, EState *estate, ItemPointer held_at)
{
	ItemPointerData itself;

	ItemPointerSetInvalid(&itself);
	return ExecCheckIndexConstraints(written, layer_row, estate, held_at, &itself, indexes);
}

static TupleTableSlot *
store_in_the_slot_of_the_layer(ResultRelInfo *claim, TupleTableSlot *row)
{
	TupleTableSlot *layer_row = claim->ri_newTupleSlot;
	int			columns = layer_row->tts_tupleDescriptor->natts;

	slot_getallattrs(row);
	ExecClearTuple(layer_row);
	memcpy(layer_row->tts_values, row->tts_values, columns * sizeof(Datum));
	memcpy(layer_row->tts_isnull, row->tts_isnull, columns * sizeof(bool));
	ExecStoreVirtualTuple(layer_row);
	layer_row->tts_tableOid = RelationGetRelid(claim->ri_RelationDesc);
	return layer_row;
}

Expr *
rowbranch_ask_whether_the_key_is_in_the_way(Oid layer_oid, Index row_index, bool key_is_the_target)
{
	Expr	   *row = (Expr *) makeVar(row_index, InvalidAttrNumber, get_rel_type_id(layer_oid), -1, InvalidOid, 0);

	return call_of_a_branch_write("key_is_in_the_way", list_make3(relation_named(layer_oid), row, makeBoolConst(key_is_the_target, false)));
}

Datum
rowbranch_key_is_in_the_way(PG_FUNCTION_ARGS)
{
	ResultRelInfo *written = writer_that_asks(fcinfo, PG_GETARG_OID(0))->resultRelInfo;
	Relation	layer = written->ri_RelationDesc;
	EState	   *estate = rowbranch_statement.estate;
	ExprContext *row_read = GetPerTupleExprContext(estate);
	TupleTableSlot *row_read_before = row_read->ecxt_scantuple;
	List	   *key = list_make1_oid(RelationGetPrimaryKeyIndex(layer, false));
	List	   *others = list_difference_oid(written->ri_onConflictArbiterIndexes, key);
	HeapTupleData given_row;
	TupleTableSlot *given = slot_of_the_given(PG_GETARG_HEAPTUPLEHEADER(1), layer, &given_row);
	ItemPointerData held_at;
	bool		is_held;
	bool		is_in_the_way;

	given->tts_tableOid = RelationGetRelid(layer);
	if (estate->es_output_cid != rowbranch_statement.command)
		estate->es_output_cid = GetCurrentCommandId(true);
	is_held = !is_free_in(key, written, given, estate, &held_at);
	is_in_the_way = is_held && !PG_GETARG_BOOL(2) && row_held_at(layer, &held_at).is_live &&
		(others == NIL || is_free_in(others, written, given, estate, &held_at));
	if (!is_in_the_way && !dlist_is_empty(&rows_put) && !is_free_in(written->ri_onConflictArbiterIndexes, written, given, estate, &held_at) && row_put_at(layer, &held_at) != NULL)
	{
		is_held = true;
		estate->es_output_cid = COMMAND_AFTER_THAT;
	}
	ExecDropSingleTupleTableSlot(given);
	row_read->ecxt_scantuple = row_read_before;
	if (!is_held)
		PG_RETURN_NULL();
	PG_RETURN_BOOL(is_in_the_way);
}

static RowHeld
row_held_at(Relation layer, ItemPointer place)
{
	TupleTableSlot *slot = table_slot_create(layer, NULL);
	RowHeld		held = {.written_by = FirstCommandId};

	if (table_tuple_fetch_row_version(layer, place, SnapshotAny, slot))
	{
		HeapTuple	row = ExecFetchSlotHeapTuple(slot, false, NULL);

		held.is_live = !rowbranch_is_dead(slot);
		held.is_of_this_transaction = TransactionIdIsCurrentTransactionId(HeapTupleHeaderGetXmin(row->t_data));
		if (held.is_of_this_transaction)
			held.written_by = HeapTupleHeaderGetCmin(row->t_data);
		held.is_a_copy = held.is_of_this_transaction && held.written_by < COMMAND_NO_READ_SEES && rowbranch_is_a_copy(row);
	}
	ExecDropSingleTupleTableSlot(slot);
	return held;
}

static bool
is_a_copy_made_since(Relation layer, ItemPointer place, CommandId command)
{
	RowHeld		held = row_held_at(layer, place);

	return held.is_a_copy && held.written_by >= command;
}

Expr *
rowbranch_ask_whether_the_policies_let_it_pass(Oid layer_oid, Index row_index, int nth_check)
{
	Expr	   *place = (Expr *) makeVar(row_index, SelfItemPointerAttributeNumber, TIDOID, -1, InvalidOid, 0);

	return call_of_a_branch_write("passes_the_policies", list_make3(relation_named(layer_oid), place, makeConst(INT4OID, -1, InvalidOid, sizeof(int32), Int32GetDatum(nth_check), false, true)));
}

Datum
rowbranch_passes_the_policies(PG_FUNCTION_ARGS)
{
	ModifyTableState *writer = writer_that_asks(fcinfo, PG_GETARG_OID(0));
	HiddenRow  *hidden = row_put_at(writer->resultRelInfo->ri_RelationDesc, PG_GETARG_ITEMPOINTER(1));

	if (hidden == NULL || hidden->refused_by == ASK_THE_POLICIES)
		PG_RETURN_NULL();
	PG_RETURN_BOOL(PG_GETARG_INT32(2) < hidden->refused_by);
}

static Expr *
call_of_a_branch_write(const char *function_name, List *arguments)
{
	Oid			argument_types[] = {REGCLASSOID, exprType(lsecond(arguments)), exprType(lthird(arguments))};
	FuncExpr   *call;

	if (IsA(lsecond(arguments), Var) && lsecond_node(Var, arguments)->varattno == InvalidAttrNumber)
		argument_types[1] = RECORDOID;
	call = makeFuncExpr(rowbranch_function_named(function_name, argument_types, lengthof(argument_types)), BOOLOID, arguments, InvalidOid, InvalidOid, COERCE_EXPLICIT_CALL);
	call->location = CALL_OF_A_BRANCH_WRITE;
	return (Expr *) call;
}

static Expr *
relation_named(Oid relation_oid)
{
	return (Expr *) makeConst(REGCLASSOID, -1, InvalidOid, sizeof(Oid), ObjectIdGetDatum(relation_oid), false, true);
}

static ModifyTableState *
writer_that_asks(FunctionCallInfo call, Oid layer_oid)
{
	FuncExpr   *asked = (FuncExpr *) call->flinfo->fn_expr;

	if (asked == NULL || !IsA(asked, FuncExpr) || asked->location != CALL_OF_A_BRANCH_WRITE ||
		rowbranch_statement.writer == NULL || RelationGetRelid(rowbranch_statement.writer->resultRelInfo->ri_RelationDesc) != layer_oid)
		ereport(ERROR,
				(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
				 errmsg("function %s is called only by a write on a branch", format_procedure(call->flinfo->fn_oid))));
	return rowbranch_statement.writer;
}

static TupleTableSlot *
slot_of_the_given(HeapTupleHeader given, Relation layer, HeapTuple row)
{
	row->t_len = HeapTupleHeaderGetDatumLength(given);
	row->t_tableOid = InvalidOid;
	row->t_data = given;
	ItemPointerSetInvalid(&row->t_self);
	return ExecStoreHeapTuple(row, MakeSingleTupleTableSlot(RelationGetDescr(layer), &TTSOpsHeapTuple), false);
}
