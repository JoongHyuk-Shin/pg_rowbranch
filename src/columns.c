#include "postgres.h"

#include "access/sysattr.h"
#include "access/transam.h"
#include "access/xact.h"
#include "catalog/namespace.h"
#include "catalog/pg_type.h"
#include "commands/event_trigger.h"
#include "executor/spi.h"
#include "fmgr.h"
#include "miscadmin.h"
#include "nodes/bitmapset.h"
#include "nodes/makefuncs.h"
#include "nodes/readfuncs.h"
#include "optimizer/optimizer.h"
#include "parser/parse_func.h"
#include "utils/builtins.h"
#include "utils/fmgroids.h"
#include "utils/lsyscache.h"

#include "rowbranch.h"

PG_FUNCTION_INFO_V1(rowbranch_keep_in_step);
PG_FUNCTION_INFO_V1(rowbranch_drop_view_of_a_branch);
PG_FUNCTION_INFO_V1(rowbranch_keep_rewrites_from_branches);
PG_FUNCTION_INFO_V1(rowbranch_note_rows_without_history);
PG_FUNCTION_INFO_V1(rowbranch_keep_in_step_ahead_of_a_branch);
PG_FUNCTION_INFO_V1(rowbranch_make_view_of_a_branch);

static bool keeping_in_step = false;
static bool another_statement_ended = false;
static TransactionId rows_without_history_since = InvalidTransactionId;

static bool takes_a_partition_off(Node *statement);
static void run_the_gate(bool ahead_of_a_branch, bool may_add_a_key);
static void bring_in_step(bool ahead_of_a_branch, bool may_add_a_key);
static void run_past_the_gate(char *statement);
static bool is_kept_beside_a_table(Oid relation_oid);

Datum
rowbranch_keep_in_step(PG_FUNCTION_ARGS)
{
	EventTriggerData *fired = (EventTriggerData *) fcinfo->context;

	if (!CALLED_AS_EVENT_TRIGGER(fcinfo) || strcmp(fired->event, "ddl_command_end") != 0)
		ereport(ERROR,
				(errcode(ERRCODE_E_R_I_E_EVENT_TRIGGER_PROTOCOL_VIOLATED),
				 errmsg("rowbranch.keep_in_step() must be fired as a ddl_command_end event trigger")));
	rowbranch_refuse_tables_joined_ahead_of_the_library();
	rowbranch_run_the_gate_behind(fired->parsetree);
	rowbranch_return_to_the_branch_left_ahead_of_the_library();
	PG_RETURN_NULL();
}

void
rowbranch_run_the_gate_behind(Node *statement)
{
	another_statement_ended |= keeping_in_step && !rowbranch_is_about_the_storage(statement);
	run_the_gate(false, !takes_a_partition_off(statement));
}

static bool
takes_a_partition_off(Node *statement)
{
	AlterTableType kind;

	if (!IsA(statement, AlterTableStmt))
		return false;
	kind = linitial_node(AlterTableCmd, ((AlterTableStmt *) statement)->cmds)->subtype;
	return kind == AT_DetachPartition || kind == AT_DetachPartitionFinalize;
}

Datum
rowbranch_keep_in_step_ahead_of_a_branch(PG_FUNCTION_ARGS)
{
	rowbranch_only_the_extension_body("keep_in_step_ahead_of_a_branch");
	run_the_gate(true, true);
	PG_RETURN_VOID();
}

Datum
rowbranch_make_view_of_a_branch(PG_FUNCTION_ARGS)
{
	rowbranch_only_the_extension_body("make_view_of_a_branch");
	run_past_the_gate(psprintf("CREATE OR REPLACE VIEW rowbranch.branch_%d AS SELECT true AS writes_wait_here", PG_GETARG_INT32(0)));
	PG_RETURN_VOID();
}

Datum
rowbranch_drop_view_of_a_branch(PG_FUNCTION_ARGS)
{
	rowbranch_only_the_extension_body("drop_view_of_a_branch");
	run_past_the_gate(psprintf("DROP VIEW rowbranch.branch_%d", PG_GETARG_INT32(0)));
	PG_RETURN_VOID();
}

Datum
rowbranch_keep_rewrites_from_branches(PG_FUNCTION_ARGS)
{
	rowbranch_keep_a_rewrite_from_branches(DatumGetObjectId(OidFunctionCall0(F_PG_EVENT_TRIGGER_TABLE_REWRITE_OID)));
	PG_RETURN_NULL();
}

void
rowbranch_keep_a_rewrite_from_branches(Oid table_oid)
{
	if (rowbranch_rewrite.is_beside_the_table)
		return;
	if (is_kept_beside_a_table(table_oid))
		ereport(ERROR,
				(errcode(MAKE_SQLSTATE('R', 'B', '0', '0', '1')),
				 errmsg("relation \"%s\", which pg_rowbranch keeps beside a table, cannot be rewritten", get_rel_name(table_oid))));
	if (!rowbranch_is_enabled_table(table_oid))
		return;
	if (table_oid == rowbranch_rewrite.tried_on && !IsolationUsesXactSnapshot())
		rowbranch_stop_behind_the_catalog();
	if (table_oid == rowbranch_rewrite.followed && !IsolationUsesXactSnapshot())
	{
		rowbranch_note_rewritten(table_oid, InvalidCommandId);
		return;
	}
	rowbranch_refuse_beside_a_branch(table_oid, "be rewritten", rowbranch_rewrite.hint);
	rows_without_history_since = GetTopTransactionId();
}

