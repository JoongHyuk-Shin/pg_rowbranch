#include "postgres.h"

#include "access/htup_details.h"
#include "access/table.h"
#include "access/tableam.h"
#include "access/xact.h"
#include "catalog/namespace.h"
#include "catalog/partition.h"
#include "catalog/pg_constraint.h"
#include "catalog/pg_type_d.h"
#include "common/hashfn.h"
#include "commands/trigger.h"
#include "executor/executor.h"
#include "executor/spi.h"
#include "fmgr.h"
#include "funcapi.h"
#include "miscadmin.h"
#include "parser/parse_func.h"
#include "utils/acl.h"
#include "utils/builtins.h"
#include "utils/datum.h"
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
#include "utils/tuplestore.h"
#include "utils/typcache.h"

#include "rowbranch.h"

PG_FUNCTION_INFO_V1(rowbranch_give_from);
PG_FUNCTION_INFO_V1(rowbranch_has_run_an_action);
PG_FUNCTION_INFO_V1(rowbranch_keys_broken);
PG_FUNCTION_INFO_V1(rowbranch_was_a_child_of_the_row);
PG_FUNCTION_INFO_V1(rowbranch_was_a_child_by_its_key);
PG_FUNCTION_INFO_V1(rowbranch_values_are_asked_about_later);
PG_FUNCTION_INFO_V1(rowbranch_is_to_be_asked_about);

typedef enum ChildrenAskedFor
{
	CHILDREN_THAT_HOLD_THE_VALUE,
	CHILDREN_OF_THE_ROW,
	CHILDREN_THERE_WERE
} ChildrenAskedFor;

typedef struct KeptAction
{
	Oid			asked_for[3];
	SPIPlanPtr	plan;
} KeptAction;

typedef struct PlaceOfARow
{
	Oid			table_oid;
	ItemPointerData tid;
} PlaceOfARow;

typedef struct RowElsewhere
{
	PlaceOfARow from;
	PlaceOfARow to;
} RowElsewhere;

typedef struct MovedParent
{
	bytea	   *place;
	Oid			constraint;
	PlaceOfARow row;
	Datum	   *first_values;
} MovedParent;

typedef struct ChildrenThereWere
{
	HTAB	   *places;
	bool		are_of_the_value_acted_on;
} ChildrenThereWere;

struct RowsGiven
{
	MemoryContext context;
	char	   *branch;
	bool		leaves_some_out;
	bool		has_run_an_action;
	HTAB	   *actions;
	List	   *set_aside;
	List	   *tables_to_ask_about;
	bool		values_met;
	CommandId	first_command;
	HTAB	   *parents_moved;
	HTAB	   *rows_elsewhere;
	ChildrenThereWere *children;
	List	   *keys_broken;
};

typedef struct KeyBroken
{
	Oid			constraint;
	bool		lacks_its_parent;
	bool		is_restricted;
	KeptRows   *children;
} KeyBroken;

typedef struct ActingKey
{
	Form_pg_constraint form;
	Oid			action;
	bool		notes_children;
	int			column_count;
	AttrNumber	referencing[INDEX_MAX_KEYS];
	AttrNumber	referenced[INDEX_MAX_KEYS];
	Oid			equality[INDEX_MAX_KEYS];
	Oid			types[INDEX_MAX_KEYS + INDEX_MAX_KEYS];
} ActingKey;

RowsGiven  *rowbranch_rows_given = NULL;

