#include "postgres.h"

#include "access/genam.h"
#include "access/htup_details.h"
#include "access/stratnum.h"
#include "access/relscan.h"
#include "access/table.h"
#include "access/tableam.h"
#include "access/transam.h"
#include "access/xact.h"
#include "catalog/dependency.h"
#include "catalog/index.h"
#include "catalog/indexing.h"
#include "catalog/namespace.h"
#include "catalog/pg_class.h"
#include "catalog/pg_publication.h"
#include "catalog/pg_type.h"
#include "commands/trigger.h"
#include "executor/executor.h"
#include "executor/tuptable.h"
#include "fmgr.h"
#include "miscadmin.h"
#include "nodes/makefuncs.h"
#include "storage/bufmgr.h"
#include "utils/array.h"
#include "utils/builtins.h"
#include "utils/datum.h"
#include "utils/fmgroids.h"
#include "utils/fmgrprotos.h"
#include "utils/guc.h"
#include "utils/hsearch.h"
#include "utils/lsyscache.h"
#include "utils/regproc.h"
#include "utils/rel.h"
#include "utils/resowner.h"
#include "utils/snapmgr.h"
#include "utils/syscache.h"
#include "utils/xid8.h"

#include "rowbranch.h"

PG_FUNCTION_INFO_V1(rowbranch_record_history);
PG_FUNCTION_INFO_V1(rowbranch_record_truncate);
PG_FUNCTION_INFO_V1(rowbranch_copy_rows);
PG_FUNCTION_INFO_V1(rowbranch_refuse_rows_newer_than_the_snapshot);

#define FIXED_COLUMNS COLUMNS_OF_A_VERSION
#define COL_BORN_XID 0
#define COL_BORN_SEQ 1
#define COL_DIED_XID 2
#define COL_DIED_SEQ 3
#define COL_ABSENT 4

typedef struct HistoryTarget
{
	Oid			trigger_oid;
	Oid			history_oid;
	Oid			key_index_oid;
} HistoryTarget;

struct Recording
{
	Recording  *next;
	Oid			trigger_oid;
	ResourceOwner owner;
	EState	   *estate;
	Relation	history;
	Relation	key_index;
	ResultRelInfo *history_info;
	TupleTableSlot *record;
	TupleTableSlot *trailing;
	TupleTableSlot *candidate;
	IndexScanDesc lookup;
	ScanKey		keys;
	int			key_count;
	bool		is_in_order;
	bool		is_in_use;
	List	   *copies_without_the_keys;
};

RowbranchRecordings *rowbranch_recordings = NULL;
static HTAB *history_targets = NULL;

static HistoryTarget *history_target_of(Trigger *trigger, Relation source);
static Oid	table_recorded_from(Relation source);
static Oid	relation_named(char *qualified_name);
static Relation open_key_index(HistoryTarget *target, Trigger *trigger, Relation history);
static Recording *recording_of(Trigger *trigger, Relation source);
static Recording *open_recording(Trigger *trigger, Relation source, bool reaches_every_row);
static void open_the_indexes(Recording *recording, Relation source, bool reaches_every_row);
static List *copies_that_get_no_key(Relation history, bool reaches_rows_not_read, Oid columns_not_read_of);
static void open_the_indexes_that_get_a_key(Recording *recording);
static void prepare_lookup(Recording *recording, Relation source);
pg_noreturn static void refuse_key_column(Relation source, int column);
static void close_recording(Recording *recording);
static void leave_recording(Recording *recording);
static void record_superseded_version(Recording *recording, Relation source, HeapTuple superseded, bool was_absent);
static bool is_being_deleted(TupleTableSlot *trailing);
static bool put_over(Relation history, ItemPointer trailing, TupleTableSlot *record, TU_UpdateIndexes *update_indexes);
static bool is_a_history(Relation history);
static bool has_columns_of(Relation history, Relation source);
static int	key_columns_of(Relation key_index);
static bool find_trailing_record(Recording *recording, Relation source, HeapTuple source_tuple);
static AttrNumber source_attnum_of(Recording *recording, int key_column);
static bool has_same_key(Recording *recording, Relation source, HeapTuple left, HeapTuple right);
static Trigger *history_trigger_of(Relation layer_table);
static void copy_row(Recording *recording, ResultRelInfo *layer_info, EState *estate, TupleTableSlot *kept, TupleTableSlot *copied, Datum newer_layer);
static bool holds_newer_rows(Oid layer_table_oid, Datum layer_number);

