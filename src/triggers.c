#include "postgres.h"

#include "access/attmap.h"
#include "access/genam.h"
#include "access/htup_details.h"
#include "access/relation.h"
#include "access/table.h"
#include "catalog/indexing.h"
#include "catalog/namespace.h"
#include "catalog/objectaccess.h"
#include "catalog/objectaddress.h"
#include "catalog/pg_class.h"
#include "catalog/pg_trigger.h"
#include "catalog/pg_type_d.h"
#include "commands/comment.h"
#include "commands/extension.h"
#include "commands/trigger.h"
#include "executor/executor.h"
#include "executor/tuptable.h"
#include "fmgr.h"
#include "miscadmin.h"
#include "nodes/makefuncs.h"
#include "nodes/nodeFuncs.h"
#include "optimizer/optimizer.h"
#include "parser/parse_relation.h"
#include "pgstat.h"
#include "rewrite/prs2lock.h"
#include "rewrite/rewriteHandler.h"
#include "rewrite/rewriteManip.h"
#include "storage/lmgr.h"
#include "utils/acl.h"
#include "utils/builtins.h"
#include "utils/fmgroids.h"
#include "utils/inval.h"
#include "utils/lsyscache.h"
#include "utils/memutils.h"
#include "utils/rel.h"

#include "alter.h"
#include "constraints.h"
#include "deferred.h"
#include "triggers.h"
#include "upsert.h"

struct UserTriggers
{
	int			count;
	Trigger    *triggers;
	FmgrInfo   *functions;
	ExprState **conditions;
	Bitmapset **columns;
	Oid		   *deferrals;
	Bitmapset **inputs;
	Bitmapset  *generated;
	int			nvirtuals;
	int		   *virtuals;
	TupleDesc	described;
	bool		has_before_update;
	bool		has_tables;
	bool		defers_rows;
	Oid			view;
	Oid			data;
	MemoryContext cxt;
	ExprContext *econtext;
	TupleTableSlot *oldslot;
	TupleTableSlot *newslot;
};

#define RESTORE_LOCK 1

typedef struct DeferredTrigger
{
	Oid			data;
	Oid			trigger;
	Oid			view;
	MemoryContext cxt;
	UserTriggers *triggers;
} DeferredTrigger;

typedef struct ConditionVars
{
	AttrMap    *to_view;
	Oid			rowtype;
	Relation	data;
	TupleDesc	view;
} ConditionVars;

struct TransitionTables
{
	Tuplestorestate *inserted;
	Tuplestorestate *updated_old;
	Tuplestorestate *updated_new;
	Tuplestorestate *deleted;
};

typedef struct SharedStep
{
	TriggerEvent statement_event;
	Tuplestorestate *rows;
} SharedStep;

struct SharedFiring
{
	MemoryContext statement;
	Oid			view;
	bool		has_storage;
	int			view_events;
	int			before_fired;
	int			open;
	bool		is_fired;
	TupleDesc	desc;
	Tuplestorestate *written;
	List	   *steps;
	MemoryContextCallback callback;
	struct SharedFiring *next;
};

static object_access_hook_type prev_object_access_hook = NULL;
static TriggerDrops *trigger_drops = NULL;
static SharedFiring *shared_firings = NULL;

static UserTriggers *new_triggers(int count, Relation view, Relation data, MemoryContext cxt);
static void describe_generated(UserTriggers *triggers, Relation data, TupleDesc viewdesc);
static void fire_statement(UserTriggers *triggers, Relation view, bool before, TriggerEvent event, TransitionTables *tables);
static void fire_after(UserTriggers *triggers, Relation view, TriggerEvent event, HeapTuple oldtuple, HeapTuple newtuple,
					   TransitionTables *tables);
static bool is_deferred_now(UserTriggers *triggers, int index, TriggerEvent event, HeapTuple oldtuple, HeapTuple newtuple);
static void call_row_trigger(UserTriggers *triggers, int index, Relation view, TriggerEvent event, HeapTuple oldtuple,
							 HeapTuple newtuple, TransitionTables *tables);
static DeferredTrigger *deferred_trigger(FmgrInfo *cache, const QueuedTrigger *queued);
static Oid	view_of(Oid data);
static void fire_written_rows(UserTriggers *triggers, Relation view, Tuplestorestate *written, TupleDesc desc,
							  TransitionTables *tables);
static SharedFiring *find_shared(MemoryContext statement, Oid view);
static void forget_shared(void *arg);
static Tuplestorestate *copy_rows(Tuplestorestate *target, Tuplestorestate *source, TupleDesc desc);
static void add_statement_step(SharedFiring *shared, TriggerEvent event);
static void fire_shared(SharedFiring *shared, UserTriggers *triggers, Relation view);
static void set_tables(TriggerData *call, TriggerEvent event, TransitionTables *tables);
static void set_truncate_triggers(ResultRelInfo *info);
static Trigger *own_trigger(Relation view);
static Trigger *find_trigger(Relation data, const char *name);
static Trigger *find_trigger_by_oid(Relation data, Oid trigger);
static void copy_trigger(Trigger *copy, Trigger *source, char fires);
static ExprState *prepare_condition(const char *qual, Relation data, Relation view);
static Node *condition_vars(Node *node, ConditionVars *context);
static Node *virtual_columns(Var *var, ConditionVars *context);
static Node *statement_depth(Node *node, void *context);
static Bitmapset *view_columns(Relation data, Relation view, int ncolumns, int16 *attnos);
static void load_generated(UserTriggers *triggers, Relation data, Relation view);
static bool is_trigger_firing(UserTriggers *triggers, int index, int16 level, int16 timing, TriggerEvent event,
							  HeapTuple oldtuple, HeapTuple newtuple);
static bool is_named_column_updated(UserTriggers *triggers, Bitmapset *columns);
static bool is_firing(Trigger *trigger, int16 level, int16 timing, TriggerEvent event);
static HeapTuple call_trigger(UserTriggers *triggers, int index, TriggerData *call);
static HeapTuple without_virtuals(UserTriggers *triggers, HeapTuple tuple);
static HeapTuple given_row(TriggerData *call, HeapTuple returned, HeapTuple oldtuple, HeapTuple newtuple);
static void put_without_virtuals(UserTriggers *triggers, Tuplestorestate *table, TupleDesc viewdesc, Datum *values, bool *nulls);
static TupleTableSlot *stored(TupleTableSlot *slot, HeapTuple tuple);
static Oid	storage_table(RangeVar *relation);
static bool is_storage_table(Oid relid);
static void restored_storage_trigger(Oid data);
static void watch_drops(ObjectAccessType access, Oid classId, Oid objectId, int subId, void *arg);
static Oid	dropped_from(Oid trigger);
static void forget_dropped_triggers(Oid data);
static Oid	branched_view(RangeVar *relation);
static void check_trigger_definition(CreateTrigStmt *stmt, Oid view);
static void claim_constraint_name(Oid view, Oid data, const char *name);
static bool names_unknown_column(Node *node, void *context);
static bool is_user_trigger(Oid data, const char *name);
static void check_trigger_owner(Oid view);
static void switch_triggers(AlterTableCmd *cmd, Oid view, Oid data);
static const char *firing_mode(AlterTableCmd *cmd);
static void check_system_triggers(Oid view);
static void set_user_triggers(Oid view, bool enable);
static void set_key_triggers(Oid view, bool enable);
static bool is_trigger_switch(AlterTableCmd *cmd);
static void set_fire_always(Oid relid);
static bool is_own_trigger(Form_pg_trigger form, Oid schema);
static bool sets_own_triggers(AlterTableStmt *stmt);
static bool has_own_trigger(Oid view, const char *name);

PG_FUNCTION_INFO_V1(rowbranch_fire_always);

UserTriggers *
rowbranch_user_triggers(Trigger *own, Relation view, MemoryContext cxt)
{
	Oid			data_oid;
	Relation	data;
	UserTriggers *triggers;
	MemoryContext oldcxt;

	if (own->tgnargs < 2)
		return NULL;
	data_oid = get_relname_relid(own->tgargs[0], get_namespace_oid("rowbranch", false));
	if (!OidIsValid(data_oid))
		elog(ERROR, "storage table rowbranch.%s of view \"%s\" does not exist", own->tgargs[0], RelationGetRelationName(view));
	data = relation_open(data_oid, AccessShareLock);
	oldcxt = MemoryContextSwitchTo(cxt);
	triggers = new_triggers(own->tgnargs - 1, view, data, cxt);
	for (int i = 0; i < triggers->count; i++)
	{
		Trigger    *source = find_trigger(data, own->tgargs[i + 1] + 1);

		copy_trigger(&triggers->triggers[i], source, own->tgargs[i + 1][0]);
		if (OidIsValid(source->tgconstraint) && source->tgdeferrable)
			triggers->deferrals[i] = rowbranch_find_deferral(triggers->view, get_constraint_name(source->tgconstraint));
		if (source->tgoldtable != NULL || source->tgnewtable != NULL)
		{
			triggers->has_tables = true;
			if (TRIGGER_FOR_ROW(source->tgtype))
				triggers->defers_rows = true;
		}
		if (source->tgqual != NULL)
			triggers->conditions[i] = prepare_condition(source->tgqual, data, view);
		if (source->tgnattr > 0)
			triggers->columns[i] = view_columns(data, view, source->tgnattr, source->tgattr);
		if (source->tgnattr > 0 && triggers->inputs == NULL)
			load_generated(triggers, data, view);
		if (source->tgqual != NULL && triggers->econtext == NULL)
			triggers->econtext = CreateStandaloneExprContext();
	}
	MemoryContextSwitchTo(oldcxt);
	relation_close(data, AccessShareLock);
	return triggers;
}

