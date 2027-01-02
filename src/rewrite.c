#include "postgres.h"

#include "access/heaptoast.h"
#include "access/heapam.h"
#include "access/htup_details.h"
#include "access/sysattr.h"
#include "access/table.h"
#include "access/tableam.h"
#include "access/transam.h"
#include "access/xact.h"
#include "catalog/heap.h"
#include "catalog/index.h"
#include "catalog/pg_am.h"
#include "catalog/pg_constraint.h"
#include "catalog/namespace.h"
#include "catalog/pg_attribute.h"
#include "catalog/pg_collation_d.h"
#include "catalog/pg_proc.h"
#include "catalog/pg_type.h"
#include "commands/defrem.h"
#include "commands/event_trigger.h"
#include "commands/tablecmds.h"
#include "commands/trigger.h"
#include "common/int.h"
#include "executor/executor.h"
#include "executor/spi.h"
#include "miscadmin.h"
#include "nodes/makefuncs.h"
#include "nodes/nodeFuncs.h"
#include "optimizer/optimizer.h"
#include "parser/parse_coerce.h"
#include "parser/parse_collate.h"
#include "parser/parse_expr.h"
#include "parser/parse_node.h"
#include "parser/parse_relation.h"
#include "parser/parse_type.h"
#include "storage/lmgr.h"
#include "storage/lock.h"
#include "storage/procarray.h"
#include "tcop/utility.h"
#include "utils/array.h"
#include "utils/builtins.h"
#include "utils/evtcache.h"
#include "utils/fmgrprotos.h"
#include "utils/guc.h"
#include "utils/lsyscache.h"
#include "utils/rel.h"
#include "utils/relcache.h"
#include "utils/snapmgr.h"
#include "utils/syscache.h"
#include "utils/tuplestore.h"
#include "utils/typcache.h"
#include "utils/xid8.h"

#include "rowbranch.h"

#define COL_BORN_XID 0
#define COL_BORN_SEQ 1
#define COL_DIED_XID 2
#define COL_DIED_SEQ 3
#define COL_ABSENT 4
#define ANY_LAYER (-1)

typedef struct PlaceRead
{
	int32		layer;
	RowbranchPin pin;
	FullTransactionId all_seen_before;
} PlaceRead;

typedef struct Stamps
{
	int64		layer;
	int64		born_seq;
	int64		died_seq;
	FullTransactionId born_xid;
	FullTransactionId died_xid;
} Stamps;

typedef struct PlacesInOrder
{
	PlaceRead  *places;
	int			count;
	Stamps		settled_last;
	bool		was_read;
} PlacesInOrder;

typedef struct Reader
{
	char	   *name;
	bool		is_tag;
	int32		layer;
	List	   *places;
} Reader;

typedef struct Beside
{
	const char *prefix;
	int			fixed_columns;
	AttrNumber	layer_attnum;
	AttrNumber	dead_attnum;
	bool		keeps_the_past;
	const char *whose_row;
} Beside;

typedef struct Rewrite
{
	Oid			table_oid;
	AlterTableStmt *alter;
	PlannedStmt *statement;
	const char *query_string;
	List	   *followed;
	List	   *defaults_to_drop;
	List	   *computed_again;
	List	   *given_other_values;
	List	   *key_changes;
	bool		is_seen_through;
	bool		is_of_the_rows;
	bool		has_generated;
	bool		has_others;
	bool		has_stable_default;
	bool		draws;
	bool		asks_a_domain;
	RowbranchDrawing *drawing;
	const RowbranchUtilityCall *call;
	void		(*step) (struct Rewrite *rewrite, List *readers);
} Rewrite;

static const Beside relations_beside[RELATIONS_BESIDE] = {
	{"hist_", 5, InvalidAttrNumber, InvalidAttrNumber, true, "The history kept since the table was enabled has such a row, whether or not a branch or a tag still reads it."},
	{"layer_", 2, 1, 2, false, "A branch inserted, changed, deleted or locked such a row."},
	{"lhist_", 7, 6, 7, true, "A branch has or had such a row."}
};

static const char write_while_values_are_given[] = "a function called while a new column of \"%s\" gets its values cannot write \"%s\"";
static const char write_inside_a_rewrite[] = "a function called while \"%s\" is rewritten cannot write \"%s\" or lock its rows on a branch";

RowbranchRewrite rowbranch_rewrite = {0};

PG_FUNCTION_INFO_V1(rowbranch_is_given_values_by_the_statement);

static void note_the_indexes_made_deferrable(AlterTableStmt *alter);
static RowbranchIndexMadeAgain *note_an_index(Oid index_oid, const char *taken_as);
static char *name_given_again(Oid index_oid);
static bool is_noted_around_the_statement(Oid index_oid);
static bool is_held_by_a_copy(Oid index_oid);
static void let_the_server_refuse(Rewrite *rewrite);
static bool is_led_by_an_event_trigger(void);
static void go_through_the_catalog(Rewrite *rewrite, List *readers);
static void keep_the_decisions(Rewrite *rewrite);
static bool is_being_rewritten(Oid table_oid);
static bool has_new_storage_under_way(Oid relation_oid);
static void note_drawing(Oid table_oid);
static void draw_for(RowbranchDrawing *drawing);
static void give_what_was_drawn(Rewrite *rewrite, List *readers);
static void hold_to_the_domains(Rewrite *rewrite, const RowbranchBesides *beside);
static void name_whoever_reads_the_key(RowbranchDrawing *drawing, ErrorData *raised, List *readers);
static void follow(Oid table_oid);
static RelFileNumber storage_of(Oid table_oid);
static bool may_rewrite(AlterTableStmt *alter);
static bool is_a_branch_there(void);
static void sort_actions(Rewrite *rewrite);
static void sort_change_of_type(Rewrite *rewrite, Relation table, AlterTableCmd *command);
static void sort_change_of_a_key(Rewrite *rewrite, Relation table, AlterTableCmd *command, AttrNumber attnum, Oid type_oid, int32 type_modifier, bool is_the_same_value);
static void refuse_a_type_not_held_on_a_branch(Rewrite *rewrite, AttrNumber attnum, Oid type_oid);
static bool keeps_the_value(Node *changed, AttrNumber attnum);
static void sort_change_of_expression(Rewrite *rewrite, Relation table, AlterTableCmd *command);
static void sort_new_column(Rewrite *rewrite, Relation table, AlterTableCmd *command);
static char volatility_of(ColumnDef *column, Node *stated_default);
static bool is_of_the_key(Relation table, AttrNumber attnum);
static bool name_columns_alone(Node *node, Relation table);
static ParseState *parse_state_of(Relation table, const char *query_string);
static void hold_what_is_beside(Oid table_oid);
static List *readers_of_the_branches(Oid table_oid);
static ErrorData *run_apart(Rewrite *rewrite, List *readers, bool is_kept);
static void bring_in_step_for(Rewrite *rewrite, List *readers);
static bool names_a_reader(ErrorData *raised, List *readers);
static bool is_of_a_write_while_values_are_given(ErrorData *raised);
static bool is_of_a_write_inside_a_rewrite(ErrorData *raised);
static void raise_for_the_reader(Rewrite *rewrite, ErrorData *raised, List *readers);
static void tell_whose_row_it_is(ErrorData *raised, Reader *reader, Oid table_oid);
static bool asks_the_rows_of_a_domain(Node *statement);
static void run_the_call(Rewrite *rewrite, List *readers);
static char *without_what_is_beside(char *dependents);
static void name_the_table(ErrorData *raised);
static void rewrite_for(Rewrite *rewrite, List *readers);
static void make_way(Rewrite *rewrite);
static Tuplestorestate *leave_what_is_read(Rewrite *rewrite, const Beside *beside, Relation relation, List *readers, TupleDesc *columns_aside);
static bool tells_of_no_row(const Beside *beside, HeapTuple row, TupleDesc columns);
static PlacesInOrder *places_in_order(List *readers);
static int	by_layer_and_seq(const void *one, const void *other);
static bool is_read(const Beside *beside, HeapTuple row, TupleDesc columns, List *readers, PlacesInOrder *order);
static bool is_layer_read(int32 layer, List *readers);
static bool is_version_read(const Stamps *stamps, int32 layer, const PlacesInOrder *order);
static bool sees(const RowbranchPin *pin, FullTransactionId xid);
static HeapTuple key_alone(HeapTuple row, TupleDesc columns, int fixed_columns, Bitmapset *key);
static void put_back(Rewrite *rewrite, const Beside *beside, Relation relation, Tuplestorestate *aside, TupleDesc columns_aside);
static void assume_that_keys_differ(Oid table_oid);
static void alter_beside(Rewrite *rewrite, Oid beside_oid, const char *name, List *commands);
static Oid	relation_beside(const Beside *beside, Oid table_oid);
static bool is_locked_by_others(LOCKTAG *whoever_takes_a_pin);
static Reader *reader_of_the_pins_that_are_gone(void);
static bool holds(Oid relation_oid, bool waits);
static uint64 delete_versions(const Beside *beside, Oid history_oid, List *readers, Snapshot now, TransactionId seen_by_every_pin);

