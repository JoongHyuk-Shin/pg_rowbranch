#include "postgres.h"

#include "access/genam.h"
#include "access/htup_details.h"
#include "access/table.h"
#include "access/xact.h"
#include "catalog/dependency.h"
#include "catalog/indexing.h"
#include "catalog/namespace.h"
#include "catalog/objectaccess.h"
#include "catalog/pg_class.h"
#include "catalog/pg_event_trigger.h"
#include "catalog/pg_trigger.h"
#include "commands/event_trigger.h"
#include "miscadmin.h"
#include "tcop/cmdtag.h"
#include "tcop/utility.h"
#include "utils/builtins.h"
#include "utils/fmgroids.h"
#include "utils/guc.h"
#include "utils/lsyscache.h"
#include "utils/snapmgr.h"
#include "utils/syscache.h"

#include "rowbranch.h"

RowbranchStandIn *rowbranch_standing_in = NULL;

static bool is_about_the_storage(Node *statement);
static bool fires_event_triggers(Node *statement);
static bool is_gate_switched_on(void);
static Oid	table_rewritten_into(Oid relation_oid);
static Oid	table_that_loses_its_history(Oid trigger_oid);
static HeapTuple row_of(Oid catalog_oid, Oid index_oid, AttrNumber oid_attnum, Oid object_oid, Snapshot snapshot);

int
rowbranch_keep_event_triggers_from_the_storage(Node *statement)
{
	int			settings_level;

	if (!rowbranch_is_keeping_in_step() || !is_about_the_storage(statement))
		return 0;
	settings_level = NewGUCNestLevel();
	rowbranch_quiet_event_triggers();
	return settings_level;
}

void
rowbranch_quiet_event_triggers(void)
{
	(void) set_config_option("event_triggers", "off", PGC_SUSET, PGC_S_SESSION, GUC_ACTION_SAVE, true, 0, false);
}

static bool
is_about_the_storage(Node *statement)
{
	RangeVar   *relation = NULL;

	if (IsA(statement, CreateStmt))
		relation = ((CreateStmt *) statement)->relation;
	else if (IsA(statement, AlterTableStmt))
		relation = ((AlterTableStmt *) statement)->relation;
	else if (IsA(statement, RenameStmt))
		relation = ((RenameStmt *) statement)->relation;
	else if (IsA(statement, IndexStmt))
		relation = ((IndexStmt *) statement)->relation;
	else if (IsA(statement, CreateTrigStmt))
		relation = ((CreateTrigStmt *) statement)->relation;
	else if (IsA(statement, ViewStmt))
		relation = ((ViewStmt *) statement)->view;
	else if (IsA(statement, GrantStmt) && ((GrantStmt *) statement)->objtype == OBJECT_TABLE)
		relation = linitial(((GrantStmt *) statement)->objects);
	else if (IsA(statement, DropStmt) && (((DropStmt *) statement)->removeType == OBJECT_TABLE || ((DropStmt *) statement)->removeType == OBJECT_VIEW))
		relation = makeRangeVarFromNameList(linitial(((DropStmt *) statement)->objects));
	return relation != NULL && relation->schemaname != NULL &&
		(strcmp(relation->schemaname, "rowbranch_storage") == 0 || strcmp(relation->schemaname, "rowbranch") == 0);
}

void
rowbranch_begin_standing_in(RowbranchStandIn *stand_in, Node *statement)
{
	rowbranch_standing_in = NULL;
	if ((!event_triggers || !IsUnderPostmaster) && fires_event_triggers(statement) && is_gate_switched_on())
		rowbranch_standing_in = stand_in;
}

