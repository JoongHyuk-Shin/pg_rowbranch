#include "postgres.h"

#include "access/genam.h"
#include "access/htup_details.h"
#include "access/stratnum.h"
#include "access/table.h"
#include "access/tableam.h"
#include "access/xact.h"
#include "catalog/dependency.h"
#include "catalog/index.h"
#include "catalog/indexing.h"
#include "catalog/namespace.h"
#include "catalog/objectaccess.h"
#include "catalog/pg_constraint.h"
#include "catalog/pg_trigger.h"
#include "catalog/pg_type_d.h"
#include "commands/trigger.h"
#include "executor/executor.h"
#include "miscadmin.h"
#include "nodes/makefuncs.h"
#include "parser/parser.h"
#include "storage/lmgr.h"
#include "tcop/utility.h"
#include "utils/acl.h"
#include "utils/array.h"
#include "utils/builtins.h"
#include "utils/fmgroids.h"
#include "utils/guc.h"
#include "utils/inval.h"
#include "utils/lsyscache.h"
#include "utils/memutils.h"
#include "utils/rel.h"
#include "utils/snapmgr.h"
#include "utils/syscache.h"

#include "alter.h"
#include "constraints.h"
#include "deferred.h"
#include "triggers.h"
#include "upsert.h"
#include "writer.h"

PG_FUNCTION_INFO_V1(rowbranch_defer_keys);
PG_FUNCTION_INFO_V1(rowbranch_defer_plain_keys);
PG_FUNCTION_INFO_V1(rowbranch_check_queued);
PG_FUNCTION_INFO_V1(rowbranch_check_fired);
PG_FUNCTION_INFO_V1(rowbranch_fire_queued);
PG_FUNCTION_INFO_V1(rowbranch_unique_contended);
PG_FUNCTION_INFO_V1(rowbranch_unique_wait);
PG_FUNCTION_INFO_V1(rowbranch_exclusion_suspect);
PG_FUNCTION_INFO_V1(rowbranch_exclusion_recheck);

#define DEFERRAL_IS_TRIGGER(mode) ((mode) == 'I' || (mode) == 'D' || (mode) == 'N')
#define DEFERRAL_IS_DEFERRED(mode) ((mode) == 'd' || (mode) == 'D')
#define DEFERRAL_IS_DEFERRABLE(mode) ((mode) != 'N')
#define QUEUED_TRIGGER_COLUMNS 7

typedef struct QueuedCheck
{
	Oid			child;
	Oid			key;
	bool		referenced;
	int			queued_level;
	int			fired_level;
} QueuedCheck;

static List *queued_checks = NIL;
static int	fired_prefix = 0;
static bool is_tracking = false;
static bool is_dropping_tables = false;
static RemadeView remade_view = {InvalidOid, InvalidOid};
static bool is_probing_mode = false;
static bool is_fired_at_once = false;

typedef struct HeldValues
{
	Relation	heap;
	Relation	index;
	int32		layer;
	int			width;
	int			count;
	Datum	   *texts;
	bool	   *nulls;
} HeldValues;

typedef struct Holders
{
	bool		has_own;
	bool		has_unseen;
	TransactionId busy;
	ItemPointerData busy_tid;
} Holders;

typedef struct ExcludedRow
{
	Relation	heap;
	Relation	index;
	IndexInfo  *info;
	EState	   *estate;
	TupleTableSlot *slot;
	bool		is_covered;
	Datum		values[INDEX_MAX_KEYS];
	bool		nulls[INDEX_MAX_KEYS];
} ExcludedRow;

static Oid	queue_relid(const char *name);
static void sync_deferrals(Oid view, Oid data, ArrayType *name_array, ArrayType *mode_array);
static void fire_queue_triggers(Relation queue, TupleTableSlot *slot);
static void add_queued_check(Oid child, Oid key, bool referenced);
static void mark_check_fired(Oid child, Oid key, bool referenced);
static Datum row_bytes(HeapTuple row, TupleDesc desc);
static HeapTuple row_of_bytes(Datum bytes, bool is_null);
static void track_queued_checks(void);
static void forget_queued_checks(XactEvent event, void *arg);
static void unwind_queued_checks(SubXactEvent event, SubTransactionId subid, SubTransactionId parent, void *arg);
static bool has_pending_key(Oid key);
static bool is_key_parent(Oid child, Oid key, Oid parent);
static void drop_deferral(Oid constraint, Oid view);
static bool is_user_trigger(Oid constraint);
static void flip_deferral(Oid constraint);
static bool move_deferral(Oid view, Oid data, const char *name);
static void make_deferral(Oid view, Oid data, const char *name, char mode);
static Node *when_of_key(Oid conoid, char **source);
static void silence_rechecks(Oid data);
static void open_held_values(HeldValues *held, Oid index, int32 layer, ArrayType *vals);
static void close_held_values(HeldValues *held);
static void find_holders(HeldValues *held, int row, Holders *found);
static int	holder_keys(HeldValues *held, int row, ScanKey keys);
static RegProcedure equality_proc(Relation index, int column);
static bool is_own_tuple(TupleTableSlot *slot);
static text *held_key_text(HeldValues *held, int row);
static void open_excluded_row(ExcludedRow *row, Oid index, ItemPointer tid);
static void close_excluded_row(ExcludedRow *row);
static bool has_rival(ExcludedRow *row);
static bool is_rival(ExcludedRow *row, TupleTableSlot *existing);

