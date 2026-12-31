#include "postgres.h"

#include "access/htup_details.h"
#include "access/relation.h"
#include "access/tupdesc.h"
#include "access/xact.h"
#include "catalog/pg_attribute.h"
#include "catalog/pg_type.h"
#include "executor/executor.h"
#include "fmgr.h"
#include "funcapi.h"
#include "miscadmin.h"
#include "nodes/miscnodes.h"
#include "optimizer/optimizer.h"
#include "parser/parse_type.h"
#include "rewrite/rewriteHandler.h"
#include "storage/itemptr.h"
#include "utils/array.h"
#include "utils/builtins.h"
#include "utils/bytea.h"
#include "utils/datum.h"
#include "utils/fmgrprotos.h"
#include "utils/float.h"
#include "utils/guc.h"
#include "utils/jsonb.h"
#include "utils/jsonfuncs.h"
#include "utils/lsyscache.h"
#include "utils/rel.h"
#include "utils/resowner.h"
#include "utils/typcache.h"

#include "rowbranch.h"

typedef struct VirtualColumns
{
	uint64		row_type_as_read;
	TupleTableSlot *row;
	ExprState **expressions;
	ExprContext *context;
} VirtualColumns;

PG_FUNCTION_INFO_V1(rowbranch_same_values);
PG_FUNCTION_INFO_V1(rowbranch_is_row_of_image);
PG_FUNCTION_INFO_V1(rowbranch_is_row_shown);
PG_FUNCTION_INFO_V1(rowbranch_image_of);
PG_FUNCTION_INFO_V1(rowbranch_refuse_a_written_image);
PG_FUNCTION_INFO_V1(rowbranch_key_under_fixed_settings);
PG_FUNCTION_INFO_V1(rowbranch_row_as_listed);
PG_FUNCTION_INFO_V1(rowbranch_row_as_seen);

static bool are_of_one_row_type(HeapTupleHeader one, HeapTupleHeader other);
static bool is_laid_out_as(HeapTupleHeader row, TupleDesc columns);
static bool are_same_rows(HeapTupleHeader one, HeapTupleHeader other, TupleDesc columns, ArrayType *columns_left_out);
static bool is_left_out(Form_pg_attribute attribute, ArrayType *columns_left_out);
static bool is_named_in(ArrayType *names, const char *name);
static bool is_value_shown(Datum value, bool is_null, Form_pg_attribute column, JsonbValue *shown);
static char *shown_text_of(Datum value, Oid type_oid);
static bool read_as_shown(Jsonb *shown, Form_pg_attribute column, Datum *value);
static void tell_values_apart(void);
static void write_dates_in_iso(void);
static Datum row_to_jsonb(Datum row);
static Datum row_with_virtual_values(FunctionCallInfo fcinfo, ArrayType **failed);
static VirtualColumns *virtual_columns_of(HeapTupleHeader row, FmgrInfo *caller);
static int	compute_until_one_fails(VirtualColumns *virtual, int first);
static Datum without_columns(Datum listed, ArrayType *names);
static bool have_one_text(Datum one, Datum other, Oid type_oid);
static bool is_told_apart_by_its_text(Oid type_oid);
static void take_apart(HeapTupleHeader row, TupleDesc columns, Datum *values, bool *nulls);
static void set_for_now(const char *setting, const char *value);

Datum
rowbranch_same_values(PG_FUNCTION_ARGS)
{
	HeapTupleHeader one;
	HeapTupleHeader other;
	TupleDesc	columns;
	bool		are_same;

	if (DatumGetBool(record_image_eq(fcinfo)))
		PG_RETURN_BOOL(true);
	one = PG_GETARG_HEAPTUPLEHEADER(0);
	other = PG_GETARG_HEAPTUPLEHEADER(1);
	columns = lookup_rowtype_tupdesc(HeapTupleHeaderGetTypeId(one), HeapTupleHeaderGetTypMod(one));
	if (!are_of_one_row_type(one, other) && !is_laid_out_as(other, columns))
		ereport(ERROR,
				(errcode(ERRCODE_DATATYPE_MISMATCH),
				 errmsg("cannot compare rows whose columns are of different types")));
	are_same = are_same_rows(one, other, columns, NULL);
	ReleaseTupleDesc(columns);
	PG_RETURN_BOOL(are_same);
}

