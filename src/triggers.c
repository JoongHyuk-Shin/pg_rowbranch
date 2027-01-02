#include "postgres.h"

#include "access/htup_details.h"
#include "access/sysattr.h"
#include "access/table.h"
#include "catalog/pg_trigger.h"
#include "catalog/pg_type_d.h"
#include "commands/trigger.h"
#include "executor/executor.h"
#include "executor/instrument.h"
#include "fmgr.h"
#include "miscadmin.h"
#include "nodes/makefuncs.h"
#include "nodes/nodeFuncs.h"
#include "optimizer/optimizer.h"
#include "pgstat.h"
#include "rewrite/rewriteHandler.h"
#include "rewrite/rewriteManip.h"
#include "utils/builtins.h"
#include "utils/fmgroids.h"
#include "utils/rel.h"

#include "rowbranch.h"

PG_FUNCTION_INFO_V1(rowbranch_fires_triggers);
PG_FUNCTION_INFO_V1(rowbranch_is_fired);
PG_FUNCTION_INFO_V1(rowbranch_is_fired_by_a_key_move);

typedef struct FollowedTrigger
{
	Oid			table_oid;
	Trigger    *trigger;
	ValueWatched *value;
	ExprState  *condition;
	ExprContext *rows;
	TupleTableSlot *old_row;
	TupleTableSlot *new_row;
	TupleTableSlot *old_row_with_its_writer;
} FollowedTrigger;

static bool is_fired_by_the_row(FunctionCallInfo asked);
static bool is_row_of(Relation layer, TupleTableSlot *row);
static FollowedTrigger *follow_trigger(Oid trigger_oid, ModifyTableState *writer);
static bool is_asked_for_the_key(FollowedTrigger *followed, TupleTableSlot *old_layer_row, TupleTableSlot *old_row, TupleTableSlot *new_row);
static TupleTableSlot *with_its_writer(FollowedTrigger *followed, Relation table, TupleTableSlot *old_layer_row, TupleTableSlot *old_row);
static bool is_asked_about_the_value(FollowedTrigger *followed, ModifyTableState *writer, TupleTableSlot *old_row, TupleTableSlot *new_row);
static bool is_of_the_write(Trigger *trigger, int16 timing, int16 written, Bitmapset *assigned);
static bool names_an_assigned_column(Trigger *trigger, Bitmapset *assigned);
static bool condition_holds(Relation table, Trigger *trigger, TupleTableSlot *old_row, TupleTableSlot *new_row);
static Node *condition_of(Trigger *trigger, Relation table);
static Node *read_depth_of_the_table(Node *node, void *context);
static void refuse_rows_of_the_statement(Relation table, Trigger *trigger);
static HeapTuple without_virtual_values(HeapTuple returned, TupleDesc columns);
static HeapTuple tuple_of(Relation table, TupleTableSlot *row);
static HeapTuple call_function_of(Trigger *trigger, TriggerData *given);
static bool has_statement_triggers(Oid table_oid);
static TupleTableSlot *write_as_stated(PlanState *write);
static TupleTableSlot *write_between_statement_triggers(PlanState *node);
static void fire_ahead_of_the_write(ModifyTableState *writer);
static void fire_behind_the_write(ModifyTableState *writer);
static ResultRelInfo *open_table_written(ModifyTableState *writer);

Datum
rowbranch_fires_triggers(PG_FUNCTION_ARGS)
{
	PG_RETURN_BOOL(rowbranch_statement.writes == ROWS_ARE_WRITTEN_AS_STATED && !rowbranch_statement.is_of_a_merge);
}

Datum
rowbranch_is_fired(PG_FUNCTION_ARGS)
{
	PG_RETURN_BOOL(rowbranch_statement.writes == ROWS_ARE_WRITTEN_AS_STATED && is_fired_by_the_row(fcinfo));
}

