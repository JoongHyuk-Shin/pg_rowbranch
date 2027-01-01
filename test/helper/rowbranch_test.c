#include "postgres.h"

#include "access/gist.h"
#include "access/htup_details.h"
#include "catalog/objectaccess.h"
#include "commands/defrem.h"
#include "executor/executor.h"
#include "executor/instrument.h"
#include "executor/spi.h"
#include "fmgr.h"
#include "foreign/fdwapi.h"
#include "funcapi.h"
#include "nodes/nodeFuncs.h"
#include "utils/builtins.h"
#include "utils/guc.h"

PG_MODULE_MAGIC;

PG_FUNCTION_INFO_V1(run_stopped_after);
PG_FUNCTION_INFO_V1(most_rows_of_a_step);
PG_FUNCTION_INFO_V1(imports_what_the_options_say);
PG_FUNCTION_INFO_V1(run_without_catalog_hooks);
PG_FUNCTION_INFO_V1(every_key_may_match);
PG_FUNCTION_INFO_V1(first_key_for_all);
PG_FUNCTION_INFO_V1(no_penalty);
PG_FUNCTION_INFO_V1(split_in_the_middle);
PG_FUNCTION_INFO_V1(every_key_is_the_same);
PG_FUNCTION_INFO_V1(shared_sets);

void		_PG_init(void);
static List *commands_in_the_options(ImportForeignSchemaStmt *statement, Oid server_oid);
static void count_rows_of_steps(QueryDesc *query_desc, int eflags);
static void note_rows_of_steps(QueryDesc *query_desc);
static bool note_rows_of_step(PlanState *step, void *context);

static ExecutorStart_hook_type previous_executor_start_hook = NULL;
static ExecutorEnd_hook_type previous_executor_end_hook = NULL;
static bool is_counting = false;
static double most_rows = 0;

void
_PG_init(void)
{
	int		   *probes_before_hash = (int *) load_external_function("$libdir/pg_rowbranch", "rowbranch_probes_before_hash", true, NULL);

	DefineCustomIntVariable("rowbranch_test.probes_before_hash", "Looks for a key before the hidden keys are read whole.", NULL, probes_before_hash,
							-1, -3, INT_MAX, PGC_USERSET, 0, NULL, NULL, NULL);
	previous_executor_start_hook = ExecutorStart_hook;
	ExecutorStart_hook = count_rows_of_steps;
	previous_executor_end_hook = ExecutorEnd_hook;
	ExecutorEnd_hook = note_rows_of_steps;
}

Datum
run_stopped_after(PG_FUNCTION_ARGS)
{
	char	   *statement = text_to_cstring(PG_GETARG_TEXT_PP(0));
	int64		rows_processed;

	if (SPI_connect() != SPI_OK_CONNECT)
		elog(ERROR, "SPI_connect failed");
	if (SPI_execute(statement, false, PG_GETARG_INT32(1)) < 0)
		elog(ERROR, "could not run \"%s\"", statement);
	rows_processed = SPI_processed;
	SPI_finish();
	PG_RETURN_INT64(rows_processed);
}

Datum
most_rows_of_a_step(PG_FUNCTION_ARGS)
{
	char	   *statement = text_to_cstring(PG_GETARG_TEXT_PP(0));

	if (SPI_connect() != SPI_OK_CONNECT)
		elog(ERROR, "SPI_connect failed");
	most_rows = 0;
	is_counting = true;
	PG_TRY();
	{
		if (SPI_execute(statement, false, 0) < 0)
			elog(ERROR, "could not run \"%s\"", statement);
	}
	PG_FINALLY();
	{
		is_counting = false;
	}
	PG_END_TRY();
	SPI_finish();
	PG_RETURN_INT64((int64) most_rows);
}

Datum
imports_what_the_options_say(PG_FUNCTION_ARGS)
{
	FdwRoutine *routine = makeNode(FdwRoutine);

	routine->ImportForeignSchema = commands_in_the_options;
	PG_RETURN_POINTER(routine);
}

Datum
run_without_catalog_hooks(PG_FUNCTION_ARGS)
{
	char	   *statement = text_to_cstring(PG_GETARG_TEXT_PP(0));
	object_access_hook_type hook = object_access_hook;

	if (SPI_connect() != SPI_OK_CONNECT)
		elog(ERROR, "SPI_connect failed");
	object_access_hook = NULL;
	PG_TRY();
	{
		if (SPI_execute(statement, false, 0) < 0)
			elog(ERROR, "could not run \"%s\"", statement);
	}
	PG_FINALLY();
	{
		object_access_hook = hook;
	}
	PG_END_TRY();
	SPI_finish();
	PG_RETURN_VOID();
}

