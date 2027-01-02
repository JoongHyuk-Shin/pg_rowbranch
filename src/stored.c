#include "postgres.h"

#include "access/genam.h"
#include "access/htup_details.h"
#include "access/relscan.h"
#include "access/stratnum.h"
#include "access/table.h"
#include "access/tableam.h"
#include "access/xact.h"
#include "catalog/index.h"
#include "catalog/indexing.h"
#include "catalog/namespace.h"
#include "catalog/pg_type_d.h"
#include "common/hashfn.h"
#include "executor/executor.h"
#include "fmgr.h"
#include "funcapi.h"
#include "miscadmin.h"
#include "nodes/makefuncs.h"
#include "nodes/nodeFuncs.h"
#include "optimizer/optimizer.h"
#include "parser/parse_coerce.h"
#include "utils/array.h"
#include "utils/builtins.h"
#include "utils/datum.h"
#include "utils/fmgroids.h"
#include "utils/hsearch.h"
#include "utils/inval.h"
#include "utils/lsyscache.h"
#include "utils/memutils.h"
#include "utils/regproc.h"
#include "utils/rel.h"
#include "utils/resowner.h"
#include "utils/rangetypes.h"
#include "utils/snapmgr.h"
#include "utils/tuplestore.h"
#include "utils/typcache.h"

#include "rowbranch.h"

PG_FUNCTION_INFO_V1(rowbranch_rows_holding);
PG_FUNCTION_INFO_V1(rowbranch_has_a_key);

#define ARGUMENTS_AHEAD_OF_THE_VALUES 4

typedef struct ValuesSought
{
	Relation	table;
	Relation	held_by;
	int			count;
	Datum		values[INDEX_MAX_KEYS];
	bool		nulls[INDEX_MAX_KEYS];
	Oid		   *operators;
	Bitmapset  *columns_told;
	int32	   *layers;
	int			layer_count;
	Snapshot	snapshot;
	Tuplestorestate *found;
	TupleDesc	columns;
	HTAB	   *told;
} ValuesSought;

typedef struct RowTold
{
	Datum	   *values;
	bool	   *nulls;
} RowTold;

typedef struct RowsTold
{
	uint32		hash;
	List	   *rows;
} RowsTold;

typedef struct VersionsIndexed
{
	Relation	history;
	IndexInfo  *shape;
} VersionsIndexed;

static VersionsIndexed *versions_indexed = NULL;

static void refuse_a_call_of_a_user(FunctionCallInfo fcinfo);
static void take_the_values(FunctionCallInfo fcinfo, ValuesSought *sought);
pg_noreturn static void refuse_other_values(FunctionCallInfo fcinfo, const ValuesSought *sought);
static bool can_be_held(const ValuesSought *sought);
static void refuse_versions_without_keys(Relation copy, Relation table, Snapshot snapshot);
static Bitmapset *columns_told_of(const ValuesSought *sought);
static void look_in(ValuesSought *sought, Oid stored_in_oid);
pg_noreturn static void refuse_an_index_still_made(Relation held_by);
static void refuse_an_index_made_since(Relation index, Relation table, Snapshot snapshot);
static int	set_the_keys(const ValuesSought *sought, Relation stored_in, int places_ahead, ScanKey keys);
static void seek_a_layer(Relation stored_in, int32 layer, ScanKey key);
static void tell_what_is_found(ValuesSought *sought, Relation heap, Relation stored_in, ScanKey keys, int key_count);
static void tell(ValuesSought *sought, TupleTableSlot *held);
static List **rows_told_alike(ValuesSought *sought, const RowTold *row);
static bool is_told(const ValuesSought *sought, List *told_alike, const RowTold *row);
static List *condition_with_a_key(Relation history, IndexInfo *shape);
static bool reads_columns_of_the_table(Node *condition, Index range_table_index, int fixed_columns);
static int	fixed_columns_of(Oid history_oid);
static void compute_the_key(VersionsIndexed *indexed, HeapTuple version);
static bool is_noted_until_this_ends(Relation noted, Oid copy_oid);