Datum
rowbranch_is_fired_by_a_key_move(PG_FUNCTION_ARGS)
{
	PG_RETURN_BOOL(rowbranch_statement.writes == KEYS_ARE_MOVED && is_fired_by_the_row(fcinfo));
}

static bool
is_fired_by_the_row(FunctionCallInfo asked)
{
	ModifyTableState *writer = rowbranch_statement.writer;
	FollowedTrigger *followed = asked->flinfo->fn_extra;
	ExprContext *written_rows;
	TupleTableSlot *old_row = NULL;
	TupleTableSlot *new_row = NULL;
	Bitmapset  *assigned = NULL;
	int16		written;

	if (writer == NULL || asked->flinfo->fn_mcxt != writer->ps.state->es_query_cxt)
		return false;
	written_rows = GetPerTupleExprContext(writer->ps.state);
	if (!is_row_of(writer->resultRelInfo->ri_RelationDesc, written_rows->ecxt_outertuple))
		return false;
	if (followed == NULL)
		asked->flinfo->fn_extra = followed = follow_trigger(DatumGetObjectId(asked->args[0].value), writer);
	if (followed->trigger == NULL)
		return false;
	if (is_row_of(writer->resultRelInfo->ri_RelationDesc, written_rows->ecxt_innertuple) && !rowbranch_is_dead(written_rows->ecxt_innertuple))
		old_row = followed->old_row;
	if (!rowbranch_is_dead(written_rows->ecxt_outertuple))
		new_row = followed->new_row;
	if (old_row == NULL && new_row == NULL)
		return false;
	written = old_row == NULL ? TRIGGER_TYPE_INSERT : new_row != NULL || rowbranch_statement.writes == KEYS_ARE_MOVED ? TRIGGER_TYPE_UPDATE : TRIGGER_TYPE_DELETE;
	if (written == TRIGGER_TYPE_UPDATE && followed->trigger->tgnattr > 0)
		assigned = rowbranch_columns_of_the_table(ExecGetAllUpdatedCols(writer->resultRelInfo, writer->ps.state));
	if (!is_of_the_write(followed->trigger, TRIGGER_TYPE_AFTER, written, assigned))
		return false;
	if (old_row != NULL)
		(void) rowbranch_store_row_of_the_table(old_row, written_rows->ecxt_innertuple);
	if (new_row != NULL)
		(void) rowbranch_store_row_of_the_table(new_row, written_rows->ecxt_outertuple);
	if (RI_FKey_trigger_type(followed->trigger->tgfoid) != RI_TRIGGER_NONE)
		return is_asked_for_the_key(followed, written_rows->ecxt_innertuple, old_row, new_row);
	if (followed->value != NULL)
		return new_row != NULL && is_asked_about_the_value(followed, writer, old_row, new_row);
	if (rowbranch_statement.is_of_a_merge)
		return false;
	ResetExprContext(followed->rows);
	followed->rows->ecxt_innertuple = old_row;
	followed->rows->ecxt_outertuple = new_row;
	return ExecQual(followed->condition, followed->rows);
}

static bool
is_row_of(Relation layer, TupleTableSlot *row)
{
	return !TupIsNull(row) && row->tts_tupleDescriptor->tdtypeid == layer->rd_rel->reltype;
}

