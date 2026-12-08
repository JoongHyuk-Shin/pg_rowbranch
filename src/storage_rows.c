#include "postgres.h"

#include "access/genam.h"
#include "access/htup_details.h"
#include "access/relation.h"
#include "access/stratnum.h"
#include "access/table.h"
#include "access/tableam.h"
#include "access/tupconvert.h"
#include "access/xact.h"
#include "catalog/namespace.h"
#include "catalog/pg_namespace.h"
#include "catalog/pg_proc.h"
#include "catalog/pg_type_d.h"
#include "commands/trigger.h"
#include "common/hashfn.h"
#include "executor/executor.h"
#include "executor/nodeModifyTable.h"
#include "executor/spi.h"
#include "executor/tuptable.h"
#include "fmgr.h"
#include "miscadmin.h"
#include "nodes/makefuncs.h"
#include "optimizer/optimizer.h"
#include "parser/parse_relation.h"
#include "parser/parsetree.h"
#include "rewrite/rewriteHandler.h"
#include "storage/lmgr.h"
#include "utils/array.h"
#include "utils/builtins.h"
#include "utils/datum.h"
#include "utils/guc.h"
#include "utils/hsearch.h"
#include "utils/lsyscache.h"
#include "utils/memutils.h"
#include "utils/rel.h"
#include "utils/snapmgr.h"
#include "utils/syscache.h"
#include "utils/typcache.h"

#include "alter.h"
#include "proposed.h"
#include "triggers.h"
#include "utility.h"
#include "writes.h"

typedef struct StorageRows
{
	Oid			view;
	MemoryContext cxt;
	UserTriggers *triggers;
	TupleConversionMap *to_view;
	AttrNumber *view_attnos;
	AttrNumber	seq_attno;
	AttrNumber	dead_attno;
	AttrNumber	branch_attno;
	char	   *setting;
	char	   *upsert_setting;
	char	   *checked_setting;
	char	   *assigned_setting;
	char	   *skip_setting;
	Bitmapset  *unique_attnos;
	Oid			index;
	int			nkeys;
	AttrNumber *key_attnos;
	RegProcedure *key_procs;
	Oid		   *key_collations;
	int			ngenerated;
	int		   *generated_attnos;
	ExprState **generated_exprs;
	TupleTableSlot *generated_slot;
	ExprContext *econtext;
	int			layer;
	int			nlevels;
	int		   *levels;
	int64	   *bounds;
	TupleConversionMap *from_base;
} StorageRows;

typedef struct MovedRow
{
	HeapTuple	old;
	HeapTuple	new;
	bool		is_inherited;
} MovedRow;

typedef struct MovedKey
{
	uint32		hash;
	uint32		is_new;
} MovedKey;

typedef struct MovedKeyEntry
{
	MovedKey	key;
	List	   *rows;
} MovedKeyEntry;

typedef struct MovedRows
{
	MemoryContext cxt;
	Oid			data;
	StorageRows *state;
	List	   *rows;
	HTAB	   *keys;
	bool		is_checked;
	int64		last_fork;
	MemoryContextCallback callback;
	struct MovedRows *next;
} MovedRows;

typedef struct ClaimedKeys
{
	MemoryContext cxt;
	Oid			data;
	StorageRows *state;
	List	   *rows;
	List	   *tombstones;
	int64		last_fork;
	MemoryContextCallback callback;
	struct ClaimedKeys *next;
} ClaimedKeys;

#define STATEMENT_SETTINGS 6

typedef struct OuterSettings
{
	MemoryContext cxt;
	Oid			data;
	char	   *names[STATEMENT_SETTINGS];
	char	   *values[STATEMENT_SETTINGS];
	MemoryContextCallback callback;
	struct OuterSettings *next;
} OuterSettings;

typedef struct KeyUpdate
{
	MemoryContext cxt;
	ProjectionInfo *assigned;
	TupleTableSlot *slot;
	HeapTuple	old;
	HeapTuple	new;
	MemoryContextCallback callback;
	struct KeyUpdate *next;
} KeyUpdate;

typedef struct WrittenRows
{
	Tuplestorestate *written;
	TupleDesc	desc;
	bool		is_deferred;
} WrittenRows;

typedef struct NestedWrite
{
	Oid			data;
	bool		is_upsert;
	WrittenRows rows;
} NestedWrite;

typedef struct RunningStatement
{
	Oid			data;
	TriggerEvent event;
	bool		is_upsert;
	bool		is_key_update;
	PlannedStmt *stmt;
	EState	   *estate;
	MemoryContext cxt;
	Oid			updated_view;
	Bitmapset  *updated;
	WrittenRows rows;
	List	   *nested;
	bool		is_nested_known;
	struct RunningStatement *next;
} RunningStatement;

static RunningStatement *running = NULL;
static MovedRows *moved_rows = NULL;
static KeyUpdate *key_updates = NULL;
static ClaimedKeys *claimed_keys = NULL;
static OuterSettings *outer_settings = NULL;
static ExecutorRun_hook_type prev_executor_run_hook = NULL;
static ExecutorFinish_hook_type prev_executor_finish_hook = NULL;

PG_FUNCTION_INFO_V1(rowbranch_storage_rows);
PG_FUNCTION_INFO_V1(rowbranch_vacate_key);
PG_FUNCTION_INFO_V1(rowbranch_claim_key);
PG_FUNCTION_INFO_V1(rowbranch_write_statement);
PG_FUNCTION_INFO_V1(rowbranch_key_moved);
PG_FUNCTION_INFO_V1(rowbranch_count_written);

static Datum fire_statement_triggers(FunctionCallInfo fcinfo, TriggerData *trigdata);
static HeapTuple key_update_row(StorageRows *state, TriggerData *trigdata, HeapTuple tombstone);
static HeapTuple fire_key_update(StorageRows *state, Relation data, HeapTuple oldtuple, HeapTuple tombstone);
static bool is_key_update_of(Oid view);
static KeyUpdate *moving_key_update(Oid view);
static KeyUpdate *key_update_of_statement(void);
static KeyUpdate *begin_key_update(Relation data, Relation view);
static KeyUpdate *begin_moved_rows(void);
static HeapTuple view_row_of(HeapTupleHeader given, TupleDesc viewdesc);
static ResultRelInfo *returning_target(Relation data);
static ProjectionInfo *stored_columns(ProjectionInfo *assigned, Relation data, Relation view);
static HeapTuple assigned_row(KeyUpdate *update, HeapTuple tombstone, TupleDesc viewdesc);
static void keep_rows(KeyUpdate *update, HeapTuple oldtuple, HeapTuple newtuple);
static void drop_rows(KeyUpdate *update);
static void forget_key_update(void *arg);
static bool move_row(StorageRows *state, TriggerData *trigdata, HeapTuple oldtuple, HeapTuple given, HeapTuple returned);
static void claim_key(StorageRows *state, Relation data, MovedRows *moves, HeapTuple moved);
static void raise_key_taken(StorageRows *state, Relation data);
static MovedRows *moves_of_statement(void);
static MovedRows *begin_moves(StorageRows *state, Relation data);
static void forget_moves(void *arg);
static MovedRow *find_move(MovedRows *moves, Relation data, HeapTuple tuple, bool is_new);
static void remember_move(MovedRows *moves, Relation data, HeapTuple old, HeapTuple new, bool is_inherited);
static MovedKey moved_key(StorageRows *state, Relation data, HeapTuple tuple, bool is_new);
static bool is_same_image(StorageRows *state, Relation data, HeapTuple left, HeapTuple right);
static void finish_moves(MovedRows *moves);
static void check_moves(MovedRows *moves, Relation view);
static void put_tombstone(StorageRows *state, Relation data, HeapTuple oldtuple, HeapTuple newtuple);
static void save_tombstone(StorageRows *state, int64 *last_fork, Relation data, HeapTuple tombstone, int64 until);
static int64 last_fork_of(int64 *last_fork, int layer);
static ClaimedKeys *begin_claims(FunctionCallInfo fcinfo, Oid data);
static void forget_claims(void *arg);
static void claim_given_key(ClaimedKeys *claims, Relation data, HeapTuple row, List *arbiters);
static bool is_settled_live_key(StorageRows *state, Relation data, HeapTuple row);
static void remember_claim(ClaimedKeys *claims, HeapTuple row, HeapTuple tombstone);
static void finish_claims(void);
static void store_row(Relation rel, HeapTuple tuple);
static void after_row(StorageRows *state, Relation data, Relation view, TriggerEvent event, HeapTuple oldtuple, HeapTuple newtuple,
					  HeapTuple stored);
static void keep_outer_settings(QueryDesc *queryDesc);
static void keep_settings(MemoryContext cxt, Oid data);
static void restore_outer_settings(MemoryContext cxt);
static void forget_outer_settings(void *arg);
static void run_statement(QueryDesc *queryDesc, ScanDirection direction, uint64 count);
static void finish_statement(QueryDesc *queryDesc);
static void enter_statement(RunningStatement *entry, QueryDesc *queryDesc);
static NestedWrite *nested_write(RunningStatement *statement, Oid data);
static StorageRows *storage_rows(FunctionCallInfo fcinfo, TriggerData *trigdata);
static void load_key(StorageRows *state, Relation data);
static void load_generated(StorageRows *state, Relation data);
static HeapTuple with_generated_key(StorageRows *state, Relation data, HeapTuple tuple);
static bool is_key_moved(StorageRows *state, Relation data, HeapTuple oldtuple, HeapTuple newtuple);
static bool has_null_key(StorageRows *state, Relation data, HeapTuple tuple);
static bool is_same_key(StorageRows *state, Relation data, HeapTuple left, HeapTuple right);
static void delete_dead_row(StorageRows *state, Relation data, HeapTuple oldtuple, HeapTuple newtuple);
static HeapTuple settled_row(StorageRows *state, Relation data, HeapTuple newtuple);
static bool delete_row(Relation data, HeapTuple tuple);
static bool user_old_row(StorageRows *state, TriggerData *trigdata, bool before, HeapTuple newtuple, HeapTuple *oldtuple);
static bool is_statement_row(StorageRows *state, Relation data, HeapTuple newtuple);
static const char *skip_mode(StorageRows *state, Relation data, HeapTuple newtuple);
static bool is_skipped(StorageRows *state, Relation data, HeapTuple newtuple);
static bool is_value_taken(Relation data, HeapTuple newtuple);
static bool is_conflicting(Relation data, HeapTuple newtuple, List *arbiters, HeapTuple *taken);
static bool is_skipped_for(HeapTuple taken);
static bool is_upsert_row(StorageRows *state, Relation data, HeapTuple newtuple);
static bool is_checked_row(StorageRows *state, Relation data, HeapTuple newtuple);
static bool is_listed(const char *setting, int64 seq);
static void add_listed(const char *setting, int64 seq);
static bool is_dead(StorageRows *state, Relation data, HeapTuple tuple);
static int	layer_of(StorageRows *state, Relation data, HeapTuple tuple);
static int64 seq_of(StorageRows *state, Relation data, HeapTuple tuple);
static bool has_layer_row(StorageRows *state, Relation data, HeapTuple newtuple);
static HeapTuple inherited_row(StorageRows *state, Relation data, HeapTuple newtuple);
static HeapTuple key_row(StorageRows *state, Relation data, HeapTuple newtuple, int branch, Snapshot snapshot);
static HeapTuple history_row(StorageRows *state, Relation data, HeapTuple newtuple, int branch, int64 bound);
static void load_levels(StorageRows *state, int layer, MemoryContext cxt);
static HeapTuple with_view_values(StorageRows *state, Relation data, HeapTuple newtuple, HeapTuple viewtuple, TupleDesc viewdesc);
static bool is_unique_changed(StorageRows *state, Relation data, HeapTuple newtuple, HeapTuple returned);
static void check_statement(StorageRows *state, Relation data, HeapTuple newtuple);
static Oid	view_of(Oid data);
static Oid	schema_owner(void);

