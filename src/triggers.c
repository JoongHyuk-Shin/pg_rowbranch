#include "postgres.h"

#include "access/htup_details.h"
#include "access/sysattr.h"
#include "access/table.h"
#include "catalog/namespace.h"
#include "catalog/pg_trigger.h"
#include "catalog/pg_type_d.h"
#include "commands/trigger.h"
#include "executor/executor.h"
#include "fmgr.h"
#include "lib/ilist.h"
#include "miscadmin.h"
#include "nodes/makefuncs.h"
#include "nodes/nodeFuncs.h"
#include "optimizer/optimizer.h"
#include "pgstat.h"
#include "rewrite/rewriteHandler.h"
#include "rewrite/rewriteManip.h"
#include "utils/builtins.h"
#include "utils/fmgroids.h"
#include "utils/lsyscache.h"
#include "utils/memutils.h"
#include "utils/rel.h"
#include "utils/tuplestore.h"

#include "rowbranch.h"

PG_FUNCTION_INFO_V1(rowbranch_fires_triggers);
PG_FUNCTION_INFO_V1(rowbranch_sort_written_rows);
PG_FUNCTION_INFO_V1(rowbranch_call_triggers_ahead);
PG_FUNCTION_INFO_V1(rowbranch_call_triggers_behind);

typedef struct StatedWrite
{
	Oid			table_oid;
	CmdType		command;
	Bitmapset  *assigned;
	Tuplestorestate *old_rows;
	Tuplestorestate *new_rows;
	bool		is_over;
} StatedWrite;

typedef struct TriggerLevel
{
	dlist_node	node;
	EState	   *estate;
	List	   *writes;
} TriggerLevel;

static dlist_head trigger_levels = DLIST_STATIC_INIT(trigger_levels);
static StatedWrite *write_ahead = NULL;

static bool is_to_be_called(Relation table, Trigger *trigger, int16 level, int16 timing, int16 written, Bitmapset *assigned, TupleTableSlot *old_row,
							TupleTableSlot *new_row);
static bool names_an_assigned_column(Trigger *trigger, Bitmapset *assigned);
static bool condition_holds(Relation table, Trigger *trigger, TupleTableSlot *old_row, TupleTableSlot *new_row);
static Node *read_depth_of_the_table(Node *node, void *context);
static void refuse_rows_of_the_statement(Relation table, Trigger *trigger);
static HeapTuple without_virtual_values(HeapTuple returned, TupleDesc columns);
static HeapTuple tuple_of(Relation table, TupleTableSlot *row);
static HeapTuple call_function_of(Trigger *trigger, TriggerData *given);
static bool has_statement_triggers(Oid table_oid);
static TupleTableSlot *write_as_stated(PlanState *write);
static TupleTableSlot *write_between_statement_triggers(PlanState *node);
static StatedWrite *begin_write(ModifyTableState *writer, CmdType command, bool names_columns);
static TriggerLevel *trigger_level(void);
static void forget_level(void *level);
static StatedWrite *write_of(TriggerLevel *level, Oid table_oid, CmdType command);
static void end_write(StatedWrite *write, EState *estate);
static Relation open_door(ResultRelInfo *door);
static void call_ahead(StatedWrite *write, EState *estate);
static void call_statement_triggers(StatedWrite *write, int16 timing);
static void put_row(Tuplestorestate *rows, TupleTableSlot *row, TupleTableSlot *layer_row);

Datum
rowbranch_fires_triggers(PG_FUNCTION_ARGS)
{
	PG_RETURN_BOOL(rowbranch_statement.writes == ROWS_ARE_WRITTEN_AS_STATED && !rowbranch_statement.is_of_a_merge);
}

