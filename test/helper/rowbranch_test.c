#include "postgres.h"

#include "catalog/objectaccess.h"
#include "commands/defrem.h"
#include "executor/executor.h"
#include "executor/instrument.h"
#include "executor/spi.h"
#include "fmgr.h"
#include "foreign/fdwapi.h"
#include "nodes/nodeFuncs.h"
#include "utils/builtins.h"

PG_MODULE_MAGIC;

PG_FUNCTION_INFO_V1(run_stopped_after);
PG_FUNCTION_INFO_V1(most_rows_of_a_step);
PG_FUNCTION_INFO_V1(imports_what_the_options_say);
PG_FUNCTION_INFO_V1(run_without_catalog_hooks);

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