Datum
rowbranch_record_history(PG_FUNCTION_ARGS)
{
	TriggerData *trigdata = rowbranch_fired_for_a_row(fcinfo, "record_history", false);
	Relation	source = trigdata->tg_relation;
	Recording  *recording;

	if (source->rd_rel->relispartition && TRIGGER_FIRED_BY_INSERT(trigdata->tg_event) && rowbranch_branch_of_the_session() != NULL)
	{
		rowbranch_require_the_preload();
		rowbranch_refuse_write_of_main(RelationGetRelationName(source));
	}
	if (rowbranch_is_getting_values(RelationGetRelid(source)) &&
		!(TRIGGER_FIRED_BY_INSERT(trigdata->tg_event) && rowbranch_is_a_copy(trigdata->tg_trigtuple)))
		rowbranch_refuse_a_write_while_values_are_given();
	recording = recording_of(trigdata->tg_trigger, source);
	recording->is_in_use = true;
	if (TRIGGER_FIRED_BY_INSERT(trigdata->tg_event))
		record_superseded_version(recording, source, trigdata->tg_trigtuple, true);
	else if (TRIGGER_FIRED_BY_DELETE(trigdata->tg_event))
		record_superseded_version(recording, source, trigdata->tg_trigtuple, false);
	else
	{
		record_superseded_version(recording, source, trigdata->tg_trigtuple, false);
		if (!has_same_key(recording, source, trigdata->tg_trigtuple, trigdata->tg_newtuple))
			record_superseded_version(recording, source, trigdata->tg_newtuple, true);
	}
	leave_recording(recording);
	return PointerGetDatum(NULL);
}

Datum
rowbranch_record_truncate(PG_FUNCTION_ARGS)
{
	TriggerData *trigdata = (TriggerData *) fcinfo->context;
	Relation	source;
	Recording  *recording;
	Snapshot	snapshot_of_the_transaction;
	Snapshot	rows_at_the_truncation;
	TableScanDesc scan;
	TupleTableSlot *row;

	if (!CALLED_AS_TRIGGER(fcinfo) ||
		!TRIGGER_FIRED_BEFORE(trigdata->tg_event) ||
		!TRIGGER_FIRED_BY_TRUNCATE(trigdata->tg_event))
		ereport(ERROR,
				(errcode(ERRCODE_E_R_I_E_TRIGGER_PROTOCOL_VIOLATED),
				 errmsg("rowbranch.record_truncate() must be fired as a BEFORE TRUNCATE trigger")));
	source = trigdata->tg_relation;
	if (rowbranch_branch_of_the_session() != NULL)
		ereport(ERROR,
				(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
				 errmsg("this TRUNCATE reaches \"%s\" itself from a session on branch \"%s\"",
						RelationGetRelationName(source), rowbranch_branch_of_the_session())));
	rowbranch_refuse_write_of_a_branch_given(NULL);
	if (rowbranch_truncate_restarts_identity() && getOwnedSequences(RelationGetRelid(source)) != NIL)
		ereport(ERROR,
				(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
				 errmsg("TRUNCATE cannot restart a sequence of \"%s\", which every branch draws from",
						RelationGetRelationName(source))));
	snapshot_of_the_transaction = RegisterSnapshot(GetTransactionSnapshot());
	rowbranch_refuse_snapshot_older_than_the_mark(snapshot_of_the_transaction, RelationGetRelid(source));
	UnregisterSnapshot(snapshot_of_the_transaction);
	recording = open_recording(trigdata->tg_trigger, source, true);
	rows_at_the_truncation = RegisterSnapshot(GetLatestSnapshot());
	scan = table_beginscan(source, rows_at_the_truncation, 0, NULL);
	row = table_slot_create(source, NULL);
	while (table_scan_getnextslot(scan, ForwardScanDirection, row))
	{
		bool		is_copy;
		HeapTuple	truncated = ExecFetchSlotHeapTuple(row, false, &is_copy);

		record_superseded_version(recording, source, truncated, false);
		if (is_copy)
			heap_freetuple(truncated);
	}
	close_recording(recording);
	ExecDropSingleTupleTableSlot(row);
	table_endscan(scan);
	UnregisterSnapshot(rows_at_the_truncation);
	rowbranch_mark_as_replaced(RelationGetRelid(source), "TRUNCATE");
	return PointerGetDatum(NULL);
}

void
rowbranch_mark_as_replaced(Oid table_oid, const char *statement)
{
	Relation	replaced = table_open(get_relname_relid("replaced", get_namespace_oid("rowbranch", false)), RowExclusiveLock);
	Datum		values[2] = {ObjectIdGetDatum(table_oid), CStringGetTextDatum(statement)};
	bool		nulls[2] = {false, false};
	HeapTuple	mark_now = heap_form_tuple(RelationGetDescr(replaced), values, nulls);
	ScanKeyData of_the_table;
	SysScanDesc scan;
	HeapTuple	mark;

	ScanKeyInit(&of_the_table, 1, BTEqualStrategyNumber, F_OIDEQ, ObjectIdGetDatum(table_oid));
	scan = systable_beginscan(replaced, RelationGetPrimaryKeyIndex(replaced, false), true, NULL, 1, &of_the_table);
	mark = systable_getnext(scan);
	if (HeapTupleIsValid(mark))
		CatalogTupleUpdate(replaced, &mark->t_self, mark_now);
	else
		CatalogTupleInsert(replaced, mark_now);
	systable_endscan(scan);
	table_close(replaced, RowExclusiveLock);
}

