#include "postgres.h"

#include "access/htup_details.h"
#include "access/relation.h"
#include "access/transam.h"
#include "access/xact.h"
#include "catalog/dependency.h"
#include "catalog/pg_class_d.h"
#include "catalog/pg_type_d.h"
#include "commands/sequence.h"
#include "commands/trigger.h"
#include "executor/spi.h"
#include "executor/tuptable.h"
#include "fmgr.h"
#include "funcapi.h"
#include "miscadmin.h"
#include "utils/acl.h"
#include "utils/builtins.h"
#include "utils/datum.h"
#include "utils/lsyscache.h"
#include "utils/memutils.h"
#include "utils/rel.h"
#include "utils/snapmgr.h"
#include "utils/tuplestore.h"
#include "utils/typcache.h"

#include "alter.h"
#include "current_branch.h"
#include "keyed.h"
#include "errors.h"
#include "estimates.h"
#include "fast_insert.h"
#include "generated.h"
#include "live_checks.h"
#include "locks.h"
#include "proposed.h"
#include "triggers.h"
#include "upsert.h"
#include "utility.h"
#include "writer.h"
#include "writes.h"

PG_MODULE_MAGIC;

typedef struct PendingWrites
{
	Oid			relid;
	CommandId	cid;
	MemoryContext statement;
	bool		is_storing;
	bool		is_stored;
	int			refs;
	SubTransactionId subxid;
	MemoryContext cxt;
	TupleDesc	desc;
	Tuplestorestate *store;
	TupleTableSlot *oldslot;
	Datum	   *values;
	bool	   *nulls;
	bool		is_key_update;
	bool		introduces_keys;
	int64		written;
	int64		vacated;
	UserTriggers *user_triggers;
	TransitionTables *tables;
	WriterScope *scope;
	Snapshot	read_snapshot;
	bool		is_changed_after_read;
	struct PendingWrites *next;
} PendingWrites;

static PendingWrites *pending_stack = NULL;

typedef struct IdentityUse
{
	Oid			view;
	Oid			seq;
	Oid			userid;
} IdentityUse;

PG_FUNCTION_INFO_V1(rowbranch_begin);
PG_FUNCTION_INFO_V1(rowbranch_before);
PG_FUNCTION_INFO_V1(rowbranch_collect);
PG_FUNCTION_INFO_V1(rowbranch_finish);
PG_FUNCTION_INFO_V1(rowbranch_pending);
PG_FUNCTION_INFO_V1(rowbranch_pending_changes);
PG_FUNCTION_INFO_V1(rowbranch_pending_summary);
PG_FUNCTION_INFO_V1(rowbranch_next_identity);
PG_FUNCTION_INFO_V1(rowbranch_read_version);
PG_FUNCTION_INFO_V1(rowbranch_copy_of_read);
PG_FUNCTION_INFO_V1(rowbranch_check_read_versions);

static void rowbranch_xact_callback(XactEvent event, void *arg);
static void rowbranch_subxact_callback(SubXactEvent event, SubTransactionId mySubid,
									   SubTransactionId parentSubid, void *arg);
static PendingWrites **oldest_unstored(MemoryContext statement);
static void store_pending(PendingWrites *pending);
static Trigger *apply_trigger(TriggerDesc *triggers);
static bool is_same_statement(PendingWrites *pending);
static PendingWrites *find_pending(Oid relid);
static PendingWrites *new_pending(Oid relid, TupleDesc viewdesc);
static void keep_read_snapshot(PendingWrites *pending);
static bool is_buffered_old_row(PendingWrites *pending, TupleDesc viewdesc, TupleDesc rowdesc, Datum *row_values, bool *row_nulls);
static TupleTableSlot *old_slot(PendingWrites *pending, Relation view);
static Datum pending_rows(FunctionCallInfo fcinfo, bool should_move_as_inserts);
static void put_as_insert(Tuplestorestate *copy, PendingWrites *pending, TupleTableSlot *slot);
static void drop_pending(Oid relid);
static void end_pending(PendingWrites **link);
static bool is_key_changed(Trigger *trigger, TupleDesc viewdesc, TupleTableSlot *oldslot, TupleTableSlot *newslot);
static void check_identity_use(Oid view, Oid seq);
static bool is_view_reading(Oid view, Oid table);
static bool is_query_reading(Query *query, Oid table);