Datum
rowbranch_defer_keys(PG_FUNCTION_ARGS)
{
	Oid			view = PG_GETARG_OID(0);
	Oid			data = PG_GETARG_OID(1);

	if (rowbranch_data_of(view) != data)
		ereport(ERROR,
				(errcode(ERRCODE_INVALID_PARAMETER_VALUE),
				 errmsg("\"%s\" does not store the rows of \"%s\"", get_rel_name(data), get_rel_name(view))));
	sync_deferrals(view, data, PG_GETARG_ARRAYTYPE_P(2), PG_GETARG_ARRAYTYPE_P(3));
	silence_rechecks(data);
	PG_RETURN_VOID();
}

Datum
rowbranch_defer_plain_keys(PG_FUNCTION_ARGS)
{
	Oid			child = PG_GETARG_OID(0);

	if (get_rel_relkind(child) != RELKIND_RELATION || OidIsValid(rowbranch_data_of(child)))
		ereport(ERROR,
				(errcode(ERRCODE_INVALID_PARAMETER_VALUE),
				 errmsg("\"%s\" is not a plain table", get_rel_name(child))));
	sync_deferrals(child, child, PG_GETARG_ARRAYTYPE_P(1), PG_GETARG_ARRAYTYPE_P(2));
	PG_RETURN_VOID();
}

bool
rowbranch_is_key_deferral(Oid constraint)
{
	return OidIsValid(constraint) && !is_user_trigger(constraint);
}

static void
sync_deferrals(Oid view, Oid data, ArrayType *name_array, ArrayType *mode_array)
{
	Datum	   *names;
	Datum	   *modes;
	int			count;
	int			mode_count;
	bool	   *kept;
	Relation	constraints;
	ScanKeyData key;
	SysScanDesc scan;
	HeapTuple	tuple;
	List	   *stale = NIL;
	List	   *flipped = NIL;
	ListCell   *cell;

	deconstruct_array(name_array, NAMEOID, NAMEDATALEN, false, TYPALIGN_CHAR, &names, NULL, &count);
	deconstruct_array(mode_array, CHAROID, 1, true, TYPALIGN_CHAR, &modes, NULL, &mode_count);
	if (count != mode_count)
		elog(ERROR, "rowbranch: %d constraint names and %d deferral modes", count, mode_count);
	kept = palloc0(sizeof(bool) * Max(count, 1));
	constraints = table_open(ConstraintRelationId, AccessShareLock);
	ScanKeyInit(&key, Anum_pg_constraint_conrelid, BTEqualStrategyNumber, F_OIDEQ, ObjectIdGetDatum(view));
	scan = systable_beginscan(constraints, ConstraintRelidTypidNameIndexId, true, NULL, 1, &key);
	while (HeapTupleIsValid(tuple = systable_getnext(scan)))
	{
		Form_pg_constraint form = (Form_pg_constraint) GETSTRUCT(tuple);
		bool		is_kept = false;

		if (form->contype != CONSTRAINT_TRIGGER || (view == data && is_user_trigger(form->oid)))
			continue;
		for (int i = 0; i < count && !is_kept; i++)
		{
			char		mode = DatumGetChar(modes[i]);

			if (kept[i] || namestrcmp(&form->conname, NameStr(*DatumGetName(names[i]))) != 0 ||
				form->condeferrable != DEFERRAL_IS_DEFERRABLE(mode))
				continue;
			kept[i] = is_kept = true;
			if (form->condeferred != DEFERRAL_IS_DEFERRED(mode))
				flipped = lappend_oid(flipped, form->oid);
		}
		if (!is_kept)
			stale = lappend_oid(stale, form->oid);
	}
	systable_endscan(scan);
	table_close(constraints, AccessShareLock);
	foreach(cell, stale)
		drop_deferral(lfirst_oid(cell), view);
	foreach(cell, flipped)
		flip_deferral(lfirst_oid(cell));
	for (int i = 0; i < count; i++)
	{
		const char *name = NameStr(*DatumGetName(names[i]));

		if (!kept[i] && !move_deferral(view, data, name))
			make_deferral(view, data, name, DatumGetChar(modes[i]));
	}
}

void
rowbranch_rename_deferral(Oid view, const char *name, const char *newname)
{
	Oid			conoid = rowbranch_find_deferral(view, name);

	if (!OidIsValid(conoid))
		return;
	RenameConstraintById(conoid, newname);
	CommandCounterIncrement();
}

Datum
rowbranch_check_queued(PG_FUNCTION_ARGS)
{
	if (SessionReplicationRole != SESSION_REPLICATION_ROLE_REPLICA)
		add_queued_check(PG_GETARG_OID(0), PG_GETARG_OID(1), PG_GETARG_BOOL(2));
	PG_RETURN_VOID();
}

Datum
rowbranch_check_fired(PG_FUNCTION_ARGS)
{
	mark_check_fired(PG_GETARG_OID(0), PG_GETARG_OID(1), PG_GETARG_BOOL(2));
	PG_RETURN_VOID();
}

