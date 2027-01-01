#include "postgres.h"

#include "access/genam.h"
#include "access/htup_details.h"
#include "access/sysattr.h"
#include "access/table.h"
#include "access/tableam.h"
#include "access/xact.h"
#include "catalog/dependency.h"
#include "catalog/indexing.h"
#include "catalog/namespace.h"
#include "catalog/pg_class.h"
#include "catalog/pg_constraint.h"
#include "catalog/pg_trigger.h"
#include "catalog/pg_type.h"
#include "commands/trigger.h"
#include "executor/executor.h"
#include "executor/nodeModifyTable.h"
#include "executor/spi.h"
#include "fmgr.h"
#include "miscadmin.h"
#include "optimizer/optimizer.h"
#include "parser/parser.h"
#include "rewrite/rewriteHandler.h"
#include "storage/proc.h"
#include "utils/acl.h"
#include "utils/builtins.h"
#include "utils/datum.h"
#include "utils/fmgroids.h"
#include "utils/guc.h"
#include "utils/hsearch.h"
#include "utils/inval.h"
#include "utils/lsyscache.h"
#include "utils/plancache.h"
#include "utils/rel.h"
#include "utils/rls.h"
#include "utils/ruleutils.h"
#include "utils/snapmgr.h"
#include "utils/syscache.h"

#include "rowbranch.h"

PG_FUNCTION_INFO_V1(rowbranch_leave_layer_behind);
PG_FUNCTION_INFO_V1(rowbranch_refuse_rows_under_a_lock);
PG_FUNCTION_INFO_V1(rowbranch_add_layer_trigger);
PG_FUNCTION_INFO_V1(rowbranch_drop_layer_trigger);
PG_FUNCTION_INFO_V1(rowbranch_change_layer_trigger);
PG_FUNCTION_INFO_V1(rowbranch_relay_before);
PG_FUNCTION_INFO_V1(rowbranch_relay_to_transition_tables);
PG_FUNCTION_INFO_V1(rowbranch_relay_row);
PG_FUNCTION_INFO_V1(rowbranch_relay_moved_key);
PG_FUNCTION_INFO_V1(rowbranch_has_pending_trigger_events);

typedef struct KeptStatement
{
	Oid			asked_for[2];
	SPIPlanPtr	plan;
} KeptStatement;

typedef struct ForeignKey
{
	Form_pg_constraint form;
	int			column_count;
	AttrNumber	referencing[INDEX_MAX_KEYS];
	AttrNumber	referenced[INDEX_MAX_KEYS];
	Oid			equality[INDEX_MAX_KEYS];
	Oid			types[INDEX_MAX_KEYS];
	bool		is_asked_for_a_referenced_row;
} ForeignKey;

typedef enum KeyPlansAskedFor
{
	KEY_PLANS_NOT_ASKED_FOR,
	KEY_PLANS_OF_A_BRANCH,
	KEY_PLANS_OF_THE_TABLE
} KeyPlansAskedFor;

RowbranchStatement rowbranch_statement = {ROWS_ARE_COPIED};
bool		rowbranch_writes_are_copies = false;

typedef struct LayerLeftBehind
{
	int32		layer;
	int32		newer_layer;
	LocalTransactionId transaction;
} LayerLeftBehind;

typedef struct LockUnderWay
{
	dlist_node	node;
	int32		layer;
	MemoryContextCallback at_the_end;
} LockUnderWay;

typedef struct MovedRow
{
	ItemPointerData left_at;
	TupleTableSlot *row;
} MovedRow;

typedef struct MovedRows
{
	dlist_node	node;
	Oid			layer_oid;
	EState	   *estate;
	TupleDesc	columns;
	HTAB	   *rows;
	MemoryContextCallback at_the_end;
} MovedRows;

static dlist_head moves_noted = DLIST_STATIC_INIT(moves_noted);
static dlist_head locks_under_way = DLIST_STATIC_INIT(locks_under_way);
static bool relay_under_way = false;
static List *layers_left_behind = NIL;
static struct
{
	LocalTransactionId transaction;
	CommandId	command;
	int32		layer;
	char	   *branch;
}			layer_last_relayed = {InvalidLocalTransactionId};
static struct
{
	LocalTransactionId transaction;
	Bitmapset  *numbers;
}			commands_that_copied = {InvalidLocalTransactionId};
static KeyPlansAskedFor key_plans_last_asked_for = KEY_PLANS_NOT_ASKED_FOR;
static HTAB *kept_statements = NULL;

static void forget_lock_under_way(void *lock);
static MovedRows *moved_rows_of(EState *estate, Oid layer_oid, TupleDesc columns);
static void forget_moved_rows(void *moved);
static TupleTableSlot *row_at_its_new_key(Oid layer_oid, ItemPointer left_at);
static int	arguments_of_the_trigger(Oid layer_oid, Oid trigger_oid);
static bool holds_arguments(bytea *arguments, int argument_count);
static void change_layer_trigger(Oid layer_oid, Oid trigger_oid, int column_count, const int *columns, const Datum *values);
static TriggerData *fired_by_a_write_of_a_layer(FunctionCallInfo fcinfo, const char *function_name, bool is_before);
static void bring_in_rows_met(RowbranchRowEvent *event, HeapTuple given, HeapTuple changed);
static bool is_on_a_changed_column(IndexInfo *index, TupleDesc columns, HeapTuple given, HeapTuple changed);
static void put_hidden_rows_in_the_way(RowbranchRowEvent *event, TupleTableSlot *row, List *answered_for, Bitmapset *changed_ones);
static void put_hidden_rows_met_under(Oid layer_index_oid, RowbranchRowEvent *event, TupleTableSlot *row, Oid writing_role);
static void bring_in_rows_met_under(Oid layer_index_oid, RowbranchRowEvent *event);
static SPIPlanPtr read_of_rows_met(Relation table, Oid layer_index_oid, Oid asked_about);
static bool open_event(RowbranchRowEvent *event, TriggerData *fired);
static void close_event(RowbranchRowEvent *event);
static HeapTuple layer_tuple_of(TriggerData *fired, RowbranchRowEvent *event, HeapTuple returned);
static bool changes_a_key(RowbranchRowEvent *event, HeapTuple returned);
static void take_the_key(Relation layer, ItemPointerData place);
static void refuse_a_key_set_by_a_trigger(RowbranchRowEvent *event, HeapTuple returned);
static Datum relay(FunctionCallInfo fcinfo, bool of_a_key_move);
static TupleTableSlot *row_asked_for(RowbranchRowEvent *event, Trigger *trigger);
static bool enter_the_branch_of(TupleTableSlot *layer_row, int *settings_level, bool *is_left_behind);
static char *branch_at_the_layer(int32 layer_number);
static int32 layer_in_place_of(int32 layer_number);
static Bitmapset *stated_columns_of_the_key(Relation table);
static void relay_key(RowbranchRowEvent *event, Trigger *trigger, bool of_a_key_move);
static bool gives_up_the_key(RowbranchRowEvent *event, Trigger *trigger);
static void ask_for_key_plans_of_a_branch(void);
static void call_key_function(RowbranchRowEvent *event, Trigger *trigger, bool is_update, bool without_the_action);
static void check_referenced_row_exists(RowbranchRowEvent *event, Oid key_oid);
static bool has_values_to_check(RowbranchRowEvent *event, ForeignKey *key, Datum *values);
static void raise_mixed_nulls(RowbranchRowEvent *event, ForeignKey *key);
static bool is_row_held(RowbranchRowEvent *event, ForeignKey *key, Datum *values);
static bool is_row_there(ForeignKey *key, Datum *values);
static SPIPlanPtr check_of_the_key(ForeignKey *key);
static KeptStatement *statement_kept_for(const Oid *asked_for);
static char *check_text(ForeignKey *key);
static void raise_missing_row(RowbranchRowEvent *event, ForeignKey *key, Datum *values);
static bool may_read_the_key(Relation table, ForeignKey *key);