void
_PG_init(void)
{
	if (!process_shared_preload_libraries_in_progress)
		ereport(ERROR,
				(errcode(ERRCODE_OBJECT_NOT_IN_PREREQUISITE_STATE),
				 errmsg("pg_rowbranch must be loaded via \"shared_preload_libraries\""),
				 errhint("Add pg_rowbranch to \"shared_preload_libraries\" in postgresql.conf and restart the server.")));
	RegisterXactCallback(rowbranch_xact_callback, NULL);
	RegisterSubXactCallback(rowbranch_subxact_callback, NULL);
	rowbranch_fast_insert_init();
	rowbranch_generated_init();
	rowbranch_upsert_init();
	rowbranch_utility_init();
	rowbranch_writer_init();
	rowbranch_writes_init();
	rowbranch_storage_rows_init();
	rowbranch_locks_init();
	rowbranch_errors_init();
	rowbranch_current_branch_init();
	rowbranch_keyed_init();
	rowbranch_estimates_init();
	rowbranch_live_checks_init();
}

Datum
rowbranch_begin(PG_FUNCTION_ARGS)
{
	TriggerData *trigdata = (TriggerData *) fcinfo->context;
	Oid			relid;
	PendingWrites *top;
	PendingWrites *pending;
	bool		is_first;

	if (!CALLED_AS_TRIGGER(fcinfo) || !TRIGGER_FIRED_FOR_STATEMENT(trigdata->tg_event))
		elog(ERROR, "rowbranch_begin must be a statement-level trigger");
	relid = RelationGetRelid(trigdata->tg_relation);
	is_first = rowbranch_share_before(rowbranch_statement_context(), relid, false, trigdata->tg_event & TRIGGER_EVENT_OPMASK);
	top = find_pending(relid);
	if (top != NULL && is_same_statement(top))
	{
		top->refs++;
		if (is_first)
			rowbranch_fire_statement(top->user_triggers, trigdata->tg_relation, true, trigdata->tg_event & TRIGGER_EVENT_OPMASK);
		return PointerGetDatum(NULL);
	}

	pending = new_pending(relid, RelationGetDescr(trigdata->tg_relation));
	pending->cid = GetCurrentCommandId(false);
	pending->statement = rowbranch_statement_context();
	keep_read_snapshot(pending);
	if (relid != rowbranch_truncating)
		pending->user_triggers = rowbranch_user_triggers(trigdata->tg_trigger, trigdata->tg_relation, pending->cxt);
	if (is_first)
		rowbranch_fire_statement(pending->user_triggers, trigdata->tg_relation, true, trigdata->tg_event & TRIGGER_EVENT_OPMASK);
	pending->scope = rowbranch_writer_enter(rowbranch_data_of(relid));
	pending_stack = pending;
	return PointerGetDatum(NULL);
}

Datum
rowbranch_before(PG_FUNCTION_ARGS)
{
	TriggerData *trigdata = (TriggerData *) fcinfo->context;
	PendingWrites *pending;
	HeapTuple	moved_to;
	HeapTuple	row;

	if (!CALLED_AS_TRIGGER(fcinfo) || !TRIGGER_FIRED_FOR_ROW(trigdata->tg_event) ||
		!TRIGGER_FIRED_INSTEAD(trigdata->tg_event))
		elog(ERROR, "rowbranch_before must be a row-level INSTEAD OF trigger");
	pending = find_pending(RelationGetRelid(trigdata->tg_relation));
	if (pending == NULL)
		elog(ERROR, "rowbranch_before fired without rowbranch_begin");
	moved_to = TRIGGER_FIRED_BY_INSERT(trigdata->tg_event) ? rowbranch_key_update_new(pending->relid) : NULL;
	if (moved_to != NULL)
		return PointerGetDatum(moved_to);
	if (TRIGGER_FIRED_BY_INSERT(trigdata->tg_event) && rowbranch_take_fired(trigdata->tg_relation, trigdata->tg_trigtuple))
		return PointerGetDatum(trigdata->tg_trigtuple);
	row = rowbranch_fire_before(pending->user_triggers, trigdata);
	rowbranch_apply_met(trigdata->tg_relation, row != NULL);
	return PointerGetDatum(row);
}