void
rowbranch_do_what_event_triggers_do(Node *statement)
{
	RowbranchStandIn *stand_in = rowbranch_standing_in;

	if (!is_gate_switched_on())
		return;
	foreach_oid(table_oid, stand_in->without_history)
	{
		if (RELKIND_HAS_STORAGE(get_rel_relkind(table_oid)))
			ereport(ERROR,
					(errcode(ERRCODE_DEPENDENT_OBJECTS_STILL_EXIST),
					 errmsg("a relation that pg_rowbranch keeps beside a table cannot be dropped, renamed or moved on its own"),
					 errhint("rowbranch.disable() of the table drops it.")));
	}
	rowbranch_run_the_gate_behind(statement);
}

void
rowbranch_note_what_is_done(ObjectAccessType access, Oid class_oid, Oid object_oid, void *argument)
{
	Oid			table_oid = InvalidOid;

	if (rowbranch_standing_in == NULL)
		return;
	if (access == OAT_POST_CREATE && class_oid == RelationRelationId)
	{
		table_oid = table_rewritten_into(object_oid);
		if (OidIsValid(table_oid))
			rowbranch_keep_a_rewrite_from_branches(table_oid);
	}
	else if (access == OAT_DROP && class_oid == TriggerRelationId && (((ObjectAccessDrop *) argument)->dropflags & PERFORM_DELETION_INTERNAL) == 0)
	{
		table_oid = table_that_loses_its_history(object_oid);
		if (OidIsValid(table_oid))
			rowbranch_standing_in->without_history = lappend_oid(rowbranch_standing_in->without_history, table_oid);
	}
}

static bool
fires_event_triggers(Node *statement)
{
	ObjectType	kind = OBJECT_TABLE;

	if (IsA(statement, CommentStmt))
		kind = ((CommentStmt *) statement)->objtype;
	else if (IsA(statement, SecLabelStmt))
		kind = ((SecLabelStmt *) statement)->objtype;
	else if (IsA(statement, GrantStmt))
		kind = ((GrantStmt *) statement)->objtype;
	return EventTriggerSupportsObjectType(kind) && command_tag_event_trigger_ok(CreateCommandTag(statement));
}

static bool
is_gate_switched_on(void)
{
	HeapTuple	gate = SearchSysCache1(EVENTTRIGGERNAME, CStringGetDatum("rowbranch_keep_in_step"));
	bool		is_switched_on;

	if (!HeapTupleIsValid(gate))
		return false;
	is_switched_on = ((Form_pg_event_trigger) GETSTRUCT(gate))->evtenabled != TRIGGER_DISABLED;
	ReleaseSysCache(gate);
	return is_switched_on;
}

static Oid
table_rewritten_into(Oid relation_oid)
{
	HeapTuple	relation = row_of(RelationRelationId, ClassOidIndexId, Anum_pg_class_oid, relation_oid, SnapshotSelf);

	return HeapTupleIsValid(relation) ? ((Form_pg_class) GETSTRUCT(relation))->relrewrite : InvalidOid;
}

static Oid
table_that_loses_its_history(Oid trigger_oid)
{
	HeapTuple	trigger = row_of(TriggerRelationId, TriggerOidIndexId, Anum_pg_trigger_oid, trigger_oid, NULL);
	Form_pg_trigger form;

	if (!HeapTupleIsValid(trigger))
		return InvalidOid;
	form = (Form_pg_trigger) GETSTRUCT(trigger);
	return strcmp(NameStr(form->tgname), psprintf("rowbranch_history_%u", trigger_oid)) == 0 ? form->tgrelid : InvalidOid;
}

static HeapTuple
row_of(Oid catalog_oid, Oid index_oid, AttrNumber oid_attnum, Oid object_oid, Snapshot snapshot)
{
	Relation	catalog = table_open(catalog_oid, AccessShareLock);
	ScanKeyData key;
	SysScanDesc scan;
	HeapTuple	row;

	ScanKeyInit(&key, oid_attnum, BTEqualStrategyNumber, F_OIDEQ, ObjectIdGetDatum(object_oid));
	scan = systable_beginscan(catalog, index_oid, true, snapshot, 1, &key);
	row = heap_copytuple(systable_getnext(scan));
	systable_endscan(scan);
	table_close(catalog, AccessShareLock);
	return row;
}