static bool
are_of_one_row_type(HeapTupleHeader one, HeapTupleHeader other)
{
	return HeapTupleHeaderGetTypeId(one) == HeapTupleHeaderGetTypeId(other) && HeapTupleHeaderGetTypMod(one) == HeapTupleHeaderGetTypMod(other);
}

static bool
is_laid_out_as(HeapTupleHeader row, TupleDesc columns)
{
	TupleDesc	own_columns = lookup_rowtype_tupdesc(HeapTupleHeaderGetTypeId(row), HeapTupleHeaderGetTypMod(row));
	bool		is_alike = own_columns->natts == columns->natts;

	for (int nth = 0; is_alike && nth < columns->natts; nth++)
	{
		Form_pg_attribute own = TupleDescAttr(own_columns, nth);
		Form_pg_attribute column = TupleDescAttr(columns, nth);

		is_alike = own->atttypid == column->atttypid && own->attlen == column->attlen && own->attalign == column->attalign;
	}
	ReleaseTupleDesc(own_columns);
	return is_alike;
}

Datum
rowbranch_is_row_of_image(PG_FUNCTION_ARGS)
{
	HeapTupleHeader image = PG_GETARG_HEAPTUPLEHEADER(0);
	HeapTupleHeader row = PG_GETARG_HEAPTUPLEHEADER(1);
	TupleDesc	columns;
	bool		are_same;

	if (HeapTupleHeaderGetTypeId(image) != HeapTupleHeaderGetTypeId(row))
		PG_RETURN_BOOL(false);
	if (HeapTupleHeaderGetTypeId(row) == RECORDOID && HeapTupleHeaderGetNatts(image) != 0 && HeapTupleHeaderGetNatts(row) != 0)
		ereport(ERROR,
				(errcode(ERRCODE_DATATYPE_MISMATCH),
				 errmsg("cannot compare a row with the image of a row that is of no named type")));
	if (HeapTupleHeaderGetTypeId(row) == RECORDOID)
		PG_RETURN_BOOL(HeapTupleHeaderGetNatts(image) == HeapTupleHeaderGetNatts(row));
	columns = lookup_rowtype_tupdesc(HeapTupleHeaderGetTypeId(row), HeapTupleHeaderGetTypMod(row));
	are_same = are_same_rows(image, row, columns, PG_GETARG_ARRAYTYPE_P(2));
	ReleaseTupleDesc(columns);
	PG_RETURN_BOOL(are_same);
}

static bool
are_same_rows(HeapTupleHeader one, HeapTupleHeader other, TupleDesc columns, ArrayType *columns_left_out)
{
	Datum	   *values = palloc(columns->natts * sizeof(Datum));
	bool	   *nulls = palloc(columns->natts * sizeof(bool));
	Datum	   *other_values = palloc(columns->natts * sizeof(Datum));
	bool	   *other_nulls = palloc(columns->natts * sizeof(bool));
	bool		are_same = true;

	take_apart(one, columns, values, nulls);
	take_apart(other, columns, other_values, other_nulls);
	for (int column = 0; are_same && column < columns->natts; column++)
	{
		Form_pg_attribute attribute = TupleDescAttr(columns, column);

		if (is_left_out(attribute, columns_left_out))
			continue;
		if (nulls[column] || other_nulls[column])
			are_same = nulls[column] && other_nulls[column];
		else
			are_same = rowbranch_is_same_value(values[column], other_values[column], attribute);
	}
	return are_same;
}

static bool
is_left_out(Form_pg_attribute attribute, ArrayType *columns_left_out)
{
	return attribute->attisdropped || attribute->attgenerated != '\0' || is_named_in(columns_left_out, NameStr(attribute->attname));
}

static bool
is_named_in(ArrayType *names, const char *name)
{
	Datum	   *listed;
	int			count;

	if (names == NULL)
		return false;
	deconstruct_array_builtin(names, TEXTOID, &listed, NULL, &count);
	for (int nth = 0; nth < count; nth++)
	{
		if (strcmp(TextDatumGetCString(listed[nth]), name) == 0)
			return true;
	}
	return false;
}

bool
rowbranch_is_same_value(Datum one, Datum other, Form_pg_attribute column)
{
	if (datum_image_eq(one, other, column->attbyval, column->attlen))
		return true;
	return is_told_apart_by_its_text(column->atttypid) && have_one_text(one, other, column->atttypid);
}

