#include "postgres.h"

#include "access/xact.h"
#include "executor/executor.h"
#include "executor/instrument.h"
#include "nodes/execnodes.h"
#include "nodes/plannodes.h"
#include "optimizer/optimizer.h"
#include "parser/parsetree.h"
#include "storage/proc.h"
#include "tcop/dest.h"
#include "utils/elog.h"
#include "utils/lsyscache.h"
#include "utils/memutils.h"
#include "utils/resowner.h"

#include "fast_insert.h"
#include "writes.h"

#define SUBTRANSACTIONS_LEFT_TO_CALLER (PGPROC_MAX_CACHED_SUBXIDS / 2)

static ExecutorRun_hook_type prev_executor_run_hook = NULL;

static void run_inherited_insert(QueryDesc *queryDesc, ScanDirection direction, uint64 count);
static bool is_split_insert(QueryDesc *queryDesc);
static bool has_subtransaction_room(void);
static bool is_inserted_without_conflict_clause(QueryDesc *queryDesc);
static PlannedStmt *without_conflict_clause(PlannedStmt *stmt);
static bool is_data_unique_violation(ErrorData *edata, PlannedStmt *stmt);
static void mark_done(QueryDesc *queryDesc);

void
rowbranch_fast_insert_init(void)
{
	prev_executor_run_hook = ExecutorRun_hook;
	ExecutorRun_hook = run_inherited_insert;
}

static void
run_inherited_insert(QueryDesc *queryDesc, ScanDirection direction, uint64 count)
{
	if (count == 0 && ScanDirectionIsForward(direction) && is_split_insert(queryDesc) && has_subtransaction_room() &&
		is_inserted_without_conflict_clause(queryDesc))
		return;
	if (prev_executor_run_hook)
		prev_executor_run_hook(queryDesc, direction, count);
	else
		standard_ExecutorRun(queryDesc, direction, count);
}

static bool
is_split_insert(QueryDesc *queryDesc)
{
	PlannedStmt *stmt = queryDesc->plannedstmt;
	ModifyTable *insert;
	const char *marker;
	Oid			relid;

	if (queryDesc->instrument_options != 0 || queryDesc->estate == NULL || queryDesc->planstate == NULL ||
		!IsA(queryDesc->planstate, ModifyTableState) || ((ModifyTableState *) queryDesc->planstate)->mt_done ||
		stmt == NULL || !IsA(stmt->planTree, ModifyTable))
		return false;
	insert = (ModifyTable *) stmt->planTree;
	if (insert->operation != CMD_INSERT || insert->onConflictAction != ONCONFLICT_UPDATE ||
		list_length(insert->resultRelations) != 1 || insert->returningLists != NIL)
		return false;
	marker = rowbranch_rewritten_marker(stmt);
	if (marker == NULL || strcmp(marker, UPDATE_MARKER) != 0)
		return false;
	if (contain_volatile_functions((Node *) insert->onConflictSet) || contain_volatile_functions(insert->onConflictWhere))
		return false;
	relid = rt_fetch(linitial_int(insert->resultRelations), stmt->rtable)->relid;
	foreach_ptr(Plan, plan, stmt->subplans)
	{
		ModifyTable *own = (ModifyTable *) plan;

		if (plan != NULL && IsA(plan, ModifyTable) && own->operation == CMD_UPDATE && list_length(own->resultRelations) == 1 &&
			rt_fetch(linitial_int(own->resultRelations), stmt->rtable)->relid == relid)
			return true;
	}
	return false;
}

static bool
has_subtransaction_room(void)
{
	return !MyProc->subxidStatus.overflowed &&
		MyProc->subxidStatus.count < PGPROC_MAX_CACHED_SUBXIDS - SUBTRANSACTIONS_LEFT_TO_CALLER;
}