static FollowedTrigger *
follow_trigger(Oid trigger_oid, ModifyTableState *writer)
{
	EState	   *estate = writer->ps.state;
	MemoryContext caller_context = MemoryContextSwitchTo(estate->es_query_cxt);
	Relation	table = table_open(rowbranch_table_of_the_layer(writer->resultRelInfo->ri_RelationDesc), AccessShareLock);
	FollowedTrigger *followed = palloc0(sizeof(FollowedTrigger));

	followed->table_oid = RelationGetRelid(table);
	followed->trigger = rowbranch_copy_trigger(table, trigger_oid);
	if (followed->trigger != NULL && followed->trigger->tgfoid == F_UNIQUE_KEY_RECHECK)
		followed->value = rowbranch_watch_the_value(table, followed->trigger->tgconstrindid, writer);
	followed->rows = CreateExprContext(estate);
	followed->old_row = rowbranch_empty_row_of(table, CreateTupleDescCopy(RelationGetDescr(table)));
	followed->new_row = rowbranch_empty_row_of(table, CreateTupleDescCopy(RelationGetDescr(table)));
	followed->old_row_with_its_writer = MakeSingleTupleTableSlot(followed->old_row->tts_tupleDescriptor, &TTSOpsHeapTuple);
	if (followed->trigger != NULL && followed->trigger->tgqual != NULL)
		followed->condition = ExecPrepareQual(make_ands_implicit((Expr *) condition_of(followed->trigger, table)), estate);
	table_close(table, NoLock);
	MemoryContextSwitchTo(caller_context);
	return followed;
}

static bool
is_asked_for_the_key(FollowedTrigger *followed, TupleTableSlot *old_layer_row, TupleTableSlot *old_row, TupleTableSlot *new_row)
{
	Relation	table;
	bool		is_asked;

	if (old_row == NULL)
		return true;
	table = table_open(followed->table_oid, NoLock);
	if (RI_FKey_trigger_type(followed->trigger->tgfoid) == RI_TRIGGER_PK)
		is_asked = RI_FKey_pk_upd_check_required(followed->trigger, table, old_row, new_row);
	else
		is_asked = RI_FKey_fk_upd_check_required(followed->trigger, table, with_its_writer(followed, table, old_layer_row, old_row), new_row);
	table_close(table, NoLock);
	return is_asked;
}

static TupleTableSlot *
with_its_writer(FollowedTrigger *followed, Relation table, TupleTableSlot *old_layer_row, TupleTableSlot *old_row)
{
	HeapTuple	old_tuple = tuple_of(table, old_row);
	bool		is_a_copy;
	HeapTuple	old_layer_tuple = ExecFetchSlotHeapTuple(old_layer_row, false, &is_a_copy);

	HeapTupleHeaderSetXmin(old_tuple->t_data, rowbranch_is_written_by_this_transaction(old_layer_tuple) ? GetCurrentTransactionId() : FrozenTransactionId);
	if (is_a_copy)
		heap_freetuple(old_layer_tuple);
	return ExecStoreHeapTuple(old_tuple, followed->old_row_with_its_writer, false);
}

static bool
is_asked_about_the_value(FollowedTrigger *followed, ModifyTableState *writer, TupleTableSlot *old_row, TupleTableSlot *new_row)
{
	Relation	table = table_open(followed->table_oid, NoLock);
	bool		is_asked = rowbranch_is_asked_about_the_value(followed->value, table, writer, old_row, new_row);

	table_close(table, NoLock);
	return is_asked;
}

static bool
is_of_the_write(Trigger *trigger, int16 timing, int16 written, Bitmapset *assigned)
{
	return TRIGGER_TYPE_MATCHES(trigger->tgtype, TRIGGER_TYPE_ROW, timing, written) && rowbranch_fires_in_the_session(trigger) &&
		(written != TRIGGER_TYPE_UPDATE || names_an_assigned_column(trigger, assigned));
}

TriggerData *
rowbranch_fired_for_a_row(FunctionCallInfo fcinfo, const char *function_name, bool is_before)
{
	TriggerData *fired = (TriggerData *) fcinfo->context;

	if (!CALLED_AS_TRIGGER(fcinfo) || !TRIGGER_FIRED_FOR_ROW(fired->tg_event) ||
		!(is_before ? TRIGGER_FIRED_BEFORE(fired->tg_event) : TRIGGER_FIRED_AFTER(fired->tg_event)))
		ereport(ERROR,
				(errcode(ERRCODE_E_R_I_E_TRIGGER_PROTOCOL_VIOLATED),
				 errmsg("rowbranch.%s() must be fired as %s ROW trigger", function_name, is_before ? "a BEFORE" : "an AFTER")));
	return fired;
}