UserTriggers *
rowbranch_view_triggers(Relation view, MemoryContext cxt)
{
	Trigger    *own = own_trigger(view);

	return own != NULL ? rowbranch_user_triggers(own, view, cxt) : NULL;
}

bool
rowbranch_has_after_rows(UserTriggers *triggers)
{
	for (int i = 0; triggers != NULL && i < triggers->count; i++)
		if (TRIGGER_FOR_ROW(triggers->triggers[i].tgtype) && TRIGGER_FOR_AFTER(triggers->triggers[i].tgtype))
			return true;
	return false;
}

bool
rowbranch_fires_before(Relation view, Relation data, TriggerEvent event)
{
	Trigger    *own = own_trigger(view);

	for (int i = 1; own != NULL && i < own->tgnargs; i++)
	{
		Trigger		trigger = *find_trigger(data, own->tgargs[i] + 1);

		trigger.tgenabled = own->tgargs[i][0];
		if (is_firing(&trigger, TRIGGER_TYPE_ROW, TRIGGER_TYPE_BEFORE, event))
			return true;
	}
	return false;
}

HeapTuple
rowbranch_fire_before(UserTriggers *triggers, TriggerData *trigdata)
{
	TriggerEvent event = trigdata->tg_event & TRIGGER_EVENT_OPMASK;
	HeapTuple	oldtuple = event == TRIGGER_EVENT_INSERT ? NULL : trigdata->tg_trigtuple;
	HeapTuple	newtuple = event == TRIGGER_EVENT_INSERT ? trigdata->tg_trigtuple :
		event == TRIGGER_EVENT_UPDATE ? trigdata->tg_newtuple : NULL;

	for (int i = 0; triggers != NULL && i < triggers->count; i++)
	{
		TriggerData call = {0};
		HeapTuple	returned;

		if (!is_trigger_firing(triggers, i, TRIGGER_TYPE_ROW, TRIGGER_TYPE_BEFORE, event, oldtuple, newtuple))
			continue;
		call.type = T_TriggerData;
		call.tg_event = event | TRIGGER_EVENT_ROW | TRIGGER_EVENT_BEFORE;
		call.tg_relation = trigdata->tg_relation;
		call.tg_trigger = &triggers->triggers[i];
		call.tg_trigtuple = without_virtuals(triggers, oldtuple != NULL ? oldtuple : newtuple);
		call.tg_trigslot = stored(oldtuple != NULL ? triggers->oldslot : triggers->newslot, call.tg_trigtuple);
		if (event == TRIGGER_EVENT_UPDATE)
		{
			call.tg_newtuple = without_virtuals(triggers, newtuple);
			call.tg_newslot = stored(triggers->newslot, call.tg_newtuple);
		}
		returned = call_trigger(triggers, i, &call);
		if (returned == NULL)
			return NULL;
		if (event != TRIGGER_EVENT_DELETE)
			newtuple = given_row(&call, returned, oldtuple, newtuple);
	}
	return event == TRIGGER_EVENT_DELETE ? oldtuple : newtuple;
}

bool
rowbranch_has_transition_tables(UserTriggers *triggers)
{
	return triggers != NULL && triggers->has_tables;
}

bool
rowbranch_defers_after_rows(UserTriggers *triggers)
{
	return triggers != NULL && triggers->defers_rows;
}

void
rowbranch_fire_after(UserTriggers *triggers, Relation view, TriggerEvent event, HeapTuple oldtuple, HeapTuple newtuple)
{
	fire_after(triggers, view, event, oldtuple, newtuple, NULL);
}

void
rowbranch_fire_deferred(FmgrInfo *cache, const QueuedTrigger *queued)
{
	DeferredTrigger *deferred = deferred_trigger(cache, queued);
	Relation	view;

	if (deferred == NULL)
		return;
	view = relation_open(deferred->view, AccessShareLock);
	call_row_trigger(deferred->triggers, 0, view, queued->event, queued->oldtuple, queued->newtuple, NULL);
	relation_close(view, NoLock);
}

void
rowbranch_fire_statement(UserTriggers *triggers, Relation view, bool before, TriggerEvent event)
{
	fire_statement(triggers, view, before, event, NULL);
}

void
rowbranch_fire_after_statement(UserTriggers *triggers, Relation view, TransitionTables *tables,
							   Tuplestorestate *written, TupleDesc desc, bool rows, TriggerEvent event, bool is_upsert)
{
	TransitionTables *own = NULL;

	if (triggers == NULL)
		return;
	if (tables == NULL)
		tables = own = rowbranch_transition_tables(triggers, RelationGetDescr(view), written, desc);
	if (rows && written != NULL)
		fire_written_rows(triggers, view, written, desc, tables);
	if (is_upsert)
		fire_statement(triggers, view, false, TRIGGER_EVENT_UPDATE, tables);
	fire_statement(triggers, view, false, event, tables);
	if (own != NULL)
		rowbranch_end_transition_tables(own);
}

bool
rowbranch_share_before(MemoryContext statement, Oid view, bool is_storage, TriggerEvent event)
{
	SharedFiring *shared;
	bool		is_fired;

	if (statement == NULL)
		return true;
	shared = find_shared(statement, view);
	if (shared == NULL)
	{
		shared = MemoryContextAllocZero(statement, sizeof(SharedFiring));
		shared->statement = statement;
		shared->view = view;
		shared->callback.func = forget_shared;
		shared->callback.arg = shared;
		MemoryContextRegisterResetCallback(statement, &shared->callback);
		shared->next = shared_firings;
		shared_firings = shared;
	}
	if (is_storage && !shared->has_storage)
	{
		shared->has_storage = true;
		shared->open++;
	}
	else if (!is_storage && (shared->view_events & (1 << event)) == 0)
	{
		shared->view_events |= 1 << event;
		shared->open++;
	}
	is_fired = (shared->before_fired & (1 << event)) != 0;
	shared->before_fired |= 1 << event;
	return !is_fired;
}

SharedFiring *
rowbranch_shared_firing(MemoryContext statement, Oid view)
{
	SharedFiring *shared = statement == NULL ? NULL : find_shared(statement, view);

	if (shared == NULL || !shared->has_storage || shared->view_events == 0 || shared->is_fired)
		return NULL;
	return shared;
}

void
rowbranch_share_after(SharedFiring *shared, UserTriggers *triggers, Relation view, Tuplestorestate *written, TupleDesc desc,
					  bool rows, TriggerEvent event, bool is_upsert)
{
	MemoryContext oldcxt = MemoryContextSwitchTo(shared->statement);

	if (written != NULL && tuplestore_tuple_count(written) > 0)
	{
		if (shared->desc == NULL)
			shared->desc = CreateTupleDescCopy(desc);
		shared->written = copy_rows(shared->written, written, desc);
		if (rows)
		{
			SharedStep *step = palloc0_object(SharedStep);

			step->rows = copy_rows(NULL, written, desc);
			shared->steps = lappend(shared->steps, step);
		}
	}
	if (is_upsert)
		add_statement_step(shared, TRIGGER_EVENT_UPDATE);
	add_statement_step(shared, event);
	MemoryContextSwitchTo(oldcxt);
	if (--shared->open == 0)
		fire_shared(shared, triggers, view);
}

static SharedFiring *
find_shared(MemoryContext statement, Oid view)
{
	for (SharedFiring *shared = shared_firings; shared != NULL; shared = shared->next)
		if (shared->statement == statement && shared->view == view)
			return shared;
	return NULL;
}

static void
forget_shared(void *arg)
{
	SharedFiring **link = &shared_firings;

	while (*link != NULL && *link != arg)
		link = &(*link)->next;
	if (*link != NULL)
		*link = (*link)->next;
}

static Tuplestorestate *
copy_rows(Tuplestorestate *target, Tuplestorestate *source, TupleDesc desc)
{
	TupleTableSlot *slot = MakeSingleTupleTableSlot(desc, &TTSOpsMinimalTuple);

	if (target == NULL)
		target = tuplestore_begin_heap(false, false, work_mem);
	tuplestore_rescan(source);
	while (tuplestore_gettupleslot(source, true, false, slot))
		tuplestore_puttupleslot(target, slot);
	ExecDropSingleTupleTableSlot(slot);
	return target;
}