Datum
rowbranch_rows_holding(PG_FUNCTION_ARGS)
{
	ReturnSetInfo *result = (ReturnSetInfo *) fcinfo->resultinfo;
	ValuesSought sought = {0};
	Datum	   *stored_in;
	bool	   *is_missing;
	int			stored_in_count;
	Datum	   *layers;

	refuse_a_call_of_a_user(fcinfo);
	InitMaterializedSRF(fcinfo, 0);
	sought.found = result->setResult;
	sought.columns = result->setDesc;
	sought.snapshot = GetActiveSnapshot();
	sought.held_by = index_open(PG_GETARG_OID(1), AccessShareLock);
	sought.table = table_open(sought.held_by->rd_index->indrelid, AccessShareLock);
	take_the_values(fcinfo, &sought);
	deconstruct_array_builtin(PG_GETARG_ARRAYTYPE_P(2), OIDOID, &stored_in, &is_missing, &stored_in_count);
	deconstruct_array_builtin(PG_GETARG_ARRAYTYPE_P(3), INT4OID, &layers, NULL, &sought.layer_count);
	sought.layers = palloc_array(int32, sought.layer_count);
	for (int nth = 0; nth < sought.layer_count; nth++)
		sought.layers[nth] = DatumGetInt32(layers[nth]);
	if (can_be_held(&sought))
	{
		sought.columns_told = columns_told_of(&sought);
		for (int nth = 0; nth < stored_in_count; nth++)
		{
			if (is_missing[nth])
				refuse_an_index_still_made(sought.held_by);
			look_in(&sought, DatumGetObjectId(stored_in[nth]));
		}
	}
	table_close(sought.table, NoLock);
	index_close(sought.held_by, NoLock);
	return (Datum) 0;
}

static void
refuse_a_call_of_a_user(FunctionCallInfo fcinfo)
{
	FuncExpr   *call = (FuncExpr *) fcinfo->flinfo->fn_expr;

	if (call == NULL || !IsA(call, FuncExpr) || call->location != CALL_OF_A_BRANCH_WRITE)
		ereport(ERROR,
				(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
				 errmsg("function %s is called only by a write on a branch", format_procedure(fcinfo->flinfo->fn_oid))));
}

static void
take_the_values(FunctionCallInfo fcinfo, ValuesSought *sought)
{
	sought->count = PG_NARGS() - ARGUMENTS_AHEAD_OF_THE_VALUES;
	if (sought->count != IndexRelationGetNumberOfKeyAttributes(sought->held_by) ||
		get_fn_expr_argtype(fcinfo->flinfo, 0) != sought->table->rd_rel->reltype)
		refuse_other_values(fcinfo, sought);
	for (int place = 0; place < sought->count; place++)
	{
		int			argument = ARGUMENTS_AHEAD_OF_THE_VALUES + place;

		if (!IsBinaryCoercible(get_fn_expr_argtype(fcinfo->flinfo, argument), sought->held_by->rd_opcintype[place]))
			refuse_other_values(fcinfo, sought);
		sought->nulls[place] = PG_ARGISNULL(argument);
		sought->values[place] = PG_ARGISNULL(argument) ? (Datum) 0 : PG_GETARG_DATUM(argument);
	}
	if (sought->held_by->rd_index->indisexclusion)
	{
		Oid		   *functions;
		uint16	   *strategies;

		RelationGetExclusionInfo(sought->held_by, &sought->operators, &functions, &strategies);
	}
}

static void
refuse_other_values(FunctionCallInfo fcinfo, const ValuesSought *sought)
{
	ereport(ERROR,
			(errcode(ERRCODE_INVALID_PARAMETER_VALUE),
			 errmsg("function %s was given no key of \"%s\"", format_procedure(fcinfo->flinfo->fn_oid), RelationGetRelationName(sought->held_by))));
}

static bool
can_be_held(const ValuesSought *sought)
{
	bool		has_a_null = false;

	for (int place = 0; place < sought->count; place++)
		has_a_null |= sought->nulls[place];
	return !has_a_null || sought->held_by->rd_index->indnullsnotdistinct;
}

