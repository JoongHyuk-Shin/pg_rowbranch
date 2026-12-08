#include "postgres.h"

#include "access/xact.h"
#include "catalog/namespace.h"
#include "catalog/pg_class.h"
#include "catalog/pg_type_d.h"
#include "commands/trigger.h"
#include "fmgr.h"
#include "parser/parsetree.h"
#include "storage/lmgr.h"
#include "tcop/pquery.h"
#include "utils/array.h"
#include "utils/lsyscache.h"
#include "utils/memutils.h"
#include "utils/rel.h"
#include "utils/snapmgr.h"

#include "alter.h"
#include "restore.h"
#include "upsert.h"

#define RESTORE_LOCK 1

PG_FUNCTION_INFO_V1(rowbranch_configuration_loaded);

static List *pending_objects = NIL;
static bool is_configuration_loaded = false;

static void restore_xact_callback(XactEvent event, void *arg);
static void remember_restored(RestoredObject restored);
static void sync_enabled_tables(void);
static bool is_loaded_by_client(Relation configuration);
static List *enabled_tables(void);
static RestoredObject restored_trigger(CreateTrigStmt *stmt);
static Oid	storage_table(RangeVar *relation);
static bool adds_index_constraint(AlterTableStmt *stmt);
static bool adds_temporal_key(AlterTableStmt *stmt);
static RangeVar *commented_table(CommentStmt *stmt);
static void lock_restored(Oid data, LOCKMODE lockmode);
static void sync_restored(Oid data, Oid view);
static Oid	view_of(Oid data);

void
rowbranch_restore_init(void)
{
	RegisterXactCallback(restore_xact_callback, NULL);
}

Datum
rowbranch_configuration_loaded(PG_FUNCTION_ARGS)
{
	TriggerData *trigdata = (TriggerData *) fcinfo->context;

	if (!CALLED_AS_TRIGGER(fcinfo))
		elog(ERROR, "rowbranch_configuration_loaded must be called as a trigger");
	is_configuration_loaded |= is_loaded_by_client(trigdata->tg_relation);
	return PointerGetDatum(NULL);
}

RestoredObject
rowbranch_restore_begin(Node *stmt, ProcessUtilityContext context)
{
	RestoredObject restored = {InvalidOid, InvalidOid, false};

	if (stmt != NULL && IsA(stmt, AlterTableStmt) && adds_temporal_key((AlterTableStmt *) stmt) &&
		OidIsValid(storage_table(((AlterTableStmt *) stmt)->relation)))
		ereport(ERROR,
				(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
				 errmsg("a primary key or unique constraint WITHOUT OVERLAPS cannot be added to storage table \"%s\"",
						((AlterTableStmt *) stmt)->relation->relname),
				 errdetail("A branched table cannot have a key WITHOUT OVERLAPS.")));
	if (context != PROCESS_UTILITY_TOPLEVEL || stmt == NULL)
		return restored;
	if (IsA(stmt, CreateTrigStmt))
		restored = restored_trigger((CreateTrigStmt *) stmt);
	else if (IsA(stmt, AlterTableStmt) && adds_index_constraint((AlterTableStmt *) stmt))
		restored.data = storage_table(((AlterTableStmt *) stmt)->relation);
	else if (IsA(stmt, CommentStmt) && ((CommentStmt *) stmt)->objtype == OBJECT_TABCONSTRAINT)
		restored.data = storage_table(commented_table((CommentStmt *) stmt));
	else if (IsA(stmt, IndexStmt) && !((IndexStmt *) stmt)->concurrent)
	{
		restored.data = storage_table(((IndexStmt *) stmt)->relation);
		restored.is_index = true;
	}
	if (OidIsValid(restored.data))
		lock_restored(restored.data, restored.is_index ? AccessShareLock : AccessExclusiveLock);
	return restored;
}

void
rowbranch_restore_end(RestoredObject restored)
{
	if (!OidIsValid(restored.data))
		return;
	if (restored.is_index || IsolationUsesXactSnapshot())
		remember_restored(restored);
	else
		sync_restored(restored.data, restored.view);
}

static void
remember_restored(RestoredObject restored)
{
	MemoryContext caller;
	RestoredObject *pending;

	foreach_ptr(RestoredObject, known, pending_objects)
		if (known->data == restored.data && known->view == restored.view)
			return;
	caller = MemoryContextSwitchTo(TopTransactionContext);
	pending = palloc(sizeof(RestoredObject));
	*pending = restored;
	pending_objects = lappend(pending_objects, pending);
	MemoryContextSwitchTo(caller);
}

static void
restore_xact_callback(XactEvent event, void *arg)
{
	List	   *objects = pending_objects;
	bool		is_loaded = is_configuration_loaded;
	int			isolation = XactIsoLevel;

	pending_objects = NIL;
	is_configuration_loaded = false;
	if ((objects == NIL && !is_loaded) || (event != XACT_EVENT_PRE_COMMIT && event != XACT_EVENT_PRE_PREPARE))
		return;
	XactIsoLevel = XACT_READ_COMMITTED;
	PG_TRY();
	{
		PushActiveSnapshot(GetTransactionSnapshot());
		if (is_loaded)
			sync_enabled_tables();
		else
			foreach_ptr(RestoredObject, restored, objects)
				sync_restored(restored->data, restored->view);
		PopActiveSnapshot();
	}
	PG_FINALLY();
	{
		XactIsoLevel = isolation;
	}
	PG_END_TRY();
}

