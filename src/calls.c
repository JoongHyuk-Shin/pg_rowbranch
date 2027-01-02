#include "postgres.h"

#include "access/genam.h"
#include "access/htup_details.h"
#include "access/relation.h"
#include "access/table.h"
#include "access/xact.h"
#include "catalog/indexing.h"
#include "catalog/namespace.h"
#include "catalog/pg_attribute.h"
#include "catalog/pg_type.h"
#include "executor/spi.h"
#include "fmgr.h"
#include "funcapi.h"
#include "lib/ilist.h"
#include "miscadmin.h"
#include "nodes/makefuncs.h"
#include "parser/parse_func.h"
#include "storage/lmgr.h"
#include "tcop/dest.h"
#include "utils/builtins.h"
#include "utils/fmgroids.h"
#include "utils/guc.h"
#include "utils/lsyscache.h"
#include "utils/memutils.h"
#include "utils/queryenvironment.h"
#include "utils/rel.h"
#include "utils/resowner.h"
#include "utils/rls.h"
#include "utils/snapmgr.h"
#include "utils/syscache.h"
#include "utils/tuplestore.h"
#include "utils/xid8.h"

#include "rowbranch.h"

PG_FUNCTION_INFO_V1(rowbranch_call_body);
PG_FUNCTION_INFO_V1(rowbranch_rows_of_body);
PG_FUNCTION_INFO_V1(rowbranch_hold);
PG_FUNCTION_INFO_V1(rowbranch_snapshot_is_outdated);
PG_FUNCTION_INFO_V1(rowbranch_has_rows_of);
PG_FUNCTION_INFO_V1(rowbranch_delete_rows_of);
PG_FUNCTION_INFO_V1(rowbranch_has_rows_died_after);
PG_FUNCTION_INFO_V1(rowbranch_rows_as);
PG_FUNCTION_INFO_V1(rowbranch_keep_rows);
PG_FUNCTION_INFO_V1(rowbranch_is_policed);
PG_FUNCTION_INFO_V1(rowbranch_note_rows_not_written);

struct KeptRows
{
	dlist_node	node;
	MemoryContext context;
	uint64		number;
	char	   *name;
	TupleDesc	columns;
	Tuplestorestate *rows;
};

typedef struct RowsReceiver
{
	DestReceiver pub;
	Tuplestorestate *into;
	MemoryContext into_context;
	TupleDesc	columns;
} RowsReceiver;

typedef struct BranchGiven
{
	const char *branch;
	const char *call;
	struct BranchGiven *outer;
} BranchGiven;

static dlist_head kept_rows = DLIST_STATIC_INIT(kept_rows);
static uint64 kept_rows_named = 0;
static bool merge_is_under_way = false;
static BranchGiven *branches_given = NULL;
static bool snapshot_is_outdated = false;
static bool reads_for_a_statement = false;
static bool rows_were_not_written = false;
DestReceiver *rowbranch_destination_of_a_merge = NULL;

static char *body_name_of(FunctionCallInfo fcinfo);
static bool merges(const char *body_name);
static int	run_without_compiling(void);
static bool shows_the_columns(Snapshot snapshot, Relation table);
static bool wait_for_the_lock(Oid relation_oid, LOCKMODE mode);
static bool is_repacked_since(Snapshot snapshot, Oid relation_oid);
static bool is_altered_since(Snapshot snapshot, Oid relation_oid);
static bool has_rows(Oid relation_oid, int32 layer_id, const RowbranchPin *died_after);
static bool finds_a_row(Relation relation, Snapshot snapshot, Oid index_by_layer, ScanKey in_the_layer, const RowbranchPin *died_after);
static bool is_after_the_pin(HeapTuple record, TupleDesc columns, AttrNumber stamp_seq, AttrNumber stamp_xid, const RowbranchPin *pin);
static Oid	index_by_layer_of(Relation relation);
static void refuse_other_columns(TupleDesc returned, TupleDesc named);
static KeptRows *new_kept_rows(void);
static void remember_kept_rows(KeptRows *kept);
static void forget_kept_rows(void *kept);
static TableReads table_reads_asked_for(bool past_policies, bool past_rights);
static TupleDesc run_as(Oid running_role, const char *statement, const char *path_to_run_under, bool read_only, TableReads table_reads, Tuplestorestate *into,
						MemoryContext into_context, const char *way_on);