void
rowbranch_storage_rows_init(void)
{
	prev_executor_run_hook = ExecutorRun_hook;
	ExecutorRun_hook = run_statement;
	prev_executor_finish_hook = ExecutorFinish_hook;
	ExecutorFinish_hook = finish_statement;
}

Datum
rowbranch_storage_rows(PG_FUNCTION_ARGS)
{
	TriggerData *trigdata = (TriggerData *) fcinfo->context;
	Relation	data;
	StorageRows *state;
	HeapTuple	newtuple;
	HeapTuple	oldtuple;
	HeapTuple	usernew;
	bool		before;
	TriggerEvent event;
	Relation	view;
	TriggerData call = {0};
	HeapTuple	returned;

	if (!CALLED_AS_TRIGGER(fcinfo) || TRIGGER_FIRED_BY_DELETE(trigdata->tg_event))
		elog(ERROR, "rowbranch_storage_rows must be an INSERT or UPDATE trigger");
	if (!TRIGGER_FIRED_FOR_ROW(trigdata->tg_event))
		return fire_statement_triggers(fcinfo, trigdata);
	data = trigdata->tg_relation;
	before = TRIGGER_FIRED_BEFORE(trigdata->tg_event);
	newtuple = TRIGGER_FIRED_BY_UPDATE(trigdata->tg_event) ? trigdata->tg_newtuple : trigdata->tg_trigtuple;
	returned = before ? newtuple : NULL;
	state = storage_rows(fcinfo, trigdata);
	if (is_key_update_of(state->view))
		return PointerGetDatum(key_update_row(state, trigdata, newtuple));
	if (state->view == rowbranch_truncating || !is_statement_row(state, data, newtuple))
		return PointerGetDatum(returned);
	if (!user_old_row(state, trigdata, before, before ? with_generated_key(state, data, newtuple) : newtuple, &oldtuple))
		return PointerGetDatum(returned);
	if (before && TRIGGER_FIRED_BY_UPDATE(trigdata->tg_event) && find_move(moves_of_statement(), data, oldtuple, true) != NULL)
		raise_key_taken(state, data);

	event = oldtuple == NULL ? TRIGGER_EVENT_INSERT : is_dead(state, data, newtuple) ? TRIGGER_EVENT_DELETE : TRIGGER_EVENT_UPDATE;
	view = relation_open(state->view, AccessShareLock);
	usernew = event == TRIGGER_EVENT_DELETE ? NULL : execute_attr_map_tuple(newtuple, state->to_view);
	call.type = T_TriggerData;
	call.tg_event = event;
	call.tg_relation = view;
	call.tg_trigtuple = event == TRIGGER_EVENT_INSERT ? usernew : execute_attr_map_tuple(oldtuple, state->to_view);
	call.tg_newtuple = event == TRIGGER_EVENT_UPDATE ? usernew : NULL;
	if (before && event == TRIGGER_EVENT_INSERT && is_skipped(state, data, newtuple))
		returned = NULL;
	else if (before)
	{
		bool		is_fired = event == TRIGGER_EVENT_INSERT && rowbranch_take_fired(view, usernew);
		HeapTuple	result = is_fired ? usernew : rowbranch_fire_before(state->triggers, &call);

		rowbranch_apply_met(view, result != NULL);
		if (result == NULL)
			returned = NULL;
		else if (usernew != NULL && result != usernew)
		{
			returned = with_view_values(state, data, newtuple, result, RelationGetDescr(view));
			if (event == TRIGGER_EVENT_UPDATE && !move_row(state, trigdata, oldtuple, newtuple, returned))
				returned = newtuple;
			else if (is_unique_changed(state, data, newtuple, returned))
				check_statement(state, data, newtuple);
		}
	}
	else
	{
		check_moves(moves_of_statement(), view);
		after_row(state, data, view, event, event == TRIGGER_EVENT_INSERT ? NULL : call.tg_trigtuple, usernew, newtuple);
	}
	relation_close(view, NoLock);
	return PointerGetDatum(returned);
}

Datum
rowbranch_vacate_key(PG_FUNCTION_ARGS)
{
	TriggerData *trigdata = (TriggerData *) fcinfo->context;
	StorageRows *state = (StorageRows *) fcinfo->flinfo->fn_extra;
	HeapTuple	moved;

	if (!CALLED_AS_TRIGGER(fcinfo) || !TRIGGER_FIRED_FOR_ROW(trigdata->tg_event) || !TRIGGER_FIRED_BEFORE(trigdata->tg_event) ||
		!TRIGGER_FIRED_BY_UPDATE(trigdata->tg_event) ||
		RelationGetNamespace(trigdata->tg_relation) != get_namespace_oid("rowbranch", false))
		elog(ERROR, "rowbranch_vacate_key must be a row-level BEFORE UPDATE trigger of a storage table");
	if (state == NULL)
	{
		MemoryContext oldcxt = MemoryContextSwitchTo(fcinfo->flinfo->fn_mcxt);

		state = palloc0(sizeof(StorageRows));
		state->branch_attno = attnameAttNum(trigdata->tg_relation, "rb_branch", false);
		state->dead_attno = attnameAttNum(trigdata->tg_relation, "rb_dead", false);
		load_key(state, trigdata->tg_relation);
		MemoryContextSwitchTo(oldcxt);
		fcinfo->flinfo->fn_extra = state;
	}
	moved = with_generated_key(state, trigdata->tg_relation, trigdata->tg_newtuple);
	if (is_key_moved(state, trigdata->tg_relation, trigdata->tg_trigtuple, moved))
		delete_dead_row(state, trigdata->tg_relation, trigdata->tg_trigtuple, moved);
	return PointerGetDatum(trigdata->tg_newtuple);
}

Node *
rowbranch_claim_key_call(Node *row, List *arbiters)
{
	Oid			argtypes[2] = {RECORDOID, OIDARRAYOID};
	Datum	   *oids = palloc_array(Datum, list_length(arbiters));
	ArrayType  *array;

	foreach_oid(oid, arbiters)
		oids[foreach_current_index(oid)] = ObjectIdGetDatum(oid);
	array = construct_array_builtin(oids, list_length(arbiters), OIDOID);
	return rowbranch_internal_call("claim_key", argtypes,
								   list_make2(row, makeConst(OIDARRAYOID, -1, InvalidOid, -1, PointerGetDatum(array), false, false)),
								   BOOLOID, COERCE_IMPLICIT_CAST);
}

Datum
rowbranch_claim_key(PG_FUNCTION_ARGS)
{
	FuncExpr   *call = (FuncExpr *) fcinfo->flinfo->fn_expr;
	ClaimedKeys *claims = fcinfo->flinfo->fn_extra;
	HeapTupleHeader given;
	HeapTupleData row;
	Datum	   *oids;
	int			noids;
	List	   *arbiters = NIL;
	Relation	data;

	if (call == NULL || !IsA(call, FuncExpr) || call->funcformat != COERCE_IMPLICIT_CAST)
		ereport(ERROR,
				(errcode(ERRCODE_INSUFFICIENT_PRIVILEGE),
				 errmsg("rowbranch.claim_key runs only inside INSERT ... ON CONFLICT on a branched table")));
	given = PG_GETARG_HEAPTUPLEHEADER(0);
	if (claims == NULL)
		claims = fcinfo->flinfo->fn_extra = begin_claims(fcinfo, get_typ_typrelid(HeapTupleHeaderGetTypeId(given)));
	deconstruct_array_builtin(PG_GETARG_ARRAYTYPE_P(1), OIDOID, &oids, NULL, &noids);
	for (int i = 0; i < noids; i++)
		arbiters = lappend_oid(arbiters, DatumGetObjectId(oids[i]));
	row.t_len = HeapTupleHeaderGetDatumLength(given);
	ItemPointerSetInvalid(&row.t_self);
	row.t_tableOid = claims->data;
	row.t_data = given;
	data = table_open(claims->data, RowExclusiveLock);
	claim_given_key(claims, data, &row, arbiters);
	table_close(data, NoLock);
	PG_RETURN_BOOL(true);
}

Datum
rowbranch_write_statement(PG_FUNCTION_ARGS)
{
	Oid			data = PG_GETARG_OID(0);

	for (RunningStatement *entry = running; entry != NULL; entry = entry->next)
	{
		if (entry->estate == NULL)
			continue;
		foreach_ptr(ResultRelInfo, result, entry->estate->es_opened_result_relations)
			if (RelationGetRelid(result->ri_RelationDesc) == data)
				PG_RETURN_INT64((int64) entry->estate->es_output_cid);
	}
	PG_RETURN_NULL();
}