Datum
rowbranch_collect(PG_FUNCTION_ARGS)
{
	TriggerData *trigdata = (TriggerData *) fcinfo->context;
	PendingWrites *pending;
	TupleTableSlot *oldslot = NULL;
	TupleTableSlot *newslot = NULL;
	HeapTuple	returned;
	HeapTuple	moved_from;
	int			natts;
	int			op;
	Datum	   *values;
	bool	   *nulls;

	if (!CALLED_AS_TRIGGER(fcinfo) || !TRIGGER_FIRED_FOR_ROW(trigdata->tg_event) ||
		!TRIGGER_FIRED_INSTEAD(trigdata->tg_event))
		elog(ERROR, "rowbranch_collect must be a row-level INSTEAD OF trigger");
	pending = find_pending(RelationGetRelid(trigdata->tg_relation));
	if (pending == NULL)
		elog(ERROR, "rowbranch_collect fired without rowbranch_begin");

	if (TRIGGER_FIRED_BY_INSERT(trigdata->tg_event))
	{
		op = 1;
		newslot = trigdata->tg_trigslot;
		returned = trigdata->tg_trigtuple;
		moved_from = rowbranch_take_key_update_old(pending->relid);
		if (moved_from != NULL)
		{
			op = 2;
			pending->is_key_update = true;
			oldslot = old_slot(pending, trigdata->tg_relation);
			ExecStoreHeapTuple(moved_from, oldslot, false);
		}
	}
	else if (TRIGGER_FIRED_BY_UPDATE(trigdata->tg_event))
	{
		op = 2;
		oldslot = trigdata->tg_trigslot;
		newslot = trigdata->tg_newslot;
		returned = trigdata->tg_newtuple;
	}
	else
	{
		op = 3;
		oldslot = trigdata->tg_trigslot;
		returned = trigdata->tg_trigtuple;
	}

	natts = RelationGetDescr(trigdata->tg_relation)->natts;
	values = pending->values;
	nulls = pending->nulls;
	values[0] = Int32GetDatum(op);
	nulls[0] = false;
	if (oldslot != NULL)
		slot_getallattrs(oldslot);
	if (newslot != NULL)
		slot_getallattrs(newslot);
	for (int i = 0; i < natts; i++)
	{
		values[1 + i] = oldslot ? oldslot->tts_values[i] : (Datum) 0;
		nulls[1 + i] = oldslot ? oldslot->tts_isnull[i] : true;
		values[1 + natts + i] = newslot ? newslot->tts_values[i] : (Datum) 0;
		nulls[1 + natts + i] = newslot ? newslot->tts_isnull[i] : true;
	}
	tuplestore_putvalues(pending->store, pending->desc, values, nulls);

	if (op == 1 || pending->is_key_update)
	{
		pending->introduces_keys = true;
		pending->written++;
	}
	else if (op == 3)
		pending->vacated++;
	else
	{
		pending->written++;
		if (is_key_changed(trigdata->tg_trigger, RelationGetDescr(trigdata->tg_relation), oldslot, newslot))
		{
			pending->introduces_keys = true;
			pending->vacated++;
		}
	}
	return PointerGetDatum(returned);
}

Datum
rowbranch_next_identity(PG_FUNCTION_ARGS)
{
	Oid			view = PG_GETARG_OID(0);
	Oid			seq = PG_GETARG_OID(1);
	IdentityUse *checked = (IdentityUse *) fcinfo->flinfo->fn_extra;

	if (checked == NULL || checked->view != view || checked->seq != seq || checked->userid != GetUserId())
	{
		check_identity_use(view, seq);
		if (checked == NULL)
			checked = MemoryContextAlloc(fcinfo->flinfo->fn_mcxt, sizeof(IdentityUse));
		checked->view = view;
		checked->seq = seq;
		checked->userid = GetUserId();
		fcinfo->flinfo->fn_extra = checked;
	}
	PG_RETURN_INT64(nextval_internal(seq, false));
}