static bool
is_inserted_without_conflict_clause(QueryDesc *queryDesc)
{
	MemoryContext oldcontext = CurrentMemoryContext;
	ResourceOwner oldowner = CurrentResourceOwner;
	EState	   *estate = queryDesc->estate;
	uint64		processed = estate->es_processed;
	PlannedStmt *fast = without_conflict_clause(queryDesc->plannedstmt);
	bool		is_done = false;

	if (queryDesc->totaltime)
		InstrStartNode(queryDesc->totaltime);
	BeginInternalSubTransaction(NULL);
	MemoryContextSwitchTo(oldcontext);
	PG_TRY();
	{
		QueryDesc  *attempt = CreateQueryDesc(fast, queryDesc->sourceText, queryDesc->snapshot, queryDesc->crosscheck_snapshot,
											  None_Receiver, queryDesc->params, queryDesc->queryEnv, 0);

		standard_ExecutorStart(attempt, estate->es_top_eflags);
		standard_ExecutorRun(attempt, ForwardScanDirection, 0);
		standard_ExecutorFinish(attempt);
		estate->es_processed += attempt->estate->es_processed;
		standard_ExecutorEnd(attempt);
		FreeQueryDesc(attempt);
		ReleaseCurrentSubTransaction();
		MemoryContextSwitchTo(oldcontext);
		CurrentResourceOwner = oldowner;
		is_done = true;
	}
	PG_CATCH();
	{
		ErrorData  *edata;

		MemoryContextSwitchTo(oldcontext);
		edata = CopyErrorData();
		FlushErrorState();
		RollbackAndReleaseCurrentSubTransaction();
		MemoryContextSwitchTo(oldcontext);
		CurrentResourceOwner = oldowner;
		if (!is_data_unique_violation(edata, queryDesc->plannedstmt))
			ReThrowError(edata);
		estate->es_processed = processed;
		elog(DEBUG1, "rowbranch: the insert of inherited rows met a unique row of its layer; it runs again with ON CONFLICT");
	}
	PG_END_TRY();
	if (queryDesc->totaltime)
		InstrStopNode(queryDesc->totaltime, is_done ? estate->es_processed : 0);
	if (is_done)
	{
		mark_done(queryDesc);
		estate->es_total_processed += estate->es_processed;
		elog(DEBUG1, "rowbranch: inherited rows inserted without ON CONFLICT");
	}
	return is_done;
}

static PlannedStmt *
without_conflict_clause(PlannedStmt *stmt)
{
	PlannedStmt *copy = copyObject(stmt);
	ModifyTable *insert = (ModifyTable *) copy->planTree;

	insert->onConflictAction = ONCONFLICT_NONE;
	insert->arbiterIndexes = NIL;
	insert->onConflictSet = NIL;
	insert->onConflictCols = NIL;
	insert->onConflictWhere = NULL;
	insert->exclRelRTI = 0;
	insert->exclRelTlist = NIL;
	return copy;
}

static bool
is_data_unique_violation(ErrorData *edata, PlannedStmt *stmt)
{
	ModifyTable *insert = (ModifyTable *) stmt->planTree;
	Oid			relid = rt_fetch(linitial_int(insert->resultRelations), stmt->rtable)->relid;
	char	   *table = get_rel_name(relid);
	char	   *schema = get_namespace_name(get_rel_namespace(relid));

	return edata->sqlerrcode == ERRCODE_UNIQUE_VIOLATION && edata->schema_name != NULL && edata->table_name != NULL &&
		table != NULL && schema != NULL && strcmp(edata->schema_name, schema) == 0 && strcmp(edata->table_name, table) == 0;
}

static void
mark_done(QueryDesc *queryDesc)
{
	((ModifyTableState *) queryDesc->planstate)->mt_done = true;
	foreach_ptr(PlanState, aux, queryDesc->estate->es_auxmodifytables)
		if (IsA(aux, ModifyTableState))
			((ModifyTableState *) aux)->mt_done = true;
}
