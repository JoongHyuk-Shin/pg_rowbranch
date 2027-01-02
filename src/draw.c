#include "postgres.h"

#include "access/heapam.h"
#include "access/multixact.h"
#include "access/stratnum.h"
#include "access/table.h"
#include "access/tableam.h"
#include "access/xact.h"
#include "catalog/pg_operator.h"
#include "catalog/pg_type.h"
#include "executor/executor.h"
#include "miscadmin.h"
#include "parser/parse_coerce.h"
#include "rewrite/rewriteHandler.h"
#include "utils/lsyscache.h"
#include "utils/rel.h"
#include "utils/snapmgr.h"
#include "utils/tuplesort.h"

#include "rowbranch.h"

typedef struct Drawing
{
	Relation	table;
	Relation	key;
	int			keys;
	FmgrInfo   *equalities;
	const RowbranchBesides *beside;
	RowbranchKeyFinder *finder;
	Snapshot	now;
	TupleDesc	drawn;
	TupleTableSlot *next_drawn;
	AttrNumber	beside_attnum;
	AttrNumber	place_attnum;
	AttrNumber	first_value_attnum;
	AttrNumber	columns_before;
	int			new_columns;
	RowbranchDrawing *noted;
} Drawing;

static Tuplesortstate *draw_for_the_other_keys(Drawing *drawing);
static Tuplesortstate *rows_of_the_other_keys(Drawing *drawing);
static void take_key_and_place(Drawing *drawing, TupleTableSlot *row, int nth, TupleTableSlot *drawn);
static bool is_same_key(Drawing *drawing, TupleTableSlot *one, TupleTableSlot *other);
static void give_to(Drawing *drawing, int nth, Tuplesortstate *drawn_by_place);
static bool is_drawn_for(Drawing *drawing, int nth, ItemPointer place);

void
rowbranch_give_what_was_drawn(RowbranchDrawing *noted, const RowbranchBesides *beside)
{
	AttrNumber	columns_before = noted->columns_before;
	Drawing		drawing = {.table = table_open(noted->table_oid, NoLock),.beside = beside,.columns_before = columns_before,.noted = noted};
	TupleDesc	columns = RelationGetDescr(drawing.table);
	Tuplesortstate *drawn_by_place;

	drawing.now = RegisterSnapshot(GetLatestSnapshot());
	drawing.finder = rowbranch_finder_of_keys(drawing.table, drawing.now);
	drawing.key = index_open(RelationGetPrimaryKeyIndex(drawing.table, false), AccessShareLock);
	drawing.keys = IndexRelationGetNumberOfKeyAttributes(drawing.key);
	drawing.equalities = palloc(sizeof(FmgrInfo) * drawing.keys);
	drawing.new_columns = columns->natts - columns_before;
	drawing.beside_attnum = drawing.keys + 1;
	drawing.place_attnum = drawing.keys + 2;
	drawing.first_value_attnum = drawing.keys + 3;
	drawing.drawn = CreateTemplateTupleDesc(drawing.keys + 2 + drawing.new_columns);
	for (int position = 0; position < drawing.keys; position++)
	{
		Oid			input = drawing.key->rd_opcintype[position];

		fmgr_info(get_opcode(get_opfamily_member(drawing.key->rd_opfamily[position], input, input, BTEqualStrategyNumber)), &drawing.equalities[position]);
		TupleDescCopyEntry(drawing.drawn, position + 1, columns, drawing.key->rd_index->indkey.values[position]);
	}
	TupleDescInitEntry(drawing.drawn, drawing.beside_attnum, "beside", INT4OID, -1, 0);
	TupleDescInitEntry(drawing.drawn, drawing.place_attnum, "place", TIDOID, -1, 0);
	for (int nth = 0; nth < drawing.new_columns; nth++)
		TupleDescCopyEntry(drawing.drawn, drawing.first_value_attnum + nth, columns, columns_before + 1 + nth);
	TupleDescFinalize(drawing.drawn);
	drawn_by_place = draw_for_the_other_keys(&drawing);
	drawing.next_drawn = MakeSingleTupleTableSlot(drawing.drawn, &TTSOpsMinimalTuple);
	(void) tuplesort_gettupleslot(drawn_by_place, true, true, drawing.next_drawn, NULL);
	rowbranch_standing_in = NULL;
	for (int nth = 0; nth < RELATIONS_BESIDE; nth++)
		give_to(&drawing, nth, drawn_by_place);
	ExecDropSingleTupleTableSlot(drawing.next_drawn);
	tuplesort_end(drawn_by_place);
	rowbranch_end_finding(drawing.finder);
	UnregisterSnapshot(drawing.now);
	index_close(drawing.key, NoLock);
	table_close(drawing.table, NoLock);
	CommandCounterIncrement();
}