Datum
rowbranch_pending_summary(PG_FUNCTION_ARGS)
{
	PendingWrites *pending = find_pending(PG_GETARG_OID(0));
	TupleDesc	desc;
	Datum		values[5];
	bool		nulls[5] = {false, false, false, false, false};

	if (pending == NULL)
		elog(ERROR, "no pending writes for relation %u", PG_GETARG_OID(0));
	if (get_call_result_type(fcinfo, NULL, &desc) != TYPEFUNC_COMPOSITE)
		elog(ERROR, "rowbranch.pending_summary must return a record");
	values[0] = BoolGetDatum(pending->introduces_keys);
	values[1] = Int64GetDatum(pending->written);
	values[2] = Int64GetDatum(pending->vacated);
	values[3] = Int64GetDatum(pending->is_stored ? 0 : tuplestore_tuple_count(pending->store));
	values[4] = BoolGetDatum(!pending->is_storing);
	PG_RETURN_DATUM(HeapTupleGetDatum(heap_form_tuple(BlessTupleDesc(desc), values, nulls)));
}

Datum
rowbranch_read_version(PG_FUNCTION_ARGS)
{
	Oid			relid = PG_GETARG_OID(0);
	TransactionId version = PG_GETARG_TRANSACTIONID(1);
	PendingWrites *pending = find_pending(relid);

	if (pending == NULL)
		elog(ERROR, "no pending writes for relation %u", relid);
	PG_RETURN_BOOL(pending->read_snapshot == NULL || !TransactionIdIsNormal(version) || TransactionIdIsCurrentTransactionId(version) ||
				   !XidInMVCCSnapshot(version, pending->read_snapshot));
}

Datum
rowbranch_copy_of_read(PG_FUNCTION_ARGS)
{
	Oid			relid = PG_GETARG_OID(0);
	HeapTupleHeader row = PG_GETARG_HEAPTUPLEHEADER(1);
	PendingWrites *pending = find_pending(relid);
	TupleDesc	rowdesc;
	HeapTupleData tuple;
	Datum	   *row_values;
	bool	   *row_nulls;
	Relation	view;
	bool		found;

	if (pending == NULL)
		elog(ERROR, "no pending writes for relation %u", relid);
	rowdesc = lookup_rowtype_tupdesc(HeapTupleHeaderGetTypeId(row), HeapTupleHeaderGetTypMod(row));
	row_values = palloc_array(Datum, rowdesc->natts);
	row_nulls = palloc_array(bool, rowdesc->natts);
	tuple.t_len = HeapTupleHeaderGetDatumLength(row);
	ItemPointerSetInvalid(&tuple.t_self);
	tuple.t_tableOid = InvalidOid;
	tuple.t_data = row;
	heap_deform_tuple(&tuple, rowdesc, row_values, row_nulls);
	view = relation_open(relid, NoLock);
	found = is_buffered_old_row(pending, RelationGetDescr(view), rowdesc, row_values, row_nulls);
	relation_close(view, NoLock);
	ReleaseTupleDesc(rowdesc);
	if (!found)
		pending->is_changed_after_read = true;
	PG_RETURN_BOOL(true);
}

Datum
rowbranch_check_read_versions(PG_FUNCTION_ARGS)
{
	Oid			relid = PG_GETARG_OID(0);
	PendingWrites *pending = find_pending(relid);

	if (pending != NULL && pending->is_changed_after_read)
		ereport(ERROR,
				(errcode(ERRCODE_T_R_SERIALIZATION_FAILURE),
				 errmsg("could not serialize access due to concurrent update"),
				 errdetail("Another transaction changed a row of \"%s\" after this statement read it.", get_rel_name(relid)),
				 errhint("This kind of statement on a branched table does not read the row again after waiting for it; run it again.")));
	PG_RETURN_VOID();
}