bool
rowbranch_queue_trigger(const QueuedTrigger *queued, TupleDesc desc)
{
	Relation	queue = table_open(queue_relid("deferred_triggers"), RowExclusiveLock);
	TupleTableSlot *slot = table_slot_create(queue, NULL);
	ItemPointerData tid;
	bool		is_deferred;

	slot->tts_values[0] = ObjectIdGetDatum(queued->data);
	slot->tts_values[1] = ObjectIdGetDatum(queued->key);
	slot->tts_values[2] = ObjectIdGetDatum(queued->trigger);
	slot->tts_values[3] = Int32GetDatum(queued->event);
	slot->tts_values[4] = CStringGetTextDatum(GetConfigOption("rowbranch.branch", false, false));
	slot->tts_values[5] = row_bytes(queued->oldtuple, desc);
	slot->tts_values[6] = row_bytes(queued->newtuple, desc);
	memset(slot->tts_isnull, 0, sizeof(bool) * QUEUED_TRIGGER_COLUMNS);
	slot->tts_isnull[5] = queued->oldtuple == NULL;
	slot->tts_isnull[6] = queued->newtuple == NULL;
	ExecStoreVirtualTuple(slot);
	simple_table_tuple_insert(queue, slot);
	tid = slot->tts_tid;
	is_probing_mode = true;
	is_fired_at_once = false;
	PG_TRY();
	{
		fire_queue_triggers(queue, slot);
	}
	PG_FINALLY();
	{
		is_probing_mode = false;
	}
	PG_END_TRY();
	is_deferred = !is_fired_at_once;
	CommandCounterIncrement();
	simple_table_tuple_delete(queue, &tid, GetActiveSnapshot());
	ExecDropSingleTupleTableSlot(slot);
	table_close(queue, NoLock);
	if (is_deferred)
		add_queued_check(queued->data, queued->key, false);
	return is_deferred;
}

Datum
rowbranch_fire_queued(PG_FUNCTION_ARGS)
{
	TriggerData *trigdata = (TriggerData *) fcinfo->context;
	TupleDesc	desc;
	Datum		values[QUEUED_TRIGGER_COLUMNS];
	bool		nulls[QUEUED_TRIGGER_COLUMNS];
	QueuedTrigger queued;
	char	   *branch;
	bool		is_elsewhere;
	int			nestlevel = 0;

	if (!CALLED_AS_TRIGGER(fcinfo) || !TRIGGER_FIRED_AFTER(trigdata->tg_event) || !TRIGGER_FIRED_FOR_ROW(trigdata->tg_event) ||
		!TRIGGER_FIRED_BY_INSERT(trigdata->tg_event) ||
		RelationGetRelid(trigdata->tg_relation) != queue_relid("deferred_triggers"))
		elog(ERROR, "rowbranch_fire_queued must be the trigger of rowbranch.deferred_triggers");
	if (is_probing_mode)
	{
		is_fired_at_once = true;
		return PointerGetDatum(NULL);
	}
	desc = RelationGetDescr(trigdata->tg_relation);
	if (desc->natts != QUEUED_TRIGGER_COLUMNS)
		elog(ERROR, "rowbranch.deferred_triggers has %d columns", desc->natts);
	heap_deform_tuple(trigdata->tg_trigtuple, desc, values, nulls);
	queued.data = DatumGetObjectId(values[0]);
	queued.key = DatumGetObjectId(values[1]);
	queued.trigger = DatumGetObjectId(values[2]);
	queued.event = DatumGetInt32(values[3]);
	queued.oldtuple = row_of_bytes(values[5], nulls[5]);
	queued.newtuple = row_of_bytes(values[6], nulls[6]);
	mark_check_fired(queued.data, queued.key, false);
	branch = TextDatumGetCString(values[4]);
	is_elsewhere = strcmp(branch, GetConfigOption("rowbranch.branch", false, false)) != 0;
	if (is_elsewhere)
	{
		nestlevel = NewGUCNestLevel();
		(void) set_config_option("rowbranch.branch", branch, PGC_USERSET, PGC_S_SESSION, GUC_ACTION_SAVE, true, 0, false);
	}
	rowbranch_fire_deferred(fcinfo->flinfo, &queued);
	if (is_elsewhere)
		AtEOXact_GUC(true, nestlevel);
	return PointerGetDatum(NULL);
}

void
rowbranch_alter_not_in_use(AlterTableStmt *stmt)
{
	Oid			view;
	Oid			data;

	if (stmt->objtype != OBJECT_TABLE || stmt->relation == NULL)
		return;
	view = RangeVarGetRelid(stmt->relation, NoLock, true);
	if (!OidIsValid(view))
		return;
	data = rowbranch_data_of(view);
	if (!OidIsValid(data) && get_rel_relkind(view) == RELKIND_RELATION)
		data = view;
	if (!rowbranch_is_in_use(data))
		return;
	PreventCommandIfReadOnly("ALTER TABLE");
	if (!object_ownercheck(RelationRelationId, view, GetUserId()))
		aclcheck_error(ACLCHECK_NOT_OWNER, OBJECT_TABLE, get_rel_name(view));
	rowbranch_refuse_in_use(get_rel_name(view), "ALTER TABLE");
}

void
rowbranch_check_not_in_use(Oid view, const char *command)
{
	if (rowbranch_is_in_use(rowbranch_data_of(view)))
		rowbranch_refuse_in_use(get_rel_name(view), command);
}

bool
rowbranch_is_in_use(Oid data)
{
	ListCell   *cell;

	if (!OidIsValid(data))
		return false;
	for_each_from(cell, queued_checks, fired_prefix)
	{
		QueuedCheck *check = lfirst(cell);

		if (check->fired_level != 0)
			continue;
		if (check->referenced ? is_key_parent(check->child, check->key, data) : check->child == data)
			return true;
	}
	return false;
}