static void leave_rows_given(ResultRelInfo *written, EState *estate);
static Datum call_as_of_a_merge(PG_FUNCTION_ARGS);
static bool is_action(Oid function_oid);
static bool has_a_period(Oid constraint_oid);
static void ask_about_children_left(TriggerData *fired, Oid function_oid);
static void call_trigger_function(TriggerData *fired, Oid function_oid);
static bool takes_children_along(Oid function_oid);
static void note_children_left_behind(TriggerData *fired);
static HeapTuple open_key(ActingKey *key, Oid constraint_oid);
static bool act_past_the_rows_given(TriggerData *fired);
static uint64 run_action(ActingKey *key, TriggerData *fired);
static bool tells_children_apart(ActingKey *key);
static ChildrenThereWere *children_there_were(ActingKey *key, TriggerData *fired, Datum *values, char *nulls);
static HTAB *make_table_of_places(const char *name, Size entry_size, MemoryContext context);
static bytea *place_now(HeapTuple child, TupleDesc columns);
static void read_place(HeapTuple found, TupleDesc columns, int first, PlaceOfARow *row);
static bool follow_row(PlaceOfARow *row);
static MovedParent *moved_before(ActingKey *key, TriggerData *fired);
static bool was_written_by_the_merge(TriggerData *fired);
static void follow_moved_parents(void);
static void note_first_values(ActingKey *key, TriggerData *fired, MovedParent *before, Datum *values);
static bytea *place_of_the_parent(ActingKey *key, TriggerData *fired, TupleTableSlot *parent, PlaceOfARow *row);
static bytea *bytes_of_place(Oid constraint, PlaceOfARow *row);
static void note_rows_elsewhere(SPITupleTable *moved);
static void append_value(StringInfo bytes, Datum value, CompactAttribute *column);
static bytea *bytes_of(HeapTupleHeader row);
static uint32 hash_of_place(const void *place, Size size);
static int	compare_places(const void *place, const void *other, Size size);
static bool only_asks(ActingKey *key);
static SPIPlanPtr plan_of_the_action(ActingKey *key, ChildrenAskedFor asked_for);
static SPIPlanPtr prepare_action(ActingKey *key, ChildrenAskedFor asked_for);
static void refuse_another_analysis(List *queries, void *unused);
static char *action_text(ActingKey *key, ChildrenAskedFor asked_for);
static char *rows_the_giver_reads(Oid table_oid);
static void append_assignments(StringInfo text, ActingKey *key);
static void append_key_condition(StringInfo text, ActingKey *key, const char *alias);
static void append_same_row_condition(StringInfo text, Relation table);
static char *place_of_the_child(Relation table);

