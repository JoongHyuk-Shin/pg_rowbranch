#include "postgres.h"

#include "access/htup_details.h"
#include "access/table.h"
#include "catalog/namespace.h"
#include "catalog/pg_constraint.h"
#include "catalog/pg_type_d.h"
#include "commands/trigger.h"
#include "executor/executor.h"
#include "executor/spi.h"
#include "fmgr.h"
#include "miscadmin.h"
#include "parser/parse_func.h"
#include "utils/acl.h"
#include "utils/builtins.h"
#include "utils/fmgroids.h"
#include "utils/guc.h"
#include "utils/hsearch.h"
#include "utils/lsyscache.h"
#include "utils/memutils.h"
#include "utils/plancache.h"
#include "utils/rel.h"
#include "utils/relcache.h"
#include "utils/rls.h"
#include "utils/ruleutils.h"
#include "utils/snapmgr.h"
#include "utils/syscache.h"

#include "rowbranch.h"

PG_FUNCTION_INFO_V1(rowbranch_give_from);
PG_FUNCTION_INFO_V1(rowbranch_has_run_an_action);
PG_FUNCTION_INFO_V1(rowbranch_refuse_children_left_behind);

typedef struct KeptAction
{
	Oid			asked_for[2];
	SPIPlanPtr	plan;
} KeptAction;

struct RowsGiven
{
	MemoryContext context;
	char	   *branch;
	bool		leaves_some_out;
	bool		has_run_an_action;
	HTAB	   *actions;
	List	   *set_aside;
	Oid			key_left_behind;
	char	   *value_left_behind;
};

typedef struct ActingKey
{
	Form_pg_constraint form;
	Oid			action;
	int			column_count;
	AttrNumber	referencing[INDEX_MAX_KEYS];
	AttrNumber	referenced[INDEX_MAX_KEYS];
	Oid			equality[INDEX_MAX_KEYS];
	Oid			types[INDEX_MAX_KEYS + INDEX_MAX_KEYS];
} ActingKey;

RowsGiven  *rowbranch_rows_given = NULL;

static bool is_action(Oid function_oid);
static Datum act_on_the_children_there_were(PG_FUNCTION_ARGS);
static void call_trigger_function(TriggerData *fired, Oid function_oid);
static bool takes_children_along(Oid function_oid);
static void note_children_left_behind(TriggerData *fired);
static char *value_shown(ActingKey *key, TriggerData *fired);
static HeapTuple open_key(ActingKey *key, Oid constraint_oid);
static bool act_past_the_rows_given(TriggerData *fired);
static uint64 run_action(ActingKey *key, TriggerData *fired);
static bool only_asks(ActingKey *key);
static SPIPlanPtr plan_of_the_action(ActingKey *key);
static bool is_plan_for_now(SPIPlanPtr plan);
static SPIPlanPtr prepare_action(ActingKey *key);
static void refuse_another_analysis(List *queries, void *unused);
static char *action_text(ActingKey *key);
static char *rows_the_giver_reads(Oid table_oid);
static void append_assignments(StringInfo text, ActingKey *key);
static void append_key_condition(StringInfo text, ActingKey *key, const char *alias);
static void append_same_row_condition(StringInfo text, Relation table);

Datum
rowbranch_give_from(PG_FUNCTION_ARGS)
{
	MemoryContext context;
	HASHCTL		shape = {.keysize = 2 * sizeof(Oid),.entrysize = sizeof(KeptAction)};
	RowsGiven  *given;

	rowbranch_only_the_extension_body("give_from");
	context = AllocSetContextCreate(TopMemoryContext, "pg_rowbranch rows given by a merge", ALLOCSET_SMALL_SIZES);
	shape.hcxt = context;
	given = MemoryContextAlloc(context, sizeof(RowsGiven));
	given->context = context;
	given->branch = MemoryContextStrdup(context, text_to_cstring(PG_GETARG_TEXT_PP(0)));
	given->leaves_some_out = PG_GETARG_BOOL(1);
	given->has_run_an_action = false;
	given->set_aside = NIL;
	given->key_left_behind = InvalidOid;
	given->value_left_behind = NULL;
	given->actions = hash_create("pg_rowbranch foreign key actions", 32, &shape, HASH_ELEM | HASH_BLOBS | HASH_CONTEXT);
	rowbranch_end_giving(given);
	PG_RETURN_VOID();
}