Bitmapset *
rowbranch_updated_columns(Oid view)
{
	MemoryContext oldcxt;
	ListCell   *cell;

	if (running == NULL)
		return NULL;
	if (running->updated_view == view)
		return running->updated;
	oldcxt = MemoryContextSwitchTo(running->cxt);
	running->updated = NULL;
	foreach(cell, running->stmt->permInfos)
	{
		RTEPermissionInfo *perms = lfirst_node(RTEPermissionInfo, cell);

		if (perms->relid == view && (perms->requiredPerms & ACL_UPDATE) != 0)
			running->updated = bms_add_members(running->updated, perms->updatedCols);
	}
	MemoryContextSwitchTo(oldcxt);
	running->updated_view = view;
	return running->updated;
}

HeapTuple
rowbranch_key_update_new(Oid view)
{
	KeyUpdate  *update = moving_key_update(view);

	return update == NULL ? NULL : heap_copytuple(update->new);
}

HeapTuple
rowbranch_take_key_update_old(Oid view)
{
	KeyUpdate  *update = moving_key_update(view);
	HeapTuple	oldtuple;

	if (update == NULL)
		return NULL;
	oldtuple = heap_copytuple(update->old);
	drop_rows(update);
	return oldtuple;
}

Datum
rowbranch_key_moved(PG_FUNCTION_ARGS)
{
	FuncExpr   *call = (FuncExpr *) fcinfo->flinfo->fn_expr;
	Oid			view = PG_GETARG_OID(0);
	HeapTupleHeader given = PG_GETARG_HEAPTUPLEHEADER(1);
	KeyUpdate  *update;
	Relation	rel;
	HeapTuple	oldtuple;

	if (call == NULL || !IsA(call, FuncExpr) || call->funcformat != COERCE_IMPLICIT_CAST || !is_key_update_of(view))
		ereport(ERROR,
				(errcode(ERRCODE_INSUFFICIENT_PRIVILEGE),
				 errmsg("rowbranch.key_moved runs only inside an UPDATE of the key of a branched table")));
	update = begin_moved_rows();
	rel = relation_open(view, AccessShareLock);
	oldtuple = view_row_of(given, RelationGetDescr(rel));
	relation_close(rel, AccessShareLock);
	keep_rows(update, oldtuple, NULL);
	heap_freetuple(oldtuple);
	PG_RETURN_BOOL(true);
}

static KeyUpdate *
begin_moved_rows(void)
{
	KeyUpdate  *update = key_update_of_statement();
	MemoryContext oldcxt;

	if (update != NULL)
		return update;
	oldcxt = MemoryContextSwitchTo(running->cxt);
	update = palloc0(sizeof(KeyUpdate));
	update->cxt = running->cxt;
	update->callback.func = forget_key_update;
	update->callback.arg = update;
	MemoryContextRegisterResetCallback(running->cxt, &update->callback);
	update->next = key_updates;
	key_updates = update;
	MemoryContextSwitchTo(oldcxt);
	return update;
}

static HeapTuple
view_row_of(HeapTupleHeader given, TupleDesc viewdesc)
{
	TupleDesc	desc = lookup_rowtype_tupdesc(HeapTupleHeaderGetTypeId(given), HeapTupleHeaderGetTypMod(given));
	HeapTupleData row;
	Datum	   *fields = palloc_array(Datum, desc->natts);
	bool	   *field_nulls = palloc_array(bool, desc->natts);
	Datum	   *values = palloc0_array(Datum, viewdesc->natts);
	bool	   *nulls = palloc_array(bool, viewdesc->natts);
	int			next = 0;

	row.t_len = HeapTupleHeaderGetDatumLength(given);
	ItemPointerSetInvalid(&row.t_self);
	row.t_tableOid = InvalidOid;
	row.t_data = given;
	heap_deform_tuple(&row, desc, fields, field_nulls);
	for (int i = 0; i < viewdesc->natts; i++)
	{
		nulls[i] = true;
		if (TupleDescAttr(viewdesc, i)->attisdropped)
			continue;
		if (next >= desc->natts)
			elog(ERROR, "key update returned %d columns of a moved row, fewer than its view has", desc->natts);
		values[i] = fields[next];
		nulls[i] = field_nulls[next++];
	}
	if (next != desc->natts)
		elog(ERROR, "key update returned %d columns of a moved row, more than its view has", desc->natts);
	ReleaseTupleDesc(desc);
	return heap_form_tuple(viewdesc, values, nulls);
}

MemoryContext
rowbranch_statement_context(void)
{
	return running != NULL ? running->cxt : NULL;
}

static Datum
fire_statement_triggers(FunctionCallInfo fcinfo, TriggerData *trigdata)
{
	StorageRows *state;
	Relation	view;
	bool		before = TRIGGER_FIRED_BEFORE(trigdata->tg_event);
	Oid			data = RelationGetRelid(trigdata->tg_relation);
	NestedWrite *nested = running == NULL || running->data == data ? NULL : nested_write(running, data);
	TriggerEvent event = nested != NULL ? TRIGGER_EVENT_INSERT : running != NULL ? running->event : 0;
	bool		is_upsert = nested != NULL ? nested->is_upsert : running != NULL && running->is_upsert;
	WrittenRows *rows = nested != NULL ? &nested->rows : running != NULL ? &running->rows : NULL;

	if (running == NULL || (running->data != data && nested == NULL))
		return PointerGetDatum(NULL);
	state = storage_rows(fcinfo, trigdata);
	if (state->view == rowbranch_truncating)
		return PointerGetDatum(NULL);
	view = relation_open(state->view, AccessShareLock);
	if (before)
	{
		if (rowbranch_share_before(running->cxt, state->view, true, event))
			rowbranch_fire_statement(state->triggers, view, true, event);
		if (is_upsert && rowbranch_share_before(running->cxt, state->view, true, TRIGGER_EVENT_UPDATE))
			rowbranch_fire_statement(state->triggers, view, true, TRIGGER_EVENT_UPDATE);
	}
	else
	{
		Tuplestorestate *written = rows->written;
		SharedFiring *shared = rowbranch_shared_firing(running->cxt, state->view);

		rows->written = NULL;
		if (shared != NULL)
			rowbranch_share_after(shared, state->triggers, view, written, rows->desc, rows->is_deferred, event, is_upsert);
		else
			rowbranch_fire_after_statement(state->triggers, view, NULL, written, rows->desc, rows->is_deferred, event, is_upsert);
		if (written != NULL)
			tuplestore_end(written);
	}
	relation_close(view, NoLock);
	return PointerGetDatum(NULL);
}

static HeapTuple
key_update_row(StorageRows *state, TriggerData *trigdata, HeapTuple tombstone)
{
	HeapTuple	oldtuple;

	if (!TRIGGER_FIRED_BEFORE(trigdata->tg_event))
		return NULL;
	if (state->view == rowbranch_truncating || !user_old_row(state, trigdata, true, tombstone, &oldtuple))
		return tombstone;
	return fire_key_update(state, trigdata->tg_relation, oldtuple, tombstone);
}

static HeapTuple
fire_key_update(StorageRows *state, Relation data, HeapTuple oldtuple, HeapTuple tombstone)
{
	Relation	view = relation_open(state->view, AccessShareLock);
	KeyUpdate  *update = begin_key_update(data, view);
	TriggerData call = {0};
	HeapTuple	returned;

	call.type = T_TriggerData;
	call.tg_event = TRIGGER_EVENT_UPDATE;
	call.tg_relation = view;
	call.tg_trigtuple = execute_attr_map_tuple(oldtuple, state->to_view);
	call.tg_newtuple = assigned_row(update, tombstone, RelationGetDescr(view));
	returned = rowbranch_fire_before(state->triggers, &call);
	if (returned != NULL)
		keep_rows(update, call.tg_trigtuple, returned);
	relation_close(view, NoLock);
	return returned == NULL ? NULL : tombstone;
}

static bool
is_key_update_of(Oid view)
{
	return running != NULL && running->is_key_update && running->data == view;
}

static KeyUpdate *
moving_key_update(Oid view)
{
	KeyUpdate  *update = is_key_update_of(view) ? key_update_of_statement() : NULL;

	if (update != NULL && update->old == NULL)
		elog(ERROR, "key update of \"%s\" inserts a row it has not moved", get_rel_name(view));
	return update;
}

static KeyUpdate *
key_update_of_statement(void)
{
	KeyUpdate  *update = key_updates;

	while (update != NULL && (running == NULL || update->cxt != running->cxt))
		update = update->next;
	return update;
}

static KeyUpdate *
begin_key_update(Relation data, Relation view)
{
	KeyUpdate  *update = key_update_of_statement();
	ResultRelInfo *target;
	MemoryContext oldcxt;

	if (update != NULL)
		return update;
	oldcxt = MemoryContextSwitchTo(running->cxt);
	target = returning_target(data);
	update = palloc0(sizeof(KeyUpdate));
	update->cxt = running->cxt;
	update->assigned = target->ri_projectReturning;
	update->slot = MakeSingleTupleTableSlot(CreateTupleDescCopy(RelationGetDescr(data)), &TTSOpsHeapTuple);
	target->ri_projectReturning = stored_columns(update->assigned, data, view);
	update->callback.func = forget_key_update;
	update->callback.arg = update;
	MemoryContextRegisterResetCallback(running->cxt, &update->callback);
	update->next = key_updates;
	key_updates = update;
	MemoryContextSwitchTo(oldcxt);
	return update;
}

static ResultRelInfo *
returning_target(Relation data)
{
	ListCell   *cell;

	foreach(cell, running->estate->es_opened_result_relations)
	{
		ResultRelInfo *target = lfirst(cell);

		if (RelationGetRelid(target->ri_RelationDesc) == RelationGetRelid(data) && target->ri_projectReturning != NULL)
			return target;
	}
	elog(ERROR, "key update does not return the rows it moves from \"%s\"", RelationGetRelationName(data));
}

static ProjectionInfo *
stored_columns(ProjectionInfo *assigned, Relation data, Relation view)
{
	TupleDesc	viewdesc = RelationGetDescr(view);
	TupleDesc	datadesc = RelationGetDescr(data);
	List	   *entries = NIL;

	for (int i = 0; i < viewdesc->natts; i++)
	{
		AttrNumber	attno;
		Form_pg_attribute attr;

		if (TupleDescAttr(viewdesc, i)->attisdropped)
			continue;
		attno = attnameAttNum(data, NameStr(TupleDescAttr(viewdesc, i)->attname), false);
		attr = TupleDescAttr(datadesc, attno - 1);
		entries = lappend(entries, makeTargetEntry((Expr *) makeVar(1, attno, attr->atttypid, attr->atttypmod, attr->attcollation, 0),
												   list_length(entries) + 1, NULL, false));
	}
	return ExecBuildProjectionInfo(entries, assigned->pi_exprContext, assigned->pi_state.resultslot, NULL, datadesc);
}