Datum
rowbranch_has_pending_trigger_events(PG_FUNCTION_ARGS)
{
	rowbranch_only_the_extension_body("has_pending_trigger_events");
	PG_RETURN_BOOL(AfterTriggerPendingOnRel(PG_GETARG_OID(0)));
}

void
rowbranch_refuse_while_checks_wait(Oid relation_oid, const char *statement)
{
	Oid			storage_namespace = get_namespace_oid("rowbranch_storage", true);
	bool		is_beside_a_table = get_rel_namespace(relation_oid) == storage_namespace;
	Oid			layer_oid = is_beside_a_table ? relation_oid : get_relname_relid(psprintf("layer_%u", relation_oid), storage_namespace);

	if (OidIsValid(layer_oid) && AfterTriggerPendingOnRel(layer_oid))
		ereport(ERROR,
				(errcode(ERRCODE_OBJECT_IN_USE),
				 errmsg("cannot %s \"%s\" because it has pending trigger events", statement,
						get_rel_name(is_beside_a_table ? atooid(get_rel_name(layer_oid) + strlen("layer_")) : relation_oid))));
}

Datum
rowbranch_leave_layer_behind(PG_FUNCTION_ARGS)
{
	char	   *branch;
	MemoryContext caller_context;
	LayerLeftBehind *left;

	rowbranch_only_the_extension_body("leave_layer_behind");
	branch = text_to_cstring(PG_GETARG_TEXT_PP(0));
	for (RowbranchStatement *statement = &rowbranch_statement; statement != NULL; statement = statement->caller)
	{
		if (statement->branch_written != NULL && strcmp(statement->branch_written, branch) == 0)
			ereport(ERROR,
					(errcode(ERRCODE_OBJECT_IN_USE),
					 errmsg("branch \"%s\", from which another branch was made, cannot be merged inside a statement that writes to it", branch)));
	}
	if (layers_left_behind != NIL && ((LayerLeftBehind *) linitial(layers_left_behind))->transaction != MyProc->vxid.lxid)
	{
		list_free_deep(layers_left_behind);
		layers_left_behind = NIL;
	}
	caller_context = MemoryContextSwitchTo(TopMemoryContext);
	left = palloc(sizeof(LayerLeftBehind));
	left->layer = PG_GETARG_INT32(1);
	left->newer_layer = PG_GETARG_INT32(2);
	left->transaction = MyProc->vxid.lxid;
	layers_left_behind = lappend(layers_left_behind, left);
	MemoryContextSwitchTo(caller_context);
	rowbranch_note_a_write(InvalidOid);
	PG_RETURN_VOID();
}

Datum
rowbranch_refuse_rows_under_a_lock(PG_FUNCTION_ARGS)
{
	dlist_iter	each;

	rowbranch_only_the_extension_body("refuse_rows_under_a_lock");
	dlist_foreach(each, &locks_under_way)
	{
		if (dlist_container(LockUnderWay, node, each.cur)->layer == PG_GETARG_INT32(0))
			ereport(ERROR,
					(errcode(ERRCODE_OBJECT_IN_USE),
					 errmsg("cannot move or drop rows of a branch while an open cursor or a running statement of this session locks them"),
					 errhint("Make this call after the loop over SELECT ... FOR UPDATE, or close the cursor first.")));
	}
	PG_RETURN_VOID();
}

void
rowbranch_note_lock_under_way(EState *estate, int32 layer)
{
	LockUnderWay *lock = MemoryContextAllocZero(estate->es_query_cxt, sizeof(LockUnderWay));

	lock->layer = layer;
	lock->at_the_end.func = forget_lock_under_way;
	lock->at_the_end.arg = lock;
	MemoryContextRegisterResetCallback(estate->es_query_cxt, &lock->at_the_end);
	dlist_push_tail(&locks_under_way, &lock->node);
}

static void
forget_lock_under_way(void *lock)
{
	dlist_delete(&((LockUnderWay *) lock)->node);
}

void
rowbranch_note_moved_row(EState *estate, Oid layer_oid, TupleTableSlot *moved)
{
	Relation	table = table_open(atooid(get_rel_name(layer_oid) + strlen("layer_")), AccessShareLock);
	TupleDesc	columns = RelationGetDescr(table);
	MemoryContext caller_context = MemoryContextSwitchTo(estate->es_query_cxt);
	MovedRows  *moves = moved_rows_of(estate, layer_oid, columns);
	MovedRow   *noted;
	int			given = 0;

	slot_getallattrs(moved);
	noted = hash_search(moves->rows, DatumGetItemPointer(moved->tts_values[moved->tts_tupleDescriptor->natts - 1]), HASH_ENTER, NULL);
	noted->row = rowbranch_empty_row_of(table, moves->columns);
	MemoryContextSwitchTo(caller_context);
	for (int column = 0; column < columns->natts; column++)
	{
		bool		is_given = !TupleDescAttr(columns, column)->attisdropped && TupleDescAttr(columns, column)->attgenerated == '\0';

		noted->row->tts_values[column] = is_given ? moved->tts_values[given] : (Datum) 0;
		noted->row->tts_isnull[column] = is_given ? moved->tts_isnull[given] : true;
		given += is_given;
	}
	ExecStoreVirtualTuple(noted->row);
	if (columns->constr != NULL && columns->constr->has_generated_stored)
	{
		ResultRelInfo *written = makeNode(ResultRelInfo);
		int			settings_of_the_caller = rowbranch_enter_a_safe_path();

		InitResultRelInfo(written, table, 0, NULL, 0);
		ExecComputeStoredGenerated(written, estate, noted->row, CMD_INSERT);
		AtEOXact_GUC(false, settings_of_the_caller);
	}
	ExecMaterializeSlot(noted->row);
	table_close(table, NoLock);
}

static MovedRows *
moved_rows_of(EState *estate, Oid layer_oid, TupleDesc columns)
{
	HASHCTL		shape = {.keysize = sizeof(ItemPointerData),.entrysize = sizeof(MovedRow),.hcxt = estate->es_query_cxt};
	dlist_iter	each;
	MovedRows  *moves;

	dlist_foreach(each, &moves_noted)
	{
		moves = dlist_container(MovedRows, node, each.cur);
		if (moves->estate == estate && moves->layer_oid == layer_oid)
			return moves;
	}
	moves = palloc0(sizeof(MovedRows));
	moves->layer_oid = layer_oid;
	moves->estate = estate;
	moves->columns = CreateTupleDescCopy(columns);
	moves->rows = hash_create("pg_rowbranch rows at their new keys", 64, &shape, HASH_ELEM | HASH_BLOBS | HASH_CONTEXT);
	moves->at_the_end.func = forget_moved_rows;
	moves->at_the_end.arg = moves;
	MemoryContextRegisterResetCallback(estate->es_query_cxt, &moves->at_the_end);
	dlist_push_head(&moves_noted, &moves->node);
	return moves;
}

static void
forget_moved_rows(void *moved)
{
	dlist_delete(&((MovedRows *) moved)->node);
}

static TupleTableSlot *
row_at_its_new_key(Oid layer_oid, ItemPointer left_at)
{
	dlist_iter	each;

	dlist_foreach(each, &moves_noted)
	{
		MovedRows  *moves = dlist_container(MovedRows, node, each.cur);
		MovedRow   *noted = moves->layer_oid == layer_oid ? hash_search(moves->rows, left_at, HASH_FIND, NULL) : NULL;

		if (noted != NULL)
			return noted->row;
	}
	return NULL;
}

bool
rowbranch_relay_is_under_way(void)
{
	return relay_under_way;
}