static void run_and_tell_the_way_on(const char *statement, SPIExecuteOptions *options, const char *way_on);
static void leave_the_statement_out(ErrorData *raised, const char *statement, const char *way_on);
static void name_kept_rows(void);
static void note_columns(DestReceiver *self, int operation, TupleDesc columns);
static bool put_row(TupleTableSlot *row, DestReceiver *self);
static void nothing_to_end(DestReceiver *self);

Datum
rowbranch_call_body(PG_FUNCTION_ARGS)
{
	int			given = PG_NARGS();
	Oid		   *given_types;
	int			declared;
	Oid		   *argument_types = palloc(sizeof(Oid) * (given + 2));
	FunctionCallInfo body_call = palloc(SizeForFunctionCallInfo(given + 2));
	Datum		caller_path = CStringGetTextDatum(namespace_search_path);
	Datum		returned = (Datum) 0;
	uint64		kept_before = kept_rows_named;
	bool		takes_changes = merges(body_name_of(fcinfo)) || strcmp(body_name_of(fcinfo), "resolve_body") == 0 || strcmp(body_name_of(fcinfo), "resolve_rows_body") == 0;
	bool		merge_in_the_caller = merge_is_under_way;
	bool		reads_in_the_caller = reads_for_a_statement;
	RowsGiven  *given_in_the_caller = rowbranch_rows_given;
	BranchGiven *branches_given_in_the_caller = branches_given;
	BranchGiven branch_given = {.outer = branches_given,.call = get_func_name(fcinfo->flinfo->fn_oid)};
	Oid			caller;
	int			caller_security_context;
	int			settings_level;
	FmgrInfo	body;

	PreventCommandIfReadOnly(psprintf("rowbranch.%s()", branch_given.call));
	if (merges(body_name_of(fcinfo)) && IsolationUsesXactSnapshot())
		ereport(ERROR,
				(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
				 errmsg("rowbranch.%s() runs under READ COMMITTED only", branch_given.call)));
	rowbranch_ask_the_bindings_about_a_call(branch_given.call);
	if (strcmp(body_name_of(fcinfo), "merge_from_body") == 0)
		rowbranch_refuse_write_of_a_branch_given(rowbranch_branch_of_the_session());
	(void) get_func_signature(fcinfo->flinfo->fn_oid, &given_types, &declared);
	memcpy(argument_types, given_types, sizeof(Oid) * given);
	argument_types[given] = OIDOID;
	argument_types[given + 1] = TEXTOID;
	settings_level = run_without_compiling();
	GetUserIdAndSecContext(&caller, &caller_security_context);
	SetUserIdAndSecContext(rowbranch_owner_of_the_extension_schema(), caller_security_context | SECURITY_LOCAL_USERID_CHANGE);
	merge_is_under_way = takes_changes;
	if (takes_changes && !PG_ARGISNULL(0))
	{
		branch_given.branch = text_to_cstring(PG_GETARG_TEXT_PP(0));
		branches_given = &branch_given;
	}
	reads_for_a_statement = false;
	rowbranch_rows_given = NULL;
	PG_TRY();
	{
		fmgr_info(LookupFuncName(list_make2(makeString("rowbranch"), makeString(body_name_of(fcinfo))), given + 2, argument_types, false), &body);
		InitFunctionCallInfoData(*body_call, &body, given + 2, PG_GET_COLLATION(), NULL, NULL);
		memcpy(body_call->args, fcinfo->args, sizeof(NullableDatum) * given);
		body_call->args[given].value = ObjectIdGetDatum(caller);
		body_call->args[given].isnull = false;
		body_call->args[given + 1].value = caller_path;
		body_call->args[given + 1].isnull = false;
		returned = FunctionCallInvoke(body_call);
		fcinfo->isnull = body_call->isnull;
		rowbranch_drop_rows_kept_after(kept_before);
	}
	PG_FINALLY();
	{
		merge_is_under_way = merge_in_the_caller;
		branches_given = branches_given_in_the_caller;
		reads_for_a_statement = reads_in_the_caller;
		rowbranch_end_giving(given_in_the_caller);
		SetUserIdAndSecContext(caller, caller_security_context);
	}
	PG_END_TRY();
	AtEOXact_GUC(true, settings_level);
	return returned;
}

void
rowbranch_refuse_write_of_a_branch_given(const char *branch)
{
	const char *written = branch == NULL ? "main" : branch;

	for (BranchGiven *given = branches_given; given != NULL; given = given->outer)
	{
		if (strcmp(given->branch, written) == 0)
			ereport(ERROR,
					(errcode(ERRCODE_OBJECT_IN_USE),
					 errmsg("branch \"%s\" cannot be written while rowbranch.%s() takes its changes", written, given->call)));
	}
}

