#include "postgres.h"

#include "access/htup_details.h"
#include "access/xact.h"
#include "catalog/pg_class.h"
#include "executor/spi.h"
#include "fmgr.h"
#include "miscadmin.h"
#include "storage/lmgr.h"
#include "tcop/utility.h"
#include "utils/acl.h"
#include "utils/builtins.h"
#include "utils/lsyscache.h"
#include "utils/snapmgr.h"
#include "utils/syscache.h"

#include "rowbranch.h"

PG_FUNCTION_INFO_V1(rowbranch_prune);
PG_FUNCTION_INFO_V1(rowbranch_prune_every_table);
PG_FUNCTION_INFO_V1(rowbranch_delete_versions_not_read);

static bool is_there_and_owned(Oid table_oid);
static bool prune(Oid table_oid, Snapshot ahead_of_the_pins, TransactionId seen_by_every_pin, uint64 *deleted);
static List *enabled_tables(void);

Datum
rowbranch_prune(PG_FUNCTION_ARGS)
{
	Oid			table_oid = PG_ARGISNULL(0) ? InvalidOid : PG_GETARG_OID(0);
	uint64		deleted = 0;
	Snapshot	ahead_of_the_pins;
	TransactionId seen_by_every_pin;

	rowbranch_ask_the_bindings_about_a_call("prune");
	PreventCommandIfReadOnly("rowbranch.prune()");
	if (get_rel_name(table_oid) == NULL)
		ereport(ERROR,
				(errcode(ERRCODE_UNDEFINED_TABLE),
				 errmsg("relation with OID %u does not exist", table_oid)));
	if (!object_ownercheck(RelationRelationId, table_oid, GetUserId()))
		aclcheck_error(ACLCHECK_NOT_OWNER, get_relkind_objtype(get_rel_relkind(table_oid)), get_rel_name(table_oid));
	ahead_of_the_pins = rowbranch_snapshot_ahead_of_the_pins(true, &seen_by_every_pin);
	if (!prune(table_oid, ahead_of_the_pins, seen_by_every_pin, &deleted))
		ereport(ERROR,
				(errcode(MAKE_SQLSTATE('R', 'B', '4', '0', '0')),
				 errmsg("table %s is not enabled for branching", DatumGetCString(DirectFunctionCall1(regclassout, ObjectIdGetDatum(table_oid))))));
	UnregisterSnapshot(ahead_of_the_pins);
	PG_RETURN_INT64((int64) deleted);
}

Datum
rowbranch_prune_every_table(PG_FUNCTION_ARGS)
{
	uint64		deleted = 0;
	Snapshot	ahead_of_the_pins;
	TransactionId seen_by_every_pin;

	rowbranch_ask_the_bindings_about_a_call("prune");
	PreventCommandIfReadOnly("rowbranch.prune()");
	ahead_of_the_pins = rowbranch_snapshot_ahead_of_the_pins(true, &seen_by_every_pin);
	foreach_oid(table_oid, enabled_tables())
	{
		if (is_there_and_owned(table_oid))
			(void) prune(table_oid, ahead_of_the_pins, seen_by_every_pin, &deleted);
	}
	UnregisterSnapshot(ahead_of_the_pins);
	PG_RETURN_INT64((int64) deleted);
}

Datum
rowbranch_delete_versions_not_read(PG_FUNCTION_ARGS)
{
	TransactionId seen_by_every_pin;
	Snapshot	ahead_of_the_pins;

	rowbranch_only_the_extension_body("delete_versions_not_read");
	ahead_of_the_pins = rowbranch_snapshot_ahead_of_the_pins(false, &seen_by_every_pin);
	if (ahead_of_the_pins == NULL)
		PG_RETURN_VOID();
	foreach_oid(table_oid, enabled_tables())
	{
		if (!ConditionalLockRelationOid(table_oid, RowExclusiveLock))
			continue;
		if (!rowbranch_is_enabled_table(table_oid) ||
			rowbranch_delete_what_is_not_read(table_oid, ahead_of_the_pins, seen_by_every_pin, false) == 0)
			UnlockRelationOid(table_oid, RowExclusiveLock);
	}
	UnregisterSnapshot(ahead_of_the_pins);
	PG_RETURN_VOID();
}

static bool
is_there_and_owned(Oid table_oid)
{
	HeapTuple	table = SearchSysCache1(RELOID, ObjectIdGetDatum(table_oid));
	Oid			owner;

	if (!HeapTupleIsValid(table))
		return false;
	owner = ((Form_pg_class) GETSTRUCT(table))->relowner;
	ReleaseSysCache(table);
	return has_privs_of_role(GetUserId(), owner);
}

static bool
prune(Oid table_oid, Snapshot ahead_of_the_pins, TransactionId seen_by_every_pin, uint64 *deleted)
{
	LockRelationOid(table_oid, RowExclusiveLock);
	if (!rowbranch_is_enabled_table(table_oid))
		return false;
	*deleted += rowbranch_delete_what_is_not_read(table_oid, ahead_of_the_pins, seen_by_every_pin, true);
	return true;
}

static List *
enabled_tables(void)
{
	MemoryContext caller_context = CurrentMemoryContext;
	List	   *tables = NIL;
	Oid			caller;
	int			caller_security_context;

	GetUserIdAndSecContext(&caller, &caller_security_context);
	SetUserIdAndSecContext(rowbranch_owner_of_the_extension_schema(), caller_security_context | SECURITY_LOCAL_USERID_CHANGE);
	PG_TRY();
	{
		SPI_connect();
		if (SPI_execute("SELECT relid::pg_catalog.oid FROM rowbranch.enabled_tables()", true, 0) != SPI_OK_SELECT)
			elog(ERROR, "could not list the enabled tables");
		for (uint64 row = 0; row < SPI_processed; row++)
		{
			MemoryContext of_the_query = MemoryContextSwitchTo(caller_context);
			bool		is_null;

			tables = lappend_oid(tables, DatumGetObjectId(SPI_getbinval(SPI_tuptable->vals[row], SPI_tuptable->tupdesc, 1, &is_null)));
			MemoryContextSwitchTo(of_the_query);
		}
		SPI_finish();
	}
	PG_FINALLY();
	{
		SetUserIdAndSecContext(caller, caller_security_context);
	}
	PG_END_TRY();
	return tables;
}
