#include "postgres.h"

#include "catalog/namespace.h"
#include "catalog/pg_type.h"
#include "executor/spi.h"
#include "fmgr.h"
#include "funcapi.h"
#include "lib/ilist.h"
#include "miscadmin.h"
#include "nodes/makefuncs.h"
#include "parser/parse_func.h"
#include "tcop/dest.h"
#include "utils/builtins.h"
#include "utils/guc.h"
#include "utils/lsyscache.h"
#include "utils/memutils.h"
#include "utils/queryenvironment.h"
#include "utils/resowner.h"
#include "utils/rls.h"
#include "utils/tuplestore.h"

#include "rowbranch.h"

PG_FUNCTION_INFO_V1(rowbranch_call_body);
PG_FUNCTION_INFO_V1(rowbranch_rows_of_body);
PG_FUNCTION_INFO_V1(rowbranch_rows_as);
PG_FUNCTION_INFO_V1(rowbranch_keep_rows);
PG_FUNCTION_INFO_V1(rowbranch_is_policed);

typedef struct KeptRows
{
	dlist_node	node;
	MemoryContext context;
	uint64		number;
	char	   *name;
	TupleDesc	columns;
	Tuplestorestate *rows;
} KeptRows;

typedef struct RowsReceiver
{
	DestReceiver pub;
	Tuplestorestate *into;
	MemoryContext into_context;
	TupleDesc	columns;
} RowsReceiver;

static dlist_head kept_rows = DLIST_STATIC_INIT(kept_rows);
static uint64 kept_rows_named = 0;
static bool merge_is_under_way = false;
DestReceiver *rowbranch_destination_of_a_merge = NULL;

static char *body_name_of(FunctionCallInfo fcinfo);
static bool merges(const char *body_name);
static void drop_rows_kept_after(uint64 number);
static void refuse_other_columns(TupleDesc returned, TupleDesc named);
static KeptRows *new_kept_rows(void);
static void remember_kept_rows(KeptRows *kept);
static void forget_kept_rows(void *kept);
static TupleDesc run_as(Oid running_role, const char *statement, const char *path_to_run_under, bool read_only, bool past_forced_policies, Tuplestorestate *into,
						MemoryContext into_context);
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
	bool		merge_in_the_caller = merge_is_under_way;
	RowsGiven  *given_in_the_caller = rowbranch_rows_given;
	Oid			caller;
	int			caller_security_context;
	FmgrInfo	body;

	(void) get_func_signature(fcinfo->flinfo->fn_oid, &given_types, &declared);
	memcpy(argument_types, given_types, sizeof(Oid) * given);
	argument_types[given] = OIDOID;
	argument_types[given + 1] = TEXTOID;
	GetUserIdAndSecContext(&caller, &caller_security_context);
	SetUserIdAndSecContext(rowbranch_owner_of_the_extension_schema(), caller_security_context | SECURITY_LOCAL_USERID_CHANGE);
	merge_is_under_way = merges(body_name_of(fcinfo));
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
		drop_rows_kept_after(kept_before);
	}
	PG_FINALLY();
	{
		merge_is_under_way = merge_in_the_caller;
		rowbranch_end_giving(given_in_the_caller);
		SetUserIdAndSecContext(caller, caller_security_context);
	}
	PG_END_TRY();
	return returned;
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
	SetUserIdAndSecContext(rowbranch_owner_of_the_extension_schema(), caller_security_context | SECURITY_LOCAL_USERID_CHANGE);
	PG_TRY();
	{
		SPI_connect();
		if (SPI_execute_with_args(call_of_body.data, given + 2, argument_types, arguments, nulls, true, 0) != SPI_OK_SELECT)
			elog(ERROR, "could not run \"%s\"", call_of_body.data);
		refuse_other_columns(SPI_tuptable->tupdesc, rsinfo->setDesc);
		for (uint64 row = 0; row < SPI_processed; row++)
			tuplestore_puttuple(rsinfo->setResult, SPI_tuptable->vals[row]);
		SPI_finish();
	}
	PG_FINALLY();
	{
		SetUserIdAndSecContext(caller, caller_security_context);
	}
	PG_END_TRY();
	return (Datum) 0;
}