static HeapTuple
assigned_row(KeyUpdate *update, HeapTuple tombstone, TupleDesc viewdesc)
{
	ExprContext *econtext = update->assigned->pi_exprContext;
	TupleTableSlot *scan = econtext->ecxt_scantuple;
	TupleTableSlot *outer = econtext->ecxt_outertuple;
	Datum	   *values = palloc0(sizeof(Datum) * viewdesc->natts);
	bool	   *nulls = palloc(sizeof(bool) * viewdesc->natts);
	TupleTableSlot *row;
	int			next = 0;

	ExecStoreHeapTuple(tombstone, update->slot, false);
	econtext->ecxt_scantuple = update->slot;
	econtext->ecxt_outertuple = NULL;
	row = ExecProject(update->assigned);
	econtext->ecxt_scantuple = scan;
	econtext->ecxt_outertuple = outer;
	for (int i = 0; i < viewdesc->natts; i++)
	{
		nulls[i] = TupleDescAttr(viewdesc, i)->attisdropped || row->tts_isnull[next];
		if (TupleDescAttr(viewdesc, i)->attisdropped)
			continue;
		values[i] = row->tts_values[next++];
	}
	return heap_form_tuple(viewdesc, values, nulls);
}

static void
keep_rows(KeyUpdate *update, HeapTuple oldtuple, HeapTuple newtuple)
{
	MemoryContext oldcxt = MemoryContextSwitchTo(update->cxt);

	drop_rows(update);
	update->old = heap_copytuple(oldtuple);
	update->new = heap_copytuple(newtuple);
	MemoryContextSwitchTo(oldcxt);
}

static void
drop_rows(KeyUpdate *update)
{
	if (update->old == NULL)
		return;
	heap_freetuple(update->old);
	if (update->new != NULL)
		heap_freetuple(update->new);
	update->old = NULL;
	update->new = NULL;
}

static void
forget_key_update(void *arg)
{
	KeyUpdate **link = &key_updates;

	while (*link != NULL && *link != arg)
		link = &(*link)->next;
	if (*link != NULL)
		*link = (*link)->next;
}

static bool
move_row(StorageRows *state, TriggerData *trigdata, HeapTuple oldtuple, HeapTuple given, HeapTuple returned)
{
	Relation	data = trigdata->tg_relation;
	bool		is_inherited = TRIGGER_FIRED_BY_INSERT(trigdata->tg_event);
	HeapTuple	keyed = with_generated_key(state, data, given);
	HeapTuple	moved = with_generated_key(state, data, returned);
	MovedRows  *moves;

	if (is_same_image(state, data, moved, keyed) || has_null_key(state, data, moved) ||
		is_same_key(state, data, moved, keyed) || is_same_key(state, data, moved, oldtuple))
		return true;
	if (is_inherited && has_layer_row(state, data, keyed))
		return false;
	moves = begin_moves(state, data);
	claim_key(state, data, moves, moved);
	remember_move(moves, data, oldtuple, moved, is_inherited);
	if (is_inherited)
		put_tombstone(state, data, oldtuple, moved);
	return true;
}

static void
claim_key(StorageRows *state, Relation data, MovedRows *moves, HeapTuple moved)
{
	HeapTuple	found;

	while ((found = settled_row(state, data, moved)) != NULL)
	{
		if (!is_dead(state, data, found))
			raise_key_taken(state, data);
		CommandCounterIncrement();
		if (delete_row(data, found))
		{
			save_tombstone(state, &moves->last_fork, data, found, seq_of(state, data, moved));
			return;
		}
	}
	found = find_move(moves, data, moved, false) != NULL ? NULL : inherited_row(state, data, moved);
	if (found != NULL && !is_dead(state, data, found))
		raise_key_taken(state, data);
}

static void
raise_key_taken(StorageRows *state, Relation data)
{
	const char *name = get_rel_name(state->index);

	ereport(ERROR,
			(errcode(ERRCODE_UNIQUE_VIOLATION),
			 errmsg("duplicate key value violates unique constraint \"%s\"", name),
			 errtableconstraint(data, name)));
}

static MovedRows *
moves_of_statement(void)
{
	MovedRows  *moves = moved_rows;

	while (moves != NULL && (running == NULL || moves->cxt != running->cxt))
		moves = moves->next;
	return moves;
}

static MovedRows *
begin_moves(StorageRows *state, Relation data)
{
	MovedRows  *moves = moves_of_statement();
	HASHCTL		ctl = {.keysize = sizeof(MovedKey), .entrysize = sizeof(MovedKeyEntry)};

	if (moves != NULL)
		return moves;
	moves = MemoryContextAllocZero(running->cxt, sizeof(MovedRows));
	moves->cxt = running->cxt;
	moves->data = RelationGetRelid(data);
	moves->state = state;
	moves->last_fork = -1;
	ctl.hcxt = running->cxt;
	moves->keys = hash_create("rowbranch moved keys", 64, &ctl, HASH_ELEM | HASH_BLOBS | HASH_CONTEXT);
	moves->callback.func = forget_moves;
	moves->callback.arg = moves;
	MemoryContextRegisterResetCallback(running->cxt, &moves->callback);
	moves->next = moved_rows;
	moved_rows = moves;
	return moves;
}

static void
forget_moves(void *arg)
{
	MovedRows **link = &moved_rows;

	while (*link != NULL && *link != arg)
		link = &(*link)->next;
	if (*link != NULL)
		*link = (*link)->next;
}

static MovedRow *
find_move(MovedRows *moves, Relation data, HeapTuple tuple, bool is_new)
{
	MovedKeyEntry *entry;
	MovedKey	key;

	if (moves == NULL)
		return NULL;
	key = moved_key(moves->state, data, tuple, is_new);
	entry = hash_search(moves->keys, &key, HASH_FIND, NULL);
	if (entry == NULL)
		return NULL;
	foreach_ptr(MovedRow, row, entry->rows)
		if (is_same_image(moves->state, data, is_new ? row->new : row->old, tuple))
			return row;
	return NULL;
}

static void
remember_move(MovedRows *moves, Relation data, HeapTuple old, HeapTuple new, bool is_inherited)
{
	MemoryContext oldcxt = MemoryContextSwitchTo(moves->cxt);
	MovedRow   *row = palloc(sizeof(MovedRow));
	MovedKey	key = moved_key(moves->state, data, is_inherited ? new : old, is_inherited);
	MovedKeyEntry *entry;
	bool		found;

	row->old = heap_copytuple(old);
	row->new = heap_copytuple(new);
	row->is_inherited = is_inherited;
	moves->rows = lappend(moves->rows, row);
	entry = hash_search(moves->keys, &key, HASH_ENTER, &found);
	entry->rows = lappend(found ? entry->rows : NIL, row);
	MemoryContextSwitchTo(oldcxt);
}

static MovedKey
moved_key(StorageRows *state, Relation data, HeapTuple tuple, bool is_new)
{
	MovedKey	key = {0, is_new};

	for (int i = 1; i < state->nkeys; i++)
	{
		Form_pg_attribute attr = TupleDescAttr(RelationGetDescr(data), state->key_attnos[i] - 1);
		bool		isnull;
		Datum		value = heap_getattr(tuple, attr->attnum, RelationGetDescr(data), &isnull);

		key.hash = hash_combine(key.hash, isnull ? 0 : datum_image_hash(value, attr->attbyval, attr->attlen));
	}
	return key;
}

static bool
is_same_image(StorageRows *state, Relation data, HeapTuple left, HeapTuple right)
{
	for (int i = 1; i < state->nkeys; i++)
	{
		Form_pg_attribute attr = TupleDescAttr(RelationGetDescr(data), state->key_attnos[i] - 1);
		bool		left_null;
		bool		right_null;
		Datum		left_value = heap_getattr(left, attr->attnum, RelationGetDescr(data), &left_null);
		Datum		right_value = heap_getattr(right, attr->attnum, RelationGetDescr(data), &right_null);

		if (left_null || right_null || !datum_image_eq(left_value, right_value, attr->attbyval, attr->attlen))
			return false;
	}
	return true;
}

static void
finish_moves(MovedRows *moves)
{
	Relation	data = table_open(moves->data, RowExclusiveLock);
	StorageRows *state = moves->state;

	foreach_ptr(MovedRow, row, moves->rows)
	{
		HeapTuple	found = settled_row(state, data, row->is_inherited ? row->new : row->old);

		if (row->is_inherited && found != NULL && !TransactionIdIsCurrentTransactionId(HeapTupleHeaderGetXmin(found->t_data)))
			raise_key_taken(state, data);
		if (!row->is_inherited && found == NULL)
			put_tombstone(state, data, row->old, row->new);
	}
	table_close(data, NoLock);
	CommandCounterIncrement();
}

static void
check_moves(MovedRows *moves, Relation view)
{
	List	   *olds = NIL;
	List	   *news = NIL;
	Relation	data;

	if (moves == NULL || moves->is_checked)
		return;
	moves->is_checked = true;
	data = table_open(moves->data, NoLock);
	foreach_ptr(MovedRow, row, moves->rows)
	{
		olds = lappend(olds, execute_attr_map_tuple(row->old, moves->state->to_view));
		news = lappend(news, execute_attr_map_tuple(row->new, moves->state->to_view));
	}
	rowbranch_check_moved(view, data, layer_of(moves->state, data, ((MovedRow *) linitial(moves->rows))->new), olds, news);
	table_close(data, NoLock);
}

static void
put_tombstone(StorageRows *state, Relation data, HeapTuple oldtuple, HeapTuple newtuple)
{
	TupleDesc	datadesc = RelationGetDescr(data);
	Datum	   *values = palloc(sizeof(Datum) * datadesc->natts);
	bool	   *nulls = palloc(sizeof(bool) * datadesc->natts);

	heap_deform_tuple(oldtuple, datadesc, values, nulls);
	for (int i = 0; i < datadesc->natts; i++)
		nulls[i] = nulls[i] || TupleDescAttr(datadesc, i)->attgenerated == ATTRIBUTE_GENERATED_VIRTUAL;
	values[state->branch_attno - 1] = Int32GetDatum(layer_of(state, data, newtuple));
	values[state->seq_attno - 1] = Int64GetDatum(seq_of(state, data, newtuple));
	values[state->dead_attno - 1] = BoolGetDatum(true);
	store_row(data, heap_form_tuple(datadesc, values, nulls));
}