bool
rowbranch_fires_in_the_session(Trigger *trigger)
{
	return trigger->tgenabled != TRIGGER_DISABLED &&
		trigger->tgenabled != (SessionReplicationRole == SESSION_REPLICATION_ROLE_REPLICA ? TRIGGER_FIRES_ON_ORIGIN : TRIGGER_FIRES_ON_REPLICA);
}

Trigger *
rowbranch_copy_trigger(Relation table, Oid trigger_oid)
{
	for (int nth = 0; table->trigdesc != NULL && nth < table->trigdesc->numtriggers; nth++)
	{
		TriggerDesc it_alone = {.triggers = &table->trigdesc->triggers[nth], .numtriggers = 1};

		if (it_alone.triggers->tgoid == trigger_oid)
			return CopyTriggerDesc(&it_alone)->triggers;
	}
	return NULL;
}

bool
rowbranch_trigger_may_assign(Oid table_oid)
{
	Relation	table = table_open(table_oid, NoLock);
	TriggerDesc *triggers = table->trigdesc;
	bool		may_assign = false;

	for (int nth = 0; triggers != NULL && nth < triggers->numtriggers; nth++)
	{
		Trigger    *trigger = &triggers->triggers[nth];

		if (!trigger->tgisinternal && trigger->tgenabled != TRIGGER_DISABLED &&
			TRIGGER_TYPE_MATCHES(trigger->tgtype, TRIGGER_TYPE_ROW, TRIGGER_TYPE_BEFORE, TRIGGER_TYPE_UPDATE))
			may_assign = true;
	}
	table_close(table, NoLock);
	return may_assign;
}

void
rowbranch_refuse_to_move_keys_under_triggers(Oid table_oid)
{
	Relation	table = table_open(table_oid, AccessShareLock);
	TriggerDesc *triggers = table->trigdesc;

	for (int nth = 0; triggers != NULL && nth < triggers->numtriggers; nth++)
	{
		Trigger    *trigger = &triggers->triggers[nth];

		if (!trigger->tgisinternal && TRIGGER_FOR_UPDATE(trigger->tgtype) && rowbranch_fires_in_the_session(trigger))
			ereport(ERROR,
					(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
					 errmsg("a key of \"%s\" cannot be updated from a session on branch \"%s\" while the table has UPDATE trigger \"%s\"",
							RelationGetRelationName(table), rowbranch_branch_of_the_session(), trigger->tgname)));
	}
	table_close(table, NoLock);
}

void
rowbranch_silence_triggers(EState *estate)
{
	ListCell   *cell;

	foreach(cell, estate->es_opened_result_relations)
	{
		ResultRelInfo *written = lfirst(cell);
		TriggerDesc *triggers = written->ri_TrigDesc;

		if (triggers == NULL || !rowbranch_is_enabled_table(RelationGetRelid(written->ri_RelationDesc)))
			continue;
		for (int nth = 0; nth < triggers->numtriggers; nth++)
		{
			if (!triggers->triggers[nth].tgisinternal)
				triggers->triggers[nth].tgenabled = TRIGGER_DISABLED;
		}
		triggers->trig_insert_before_statement = triggers->trig_update_before_statement = triggers->trig_delete_before_statement = false;
	}
	foreach(cell, estate->es_auxmodifytables)
		castNode(ModifyTableState, lfirst(cell))->mt_transition_capture = NULL;
}