static void
refuse_versions_without_keys(Relation copy, Relation table, Snapshot snapshot)
{
	Relation	noted = table_open(get_relname_relid("without_keys", get_namespace_oid("rowbranch", false)), AccessShareLock);
	ScanKeyData of_the_copy;
	SysScanDesc scan;

	ScanKeyInit(&of_the_copy, 1, BTEqualStrategyNumber, F_OIDEQ, ObjectIdGetDatum(RelationGetRelid(copy)));
	scan = systable_beginscan(noted, InvalidOid, false, snapshot, 1, &of_the_copy);
	if (HeapTupleIsValid(systable_getnext(scan)))
		ereport(ERROR,
				(errcode(ERRCODE_T_R_SERIALIZATION_FAILURE),
				 errmsg("could not serialize access to \"%s\" due to a concurrent change of its rows", RelationGetRelationName(table))));
	systable_endscan(scan);
	table_close(noted, AccessShareLock);
}

static Bitmapset *
columns_told_of(const ValuesSought *sought)
{
	Relation	key = index_open(RelationGetPrimaryKeyIndex(sought->table, false), AccessShareLock);
	Bitmapset  *columns = NULL;

	for (int place = 0; place < IndexRelationGetNumberOfKeyAttributes(key); place++)
		columns = bms_add_member(columns, key->rd_index->indkey.values[place] - FirstLowInvalidHeapAttributeNumber);
	index_close(key, NoLock);
	for (int place = 0; place < sought->held_by->rd_index->indnatts; place++)
	{
		if (sought->held_by->rd_index->indkey.values[place] != InvalidAttrNumber)
			columns = bms_add_member(columns, sought->held_by->rd_index->indkey.values[place] - FirstLowInvalidHeapAttributeNumber);
	}
	pull_varattnos(rowbranch_index_code_as_it_was_made(sought->held_by, Anum_pg_index_indexprs), 1, &columns);
	pull_varattnos(rowbranch_index_code_as_it_was_made(sought->held_by, Anum_pg_index_indpred), 1, &columns);
	return columns;
}

static void
look_in(ValuesSought *sought, Oid stored_in_oid)
{
	Relation	stored_in = index_open(stored_in_oid, AccessShareLock);
	Relation	heap = table_open(stored_in->rd_index->indrelid, AccessShareLock);
	int			places_ahead = IndexRelationGetNumberOfKeyAttributes(stored_in) - sought->count;
	ScanKeyData keys[INDEX_MAX_KEYS];
	int			key_count;

	if (RelationGetRelid(heap) != RelationGetRelid(sought->table))
	{
		rowbranch_require_storage_table(RelationGetRelid(heap), RelationGetRelid(sought->table), NO_FIXED_COLUMN);
		refuse_versions_without_keys(stored_in, sought->table, sought->snapshot);
		if (!stored_in->rd_index->indisvalid)
			refuse_an_index_still_made(sought->held_by);
	}
	if (stored_in->rd_index->indisvalid)
		refuse_an_index_made_since(stored_in, sought->table, sought->snapshot);
	key_count = set_the_keys(sought, stored_in, places_ahead, keys);
	if (places_ahead == 0)
		tell_what_is_found(sought, heap, stored_in, keys, key_count);
	for (int nth = 0; places_ahead > 0 && nth < sought->layer_count; nth++)
	{
		seek_a_layer(stored_in, sought->layers[nth], &keys[0]);
		tell_what_is_found(sought, heap, stored_in, keys, key_count);
	}
	table_close(heap, NoLock);
	index_close(stored_in, NoLock);
}

static void
refuse_an_index_still_made(Relation held_by)
{
	ereport(ERROR,
			(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
			 errmsg("index \"%s\" is not held on a branch until the statement that makes it has ended", RelationGetRelationName(held_by))));
}

static void
refuse_an_index_made_since(Relation index, Relation table, Snapshot snapshot)
{
	TransactionId made_by = HeapTupleHeaderGetXmin(index->rd_indextuple->t_data);

	if (!TransactionIdIsCurrentTransactionId(made_by) && XidInMVCCSnapshot(made_by, snapshot))
		ereport(ERROR,
				(errcode(ERRCODE_T_R_SERIALIZATION_FAILURE),
				 errmsg("could not serialize access to \"%s\" due to an index made since this transaction began", RelationGetRelationName(table))));
}