bool
rowbranch_run_as_nested_in_the_relay(int *security_context)
{
	bool		is_relayed = relay_under_way;
	Oid			running_role;

	GetUserIdAndSecContext(&running_role, security_context);
	if (is_relayed)
		SetUserIdAndSecContext(running_role, *security_context & ~SECURITY_NOFORCE_RLS);
	relay_under_way = false;
	return is_relayed;
}

void
rowbranch_go_on_with_the_relay(bool is_relayed, int security_context)
{
	if (!is_relayed)
		return;
	SetUserIdAndSecContext(GetUserId(), security_context);
	relay_under_way = true;
	ask_for_key_plans_of_a_branch();
}

static void
ask_for_key_plans_of_a_branch(void)
{
	if (key_plans_last_asked_for == KEY_PLANS_OF_THE_TABLE)
		ResetPlanCache();
	key_plans_last_asked_for = KEY_PLANS_OF_A_BRANCH;
}

bool
rowbranch_set_relay_under_way(bool under_way)
{
	bool		was_under_way = relay_under_way;

	relay_under_way = under_way;
	return was_under_way;
}

Oid
rowbranch_table_of_the_layer(Relation layer)
{
	return atooid(RelationGetRelationName(layer) + strlen("layer_"));
}

bool
rowbranch_is_dead(TupleTableSlot *layer_row)
{
	bool		is_null;

	return DatumGetBool(slot_getattr(layer_row, LAYER_DEAD_ATTNO, &is_null));
}

TupleTableSlot *
rowbranch_empty_row_of(Relation table, TupleDesc columns)
{
	TupleTableSlot *row = MakeSingleTupleTableSlot(columns, &TTSOpsVirtual);

	row->tts_tableOid = RelationGetRelid(table);
	return row;
}

TupleTableSlot *
rowbranch_store_row_of_the_table(TupleTableSlot *row, TupleTableSlot *layer_row)
{
	TupleDesc	columns = row->tts_tupleDescriptor;

	ExecClearTuple(row);
	slot_getallattrs(layer_row);
	for (int column = 0; column < columns->natts; column++)
	{
		bool		is_dropped = TupleDescAttr(columns, column)->attisdropped;

		row->tts_values[column] = is_dropped ? (Datum) 0 : layer_row->tts_values[column + LAYER_FIXED_COLUMNS];
		row->tts_isnull[column] = is_dropped || layer_row->tts_isnull[column + LAYER_FIXED_COLUMNS];
	}
	return ExecStoreVirtualTuple(row);
}

Bitmapset *
rowbranch_columns_of_the_table(const Bitmapset *layer_columns)
{
	Bitmapset  *columns = NULL;

	for (int member = -1; (member = bms_next_member(layer_columns, member)) >= 0;)
	{
		if (member + FirstLowInvalidHeapAttributeNumber > LAYER_FIXED_COLUMNS)
			columns = bms_add_member(columns, member - LAYER_FIXED_COLUMNS);
	}
	return columns;
}

void
rowbranch_note_key_statement_of_the_table(void)
{
	if (key_plans_last_asked_for == KEY_PLANS_OF_A_BRANCH)
		ResetPlanCache();
	key_plans_last_asked_for = KEY_PLANS_OF_THE_TABLE;
}

Datum
rowbranch_add_layer_trigger(PG_FUNCTION_ARGS)
{
	Oid			layer_oid = PG_GETARG_OID(0);
	char	   *definition;
	Oid			constraint_oid = PG_GETARG_OID(2);
	CreateTrigStmt *stated;
	Datum		name;
	ObjectAddress trigger;

	rowbranch_only_the_extension_body("add_layer_trigger");
	definition = text_to_cstring(PG_GETARG_TEXT_PP(1));
	stated = (CreateTrigStmt *) rowbranch_only_statement_of(definition, T_CreateTrigStmt, "CREATE TRIGGER");
	name = DirectFunctionCall1(namein, CStringGetDatum(stated->trigname));
	rowbranch_require_own_storage_table(layer_oid, ANY_TABLE, FIRST_COLUMNS_OF_A_LAYER);
	if (stated->isconstraint != OidIsValid(constraint_oid))
		ereport(ERROR,
				(errcode(ERRCODE_INVALID_PARAMETER_VALUE),
				 errmsg("rowbranch.add_layer_trigger() takes a constraint for a constraint trigger, and for no other")));
	if (OidIsValid(constraint_oid) && !SearchSysCacheExists1(CONSTROID, ObjectIdGetDatum(constraint_oid)))
		ereport(ERROR,
				(errcode(ERRCODE_UNDEFINED_OBJECT),
				 errmsg("constraint with OID %u does not exist", constraint_oid)));
	trigger = CreateTriggerFiringOn(stated, definition, layer_oid, InvalidOid, constraint_oid, InvalidOid,
									InvalidOid, InvalidOid, NULL, true, false, TRIGGER_FIRES_ALWAYS);
	if (OidIsValid(constraint_oid))
	{
		ObjectAddress layer = {RelationRelationId, layer_oid, 0};
		ObjectAddress constraint = {ConstraintRelationId, constraint_oid, 0};

		CommandCounterIncrement();
		deleteDependencyRecordsForClass(TriggerRelationId, trigger.objectId, ConstraintRelationId, DEPENDENCY_INTERNAL);
		recordDependencyOn(&trigger, &layer, DEPENDENCY_AUTO);
		recordDependencyOn(&trigger, &constraint, DEPENDENCY_AUTO);
	}
	CommandCounterIncrement();
	change_layer_trigger(layer_oid, trigger.objectId, 1, (const int[]) {Anum_pg_trigger_tgname}, &name);
	PG_RETURN_VOID();
}

Datum
rowbranch_drop_layer_trigger(PG_FUNCTION_ARGS)
{
	Oid			layer_oid = PG_GETARG_OID(0);
	ObjectAddress trigger = {TriggerRelationId, PG_GETARG_OID(1), 0};

	rowbranch_only_the_extension_body("drop_layer_trigger");
	rowbranch_require_own_storage_table(layer_oid, ANY_TABLE, FIRST_COLUMNS_OF_A_LAYER);
	(void) arguments_of_the_trigger(layer_oid, trigger.objectId);
	performDeletion(&trigger, DROP_RESTRICT, PERFORM_DELETION_INTERNAL);
	PG_RETURN_VOID();
}

static int
arguments_of_the_trigger(Oid layer_oid, Oid trigger_oid)
{
	Relation	layer = table_open(layer_oid, AccessShareLock);
	Trigger    *trigger = rowbranch_copy_trigger(layer, trigger_oid);

	if (trigger == NULL)
		ereport(ERROR,
				(errcode(ERRCODE_UNDEFINED_OBJECT),
				 errmsg("\"%s\" has no trigger with OID %u", RelationGetRelationName(layer), trigger_oid)));
	table_close(layer, NoLock);
	return trigger->tgnargs;
}

Datum
rowbranch_change_layer_trigger(PG_FUNCTION_ARGS)
{
	static const int columns[] = {Anum_pg_trigger_tgname, Anum_pg_trigger_tginitdeferred, Anum_pg_trigger_tgargs};
	Datum		values[] = {PG_GETARG_DATUM(2), PG_GETARG_DATUM(3), PG_GETARG_DATUM(4)};
	Oid			layer_oid = PG_GETARG_OID(0);
	Oid			trigger_oid = PG_GETARG_OID(1);

	rowbranch_only_the_extension_body("change_layer_trigger");
	rowbranch_require_own_storage_table(layer_oid, ANY_TABLE, FIRST_COLUMNS_OF_A_LAYER);
	if (!holds_arguments(PG_GETARG_BYTEA_PP(4), arguments_of_the_trigger(layer_oid, trigger_oid)))
		ereport(ERROR,
				(errcode(ERRCODE_INVALID_PARAMETER_VALUE),
				 errmsg("rowbranch.change_layer_trigger() takes as many arguments as the trigger has, each ended by a zero byte")));
	change_layer_trigger(layer_oid, trigger_oid, lengthof(columns), columns, values);
	PG_RETURN_VOID();
}