Datum
rowbranch_rows_as(PG_FUNCTION_ARGS)
{
	ReturnSetInfo *rsinfo = (ReturnSetInfo *) fcinfo->resultinfo;
	int			settings_level = NewGUCNestLevel();
	TupleDesc	returned;

	if (PG_ARGISNULL(0) || PG_ARGISNULL(1) || PG_ARGISNULL(3) || PG_ARGISNULL(4) || PG_ARGISNULL(5))
		elog(ERROR, "rowbranch.rows_as() takes a role, a statement, whether it only reads, whether its writes are checked against the foreign keys later and whether it reads past the policies forced on an owner");
	InitMaterializedSRF(fcinfo, MAT_SRF_USE_EXPECTED_DESC);
	rowbranch_writes_are_copies = PG_GETARG_BOOL(4);
	PG_TRY();
	{
		returned = run_as(PG_GETARG_OID(0), text_to_cstring(PG_GETARG_TEXT_PP(1)), PG_ARGISNULL(2) ? NULL : text_to_cstring(PG_GETARG_TEXT_PP(2)),
						  PG_GETARG_BOOL(3), PG_GETARG_BOOL(5), rsinfo->setResult, rsinfo->econtext->ecxt_per_query_memory);
	}
	PG_FINALLY();
	{
		rowbranch_writes_are_copies = false;
	}
	PG_END_TRY();
	refuse_other_columns(returned, rsinfo->setDesc);
	AtEOXact_GUC(true, settings_level);
	return (Datum) 0;
}

Datum
rowbranch_keep_rows(PG_FUNCTION_ARGS)
{
	int			settings_level = NewGUCNestLevel();
	KeptRows   *kept = new_kept_rows();

	kept->columns = run_as(PG_GETARG_OID(0), text_to_cstring(PG_GETARG_TEXT_PP(1)), text_to_cstring(PG_GETARG_TEXT_PP(2)), false, PG_GETARG_BOOL(3), kept->rows,
						   kept->context);
	AtEOXact_GUC(true, settings_level);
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

static void
drop_rows_kept_after(uint64 number)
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

static TupleDesc
run_as(Oid running_role, const char *statement, const char *path_to_run_under, bool read_only, bool past_forced_policies, Tuplestorestate *into, MemoryContext into_context)
{
	RowsReceiver receiver = {.pub = {.receiveSlot = put_row,.rStartup = note_columns,.rShutdown = nothing_to_end,.rDestroy = nothing_to_end,.mydest = DestTuplestore},
	.into = into,.into_context = into_context};
	SPIExecuteOptions options = {.read_only = read_only,.dest = &receiver.pub};
	DestReceiver *destination_in_the_caller = rowbranch_destination_of_a_merge;
	Oid			owner;
	int			owner_security_context;

	GetUserIdAndSecContext(&owner, &owner_security_context);
	rowbranch_mark_next_statement_own(true, path_to_run_under, running_role);
	if (past_forced_policies)
		SetUserIdAndSecContext(owner, owner_security_context | SECURITY_NOFORCE_RLS);
	if (merge_is_under_way)
		rowbranch_destination_of_a_merge = &receiver.pub;
	PG_TRY();
	{
		SPI_connect();
		name_kept_rows();
		if (SPI_execute_extended(statement, &options) != SPI_OK_SELECT)
			elog(ERROR, "could not run \"%s\"", statement);
		SPI_finish();
	}
	PG_FINALLY();
	{
		rowbranch_mark_next_statement_own(false, NULL, InvalidOid);
		rowbranch_destination_of_a_merge = destination_in_the_caller;
		SetUserIdAndSecContext(owner, owner_security_context);
	}
	PG_END_TRY();
	return receiver.columns;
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