void
rowbranch_refuse_snapshot_older_than_the_mark(Snapshot snapshot, Oid table_oid)
{
	Relation	replaced = table_open(get_relname_relid("replaced", get_namespace_oid("rowbranch", false)), AccessShareLock);
	ScanKeyData of_the_table;
	SysScanDesc scan;
	HeapTuple	mark;

	ScanKeyInit(&of_the_table, 1, BTEqualStrategyNumber, F_OIDEQ, ObjectIdGetDatum(table_oid));
	scan = systable_beginscan(replaced, RelationGetPrimaryKeyIndex(replaced, false), true, NULL, 1, &of_the_table);
	mark = systable_getnext(scan);
	if (HeapTupleIsValid(mark) && !table_tuple_satisfies_snapshot(replaced, scan->slot, snapshot))
	{
		bool		is_null;
		char	   *statement = TextDatumGetCString(heap_getattr(mark, 2, RelationGetDescr(replaced), &is_null));

		if (TransactionIdIsCurrentTransactionId(HeapTupleHeaderGetXmin(mark->t_data)))
			ereport(ERROR,
					(errcode(ERRCODE_OBJECT_NOT_IN_PREREQUISITE_STATE),
					 errmsg("the snapshot of this statement is older than the %s of \"%s\" in the same transaction", statement, get_rel_name(table_oid))));
		ereport(ERROR,
				(errcode(ERRCODE_T_R_SERIALIZATION_FAILURE),
				 errmsg("could not serialize access to \"%s\" due to a concurrent %s", get_rel_name(table_oid), statement)));
	}
	systable_endscan(scan);
	table_close(replaced, AccessShareLock);
}

void
rowbranch_refuse_snapshot_older_than_any_mark(Snapshot snapshot)
{
	Relation	replaced = table_open(get_relname_relid("replaced", get_namespace_oid("rowbranch", false)), AccessShareLock);
	SysScanDesc scan = systable_beginscan(replaced, InvalidOid, false, NULL, 0, NULL);
	HeapTuple	mark;

	while (HeapTupleIsValid(mark = systable_getnext(scan)))
	{
		bool		is_null;
		Oid			table_oid = DatumGetObjectId(heap_getattr(mark, 1, RelationGetDescr(replaced), &is_null));

		if (rowbranch_is_enabled_table(table_oid))
			rowbranch_refuse_snapshot_older_than_the_mark(snapshot, table_oid);
	}
	systable_endscan(scan);
	table_close(replaced, AccessShareLock);
}

static HistoryTarget *
history_target_of(Trigger *trigger, Relation source)
{
	HistoryTarget *target;
	Oid			history_oid;

	if (history_targets == NULL)
	{
		HASHCTL		control;

		control.keysize = sizeof(Oid);
		control.entrysize = sizeof(HistoryTarget);
		history_targets = hash_create("pg_rowbranch history targets", 64, &control, HASH_ELEM | HASH_BLOBS);
	}
	target = hash_search(history_targets, &trigger->tgoid, HASH_FIND, NULL);
	if (target != NULL)
		return target;
	if (trigger->tgnargs != 2)
		ereport(ERROR,
				(errcode(ERRCODE_E_R_I_E_TRIGGER_PROTOCOL_VIOLATED),
				 errmsg("rowbranch.record_history() takes the history relation and its key index")));
	history_oid = relation_named(trigger->tgargs[0]);
	rowbranch_require_storage_table(history_oid, table_recorded_from(source), NO_FIXED_COLUMN);
	target = hash_search(history_targets, &trigger->tgoid, HASH_ENTER, NULL);
	target->history_oid = history_oid;
	target->key_index_oid = InvalidOid;
	return target;
}

static Oid
table_recorded_from(Relation source)
{
	Oid			table_oid = RelationGetNamespace(source) == get_namespace_oid("rowbranch_storage", false) ? rowbranch_table_of_the_layer(source) : InvalidOid;

	return OidIsValid(table_oid) ? table_oid : RelationGetRelid(source);
}

static Oid
relation_named(char *qualified_name)
{
	List	   *name_parts = stringToQualifiedNameList(qualified_name, NULL);
	Oid			relation_oid = InvalidOid;

	if (list_length(name_parts) == 2)
		relation_oid = get_relname_relid(strVal(lsecond(name_parts)), get_namespace_oid(strVal(linitial(name_parts)), false));
	if (!OidIsValid(relation_oid))
		ereport(ERROR,
				(errcode(ERRCODE_UNDEFINED_TABLE),
				 errmsg("relation \"%s\" does not exist", qualified_name)));
	return relation_oid;
}

static Relation
open_key_index(HistoryTarget *target, Trigger *trigger, Relation history)
{
	List	   *indexes_of_the_history = RelationGetIndexList(history);

	if (!list_member_oid(indexes_of_the_history, target->key_index_oid))
		target->key_index_oid = relation_named(trigger->tgargs[1]);
	if (!list_member_oid(indexes_of_the_history, target->key_index_oid))
		ereport(ERROR,
				(errcode(ERRCODE_WRONG_OBJECT_TYPE),
				 errmsg("\"%s\" is not an index of \"%s\"", get_rel_name(target->key_index_oid), RelationGetRelationName(history))));
	list_free(indexes_of_the_history);
	return index_open(target->key_index_oid, RowExclusiveLock);
}

static bool
has_published_updates(Relation history)
{
	PublicationDesc published;

	if (!RelationIsLogicallyLogged(history))
		return false;
	RelationBuildPublicationDesc(history, &published);
	return published.pubactions.pubupdate;
}

