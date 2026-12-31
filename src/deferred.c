#include "postgres.h"

#include "access/genam.h"
#include "access/sysattr.h"
#include "access/table.h"
#include "access/tableam.h"
#include "access/xact.h"
#include "catalog/index.h"
#include "catalog/namespace.h"
#include "catalog/pg_collation_d.h"
#include "catalog/pg_index.h"
#include "catalog/pg_type_d.h"
#include "executor/executor.h"
#include "executor/spi.h"
#include "fmgr.h"
#include "miscadmin.h"
#include "nodes/makefuncs.h"
#include "nodes/nodeFuncs.h"
#include "nodes/pathnodes.h"
#include "optimizer/optimizer.h"
#include "storage/lmgr.h"
#include "utils/builtins.h"
#include "utils/fmgroids.h"
#include "utils/guc.h"
#include "utils/hsearch.h"
#include "utils/inval.h"
#include "utils/lsyscache.h"
#include "utils/memutils.h"
#include "utils/plancache.h"
#include "utils/rel.h"
#include "utils/rls.h"
#include "utils/snapmgr.h"

#include "rowbranch.h"

typedef struct QuestionAboutValues
{
	Oid			index_oid;
	Oid			copy_oid;
	Oid			refusal_oid;
	SPIPlanPtr	plan;
} QuestionAboutValues;

struct ValueWatched
{
	Oid			index_oid;
	Bitmapset  *columns;
	int			place_of_the_copy;
};

static HTAB *kept_questions = NULL;

static int	place_of_the_copy(ResultRelInfo *written, Oid copy_oid);
static bool is_changed(Relation table, Bitmapset *columns, TupleTableSlot *old_row, TupleTableSlot *new_row);
static bool is_written_by_this_transaction(TupleTableSlot *layer_row);
static bool holds_a_value_twice(Relation table, Oid index_oid, TupleTableSlot *new_row, bool refuses);
static void wait_for_the_others(Relation layer, Oid copy_oid, TupleTableSlot *layer_row);
static bool meets_another(Relation layer, Relation copy, IndexInfo *shape, EState *estate, TupleTableSlot *layer_row, TransactionId *other, ItemPointer held_at);
static bool is_same_value(IndexInfo *shape, Relation copy, Datum *values, Datum *held, bool *held_nulls);
static void refuse_the_value(QuestionAboutValues *question, HeapTuple found, TupleDesc columns);
static QuestionAboutValues *question_about(Relation table, Oid index_oid);
static bool is_for_now(SPIPlanPtr plan);
static void ask_for_the_question(QuestionAboutValues *question, Relation table);
static bool shows_the_index(Snapshot snapshot, Oid index_oid);
static SPIPlanPtr prepare_question(const char *text, Relation table, const char *path_of_the_caller, Oid running_role);
static void refuse_another_analysis(List *queries, void *unused);

ValueWatched *
rowbranch_watch_the_value(Relation table, Oid index_oid, ModifyTableState *writer)
{
	ValueWatched *watched = palloc0(sizeof(ValueWatched));
	Relation	held_by = index_open(index_oid, AccessShareLock);

	watched->index_oid = index_oid;
	for (int place = 0; place < held_by->rd_index->indnkeyatts; place++)
	{
		if (held_by->rd_index->indkey.values[place] != 0)
			watched->columns = bms_add_member(watched->columns, held_by->rd_index->indkey.values[place] - FirstLowInvalidHeapAttributeNumber);
	}
	pull_varattnos((Node *) RelationGetIndexExpressions(held_by), 1, &watched->columns);
	pull_varattnos((Node *) RelationGetIndexPredicate(held_by), 1, &watched->columns);
	index_close(held_by, AccessShareLock);
	watched->place_of_the_copy = place_of_the_copy(writer->resultRelInfo, question_about(table, index_oid)->copy_oid);
	return watched;
}

static int
place_of_the_copy(ResultRelInfo *written, Oid copy_oid)
{
	for (int place = 0; place < written->ri_NumIndices; place++)
	{
		if (written->ri_IndexRelationDescs[place] != NULL && RelationGetRelid(written->ri_IndexRelationDescs[place]) == copy_oid)
			return place;
	}
	return -1;
}