static void
save_tombstone(StorageRows *state, int64 *last_fork, Relation data, HeapTuple tombstone, int64 until)
{
	int64		seq = seq_of(state, data, tombstone);
	Relation	base;
	TupleDesc	basedesc;
	Datum	   *values;
	bool	   *nulls;

	if (seq >= until || seq > last_fork_of(last_fork, layer_of(state, data, tombstone)))
		return;
	base = table_open(base_of(RelationGetRelid(data)), RowExclusiveLock);
	basedesc = RelationGetDescr(base);
	values = palloc0(sizeof(Datum) * basedesc->natts);
	nulls = palloc(sizeof(bool) * basedesc->natts);
	for (int i = 0; i < basedesc->natts; i++)
	{
		Form_pg_attribute attr = TupleDescAttr(basedesc, i);
		AttrNumber	attno = attr->attisdropped ? InvalidAttrNumber : get_attnum(RelationGetRelid(data), NameStr(attr->attname));

		nulls[i] = attno == InvalidAttrNumber;
		if (!nulls[i])
			values[i] = heap_getattr(tombstone, attno, RelationGetDescr(data), &nulls[i]);
	}
	values[attnameAttNum(base, "rb_until", false) - 1] = Int64GetDatum(until);
	nulls[attnameAttNum(base, "rb_until", false) - 1] = false;
	store_row(base, heap_form_tuple(basedesc, values, nulls));
	table_close(base, NoLock);
}

static int64
last_fork_of(int64 *last_fork, int layer)
{
	Oid			argtypes[1] = {INT4OID};
	Datum		args[1] = {Int32GetDatum(layer)};

	if (*last_fork < 0)
		*last_fork = DatumGetInt64(rowbranch_bookkeeping("SELECT coalesce(max(b.fork_seq), 0) FROM rowbranch.branch_list b "
														 "WHERE b.parent = $1", 1, argtypes, args));
	return *last_fork;
}

static ClaimedKeys *
begin_claims(FunctionCallInfo fcinfo, Oid data_oid)
{
	MemoryContext cxt = rowbranch_statement_context();
	MemoryContext oldcxt;
	ClaimedKeys *claims;
	Relation	data;

	if (cxt == NULL || get_rel_namespace(data_oid) != get_namespace_oid("rowbranch", false))
		elog(ERROR, "rowbranch.claim_key needs a row of a storage table and a running statement");
	oldcxt = MemoryContextSwitchTo(cxt);
	data = table_open(data_oid, AccessShareLock);
	claims = palloc0_object(ClaimedKeys);
	claims->cxt = cxt;
	claims->data = data_oid;
	claims->last_fork = -1;
	claims->state = palloc0_object(StorageRows);
	claims->state->cxt = cxt;
	claims->state->branch_attno = attnameAttNum(data, "rb_branch", false);
	claims->state->seq_attno = attnameAttNum(data, "rb_seq", false);
	claims->state->dead_attno = attnameAttNum(data, "rb_dead", false);
	load_key(claims->state, data);
	table_close(data, NoLock);
	claims->callback.func = forget_claims;
	claims->callback.arg = claims;
	MemoryContextRegisterResetCallback(cxt, &claims->callback);
	claims->next = claimed_keys;
	claimed_keys = claims;
	MemoryContextSwitchTo(oldcxt);
	return claims;
}

static void
forget_claims(void *arg)
{
	ClaimedKeys **link = &claimed_keys;

	while (*link != NULL && *link != arg)
		link = &(*link)->next;
	if (*link != NULL)
		*link = (*link)->next;
}

static void
claim_given_key(ClaimedKeys *claims, Relation data, HeapTuple row, List *arbiters)
{
	StorageRows *state = claims->state;
	HeapTuple	taken = NULL;
	HeapTuple	found;

	if (has_null_key(state, data, row) || is_settled_live_key(state, data, row) || is_conflicting(data, row, arbiters, &taken))
		return;
	while ((found = settled_row(state, data, row)) != NULL)
	{
		if (!is_dead(state, data, found))
			return;
		CommandCounterIncrement();
		if (delete_row(data, found))
		{
			save_tombstone(state, &claims->last_fork, data, found, seq_of(state, data, row));
			remember_claim(claims, row, found);
			return;
		}
	}
	found = inherited_row(state, data, row);
	if (found != NULL && !is_dead(state, data, found))
		raise_key_taken(state, data);
}

static bool
is_settled_live_key(StorageRows *state, Relation data, HeapTuple row)
{
	SnapshotData dirty;
	HeapTuple	found;

	InitDirtySnapshot(dirty);
	found = key_row(state, data, row, layer_of(state, data, row), &dirty);
	return found != NULL && !TransactionIdIsValid(dirty.xmin) && !TransactionIdIsValid(dirty.xmax) && !is_dead(state, data, found);
}

static void
remember_claim(ClaimedKeys *claims, HeapTuple row, HeapTuple tombstone)
{
	MemoryContext oldcxt = MemoryContextSwitchTo(claims->cxt);

	claims->rows = lappend(claims->rows, heap_copytuple(row));
	claims->tombstones = lappend(claims->tombstones, heap_copytuple(tombstone));
	MemoryContextSwitchTo(oldcxt);
}

static void
finish_claims(void)
{
	for (ClaimedKeys *claims = claimed_keys; claims != NULL; claims = claims->next)
	{
		Relation	data;
		ListCell   *row;
		ListCell   *tombstone;

		if (claims->cxt != running->cxt || claims->rows == NIL)
			continue;
		data = table_open(claims->data, RowExclusiveLock);
		forboth(row, claims->rows, tombstone, claims->tombstones)
			if (settled_row(claims->state, data, lfirst(row)) == NULL)
				put_tombstone(claims->state, data, lfirst(tombstone), lfirst(row));
		claims->rows = NIL;
		claims->tombstones = NIL;
		table_close(data, NoLock);
		CommandCounterIncrement();
	}
}

static void
store_row(Relation rel, HeapTuple tuple)
{
	EState	   *estate = CreateExecutorState();
	ResultRelInfo *info = makeNode(ResultRelInfo);
	TupleTableSlot *slot = table_slot_create(rel, NULL);

	InitResultRelInfo(info, rel, 1, NULL, 0);
	ExecOpenIndices(info, false);
	ExecForceStoreHeapTuple(tuple, slot, false);
	table_tuple_insert(rel, slot, GetCurrentCommandId(true), 0, NULL);
	(void) ExecInsertIndexTuples(info, slot, estate, false, false, NULL, NIL, false);
	ExecCloseIndices(info);
	ExecDropSingleTupleTableSlot(slot);
	FreeExecutorState(estate);
}

static void
after_row(StorageRows *state, Relation data, Relation view, TriggerEvent event, HeapTuple oldtuple, HeapTuple newtuple, HeapTuple stored)
{
	RunningStatement *statement = running;
	bool		is_own = statement != NULL && statement->data == RelationGetRelid(data);
	NestedWrite *nested = statement == NULL || is_own ? NULL : nested_write(statement, RelationGetRelid(data));
	WrittenRows *rows = is_own ? &statement->rows : nested != NULL ? &nested->rows : NULL;
	bool		is_deferred = rows != NULL && (rowbranch_defers_after_rows(state->triggers) ||
											   (is_own && statement->event == TRIGGER_EVENT_UPDATE && is_checked_row(state, data, stored)) ||
											   rowbranch_shared_firing(statement->cxt, RelationGetRelid(view)) != NULL);

	if (is_deferred || (rows != NULL && rowbranch_has_transition_tables(state->triggers)))
	{
		rows->is_deferred = is_deferred;
		if (rows->written == NULL)
		{
			MemoryContext oldcxt = MemoryContextSwitchTo(statement->cxt);

			rows->desc = rowbranch_written_desc(RelationGetDescr(view));
			rows->written = tuplestore_begin_heap(false, false, work_mem);
			MemoryContextSwitchTo(oldcxt);
		}
		rowbranch_add_written(rows->written, rows->desc, RelationGetDescr(view), event, oldtuple, newtuple);
	}
	if (!is_deferred)
		rowbranch_fire_after(state->triggers, view, event, oldtuple, newtuple);
}

static void
run_statement(QueryDesc *queryDesc, ScanDirection direction, uint64 count)
{
	RunningStatement entry;

	keep_outer_settings(queryDesc);
	enter_statement(&entry, queryDesc);
	PG_TRY();
	{
		if (prev_executor_run_hook)
			prev_executor_run_hook(queryDesc, direction, count);
		else
			standard_ExecutorRun(queryDesc, direction, count);
	}
	PG_FINALLY();
	{
		running = entry.next;
	}
	PG_END_TRY();
}

Datum
rowbranch_count_written(PG_FUNCTION_ARGS)
{
	int64		written = PG_GETARG_INT64(0);

	if (running == NULL || running->estate == NULL)
		elog(ERROR, "rowbranch: count_written called outside a rewritten write");
	running->estate->es_processed += (uint64) written;
	PG_RETURN_INT64(written);
}

static void
finish_statement(QueryDesc *queryDesc)
{
	RunningStatement entry;

	enter_statement(&entry, queryDesc);
	PG_TRY();
	{
		MovedRows  *moves = moves_of_statement();

		if (moves != NULL)
			finish_moves(moves);
		finish_claims();
		if (prev_executor_finish_hook)
			prev_executor_finish_hook(queryDesc);
		else
			standard_ExecutorFinish(queryDesc);
		finish_claims();
		restore_outer_settings(entry.cxt);
		rowbranch_end_pending(entry.cxt, (queryDesc->estate->es_top_eflags & EXEC_FLAG_SKIP_TRIGGERS) == 0);
		if (entry.rows.written != NULL)
			tuplestore_end(entry.rows.written);
		foreach_ptr(NestedWrite, nested, entry.nested)
			if (nested->rows.written != NULL)
				tuplestore_end(nested->rows.written);
	}
	PG_FINALLY();
	{
		running = entry.next;
	}
	PG_END_TRY();
}