void
rowbranch_rewrite_what_is_beside(PlannedStmt *statement, const char *query_string)
{
	AlterTableStmt *alter = (AlterTableStmt *) statement->utilityStmt;
	Rewrite		rewrite = {.alter = alter,.statement = statement,.query_string = query_string,.step = rewrite_for};
	List	   *readers;
	ErrorData  *raised;
	bool		passed;

	rowbranch_rewrite = (RowbranchRewrite) {.is_an_alter = true,.statement = alter,.watch = rowbranch_rewrite.watch,.drawing = rowbranch_rewrite.drawing,
		.made_again_around = list_concat_copy(rowbranch_rewrite.made_again, rowbranch_rewrite.made_again_around)};
	note_the_indexes_made_deferrable(alter);
	if (alter->objtype != OBJECT_TABLE || !may_rewrite(alter))
		return;
	rewrite.table_oid = AlterTableLookupRelation(alter, AlterTableGetLockLevel(alter->cmds));
	if (!OidIsValid(rewrite.table_oid) || !rowbranch_is_enabled_table(rewrite.table_oid))
		return;
	sort_actions(&rewrite);
	rewrite.draws |= rewrite.asks_a_domain && rewrite.has_stable_default;
	rewrite.is_of_the_rows |= rewrite.asks_a_domain && !rewrite.draws;
	rewrite.has_others |= rewrite.draws ? rewrite.is_of_the_rows || rewrite.has_generated || rewrite.key_changes != NIL : rewrite.has_stable_default;
	if ((!rewrite.is_of_the_rows && !rewrite.has_generated && rewrite.key_changes == NIL && !rewrite.draws) || !is_a_branch_there())
		return;
	if (rewrite.has_others)
	{
		rowbranch_rewrite.hint = rewrite.draws ?
			"Write the other actions as statements of their own: one statement can add several columns with a volatile default, serial or an identity and others with a default or none, add and change VIRTUAL ones, and do nothing else." :
			"Write the other actions as statements of their own: beside one that rewrites the table, only a new or changed VIRTUAL column and a new column with a constant default or none are taken.";
		if (rewrite.has_generated || rewrite.key_changes != NIL || rewrite.draws)
			rowbranch_refuse_beside_a_branch(rewrite.table_oid, "be rewritten", rowbranch_rewrite.hint);
		return;
	}
	if (rewrite.followed != NIL)
		hold_what_is_beside(rewrite.table_oid);
	if (rewrite.is_of_the_rows || rewrite.has_generated || rewrite.draws)
		let_the_server_refuse(&rewrite);
	keep_the_decisions(&rewrite);
	if (rewrite.draws)
		note_drawing(rewrite.table_oid);
	if (rewrite.followed == NIL || rewrite.draws)
	{
		follow(rewrite.table_oid);
		return;
	}
	if (rewrite.key_changes != NIL)
	{
		Relation	table = table_open(rewrite.table_oid, NoLock);

		rowbranch_ask_every_key_to_stay(table, rewrite.key_changes, 0);
		table_close(table, NoLock);
	}
	readers = readers_of_the_branches(rewrite.table_oid);
	rowbranch_rewrite.is_beside_the_table = true;
	passed = rowbranch_pass_the_gate(true);
	PG_TRY();
	{
		raised = run_apart(&rewrite, readers, true);
		if (raised != NULL && (rowbranch_is_of_the_server(raised) || is_of_a_write_inside_a_rewrite(raised)))
			ReThrowError(raised);
		if (raised == NULL)
			follow(rewrite.table_oid);
		else if (run_apart(&rewrite, NIL, false) == NULL)
			raise_for_the_reader(&rewrite, raised, readers);
	}
	PG_FINALLY();
	{
		rowbranch_pass_the_gate(passed);
	}
	PG_END_TRY();
	rowbranch_rewrite.is_beside_the_table = false;
}

Datum
rowbranch_is_given_values_by_the_statement(PG_FUNCTION_ARGS)
{
	char	   *column_name = NameStr(*PG_GETARG_NAME(0));

	rowbranch_only_the_extension_body("is_given_values_by_the_statement");
	if (rowbranch_rewrite.statement == NULL)
		PG_RETURN_BOOL(false);
	foreach_node(AlterTableCmd, command, rowbranch_rewrite.statement->cmds)
	{
		if (command->subtype == AT_AddColumn && strcmp(castNode(ColumnDef, command->def)->colname, column_name) == 0)
			PG_RETURN_BOOL(true);
		if ((command->subtype == AT_AlterColumnType || command->subtype == AT_SetExpression) && strcmp(command->name, column_name) == 0)
			PG_RETURN_BOOL(true);
	}
	PG_RETURN_BOOL(false);
}

void
rowbranch_note_the_rows_rewritten(void)
{
	if (!OidIsValid(rowbranch_rewrite.followed) || storage_of(rowbranch_rewrite.followed) == rowbranch_rewrite.stored_in)
		return;
	CommandCounterIncrement();
	rowbranch_note_rewritten(rowbranch_rewrite.followed, GetCurrentCommandId(false));
	rowbranch_mark_as_replaced(rowbranch_rewrite.followed, "ALTER TABLE");
}

void
rowbranch_note_the_names_to_be_given_again(Oid table_oid)
{
	Relation	table;
	MemoryContext caller_context;

	if (!rowbranch_is_enabled_table(table_oid))
		return;
	table = RelationIdGetRelation(table_oid);
	caller_context = MemoryContextSwitchTo(TopTransactionContext);
	rowbranch_rewrite.named_to_be_made_again = NIL;
	foreach_oid(index_oid, RelationGetIndexList(table))
	{
		RowbranchIndexMadeAgain *index = palloc0(sizeof(RowbranchIndexMadeAgain));

		index->index_oid = index_oid;
		index->name = get_rel_name(index_oid);
		rowbranch_rewrite.named_to_be_made_again = lappend(rowbranch_rewrite.named_to_be_made_again, index);
	}
	MemoryContextSwitchTo(caller_context);
	RelationClose(table);
}

void
rowbranch_note_an_index_made_again(Oid index_oid)
{
	RowbranchIndexMadeAgain *index = rowbranch_rewrite.is_an_alter ? note_an_index(index_oid, NULL) : NULL;

	if (index != NULL)
		index->index_oid = InvalidOid;
}

void
rowbranch_note_an_index_that_is_back(Oid index_oid)
{
	Relation	made;

	if (rowbranch_rewrite.made_again == NIL)
		return;
	made = RelationIdGetRelation(index_oid);
	foreach_ptr(RowbranchIndexMadeAgain, index, rowbranch_rewrite.made_again)
	{
		if (!OidIsValid(index->index_oid) && RelationGetNamespace(made) == get_rel_namespace(index->table_oid) &&
			strcmp(RelationGetRelationName(made), index->name) == 0)
			index->index_oid = index_oid;
	}
	RelationClose(made);
}

static void
note_the_indexes_made_deferrable(AlterTableStmt *alter)
{
	foreach_node(AlterTableCmd, command, alter->cmds)
	{
		Constraint *constraint = (Constraint *) command->def;
		Oid			table_oid;

		if (command->subtype != AT_AddConstraint || constraint->contype != CONSTR_UNIQUE || constraint->indexname == NULL || !constraint->deferrable)
			continue;
		table_oid = AlterTableLookupRelation(alter, AlterTableGetLockLevel(alter->cmds));
		if (OidIsValid(table_oid))
			note_an_index(get_relname_relid(constraint->indexname, get_rel_namespace(table_oid)),
						  constraint->conname != NULL ? constraint->conname : constraint->indexname);
	}
}

static RowbranchIndexMadeAgain *
note_an_index(Oid index_oid, const char *taken_as)
{
	Oid			table_oid = IndexGetRelation(index_oid, true);
	RowbranchIndexMadeAgain *index;
	MemoryContext caller_context;

	if (!OidIsValid(table_oid) || !rowbranch_is_enabled_table(table_oid) ||
		(!is_noted_around_the_statement(index_oid) && !is_held_by_a_copy(index_oid)))
		return NULL;
	caller_context = MemoryContextSwitchTo(TopTransactionContext);
	index = palloc(sizeof(RowbranchIndexMadeAgain));
	index->table_oid = table_oid;
	index->index_oid = index_oid;
	index->name = name_given_again(index_oid);
	index->taken_as = taken_as != NULL ? pstrdup(taken_as) : NULL;
	rowbranch_rewrite.made_again = lappend(rowbranch_rewrite.made_again, index);
	MemoryContextSwitchTo(caller_context);
	return index;
}

static char *
name_given_again(Oid index_oid)
{
	foreach_ptr(RowbranchIndexMadeAgain, index, rowbranch_rewrite.named_to_be_made_again)
	{
		if (index->index_oid == index_oid)
			return index->name;
	}
	return get_rel_name(index_oid);
}

static bool
is_noted_around_the_statement(Oid index_oid)
{
	foreach_ptr(RowbranchIndexMadeAgain, index, rowbranch_rewrite.made_again_around)
	{
		if (index->index_oid == index_oid)
			return true;
	}
	return false;
}

static bool
is_held_by_a_copy(Oid index_oid)
{
	Oid			argument_types[1] = {REGCLASSOID};
	Datum		arguments[1] = {ObjectIdGetDatum(index_oid)};
	char	   *copy_name = TextDatumGetCString(rowbranch_call_as_the_owner_of_the_schema("copy_that_holds", 1, argument_types, arguments));

	return OidIsValid(get_relname_relid(copy_name, get_namespace_oid("rowbranch_storage", false))) ||
		list_member(rowbranch_rewrite.copies_dropped, makeString(copy_name));
}

void
rowbranch_refuse_to_lose_a_copy(void)
{
	Oid			argument_types[1] = {OIDARRAYOID};
	Datum		arguments[1];
	Datum	   *indexes;
	Datum		answer;
	Datum	   *lost_to_each;
	int			asked_about;

	if (rowbranch_rewrite.made_again == NIL)
		return;
	indexes = palloc(sizeof(Datum) * list_length(rowbranch_rewrite.made_again));
	foreach_ptr(RowbranchIndexMadeAgain, index, rowbranch_rewrite.made_again)
		indexes[foreach_current_index(index)] = ObjectIdGetDatum(index->index_oid);
	arguments[0] = PointerGetDatum(construct_array_builtin(indexes, list_length(rowbranch_rewrite.made_again), OIDOID));
	answer = rowbranch_call_as_the_owner_of_the_schema("what_copies_are_lost_to", 1, argument_types, arguments);
	if (answer == (Datum) 0)
		return;
	deconstruct_array_builtin(DatumGetArrayTypeP(answer), TEXTOID, &lost_to_each, NULL, &asked_about);
	foreach_ptr(RowbranchIndexMadeAgain, index, rowbranch_rewrite.made_again)
	{
		char	   *lost_to = TextDatumGetCString(lost_to_each[foreach_current_index(index)]);

		if (lost_to[0] == '\0')
			continue;
		if (!is_a_branch_there())
			return;
		if (strcmp(lost_to, "columns") == 0)
			rowbranch_refuse_beside_a_branch(index->table_oid, index->taken_as != NULL ?
											 psprintf("make the DEFERRABLE constraint \"%s\" of a unique index", index->taken_as) :
											 psprintf("change the type of a column under \"%s\" to an array", index->name),
											 "A DEFERRABLE UNIQUE NULLS NOT DISTINCT constraint cannot hold on a branch where it has 32 columns or more, each key column of an array type counted twice. To give it up, drop it first in a statement of its own.");
		rowbranch_refuse_beside_a_branch(index->table_oid, psprintf(strcmp(lost_to, "class") == 0 ?
																	"change a column under \"%s\" where its index takes an operator class that is not PostgreSQL's own" :
																	"change a column under \"%s\" this way", index->name),
										 "No branch could hold it afterwards. To give it up, drop it first in a statement of its own.");
	}
}