static Recording *
recording_of(Trigger *trigger, Relation source)
{
	Recording  *recording;
	MemoryContext caller_context;

	if (rowbranch_recordings == NULL)
		return open_recording(trigger, source, false);
	for (recording = rowbranch_recordings->open; recording != NULL; recording = recording->next)
	{
		if (recording->trigger_oid == trigger->tgoid)
			return recording;
	}
	caller_context = MemoryContextSwitchTo(rowbranch_recordings->lasting);
	recording = open_recording(trigger, source, rowbranch_may_reach_rows_not_read(table_recorded_from(source), rowbranch_recordings->rights_asked_for));
	MemoryContextSwitchTo(caller_context);
	recording->next = rowbranch_recordings->open;
	rowbranch_recordings->open = recording;
	return recording;
}

static Recording *
open_recording(Trigger *trigger, Relation source, bool reaches_every_row)
{
	HistoryTarget *target = history_target_of(trigger, source);
	EState	   *estate = CreateExecutorState();
	MemoryContext caller_context = MemoryContextSwitchTo(estate->es_query_cxt);
	Recording  *recording = palloc0(sizeof(Recording));
	Relation	history = table_open(target->history_oid, RowExclusiveLock);

	rowbranch_refuse_a_write_inside_a_rewrite(RelationGetRelid(source));
	if (!has_columns_of(history, source))
		ereport(ERROR,
				(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
				 errmsg("the columns of \"%s\" changed after rowbranch.enable()", RelationGetRelationName(source))));
	if (!is_a_history(history))
		ereport(ERROR,
				(errcode(ERRCODE_WRONG_OBJECT_TYPE),
				 errmsg("\"%s\" is not a table that records a history", RelationGetRelationName(history))));
	recording->trigger_oid = trigger->tgoid;
	recording->owner = CurrentResourceOwner;
	recording->estate = estate;
	recording->history = history;
	recording->key_index = open_key_index(target, trigger, history);
	recording->history_info = makeNode(ResultRelInfo);
	InitResultRelInfo(recording->history_info, history, 0, NULL, 0);
	open_the_indexes(recording, source, reaches_every_row);
	recording->record = MakeSingleTupleTableSlot(RelationGetDescr(history), &TTSOpsVirtual);
	recording->trailing = MakeSingleTupleTableSlot(RelationGetDescr(history), &TTSOpsHeapTuple);
	prepare_lookup(recording, source);
	MemoryContextSwitchTo(caller_context);
	return recording;
}

static void
open_the_indexes(Recording *recording, Relation source, bool reaches_every_row)
{
	Oid			table_oid = table_recorded_from(source);
	bool		reaches_rows_not_read = rowbranch_rows_are_truncated || (reaches_every_row && !rowbranch_reads_every_row(table_oid));
	bool		reaches_columns_not_read = !rowbranch_is_layer(RelationGetRelid(source)) && !rowbranch_reads_every_column(table_oid);

	if ((rowbranch_has_the_rights_of_another_role() || reaches_rows_not_read || reaches_columns_not_read) &&
		OidIsValid(rowbranch_index_code_without_a_path(table_oid, reaches_rows_not_read || reaches_columns_not_read)))
		recording->copies_without_the_keys = copies_that_get_no_key(recording->history, reaches_rows_not_read, reaches_columns_not_read ? table_oid : InvalidOid);
	if (recording->copies_without_the_keys == NIL)
		ExecOpenIndices(recording->history_info, false);
	else
		open_the_indexes_that_get_a_key(recording);
}

static List *
copies_that_get_no_key(Relation history, bool reaches_rows_not_read, Oid columns_not_read_of)
{
	List	   *copies = NIL;

	foreach_oid(index_oid, RelationGetIndexList(history))
	{
		Relation	index = index_open(index_oid, RowExclusiveLock);
		bool		is_not_read = reaches_rows_not_read || (OidIsValid(columns_not_read_of) && !rowbranch_reads_the_columns_of(index, columns_not_read_of, FIXED_COLUMNS));

		if (rowbranch_has_code_without_a_path(index, is_not_read))
			copies = lappend_oid(copies, index_oid);
		index_close(index, NoLock);
	}
	return copies;
}

static void
open_the_indexes_that_get_a_key(Recording *recording)
{
	ResultRelInfo *history_info = recording->history_info;
	List	   *with_a_key = list_difference_oid(RelationGetIndexList(recording->history), recording->copies_without_the_keys);

	history_info->ri_IndexRelationDescs = palloc_array(Relation, list_length(with_a_key));
	history_info->ri_IndexRelationInfo = palloc_array(IndexInfo *, list_length(with_a_key));
	foreach_oid(index_oid, with_a_key)
	{
		Relation	index = index_open(index_oid, NoLock);

		history_info->ri_IndexRelationDescs[history_info->ri_NumIndices] = index;
		history_info->ri_IndexRelationInfo[history_info->ri_NumIndices++] = BuildIndexInfo(index);
	}
}