static void
keep_outer_settings(QueryDesc *queryDesc)
{
	Oid			schema;

	if (running == NULL || queryDesc->estate == NULL || queryDesc->estate->es_opened_result_relations == NIL)
		return;
	schema = get_namespace_oid("rowbranch", true);
	foreach_ptr(ResultRelInfo, result, queryDesc->estate->es_opened_result_relations)
		if (RelationGetNamespace(result->ri_RelationDesc) == schema &&
			strncmp(RelationGetRelationName(result->ri_RelationDesc), "data_", 5) == 0)
			keep_settings(queryDesc->estate->es_query_cxt, RelationGetRelid(result->ri_RelationDesc));
}

static void
keep_settings(MemoryContext cxt, Oid data)
{
	static const char *const kinds[STATEMENT_SETTINGS] = {"write", "upsert", "checked", "skip", "assigned", "statement"};
	MemoryContext oldcxt;
	OuterSettings *kept;

	for (kept = outer_settings; kept != NULL; kept = kept->next)
		if (kept->cxt == cxt && kept->data == data)
			return;
	oldcxt = MemoryContextSwitchTo(cxt);
	kept = palloc0_object(OuterSettings);
	kept->cxt = cxt;
	kept->data = data;
	for (int i = 0; i < STATEMENT_SETTINGS; i++)
	{
		const char *value;

		kept->names[i] = psprintf("rowbranch.%s_%u", kinds[i], data);
		value = GetConfigOption(kept->names[i], true, false);
		kept->values[i] = pstrdup(value == NULL ? "" : value);
	}
	kept->callback.func = forget_outer_settings;
	kept->callback.arg = kept;
	MemoryContextRegisterResetCallback(cxt, &kept->callback);
	kept->next = outer_settings;
	outer_settings = kept;
	MemoryContextSwitchTo(oldcxt);
}

static void
restore_outer_settings(MemoryContext cxt)
{
	for (OuterSettings *kept = outer_settings; kept != NULL; kept = kept->next)
	{
		if (kept->cxt != cxt)
			continue;
		for (int i = 0; i < STATEMENT_SETTINGS; i++)
		{
			const char *value = GetConfigOption(kept->names[i], true, false);

			if (value != NULL && strcmp(value, kept->values[i]) != 0)
				(void) set_config_option(kept->names[i], kept->values[i], PGC_USERSET, PGC_S_SESSION, GUC_ACTION_LOCAL, true, 0, false);
		}
	}
}

static void
forget_outer_settings(void *arg)
{
	OuterSettings **link = &outer_settings;

	while (*link != NULL && *link != arg)
		link = &(*link)->next;
	if (*link != NULL)
		*link = (*link)->next;
}

static void
enter_statement(RunningStatement *entry, QueryDesc *queryDesc)
{
	PlannedStmt *stmt = queryDesc->plannedstmt;
	const char *marker = rowbranch_rewritten_marker(stmt);

	entry->data = InvalidOid;
	entry->event = 0;
	entry->is_upsert = false;
	entry->is_key_update = marker != NULL && strcmp(marker, KEY_MARKER) == 0;
	entry->stmt = stmt;
	entry->estate = queryDesc->estate;
	entry->cxt = queryDesc->estate != NULL ? queryDesc->estate->es_query_cxt : CurrentMemoryContext;
	entry->updated_view = InvalidOid;
	entry->updated = NULL;
	entry->rows.written = NULL;
	entry->rows.desc = NULL;
	entry->rows.is_deferred = false;
	entry->nested = NIL;
	entry->is_nested_known = false;
	entry->next = running;
	running = entry;
	if (marker == NULL)
		return;
	if (strcmp(marker, UPDATE_MARKER) == 0 || strcmp(marker, MERGE_UPDATE_MARKER) == 0)
		entry->event = TRIGGER_EVENT_UPDATE;
	else if (strcmp(marker, DELETE_MARKER) == 0 || strcmp(marker, MERGE_DELETE_MARKER) == 0)
		entry->event = TRIGGER_EVENT_DELETE;
	else
	{
		entry->event = TRIGGER_EVENT_INSERT;
		entry->is_upsert = strcmp(marker, UPSERT_MARKER) == 0;
	}
	entry->data = rt_fetch(rowbranch_rewritten_result(stmt), stmt->rtable)->relid;
}

static NestedWrite *
nested_write(RunningStatement *statement, Oid data)
{
	if (!statement->is_nested_known)
	{
		MemoryContext oldcxt = MemoryContextSwitchTo(statement->cxt);
		List	   *datas = NIL;
		List	   *upserts = NIL;

		if (statement->stmt != NULL)
			rowbranch_nested_writes(statement->stmt, &datas, &upserts);
		foreach_oid(written, datas)
		{
			NestedWrite *nested = palloc0_object(NestedWrite);

			nested->data = written;
			nested->is_upsert = list_member_oid(upserts, written);
			statement->nested = lappend(statement->nested, nested);
		}
		statement->is_nested_known = true;
		MemoryContextSwitchTo(oldcxt);
	}
	foreach_ptr(NestedWrite, nested, statement->nested)
		if (nested->data == data)
			return nested;
	return NULL;
}

static bool
user_old_row(StorageRows *state, TriggerData *trigdata, bool before, HeapTuple newtuple, HeapTuple *oldtuple)
{
	Relation	data = trigdata->tg_relation;
	bool		is_upsert = is_upsert_row(state, data, newtuple);
	HeapTuple	inherited;
	MovedRow   *move = before ? NULL : find_move(moves_of_statement(), data, newtuple, true);

	*oldtuple = move != NULL ? move->old : NULL;
	if (move != NULL)
		return true;
	if (TRIGGER_FIRED_BY_UPDATE(trigdata->tg_event))
	{
		if (is_dead(state, data, trigdata->tg_trigtuple))
			return !before;
		*oldtuple = trigdata->tg_trigtuple;
		return true;
	}
	if (is_upsert && skip_mode(state, data, newtuple) != NULL && strcmp(skip_mode(state, data, newtuple), SKIP_NONE) == 0)
		return true;
	if (!is_upsert)
	{
		if (before && has_layer_row(state, data, newtuple))
			return false;
		*oldtuple = inherited_row(state, data, newtuple);
		if (*oldtuple == NULL)
			elog(ERROR, "row of \"%s\" that the statement changes is not visible on its branch", RelationGetRelationName(data));
		return true;
	}
	if (before && key_row(state, data, newtuple, layer_of(state, data, newtuple), GetActiveSnapshot()) != NULL)
		return true;
	inherited = inherited_row(state, data, newtuple);
	if (inherited == NULL || is_dead(state, data, inherited))
		return true;
	if (before && has_layer_row(state, data, newtuple))
		return false;
	*oldtuple = inherited;
	return true;
}

static const char *
skip_mode(StorageRows *state, Relation data, HeapTuple newtuple)
{
	const char *entry = GetConfigOption(state->skip_setting, true, false);
	int64		seq = seq_of(state, data, newtuple);

	while (entry != NULL && entry[0] != '\0')
	{
		const char *next = strchr(entry, ',');
		char	   *mode;

		if (strtoi64(entry, &mode, 10) == seq && mode[0] == ' ')
			return next == NULL ? pstrdup(mode + 1) : pnstrdup(mode + 1, next - mode - 1);
		entry = next == NULL ? NULL : next + 1;
	}
	return NULL;
}

static bool
is_skipped(StorageRows *state, Relation data, HeapTuple newtuple)
{
	const char *mode = skip_mode(state, data, newtuple);
	HeapTuple	taken;

	if (mode == NULL || strcmp(mode, SKIP_NONE) == 0)
		return false;
	taken = settled_row(state, data, with_generated_key(state, data, newtuple));
	return (taken != NULL && !is_dead(state, data, taken) && is_skipped_for(taken)) ||
		(strcmp(mode, SKIP_ANY) == 0 && is_value_taken(data, newtuple));
}

static bool
is_value_taken(Relation data, HeapTuple newtuple)
{
	Oid			key = RelationGetPrimaryKeyIndex(data, false);
	List	   *arbiters = NIL;
	HeapTuple	taken = NULL;

	foreach_oid(oid, RelationGetIndexList(data))
	{
		Relation	index = index_open(oid, AccessShareLock);

		if (oid != key && (index->rd_index->indisunique || index->rd_index->indisexclusion) && index->rd_index->indisready)
			arbiters = lappend_oid(arbiters, oid);
		index_close(index, AccessShareLock);
	}
	return arbiters != NIL && is_conflicting(data, newtuple, arbiters, &taken) && (taken == NULL || is_skipped_for(taken));
}

static bool
is_conflicting(Relation data, HeapTuple newtuple, List *arbiters, HeapTuple *taken)
{
	EState	   *estate = CreateExecutorState();
	ResultRelInfo *info = makeNode(ResultRelInfo);
	TupleTableSlot *slot = table_slot_create(data, NULL);
	ItemPointerData conflict;
	ItemPointerData none;
	bool		is_taken;

	ItemPointerSetInvalid(&none);
	InitResultRelInfo(info, data, 1, NULL, 0);
	ExecOpenIndices(info, true);
	ExecForceStoreHeapTuple(newtuple, slot, false);
	if (data->rd_att->constr != NULL && data->rd_att->constr->has_generated_stored)
		ExecComputeStoredGenerated(info, estate, slot, CMD_INSERT);
	is_taken = !ExecCheckIndexConstraints(info, slot, estate, &conflict, &none, arbiters);
	if (is_taken && table_tuple_fetch_row_version(data, &conflict, SnapshotAny, slot))
		*taken = ExecCopySlotHeapTuple(slot);
	ExecCloseIndices(info);
	ExecDropSingleTupleTableSlot(slot);
	FreeExecutorState(estate);
	return is_taken;
}

static bool
is_skipped_for(HeapTuple taken)
{
	return !IsolationUsesXactSnapshot() || TransactionIdIsCurrentTransactionId(HeapTupleHeaderGetXmin(taken->t_data));
}

static bool
is_checked_row(StorageRows *state, Relation data, HeapTuple newtuple)
{
	return is_listed(state->checked_setting, seq_of(state, data, newtuple));
}

static bool
is_upsert_row(StorageRows *state, Relation data, HeapTuple newtuple)
{
	return is_listed(state->upsert_setting, seq_of(state, data, newtuple));
}