Datum
rowbranch_has_run_an_action(PG_FUNCTION_ARGS)
{
	rowbranch_only_the_extension_body("has_run_an_action");
	PG_RETURN_BOOL(rowbranch_rows_given != NULL && rowbranch_rows_given->has_run_an_action);
}

Datum
rowbranch_refuse_children_left_behind(PG_FUNCTION_ARGS)
{
	char	   *taker;
	RowsGiven  *given = rowbranch_rows_given;
	ActingKey	key;
	Relation	referencing;
	char	   *referencing_name;

	rowbranch_only_the_extension_body("refuse_children_left_behind");
	taker = text_to_cstring(PG_GETARG_TEXT_PP(0));
	if (given == NULL || !OidIsValid(given->key_left_behind))
		PG_RETURN_VOID();
	(void) open_key(&key, given->key_left_behind);
	referencing = table_open(key.form->conrelid, AccessShareLock);
	referencing_name = RelationGetRelationName(referencing);
	ereport(ERROR,
			(errcode(ERRCODE_FOREIGN_KEY_VIOLATION),
			 errmsg("update or delete on table \"%s\" violates foreign key constraint \"%s\" on table \"%s\"",
					get_rel_name(key.form->confrelid), NameStr(key.form->conname), referencing_name),
			 errdetail("Key%s is still referenced from table \"%s\" on branch \"%s\".", given->value_left_behind, referencing_name, taker),
			 errhint("Branch \"%s\" deleted that row of \"%s\" or changed its key. In a session on \"%s\", delete the rows of \"%s\" that reference it, or let them reference another row, and merge again.",
					 given->branch, get_rel_name(key.form->confrelid), taker, referencing_name),
			 errtableconstraint(referencing, NameStr(key.form->conname))));
}

void
rowbranch_end_giving(RowsGiven *given_next)
{
	RowsGiven  *given = rowbranch_rows_given;
	HASH_SEQ_STATUS scan;
	KeptAction *kept;
	ListCell   *cell;

	rowbranch_rows_given = given_next;
	if (given == NULL)
		return;
	hash_seq_init(&scan, given->actions);
	while ((kept = hash_seq_search(&scan)) != NULL)
	{
		if (kept->plan != NULL)
			SPI_freeplan(kept->plan);
	}
	foreach(cell, given->set_aside)
		SPI_freeplan(lfirst(cell));
	MemoryContextDelete(given->context);
}

void
rowbranch_leave_rows_given_to_their_parents(EState *estate)
{
	ListCell   *cell;

	foreach(cell, estate->es_opened_result_relations)
	{
		ResultRelInfo *written = lfirst(cell);

		for (int nth = 0; written->ri_TrigDesc != NULL && nth < written->ri_TrigDesc->numtriggers; nth++)
		{
			if (!is_action(written->ri_TrigDesc->triggers[nth].tgfoid))
				continue;
			fmgr_info_cxt(written->ri_TrigDesc->triggers[nth].tgfoid, &written->ri_TrigFunctions[nth], estate->es_query_cxt);
			written->ri_TrigFunctions[nth].fn_addr = act_on_the_children_there_were;
		}
	}
}

static bool
is_action(Oid function_oid)
{
	switch (function_oid)
	{
		case F_RI_FKEY_CASCADE_DEL:
		case F_RI_FKEY_CASCADE_UPD:
		case F_RI_FKEY_SETNULL_DEL:
		case F_RI_FKEY_SETNULL_UPD:
		case F_RI_FKEY_SETDEFAULT_DEL:
		case F_RI_FKEY_SETDEFAULT_UPD:
		case F_RI_FKEY_RESTRICT_DEL:
		case F_RI_FKEY_RESTRICT_UPD:
			return true;
		default:
			return false;
	}
}

static Datum
act_on_the_children_there_were(PG_FUNCTION_ARGS)
{
	rowbranch_call_key_action((TriggerData *) fcinfo->context, ((TriggerData *) fcinfo->context)->tg_trigger->tgfoid);
	return PointerGetDatum(NULL);
}

void
rowbranch_call_key_action(TriggerData *fired, Oid function_oid)
{
	bool		is_of_a_merge = rowbranch_rows_given != NULL && rowbranch_statement.is_of_a_merge;

	if (is_of_a_merge && takes_children_along(fired->tg_trigger->tgfoid))
		note_children_left_behind(fired);
	else if (!is_of_a_merge || !is_action(function_oid) || !act_past_the_rows_given(fired))
		call_trigger_function(fired, function_oid);
}