Datum
rowbranch_rows_of_body(PG_FUNCTION_ARGS)
{
	ReturnSetInfo *rsinfo = (ReturnSetInfo *) fcinfo->resultinfo;
	int			given = PG_NARGS();
	Oid		   *given_types;
	int			declared;
	Oid		   *argument_types = palloc(sizeof(Oid) * (given + 2));
	Datum	   *arguments = palloc(sizeof(Datum) * (given + 2));
	char	   *nulls = palloc(given + 2);
	StringInfoData call_of_body;
	Oid			caller;
	int			caller_security_context;
	bool		reads_a_newer_snapshot = false;
	uint64		kept_before = kept_rows_named;
	bool		reads_in_the_caller = reads_for_a_statement;
	int			settings_level;

	InitMaterializedSRF(fcinfo, 0);
	GetUserIdAndSecContext(&caller, &caller_security_context);
	(void) get_func_signature(fcinfo->flinfo->fn_oid, &given_types, &declared);
	initStringInfo(&call_of_body);
	appendStringInfo(&call_of_body, "SELECT * FROM rowbranch.%s(", quote_identifier(body_name_of(fcinfo)));
	for (int argument = 0; argument < given; argument++)
	{
		argument_types[argument] = given_types[argument];
		arguments[argument] = PG_ARGISNULL(argument) ? (Datum) 0 : PG_GETARG_DATUM(argument);
		nulls[argument] = PG_ARGISNULL(argument) ? 'n' : ' ';
		appendStringInfo(&call_of_body, "$%d, ", argument + 1);
	}
	argument_types[given] = OIDOID;
	arguments[given] = ObjectIdGetDatum(caller);
	nulls[given] = ' ';
	argument_types[given + 1] = TEXTOID;
	arguments[given + 1] = CStringGetTextDatum(namespace_search_path);
	nulls[given + 1] = ' ';
	appendStringInfo(&call_of_body, "$%d, $%d)", given + 1, given + 2);
	settings_level = run_without_compiling();
	SetUserIdAndSecContext(rowbranch_owner_of_the_extension_schema(), caller_security_context | SECURITY_LOCAL_USERID_CHANGE);
	reads_for_a_statement = true;
	PG_TRY();
	{
		SPI_connect();
		for (;;)
		{
			snapshot_is_outdated = false;
			if (SPI_execute_with_args(call_of_body.data, given + 2, argument_types, arguments, nulls, true, 0) != SPI_OK_SELECT)
				elog(ERROR, "could not run \"%s\"", call_of_body.data);
			if (reads_a_newer_snapshot)
				PopActiveSnapshot();
			if (!snapshot_is_outdated)
				break;
			PushActiveSnapshot(GetTransactionSnapshot());
			reads_a_newer_snapshot = true;
		}
		refuse_other_columns(SPI_tuptable->tupdesc, rsinfo->setDesc);
		for (uint64 row = 0; row < SPI_processed; row++)
			tuplestore_puttuple(rsinfo->setResult, SPI_tuptable->vals[row]);
		SPI_finish();
		rowbranch_drop_rows_kept_after(kept_before);
	}
	PG_FINALLY();
	{
		reads_for_a_statement = reads_in_the_caller;
		SetUserIdAndSecContext(caller, caller_security_context);
	}
	PG_END_TRY();
	AtEOXact_GUC(true, settings_level);
	return (Datum) 0;
}

static int
run_without_compiling(void)
{
	int			settings_level = NewGUCNestLevel();

	(void) set_config_option("jit", "off", PGC_USERSET, PGC_S_SESSION, GUC_ACTION_SAVE, true, 0, false);
	return settings_level;
}

Datum
rowbranch_hold(PG_FUNCTION_ARGS)
{
	Oid			relation_oid = PG_GETARG_OID(0);
	LOCKMODE	mode = PG_GETARG_BOOL(1) ? RowExclusiveLock : AccessShareLock;
	bool		is_changed;
	Relation	relation;

	rowbranch_only_the_extension_body("hold");
	is_changed = wait_for_the_lock(relation_oid, mode);
	relation = try_relation_open(relation_oid, NoLock);
	if (relation != NULL)
	{
		if (rowbranch_is_enabled_table(relation_oid) && !shows_the_columns(GetActiveSnapshot(), relation))
		{
			if (IsolationUsesXactSnapshot())
				ereport(ERROR,
						(errcode(ERRCODE_T_R_SERIALIZATION_FAILURE),
						 errmsg("could not serialize access to \"%s\" due to a concurrent ALTER TABLE", RelationGetRelationName(relation))));
			is_changed = true;
		}
		relation_close(relation, NoLock);
	}
	if (is_changed)
		snapshot_is_outdated = true;
	PG_RETURN_BOOL(relation != NULL);
}

