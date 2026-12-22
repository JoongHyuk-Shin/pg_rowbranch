#include "postgres.h"

#include "access/htup_details.h"
#include "access/tupdesc.h"
#include "catalog/pg_type.h"
#include "fmgr.h"
#include "storage/itemptr.h"
#include "utils/array.h"
#include "utils/builtins.h"
#include "utils/datum.h"
#include "utils/typcache.h"

PG_FUNCTION_INFO_V1(rowbranch_note_changed_columns);
PG_FUNCTION_INFO_V1(rowbranch_changed_columns_noted);

typedef struct ChangedColumns
{
	Oid			row_type;
	int32		row_typmod;
	TupleDesc	columns;
	bool	   *is_changed;
	Datum	   *values_now;
	bool	   *nulls_now;
	Datum	   *values_before;
	bool	   *nulls_before;
} ChangedColumns;

static ChangedColumns *columns_of_the_row_type(HeapTupleHeader row, MemoryContext lasting);
static void take_apart(ChangedColumns *seen, HeapTupleHeader row, Datum *values, bool *nulls);

Datum
rowbranch_note_changed_columns(PG_FUNCTION_ARGS)
{
	MemoryContext lasting;
	ChangedColumns *seen;
	HeapTupleHeader row_now;
	HeapTupleHeader row_before;

	if (!AggCheckCallContext(fcinfo, &lasting))
		elog(ERROR, "rowbranch.note_changed_columns() called outside an aggregate");
	seen = PG_ARGISNULL(0) ? NULL : (ChangedColumns *) PG_GETARG_POINTER(0);
	if (PG_ARGISNULL(1) || PG_ARGISNULL(2))
	{
		if (seen == NULL)
			PG_RETURN_NULL();
		PG_RETURN_POINTER(seen);
	}
	row_now = PG_GETARG_HEAPTUPLEHEADER(1);
	row_before = PG_GETARG_HEAPTUPLEHEADER(2);
	if (seen == NULL)
		seen = columns_of_the_row_type(row_now, lasting);
	take_apart(seen, row_now, seen->values_now, seen->nulls_now);
	take_apart(seen, row_before, seen->values_before, seen->nulls_before);
	for (int column = 0; column < seen->columns->natts; column++)
	{
		Form_pg_attribute attribute = TupleDescAttr(seen->columns, column);

		if (seen->is_changed[column] || attribute->attisdropped)
			continue;
		if (seen->nulls_now[column] || seen->nulls_before[column])
			seen->is_changed[column] = seen->nulls_now[column] != seen->nulls_before[column];
		else
			seen->is_changed[column] = !datum_image_eq(seen->values_now[column], seen->values_before[column],
													   attribute->attbyval, attribute->attlen);
	}
	PG_RETURN_POINTER(seen);
}

Datum
rowbranch_changed_columns_noted(PG_FUNCTION_ARGS)
{
	ChangedColumns *seen;
	ArrayBuildState *names;

	if (PG_ARGISNULL(0))
		PG_RETURN_NULL();
	seen = (ChangedColumns *) PG_GETARG_POINTER(0);
	names = initArrayResult(TEXTOID, CurrentMemoryContext, false);
	for (int column = 0; column < seen->columns->natts; column++)
	{
		if (seen->is_changed[column])
			accumArrayResult(names, CStringGetTextDatum(NameStr(TupleDescAttr(seen->columns, column)->attname)),
							 false, TEXTOID, CurrentMemoryContext);
	}
	PG_RETURN_DATUM(makeArrayResult(names, CurrentMemoryContext));
}

static ChangedColumns *
columns_of_the_row_type(HeapTupleHeader row, MemoryContext lasting)
{
	MemoryContext calling = MemoryContextSwitchTo(lasting);
	ChangedColumns *seen = palloc0(sizeof(ChangedColumns));
	TupleDesc	held;

	seen->row_type = HeapTupleHeaderGetTypeId(row);
	seen->row_typmod = HeapTupleHeaderGetTypMod(row);
	held = lookup_rowtype_tupdesc(seen->row_type, seen->row_typmod);
	seen->columns = CreateTupleDescCopy(held);
	ReleaseTupleDesc(held);
	seen->is_changed = palloc0(seen->columns->natts * sizeof(bool));
	seen->values_now = palloc(seen->columns->natts * sizeof(Datum));
	seen->nulls_now = palloc(seen->columns->natts * sizeof(bool));
	seen->values_before = palloc(seen->columns->natts * sizeof(Datum));
	seen->nulls_before = palloc(seen->columns->natts * sizeof(bool));
	MemoryContextSwitchTo(calling);
	return seen;
}

static void
take_apart(ChangedColumns *seen, HeapTupleHeader row, Datum *values, bool *nulls)
{
	HeapTupleData tuple;

	if (HeapTupleHeaderGetTypeId(row) != seen->row_type || HeapTupleHeaderGetTypMod(row) != seen->row_typmod)
		ereport(ERROR,
				(errcode(ERRCODE_DATATYPE_MISMATCH),
				 errmsg("rowbranch.changed_columns() was given rows of more than one row type")));
	tuple.t_len = HeapTupleHeaderGetDatumLength(row);
	ItemPointerSetInvalid(&tuple.t_self);
	tuple.t_tableOid = InvalidOid;
	tuple.t_data = row;
	heap_deform_tuple(&tuple, seen->columns, values, nulls);
}