void
rowbranch_refuse_in_use(const char *table, const char *command)
{
	ereport(ERROR,
			(errcode(ERRCODE_OBJECT_IN_USE),
			 errmsg("cannot %s \"%s\" because it has pending trigger events", command, table)));
}

bool
rowbranch_dropping_tables(bool is_dropping)
{
	bool		outer = is_dropping_tables;

	is_dropping_tables = is_dropping;
	return outer;
}

RemadeView
rowbranch_remaking_view(RemadeView remade)
{
	RemadeView	outer = remade_view;

	remade_view = remade;
	return outer;
}

Datum
rowbranch_unique_contended(PG_FUNCTION_ARGS)
{
	HeldValues	held;
	Holders		found;
	bool		is_contended = false;

	open_held_values(&held, PG_GETARG_OID(0), PG_GETARG_INT32(1), PG_GETARG_ARRAYTYPE_P(2));
	for (int row = 0; row < held.count && !is_contended; row++)
	{
		find_holders(&held, row, &found);
		is_contended = TransactionIdIsValid(found.busy) || found.has_unseen;
	}
	close_held_values(&held);
	PG_RETURN_BOOL(is_contended);
}

Datum
rowbranch_unique_wait(PG_FUNCTION_ARGS)
{
	HeldValues	held;
	Holders		found;
	text	   *duplicate = NULL;

	open_held_values(&held, PG_GETARG_OID(0), PG_GETARG_INT32(1), PG_GETARG_ARRAYTYPE_P(2));
	for (int row = 0; row < held.count && duplicate == NULL; row++)
	{
		find_holders(&held, row, &found);
		while (found.has_own && TransactionIdIsValid(found.busy))
		{
			XactLockTableWait(found.busy, held.heap, &found.busy_tid, XLTW_InsertIndexUnique);
			find_holders(&held, row, &found);
		}
		if (found.has_own && found.has_unseen)
			duplicate = held_key_text(&held, row);
	}
	close_held_values(&held);
	if (duplicate == NULL)
		PG_RETURN_NULL();
	PG_RETURN_TEXT_P(duplicate);
}

Datum
rowbranch_exclusion_suspect(PG_FUNCTION_ARGS)
{
	ExcludedRow row;
	bool		is_suspect;

	open_excluded_row(&row, PG_GETARG_OID(0), PG_GETARG_ITEMPOINTER(1));
	is_suspect = row.is_covered && has_rival(&row);
	close_excluded_row(&row);
	PG_RETURN_BOOL(is_suspect);
}

Datum
rowbranch_exclusion_recheck(PG_FUNCTION_ARGS)
{
	ExcludedRow row;

	open_excluded_row(&row, PG_GETARG_OID(0), PG_GETARG_ITEMPOINTER(1));
	if (row.is_covered)
		check_exclusion_constraint(row.heap, row.index, row.info, &row.slot->tts_tid, row.values, row.nulls, row.estate, false);
	close_excluded_row(&row);
	PG_RETURN_VOID();
}

static Oid
queue_relid(const char *name)
{
	Oid			queue = get_relname_relid(name, get_namespace_oid("rowbranch", false));

	if (!OidIsValid(queue))
		elog(ERROR, "rowbranch: table rowbranch.%s is missing", name);
	return queue;
}

static Datum
row_bytes(HeapTuple row, TupleDesc desc)
{
	return row == NULL ? (Datum) 0 : heap_copy_tuple_as_datum(row, desc);
}

static HeapTuple
row_of_bytes(Datum bytes, bool is_null)
{
	HeapTuple	row;

	if (is_null)
		return NULL;
	row = palloc0(HEAPTUPLESIZE);
	row->t_data = (HeapTupleHeader) DatumGetByteaPCopy(bytes);
	row->t_len = HeapTupleHeaderGetDatumLength(row->t_data);
	ItemPointerSetInvalid(&row->t_self);
	return row;
}

static void
fire_queue_triggers(Relation queue, TupleTableSlot *slot)
{
	Oid			save_userid;
	int			save_sec;
	EState	   *estate;
	MemoryContext oldcxt;
	ResultRelInfo *info;

	GetUserIdAndSecContext(&save_userid, &save_sec);
	SetUserIdAndSecContext(rowbranch_code_role(), save_sec | SECURITY_LOCAL_USERID_CHANGE);
	AfterTriggerBeginQuery();
	estate = CreateExecutorState();
	oldcxt = MemoryContextSwitchTo(estate->es_query_cxt);
	info = makeNode(ResultRelInfo);
	InitResultRelInfo(info, queue, 0, NULL, 0);
	estate->es_opened_result_relations = list_make1(info);
	MemoryContextSwitchTo(oldcxt);
	ExecARInsertTriggers(estate, info, slot, NIL, NULL);
	AfterTriggerEndQuery(estate);
	ExecResetTupleTable(estate->es_tupleTable, false);
	FreeExecutorState(estate);
	SetUserIdAndSecContext(save_userid, save_sec);
}

static void
add_queued_check(Oid child, Oid key, bool referenced)
{
	MemoryContext caller = MemoryContextSwitchTo(TopTransactionContext);
	QueuedCheck *check = palloc(sizeof(QueuedCheck));

	track_queued_checks();
	check->child = child;
	check->key = key;
	check->referenced = referenced;
	check->queued_level = GetCurrentTransactionNestLevel();
	check->fired_level = 0;
	queued_checks = lappend(queued_checks, check);
	MemoryContextSwitchTo(caller);
}