static bool
is_told_apart_by_its_text(Oid type_oid)
{
	Oid			base_type = getBaseType(type_oid);
	bool		is_told_apart = true;
	TupleDesc	attributes;

	check_stack_depth();
	switch (get_typtype(base_type))
	{
		case TYPTYPE_RANGE:
			return is_told_apart_by_its_text(get_range_subtype(base_type));
		case TYPTYPE_MULTIRANGE:
			return is_told_apart_by_its_text(get_multirange_range(base_type));
		case TYPTYPE_COMPOSITE:
			attributes = lookup_rowtype_tupdesc(base_type, -1);
			for (int nth = 0; is_told_apart && nth < attributes->natts; nth++)
				is_told_apart = TupleDescAttr(attributes, nth)->attisdropped || is_told_apart_by_its_text(TupleDescAttr(attributes, nth)->atttypid);
			ReleaseTupleDesc(attributes);
			return is_told_apart;
	}
	if (OidIsValid(get_element_type(base_type)))
		return is_told_apart_by_its_text(get_element_type(base_type));
	return base_type != REGPROCOID && base_type != REGOPEROID;
}

static bool
have_one_text(Datum one, Datum other, Oid type_oid)
{
	int			settings_of_the_session = NewGUCNestLevel();
	Oid			output_function;
	bool		is_varlena;
	bool		is_one_text;

	tell_values_apart();
	getTypeOutputInfo(type_oid, &output_function, &is_varlena);
	is_one_text = strcmp(OidOutputFunctionCall(output_function, one), OidOutputFunctionCall(output_function, other)) == 0;
	AtEOXact_GUC(true, settings_of_the_session);
	return is_one_text;
}

Datum
rowbranch_is_row_shown(PG_FUNCTION_ARGS)
{
	HeapTupleHeader row = PG_GETARG_HEAPTUPLEHEADER(0);
	Jsonb	   *shown = PG_GETARG_JSONB_P(1);
	ArrayType  *columns_left_out = PG_GETARG_ARRAYTYPE_P(2);
	TupleDesc	columns = lookup_rowtype_tupdesc(HeapTupleHeaderGetTypeId(row), HeapTupleHeaderGetTypMod(row));
	Datum	   *values = palloc(columns->natts * sizeof(Datum));
	bool	   *nulls = palloc(columns->natts * sizeof(bool));
	bool		is_shown = JB_ROOT_IS_OBJECT(shown);
	int			settings_of_the_session = NewGUCNestLevel();

	tell_values_apart();
	set_for_now("datestyle", "ISO, YMD");
	set_for_now("intervalstyle", "sql_standard");
	take_apart(row, columns, values, nulls);
	for (int nth = 0; is_shown && nth < columns->natts; nth++)
	{
		Form_pg_attribute column = TupleDescAttr(columns, nth);

		if (is_left_out(column, columns_left_out))
			continue;
		is_shown = is_value_shown(values[nth], nulls[nth], column,
								  getKeyJsonValueFromContainer(&shown->root, NameStr(column->attname), strlen(NameStr(column->attname)), NULL));
	}
	AtEOXact_GUC(true, settings_of_the_session);
	ReleaseTupleDesc(columns);
	PG_RETURN_BOOL(is_shown);
}

static bool
is_value_shown(Datum value, bool is_null, Form_pg_attribute column, JsonbValue *shown)
{
	Jsonb	   *given;
	char	   *text_now;
	Datum		value_given;

	if (shown == NULL)
		return false;
	if (is_null)
		return shown->type == jbvNull;
	given = JsonbValueToJsonb(shown);
	text_now = shown_text_of(value, column->atttypid);
	if (strcmp(text_now, JsonbToCString(NULL, &given->root, VARSIZE(given))) == 0)
		return true;
	return read_as_shown(given, column, &value_given) && strcmp(text_now, shown_text_of(value_given, column->atttypid)) == 0;
}

static char *
shown_text_of(Datum value, Oid type_oid)
{
	JsonTypeCategory category;
	Oid			output_function;
	Jsonb	   *shown;

	json_categorize_type(type_oid, true, &category, &output_function);
	shown = DatumGetJsonbP(datum_to_jsonb(value, category, output_function));
	return JsonbToCString(NULL, &shown->root, VARSIZE(shown));
}

