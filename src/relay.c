#include "postgres.h"

#include "access/genam.h"
#include "access/htup_details.h"
#include "access/table.h"
#include "access/tableam.h"
#include "access/xact.h"
#include "catalog/dependency.h"
#include "catalog/namespace.h"
#include "catalog/pg_class.h"
#include "catalog/pg_constraint.h"
#include "catalog/pg_trigger.h"
#include "commands/trigger.h"
#include "executor/executor.h"
#include "executor/spi.h"
#include "fmgr.h"
#include "miscadmin.h"
#include "parser/parser.h"
#include "storage/proc.h"
#include "utils/acl.h"
#include "utils/builtins.h"
#include "utils/datum.h"
#include "utils/fmgroids.h"
#include "utils/guc.h"
#include "utils/hsearch.h"
#include "utils/lsyscache.h"
#include "utils/plancache.h"
#include "utils/rel.h"
#include "utils/rls.h"
#include "utils/ruleutils.h"
#include "utils/snapmgr.h"
#include "utils/syscache.h"

#include "rowbranch.h"

PG_FUNCTION_INFO_V1(rowbranch_writes_as_stated);
PG_FUNCTION_INFO_V1(rowbranch_moves_keys);
PG_FUNCTION_INFO_V1(rowbranch_add_key_triggers);
PG_FUNCTION_INFO_V1(rowbranch_drop_key_triggers);
PG_FUNCTION_INFO_V1(rowbranch_relay_keys);
PG_FUNCTION_INFO_V1(rowbranch_relay_moved_keys);
PG_FUNCTION_INFO_V1(rowbranch_has_pending_trigger_events);

typedef struct Relay
{
	Relation	table;
	Oid			only_key;
	TupleTableSlot *old_row;
	TupleTableSlot *new_row;
	bool		is_new_row_current;
	bool		was_old_row_written_by_this_transaction;
} Relay;

typedef struct KeptCheck
{
	Oid			key_oid;
	SPIPlanPtr	plan;
} KeptCheck;

typedef struct ForeignKey
{
	Form_pg_constraint form;
	int			column_count;
	AttrNumber	referencing[INDEX_MAX_KEYS];
	AttrNumber	referenced[INDEX_MAX_KEYS];
	Oid			equality[INDEX_MAX_KEYS];
	Oid			types[INDEX_MAX_KEYS];
} ForeignKey;

typedef enum KeyPlansAskedFor
{
	KEY_PLANS_NOT_ASKED_FOR,
	KEY_PLANS_OF_A_BRANCH,
	KEY_PLANS_OF_THE_TABLE
} KeyPlansAskedFor;

RowbranchWriteKind rowbranch_write_under_way = ROWS_ARE_COPIED;
bool		rowbranch_writes_are_copies = false;

static bool relay_under_way = false;
static struct
{
	LocalTransactionId transaction;
	CommandId	command;
	int32		layer;
	char	   *branch;
}			layer_last_relayed = {InvalidLocalTransactionId};
static KeyPlansAskedFor key_plans_last_asked_for = KEY_PLANS_NOT_ASKED_FOR;
static HTAB *kept_checks = NULL;

static void add_key_trigger(Oid layer_oid, const char *relaying_function, const char *fires_when, Oid key_oid, bool is_deferred, const char *keys_asked);
static Datum relay(FunctionCallInfo fcinfo, bool of_a_key_move);
static void ask_for_key_plans_of_a_branch(void);
static void relay_row(Relay *event, bool of_a_key_move);
static bool enter_the_branch_of(Relation layer, HeapTuple layer_row);
static char *branch_at_the_layer(int32 layer_number);
static bool is_dead(HeapTuple layer_row, TupleDesc layer_columns);
static TupleTableSlot *row_of_the_table(Relation table, TupleDesc layer_columns, HeapTuple layer_row);
static bool is_key_trigger_to_relay(Trigger *trigger, Oid only_key);
static void call_key_function(Relay *event, Trigger *trigger, bool is_update, bool without_the_action);
static void check_referenced_row_exists(Relay *event, Oid key_oid);
static bool has_values_to_check(Relay *event, ForeignKey *key, Datum *values);
static bool is_same_value(Relay *event, AttrNumber attno, Datum value);
static void raise_mixed_nulls(Relay *event, ForeignKey *key);
static bool is_row_there(ForeignKey *key, Datum *values);
static SPIPlanPtr check_of_the_key(ForeignKey *key);
static char *check_text(ForeignKey *key);
static void raise_missing_row(Relay *event, ForeignKey *key, Datum *values);
static bool may_read_the_key(Relation table, ForeignKey *key);