static bool
is_buffered_old_row(PendingWrites *pending, TupleDesc viewdesc, TupleDesc rowdesc, Datum *row_values, bool *row_nulls)
{
	int			natts = viewdesc->natts;
	AttrNumber *row_attnos = palloc_array(AttrNumber, natts);
	TupleTableSlot *slot = MakeSingleTupleTableSlot(pending->desc, &TTSOpsMinimalTuple);
	bool		found = false;

	for (int i = 0; i < natts; i++)
	{
		Form_pg_attribute attr = TupleDescAttr(viewdesc, i);

		row_attnos[i] = InvalidAttrNumber;
		for (int j = 0; !attr->attisdropped && j < rowdesc->natts; j++)
			if (!TupleDescAttr(rowdesc, j)->attisdropped && TupleDescAttr(rowdesc, j)->attgenerated == '\0' &&
				strcmp(NameStr(TupleDescAttr(rowdesc, j)->attname), NameStr(attr->attname)) == 0)
				row_attnos[i] = j + 1;
	}
	tuplestore_rescan(pending->store);
	while (!found && tuplestore_gettupleslot(pending->store, true, false, slot))
	{
		slot_getallattrs(slot);
		if (DatumGetInt32(slot->tts_values[0]) == 1)
			continue;
		found = true;
		for (int i = 0; found && i < natts; i++)
		{
			Form_pg_attribute attr;
			int			j = row_attnos[i] - 1;

			if (j < 0)
				continue;
			attr = TupleDescAttr(rowdesc, j);
			found = slot->tts_isnull[1 + i] == row_nulls[j] &&
				(row_nulls[j] || datum_image_eq(slot->tts_values[1 + i], row_values[j], attr->attbyval, attr->attlen));
		}
	}
	ExecDropSingleTupleTableSlot(slot);
	return found;
}

Datum
rowbranch_pending(PG_FUNCTION_ARGS)
{
	return pending_rows(fcinfo, true);
}

Datum
rowbranch_pending_changes(PG_FUNCTION_ARGS)
{
	return pending_rows(fcinfo, false);
}

static Datum
pending_rows(FunctionCallInfo fcinfo, bool should_move_as_inserts)
{
	ReturnSetInfo *rsinfo = (ReturnSetInfo *) fcinfo->resultinfo;
	PendingWrites *pending = find_pending(PG_GETARG_OID(0));
	Tuplestorestate *copy;
	TupleTableSlot *slot;
	MemoryContext oldcxt;

	if (rsinfo == NULL || !IsA(rsinfo, ReturnSetInfo) || !(rsinfo->allowedModes & SFRM_Materialize))
		elog(ERROR, "rowbranch.pending must be called in a FROM clause");
	if (pending == NULL)
		elog(ERROR, "no pending writes for relation %u", PG_GETARG_OID(0));

	oldcxt = MemoryContextSwitchTo(rsinfo->econtext->ecxt_per_query_memory);
	copy = tuplestore_begin_heap(false, false, work_mem);
	slot = MakeSingleTupleTableSlot(pending->desc, &TTSOpsMinimalTuple);
	tuplestore_rescan(pending->store);
	while (tuplestore_gettupleslot(pending->store, true, false, slot))
	{
		if (pending->is_key_update && should_move_as_inserts)
			put_as_insert(copy, pending, slot);
		else
			tuplestore_puttupleslot(copy, slot);
	}
	ExecDropSingleTupleTableSlot(slot);
	rsinfo->returnMode = SFRM_Materialize;
	rsinfo->setResult = copy;
	rsinfo->setDesc = CreateTupleDescCopy(pending->desc);
	MemoryContextSwitchTo(oldcxt);
	return (Datum) 0;
}

Datum
rowbranch_finish(PG_FUNCTION_ARGS)
{
	TriggerData *trigdata = (TriggerData *) fcinfo->context;
	Oid			relid;
	PendingWrites *pending;
	SharedFiring *shared;

	if (!CALLED_AS_TRIGGER(fcinfo) || !TRIGGER_FIRED_FOR_STATEMENT(trigdata->tg_event))
		elog(ERROR, "rowbranch_finish must be a statement-level trigger");
	relid = RelationGetRelid(trigdata->tg_relation);
	pending = find_pending(relid);
	if (pending == NULL)
		return PointerGetDatum(NULL);
	shared = rowbranch_shared_firing(pending->statement, relid);
	if (shared != NULL)
	{
		rowbranch_share_after(shared, pending->user_triggers, trigdata->tg_relation, pending->store, pending->desc,
							  rowbranch_has_after_rows(pending->user_triggers), trigdata->tg_event & TRIGGER_EVENT_OPMASK, false);
		drop_pending(relid);
		return PointerGetDatum(NULL);
	}
	if (pending->tables == NULL)
	{
		MemoryContext oldcxt = MemoryContextSwitchTo(pending->cxt);

		pending->tables = rowbranch_transition_tables(pending->user_triggers, RelationGetDescr(trigdata->tg_relation),
													  pending->store, pending->desc);
		MemoryContextSwitchTo(oldcxt);
	}
	rowbranch_fire_after_statement(pending->user_triggers, trigdata->tg_relation, pending->tables, pending->store, pending->desc,
								   rowbranch_has_after_rows(pending->user_triggers), trigdata->tg_event & TRIGGER_EVENT_OPMASK, false);
	drop_pending(relid);
	return PointerGetDatum(NULL);
}