static bool
read_as_shown(Jsonb *shown, Form_pg_attribute column, Datum *value)
{
	ErrorSaveContext unreadable = {T_ErrorSaveContext};
	void	   *cache = NULL;
	JsonbValue	scalar;
	bool		is_text = JsonbExtractScalar(&shown->root, &scalar) && scalar.type == jbvString;
	bool		is_null = false;

	*value = json_populate_type(JsonbPGetDatum(shown), JSONBOID, column->atttypid, column->atttypmod, &cache, CurrentMemoryContext, &is_null, is_text,
								(Node *) &unreadable);
	return !is_null && !unreadable.error_occurred;
}

Datum
rowbranch_image_of(PG_FUNCTION_ARGS)
{
	HeapTupleHeader row;
	Size		length;
	HeapTupleHeader image;

	rowbranch_only_the_extension_body("image_of");
	row = PG_GETARG_HEAPTUPLEHEADER(0);
	length = HeapTupleHeaderGetDatumLength(row);
	image = memcpy(palloc(length), row, length);
	HeapTupleHeaderSetTypMod(image, -1);
	ItemPointerSetInvalid(&image->t_ctid);
	PG_RETURN_POINTER(image);
}

Datum
rowbranch_refuse_a_written_image(PG_FUNCTION_ARGS)
{
	ereport(ERROR,
			(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
			 errmsg("cannot accept a value of type rowbranch.row_image")));
	PG_RETURN_VOID();
}

Datum
rowbranch_key_under_fixed_settings(PG_FUNCTION_ARGS)
{
	int			settings_of_the_session = NewGUCNestLevel();
	Datum		key;

	set_for_now("extra_float_digits", "1");
	set_for_now("timezone", "UTC");
	set_for_now("intervalstyle", "postgres");
	set_for_now("bytea_output", "hex");
	set_for_now("datestyle", "ISO");
	key = row_to_jsonb(PG_GETARG_DATUM(0));
	AtEOXact_GUC(true, settings_of_the_session);
	PG_RETURN_DATUM(key);
}

Datum
rowbranch_row_as_listed(PG_FUNCTION_ARGS)
{
	ArrayType  *failed = NULL;
	Datum		row = row_with_virtual_values(fcinfo, &failed);
	int			settings_of_the_session = NewGUCNestLevel();
	Datum		listed;

	write_dates_in_iso();
	listed = row_to_jsonb(row);
	AtEOXact_GUC(true, settings_of_the_session);
	PG_RETURN_DATUM(without_columns(listed, failed));
}

Datum
rowbranch_row_as_seen(PG_FUNCTION_ARGS)
{
	ArrayType  *failed = NULL;
	Datum		row = row_with_virtual_values(fcinfo, &failed);

	PG_RETURN_DATUM(without_columns(row_to_jsonb(row), failed));
}

static Datum
row_with_virtual_values(FunctionCallInfo fcinfo, ArrayType **failed)
{
	HeapTupleHeader given = PG_GETARG_HEAPTUPLEHEADER(0);
	VirtualColumns *virtual = virtual_columns_of(given, fcinfo->flinfo);
	TupleDesc	columns;
	Datum	   *names;
	int			count = 0;

	if (virtual == NULL)
		return PointerGetDatum(given);
	columns = virtual->row->tts_tupleDescriptor;
	names = palloc(columns->natts * sizeof(Datum));
	ExecClearTuple(virtual->row);
	take_apart(given, columns, virtual->row->tts_values, virtual->row->tts_isnull);
	ExecStoreVirtualTuple(virtual->row);
	ResetExprContext(virtual->context);
	virtual->context->ecxt_scantuple = virtual->row;
	for (int nth = 0; (nth = compute_until_one_fails(virtual, nth)) < columns->natts; nth++)
		names[count++] = CStringGetTextDatum(NameStr(TupleDescAttr(columns, nth)->attname));
	if (count > 0)
		*failed = construct_array_builtin(names, count, TEXTOID);
	return HeapTupleGetDatum(heap_form_tuple(columns, virtual->row->tts_values, virtual->row->tts_isnull));
}