bool
rowbranch_fires_in_the_session(Trigger *trigger)
{
	return trigger->tgenabled != TRIGGER_DISABLED &&
		trigger->tgenabled != (SessionReplicationRole == SESSION_REPLICATION_ROLE_REPLICA ? TRIGGER_FIRES_ON_ORIGIN : TRIGGER_FIRES_ON_REPLICA);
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
rowbranch_refuse_to_move_keys_under_triggers(Relation layer)
{
	Relation	table = table_open(rowbranch_table_of_the_layer(layer), NoLock);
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
	}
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
		if (!is_to_be_called(event->table, trigger, TRIGGER_TYPE_ROW, TRIGGER_TYPE_BEFORE, written, event->assigned, event->old_row, new_row))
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

	if (OidIsValid(event->only_constraint) ? trigger->tgconstraint != event->only_constraint : trigger->tgdeferrable)
		return;
	if (!is_to_be_called(event->table, trigger, TRIGGER_TYPE_ROW, TRIGGER_TYPE_AFTER, written, event->assigned, event->old_row, event->new_row))
		return;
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
is_to_be_called(Relation table, Trigger *trigger, int16 level, int16 timing, int16 written, Bitmapset *assigned, TupleTableSlot *old_row, TupleTableSlot *new_row)
{
	return !trigger->tgisinternal && TRIGGER_TYPE_MATCHES(trigger->tgtype, level, timing, written) &&
		rowbranch_fires_in_the_session(trigger) && (written != TRIGGER_TYPE_UPDATE || names_an_assigned_column(trigger, assigned)) &&
		condition_holds(table, trigger, old_row, new_row);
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
	Node	   *condition;
	bool		holds;

	if (trigger->tgqual == NULL)
		return true;
	estate = CreateExecutorState();
	rows = GetPerTupleExprContext(estate);
	condition = expand_generated_columns_in_expr(stringToNode(trigger->tgqual), table, PRS2_OLD_VARNO);
	condition = read_depth_of_the_table(expand_generated_columns_in_expr(condition, table, PRS2_NEW_VARNO), NULL);
	ChangeVarNodes(condition, PRS2_OLD_VARNO, INNER_VAR, 0);
	ChangeVarNodes(condition, PRS2_NEW_VARNO, OUTER_VAR, 0);
	rows->ecxt_innertuple = old_row;
	rows->ecxt_outertuple = new_row;
	holds = ExecQual(ExecPrepareQual(make_ands_implicit((Expr *) condition), estate), rows);
	FreeExecutorState(estate);
	return holds;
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
	else if (!is_of_a_merge)
		rowbranch_hide_from_the_statement_triggers(writer);
}

static TupleTableSlot *
write_as_stated(PlanState *write)
{
	RowbranchWriteKind write_that_reads_it = rowbranch_statement.writes;
	CommandId	command_of_the_caller = write->state->es_output_cid;
	TupleTableSlot *row;

	rowbranch_statement.writes = ROWS_ARE_WRITTEN_AS_STATED;
	if (write->instrument)
		InstrStartNode(write->instrument);
	row = write->ExecProcNodeReal(write);
	if (write->instrument)
		InstrStopNode(write->instrument, TupIsNull(row) ? 0.0 : 1.0);
	rowbranch_statement.writes = write_that_reads_it;
	write->state->es_output_cid = command_of_the_caller;
	return row;
}

void
rowbranch_hide_from_the_statement_triggers(ModifyTableState *writer)
{
	TransitionCaptureState *captured[] = {writer->mt_transition_capture, writer->mt_oc_transition_capture};
	TriggerDesc *triggers = writer->resultRelInfo->ri_TrigDesc;

	for (int nth = 0; nth < lengthof(captured); nth++)
	{
		if (captured[nth] == NULL)
			continue;
		captured[nth]->tcs_insert_new_table = false;
		captured[nth]->tcs_update_old_table = false;
		captured[nth]->tcs_update_new_table = false;
	}
	if (triggers != NULL)
		triggers->trig_insert_after_statement = triggers->trig_update_after_statement = false;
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
	const CmdType in_order[] = {CMD_INSERT, CMD_UPDATE, CMD_DELETE};
	StatedWrite *writes[lengthof(in_order)] = {NULL};
	int			commands = rowbranch_commands_stated(writer);
	TupleTableSlot *row;

	for (int nth = 0; nth < lengthof(in_order); nth++)
	{
		if (commands & 1 << in_order[nth])
			writes[nth] = begin_write(writer, in_order[nth], in_order[nth] == CMD_UPDATE);
	}
	if (writer->mt_merge_subcommands & MERGE_INSERT)
		writer->mt_merge_subcommands |= MERGE_UPDATE;
	row = write_as_stated(node);
	if (!TupIsNull(row) || was_over)
		return row;
	for (int nth = lengthof(in_order) - 1; nth >= 0; nth--)
	{
		if (writes[nth] != NULL)
			end_write(writes[nth], node->state);
	}
	return row;
}

static StatedWrite *
begin_write(ModifyTableState *writer, CmdType command, bool names_columns)
{
	Oid			table_oid = rowbranch_table_of_the_layer(writer->resultRelInfo->ri_RelationDesc);
	TriggerLevel *level = trigger_level();
	StatedWrite *write = write_of(level, table_oid, command);
	MemoryContext caller_context;

	if (write != NULL)
		return write;
	caller_context = MemoryContextSwitchTo(level->estate->es_query_cxt);
	write = palloc0(sizeof(StatedWrite));
	write->table_oid = table_oid;
	write->command = command;
	if (names_columns)
		write->assigned = rowbranch_columns_of_the_table(ExecGetAllUpdatedCols(writer->resultRelInfo, writer->ps.state));
	write->old_rows = tuplestore_begin_heap(true, false, work_mem);
	write->new_rows = tuplestore_begin_heap(true, false, work_mem);
	level->writes = lappend(level->writes, write);
	MemoryContextSwitchTo(caller_context);
	call_ahead(write, writer->ps.state);
	return write;
}

static TriggerLevel *
trigger_level(void)
{
	EState	   *estate = rowbranch_statement.trigger_level;
	dlist_iter	each;
	TriggerLevel *level;
	MemoryContextCallback *at_the_end;

	dlist_foreach(each, &trigger_levels)
	{
		level = dlist_container(TriggerLevel, node, each.cur);
		if (level->estate == estate)
			return level;
	}
	level = MemoryContextAllocZero(estate->es_query_cxt, sizeof(TriggerLevel));
	level->estate = estate;
	dlist_push_tail(&trigger_levels, &level->node);
	at_the_end = MemoryContextAllocZero(estate->es_query_cxt, sizeof(MemoryContextCallback));
	at_the_end->func = forget_level;
	at_the_end->arg = level;
	MemoryContextRegisterResetCallback(estate->es_query_cxt, at_the_end);
	return level;
}

static void
forget_level(void *level)
{
	dlist_delete(&((TriggerLevel *) level)->node);
}

void
rowbranch_free_rows_of_the_statement(void)
{
	dlist_iter	each;

	dlist_foreach(each, &trigger_levels)
	{
		TriggerLevel *level = dlist_container(TriggerLevel, node, each.cur);
		ListCell   *cell;

		if (level->estate != rowbranch_statement.trigger_level)
			continue;
		foreach(cell, level->writes)
		{
			StatedWrite *write = lfirst(cell);

			tuplestore_end(write->old_rows);
			tuplestore_end(write->new_rows);
		}
		level->writes = NIL;
	}
}

static StatedWrite *
write_of(TriggerLevel *level, Oid table_oid, CmdType command)
{
	ListCell   *cell;

	foreach(cell, level->writes)
	{
		StatedWrite *write = lfirst(cell);

		if (write->table_oid == table_oid && write->command == command)
			return write;
	}
	return NULL;
}

static void
end_write(StatedWrite *write, EState *estate)
{
	TriggerLevel *level = trigger_level();
	MemoryContext caller_context = MemoryContextSwitchTo(level->estate->es_query_cxt);
	ResultRelInfo *door = makeNode(ResultRelInfo);
	Relation	opened = open_door(door);

	write->is_over = true;
	level->writes = lappend(list_delete_ptr(level->writes, write), write);
	MemoryContextSwitchTo(caller_context);
	ExecASInsertTriggers(estate, door, NULL);
	table_close(opened, NoLock);
}

static Relation
open_door(ResultRelInfo *door)
{
	Relation	opened = table_open(get_relname_relid("door", get_namespace_oid("rowbranch_storage", false)), RowExclusiveLock);

	InitResultRelInfo(door, opened, 0, NULL, 0);
	return opened;
}

static void
call_ahead(StatedWrite *write, EState *estate)
{
	ResultRelInfo *door = makeNode(ResultRelInfo);
	Relation	opened = open_door(door);
	TupleTableSlot *nothing = MakeSingleTupleTableSlot(RelationGetDescr(opened), &TTSOpsVirtual);

	write_ahead = write;
	(void) ExecBRInsertTriggers(estate, door, ExecStoreAllNullTuple(nothing));
	ExecDropSingleTupleTableSlot(nothing);
	table_close(opened, NoLock);
}

Datum
rowbranch_call_triggers_ahead(PG_FUNCTION_ARGS)
{
	StatedWrite *write = write_ahead;

	write_ahead = NULL;
	if (write != NULL)
		call_statement_triggers(write, write->is_over ? TRIGGER_TYPE_AFTER : TRIGGER_TYPE_BEFORE);
	return PointerGetDatum(NULL);
}

Datum
rowbranch_call_triggers_behind(PG_FUNCTION_ARGS)
{
	ListCell   *cell;

	if (rowbranch_statement.trigger_level == NULL)
		return PointerGetDatum(NULL);
	foreach(cell, trigger_level()->writes)
	{
		StatedWrite *write = lfirst(cell);

		if (write->is_over)
			call_statement_triggers(write, TRIGGER_TYPE_AFTER);
	}
	return PointerGetDatum(NULL);
}

static void
call_statement_triggers(StatedWrite *write, int16 timing)
{
	Relation	table = table_open(write->table_oid, AccessShareLock);
	TriggerDesc *triggers = CopyTriggerDesc(table->trigdesc);
	int16		written = write->command == CMD_INSERT ? TRIGGER_TYPE_INSERT : write->command == CMD_UPDATE ? TRIGGER_TYPE_UPDATE :
		write->command == CMD_DELETE ? TRIGGER_TYPE_DELETE : TRIGGER_TYPE_TRUNCATE;

	for (int nth = 0; triggers != NULL && nth < triggers->numtriggers; nth++)
	{
		Trigger    *trigger = &triggers->triggers[nth];
		TriggerData given = {.tg_relation = table,.tg_updatedcols = write->assigned};

		if (!is_to_be_called(table, trigger, TRIGGER_TYPE_STATEMENT, timing, written, write->assigned, NULL, NULL))
			continue;
		given.tg_event = (timing == TRIGGER_TYPE_BEFORE ? TRIGGER_EVENT_BEFORE : TRIGGER_EVENT_AFTER) |
			(written == TRIGGER_TYPE_INSERT ? TRIGGER_EVENT_INSERT : written == TRIGGER_TYPE_UPDATE ? TRIGGER_EVENT_UPDATE :
			 written == TRIGGER_TYPE_DELETE ? TRIGGER_EVENT_DELETE : TRIGGER_EVENT_TRUNCATE);
		given.tg_oldtable = trigger->tgoldtable != NULL ? write->old_rows : NULL;
		given.tg_newtable = trigger->tgnewtable != NULL ? write->new_rows : NULL;
		(void) call_function_of(trigger, &given);
	}
	table_close(table, NoLock);
}

void
rowbranch_call_truncate_triggers(Oid table_oid, bool is_over)
{
	EState	   *estate = CreateExecutorState();
	StatedWrite truncate = {.table_oid = table_oid,.command = CMD_UTILITY,.is_over = is_over};

	call_ahead(&truncate, estate);
	FreeExecutorState(estate);
}

Datum
rowbranch_sort_written_rows(PG_FUNCTION_ARGS)
{
	TriggerData *fired = (TriggerData *) fcinfo->context;
	bool		is_update = TRIGGER_FIRED_BY_UPDATE(fired->tg_event);
	TupleDesc	layer_columns = RelationGetDescr(fired->tg_relation);
	Oid			table_oid = rowbranch_table_of_the_layer(fired->tg_relation);
	Relation	table;
	TriggerLevel *level;
	StatedWrite *insert;
	StatedWrite *update;
	StatedWrite *delete;
	TupleTableSlot *old_layer_row;
	TupleTableSlot *new_layer_row;
	TupleTableSlot *row;

	if (rowbranch_statement.trigger_level == NULL)
		return PointerGetDatum(NULL);
	level = trigger_level();
	insert = write_of(level, table_oid, CMD_INSERT);
	update = write_of(level, table_oid, CMD_UPDATE);
	delete = write_of(level, table_oid, CMD_DELETE);
	table = table_open(table_oid, AccessShareLock);
	row = MakeSingleTupleTableSlot(RelationGetDescr(table), &TTSOpsVirtual);
	old_layer_row = MakeSingleTupleTableSlot(layer_columns, &TTSOpsMinimalTuple);
	new_layer_row = MakeSingleTupleTableSlot(layer_columns, &TTSOpsMinimalTuple);
	tuplestore_rescan(fired->tg_newtable);
	if (is_update)
		tuplestore_rescan(fired->tg_oldtable);
	while (tuplestore_gettupleslot(fired->tg_newtable, true, false, new_layer_row) &&
		   (!is_update || tuplestore_gettupleslot(fired->tg_oldtable, true, false, old_layer_row)))
	{
		bool		was_there = is_update && !rowbranch_is_dead(old_layer_row);
		bool		is_there = !rowbranch_is_dead(new_layer_row);
		StatedWrite *write = !was_there ? insert : is_there ? update : delete;

		if (write != NULL && was_there)
			put_row(write->old_rows, row, old_layer_row);
		if (write != NULL && is_there)
			put_row(write->new_rows, row, new_layer_row);
	}
	ExecDropSingleTupleTableSlot(row);
	ExecDropSingleTupleTableSlot(old_layer_row);
	ExecDropSingleTupleTableSlot(new_layer_row);
	table_close(table, NoLock);
	return PointerGetDatum(NULL);
}

static void
put_row(Tuplestorestate *rows, TupleTableSlot *row, TupleTableSlot *layer_row)
{
	tuplestore_puttupleslot(rows, rowbranch_store_row_of_the_table(row, layer_row));
}