static void
add_statement_step(SharedFiring *shared, TriggerEvent event)
{
	SharedStep *step;

	foreach_ptr(SharedStep, earlier, shared->steps)
	{
		if (earlier->rows == NULL && earlier->statement_event == event)
		{
			shared->steps = foreach_delete_current(shared->steps, earlier);
			break;
		}
	}
	step = palloc0_object(SharedStep);
	step->statement_event = event;
	shared->steps = lappend(shared->steps, step);
}

static void
fire_shared(SharedFiring *shared, UserTriggers *triggers, Relation view)
{
	TransitionTables *tables;

	shared->is_fired = true;
	if (triggers == NULL)
		return;
	tables = rowbranch_transition_tables(triggers, RelationGetDescr(view), shared->written, shared->desc);
	foreach_ptr(SharedStep, step, shared->steps)
	{
		if (step->rows != NULL)
			fire_written_rows(triggers, view, step->rows, shared->desc, tables);
		else
			fire_statement(triggers, view, false, step->statement_event, tables);
	}
	if (tables != NULL)
		rowbranch_end_transition_tables(tables);
}

TransitionTables *
rowbranch_transition_tables(UserTriggers *triggers, TupleDesc viewdesc, Tuplestorestate *written, TupleDesc desc)
{
	int			natts = viewdesc->natts;
	TransitionTables *tables;
	TupleTableSlot *slot;

	if (triggers == NULL || !triggers->has_tables)
		return NULL;
	tables = palloc(sizeof(TransitionTables));
	tables->inserted = tuplestore_begin_heap(false, false, work_mem);
	tables->updated_old = tuplestore_begin_heap(false, false, work_mem);
	tables->updated_new = tuplestore_begin_heap(false, false, work_mem);
	tables->deleted = tuplestore_begin_heap(false, false, work_mem);
	if (written == NULL)
		return tables;
	slot = MakeSingleTupleTableSlot(desc, &TTSOpsMinimalTuple);
	tuplestore_rescan(written);
	while (tuplestore_gettupleslot(written, true, false, slot))
	{
		int			op;

		slot_getallattrs(slot);
		op = DatumGetInt32(slot->tts_values[0]);
		if (op == 2)
			put_without_virtuals(triggers, tables->updated_old, viewdesc, slot->tts_values + 1, slot->tts_isnull + 1);
		else if (op == 3)
			put_without_virtuals(triggers, tables->deleted, viewdesc, slot->tts_values + 1, slot->tts_isnull + 1);
		if (op == 1 || op == 2)
			put_without_virtuals(triggers, op == 1 ? tables->inserted : tables->updated_new, viewdesc,
								 slot->tts_values + 1 + natts, slot->tts_isnull + 1 + natts);
	}
	ExecDropSingleTupleTableSlot(slot);
	return tables;
}

void
rowbranch_end_transition_tables(TransitionTables *tables)
{
	tuplestore_end(tables->inserted);
	tuplestore_end(tables->updated_old);
	tuplestore_end(tables->updated_new);
	tuplestore_end(tables->deleted);
	pfree(tables);
}

TupleDesc
rowbranch_written_desc(TupleDesc viewdesc)
{
	int			natts = viewdesc->natts;
	TupleDesc	desc = CreateTemplateTupleDesc(1 + 2 * natts);

	TupleDescInitEntry(desc, 1, "op", INT4OID, -1, 0);
	for (int i = 0; i < natts; i++)
	{
		TupleDescCopyEntry(desc, 2 + i, viewdesc, i + 1);
		TupleDescCopyEntry(desc, 2 + natts + i, viewdesc, i + 1);
	}
	return desc;
}

void
rowbranch_add_written(Tuplestorestate *written, TupleDesc desc, TupleDesc viewdesc, TriggerEvent event,
					  HeapTuple oldtuple, HeapTuple newtuple)
{
	int			natts = viewdesc->natts;
	Datum	   *values = palloc(sizeof(Datum) * desc->natts);
	bool	   *nulls = palloc(sizeof(bool) * desc->natts);

	values[0] = Int32GetDatum(event == TRIGGER_EVENT_INSERT ? 1 : event == TRIGGER_EVENT_UPDATE ? 2 : 3);
	nulls[0] = false;
	for (int i = 0; i < 2 * natts; i++)
		nulls[1 + i] = true;
	if (oldtuple != NULL)
		heap_deform_tuple(oldtuple, viewdesc, values + 1, nulls + 1);
	if (newtuple != NULL)
		heap_deform_tuple(newtuple, viewdesc, values + 1 + natts, nulls + 1 + natts);
	tuplestore_putvalues(written, desc, values, nulls);
	pfree(values);
	pfree(nulls);
}

static UserTriggers *
new_triggers(int count, Relation view, Relation data, MemoryContext cxt)
{
	UserTriggers *triggers = palloc0(sizeof(UserTriggers));

	triggers->count = count;
	triggers->triggers = palloc0(sizeof(Trigger) * count);
	triggers->functions = palloc0(sizeof(FmgrInfo) * count);
	triggers->conditions = palloc0(sizeof(ExprState *) * count);
	triggers->columns = palloc0(sizeof(Bitmapset *) * count);
	triggers->deferrals = palloc0(sizeof(Oid) * count);
	triggers->view = RelationGetRelid(view);
	triggers->data = RelationGetRelid(data);
	triggers->cxt = cxt;
	triggers->oldslot = MakeSingleTupleTableSlot(CreateTupleDescCopy(RelationGetDescr(view)), &TTSOpsHeapTuple);
	triggers->newslot = MakeSingleTupleTableSlot(triggers->oldslot->tts_tupleDescriptor, &TTSOpsHeapTuple);
	describe_generated(triggers, data, RelationGetDescr(view));
	return triggers;
}

static void
describe_generated(UserTriggers *triggers, Relation data, TupleDesc viewdesc)
{
	TupleDesc	datadesc = RelationGetDescr(data);
	TupleDesc	desc;

	if (datadesc->constr == NULL || (!datadesc->constr->has_generated_stored && !datadesc->constr->has_generated_virtual))
		return;
	desc = CreateTupleDescCopy(viewdesc);
	desc->constr = palloc0(sizeof(TupleConstr));
	triggers->virtuals = palloc(sizeof(int) * viewdesc->natts);
	for (int i = 0; i < desc->natts; i++)
	{
		Form_pg_attribute attr = TupleDescAttr(desc, i);
		AttrNumber	column;

		if (attr->attisdropped)
			continue;
		column = attnameAttNum(data, NameStr(attr->attname), false);
		if (column <= 0 || TupleDescAttr(datadesc, column - 1)->attgenerated == '\0')
			continue;
		attr->attgenerated = TupleDescAttr(datadesc, column - 1)->attgenerated;
		populate_compact_attribute(desc, i);
		if (attr->attgenerated == ATTRIBUTE_GENERATED_VIRTUAL)
		{
			desc->constr->has_generated_virtual = true;
			triggers->virtuals[triggers->nvirtuals++] = i + 1;
		}
		else
			desc->constr->has_generated_stored = true;
	}
	triggers->described = desc;
}

static void
fire_statement(UserTriggers *triggers, Relation view, bool before, TriggerEvent event, TransitionTables *tables)
{
	for (int i = 0; triggers != NULL && i < triggers->count; i++)
	{
		TriggerData call = {0};

		if (!is_trigger_firing(triggers, i, TRIGGER_TYPE_STATEMENT, before ? TRIGGER_TYPE_BEFORE : TRIGGER_TYPE_AFTER, event,
							   NULL, NULL))
			continue;
		call.type = T_TriggerData;
		call.tg_event = event | (before ? TRIGGER_EVENT_BEFORE : 0);
		call.tg_relation = view;
		call.tg_trigger = &triggers->triggers[i];
		set_tables(&call, event, tables);
		(void) call_trigger(triggers, i, &call);
	}
}

static void
fire_after(UserTriggers *triggers, Relation view, TriggerEvent event, HeapTuple oldtuple, HeapTuple newtuple,
		   TransitionTables *tables)
{
	for (int i = 0; triggers != NULL && i < triggers->count; i++)
	{
		if (is_trigger_firing(triggers, i, TRIGGER_TYPE_ROW, TRIGGER_TYPE_AFTER, event, oldtuple, newtuple) &&
			!is_deferred_now(triggers, i, event, oldtuple, newtuple))
			call_row_trigger(triggers, i, view, event, oldtuple, newtuple, tables);
	}
}