static bool
holds_arguments(bytea *arguments, int argument_count)
{
	const char *bytes = VARDATA_ANY(arguments);
	int			length = VARSIZE_ANY_EXHDR(arguments);
	int			ends = 0;

	for (int place = 0; place < length; place++)
		ends += bytes[place] == '\0';
	return ends == argument_count && (length == 0 || bytes[length - 1] == '\0');
}

void
rowbranch_leave_rechecks_to_the_relay(Oid beside_oid)
{
	Relation	beside = table_open(beside_oid, NoLock);
	TriggerDesc *triggers = beside->trigdesc;
	List	   *rechecks = NIL;
	Datum		disabled = CharGetDatum(TRIGGER_DISABLED);

	for (int nth = 0; triggers != NULL && nth < triggers->numtriggers; nth++)
	{
		if (OidIsValid(triggers->triggers[nth].tgconstrindid) && triggers->triggers[nth].tgenabled != TRIGGER_DISABLED)
			rechecks = lappend_oid(rechecks, triggers->triggers[nth].tgoid);
	}
	table_close(beside, NoLock);
	foreach_oid(recheck_oid, rechecks)
		change_layer_trigger(beside_oid, recheck_oid, 1, (const int[]) {Anum_pg_trigger_tgenabled}, &disabled);
}

static void
change_layer_trigger(Oid layer_oid, Oid trigger_oid, int column_count, const int *columns, const Datum *values)
{
	Relation	triggers = table_open(TriggerRelationId, RowExclusiveLock);
	bool		nulls[Natts_pg_trigger] = {false};
	ScanKeyData by_oid;
	SysScanDesc scan;
	HeapTuple	trigger;

	ScanKeyInit(&by_oid, Anum_pg_trigger_oid, BTEqualStrategyNumber, F_OIDEQ, ObjectIdGetDatum(trigger_oid));
	scan = systable_beginscan(triggers, TriggerOidIndexId, true, NULL, 1, &by_oid);
	while (HeapTupleIsValid(trigger = systable_getnext(scan)))
	{
		HeapTuple	changed = heap_modify_tuple_by_cols(trigger, RelationGetDescr(triggers), column_count, columns, values, nulls);

		CatalogTupleUpdate(triggers, &changed->t_self, changed);
	}
	systable_endscan(scan);
	table_close(triggers, NoLock);
	CacheInvalidateRelcacheByRelid(layer_oid);
	CommandCounterIncrement();
}

Datum
rowbranch_relay_before(PG_FUNCTION_ARGS)
{
	TriggerData *fired = fired_by_a_write_of_a_layer(fcinfo, "relay_before", true);
	HeapTuple	stated = TRIGGER_FIRED_BY_UPDATE(fired->tg_event) ? fired->tg_newtuple : fired->tg_trigtuple;
	RowbranchRowEvent event = {0};
	HeapTuple	returned = NULL;
	bool		is_kept = true;

	if (TRIGGER_FIRED_BY_INSERT(fired->tg_event))
		rowbranch_go_back_to_the_statement();
	if (open_event(&event, fired) && (event.old_row != NULL || !TRIGGER_FIRED_BY_UPDATE(fired->tg_event)))
		is_kept = rowbranch_call_before_row_triggers(&event, &returned);
	if (is_kept && returned != NULL)
	{
		HeapTuple	given = stated;

		stated = layer_tuple_of(fired, &event, returned);
		if (TRIGGER_FIRED_BY_INSERT(fired->tg_event))
			bring_in_rows_met(&event, given, stated);
		if (event.old_row != NULL && changes_a_key(&event, returned))
			take_the_key(event.layer, fired->tg_trigtuple->t_self);
	}
	close_event(&event);
	if (is_kept && TRIGGER_FIRED_BY_INSERT(fired->tg_event))
		rowbranch_go_behind_the_triggers();
	return PointerGetDatum(is_kept ? stated : NULL);
}

static TriggerData *
fired_by_a_write_of_a_layer(FunctionCallInfo fcinfo, const char *function_name, bool is_before)
{
	TriggerData *fired = rowbranch_fired_for_a_row(fcinfo, function_name, is_before);

	if (!fired->tg_trigger->tgisinternal || TRIGGER_FIRED_BY_DELETE(fired->tg_event) || fired->tg_trigger->tgnargs != 1)
		ereport(ERROR,
				(errcode(ERRCODE_E_R_I_E_TRIGGER_PROTOCOL_VIOLATED),
				 errmsg("rowbranch.%s() must be fired by a trigger that pg_rowbranch keeps for INSERT and UPDATE", function_name)));
	return fired;
}

static void
bring_in_rows_met(RowbranchRowEvent *event, HeapTuple given, HeapTuple changed)
{
	List	   *answered_for = rowbranch_indexes_the_statement_answers_for();
	ModifyTableState *writer = rowbranch_statement.writer;
	TupleDesc	columns = RelationGetDescr(event->layer);
	Bitmapset  *changed_ones = NULL;
	TupleTableSlot *row;
	ItemPointerData met;
	ItemPointerData no_row;
	bool		answers_with_a_row_there = false;
	bool		answers_with_a_row_brought_in = false;

	if (answered_for == NIL)
		return;
	for (int nth = 0; nth < writer->resultRelInfo->ri_NumIndices; nth++)
	{
		if (list_member_oid(answered_for, RelationGetRelid(writer->resultRelInfo->ri_IndexRelationDescs[nth])) &&
			is_on_a_changed_column(writer->resultRelInfo->ri_IndexRelationInfo[nth], columns, given, changed))
			changed_ones = bms_add_member(changed_ones, nth);
	}
	if (changed_ones == NULL)
		return;
	row = MakeSingleTupleTableSlot(columns, &TTSOpsHeapTuple);
	ExecForceStoreHeapTuple(changed, row, false);
	if (columns->constr != NULL && columns->constr->has_generated_stored)
		ExecComputeStoredGenerated(writer->resultRelInfo, writer->ps.state, row, CMD_INSERT);
	rowbranch_store_row_of_the_table(event->new_row, row);
	ItemPointerSetInvalid(&no_row);
	put_hidden_rows_in_the_way(event, row, answered_for, changed_ones);
	for (int nth = 0; nth < writer->resultRelInfo->ri_NumIndices; nth++)
	{
		Oid			index_oid = RelationGetRelid(writer->resultRelInfo->ri_IndexRelationDescs[nth]);

		if (!list_member_oid(answered_for, index_oid))
			continue;
		if (!ExecCheckIndexConstraints(writer->resultRelInfo, row, writer->ps.state, &met, &no_row, list_make1_oid(index_oid)))
			answers_with_a_row_there = true;
		else if (bms_is_member(nth, changed_ones))
		{
			bring_in_rows_met_under(index_oid, event);
			if (!ExecCheckIndexConstraints(writer->resultRelInfo, row, writer->ps.state, &met, &no_row, list_make1_oid(index_oid)))
				answers_with_a_row_brought_in |= !answers_with_a_row_there;
		}
	}
	ExecDropSingleTupleTableSlot(row);
	if (answers_with_a_row_brought_in)
	{
		CommandCounterIncrement();
		writer->ps.state->es_output_cid = GetCurrentCommandId(true);
	}
}