static void
prepare_lookup(Recording *recording, Relation source)
{
	Relation	key_index = recording->key_index;

	recording->key_count = key_columns_of(key_index);
	recording->is_in_order = recording->key_count < IndexRelationGetNumberOfKeyAttributes(key_index);
	recording->keys = palloc(recording->key_count * sizeof(ScanKeyData));
	for (int i = 0; i < recording->key_count; i++)
	{
		Oid			operand_type = key_index->rd_opcintype[i];
		Oid			equality = get_opfamily_member(key_index->rd_opfamily[i], operand_type, operand_type, BTEqualStrategyNumber);

		if (!OidIsValid(equality) || source_attnum_of(recording, i) < 1)
			refuse_key_column(source, i);
		ScanKeyInit(&recording->keys[i], i + 1, BTEqualStrategyNumber, get_opcode(equality), (Datum) 0);
		recording->keys[i].sk_collation = key_index->rd_indcollation[i];
	}
	recording->candidate = table_slot_create(recording->history, NULL);
	recording->lookup = index_beginscan(recording->history, key_index, SnapshotSelf, NULL, recording->key_count, 0);
}

static void
refuse_key_column(Relation source, int column)
{
	ereport(ERROR,
			(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
			 errmsg("key column %d of \"%s\" cannot be looked up in its history", column + 1, RelationGetRelationName(source))));
}

static void
close_recording(Recording *recording)
{
	ResourceOwner caller_owner = CurrentResourceOwner;

	CurrentResourceOwner = recording->owner;
	index_endscan(recording->lookup);
	ExecDropSingleTupleTableSlot(recording->candidate);
	ExecDropSingleTupleTableSlot(recording->trailing);
	ExecDropSingleTupleTableSlot(recording->record);
	ExecCloseIndices(recording->history_info);
	index_close(recording->key_index, NoLock);
	table_close(recording->history, NoLock);
	CurrentResourceOwner = caller_owner;
	FreeExecutorState(recording->estate);
}

static void
leave_recording(Recording *recording)
{
	recording->is_in_use = false;
	if (rowbranch_recordings == NULL)
		close_recording(recording);
}

void
rowbranch_close_recordings(RowbranchRecordings *recordings)
{
	Recording **next = &recordings->open;

	while (*next != NULL)
	{
		Recording  *recording = *next;

		if (recording->is_in_use)
		{
			next = &recording->next;
			continue;
		}
		*next = recording->next;
		close_recording(recording);
	}
}

void
rowbranch_close_every_recording(void)
{
	for (RowbranchRecordings *recordings = rowbranch_recordings; recordings != NULL; recordings = recordings->outer)
		rowbranch_close_recordings(recordings);
}

void
rowbranch_fire_after_triggers(EState *estate)
{
	RowbranchRecordings recordings = {.lasting = estate->es_query_cxt,.rights_asked_for = estate->es_rteperminfos,.outer = rowbranch_recordings};

	rowbranch_recordings = &recordings;
	PG_TRY();
	{
		AfterTriggerEndQuery(estate);
		rowbranch_close_recordings(&recordings);
	}
	PG_FINALLY();
	{
		rowbranch_recordings = recordings.outer;
	}
	PG_END_TRY();
}