bool
rowbranch_call_before_row_triggers(RowbranchRowEvent *event, HeapTuple *replaced)
{
	TriggerDesc *triggers = CopyTriggerDesc(event->table->trigdesc);
	int16		written = event->old_row == NULL ? TRIGGER_TYPE_INSERT : event->new_row == NULL ? TRIGGER_TYPE_DELETE : TRIGGER_TYPE_UPDATE;
	HeapTuple	old_tuple = tuple_of(event->table, event->old_row);
	HeapTuple	stated_tuple = tuple_of(event->table, event->new_row);
	HeapTuple	new_tuple = stated_tuple;
	TupleTableSlot *new_row = event->new_row == NULL ? NULL : MakeSingleTupleTableSlot(RelationGetDescr(event->table), &TTSOpsHeapTuple);
	bool		is_kept = true;

	for (int nth = 0; is_kept && triggers != NULL && nth < triggers->numtriggers; nth++)
	{
		Trigger    *trigger = &triggers->triggers[nth];
		TriggerData given = {.tg_relation = event->table,.tg_updatedcols = event->assigned};
		HeapTuple	returned;

		if (new_row != NULL)
			ExecForceStoreHeapTuple(new_tuple, new_row, false);
		if (!is_of_the_write(trigger, TRIGGER_TYPE_BEFORE, written, event->assigned) || !condition_holds(event->table, trigger, event->old_row, new_row))
			continue;
		given.tg_event = TRIGGER_EVENT_ROW | TRIGGER_EVENT_BEFORE |
			(written == TRIGGER_TYPE_INSERT ? TRIGGER_EVENT_INSERT : written == TRIGGER_TYPE_DELETE ? TRIGGER_EVENT_DELETE : TRIGGER_EVENT_UPDATE);
		given.tg_trigtuple = written == TRIGGER_TYPE_INSERT ? new_tuple : old_tuple;
		given.tg_trigslot = written == TRIGGER_TYPE_INSERT ? new_row : event->old_row;
		given.tg_newtuple = written == TRIGGER_TYPE_UPDATE ? new_tuple : NULL;
		given.tg_newslot = written == TRIGGER_TYPE_UPDATE ? new_row : NULL;
		returned = call_function_of(trigger, &given);
		is_kept = returned != NULL;
		if (written != TRIGGER_TYPE_DELETE)
			new_tuple = returned == NULL || returned == new_tuple ? returned : without_virtual_values(returned, RelationGetDescr(event->table));
	}
	if (new_row != NULL)
		ExecDropSingleTupleTableSlot(new_row);
	*replaced = new_tuple == stated_tuple ? NULL : new_tuple;
	return is_kept;
}

static HeapTuple
without_virtual_values(HeapTuple returned, TupleDesc columns)
{
	for (int attno = 1; attno <= columns->natts; attno++)
	{
		Datum		no_value = (Datum) 0;
		bool		is_null = true;

		if (TupleDescAttr(columns, attno - 1)->attgenerated == ATTRIBUTE_GENERATED_VIRTUAL && !heap_attisnull(returned, attno, columns))
			returned = heap_modify_tuple_by_cols(returned, columns, 1, &attno, &no_value, &is_null);
	}
	return returned;
}

void
rowbranch_call_after_row_trigger(RowbranchRowEvent *event, Trigger *trigger)
{
	int16		written = event->old_row == NULL ? TRIGGER_TYPE_INSERT : event->new_row == NULL ? TRIGGER_TYPE_DELETE : TRIGGER_TYPE_UPDATE;
	TriggerData given = {.tg_relation = event->table,.tg_updatedcols = event->assigned};

	refuse_rows_of_the_statement(event->table, trigger);
	given.tg_event = TRIGGER_EVENT_ROW | TRIGGER_EVENT_AFTER |
		(written == TRIGGER_TYPE_INSERT ? TRIGGER_EVENT_INSERT : written == TRIGGER_TYPE_DELETE ? TRIGGER_EVENT_DELETE : TRIGGER_EVENT_UPDATE);
	given.tg_trigslot = written == TRIGGER_TYPE_INSERT ? event->new_row : event->old_row;
	given.tg_newslot = written == TRIGGER_TYPE_UPDATE ? event->new_row : NULL;
	given.tg_trigtuple = tuple_of(event->table, given.tg_trigslot);
	given.tg_newtuple = tuple_of(event->table, given.tg_newslot);
	(void) call_function_of(trigger, &given);
}