static bool
is_listed(const char *setting, int64 seq)
{
	const char *item = GetConfigOption(setting, true, false);
	char	   *end;

	while (item != NULL && item[0] != '\0')
	{
		if (strtoi64(item, &end, 10) == seq)
			return true;
		item = end[0] == ' ' ? end + 1 : NULL;
	}
	return false;
}

static void
add_listed(const char *setting, int64 seq)
{
	const char *list = GetConfigOption(setting, true, false);
	char	   *value;

	if (is_listed(setting, seq))
		return;
	value = list == NULL || list[0] == '\0' ? psprintf(INT64_FORMAT, seq) : psprintf("%s " INT64_FORMAT, list, seq);
	(void) set_config_option(setting, value, PGC_USERSET, PGC_S_SESSION, GUC_ACTION_LOCAL, true, 0, false);
}

static bool
is_dead(StorageRows *state, Relation data, HeapTuple tuple)
{
	bool		isnull;

	return DatumGetBool(heap_getattr(tuple, state->dead_attno, RelationGetDescr(data), &isnull));
}

static int
layer_of(StorageRows *state, Relation data, HeapTuple tuple)
{
	bool		isnull;

	return DatumGetInt32(heap_getattr(tuple, state->branch_attno, RelationGetDescr(data), &isnull));
}

static int64
seq_of(StorageRows *state, Relation data, HeapTuple tuple)
{
	bool		isnull;

	return DatumGetInt64(heap_getattr(tuple, state->seq_attno, RelationGetDescr(data), &isnull));
}

static StorageRows *
storage_rows(FunctionCallInfo fcinfo, TriggerData *trigdata)
{
	StorageRows *state = (StorageRows *) fcinfo->flinfo->fn_extra;
	Relation	data = trigdata->tg_relation;
	TupleDesc	datadesc = RelationGetDescr(data);
	MemoryContext cxt = fcinfo->flinfo->fn_mcxt;
	MemoryContext oldcxt;
	Relation	view;
	TupleDesc	viewdesc;

	if (state != NULL)
		return state;
	oldcxt = MemoryContextSwitchTo(cxt);
	state = palloc0(sizeof(StorageRows));
	state->cxt = cxt;
	state->view = view_of(RelationGetRelid(data));
	view = relation_open(state->view, AccessShareLock);
	viewdesc = CreateTupleDescCopy(RelationGetDescr(view));
	state->triggers = rowbranch_user_triggers(trigdata->tg_trigger, view, cxt);
	state->to_view = convert_tuples_by_name(datadesc, viewdesc);
	state->view_attnos = palloc0(sizeof(AttrNumber) * datadesc->natts);
	for (int i = 0; i < datadesc->natts; i++)
	{
		Form_pg_attribute attr = TupleDescAttr(datadesc, i);

		if (attr->attisdropped)
			continue;
		if (strcmp(NameStr(attr->attname), "rb_seq") == 0)
			state->seq_attno = i + 1;
		else if (strcmp(NameStr(attr->attname), "rb_dead") == 0)
			state->dead_attno = i + 1;
		else if (strcmp(NameStr(attr->attname), "rb_branch") == 0)
			state->branch_attno = i + 1;
		for (int j = 0; j < viewdesc->natts; j++)
			if (!TupleDescAttr(viewdesc, j)->attisdropped &&
				strcmp(NameStr(TupleDescAttr(viewdesc, j)->attname), NameStr(attr->attname)) == 0)
				state->view_attnos[i] = j + 1;
	}
	relation_close(view, NoLock);
	state->setting = psprintf("rowbranch.write_%u", RelationGetRelid(data));
	state->upsert_setting = psprintf("rowbranch.upsert_%u", RelationGetRelid(data));
	state->checked_setting = psprintf("rowbranch.checked_%u", RelationGetRelid(data));
	state->assigned_setting = psprintf("rowbranch.assigned_%u", RelationGetRelid(data));
	state->skip_setting = psprintf("rowbranch.skip_%u", RelationGetRelid(data));
	state->unique_attnos = rowbranch_unique_attnos(data);
	load_key(state, data);
	MemoryContextSwitchTo(oldcxt);
	fcinfo->flinfo->fn_extra = state;
	return state;
}

static void
load_key(StorageRows *state, Relation data)
{
	Relation	index;

	state->index = RelationGetPrimaryKeyIndex(data, false);
	index = index_open(state->index, AccessShareLock);
	state->nkeys = IndexRelationGetNumberOfKeyAttributes(index);
	state->key_attnos = palloc(sizeof(AttrNumber) * state->nkeys);
	state->key_procs = palloc(sizeof(RegProcedure) * state->nkeys);
	state->key_collations = palloc(sizeof(Oid) * state->nkeys);
	for (int i = 0; i < state->nkeys; i++)
	{
		Oid			operator = get_opfamily_member(index->rd_opfamily[i], index->rd_opcintype[i], index->rd_opcintype[i],
												   BTEqualStrategyNumber);

		state->key_attnos[i] = index->rd_index->indkey.values[i];
		state->key_procs[i] = get_opcode(operator);
		state->key_collations[i] = index->rd_indcollation[i];
	}
	index_close(index, AccessShareLock);
	load_generated(state, data);
}

static void
load_generated(StorageRows *state, Relation data)
{
	TupleDesc	datadesc = RelationGetDescr(data);

	state->generated_attnos = palloc(sizeof(int) * state->nkeys);
	state->generated_exprs = palloc(sizeof(ExprState *) * state->nkeys);
	for (int i = 0; i < state->nkeys; i++)
	{
		if (TupleDescAttr(datadesc, state->key_attnos[i] - 1)->attgenerated == '\0')
			continue;
		state->generated_attnos[state->ngenerated] = state->key_attnos[i];
		state->generated_exprs[state->ngenerated++] =
			ExecInitExpr(expression_planner((Expr *) build_generation_expression(data, state->key_attnos[i])), NULL);
	}
	if (state->ngenerated == 0)
		return;
	state->generated_slot = MakeSingleTupleTableSlot(CreateTupleDescCopy(datadesc), &TTSOpsHeapTuple);
	state->econtext = CreateStandaloneExprContext();
}

static HeapTuple
with_generated_key(StorageRows *state, Relation data, HeapTuple tuple)
{
	Datum	   *values;
	bool	   *nulls;

	if (state->ngenerated == 0)
		return tuple;
	values = palloc(sizeof(Datum) * state->ngenerated);
	nulls = palloc(sizeof(bool) * state->ngenerated);
	ExecStoreHeapTuple(tuple, state->generated_slot, false);
	state->generated_slot->tts_tableOid = RelationGetRelid(data);
	ResetExprContext(state->econtext);
	state->econtext->ecxt_scantuple = state->generated_slot;
	for (int i = 0; i < state->ngenerated; i++)
		values[i] = ExecEvalExprSwitchContext(state->generated_exprs[i], state->econtext, &nulls[i]);
	ExecClearTuple(state->generated_slot);
	return heap_modify_tuple_by_cols(tuple, RelationGetDescr(data), state->ngenerated, state->generated_attnos, values, nulls);
}

static bool
is_key_moved(StorageRows *state, Relation data, HeapTuple oldtuple, HeapTuple newtuple)
{
	TupleDesc	datadesc = RelationGetDescr(data);

	for (int i = 0; i < state->ngenerated; i++)
	{
		Form_pg_attribute attr = TupleDescAttr(datadesc, state->generated_attnos[i] - 1);
		bool		isnull;
		Datum		old = heap_getattr(oldtuple, attr->attnum, datadesc, &isnull);
		Datum		new = heap_getattr(newtuple, attr->attnum, datadesc, &isnull);

		if (isnull || !datum_image_eq(old, new, attr->attbyval, attr->attlen))
			return true;
	}
	return false;
}

static bool
has_null_key(StorageRows *state, Relation data, HeapTuple tuple)
{
	for (int i = 0; i < state->nkeys; i++)
		if (heap_attisnull(tuple, state->key_attnos[i], RelationGetDescr(data)))
			return true;
	return false;
}

static bool
is_same_key(StorageRows *state, Relation data, HeapTuple left, HeapTuple right)
{
	TupleDesc	datadesc = RelationGetDescr(data);
	bool		isnull;

	if (is_same_image(state, data, left, right))
		return true;
	for (int i = 1; i < state->nkeys; i++)
		if (!DatumGetBool(OidFunctionCall2Coll(state->key_procs[i], state->key_collations[i],
											   heap_getattr(left, state->key_attnos[i], datadesc, &isnull),
											   heap_getattr(right, state->key_attnos[i], datadesc, &isnull))))
			return false;
	return true;
}

static void
delete_dead_row(StorageRows *state, Relation data, HeapTuple oldtuple, HeapTuple newtuple)
{
	HeapTuple	found;

	do
	{
		found = settled_row(state, data, newtuple);
	} while (found != NULL && !ItemPointerEquals(&found->t_self, &oldtuple->t_self) && is_dead(state, data, found) &&
			 !delete_row(data, found));
}

static HeapTuple
settled_row(StorageRows *state, Relation data, HeapTuple newtuple)
{
	for (;;)
	{
		SnapshotData dirty;
		HeapTuple	found;
		TransactionId writer;

		InitDirtySnapshot(dirty);
		found = key_row(state, data, newtuple, layer_of(state, data, newtuple), &dirty);
		writer = TransactionIdIsValid(dirty.xmin) ? dirty.xmin : dirty.xmax;
		if (found == NULL || !TransactionIdIsValid(writer))
			return found;
		XactLockTableWait(writer, data, &found->t_self, XLTW_InsertIndex);
	}
}

static bool
delete_row(Relation data, HeapTuple tuple)
{
	TM_FailureData failure;

	return table_tuple_delete(data, &tuple->t_self, GetCurrentCommandId(true), GetActiveSnapshot(), InvalidSnapshot, true,
							  &failure, false) == TM_Ok;
}

static bool
is_statement_row(StorageRows *state, Relation data, HeapTuple newtuple)
{
	return is_listed(state->setting, seq_of(state, data, newtuple));
}

static bool
has_layer_row(StorageRows *state, Relation data, HeapTuple newtuple)
{
	return settled_row(state, data, newtuple) != NULL;
}