Datum
rowbranch_snapshot_is_outdated(PG_FUNCTION_ARGS)
{
	rowbranch_only_the_extension_body("snapshot_is_outdated");
	PG_RETURN_BOOL(snapshot_is_outdated);
}

Datum
rowbranch_has_rows_of(PG_FUNCTION_ARGS)
{
	rowbranch_only_the_extension_body("has_rows_of");
	PG_RETURN_BOOL(has_rows(PG_GETARG_OID(0), PG_GETARG_INT32(1), NULL));
}

Datum
rowbranch_delete_rows_of(PG_FUNCTION_ARGS)
{
	Relation	beside;
	bool		leaves_some = PG_GETARG_BOOL(2);
	AttrNumber	died_xid;
	Oid			index_by_layer;
	ScanKeyData in_the_layer;
	SysScanDesc scan;
	HeapTuple	row;
	bool		is_null;

	rowbranch_only_the_extension_body("delete_rows_of");
	rowbranch_require_relation(PG_GETARG_OID(0));
	beside = table_open(PG_GETARG_OID(0), RowExclusiveLock);
	died_xid = get_attnum(RelationGetRelid(beside), "rb_died_xid");
	index_by_layer = index_by_layer_of(beside);
	rowbranch_require_storage_table(RelationGetRelid(beside), ANY_TABLE, COLUMN_OF_THE_LAYER | (leaves_some ? COLUMNS_OF_A_DEATH : NO_FIXED_COLUMN));
	ScanKeyInit(&in_the_layer, get_attnum(RelationGetRelid(beside), "rb_layer"), BTEqualStrategyNumber, F_INT4EQ, PG_GETARG_DATUM(1));
	scan = systable_beginscan(beside, index_by_layer, OidIsValid(index_by_layer), GetActiveSnapshot(), 1, &in_the_layer);
	while (HeapTupleIsValid(row = systable_getnext(scan)))
	{
		CHECK_FOR_INTERRUPTS();
		if (leaves_some && FullTransactionIdEquals(DatumGetFullTransactionId(heap_getattr(row, died_xid, RelationGetDescr(beside), &is_null)), GetTopFullTransactionId()))
			continue;
		if (rowbranch_is_getting_values(RelationGetRelid(beside)))
			rowbranch_refuse_a_write_while_values_are_given();
		rowbranch_refuse_a_write_inside_a_rewrite(RelationGetRelid(beside));
		if (died_xid == InvalidAttrNumber)
			simple_table_tuple_delete(beside, &row->t_self, GetActiveSnapshot());
		else
			(void) rowbranch_delete_record(beside, &row->t_self, GetActiveSnapshot());
	}
	systable_endscan(scan);
	table_close(beside, NoLock);
	PG_RETURN_VOID();
}

Datum
rowbranch_has_rows_died_after(PG_FUNCTION_ARGS)
{
	RowbranchPin pin = {.seq = PG_GETARG_INT64(2),.xid = PG_GETARG_FULLTRANSACTIONID(3)};

	rowbranch_only_the_extension_body("has_rows_died_after");
	pin.snapshot = PointerGetDatum(PG_DETOAST_DATUM(PG_GETARG_DATUM(4)));
	PG_RETURN_BOOL(has_rows(PG_GETARG_OID(0), PG_GETARG_INT32(1), &pin));
}

Datum
rowbranch_rows_as(PG_FUNCTION_ARGS)
{
	ReturnSetInfo *rsinfo = (ReturnSetInfo *) fcinfo->resultinfo;
	int			settings_level = NewGUCNestLevel();
	TupleDesc	returned;

	rowbranch_only_the_extension_body("rows_as");
	if (PG_ARGISNULL(0) || PG_ARGISNULL(1) || PG_ARGISNULL(3) || PG_ARGISNULL(4) || PG_ARGISNULL(5) || PG_ARGISNULL(6))
		ereport(ERROR,
				(errcode(ERRCODE_NULL_VALUE_NOT_ALLOWED),
				 errmsg("rowbranch.rows_as() takes a role, a statement, whether it only reads, whether its writes are checked against the foreign keys later and whether it reads past the policies and past the rights of the role, not NULL")));
	InitMaterializedSRF(fcinfo, MAT_SRF_USE_EXPECTED_DESC);
	rowbranch_writes_are_copies = PG_GETARG_BOOL(4);
	PG_TRY();
	{
		returned = run_as(PG_GETARG_OID(0), text_to_cstring(PG_GETARG_TEXT_PP(1)), PG_ARGISNULL(2) ? NULL : text_to_cstring(PG_GETARG_TEXT_PP(2)),
						  PG_GETARG_BOOL(3), table_reads_asked_for(PG_GETARG_BOOL(5), PG_GETARG_BOOL(6)), rsinfo->setResult, rsinfo->econtext->ecxt_per_query_memory,
						  PG_ARGISNULL(7) ? NULL : text_to_cstring(PG_GETARG_TEXT_PP(7)));
	}
	PG_FINALLY();
	{
		rowbranch_writes_are_copies = false;
	}
	PG_END_TRY();
	refuse_other_columns(returned, rsinfo->setDesc);
	AtEOXact_GUC(false, settings_level);
	return (Datum) 0;
}