static List *
commands_in_the_options(ImportForeignSchemaStmt *statement, Oid server_oid)
{
	List	   *commands = NIL;

	foreach_node(DefElem, option, statement->options)
		commands = lappend(commands, defGetString(option));
	return commands;
}

Datum
shared_sets(PG_FUNCTION_ARGS)
{
	Size		(*most_bytes) (bool, int *) = load_external_function("$libdir/pg_rowbranch", "rowbranch_most_bytes_of_shared_sets", true, NULL);
	TupleDesc	columns;
	Datum		values[2];
	bool		nulls[2] = {false};
	int			sets_now;

	if (get_call_result_type(fcinfo, NULL, &columns) != TYPEFUNC_COMPOSITE)
		elog(ERROR, "return type must be a row type");
	values[0] = Int64GetDatum((int64) most_bytes(true, &sets_now));
	values[1] = Int32GetDatum(sets_now);
	PG_RETURN_DATUM(HeapTupleGetDatum(heap_form_tuple(BlessTupleDesc(columns), values, nulls)));
}

Datum
every_key_may_match(PG_FUNCTION_ARGS)
{
	*(bool *) PG_GETARG_POINTER(4) = true;
	PG_RETURN_BOOL(true);
}

Datum
first_key_for_all(PG_FUNCTION_ARGS)
{
	GistEntryVector *entries = (GistEntryVector *) PG_GETARG_POINTER(0);

	*(int *) PG_GETARG_POINTER(1) = sizeof(Oid);
	PG_RETURN_DATUM(entries->vector[0].key);
}

Datum
no_penalty(PG_FUNCTION_ARGS)
{
	*(float *) PG_GETARG_POINTER(2) = 0;
	PG_RETURN_POINTER(PG_GETARG_POINTER(2));
}

Datum
split_in_the_middle(PG_FUNCTION_ARGS)
{
	GistEntryVector *entries = (GistEntryVector *) PG_GETARG_POINTER(0);
	GIST_SPLITVEC *halves = (GIST_SPLITVEC *) PG_GETARG_POINTER(1);

	halves->spl_left = palloc(entries->n * sizeof(OffsetNumber));
	halves->spl_right = palloc(entries->n * sizeof(OffsetNumber));
	halves->spl_nleft = halves->spl_nright = 0;
	for (OffsetNumber place = FirstOffsetNumber; place < entries->n; place++)
	{
		if (place <= entries->n / 2)
			halves->spl_left[halves->spl_nleft++] = place;
		else
			halves->spl_right[halves->spl_nright++] = place;
	}
	halves->spl_ldatum = halves->spl_rdatum = entries->vector[FirstOffsetNumber].key;
	PG_RETURN_POINTER(halves);
}

Datum
every_key_is_the_same(PG_FUNCTION_ARGS)
{
	*(bool *) PG_GETARG_POINTER(2) = true;
	PG_RETURN_POINTER(PG_GETARG_POINTER(2));
}

static void
count_rows_of_steps(QueryDesc *query_desc, int eflags)
{
	if (is_counting)
		query_desc->instrument_options |= INSTRUMENT_ROWS;
	if (previous_executor_start_hook)
		previous_executor_start_hook(query_desc, eflags);
	else
		standard_ExecutorStart(query_desc, eflags);
}

static void
note_rows_of_steps(QueryDesc *query_desc)
{
	if (is_counting)
	{
		ListCell   *cell;

		(void) note_rows_of_step(query_desc->planstate, NULL);
		foreach(cell, query_desc->estate->es_subplanstates)
		{
			if (lfirst(cell) != NULL)
				(void) note_rows_of_step((PlanState *) lfirst(cell), NULL);
		}
	}
	if (previous_executor_end_hook)
		previous_executor_end_hook(query_desc);
	else
		standard_ExecutorEnd(query_desc);
}

static bool
note_rows_of_step(PlanState *step, void *context)
{
	if (step->instrument != NULL)
	{
		InstrEndLoop(step->instrument);
		most_rows = Max(most_rows, step->instrument->ntuples);
	}
	return planstate_tree_walker(step, note_rows_of_step, context);
}