bool
rowbranch_is_asked_about_the_value(ValueWatched *watched, Relation table, ModifyTableState *writer, TupleTableSlot *old_row, TupleTableSlot *new_row)
{
	ExprContext *written_rows = GetPerTupleExprContext(writer->ps.state);
	ResultRelInfo *written = writer->resultRelInfo;
	int			place = watched->place_of_the_copy;
	TransactionId other;
	ItemPointerData held_at;

	if (old_row != NULL && !is_written_by_this_transaction(written_rows->ecxt_innertuple) && !is_changed(table, watched->columns, old_row, new_row))
		return false;
	if (place >= 0 && meets_another(written->ri_RelationDesc, written->ri_IndexRelationDescs[place], written->ri_IndexRelationInfo[place], writer->ps.state, written_rows->ecxt_outertuple, &other, &held_at))
		return true;
	return rowbranch_statement.writes == KEYS_ARE_MOVED || holds_a_value_twice(table, watched->index_oid, new_row, false);
}

static bool
is_changed(Relation table, Bitmapset *columns, TupleTableSlot *old_row, TupleTableSlot *new_row)
{
	for (int member = -1; (member = bms_next_member(columns, member)) >= 0;)
	{
		AttrNumber	attno = member + FirstLowInvalidHeapAttributeNumber;
		bool		was_null;
		bool		is_null;
		Datum		old_value = slot_getattr(old_row, attno, &was_null);
		Datum		new_value = slot_getattr(new_row, attno, &is_null);

		if (was_null != is_null || (!is_null && !rowbranch_is_same_value(old_value, new_value, TupleDescAttr(RelationGetDescr(table), attno - 1))))
			return true;
	}
	return false;
}

static bool
is_written_by_this_transaction(TupleTableSlot *layer_row)
{
	bool		is_null;

	return TransactionIdIsCurrentTransactionId(DatumGetTransactionId(slot_getsysattr(layer_row, MinTransactionIdAttributeNumber, &is_null)));
}

void
rowbranch_ask_about_the_value(RowbranchRowEvent *event, Oid index_oid)
{
	if (event->is_of_a_layer_left_behind || !table_tuple_satisfies_snapshot(event->layer, event->new_layer_row, SnapshotSelf))
		return;
	rowbranch_refuse_code_without_a_path(RelationGetRelid(event->table));
	wait_for_the_others(event->layer, question_about(event->table, index_oid)->copy_oid, event->new_layer_row);
	(void) holds_a_value_twice(event->table, index_oid, event->new_row, true);
}

static bool
holds_a_value_twice(Relation table, Oid index_oid, TupleTableSlot *new_row, bool refuses)
{
	int			settings_of_the_caller = rowbranch_has_the_rights_of_another_role() ? rowbranch_enter_a_safe_path() : NewGUCNestLevel();
	QuestionAboutValues *question = question_about(table, index_oid);
	Datum		row = ExecFetchSlotHeapTupleDatum(new_row);
	bool		is_held;

	SPI_connect();
	if (SPI_execute_snapshot(question->plan, &row, NULL, GetLatestSnapshot(), InvalidSnapshot, false, false, 1) != SPI_OK_SELECT)
		elog(ERROR, "could not ask about the values of index \"%s\"", get_rel_name(index_oid));
	is_held = SPI_processed > 0;
	if (is_held && refuses)
		refuse_the_value(question, SPI_tuptable->vals[0], SPI_tuptable->tupdesc);
	SPI_finish();
	AtEOXact_GUC(false, settings_of_the_caller);
	return is_held;
}

static void
wait_for_the_others(Relation layer, Oid copy_oid, TupleTableSlot *layer_row)
{
	Relation	copy = index_open(copy_oid, AccessShareLock);
	EState	   *estate = CreateExecutorState();
	IndexInfo  *shape = rowbranch_has_the_rights_of_another_role() ? rowbranch_shape_under_a_safe_path(copy, estate) : BuildIndexInfo(copy);
	ItemPointerData held_at;
	TransactionId other;

	while (meets_another(layer, copy, shape, estate, layer_row, &other, &held_at) && TransactionIdIsValid(other))
		XactLockTableWait(other, layer, &held_at, XLTW_RecheckExclusionConstr);
	FreeExecutorState(estate);
	index_close(copy, NoLock);
}