Datum
rowbranch_keep_rows(PG_FUNCTION_ARGS)
{
	int			settings_level;
	KeptRows   *kept;

	rowbranch_only_the_extension_body("keep_rows");
	settings_level = NewGUCNestLevel();
	kept = new_kept_rows();
	kept->columns = run_as(PG_GETARG_OID(0), text_to_cstring(PG_GETARG_TEXT_PP(1)), text_to_cstring(PG_GETARG_TEXT_PP(2)), PG_GETARG_BOOL(5),
						   table_reads_asked_for(PG_GETARG_BOOL(3), PG_GETARG_BOOL(4)), kept->rows, kept->context, NULL);
	AtEOXact_GUC(false, settings_level);
	remember_kept_rows(kept);
	PG_RETURN_TEXT_P(cstring_to_text(kept->name));
}

Datum
rowbranch_is_policed(PG_FUNCTION_ARGS)
{
	PG_RETURN_BOOL(check_enable_rls(PG_GETARG_OID(0), PG_GETARG_OID(1), true) == RLS_ENABLED);
}

static char *
body_name_of(FunctionCallInfo fcinfo)
{
	return psprintf("%s_body", get_func_name(fcinfo->flinfo->fn_oid));
}

static bool
merges(const char *body_name)
{
	return strcmp(body_name, "merge_body") == 0 || strcmp(body_name, "merge_from_body") == 0;
}

static bool
shows_the_columns(Snapshot snapshot, Relation table)
{
	TupleDesc	columns = RelationGetDescr(table);
	Relation	attributes = table_open(AttributeRelationId, AccessShareLock);
	ScanKeyData of_the_table[2];
	SysScanDesc scan;
	HeapTuple	attribute;
	int			columns_shown = 0;

	ScanKeyInit(&of_the_table[0], Anum_pg_attribute_attrelid, BTEqualStrategyNumber, F_OIDEQ, ObjectIdGetDatum(RelationGetRelid(table)));
	ScanKeyInit(&of_the_table[1], Anum_pg_attribute_attnum, BTGreaterStrategyNumber, F_INT2GT, Int16GetDatum(0));
	scan = systable_beginscan(attributes, AttributeRelidNumIndexId, true, snapshot, 2, of_the_table);
	while (HeapTupleIsValid(attribute = systable_getnext(scan)))
	{
		Form_pg_attribute shown = (Form_pg_attribute) GETSTRUCT(attribute);

		if (strcmp(NameStr(shown->attname), NameStr(TupleDescAttr(columns, shown->attnum - 1)->attname)) == 0)
			columns_shown++;
	}
	systable_endscan(scan);
	table_close(attributes, AccessShareLock);
	return columns_shown == columns->natts;
}

static bool
wait_for_the_lock(Oid relation_oid, LOCKMODE mode)
{
	if (ConditionalLockRelationOid(relation_oid, mode))
		return is_repacked_since(GetActiveSnapshot(), relation_oid);
	LockRelationOid(relation_oid, mode);
	return !reads_for_a_statement || is_altered_since(GetActiveSnapshot(), relation_oid);
}

static bool
is_repacked_since(Snapshot snapshot, Oid relation_oid)
{
#if PG_VERSION_NUM >= 190000
	return !IsolationUsesXactSnapshot() && is_altered_since(snapshot, relation_oid);
#else
	return false;
#endif
}