static int
set_the_keys(const ValuesSought *sought, Relation stored_in, int places_ahead, ScanKey keys)
{
	for (int nth = 0; nth < sought->count; nth++)
	{
		int			place = nth + places_ahead;
		Oid			family = stored_in->rd_opfamily[place];
		Oid			input = stored_in->rd_opcintype[place];
		Oid			operator_oid = sought->operators != NULL ? sought->operators[nth] : get_opfamily_member(family, input, input, BTEqualStrategyNumber);

		if (sought->nulls[nth])
			ScanKeyEntryInitialize(&keys[place], SK_ISNULL | SK_SEARCHNULL, place + 1, InvalidStrategy, InvalidOid, InvalidOid, InvalidOid, (Datum) 0);
		else
			ScanKeyEntryInitialize(&keys[place], 0, place + 1, get_op_opfamily_strategy(operator_oid, family), InvalidOid,
								   stored_in->rd_indcollation[place], get_opcode(operator_oid), sought->values[nth]);
	}
	return sought->count + places_ahead;
}

static void
seek_a_layer(Relation stored_in, int32 layer, ScanKey key)
{
	if (stored_in->rd_index->indkey.values[0] != InvalidAttrNumber)
		ScanKeyInit(key, 1, BTEqualStrategyNumber, F_INT4EQ, Int32GetDatum(layer));
	else
	{
		RangeBound	from = {.val = Int32GetDatum(layer),.inclusive = true,.lower = true};
		RangeBound	to = {.val = Int32GetDatum(layer),.inclusive = true};

		ScanKeyInit(key, 1, RTOverlapStrategyNumber, F_RANGE_OVERLAPS, RangeTypePGetDatum(make_range(lookup_type_cache(INT4RANGEOID, TYPECACHE_RANGE_INFO), &from, &to, false, NULL)));
	}
}

static void
tell_what_is_found(ValuesSought *sought, Relation heap, Relation stored_in, ScanKey keys, int key_count)
{
	TupleTableSlot *held = table_slot_create(heap, NULL);
	IndexScanDesc scan = index_beginscan(heap, stored_in, sought->snapshot, NULL, key_count, 0);

	index_rescan(scan, keys, key_count, NULL, 0);
	while (index_getnext_slot(scan, ForwardScanDirection, held))
	{
		CHECK_FOR_INTERRUPTS();
		tell(sought, held);
	}
	index_endscan(scan);
	ExecDropSingleTupleTableSlot(held);
}

static void
tell(ValuesSought *sought, TupleTableSlot *held)
{
	int			fixed_columns = held->tts_tupleDescriptor->natts - sought->columns->natts;
	RowTold    *row = palloc(sizeof(RowTold));
	List	  **told_alike;

	row->values = palloc0_array(Datum, sought->columns->natts);
	row->nulls = palloc_array(bool, sought->columns->natts);
	memset(row->nulls, true, sizeof(bool) * sought->columns->natts);
	for (int member = -1; (member = bms_next_member(sought->columns_told, member)) >= 0;)
	{
		int			column = member + FirstLowInvalidHeapAttributeNumber - 1;
		CompactAttribute *shape = TupleDescCompactAttr(sought->columns, column);
		Datum		value = slot_getattr(held, column + 1 + fixed_columns, &row->nulls[column]);

		if (!row->nulls[column])
			row->values[column] = datumCopy(value, shape->attbyval, shape->attlen);
	}
	told_alike = rows_told_alike(sought, row);
	if (is_told(sought, *told_alike, row))
		return;
	*told_alike = lappend(*told_alike, row);
	tuplestore_putvalues(sought->found, sought->columns, row->values, row->nulls);
}

static List **
rows_told_alike(ValuesSought *sought, const RowTold *row)
{
	uint32		hash = 0;
	RowsTold   *told_alike;
	bool		is_known;

	if (sought->told == NULL)
	{
		HASHCTL		shape = {.keysize = sizeof(uint32),.entrysize = sizeof(RowsTold),.hcxt = CurrentMemoryContext};

		sought->told = hash_create("rows told", 64, &shape, HASH_ELEM | HASH_BLOBS | HASH_CONTEXT);
	}
	for (int member = -1; (member = bms_next_member(sought->columns_told, member)) >= 0;)
	{
		int			column = member + FirstLowInvalidHeapAttributeNumber - 1;
		CompactAttribute *shape = TupleDescCompactAttr(sought->columns, column);

		hash = hash_combine(hash, row->nulls[column] ? 0 : datum_image_hash(row->values[column], shape->attbyval, shape->attlen));
	}
	told_alike = hash_search(sought->told, &hash, HASH_ENTER, &is_known);
	if (!is_known)
		told_alike->rows = NIL;
	return &told_alike->rows;
}