static void
mark_check_fired(Oid child, Oid key, bool referenced)
{
	ListCell   *cell;

	for_each_from(cell, queued_checks, fired_prefix)
	{
		QueuedCheck *check = lfirst(cell);

		if (check->fired_level == 0 && check->child == child && check->key == key && check->referenced == referenced)
		{
			check->fired_level = GetCurrentTransactionNestLevel();
			break;
		}
	}
	while (fired_prefix < list_length(queued_checks) && ((QueuedCheck *) list_nth(queued_checks, fired_prefix))->fired_level != 0)
		fired_prefix++;
}

static void
track_queued_checks(void)
{
	if (is_tracking)
		return;
	RegisterXactCallback(forget_queued_checks, NULL);
	RegisterSubXactCallback(unwind_queued_checks, NULL);
	is_tracking = true;
}

static void
forget_queued_checks(XactEvent event, void *arg)
{
	if (event != XACT_EVENT_PRE_COMMIT && event != XACT_EVENT_PARALLEL_PRE_COMMIT && event != XACT_EVENT_PRE_PREPARE)
	{
		queued_checks = NIL;
		fired_prefix = 0;
	}
}

static void
unwind_queued_checks(SubXactEvent event, SubTransactionId subid, SubTransactionId parent, void *arg)
{
	int			level = GetCurrentTransactionNestLevel();
	ListCell   *cell;

	if (event != SUBXACT_EVENT_ABORT_SUB && event != SUBXACT_EVENT_COMMIT_SUB)
		return;
	foreach(cell, queued_checks)
	{
		QueuedCheck *check = lfirst(cell);

		if (event == SUBXACT_EVENT_ABORT_SUB && check->queued_level >= level)
		{
			queued_checks = foreach_delete_current(queued_checks, cell);
			continue;
		}
		if (event == SUBXACT_EVENT_ABORT_SUB && check->fired_level >= level)
			check->fired_level = 0;
		if (event == SUBXACT_EVENT_COMMIT_SUB)
		{
			check->queued_level = Min(check->queued_level, level - 1);
			if (check->fired_level >= level)
				check->fired_level = level - 1;
		}
	}
	if (event == SUBXACT_EVENT_ABORT_SUB)
		fired_prefix = 0;
}

static bool
has_pending_key(Oid key)
{
	ListCell   *cell;

	for_each_from(cell, queued_checks, fired_prefix)
	{
		QueuedCheck *check = lfirst(cell);

		if (check->fired_level == 0 && check->key == key)
			return true;
	}
	return false;
}

static bool
is_key_parent(Oid child, Oid key, Oid parent)
{
	Oid			argtypes[3] = {REGCLASSOID, OIDOID, REGCLASSOID};
	Datum		args[3];

	args[0] = ObjectIdGetDatum(child);
	args[1] = ObjectIdGetDatum(key);
	args[2] = ObjectIdGetDatum(parent);
	return DatumGetBool(rowbranch_bookkeeping("SELECT EXISTS (SELECT 1 FROM rowbranch.foreign_keys k JOIN pg_constraint c ON c.oid = $2 "
											  "WHERE k.child = $1 AND k.name = c.conname AND k.parent = $3)",
											  3, argtypes, args));
}

static void
drop_deferral(Oid constraint, Oid view)
{
	ObjectAddress address;
	bool		is_checked = !is_dropping_tables && !is_user_trigger(constraint);

	if (is_checked)
		rowbranch_check_not_in_use(view, "ALTER TABLE");
	if (is_checked && has_pending_key(constraint))
		ereport(ERROR,
				(errcode(ERRCODE_OBJECT_IN_USE),
				 errmsg("cannot drop constraint \"%s\" of table \"%s\" because it has pending trigger events",
						get_constraint_name(constraint), get_rel_name(view))));
	ObjectAddressSet(address, ConstraintRelationId, constraint);
	performDeletion(&address, DROP_RESTRICT, PERFORM_DELETION_INTERNAL | PERFORM_DELETION_QUIETLY);
	CommandCounterIncrement();
}

static bool
is_user_trigger(Oid constraint)
{
	Relation	triggers = table_open(TriggerRelationId, AccessShareLock);
	ScanKeyData key;
	SysScanDesc scan;
	HeapTuple	tuple;
	bool		is_key;

	ScanKeyInit(&key, Anum_pg_trigger_tgconstraint, BTEqualStrategyNumber, F_OIDEQ, ObjectIdGetDatum(constraint));
	scan = systable_beginscan(triggers, TriggerConstraintIndexId, true, NULL, 1, &key);
	tuple = systable_getnext(scan);
	is_key = HeapTupleIsValid(tuple) && ((Form_pg_trigger) GETSTRUCT(tuple))->tgrelid == queue_relid("deferred_checks");
	systable_endscan(scan);
	table_close(triggers, AccessShareLock);
	return !is_key;
}