static bool
is_deferred_now(UserTriggers *triggers, int index, TriggerEvent event, HeapTuple oldtuple, HeapTuple newtuple)
{
	QueuedTrigger queued;

	if (!triggers->triggers[index].tgdeferrable)
		return false;
	if (!OidIsValid(triggers->deferrals[index]))
		elog(ERROR, "constraint of trigger \"%s\" on \"%s\" does not exist", triggers->triggers[index].tgname,
			 get_rel_name(triggers->view));
	queued.data = triggers->data;
	queued.key = triggers->deferrals[index];
	queued.trigger = triggers->triggers[index].tgoid;
	queued.event = event;
	queued.oldtuple = oldtuple;
	queued.newtuple = newtuple;
	return rowbranch_queue_trigger(&queued, triggers->oldslot->tts_tupleDescriptor);
}

static void
call_row_trigger(UserTriggers *triggers, int index, Relation view, TriggerEvent event, HeapTuple oldtuple, HeapTuple newtuple,
				 TransitionTables *tables)
{
	TriggerData call = {0};

	call.type = T_TriggerData;
	call.tg_event = event | TRIGGER_EVENT_ROW;
	call.tg_relation = view;
	call.tg_trigger = &triggers->triggers[index];
	call.tg_trigtuple = without_virtuals(triggers, event == TRIGGER_EVENT_INSERT ? newtuple : oldtuple);
	call.tg_trigslot = stored(event == TRIGGER_EVENT_INSERT ? triggers->newslot : triggers->oldslot, call.tg_trigtuple);
	if (event == TRIGGER_EVENT_UPDATE)
	{
		call.tg_newtuple = without_virtuals(triggers, newtuple);
		call.tg_newslot = stored(triggers->newslot, call.tg_newtuple);
	}
	set_tables(&call, event, tables);
	(void) call_trigger(triggers, index, &call);
}

static DeferredTrigger *
deferred_trigger(FmgrInfo *cache, const QueuedTrigger *queued)
{
	DeferredTrigger *deferred = cache->fn_extra;
	MemoryContext oldcxt;
	Trigger    *source;
	Relation	data;
	Relation	view;

	if (deferred != NULL && deferred->data == queued->data && deferred->trigger == queued->trigger &&
		rowbranch_data_of(deferred->view) == queued->data)
		return deferred;
	if (deferred != NULL)
		MemoryContextReset(deferred->cxt);
	else
	{
		cache->fn_extra = deferred = MemoryContextAllocZero(cache->fn_mcxt, sizeof(DeferredTrigger));
		deferred->cxt = AllocSetContextCreate(cache->fn_mcxt, "rowbranch deferred trigger", ALLOCSET_SMALL_SIZES);
	}
	deferred->data = InvalidOid;
	deferred->trigger = queued->trigger;
	deferred->view = view_of(queued->data);
	oldcxt = MemoryContextSwitchTo(deferred->cxt);
	view = relation_open(deferred->view, AccessShareLock);
	data = relation_open(queued->data, AccessShareLock);
	source = find_trigger_by_oid(data, queued->trigger);
	if (source != NULL)
	{
		deferred->triggers = new_triggers(1, view, data, deferred->cxt);
		copy_trigger(&deferred->triggers->triggers[0], source, TRIGGER_FIRES_ON_ORIGIN);
		deferred->data = queued->data;
	}
	relation_close(data, NoLock);
	relation_close(view, NoLock);
	MemoryContextSwitchTo(oldcxt);
	return source == NULL ? NULL : deferred;
}

static Oid
view_of(Oid data)
{
	Oid			argtypes[1] = {OIDOID};
	Datum		args[1] = {ObjectIdGetDatum(data)};

	return DatumGetObjectId(rowbranch_bookkeeping("SELECT coalesce((SELECT e.user_rel::pg_catalog.oid FROM rowbranch.enabled e "
												  "WHERE e.data_rel = $1), 0::pg_catalog.oid)", 1, argtypes, args));
}

static void
fire_written_rows(UserTriggers *triggers, Relation view, Tuplestorestate *written, TupleDesc desc, TransitionTables *tables)
{
	static const TriggerEvent events[] = {0, TRIGGER_EVENT_INSERT, TRIGGER_EVENT_UPDATE, TRIGGER_EVENT_DELETE};
	TupleDesc	viewdesc = RelationGetDescr(view);
	int			natts = viewdesc->natts;
	TupleTableSlot *slot = MakeSingleTupleTableSlot(desc, &TTSOpsMinimalTuple);
	MemoryContext rowcxt = AllocSetContextCreate(CurrentMemoryContext, "rowbranch after row triggers", ALLOCSET_DEFAULT_SIZES);
	MemoryContext oldcxt;

	tuplestore_rescan(written);
	while (tuplestore_gettupleslot(written, true, true, slot))
	{
		int			op;
		HeapTuple	oldtuple = NULL;
		HeapTuple	newtuple = NULL;

		slot_getallattrs(slot);
		op = DatumGetInt32(slot->tts_values[0]);
		oldcxt = MemoryContextSwitchTo(rowcxt);
		if (op != 1)
			oldtuple = heap_form_tuple(viewdesc, slot->tts_values + 1, slot->tts_isnull + 1);
		if (op != 3)
			newtuple = heap_form_tuple(viewdesc, slot->tts_values + 1 + natts, slot->tts_isnull + 1 + natts);
		fire_after(triggers, view, events[op], oldtuple, newtuple, tables);
		MemoryContextSwitchTo(oldcxt);
		MemoryContextReset(rowcxt);
	}
	ExecDropSingleTupleTableSlot(slot);
	MemoryContextDelete(rowcxt);
}

static void
set_tables(TriggerData *call, TriggerEvent event, TransitionTables *tables)
{
	if (tables == NULL)
		return;
	if (call->tg_trigger->tgoldtable != NULL)
		call->tg_oldtable = event == TRIGGER_EVENT_UPDATE ? tables->updated_old : tables->deleted;
	if (call->tg_trigger->tgnewtable != NULL)
		call->tg_newtable = event == TRIGGER_EVENT_UPDATE ? tables->updated_new : tables->inserted;
}

Datum
rowbranch_fire_always(PG_FUNCTION_ARGS)
{
	Oid			relid = PG_GETARG_OID(0);

	if (pg_class_aclcheck(relid, GetUserId(), ACL_TRIGGER) != ACLCHECK_OK)
		aclcheck_error(ACLCHECK_NO_PRIV, get_relkind_objtype(get_rel_relkind(relid)), get_rel_name(relid));
	set_fire_always(relid);
	PG_RETURN_VOID();
}

CreateTrigStmt *
rowbranch_create_trigger_begin(CreateTrigStmt *stmt, Oid *view)
{
	Oid			data;
	CreateTrigStmt *rewritten;

	*view = stmt->isconstraint ? storage_table(stmt->relation) : InvalidOid;
	if (OidIsValid(*view))
	{
		LockDatabaseObject(RelationRelationId, *view, RESTORE_LOCK, AccessExclusiveLock);
		return copyObject(stmt);
	}
	*view = branched_view(stmt->relation);
	if (!OidIsValid(*view) || strncmp(stmt->trigname, "rowbranch_", 10) == 0)
	{
		*view = InvalidOid;
		return NULL;
	}
	data = rowbranch_data_of(*view);
	LockRelationOid(*view, ShareRowExclusiveLock);
	check_trigger_definition(stmt, *view);
	if (!stmt->replace &&
		(OidIsValid(get_trigger_oid(data, stmt->trigname, true)) || OidIsValid(get_trigger_oid(*view, stmt->trigname, true))))
		ereport(ERROR,
				(errcode(ERRCODE_DUPLICATE_OBJECT),
				 errmsg("trigger \"%s\" for relation \"%s\" already exists", stmt->trigname, get_rel_name(*view))));
	if (stmt->isconstraint)
		claim_constraint_name(*view, data, stmt->trigname);
	rewritten = copyObject(stmt);
	rewritten->relation = makeRangeVar("rowbranch", get_rel_name(data), stmt->relation->location);
	return rewritten;
}

void
rowbranch_trigger_changed(Oid view, const char *name, const char *fires)
{
	Oid			argtypes[3] = {REGCLASSOID, NAMEOID, TEXTOID};
	Datum		args[3];

	CommandCounterIncrement();
	if (get_rel_relkind(view) == RELKIND_RELATION)
	{
		restored_storage_trigger(view);
		return;
	}
	args[0] = ObjectIdGetDatum(view);
	args[1] = DirectFunctionCall1(namein, CStringGetDatum(name));
	if (fires == NULL)
		rowbranch_bookkeeping("SELECT rowbranch.drop_trigger($1, $2)", 2, argtypes, args);
	else
	{
		args[2] = CStringGetTextDatum(fires);
		rowbranch_bookkeeping("SELECT rowbranch.set_trigger($1, $2, $3)", 3, argtypes, args);
	}
	CommandCounterIncrement();
}

