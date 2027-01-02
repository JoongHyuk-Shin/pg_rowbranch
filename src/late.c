#include "postgres.h"

#include "access/amapi.h"
#include "access/genam.h"
#include "access/htup_details.h"
#include "access/table.h"
#include "access/tableam.h"
#include "catalog/index.h"
#include "executor/executor.h"
#include "nodes/nodeFuncs.h"
#include "utils/memutils.h"
#include "utils/rel.h"
#include "utils/relcache.h"
#include "utils/snapmgr.h"

#include "rowbranch.h"

struct UniqueIndexesAskedLate
{
	EState	   *estate;
	ResourceOwner owner;
	List	   *indexes;
	bool		has_entries_to_ask_about;
	UniqueIndexesAskedLate *of_the_caller;
	MemoryContextCallback at_the_end;
};

typedef struct LateIndex
{
	IndexAmRoutine methods;
	SINCE_19(const) struct IndexAmRoutine *methods_of_the_index;
	Relation	index;
	Relation	table;
	TupleDesc	columns_given;
	EState	   *estate;
	ResultRelInfo *asked;
	TupleTableSlot *row;
	List	   *entries_that_met_another;
	UniqueIndexesAskedLate *late;
} LateIndex;

static UniqueIndexesAskedLate *asked_late = NULL;
static UniqueIndexesAskedLate *left_to_the_end = NULL;

static void add_indexes_of(Relation table);
static void forget_what_was_left(void *unused);
static bool put_without_the_answer(Relation index, Datum *values, bool *isnull, ItemPointer row, Relation table,
								   IndexUniqueCheck check, bool index_unchanged, struct IndexInfo *index_info);
static bool meets_another(LateIndex *late, ItemPointer place);
static void prepare_to_ask(LateIndex *late);
static void keep_the_entry(LateIndex *late, Datum *values, bool *isnull, ItemPointer row, IndexInfo *index_info);
static TupleDesc columns_given_to(IndexInfo *index_info, Relation table);
static void ask_again(LateIndex *late);
static bool is_row_still_there(Relation table, ItemPointer place, TupleTableSlot *row);

UniqueIndexesAskedLate *
rowbranch_ask_unique_indexes_late(EState *estate, bool goes_on)
{
	bool		is_an_action = (estate->es_top_eflags & EXEC_FLAG_SKIP_TRIGGERS) != 0;
	UniqueIndexesAskedLate *late = left_to_the_end;
	ListCell   *cell;

	if (!rowbranch_statement.is_part_of_a_merge || (is_an_action && asked_late == NULL) || (goes_on && (late == NULL || late->estate != estate)))
		return NULL;
	if (!goes_on && !is_an_action)
	{
		late = MemoryContextAllocZero(estate->es_query_cxt, sizeof(UniqueIndexesAskedLate));
		late->estate = estate;
		late->owner = CurrentResourceOwner;
	}
	if (!is_an_action)
	{
		late->of_the_caller = asked_late;
		asked_late = late;
		foreach(cell, late->indexes)
			((LateIndex *) lfirst(cell))->index->rd_indam = &((LateIndex *) lfirst(cell))->methods;
	}
	foreach(cell, estate->es_opened_result_relations)
		add_indexes_of(((ResultRelInfo *) lfirst(cell))->ri_RelationDesc);
	return is_an_action ? NULL : late;
}