static bool
is_altered_since(Snapshot snapshot, Oid relation_oid)
{
	HeapTuple	relation = SearchSysCache1(RELOID, ObjectIdGetDatum(relation_oid));
	TransactionId writer;
	bool		is_altered = true;

	if (HeapTupleIsValid(relation))
	{
		writer = HeapTupleHeaderGetXmin(relation->t_data);
		is_altered = TransactionIdIsNormal(writer) && !TransactionIdIsCurrentTransactionId(writer) && XidInMVCCSnapshot(writer, snapshot);
		ReleaseSysCache(relation);
	}
	return is_altered;
}

static bool
has_rows(Oid relation_oid, int32 layer_id, const RowbranchPin *died_after)
{
	bool		is_changed = wait_for_the_lock(relation_oid, AccessShareLock);
	Relation	relation = try_relation_open(relation_oid, NoLock);
	Oid			index_by_layer = InvalidOid;
	ScanKeyData in_the_layer;
	bool		is_found;

	if (is_changed)
		snapshot_is_outdated = true;
	if (relation == NULL)
		return false;
	rowbranch_require_storage_table(relation_oid, ANY_TABLE, (layer_id != 0 ? COLUMN_OF_THE_LAYER : NO_FIXED_COLUMN) | (died_after != NULL ? COLUMNS_OF_A_DEATH : NO_FIXED_COLUMN));
	if (layer_id != 0)
	{
		index_by_layer = index_by_layer_of(relation);
		ScanKeyInit(&in_the_layer, get_attnum(relation_oid, "rb_layer"), BTEqualStrategyNumber, F_INT4EQ, Int32GetDatum(layer_id));
	}
	is_found = finds_a_row(relation, is_changed && !IsolationUsesXactSnapshot() ? GetLatestSnapshot() : GetActiveSnapshot(), index_by_layer, layer_id != 0 ? &in_the_layer : NULL, died_after);
	if (!is_found && died_after == NULL && finds_a_row(relation, GetLatestSnapshot(), index_by_layer, layer_id != 0 ? &in_the_layer : NULL, NULL))
		rowbranch_refuse_snapshot_older_than_the_mark(GetActiveSnapshot(), rowbranch_table_of_the_layer(relation));
	relation_close(relation, AccessShareLock);
	return is_found;
}

bool
rowbranch_has_a_row_of(Relation layer, int32 layer_id)
{
	ScanKeyData in_the_layer;
	SysScanDesc scan;
	bool		is_found;

	ScanKeyInit(&in_the_layer, get_attnum(RelationGetRelid(layer), "rb_layer"), BTEqualStrategyNumber, F_INT4EQ, Int32GetDatum(layer_id));
	scan = systable_beginscan(layer, index_by_layer_of(layer), true, SnapshotSelf, 1, &in_the_layer);
	is_found = HeapTupleIsValid(systable_getnext(scan));
	systable_endscan(scan);
	return is_found;
}

static bool
finds_a_row(Relation relation, Snapshot snapshot, Oid index_by_layer, ScanKey in_the_layer, const RowbranchPin *died_after)
{
	AttrNumber	died_seq = get_attnum(RelationGetRelid(relation), "rb_died_seq");
	AttrNumber	died_xid = get_attnum(RelationGetRelid(relation), "rb_died_xid");
	SysScanDesc scan;
	HeapTuple	row;
	bool		is_found = false;

	PushActiveSnapshot(snapshot);
	scan = systable_beginscan(relation, index_by_layer, OidIsValid(index_by_layer), GetActiveSnapshot(), in_the_layer != NULL ? 1 : 0, in_the_layer);
	while (!is_found && HeapTupleIsValid(row = systable_getnext(scan)))
	{
		CHECK_FOR_INTERRUPTS();
		is_found = died_after == NULL || is_after_the_pin(row, RelationGetDescr(relation), died_seq, died_xid, died_after);
	}
	systable_endscan(scan);
	PopActiveSnapshot();
	return is_found;
}

static Oid
index_by_layer_of(Relation relation)
{
	Oid			index_by_layer = RelationGetPrimaryKeyIndex(relation, false);

	if (OidIsValid(index_by_layer))
		return index_by_layer;
	return get_relname_relid(psprintf("%s_key", RelationGetRelationName(relation)), RelationGetNamespace(relation));
}

static bool
is_after_the_pin(HeapTuple record, TupleDesc columns, AttrNumber stamp_seq, AttrNumber stamp_xid, const RowbranchPin *pin)
{
	bool		is_null;
	Datum		xid;

	if (DatumGetInt64(heap_getattr(record, stamp_seq, columns, &is_null)) > pin->seq)
		return true;
	xid = heap_getattr(record, stamp_xid, columns, &is_null);
	return !FullTransactionIdEquals(DatumGetFullTransactionId(xid), pin->xid) &&
		!DatumGetBool(DirectFunctionCall2(pg_visible_in_snapshot, xid, pin->snapshot));
}