static bool
names_an_assigned_column(Trigger *trigger, Bitmapset *assigned)
{
	if (trigger->tgnattr == 0 || assigned == NULL)
		return true;
	for (int nth = 0; nth < trigger->tgnattr; nth++)
	{
		if (bms_is_member(trigger->tgattr[nth] - FirstLowInvalidHeapAttributeNumber, assigned))
			return true;
	}
	return false;
}

static bool
condition_holds(Relation table, Trigger *trigger, TupleTableSlot *old_row, TupleTableSlot *new_row)
{
	EState	   *estate;
	ExprContext *rows;
	bool		holds;

	if (trigger->tgqual == NULL)
		return true;
	estate = CreateExecutorState();
	rows = GetPerTupleExprContext(estate);
	rows->ecxt_innertuple = old_row;
	rows->ecxt_outertuple = new_row;
	holds = ExecQual(ExecPrepareQual(make_ands_implicit((Expr *) read_depth_of_the_table(condition_of(trigger, table), NULL)), estate), rows);
	FreeExecutorState(estate);
	return holds;
}

static Node *
condition_of(Trigger *trigger, Relation table)
{
	Node	   *condition = expand_generated_columns_in_expr(stringToNode(trigger->tgqual), table, PRS2_OLD_VARNO);

	condition = expand_generated_columns_in_expr(condition, table, PRS2_NEW_VARNO);
	ChangeVarNodes(condition, PRS2_OLD_VARNO, INNER_VAR, 0);
	ChangeVarNodes(condition, PRS2_NEW_VARNO, OUTER_VAR, 0);
	return condition;
}

static Node *
read_depth_of_the_table(Node *node, void *context)
{
	if (node == NULL)
		return NULL;
	if (IsA(node, FuncExpr) && ((FuncExpr *) node)->funcid == F_PG_TRIGGER_DEPTH)
		return (Node *) makeFuncExpr(F_INT4MI, INT4OID,
									 list_make2(node, makeConst(INT4OID, -1, InvalidOid, sizeof(int32), Int32GetDatum(1), false, true)),
									 InvalidOid, InvalidOid, COERCE_EXPLICIT_CALL);
	return expression_tree_mutator(node, read_depth_of_the_table, context);
}

static void
refuse_rows_of_the_statement(Relation table, Trigger *trigger)
{
	if (trigger->tgoldtable != NULL || trigger->tgnewtable != NULL)
		ereport(ERROR,
				(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
				 errmsg("row trigger \"%s\" of \"%s\" reads a transition table, which a write from a session on branch \"%s\" does not give it",
						trigger->tgname, RelationGetRelationName(table), rowbranch_branch_of_the_session())));
}

static HeapTuple
tuple_of(Relation table, TupleTableSlot *row)
{
	HeapTuple	tuple;

	if (row == NULL)
		return NULL;
	tuple = ExecCopySlotHeapTuple(row);
	tuple->t_tableOid = RelationGetRelid(table);
	return tuple;
}

static HeapTuple
call_function_of(Trigger *trigger, TriggerData *given)
{
	bool		is_inside_a_relay = rowbranch_set_relay_under_way(false);
	Oid			caller;
	int			caller_context;
	FmgrInfo	function;
	PgStat_FunctionCallUsage usage;
	LOCAL_FCINFO(call, 0);
	Datum		returned;

	GetUserIdAndSecContext(&caller, &caller_context);
	SetUserIdAndSecContext(caller, caller_context & ~SECURITY_NOFORCE_RLS);
	given->type = T_TriggerData;
	given->tg_trigger = trigger;
	fmgr_info(trigger->tgfoid, &function);
	InitFunctionCallInfoData(*call, &function, 0, InvalidOid, (Node *) given, NULL);
	pgstat_init_function_usage(call, &usage);
	returned = FunctionCallInvoke(call);
	pgstat_end_function_usage(&usage, true);
	if (call->isnull)
		ereport(ERROR,
				(errcode(ERRCODE_E_R_I_E_TRIGGER_PROTOCOL_VIOLATED),
				 errmsg("trigger function %u returned null value", trigger->tgfoid)));
	SetUserIdAndSecContext(caller, caller_context);
	(void) rowbranch_set_relay_under_way(is_inside_a_relay);
	return (HeapTuple) DatumGetPointer(returned);
}