static Tuplesortstate *
draw_for_the_other_keys(Drawing *drawing)
{
	AttrNumber	place[2] = {drawing->beside_attnum, drawing->place_attnum};
	Oid			less[2] = {Int4LessOperator, TIDLessOperator};
	Oid			collations[2] = {InvalidOid, InvalidOid};
	bool		nulls_first[2] = {false, false};
	Tuplesortstate *by_place = tuplesort_begin_heap(drawing->drawn, 2, place, less, collations, nulls_first, work_mem, NULL, TUPLESORT_NONE);
	Tuplesortstate *by_key = rows_of_the_other_keys(drawing);
	TupleTableSlot *row = MakeSingleTupleTableSlot(drawing->drawn, &TTSOpsMinimalTuple);
	TupleTableSlot *with_values = MakeSingleTupleTableSlot(drawing->drawn, &TTSOpsVirtual);
	TupleTableSlot *row_before = MakeSingleTupleTableSlot(drawing->drawn, &TTSOpsMinimalTuple);
	EState	   *estate = CreateExecutorState();
	ExprContext *context = GetPerTupleExprContext(estate);
	ExprState **defaults = palloc0(sizeof(ExprState *) * drawing->new_columns);
	Datum	   *values = palloc0(sizeof(Datum) * drawing->new_columns);
	bool	   *nulls = palloc(sizeof(bool) * drawing->new_columns);

	for (int nth = 0; nth < drawing->new_columns; nth++)
	{
		AttrNumber	attnum = drawing->columns_before + 1 + nth;
		Form_pg_attribute column = TupleDescAttr(RelationGetDescr(drawing->table), attnum - 1);
		Node	   *given = column->attgenerated == '\0' ? build_column_default(drawing->table, attnum) : NULL;

		if (given == NULL)
			given = coerce_null_to_domain(column->atttypid, column->atttypmod, column->attcollation, column->attlen, column->attbyval);
		defaults[nth] = ExecPrepareExpr((Expr *) given, estate);
	}
	while (tuplesort_gettupleslot(by_key, true, true, row, NULL))
	{
		CHECK_FOR_INTERRUPTS();
		if (TupIsNull(row_before) || !is_same_key(drawing, row, row_before))
		{
			bool		is_null;

			drawing->noted->drawn_in = DatumGetInt32(slot_getattr(row, drawing->beside_attnum, &is_null));
			drawing->noted->drawn_at = *(ItemPointer) DatumGetPointer(slot_getattr(row, drawing->place_attnum, &is_null));
			ResetExprContext(context);
			for (int nth = 0; nth < drawing->new_columns; nth++)
				values[nth] = ExecEvalExprSwitchContext(defaults[nth], context, &nulls[nth]);
		}
		slot_getallattrs(row);
		ExecClearTuple(with_values);
		memcpy(with_values->tts_values, row->tts_values, sizeof(Datum) * drawing->drawn->natts);
		memcpy(with_values->tts_isnull, row->tts_isnull, sizeof(bool) * drawing->drawn->natts);
		memcpy(&with_values->tts_values[drawing->first_value_attnum - 1], values, sizeof(Datum) * drawing->new_columns);
		memcpy(&with_values->tts_isnull[drawing->first_value_attnum - 1], nulls, sizeof(bool) * drawing->new_columns);
		ExecStoreVirtualTuple(with_values);
		tuplesort_puttupleslot(by_place, with_values);
		ExecCopySlot(row_before, row);
	}
	ItemPointerSetInvalid(&drawing->noted->drawn_at);
	tuplesort_end(by_key);
	tuplesort_performsort(by_place);
	ExecDropSingleTupleTableSlot(row);
	ExecDropSingleTupleTableSlot(row_before);
	ExecDropSingleTupleTableSlot(with_values);
	FreeExecutorState(estate);
	return by_place;
}

static Tuplesortstate *
rows_of_the_other_keys(Drawing *drawing)
{
	AttrNumber	positions[INDEX_MAX_KEYS];
	Oid			less[INDEX_MAX_KEYS];
	bool		nulls_first[INDEX_MAX_KEYS] = {0};
	TupleTableSlot *drawn = MakeSingleTupleTableSlot(drawing->drawn, &TTSOpsVirtual);
	Tuplesortstate *by_key;

	for (int position = 0; position < drawing->keys; position++)
	{
		Oid			input = drawing->key->rd_opcintype[position];

		positions[position] = position + 1;
		less[position] = get_opfamily_member(drawing->key->rd_opfamily[position], input, input, BTLessStrategyNumber);
	}
	by_key = tuplesort_begin_heap(drawing->drawn, drawing->keys, positions, less, drawing->key->rd_indcollation, nulls_first, work_mem, NULL, TUPLESORT_NONE);
	for (int nth = 0; nth < RELATIONS_BESIDE; nth++)
	{
		Relation	relation = table_open(drawing->beside->oids[nth], NoLock);
		TableScanDesc scan = table_beginscan(relation, drawing->now, 0, NULL);
		TupleTableSlot *row = table_slot_create(relation, NULL);

		while (table_scan_getnextslot(scan, ForwardScanDirection, row))
		{
			CHECK_FOR_INTERRUPTS();
			if (rowbranch_row_of_the_key(drawing->finder, row, drawing->beside->fixed_columns[nth]) != NULL)
				continue;
			take_key_and_place(drawing, row, nth, drawn);
			tuplesort_puttupleslot(by_key, drawn);
		}
		ExecDropSingleTupleTableSlot(row);
		table_endscan(scan);
		table_close(relation, NoLock);
	}
	ExecDropSingleTupleTableSlot(drawn);
	tuplesort_performsort(by_key);
	return by_key;
}