static void
let_the_server_refuse(Rewrite *rewrite)
{
	Rewrite		tried = *rewrite;
	RowbranchRewrite rewrite_of_the_statement = rowbranch_rewrite;
	RowbranchStandIn *standing_in_for_the_statement = rowbranch_standing_in;
	RowbranchStandIn stand_in = {0};
	ErrorData  *raised;
	bool		is_past_the_catalog;

	if (is_led_by_an_event_trigger())
		return;
	tried.step = go_through_the_catalog;
	rowbranch_rewrite = (RowbranchRewrite) {.tried_on = rewrite->table_oid,.hint = rewrite_of_the_statement.hint};
	rowbranch_standing_in = &stand_in;
	raised = run_apart(&tried, NIL, false);
	is_past_the_catalog = rowbranch_rewrite.is_past_the_catalog;
	rowbranch_rewrite = rewrite_of_the_statement;
	rowbranch_standing_in = standing_in_for_the_statement;
	if (raised != NULL && !is_past_the_catalog)
		ReThrowError(raised);
}

static bool
is_led_by_an_event_trigger(void)
{
	Oid			of_the_extension = get_namespace_oid("rowbranch", false);
	List	   *functions = NIL;

	foreach_ptr(EventTriggerCacheItem, trigger, EventCacheLookup(EVT_DDLCommandStart))
		functions = lappend_oid(functions, trigger->fnoid);
	foreach_oid(function_oid, functions)
	{
		if (get_func_namespace(function_oid) != of_the_extension)
			return true;
	}
	return false;
}

static void
go_through_the_catalog(Rewrite *rewrite, List *readers)
{
	AlterTableUtilityContext context = {.pstmt = rewrite->statement,.queryString = rewrite->query_string,.relid = rewrite->table_oid};
	int			settings_level = NewGUCNestLevel();

	rowbranch_quiet_event_triggers();
	(void) set_config_option("client_min_messages", "error", PGC_USERSET, PGC_S_SESSION, GUC_ACTION_SAVE, true, 0, false);
	EventTriggerInhibitCommandCollection();
	PG_TRY();
	{
		AlterTable(copyObject(rewrite->alter), AlterTableGetLockLevel(rewrite->alter->cmds), &context);
	}
	PG_FINALLY();
	{
		EventTriggerUndoInhibitCommandCollection();
	}
	PG_END_TRY();
	AtEOXact_GUC(true, settings_level);
}

void
rowbranch_stop_behind_the_catalog(void)
{
	rowbranch_rewrite.is_past_the_catalog = true;
	elog(ERROR, "the statement was tried up to the rows");
}

static void
keep_the_decisions(Rewrite *rewrite)
{
	Oid			argument_types[4] = {REGCLASSOID, INT4ARRAYOID, OIDOID, TEXTOID};
	Datum		arguments[4] = {ObjectIdGetDatum(rewrite->table_oid), 0, ObjectIdGetDatum(GetUserId()), CStringGetTextDatum(namespace_search_path)};
	Datum	   *given_other_values = palloc(sizeof(Datum) * (list_length(rewrite->given_other_values) + 1));
	RowbranchWatch *watch = palloc0(sizeof(RowbranchWatch));

	foreach_int(attnum, rewrite->given_other_values)
		given_other_values[foreach_current_index(attnum)] = Int32GetDatum(attnum);
	arguments[1] = PointerGetDatum(construct_array_builtin(given_other_values, list_length(rewrite->given_other_values), INT4OID));
	rowbranch_rewrite.rows_kept_before = rowbranch_rows_kept_so_far();
	rowbranch_rewrite.decisions_kept = TextDatumGetCString(rowbranch_call_as_the_owner_of_the_schema("keep_the_decisions", 4, argument_types, arguments));
	watch->table_oid = rewrite->table_oid;
	watch->layer_oid = relation_beside(&relations_beside[1], rewrite->table_oid);
	watch->outer = rowbranch_rewrite.watch;
	rowbranch_rewrite.watch = watch;
}

void
rowbranch_note_a_write(Oid relation_oid)
{
	for (RowbranchWatch *watch = rowbranch_rewrite.watch; watch != NULL; watch = watch->outer)
		watch->is_written |= !OidIsValid(relation_oid) || relation_oid == watch->table_oid || relation_oid == watch->layer_oid;
}

bool
rowbranch_is_getting_values(Oid relation_oid)
{
	RowbranchDrawing *drawing = rowbranch_rewrite.drawing;

	return drawing != NULL && drawing->is_under_way &&
		(relation_oid == drawing->table_oid || relation_oid == relation_beside(&relations_beside[1], drawing->table_oid));
}

void
rowbranch_refuse_a_write_while_values_are_given(void)
{
	const char *table_name = get_rel_name(rowbranch_rewrite.drawing->table_oid);

	ereport(ERROR,
			(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
			 errmsg(write_while_values_are_given, table_name, table_name),
			 errhint("Add the column first, and change the rows in a statement of its own.")));
}

void
rowbranch_refuse_a_write_inside_a_rewrite(Oid relation_oid)
{
	for (RowbranchWatch *watch = rowbranch_rewrite.watch; watch != NULL; watch = watch->outer)
	{
		const char *table_name;

		if ((relation_oid != watch->table_oid && relation_oid != watch->layer_oid) || !is_being_rewritten(watch->table_oid))
			continue;
		table_name = get_rel_name(watch->table_oid);
		ereport(ERROR,
				(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
				 errmsg(write_inside_a_rewrite, table_name, table_name),
				 errhint("Change the rows in a statement of its own.")));
	}
}

static bool
is_being_rewritten(Oid table_oid)
{
	bool		is_written_anew = has_new_storage_under_way(table_oid);

	for (int nth = 0; nth < RELATIONS_BESIDE && !is_written_anew; nth++)
		is_written_anew = has_new_storage_under_way(relation_beside(&relations_beside[nth], table_oid));
	return is_written_anew;
}

static bool
has_new_storage_under_way(Oid relation_oid)
{
	return OidIsValid(get_relname_relid(psprintf("pg_temp_%u", relation_oid), get_rel_namespace(relation_oid)));
}

void
rowbranch_renew_the_decisions(void)
{
	Oid			argument_types[4] = {REGCLASSOID, TEXTOID, OIDOID, TEXTOID};
	Datum		arguments[4];

	if (rowbranch_rewrite.decisions_kept == NULL || rowbranch_rewrite.decisions_kept[0] == '\0')
		return;
	arguments[0] = ObjectIdGetDatum(rowbranch_rewrite.followed);
	arguments[1] = CStringGetTextDatum(rowbranch_rewrite.watch->is_written ? strchr(rowbranch_rewrite.decisions_kept, ' ') : rowbranch_rewrite.decisions_kept);
	arguments[2] = ObjectIdGetDatum(GetUserId());
	arguments[3] = CStringGetTextDatum(namespace_search_path);
	CommandCounterIncrement();
	rowbranch_call_as_the_owner_of_the_schema("renew_the_decisions", 4, argument_types, arguments);
	rowbranch_drop_rows_kept_after(rowbranch_rewrite.rows_kept_before);
}

static void
note_drawing(Oid table_oid)
{
	RowbranchDrawing *drawing = palloc0(sizeof(RowbranchDrawing));
	Relation	table = table_open(table_oid, NoLock);

	drawing->table_oid = table_oid;
	drawing->columns_before = RelationGetDescr(table)->natts;
	drawing->stored_in = table->rd_locator.relNumber;
	table_close(table, NoLock);
	GetUserIdAndSecContext(&drawing->drawn_by, &drawing->security_context);
	drawing->path = pstrdup(namespace_search_path);
	drawing->refuses_writes = rowbranch_is_on_main_for_a_statement();
	drawing->outer = rowbranch_rewrite.drawing;
	rowbranch_rewrite.drawing = drawing;
}

void
rowbranch_follow_what_is_drawn(void)
{
	for (RowbranchDrawing *drawing = rowbranch_rewrite.drawing; drawing != NULL; drawing = drawing->outer)
	{
		if (!rowbranch_is_enabled_table(drawing->table_oid) || get_attname(drawing->table_oid, drawing->columns_before + 1, true) == NULL)
			continue;
		if (drawing->is_under_way || storage_of(drawing->table_oid) == drawing->stored_in)
			ereport(ERROR,
					(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
					 errmsg("a DDL command cannot run while the rows of table \"%s\", enabled for branching, get the values of a new column", get_rel_name(drawing->table_oid))));
		if (get_attname(relation_beside(&relations_beside[0], drawing->table_oid), drawing->columns_before + 1 + relations_beside[0].fixed_columns, true) == NULL)
			draw_for(drawing);
	}
}