static void
flip_deferral(Oid constraint)
{
	Relation	constraints = table_open(ConstraintRelationId, RowExclusiveLock);
	Relation	triggers = table_open(TriggerRelationId, RowExclusiveLock);
	HeapTuple	entry = SearchSysCacheCopy1(CONSTROID, ObjectIdGetDatum(constraint));
	Form_pg_constraint form;
	ScanKeyData key;
	SysScanDesc scan;
	HeapTuple	tuple;

	if (!HeapTupleIsValid(entry))
		elog(ERROR, "cache lookup failed for constraint %u", constraint);
	form = (Form_pg_constraint) GETSTRUCT(entry);
	form->condeferred = !form->condeferred;
	CatalogTupleUpdate(constraints, &entry->t_self, entry);
	ScanKeyInit(&key, Anum_pg_trigger_tgconstraint, BTEqualStrategyNumber, F_OIDEQ, ObjectIdGetDatum(constraint));
	scan = systable_beginscan(triggers, TriggerConstraintIndexId, true, NULL, 1, &key);
	while (HeapTupleIsValid(tuple = systable_getnext(scan)))
	{
		HeapTuple	flipped = heap_copytuple(tuple);

		((Form_pg_trigger) GETSTRUCT(flipped))->tginitdeferred = form->condeferred;
		CatalogTupleUpdate(triggers, &flipped->t_self, flipped);
		CacheInvalidateRelcacheByRelid(((Form_pg_trigger) GETSTRUCT(flipped))->tgrelid);
		heap_freetuple(flipped);
	}
	systable_endscan(scan);
	heap_freetuple(entry);
	table_close(triggers, RowExclusiveLock);
	table_close(constraints, RowExclusiveLock);
	CommandCounterIncrement();
}

static bool
move_deferral(Oid view, Oid data, const char *name)
{
	Oid			conoid;
	Relation	constraints;
	HeapTuple	entry;

	if (remade_view.data != data)
		return false;
	conoid = rowbranch_find_deferral(remade_view.view, name);
	if (!OidIsValid(conoid))
		return false;
	constraints = table_open(ConstraintRelationId, RowExclusiveLock);
	entry = SearchSysCacheCopy1(CONSTROID, ObjectIdGetDatum(conoid));
	if (!HeapTupleIsValid(entry))
		elog(ERROR, "cache lookup failed for constraint %u", conoid);
	((Form_pg_constraint) GETSTRUCT(entry))->conrelid = view;
	CatalogTupleUpdate(constraints, &entry->t_self, entry);
	heap_freetuple(entry);
	table_close(constraints, RowExclusiveLock);
	if (changeDependencyFor(ConstraintRelationId, conoid, RelationRelationId, remade_view.view, view) != 1)
		elog(ERROR, "rowbranch: constraint \"%s\" does not depend on the view it was made on", name);
	CommandCounterIncrement();
	return true;
}

Oid
rowbranch_find_deferral(Oid view, const char *name)
{
	Relation	constraints = table_open(ConstraintRelationId, AccessShareLock);
	ScanKeyData keys[3];
	SysScanDesc scan;
	HeapTuple	tuple;
	Oid			conoid = InvalidOid;

	ScanKeyInit(&keys[0], Anum_pg_constraint_conrelid, BTEqualStrategyNumber, F_OIDEQ, ObjectIdGetDatum(view));
	ScanKeyInit(&keys[1], Anum_pg_constraint_contypid, BTEqualStrategyNumber, F_OIDEQ, ObjectIdGetDatum(InvalidOid));
	ScanKeyInit(&keys[2], Anum_pg_constraint_conname, BTEqualStrategyNumber, F_NAMEEQ, CStringGetDatum(name));
	scan = systable_beginscan(constraints, ConstraintRelidTypidNameIndexId, true, NULL, 3, keys);
	tuple = systable_getnext(scan);
	if (HeapTupleIsValid(tuple) && ((Form_pg_constraint) GETSTRUCT(tuple))->contype == CONSTRAINT_TRIGGER)
		conoid = ((Form_pg_constraint) GETSTRUCT(tuple))->oid;
	systable_endscan(scan);
	table_close(constraints, AccessShareLock);
	return conoid;
}

static void
make_deferral(Oid view, Oid data, const char *name, char mode)
{
	bool		is_trigger = DEFERRAL_IS_TRIGGER(mode);
	char	   *queue_name = is_trigger ? "deferred_triggers" : "deferred_checks";
	Oid			queue = queue_relid(queue_name);
	CreateTrigStmt *stmt = makeNode(CreateTrigStmt);
	ObjectAddress constraint;
	ObjectAddress queue_address;
	char	   *source;
	Oid			conoid;

	conoid = CreateConstraintEntry(name, get_rel_namespace(view), CONSTRAINT_TRIGGER, DEFERRAL_IS_DEFERRABLE(mode),
								   DEFERRAL_IS_DEFERRED(mode), true, true, InvalidOid,
								   view, NULL, 0, 0, InvalidOid, InvalidOid, InvalidOid,
								   NULL, NULL, NULL, NULL, 0, ' ', ' ', NULL, 0, ' ',
								   NULL, NULL, NULL, true, 0, true, false, true);
	ObjectAddressSet(constraint, ConstraintRelationId, conoid);
	ObjectAddressSet(queue_address, RelationRelationId, queue);
	recordDependencyOn(&constraint, &queue_address, DEPENDENCY_AUTO);
	rowbranch_comment_view_constraint(conoid, data, name);
	CommandCounterIncrement();
	if (!DEFERRAL_IS_DEFERRABLE(mode))
		return;
	stmt->replace = false;
	stmt->isconstraint = true;
	stmt->trigname = "rowbranch_deferred";
	stmt->relation = makeRangeVar("rowbranch", queue_name, -1);
	stmt->funcname = list_make2(makeString("rowbranch"), makeString(is_trigger ? "fire_deferred_trigger" : "check_deferred_key"));
	stmt->args = NIL;
	stmt->row = true;
	stmt->timing = TRIGGER_TYPE_AFTER;
	stmt->events = TRIGGER_TYPE_INSERT;
	stmt->columns = NIL;
	stmt->whenClause = when_of_key(conoid, &source);
	stmt->transitionRels = NIL;
	stmt->deferrable = true;
	stmt->initdeferred = DEFERRAL_IS_DEFERRED(mode);
	stmt->constrrel = NULL;
	CreateTriggerFiringOn(stmt, source, queue, InvalidOid, conoid, InvalidOid, InvalidOid, InvalidOid, NULL, true, false,
						  is_trigger ? TRIGGER_FIRES_ALWAYS : TRIGGER_FIRES_ON_ORIGIN);
	CommandCounterIncrement();
}