static bool
meets_another(Relation layer, Relation copy, IndexInfo *shape, EState *estate, TupleTableSlot *layer_row, TransactionId *other, ItemPointer held_at)
{
	ExprContext *row_read = GetPerTupleExprContext(estate);
	TupleTableSlot *row_read_before = row_read->ecxt_scantuple;
	int			key_count = shape->ii_NumIndexKeyAttrs;
	Datum		values[INDEX_MAX_KEYS];
	bool		nulls[INDEX_MAX_KEYS];
	ScanKeyData same_value[INDEX_MAX_KEYS];
	SnapshotData dirty;
	TupleTableSlot *held;
	IndexScanDesc scan;
	bool		has_met = false;

	*other = InvalidTransactionId;
	row_read->ecxt_scantuple = layer_row;
	if (shape->ii_PredicateState == NULL)
		shape->ii_PredicateState = ExecPrepareQual(shape->ii_Predicate, estate);
	if (!ExecQual(shape->ii_PredicateState, row_read))
	{
		row_read->ecxt_scantuple = row_read_before;
		return false;
	}
	FormIndexDatum(shape, layer_row, estate, values, nulls);
	for (int place = 0; place < key_count; place++)
	{
		if (nulls[place])
		{
			row_read->ecxt_scantuple = row_read_before;
			return false;
		}
		ScanKeyEntryInitialize(&same_value[place], 0, place + 1, shape->ii_ExclusionStrats[place], InvalidOid,
							   copy->rd_indcollation[place], shape->ii_ExclusionProcs[place], values[place]);
	}
	InitDirtySnapshot(dirty);
	held = table_slot_create(layer, NULL);
	row_read->ecxt_scantuple = held;
	scan = index_beginscan(layer, copy, &dirty, NULL, key_count, 0);
	index_rescan(scan, same_value, key_count, NULL, 0);
	while (!TransactionIdIsValid(*other) && index_getnext_slot(scan, ForwardScanDirection, held))
	{
		Datum		held_values[INDEX_MAX_KEYS];
		bool		held_nulls[INDEX_MAX_KEYS];

		if (ItemPointerEquals(&held->tts_tid, &layer_row->tts_tid))
			continue;
		FormIndexDatum(shape, held, estate, held_values, held_nulls);
		if (scan->xs_recheck && !is_same_value(shape, copy, values, held_values, held_nulls))
			continue;
		has_met = true;
		*other = TransactionIdIsValid(dirty.xmin) ? dirty.xmin : dirty.xmax;
		*held_at = held->tts_tid;
	}
	index_endscan(scan);
	row_read->ecxt_scantuple = row_read_before;
	ExecDropSingleTupleTableSlot(held);
	return has_met;
}

static bool
is_same_value(IndexInfo *shape, Relation copy, Datum *values, Datum *held, bool *held_nulls)
{
	for (int place = 0; place < shape->ii_NumIndexKeyAttrs; place++)
	{
		if (held_nulls[place] || !DatumGetBool(OidFunctionCall2Coll(shape->ii_ExclusionProcs[place], copy->rd_indcollation[place], held[place], values[place])))
			return false;
	}
	return true;
}

static void
refuse_the_value(QuestionAboutValues *question, HeapTuple found, TupleDesc columns)
{
	LOCAL_FCINFO(refusal, 4);
	FmgrInfo	function;

	fmgr_info(question->refusal_oid, &function);
	InitFunctionCallInfoData(*refusal, &function, 4, DEFAULT_COLLATION_OID, NULL, NULL);
	refusal->args[0].value = ObjectIdGetDatum(question->index_oid);
	refusal->args[0].isnull = false;
	for (int nth = 1; nth <= 3; nth++)
		refusal->args[nth].value = SPI_getbinval(found, columns, nth, &refusal->args[nth].isnull);
	(void) FunctionCallInvoke(refusal);
}

static QuestionAboutValues *
question_about(Relation table, Oid index_oid)
{
	QuestionAboutValues *question;
	bool		is_kept;

	if (kept_questions == NULL)
	{
		HASHCTL		shape = {.keysize = sizeof(Oid),.entrysize = sizeof(QuestionAboutValues)};

		kept_questions = hash_create("pg_rowbranch questions about values", 32, &shape, HASH_ELEM | HASH_BLOBS);
	}
	question = hash_search(kept_questions, &index_oid, HASH_ENTER, &is_kept);
	if (!is_kept)
		question->plan = NULL;
	AcceptInvalidationMessages();
	if (question->plan != NULL && !is_for_now(question->plan))
	{
		SPIPlanPtr	outdated = question->plan;

		question->plan = NULL;
		SPI_freeplan(outdated);
	}
	if (question->plan == NULL)
		ask_for_the_question(question, table);
	return question;
}