static void
draw_for(RowbranchDrawing *drawing)
{
	Rewrite		rewrite = {.table_oid = drawing->table_oid,.drawing = drawing,.step = give_what_was_drawn};
	List	   *readers;
	ErrorData  *raised;

	CommandCounterIncrement();
	ItemPointerSetInvalid(&drawing->drawn_at);
	drawing->is_under_way = true;
	readers = readers_of_the_branches(drawing->table_oid);
	raised = run_apart(&rewrite, readers, true);
	drawing->is_under_way = false;
	if (raised != NULL && ItemPointerIsValid(&drawing->drawn_at) && !rowbranch_is_of_the_server(raised) && !rowbranch_is_of_a_write_on_main_for_a_statement(raised) && !is_of_a_write_while_values_are_given(raised))
		name_whoever_reads_the_key(drawing, raised, readers);
	if (raised != NULL)
		ReThrowError(raised);
	rowbranch_note_rewritten(relation_beside(&relations_beside[1], drawing->table_oid), GetCurrentCommandId(false));
}

static void
give_what_was_drawn(Rewrite *rewrite, List *readers)
{
	RowbranchDrawing *drawing = rewrite->drawing;
	Oid			argument_types[1] = {REGCLASSOID};
	Datum		arguments[1] = {ObjectIdGetDatum(drawing->table_oid)};
	RowbranchBesides beside;
	Tuplestorestate *aside[RELATIONS_BESIDE];
	TupleDesc	columns_aside[RELATIONS_BESIDE];
	Oid			caller;
	int			caller_security_context;
	int			settings_level;

	for (int nth = 0; nth < RELATIONS_BESIDE; nth++)
	{
		Relation	relation;

		beside.oids[nth] = relation_beside(&relations_beside[nth], drawing->table_oid);
		beside.fixed_columns[nth] = relations_beside[nth].fixed_columns;
		relation = table_open(beside.oids[nth], NoLock);
		aside[nth] = leave_what_is_read(rewrite, &relations_beside[nth], relation, readers, &columns_aside[nth]);
		table_close(relation, NoLock);
	}
	rowbranch_call_as_the_owner_of_the_schema("follow_columns_of", 1, argument_types, arguments);
	CommandCounterIncrement();
	GetUserIdAndSecContext(&caller, &caller_security_context);
	SetUserIdAndSecContext(drawing->drawn_by, drawing->security_context);
	settings_level = NewGUCNestLevel();
	(void) set_config_option("search_path", drawing->path, PGC_USERSET, PGC_S_SESSION, GUC_ACTION_SAVE, true, 0, false);
	rowbranch_go_to_main_for_a_statement(drawing->table_oid, drawing->refuses_writes);
	rowbranch_give_what_was_drawn(drawing, &beside);
	hold_to_the_domains(rewrite, &beside);
	for (int nth = 0; nth < RELATIONS_BESIDE; nth++)
	{
		Relation	relation;

		if (aside[nth] == NULL)
			continue;
		relation = table_open(beside.oids[nth], NoLock);
		put_back(rewrite, &relations_beside[nth], relation, aside[nth], columns_aside[nth]);
		table_close(relation, NoLock);
		tuplestore_end(aside[nth]);
	}
	CommandCounterIncrement();
	AtEOXact_GUC(false, settings_level);
	SetUserIdAndSecContext(caller, caller_security_context);
}

static void
hold_to_the_domains(Rewrite *rewrite, const RowbranchBesides *beside)
{
	Relation	table = table_open(rewrite->table_oid, NoLock);
	TupleDesc	columns = RelationGetDescr(table);
	List	   *domains_to_take = NIL;

	for (int nth = rewrite->drawing->columns_before; nth < columns->natts; nth++)
	{
		Form_pg_attribute column = TupleDescAttr(columns, nth);
		AlterTableCmd *take_the_domain;

		if (!DomainHasConstraints(column->atttypid))
			continue;
		take_the_domain = makeNode(AlterTableCmd);
		take_the_domain->subtype = AT_AlterColumnType;
		take_the_domain->name = pstrdup(NameStr(column->attname));
		take_the_domain->def = (Node *) makeColumnDef(take_the_domain->name, column->atttypid, column->atttypmod, column->attcollation);
		take_the_domain->behavior = DROP_RESTRICT;
		domains_to_take = lappend(domains_to_take, take_the_domain);
	}
	table_close(table, NoLock);
	if (domains_to_take == NIL)
		return;
	rowbranch_quiet_event_triggers();
	for (int nth = 0; nth < RELATIONS_BESIDE; nth++)
		alter_beside(rewrite, beside->oids[nth], get_rel_name(beside->oids[nth]), domains_to_take);
}

static void
name_whoever_reads_the_key(RowbranchDrawing *drawing, ErrorData *raised, List *readers)
{
	Relation	table = table_open(drawing->table_oid, NoLock);
	Snapshot	now = RegisterSnapshot(GetLatestSnapshot());
	RowbranchKeyFinder *finder = rowbranch_finder_of_keys(table, now);
	Relation	drawn_in = table_open(relation_beside(&relations_beside[drawing->drawn_in], drawing->table_oid), NoLock);
	TupleTableSlot *drawn_for = table_slot_create(drawn_in, NULL);
	Reader	   *whose = NULL;

	if (!table_tuple_fetch_row_version(drawn_in, &drawing->drawn_at, now, drawn_for))
		elog(ERROR, "could not find the row that a value was drawn for");
	(void) rowbranch_row_of_the_key(finder, drawn_for, relations_beside[drawing->drawn_in].fixed_columns);
	for (int nth = 0; nth < RELATIONS_BESIDE && whose == NULL; nth++)
	{
		const Beside *beside = &relations_beside[nth];
		Relation	relation = table_open(relation_beside(beside, drawing->table_oid), NoLock);
		TupleTableSlot *version = MakeSingleTupleTableSlot(RelationGetDescr(relation), &TTSOpsHeapTuple);
		TableScanDesc scan = table_beginscan(relation, now, 0, NULL);
		HeapTuple	row;

		while (whose == NULL && (row = heap_getnext(scan, ForwardScanDirection)) != NULL)
		{
			CHECK_FOR_INTERRUPTS();
			ExecStoreHeapTuple(row, version, false);
			if (!rowbranch_is_of_the_key_sought(finder, version, beside->fixed_columns) || tells_of_no_row(beside, row, RelationGetDescr(relation)))
				continue;
			foreach_ptr(Reader, reader, readers)
			{
				if (whose == NULL && is_read(beside, row, RelationGetDescr(relation), list_make1(reader), places_in_order(list_make1(reader))))
					whose = reader;
			}
		}
		table_endscan(scan);
		ExecDropSingleTupleTableSlot(version);
		table_close(relation, NoLock);
	}
	ExecDropSingleTupleTableSlot(drawn_for);
	table_close(drawn_in, NoLock);
	rowbranch_end_finding(finder);
	UnregisterSnapshot(now);
	table_close(table, NoLock);
	tell_whose_row_it_is(raised, whose, drawing->table_oid);
}

static void
follow(Oid table_oid)
{
	rowbranch_rewrite.followed = table_oid;
	rowbranch_rewrite.stored_in = storage_of(table_oid);
}

static RelFileNumber
storage_of(Oid table_oid)
{
	Relation	table = table_open(table_oid, NoLock);
	RelFileNumber stored_in = table->rd_locator.relNumber;

	table_close(table, NoLock);
	return stored_in;
}

static bool
may_rewrite(AlterTableStmt *alter)
{
	foreach_node(AlterTableCmd, command, alter->cmds)
	{
		if (command->subtype == AT_AlterColumnType || command->subtype == AT_SetExpression || command->subtype == AT_DropExpression ||
			command->subtype == AT_SetAccessMethod || command->subtype == AT_AddColumn)
			return true;
	}
	return false;
}

static bool
is_a_branch_there(void)
{
	Oid			list_oid = get_relname_relid("branch_list", get_namespace_oid("rowbranch", false));
	Relation	branches;
	Snapshot	now;
	TableScanDesc scan;
	bool		is_there;

	LockRelationOid(list_oid, ShareLock);
	branches = table_open(list_oid, NoLock);
	now = RegisterSnapshot(GetLatestSnapshot());
	scan = table_beginscan(branches, now, 0, NULL);
	is_there = heap_getnext(scan, ForwardScanDirection) != NULL;
	table_endscan(scan);
	UnregisterSnapshot(now);
	table_close(branches, NoLock);
	return is_there;
}

static void
sort_actions(Rewrite *rewrite)
{
	Relation	table = table_open(rewrite->table_oid, NoLock);

	foreach_node(AlterTableCmd, command, rewrite->alter->cmds)
	{
		if (command->subtype == AT_AlterColumnType)
			sort_change_of_type(rewrite, table, copyObject(command));
		else if (command->subtype == AT_SetExpression || command->subtype == AT_DropExpression)
			sort_change_of_expression(rewrite, table, copyObject(command));
		else if (command->subtype == AT_AddColumn)
			sort_new_column(rewrite, table, copyObject(command));
		else if (command->subtype == AT_SetAccessMethod)
			rewrite->is_of_the_rows |= get_table_am_oid(command->name != NULL ? command->name : default_table_access_method, false) != table->rd_rel->relam;
		else
			rewrite->has_others = true;
	}
	table_close(table, NoLock);
}