bool
rowbranch_is_in_a_merge_or_a_resolve(void)
{
	return merge_is_under_way;
}

uint64
rowbranch_rows_kept_so_far(void)
{
	return kept_rows_named;
}

void
rowbranch_drop_rows_kept_after(uint64 number)
{
	dlist_mutable_iter each;

	dlist_foreach_modify(each, &kept_rows)
	{
		KeptRows   *kept = dlist_container(KeptRows, node, each.cur);

		if (kept->number > number)
		{
			tuplestore_end(kept->rows);
			MemoryContextDelete(kept->context);
		}
	}
}

KeptRows *
rowbranch_keep_children(Oid table_oid)
{
	KeptRows   *children = new_kept_rows();
	MemoryContext caller_context = MemoryContextSwitchTo(children->context);

	children->columns = CreateTemplateTupleDesc(1);
	TupleDescInitEntry(children->columns, 1, "rb_child", get_rel_type_id(table_oid), -1, 0);
	TupleDescFinalize(children->columns);
	MemoryContextSwitchTo(caller_context);
	remember_kept_rows(children);
	return children;
}

void
rowbranch_keep_child(KeptRows *children, Datum child)
{
	bool		is_null = false;

	tuplestore_putvalues(children->rows, children->columns, &child, &is_null);
}

const char *
rowbranch_name_of_kept_rows(KeptRows *kept)
{
	return kept->name;
}

static void
refuse_other_columns(TupleDesc returned, TupleDesc named)
{
	bool		same = returned->natts == named->natts;

	for (int column = 0; same && column < named->natts; column++)
		same = TupleDescAttr(returned, column)->atttypid == TupleDescAttr(named, column)->atttypid;
	if (!same)
		ereport(ERROR,
				(errcode(ERRCODE_DATATYPE_MISMATCH),
				 errmsg("the statement returns other columns than its caller names")));
}

static KeptRows *
new_kept_rows(void)
{
	MemoryContext context = AllocSetContextCreate(CurTransactionContext, "rows kept by pg_rowbranch", ALLOCSET_DEFAULT_SIZES);
	MemoryContext context_of_the_call = MemoryContextSwitchTo(context);
	ResourceOwner owner_of_the_call = CurrentResourceOwner;
	KeptRows   *kept = palloc0(sizeof(KeptRows));

	kept->context = context;
	kept->number = ++kept_rows_named;
	kept->name = psprintf("rb_kept_" UINT64_FORMAT, kept->number);
	CurrentResourceOwner = CurTransactionResourceOwner;
	kept->rows = tuplestore_begin_heap(false, false, work_mem);
	CurrentResourceOwner = owner_of_the_call;
	MemoryContextSwitchTo(context_of_the_call);
	return kept;
}

static void
remember_kept_rows(KeptRows *kept)
{
	MemoryContextCallback *at_the_end = MemoryContextAllocZero(kept->context, sizeof(MemoryContextCallback));

	dlist_push_tail(&kept_rows, &kept->node);
	at_the_end->func = forget_kept_rows;
	at_the_end->arg = kept;
	MemoryContextRegisterResetCallback(kept->context, at_the_end);
}

static void
forget_kept_rows(void *kept)
{
	dlist_delete(&((KeptRows *) kept)->node);
}

static TableReads
table_reads_asked_for(bool past_policies, bool past_rights)
{
	if (past_rights)
		return READS_PAST_RIGHTS;
	return past_policies ? READS_PAST_POLICIES : READS_AS_THE_ROLE;
}

static TupleDesc
run_as(Oid running_role, const char *statement, const char *path_to_run_under, bool read_only, TableReads table_reads, Tuplestorestate *into, MemoryContext into_context,
	   const char *way_on)
{
	RowsReceiver receiver = {.pub = {.receiveSlot = put_row,.rStartup = note_columns,.rShutdown = nothing_to_end,.rDestroy = nothing_to_end,.mydest = DestTuplestore},
	.into = into,.into_context = into_context};
	SPIExecuteOptions options = {.read_only = read_only,.dest = &receiver.pub};
	DestReceiver *destination_in_the_caller = rowbranch_destination_of_a_merge;
	Oid			owner;
	int			owner_security_context;

	GetUserIdAndSecContext(&owner, &owner_security_context);
	rowbranch_mark_next_statement_own(true, path_to_run_under, running_role, table_reads);
	if (merge_is_under_way)
		rowbranch_destination_of_a_merge = &receiver.pub;
	PG_TRY();
	{
		run_and_tell_the_way_on(statement, &options, way_on);
	}
	PG_FINALLY();
	{
		rowbranch_mark_next_statement_own(false, NULL, InvalidOid, READS_AS_THE_ROLE);
		rowbranch_destination_of_a_merge = destination_in_the_caller;
		SetUserIdAndSecContext(owner, owner_security_context);
	}
	PG_END_TRY();
	return receiver.columns;
}

