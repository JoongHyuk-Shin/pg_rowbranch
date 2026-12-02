#include "postgres.h"

#include <ctype.h>

#include "access/genam.h"
#include "access/htup_details.h"
#include "access/table.h"
#include "catalog/namespace.h"
#include "executor/executor.h"
#include "lib/stringinfo.h"
#include "utils/acl.h"
#include "utils/array.h"
#include "utils/builtins.h"
#include "utils/elog.h"
#include "utils/lsyscache.h"
#include "utils/rel.h"
#include "utils/rls.h"
#include "utils/snapmgr.h"
#include "utils/varlena.h"

#include "errors.h"
#include "writer.h"

typedef struct ValueOutput
{
	Oid			type;
	FmgrInfo	output;
} ValueOutput;

static ExecutorRun_hook_type prev_executor_run_hook = NULL;
static ExecutorFinish_hook_type prev_executor_finish_hook = NULL;

PG_FUNCTION_INFO_V1(rowbranch_value_text);
PG_FUNCTION_INFO_V1(rowbranch_is_key_shown);

static bool are_columns_readable(Oid table, ArrayType *columns, Oid role);
static void run_naming_errors(QueryDesc *queryDesc, ScanDirection direction, uint64 count);
static void finish_naming_errors(QueryDesc *queryDesc);
static void rethrow_named(MemoryContext cxt);
static bool is_storage_error(ErrorData *edata);
static void name_as_user(ErrorData *edata);
static bool names_table_in_detail(ErrorData *edata);
static char *user_index_name(const char *storage_name);
static char *replace_name(const char *text, const char *name, const char *replacement);
static char *replace_trailing_name(const char *text, const char *name, const char *replacement);
static bool is_name_byte(char c);

void
rowbranch_errors_init(void)
{
	prev_executor_run_hook = ExecutorRun_hook;
	ExecutorRun_hook = run_naming_errors;
	prev_executor_finish_hook = ExecutorFinish_hook;
	ExecutorFinish_hook = finish_naming_errors;
}

Datum
rowbranch_value_text(PG_FUNCTION_ARGS)
{
	ValueOutput *cached = fcinfo->flinfo->fn_extra;
	Oid			type = get_fn_expr_argtype(fcinfo->flinfo, 0);

	if (cached == NULL || cached->type != type)
	{
		Oid			output;
		bool		is_varlena;

		if (cached == NULL)
			cached = MemoryContextAlloc(fcinfo->flinfo->fn_mcxt, sizeof(ValueOutput));
		getTypeOutputInfo(type, &output, &is_varlena);
		fmgr_info_cxt(output, &cached->output, fcinfo->flinfo->fn_mcxt);
		cached->type = type;
		fcinfo->flinfo->fn_extra = cached;
	}
	PG_RETURN_TEXT_P(cstring_to_text(OutputFunctionCall(&cached->output, PG_GETARG_DATUM(0))));
}

Datum
rowbranch_is_key_shown(PG_FUNCTION_ARGS)
{
	Oid			stored = PG_GETARG_OID(0);
	Oid			table = rowbranch_user_rel_of(stored);
	Oid			role = PG_ARGISNULL(2) ? rowbranch_writing_role_oid() : PG_GETARG_OID(2);

	if (!OidIsValid(table))
		table = stored;
	if (check_enable_rls(stored, role, true) == RLS_ENABLED)
		PG_RETURN_BOOL(false);
	PG_RETURN_BOOL(pg_class_aclcheck(table, role, ACL_SELECT) == ACLCHECK_OK ||
				   are_columns_readable(table, PG_GETARG_ARRAYTYPE_P(1), role));
}

static bool
are_columns_readable(Oid table, ArrayType *columns, Oid role)
{
	Datum	   *names;
	int			count;

	deconstruct_array_builtin(columns, TEXTOID, &names, NULL, &count);
	for (int i = 0; i < count; i++)
	{
		List	   *name = textToQualifiedNameList(DatumGetTextPP(names[i]));
		AttrNumber	attnum = get_attnum(table, strVal(linitial(name)));

		if (attnum == InvalidAttrNumber || pg_attribute_aclcheck(table, attnum, role, ACL_SELECT) != ACLCHECK_OK)
			return false;
	}
	return true;
}

static void
run_naming_errors(QueryDesc *queryDesc, ScanDirection direction, uint64 count)
{
	MemoryContext cxt = CurrentMemoryContext;

	PG_TRY();
	{
		if (prev_executor_run_hook)
			prev_executor_run_hook(queryDesc, direction, count);
		else
			standard_ExecutorRun(queryDesc, direction, count);
	}
	PG_CATCH();
	{
		rethrow_named(cxt);
	}
	PG_END_TRY();
}

static void
finish_naming_errors(QueryDesc *queryDesc)
{
	MemoryContext cxt = CurrentMemoryContext;

	PG_TRY();
	{
		if (prev_executor_finish_hook)
			prev_executor_finish_hook(queryDesc);
		else
			standard_ExecutorFinish(queryDesc);
	}
	PG_CATCH();
	{
		rethrow_named(cxt);
	}
	PG_END_TRY();
}

static void
rethrow_named(MemoryContext cxt)
{
	MemoryContext errcxt;
	ErrorData  *edata;

	if (ERRCODE_TO_CATEGORY(geterrcode()) != ERRCODE_INTEGRITY_CONSTRAINT_VIOLATION)
		PG_RE_THROW();
	errcxt = MemoryContextSwitchTo(cxt);
	edata = CopyErrorData();
	if (!is_storage_error(edata))
	{
		FreeErrorData(edata);
		MemoryContextSwitchTo(errcxt);
		PG_RE_THROW();
	}
	FlushErrorState();
	name_as_user(edata);
	ReThrowError(edata);
}