bool
rowbranch_alter_triggers(AlterTableStmt *stmt)
{
	bool		switches = false;
	bool		other = false;
	Oid			view;
	Oid			data;

	foreach_node(AlterTableCmd, cmd, stmt->cmds)
	{
		if (is_trigger_switch(cmd))
			switches = true;
		else
			other = true;
	}
	if (!switches)
		return false;
	if (sets_own_triggers(stmt))
		return true;
	view = branched_view(stmt->relation);
	if (!OidIsValid(view))
		return false;
	if (other)
		ereport(ERROR,
				(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
				 errmsg("ALTER TABLE on branched table \"%s\" can enable and disable triggers only in a statement of its own",
						get_rel_name(view))));
	check_trigger_owner(view);
	LockRelationOid(view, ShareRowExclusiveLock);
	data = rowbranch_data_of(view);
	foreach_node(AlterTableCmd, cmd, stmt->cmds)
		switch_triggers(cmd, view, data);
	return true;
}

Node *
rowbranch_drop_trigger(DropStmt *stmt)
{
	List	   *name = linitial_node(List, stmt->objects);
	char	   *trigname = strVal(llast(name));
	Oid			view;

	view = RangeVarGetRelid(makeRangeVarFromNameList(list_copy_head(name, list_length(name) - 1)), NoLock, true);
	if (!OidIsValid(view) || !OidIsValid(rowbranch_data_of(view)) || !is_user_trigger(rowbranch_data_of(view), trigname))
		return (Node *) stmt;
	check_trigger_owner(view);
	LockRelationOid(view, AccessExclusiveLock);
	rowbranch_trigger_changed(view, trigname, NULL);
	return NULL;
}

bool
rowbranch_rename_trigger(RenameStmt *stmt)
{
	Oid			view;
	Oid			data;
	Oid			argtypes[3] = {REGCLASSOID, NAMEOID, NAMEOID};
	Datum		args[3];

	if (stmt->renameType != OBJECT_TRIGGER)
		return false;
	view = branched_view(stmt->relation);
	if (!OidIsValid(view))
		return false;
	check_trigger_owner(view);
	LockRelationOid(view, AccessExclusiveLock);
	data = rowbranch_data_of(view);
	if (!is_user_trigger(data, stmt->subname))
		ereport(ERROR,
				(errcode(ERRCODE_UNDEFINED_OBJECT),
				 errmsg("trigger \"%s\" for table \"%s\" does not exist", stmt->subname, get_rel_name(view))));
	if (strcmp(stmt->subname, stmt->newname) == 0)
		return true;
	if (strncmp(stmt->newname, "rowbranch_", 10) == 0)
		ereport(ERROR,
				(errcode(ERRCODE_RESERVED_NAME),
				 errmsg("trigger name \"%s\" is reserved", stmt->newname),
				 errdetail("Names beginning with rowbranch_ are used by the extension on branched tables.")));
	if (OidIsValid(get_trigger_oid(data, stmt->newname, true)))
		ereport(ERROR,
				(errcode(ERRCODE_DUPLICATE_OBJECT),
				 errmsg("trigger \"%s\" for relation \"%s\" already exists", stmt->newname, get_rel_name(view))));
	args[0] = ObjectIdGetDatum(view);
	args[1] = DirectFunctionCall1(namein, CStringGetDatum(stmt->subname));
	args[2] = DirectFunctionCall1(namein, CStringGetDatum(stmt->newname));
	CommandCounterIncrement();
	rowbranch_bookkeeping("SELECT rowbranch.rename_trigger($1, $2, $3)", 3, argtypes, args);
	CommandCounterIncrement();
	return true;
}

bool
rowbranch_comment_on_trigger(CommentStmt *stmt)
{
	List	   *names;
	const char *name;
	Oid			view;
	Oid			data;

	if (stmt->objtype != OBJECT_TRIGGER)
		return false;
	names = castNode(List, stmt->object);
	name = strVal(llast(names));
	view = branched_view(makeRangeVarFromNameList(list_copy_head(names, list_length(names) - 1)));
	if (!OidIsValid(view))
		return false;
	PreventCommandIfReadOnly("COMMENT");
	PreventCommandIfParallelMode("COMMENT");
	PreventCommandDuringRecovery("COMMENT");
	LockRelationOid(view, ShareUpdateExclusiveLock);
	data = rowbranch_data_of(view);
	if (!OidIsValid(data) || !is_user_trigger(data, name))
		ereport(ERROR,
				(errcode(ERRCODE_UNDEFINED_OBJECT),
				 errmsg("trigger \"%s\" for table \"%s\" does not exist", name, get_rel_name(view))));
	check_trigger_owner(view);
	CreateComments(get_trigger_oid(data, name, false), TriggerRelationId, 0, stmt->comment);
	return true;
}

void
rowbranch_triggers_init(void)
{
	prev_object_access_hook = object_access_hook;
	object_access_hook = watch_drops;
}

void
rowbranch_trigger_drops_begin(TriggerDrops *drops)
{
	drops->datas = NIL;
	drops->cxt = CurrentMemoryContext;
	drops->outer = trigger_drops;
	trigger_drops = drops;
}

void
rowbranch_trigger_drops_end(TriggerDrops *drops)
{
	trigger_drops = drops->outer;
}

void
rowbranch_forget_dropped_triggers(TriggerDrops *drops)
{
	foreach_oid(data, drops->datas)
		forget_dropped_triggers(data);
}

EState *
rowbranch_truncate_begin(List *views)
{
	EState	   *estate;
	ResultRelInfo *infos;
	MemoryContext oldcxt;
	int			count = 0;

	AfterTriggerBeginQuery();
	estate = CreateExecutorState();
	oldcxt = MemoryContextSwitchTo(estate->es_query_cxt);
	infos = palloc0(sizeof(ResultRelInfo) * list_length(views));
	foreach_oid(view, views)
	{
		InitResultRelInfo(&infos[count], relation_open(view, RowExclusiveLock), 0, NULL, 0);
		set_truncate_triggers(&infos[count]);
		estate->es_opened_result_relations = lappend(estate->es_opened_result_relations, &infos[count]);
		count++;
	}
	MemoryContextSwitchTo(oldcxt);
	foreach_ptr(ResultRelInfo, info, estate->es_opened_result_relations)
		ExecBSTruncateTriggers(estate, info);
	return estate;
}

void
rowbranch_truncate_end(EState *estate)
{
	foreach_ptr(ResultRelInfo, info, estate->es_opened_result_relations)
		ExecASTruncateTriggers(estate, info);
	AfterTriggerEndQuery(estate);
	foreach_ptr(ResultRelInfo, info, estate->es_opened_result_relations)
		relation_close(info->ri_RelationDesc, NoLock);
	FreeExecutorState(estate);
}

static void
set_truncate_triggers(ResultRelInfo *info)
{
	Trigger    *own = own_trigger(info->ri_RelationDesc);
	TriggerDesc *desc;
	Relation	data;

	info->ri_TrigDesc = NULL;
	info->ri_TrigFunctions = NULL;
	info->ri_TrigWhenExprs = NULL;
	info->ri_TrigInstrument = NULL;
	if (own == NULL || own->tgnargs < 2)
		return;
	data = relation_open(get_relname_relid(own->tgargs[0], get_namespace_oid("rowbranch", false)), AccessShareLock);
	desc = palloc0(sizeof(TriggerDesc));
	desc->triggers = palloc0(sizeof(Trigger) * (own->tgnargs - 1));
	for (int i = 1; i < own->tgnargs; i++)
	{
		Trigger    *source = find_trigger(data, own->tgargs[i] + 1);
		Trigger    *copy;

		if (!TRIGGER_FOR_TRUNCATE(source->tgtype))
			continue;
		copy = &desc->triggers[desc->numtriggers++];
		copy_trigger(copy, source, own->tgargs[i][0]);
		copy->tgqual = source->tgqual != NULL ? pstrdup(source->tgqual) : NULL;
		desc->trig_truncate_before_statement |= TRIGGER_FOR_BEFORE(source->tgtype);
		desc->trig_truncate_after_statement |= TRIGGER_FOR_AFTER(source->tgtype);
	}
	relation_close(data, AccessShareLock);
	if (desc->numtriggers == 0)
		return;
	info->ri_TrigDesc = desc;
	info->ri_TrigFunctions = palloc0(sizeof(FmgrInfo) * desc->numtriggers);
	info->ri_TrigWhenExprs = palloc0(sizeof(ExprState *) * desc->numtriggers);
}

static Trigger *
own_trigger(Relation view)
{
	for (int i = 0; view->trigdesc != NULL && i < view->trigdesc->numtriggers; i++)
		if (strcmp(view->trigdesc->triggers[i].tgname, "rowbranch_begin") == 0)
			return &view->trigdesc->triggers[i];
	return NULL;
}

static Trigger *
find_trigger(Relation data, const char *name)
{
	for (int i = 0; data->trigdesc != NULL && i < data->trigdesc->numtriggers; i++)
		if (strcmp(data->trigdesc->triggers[i].tgname, name) == 0)
			return &data->trigdesc->triggers[i];
	ereport(ERROR,
			(errcode(ERRCODE_UNDEFINED_OBJECT),
			 errmsg("trigger \"%s\" of table \"%s\" does not exist", name, RelationGetRelationName(data))));
	return NULL;
}