static void
call_trigger_function(TriggerData *fired, Oid function_oid)
{
	FmgrInfo	function;
	LOCAL_FCINFO(call, 0);

	fmgr_info(function_oid, &function);
	InitFunctionCallInfoData(*call, &function, 0, InvalidOid, (Node *) fired, NULL);
	FunctionCallInvoke(call);
}

static bool
takes_children_along(Oid function_oid)
{
	return function_oid == F_RI_FKEY_CASCADE_DEL || function_oid == F_RI_FKEY_SETNULL_DEL || function_oid == F_RI_FKEY_SETDEFAULT_DEL;
}

static void
note_children_left_behind(TriggerData *fired)
{
	Trigger    *trigger = fired->tg_trigger;
	bool		has_a_new_holder = rowbranch_is_enabled_table(trigger->tgconstrrelid) &&
		rowbranch_is_key_still_there(fired->tg_relation, fired->tg_trigslot, trigger->tgconstraint);
	ActingKey	key = {.action = has_a_new_holder ? F_RI_FKEY_RESTRICT_DEL : F_RI_FKEY_NOACTION_DEL};
	HeapTuple	constraint = open_key(&key, trigger->tgconstraint);

	if (run_action(&key, fired) > 0)
	{
		rowbranch_rows_given->key_left_behind = trigger->tgconstraint;
		rowbranch_rows_given->value_left_behind = MemoryContextStrdup(rowbranch_rows_given->context, value_shown(&key, fired));
	}
	ReleaseSysCache(constraint);
}

static char *
value_shown(ActingKey *key, TriggerData *fired)
{
	StringInfoData names;
	StringInfoData values;

	if (check_enable_rls(key->form->conrelid, InvalidOid, true) == RLS_ENABLED)
		return "";
	initStringInfo(&names);
	initStringInfo(&values);
	for (int nth = 0; nth < key->column_count; nth++)
	{
		bool		is_null;
		Datum		value = slot_getattr(fired->tg_trigslot, key->referenced[nth], &is_null);
		Oid			output;
		bool		is_varlena;

		getTypeOutputInfo(key->types[nth], &output, &is_varlena);
		appendStringInfo(&names, "%s%s", nth > 0 ? ", " : "", get_attname(key->form->confrelid, key->referenced[nth], false));
		appendStringInfo(&values, "%s%s", nth > 0 ? ", " : "", OidOutputFunctionCall(output, value));
	}
	return psprintf(" (%s)=(%s)", names.data, values.data);
}

static HeapTuple
open_key(ActingKey *key, Oid constraint_oid)
{
	HeapTuple	constraint = SearchSysCache1(CONSTROID, ObjectIdGetDatum(constraint_oid));

	if (!HeapTupleIsValid(constraint))
		elog(ERROR, "cache lookup failed for constraint %u", constraint_oid);
	key->form = (Form_pg_constraint) GETSTRUCT(constraint);
	DeconstructFkConstraintRow(constraint, &key->column_count, key->referencing, key->referenced, key->equality, NULL, NULL, NULL, NULL);
	return constraint;
}

static bool
act_past_the_rows_given(TriggerData *fired)
{
	Trigger    *trigger = fired->tg_trigger;
	HeapTuple	constraint;
	ActingKey	key = {.action = trigger->tgfoid};
	bool		is_key_there;
	bool		is_done;

	rowbranch_rows_given->has_run_an_action = true;
	if (!rowbranch_is_enabled_table(trigger->tgconstrrelid))
		return false;
	is_key_there = rowbranch_is_key_still_there(fired->tg_relation, fired->tg_trigslot, trigger->tgconstraint);
	if (!is_key_there && !rowbranch_rows_given->leaves_some_out)
		return false;
	constraint = open_key(&key, trigger->tgconstraint);
	is_done = run_action(&key, fired) == 0 || !only_asks(&key);
	ReleaseSysCache(constraint);
	if (is_done && !is_key_there)
		call_trigger_function(fired, TRIGGER_FIRED_BY_UPDATE(fired->tg_event) ? F_RI_FKEY_NOACTION_UPD : F_RI_FKEY_NOACTION_DEL);
	return is_done;
}