static bool
is_on_a_changed_column(IndexInfo *index, TupleDesc columns, HeapTuple given, HeapTuple changed)
{
	Bitmapset  *read = NULL;

	pull_varattnos((Node *) index->ii_Expressions, 1, &read);
	pull_varattnos((Node *) index->ii_Predicate, 1, &read);
	for (int position = 0; position < index->ii_NumIndexKeyAttrs; position++)
	{
		if (index->ii_IndexAttrNumbers[position] != InvalidAttrNumber)
			read = bms_add_member(read, index->ii_IndexAttrNumbers[position] - FirstLowInvalidHeapAttributeNumber);
	}
	for (int member = -1; (member = bms_next_member(read, member)) >= 0;)
	{
		AttrNumber	attno = member + FirstLowInvalidHeapAttributeNumber;
		CompactAttribute *column = attno > 0 ? TupleDescCompactAttr(columns, attno - 1) : NULL;
		bool		was_null;
		bool		is_null;
		Datum		before;
		Datum		set;

		if (column == NULL || column->attgenerated)
			return true;
		before = heap_getattr(given, attno, columns, &was_null);
		set = heap_getattr(changed, attno, columns, &is_null);
		if (was_null != is_null || (!is_null && !datum_image_eq(before, set, column->attbyval, column->attlen)))
			return true;
	}
	return false;
}

static void
put_hidden_rows_in_the_way(RowbranchRowEvent *event, TupleTableSlot *row, List *answered_for, Bitmapset *changed_ones)
{
	ModifyTableState *writer = rowbranch_statement.writer;
	Oid			writing_role = rowbranch_role_that_inserts(writer, RelationGetRelid(event->table));

	if (check_enable_rls(RelationGetRelid(event->table), writing_role, true) != RLS_ENABLED)
		return;
	for (int nth = 0; nth < writer->resultRelInfo->ri_NumIndices; nth++)
	{
		Oid			index_oid = RelationGetRelid(writer->resultRelInfo->ri_IndexRelationDescs[nth]);

		if (bms_is_member(nth, changed_ones) && list_member_oid(answered_for, index_oid))
			put_hidden_rows_met_under(index_oid, event, row, writing_role);
	}
}

static void
put_hidden_rows_met_under(Oid layer_index_oid, RowbranchRowEvent *event, TupleTableSlot *row, Oid writing_role)
{
	TupleDesc	columns = RelationGetDescr(event->layer);
	Datum		given = ExecFetchSlotHeapTupleDatum(event->new_row);
	TupleTableSlot *layer_row = MakeSingleTupleTableSlot(columns, &TTSOpsVirtual);

	if (SPI_connect() != SPI_OK_CONNECT)
		elog(ERROR, "SPI_connect failed");
	if (SPI_execute_plan(read_of_rows_met(event->table, layer_index_oid, writing_role), &given, NULL, false, 0) != SPI_OK_SELECT)
		elog(ERROR, "could not read the rows of \"%s\" that a new row meets", RelationGetRelationName(event->table));
	for (uint64 nth = 0; nth < SPI_processed; nth++)
	{
		Datum	   *values = palloc_array(Datum, columns->natts);
		bool	   *nulls = palloc_array(bool, columns->natts);

		heap_deform_tuple(SPI_tuptable->vals[nth], SPI_tuptable->tupdesc, values, nulls);
		if (DatumGetBool(values[0]))
			continue;
		ExecClearTuple(layer_row);
		memcpy(layer_row->tts_values, values, columns->natts * sizeof(Datum));
		memcpy(layer_row->tts_isnull, nulls, columns->natts * sizeof(bool));
		layer_row->tts_values[LAYER_NUMBER_ATTNO - 1] = slot_getattr(row, LAYER_NUMBER_ATTNO, &layer_row->tts_isnull[LAYER_NUMBER_ATTNO - 1]);
		ExecStoreVirtualTuple(layer_row);
		rowbranch_put_in_the_way(layer_row, layer_index_oid, rowbranch_statement.writer);
	}
	SPI_finish();
	ExecDropSingleTupleTableSlot(layer_row);
}

static void
bring_in_rows_met_under(Oid layer_index_oid, RowbranchRowEvent *event)
{
	Datum		row = ExecFetchSlotHeapTupleDatum(event->new_row);

	if (SPI_connect() != SPI_OK_CONNECT)
		elog(ERROR, "SPI_connect failed");
	if (SPI_execute_plan(read_of_rows_met(event->table, layer_index_oid, InvalidOid), &row, NULL, false, 0) != SPI_OK_SELECT)
		elog(ERROR, "could not read the rows of \"%s\" that a new row meets", RelationGetRelationName(event->table));
	SPI_finish();
}

static SPIPlanPtr
read_of_rows_met(Relation table, Oid layer_index_oid, Oid asked_about)
{
	Oid			argument_types[] = {REGCLASSOID, OIDOID, OIDOID};
	Datum		arguments[] = {ObjectIdGetDatum(RelationGetRelid(table)), ObjectIdGetDatum(layer_index_oid), ObjectIdGetDatum(asked_about)};
	Oid			row_type = table->rd_rel->reltype;
	KeptStatement *kept = OidIsValid(asked_about) ? statement_kept_for((Oid[]) {layer_index_oid, asked_about}) :
		statement_kept_for((Oid[]) {RelationGetRelid(table), layer_index_oid});

	if (kept->plan == NULL)
	{
		char	   *read = TextDatumGetCString(rowbranch_call_as_the_owner_of_the_schema("rows_met_sql", lengthof(argument_types), argument_types, arguments));
		int			settings_level = NewGUCNestLevel();
		char	   *path_of_the_caller = pstrdup(namespace_search_path);
		Oid			caller;
		int			caller_context;
		SPIPlanPtr	prepared;

		GetUserIdAndSecContext(&caller, &caller_context);
		SetUserIdAndSecContext(rowbranch_owner_of_the_extension_schema(), caller_context | SECURITY_LOCAL_USERID_CHANGE);
		(void) set_config_option("search_path", "pg_catalog, pg_temp", PGC_USERSET, PGC_S_SESSION, GUC_ACTION_SAVE, true, 0, false);
		rowbranch_mark_next_statement_own(true, path_of_the_caller, caller, READS_PAST_RIGHTS);
		if (OidIsValid(asked_about))
			rowbranch_ask_the_policies_about(asked_about);
		PG_TRY();
		{
			prepared = SPI_prepare_cursor(read, 1, &row_type, CURSOR_OPT_GENERIC_PLAN);
		}
		PG_FINALLY();
		{
			rowbranch_mark_next_statement_own(false, NULL, InvalidOid, READS_AS_THE_ROLE);
			SetUserIdAndSecContext(caller, caller_context);
		}
		PG_END_TRY();
		AtEOXact_GUC(true, settings_level);
		if (prepared == NULL || SPI_keepplan(prepared) != 0)
			elog(ERROR, "could not prepare the read of the rows of \"%s\" that a new row meets", RelationGetRelationName(table));
		kept->plan = prepared;
	}
	return kept->plan;
}

static bool
open_event(RowbranchRowEvent *event, TriggerData *fired)
{
	bool		is_update = TRIGGER_FIRED_BY_UPDATE(fired->tg_event);
	TupleDesc	columns;

	event->layer = fired->tg_relation;
	event->new_layer_row = is_update ? fired->tg_newslot : fired->tg_trigslot;
	event->table = table_open(rowbranch_table_of_the_layer(event->layer), AccessShareLock);
	columns = RelationGetDescr(event->table);
	if (is_update && !rowbranch_is_dead(fired->tg_trigslot))
		event->old_row = rowbranch_store_row_of_the_table(rowbranch_empty_row_of(event->table, columns), fired->tg_trigslot);
	if (!rowbranch_is_dead(event->new_layer_row))
		event->new_row = rowbranch_store_row_of_the_table(rowbranch_empty_row_of(event->table, columns), event->new_layer_row);
	if (event->old_row != NULL && event->new_row != NULL)
		event->assigned = rowbranch_columns_of_the_table(fired->tg_updatedcols);
	return event->old_row != NULL || event->new_row != NULL;
}