static Trigger *
find_trigger_by_oid(Relation data, Oid trigger)
{
	for (int i = 0; data->trigdesc != NULL && i < data->trigdesc->numtriggers; i++)
		if (data->trigdesc->triggers[i].tgoid == trigger)
			return &data->trigdesc->triggers[i];
	return NULL;
}

static void
copy_trigger(Trigger *copy, Trigger *source, char fires)
{
	*copy = *source;
	copy->tgname = pstrdup(source->tgname);
	copy->tgenabled = fires;
	copy->tgnattr = 0;
	copy->tgattr = NULL;
	copy->tgqual = NULL;
	copy->tgoldtable = source->tgoldtable != NULL ? pstrdup(source->tgoldtable) : NULL;
	copy->tgnewtable = source->tgnewtable != NULL ? pstrdup(source->tgnewtable) : NULL;
	copy->tgargs = source->tgnargs > 0 ? palloc(sizeof(char *) * source->tgnargs) : NULL;
	for (int i = 0; i < source->tgnargs; i++)
		copy->tgargs[i] = pstrdup(source->tgargs[i]);
}

static ExprState *
prepare_condition(const char *qual, Relation data, Relation view)
{
	ConditionVars context;
	Node	   *condition = stringToNode(qual);

	context.to_view = build_attrmap_by_name(RelationGetDescr(view), RelationGetDescr(data), true);
	context.rowtype = RelationGetForm(view)->reltype;
	context.data = data;
	context.view = RelationGetDescr(view);
	condition = condition_vars(condition, &context);
	condition = (Node *) expression_planner((Expr *) condition);
	condition = statement_depth(condition, NULL);
	return ExecInitQual(make_ands_implicit((Expr *) condition), NULL);
}

static Node *
condition_vars(Node *node, ConditionVars *context)
{
	Var		   *var;
	Node	   *computed;

	if (node == NULL)
		return NULL;
	if (!IsA(node, Var) || ((Var *) node)->varlevelsup != 0 ||
		(((Var *) node)->varno != PRS2_OLD_VARNO && ((Var *) node)->varno != PRS2_NEW_VARNO))
		return expression_tree_mutator(node, condition_vars, context);
	computed = virtual_columns((Var *) node, context);
	if (computed != NULL)
		return condition_vars(computed, context);
	var = copyObject((Var *) node);
	var->varno = var->varno == PRS2_OLD_VARNO ? INNER_VAR : OUTER_VAR;
	if (var->varattno > 0)
	{
		if (var->varattno > context->to_view->maplen || context->to_view->attnums[var->varattno - 1] == InvalidAttrNumber)
			ereport(ERROR,
					(errcode(ERRCODE_UNDEFINED_COLUMN),
					 errmsg("column %d of a trigger's WHEN condition is not a column of the branched table", var->varattno)));
		var->varattno = context->to_view->attnums[var->varattno - 1];
	}
	else if (var->varattno == 0)
		var->vartype = context->rowtype;
	return (Node *) var;
}

static Node *
virtual_columns(Var *var, ConditionVars *context)
{
	TupleDesc	datadesc = RelationGetDescr(context->data);
	RowExpr    *row;

	if (datadesc->constr == NULL || !datadesc->constr->has_generated_virtual || var->varattno < 0 || var->varattno > datadesc->natts)
		return NULL;
	if (var->varattno > 0)
	{
		Node	   *generation;

		if (TupleDescAttr(datadesc, var->varattno - 1)->attgenerated != ATTRIBUTE_GENERATED_VIRTUAL)
			return NULL;
		generation = build_generation_expression(context->data, var->varattno);
		ChangeVarNodes(generation, 1, var->varno, 0);
		return generation;
	}
	row = makeNode(RowExpr);
	for (int i = 0; i < context->view->natts; i++)
	{
		Form_pg_attribute attr = TupleDescAttr(context->view, i);

		row->args = lappend(row->args, attr->attisdropped ? (Node *) makeNullConst(INT4OID, -1, InvalidOid)
							: (Node *) makeVar(var->varno, attnameAttNum(context->data, NameStr(attr->attname), false),
											   attr->atttypid, attr->atttypmod, attr->attcollation, 0));
	}
	row->row_typeid = context->rowtype;
	row->row_format = COERCE_IMPLICIT_CAST;
	row->location = -1;
	return (Node *) row;
}

static Node *
statement_depth(Node *node, void *context)
{
	Const	   *frame;

	if (node == NULL)
		return NULL;
	if (!IsA(node, FuncExpr) || ((FuncExpr *) node)->funcid != F_PG_TRIGGER_DEPTH)
		return expression_tree_mutator(node, statement_depth, context);
	frame = makeConst(INT4OID, -1, InvalidOid, sizeof(int32), Int32GetDatum(1), false, true);
	return (Node *) makeFuncExpr(F_INT4MI, INT4OID, list_make2(node, frame), InvalidOid, InvalidOid, COERCE_EXPLICIT_CALL);
}

static Bitmapset *
view_columns(Relation data, Relation view, int ncolumns, int16 *attnos)
{
	Bitmapset  *columns = NULL;

	for (int i = 0; i < ncolumns; i++)
	{
		Form_pg_attribute attr;
		AttrNumber	column;

		if (attnos[i] <= 0)
			continue;
		attr = TupleDescAttr(RelationGetDescr(data), attnos[i] - 1);
		column = attr->attisdropped ? InvalidAttrNumber : attnameAttNum(view, NameStr(attr->attname), false);
		if (column != InvalidAttrNumber)
			columns = bms_add_member(columns, column - FirstLowInvalidHeapAttributeNumber);
	}
	return columns;
}

static void
load_generated(UserTriggers *triggers, Relation data, Relation view)
{
	TupleDesc	datadesc = RelationGetDescr(data);

	triggers->inputs = palloc0(sizeof(Bitmapset *) * RelationGetDescr(view)->natts);
	for (int i = 0; data->trigdesc != NULL && i < data->trigdesc->numtriggers; i++)
	{
		Trigger    *trigger = &data->trigdesc->triggers[i];

		if (!trigger->tgisinternal && strncmp(trigger->tgname, "rowbranch_", 10) != 0 &&
			TRIGGER_TYPE_MATCHES(trigger->tgtype, TRIGGER_TYPE_ROW, TRIGGER_TYPE_BEFORE, TRIGGER_TYPE_UPDATE))
			triggers->has_before_update = true;
	}
	for (int i = 0; i < datadesc->natts; i++)
	{
		Form_pg_attribute attr = TupleDescAttr(datadesc, i);
		Bitmapset  *used = NULL;
		int16	   *attnos;
		int			nattnos = 0;
		int			used_attno = -1;
		AttrNumber	column;

		if (attr->attisdropped || attr->attgenerated == '\0')
			continue;
		column = attnameAttNum(view, NameStr(attr->attname), false);
		triggers->generated = bms_add_member(triggers->generated, column - FirstLowInvalidHeapAttributeNumber);
		pull_varattnos(build_generation_expression(data, i + 1), 1, &used);
		attnos = palloc(sizeof(int16) * (bms_num_members(used) + 1));
		while ((used_attno = bms_next_member(used, used_attno)) >= 0)
			attnos[nattnos++] = used_attno + FirstLowInvalidHeapAttributeNumber;
		triggers->inputs[column - 1] = view_columns(data, view, nattnos, attnos);
	}
}

static bool
is_trigger_firing(UserTriggers *triggers, int index, int16 level, int16 timing, TriggerEvent event, HeapTuple oldtuple,
				  HeapTuple newtuple)
{
	ExprContext *econtext = triggers->econtext;
	bool		is_met;

	if (!is_firing(&triggers->triggers[index], level, timing, event))
		return false;
	if (triggers->columns[index] != NULL && event == TRIGGER_EVENT_UPDATE &&
		!is_named_column_updated(triggers, triggers->columns[index]))
		return false;
	if (triggers->conditions[index] == NULL)
		return true;
	econtext->ecxt_innertuple = oldtuple != NULL ? stored(triggers->oldslot, oldtuple) : NULL;
	econtext->ecxt_outertuple = newtuple != NULL ? stored(triggers->newslot, newtuple) : NULL;
	is_met = ExecQual(triggers->conditions[index], econtext);
	ReScanExprContext(econtext);
	ExecClearTuple(triggers->oldslot);
	ExecClearTuple(triggers->newslot);
	return is_met;
}

static bool
is_named_column_updated(UserTriggers *triggers, Bitmapset *columns)
{
	Bitmapset  *updated = rowbranch_updated_columns(triggers->view);
	int			column = -1;

	if (bms_overlap(columns, updated))
		return true;
	while ((column = bms_next_member(columns, column)) >= 0)
		if (bms_is_member(column, triggers->generated) &&
			(triggers->has_before_update || bms_overlap(triggers->inputs[column + FirstLowInvalidHeapAttributeNumber - 1], updated)))
			return true;
	return false;
}