static void
sort_change_of_type(Rewrite *rewrite, Relation table, AlterTableCmd *command)
{
	ColumnDef  *column = castNode(ColumnDef, command->def);
	AttrNumber	attnum = get_attnum(rewrite->table_oid, command->name);
	ParseState *parse_state;
	Node	   *changed;
	Bitmapset  *columns_read = NULL;
	Oid			type_oid;
	int32		type_modifier;
	bool		is_the_same_value;

	if (attnum <= 0 || TupleDescAttr(RelationGetDescr(table), attnum - 1)->attgenerated == ATTRIBUTE_GENERATED_VIRTUAL)
		return;
	parse_state = parse_state_of(table, rewrite->query_string);
	typenameTypeIdAndMod(parse_state, column->typeName, &type_oid, &type_modifier);
	changed = column->raw_default != NULL ? transformExpr(parse_state, copyObject(column->raw_default), EXPR_KIND_ALTER_COL_TRANSFORM) :
		(Node *) makeVar(1, attnum, TupleDescAttr(RelationGetDescr(table), attnum - 1)->atttypid,
						 TupleDescAttr(RelationGetDescr(table), attnum - 1)->atttypmod, TupleDescAttr(RelationGetDescr(table), attnum - 1)->attcollation, 0);
	changed = coerce_to_target_type(parse_state, changed, exprType(changed), type_oid, type_modifier, COERCION_ASSIGNMENT, COERCE_IMPLICIT_CAST, -1);
	if (changed != NULL)
		pull_varattnos(changed, 1, &columns_read);
	if (!bms_is_empty(columns_read) && bms_next_member(columns_read, -1) <= -FirstLowInvalidHeapAttributeNumber)
		rowbranch_rewrite.hint = "A USING expression that reads the whole row or a system column is not taken.";
	if (changed == NULL || rowbranch_rewrite.hint != NULL)
	{
		rewrite->has_others = true;
		return;
	}
	assign_expr_collations(parse_state, changed);
	is_the_same_value = keeps_the_value((Node *) expression_planner((Expr *) changed), attnum);
	if (is_of_the_key(table, attnum))
	{
		sort_change_of_a_key(rewrite, table, command, attnum, type_oid, type_modifier, is_the_same_value);
		return;
	}
	if (!is_the_same_value)
	{
		refuse_a_type_not_held_on_a_branch(rewrite, attnum, type_oid);
		rewrite->is_of_the_rows = true;
		rewrite->computed_again = lappend_int(rewrite->computed_again, attnum);
	}
	if (!bms_is_subset(columns_read, bms_make_singleton(attnum - FirstLowInvalidHeapAttributeNumber)))
		rewrite->given_other_values = lappend_int(rewrite->given_other_values, attnum);
	(void) name_columns_alone(column->raw_default, table);
	rewrite->followed = lappend(rewrite->followed, command);
}

static void
sort_change_of_a_key(Rewrite *rewrite, Relation table, AlterTableCmd *command, AttrNumber attnum, Oid type_oid, int32 type_modifier, bool is_the_same_value)
{
	ColumnDef  *column = castNode(ColumnDef, command->def);
	Form_pg_attribute now = TupleDescAttr(RelationGetDescr(table), attnum - 1);
	Oid			collation = GetColumnDefCollation(NULL, column, type_oid);

	if ((is_the_same_value && now->atttypid == type_oid && now->atttypmod == type_modifier && now->attcollation == collation) || !is_a_branch_there())
		return;
	if (column->raw_default != NULL)
		rowbranch_refuse_beside_a_branch(rewrite->table_oid, psprintf("change its key column \"%s\" with USING", command->name),
										 "A key column can take another type without USING, where both types are in one operator family of the key's index.");
	refuse_a_type_not_held_on_a_branch(rewrite, attnum, type_oid);
	rewrite->key_changes = lappend(rewrite->key_changes, rowbranch_change_of_a_key(table, attnum, type_oid, type_modifier, collation));
	if (!is_the_same_value)
	{
		rewrite->is_of_the_rows = true;
		rewrite->computed_again = lappend_int(rewrite->computed_again, attnum);
	}
	rewrite->followed = lappend(rewrite->followed, command);
}

static void
refuse_a_type_not_held_on_a_branch(Rewrite *rewrite, AttrNumber attnum, Oid type_oid)
{
	Oid			argument_types[2] = {REGCLASSOID, INT4OID};
	Datum		arguments[2] = {ObjectIdGetDatum(rewrite->table_oid), Int32GetDatum(attnum)};

	if (type_oid >= FirstNormalObjectId)
		rowbranch_call_as_the_owner_of_the_schema("refuse_to_let_go_of_values", 2, argument_types, arguments);
}

static bool
keeps_the_value(Node *changed, AttrNumber attnum)
{
	while (IsA(changed, RelabelType))
		changed = (Node *) ((RelabelType *) changed)->arg;
	return IsA(changed, Var) && ((Var *) changed)->varattno == attnum;
}

static void
sort_change_of_expression(Rewrite *rewrite, Relation table, AlterTableCmd *command)
{
	AttrNumber	attnum = get_attnum(rewrite->table_oid, command->name);

	if (attnum > 0 && TupleDescAttr(RelationGetDescr(table), attnum - 1)->attgenerated == ATTRIBUTE_GENERATED_VIRTUAL)
		return;
	if (attnum <= 0 || is_of_the_key(table, attnum) || TupleDescAttr(RelationGetDescr(table), attnum - 1)->attgenerated != ATTRIBUTE_GENERATED_STORED)
	{
		rewrite->has_others = true;
		return;
	}
	rewrite->has_generated = true;
	if (command->subtype == AT_SetExpression)
	{
		rewrite->computed_again = lappend_int(rewrite->computed_again, attnum);
		(void) name_columns_alone(command->def, table);
	}
	else
		rewrite->given_other_values = lappend_int(rewrite->given_other_values, attnum);
	rewrite->followed = lappend(rewrite->followed, command);
}

static void
sort_new_column(Rewrite *rewrite, Relation table, AlterTableCmd *command)
{
	ColumnDef  *column = castNode(ColumnDef, command->def);
	Constraint *computed = NULL;
	bool		is_generated;
	char		volatility;
	Type		type = NULL;

	if (command->missing_ok && get_attnum(rewrite->table_oid, column->colname) != InvalidAttrNumber)
		return;
	foreach_node(Constraint, constraint, column->constraints)
	{
		if (constraint->contype == CONSTR_GENERATED || constraint->contype == CONSTR_DEFAULT || constraint->contype == CONSTR_IDENTITY)
			computed = constraint;
	}
	is_generated = computed != NULL && computed->contype == CONSTR_GENERATED;
	volatility = is_generated ? PROVOLATILE_IMMUTABLE : volatility_of(column, computed == NULL ? NULL : computed->raw_expr);
	if (computed != NULL && computed->contype == CONSTR_IDENTITY)
		volatility = PROVOLATILE_VOLATILE;
	if (strncmp(column->colname, "rb_", 3) == 0)
	{
		rowbranch_rewrite.hint = "A name that starts with rb_ is not taken for a column of an enabled table, with or without a branch.";
		rewrite->has_others = true;
		return;
	}
	if (volatility != PROVOLATILE_VOLATILE && (type = LookupTypeName(NULL, column->typeName, NULL, true)) != NULL && DomainHasConstraints(typeTypeId(type)))
		rewrite->asks_a_domain = true;
	if (type != NULL)
		ReleaseSysCache(type);
	rewrite->draws |= volatility == PROVOLATILE_VOLATILE;
	rewrite->has_stable_default |= volatility == PROVOLATILE_STABLE;
	column->constraints = computed == NULL ? NIL : list_make1(computed);
	if (is_generated)
	{
		rewrite->has_generated |= computed->generated_kind == ATTRIBUTE_GENERATED_STORED;
		(void) name_columns_alone(computed->raw_expr, table);
	}
	else if (computed != NULL)
	{
		AlterTableCmd *without_default = makeNode(AlterTableCmd);

		without_default->subtype = AT_ColumnDefault;
		without_default->name = column->colname;
		without_default->behavior = DROP_RESTRICT;
		rewrite->defaults_to_drop = lappend(rewrite->defaults_to_drop, without_default);
	}
	rewrite->followed = lappend(rewrite->followed, command);
}

static char
volatility_of(ColumnDef *column, Node *stated_default)
{
	Type		type = LookupTypeName(NULL, column->typeName, NULL, true);
	Oid			type_oid;
	int32		type_modifier;
	Node	   *cooked;

	if (type == NULL)
		return PROVOLATILE_VOLATILE;
	ReleaseSysCache(type);
	typenameTypeIdAndMod(NULL, column->typeName, &type_oid, &type_modifier);
	cooked = stated_default == NULL ? get_typdefault(type_oid) :
		cookDefault(make_parsestate(NULL), copyObject(stated_default), type_oid, type_modifier, column->colname, '\0');
	if (cooked == NULL)
		return PROVOLATILE_IMMUTABLE;
	cooked = (Node *) expression_planner((Expr *) cooked);
	if (contain_volatile_functions(cooked))
		return PROVOLATILE_VOLATILE;
	return contain_mutable_functions(cooked) ? PROVOLATILE_STABLE : PROVOLATILE_IMMUTABLE;
}

static bool
is_of_the_key(Relation table, AttrNumber attnum)
{
	return bms_is_member(attnum - FirstLowInvalidHeapAttributeNumber, RelationGetIndexAttrBitmap(table, INDEX_ATTR_BITMAP_PRIMARY_KEY));
}

static bool
name_columns_alone(Node *node, Relation table)
{
	ColumnRef  *named = (ColumnRef *) node;
	int			names;

	if (node == NULL)
		return false;
	if (!IsA(node, ColumnRef))
		return raw_expression_tree_walker(node, name_columns_alone, table);
	names = list_length(named->fields);
	if (names > 1 && IsA(llast(named->fields), String) && strcmp(strVal(list_nth(named->fields, names - 2)), RelationGetRelationName(table)) == 0)
		named->fields = list_make1(llast(named->fields));
	return false;
}

static ParseState *
parse_state_of(Relation table, const char *query_string)
{
	ParseState *parse_state = make_parsestate(NULL);

	parse_state->p_sourcetext = query_string;
	addNSItemToQuery(parse_state, addRangeTableEntryForRelation(parse_state, table, AccessShareLock, NULL, false, true), false, true, true);
	return parse_state;
}

static void
hold_what_is_beside(Oid table_oid)
{
	LockRelationOid(relation_beside(&relations_beside[1], table_oid), AccessExclusiveLock);
	for (int nth = 0; nth < lengthof(relations_beside); nth++)
	{
		Oid			beside_oid = relation_beside(&relations_beside[nth], table_oid);

		LockRelationOid(beside_oid, AccessExclusiveLock);
		if (AfterTriggerPendingOnRel(beside_oid))
			ereport(ERROR,
					(errcode(ERRCODE_OBJECT_IN_USE),
					 errmsg("cannot %s \"%s\" because it has pending trigger events", "ALTER TABLE", get_rel_name(table_oid))));
	}
}