static uint64
run_action(ActingKey *key, TriggerData *fired)
{
	Datum		values[INDEX_MAX_KEYS + INDEX_MAX_KEYS];
	char		nulls[INDEX_MAX_KEYS + INDEX_MAX_KEYS];
	Oid			caller;
	int			caller_context;
	int			expected = only_asks(key) ? SPI_OK_SELECT : SPI_OK_UPDATE;
	uint64		rows_found;

	for (int nth = 0; nth < key->column_count; nth++)
	{
		TupleTableSlot *new_row = TRIGGER_FIRED_BY_UPDATE(fired->tg_event) ? fired->tg_newslot : fired->tg_trigslot;
		bool		is_null;

		key->types[nth] = key->types[key->column_count + nth] = TupleDescAttr(RelationGetDescr(fired->tg_relation), key->referenced[nth] - 1)->atttypid;
		values[nth] = slot_getattr(fired->tg_trigslot, key->referenced[nth], &is_null);
		nulls[nth] = is_null ? 'n' : ' ';
		values[key->column_count + nth] = slot_getattr(new_row, key->referenced[nth], &is_null);
		nulls[key->column_count + nth] = is_null ? 'n' : ' ';
	}
	GetUserIdAndSecContext(&caller, &caller_context);
	SetUserIdAndSecContext(rowbranch_owner_of_relation(key->form->conrelid), caller_context | SECURITY_LOCAL_USERID_CHANGE | SECURITY_NOFORCE_RLS);
	if (SPI_connect() != SPI_OK_CONNECT)
		elog(ERROR, "SPI_connect failed");
	if (SPI_execute_snapshot(plan_of_the_action(key), values, nulls, InvalidSnapshot, InvalidSnapshot, false, false, 0) != expected)
		ereport(ERROR,
				(errcode(ERRCODE_INTERNAL_ERROR),
				 errmsg("referential integrity query on \"%s\" from constraint \"%s\" on \"%s\" gave unexpected result",
						RelationGetRelationName(fired->tg_relation), NameStr(key->form->conname), get_rel_name(key->form->conrelid)),
				 errhint("This is most likely due to a rule having rewritten the query.")));
	rows_found = SPI_processed;
	SPI_finish();
	SetUserIdAndSecContext(caller, caller_context);
	return rows_found;
}

static bool
only_asks(ActingKey *key)
{
	return key->action == F_RI_FKEY_RESTRICT_DEL || key->action == F_RI_FKEY_RESTRICT_UPD || key->action == F_RI_FKEY_NOACTION_DEL;
}

static SPIPlanPtr
plan_of_the_action(ActingKey *key)
{
	Oid			asked_for[] = {key->form->oid, key->action};
	KeptAction *kept;
	bool		is_kept;

	kept = hash_search(rowbranch_rows_given->actions, asked_for, HASH_ENTER, &is_kept);
	if (!is_kept)
		kept->plan = NULL;
	if (kept->plan != NULL && !is_plan_for_now(kept->plan))
	{
		MemoryContext caller_context = MemoryContextSwitchTo(rowbranch_rows_given->context);

		rowbranch_rows_given->set_aside = lappend(rowbranch_rows_given->set_aside, kept->plan);
		MemoryContextSwitchTo(caller_context);
		kept->plan = NULL;
	}
	if (kept->plan == NULL)
		kept->plan = prepare_action(key);
	return kept->plan;
}

static bool
is_plan_for_now(SPIPlanPtr plan)
{
	CachedPlanSource *source = linitial(SPI_plan_get_plan_sources(plan));

	return SPI_plan_is_valid(plan) && SearchPathMatchesCurrentEnvironment(source->search_path);
}

static SPIPlanPtr
prepare_action(ActingKey *key)
{
	SPIPlanPtr	prepared;
	Oid			running_role;
	int			security_context;
	int			settings_level = NewGUCNestLevel();
	char	   *path_of_the_caller = pstrdup(namespace_search_path);
	char	   *text;

	GetUserIdAndSecContext(&running_role, &security_context);
	SetUserIdAndSecContext(rowbranch_owner_of_the_extension_schema(), security_context);
	(void) set_config_option("search_path", "pg_catalog, pg_temp", PGC_USERSET, PGC_S_SESSION, GUC_ACTION_SAVE, true, 0, false);
	text = action_text(key);
	rowbranch_mark_next_statement_own(true, path_of_the_caller, running_role, READS_AS_THE_ROLE);
	PG_TRY();
	{
		prepared = SPI_prepare(text, 2 * key->column_count, key->types);
	}
	PG_FINALLY();
	{
		rowbranch_mark_next_statement_own(false, NULL, InvalidOid, READS_AS_THE_ROLE);
		SetUserIdAndSecContext(running_role, security_context);
	}
	PG_END_TRY();
	AtEOXact_GUC(true, settings_level);
	if (prepared == NULL || SPI_keepplan(prepared) != 0)
		elog(ERROR, "could not prepare the action of foreign key \"%s\"", NameStr(key->form->conname));
	SetPostRewriteHook(linitial(SPI_plan_get_plan_sources(prepared)), refuse_another_analysis, NULL);
	return prepared;
}