static bool
is_storage_error(ErrorData *edata)
{
	return edata->schema_name != NULL && strcmp(edata->schema_name, "rowbranch") == 0 &&
		edata->table_name != NULL && edata->table_name[0] != '\0';
}

static void
name_as_user(ErrorData *edata)
{
	Oid			data = get_relname_relid(edata->table_name, get_namespace_oid("rowbranch", true));
	Oid			view = OidIsValid(data) ? rowbranch_user_rel_of(data) : InvalidOid;
	char	   *table;

	if (!OidIsValid(view))
		return;
	table = get_rel_name(view);
	edata->message = replace_name(edata->message, edata->table_name, table);
	if (names_table_in_detail(edata))
		edata->detail = replace_trailing_name(edata->detail, edata->table_name, table);
	if (edata->constraint_name != NULL &&
		(edata->sqlerrcode == ERRCODE_UNIQUE_VIOLATION || edata->sqlerrcode == ERRCODE_EXCLUSION_VIOLATION))
	{
		char	   *constraint = user_index_name(edata->constraint_name);

		edata->message = replace_name(edata->message, edata->constraint_name, constraint);
		edata->constraint_name = constraint;
	}
	edata->schema_name = get_namespace_name(get_rel_namespace(view));
	edata->table_name = table;
}

static bool
names_table_in_detail(ErrorData *edata)
{
	return edata->sqlerrcode == ERRCODE_FOREIGN_KEY_VIOLATION || edata->sqlerrcode == ERRCODE_RESTRICT_VIOLATION;
}

Oid
rowbranch_user_rel_of(Oid data)
{
	Relation	enabled = table_open(get_relname_relid("enabled", get_namespace_oid("rowbranch", false)), AccessShareLock);
	TupleDesc	desc = RelationGetDescr(enabled);
	AttrNumber	data_rel = get_attnum(RelationGetRelid(enabled), "data_rel");
	AttrNumber	user_rel = get_attnum(RelationGetRelid(enabled), "user_rel");
	Snapshot	snapshot = RegisterSnapshot(GetLatestSnapshot());
	SysScanDesc scan = systable_beginscan(enabled, InvalidOid, false, snapshot, 0, NULL);
	Oid			view = InvalidOid;
	HeapTuple	tuple;
	bool		isnull;

	while (HeapTupleIsValid(tuple = systable_getnext(scan)))
		if (DatumGetObjectId(heap_getattr(tuple, data_rel, desc, &isnull)) == data)
			view = DatumGetObjectId(heap_getattr(tuple, user_rel, desc, &isnull));
	systable_endscan(scan);
	UnregisterSnapshot(snapshot);
	table_close(enabled, NoLock);
	return view;
}

static char *
user_index_name(const char *storage_name)
{
	Relation	names = table_open(get_relname_relid("index_names", get_namespace_oid("rowbranch", false)), AccessShareLock);
	TupleDesc	desc = RelationGetDescr(names);
	AttrNumber	storage_col = get_attnum(RelationGetRelid(names), "storage_name");
	AttrNumber	user_col = get_attnum(RelationGetRelid(names), "user_name");
	Snapshot	snapshot = RegisterSnapshot(GetLatestSnapshot());
	SysScanDesc scan = systable_beginscan(names, InvalidOid, false, snapshot, 0, NULL);
	char	   *user_name = pstrdup(storage_name);
	HeapTuple	tuple;
	bool		isnull;

	while (HeapTupleIsValid(tuple = systable_getnext(scan)))
		if (strcmp(NameStr(*DatumGetName(heap_getattr(tuple, storage_col, desc, &isnull))), storage_name) == 0)
			user_name = pstrdup(NameStr(*DatumGetName(heap_getattr(tuple, user_col, desc, &isnull))));
	systable_endscan(scan);
	UnregisterSnapshot(snapshot);
	table_close(names, NoLock);
	return user_name;
}

static char *
replace_name(const char *text, const char *name, const char *replacement)
{
	size_t		length = strlen(name);
	const char *at = text;
	const char *hit;
	StringInfoData replaced;

	if (text == NULL || length == 0)
		return (char *) text;
	initStringInfo(&replaced);
	while ((hit = strstr(at, name)) != NULL)
	{
		bool		is_token = (hit == text || !is_name_byte(hit[-1])) && !is_name_byte(hit[length]);

		appendBinaryStringInfo(&replaced, at, hit - at);
		appendStringInfoString(&replaced, is_token ? replacement : name);
		at = hit + length;
	}
	appendStringInfoString(&replaced, at);
	return replaced.data;
}

static char *
replace_trailing_name(const char *text, const char *name, const char *replacement)
{
	size_t		length = strlen(name);
	const char *hit;
	const char *rest;

	if (text == NULL || length == 0)
		return (char *) text;
	for (hit = strstr(text, name); hit != NULL; hit = strstr(hit + 1, name))
	{
		if (hit != text && is_name_byte(hit[-1]))
			continue;
		for (rest = hit + length; *rest != '\0' && !is_name_byte(*rest); rest++)
			;
		if (*rest == '\0')
			return psprintf("%.*s%s%s", (int) (hit - text), text, replacement, hit + length);
	}
	return (char *) text;
}

static bool
is_name_byte(char c)
{
	return IS_HIGHBIT_SET(c) || isalnum((unsigned char) c) || c == '_' || c == '$';
}