Datum
rowbranch_writes_as_stated(PG_FUNCTION_ARGS)
{
	PG_RETURN_BOOL(rowbranch_write_under_way == ROWS_ARE_WRITTEN_AS_STATED);
}

Datum
rowbranch_moves_keys(PG_FUNCTION_ARGS)
{
	PG_RETURN_BOOL(rowbranch_write_under_way == KEYS_ARE_MOVED);
}

Datum
rowbranch_has_pending_trigger_events(PG_FUNCTION_ARGS)
{
	PG_RETURN_BOOL(AfterTriggerPendingOnRel(PG_GETARG_OID(0)));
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

void
rowbranch_note_key_statement_of_the_table(void)
{
	if (key_plans_last_asked_for == KEY_PLANS_OF_A_BRANCH)
		ResetPlanCache();
	key_plans_last_asked_for = KEY_PLANS_OF_THE_TABLE;
}

Datum
rowbranch_add_key_triggers(PG_FUNCTION_ARGS)
{
	Oid			layer_oid = PG_GETARG_OID(0);
	Oid			key_oid = PG_GETARG_OID(1);
	bool		is_deferred = PG_GETARG_BOOL(2);
	char	   *keys_asked = text_to_cstring(PG_GETARG_TEXT_PP(3));

	rowbranch_require_own_storage_relation(layer_oid);
	add_key_trigger(layer_oid, "relay_keys", "writes_as_stated", key_oid, is_deferred, keys_asked);
	add_key_trigger(layer_oid, "relay_moved_keys", "moves_keys", key_oid, is_deferred, keys_asked);
	PG_RETURN_VOID();
}

static void
add_key_trigger(Oid layer_oid, const char *relaying_function, const char *fires_when, Oid key_oid, bool is_deferred, const char *keys_asked)
{
	char	   *definition = psprintf("CREATE %s TRIGGER rb_keys AFTER INSERT OR UPDATE ON rb_layer %s FOR EACH ROW WHEN (rowbranch.%s()) EXECUTE FUNCTION rowbranch.%s(%s)",
									  OidIsValid(key_oid) ? "CONSTRAINT" : "",
									  !OidIsValid(key_oid) ? "" : is_deferred ? "DEFERRABLE INITIALLY DEFERRED" : "DEFERRABLE INITIALLY IMMEDIATE",
									  fires_when, relaying_function, quote_literal_cstr(keys_asked));
	RawStmt    *parsed = linitial_node(RawStmt, raw_parser(definition, RAW_PARSE_DEFAULT));

	ObjectAddress trigger = CreateTriggerFiringOn(castNode(CreateTrigStmt, parsed->stmt), definition, layer_oid, InvalidOid, key_oid, InvalidOid,
												  InvalidOid, InvalidOid, NULL, true, false, TRIGGER_FIRES_ALWAYS);

	if (OidIsValid(key_oid))
	{
		ObjectAddress layer = {RelationRelationId, layer_oid, 0};
		ObjectAddress key = {ConstraintRelationId, key_oid, 0};

		CommandCounterIncrement();
		deleteDependencyRecordsForClass(TriggerRelationId, trigger.objectId, ConstraintRelationId, DEPENDENCY_INTERNAL);
		recordDependencyOn(&trigger, &layer, DEPENDENCY_AUTO);
		recordDependencyOn(&trigger, &key, DEPENDENCY_AUTO);
	}
	CommandCounterIncrement();
}

Datum
rowbranch_drop_key_triggers(PG_FUNCTION_ARGS)
{
	Relation	layer = table_open(PG_GETARG_OID(0), AccessExclusiveLock);
	Oid			schema_oid = get_namespace_oid("rowbranch", false);
	ObjectAddresses *relaying = new_object_addresses();
	TriggerDesc *triggers = layer->trigdesc;

	rowbranch_require_own_storage_relation(RelationGetRelid(layer));
	for (int nth = 0; triggers != NULL && nth < triggers->numtriggers; nth++)
	{
		ObjectAddress trigger = {TriggerRelationId, triggers->triggers[nth].tgoid, 0};
		char	   *called = get_func_name(triggers->triggers[nth].tgfoid);

		if (get_func_namespace(triggers->triggers[nth].tgfoid) != schema_oid ||
			(strcmp(called, "relay_keys") != 0 && strcmp(called, "relay_moved_keys") != 0))
			continue;
		add_exact_object_address(&trigger, relaying);
	}
	table_close(layer, NoLock);
	CommandCounterIncrement();
	performMultipleDeletions(relaying, DROP_RESTRICT, PERFORM_DELETION_INTERNAL);
	PG_RETURN_VOID();
}

Datum
rowbranch_relay_keys(PG_FUNCTION_ARGS)
{
	return relay(fcinfo, false);
}

Datum
rowbranch_relay_moved_keys(PG_FUNCTION_ARGS)
{
	return relay(fcinfo, true);
}

static Datum
relay(FunctionCallInfo fcinfo, bool of_a_key_move)
{
	TriggerData *fired = (TriggerData *) fcinfo->context;
	Relation	layer = fired->tg_relation;
	TupleDesc	layer_columns = RelationGetDescr(layer);
	bool		is_update = TRIGGER_FIRED_BY_UPDATE(fired->tg_event);
	HeapTuple	row_before = is_update ? fired->tg_trigtuple : NULL;
	HeapTuple	row_after = is_update ? fired->tg_newtuple : fired->tg_trigtuple;
	bool		relay_in_the_caller = relay_under_way;
	int			settings_level = NewGUCNestLevel();
	Relay		event = {.only_key = fired->tg_trigger->tgconstraint};

	if (!enter_the_branch_of(layer, row_after))
	{
		AtEOXact_GUC(true, settings_level);
		return PointerGetDatum(NULL);
	}
	event.table = table_open(atooid(strrchr(RelationGetRelationName(layer), '_') + 1), AccessShareLock);
	if (row_before != NULL && !is_dead(row_before, layer_columns))
	{
		event.old_row = row_of_the_table(event.table, layer_columns, row_before);
		event.was_old_row_written_by_this_transaction = TransactionIdIsCurrentTransactionId(HeapTupleHeaderGetXmin(row_before->t_data));
	}
	if (!is_dead(row_after, layer_columns))
		event.new_row = row_of_the_table(event.table, layer_columns, row_after);
	ask_for_key_plans_of_a_branch();
	relay_under_way = true;
	PG_TRY();
	{
		event.is_new_row_current = table_tuple_satisfies_snapshot(layer, is_update ? fired->tg_newslot : fired->tg_trigslot, SnapshotSelf);
		relay_row(&event, of_a_key_move);
	}
	PG_FINALLY();
	{
		relay_under_way = relay_in_the_caller;
	}
	PG_END_TRY();
	AtEOXact_GUC(true, settings_level);
	if (event.old_row != NULL)
		ExecDropSingleTupleTableSlot(event.old_row);
	if (event.new_row != NULL)
		ExecDropSingleTupleTableSlot(event.new_row);
	table_close(event.table, NoLock);
	return PointerGetDatum(NULL);
}

static bool
enter_the_branch_of(Relation layer, HeapTuple layer_row)
{
	bool		is_null;
	int32		layer_number = DatumGetInt32(heap_getattr(layer_row, LAYER_NUMBER_ATTNO, RelationGetDescr(layer), &is_null));
	char	   *branch_of_the_row = branch_at_the_layer(layer_number);
	const char *branch_of_the_session = rowbranch_branch_of_the_session();

	if (branch_of_the_row == NULL)
		return false;
	if (branch_of_the_session == NULL || strcmp(branch_of_the_row, branch_of_the_session) != 0)
		(void) set_config_option("rowbranch.branch", branch_of_the_row, PGC_USERSET, PGC_S_SESSION, GUC_ACTION_SAVE, true, 0, false);
	return true;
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
relay_row(Relay *event, bool of_a_key_move)
{
	TriggerDesc *triggers = CopyTriggerDesc(event->table->trigdesc);

	for (int nth = 0; triggers != NULL && nth < triggers->numtriggers; nth++)
	{
		Trigger    *trigger = &triggers->triggers[nth];
		int			side = RI_FKey_trigger_type(trigger->tgfoid);
		bool		is_update = event->old_row != NULL && event->new_row != NULL;

		if (side == RI_TRIGGER_NONE || !is_key_trigger_to_relay(trigger, event->only_key))
			continue;
		if (side == RI_TRIGGER_FK)
		{
			if (event->new_row != NULL && event->is_new_row_current &&
				(is_update ? TRIGGER_FOR_UPDATE(trigger->tgtype) : TRIGGER_FOR_INSERT(trigger->tgtype)))
				check_referenced_row_exists(event, trigger->tgconstraint);
			continue;
		}
		if (event->old_row == NULL)
			continue;
		if (is_update)
		{
			if (TRIGGER_FOR_UPDATE(trigger->tgtype) && RI_FKey_pk_upd_check_required(trigger, event->table, event->old_row, event->new_row))
				call_key_function(event, trigger, true, !rowbranch_is_enabled_table(trigger->tgconstrrelid));
		}
		else if (of_a_key_move && TRIGGER_FOR_UPDATE(trigger->tgtype))
			call_key_function(event, trigger, true, true);
		else if (!of_a_key_move && TRIGGER_FOR_DELETE(trigger->tgtype))
			call_key_function(event, trigger, false, !rowbranch_is_enabled_table(trigger->tgconstrrelid));
	}
}

static bool
is_dead(HeapTuple layer_row, TupleDesc layer_columns)
{
	bool		is_null;

	return DatumGetBool(heap_getattr(layer_row, LAYER_DEAD_ATTNO, layer_columns, &is_null));
}

static TupleTableSlot *
row_of_the_table(Relation table, TupleDesc layer_columns, HeapTuple layer_row)
{
	TupleDesc	columns = RelationGetDescr(table);
	TupleTableSlot *row = MakeSingleTupleTableSlot(columns, &TTSOpsVirtual);

	ExecClearTuple(row);
	for (int column = 0; column < columns->natts; column++)
	{
		if (TupleDescAttr(columns, column)->attisdropped)
		{
			row->tts_values[column] = (Datum) 0;
			row->tts_isnull[column] = true;
		}
		else
			row->tts_values[column] = heap_getattr(layer_row, column + 1 + LAYER_FIXED_COLUMNS, layer_columns, &row->tts_isnull[column]);
	}
	return ExecStoreVirtualTuple(row);
}

static bool
is_key_trigger_to_relay(Trigger *trigger, Oid only_key)
{
	HeapTuple	key;
	bool		is_over_periods;

	if (OidIsValid(only_key) ? (trigger->tgconstraint != only_key || !trigger->tgdeferrable) : trigger->tgdeferrable)
		return false;
	if (trigger->tgenabled == TRIGGER_DISABLED ||
		trigger->tgenabled == (SessionReplicationRole == SESSION_REPLICATION_ROLE_REPLICA ? TRIGGER_FIRES_ON_ORIGIN : TRIGGER_FIRES_ON_REPLICA))
		return false;
	key = SearchSysCache1(CONSTROID, ObjectIdGetDatum(trigger->tgconstraint));
	if (!HeapTupleIsValid(key))
		return false;
	is_over_periods = ((Form_pg_constraint) GETSTRUCT(key))->conperiod;
	ReleaseSysCache(key);
	return !is_over_periods;
}

static void
call_key_function(Relay *event, Trigger *trigger, bool is_update, bool without_the_action)
{
	TriggerData relayed = {.type = T_TriggerData};
	TupleTableSlot *row_after = event->new_row != NULL ? event->new_row : event->old_row;
	FmgrInfo	function;
	LOCAL_FCINFO(call, 0);

	relayed.tg_event = (is_update ? TRIGGER_EVENT_UPDATE : TRIGGER_EVENT_DELETE) | TRIGGER_EVENT_ROW | TRIGGER_EVENT_AFTER;
	relayed.tg_relation = event->table;
	relayed.tg_trigger = trigger;
	relayed.tg_trigslot = event->old_row;
	relayed.tg_trigtuple = ExecFetchSlotHeapTuple(event->old_row, true, NULL);
	relayed.tg_newslot = is_update ? row_after : NULL;
	relayed.tg_newtuple = is_update ? ExecFetchSlotHeapTuple(row_after, true, NULL) : NULL;
	if (without_the_action)
		fmgr_info(is_update ? F_RI_FKEY_NOACTION_UPD : F_RI_FKEY_NOACTION_DEL, &function);
	else
		fmgr_info(trigger->tgfoid, &function);
	InitFunctionCallInfoData(*call, &function, 0, InvalidOid, (Node *) &relayed, NULL);
	FunctionCallInvoke(call);
}

static void
check_referenced_row_exists(Relay *event, Oid key_oid)
{
	HeapTuple	constraint = SearchSysCache1(CONSTROID, ObjectIdGetDatum(key_oid));
	Datum		values[INDEX_MAX_KEYS];
	ForeignKey	key;

	if (!HeapTupleIsValid(constraint))
		elog(ERROR, "cache lookup failed for constraint %u", key_oid);
	key.form = (Form_pg_constraint) GETSTRUCT(constraint);
	DeconstructFkConstraintRow(constraint, &key.column_count, key.referencing, key.referenced, key.equality, NULL, NULL, NULL, NULL);
	for (int nth = 0; nth < key.column_count; nth++)
		key.types[nth] = TupleDescAttr(RelationGetDescr(event->table), key.referencing[nth] - 1)->atttypid;
	if (has_values_to_check(event, &key, values) && !is_row_there(&key, values))
		raise_missing_row(event, &key, values);
	ReleaseSysCache(constraint);
}

static bool
has_values_to_check(Relay *event, ForeignKey *key, Datum *values)
{
	bool		is_changed = event->old_row == NULL || (OidIsValid(event->only_key) && event->was_old_row_written_by_this_transaction);
	int			null_count = 0;

	for (int nth = 0; nth < key->column_count; nth++)
	{
		bool		is_null;

		values[nth] = slot_getattr(event->new_row, key->referencing[nth], &is_null);
		if (is_null)
			null_count++;
		else if (!is_changed)
			is_changed = !is_same_value(event, key->referencing[nth], values[nth]);
	}
	if (null_count > 0 && null_count < key->column_count && key->form->confmatchtype == FKCONSTR_MATCH_FULL)
		raise_mixed_nulls(event, key);
	return null_count == 0 && is_changed;
}

static bool
is_same_value(Relay *event, AttrNumber attno, Datum value)
{
	CompactAttribute *column = TupleDescCompactAttr(RelationGetDescr(event->table), attno - 1);
	bool		was_null;
	Datum		value_before = slot_getattr(event->old_row, attno, &was_null);

	return !was_null && datumIsEqual(value_before, value, column->attbyval, column->attlen);
}

static void
raise_mixed_nulls(Relay *event, ForeignKey *key)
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

	GetUserIdAndSecContext(&caller, &caller_context);
	SetUserIdAndSecContext(rowbranch_owner_of_relation(key->form->confrelid),
						   caller_context | SECURITY_LOCAL_USERID_CHANGE | SECURITY_NOFORCE_RLS);
	if (SPI_connect() != SPI_OK_CONNECT)
		elog(ERROR, "SPI_connect failed");
	if (SPI_execute_plan(check_of_the_key(key), values, NULL, false, 1) != SPI_OK_SELECT)
		elog(ERROR, "could not check foreign key \"%s\"", NameStr(key->form->conname));
	rows_found = SPI_processed;
	SPI_finish();
	SetUserIdAndSecContext(caller, caller_context);
	return rows_found > 0;
}

static SPIPlanPtr
check_of_the_key(ForeignKey *key)
{
	KeptCheck  *kept;
	bool		is_kept;

	if (kept_checks == NULL)
	{
		HASHCTL		shape = {.keysize = sizeof(Oid),.entrysize = sizeof(KeptCheck)};

		kept_checks = hash_create("pg_rowbranch foreign key checks", 32, &shape, HASH_ELEM | HASH_BLOBS);
	}
	kept = hash_search(kept_checks, &key->form->oid, HASH_ENTER, &is_kept);
	if (!is_kept)
		kept->plan = NULL;
	if (kept->plan != NULL && !SPI_plan_is_valid(kept->plan))
	{
		SPI_freeplan(kept->plan);
		kept->plan = NULL;
	}
	if (kept->plan == NULL)
	{
		SPIPlanPtr	prepared = SPI_prepare(check_text(key), key->column_count, key->types);

		if (prepared == NULL || SPI_keepplan(prepared) != 0)
			elog(ERROR, "could not prepare the check of foreign key \"%s\"", NameStr(key->form->conname));
		kept->plan = prepared;
	}
	return kept->plan;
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
raise_missing_row(Relay *event, ForeignKey *key, Datum *values)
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