void
rowbranch_refuse_beside_a_branch(Oid table_oid, char *refused, const char *hint)
{
	Oid			argument_types[3] = {REGCLASSOID, TEXTOID, TEXTOID};
	Datum		arguments[3] = {ObjectIdGetDatum(table_oid), CStringGetTextDatum(refused), CStringGetTextDatum(hint == NULL ? "" : hint)};

	rowbranch_call_as_the_owner_of_the_schema("refuse_beside_a_branch", 3, argument_types, arguments);
}

Datum
rowbranch_note_rows_without_history(PG_FUNCTION_ARGS)
{
	rowbranch_only_the_extension_body("note_rows_without_history");
	rows_without_history_since = GetTopTransactionId();
	PG_RETURN_VOID();
}

bool
rowbranch_this_transaction_left_rows_without_history(void)
{
	return TransactionIdIsValid(rows_without_history_since) &&
		TransactionIdEquals(rows_without_history_since, GetTopTransactionIdIfAny());
}

bool
rowbranch_pass_the_gate(bool passes)
{
	bool		passed = keeping_in_step;

	keeping_in_step = passes;
	return passed;
}

bool
rowbranch_is_keeping_in_step(void)
{
	return keeping_in_step;
}

static void
run_the_gate(bool ahead_of_a_branch, bool may_add_a_key)
{
	if (keeping_in_step)
		return;
	keeping_in_step = true;
	PG_TRY();
	{
		if (OidIsValid(rowbranch_rewrite.followed) && !ahead_of_a_branch)
			rowbranch_bring_in_step_behind_a_rewrite();
		else
			bring_in_step(ahead_of_a_branch, may_add_a_key);
	}
	PG_FINALLY();
	{
		keeping_in_step = false;
	}
	PG_END_TRY();
}

void
rowbranch_change_behind_the_gate(void (*change) (Oid table_oid), Oid table_oid)
{
	bool		was_keeping_in_step = keeping_in_step;

	keeping_in_step = true;
	PG_TRY();
	{
		change(table_oid);
		bring_in_step(false, true);
	}
	PG_FINALLY();
	{
		keeping_in_step = was_keeping_in_step;
	}
	PG_END_TRY();
}

void
rowbranch_bring_in_step(void)
{
	bring_in_step(false, true);
}

static void
bring_in_step(bool ahead_of_a_branch, bool may_add_a_key)
{
	Oid			argument_types[2] = {BOOLOID, BOOLOID};
	Datum		arguments[2] = {BoolGetDatum(ahead_of_a_branch), BoolGetDatum(may_add_a_key)};

	another_statement_ended = false;
	rowbranch_follow_what_is_drawn();
	rowbranch_call_as_the_owner_of_the_schema("bring_in_step", 2, argument_types, arguments);
	if (another_statement_ended)
		rowbranch_call_as_the_owner_of_the_schema("refuse_what_changed_meanwhile", 0, NULL, NULL);
}

static void
run_past_the_gate(char *statement)
{
	bool		was_keeping_in_step = keeping_in_step;

	keeping_in_step = true;
	PG_TRY();
	{
		if (SPI_connect() != SPI_OK_CONNECT)
			elog(ERROR, "could not connect to SPI");
		if (SPI_execute(statement, false, 0) != SPI_OK_UTILITY)
			elog(ERROR, "could not run \"%s\"", statement);
		SPI_finish();
	}
	PG_FINALLY();
	{
		keeping_in_step = was_keeping_in_step;
	}
	PG_END_TRY();
}

static bool
is_kept_beside_a_table(Oid relation_oid)
{
	char	   *name = get_rel_name(relation_oid);

	if (name == NULL || get_rel_namespace(relation_oid) != get_namespace_oid("rowbranch_storage", true))
		return false;
	return strncmp(name, "hist_", 5) == 0 || strncmp(name, "layer_", 6) == 0 || strncmp(name, "lhist_", 6) == 0;
}

Datum
rowbranch_call_as_the_owner_of_the_schema(char *function_name, int argument_count, Oid *argument_types, Datum *arguments)
{
	bool		followed_in_the_caller = rowbranch_follows_what_is_there_now;
	Oid			caller;
	int			caller_security_context;
	Datum		returned = (Datum) 0;

	if (!OidIsValid(get_namespace_oid("rowbranch", true)))
		return returned;
	GetUserIdAndSecContext(&caller, &caller_security_context);
	SetUserIdAndSecContext(rowbranch_owner_of_the_extension_schema(), caller_security_context | SECURITY_LOCAL_USERID_CHANGE);
	rowbranch_follows_what_is_there_now = true;
	PG_TRY();
	{
		Oid			body = LookupFuncName(list_make2(makeString("rowbranch"), makeString(function_name)), argument_count, argument_types, true);

		if (OidIsValid(body) && argument_count == 0)
			returned = OidFunctionCall0(body);
		else if (OidIsValid(body) && argument_count == 1)
			returned =OidFunctionCall1(body, arguments[0]);
		else if (OidIsValid(body) && argument_count == 2)
			returned = OidFunctionCall2(body, arguments[0], arguments[1]);
		else if (OidIsValid(body) && argument_count == 3)
			returned = OidFunctionCall3(body, arguments[0], arguments[1], arguments[2]);
		else if (OidIsValid(body))
			returned = OidFunctionCall4(body, arguments[0], arguments[1], arguments[2], arguments[3]);
	}
	PG_FINALLY();
	{
		rowbranch_follows_what_is_there_now = followed_in_the_caller;
		SetUserIdAndSecContext(caller, caller_security_context);
	}
	PG_END_TRY();
	return returned;
}