static void
record_superseded_version(Recording *recording, Relation source, HeapTuple superseded, bool was_absent)
{
	Relation	history = recording->history;
	ResultRelInfo *history_info = recording->history_info;
	TupleTableSlot *record = recording->record;
	TupleTableSlot *trailing = recording->trailing;
	FullTransactionId my_xid = GetTopFullTransactionId();
	FullTransactionId born_xid = FullTransactionIdFromEpochAndXid(0, 0);
	int64		born_seq = 0;
	FullTransactionId died_xid = my_xid;
	int64		died_seq = 0;
	int64		newest_seq_of_the_key = 0;
	bool		is_of_this_transaction = !was_absent && TransactionIdIsCurrentTransactionId(HeapTupleHeaderGetXmin(superseded->t_data));
	bool		is_own_version = is_of_this_transaction &&
		!rowbranch_this_transaction_enabled_after(RelationGetRelid(source), HeapTupleHeaderGetCmin(superseded->t_data));
	bool		overwrite_trailing = false;
	TU_UpdateIndexes update_indexes = TU_None;
	bool		is_null;

	CHECK_FOR_INTERRUPTS();
	rowbranch_note_a_write(RelationGetRelid(source));
	if (is_own_version && !rowbranch_this_transaction_pinned_after(0))
		return;
	if (find_trailing_record(recording, source, superseded))
	{
		FullTransactionId trailing_died_xid = DatumGetFullTransactionId(slot_getattr(trailing, COL_DIED_XID + 1, &is_null));
		int64		trailing_died_seq = DatumGetInt64(slot_getattr(trailing, COL_DIED_SEQ + 1, &is_null));
		bool		is_own_record = FullTransactionIdEquals(trailing_died_xid, my_xid);

		newest_seq_of_the_key = trailing_died_seq;

		if (is_own_record && !rowbranch_this_transaction_pinned_after(trailing_died_seq))
		{
			if (was_absent || is_of_this_transaction)
				return;
			born_xid = DatumGetFullTransactionId(slot_getattr(trailing, COL_BORN_XID + 1, &is_null));
			born_seq = DatumGetInt64(slot_getattr(trailing, COL_BORN_SEQ + 1, &is_null));
			died_seq = trailing_died_seq;
			overwrite_trailing = true;
		}
		else if (is_own_version && !is_own_record)
			return;
		else
		{
			born_xid = trailing_died_xid;
			born_seq = trailing_died_seq;
			overwrite_trailing = rowbranch_no_pin_can_need(DatumGetInt64(slot_getattr(trailing, COL_BORN_SEQ + 1, &is_null)));
			overwrite_trailing &= !is_being_deleted(trailing);
		}
	}
	else if (is_own_version)
		return;
	if (died_seq == 0)
		died_seq = rowbranch_seq_of_a_write(newest_seq_of_the_key, !overwrite_trailing);
	ExecClearTuple(record);
	record->tts_values[COL_BORN_XID] = FullTransactionIdGetDatum(born_xid);
	record->tts_values[COL_BORN_SEQ] = Int64GetDatum(born_seq);
	record->tts_values[COL_DIED_XID] = FullTransactionIdGetDatum(died_xid);
	record->tts_values[COL_DIED_SEQ] = Int64GetDatum(died_seq);
	record->tts_values[COL_ABSENT] = BoolGetDatum(was_absent);
	memset(record->tts_isnull, false, FIXED_COLUMNS * sizeof(bool));
	heap_deform_tuple(superseded, RelationGetDescr(source),
					  &record->tts_values[FIXED_COLUMNS], &record->tts_isnull[FIXED_COLUMNS]);
	for (int column = 0; column < RelationGetDescr(source)->natts; column++)
	{
		if (TupleDescAttr(RelationGetDescr(source), column)->attisdropped)
			record->tts_isnull[FIXED_COLUMNS + column] = true;
	}
	ExecStoreVirtualTuple(record);
	if (recording->copies_without_the_keys != NIL && !was_absent)
	{
		rowbranch_note_versions_without_keys(table_recorded_from(source), recording->copies_without_the_keys);
		recording->copies_without_the_keys = NIL;
	}
	if (overwrite_trailing)
	{
		bool		is_published = has_published_updates(history);

		overwrite_trailing = put_over(history, &trailing->tts_tid, is_published ? NULL : record, &update_indexes) && !is_published;
	}
	if (overwrite_trailing)
	{
		if (update_indexes != TU_None && history_info->ri_NumIndices > 0)
			ExecInsertIndexTuples(history_info, record, recording->estate, true, false, NULL, NIL,
								  update_indexes == TU_Summarizing);
	}
	else
	{
		simple_table_tuple_insert(history, record);
		if (history_info->ri_NumIndices > 0)
			ExecInsertIndexTuples(history_info, record, recording->estate, false, false, NULL, NIL, false);
	}
	ResetPerTupleExprContext(recording->estate);
}

static bool
is_being_deleted(TupleTableSlot *trailing)
{
	bool		is_copy;

	return (ExecFetchSlotHeapTuple(trailing, false, &is_copy)->t_data->t_infomask & HEAP_XMAX_INVALID) == 0;
}

static bool
put_over(Relation history, ItemPointer trailing, TupleTableSlot *record, TU_UpdateIndexes *update_indexes)
{
	TM_FailureData unused;
	LockTupleMode lock_mode;
	TM_Result	put = record == NULL ?
		table_tuple_delete(history, trailing, GetCurrentCommandId(true), GetActiveSnapshot(), InvalidSnapshot, true, &unused, false) :
		table_tuple_update(history, trailing, record, GetCurrentCommandId(true), GetActiveSnapshot(), InvalidSnapshot, true, &unused, &lock_mode, update_indexes);

	if (put != TM_Ok && put != TM_Deleted)
		elog(ERROR, "unexpected result %d for a record of \"%s\"", put, RelationGetRelationName(history));
	return put == TM_Ok;
}

bool
rowbranch_delete_record(Relation history, ItemPointer place, Snapshot now)
{
	TM_FailureData unused;

	return table_tuple_delete(history, place, GetCurrentCommandId(true), now, InvalidSnapshot, false, &unused, false) == TM_Ok;
}

static bool
is_a_history(Relation history)
{
	static const Oid types[FIXED_COLUMNS] = {XID8OID, INT8OID, XID8OID, INT8OID, BOOLOID};
	TupleDesc	columns = RelationGetDescr(history);
	bool		has_the_fixed_columns = true;

	for (int column = 0; has_the_fixed_columns && column < FIXED_COLUMNS; column++)
		has_the_fixed_columns = TupleDescAttr(columns, column)->atttypid == types[column];
	return has_the_fixed_columns;
}

static bool
has_columns_of(Relation history, Relation source)
{
	TupleDesc	history_columns = RelationGetDescr(history);
	TupleDesc	source_columns = RelationGetDescr(source);

	if (history_columns->natts != source_columns->natts + FIXED_COLUMNS)
		return false;
	for (int column = 0; column < source_columns->natts; column++)
	{
		if (TupleDescAttr(history_columns, column + FIXED_COLUMNS)->atttypid != TupleDescAttr(source_columns, column)->atttypid)
			return false;
	}
	return true;
}