static VirtualColumns *
virtual_columns_of(HeapTupleHeader row, FmgrInfo *caller)
{
	Oid			row_type = HeapTupleHeaderGetTypeId(row);
	VirtualColumns *virtual = caller->fn_extra;
	TupleDesc	columns;
	bool		has_a_virtual_one;
	MemoryContext context_of_the_call;
	Relation	table;

	if (virtual != NULL && virtual->row_type_as_read == assign_record_type_identifier(row_type, HeapTupleHeaderGetTypMod(row)))
		return virtual;
	columns = lookup_rowtype_tupdesc(row_type, HeapTupleHeaderGetTypMod(row));
	has_a_virtual_one = columns->constr != NULL && columns->constr->has_generated_virtual;
	ReleaseTupleDesc(columns);
	if (!has_a_virtual_one)
		return NULL;
	table = relation_open(get_typ_typrelid(row_type), AccessShareLock);
	context_of_the_call = MemoryContextSwitchTo(caller->fn_mcxt);
	virtual = palloc(sizeof(VirtualColumns));
	virtual->row_type_as_read = assign_record_type_identifier(row_type, HeapTupleHeaderGetTypMod(row));
	virtual->row = MakeSingleTupleTableSlot(CreateTupleDescCopy(RelationGetDescr(table)), &TTSOpsVirtual);
	virtual->expressions = palloc0(RelationGetNumberOfAttributes(table) * sizeof(ExprState *));
	virtual->context = CreateStandaloneExprContext();
	for (int nth = 0; nth < RelationGetNumberOfAttributes(table); nth++)
	{
		if (TupleDescAttr(RelationGetDescr(table), nth)->attgenerated == ATTRIBUTE_GENERATED_VIRTUAL)
			virtual->expressions[nth] = ExecInitExpr(expression_planner((Expr *) build_generation_expression(table, nth + 1)), NULL);
	}
	MemoryContextSwitchTo(context_of_the_call);
	relation_close(table, NoLock);
	caller->fn_extra = virtual;
	return virtual;
}

static int
compute_until_one_fails(VirtualColumns *virtual, int first)
{
	MemoryContext caller_context = CurrentMemoryContext;
	ResourceOwner caller_owner = CurrentResourceOwner;
	volatile int nth = first;

	BeginInternalSubTransaction(NULL);
	MemoryContextSwitchTo(caller_context);
	PG_TRY();
	{
		for (; nth < virtual->row->tts_tupleDescriptor->natts; nth++)
		{
			if (virtual->expressions[nth] != NULL)
				virtual->row->tts_values[nth] = ExecEvalExprSwitchContext(virtual->expressions[nth], virtual->context, &virtual->row->tts_isnull[nth]);
		}
		ReleaseCurrentSubTransaction();
	}
	PG_CATCH();
	{
		ErrorData  *raised;

		MemoryContextSwitchTo(caller_context);
		raised = CopyErrorData();
		FlushErrorState();
		RollbackAndReleaseCurrentSubTransaction();
		if (rowbranch_is_of_the_server(raised))
			ReThrowError(raised);
	}
	PG_END_TRY();
	MemoryContextSwitchTo(caller_context);
	CurrentResourceOwner = caller_owner;
	return nth;
}

static Datum
without_columns(Datum listed, ArrayType *names)
{
	return names == NULL ? listed : DirectFunctionCall2(jsonb_delete_array, listed, PointerGetDatum(names));
}

static Datum
row_to_jsonb(Datum row)
{
	Oid			table_oid = typeidTypeRelid(HeapTupleHeaderGetTypeId(DatumGetHeapTupleHeader(row)));
	Relation	holder_of_the_names = OidIsValid(table_oid) ? relation_open(table_oid, AccessShareLock) : NULL;
	JsonTypeCategory category;
	Oid			output_function;
	Datum		listed;

	json_categorize_type(RECORDOID, true, &category, &output_function);
	listed = datum_to_jsonb(row, category, output_function);
	if (holder_of_the_names != NULL)
		relation_close(holder_of_the_names, NoLock);
	return listed;
}

static void
take_apart(HeapTupleHeader row, TupleDesc columns, Datum *values, bool *nulls)
{
	HeapTupleData tuple;

	tuple.t_len = HeapTupleHeaderGetDatumLength(row);
	ItemPointerSetInvalid(&tuple.t_self);
	tuple.t_tableOid = InvalidOid;
	tuple.t_data = row;
	heap_deform_tuple(&tuple, columns, values, nulls);
}

static void
tell_values_apart(void)
{
	if (extra_float_digits < 1)
		set_for_now("extra_float_digits", "1");
	write_dates_in_iso();
}

static void
write_dates_in_iso(void)
{
	if (DateStyle != USE_ISO_DATES)
		set_for_now("datestyle", "ISO");
}

static void
set_for_now(const char *setting, const char *value)
{
	(void) set_config_option(setting, value, PGC_USERSET, PGC_S_SESSION, GUC_ACTION_SAVE, true, 0, false);
}