void
rowbranch_store_pending(MemoryContext statement)
{
	PendingWrites **link;

	while ((link = oldest_unstored(statement)) != NULL)
	{
		PendingWrites *pending = *link;

		*link = pending->next;
		pending->next = pending_stack;
		pending_stack = pending;
		store_pending(pending);
	}
}

void
rowbranch_end_pending(MemoryContext statement, bool has_fired)
{
	PendingWrites **link = &pending_stack;

	while (*link != NULL)
	{
		if ((*link)->statement == statement && has_fired)
			end_pending(link);
		else
		{
			if ((*link)->statement == statement)
				(*link)->statement = NULL;
			link = &(*link)->next;
		}
	}
}

static PendingWrites **
oldest_unstored(MemoryContext statement)
{
	PendingWrites **oldest = NULL;

	for (PendingWrites **link = &pending_stack; *link != NULL; link = &(*link)->next)
		if ((*link)->statement == statement && !(*link)->is_stored)
			oldest = link;
	return oldest;
}

static void
store_pending(PendingWrites *pending)
{
	LOCAL_FCINFO(fcinfo, 0);
	Relation	view = relation_open(pending->relid, NoLock);
	TriggerData call = {0};
	FmgrInfo	function;

	call.type = T_TriggerData;
	call.tg_event = TRIGGER_EVENT_INSERT;
	call.tg_relation = view;
	call.tg_trigger = apply_trigger(CopyTriggerDesc(view->trigdesc));
	fmgr_info(call.tg_trigger->tgfoid, &function);
	InitFunctionCallInfoData(*fcinfo, &function, 0, InvalidOid, (Node *) &call, NULL);
	pending->is_storing = true;
	(void) FunctionCallInvoke(fcinfo);
	pending->is_storing = false;
	pending->is_stored = true;
	rowbranch_writer_leave(pending->scope);
	pending->scope = NULL;
	relation_close(view, NoLock);
}

static Trigger *
apply_trigger(TriggerDesc *triggers)
{
	for (int i = 0; triggers != NULL && i < triggers->numtriggers; i++)
		if (strcmp(triggers->triggers[i].tgname, "rowbranch_apply") == 0)
			return &triggers->triggers[i];
	elog(ERROR, "trigger rowbranch_apply does not exist");
	return NULL;
}

static bool
is_same_statement(PendingWrites *pending)
{
	return pending->cid == GetCurrentCommandId(false) && pending->statement == rowbranch_statement_context();
}

void
rowbranch_check_moved(Relation view, Relation data, int layer, List *olds, List *news)
{
	PendingWrites *pending = new_pending(RelationGetRelid(view), RelationGetDescr(view));
	Oid			argtypes[2] = {OIDOID, INT4OID};
	Datum		args[2] = {ObjectIdGetDatum(RelationGetRelid(view)), Int32GetDatum(layer)};
	char	   *function = psprintf("fkeys_%s", RelationGetRelationName(data) + strlen("data_"));
	Oid			save_userid;
	int			save_sec;
	ListCell   *old;
	ListCell   *new;

	forboth(old, olds, new, news)
		rowbranch_add_written(pending->store, pending->desc, RelationGetDescr(view), TRIGGER_EVENT_UPDATE, lfirst(old), lfirst(new));
	pending->scope = rowbranch_writer_enter(RelationGetRelid(data));
	pending_stack = pending;
	GetUserIdAndSecContext(&save_userid, &save_sec);
	SetUserIdAndSecContext(rowbranch_extension_owner(), save_sec | SECURITY_LOCAL_USERID_CHANGE);
	SPI_connect();
	if (SPI_execute_with_args(psprintf("SELECT rowbranch.%s($1, $2)", quote_identifier(function)), 2, argtypes, args, NULL,
							  false, 0) != SPI_OK_SELECT)
		elog(ERROR, "rowbranch.%s could not be called", function);
	SPI_finish();
	SetUserIdAndSecContext(save_userid, save_sec);
	drop_pending(RelationGetRelid(view));
}