static List *
readers_of_the_branches(Oid table_oid)
{
	MemoryContext caller_context = CurrentMemoryContext;
	List	   *readers = NIL;
	Reader	   *reader = NULL;
	bool		followed_in_the_caller = rowbranch_follows_what_is_there_now;
	Oid			caller;
	int			caller_security_context;

	GetUserIdAndSecContext(&caller, &caller_security_context);
	SetUserIdAndSecContext(rowbranch_owner_of_the_extension_schema(), caller_security_context | SECURITY_LOCAL_USERID_CHANGE);
	rowbranch_follows_what_is_there_now = true;
	PG_TRY();
	{
		SPI_connect();
		if (SPI_execute(psprintf("SELECT * FROM rowbranch.pins_read(%u::pg_catalog.oid)", table_oid), false, 0) != SPI_OK_SELECT)
			elog(ERROR, "could not list what the branches read");
		for (uint64 row = 0; row < SPI_processed; row++)
		{
			HeapTuple	listed = SPI_tuptable->vals[row];
			TupleDesc	columns = SPI_tuptable->tupdesc;
			MemoryContext of_the_query = MemoryContextSwitchTo(caller_context);
			PlaceRead  *place = palloc0(sizeof(PlaceRead));
			bool		is_null;
			int32		layer = DatumGetInt32(SPI_getbinval(listed, columns, 3, &is_null));

			if (reader == NULL || reader->layer != layer)
			{
				reader = palloc0(sizeof(Reader));
				reader->name = TextDatumGetCString(SPI_getbinval(listed, columns, 1, &is_null));
				reader->is_tag = DatumGetBool(SPI_getbinval(listed, columns, 2, &is_null));
				reader->layer = layer;
				readers = lappend(readers, reader);
			}
			place->layer = DatumGetInt32(SPI_getbinval(listed, columns, 4, &is_null));
			place->pin.seq = DatumGetInt64(SPI_getbinval(listed, columns, 5, &is_null));
			place->pin.xid = DatumGetFullTransactionId(SPI_getbinval(listed, columns, 6, &is_null));
			place->pin.snapshot = PointerGetDatum(PG_DETOAST_DATUM_COPY(SPI_getbinval(listed, columns, 7, &is_null)));
			reader->places = lappend(reader->places, place);
			MemoryContextSwitchTo(of_the_query);
		}
		SPI_finish();
	}
	PG_FINALLY();
	{
		rowbranch_follows_what_is_there_now = followed_in_the_caller;
		SetUserIdAndSecContext(caller, caller_security_context);
	}
	PG_END_TRY();
	return readers;
}

static ErrorData *
run_apart(Rewrite *rewrite, List *readers, bool is_kept)
{
	MemoryContext caller_context = CurrentMemoryContext;
	ResourceOwner caller_owner = CurrentResourceOwner;
	ErrorData  *volatile raised = NULL;

	BeginInternalSubTransaction(NULL);
	MemoryContextSwitchTo(caller_context);
	PG_TRY();
	{
		rewrite->is_seen_through = is_kept;
		rewrite->step(rewrite, readers);
		if (is_kept)
			ReleaseCurrentSubTransaction();
		else
			RollbackAndReleaseCurrentSubTransaction();
	}
	PG_CATCH();
	{
		MemoryContextSwitchTo(caller_context);
		raised = CopyErrorData();
		FlushErrorState();
		RollbackAndReleaseCurrentSubTransaction();
	}
	PG_END_TRY();
	MemoryContextSwitchTo(caller_context);
	CurrentResourceOwner = caller_owner;
	return raised;
}

void
rowbranch_bring_in_step_behind_a_rewrite(void)
{
	Rewrite		rewrite = {.table_oid = rowbranch_rewrite.followed,.step = bring_in_step_for};
	ErrorData  *raised;
	List	   *readers;

	rowbranch_follow_what_is_drawn();
	raised = run_apart(&rewrite, NIL, true);
	if (raised == NULL)
		return;
	if (rowbranch_is_of_the_server(raised))
		ReThrowError(raised);
	readers = readers_of_the_branches(rewrite.table_oid);
	if (!names_a_reader(raised, readers) && run_apart(&rewrite, NIL, false) == NULL)
		raise_for_the_reader(&rewrite, raised, readers);
	ReThrowError(raised);
}

static void
bring_in_step_for(Rewrite *rewrite, List *readers)
{
	AlterTableCmd *write_it_again = makeNode(AlterTableCmd);

	write_it_again->subtype = AT_SetUnLogged;
	rowbranch_rewrite.is_beside_the_table = true;
	for (int nth = 0; nth < lengthof(relations_beside) && !rewrite->is_seen_through; nth++)
	{
		const Beside *beside = &relations_beside[nth];
		Relation	relation = table_open(relation_beside(beside, rewrite->table_oid), AccessExclusiveLock);
		TupleDesc	columns_aside;

		(void) leave_what_is_read(rewrite, beside, relation, readers, &columns_aside);
		CommandCounterIncrement();
		table_close(relation, NoLock);
		alter_beside(rewrite, relation_beside(beside, rewrite->table_oid), get_rel_name(relation_beside(beside, rewrite->table_oid)), list_make1(write_it_again));
	}
	rowbranch_rewrite.is_beside_the_table = false;
	rowbranch_bring_in_step();
}

static bool
names_a_reader(ErrorData *raised, List *readers)
{
	foreach_ptr(Reader, reader, readers)
	{
		if (strstr(raised->message, psprintf(reader->is_tag ? "tag \"%s\"" : "branch \"%s\"", reader->name)) != NULL ||
			(raised->detail != NULL && strstr(raised->detail, psprintf("\"%s\"", reader->name)) != NULL))
			return true;
	}
	return false;
}

bool
rowbranch_is_of_the_server(ErrorData *raised)
{
	int			category = ERRCODE_TO_CATEGORY(raised->sqlerrcode);

	return category == ERRCODE_OPERATOR_INTERVENTION || category == ERRCODE_INSUFFICIENT_RESOURCES || category == ERRCODE_TRANSACTION_ROLLBACK ||
		category == ERRCODE_SYSTEM_ERROR || category == ERRCODE_INTERNAL_ERROR || raised->sqlerrcode == ERRCODE_LOCK_NOT_AVAILABLE;
}

static bool
is_of_a_write_while_values_are_given(ErrorData *raised)
{
	return raised->message_id != NULL && strcmp(raised->message_id, write_while_values_are_given) == 0;
}

static bool
is_of_a_write_inside_a_rewrite(ErrorData *raised)
{
	return raised->message_id != NULL && strcmp(raised->message_id, write_inside_a_rewrite) == 0;
}

static void
raise_for_the_reader(Rewrite *rewrite, ErrorData *raised, List *readers)
{
	bool		is_narrowed = false;
	ErrorData  *raised_for_the_last;

	while (list_length(readers) > 1)
	{
		List	   *older = list_copy_head(readers, list_length(readers) / 2);

		readers = run_apart(rewrite, older, false) != NULL ? older : list_copy_tail(readers, list_length(older));
		is_narrowed = true;
	}
	raised_for_the_last = is_narrowed ? run_apart(rewrite, readers, false) : NULL;
	if (raised_for_the_last != NULL)
		raised = raised_for_the_last;
	tell_whose_row_it_is(raised, linitial(readers), rewrite->table_oid);
	ReThrowError(raised);
}

static void
tell_whose_row_it_is(ErrorData *raised, Reader *reader, Oid table_oid)
{
	char	   *whose_row;

	if (reader == NULL)
		whose_row = psprintf("No branch and no tag shows such a row of table \"%s\" any more.", get_rel_name(table_oid));
	else
		whose_row = psprintf(reader->is_tag ? "Tag \"%s\" shows such a row of table \"%s\"." : "Branch \"%s\" reads or changed such a row of table \"%s\".",
							 reader->name, get_rel_name(table_oid));
	raised->detail = raised->detail == NULL ? whose_row : psprintf("%s\n%s", raised->detail, whose_row);
}

void
rowbranch_run_utility(const RowbranchUtilityCall *call)
{
	Rewrite		rewrite = {.call = call,.step = run_the_call};
	ErrorData  *raised;

	if (!asks_the_rows_of_a_domain(call->statement->utilityStmt))
	{
		run_the_call(&rewrite, NIL);
		return;
	}
	raised = run_apart(&rewrite, NIL, true);
	if (raised == NULL)
		return;
	name_the_table(raised);
	ReThrowError(raised);
}

static bool
asks_the_rows_of_a_domain(Node *statement)
{
	AlterDomainStmt *alter = (AlterDomainStmt *) statement;

	return IsA(statement, AlterDomainStmt) && (alter->subtype == 'O' || alter->subtype == 'C' || alter->subtype == 'V');
}

static void
run_the_call(Rewrite *rewrite, List *readers)
{
	const RowbranchUtilityCall *call = rewrite->call;
	MemoryContext caller_context = CurrentMemoryContext;

	PG_TRY();
	{
		call->run(call->statement, call->query_string, call->read_only_tree, call->context, call->params, call->query_environment, call->dest, call->completion);
	}
	PG_CATCH();
	{
		ErrorData  *raised;

		if (geterrcode() != ERRCODE_DEPENDENT_OBJECTS_STILL_EXIST)
			PG_RE_THROW();
		MemoryContextSwitchTo(caller_context);
		raised = CopyErrorData();
		FlushErrorState();
		raised->detail = without_what_is_beside(raised->detail);
		raised->detail_log = without_what_is_beside(raised->detail_log);
		ReThrowError(raised);
	}
	PG_END_TRY();
}

static char *
without_what_is_beside(char *dependents)
{
	StringInfoData left;
	char	   *rest;

	if (dependents == NULL)
		return NULL;
	initStringInfo(&left);
	for (char *line = strtok_r(pstrdup(dependents), "\n", &rest); line != NULL; line = strtok_r(NULL, "\n", &rest))
	{
		if (strstr(line, "rowbranch_storage.") == NULL)
			appendStringInfo(&left, "%s%s", left.len > 0 ? "\n" : "", line);
	}
	return left.len > 0 ? left.data : dependents;
}