static void
close_event(RowbranchRowEvent *event)
{
	if (event->old_row != NULL)
		ExecDropSingleTupleTableSlot(event->old_row);
	if (event->new_row != NULL)
		ExecDropSingleTupleTableSlot(event->new_row);
	table_close(event->table, NoLock);
}

static HeapTuple
layer_tuple_of(TriggerData *fired, RowbranchRowEvent *event, HeapTuple returned)
{
	TupleDesc	layer_columns = RelationGetDescr(event->layer);
	Datum	   *values = palloc(sizeof(Datum) * layer_columns->natts);
	bool	   *nulls = palloc(sizeof(bool) * layer_columns->natts);

	if (event->old_row != NULL)
		refuse_a_key_set_by_a_trigger(event, returned);
	heap_deform_tuple(TRIGGER_FIRED_BY_UPDATE(fired->tg_event) ? fired->tg_newtuple : fired->tg_trigtuple, layer_columns, values, nulls);
	heap_deform_tuple(returned, RelationGetDescr(event->table), values + LAYER_FIXED_COLUMNS, nulls + LAYER_FIXED_COLUMNS);
	return heap_form_tuple(layer_columns, values, nulls);
}

static bool
changes_a_key(RowbranchRowEvent *event, HeapTuple returned)
{
	TupleDesc	columns = RelationGetDescr(event->table);
	Bitmapset  *keys = RelationGetIndexAttrBitmap(event->table, INDEX_ATTR_BITMAP_KEY);

	for (int member = -1; (member = bms_next_member(keys, member)) >= 0;)
	{
		AttrNumber	attno = member + FirstLowInvalidHeapAttributeNumber;
		CompactAttribute *column = TupleDescCompactAttr(columns, attno - 1);
		bool		was_null;
		bool		is_null;
		Datum		before = slot_getattr(event->old_row, attno, &was_null);
		Datum		set = heap_getattr(returned, attno, columns, &is_null);

		if (was_null != is_null || (!is_null && !datum_image_eq(before, set, column->attbyval, column->attlen)))
			return true;
	}
	return false;
}

static void
take_the_key(Relation layer, ItemPointerData place)
{
	TupleTableSlot *locked = table_slot_create(layer, NULL);
	TM_FailureData unused;

	(void) table_tuple_lock(layer, &place, GetActiveSnapshot(), locked, GetCurrentCommandId(true), LockTupleExclusive, LockWaitBlock,
							TUPLE_LOCK_FLAG_FIND_LAST_VERSION, &unused);
	ExecDropSingleTupleTableSlot(locked);
}

static void
refuse_a_key_set_by_a_trigger(RowbranchRowEvent *event, HeapTuple returned)
{
	TupleDesc	columns = RelationGetDescr(event->table);
	Bitmapset  *key = stated_columns_of_the_key(event->table);

	for (int member = -1; (member = bms_next_member(key, member)) >= 0;)
	{
		AttrNumber	attno = member + FirstLowInvalidHeapAttributeNumber;
		CompactAttribute *column = TupleDescCompactAttr(columns, attno - 1);
		bool		was_null;
		bool		is_null;
		Datum		stated = slot_getattr(event->new_row, attno, &was_null);
		Datum		set = heap_getattr(returned, attno, columns, &is_null);

		if (was_null != is_null || (!is_null && !datum_image_eq(stated, set, column->attbyval, column->attlen)))
			ereport(ERROR,
					(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
					 errmsg("a BEFORE UPDATE trigger cannot change a key of \"%s\" from a session on branch \"%s\"",
							RelationGetRelationName(event->table), rowbranch_branch_of_the_session())));
	}
}

static Bitmapset *
stated_columns_of_the_key(Relation table)
{
	Bitmapset  *key = RelationGetIndexAttrBitmap(table, INDEX_ATTR_BITMAP_PRIMARY_KEY);
	Bitmapset  *stated = NULL;

	for (int member = -1; (member = bms_next_member(key, member)) >= 0;)
	{
		AttrNumber	attno = member + FirstLowInvalidHeapAttributeNumber;

		if (TupleDescAttr(RelationGetDescr(table), attno - 1)->attgenerated == '\0')
			stated = bms_add_member(stated, member);
		else
			pull_varattnos(build_generation_expression(table, attno), 1, &stated);
	}
	return stated;
}

void
rowbranch_note_a_command_that_copies(CommandId command)
{
	MemoryContext caller_context = MemoryContextSwitchTo(TopMemoryContext);

	if (commands_that_copied.transaction != MyProc->vxid.lxid)
	{
		bms_free(commands_that_copied.numbers);
		commands_that_copied.numbers = NULL;
		commands_that_copied.transaction = MyProc->vxid.lxid;
	}
	commands_that_copied.numbers = bms_add_member(commands_that_copied.numbers, (int) command);
	MemoryContextSwitchTo(caller_context);
}

Datum
rowbranch_relay_to_transition_tables(PG_FUNCTION_ARGS)
{
	RowbranchRowEvent event = {0};

	(void) open_event(&event, fired_by_a_write_of_a_layer(fcinfo, "relay_to_transition_tables", false));
	rowbranch_put_in_transition_tables(&event);
	close_event(&event);
	return PointerGetDatum(NULL);
}

Datum
rowbranch_relay_row(PG_FUNCTION_ARGS)
{
	return relay(fcinfo, false);
}

Datum
rowbranch_relay_moved_key(PG_FUNCTION_ARGS)
{
	return relay(fcinfo, true);
}

static Datum
relay(FunctionCallInfo fcinfo, bool of_a_key_move)
{
	TriggerData *fired = fired_by_a_write_of_a_layer(fcinfo, of_a_key_move ? "relay_moved_key" : "relay_row", false);
	RowbranchRowEvent event = {0};
	bool		relay_in_the_caller = relay_under_way;
	int			settings_level = 0;
	Trigger    *trigger;

	(void) open_event(&event, fired);
	trigger = rowbranch_copy_trigger(event.table, atooid(fired->tg_trigger->tgargs[0]));
	if (trigger == NULL || row_asked_for(&event, trigger) == NULL || !enter_the_branch_of(event.new_layer_row, &settings_level, &event.is_of_a_layer_left_behind))
	{
		close_event(&event);
		return PointerGetDatum(NULL);
	}
	relay_under_way = true;
	PG_TRY();
	{
		if (trigger->tgfoid == F_UNIQUE_KEY_RECHECK)
			rowbranch_ask_about_the_value(&event, trigger->tgconstrindid);
		else if (RI_FKey_trigger_type(trigger->tgfoid) == RI_TRIGGER_NONE)
			rowbranch_call_after_row_trigger(&event, trigger);
		else if (!event.is_of_a_layer_left_behind)
			relay_key(&event, trigger, of_a_key_move);
	}
	PG_FINALLY();
	{
		relay_under_way = relay_in_the_caller;
	}
	PG_END_TRY();
	if (settings_level > 0)
		AtEOXact_GUC(true, settings_level);
	close_event(&event);
	return PointerGetDatum(NULL);
}

static TupleTableSlot *
row_asked_for(RowbranchRowEvent *event, Trigger *trigger)
{
	int			key_side = RI_FKey_trigger_type(trigger->tgfoid);

	if (trigger->tgfoid == F_UNIQUE_KEY_RECHECK || key_side == RI_TRIGGER_FK)
		return event->new_row;
	if (key_side == RI_TRIGGER_PK || event->new_row == NULL)
		return event->old_row;
	return event->new_row;
}

bool
rowbranch_is_written_by_this_transaction(HeapTuple layer_row)
{
	return TransactionIdIsCurrentTransactionId(HeapTupleHeaderGetXmin(layer_row->t_data)) && !rowbranch_is_a_copy(layer_row);
}