static void
refuse_another_analysis(List *queries, void *unused)
{
	ereport(ERROR,
			(errcode(ERRCODE_T_R_SERIALIZATION_FAILURE),
			 errmsg("a table changed while a merge ran the actions of a foreign key"),
			 errhint("Run the merge again.")));
}

static char *
action_text(ActingKey *key)
{
	Relation	table = table_open(key->form->conrelid, AccessShareLock);
	char	   *table_name = quote_qualified_identifier(get_namespace_name(RelationGetNamespace(table)), RelationGetRelationName(table));
	StringInfoData text;

	initStringInfo(&text);
	if (only_asks(key))
		appendStringInfo(&text, "SELECT 1 FROM %s%s x", table->rd_rel->relkind == RELKIND_PARTITIONED_TABLE ? "" : "ONLY ", table_name);
	else
	{
		appendStringInfo(&text, "UPDATE ONLY %s x SET ", table_name);
		append_assignments(&text, key);
	}
	appendStringInfoString(&text, " WHERE ");
	append_key_condition(&text, key, "x");
	if (key->action != F_RI_FKEY_NOACTION_DEL)
	{
		appendStringInfo(&text, " AND NOT EXISTS (SELECT 1 FROM (%s) g WHERE ", rows_the_giver_reads(RelationGetRelid(table)));
		append_same_row_condition(&text, table);
		appendStringInfoString(&text, " AND ");
		append_key_condition(&text, key, "g");
		appendStringInfoString(&text, " OFFSET 0)");
	}
	if (only_asks(key) && pg_class_aclcheck(key->form->conrelid, table->rd_rel->relowner, ACL_UPDATE) == ACLCHECK_OK)
		appendStringInfoString(&text, " FOR KEY SHARE OF x");
	table_close(table, NoLock);
	return text.data;
}

static char *
rows_the_giver_reads(Oid table_oid)
{
	Oid			argument_types[2] = {REGCLASSOID, TEXTOID};
	Oid			function_oid = LookupFuncName(list_make2(makeString("rowbranch"), makeString("branch_sql")), 2, argument_types, false);
	char	   *read;

	PushActiveSnapshot(GetLatestSnapshot());
	read = TextDatumGetCString(OidFunctionCall2(function_oid, ObjectIdGetDatum(table_oid), CStringGetTextDatum(rowbranch_rows_given->branch)));
	PopActiveSnapshot();
	return read;
}

static void
append_assignments(StringInfo text, ActingKey *key)
{
	for (int nth = 0; nth < key->column_count; nth++)
	{
		appendStringInfo(text, "%s%s = ", nth > 0 ? ", " : "",
						 quote_identifier(get_attname(key->form->conrelid, key->referencing[nth], false)));
		if (key->action == F_RI_FKEY_CASCADE_UPD)
			appendStringInfo(text, "$%d", key->column_count + nth + 1);
		else
			appendStringInfoString(text, key->action == F_RI_FKEY_SETNULL_UPD ? "NULL" : "DEFAULT");
	}
}

static void
append_key_condition(StringInfo text, ActingKey *key, const char *alias)
{
	for (int nth = 0; nth < key->column_count; nth++)
	{
		if (nth > 0)
			appendStringInfoString(text, " AND ");
		generate_operator_clause(text, psprintf("$%d", nth + 1), key->types[nth], key->equality[nth],
								 psprintf("%s.%s", alias, quote_identifier(get_attname(key->form->conrelid, key->referencing[nth], false))),
								 get_atttype(key->form->conrelid, key->referencing[nth]));
	}
}

static void
append_same_row_condition(StringInfo text, Relation table)
{
	Bitmapset  *key_columns = RelationGetIndexAttrBitmap(table, INDEX_ATTR_BITMAP_PRIMARY_KEY);
	bool		is_first = true;

	for (int member = -1; (member = bms_next_member(key_columns, member)) >= 0; is_first = false)
	{
		const char *name = quote_identifier(get_attname(RelationGetRelid(table), member + FirstLowInvalidHeapAttributeNumber, false));

		appendStringInfo(text, "%srowbranch.same_key(g.%s, x.%s)", is_first ? "" : " AND ", name, name);
	}
}