static void
rowbranch_xact_callback(XactEvent event, void *arg)
{
	if (event == XACT_EVENT_COMMIT || event == XACT_EVENT_ABORT ||
		event == XACT_EVENT_PARALLEL_COMMIT || event == XACT_EVENT_PARALLEL_ABORT ||
		event == XACT_EVENT_PREPARE)
		pending_stack = NULL;
}

static void
rowbranch_subxact_callback(SubXactEvent event, SubTransactionId mySubid,
						   SubTransactionId parentSubid, void *arg)
{
	if (event != SUBXACT_EVENT_ABORT_SUB)
		return;
	while (pending_stack != NULL && pending_stack->subxid >= mySubid)
		pending_stack = pending_stack->next;
}

static PendingWrites *
new_pending(Oid relid, TupleDesc viewdesc)
{
	MemoryContext cxt = AllocSetContextCreate(CurTransactionContext, "rowbranch pending writes", ALLOCSET_DEFAULT_SIZES);
	MemoryContext oldcxt = MemoryContextSwitchTo(cxt);
	PendingWrites *pending = palloc(sizeof(PendingWrites));

	pending->relid = relid;
	pending->cid = InvalidCommandId;
	pending->statement = NULL;
	pending->is_storing = false;
	pending->is_stored = false;
	pending->refs = 1;
	pending->subxid = GetCurrentSubTransactionId();
	pending->cxt = cxt;
	pending->desc = rowbranch_written_desc(viewdesc);
	pending->store = tuplestore_begin_heap(false, false, work_mem);
	pending->oldslot = NULL;
	pending->is_key_update = false;
	pending->values = palloc(sizeof(Datum) * pending->desc->natts);
	pending->nulls = palloc(sizeof(bool) * pending->desc->natts);
	pending->introduces_keys = false;
	pending->written = 0;
	pending->vacated = 0;
	pending->user_triggers = NULL;
	pending->tables = NULL;
	pending->read_snapshot = NULL;
	pending->is_changed_after_read = false;
	pending->next = pending_stack;
	MemoryContextSwitchTo(oldcxt);
	return pending;
}

static void
keep_read_snapshot(PendingWrites *pending)
{
	Snapshot	source;
	Snapshot	copy;

	if (!ActiveSnapshotSet() || !IsMVCCSnapshot(GetActiveSnapshot()))
		return;
	source = GetActiveSnapshot();
	copy = MemoryContextAlloc(pending->cxt, sizeof(SnapshotData));
	memcpy(copy, source, sizeof(SnapshotData));
	copy->xip = MemoryContextAlloc(pending->cxt, sizeof(TransactionId) * Max(source->xcnt, 1));
	memcpy(copy->xip, source->xip, sizeof(TransactionId) * source->xcnt);
	copy->subxip = MemoryContextAlloc(pending->cxt, sizeof(TransactionId) * Max(source->subxcnt, 1));
	memcpy(copy->subxip, source->subxip, sizeof(TransactionId) * source->subxcnt);
	copy->copied = true;
	copy->active_count = 0;
	copy->regd_count = 0;
	pending->read_snapshot = copy;
}

static TupleTableSlot *
old_slot(PendingWrites *pending, Relation view)
{
	MemoryContext oldcxt;

	if (pending->oldslot != NULL)
		return pending->oldslot;
	oldcxt = MemoryContextSwitchTo(pending->cxt);
	pending->oldslot = MakeSingleTupleTableSlot(CreateTupleDescCopy(RelationGetDescr(view)), &TTSOpsHeapTuple);
	MemoryContextSwitchTo(oldcxt);
	return pending->oldslot;
}