static Node *
when_of_key(Oid conoid, char **source)
{
	List	   *parsed;
	SelectStmt *select;

	*source = psprintf("SELECT new.key OPERATOR(pg_catalog.=) %u::pg_catalog.oid", conoid);
	parsed = raw_parser(*source, RAW_PARSE_DEFAULT);
	select = castNode(SelectStmt, linitial_node(RawStmt, parsed)->stmt);
	return linitial_node(ResTarget, select->targetList)->val;
}

static void
silence_rechecks(Oid data)
{
	Relation	triggers = table_open(TriggerRelationId, RowExclusiveLock);
	ScanKeyData key;
	SysScanDesc scan;
	HeapTuple	tuple;
	bool		is_changed = false;

	ScanKeyInit(&key, Anum_pg_trigger_tgrelid, BTEqualStrategyNumber, F_OIDEQ, ObjectIdGetDatum(data));
	scan = systable_beginscan(triggers, TriggerRelidNameIndexId, true, NULL, 1, &key);
	while (HeapTupleIsValid(tuple = systable_getnext(scan)))
	{
		Form_pg_trigger form = (Form_pg_trigger) GETSTRUCT(tuple);
		HeapTuple	silenced;

		if (form->tgfoid != F_UNIQUE_KEY_RECHECK || form->tgenabled == TRIGGER_DISABLED)
			continue;
		silenced = heap_copytuple(tuple);
		((Form_pg_trigger) GETSTRUCT(silenced))->tgenabled = TRIGGER_DISABLED;
		CatalogTupleUpdate(triggers, &silenced->t_self, silenced);
		heap_freetuple(silenced);
		is_changed = true;
	}
	systable_endscan(scan);
	table_close(triggers, RowExclusiveLock);
	if (!is_changed)
		return;
	CacheInvalidateRelcacheByRelid(data);
	CommandCounterIncrement();
}

static void
open_held_values(HeldValues *held, Oid index, int32 layer, ArrayType *vals)
{
	int			total;

	if (ARR_NDIM(vals) != 2)
		elog(ERROR, "rowbranch: queued values of a deferrable unique constraint must be a two-dimensional array");
	held->index = index_open(index, AccessShareLock);
	held->heap = table_open(held->index->rd_index->indrelid, AccessShareLock);
	held->layer = layer;
	held->width = ARR_DIMS(vals)[1];
	if (held->index->rd_index->indnkeyatts != held->width + 1)
		elog(ERROR, "rowbranch: index \"%s\" has %d key columns for %d queued columns",
			 RelationGetRelationName(held->index), held->index->rd_index->indnkeyatts, held->width);
	deconstruct_array_builtin(vals, TEXTOID, &held->texts, &held->nulls, &total);
	held->count = total / held->width;
}

static void
close_held_values(HeldValues *held)
{
	table_close(held->heap, AccessShareLock);
	index_close(held->index, AccessShareLock);
}

static void
find_holders(HeldValues *held, int row, Holders *found)
{
	ScanKeyData keys[INDEX_MAX_KEYS];
	int			nkeys = holder_keys(held, row, keys);
	SnapshotData dirty;
	IndexScanDesc scan;
	TupleTableSlot *slot = table_slot_create(held->heap, NULL);
	Snapshot	visible = GetActiveSnapshot();

	memset(found, 0, sizeof(Holders));
	InitDirtySnapshot(dirty);
	scan = index_beginscan(held->heap, held->index, &dirty, NULL, nkeys, 0);
	index_rescan(scan, keys, nkeys, NULL, 0);
	while (index_getnext_slot(scan, ForwardScanDirection, slot))
	{
		TransactionId busy = TransactionIdIsValid(dirty.xmin) ? dirty.xmin : dirty.xmax;

		if (TransactionIdIsValid(busy))
		{
			if (!TransactionIdIsValid(found->busy))
			{
				found->busy = busy;
				found->busy_tid = slot->tts_tid;
			}
		}
		else if (is_own_tuple(slot))
			found->has_own = true;
		else if (!table_tuple_satisfies_snapshot(held->heap, slot, visible))
			found->has_unseen = true;
	}
	index_endscan(scan);
	ExecDropSingleTupleTableSlot(slot);
}