static void
name_the_table(ErrorData *raised)
{
	bool		is_about_a_row = raised->table_name != NULL;
	char	   *naming = is_about_a_row ? raised->table_name : raised->message;

	if (is_about_a_row && (raised->schema_name == NULL || strcmp(raised->schema_name, "rowbranch_storage") != 0))
		return;
	if (!is_about_a_row && raised->sqlerrcode != ERRCODE_FEATURE_NOT_SUPPORTED)
		return;
	for (int nth = 0; nth < lengthof(relations_beside); nth++)
	{
		const Beside *beside = &relations_beside[nth];

		for (char *named = strstr(naming, beside->prefix); named != NULL; named = strstr(named + 1, beside->prefix))
		{
			char	   *digits = named + strlen(beside->prefix);
			Oid			table_oid = atooid(digits);
			char	   *table_name;

			if (named > naming && (isalnum((unsigned char) named[-1]) || named[-1] == '_'))
				continue;
			if (!is_about_a_row && digits[strspn(digits, "0123456789")] != '.')
				continue;
			table_name = rowbranch_is_enabled_table(table_oid) ? get_rel_name(table_oid) : NULL;
			if (table_name == NULL)
				continue;
			raised->message = TextDatumGetCString(DirectFunctionCall3Coll(replace_text, C_COLLATION_OID, CStringGetTextDatum(raised->message),
																		  CStringGetTextDatum(psprintf("%s%u", beside->prefix, table_oid)), CStringGetTextDatum(table_name)));
			if (is_about_a_row)
			{
				raised->schema_name = get_namespace_name(get_rel_namespace(table_oid));
				raised->table_name = table_name;
				raised->detail = pstrdup(beside->whose_row);
			}
			return;
		}
	}
}

static void
rewrite_for(Rewrite *rewrite, List *readers)
{
	if (rewrite->computed_again != NIL)
		make_way(rewrite);
	for (int nth = 0; nth < lengthof(relations_beside); nth++)
	{
		const Beside *beside = &relations_beside[nth];
		Oid			beside_oid = relation_beside(beside, rewrite->table_oid);
		const char *name = get_rel_name(beside_oid);
		Relation	relation = table_open(beside_oid, AccessExclusiveLock);
		TupleDesc	columns_aside = NULL;
		Tuplestorestate *aside = leave_what_is_read(rewrite, beside, relation, readers, &columns_aside);

		CommandCounterIncrement();
		if (rewrite->key_changes != NIL)
			rowbranch_ask_every_key_to_stay(relation, rewrite->key_changes, beside->fixed_columns);
		table_close(relation, NoLock);
		alter_beside(rewrite, beside_oid, name, rewrite->followed);
		if (rewrite->defaults_to_drop != NIL)
			alter_beside(rewrite, beside_oid, name, rewrite->defaults_to_drop);
		if (!beside->keeps_the_past)
			rowbranch_note_rewritten(beside_oid, GetCurrentCommandId(false));
		if (aside == NULL)
			continue;
		relation = table_open(beside_oid, NoLock);
		put_back(rewrite, beside, relation, aside, columns_aside);
		table_close(relation, NoLock);
		tuplestore_end(aside);
		CommandCounterIncrement();
	}
	if (rewrite->key_changes != NIL)
		assume_that_keys_differ(rewrite->table_oid);
}

static void
make_way(Rewrite *rewrite)
{
	Oid			argument_types[2] = {REGCLASSOID, INT4ARRAYOID};
	Datum		arguments[2];
	Datum	   *attnums = palloc(sizeof(Datum) * list_length(rewrite->computed_again));
	int			columns = 0;

	foreach_int(attnum, rewrite->computed_again)
		attnums[columns++] = Int32GetDatum(attnum);
	arguments[0] = ObjectIdGetDatum(rewrite->table_oid);
	arguments[1] = PointerGetDatum(construct_array_builtin(attnums, columns, INT4OID));
	rowbranch_call_as_the_owner_of_the_schema("make_way_for_a_rewrite", 2, argument_types, arguments);
	CommandCounterIncrement();
}

static Tuplestorestate *
leave_what_is_read(Rewrite *rewrite, const Beside *beside, Relation relation, List *readers, TupleDesc *columns_aside)
{
	TupleDesc	columns = RelationGetDescr(relation);
	Tuplestorestate *aside = NULL;
	Relation	table;
	PlacesInOrder *order = places_in_order(readers);
	Bitmapset  *key;
	Snapshot	now;
	TableScanDesc scan;
	HeapTuple	row;

	if (rewrite->is_seen_through && !beside->keeps_the_past)
		return NULL;
	table = table_open(rewrite->table_oid, NoLock);
	key = RelationGetIndexAttrBitmap(table, INDEX_ATTR_BITMAP_PRIMARY_KEY);
	now = RegisterSnapshot(GetLatestSnapshot());
	scan = table_beginscan(relation, now, 0, NULL);
	while ((row = heap_getnext(scan, ForwardScanDirection)) != NULL)
	{
		bool		is_left = is_read(beside, row, columns, readers, order);
		bool		is_null;
		HeapTuple	alone;

		CHECK_FOR_INTERRUPTS();
		if (is_left && rewrite->key_changes != NIL && beside->layer_attnum == InvalidAttrNumber &&
			DatumGetBool(heap_getattr(row, COL_ABSENT + 1, columns, &is_null)) && !rowbranch_has_a_row_of_the_key(table, row, columns, beside->fixed_columns, now))
			is_left = false;
		if (is_left && tells_of_no_row(beside, row, columns))
		{
			if (aside == NULL)
			{
				aside = tuplestore_begin_heap(false, false, work_mem);
				*columns_aside = CreateTupleDescCopy(columns);
			}
			alone = key_alone(row, columns, beside->fixed_columns, key);
			tuplestore_puttuple(aside, alone);
			heap_freetuple(alone);
			is_left = false;
		}
		if (!is_left)
			simple_table_tuple_delete(relation, &row->t_self, now);
	}
	table_endscan(scan);
	UnregisterSnapshot(now);
	table_close(table, NoLock);
	return aside;
}

Snapshot
rowbranch_snapshot_ahead_of_the_pins(bool waits, TransactionId *seen_by_every_pin)
{
	LOCKTAG		whoever_takes_a_pin;
	Snapshot	ahead_of_the_pins;

	CommandCounterIncrement();
	ahead_of_the_pins = RegisterSnapshot(GetLatestSnapshot());
	*seen_by_every_pin = rowbranch_is_a_pin_reserved() ? GetOldestNonRemovableTransactionId(NULL) : InvalidTransactionId;
	SET_LOCKTAG_RELATION(whoever_takes_a_pin, MyDatabaseId, get_relname_relid("branch_list", get_namespace_oid("rowbranch", false)));
	if (waits)
		WaitForLockers(whoever_takes_a_pin, ShareLock, false);
	else if (is_locked_by_others(&whoever_takes_a_pin))
	{
		UnregisterSnapshot(ahead_of_the_pins);
		return NULL;
	}
	return ahead_of_the_pins;
}

static bool
is_locked_by_others(LOCKTAG *whoever_takes_a_pin)
{
	int			others = 0;

	(void) GetLockConflicts(whoever_takes_a_pin, ShareLock, &others);
	return others > 0;
}

uint64
rowbranch_delete_what_is_not_read(Oid table_oid, Snapshot ahead_of_the_pins, TransactionId seen_by_every_pin, bool waits)
{
	List	   *readers = readers_of_the_branches(table_oid);
	uint64		deleted = 0;

	readers = lappend(readers, reader_of_the_pins_that_are_gone());
	for (int nth = 0; nth < lengthof(relations_beside); nth++)
	{
		const Beside *beside = &relations_beside[nth];
		Oid			history_oid = relation_beside(beside, table_oid);
		uint64		deleted_here;

		if (!beside->keeps_the_past || !holds(history_oid, waits))
			continue;
		deleted_here = delete_versions(beside, history_oid, readers, ahead_of_the_pins, seen_by_every_pin);
		if (deleted_here == 0 && !waits)
			UnlockRelationOid(history_oid, RowExclusiveLock);
		deleted += deleted_here;
	}
	return deleted;
}

static Reader *
reader_of_the_pins_that_are_gone(void)
{
	Reader	   *reader = palloc0(sizeof(Reader));
	Relation	pins = table_open(get_relname_relid("pins", get_namespace_oid("rowbranch", false)), AccessShareLock);
	TupleDesc	columns = RelationGetDescr(pins);
	TransactionId seen_by_all = GetOldestNonRemovableTransactionId(pins);
	TableScanDesc scan = table_beginscan(pins, SnapshotAny, 0, NULL);
	HeapTuple	pin;

	reader->layer = ANY_LAYER;
	while ((pin = heap_getnext(scan, ForwardScanDirection)) != NULL)
	{
		uint16		infomask = pin->t_data->t_infomask;
		PlaceRead  *place;
		bool		is_null;

		if ((infomask & HEAP_XMAX_INVALID) || HEAP_XMAX_IS_LOCKED_ONLY(infomask) ||
			TransactionIdPrecedes(HeapTupleHeaderGetUpdateXid(pin->t_data), seen_by_all))
			continue;
		place = palloc0(sizeof(PlaceRead));
		place->layer = ANY_LAYER;
		place->pin.seq = DatumGetInt64(heap_getattr(pin, 1, columns, &is_null));
		place->pin.snapshot = PointerGetDatum(PG_DETOAST_DATUM_COPY(heap_getattr(pin, 2, columns, &is_null)));
		place->pin.xid = DatumGetFullTransactionId(heap_getattr(pin, 3, columns, &is_null));
		reader->places = lappend(reader->places, place);
	}
	table_endscan(scan);
	table_close(pins, AccessShareLock);
	return reader;
}

static bool
holds(Oid relation_oid, bool waits)
{
	if (!waits)
		return ConditionalLockRelationOid(relation_oid, RowExclusiveLock);
	LockRelationOid(relation_oid, RowExclusiveLock);
	return true;
}