bool
rowbranch_is_a_copy(HeapTuple layer_row)
{
	return TransactionIdIsCurrentTransactionId(HeapTupleHeaderGetXmin(layer_row->t_data)) &&
		commands_that_copied.transaction == MyProc->vxid.lxid &&
		bms_is_member((int) HeapTupleHeaderGetCmin(layer_row->t_data), commands_that_copied.numbers);
}

static bool
enter_the_branch_of(TupleTableSlot *layer_row, int *settings_level, bool *is_left_behind)
{
	bool		is_null;
	int32		layer_of_the_row = DatumGetInt32(slot_getattr(layer_row, LAYER_NUMBER_ATTNO, &is_null));
	int32		layer_now = layer_in_place_of(layer_of_the_row);
	char	   *branch_of_the_row = branch_at_the_layer(layer_now);
	const char *branch_of_the_session = rowbranch_branch_of_the_session();

	*is_left_behind = layer_now != layer_of_the_row;
	if (branch_of_the_row == NULL)
		return false;
	if (branch_of_the_session != NULL && strcmp(branch_of_the_row, branch_of_the_session) == 0)
		return true;
	*settings_level = NewGUCNestLevel();
	(void) set_config_option("rowbranch.branch", branch_of_the_row, PGC_USERSET, PGC_S_SESSION, GUC_ACTION_SAVE, true, 0, false);
	return true;
}

bool
rowbranch_writes_the_branch_at(int32 layer_number)
{
	char	   *branch = branch_at_the_layer(layer_in_place_of(layer_number));

	return branch != NULL && rowbranch_statement.branch_written != NULL && strcmp(branch, rowbranch_statement.branch_written) == 0;
}

static int32
layer_in_place_of(int32 layer_number)
{
	for (int nth = list_length(layers_left_behind) - 1; nth >= 0; nth--)
	{
		LayerLeftBehind *left = list_nth(layers_left_behind, nth);

		if (left->transaction != MyProc->vxid.lxid || left->layer != layer_number || branch_at_the_layer(layer_number) != NULL)
			continue;
		layer_number = left->newer_layer;
		nth = list_length(layers_left_behind);
	}
	return layer_number;
}

static char *
branch_at_the_layer(int32 layer_number)
{
	LocalTransactionId transaction = MyProc->vxid.lxid;
	CommandId	command = GetCurrentCommandId(false);
	char	   *branch;

	if (layer_last_relayed.transaction == transaction && layer_last_relayed.command == command && layer_last_relayed.layer == layer_number)
		return layer_last_relayed.branch;
	branch = rowbranch_name_of_the_branch_at(layer_number);
	if (branch == NULL)
		return NULL;
	layer_last_relayed.transaction = InvalidLocalTransactionId;
	if (layer_last_relayed.branch != NULL)
		pfree(layer_last_relayed.branch);
	layer_last_relayed.branch = MemoryContextStrdup(TopMemoryContext, branch);
	layer_last_relayed.layer = layer_number;
	layer_last_relayed.command = command;
	layer_last_relayed.transaction = transaction;
	return layer_last_relayed.branch;
}

static void
relay_key(RowbranchRowEvent *event, Trigger *trigger, bool of_a_key_move)
{
	bool		is_update = of_a_key_move || (event->old_row != NULL && event->new_row != NULL);

	ask_for_key_plans_of_a_branch();
	if (RI_FKey_trigger_type(trigger->tgfoid) == RI_TRIGGER_FK)
	{
		if (table_tuple_satisfies_snapshot(event->layer, event->new_layer_row, SnapshotSelf))
			check_referenced_row_exists(event, trigger->tgconstraint);
	}
	else if (!of_a_key_move || trigger->tgfoid != F_RI_FKEY_RESTRICT_UPD || gives_up_the_key(event, trigger))
		call_key_function(event, trigger, is_update, of_a_key_move || !rowbranch_is_enabled_table(trigger->tgconstrrelid));
}

static bool
gives_up_the_key(RowbranchRowEvent *event, Trigger *trigger)
{
	TupleTableSlot *new_row = row_at_its_new_key(RelationGetRelid(event->layer), &event->new_layer_row->tts_tid);

	return new_row == NULL || RI_FKey_pk_upd_check_required(trigger, event->table, event->old_row, new_row);
}

static void
call_key_function(RowbranchRowEvent *event, Trigger *trigger, bool is_update, bool without_the_action)
{
	TriggerData relayed = {.type = T_TriggerData};
	TupleTableSlot *row_after = event->new_row != NULL ? event->new_row : event->old_row;

	relayed.tg_event = (is_update ? TRIGGER_EVENT_UPDATE : TRIGGER_EVENT_DELETE) | TRIGGER_EVENT_ROW | TRIGGER_EVENT_AFTER;
	relayed.tg_relation = event->table;
	relayed.tg_trigger = trigger;
	relayed.tg_trigslot = event->old_row;
	relayed.tg_trigtuple = ExecFetchSlotHeapTuple(event->old_row, true, NULL);
	relayed.tg_newslot = is_update ? row_after : NULL;
	relayed.tg_newtuple = is_update ? ExecFetchSlotHeapTuple(row_after, true, NULL) : NULL;
	if (without_the_action && trigger->tgfoid != F_RI_FKEY_RESTRICT_DEL && trigger->tgfoid != F_RI_FKEY_RESTRICT_UPD)
		rowbranch_call_key_action(&relayed, is_update ? F_RI_FKEY_NOACTION_UPD : F_RI_FKEY_NOACTION_DEL);
	else
		rowbranch_call_key_action(&relayed, trigger->tgfoid);
}

bool
rowbranch_is_key_still_there(Relation table, TupleTableSlot *old_row, Oid key_oid)
{
	HeapTuple	constraint = SearchSysCache1(CONSTROID, ObjectIdGetDatum(key_oid));
	Datum		values[INDEX_MAX_KEYS];
	ForeignKey	key;
	bool		is_there = false;

	if (!HeapTupleIsValid(constraint))
		elog(ERROR, "cache lookup failed for constraint %u", key_oid);
	key.form = (Form_pg_constraint) GETSTRUCT(constraint);
	key.is_asked_for_a_referenced_row = true;
	DeconstructFkConstraintRow(constraint, &key.column_count, key.referencing, key.referenced, NULL, key.equality, NULL, NULL, NULL);
	for (int nth = 0; nth < key.column_count && !is_there; nth++)
	{
		values[nth] = slot_getattr(old_row, key.referenced[nth], &is_there);
		key.types[nth] = TupleDescAttr(RelationGetDescr(table), key.referenced[nth] - 1)->atttypid;
	}
	is_there = is_there || is_row_there(&key, values);
	ReleaseSysCache(constraint);
	return is_there;
}

void
rowbranch_ask_for_the_referenced_row(TriggerData *fired)
{
	RowbranchRowEvent event = {
		.table = fired->tg_relation,
		.new_row = TRIGGER_FIRED_BY_UPDATE(fired->tg_event) ? fired->tg_newslot : fired->tg_trigslot,
	};

	if (table_tuple_satisfies_snapshot(event.table, event.new_row, SnapshotSelf))
		check_referenced_row_exists(&event, fired->tg_trigger->tgconstraint);
}

static void
check_referenced_row_exists(RowbranchRowEvent *event, Oid key_oid)
{
	HeapTuple	constraint = SearchSysCache1(CONSTROID, ObjectIdGetDatum(key_oid));
	Datum		values[INDEX_MAX_KEYS];
	ForeignKey	key;

	if (!HeapTupleIsValid(constraint))
		elog(ERROR, "cache lookup failed for constraint %u", key_oid);
	key.form = (Form_pg_constraint) GETSTRUCT(constraint);
	key.is_asked_for_a_referenced_row = false;
	DeconstructFkConstraintRow(constraint, &key.column_count, key.referencing, key.referenced, key.equality, NULL, NULL, NULL, NULL);
	for (int nth = 0; nth < key.column_count; nth++)
		key.types[nth] = TupleDescAttr(RelationGetDescr(event->table), key.referencing[nth] - 1)->atttypid;
	if (has_values_to_check(event, &key, values) && !(event->layer != NULL && is_row_held(event, &key, values)) && !is_row_there(&key, values))
	{
		if (rowbranch_rows_given != NULL && rowbranch_statement.is_of_a_merge)
			rowbranch_note_key_broken(key_oid, RelationGetRelid(event->table), true, false,
									  heap_copy_tuple_as_datum(ExecFetchSlotHeapTuple(event->new_row, false, NULL), RelationGetDescr(event->table)));
		else
			raise_missing_row(event, &key, values);
	}
	ReleaseSysCache(constraint);
}