static void
take_key_and_place(Drawing *drawing, TupleTableSlot *row, int nth, TupleTableSlot *drawn)
{
	ExecStoreAllNullTuple(drawn);
	for (int position = 0; position < drawing->keys; position++)
		drawn->tts_values[position] = slot_getattr(row, drawing->key->rd_index->indkey.values[position] + drawing->beside->fixed_columns[nth],
													 &drawn->tts_isnull[position]);
	drawn->tts_values[drawing->beside_attnum - 1] = Int32GetDatum(nth);
	drawn->tts_isnull[drawing->beside_attnum - 1] = false;
	drawn->tts_values[drawing->place_attnum - 1] = PointerGetDatum(&row->tts_tid);
	drawn->tts_isnull[drawing->place_attnum - 1] = false;
}

static bool
is_same_key(Drawing *drawing, TupleTableSlot *one, TupleTableSlot *other)
{
	for (int position = 0; position < drawing->keys; position++)
	{
		bool		is_null;

		if (!DatumGetBool(FunctionCall2Coll(&drawing->equalities[position], drawing->key->rd_indcollation[position],
											slot_getattr(one, position + 1, &is_null), slot_getattr(other, position + 1, &is_null))))
			return false;
	}
	return true;
}

static void
give_to(Drawing *drawing, int nth, Tuplesortstate *drawn_by_place)
{
	Oid			beside_oid = drawing->beside->oids[nth];
	Relation	relation = table_open(beside_oid, NoLock);
	char		persistence = relation->rd_rel->relpersistence;
	Oid			written_oid = make_new_heap(beside_oid, relation->rd_rel->reltablespace, relation->rd_rel->relam, persistence, AccessExclusiveLock);
	Relation	written = table_open(written_oid, NoLock);
	BulkInsertState bulk = GetBulkInsertState();
	TableScanDesc scan = table_beginscan_strat(relation, drawing->now, 0, NULL, true, false);
	TupleTableSlot *row = table_slot_create(relation, NULL);
	TupleTableSlot *with_values = MakeSingleTupleTableSlot(RelationGetDescr(written), table_slot_callbacks(written));
	int			first_value = drawing->beside->fixed_columns[nth] + drawing->columns_before;

	while (table_scan_getnextslot(scan, ForwardScanDirection, row))
	{
		TupleTableSlot *source;
		int			from;

		CHECK_FOR_INTERRUPTS();
		if (is_drawn_for(drawing, nth, &row->tts_tid))
		{
			source = drawing->next_drawn;
			from = drawing->first_value_attnum - 1;
		}
		else
		{
			source = rowbranch_row_of_the_key(drawing->finder, row, drawing->beside->fixed_columns[nth]);
			from = drawing->columns_before;
		}
		slot_getallattrs(row);
		slot_getallattrs(source);
		ExecClearTuple(with_values);
		memcpy(with_values->tts_values, row->tts_values, sizeof(Datum) * first_value);
		memcpy(with_values->tts_isnull, row->tts_isnull, sizeof(bool) * first_value);
		memcpy(&with_values->tts_values[first_value], &source->tts_values[from], sizeof(Datum) * drawing->new_columns);
		memcpy(&with_values->tts_isnull[first_value], &source->tts_isnull[from], sizeof(bool) * drawing->new_columns);
		ExecStoreVirtualTuple(with_values);
		table_tuple_insert(written, with_values, GetCurrentCommandId(true), 0, bulk);
		if (source == drawing->next_drawn)
			(void) tuplesort_gettupleslot(drawn_by_place, true, true, drawing->next_drawn, NULL);
	}
	ExecDropSingleTupleTableSlot(with_values);
	ExecDropSingleTupleTableSlot(row);
	table_endscan(scan);
	FreeBulkInsertState(bulk);
	table_finish_bulk_insert(written, 0);
	table_close(written, NoLock);
	table_close(relation, NoLock);
	finish_heap_swap(beside_oid, written_oid, false, false, true, true, RecentXmin, ReadNextMultiXactId(), persistence);
}

static bool
is_drawn_for(Drawing *drawing, int nth, ItemPointer place)
{
	bool		is_null;

	return !TupIsNull(drawing->next_drawn) && DatumGetInt32(slot_getattr(drawing->next_drawn, drawing->beside_attnum, &is_null)) == nth &&
		ItemPointerEquals((ItemPointer) DatumGetPointer(slot_getattr(drawing->next_drawn, drawing->place_attnum, &is_null)), place);
}