static uint64
delete_versions(const Beside *beside, Oid history_oid, List *readers, Snapshot now, TransactionId seen_by_every_pin)
{
	Relation	history = table_open(history_oid, NoLock);
	PlacesInOrder *order = places_in_order(readers);
	FullTransactionId of_this_transaction = GetTopFullTransactionIdIfAny();
	TableScanDesc scan;
	HeapTuple	row;
	uint64		deleted = 0;

	scan = table_beginscan(history, now, 0, NULL);
	while ((row = heap_getnext(scan, ForwardScanDirection)) != NULL)
	{
		TupleDesc	columns = RelationGetDescr(history);
		bool		is_null;

		CHECK_FOR_INTERRUPTS();
		if (is_read(beside, row, columns, readers, order))
		{
			Assert(!rowbranch_no_pin_can_need(DatumGetInt64(heap_getattr(row, COL_BORN_SEQ + 1, columns, &is_null))));
			continue;
		}
		if (TransactionIdIsValid(seen_by_every_pin) && !TransactionIdPrecedes(HeapTupleHeaderGetXmin(row->t_data), seen_by_every_pin))
			continue;
		if (FullTransactionIdEquals(DatumGetFullTransactionId(heap_getattr(row, COL_DIED_XID + 1, columns, &is_null)), of_this_transaction))
			continue;
		if (rowbranch_delete_record(history, &row->t_self, now))
			deleted++;
	}
	table_endscan(scan);
	table_close(history, NoLock);
	return deleted;
}

static bool
tells_of_no_row(const Beside *beside, HeapTuple row, TupleDesc columns)
{
	bool		is_null;

	return beside->keeps_the_past &&
		(DatumGetBool(heap_getattr(row, COL_ABSENT + 1, columns, &is_null)) ||
		 (beside->dead_attnum != InvalidAttrNumber && DatumGetBool(heap_getattr(row, beside->dead_attnum, columns, &is_null))));
}

static PlacesInOrder *
places_in_order(List *readers)
{
	PlacesInOrder *order = palloc0(sizeof(PlacesInOrder));
	int			places = 0;

	foreach_ptr(Reader, reader, readers)
		places += list_length(reader->places);
	order->places = palloc_array(PlaceRead, places);
	foreach_ptr(Reader, reader, readers)
	{
		foreach_ptr(PlaceRead, place, reader->places)
			order->places[order->count++] = *place;
	}
	qsort(order->places, order->count, sizeof(PlaceRead), by_layer_and_seq);
	for (int nth = order->count - 1; nth >= 0; nth--)
	{
		PlaceRead  *place = &order->places[nth];

		place->all_seen_before = DatumGetFullTransactionId(DirectFunctionCall1(pg_snapshot_xmin, place->pin.snapshot));
		if (nth + 1 < order->count && place[1].layer == place->layer && FullTransactionIdPrecedes(place[1].all_seen_before, place->all_seen_before))
			place->all_seen_before = place[1].all_seen_before;
	}
	order->settled_last.layer = ANY_LAYER;
	return order;
}

static int
by_layer_and_seq(const void *one, const void *other)
{
	const PlaceRead *place = one;
	const PlaceRead *other_place = other;

	if (place->layer != other_place->layer)
		return pg_cmp_s32(place->layer, other_place->layer);
	return pg_cmp_s64(place->pin.seq, other_place->pin.seq);
}

static bool
is_read(const Beside *beside, HeapTuple row, TupleDesc columns, List *readers, PlacesInOrder *order)
{
	bool		is_null;
	int32		layer = beside->layer_attnum == InvalidAttrNumber ? 0 : DatumGetInt32(heap_getattr(row, beside->layer_attnum, columns, &is_null));
	Stamps		stamps;

	if (!beside->keeps_the_past)
		return is_layer_read(layer, readers);
	stamps.layer = layer;
	stamps.born_xid = DatumGetFullTransactionId(heap_getattr(row, COL_BORN_XID + 1, columns, &is_null));
	stamps.born_seq = DatumGetInt64(heap_getattr(row, COL_BORN_SEQ + 1, columns, &is_null));
	stamps.died_xid = DatumGetFullTransactionId(heap_getattr(row, COL_DIED_XID + 1, columns, &is_null));
	stamps.died_seq = DatumGetInt64(heap_getattr(row, COL_DIED_SEQ + 1, columns, &is_null));
	if (memcmp(&stamps, &order->settled_last, sizeof(Stamps)) != 0)
	{
		order->was_read = is_version_read(&stamps, layer, order) || is_version_read(&stamps, ANY_LAYER, order);
		order->settled_last = stamps;
	}
	return order->was_read;
}

static bool
is_layer_read(int32 layer, List *readers)
{
	foreach_ptr(Reader, reader, readers)
	{
		if (reader->layer == layer)
			return true;
		foreach_ptr(PlaceRead, place, reader->places)
		{
			if (place->layer == layer)
				return true;
		}
	}
	return false;
}

static bool
is_version_read(const Stamps *stamps, int32 layer, const PlacesInOrder *order)
{
	int			first = 0;
	int			after_the_last = order->count;

	while (first < after_the_last)
	{
		int			middle = (first + after_the_last) / 2;
		const PlaceRead *place = &order->places[middle];

		if (place->layer < layer || (place->layer == layer && place->pin.seq < stamps->born_seq))
			first = middle + 1;
		else
			after_the_last = middle;
	}
	for (int nth = first; nth < order->count && order->places[nth].layer == layer; nth++)
	{
		const PlaceRead *place = &order->places[nth];
		bool		died_ahead = stamps->died_seq <= place->pin.seq;

		if (FullTransactionIdPrecedes(stamps->died_xid, place->all_seen_before))
			return false;
		if (sees(&place->pin, stamps->born_xid) && !(died_ahead && sees(&place->pin, stamps->died_xid)))
			return true;
	}
	return false;
}

static bool
sees(const RowbranchPin *pin, FullTransactionId xid)
{
	return FullTransactionIdEquals(xid, pin->xid) ||
		DatumGetBool(DirectFunctionCall2(pg_visible_in_snapshot, FullTransactionIdGetDatum(xid), pin->snapshot));
}

static HeapTuple
key_alone(HeapTuple row, TupleDesc columns, int fixed_columns, Bitmapset *key)
{
	Datum	   *values = palloc(sizeof(Datum) * columns->natts);
	bool	   *nulls = palloc(sizeof(bool) * columns->natts);
	HeapTuple	alone;

	heap_deform_tuple(row, columns, values, nulls);
	for (int column = fixed_columns; column < columns->natts; column++)
	{
		if (!bms_is_member(column + 1 - fixed_columns - FirstLowInvalidHeapAttributeNumber, key))
			nulls[column] = true;
	}
	alone = heap_form_tuple(columns, values, nulls);
	if (HeapTupleHasExternal(alone))
		alone = toast_flatten_tuple(alone, columns);
	pfree(values);
	pfree(nulls);
	return alone;
}

static void
put_back(Rewrite *rewrite, const Beside *beside, Relation relation, Tuplestorestate *aside, TupleDesc columns_aside)
{
	EState	   *estate = CreateExecutorState();
	RowbranchKeyChanger *changer = rowbranch_changer_of_keys(rewrite->key_changes, beside->fixed_columns);
	ResultRelInfo *put_into = makeNode(ResultRelInfo);
	TupleTableSlot *kept = MakeSingleTupleTableSlot(columns_aside, &TTSOpsMinimalTuple);
	TupleTableSlot *row = MakeSingleTupleTableSlot(RelationGetDescr(relation), &TTSOpsVirtual);

	InitResultRelInfo(put_into, relation, 0, NULL, 0);
	ExecOpenIndices(put_into, false);
	while (tuplestore_gettupleslot(aside, true, false, kept))
	{
		CHECK_FOR_INTERRUPTS();
		slot_getallattrs(kept);
		ExecStoreAllNullTuple(row);
		memcpy(row->tts_values, kept->tts_values, sizeof(Datum) * columns_aside->natts);
		memcpy(row->tts_isnull, kept->tts_isnull, sizeof(bool) * columns_aside->natts);
		rowbranch_change_the_key(changer, kept, row);
		simple_table_tuple_insert(relation, row);
		if (put_into->ri_NumIndices > 0)
			ExecInsertIndexTuples(put_into, row, estate, false, false, NULL, NIL, false);
		ResetPerTupleExprContext(estate);
	}
	ExecCloseIndices(put_into);
	rowbranch_end_changing_keys(changer);
	ExecDropSingleTupleTableSlot(row);
	ExecDropSingleTupleTableSlot(kept);
	FreeExecutorState(estate);
}

static void
assume_that_keys_differ(Oid table_oid)
{
	Oid			argument_types[1] = {REGCLASSOID};
	Datum		arguments[1] = {ObjectIdGetDatum(table_oid)};

	rowbranch_call_as_the_owner_of_the_schema("assume_that_keys_differ", 1, argument_types, arguments);
}

static void
alter_beside(Rewrite *rewrite, Oid beside_oid, const char *name, List *commands)
{
	AlterTableStmt *same = makeNode(AlterTableStmt);
	AlterTableUtilityContext context = {.pstmt = rewrite->statement,.queryString = rewrite->query_string,.relid = beside_oid};

	same->relation = makeRangeVar("rowbranch_storage", pstrdup(name), -1);
	same->cmds = copyObject(commands);
	same->objtype = OBJECT_TABLE;
	EventTriggerInhibitCommandCollection();
	PG_TRY();
	{
		rowbranch_drop_copies_without_some_versions(beside_oid);
		AlterTable(same, AccessExclusiveLock, &context);
	}
	PG_FINALLY();
	{
		EventTriggerUndoInhibitCommandCollection();
	}
	PG_END_TRY();
	CommandCounterIncrement();
	rowbranch_leave_rechecks_to_the_relay(beside_oid);
}

static Oid
relation_beside(const Beside *beside, Oid table_oid)
{
	return get_relname_relid(psprintf("%s%u", beside->prefix, table_oid), get_namespace_oid("rowbranch_storage", false));
}