void
rowbranch_watch_write(ModifyTableState *writer, bool is_of_a_merge)
{
	int			commands = rowbranch_commands_stated(writer);

	if (commands == 1 << CMD_DELETE)
		rowbranch_ask_no_check(writer);
	if (commands != 0)
		writer->ps.ExecProcNode = !is_of_a_merge && has_statement_triggers(rowbranch_table_of_the_layer(writer->resultRelInfo->ri_RelationDesc)) ?
			write_between_statement_triggers : write_as_stated;
}

static TupleTableSlot *
write_as_stated(PlanState *write)
{
	RowbranchWriteKind write_that_reads_it = rowbranch_statement.writes;
	ModifyTableState *writer_that_reads_it = rowbranch_statement.writer;
	CommandId	command_of_the_caller = write->state->es_output_cid;
	CommandId	command_that_reads_it = rowbranch_statement.command;
	TupleTableSlot *row;

	rowbranch_statement.writes = ROWS_ARE_WRITTEN_AS_STATED;
	rowbranch_statement.writer = castNode(ModifyTableState, write);
	rowbranch_statement.command = command_of_the_caller;
	if (write->instrument)
		InstrStartNode(write->instrument);
	row = write->ExecProcNodeReal(write);
	if (write->instrument)
		InstrStopNode(write->instrument, TupIsNull(row) ? 0.0 : 1.0);
	rowbranch_statement.writes = write_that_reads_it;
	rowbranch_statement.writer = writer_that_reads_it;
	rowbranch_statement.command = command_that_reads_it;
	write->state->es_output_cid = command_of_the_caller;
	if (TupIsNull(row))
		rowbranch_refuse_rows_left_on_no_branch(castNode(ModifyTableState, write));
	return row;
}

static bool
has_statement_triggers(Oid table_oid)
{
	Relation	table = table_open(table_oid, NoLock);
	TriggerDesc *triggers = table->trigdesc;
	bool		has_one = false;

	for (int nth = 0; triggers != NULL && nth < triggers->numtriggers; nth++)
	{
		if (!triggers->triggers[nth].tgisinternal && !TRIGGER_FOR_ROW(triggers->triggers[nth].tgtype))
			has_one = true;
	}
	table_close(table, NoLock);
	return has_one;
}

static TupleTableSlot *
write_between_statement_triggers(PlanState *node)
{
	ModifyTableState *writer = castNode(ModifyTableState, node);
	bool		was_over = writer->mt_done;
	TupleTableSlot *row;

	if (writer->fireBSTriggers)
		fire_ahead_of_the_write(writer);
	row = write_as_stated(node);
	if (TupIsNull(row) && !was_over)
		fire_behind_the_write(writer);
	return row;
}

static void
fire_ahead_of_the_write(ModifyTableState *writer)
{
	EState	   *estate = writer->ps.state;
	int			commands = rowbranch_commands_stated(writer);
	ResultRelInfo *written = open_table_written(writer);

	if (commands & 1 << CMD_INSERT)
		ExecBSInsertTriggers(estate, written);
	if (commands & 1 << CMD_UPDATE)
		ExecBSUpdateTriggers(estate, written);
	if (commands & 1 << CMD_DELETE)
		ExecBSDeleteTriggers(estate, written);
	table_close(written->ri_RelationDesc, NoLock);
}