static bool
find_trailing_record(Recording *recording, Relation source, HeapTuple source_tuple)
{
	TupleTableSlot *candidate = recording->candidate;
	MemoryContext caller_context = MemoryContextSwitchTo(recording->estate->es_query_cxt);
	int64		newest_died_seq = -1;

	for (int i = 0; i < recording->key_count; i++)
	{
		bool		is_null;

		recording->keys[i].sk_argument = heap_getattr(source_tuple, source_attnum_of(recording, i), RelationGetDescr(source), &is_null);
		if (is_null)
			refuse_key_column(source, i);
	}
	index_rescan(recording->lookup, recording->keys, recording->key_count, NULL, 0);
	while (index_getnext_slot(recording->lookup, ForwardScanDirection, candidate))
	{
		bool		is_null;
		int64		died_seq = DatumGetInt64(slot_getattr(candidate, COL_DIED_SEQ + 1, &is_null));

		if (died_seq > newest_died_seq)
		{
			newest_died_seq = died_seq;
			ExecCopySlot(recording->trailing, candidate);
			recording->trailing->tts_tid = candidate->tts_tid;
		}
		if (recording->is_in_order)
			break;
	}
	ExecClearTuple(candidate);
	index_rescan(recording->lookup, NULL, recording->key_count, NULL, 0);
#if PG_VERSION_NUM >= 190000
	table_index_fetch_end(recording->lookup->xs_heapfetch);
	recording->lookup->xs_heapfetch = table_index_fetch_begin(recording->history);
#endif
	MemoryContextSwitchTo(caller_context);
	return newest_died_seq >= 0;
}

static AttrNumber
source_attnum_of(Recording *recording, int key_column)
{
	return recording->key_index->rd_index->indkey.values[key_column] - FIXED_COLUMNS;
}

static int
key_columns_of(Relation key_index)
{
	int			last_column = IndexRelationGetNumberOfKeyAttributes(key_index) - 1;

	return key_index->rd_index->indkey.values[last_column] == COL_DIED_SEQ + 1 ? last_column : last_column + 1;
}

static bool
has_same_key(Recording *recording, Relation source, HeapTuple left, HeapTuple right)
{
	bool		is_same = true;
	int			i;

	for (i = 0; i < recording->key_count && is_same; i++)
	{
		AttrNumber	source_attnum = source_attnum_of(recording, i);
		Form_pg_attribute attribute = TupleDescAttr(RelationGetDescr(source), source_attnum - 1);
		bool		left_null;
		bool		right_null;
		Datum		left_value = heap_getattr(left, source_attnum, RelationGetDescr(source), &left_null);
		Datum		right_value = heap_getattr(right, source_attnum, RelationGetDescr(source), &right_null);

		is_same = !left_null && !right_null &&
			datum_image_eq(left_value, right_value, attribute->attbyval, attribute->attlen);
	}
	return is_same;
}

Datum
rowbranch_copy_rows(PG_FUNCTION_ARGS)
{
	Relation	layer_table;
	ResultRelInfo *layer_info = makeNode(ResultRelInfo);
	EState	   *estate = CreateExecutorState();
	TupleTableSlot *kept;
	TupleTableSlot *copied;
	int			settings_level = NewGUCNestLevel();
	Datum	   *places;
	int			place_count;
	BlockNumber blocks_ahead_of_the_copies;
	Oid			owner;
	int			security_context;
	Recording  *recording;

	rowbranch_only_the_extension_body("copy_rows");
	rowbranch_require_relation(PG_GETARG_OID(0));
	layer_table = table_open(PG_GETARG_OID(0), RowExclusiveLock);
	kept = table_slot_create(layer_table, NULL);
	copied = MakeSingleTupleTableSlot(RelationGetDescr(layer_table), &TTSOpsVirtual);
	rowbranch_require_storage_table(RelationGetRelid(layer_table), ANY_TABLE, FIRST_COLUMNS_OF_A_LAYER);
	if (!SearchSysCacheExists1(AUTHOID, PG_GETARG_DATUM(3)))
		ereport(ERROR,
				(errcode(ERRCODE_UNDEFINED_OBJECT),
				 errmsg("role with OID %u does not exist", PG_GETARG_OID(3))));
	deconstruct_array_builtin(PG_GETARG_ARRAYTYPE_P(1), TIDOID, &places, NULL, &place_count);
	InitResultRelInfo(layer_info, layer_table, 0, NULL, 0);
	GetUserIdAndSecContext(&owner, &security_context);
	SetUserIdAndSecContext(PG_GETARG_OID(3), security_context | SECURITY_LOCAL_USERID_CHANGE);
	(void) set_config_option("search_path", text_to_cstring(PG_GETARG_TEXT_PP(4)), PGC_USERSET, PGC_S_SESSION, GUC_ACTION_SAVE, true, 0, false);
	ExecOpenIndices(layer_info, false);
	if (rowbranch_has_the_rights_of_another_role())
		rowbranch_compute_indexes_under_a_safe_path(layer_info, estate);
	recording = open_recording(history_trigger_of(layer_table), layer_table, true);
	blocks_ahead_of_the_copies = RelationGetNumberOfBlocks(layer_table);
	for (int nth = 0; nth < place_count; nth++)
	{
		ItemPointer place = DatumGetItemPointer(places[nth]);

		if (!ItemPointerIsValid(place) || ItemPointerGetBlockNumber(place) >= blocks_ahead_of_the_copies ||
			!table_tuple_fetch_row_version(layer_table, place, SnapshotSelf, kept))
			ereport(ERROR,
					(errcode(ERRCODE_NO_DATA_FOUND),
					 errmsg("a row to copy is gone from \"%s\"", RelationGetRelationName(layer_table))));
		copy_row(recording, layer_info, estate, kept, copied, PG_GETARG_DATUM(2));
	}
	close_recording(recording);
	AtEOXact_GUC(false, settings_level);
	SetUserIdAndSecContext(owner, security_context);
	ExecCloseIndices(layer_info);
	ExecDropSingleTupleTableSlot(copied);
	ExecDropSingleTupleTableSlot(kept);
	FreeExecutorState(estate);
	table_close(layer_table, NoLock);
	PG_RETURN_VOID();
}