static void
add_indexes_of(Relation table)
{
	MemoryContext caller_context = MemoryContextSwitchTo(asked_late->estate->es_query_cxt);
	ResourceOwner caller_owner = CurrentResourceOwner;
	List	   *indexes = RelationGetIndexList(table);
	ListCell   *cell;

	CurrentResourceOwner = asked_late->owner;
	foreach(cell, indexes)
	{
		Relation	index = index_open(lfirst_oid(cell), RowExclusiveLock);
		LateIndex  *late;

		if (!(index->rd_index->indisexclusion ? index->rd_index->indimmediate : index->rd_index->indisunique) ||
			index->rd_indam->aminsert == put_without_the_answer)
		{
			index_close(index, NoLock);
			continue;
		}
		late = palloc0(sizeof(LateIndex));
		late->methods = *index->rd_indam;
		late->methods.aminsert = put_without_the_answer;
		late->methods_of_the_index = index->rd_indam;
		late->index = index;
		late->table = table_open(RelationGetRelid(table), RowExclusiveLock);
		late->late = asked_late;
		index->rd_indam = &late->methods;
		asked_late->indexes = lappend(asked_late->indexes, late);
	}
	CurrentResourceOwner = caller_owner;
	MemoryContextSwitchTo(caller_context);
}

void
rowbranch_ask_unique_indexes_at_once(UniqueIndexesAskedLate *late)
{
	ListCell   *cell;

	if (late == NULL || asked_late != late)
		return;
	asked_late = late->of_the_caller;
	foreach(cell, late->indexes)
		((LateIndex *) lfirst(cell))->index->rd_indam = ((LateIndex *) lfirst(cell))->methods_of_the_index;
}

void
rowbranch_leave_unique_indexes_to_the_end(UniqueIndexesAskedLate *late)
{
	if (late == NULL)
		return;
	rowbranch_ask_unique_indexes_at_once(late);
	if (!late->has_entries_to_ask_about)
	{
		rowbranch_ask_unique_indexes_again(late);
		return;
	}
	late->at_the_end.func = forget_what_was_left;
	MemoryContextRegisterResetCallback(late->estate->es_query_cxt, &late->at_the_end);
	left_to_the_end = late;
}

static void
forget_what_was_left(void *unused)
{
	left_to_the_end = NULL;
}

void
rowbranch_ask_unique_indexes_again(UniqueIndexesAskedLate *late)
{
	ListCell   *cell;

	if (late == NULL)
		return;
	left_to_the_end = NULL;
	rowbranch_ask_unique_indexes_at_once(late);
	foreach(cell, late->indexes)
	{
		LateIndex  *late_index = lfirst(cell);

		if (late_index->entries_that_met_another != NIL)
			ask_again(late_index);
		index_close(late_index->index, NoLock);
		table_close(late_index->table, NoLock);
	}
}

static bool
put_without_the_answer(Relation index, Datum *values, bool *isnull, ItemPointer row, Relation table,
					   IndexUniqueCheck check, bool index_unchanged, struct IndexInfo *index_info)
{
	LateIndex  *late = (LateIndex *) index->rd_indam;
	bool		is_asked_late = check == UNIQUE_CHECK_YES && rowbranch_statement.is_part_of_a_merge;
	bool		is_alone = late->methods_of_the_index->aminsert(index, values, isnull, row, table, is_asked_late ? UNIQUE_CHECK_PARTIAL : check,
																index_unchanged, index_info);

	if (index->rd_index->indisexclusion && rowbranch_statement.is_part_of_a_merge)
	{
		index_info->ii_ExclusionOps = NULL;
		if (meets_another(late, row))
			keep_the_entry(late, values, isnull, row, index_info);
	}
	else if (is_asked_late && !is_alone)
	{
		keep_the_entry(late, values, isnull, row, index_info);
		rowbranch_note_that_values_met();
	}
	return is_asked_late || is_alone;
}

static bool
meets_another(LateIndex *late, ItemPointer place)
{
	ItemPointerData other;
	bool		is_met;

	if (late->asked == NULL)
		prepare_to_ask(late);
	if (!table_tuple_fetch_row_version(late->table, place, SnapshotAny, late->row))
		elog(ERROR, "could not read the row that a merge wrote to \"%s\"", RelationGetRelationName(late->table));
	is_met = !ExecCheckIndexConstraints(late->asked, late->row, late->estate, &other, place, NIL);
	ExecClearTuple(late->row);
	ResetPerTupleExprContext(late->estate);
	return is_met;
}