static void
put_as_insert(Tuplestorestate *copy, PendingWrites *pending, TupleTableSlot *slot)
{
	int			natts = pending->desc->natts;

	slot_getallattrs(slot);
	memcpy(pending->values, slot->tts_values, sizeof(Datum) * natts);
	memcpy(pending->nulls, slot->tts_isnull, sizeof(bool) * natts);
	pending->values[0] = Int32GetDatum(1);
	for (int i = 1; i <= (natts - 1) / 2; i++)
		pending->nulls[i] = true;
	tuplestore_putvalues(copy, pending->desc, pending->values, pending->nulls);
}

static void
drop_pending(Oid relid)
{
	PendingWrites **link = &pending_stack;

	while (*link != NULL && (*link)->relid != relid)
		link = &(*link)->next;
	if (*link == NULL)
		return;
	if (--(*link)->refs > 0)
	{
		tuplestore_clear((*link)->store);
		(*link)->is_key_update = false;
		(*link)->introduces_keys = false;
		(*link)->written = 0;
		(*link)->vacated = 0;
		(*link)->is_changed_after_read = false;
	}
	else
		end_pending(link);
}

static void
end_pending(PendingWrites **link)
{
	PendingWrites *ended = *link;

	*link = ended->next;
	if (ended->tables != NULL)
		rowbranch_end_transition_tables(ended->tables);
	if (ended->scope != NULL)
		rowbranch_writer_leave(ended->scope);
	tuplestore_end(ended->store);
	MemoryContextDelete(ended->cxt);
}

static PendingWrites *
find_pending(Oid relid)
{
	for (PendingWrites *pending = pending_stack; pending != NULL; pending = pending->next)
		if (pending->relid == relid)
			return pending;
	return NULL;
}

static void
check_identity_use(Oid view, Oid seq)
{
	Oid			table;
	int32		column;

	if (pg_class_aclmask(view, GetUserId(), ACL_INSERT | ACL_UPDATE, ACLMASK_ANY) == 0)
		aclcheck_error(ACLCHECK_NO_PRIV, OBJECT_VIEW, get_rel_name(view));
	if (!sequenceIsOwned(seq, DEPENDENCY_INTERNAL, &table, &column) || !is_view_reading(view, table))
		ereport(ERROR,
				(errcode(ERRCODE_INSUFFICIENT_PRIVILEGE),
				 errmsg("\"%s\" is not the identity sequence of a table that view \"%s\" reads",
						get_rel_name(seq), get_rel_name(view))));
}

static bool
is_view_reading(Oid view, Oid table)
{
	Relation	rel = relation_open(view, AccessShareLock);
	bool		found = false;

	if (rel->rd_rel->relkind == RELKIND_VIEW && rel->rd_rules != NULL)
	{
		for (int i = 0; i < rel->rd_rules->numLocks && !found; i++)
		{
			ListCell   *action;

			foreach(action, rel->rd_rules->rules[i]->actions)
				found = found || is_query_reading(lfirst_node(Query, action), table);
		}
	}
	relation_close(rel, AccessShareLock);
	return found;
}

static bool
is_query_reading(Query *query, Oid table)
{
	ListCell   *entry;

	foreach(entry, query->rtable)
	{
		RangeTblEntry *rte = lfirst_node(RangeTblEntry, entry);

		if (rte->rtekind == RTE_RELATION && rte->relid == table)
			return true;
		if (rte->rtekind == RTE_SUBQUERY && rte->subquery != NULL && is_query_reading(rte->subquery, table))
			return true;
	}
	return false;
}

static bool
is_key_changed(Trigger *trigger, TupleDesc viewdesc, TupleTableSlot *oldslot, TupleTableSlot *newslot)
{
	for (int i = 0; i < trigger->tgnargs; i++)
	{
		int			attno = pg_strtoint32(trigger->tgargs[i]);
		Form_pg_attribute attr = TupleDescAttr(viewdesc, attno - 1);

		if (oldslot->tts_isnull[attno - 1] != newslot->tts_isnull[attno - 1])
			return true;
		if (!oldslot->tts_isnull[attno - 1] &&
			!datumIsEqual(oldslot->tts_values[attno - 1], newslot->tts_values[attno - 1], attr->attbyval, attr->attlen))
			return true;
	}
	return false;
}