static int
holder_keys(HeldValues *held, int row, ScanKey keys)
{
	Relation	index = held->index;
	TupleDesc	columns = RelationGetDescr(held->heap);

	ScanKeyEntryInitialize(&keys[0], 0, 1, BTEqualStrategyNumber, index->rd_opcintype[0], index->rd_indcollation[0],
						   equality_proc(index, 0), Int32GetDatum(held->layer));
	for (int column = 1; column <= held->width; column++)
	{
		int			slot = row * held->width + column - 1;
		Form_pg_attribute attribute = TupleDescAttr(columns, index->rd_index->indkey.values[column] - 1);
		Oid			input;
		Oid			ioparam;
		Datum		value;

		if (held->nulls[slot])
		{
			ScanKeyEntryInitialize(&keys[column], SK_ISNULL | SK_SEARCHNULL, column + 1, InvalidStrategy, InvalidOid,
								   InvalidOid, InvalidOid, (Datum) 0);
			continue;
		}
		getTypeInputInfo(attribute->atttypid, &input, &ioparam);
		value = OidInputFunctionCall(input, TextDatumGetCString(held->texts[slot]), ioparam, attribute->atttypmod);
		ScanKeyEntryInitialize(&keys[column], 0, column + 1, BTEqualStrategyNumber, index->rd_opcintype[column],
							   index->rd_indcollation[column], equality_proc(index, column), value);
	}
	return held->width + 1;
}

static RegProcedure
equality_proc(Relation index, int column)
{
	Oid			operator = get_opfamily_member(index->rd_opfamily[column], index->rd_opcintype[column],
											   index->rd_opcintype[column], BTEqualStrategyNumber);

	if (!OidIsValid(operator))
		elog(ERROR, "rowbranch: no equality operator for column %d of index \"%s\"", column + 1, RelationGetRelationName(index));
	return get_opcode(operator);
}

static bool
is_own_tuple(TupleTableSlot *slot)
{
	bool		should_free;
	HeapTuple	tuple = ExecFetchSlotHeapTuple(slot, false, &should_free);
	bool		is_own = TransactionIdIsCurrentTransactionId(HeapTupleHeaderGetRawXmin(tuple->t_data));

	if (should_free)
		heap_freetuple(tuple);
	return is_own;
}

static text *
held_key_text(HeldValues *held, int row)
{
	StringInfoData key;

	initStringInfo(&key);
	for (int column = 0; column < held->width; column++)
	{
		int			slot = row * held->width + column;

		if (column > 0)
			appendStringInfoString(&key, ", ");
		appendStringInfoString(&key, held->nulls[slot] ? "null" : TextDatumGetCString(held->texts[slot]));
	}
	return cstring_to_text(key.data);
}

static void
open_excluded_row(ExcludedRow *row, Oid index, ItemPointer tid)
{
	ExprContext *econtext;

	row->index = index_open(index, AccessShareLock);
	row->heap = table_open(row->index->rd_index->indrelid, AccessShareLock);
	row->info = BuildIndexInfo(row->index);
	if (row->info->ii_ExclusionOps == NULL)
		elog(ERROR, "rowbranch: index \"%s\" holds no exclusion constraint", RelationGetRelationName(row->index));
	row->estate = CreateExecutorState();
	row->slot = table_slot_create(row->heap, NULL);
	econtext = GetPerTupleExprContext(row->estate);
	econtext->ecxt_scantuple = row->slot;
	row->is_covered = table_tuple_fetch_row_version(row->heap, tid, GetActiveSnapshot(), row->slot) &&
		ExecQual(ExecPrepareQual(row->info->ii_Predicate, row->estate), econtext);
	if (row->is_covered)
		FormIndexDatum(row->info, row->slot, row->estate, row->values, row->nulls);
}

static void
close_excluded_row(ExcludedRow *row)
{
	ExecDropSingleTupleTableSlot(row->slot);
	FreeExecutorState(row->estate);
	table_close(row->heap, AccessShareLock);
	index_close(row->index, AccessShareLock);
}

static bool
has_rival(ExcludedRow *row)
{
	int			nkeys = IndexRelationGetNumberOfKeyAttributes(row->index);
	ScanKeyData keys[INDEX_MAX_KEYS];
	SnapshotData dirty;
	IndexScanDesc scan;
	TupleTableSlot *existing;
	bool		found = false;

	for (int column = 0; column < nkeys; column++)
	{
		if (row->nulls[column])
			return false;
		ScanKeyEntryInitialize(&keys[column], 0, column + 1, row->info->ii_ExclusionStrats[column], InvalidOid,
							   row->index->rd_indcollation[column], row->info->ii_ExclusionProcs[column], row->values[column]);
	}
	InitDirtySnapshot(dirty);
	existing = table_slot_create(row->heap, NULL);
	GetPerTupleExprContext(row->estate)->ecxt_scantuple = existing;
	scan = index_beginscan(row->heap, row->index, &dirty, NULL, nkeys, 0);
	index_rescan(scan, keys, nkeys, NULL, 0);
	while (!found && index_getnext_slot(scan, ForwardScanDirection, existing))
		found = !ItemPointerEquals(&existing->tts_tid, &row->slot->tts_tid) && (!scan->xs_recheck || is_rival(row, existing));
	index_endscan(scan);
	ExecDropSingleTupleTableSlot(existing);
	return found;
}

static bool
is_rival(ExcludedRow *row, TupleTableSlot *existing)
{
	Datum		values[INDEX_MAX_KEYS];
	bool		nulls[INDEX_MAX_KEYS];

	FormIndexDatum(row->info, existing, row->estate, values, nulls);
	for (int column = 0; column < IndexRelationGetNumberOfKeyAttributes(row->index); column++)
	{
		if (nulls[column] || !DatumGetBool(OidFunctionCall2Coll(row->info->ii_ExclusionProcs[column], row->index->rd_indcollation[column],
															values[column], row->values[column])))
			return false;
	}
	return true;
}