static bool
is_told(const ValuesSought *sought, List *told_alike, const RowTold *row)
{
	foreach_ptr(RowTold, told, told_alike)
	{
		bool		is_same = true;

		for (int member = -1; is_same && (member = bms_next_member(sought->columns_told, member)) >= 0;)
		{
			int			column = member + FirstLowInvalidHeapAttributeNumber - 1;
			CompactAttribute *shape = TupleDescCompactAttr(sought->columns, column);

			is_same = row->nulls[column] == told->nulls[column] &&
				(row->nulls[column] || datum_image_eq(row->values[column], told->values[column], shape->attbyval, shape->attlen));
		}
		if (is_same)
			return true;
	}
	return false;
}

void
rowbranch_index_the_versions(Oid history_oid, Oid index_oid)
{
	Relation	history = table_open(history_oid, NoLock);
	Relation	index = index_open(index_oid, AccessExclusiveLock);
	int			settings_of_the_caller = NewGUCNestLevel();
	Oid			caller;
	int			caller_security_context;
	IndexInfo  *written;
	VersionsIndexed indexed = {.history = history};

	GetUserIdAndSecContext(&caller, &caller_security_context);
	SetUserIdAndSecContext(history->rd_rel->relowner, caller_security_context | SECURITY_RESTRICTED_OPERATION);
	RestrictSearchPath();
	written = BuildIndexInfo(index);
	indexed.shape = BuildIndexInfo(index);
	written->ii_Predicate = condition_with_a_key(history, written);
	versions_indexed = &indexed;
	PG_TRY();
	{
		index_build(history, index, written, false, false);
	}
	PG_FINALLY();
	{
		versions_indexed = NULL;
	}
	PG_END_TRY();
	AtEOXact_GUC(false, settings_of_the_caller);
	SetUserIdAndSecContext(caller, caller_security_context);
	index_close(index, NoLock);
	table_close(history, NoLock);
	CommandCounterIncrement();
}

static List *
condition_with_a_key(Relation history, IndexInfo *shape)
{
	Oid			record[] = {RECORDOID};
	Var		   *version = makeVar(1, InvalidAttrNumber, history->rd_rel->reltype, -1, InvalidOid, 0);
	Expr	   *has_a_key = (Expr *) makeFuncExpr(rowbranch_function_named("has_a_key", record, lengthof(record)), BOOLOID, list_make1(version), InvalidOid, InvalidOid, COERCE_EXPLICIT_CALL);
	int			fixed_columns = fixed_columns_of(RelationGetRelid(history));
	int			nth = 0;

	while (nth < list_length(shape->ii_Predicate) && !reads_columns_of_the_table(list_nth(shape->ii_Predicate, nth), 1, fixed_columns))
		nth++;
	return list_insert_nth(list_copy(shape->ii_Predicate), nth, has_a_key);
}

static bool
reads_columns_of_the_table(Node *condition, Index range_table_index, int fixed_columns)
{
	Bitmapset  *read = NULL;

	pull_varattnos(condition, range_table_index, &read);
	return bms_next_member(read, fixed_columns - FirstLowInvalidHeapAttributeNumber) >= 0;
}

static int
fixed_columns_of(Oid history_oid)
{
	return get_attnum(history_oid, "rb_dead") == COLUMNS_OF_A_VERSION + LAYER_FIXED_COLUMNS ? COLUMNS_OF_A_VERSION + LAYER_FIXED_COLUMNS : COLUMNS_OF_A_VERSION;
}

void
rowbranch_leave_copies_for_writes_out(RelOptInfo *rel, Oid history_oid)
{
	int			fixed_columns = fixed_columns_of(history_oid);

	if (rowbranch_is_layer(history_oid))
		return;
	foreach_node(IndexOptInfo, copy, rel->indexlist)
	{
		if (copy->indexprs != NIL || reads_columns_of_the_table((Node *) copy->indpred, rel->relid, fixed_columns))
			rel->indexlist = foreach_delete_current(rel->indexlist, copy);
	}
}

