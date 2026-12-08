#include "postgres.h"

#include "catalog/pg_attribute.h"
#include "executor/spi.h"
#include "fmgr.h"
#include "miscadmin.h"
#include "utils/builtins.h"
#include "utils/datum.h"
#include "utils/guc.h"
#include "utils/lsyscache.h"
#include "utils/rel.h"

#include "alter.h"
#include "dead_nulls.h"

typedef struct StandIn
{
	bool		isnull;
	Datum		value;
} StandIn;

typedef struct StorageUser
{
	Oid			userid;
	int			sec_context;
	int			nestlevel;
} StorageUser;

PG_FUNCTION_INFO_V1(rowbranch_stand_in);

static char *stored_value_sql(Oid data, const char *column);
static bool has_dead_null(Oid relid, const char *column);
static void fill_dead_nulls_of(Oid relid, Oid data, const char *column);
static uint64 run_on_storage(const char *sql, bool read_only, long count, int expected);
static void enter_storage_user(StorageUser *saved);
static void leave_storage_user(StorageUser *saved);

void
rowbranch_fill_dead_nulls(Oid data, const char *column)
{
	AttrNumber	attnum = get_attnum(data, column);

	if (attnum == InvalidAttrNumber || get_attgenerated(data, attnum) != '\0')
		return;
	fill_dead_nulls_of(data, data, column);
	fill_dead_nulls_of(base_of(data), data, column);
}

bool
rowbranch_is_unvalidated_not_null(Relation data, const char *column)
{
	TupleDesc	desc = RelationGetDescr(data);

	for (int i = 0; i < desc->natts; i++)
	{
		Form_pg_attribute attr = TupleDescAttr(desc, i);

		if (!attr->attisdropped && strcmp(NameStr(attr->attname), column) == 0)
			return attr->attnotnull && attr->attgenerated == '\0' &&
				TupleDescCompactAttr(desc, i)->attnullability == ATTNULLABLE_INVALID;
	}
	return false;
}

Datum
rowbranch_stand_in(PG_FUNCTION_ARGS)
{
	StandIn    *cached = fcinfo->flinfo->fn_extra;
	Oid			type = get_fn_expr_argtype(fcinfo->flinfo, 0);
	Oid			data = PG_GETARG_OID(1);
	const char *column = NameStr(*PG_GETARG_NAME(2));
	int16		typlen;
	bool		typbyval;

	if (!PG_ARGISNULL(0))
		PG_RETURN_DATUM(PG_GETARG_DATUM(0));
	if (cached == NULL)
	{
		StorageUser saved;
		bool		isnull;
		Datum		value;

		cached = MemoryContextAllocZero(fcinfo->flinfo->fn_mcxt, sizeof(StandIn));
		get_typlenbyval(type, &typlen, &typbyval);
		enter_storage_user(&saved);
		if (SPI_execute(stored_value_sql(data, column), true, 1) != SPI_OK_SELECT)
			elog(ERROR, "could not read a stored value of column \"%s\"", column);
		value = SPI_getbinval(SPI_tuptable->vals[0], SPI_tuptable->tupdesc, 1, &isnull);
		cached->isnull = isnull;
		if (!isnull)
		{
			MemoryContext spi = MemoryContextSwitchTo(fcinfo->flinfo->fn_mcxt);

			cached->value = datumCopy(value, typbyval, typlen);
			MemoryContextSwitchTo(spi);
		}
		leave_storage_user(&saved);
		fcinfo->flinfo->fn_extra = cached;
	}
	if (cached->isnull)
		PG_RETURN_NULL();
	get_typlenbyval(type, &typlen, &typbyval);
	PG_RETURN_DATUM(datumCopy(cached->value, typbyval, typlen));
}

static char *
stored_value_sql(Oid data, const char *column)
{
	const char *quoted = quote_identifier(column);

	return psprintf("SELECT coalesce((SELECT d.%s FROM rowbranch.%s d WHERE d.%s IS NOT NULL LIMIT 1), "
					"(SELECT b.%s FROM rowbranch.%s b WHERE b.%s IS NOT NULL LIMIT 1))",
					quoted, quote_identifier(get_rel_name(data)), quoted,
					quoted, quote_identifier(get_rel_name(base_of(data))), quoted);
}

static bool
has_dead_null(Oid relid, const char *column)
{
	const char *quoted = quote_identifier(column);
	char	   *sql = psprintf("SELECT 1 FROM rowbranch.%s WHERE rb_dead AND %s IS NULL LIMIT 1",
							   quote_identifier(get_rel_name(relid)), quoted);

	return run_on_storage(sql, true, 1, SPI_OK_SELECT) > 0;
}

static void
fill_dead_nulls_of(Oid relid, Oid data, const char *column)
{
	const char *quoted = quote_identifier(column);
	char	   *sql;

	if (get_attnum(relid, column) == InvalidAttrNumber || !has_dead_null(relid, column))
		return;
	sql = psprintf("UPDATE rowbranch.%s t SET %s = s.v FROM (%s) s(v) WHERE t.rb_dead AND t.%s IS NULL AND s.v IS NOT NULL",
				   quote_identifier(get_rel_name(relid)), quoted, stored_value_sql(data, column), quoted);
	run_on_storage(sql, false, 0, SPI_OK_UPDATE);
	CommandCounterIncrement();
}

static uint64
run_on_storage(const char *sql, bool read_only, long count, int expected)
{
	StorageUser saved;
	uint64		processed;

	enter_storage_user(&saved);
	if (SPI_execute(sql, read_only, count) != expected)
		elog(ERROR, "%s failed", sql);
	processed = SPI_processed;
	leave_storage_user(&saved);
	return processed;
}

static void
enter_storage_user(StorageUser *saved)
{
	GetUserIdAndSecContext(&saved->userid, &saved->sec_context);
	SetUserIdAndSecContext(rowbranch_extension_owner(),
						   saved->sec_context | SECURITY_LOCAL_USERID_CHANGE | SECURITY_RESTRICTED_OPERATION);
	saved->nestlevel = NewGUCNestLevel();
	RestrictSearchPath();
	if (SPI_connect() != SPI_OK_CONNECT)
		elog(ERROR, "SPI_connect failed");
}

static void
leave_storage_user(StorageUser *saved)
{
	SPI_finish();
	AtEOXact_GUC(false, saved->nestlevel);
	SetUserIdAndSecContext(saved->userid, saved->sec_context);
}