static void
prepare_to_ask(LateIndex *late)
{
	MemoryContext caller_context = MemoryContextSwitchTo(late->late->estate->es_query_cxt);
	IndexInfo **index_info = palloc(sizeof(IndexInfo *));

	*index_info = BuildIndexInfo(late->index);
	late->estate = CreateExecutorState();
	late->row = MakeSingleTupleTableSlot(CreateTupleDescCopy(RelationGetDescr(late->table)), table_slot_callbacks(late->table));
	late->asked = makeNode(ResultRelInfo);
	late->asked->ri_RelationDesc = late->table;
	late->asked->ri_NumIndices = 1;
	late->asked->ri_IndexRelationDescs = &late->index;
	late->asked->ri_IndexRelationInfo = index_info;
	MemoryContextSwitchTo(caller_context);
}

static void
keep_the_entry(LateIndex *late, Datum *values, bool *isnull, ItemPointer row, IndexInfo *index_info)
{
	MemoryContext caller_context = MemoryContextSwitchTo(late->late->estate->es_query_cxt);
	HeapTuple	entry;

	if (late->columns_given == NULL)
		late->columns_given = columns_given_to(index_info, late->table);
	entry = heap_form_tuple(late->columns_given, values, isnull);
	entry->t_self = *row;
	late->entries_that_met_another = lappend(late->entries_that_met_another, entry);
	late->late->has_entries_to_ask_about = true;
	MemoryContextSwitchTo(caller_context);
}

static TupleDesc
columns_given_to(IndexInfo *index_info, Relation table)
{
	TupleDesc	columns = CreateTemplateTupleDesc(index_info->ii_NumIndexAttrs);
	ListCell   *expression = list_head(index_info->ii_Expressions);

	for (int nth = 0; nth < index_info->ii_NumIndexAttrs; nth++)
	{
		AttrNumber	attno = index_info->ii_IndexAttrNumbers[nth];

		if (attno != 0)
			TupleDescInitEntry(columns, nth + 1, NULL, TupleDescAttr(RelationGetDescr(table), attno - 1)->atttypid, -1, 0);
		else
		{
			TupleDescInitEntry(columns, nth + 1, NULL, exprType(lfirst(expression)), -1, 0);
			expression = lnext(index_info->ii_Expressions, expression);
		}
	}
	TupleDescFinalize(columns);
	return columns;
}

static void
ask_again(LateIndex *late)
{
	TupleTableSlot *row = table_slot_create(late->table, NULL);
	IndexInfo  *index_info = BuildIndexInfo(late->index);
	ListCell   *cell;

	foreach(cell, late->entries_that_met_another)
	{
		HeapTuple	entry = lfirst(cell);
		ItemPointerData place_now = entry->t_self;
		Datum		values[INDEX_MAX_KEYS];
		bool		isnull[INDEX_MAX_KEYS];

		if (!is_row_still_there(late->table, &place_now, row))
			continue;
		heap_deform_tuple(entry, late->columns_given, values, isnull);
		if (index_info->ii_ExclusionOps != NULL)
			check_exclusion_constraint(late->table, late->index, index_info, &place_now, values, isnull, late->late->estate, false);
		else
			index_insert(late->index, values, isnull, &entry->t_self, late->table, UNIQUE_CHECK_EXISTING, false, index_info);
	}
	ExecDropSingleTupleTableSlot(row);
}

static bool
is_row_still_there(Relation table, ItemPointer place, TupleTableSlot *row)
{
	IndexFetchTableData *fetch = table_index_fetch_begin(table);
	bool		call_again = false;
	bool		is_there = table_index_fetch_tuple(fetch, place, SnapshotSelf, row, &call_again, NULL);

	ExecClearTuple(row);
	table_index_fetch_end(fetch);
	return is_there;
}