Datum
rowbranch_give_from(PG_FUNCTION_ARGS)
{
	MemoryContext context;
	HASHCTL		shape = {.keysize = sizeof(((KeptAction *) NULL)->asked_for),.entrysize = sizeof(KeptAction)};
	HASHCTL		by_row = {.keysize = sizeof(PlaceOfARow),.entrysize = sizeof(RowElsewhere)};
	RowsGiven  *given;

	rowbranch_only_the_extension_body("give_from");
	context = AllocSetContextCreate(TopMemoryContext, "pg_rowbranch rows given by a merge", ALLOCSET_SMALL_SIZES);
	shape.hcxt = by_row.hcxt = context;
	given = MemoryContextAlloc(context, sizeof(RowsGiven));
	given->context = context;
	given->branch = MemoryContextStrdup(context, text_to_cstring(PG_GETARG_TEXT_PP(0)));
	given->leaves_some_out = PG_GETARG_BOOL(1);
	given->has_run_an_action = false;
	given->set_aside = NIL;
	given->tables_to_ask_about = NIL;
	given->values_met = false;
	given->first_command = GetCurrentCommandId(false);
	given->parents_moved = make_table_of_places("pg_rowbranch parents moved by a merge", sizeof(MovedParent), context);
	given->rows_elsewhere = hash_create("pg_rowbranch rows moved to another partition by a merge", 32, &by_row, HASH_ELEM | HASH_BLOBS | HASH_CONTEXT);
	given->children = NULL;
	given->keys_broken = NIL;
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
rowbranch_keys_broken(PG_FUNCTION_ARGS)
{
	ListCell   *cell;

	rowbranch_only_the_extension_body("keys_broken");
	InitMaterializedSRF(fcinfo, 0);
	foreach(cell, rowbranch_rows_given == NULL ? NIL : rowbranch_rows_given->keys_broken)
	{
		ReturnSetInfo *returned = (ReturnSetInfo *) fcinfo->resultinfo;
		KeyBroken  *key = lfirst(cell);
		Datum		values[] = {ObjectIdGetDatum(key->constraint), BoolGetDatum(key->lacks_its_parent), BoolGetDatum(key->is_restricted), CStringGetTextDatum(rowbranch_name_of_kept_rows(key->children))};
		bool		nulls[] = {false, false, false, false};

		tuplestore_putvalues(returned->setResult, returned->setDesc, values, nulls);
	}
	return (Datum) 0;
}

void
rowbranch_note_key_broken(Oid constraint, Oid table_of_the_child, bool lacks_its_parent, bool is_restricted, Datum child)
{
	KeyBroken  *key = NULL;

	foreach_ptr(KeyBroken, noted, rowbranch_rows_given->keys_broken)
	{
		if (noted->constraint == constraint && noted->lacks_its_parent == lacks_its_parent)
			key = noted;
	}
	if (key == NULL)
	{
		MemoryContext caller_context = MemoryContextSwitchTo(rowbranch_rows_given->context);

		key = palloc(sizeof(KeyBroken));
		*key = (KeyBroken) {.constraint = constraint,.lacks_its_parent = lacks_its_parent,.is_restricted = is_restricted,.children = rowbranch_keep_children(table_of_the_child)};
		rowbranch_rows_given->keys_broken = lappend(rowbranch_rows_given->keys_broken, key);
		MemoryContextSwitchTo(caller_context);
	}
	rowbranch_keep_child(key->children, child);
}

void
rowbranch_note_that_values_met(void)
{
	if (rowbranch_rows_given != NULL)
		rowbranch_rows_given->values_met = true;
}

bool
rowbranch_have_values_met(void)
{
	return rowbranch_rows_given != NULL && rowbranch_rows_given->values_met;
}

Datum
rowbranch_values_are_asked_about_later(PG_FUNCTION_ARGS)
{
	RowsGiven  *given = rowbranch_rows_given;
	MemoryContext caller_context;

	rowbranch_require_relation(PG_GETARG_OID(0));
	if (!rowbranch_statement.is_part_of_a_merge)
		PG_RETURN_BOOL(false);
	if (rowbranch_writes_are_copies)
		PG_RETURN_BOOL(true);
	if (given == NULL)
		PG_RETURN_BOOL(false);
	caller_context = MemoryContextSwitchTo(given->context);
	given->tables_to_ask_about = list_append_unique_oid(given->tables_to_ask_about, PG_GETARG_OID(0));
	MemoryContextSwitchTo(caller_context);
	given->values_met = true;
	PG_RETURN_BOOL(true);
}

Datum
rowbranch_is_to_be_asked_about(PG_FUNCTION_ARGS)
{
	rowbranch_only_the_extension_body("is_to_be_asked_about");
	PG_RETURN_BOOL(rowbranch_rows_given != NULL && list_member_oid(rowbranch_rows_given->tables_to_ask_about, PG_GETARG_OID(0)));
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
	ResourceOwner caller_owner = CurrentResourceOwner;
	ListCell   *cell;

	foreach(cell, estate->es_opened_result_relations)
	{
		ResultRelInfo *written = lfirst(cell);

		if (estate->es_top_eflags & EXEC_FLAG_SKIP_TRIGGERS)
		{
			CurrentResourceOwner = rowbranch_statement.owner;
			leave_rows_given(ExecGetTriggerResultRel(rowbranch_statement.estate, RelationGetRelid(written->ri_RelationDesc), NULL), rowbranch_statement.estate);
			CurrentResourceOwner = caller_owner;
		}
		else
			leave_rows_given(written, estate);
	}
}

static void
leave_rows_given(ResultRelInfo *written, EState *estate)
{
	for (int nth = 0; written->ri_TrigDesc != NULL && nth < written->ri_TrigDesc->numtriggers; nth++)
	{
		if (RI_FKey_trigger_type(written->ri_TrigDesc->triggers[nth].tgfoid) == RI_TRIGGER_NONE || written->ri_TrigFunctions[nth].fn_addr == call_as_of_a_merge)
			continue;
		fmgr_info_cxt(written->ri_TrigDesc->triggers[nth].tgfoid, &written->ri_TrigFunctions[nth], estate->es_query_cxt);
		written->ri_TrigFunctions[nth].fn_addr = call_as_of_a_merge;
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
call_as_of_a_merge(PG_FUNCTION_ARGS)
{
	rowbranch_call_key_action((TriggerData *) fcinfo->context, ((TriggerData *) fcinfo->context)->tg_trigger->tgfoid);
	return PointerGetDatum(NULL);
}

void
rowbranch_call_key_action(TriggerData *fired, Oid function_oid)
{
	bool		is_of_a_merge = rowbranch_rows_given != NULL && rowbranch_statement.is_of_a_merge;

	if (!is_of_a_merge || has_a_period(fired->tg_trigger->tgconstraint))
		call_trigger_function(fired, function_oid);
	else if (RI_FKey_trigger_type(function_oid) == RI_TRIGGER_FK)
		rowbranch_ask_for_the_referenced_row(fired);
	else if (takes_children_along(fired->tg_trigger->tgfoid))
		note_children_left_behind(fired);
	else if (!is_action(function_oid) || !act_past_the_rows_given(fired))
		ask_about_children_left(fired, function_oid);
}

static bool
has_a_period(Oid constraint_oid)
{
	ActingKey	key;
	HeapTuple	constraint = open_key(&key, constraint_oid);
	bool		has_period = key.form->conperiod;

	ReleaseSysCache(constraint);
	return has_period;
}

static void
ask_about_children_left(TriggerData *fired, Oid function_oid)
{
	bool		is_no_action = function_oid == F_RI_FKEY_NOACTION_DEL || function_oid == F_RI_FKEY_NOACTION_UPD;
	ActingKey	key = {.action = is_no_action ? F_RI_FKEY_NOACTION_DEL : F_RI_FKEY_RESTRICT_DEL,.notes_children = true};
	HeapTuple	constraint = open_key(&key, fired->tg_trigger->tgconstraint);

	if (!is_no_action && function_oid != F_RI_FKEY_RESTRICT_DEL && function_oid != F_RI_FKEY_RESTRICT_UPD)
		call_trigger_function(fired, function_oid);
	else if (!is_no_action || !rowbranch_is_key_still_there(fired->tg_relation, fired->tg_trigslot, key.form->oid))
		(void) run_action(&key, fired);
	ReleaseSysCache(constraint);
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
	ActingKey	key = {.action = has_a_new_holder ? F_RI_FKEY_RESTRICT_DEL : F_RI_FKEY_NOACTION_DEL,.notes_children = true};
	HeapTuple	constraint = open_key(&key, trigger->tgconstraint);

	(void) run_action(&key, fired);
	ReleaseSysCache(constraint);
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
	if (!rowbranch_have_values_met() && !rowbranch_is_enabled_table(trigger->tgconstrrelid))
		return false;
	is_key_there = rowbranch_is_key_still_there(fired->tg_relation, fired->tg_trigslot, trigger->tgconstraint);
	if (!is_key_there && !rowbranch_rows_given->leaves_some_out && !rowbranch_have_values_met())
		return false;
	constraint = open_key(&key, trigger->tgconstraint);
	is_done = run_action(&key, fired) == 0 || !only_asks(&key);
	ReleaseSysCache(constraint);
	if (is_done && !is_key_there && (rowbranch_rows_given->leaves_some_out || key.action == F_RI_FKEY_SETDEFAULT_UPD))
		ask_about_children_left(fired, TRIGGER_FIRED_BY_UPDATE(fired->tg_event) ? F_RI_FKEY_NOACTION_UPD : F_RI_FKEY_NOACTION_DEL);
	return is_done;
}

static uint64
run_action(ActingKey *key, TriggerData *fired)
{
	Datum		values[INDEX_MAX_KEYS + INDEX_MAX_KEYS];
	char		nulls[INDEX_MAX_KEYS + INDEX_MAX_KEYS];
	Oid			caller;
	int			caller_context;
	bool		follows_partitions = tells_children_apart(key) && get_rel_relkind(key->form->conrelid) == RELKIND_PARTITIONED_TABLE;
	int			expected = only_asks(key) ? SPI_OK_SELECT : follows_partitions ? SPI_OK_UPDATE_RETURNING : SPI_OK_UPDATE;
	uint64		rows_found = 0;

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
	PG_TRY();
	{
		if (tells_children_apart(key))
			rowbranch_rows_given->children = children_there_were(key, fired, values, nulls);
		if (!tells_children_apart(key) || hash_get_num_entries(rowbranch_rows_given->children->places) > 0)
		{
			if (SPI_execute_snapshot(plan_of_the_action(key, tells_children_apart(key) ? CHILDREN_OF_THE_ROW : CHILDREN_THAT_HOLD_THE_VALUE),
									 values, nulls, only_asks(key) && IsolationUsesXactSnapshot() ? GetLatestSnapshot() : InvalidSnapshot, InvalidSnapshot, false, false, 0) != expected)
				ereport(ERROR,
						(errcode(ERRCODE_INTERNAL_ERROR),
						 errmsg("referential integrity query on \"%s\" from constraint \"%s\" on \"%s\" gave unexpected result",
								RelationGetRelationName(fired->tg_relation), NameStr(key->form->conname), get_rel_name(key->form->conrelid)),
						 errhint("This is most likely due to a rule having rewritten the query.")));
			rows_found = SPI_processed;
			if (follows_partitions)
				note_rows_elsewhere(SPI_tuptable);
			for (uint64 nth = 0; key->notes_children && nth < rows_found; nth++)
			{
				bool		is_null;

				rowbranch_note_key_broken(key->form->oid, key->form->conrelid, false, fired->tg_trigger->tgfoid == F_RI_FKEY_RESTRICT_DEL || fired->tg_trigger->tgfoid == F_RI_FKEY_RESTRICT_UPD,
										  SPI_getbinval(SPI_tuptable->vals[nth], SPI_tuptable->tupdesc, 1, &is_null));
			}
		}
	}
	PG_FINALLY();
	{
		rowbranch_rows_given->children = NULL;
	}
	PG_END_TRY();
	SPI_finish();
	SetUserIdAndSecContext(caller, caller_context);
	return rows_found;
}

static bool
tells_children_apart(ActingKey *key)
{
	return rowbranch_have_values_met() && !only_asks(key);
}

static ChildrenThereWere *
children_there_were(ActingKey *key, TriggerData *fired, Datum *values, char *nulls)
{
	ChildrenThereWere *children = palloc(sizeof(ChildrenThereWere));
	MovedParent *before = moved_before(key, fired);
	SPIPlanPtr	plan = plan_of_the_action(key, CHILDREN_THERE_WERE);

	children->places = make_table_of_places("pg_rowbranch children of a row", sizeof(bytea *), CurrentMemoryContext);
	children->are_of_the_value_acted_on = before == NULL;
	PushCopiedSnapshot(GetLatestSnapshot());
	GetActiveSnapshot()->curcid = rowbranch_rows_given->first_command;
	if (SPI_execute_snapshot(plan, before == NULL ? values : before->first_values, before == NULL ? nulls : NULL, GetActiveSnapshot(), InvalidSnapshot,
							 true, false, 0) != SPI_OK_SELECT)
		elog(ERROR, "could not read the children of foreign key \"%s\"", NameStr(key->form->conname));
	PopActiveSnapshot();
	for (uint64 nth = 0; nth < SPI_processed; nth++)
	{
		bytea	   *place = place_now(SPI_tuptable->vals[nth], SPI_tuptable->tupdesc);

		(void) hash_search(children->places, &place, HASH_ENTER, NULL);
	}
	note_first_values(key, fired, before, values);
	return children;
}

static HTAB *
make_table_of_places(const char *name, Size entry_size, MemoryContext context)
{
	HASHCTL		by_place = {.keysize = sizeof(bytea *),.entrysize = entry_size,.hash = hash_of_place,.match = compare_places,.hcxt = context};

	return hash_create(name, 32, &by_place, HASH_ELEM | HASH_FUNCTION | HASH_COMPARE | HASH_CONTEXT);
}

static bytea *
place_now(HeapTuple child, TupleDesc columns)
{
	PlaceOfARow row;
	bool		is_null;

	if (rowbranch_branch_of_the_session() != NULL)
		return bytes_of(DatumGetHeapTupleHeader(SPI_getbinval(child, columns, 1, &is_null)));
	read_place(child, columns, 1, &row);
	if (!follow_row(&row))
		ereport(ERROR,
				(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
				 errmsg("a trigger moved a row to another partition of \"%s\" while a merge ran the actions of its foreign keys",
						get_rel_name(linitial_oid(get_partition_ancestors(row.table_oid))))));
	return bytes_of_place(InvalidOid, &row);
}

static void
read_place(HeapTuple found, TupleDesc columns, int first, PlaceOfARow *row)
{
	bool		is_null;

	memset(row, 0, sizeof(PlaceOfARow));
	row->table_oid = DatumGetObjectId(SPI_getbinval(found, columns, first, &is_null));
	row->tid = *DatumGetItemPointer(SPI_getbinval(found, columns, first + 1, &is_null));
}

static bool
follow_row(PlaceOfARow *row)
{
	bool		is_followed = true;
	bool		goes_on = true;

	while (is_followed && goes_on)
	{
		Relation	table = table_open(row->table_oid, AccessShareLock);
		TupleTableSlot *version = table_slot_create(table, NULL);

		goes_on = false;
		while (table_tuple_fetch_row_version(table, &row->tid, SnapshotAny, version) && TTS_IS_BUFFERTUPLE(version) &&
			   !table_tuple_satisfies_snapshot(table, version, SnapshotSelf))
		{
			HeapTupleHeader header = ((BufferHeapTupleTableSlot *) version)->base.tuple->t_data;

			if (HeapTupleHeaderIndicatesMovedPartitions(header))
			{
				RowElsewhere *elsewhere = hash_search(rowbranch_rows_given->rows_elsewhere, row, HASH_FIND, NULL);

				is_followed = goes_on = elsewhere != NULL;
				if (is_followed)
					*row = elsewhere->to;
				break;
			}
			if (ItemPointerEquals(&header->t_ctid, &row->tid))
				break;
			row->tid = header->t_ctid;
		}
		ExecDropSingleTupleTableSlot(version);
		table_close(table, NoLock);
	}
	return is_followed;
}

static MovedParent *
moved_before(ActingKey *key, TriggerData *fired)
{
	PlaceOfARow row;
	bytea	   *place = place_of_the_parent(key, fired, fired->tg_trigslot, &row);
	MovedParent *before;

	if (place == NULL && key->column_count > 1)
		ereport(ERROR,
				(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
				 errmsg("a merge moved a row to another partition of \"%s\", which foreign key \"%s\" references by more than one column",
						RelationGetRelationName(fired->tg_relation), NameStr(key->form->conname))));
	if (place == NULL)
		return NULL;
	before = hash_search(rowbranch_rows_given->parents_moved, &place, HASH_FIND, NULL);
	if (before != NULL || rowbranch_branch_of_the_session() != NULL || key->column_count == 1 || !was_written_by_the_merge(fired))
		return before;
	follow_moved_parents();
	return hash_search(rowbranch_rows_given->parents_moved, &place, HASH_FIND, NULL);
}

static bool
was_written_by_the_merge(TriggerData *fired)
{
	Relation	table = table_open(fired->tg_trigslot->tts_tableOid, NoLock);
	bool		is_older;

	PushCopiedSnapshot(GetLatestSnapshot());
	GetActiveSnapshot()->curcid = rowbranch_rows_given->first_command;
	is_older = table_tuple_satisfies_snapshot(table, fired->tg_trigslot, GetActiveSnapshot());
	PopActiveSnapshot();
	table_close(table, NoLock);
	return !is_older;
}

static void
follow_moved_parents(void)
{
	HTAB	   *parents = rowbranch_rows_given->parents_moved;
	HASH_SEQ_STATUS scan;
	MovedParent *parent;
	List	   *all = NIL;
	ListCell   *cell;

	hash_seq_init(&scan, parents);
	while ((parent = hash_seq_search(&scan)) != NULL)
		all = lappend(all, parent);
	foreach(cell, all)
	{
		MemoryContext caller_context;
		bytea	   *place;

		parent = lfirst(cell);
		(void) follow_row(&parent->row);
		caller_context = MemoryContextSwitchTo(rowbranch_rows_given->context);
		place = bytes_of_place(parent->constraint, &parent->row);
		MemoryContextSwitchTo(caller_context);
		(void) hash_update_hash_key(parents, parent, &place);
	}
}

static void
note_first_values(ActingKey *key, TriggerData *fired, MovedParent *before, Datum *values)
{
	MemoryContext caller_context = MemoryContextSwitchTo(rowbranch_rows_given->context);
	Datum	   *first_values = before != NULL ? before->first_values : palloc(sizeof(Datum) * 2 * key->column_count);
	PlaceOfARow row;
	bytea	   *place = place_of_the_parent(key, fired, fired->tg_newslot, &row);
	MovedParent *moved;

	for (int nth = 0; before == NULL && nth < key->column_count; nth++)
	{
		int16		length;
		bool		is_by_value;

		get_typlenbyval(key->types[nth], &length, &is_by_value);
		first_values[nth] = first_values[key->column_count + nth] = datumCopy(values[nth], is_by_value, length);
	}
	if (place != NULL)
	{
		moved = hash_search(rowbranch_rows_given->parents_moved, &place, HASH_ENTER, NULL);
		moved->place = place;
		moved->constraint = key->form->oid;
		moved->row = row;
		moved->first_values = first_values;
	}
	MemoryContextSwitchTo(caller_context);
}

static bytea *
place_of_the_parent(ActingKey *key, TriggerData *fired, TupleTableSlot *parent, PlaceOfARow *row)
{
	StringInfoData bytes;
	Bitmapset  *key_columns;

	memset(row, 0, sizeof(PlaceOfARow));
	if (rowbranch_branch_of_the_session() == NULL)
	{
		if (!OidIsValid(parent->tts_tableOid))
			return NULL;
		row->table_oid = parent->tts_tableOid;
		row->tid = parent->tts_tid;
		(void) follow_row(row);
		return bytes_of_place(key->form->oid, row);
	}
	initStringInfo(&bytes);
	appendStringInfoSpaces(&bytes, VARHDRSZ);
	appendBinaryStringInfo(&bytes, &key->form->oid, sizeof(Oid));
	key_columns = RelationGetIndexAttrBitmap(fired->tg_relation, INDEX_ATTR_BITMAP_PRIMARY_KEY);
	for (int member = -1; (member = bms_next_member(key_columns, member)) >= 0;)
	{
		AttrNumber	attno = member + FirstLowInvalidHeapAttributeNumber;
		bool		is_null;
		Datum		value = slot_getattr(parent, attno, &is_null);

		append_value(&bytes, value, TupleDescCompactAttr(parent->tts_tupleDescriptor, attno - 1));
	}
	SET_VARSIZE(bytes.data, bytes.len);
	return (bytea *) bytes.data;
}

static bytea *
bytes_of_place(Oid constraint, PlaceOfARow *row)
{
	bytea	   *bytes = palloc(VARHDRSZ + sizeof(Oid) + sizeof(PlaceOfARow));

	memcpy(VARDATA(bytes), &constraint, sizeof(Oid));
	memcpy(VARDATA(bytes) + sizeof(Oid), row, sizeof(PlaceOfARow));
	SET_VARSIZE(bytes, VARHDRSZ + sizeof(Oid) + sizeof(PlaceOfARow));
	return bytes;
}

static void
note_rows_elsewhere(SPITupleTable *moved)
{
	for (uint64 nth = 0; nth < moved->numvals; nth++)
	{
		PlaceOfARow from;
		PlaceOfARow to;

		read_place(moved->vals[nth], moved->tupdesc, 1, &from);
		read_place(moved->vals[nth], moved->tupdesc, 3, &to);
		if (from.table_oid != to.table_oid)
			((RowElsewhere *) hash_search(rowbranch_rows_given->rows_elsewhere, &from, HASH_ENTER, NULL))->to = to;
	}
}

static void
append_value(StringInfo bytes, Datum value, CompactAttribute *column)
{
	if (column->attlen == -1)
		value = PointerGetDatum(PG_DETOAST_DATUM(value));
	if (column->attbyval)
		appendBinaryStringInfo(bytes, &value, sizeof(Datum));
	else
		appendBinaryStringInfo(bytes, DatumGetPointer(value), datumGetSize(value, false, column->attlen));
}

static bytea *
bytes_of(HeapTupleHeader row)
{
	TupleDesc	columns = lookup_rowtype_tupdesc(HeapTupleHeaderGetTypeId(row), HeapTupleHeaderGetTypMod(row));
	HeapTupleData tuple = {.t_len = HeapTupleHeaderGetDatumLength(row),.t_data = row};
	StringInfoData bytes;

	initStringInfo(&bytes);
	appendStringInfoSpaces(&bytes, VARHDRSZ);
	for (int nth = 1; nth <= columns->natts; nth++)
	{
		CompactAttribute *column = TupleDescCompactAttr(columns, nth - 1);
		bool		is_null;
		Datum		value = heap_getattr(&tuple, nth, columns, &is_null);

		if (!is_null)
			append_value(&bytes, value, column);
	}
	ReleaseTupleDesc(columns);
	SET_VARSIZE(bytes.data, bytes.len);
	return (bytea *) bytes.data;
}

static uint32
hash_of_place(const void *place, Size size)
{
	bytea	   *bytes = *(bytea *const *) place;

	return hash_bytes((unsigned char *) VARDATA(bytes), VARSIZE(bytes) - VARHDRSZ);
}

static int
compare_places(const void *place, const void *other, Size size)
{
	bytea	   *bytes = *(bytea *const *) place;
	bytea	   *other_bytes = *(bytea *const *) other;

	return VARSIZE(bytes) == VARSIZE(other_bytes) ? memcmp(bytes, other_bytes, VARSIZE(bytes)) : 1;
}

Datum
rowbranch_was_a_child_of_the_row(PG_FUNCTION_ARGS)
{
	ChildrenThereWere *children = rowbranch_rows_given == NULL ? NULL : rowbranch_rows_given->children;
	PlaceOfARow row;
	bytea	   *place;

	rowbranch_require_relation(PG_GETARG_OID(0));
	if (children == NULL)
		PG_RETURN_BOOL(false);
	if (children->are_of_the_value_acted_on && !TransactionIdIsCurrentTransactionId(PG_GETARG_TRANSACTIONID(2)))
		PG_RETURN_BOOL(true);
	memset(&row, 0, sizeof(PlaceOfARow));
	row.table_oid = PG_GETARG_OID(0);
	row.tid = *PG_GETARG_ITEMPOINTER(1);
	place = bytes_of_place(InvalidOid, &row);
	PG_RETURN_BOOL(hash_search(children->places, &place, HASH_FIND, NULL) != NULL);
}

Datum
rowbranch_was_a_child_by_its_key(PG_FUNCTION_ARGS)
{
	ChildrenThereWere *children = rowbranch_rows_given == NULL ? NULL : rowbranch_rows_given->children;
	bytea	   *place;

	if (children == NULL)
		PG_RETURN_BOOL(false);
	place = bytes_of(PG_GETARG_HEAPTUPLEHEADER(0));
	PG_RETURN_BOOL(hash_search(children->places, &place, HASH_FIND, NULL) != NULL);
}

static bool
only_asks(ActingKey *key)
{
	return key->action == F_RI_FKEY_RESTRICT_DEL || key->action == F_RI_FKEY_RESTRICT_UPD || key->action == F_RI_FKEY_NOACTION_DEL;
}

static SPIPlanPtr
plan_of_the_action(ActingKey *key, ChildrenAskedFor children_asked_for)
{
	Oid			asked_for[] = {key->form->oid, key->action, children_asked_for};
	KeptAction *kept;
	bool		is_kept;

	kept = hash_search(rowbranch_rows_given->actions, asked_for, HASH_ENTER, &is_kept);
	if (!is_kept)
		kept->plan = NULL;
	if (kept->plan != NULL && !rowbranch_is_plan_for_now(kept->plan))
	{
		MemoryContext caller_context = MemoryContextSwitchTo(rowbranch_rows_given->context);

		rowbranch_rows_given->set_aside = lappend(rowbranch_rows_given->set_aside, kept->plan);
		MemoryContextSwitchTo(caller_context);
		kept->plan = NULL;
	}
	if (kept->plan == NULL)
		kept->plan = prepare_action(key, children_asked_for);
	return kept->plan;
}

bool
rowbranch_is_plan_for_now(SPIPlanPtr plan)
{
	CachedPlanSource *source = linitial(SPI_plan_get_plan_sources(plan));

	return SPI_plan_is_valid(plan) && SearchPathMatchesCurrentEnvironment(source->search_path) &&
		(!source->dependsOnRLS || (source->rewriteRoleId == GetUserId() && source->rewriteRowSecurity == row_security));
}

static SPIPlanPtr
prepare_action(ActingKey *key, ChildrenAskedFor asked_for)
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
	text = action_text(key, asked_for);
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
action_text(ActingKey *key, ChildrenAskedFor asked_for)
{
	Relation	table = table_open(key->form->conrelid, AccessShareLock);
	char	   *table_name = quote_qualified_identifier(get_namespace_name(RelationGetNamespace(table)), RelationGetRelationName(table));
	StringInfoData text;

	initStringInfo(&text);
	if (asked_for == CHILDREN_THERE_WERE)
		appendStringInfo(&text, "SELECT %s FROM %s%s x", place_of_the_child(table), table->rd_rel->relkind == RELKIND_PARTITIONED_TABLE ? "" : "ONLY ", table_name);
	else if (only_asks(key))
		appendStringInfo(&text, "SELECT (x.*)::%s FROM %s%s x", table_name, table->rd_rel->relkind == RELKIND_PARTITIONED_TABLE ? "" : "ONLY ", table_name);
	else
	{
		appendStringInfo(&text, "UPDATE %s%s x SET ", table->rd_rel->relkind == RELKIND_PARTITIONED_TABLE ? "" : "ONLY ", table_name);
		append_assignments(&text, key);
	}
	appendStringInfoString(&text, " WHERE ");
	append_key_condition(&text, key, "x");
	if (asked_for != CHILDREN_THERE_WERE && key->action != F_RI_FKEY_NOACTION_DEL && rowbranch_is_enabled_table(RelationGetRelid(table)))
	{
		appendStringInfo(&text, " AND NOT EXISTS (SELECT 1 FROM (%s) g WHERE ", rows_the_giver_reads(RelationGetRelid(table)));
		append_same_row_condition(&text, table);
		appendStringInfoString(&text, " AND ");
		append_key_condition(&text, key, "g");
		appendStringInfoString(&text, " OFFSET 0)");
	}
	if (asked_for == CHILDREN_OF_THE_ROW)
		appendStringInfo(&text, " AND rowbranch.was_a_child_of_the_row(%s%s)", place_of_the_child(table),
						 rowbranch_branch_of_the_session() == NULL ? ", x.xmin" : "");
	if (asked_for == CHILDREN_OF_THE_ROW && table->rd_rel->relkind == RELKIND_PARTITIONED_TABLE)
		appendStringInfoString(&text, " RETURNING old.tableoid, old.ctid, new.tableoid, new.ctid");
	if (only_asks(key) && pg_class_aclcheck(key->form->conrelid, table->rd_rel->relowner, ACL_UPDATE) == ACLCHECK_OK)
		appendStringInfoString(&text, " FOR KEY SHARE OF x");
	table_close(table, NoLock);
	return text.data;
}

static char *
rows_the_giver_reads(Oid table_oid)
{
	Oid			argument_types[2] = {REGCLASSOID, TEXTOID};
	Oid			function_oid = LookupFuncName(list_make2(makeString("rowbranch"), makeString("rows_of_sql")), 2, argument_types, false);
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

static char *
place_of_the_child(Relation table)
{
	Bitmapset  *key_columns = RelationGetIndexAttrBitmap(table, INDEX_ATTR_BITMAP_PRIMARY_KEY);
	StringInfoData place;

	if (rowbranch_branch_of_the_session() == NULL)
		return "x.tableoid, x.ctid";
	initStringInfo(&place);
	appendStringInfo(&place, "ROW(%u::oid", RelationGetRelid(table));
	for (int member = -1; (member = bms_next_member(key_columns, member)) >= 0;)
		appendStringInfo(&place, ", x.%s", quote_identifier(get_attname(RelationGetRelid(table), member + FirstLowInvalidHeapAttributeNumber, false)));
	appendStringInfoChar(&place, ')');
	return place.data;
}