static bool
is_for_now(SPIPlanPtr plan)
{
	CachedPlanSource *source = linitial(SPI_plan_get_plan_sources(plan));

	return SPI_plan_is_valid(plan) && SearchPathMatchesCurrentEnvironment(source->search_path) &&
		(!source->dependsOnRLS || (source->rewriteRoleId == GetUserId() && source->rewriteRowSecurity == row_security));
}

static void
ask_for_the_question(QuestionAboutValues *question, Relation table)
{
	Oid			index_type[] = {REGCLASSOID};
	Datum		index[] = {ObjectIdGetDatum(question->index_oid)};
	char	   *path_of_the_caller = pstrdup(namespace_search_path);
	int			settings_level = NewGUCNestLevel();
	Oid			running_role;
	int			security_context;

	GetUserIdAndSecContext(&running_role, &security_context);
	SetUserIdAndSecContext(rowbranch_owner_of_the_extension_schema(), security_context | SECURITY_LOCAL_USERID_CHANGE);
	(void) set_config_option("search_path", "pg_catalog, pg_temp", PGC_USERSET, PGC_S_SESSION, GUC_ACTION_SAVE, true, 0, false);
	PG_TRY();
	{
		bool		is_null;

		if (!shows_the_index(GetActiveSnapshot(), question->index_oid))
			ereport(ERROR,
					(errcode(ERRCODE_T_R_SERIALIZATION_FAILURE),
					 errmsg("could not serialize access to \"%s\" due to a concurrent ALTER TABLE", RelationGetRelationName(table))));
		SPI_connect();
		PushActiveSnapshot(GetLatestSnapshot());
		if (SPI_execute_with_args("SELECT * FROM rowbranch.question_about_a_value($1)", 1, index_type, index, NULL, true, 1) != SPI_OK_SELECT || SPI_processed != 1)
			elog(ERROR, "could not make the question about the values of index %u", question->index_oid);
		PopActiveSnapshot();
		question->copy_oid = DatumGetObjectId(SPI_getbinval(SPI_tuptable->vals[0], SPI_tuptable->tupdesc, 2, &is_null));
		question->refusal_oid = DatumGetObjectId(SPI_getbinval(SPI_tuptable->vals[0], SPI_tuptable->tupdesc, 3, &is_null));
		question->plan = prepare_question(SPI_getvalue(SPI_tuptable->vals[0], SPI_tuptable->tupdesc, 1), table, path_of_the_caller, running_role);
		SPI_finish();
	}
	PG_FINALLY();
	{
		SetUserIdAndSecContext(running_role, security_context);
	}
	PG_END_TRY();
	AtEOXact_GUC(true, settings_level);
}

static bool
shows_the_index(Snapshot snapshot, Oid index_oid)
{
	Relation	indexes = table_open(IndexRelationId, AccessShareLock);
	ScanKeyData of_the_index;
	SysScanDesc scan;
	bool		is_shown;

	ScanKeyInit(&of_the_index, Anum_pg_index_indexrelid, BTEqualStrategyNumber, F_OIDEQ, ObjectIdGetDatum(index_oid));
	scan = systable_beginscan(indexes, IndexRelidIndexId, true, snapshot, 1, &of_the_index);
	is_shown = HeapTupleIsValid(systable_getnext(scan));
	systable_endscan(scan);
	table_close(indexes, AccessShareLock);
	return is_shown;
}

static SPIPlanPtr
prepare_question(const char *text, Relation table, const char *path_of_the_caller, Oid running_role)
{
	Oid			row_type = table->rd_rel->reltype;
	SPIPlanPtr	prepared;

	rowbranch_mark_next_statement_own(true, path_of_the_caller, running_role, READS_PAST_RIGHTS);
	PG_TRY();
	{
		prepared = SPI_prepare(text, 1, &row_type);
	}
	PG_FINALLY();
	{
		rowbranch_mark_next_statement_own(false, NULL, InvalidOid, READS_AS_THE_ROLE);
	}
	PG_END_TRY();
	if (prepared == NULL || SPI_keepplan(prepared) != 0)
		elog(ERROR, "could not prepare the question about the values of \"%s\"", RelationGetRelationName(table));
	SetPostRewriteHook(linitial(SPI_plan_get_plan_sources(prepared)), refuse_another_analysis, NULL);
	return prepared;
}

static void
refuse_another_analysis(List *queries, void *unused)
{
	ereport(ERROR,
			(errcode(ERRCODE_T_R_SERIALIZATION_FAILURE),
			 errmsg("a branch or a table changed while a deferrable constraint was checked"),
			 errhint("Run the transaction again.")));
}