static bool
is_row_held(RowbranchRowEvent *event, ForeignKey *key, Datum *values)
{
	bool		is_null;
	RowbranchReference reference = {
		.table_oid = key->form->confrelid,
		.layer = DatumGetInt32(slot_getattr(event->new_layer_row, LAYER_NUMBER_ATTNO, &is_null)),
		.column_count = key->column_count,
		.columns = key->referenced,
		.equality = key->equality,
		.types = key->types,
		.values = values,
	};

	return rowbranch_lock_the_row_held(&reference);
}

static bool
has_values_to_check(RowbranchRowEvent *event, ForeignKey *key, Datum *values)
{
	int			null_count = 0;

	for (int nth = 0; nth < key->column_count; nth++)
	{
		bool		is_null;

		values[nth] = slot_getattr(event->new_row, key->referencing[nth], &is_null);
		if (is_null)
			null_count++;
	}
	if (null_count > 0 && null_count < key->column_count && key->form->confmatchtype == FKCONSTR_MATCH_FULL)
		raise_mixed_nulls(event, key);
	return null_count == 0;
}

static void
raise_mixed_nulls(RowbranchRowEvent *event, ForeignKey *key)
{
	ereport(ERROR,
			(errcode(ERRCODE_FOREIGN_KEY_VIOLATION),
			 errmsg("insert or update on table \"%s\" violates foreign key constraint \"%s\"",
					RelationGetRelationName(event->table), NameStr(key->form->conname)),
			 errdetail("MATCH FULL does not allow mixing of null and nonnull key values."),
			 errtableconstraint(event->table, NameStr(key->form->conname))));
}

static bool
is_row_there(ForeignKey *key, Datum *values)
{
	Oid			caller;
	int			caller_context;
	uint64		rows_found;
	SPIPlanPtr	check;
	bool		is_partitioned = get_rel_relkind(key->form->confrelid) == RELKIND_PARTITIONED_TABLE;

	GetUserIdAndSecContext(&caller, &caller_context);
	SetUserIdAndSecContext(rowbranch_owner_of_relation(key->form->confrelid),
						   caller_context | SECURITY_LOCAL_USERID_CHANGE | SECURITY_NOFORCE_RLS);
	if (SPI_connect() != SPI_OK_CONNECT)
		elog(ERROR, "SPI_connect failed");
	check = check_of_the_key(key);
	if (SPI_execute_snapshot(check, values, NULL, is_partitioned ? GetLatestSnapshot() : InvalidSnapshot, InvalidSnapshot, false, false, 1) != SPI_OK_SELECT)
		elog(ERROR, "could not check foreign key \"%s\"", NameStr(key->form->conname));
	rows_found = SPI_processed;
	SPI_finish();
	SetUserIdAndSecContext(caller, caller_context);
	return rows_found > 0;
}

static SPIPlanPtr
check_of_the_key(ForeignKey *key)
{
	KeptStatement *kept;

	kept = statement_kept_for((Oid[]) {key->form->oid, key->is_asked_for_a_referenced_row});
	if (kept->plan == NULL)
	{
		SPIPlanPtr	prepared = SPI_prepare(check_text(key), key->column_count, key->types);

		if (prepared == NULL || SPI_keepplan(prepared) != 0)
			elog(ERROR, "could not prepare the check of foreign key \"%s\"", NameStr(key->form->conname));
		kept->plan = prepared;
	}
	return kept->plan;
}

static KeptStatement *
statement_kept_for(const Oid *asked_for)
{
	KeptStatement *kept;
	bool		is_kept;

	if (kept_statements == NULL)
	{
		HASHCTL		shape = {.keysize = 2 * sizeof(Oid),.entrysize = sizeof(KeptStatement)};

		kept_statements = hash_create("pg_rowbranch statements kept for the session", 32, &shape, HASH_ELEM | HASH_BLOBS);
	}
	kept = hash_search(kept_statements, asked_for, HASH_ENTER, &is_kept);
	if (!is_kept)
		kept->plan = NULL;
	if (kept->plan != NULL && !rowbranch_is_plan_for_now(kept->plan))
	{
		SPI_freeplan(kept->plan);
		kept->plan = NULL;
	}
	return kept;
}

static char *
check_text(ForeignKey *key)
{
	Oid			referenced_table = key->form->confrelid;
	StringInfoData text;

	initStringInfo(&text);
	appendStringInfo(&text, "SELECT 1 FROM %s%s x WHERE ", get_rel_relkind(referenced_table) == RELKIND_PARTITIONED_TABLE ? "" : "ONLY ",
					 quote_qualified_identifier(get_namespace_name(get_rel_namespace(referenced_table)), get_rel_name(referenced_table)));
	for (int nth = 0; nth < key->column_count; nth++)
	{
		if (nth > 0)
			appendStringInfoString(&text, " AND ");
		generate_operator_clause(&text, psprintf("x.%s", quote_identifier(get_attname(referenced_table, key->referenced[nth], false))),
								 get_atttype(referenced_table, key->referenced[nth]), key->equality[nth],
								 psprintf("$%d", nth + 1), key->types[nth]);
	}
	appendStringInfoString(&text, " FOR KEY SHARE OF x");
	return text.data;
}

static void
raise_missing_row(RowbranchRowEvent *event, ForeignKey *key, Datum *values)
{
	char	   *referenced_name = get_rel_name(key->form->confrelid);
	StringInfoData names;
	StringInfoData shown;

	initStringInfo(&names);
	initStringInfo(&shown);
	for (int nth = 0; nth < key->column_count; nth++)
	{
		Oid			output;
		bool		is_varlena;

		getTypeOutputInfo(key->types[nth], &output, &is_varlena);
		appendStringInfo(&names, "%s%s", nth > 0 ? ", " : "", get_attname(RelationGetRelid(event->table), key->referencing[nth], false));
		appendStringInfo(&shown, "%s%s", nth > 0 ? ", " : "", OidOutputFunctionCall(output, values[nth]));
	}
	ereport(ERROR,
			(errcode(ERRCODE_FOREIGN_KEY_VIOLATION),
			 errmsg("insert or update on table \"%s\" violates foreign key constraint \"%s\"",
					RelationGetRelationName(event->table), NameStr(key->form->conname)),
			 may_read_the_key(event->table, key) ?
			 errdetail("Key (%s)=(%s) is not present in table \"%s\".", names.data, shown.data, referenced_name) :
			 errdetail("Key is not present in table \"%s\".", referenced_name),
			 errtableconstraint(event->table, NameStr(key->form->conname))));
}

static bool
may_read_the_key(Relation table, ForeignKey *key)
{
	Oid			table_oid = RelationGetRelid(table);

	if (check_enable_rls(table_oid, InvalidOid, true) == RLS_ENABLED)
		return false;
	if (pg_class_aclcheck(table_oid, GetUserId(), ACL_SELECT) == ACLCHECK_OK)
		return true;
	for (int nth = 0; nth < key->column_count; nth++)
	{
		if (pg_attribute_aclcheck(table_oid, key->referencing[nth], GetUserId(), ACL_SELECT) != ACLCHECK_OK)
			return false;
	}
	return true;
}
