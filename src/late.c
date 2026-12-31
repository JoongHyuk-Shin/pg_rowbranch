#include "postgres.h"

#include "access/amapi.h"
#include "access/genam.h"
#include "access/itup.h"
#include "access/table.h"
#include "access/tableam.h"
#include "catalog/index.h"
#include "executor/executor.h"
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
	struct IndexAmRoutine *methods_of_the_index;
	Relation	index;
	Relation	table;
	List	   *entries_that_met_another;
	UniqueIndexesAskedLate *late;
} LateIndex;

static UniqueIndexesAskedLate *asked_late = NULL;
static UniqueIndexesAskedLate *left_to_the_end = NULL;

static void add_indexes_of(Relation table);
static void forget_what_was_left(void *unused);
static bool put_without_the_answer(Relation index, Datum *values, bool *isnull, ItemPointer row, Relation table,
								   IndexUniqueCheck check, bool index_unchanged, struct IndexInfo *index_info);
static void ask_again(LateIndex *late);
static bool is_row_still_there(Relation table, ItemPointerData place, TupleTableSlot *row);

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

		if (!index->rd_index->indisunique || index->rd_index->indisexclusion ||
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

	if (is_asked_late && !is_alone)
	{
		MemoryContext caller_context = MemoryContextSwitchTo(late->late->estate->es_query_cxt);
		IndexTuple	entry = index_form_tuple(RelationGetDescr(index), values, isnull);

		entry->t_tid = *row;
		late->entries_that_met_another = lappend(late->entries_that_met_another, entry);
		MemoryContextSwitchTo(caller_context);
		late->late->has_entries_to_ask_about = true;
		rowbranch_note_that_values_met();
	}
	return is_asked_late || is_alone;
}

static void
ask_again(LateIndex *late)
{
	TupleTableSlot *row = table_slot_create(late->table, NULL);
	IndexInfo  *index_info = BuildIndexInfo(late->index);
	ListCell   *cell;

	foreach(cell, late->entries_that_met_another)
	{
		IndexTuple	entry = lfirst(cell);
		Datum		values[INDEX_MAX_KEYS];
		bool		isnull[INDEX_MAX_KEYS];

		if (!is_row_still_there(late->table, entry->t_tid, row))
			continue;
		index_deform_tuple(entry, RelationGetDescr(late->index), values, isnull);
		index_insert(late->index, values, isnull, &entry->t_tid, late->table, UNIQUE_CHECK_EXISTING, false, index_info);
	}
	ExecDropSingleTupleTableSlot(row);
}

static bool
is_row_still_there(Relation table, ItemPointerData place, TupleTableSlot *row)
{
	IndexFetchTableData *fetch = table_index_fetch_begin(table);
	bool		call_again = false;
	bool		is_there = table_index_fetch_tuple(fetch, &place, SnapshotSelf, row, &call_again, NULL);

	ExecClearTuple(row);
	table_index_fetch_end(fetch);
	return is_there;
}