static void
run_and_tell_the_way_on(const char *statement, SPIExecuteOptions *options, const char *way_on)
{
	MemoryContext caller_context = CurrentMemoryContext;
	bool		not_written_in_the_caller = rows_were_not_written;

	rows_were_not_written = false;
	PG_TRY();
	{
		SPI_connect();
		name_kept_rows();
		if (SPI_execute_extended(statement, options) != SPI_OK_SELECT)
			ereport(ERROR,
					(errcode(ERRCODE_SYNTAX_ERROR),
					 errmsg("\"%s\" is not a SELECT statement", statement)));
		SPI_finish();
		rows_were_not_written = not_written_in_the_caller;
	}
	PG_CATCH();
	{
		ErrorData  *raised;

		if (way_on != NULL && rows_were_not_written)
			way_on = "The merge did not write every row: another transaction changed some while it waited, or a rule of the table kept them out. After a wait, call it again.";
		rows_were_not_written = not_written_in_the_caller;
		if (ERRCODE_TO_CATEGORY(geterrcode()) != ERRCODE_INTEGRITY_CONSTRAINT_VIOLATION)
			PG_RE_THROW();
		MemoryContextSwitchTo(caller_context);
		raised = CopyErrorData();
		FlushErrorState();
		leave_the_statement_out(raised, statement, way_on);
		ReThrowError(raised);
	}
	PG_END_TRY();
}

Datum
rowbranch_note_rows_not_written(PG_FUNCTION_ARGS)
{
	rows_were_not_written = PG_GETARG_INT64(1) != PG_GETARG_INT64(0);
	PG_RETURN_INT64(PG_GETARG_INT64(1));
}

static void
leave_the_statement_out(ErrorData *raised, const char *statement, const char *way_on)
{
	const char *found = raised->context == NULL ? NULL : strstr(raised->context, statement);
	const char *line = found;
	const char *next_line;
	const char *raised_in_taken_value;

	if (found == NULL)
		return;
	while (line > raised->context && line[-1] != '\n')
		line--;
	raised_in_taken_value = strstr(raised->context, "rowbranch.taken_value(");
	if ((raised->sqlerrcode == ERRCODE_UNIQUE_VIOLATION || raised->sqlerrcode == ERRCODE_EXCLUSION_VIOLATION) && way_on != NULL &&
		(line == raised->context || (raised_in_taken_value != NULL && raised_in_taken_value < line && strchr(raised->context, '\n') + 1 == line)))
		raised->hint = pstrdup(way_on);
	next_line = strchr(found + strlen(statement), '\n');
	raised->context = psprintf("%.*s%s", (int) (line - raised->context), raised->context, next_line == NULL ? "" : next_line + 1);
}

static void
name_kept_rows(void)
{
	dlist_iter	each;

	dlist_foreach(each, &kept_rows)
	{
		KeptRows   *kept = dlist_container(KeptRows, node, each.cur);
		EphemeralNamedRelation named = palloc0(sizeof(EphemeralNamedRelationData));

		named->md.name = kept->name;
		named->md.reliddesc = InvalidOid;
		named->md.tupdesc = kept->columns;
		named->md.enrtype = ENR_NAMED_TUPLESTORE;
		named->md.enrtuples = -1;
		named->reldata = kept->rows;
		if (SPI_register_relation(named) != SPI_OK_REL_REGISTER)
			elog(ERROR, "could not name the kept rows \"%s\" for a statement", kept->name);
	}
}

static void
note_columns(DestReceiver *self, int operation, TupleDesc columns)
{
	RowsReceiver *receiver = (RowsReceiver *) self;
	MemoryContext context_of_the_run = MemoryContextSwitchTo(receiver->into_context);

	receiver->columns = CreateTupleDescCopy(columns);
	MemoryContextSwitchTo(context_of_the_run);
}

static bool
put_row(TupleTableSlot *row, DestReceiver *self)
{
	tuplestore_puttupleslot(((RowsReceiver *) self)->into, row);
	return true;
}

static void
nothing_to_end(DestReceiver *self)
{
}