static void
copy_row(Recording *recording, ResultRelInfo *layer_info, EState *estate, TupleTableSlot *kept, TupleTableSlot *copied, Datum newer_layer)
{
	Relation	layer_table = layer_info->ri_RelationDesc;
	MemoryContext caller_context = MemoryContextSwitchTo(GetPerTupleMemoryContext(estate));
	bool		is_new_tuple;

	slot_getallattrs(kept);
	ExecClearTuple(copied);
	memcpy(copied->tts_values, kept->tts_values, RelationGetDescr(layer_table)->natts * sizeof(Datum));
	memcpy(copied->tts_isnull, kept->tts_isnull, RelationGetDescr(layer_table)->natts * sizeof(bool));
	copied->tts_values[get_attnum(RelationGetRelid(layer_table), "rb_layer") - 1] = newer_layer;
	ExecStoreVirtualTuple(copied);
	simple_table_tuple_insert(layer_table, copied);
	(void) ExecInsertIndexTuples(layer_info, copied, estate, false, false, NULL, NIL, false);
	record_superseded_version(recording, layer_table, ExecFetchSlotHeapTuple(copied, false, &is_new_tuple), true);
	MemoryContextSwitchTo(caller_context);
	ResetPerTupleExprContext(estate);
}

static Trigger *
history_trigger_of(Relation layer_table)
{
	TriggerDesc *triggers = layer_table->trigdesc;

	for (int nth = 0; triggers != NULL && nth < triggers->numtriggers; nth++)
	{
		if (strcmp(triggers->triggers[nth].tgname, "rowbranch_history") == 0)
			return &triggers->triggers[nth];
	}
	elog(ERROR, "\"%s\" has no trigger that records its history", RelationGetRelationName(layer_table));
}

Datum
rowbranch_refuse_rows_newer_than_the_snapshot(PG_FUNCTION_ARGS)
{
	Relation	classes;
	ScanKeyData in_the_storage;
	SysScanDesc scan;
	HeapTuple	class_tuple;

	rowbranch_only_the_extension_body("refuse_rows_newer_than_the_snapshot");
	if (!IsolationUsesXactSnapshot())
		PG_RETURN_VOID();
	classes = table_open(RelationRelationId, AccessShareLock);
	ScanKeyInit(&in_the_storage, Anum_pg_class_relnamespace, BTEqualStrategyNumber, F_OIDEQ, ObjectIdGetDatum(get_namespace_oid("rowbranch_storage", false)));
	scan = systable_beginscan(classes, InvalidOid, false, NULL, 1, &in_the_storage);
	while (HeapTupleIsValid(class_tuple = systable_getnext(scan)))
	{
		Form_pg_class class_form = (Form_pg_class) GETSTRUCT(class_tuple);

		if (class_form->relkind == RELKIND_RELATION && strncmp(NameStr(class_form->relname), "layer_", strlen("layer_")) == 0 &&
			holds_newer_rows(class_form->oid, PG_GETARG_DATUM(1)))
			ereport(ERROR,
					(errcode(ERRCODE_T_R_SERIALIZATION_FAILURE),
					 errmsg("could not serialize access to branch \"%s\" due to a concurrent write", text_to_cstring(PG_GETARG_TEXT_PP(0)))));
	}
	systable_endscan(scan);
	table_close(classes, AccessShareLock);
	PG_RETURN_VOID();
}

static bool
holds_newer_rows(Oid layer_table_oid, Datum layer_number)
{
	Relation	layer_table = try_table_open(layer_table_oid, AccessShareLock);
	Snapshot	latest;
	ScanKeyData of_the_layer;
	SysScanDesc scan;
	bool		has_found_one = false;

	if (layer_table == NULL)
		return false;
	latest = RegisterSnapshot(GetLatestSnapshot());
	ScanKeyInit(&of_the_layer, get_attnum(layer_table_oid, "rb_layer"), BTEqualStrategyNumber, F_INT4EQ, layer_number);
	scan = systable_beginscan(layer_table, RelationGetPrimaryKeyIndex(layer_table, false), true, latest, 1, &of_the_layer);
	while (!has_found_one && HeapTupleIsValid(systable_getnext(scan)))
		has_found_one = !table_tuple_satisfies_snapshot(layer_table, scan->slot, GetTransactionSnapshot());
	systable_endscan(scan);
	UnregisterSnapshot(latest);
	table_close(layer_table, AccessShareLock);
	return has_found_one;
}