static HeapTuple
inherited_row(StorageRows *state, Relation data, HeapTuple newtuple)
{
	TupleDesc	datadesc = RelationGetDescr(data);
	bool		isnull;
	int			layer = DatumGetInt32(heap_getattr(newtuple, state->branch_attno, datadesc, &isnull));

	if (state->levels == NULL || state->layer != layer)
		load_levels(state, layer, state->cxt);
	for (int level = 0; level < state->nlevels; level++)
	{
		HeapTuple	tuple = key_row(state, data, newtuple, state->levels[level], GetActiveSnapshot());

		if (tuple == NULL && state->ngenerated == 0)
			continue;
		if (tuple != NULL && DatumGetInt64(heap_getattr(tuple, state->seq_attno, datadesc, &isnull)) <= state->bounds[level])
			return tuple;
		tuple = history_row(state, data, newtuple, state->levels[level], state->bounds[level]);
		if (tuple != NULL)
			return tuple;
	}
	return NULL;
}

static HeapTuple
history_row(StorageRows *state, Relation data, HeapTuple newtuple, int branch, int64 bound)
{
	TupleDesc	datadesc = RelationGetDescr(data);
	Relation	base = table_open(base_of(RelationGetRelid(data)), AccessShareLock);
	TupleDesc	basedesc = RelationGetDescr(base);
	Relation	index = index_open(RelationGetPrimaryKeyIndex(base, false), AccessShareLock);
	TupleTableSlot *slot = table_slot_create(base, NULL);
	ScanKeyData *keys = palloc(sizeof(ScanKeyData) * state->nkeys);
	AttrNumber	seq_attno = attnameAttNum(base, "rb_seq", false);
	AttrNumber	until_attno = attnameAttNum(base, "rb_until", false);
	IndexScanDesc scan;
	HeapTuple	found = NULL;
	bool		isnull;

	if (state->from_base == NULL)
	{
		MemoryContext oldcxt = MemoryContextSwitchTo(state->cxt);

		state->from_base = convert_tuples_by_name(CreateTupleDescCopy(basedesc), CreateTupleDescCopy(datadesc));
		MemoryContextSwitchTo(oldcxt);
	}
	ScanKeyInit(&keys[0], 1, BTEqualStrategyNumber, state->key_procs[0], Int32GetDatum(branch));
	for (int i = 1; i < state->nkeys; i++)
		ScanKeyInit(&keys[i], i + 1, BTEqualStrategyNumber, state->key_procs[i],
					heap_getattr(newtuple, state->key_attnos[i], datadesc, &isnull));
	for (int i = 0; i < state->nkeys; i++)
		keys[i].sk_collation = state->key_collations[i];
	scan = index_beginscan(base, index, GetActiveSnapshot(), NULL, state->nkeys, 0);
	index_rescan(scan, keys, state->nkeys, NULL, 0);
	while (found == NULL && index_getnext_slot(scan, ForwardScanDirection, slot))
	{
		if (DatumGetInt64(slot_getattr(slot, seq_attno, &isnull)) <= bound &&
			DatumGetInt64(slot_getattr(slot, until_attno, &isnull)) > bound)
			found = execute_attr_map_tuple(ExecCopySlotHeapTuple(slot), state->from_base);
	}
	index_endscan(scan);
	ExecDropSingleTupleTableSlot(slot);
	index_close(index, AccessShareLock);
	table_close(base, AccessShareLock);
	return found;
}

static HeapTuple
key_row(StorageRows *state, Relation data, HeapTuple newtuple, int branch, Snapshot snapshot)
{
	TupleDesc	datadesc = RelationGetDescr(data);
	Relation	index;
	TupleTableSlot *slot;
	ScanKeyData *keys = palloc(sizeof(ScanKeyData) * state->nkeys);
	IndexScanDesc scan;
	HeapTuple	found = NULL;
	bool		isnull;

	ScanKeyInit(&keys[0], 1, BTEqualStrategyNumber, state->key_procs[0], Int32GetDatum(branch));
	for (int i = 1; i < state->nkeys; i++)
	{
		ScanKeyInit(&keys[i], i + 1, BTEqualStrategyNumber, state->key_procs[i],
					heap_getattr(newtuple, state->key_attnos[i], datadesc, &isnull));
		if (isnull)
			return NULL;
	}
	for (int i = 0; i < state->nkeys; i++)
		keys[i].sk_collation = state->key_collations[i];
	index = index_open(state->index, AccessShareLock);
	slot = table_slot_create(data, NULL);
	scan = index_beginscan(data, index, snapshot, NULL, state->nkeys, 0);
	index_rescan(scan, keys, state->nkeys, NULL, 0);
	if (index_getnext_slot(scan, ForwardScanDirection, slot))
		found = ExecCopySlotHeapTuple(slot);
	index_endscan(scan);
	ExecDropSingleTupleTableSlot(slot);
	index_close(index, AccessShareLock);
	return found;
}

static void
load_levels(StorageRows *state, int layer, MemoryContext cxt)
{
	Oid			save_userid;
	int			save_sec;
	Oid			argtypes[1] = {INT4OID};
	Datum		values[1] = {Int32GetDatum(layer)};

	GetUserIdAndSecContext(&save_userid, &save_sec);
	SetUserIdAndSecContext(schema_owner(), save_sec | SECURITY_LOCAL_USERID_CHANGE);
	PG_TRY();
	{
		if (SPI_connect() != SPI_OK_CONNECT)
			elog(ERROR, "SPI_connect failed");
		if (SPI_execute_with_args("SELECT c.branch_id, c.bound FROM rowbranch.chain_of($1, 9223372036854775807) c "
								  "WHERE c.depth > 0 ORDER BY c.depth",
								  1, argtypes, values, NULL, true, 0) != SPI_OK_SELECT)
			elog(ERROR, "could not read the chain of layer %d", layer);
		state->layer = layer;
		state->nlevels = (int) SPI_processed;
		state->levels = MemoryContextAlloc(cxt, sizeof(int) * Max(state->nlevels, 1));
		state->bounds = MemoryContextAlloc(cxt, sizeof(int64) * Max(state->nlevels, 1));
		for (int i = 0; i < state->nlevels; i++)
		{
			bool		isnull;

			state->levels[i] = DatumGetInt32(SPI_getbinval(SPI_tuptable->vals[i], SPI_tuptable->tupdesc, 1, &isnull));
			state->bounds[i] = DatumGetInt64(SPI_getbinval(SPI_tuptable->vals[i], SPI_tuptable->tupdesc, 2, &isnull));
		}
		SPI_finish();
	}
	PG_FINALLY();
	{
		SetUserIdAndSecContext(save_userid, save_sec);
	}
	PG_END_TRY();
}

static HeapTuple
with_view_values(StorageRows *state, Relation data, HeapTuple newtuple, HeapTuple viewtuple, TupleDesc viewdesc)
{
	TupleDesc	datadesc = RelationGetDescr(data);
	Datum	   *values = palloc(sizeof(Datum) * datadesc->natts);
	bool	   *nulls = palloc(sizeof(bool) * datadesc->natts);
	Datum	   *view_values = palloc(sizeof(Datum) * viewdesc->natts);
	bool	   *view_nulls = palloc(sizeof(bool) * viewdesc->natts);

	heap_deform_tuple(newtuple, datadesc, values, nulls);
	heap_deform_tuple(viewtuple, viewdesc, view_values, view_nulls);
	for (int i = 0; i < datadesc->natts; i++)
	{
		if (state->view_attnos[i] == 0 || TupleDescAttr(datadesc, i)->attgenerated != '\0')
			continue;
		values[i] = view_values[state->view_attnos[i] - 1];
		nulls[i] = view_nulls[state->view_attnos[i] - 1];
	}
	return heap_form_tuple(datadesc, values, nulls);
}

static bool
is_unique_changed(StorageRows *state, Relation data, HeapTuple newtuple, HeapTuple returned)
{
	TupleDesc	datadesc = RelationGetDescr(data);
	int			attno = -1;

	while ((attno = bms_next_member(state->unique_attnos, attno)) >= 0)
	{
		Form_pg_attribute attr = TupleDescAttr(datadesc, attno - 1);
		bool		given_null;
		bool		returned_null;
		Datum		given = heap_getattr(newtuple, attno, datadesc, &given_null);
		Datum		assigned = heap_getattr(returned, attno, datadesc, &returned_null);

		if (given_null != returned_null ||
			(!given_null && !datum_image_eq(given, assigned, attr->attbyval, attr->attlen)))
			return true;
	}
	return false;
}

static void
check_statement(StorageRows *state, Relation data, HeapTuple newtuple)
{
	int64		seq = seq_of(state, data, newtuple);

	add_listed(state->checked_setting, seq);
	add_listed(state->assigned_setting, seq);
}

static Oid
view_of(Oid data)
{
	Oid			save_userid;
	int			save_sec;
	Oid			view = InvalidOid;
	Oid			argtypes[1] = {OIDOID};
	Datum		values[1] = {ObjectIdGetDatum(data)};

	GetUserIdAndSecContext(&save_userid, &save_sec);
	SetUserIdAndSecContext(schema_owner(), save_sec | SECURITY_LOCAL_USERID_CHANGE);
	PG_TRY();
	{
		bool		isnull;

		if (SPI_connect() != SPI_OK_CONNECT)
			elog(ERROR, "SPI_connect failed");
		if (SPI_execute_with_args("SELECT e.user_rel::oid FROM rowbranch.enabled e WHERE e.data_rel = $1",
								  1, argtypes, values, NULL, true, 1) == SPI_OK_SELECT && SPI_processed == 1)
			view = DatumGetObjectId(SPI_getbinval(SPI_tuptable->vals[0], SPI_tuptable->tupdesc, 1, &isnull));
		SPI_finish();
	}
	PG_FINALLY();
	{
		SetUserIdAndSecContext(save_userid, save_sec);
	}
	PG_END_TRY();
	if (!OidIsValid(view))
		elog(ERROR, "relation %u is not the storage table of an enabled table", data);
	return view;
}

static Oid
schema_owner(void)
{
	HeapTuple	tuple = SearchSysCache1(NAMESPACEOID, ObjectIdGetDatum(get_namespace_oid("rowbranch", false)));
	Oid			owner;

	if (!HeapTupleIsValid(tuple))
		elog(ERROR, "schema rowbranch does not exist");
	owner = ((Form_pg_namespace) GETSTRUCT(tuple))->nspowner;
	ReleaseSysCache(tuple);
	return owner;
}