static void
sync_enabled_tables(void)
{
	List	   *tables;

	LockRelationOid(get_relname_relid("enabled", get_namespace_oid("rowbranch", false)), ShareUpdateExclusiveLock);
	tables = enabled_tables();
	foreach_oid(data, tables)
		lock_restored(data, AccessExclusiveLock);
	foreach_oid(data, tables)
		sync_restored(data, InvalidOid);
}

static bool
is_loaded_by_client(Relation configuration)
{
	PlannedStmt *loading;
	CopyStmt   *copy;

	if (ActivePortal == NULL)
		return false;
	loading = linitial_node(PlannedStmt, ActivePortal->stmts);
	if (loading->commandType == CMD_INSERT)
		return rt_fetch(linitial_int(loading->resultRelations), loading->rtable)->relid == RelationGetRelid(configuration);
	if (loading->commandType != CMD_UTILITY || !IsA(loading->utilityStmt, CopyStmt))
		return false;
	copy = (CopyStmt *) loading->utilityStmt;
	return copy->is_from && RangeVarGetRelid(copy->relation, NoLock, true) == RelationGetRelid(configuration);
}

static List *
enabled_tables(void)
{
	Datum		oids = rowbranch_bookkeeping("SELECT coalesce(array_agg(e.data_rel::pg_catalog.oid ORDER BY e.data_rel::pg_catalog.oid), '{}') "
											 "FROM rowbranch.enabled e", 0, NULL, NULL);
	Datum	   *elements;
	int			count;
	List	   *tables = NIL;

	deconstruct_array_builtin(DatumGetArrayTypeP(oids), OIDOID, &elements, NULL, &count);
	for (int i = 0; i < count; i++)
		tables = lappend_oid(tables, DatumGetObjectId(elements[i]));
	return tables;
}

static RestoredObject
restored_trigger(CreateTrigStmt *stmt)
{
	RestoredObject restored = {InvalidOid, InvalidOid, false};
	const char *function = strVal(llast(stmt->funcname));
	Oid			view;

	if (stmt->replace || strcmp(stmt->trigname, "rowbranch_apply") != 0 || list_length(stmt->funcname) != 2 ||
		strcmp(strVal(linitial(stmt->funcname)), "rowbranch") != 0 || strncmp(function, "apply_", 6) != 0)
		return restored;
	view = RangeVarGetRelid(stmt->relation, NoLock, true);
	if (!OidIsValid(view))
		return restored;
	restored.data = get_relname_relid(psprintf("data_%s", function + 6), get_namespace_oid("rowbranch", true));
	restored.view = view;
	return restored;
}

static Oid
storage_table(RangeVar *relation)
{
	Oid			relid = relation == NULL ? InvalidOid : RangeVarGetRelid(relation, NoLock, true);

	if (!OidIsValid(relid) || get_rel_relkind(relid) != RELKIND_RELATION ||
		get_rel_namespace(relid) != get_namespace_oid("rowbranch", true) ||
		strncmp(get_rel_name(relid), "data_", 5) != 0)
		return InvalidOid;
	return relid;
}

static bool
adds_index_constraint(AlterTableStmt *stmt)
{
	foreach_node(AlterTableCmd, cmd, stmt->cmds)
	{
		ConstrType	contype;

		if (cmd->subtype != AT_AddConstraint)
			continue;
		contype = castNode(Constraint, cmd->def)->contype;
		if (contype == CONSTR_PRIMARY || contype == CONSTR_UNIQUE || contype == CONSTR_EXCLUSION)
			return true;
	}
	return false;
}

static bool
adds_temporal_key(AlterTableStmt *stmt)
{
	foreach_node(AlterTableCmd, cmd, stmt->cmds)
	{
		if (cmd->subtype == AT_AddConstraint && castNode(Constraint, cmd->def)->without_overlaps)
			return true;
	}
	return false;
}

static RangeVar *
commented_table(CommentStmt *stmt)
{
	List	   *names = castNode(List, stmt->object);

	return makeRangeVarFromNameList(list_copy_head(names, list_length(names) - 1));
}

static void
lock_restored(Oid data, LOCKMODE lockmode)
{
	LockDatabaseObject(RelationRelationId, data, RESTORE_LOCK, lockmode);
}

static void
sync_restored(Oid data, Oid view)
{
	Oid			argtypes[2] = {REGCLASSOID, REGCLASSOID};
	Datum		args[2];
	Oid			enabled;

	CommandCounterIncrement();
	enabled = view_of(data);
	if (!OidIsValid(enabled) || (OidIsValid(view) && view != enabled))
		return;
	LockRelationOid(enabled, AccessExclusiveLock);
	if (rowbranch_data_of(enabled) != data)
		return;
	LockRelationOid(data, AccessShareLock);
	args[0] = ObjectIdGetDatum(enabled);
	args[1] = ObjectIdGetDatum(data);
	rowbranch_bookkeeping("SELECT rowbranch.defer_keys($1, $2, '{}', '{}')", 2, argtypes, args);
	rowbranch_bookkeeping("SELECT rowbranch.name_constraints($1, $2)", 2, argtypes, args);
	rowbranch_bookkeeping("SELECT rowbranch.sync_deferred_keys($2)", 2, argtypes, args);
}

static Oid
view_of(Oid data)
{
	Oid			argtypes[1] = {REGCLASSOID};
	Datum		args[1];

	args[0] = ObjectIdGetDatum(data);
	return DatumGetObjectId(rowbranch_bookkeeping("SELECT coalesce((SELECT e.user_rel::pg_catalog.oid FROM rowbranch.enabled e "
												  "WHERE e.data_rel = $1), 0::pg_catalog.oid)", 1, argtypes, args));
}