static bool
is_firing(Trigger *trigger, int16 level, int16 timing, TriggerEvent event)
{
	int16		type_event = event == TRIGGER_EVENT_INSERT ? TRIGGER_TYPE_INSERT :
		event == TRIGGER_EVENT_UPDATE ? TRIGGER_TYPE_UPDATE : TRIGGER_TYPE_DELETE;

	if (!TRIGGER_TYPE_MATCHES(trigger->tgtype, level, timing, type_event))
		return false;
	if (SessionReplicationRole == SESSION_REPLICATION_ROLE_REPLICA)
		return trigger->tgenabled == TRIGGER_FIRES_ON_REPLICA || trigger->tgenabled == TRIGGER_FIRES_ALWAYS;
	return trigger->tgenabled == TRIGGER_FIRES_ON_ORIGIN || trigger->tgenabled == TRIGGER_FIRES_ALWAYS;
}

static HeapTuple
call_trigger(UserTriggers *triggers, int index, TriggerData *call)
{
	LOCAL_FCINFO(fcinfo, 0);
	FmgrInfo   *function = &triggers->functions[index];
	PgStat_FunctionCallUsage usage;
	Datum		result;
	Relation	view = call->tg_relation;
	RelationData described;
	FormData_pg_class form;

	if (function->fn_oid == InvalidOid)
		fmgr_info_cxt(call->tg_trigger->tgfoid, function, triggers->cxt);
	if (triggers->described != NULL)
	{
		described = *view;
		form = *view->rd_rel;
		described.rd_rel = &form;
		described.rd_att = triggers->described;
		call->tg_relation = &described;
	}
	InitFunctionCallInfoData(*fcinfo, function, 0, InvalidOid, (Node *) call, NULL);
	pgstat_init_function_usage(fcinfo, &usage);
	result = FunctionCallInvoke(fcinfo);
	pgstat_end_function_usage(&usage, true);
	call->tg_relation = view;
	ExecClearTuple(triggers->oldslot);
	ExecClearTuple(triggers->newslot);
	if (fcinfo->isnull)
		ereport(ERROR,
				(errcode(ERRCODE_E_R_I_E_TRIGGER_PROTOCOL_VIOLATED),
				 errmsg("trigger function %u returned null value", function->fn_oid)));
	return (HeapTuple) DatumGetPointer(result);
}

static HeapTuple
without_virtuals(UserTriggers *triggers, HeapTuple tuple)
{
	TupleDesc	viewdesc = triggers->oldslot->tts_tupleDescriptor;
	Datum	   *values;
	bool	   *nulls;
	bool		has_value = false;
	HeapTuple	cleared;

	for (int i = 0; tuple != NULL && i < triggers->nvirtuals; i++)
		if (!heap_attisnull(tuple, triggers->virtuals[i], viewdesc))
			has_value = true;
	if (!has_value)
		return tuple;
	values = palloc0(sizeof(Datum) * triggers->nvirtuals);
	nulls = palloc(sizeof(bool) * triggers->nvirtuals);
	memset(nulls, true, sizeof(bool) * triggers->nvirtuals);
	cleared = heap_modify_tuple_by_cols(tuple, viewdesc, triggers->nvirtuals, triggers->virtuals, values, nulls);
	pfree(values);
	pfree(nulls);
	return cleared;
}

static HeapTuple
given_row(TriggerData *call, HeapTuple returned, HeapTuple oldtuple, HeapTuple newtuple)
{
	if (returned == call->tg_newtuple)
		return newtuple;
	if (returned == call->tg_trigtuple)
		return oldtuple != NULL ? oldtuple : newtuple;
	return returned;
}

static void
put_without_virtuals(UserTriggers *triggers, Tuplestorestate *table, TupleDesc viewdesc, Datum *values, bool *nulls)
{
	bool	   *given = nulls;

	if (triggers->nvirtuals > 0)
	{
		given = palloc(sizeof(bool) * viewdesc->natts);
		memcpy(given, nulls, sizeof(bool) * viewdesc->natts);
		for (int i = 0; i < triggers->nvirtuals; i++)
			given[triggers->virtuals[i] - 1] = true;
	}
	tuplestore_putvalues(table, viewdesc, values, given);
	if (given != nulls)
		pfree(given);
}

static TupleTableSlot *
stored(TupleTableSlot *slot, HeapTuple tuple)
{
	return ExecStoreHeapTuple(tuple, slot, false);
}

static Oid
storage_table(RangeVar *relation)
{
	Oid			relid = RangeVarGetRelid(relation, NoLock, true);

	return OidIsValid(relid) && is_storage_table(relid) ? relid : InvalidOid;
}

static bool
is_storage_table(Oid relid)
{
	return get_rel_relkind(relid) == RELKIND_RELATION && get_rel_namespace(relid) == get_namespace_oid("rowbranch", true) &&
		strncmp(get_rel_name(relid), "data_", 5) == 0;
}

static void
restored_storage_trigger(Oid data)
{
	Oid			argtypes[1] = {REGCLASSOID};
	Datum		args[1] = {ObjectIdGetDatum(data)};
	Oid			view = view_of(data);

	if (!OidIsValid(view))
		return;
	LockRelationOid(view, AccessExclusiveLock);
	if (rowbranch_data_of(view) != data)
		return;
	rowbranch_bookkeeping("SELECT rowbranch.sync_deferred_keys($1)", 1, argtypes, args);
	CommandCounterIncrement();
}

static void
watch_drops(ObjectAccessType access, Oid classId, Oid objectId, int subId, void *arg)
{
	Oid			data;
	Oid			view;
	MemoryContext caller;

	if (prev_object_access_hook)
		prev_object_access_hook(access, classId, objectId, subId, arg);
	if (access != OAT_DROP || classId != TriggerRelationId || trigger_drops == NULL)
		return;
	data = dropped_from(objectId);
	if (!OidIsValid(data) || !OidIsValid(get_extension_oid("pg_rowbranch", true)) ||
		!OidIsValid(get_relname_relid("enabled", get_namespace_oid("rowbranch", true))))
		return;
	view = view_of(data);
	if (!OidIsValid(view))
		return;
	LockRelationOid(view, AccessExclusiveLock);
	caller = MemoryContextSwitchTo(trigger_drops->cxt);
	trigger_drops->datas = list_append_unique_oid(trigger_drops->datas, data);
	MemoryContextSwitchTo(caller);
}

static Oid
dropped_from(Oid trigger)
{
	Relation	triggers = table_open(TriggerRelationId, AccessShareLock);
	ScanKeyData key;
	SysScanDesc scan;
	HeapTuple	tuple;
	Oid			data = InvalidOid;

	ScanKeyInit(&key, Anum_pg_trigger_oid, BTEqualStrategyNumber, F_OIDEQ, ObjectIdGetDatum(trigger));
	scan = systable_beginscan(triggers, TriggerOidIndexId, true, NULL, 1, &key);
	tuple = systable_getnext(scan);
	if (HeapTupleIsValid(tuple))
	{
		Form_pg_trigger form = (Form_pg_trigger) GETSTRUCT(tuple);

		if (!form->tgisinternal && strncmp(NameStr(form->tgname), "rowbranch_", 10) != 0 && is_storage_table(form->tgrelid))
			data = form->tgrelid;
	}
	systable_endscan(scan);
	table_close(triggers, AccessShareLock);
	return data;
}

static void
forget_dropped_triggers(Oid data)
{
	Oid			argtypes[1] = {OIDOID};
	Datum		args[1] = {ObjectIdGetDatum(data)};

	if (!OidIsValid(get_extension_oid("pg_rowbranch", true)))
		return;
	CommandCounterIncrement();
	rowbranch_bookkeeping("SELECT rowbranch.forget_dropped_triggers($1)", 1, argtypes, args);
	CommandCounterIncrement();
}

static Oid
branched_view(RangeVar *relation)
{
	Oid			relid;

	if (relation == NULL)
		return InvalidOid;
	relid = RangeVarGetRelid(relation, NoLock, true);
	if (!OidIsValid(relid) || !OidIsValid(rowbranch_data_of(relid)))
		return InvalidOid;
	return relid;
}

static void
check_trigger_definition(CreateTrigStmt *stmt, Oid view)
{
	if (stmt->timing == TRIGGER_TYPE_INSTEAD)
		ereport(ERROR,
				(errcode(ERRCODE_WRONG_OBJECT_TYPE),
				 errmsg("\"%s\" is a table", get_rel_name(view)),
				 errdetail("Tables cannot have INSTEAD OF triggers.")));
	foreach_node(String, column, stmt->columns)
		if (get_attnum(view, strVal(column)) == InvalidAttrNumber)
			ereport(ERROR,
					(errcode(ERRCODE_UNDEFINED_COLUMN),
					 errmsg("column \"%s\" of relation \"%s\" does not exist", strVal(column), get_rel_name(view))));
	(void) names_unknown_column(stmt->whenClause, &view);
}