static void
fire_behind_the_write(ModifyTableState *writer)
{
	EState	   *estate = writer->ps.state;
	int			commands = rowbranch_commands_stated(writer);
	ResultRelInfo *written = open_table_written(writer);
	Oid			table_oid = RelationGetRelid(written->ri_RelationDesc);

	if (commands & 1 << CMD_DELETE)
		ExecASDeleteTriggers(estate, written, MakeTransitionCaptureState(written->ri_TrigDesc, table_oid, CMD_DELETE));
	if (commands & 1 << CMD_UPDATE)
		ExecASUpdateTriggers(estate, written, MakeTransitionCaptureState(written->ri_TrigDesc, table_oid, CMD_UPDATE));
	if (commands & 1 << CMD_INSERT)
		ExecASInsertTriggers(estate, written, MakeTransitionCaptureState(written->ri_TrigDesc, table_oid, CMD_INSERT));
	table_close(written->ri_RelationDesc, NoLock);
}

static ResultRelInfo *
open_table_written(ModifyTableState *writer)
{
	ResultRelInfo *written = makeNode(ResultRelInfo);

	InitResultRelInfo(written, table_open(rowbranch_table_of_the_layer(writer->resultRelInfo->ri_RelationDesc), NoLock), 0, NULL, 0);
	if (rowbranch_commands_stated(writer) & 1 << CMD_UPDATE)
		written->ri_extraUpdatedCols = rowbranch_columns_of_the_table(ExecGetAllUpdatedCols(writer->resultRelInfo, writer->ps.state));
	written->ri_extraUpdatedCols_valid = true;
	return written;
}

void
rowbranch_put_in_transition_tables(RowbranchRowEvent *event)
{
	CmdType		command = event->old_row == NULL ? CMD_INSERT : event->new_row == NULL ? CMD_DELETE : CMD_UPDATE;
	TransitionCaptureState *captured = MakeTransitionCaptureState(event->table->trigdesc, RelationGetRelid(event->table), command);
	ResultRelInfo *written;
	EState	   *estate;

	if (captured == NULL)
		return;
	written = makeNode(ResultRelInfo);
	written->ri_RelationDesc = event->table;
	written->ri_TrigOldSlot = event->old_row;
	written->ri_extraUpdatedCols_valid = true;
	estate = CreateExecutorState();
	if (command == CMD_INSERT)
		ExecARInsertTriggers(estate, written, event->new_row, NIL, captured);
	else if (command == CMD_DELETE)
		ExecARDeleteTriggers(estate, written, NULL, tuple_of(event->table, event->old_row), captured, false);
	else
		ExecARUpdateTriggers(estate, written, NULL, NULL, NULL, tuple_of(event->table, event->old_row), event->new_row, NIL, captured, false);
	FreeExecutorState(estate);
}

void
rowbranch_call_truncate_triggers(Oid table_oid, bool is_over)
{
	EState	   *estate = CreateExecutorState();
	ResultRelInfo *truncated = makeNode(ResultRelInfo);

	InitResultRelInfo(truncated, table_open(table_oid, AccessShareLock), 0, NULL, 0);
	for (int nth = 0; truncated->ri_TrigDesc != NULL && nth < truncated->ri_TrigDesc->numtriggers; nth++)
	{
		if (truncated->ri_TrigDesc->triggers[nth].tgisinternal)
			truncated->ri_TrigDesc->triggers[nth].tgenabled = TRIGGER_DISABLED;
	}
	estate->es_opened_result_relations = list_make1(truncated);
	AfterTriggerBeginQuery();
	if (is_over)
		ExecASTruncateTriggers(estate, truncated);
	else
		ExecBSTruncateTriggers(estate, truncated);
	AfterTriggerEndQuery(estate);
	table_close(truncated->ri_RelationDesc, NoLock);
	FreeExecutorState(estate);
}