Datum
rowbranch_has_a_key(PG_FUNCTION_ARGS)
{
	HeapTupleHeader given = PG_GETARG_HEAPTUPLEHEADER(0);
	HeapTupleData version = {.t_len = HeapTupleHeaderGetDatumLength(given),.t_data = given};
	MemoryContext caller_context = CurrentMemoryContext;
	ResourceOwner caller_owner = CurrentResourceOwner;
	volatile bool has_a_key = true;

	if (versions_indexed == NULL)
		ereport(ERROR,
				(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
				 errmsg("function %s is called only while an index is made", format_procedure(fcinfo->flinfo->fn_oid))));
	if (HeapTupleHeaderGetTypeId(given) != versions_indexed->history->rd_rel->reltype)
		ereport(ERROR,
				(errcode(ERRCODE_DATATYPE_MISMATCH),
				 errmsg("function %s was given a row of another table", format_procedure(fcinfo->flinfo->fn_oid))));
	ItemPointerSetInvalid(&version.t_self);
	BeginInternalSubTransaction(NULL);
	MemoryContextSwitchTo(caller_context);
	PG_TRY();
	{
		compute_the_key(versions_indexed, &version);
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
		has_a_key = false;
	}
	PG_END_TRY();
	MemoryContextSwitchTo(caller_context);
	CurrentResourceOwner = caller_owner;
	PG_RETURN_BOOL(has_a_key);
}

static void
compute_the_key(VersionsIndexed *indexed, HeapTuple version)
{
	EState	   *estate = CreateExecutorState();
	TupleTableSlot *computed_from = MakeSingleTupleTableSlot(RelationGetDescr(indexed->history), &TTSOpsHeapTuple);
	Datum		values[INDEX_MAX_KEYS];
	bool		nulls[INDEX_MAX_KEYS];

	ExecStoreHeapTuple(version, computed_from, false);
	GetPerTupleExprContext(estate)->ecxt_scantuple = computed_from;
	indexed->shape->ii_ExpressionsState = NIL;
	if (ExecQual(ExecPrepareQual(indexed->shape->ii_Predicate, estate), GetPerTupleExprContext(estate)))
		FormIndexDatum(indexed->shape, computed_from, estate, values, nulls);
	indexed->shape->ii_ExpressionsState = NIL;
	ExecDropSingleTupleTableSlot(computed_from);
	FreeExecutorState(estate);
}

void
rowbranch_note_versions_without_keys(Oid table_oid, List *copies)
{
	Relation	noted = table_open(get_relname_relid("without_keys", get_namespace_oid("rowbranch", false)), RowExclusiveLock);
	bool		is_a_first = false;

	foreach_oid(copy_oid, copies)
	{
		Datum		values[1] = {ObjectIdGetDatum(copy_oid)};
		bool		nulls[1] = {false};

		if (is_noted_until_this_ends(noted, copy_oid))
			continue;
		CatalogTupleInsert(noted, heap_form_tuple(RelationGetDescr(noted), values, nulls));
		is_a_first = true;
	}
	table_close(noted, RowExclusiveLock);
	if (!is_a_first)
		return;
	CacheInvalidateRelcacheByRelid(table_oid);
	CommandCounterIncrement();
}

static bool
is_noted_until_this_ends(Relation noted, Oid copy_oid)
{
	TupleTableSlot *kept = table_slot_create(noted, NULL);
	ScanKeyData of_the_copy;
	SysScanDesc scan;
	TM_FailureData unused;
	bool		is_noted = false;

	ScanKeyInit(&of_the_copy, 1, BTEqualStrategyNumber, F_OIDEQ, ObjectIdGetDatum(copy_oid));
	scan = systable_beginscan(noted, InvalidOid, false, NULL, 1, &of_the_copy);
	while (!is_noted && HeapTupleIsValid(systable_getnext(scan)))
		is_noted = table_tuple_lock(noted, &scan->slot->tts_tid, GetActiveSnapshot(), kept, GetCurrentCommandId(true), LockTupleKeyShare, LockWaitSkip, 0, &unused) == TM_Ok;
	systable_endscan(scan);
	ExecDropSingleTupleTableSlot(kept);
	return is_noted;
}