static void
claim_constraint_name(Oid view, Oid data, const char *name)
{
	if (rowbranch_is_constraint_name_used(view, data, name))
		ereport(ERROR,
				(errcode(ERRCODE_UNIQUE_VIOLATION),
				 errmsg("constraint \"%s\" for relation \"%s\" already exists", name, get_rel_name(view))));
	rowbranch_claim_constraint_name(view, data, name);
}

static bool
names_unknown_column(Node *node, void *context)
{
	ColumnRef  *ref;
	const char *row;

	if (node == NULL)
		return false;
	if (!IsA(node, ColumnRef))
		return raw_expression_tree_walker(node, names_unknown_column, context);
	ref = (ColumnRef *) node;
	if (list_length(ref->fields) != 2 || !IsA(linitial(ref->fields), String) || !IsA(lsecond(ref->fields), String))
		return false;
	row = strVal(linitial(ref->fields));
	if ((strcmp(row, "new") == 0 || strcmp(row, "old") == 0) &&
		get_attnum(*(Oid *) context, strVal(lsecond(ref->fields))) == InvalidAttrNumber)
		ereport(ERROR,
				(errcode(ERRCODE_UNDEFINED_COLUMN),
				 errmsg("column %s.%s does not exist", row, strVal(lsecond(ref->fields)))));
	return false;
}

static bool
is_user_trigger(Oid data, const char *name)
{
	Relation	rel;
	bool		found = false;

	if (strncmp(name, "rowbranch_", 10) == 0)
		return false;
	rel = relation_open(data, AccessShareLock);
	for (int i = 0; rel->trigdesc != NULL && i < rel->trigdesc->numtriggers; i++)
		if (strcmp(rel->trigdesc->triggers[i].tgname, name) == 0 && !rel->trigdesc->triggers[i].tgisinternal)
			found = true;
	relation_close(rel, AccessShareLock);
	return found;
}

static void
check_trigger_owner(Oid view)
{
	if (!object_ownercheck(RelationRelationId, view, GetUserId()))
		aclcheck_error(ACLCHECK_NOT_OWNER, OBJECT_TABLE, get_rel_name(view));
}

static void
switch_triggers(AlterTableCmd *cmd, Oid view, Oid data)
{
	switch (cmd->subtype)
	{
		case AT_EnableTrigUser:
		case AT_DisableTrigUser:
			set_user_triggers(view, cmd->subtype == AT_EnableTrigUser);
			break;
		case AT_EnableTrigAll:
		case AT_DisableTrigAll:
			check_system_triggers(view);
			set_user_triggers(view, cmd->subtype == AT_EnableTrigAll);
			set_key_triggers(view, cmd->subtype == AT_EnableTrigAll);
			break;
		default:
			if (!is_user_trigger(data, cmd->name))
				ereport(ERROR,
						(errcode(ERRCODE_UNDEFINED_OBJECT),
						 errmsg("trigger \"%s\" for table \"%s\" does not exist", cmd->name, get_rel_name(view))));
			rowbranch_trigger_changed(view, cmd->name, firing_mode(cmd));
			break;
	}
}

static const char *
firing_mode(AlterTableCmd *cmd)
{
	switch (cmd->subtype)
	{
		case AT_EnableTrig:
			return "O";
		case AT_EnableAlwaysTrig:
			return "A";
		case AT_EnableReplicaTrig:
			return "R";
		default:
			return "D";
	}
}

static void
check_system_triggers(Oid view)
{
	Oid			argtypes[1] = {REGCLASSOID};
	Datum		args[1] = {ObjectIdGetDatum(view)};
	Datum		key;

	if (superuser())
		return;
	key = rowbranch_bookkeeping("SELECT rowbranch.key_with_system_triggers($1)", 1, argtypes, args);
	if (key != (Datum) 0)
		ereport(ERROR,
				(errcode(ERRCODE_INSUFFICIENT_PRIVILEGE),
				 errmsg("permission denied: the checks of foreign key \"%s\" of table \"%s\" are system triggers",
						TextDatumGetCString(key), get_rel_name(view))));
}

static void
set_user_triggers(Oid view, bool enable)
{
	Oid			argtypes[2] = {REGCLASSOID, TEXTOID};
	Datum		args[2] = {ObjectIdGetDatum(view), CStringGetTextDatum(enable ? "O" : "D")};

	CommandCounterIncrement();
	rowbranch_bookkeeping("SELECT rowbranch.set_user_triggers($1, $2)", 2, argtypes, args);
	CommandCounterIncrement();
}

static void
set_key_triggers(Oid view, bool enable)
{
	Oid			argtypes[2] = {REGCLASSOID, BOOLOID};
	Datum		args[2] = {ObjectIdGetDatum(view), BoolGetDatum(enable)};

	CommandCounterIncrement();
	rowbranch_bookkeeping("SELECT rowbranch.set_key_triggers($1, $2)", 2, argtypes, args);
	CommandCounterIncrement();
}

static bool
is_trigger_switch(AlterTableCmd *cmd)
{
	switch (cmd->subtype)
	{
		case AT_EnableTrig:
		case AT_EnableAlwaysTrig:
		case AT_EnableReplicaTrig:
		case AT_DisableTrig:
		case AT_EnableTrigAll:
		case AT_DisableTrigAll:
		case AT_EnableTrigUser:
		case AT_DisableTrigUser:
			return true;
		default:
			return false;
	}
}

static void
set_fire_always(Oid relid)
{
	Oid			schema = get_namespace_oid("rowbranch", false);
	Relation	triggers = table_open(TriggerRelationId, RowExclusiveLock);
	ScanKeyData key;
	SysScanDesc scan;
	HeapTuple	tuple;
	bool		is_changed = false;

	ScanKeyInit(&key, Anum_pg_trigger_tgrelid, BTEqualStrategyNumber, F_OIDEQ, ObjectIdGetDatum(relid));
	scan = systable_beginscan(triggers, TriggerRelidNameIndexId, true, NULL, 1, &key);
	while (HeapTupleIsValid(tuple = systable_getnext(scan)))
	{
		Form_pg_trigger form = (Form_pg_trigger) GETSTRUCT(tuple);
		HeapTuple	always;

		if (form->tgenabled != TRIGGER_FIRES_ON_ORIGIN || !is_own_trigger(form, schema))
			continue;
		always = heap_copytuple(tuple);
		((Form_pg_trigger) GETSTRUCT(always))->tgenabled = TRIGGER_FIRES_ALWAYS;
		CatalogTupleUpdate(triggers, &always->t_self, always);
		heap_freetuple(always);
		is_changed = true;
	}
	systable_endscan(scan);
	table_close(triggers, RowExclusiveLock);
	if (!is_changed)
		return;
	CacheInvalidateRelcacheByRelid(relid);
	CommandCounterIncrement();
}

static bool
is_own_trigger(Form_pg_trigger form, Oid schema)
{
	return !form->tgisinternal && strncmp(NameStr(form->tgname), "rowbranch_", 10) == 0 && get_func_namespace(form->tgfoid) == schema;
}

static bool
sets_own_triggers(AlterTableStmt *stmt)
{
	Oid			view = stmt->relation == NULL ? InvalidOid : RangeVarGetRelid(stmt->relation, NoLock, true);

	if (!OidIsValid(view) || get_rel_relkind(view) != RELKIND_VIEW)
		return false;
	foreach_node(AlterTableCmd, cmd, stmt->cmds)
		if (cmd->subtype != AT_EnableAlwaysTrig || !has_own_trigger(view, cmd->name))
			return false;
	check_trigger_owner(view);
	LockRelationOid(view, ShareRowExclusiveLock);
	set_fire_always(view);
	return true;
}

static bool
has_own_trigger(Oid view, const char *name)
{
	Relation	triggers = table_open(TriggerRelationId, AccessShareLock);
	ScanKeyData keys[2];
	SysScanDesc scan;
	HeapTuple	tuple;
	bool		found;

	ScanKeyInit(&keys[0], Anum_pg_trigger_tgrelid, BTEqualStrategyNumber, F_OIDEQ, ObjectIdGetDatum(view));
	ScanKeyInit(&keys[1], Anum_pg_trigger_tgname, BTEqualStrategyNumber, F_NAMEEQ, CStringGetDatum(name));
	scan = systable_beginscan(triggers, TriggerRelidNameIndexId, true, NULL, 2, keys);
	tuple = systable_getnext(scan);
	found = HeapTupleIsValid(tuple) && is_own_trigger((Form_pg_trigger) GETSTRUCT(tuple), get_namespace_oid("rowbranch", false));
	systable_endscan(scan);
	table_close(triggers, AccessShareLock);
	return found;
}
