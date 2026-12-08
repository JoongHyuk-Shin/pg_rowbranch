#include "postgres.h"

#include "access/genam.h"
#include "access/htup_details.h"
#include "access/relation.h"
#include "access/stratnum.h"
#include "access/table.h"
#include "catalog/dependency.h"
#include "catalog/indexing.h"
#include "catalog/namespace.h"
#include "catalog/pg_class_d.h"
#include "catalog/pg_collation.h"
#include "catalog/pg_constraint.h"
#include "catalog/pg_operator.h"
#include "catalog/pg_type_d.h"
#include "commands/trigger.h"
#include "fmgr.h"
#include "miscadmin.h"
#include "nodes/makefuncs.h"
#include "nodes/nodeFuncs.h"
#include "optimizer/optimizer.h"
#include "parser/analyze.h"
#include "parser/parse_coerce.h"
#include "parser/parse_collate.h"
#include "parser/parse_expr.h"
#include "parser/parse_relation.h"
#include "parser/parse_target.h"
#include "parser/parser.h"
#include "parser/parsetree.h"
#include "rewrite/rewriteHandler.h"
#include "rewrite/rewriteManip.h"
#include "rewrite/rowsecurity.h"
#include "utils/acl.h"
#include "utils/builtins.h"
#include "utils/fmgroids.h"
#include "utils/guc.h"
#include "utils/lsyscache.h"
#include "utils/rel.h"
#include "utils/ruleutils.h"
#include "utils/syscache.h"

#include "alter.h"
#include "constraints.h"
#include "current_branch.h"
#include "indexes.h"
#include "live_checks.h"
#include "locks.h"
#include "upsert.h"
#include "policies.h"
#include "proposed.h"
#include "same.h"
#include "triggers.h"
#include "writes.h"

#define INTERNAL_PREFIX "rowbranch_"
#define INTERNAL_NAME(target, name) psprintf("%s%s", (target)->prefix, name)
#define SOURCE_ALIAS(target) INTERNAL_NAME(target, "excluded")
#define EARLIER_ALIAS(target) INTERNAL_NAME(target, "earlier")
#define PROPOSED_CTE(target) INTERNAL_NAME(target, "proposed")
#define ORDER_COLUMN(target) INTERNAL_NAME(target, "order")
#define FREE_CTE(target) INTERNAL_NAME(target, "free")
#define KEPT_CTE(target) INTERNAL_NAME(target, "kept")
#define RAW_ALIAS "rowbranch_source"
#define GIVEN_ALIAS "rowbranch_given"
#define FIRED_ALIAS "rowbranch_fired"
#define FIRED_COLUMN "rowbranch_row"
#define CHECKED_ALIAS "rowbranch_checked"
#define CHECK_MARK "rowbranch_check"
#define EXCLUDED_ALIAS "excluded"
#define OWN_ALIAS "rowbranch_own"
#define WAS_ALIAS "rowbranch_was"
#define SEEN_ALIAS "rowbranch_seen"
#define HOLD_MARK "rowbranch_hold"
#define CLAIM_MARK "rowbranch_claim"
#define MATCH_MARK "match_mark"
#define CODE_EXISTING "rowbranch_code_existing"
#define CODE_PROPOSED "rowbranch_code_proposed"

typedef struct UpsertTarget
{
	Relation	view;
	Relation	data;
	List	   *columns;
	List	   *view_columns;
	List	   *keys;
	List	   *generated;
	List	   *referenced;
	bool		has_unique;
	bool		is_main_only;
	bool		is_streamed;
	List	   *given;
	List	   *given_cols;
	List	   *given_mark;
	List	   *met_mark;
	List	   *set_mark;
	List	   *arbiters;
	bool		is_values;
	bool		is_single;
	bool		draws_identity;
	char	   *refname;
	char	   *prefix;
	OnConflictExpr *conflict;
	Index		result_relation;
	List	   *computed_refs;
	ColumnRef  *check_ref;
	ColumnRef  *fired_ref;
	List	   *conflict_read_aliases;
	bool		is_stored_as_given;
	struct StoredTables *stored;
	List	   *arbiter_oids;
	ColumnRef  *hold_ref;
	ColumnRef  *claim_ref;
	PreParseColumnRefHook previous_hook;
} UpsertTarget;

typedef struct StoredTables
{
	Query	   *statement;
	List	   *as_given;
} StoredTables;

typedef struct ColumnRead
{
	Index		varno;
	AttrNumber	attno;
	Index		levels_up;
} ColumnRead;

typedef struct GivenRow
{
	ParseState *pstate;
	UpsertTarget *target;
} GivenRow;

typedef struct GivenItems
{
	List	   *raw;
	List	   *analyzed;
} GivenItems;

typedef struct GivenRef
{
	ColumnRef	ref;
	GivenItems *items;
	int			number;
} GivenRef;

typedef struct SetRef
{
	ColumnRef	ref;
	Node	   *value;
	AttrNumber	attnum;
} SetRef;

typedef struct MetRef
{
	ColumnRef	ref;
	const char *proposed;
	Node	   *where;
	bool		is_ordered;
	bool		is_triggered;
} MetRef;

typedef struct ViewColumns
{
	List	   *view_names;
	List	   *base_names;
	const char *refname;
} ViewColumns;

#define MAX_VIEW_LEVELS 32

typedef struct ViewLevel
{
	Relation	view;
	Query	   *viewquery;
	Index		base_index;
	Oid			base;
	Oid			checker;
} ViewLevel;

typedef struct LevelsBelow
{
	List	   *levels;
	int			first;
} LevelsBelow;

typedef struct CodeSides
{
	UpsertTarget *target;
	const char *existing;
	bool		is_proposed;
	const char *proposed;
} CodeSides;

typedef struct CallerHooks
{
	PreParseColumnRefHook pre;
	PostParseColumnRefHook post;
	ParseParamRefHook param;
	CoerceParamHook coerce;
	void	   *state;
} CallerHooks;

static post_parse_analyze_hook_type prev_post_parse_analyze_hook = NULL;
static UpsertTarget *analyzed_target = NULL;

PG_FUNCTION_INFO_V1(rowbranch_name_constraints);
PG_FUNCTION_INFO_V1(rowbranch_view_conflict);

static void rowbranch_post_parse_analyze(ParseState *pstate, Query *query, JumbleState *jstate);
static Oid	branch_data_of(Query *query);
static bool reads_storage(Node *node, void *context);
static void rewrite_upsert_as_merge(ParseState *pstate, Query *query, PolicyWrite *write, ParseLoc location, StoredTables *stored);
static void rewrite_upsert_as_merge_of(ParseState *pstate, ParseState *parent, Query *query, InsertStmt *insert,
									   UpsertTarget *target);
static void rewrite_upsert_ctes(ParseState *pstate, Query *query, ParseLoc location, StoredTables *stored);
static Oid	view_upsert_data(Query *query);
static Oid	view_levels(Oid relid, List **levels);
static bool is_simple_view(Relation view);
static void close_levels(List *levels);
static ViewColumns level_columns(ViewLevel *level, const char *refname);
static void rewrite_view_upsert(ParseState *pstate, ParseState *parent, Query *query, InsertStmt *raw, Oid data, StoredTables *stored);
static void merge_as_schema_owner(ParseState *pstate, ParseState *parent, Query *query, InsertStmt *insert, UpsertTarget *target);
static List *given_columns(Query *query, Relation view);
static bool to_base_columns(InsertStmt *insert, ViewColumns *columns);
static bool is_renaming(ViewColumns *columns);
static const char *base_name_of(ViewColumns *columns, const char *name);
static bool has_sublink(Node *node, void *context);
static bool translate_refs(Node *node, void *context);
static List *returning_on_base(List *exprs, ViewColumns *columns);
static void add_view_defaults(InsertStmt *insert, Relation view);
static Node *visible_or_conflict(Node *where, List *levels, Oid table, const char *refname);
static Node *table_quals(List *levels, int index);
static bool to_table_columns(Node *node, void *context);
static Node *raw_quals(Node *quals, Oid table, const char *refname);
static void add_view_checks(Query *query, List *levels, Oid table);
static void add_view_check(Query *query, Relation view, Node *quals, Oid table, bool cascaded);
static bool to_result_columns(Node *node, void *context);
static void add_view_permissions(Query *rewritten, Query *original, List *levels);
static Bitmapset *columns_read_by(ViewLevel *level);
static Bitmapset *map_view_columns(Bitmapset *columns, Query *viewquery);
static WithClause *raw_with_of(ParseState *pstate, ParseLoc location);
static InsertStmt *cte_insert_of(WithClause *with, const char *name);
static void open_target(UpsertTarget *target, Query *query, InsertStmt *insert, Oid data, StoredTables *stored);
static char *unused_prefix(InsertStmt *insert);
static void close_target(UpsertTarget *target);
static InsertStmt *raw_insert_of(ParseState *pstate, ParseLoc location);
static Oid	constraint_arbiter(Oid data, const char *name);
static Oid	exclusion_arbiter(Oid data, const char *name);
static Relation named_arbiter(UpsertTarget *target, OnConflictClause *conflict);
static bool is_exclusion_named(InsertStmt *insert, UpsertTarget *target);
static void refuse_deferred_arbiters(List *indexes);
static bool is_primary_key_name(UpsertTarget *target, const char *name);
static void name_view_constraints(Oid view, Oid data);
static void drop_view_constraints(Oid view);
static void name_constraint(Oid view, Relation data, Relation arbiter, const char *name);
static void add_order(SelectStmt *proposed, UpsertTarget *target);
static Node *first_of_key(UpsertTarget *target, Relation pk);
static List *values_free(InsertStmt *insert, UpsertTarget *target);
static Node *not_seen(Relation index, UpsertTarget *target, const char *proposed);
static RangeVar *conflict_read(UpsertTarget *target);
static Node *no_earlier_free(Relation index, UpsertTarget *target);
static CommonTableExpr *free_rows(InsertStmt *insert, UpsertTarget *target, const char *proposed_name);
static Node *counts_none(SelectStmt *select);
static Node *not_exists(SelectStmt *select);
static List *index_oids(List *indexes);
static Node *met_ref(UpsertTarget *target, const char *proposed, Node *where, bool is_ordered, bool is_triggered);
static Node *first_unmatched(InsertStmt *insert, UpsertTarget *target);
static bool rewrite_upsert_as_insert(ParseState *pstate, ParseState *parent, Query *query, InsertStmt *insert,
									 UpsertTarget *target);
static bool is_insert_eligible(InsertStmt *insert, UpsertTarget *target);
static bool is_key_target(InferClause *infer, UpsertTarget *target);
static bool has_storage_arbiters(InsertStmt *insert, UpsertTarget *target);
static bool is_generated_key_set(OnConflictClause *conflict, UpsertTarget *target);
static List *generation_sources(UpsertTarget *target, const char *column);
static bool is_set_to_proposed(const char *column, UpsertTarget *target);
static void single_assignments(OnConflictClause *conflict);
static bool is_returning_eligible(ReturningClause *returning, UpsertTarget *target);
static bool is_old_or_new_star(Node *value, UpsertTarget *target);
static bool is_old_or_new(const char *name);
static bool is_row_star(Node *value, const char *refname);
static bool refers_beyond_columns(Node *node, void *context);
static bool refers_to_excluded(Node *node, void *context);
static InsertStmt *insert_of_upsert(InsertStmt *insert, UpsertTarget *target, Relation pk, bool is_top);
static InsertStmt *insert_on_arbiters(InsertStmt *insert, UpsertTarget *target, Relation pk, bool is_top);
static Node *in_own_layer(InsertStmt *insert, UpsertTarget *target);
static Node *holds_inherited(InsertStmt *insert, UpsertTarget *target);
static Node *claims_key(UpsertTarget *target);
static void use_arbiters(Query *analyzed, InsertStmt *insert, UpsertTarget *target);
static List *named_elements(Relation index);
static InferenceElem *inference_element(Relation data, AttrNumber attnum, Oid opclass, Oid collation);
static Node *given_row_claim(GivenRow *given);
static Node *seen_row_hold(GivenRow *given);
static Node *rows_of(UpsertTarget *target, Relation pk);
static Node *row_by_row(RangeVar *own, Node *quals);
static Node *proposed_value(UpsertTarget *target, Relation pk, const char *name, bool is_update);
static Node *with_proposed(Node *expr, UpsertTarget *target, Relation pk, const char *column);
static ReturningClause *returning_of(ReturningClause *returning, UpsertTarget *target);
static Node *keys_equal(Relation pk, UpsertTarget *target, const char *left, const char *right);
static Node *key_column(UpsertTarget *target, const char *relation, const char *name);
static Relation primary_key_of(Relation data);
static ResTarget *set_of(OnConflictClause *conflict, const char *name);
static Node *case_when(Node *condition, Node *then, Node *otherwise);
static Node *assigned_to(UpsertTarget *target, const char *column, Node *value);
static Node *null_test(Node *arg, NullTestType type);
static Node *typed_const(const char *value, const char *type);
static Node *operator_expr(const char *name, Node *left, Node *right);
static ResTarget *res_target(const char *name, Node *value);
static InsertStmt *insert_of_kept(InsertStmt *insert, UpsertTarget *target);
static CommonTableExpr *proposed_rows(InsertStmt *insert, UpsertTarget *target);
static SelectStmt *with_triggers(SelectStmt *given, UpsertTarget *target);
static SelectStmt *with_generated(SelectStmt *given, UpsertTarget *target);
static bool is_excluded_read(UpsertTarget *target, const char *name);
static bool is_policy_read(Relation data, const char *name);
static bool reads_column(Node *node, ColumnRead *read);
static SelectStmt *with_checks(SelectStmt *given, UpsertTarget *target);
static ParseState *compute_generated(ParseState *pstate, UpsertTarget *target);
static Node *generated_column(ParseState *pstate, ColumnRef *cref);
static Node *given_item(GivenRow *given, GivenRef *ref);
static Node *without_indirection(Node *value);
static Node *given_column(GivenRow *given, AttrNumber attnum);
static Node *source_item(GivenRow *given, int number);
static Node *assigned(GivenRow *given, Node *base, Node *value, int number);
static Node *default_value(UpsertTarget *target, AttrNumber attnum);
static Node *collated(Node *value, Oid collation);
static Node *met_once(GivenRow *given, MetRef *ref);
static Node *index_key(UpsertTarget *target, Oid index, const char *proposed);
static Node *set_value(GivenRow *given, SetRef *ref);
static Node *given_row_check(GivenRow *given);
static Node *given_row_fired(GivenRow *given);
static Node *on_given_columns(Node *node, GivenRow *given);
static Node *given_value(GivenRow *given, const char *relation, Form_pg_attribute attr);
static Node *stored_value(ParseState *pstate, Node *raw, Form_pg_attribute attr);
static CommonTableExpr *kept_rows(InsertStmt *insert, UpsertTarget *target);
static bool fill_match(Node *node, void *context);
static void carry_insert_permissions(Query *rewritten, Query *original);
static bool read_conflicts_as_owner(Node *node, void *context);
static MergeStmt *merge_of_upsert(InsertStmt *insert, UpsertTarget *target);
static ReturningClause *target_only_stars(ReturningClause *returning, const char *refname);
static List *insert_columns(Query *query, Relation view);
static Node *source_of(InsertStmt *insert, UpsertTarget *target);
static bool is_values_list(SelectStmt *select);
static List *marked_values(UpsertTarget *target, List *rows);
static Node *given_ref(UpsertTarget *target, GivenItems *items, int number);
static bool is_identity(UpsertTarget *target, const char *name);
static bool is_generated(UpsertTarget *target, const char *name);
static Node *default_of(Relation view, AttrNumber attnum);
static Node *conflict_condition(InsertStmt *insert, UpsertTarget *target, const char *existing, bool is_proposed,
								const char *proposed);
static List *arbiter_indexes(InsertStmt *insert, UpsertTarget *target);
static List *inferred_indexes(UpsertTarget *target);
static bool is_inferred(Relation index, AttrNumber branch, List *elements, Bitmapset *columns, List *expressions,
						List *implied);
static bool is_collation_opclass_match(InferenceElem *element, Relation index, List *index_expressions);
static Node *on_data_columns(Node *node, UpsertTarget *target);
static bool is_index_on(Relation index, UpsertTarget *target);
static bool is_exclusion_on(Relation index, UpsertTarget *target);
static bool has_exclusion_constraint(Relation data);
static Node *index_match(Relation index, UpsertTarget *target, const char *existing, bool is_proposed, const char *proposed);
static Node *exclusion_match(Relation index, UpsertTarget *target, const char *existing, bool is_proposed, const char *proposed);
static bool is_code_index(Relation index);
static Node *code_match(Relation index, UpsertTarget *target, const char *existing, bool is_proposed, const char *proposed);
static bool replace_code_sides(Node *node, CodeSides *sides);
static Node *column_match(Relation index, int keyno, UpsertTarget *target, const char *existing, bool is_proposed,
						  const char *proposed);
static Node *existing_column(Relation index, int keyno, UpsertTarget *target, const char *existing, bool is_proposed);
static bool replace_excluded(Node *node, UpsertTarget *target);
static Node *source_column(UpsertTarget *target, const char *name);
static Node *source_column_in(UpsertTarget *target, const char *relation, const char *name);
static ColumnRef *column_ref(const char *relation, const char *column);
static int	column_position(List *columns, const char *name);
static List *qualified_collation(Oid collid);
static Node *callers_pre_column_ref(ParseState *pstate, ColumnRef *cref);
static Node *callers_post_column_ref(ParseState *pstate, ColumnRef *cref, Node *var);
static Node *callers_param_ref(ParseState *pstate, ParamRef *pref);
static Node *callers_coerce_param(ParseState *pstate, Param *param, Oid targetTypeId, int32 targetTypeMod, int location);
static Node *own_references(Node *node);
static bool mark_own_reference(Node *node, void *context);


void
rowbranch_upsert_init(void)
{
	prev_post_parse_analyze_hook = post_parse_analyze_hook;
	post_parse_analyze_hook = rowbranch_post_parse_analyze;
}

Datum
rowbranch_name_constraints(PG_FUNCTION_ARGS)
{
	Oid			view = PG_GETARG_OID(0);
	Oid			data = PG_GETARG_OID(1);

	if (rowbranch_data_of(view) != data)
		ereport(ERROR,
				(errcode(ERRCODE_INVALID_PARAMETER_VALUE),
				 errmsg("\"%s\" does not store the rows of \"%s\"", get_rel_name(data), get_rel_name(view))));
	if (!object_ownercheck(RelationRelationId, view, GetUserId()))
		aclcheck_error(ACLCHECK_NOT_OWNER, OBJECT_VIEW, get_rel_name(view));
	name_view_constraints(view, data);
	PG_RETURN_VOID();
}

Datum
rowbranch_view_conflict(PG_FUNCTION_ARGS)
{
	ereport(ERROR,
			(errcode(ERRCODE_OBJECT_NOT_IN_PREREQUISITE_STATE),
			 errmsg("conflicting row is not visible through view \"%s\"", text_to_cstring(PG_GETARG_TEXT_PP(0)))));
	PG_RETURN_BOOL(false);
}

static void
name_view_constraints(Oid view, Oid data)
{
	Relation	storage;
	List	   *indexes;
	ListCell   *cell;

	drop_view_constraints(view);
	CommandCounterIncrement();
	storage = table_open(data, AccessShareLock);
	indexes = RelationGetIndexList(storage);
	foreach(cell, indexes)
	{
		Oid			index = lfirst_oid(cell);
		Oid			argtypes[1] = {OIDOID};
		Datum		args[1] = {ObjectIdGetDatum(index)};
		char	   *name = pstrdup(NameStr(*DatumGetName(rowbranch_bookkeeping("SELECT rowbranch.user_index_name($1)",
																			   1, argtypes, args))));

		Relation	opened = index_open(index, AccessShareLock);
		bool		is_named = opened->rd_index->indisexclusion ?
			opened->rd_index->indimmediate && exclusion_arbiter(data, name) == index :
			!rowbranch_index_is_deferred_unique(opened) && constraint_arbiter(data, name) == index;

		if (is_named)
			name_constraint(view, storage, opened, name);
		index_close(opened, AccessShareLock);
	}
	table_close(storage, AccessShareLock);
}

static void
drop_view_constraints(Oid view)
{
	Relation	constraints = table_open(ConstraintRelationId, RowExclusiveLock);
	ScanKeyData key;
	SysScanDesc scan;
	HeapTuple	tuple;
	List	   *found = NIL;
	ListCell   *cell;

	ScanKeyInit(&key, Anum_pg_constraint_conrelid, BTEqualStrategyNumber, F_OIDEQ, ObjectIdGetDatum(view));
	scan = systable_beginscan(constraints, ConstraintRelidTypidNameIndexId, true, NULL, 1, &key);
	while (HeapTupleIsValid(tuple = systable_getnext(scan)))
	{
		Form_pg_constraint form = (Form_pg_constraint) GETSTRUCT(tuple);

		if (form->contype == CONSTRAINT_UNIQUE || form->contype == CONSTRAINT_EXCLUSION)
			found = lappend_oid(found, form->oid);
	}
	systable_endscan(scan);
	table_close(constraints, RowExclusiveLock);
	foreach(cell, found)
	{
		ObjectAddress constraint;

		ObjectAddressSet(constraint, ConstraintRelationId, lfirst_oid(cell));
		performDeletion(&constraint, DROP_RESTRICT, PERFORM_DELETION_INTERNAL | PERFORM_DELETION_QUIETLY);
	}
}

static void
name_constraint(Oid view, Relation data, Relation arbiter, const char *name)
{
	int			nkeys = arbiter->rd_index->indnkeyatts - 1;
	int16	   *keys = palloc(sizeof(int16) * Max(nkeys, 1));
	Oid		   *operators = NULL;
	Oid		   *procedures;
	uint16	   *strategies;
	ObjectAddress constraint;
	ObjectAddress referenced;
	Oid			conoid;

	for (int keyno = 1; keyno <= nkeys; keyno++)
	{
		AttrNumber	attnum = arbiter->rd_index->indkey.values[keyno];
		char	   *column;

		keys[keyno - 1] = InvalidAttrNumber;
		if (attnum == 0 && arbiter->rd_index->indisexclusion)
			continue;
		column = get_attname(RelationGetRelid(data), attnum, false);
		keys[keyno - 1] = get_attnum(view, column);
		if (keys[keyno - 1] == InvalidAttrNumber)
			elog(ERROR, "rowbranch: column \"%s\" of index \"%s\" is not a column of \"%s\"", column,
				 RelationGetRelationName(arbiter), get_rel_name(view));
	}
	if (arbiter->rd_index->indisexclusion)
	{
		RelationGetExclusionInfo(arbiter, &operators, &procedures, &strategies);
		keys = repalloc(keys, sizeof(int16) * (nkeys + 1));
		memmove(keys + 1, keys, sizeof(int16) * nkeys);
		nkeys++;
	}
	conoid = CreateConstraintEntry(name, get_rel_namespace(view), operators ? CONSTRAINT_EXCLUSION : CONSTRAINT_UNIQUE,
								   false, false, true, true, InvalidOid,
								   view, keys, nkeys, nkeys, InvalidOid, RelationGetRelid(arbiter), InvalidOid,
								   NULL, NULL, NULL, NULL, 0, ' ', ' ', NULL, 0, ' ',
								   operators, NULL, NULL, true, 0, true, false, true);
	ObjectAddressSet(constraint, ConstraintRelationId, conoid);
	ObjectAddressSet(referenced, RelationRelationId, RelationGetRelid(arbiter));
	recordDependencyOn(&constraint, &referenced, DEPENDENCY_AUTO);
	if (operators == NULL)
		rowbranch_comment_view_constraint(conoid, RelationGetRelid(data), name);
}

static Oid
constraint_arbiter(Oid data, const char *name)
{
	Oid			argtypes[2] = {OIDOID, NAMEOID};
	Datum		args[2];

	args[0] = ObjectIdGetDatum(data);
	args[1] = DirectFunctionCall1(namein, CStringGetDatum(name));
	return DatumGetObjectId(rowbranch_bookkeeping("SELECT rowbranch.constraint_arbiter($1, $2)", 2, argtypes, args));
}

static Oid
exclusion_arbiter(Oid data, const char *name)
{
	Oid			argtypes[2] = {OIDOID, NAMEOID};
	Datum		args[2];
	Oid			conoid;

	args[0] = ObjectIdGetDatum(data);
	args[1] = DirectFunctionCall1(namein, CStringGetDatum(name));
	conoid = DatumGetObjectId(rowbranch_bookkeeping("SELECT coalesce(rowbranch.exclusion_named($1, $2), 0::pg_catalog.oid)",
													2, argtypes, args));
	return OidIsValid(conoid) ? get_constraint_index(conoid) : InvalidOid;
}

static bool
is_primary_key_name(UpsertTarget *target, const char *name)
{
	Oid			index = constraint_arbiter(RelationGetRelid(target->data), name);
	Relation	pk;
	bool		is_primary;

	if (!OidIsValid(index))
		return false;
	pk = index_open(index, AccessShareLock);
	is_primary = pk->rd_index->indisprimary;
	index_close(pk, AccessShareLock);
	return is_primary;
}

static void
rowbranch_post_parse_analyze(ParseState *pstate, Query *query, JumbleState *jstate)
{
	Query	   *upsert = query;
	Oid			data;
	StoredTables stored = {NULL, NIL};

	if (prev_post_parse_analyze_hook)
		prev_post_parse_analyze_hook(pstate, query, jstate);
	if (query->commandType == CMD_UTILITY && IsA(query->utilityStmt, ExplainStmt))
		upsert = castNode(Query, ((ExplainStmt *) query->utilityStmt)->query);
	stored.statement = upsert;
	if ((upsert->commandType == CMD_UPDATE || upsert->commandType == CMD_DELETE || upsert->commandType == CMD_MERGE) &&
		upsert->resultRelation > 0)
	{
		data = branch_data_of(upsert);
		if (OidIsValid(data) && !reads_storage((Node *) upsert, &data))
		{
			PolicyWrite write;

			rowbranch_policy_write_begin(upsert, data, &write);
			rowbranch_rewrite_write(pstate, upsert, data, query->stmt_location);
			rowbranch_policy_write_end(upsert, &write);
		}
	}
	else if (upsert->commandType == CMD_INSERT && upsert->onConflict != NULL && upsert->resultRelation > 0)
	{
		data = branch_data_of(upsert);
		if (OidIsValid(data))
		{
			PolicyWrite write;

			rowbranch_policy_write_begin(upsert, data, &write);
			rewrite_upsert_as_merge(pstate, upsert, &write, query->stmt_location, &stored);
			rowbranch_policy_upsert_end(upsert, &write);
		}
		else if (OidIsValid(data = view_upsert_data(upsert)))
		{
			InsertStmt *insert = raw_insert_of(pstate, query->stmt_location);

			if (insert != NULL)
			{
				(void) rowbranch_unqualify_target((Node *) insert, insert->relation, upsert);
				rewrite_view_upsert(pstate, NULL, upsert, insert, data, &stored);
			}
		}
	}
	if (upsert->hasModifyingCTE)
		rewrite_upsert_ctes(pstate, upsert, query->stmt_location, &stored);
	if (upsert->commandType != CMD_UTILITY)
		rowbranch_rewrite_locks(upsert);
}

static Oid
branch_data_of(Query *query)
{
	RangeTblEntry *rte = rt_fetch(query->resultRelation, query->rtable);

	if (rte->rtekind != RTE_RELATION)
		return InvalidOid;
	return rowbranch_data_of(rte->relid);
}

Oid
rowbranch_data_of(Oid relid)
{
	Relation	view;
	Oid			data = InvalidOid;
	Oid			schema;

	if (get_rel_relkind(relid) != RELKIND_VIEW)
		return InvalidOid;
	schema = get_namespace_oid("rowbranch", true);
	if (!OidIsValid(schema))
		return InvalidOid;
	view = try_relation_open(relid, AccessShareLock);
	if (view == NULL)
		return InvalidOid;
	for (int i = 0; view->trigdesc != NULL && i < view->trigdesc->numtriggers; i++)
	{
		Trigger    *trigger = &view->trigdesc->triggers[i];
		char	   *function;
		Oid			candidate;

		if (strcmp(trigger->tgname, "rowbranch_apply") != 0 || get_func_namespace(trigger->tgfoid) != schema)
			continue;
		function = get_func_name(trigger->tgfoid);
		if (function == NULL || strncmp(function, "apply_", 6) != 0)
			continue;
		candidate = get_relname_relid(psprintf("data_%s", function + 6), schema);
		if (OidIsValid(candidate) && get_rel_relkind(candidate) == RELKIND_RELATION)
			data = candidate;
	}
	relation_close(view, AccessShareLock);
	return data;
}

static bool
reads_storage(Node *node, void *context)
{
	if (node == NULL)
		return false;
	if (IsA(node, Query))
	{
		foreach_node(RangeTblEntry, rte, ((Query *) node)->rtable)
			if (rte->rtekind == RTE_RELATION && rte->relid == *(Oid *) context)
				return true;
		return query_tree_walker((Query *) node, reads_storage, context, 0);
	}
	return expression_tree_walker(node, reads_storage, context);
}

static void
rewrite_upsert_as_merge(ParseState *pstate, Query *query, PolicyWrite *write, ParseLoc location, StoredTables *stored)
{
	InsertStmt *insert = raw_insert_of(pstate, location);
	UpsertTarget target;

	if (insert == NULL)
		return;
	(void) rowbranch_unqualify_target((Node *) insert, insert->relation, query);
	open_target(&target, query, insert, write->data, stored);
	write->proposed_cte = PROPOSED_CTE(&target);
	if (rewrite_upsert_as_insert(pstate, NULL, query, insert, &target))
		write->is_stored_as_given = target.is_stored_as_given;
	else
		rewrite_upsert_as_merge_of(pstate, NULL, query, insert, &target);
	close_target(&target);
}

static void
rewrite_upsert_as_merge_of(ParseState *pstate, ParseState *parent, Query *query, InsertStmt *insert, UpsertTarget *target)
{
	RawStmt    *raw = makeNode(RawStmt);
	ParseState *merge_pstate = compute_generated(pstate, target);
	Query	   *merged;
	bool		is_kept;

	merge_pstate->parentParseState = parent;
	is_kept = is_exclusion_named(insert, target);
	raw->stmt = is_kept ? (Node *) insert_of_kept(insert, target) : (Node *) merge_of_upsert(insert, target);
	raw->stmt_location = query->stmt_location;
	raw->stmt_len = query->stmt_len;
	merged = transformTopLevelStmt(merge_pstate, raw);
	free_parsestate(merge_pstate);
	carry_insert_permissions(merged, query);
	(void) read_conflicts_as_owner((Node *) merged, target);
	merged->queryId = query->queryId;
	*query = *merged;
}

static void
rewrite_upsert_ctes(ParseState *pstate, Query *query, ParseLoc location, StoredTables *stored)
{
	WithClause *with = NULL;
	ListCell   *cell;

	foreach(cell, query->cteList)
	{
		CommonTableExpr *cte = lfirst_node(CommonTableExpr, cell);
		Query	   *inner = (Query *) cte->ctequery;
		InsertStmt *insert;
		UpsertTarget target;
		PolicyWrite write;
		Oid			data;
		Oid			view_data;

		if (!IsA(inner, Query) || inner->commandType != CMD_INSERT || inner->onConflict == NULL || inner->resultRelation <= 0)
			continue;
		data = branch_data_of(inner);
		view_data = OidIsValid(data) ? InvalidOid : view_upsert_data(inner);
		if (!OidIsValid(data) && !OidIsValid(view_data))
			continue;
		if (with == NULL)
			with = raw_with_of(pstate, location);
		insert = with ? cte_insert_of(with, cte->ctename) : NULL;
		if (insert == NULL)
			continue;
		(void) rowbranch_unqualify_target((Node *) insert, insert->relation, inner);
		if (OidIsValid(view_data))
		{
			rewrite_view_upsert(pstate, pstate, inner, insert, view_data, stored);
			inner->canSetTag = false;
			continue;
		}
		rowbranch_policy_write_begin(inner, data, &write);
		open_target(&target, inner, insert, data, stored);
		write.proposed_cte = PROPOSED_CTE(&target);
		if (rewrite_upsert_as_insert(pstate, pstate, inner, insert, &target))
			write.is_stored_as_given = target.is_stored_as_given;
		else
			rewrite_upsert_as_merge_of(pstate, pstate, inner, insert, &target);
		rowbranch_policy_upsert_end(inner, &write);
		inner->canSetTag = false;
		close_target(&target);
	}
}

static Oid
view_upsert_data(Query *query)
{
	RangeTblEntry *rte = rt_fetch(query->resultRelation, query->rtable);
	List	   *levels = NIL;
	Oid			data;

	if (rte->rtekind != RTE_RELATION || rte->relkind != RELKIND_VIEW)
		return InvalidOid;
	data = view_levels(rte->relid, &levels);
	close_levels(levels);
	return data;
}

static Oid
view_levels(Oid relid, List **levels)
{
	for (int depth = 0; depth < MAX_VIEW_LEVELS && get_rel_relkind(relid) == RELKIND_VIEW; depth++)
	{
		ViewLevel  *level = palloc0(sizeof(ViewLevel));
		RangeTblRef *from;
		RangeTblEntry *base;
		Oid			data;

		level->view = relation_open(relid, AccessShareLock);
		*levels = lappend(*levels, level);
		if (!is_simple_view(level->view))
			return InvalidOid;
		level->viewquery = get_view_query(level->view);
		from = linitial_node(RangeTblRef, level->viewquery->jointree->fromlist);
		base = rt_fetch(from->rtindex, level->viewquery->rtable);
		if (base->rtekind != RTE_RELATION)
			return InvalidOid;
		level->base_index = from->rtindex;
		level->base = base->relid;
		data = rowbranch_data_of(base->relid);
		if (OidIsValid(data))
			return data;
		relid = base->relid;
	}
	return InvalidOid;
}

static bool
is_simple_view(Relation view)
{
	Query	   *viewquery;
	RangeTblRef *from;

	for (int i = 0; view->rd_rules != NULL && i < view->rd_rules->numLocks; i++)
		if (view->rd_rules->rules[i]->event != CMD_SELECT)
			return false;
	if (view->trigdesc != NULL && view->trigdesc->trig_insert_instead_row)
		return false;
	viewquery = get_view_query(view);
	if (view_query_is_auto_updatable(viewquery, true) != NULL || checkExprHasSubLink(viewquery->jointree->quals))
		return false;
	from = linitial_node(RangeTblRef, viewquery->jointree->fromlist);
	for (int i = 0; i < RelationGetDescr(view)->natts; i++)
	{
		Form_pg_attribute attr = TupleDescAttr(RelationGetDescr(view), i);
		TargetEntry *entry;
		Var		   *var;

		if (attr->attisdropped)
			continue;
		entry = get_tle_by_resno(viewquery->targetList, attr->attnum);
		var = entry != NULL && IsA(entry->expr, Var) ? (Var *) entry->expr : NULL;
		if (var == NULL || var->varno != from->rtindex || var->varlevelsup != 0 || var->varattno <= 0)
			return false;
	}
	return true;
}

static void
close_levels(List *levels)
{
	ListCell   *cell;

	foreach(cell, levels)
		relation_close(((ViewLevel *) lfirst(cell))->view, NoLock);
}

static ViewColumns
level_columns(ViewLevel *level, const char *refname)
{
	ViewColumns columns = {NIL, NIL, refname};

	for (int i = 0; i < RelationGetDescr(level->view)->natts; i++)
	{
		Form_pg_attribute attr = TupleDescAttr(RelationGetDescr(level->view), i);
		Var		   *var;

		if (attr->attisdropped)
			continue;
		var = castNode(Var, get_tle_by_resno(level->viewquery->targetList, attr->attnum)->expr);
		columns.view_names = lappend(columns.view_names, makeString(pstrdup(NameStr(attr->attname))));
		columns.base_names = lappend(columns.base_names, makeString(get_attname(level->base, var->varattno, false)));
	}
	return columns;
}

static void
rewrite_view_upsert(ParseState *pstate, ParseState *parent, Query *query, InsertStmt *raw, Oid data, StoredTables *stored)
{
	List	   *levels = NIL;
	ViewLevel  *top;
	Oid			table;
	Oid			checker = InvalidOid;
	const char *refname;
	InsertStmt *insert = copyObject(raw);
	ParseState *base_pstate;
	RawStmt    *stmt = makeNode(RawStmt);
	Query	   *onbase;
	RTEPermissionInfo *table_perms;
	UpsertTarget target;
	PolicyWrite write;
	ListCell   *cell;

	if (view_levels(rt_fetch(query->resultRelation, query->rtable)->relid, &levels) != data)
	{
		close_levels(levels);
		return;
	}
	top = linitial(levels);
	table = ((ViewLevel *) llast(levels))->base;
	insert->relation = makeRangeVar(get_namespace_name(get_rel_namespace(table)), get_rel_name(table), raw->relation->location);
	insert->relation->alias = raw->relation->alias ? copyObject(raw->relation->alias)
		: makeAlias(pstrdup(RelationGetRelationName(top->view)), NIL);
	refname = insert->relation->alias->aliasname;
	if (insert->cols == NIL && insert->selectStmt != NULL)
		insert->cols = given_columns(query, top->view);
	foreach(cell, levels)
	{
		ViewLevel  *level = (ViewLevel *) lfirst(cell);
		ViewColumns columns = level_columns(level, refname);

		level->checker = RelationHasSecurityInvoker(level->view) ? checker : level->view->rd_rel->relowner;
		checker = level->checker;
		add_view_defaults(insert, level->view);
		if (!to_base_columns(insert, &columns))
		{
			close_levels(levels);
			return;
		}
	}
	base_pstate = rowbranch_copy_hooks(pstate);
	base_pstate->parentParseState = parent;
	stmt->stmt = (Node *) copyObject(insert);
	stmt->stmt_location = query->stmt_location;
	stmt->stmt_len = query->stmt_len;
	onbase = transformTopLevelStmt(base_pstate, stmt);
	free_parsestate(base_pstate);
	table_perms = getRTEPermissionInfo(onbase->rteperminfos, rt_fetch(onbase->resultRelation, onbase->rtable));
	table_perms->checkAsUser = checker;
	table_perms->selectedCols = columns_read_by(llast(levels));
	if (insert->onConflictClause->action == ONCONFLICT_UPDATE)
		insert->onConflictClause->whereClause = visible_or_conflict(insert->onConflictClause->whereClause, levels, table, refname);
	rowbranch_policy_write_begin(onbase, data, &write);
	open_target(&target, onbase, insert, data, stored);
	write.proposed_cte = PROPOSED_CTE(&target);
	if (rewrite_upsert_as_insert(pstate, parent, onbase, insert, &target))
		write.is_stored_as_given = target.is_stored_as_given;
	else
		merge_as_schema_owner(pstate, parent, onbase, insert, &target);
	rowbranch_policy_upsert_end(onbase, &write);
	close_target(&target);
	add_view_checks(onbase, levels, table);
	add_view_permissions(onbase, query, levels);
	onbase->queryId = query->queryId;
	*query = *onbase;
	close_levels(levels);
}

static void
merge_as_schema_owner(ParseState *pstate, ParseState *parent, Query *query, InsertStmt *insert, UpsertTarget *target)
{
	Oid			save_userid;
	int			save_sec;
	int			nestlevel = rowbranch_keep_callers_path();

	GetUserIdAndSecContext(&save_userid, &save_sec);
	SetUserIdAndSecContext(rowbranch_schema_owner(), save_sec | SECURITY_LOCAL_USERID_CHANGE);
	PG_TRY();
	{
		rewrite_upsert_as_merge_of(pstate, parent, query, insert, target);
	}
	PG_FINALLY();
	{
		SetUserIdAndSecContext(save_userid, save_sec);
	}
	PG_END_TRY();
	AtEOXact_GUC(true, nestlevel);
}

static List *
given_columns(Query *query, Relation view)
{
	List	   *columns = NIL;
	ListCell   *cell;

	foreach(cell, query->targetList)
	{
		TargetEntry *entry = lfirst_node(TargetEntry, cell);

		if (!entry->resjunk)
			columns = lappend(columns, res_target(NameStr(TupleDescAttr(RelationGetDescr(view), entry->resno - 1)->attname), NULL));
	}
	return columns;
}

static bool
to_base_columns(InsertStmt *insert, ViewColumns *columns)
{
	OnConflictClause *conflict = insert->onConflictClause;
	ListCell   *cell;

	if (is_renaming(columns) &&
		(has_sublink((Node *) conflict, NULL) || (insert->returningClause != NULL && has_sublink((Node *) insert->returningClause->exprs, NULL))))
		return false;
	foreach(cell, insert->cols)
		lfirst_node(ResTarget, cell)->name = pstrdup(base_name_of(columns, lfirst_node(ResTarget, cell)->name));
	if (conflict->infer != NULL)
	{
		foreach(cell, conflict->infer->indexElems)
		{
			IndexElem  *elem = lfirst_node(IndexElem, cell);

			if (elem->name != NULL)
				elem->name = pstrdup(base_name_of(columns, elem->name));
			(void) translate_refs(elem->expr, columns);
		}
		(void) translate_refs(conflict->infer->whereClause, columns);
	}
	foreach(cell, conflict->targetList)
	{
		ResTarget  *set = lfirst_node(ResTarget, cell);

		set->name = pstrdup(base_name_of(columns, set->name));
		(void) translate_refs(set->val, columns);
	}
	(void) translate_refs(conflict->whereClause, columns);
	if (insert->returningClause != NULL)
		insert->returningClause->exprs = returning_on_base(insert->returningClause->exprs, columns);
	return true;
}

static bool
is_renaming(ViewColumns *columns)
{
	ListCell   *view_name;
	ListCell   *base_name;

	forboth(view_name, columns->view_names, base_name, columns->base_names)
		if (strcmp(strVal(lfirst(view_name)), strVal(lfirst(base_name))) != 0)
		return true;
	return false;
}

static const char *
base_name_of(ViewColumns *columns, const char *name)
{
	int			position = column_position(columns->view_names, name);

	return position < 0 ? name : strVal(list_nth(columns->base_names, position));
}

static bool
has_sublink(Node *node, void *context)
{
	if (node == NULL)
		return false;
	if (IsA(node, SubLink))
		return true;
	return raw_expression_tree_walker(node, has_sublink, context);
}

static bool
translate_refs(Node *node, void *context)
{
	ViewColumns *columns = (ViewColumns *) context;

	if (node == NULL)
		return false;
	if (IsA(node, ColumnRef))
	{
		ColumnRef  *ref = (ColumnRef *) node;
		Node	   *first = linitial(ref->fields);
		bool		is_view_column = list_length(ref->fields) == 1 ||
			(list_length(ref->fields) == 2 && IsA(first, String) &&
			 (strcmp(strVal(first), columns->refname) == 0 || strcmp(strVal(first), EXCLUDED_ALIAS) == 0 || is_old_or_new(strVal(first))));

		if (is_view_column && IsA(llast(ref->fields), String))
			llast(ref->fields) = makeString(pstrdup(base_name_of(columns, strVal(llast(ref->fields)))));
		return false;
	}
	return raw_expression_tree_walker(node, translate_refs, context);
}

static List *
returning_on_base(List *exprs, ViewColumns *columns)
{
	List	   *on_base = NIL;
	ListCell   *cell;

	foreach(cell, exprs)
	{
		ResTarget  *item = lfirst_node(ResTarget, cell);
		ColumnRef  *ref = IsA(item->val, ColumnRef) ? (ColumnRef *) item->val : NULL;
		ListCell   *view_name;
		ListCell   *base_name;

		if (ref != NULL && IsA(llast(ref->fields), A_Star) &&
			(list_length(ref->fields) == 1 || (list_length(ref->fields) == 2 && IsA(linitial(ref->fields), String))))
		{
			const char *qualifier = list_length(ref->fields) == 1 ? columns->refname : strVal(linitial(ref->fields));

			forboth(view_name, columns->view_names, base_name, columns->base_names)
				on_base = lappend(on_base, res_target(strVal(lfirst(view_name)), (Node *) column_ref(qualifier, strVal(lfirst(base_name)))));
			continue;
		}
		if (item->name == NULL && ref != NULL && IsA(llast(ref->fields), String))
			item->name = pstrdup(strVal(llast(ref->fields)));
		(void) translate_refs(item->val, columns);
		on_base = lappend(on_base, item);
	}
	return on_base;
}

static void
add_view_defaults(InsertStmt *insert, Relation view)
{
	SelectStmt *values = insert->selectStmt != NULL ? castNode(SelectStmt, insert->selectStmt) : NULL;
	List	   *defaults = NIL;
	List	   *named = NIL;
	ListCell   *cell;

	for (int i = 0; i < RelationGetDescr(view)->natts; i++)
	{
		Form_pg_attribute attr = TupleDescAttr(RelationGetDescr(view), i);
		int			position = -1;

		if (attr->attisdropped || !attr->atthasdef)
			continue;
		foreach(cell, insert->cols)
			if (strcmp(lfirst_node(ResTarget, cell)->name, NameStr(attr->attname)) == 0)
				position = foreach_current_index(cell);
		if (position >= 0 && values != NULL && values->valuesLists != NIL)
		{
			foreach(cell, values->valuesLists)
				if (IsA(list_nth((List *) lfirst(cell), position), SetToDefault))
				list_nth_cell((List *) lfirst(cell), position)->ptr_value = default_of(view, attr->attnum);
		}
		else if (position < 0)
		{
			named = lappend(named, res_target(NameStr(attr->attname), NULL));
			defaults = lappend(defaults, default_of(view, attr->attnum));
		}
	}
	if (defaults == NIL)
		return;
	if (values == NULL)
	{
		values = makeNode(SelectStmt);
		values->valuesLists = list_make1(defaults);
		insert->selectStmt = (Node *) values;
	}
	else if (values->valuesLists != NIL)
	{
		foreach(cell, values->valuesLists)
			lfirst(cell) = list_concat(list_copy((List *) lfirst(cell)), copyObject(defaults));
	}
	else
	{
		SelectStmt *wrapped = makeNode(SelectStmt);
		RangeSubselect *given = makeNode(RangeSubselect);
		ColumnRef  *all = makeNode(ColumnRef);
		List	   *given_names = NIL;

		foreach(cell, insert->cols)
			given_names = lappend(given_names, makeString(pstrdup(lfirst_node(ResTarget, cell)->name)));
		given->subquery = (Node *) values;
		given->alias = makeAlias("view_source", given_names);
		all->fields = list_make2(makeString("view_source"), makeNode(A_Star));
		all->location = -1;
		wrapped->targetList = list_make1(res_target(NULL, (Node *) all));
		foreach(cell, defaults)
			wrapped->targetList = lappend(wrapped->targetList, res_target(NULL, lfirst(cell)));
		wrapped->fromClause = list_make1(given);
		insert->selectStmt = (Node *) wrapped;
	}
	insert->cols = list_concat(insert->cols, named);
}

static Node *
visible_or_conflict(Node *where, List *levels, Oid table, const char *refname)
{
	Node	   *checked = where != NULL ? where : typed_const("true", "bool");
	bool		is_checked = false;
	ListCell   *cell;

	foreach(cell, levels)
	{
		ViewLevel  *level = (ViewLevel *) lfirst(cell);
		CaseExpr   *visible;
		CaseWhen   *when;
		CoalesceExpr *shown;

		if (level->viewquery->jointree->quals == NULL)
			continue;
		visible = makeNode(CaseExpr);
		when = makeNode(CaseWhen);
		shown = makeNode(CoalesceExpr);
		shown->args = list_make2(raw_quals(table_quals(levels, foreach_current_index(cell)), table, refname), typed_const("false", "bool"));
		shown->location = -1;
		when->expr = (Expr *) shown;
		when->result = (Expr *) checked;
		when->location = -1;
		visible->args = list_make1(when);
		visible->defresult = (Expr *) makeFuncCall(list_make2(makeString("rowbranch"), makeString("view_conflict")),
												   list_make1(typed_const(RelationGetRelationName(level->view), "text")),
												   COERCE_EXPLICIT_CALL, -1);
		visible->location = -1;
		checked = (Node *) visible;
		is_checked = true;
	}
	return is_checked ? checked : where;
}

static Node *
table_quals(List *levels, int index)
{
	ViewLevel  *level = (ViewLevel *) list_nth(levels, index);
	Node	   *quals = copyObject(level->viewquery->jointree->quals);
	LevelsBelow below = {levels, index + 1};

	ChangeVarNodes(quals, level->base_index, 1, 0);
	(void) to_table_columns(quals, &below);
	return quals;
}

static bool
to_table_columns(Node *node, void *context)
{
	LevelsBelow *below = (LevelsBelow *) context;

	if (node == NULL)
		return false;
	if (IsA(node, Var) && ((Var *) node)->varlevelsup == 0 && ((Var *) node)->varattno > 0)
	{
		Var		   *var = (Var *) node;

		for (int i = below->first; i < list_length(below->levels); i++)
		{
			ViewLevel  *level = (ViewLevel *) list_nth(below->levels, i);

			var->varattno = castNode(Var, get_tle_by_resno(level->viewquery->targetList, var->varattno)->expr)->varattno;
		}
		var->varattnosyn = var->varattno;
		return false;
	}
	return expression_tree_walker(node, to_table_columns, context);
}

static Node *
raw_quals(Node *quals, Oid table, const char *refname)
{
	int			nest = NewGUCNestLevel();
	char	   *text;
	List	   *parsed;

	(void) set_config_option("search_path", "pg_catalog", PGC_USERSET, PGC_S_SESSION, GUC_ACTION_SAVE, true, 0, false);
	text = deparse_expression(quals, deparse_context_for(refname, table), true, false);
	AtEOXact_GUC(true, nest);
	parsed = raw_parser(psprintf("SELECT %s", text), RAW_PARSE_DEFAULT);
	return own_references(linitial_node(ResTarget, castNode(SelectStmt, linitial_node(RawStmt, parsed)->stmt)->targetList)->val);
}

static void
add_view_checks(Query *query, List *levels, Oid table)
{
	bool		is_parent_cascaded = false;
	ListCell   *cell;

	foreach(cell, levels)
	{
		ViewLevel  *level = (ViewLevel *) lfirst(cell);
		Node	   *quals = level->viewquery->jointree->quals;
		bool		has_check = RelationHasCheckOption(level->view) || is_parent_cascaded;
		bool		is_cascaded = RelationHasCascadedCheckOption(level->view) || is_parent_cascaded;
		bool		is_added = has_check && (is_cascaded || quals != NULL);

		if (is_added && quals != NULL)
			add_view_check(query, level->view, table_quals(levels, foreach_current_index(cell)), table, is_cascaded);
		is_parent_cascaded = is_added && is_cascaded;
	}
}

static void
add_view_check(Query *query, Relation view, Node *quals, Oid table, bool cascaded)
{
	WithCheckOption *check = makeNode(WithCheckOption);
	Oid			result[2];

	ChangeVarNodes(quals, 1, query->resultRelation, 0);
	result[0] = table;
	result[1] = rt_fetch(query->resultRelation, query->rtable)->relid;
	(void) to_result_columns(quals, (void *) result);
	check->kind = WCO_VIEW_CHECK;
	check->relname = pstrdup(RelationGetRelationName(view));
	check->polname = NULL;
	check->qual = quals;
	check->cascaded = cascaded;
	query->withCheckOptions = lcons(check, query->withCheckOptions);
}

static bool
to_result_columns(Node *node, void *context)
{
	Oid		   *result = (Oid *) context;

	if (node == NULL)
		return false;
	if (IsA(node, Var) && ((Var *) node)->varlevelsup == 0 && ((Var *) node)->varattno > 0)
	{
		Var		   *var = (Var *) node;

		var->varattno = get_attnum(result[1], get_attname(result[0], var->varattno, false));
		var->varattnosyn = var->varattno;
		return false;
	}
	return expression_tree_walker(node, to_result_columns, context);
}

static void
add_view_permissions(Query *rewritten, Query *original, List *levels)
{
	RangeTblEntry *rte = copyObject(rt_fetch(original->resultRelation, original->rtable));
	RTEPermissionInfo *perms = copyObject(getRTEPermissionInfo(original->rteperminfos, rte));
	RTEPermissionInfo *above = perms;
	ParseState *pstate;

	rewritten->rteperminfos = lappend(rewritten->rteperminfos, perms);
	rte->perminfoindex = list_length(rewritten->rteperminfos);
	rte->inFromCl = false;
	rewritten->rtable = lappend(rewritten->rtable, rte);
	for (int i = 1; i < list_length(levels); i++)
	{
		ViewLevel  *outer = (ViewLevel *) list_nth(levels, i - 1);
		ViewLevel  *level = (ViewLevel *) list_nth(levels, i);
		ParseNamespaceItem *item;

		pstate = make_parsestate(NULL);
		pstate->p_rtable = rewritten->rtable;
		pstate->p_rteperminfos = rewritten->rteperminfos;
		item = addRangeTableEntryForRelation(pstate, level->view, AccessShareLock, NULL, false, false);
		item->p_perminfo->requiredPerms = above->requiredPerms;
		item->p_perminfo->checkAsUser = outer->checker;
		item->p_perminfo->selectedCols = columns_read_by(outer);
		item->p_perminfo->insertedCols = map_view_columns(above->insertedCols, outer->viewquery);
		item->p_perminfo->updatedCols = map_view_columns(above->updatedCols, outer->viewquery);
		rewritten->rtable = pstate->p_rtable;
		rewritten->rteperminfos = pstate->p_rteperminfos;
		above = item->p_perminfo;
		free_parsestate(pstate);
	}
}

static Bitmapset *
columns_read_by(ViewLevel *level)
{
	RangeTblEntry *base = rt_fetch(level->base_index, level->viewquery->rtable);

	return bms_copy(getRTEPermissionInfo(level->viewquery->rteperminfos, base)->selectedCols);
}

static Bitmapset *
map_view_columns(Bitmapset *columns, Query *viewquery)
{
	Bitmapset  *mapped = NULL;
	int			member = -1;

	while ((member = bms_next_member(columns, member)) >= 0)
	{
		AttrNumber	attnum = member + FirstLowInvalidHeapAttributeNumber;
		ListCell   *cell;

		foreach(cell, viewquery->targetList)
		{
			TargetEntry *entry = lfirst_node(TargetEntry, cell);

			if (!entry->resjunk && IsA(entry->expr, Var) && (attnum == InvalidAttrNumber || entry->resno == attnum))
				mapped = bms_add_member(mapped, ((Var *) entry->expr)->varattno - FirstLowInvalidHeapAttributeNumber);
		}
	}
	return mapped;
}

static WithClause *
raw_with_of(ParseState *pstate, ParseLoc location)
{
	List	   *statements = raw_parser(pstate->p_sourcetext, RAW_PARSE_DEFAULT);
	ListCell   *cell;

	foreach(cell, statements)
	{
		RawStmt    *raw = lfirst_node(RawStmt, cell);
		Node	   *stmt = raw->stmt;

		if (list_length(statements) > 1 && raw->stmt_location != location)
			continue;
		if (IsA(stmt, PrepareStmt))
			stmt = ((PrepareStmt *) stmt)->query;
		if (IsA(stmt, ExplainStmt))
			stmt = ((ExplainStmt *) stmt)->query;
		if (IsA(stmt, SelectStmt))
			return ((SelectStmt *) stmt)->withClause;
		if (IsA(stmt, InsertStmt))
			return ((InsertStmt *) stmt)->withClause;
		if (IsA(stmt, UpdateStmt))
			return ((UpdateStmt *) stmt)->withClause;
		if (IsA(stmt, DeleteStmt))
			return ((DeleteStmt *) stmt)->withClause;
		if (IsA(stmt, MergeStmt))
			return ((MergeStmt *) stmt)->withClause;
		return NULL;
	}
	return NULL;
}

static InsertStmt *
cte_insert_of(WithClause *with, const char *name)
{
	ListCell   *cell;

	foreach(cell, with->ctes)
	{
		CommonTableExpr *cte = lfirst_node(CommonTableExpr, cell);
		InsertStmt *insert = (InsertStmt *) cte->ctequery;

		if (strcmp(cte->ctename, name) != 0 || !IsA(insert, InsertStmt) || insert->onConflictClause == NULL)
			continue;
		return insert;
	}
	return NULL;
}

static void
open_target(UpsertTarget *target, Query *query, InsertStmt *insert, Oid data, StoredTables *stored)
{
	target->view = relation_open(rt_fetch(query->resultRelation, query->rtable)->relid, NoLock);
	target->data = relation_open(data, AccessShareLock);
	target->columns = insert_columns(query, target->view);
	target->given = query->targetList;
	target->given_cols = insert->cols;
	target->given_mark = list_make2(makeString(RAW_ALIAS), makeString(INTERNAL_PREFIX));
	target->met_mark = list_make2(makeString(INTERNAL_PREFIX), makeString(INTERNAL_PREFIX));
	target->set_mark = list_make2(makeString(INTERNAL_PREFIX), makeString(INTERNAL_PREFIX));
	target->arbiters = NIL;
	target->is_values = insert->selectStmt != NULL && is_values_list(castNode(SelectStmt, insert->selectStmt));
	target->is_single = insert->selectStmt == NULL ||
		(target->is_values && list_length(castNode(SelectStmt, insert->selectStmt)->valuesLists) == 1);
	target->draws_identity = insert->override == OVERRIDING_USER_VALUE;
	target->refname = insert->relation->alias ? insert->relation->alias->aliasname : insert->relation->relname;
	target->prefix = unused_prefix(insert);
	while (get_attnum(RelationGetRelid(target->view), ORDER_COLUMN(target)) != InvalidAttrNumber)
		target->prefix = psprintf("%s_", target->prefix);
	target->conflict = query->onConflict;
	target->result_relation = query->resultRelation;
	target->view_columns = NIL;
	target->keys = NIL;
	target->generated = NIL;
	target->referenced = NIL;
	target->computed_refs = NIL;
	target->check_ref = NULL;
	target->fired_ref = NULL;
	target->conflict_read_aliases = NIL;
	target->is_stored_as_given = false;
	target->stored = stored;
	target->arbiter_oids = NIL;
	target->hold_ref = NULL;
	target->claim_ref = NULL;
	target->is_main_only = false;
	target->is_streamed = false;
	for (int i = 0; i < RelationGetDescr(target->view)->natts; i++)
		if (!TupleDescAttr(RelationGetDescr(target->view), i)->attisdropped)
			target->view_columns = lappend(target->view_columns,
										   makeString(pstrdup(NameStr(TupleDescAttr(RelationGetDescr(target->view), i)->attname))));
}

static char *
unused_prefix(InsertStmt *insert)
{
	char	   *prefix = INTERNAL_PREFIX;
	char	   *text;

	if (!rowbranch_holds_internal_name((Node *) insert))
		return prefix;
	text = nodeToString(insert);
	for (int number = 1; strstr(text, prefix) != NULL; number++)
		prefix = psprintf("%s%d_", INTERNAL_PREFIX, number);
	return prefix;
}

static void
close_target(UpsertTarget *target)
{
	relation_close(target->data, AccessShareLock);
	relation_close(target->view, NoLock);
}

static InsertStmt *
raw_insert_of(ParseState *pstate, ParseLoc location)
{
	List	   *statements = raw_parser(pstate->p_sourcetext, RAW_PARSE_DEFAULT);
	ListCell   *cell;

	foreach(cell, statements)
	{
		RawStmt    *raw = lfirst_node(RawStmt, cell);
		Node	   *stmt = raw->stmt;

		if (list_length(statements) > 1 && raw->stmt_location != location)
			continue;
		if (IsA(stmt, PrepareStmt))
			stmt = ((PrepareStmt *) stmt)->query;
		if (IsA(stmt, ExplainStmt))
			stmt = ((ExplainStmt *) stmt)->query;
		if (!IsA(stmt, InsertStmt) || ((InsertStmt *) stmt)->onConflictClause == NULL)
			return NULL;
		return (InsertStmt *) stmt;
	}
	return NULL;
}

static bool
rewrite_upsert_as_insert(ParseState *pstate, ParseState *parent, Query *query, InsertStmt *insert, UpsertTarget *target)
{
	Relation	pk;
	InsertStmt *rewritten;
	Query	   *analyzed;

	single_assignments(insert->onConflictClause);
	if (reads_storage((Node *) query, &RelationGetRelid(target->data)) ||
		!is_insert_eligible(insert, target))
		return false;
	if (insert->onConflictClause->infer == NULL)
	{
		foreach_oid(oid, RelationGetIndexList(target->data))
		{
			Relation	index = index_open(oid, AccessShareLock);

			refuse_deferred_arbiters(list_make1(index));
			index_close(index, AccessShareLock);
		}
	}
	pk = primary_key_of(target->data);
	rewritten = target->is_stored_as_given ? insert_on_arbiters(insert, target, pk, parent == NULL)
		: insert_of_upsert(insert, target, pk, parent == NULL);
	index_close(pk, AccessShareLock);
	analyzed = rowbranch_analyze_upsert(compute_generated(pstate, target), parent, rewritten, query, target->view,
										RelationGetRelid(target->data), target->keys, target->refname);
	(void) read_conflicts_as_owner((Node *) analyzed, target);
	if (target->is_stored_as_given)
	{
		use_arbiters(analyzed, insert, target);
		target->stored->as_given = lappend_oid(target->stored->as_given, RelationGetRelid(target->data));
	}
	if (insert->onConflictClause->infer == NULL)
		analyzed->onConflict->arbiterElems = NIL;
	*query = *analyzed;
	return true;
}

static bool
is_insert_eligible(InsertStmt *insert, UpsertTarget *target)
{
	OnConflictClause *conflict = insert->onConflictClause;
	List	   *seen = NIL;
	ListCell   *cell;

	if (insert->override != OVERRIDING_NOT_SET || strcmp(target->refname, EXCLUDED_ALIAS) == 0 ||
		strcmp(target->prefix, INTERNAL_PREFIX) != 0)
		return false;
	if (!rowbranch_is_upsert_target(target->view, target->data, &target->keys, &target->generated, &target->referenced,
									&target->has_unique))
		return false;
	target->is_stored_as_given = !is_key_target(conflict->infer, target);
	if ((target->is_stored_as_given || list_member_oid(target->stored->as_given, RelationGetRelid(target->data))) &&
		reads_storage((Node *) target->stored->statement, &RelationGetRelid(target->data)))
		return false;
	if (target->is_stored_as_given && !has_storage_arbiters(insert, target))
		return false;
	foreach(cell, conflict->targetList)
	{
		ResTarget  *set = lfirst_node(ResTarget, cell);

		if (set->indirection != NIL || set->val == NULL || IsA(set->val, MultiAssignRef) || IsA(set->val, SetToDefault))
			return false;
		if (column_position(target->view_columns, set->name) < 0 || column_position(target->keys, set->name) >= 0 ||
			column_position(target->generated, set->name) >= 0 || column_position(target->referenced, set->name) >= 0 ||
			column_position(seen, set->name) >= 0)
			return false;
		seen = lappend(seen, makeString(set->name));
	}
	if (is_generated_key_set(conflict, target))
	{
		if (target->is_stored_as_given || !rowbranch_is_on_main() || list_intersection(target->keys, target->referenced) != NIL)
			return false;
		target->is_main_only = true;
	}
	return is_returning_eligible(insert->returningClause, target);
}

static bool
is_key_target(InferClause *infer, UpsertTarget *target)
{
	List	   *seen = NIL;

	if (infer == NULL)
		return true;
	if (infer->conname != NULL)
		return infer->indexElems == NIL && infer->whereClause == NULL && is_primary_key_name(target, infer->conname);
	if (infer->whereClause != NULL || list_length(infer->indexElems) != list_length(target->keys))
		return false;
	foreach_node(IndexElem, elem, infer->indexElems)
	{
		if (elem->name == NULL || elem->collation != NIL || elem->opclass != NIL ||
			column_position(target->keys, elem->name) < 0 || column_position(seen, elem->name) >= 0)
			return false;
		seen = lappend(seen, makeString(elem->name));
	}
	return true;
}

static bool
has_storage_arbiters(InsertStmt *insert, UpsertTarget *target)
{
	bool		is_stored = true;

	foreach_ptr(RelationData, index, arbiter_indexes(insert, target))
	{
		is_stored = is_stored && !index->rd_index->indisprimary &&
			(index->rd_index->indisexclusion ? is_exclusion_on(index, target) : is_index_on(index, target));
		target->arbiter_oids = lappend_oid(target->arbiter_oids, RelationGetRelid(index));
		index_close(index, AccessShareLock);
	}
	return is_stored;
}

static bool
is_generated_key_set(OnConflictClause *conflict, UpsertTarget *target)
{
	foreach_node(String, key, target->keys)
	{
		List	   *sources = generation_sources(target, strVal(key));
		int			proposed = 0;

		foreach_node(String, source, sources)
		{
			if (set_of(conflict, strVal(source)) == NULL)
				continue;
			if (!is_set_to_proposed(strVal(source), target))
				return true;
			proposed++;
		}
		if (proposed > 0 && proposed < list_length(sources))
			return true;
	}
	return false;
}

static List *
generation_sources(UpsertTarget *target, const char *column)
{
	TupleDesc	desc = RelationGetDescr(target->data);
	List	   *sources = NIL;

	if (!is_generated(target, column))
		return NIL;
	foreach_node(Var, var, pull_var_clause(TupleDescGetDefault(desc, get_attnum(RelationGetRelid(target->data), column)), 0))
		if (var->varattno > 0)
			sources = lappend(sources, makeString(pstrdup(NameStr(TupleDescAttr(desc, var->varattno - 1)->attname))));
	return sources;
}

static bool
is_set_to_proposed(const char *column, UpsertTarget *target)
{
	AttrNumber	attnum = attnameAttNum(target->view, column, false);
	TargetEntry *set = get_tle_by_resno(target->conflict->onConflictSet, attnum);
	Var		   *value = set != NULL && IsA(set->expr, Var) ? (Var *) set->expr : NULL;

	return value != NULL && value->varno == target->conflict->exclRelIndex && value->varattno == attnum && value->varlevelsup == 0;
}

static void
single_assignments(OnConflictClause *conflict)
{
	ListCell   *cell;

	foreach(cell, conflict->targetList)
	{
		ResTarget  *set = lfirst_node(ResTarget, cell);
		MultiAssignRef *multi = IsA(set->val, MultiAssignRef) ? (MultiAssignRef *) set->val : NULL;

		if (multi != NULL && IsA(multi->source, RowExpr) &&
			list_length(((RowExpr *) multi->source)->args) == multi->ncolumns)
			set->val = copyObject(list_nth(((RowExpr *) multi->source)->args, multi->colno - 1));
	}
}

static bool
is_returning_eligible(ReturningClause *returning, UpsertTarget *target)
{
	ListCell   *cell;

	if (returning == NULL)
		return true;
	if (returning->options != NIL)
		return false;
	foreach(cell, returning->exprs)
	{
		Node	   *value = lfirst_node(ResTarget, cell)->val;

		if (!is_row_star(value, target->refname) && !is_old_or_new_star(value, target) &&
			refers_beyond_columns(value, (void *) target))
			return false;
	}
	return true;
}

static bool
is_old_or_new_star(Node *value, UpsertTarget *target)
{
	ColumnRef  *ref = IsA(value, ColumnRef) ? (ColumnRef *) value : NULL;

	return ref != NULL && list_length(ref->fields) == 2 && IsA(linitial(ref->fields), String) &&
		IsA(lsecond(ref->fields), A_Star) && is_old_or_new(strVal(linitial(ref->fields))) && !is_old_or_new(target->refname);
}

static bool
is_old_or_new(const char *name)
{
	return strcmp(name, "old") == 0 || strcmp(name, "new") == 0;
}

static bool
is_row_star(Node *value, const char *refname)
{
	ColumnRef  *ref;

	if (!IsA(value, ColumnRef))
		return false;
	ref = (ColumnRef *) value;
	if (!IsA(llast(ref->fields), A_Star))
		return false;
	return list_length(ref->fields) == 1 ||
		(list_length(ref->fields) == 2 && IsA(linitial(ref->fields), String) && strcmp(strVal(linitial(ref->fields)), refname) == 0);
}

static bool
refers_beyond_columns(Node *node, void *context)
{
	UpsertTarget *target = (UpsertTarget *) context;

	if (node == NULL)
		return false;
	if (IsA(node, ColumnRef))
	{
		ColumnRef  *ref = (ColumnRef *) node;
		Node	   *first = linitial(ref->fields);

		if (IsA(llast(ref->fields), A_Star))
			return true;
		if (!IsA(first, String))
			return false;
		if (list_length(ref->fields) == 1)
			return strcmp(strVal(first), target->refname) == 0 ||
				(is_old_or_new(strVal(first)) && column_position(target->view_columns, strVal(first)) < 0);
		if (!is_old_or_new(strVal(first)))
			return false;
		return list_length(ref->fields) != 2 || !IsA(lsecond(ref->fields), String) || is_old_or_new(target->refname);
	}
	return raw_expression_tree_walker(node, refers_beyond_columns, context);
}

static bool
refers_to_excluded(Node *node, void *context)
{
	if (node == NULL)
		return false;
	if (IsA(node, ColumnRef))
	{
		Node	   *first = linitial(((ColumnRef *) node)->fields);

		return IsA(first, String) && strcmp(strVal(first), EXCLUDED_ALIAS) == 0;
	}
	return raw_expression_tree_walker(node, refers_to_excluded, context);
}

static InsertStmt *
insert_of_upsert(InsertStmt *insert, UpsertTarget *target, Relation pk, bool is_top)
{
	OnConflictClause *conflict = insert->onConflictClause;
	bool		is_update = conflict->action == ONCONFLICT_UPDATE;
	bool		is_any = !is_update && conflict->infer == NULL && (target->has_unique || has_exclusion_constraint(target->data));
	bool		is_streamed = rowbranch_fires_before(target->view, target->data, TRIGGER_EVENT_INSERT) &&
		(is_update || SessionReplicationRole != SESSION_REPLICATION_ROLE_REPLICA);
	bool		is_triggered = rowbranch_fires_before(target->view, target->data, TRIGGER_EVENT_UPDATE);
	bool		is_order_seen = is_update && !target->is_single && (is_triggered || conflict->whereClause != NULL);
	bool		is_ordered = !is_streamed && (!is_update || target->is_main_only);
	const char *marker = is_update ? (is_top ? UPSERT_MARKER : NESTED_UPSERT_MARKER) : is_top ? INSERT_MARKER : NESTED_INSERT_MARKER;
	const char *skips = is_update || !is_streamed ? NULL : is_any ? SKIP_ANY : SKIP_KEY;
	InsertStmt *rewritten = makeNode(InsertStmt);
	SelectStmt *select = makeNode(SelectStmt);
	OnConflictClause *storage = makeNode(OnConflictClause);
	InferClause *infer = makeNode(InferClause);
	CommonTableExpr *proposed = makeNode(CommonTableExpr);
	const char *first_key = strVal(linitial(target->keys));
	Node	   *where = conflict->whereClause;
	Node	   *gate;
	ListCell   *cell;

	target->is_streamed = is_streamed || (is_order_seen && !is_ordered);
	foreach(cell, conflict->targetList)
		rowbranch_qualify_columns(lfirst_node(ResTarget, cell)->val, target->columns, target->refname);
	if (where != NULL)
		rowbranch_qualify_columns(where, target->columns, target->refname);

	proposed->ctename = SOURCE_ALIAS(target);
	proposed->ctematerialized = CTEMaterializeAlways;
	proposed->ctequery = castNode(RangeSubselect, source_of(insert, target))->subquery;
	proposed->location = -1;
	if (is_ordered)
		add_order(castNode(SelectStmt, proposed->ctequery), target);
	rewritten->withClause = makeNode(WithClause);
	if (insert->withClause != NULL)
	{
		rewritten->withClause->ctes = list_copy(insert->withClause->ctes);
		rewritten->withClause->recursive = insert->withClause->recursive;
	}
	rewritten->withClause->ctes = lappend(rewritten->withClause->ctes, rowbranch_target_cte(target->data, true, false, marker, skips));
	rewritten->withClause->ctes = lappend(rewritten->withClause->ctes, proposed);
	if (is_any && !is_streamed)
		rewritten->withClause->ctes = lappend(rewritten->withClause->ctes, free_rows(insert, target, SOURCE_ALIAS(target)));
	rewritten->withClause->location = -1;

	rewritten->relation = makeRangeVar("rowbranch", pstrdup(RelationGetRelationName(target->data)), -1);
	rewritten->relation->alias = makeAlias(target->refname, NIL);
	rewritten->override = OVERRIDING_NOT_SET;
	foreach(cell, target->view_columns)
	{
		const char *name = strVal(lfirst(cell));
		ResTarget  *set = set_of(conflict, name);
		Node	   *value = (Node *) column_ref(EXCLUDED_ALIAS, name);

		if (column_position(target->generated, name) >= 0)
			continue;
		rewritten->cols = lappend(rewritten->cols, res_target(name, NULL));
		if (is_update)
			value = case_when(null_test((Node *) column_ref(target->refname, first_key), IS_NULL), value,
							  set ? assigned_to(target, name, copyObject(set->val))
							  : (Node *) column_ref(target->refname, name));
		select->targetList = lappend(select->targetList, res_target(name, value));
	}
	rewritten->cols = lappend(rewritten->cols, res_target("rb_dead", NULL));
	rewritten->cols = lappend(rewritten->cols, res_target("rb_branch", NULL));
	rewritten->cols = lappend(rewritten->cols, res_target("rb_seq", NULL));
	select->targetList = lappend(select->targetList, res_target(NULL, typed_const("false", "bool")));
	select->targetList = lappend(select->targetList, res_target(NULL, rowbranch_target_value("layer")));
	select->targetList = lappend(select->targetList, res_target(NULL, rowbranch_target_value("seq")));
	select->fromClause = list_make1(rows_of(target, pk));
	gate = operator_expr(">", rowbranch_target_value("layer"), typed_const("0", "int4"));
	if (target->is_main_only)
		gate = operator_expr("=", rowbranch_target_value("layer"),
							 (Node *) makeFuncCall(list_make2(makeString("rowbranch"), makeString("branch_id_within")),
												   list_make1(typed_const("1", "int4")), COERCE_EXPLICIT_CALL, -1));
	if (is_any)
		select->whereClause = (Node *) makeBoolExpr(AND_EXPR,
													list_concat(list_make3(gate, null_test((Node *) column_ref(target->refname, first_key), IS_NULL),
																		   makeBoolExpr(OR_EXPR,
																						list_make2(null_test((Node *) column_ref(OWN_ALIAS, "rb_branch"), IS_NULL),
																								   column_ref(OWN_ALIAS, "rb_dead")), -1)),
																values_free(insert, target)), -1);
	else if (!is_update)
		select->whereClause = (Node *) makeBoolExpr(AND_EXPR,
													list_concat(list_make3(gate, null_test((Node *) column_ref(target->refname, first_key), IS_NULL),
																		   makeBoolExpr(OR_EXPR,
																						list_make2(null_test((Node *) column_ref(OWN_ALIAS, "rb_branch"), IS_NULL),
																								   column_ref(OWN_ALIAS, "rb_dead")), -1)),
																is_streamed ? NIL : list_make1(first_of_key(target, pk))), -1);
	else if (where != NULL)
	{
		Node	   *applies = copyObject(where);

		if (!target->is_single)
		{
			target->arbiters = list_make1_oid(RelationGetRelid(pk));
			applies = met_ref(target, EXCLUDED_ALIAS, applies, false, is_triggered);
		}
		select->whereClause = (Node *) makeBoolExpr(AND_EXPR,
													list_make2(gate, makeBoolExpr(OR_EXPR,
																				  list_make2(null_test((Node *) column_ref(target->refname, first_key), IS_NULL),
																							 applies), -1)), -1);
	}
	else
		select->whereClause = gate;
	if (is_ordered)
	{
		SortBy	   *in_order = makeNode(SortBy);

		in_order->node = (Node *) column_ref(EXCLUDED_ALIAS, ORDER_COLUMN(target));
		in_order->sortby_dir = SORTBY_DEFAULT;
		in_order->sortby_nulls = SORTBY_NULLS_DEFAULT;
		in_order->location = -1;
		select->sortClause = list_make1(in_order);
	}
	rewritten->selectStmt = (Node *) select;

	infer->indexElems = NIL;
	infer->location = -1;
	infer->indexElems = lappend(infer->indexElems, makeNode(IndexElem));
	((IndexElem *) llast(infer->indexElems))->name = "rb_branch";
	foreach(cell, target->keys)
	{
		IndexElem  *elem = makeNode(IndexElem);

		elem->name = strVal(lfirst(cell));
		infer->indexElems = lappend(infer->indexElems, elem);
	}
	foreach(cell, infer->indexElems)
	{
		lfirst_node(IndexElem, cell)->ordering = SORTBY_DEFAULT;
		lfirst_node(IndexElem, cell)->nulls_ordering = SORTBY_NULLS_DEFAULT;
	}
	storage->action = ONCONFLICT_UPDATE;
	storage->infer = infer;
	storage->location = -1;
	foreach(cell, target->view_columns)
	{
		const char *name = strVal(lfirst(cell));
		ResTarget  *set = set_of(conflict, name);
		Node	   *fresh;
		Node	   *kept;

		if (column_position(target->keys, name) >= 0 || column_position(target->generated, name) >= 0)
			continue;
		fresh = proposed_value(target, pk, name, is_update);
		if (!is_update)
		{
			storage->targetList = lappend(storage->targetList, res_target(name, fresh));
			continue;
		}
		kept = set ? with_proposed(copyObject(set->val), target, pk, name) : (Node *) column_ref(target->refname, name);
		storage->targetList = lappend(storage->targetList,
									  res_target(name, case_when((Node *) column_ref(target->refname, "rb_dead"), fresh, kept)));
	}
	storage->targetList = lappend(storage->targetList, res_target("rb_dead", typed_const("false", "bool")));
	storage->targetList = lappend(storage->targetList, res_target("rb_seq", rowbranch_target_value("seq")));
	if (!is_update)
		storage->whereClause = (Node *) column_ref(target->refname, "rb_dead");
	else if (where != NULL)
		storage->whereClause = (Node *) makeBoolExpr(OR_EXPR, list_make2(column_ref(target->refname, "rb_dead"),
																		 with_proposed(copyObject(where), target, pk, NULL)), -1);
	rewritten->onConflictClause = storage;
	rewritten->returningClause = returning_of(insert->returningClause, target);
	return rewritten;
}

static InsertStmt *
insert_on_arbiters(InsertStmt *insert, UpsertTarget *target, Relation pk, bool is_top)
{
	OnConflictClause *conflict = insert->onConflictClause;
	bool		is_update = conflict->action == ONCONFLICT_UPDATE;
	const char *marker = is_update ? (is_top ? UPSERT_MARKER : NESTED_UPSERT_MARKER) : is_top ? INSERT_MARKER : NESTED_INSERT_MARKER;
	InsertStmt *rewritten = makeNode(InsertStmt);
	SelectStmt *select = makeNode(SelectStmt);
	OnConflictClause *storage = makeNode(OnConflictClause);
	CommonTableExpr *proposed = makeNode(CommonTableExpr);
	Node	   *is_proposed;

	target->is_streamed = true;
	proposed->ctename = SOURCE_ALIAS(target);
	proposed->ctematerialized = CTEMaterializeAlways;
	proposed->ctequery = castNode(RangeSubselect, source_of(insert, target))->subquery;
	proposed->location = -1;
	rewritten->withClause = makeNode(WithClause);
	if (insert->withClause != NULL)
	{
		rewritten->withClause->ctes = list_copy(insert->withClause->ctes);
		rewritten->withClause->recursive = insert->withClause->recursive;
	}
	rewritten->withClause->ctes = lappend(rewritten->withClause->ctes, rowbranch_target_cte(target->data, true, false, marker, SKIP_NONE));
	rewritten->withClause->ctes = lappend(rewritten->withClause->ctes, proposed);
	rewritten->withClause->location = -1;
	rewritten->relation = makeRangeVar("rowbranch", pstrdup(RelationGetRelationName(target->data)), -1);
	rewritten->relation->alias = makeAlias(target->refname, NIL);
	rewritten->override = OVERRIDING_NOT_SET;
	foreach_node(String, column, target->view_columns)
	{
		if (column_position(target->generated, strVal(column)) >= 0)
			continue;
		rewritten->cols = lappend(rewritten->cols, res_target(strVal(column), NULL));
		select->targetList = lappend(select->targetList, res_target(NULL, (Node *) column_ref(EXCLUDED_ALIAS, strVal(column))));
	}
	rewritten->cols = list_concat(rewritten->cols, list_make3(res_target("rb_dead", NULL), res_target("rb_branch", NULL),
															  res_target("rb_seq", NULL)));
	select->targetList = list_concat(select->targetList,
									 list_make3(res_target(NULL, typed_const("false", "bool")),
												res_target(NULL, rowbranch_target_value("layer")),
												res_target(NULL, rowbranch_target_value("seq"))));
	select->fromClause = list_make1(rows_of(target, pk));
	is_proposed = (Node *) makeBoolExpr(OR_EXPR, list_make2(in_own_layer(insert, target), holds_inherited(insert, target)), -1);
	select->whereClause = (Node *) makeBoolExpr(AND_EXPR,
												list_make2(operator_expr(">", rowbranch_target_value("layer"), typed_const("0", "int4")),
														   case_when(is_proposed, claims_key(target), typed_const("false", "bool"))), -1);
	rewritten->selectStmt = (Node *) select;
	storage->action = conflict->action;
	storage->infer = makeNode(InferClause);
	storage->infer->location = -1;
	storage->infer->indexElems = list_make1(makeNode(IndexElem));
	linitial_node(IndexElem, storage->infer->indexElems)->name = "rb_branch";
	storage->location = -1;
	if (is_update)
	{
		storage->targetList = lappend(list_copy(conflict->targetList), res_target("rb_seq", rowbranch_target_value("seq")));
		storage->whereClause = conflict->whereClause;
	}
	rewritten->onConflictClause = storage;
	rewritten->returningClause = returning_of(insert->returningClause, target);
	return rewritten;
}

static Node *
in_own_layer(InsertStmt *insert, UpsertTarget *target)
{
	SubLink    *exists;
	SelectStmt *own = makeNode(SelectStmt);
	RangeVar   *data = makeRangeVar("rowbranch", pstrdup(RelationGetRelationName(target->data)), -1);

	data->alias = makeAlias(WAS_ALIAS, NIL);
	own->targetList = list_make1(res_target(NULL, typed_const("1", "int4")));
	own->fromClause = list_make1(data);
	own->whereClause = (Node *) makeBoolExpr(AND_EXPR,
											 list_make3(operator_expr("=", (Node *) column_ref(WAS_ALIAS, "rb_branch"),
																	  rowbranch_target_value("layer")),
														makeBoolExpr(NOT_EXPR, list_make1(column_ref(WAS_ALIAS, "rb_dead")), -1),
														conflict_condition(insert, target, WAS_ALIAS, false, EXCLUDED_ALIAS)), -1);
	if (is_exclusion_named(insert, target))
		return (Node *) makeBoolExpr(NOT_EXPR, list_make1(counts_none(own)), -1);
	exists = makeNode(SubLink);
	exists->subLinkType = EXISTS_SUBLINK;
	exists->subselect = (Node *) own;
	exists->location = -1;
	return (Node *) exists;
}

static Node *
holds_inherited(InsertStmt *insert, UpsertTarget *target)
{
	bool		is_update = insert->onConflictClause->action == ONCONFLICT_UPDATE;
	SelectStmt *inherited = makeNode(SelectStmt);
	SelectStmt *counted = makeNode(SelectStmt);
	RangeSubselect *held = makeNode(RangeSubselect);
	FuncCall   *count = makeFuncCall(list_make2(makeString("pg_catalog"), makeString("count")), NIL, COERCE_EXPLICIT_CALL, -1);
	SubLink    *sublink = makeNode(SubLink);
	A_Const    *no_offset = makeNode(A_Const);

	target->hold_ref = column_ref(SEEN_ALIAS, HOLD_MARK);
	inherited->targetList = list_make1(res_target(HOLD_MARK, (Node *) target->hold_ref));
	inherited->fromClause = list_make1(conflict_read(target));
	inherited->whereClause = conflict_condition(insert, target, SEEN_ALIAS, false, EXCLUDED_ALIAS);
	no_offset->val.ival.type = T_Integer;
	no_offset->val.ival.ival = 0;
	no_offset->location = -1;
	inherited->limitOffset = (Node *) no_offset;
	inherited->limitOption = LIMIT_OPTION_COUNT;
	held->subquery = (Node *) inherited;
	held->alias = makeAlias(LOCK_ALIAS, NIL);
	count->agg_star = true;
	counted->targetList = list_make1(res_target(NULL, (Node *) count));
	counted->fromClause = list_make1(held);
	if (!is_update)
		counted->whereClause = (Node *) column_ref(LOCK_ALIAS, HOLD_MARK);
	sublink->subLinkType = EXPR_SUBLINK;
	sublink->subselect = (Node *) counted;
	sublink->location = -1;
	return operator_expr(is_update ? ">=" : "=", (Node *) sublink, typed_const("0", "int8"));
}

static Node *
claims_key(UpsertTarget *target)
{
	Node	   *is_new_key = (Node *) makeBoolExpr(AND_EXPR,
												   list_make2(null_test((Node *) column_ref(OWN_ALIAS, "rb_branch"), IS_NULL),
															  null_test((Node *) column_ref(target->refname, strVal(linitial(target->keys))),
																		IS_NULL)), -1);

	target->claim_ref = column_ref(EXCLUDED_ALIAS, CLAIM_MARK);
	return case_when(is_new_key, typed_const("true", "bool"), (Node *) target->claim_ref);
}

static void
use_arbiters(Query *analyzed, InsertStmt *insert, UpsertTarget *target)
{
	OnConflictExpr *conflict = analyzed->onConflict;
	Relation	data = target->data;
	Node	   *is_live = (Node *) makeBoolExpr(NOT_EXPR,
												list_make1(makeVar(1, attnameAttNum(data, "rb_dead", false), BOOLOID, -1, InvalidOid, 0)), -1);
	List	   *elements;
	Node	   *where = NULL;

	if (insert->onConflictClause->infer->conname != NULL)
	{
		Relation	index = named_arbiter(target, insert->onConflictClause);

		if (index->rd_index->indisexclusion)
		{
			conflict->arbiterElems = NIL;
			conflict->constraint = get_index_constraint(RelationGetRelid(index));
			index_close(index, AccessShareLock);
			return;
		}
		elements = named_elements(index);
		index_close(index, AccessShareLock);
	}
	else
	{
		elements = (List *) on_data_columns((Node *) target->conflict->arbiterElems, target);
		where = on_data_columns(target->conflict->arbiterWhere, target);
	}
	conflict->arbiterElems = lcons(inference_element(data, attnameAttNum(data, "rb_branch", false), InvalidOid, InvalidOid), elements);
	conflict->arbiterWhere = where == NULL ? is_live : (Node *) makeBoolExpr(AND_EXPR, list_make2(where, is_live), -1);
	ChangeVarNodes((Node *) conflict->arbiterElems, 1, analyzed->resultRelation, 0);
	ChangeVarNodes(conflict->arbiterWhere, 1, analyzed->resultRelation, 0);
}

static List *
named_elements(Relation index)
{
	Relation	data = table_open(index->rd_index->indrelid, NoLock);
	oidvector  *opclasses = (oidvector *) DatumGetPointer(SysCacheGetAttrNotNull(INDEXRELID, index->rd_indextuple, Anum_pg_index_indclass));
	List	   *elements = NIL;

	for (int keyno = 1; keyno < index->rd_index->indnkeyatts; keyno++)
		elements = lappend(elements, inference_element(data, index->rd_index->indkey.values[keyno], opclasses->values[keyno],
													   index->rd_indcollation[keyno]));
	table_close(data, NoLock);
	return elements;
}

static InferenceElem *
inference_element(Relation data, AttrNumber attnum, Oid opclass, Oid collation)
{
	Form_pg_attribute attr = TupleDescAttr(RelationGetDescr(data), attnum - 1);
	InferenceElem *element = makeNode(InferenceElem);

	element->expr = (Node *) makeVar(1, attnum, attr->atttypid, attr->atttypmod, attr->attcollation, 0);
	element->infercollid = collation;
	element->inferopclass = opclass;
	return element;
}

static Node *
given_row_claim(GivenRow *given)
{
	TupleDesc	desc = RelationGetDescr(given->target->data);
	RowExpr    *row = makeNode(RowExpr);

	for (int i = 0; i < desc->natts; i++)
	{
		Form_pg_attribute attr = TupleDescAttr(desc, i);
		char	   *name = NameStr(attr->attname);
		Node	   *value;

		if (attr->attisdropped)
			value = (Node *) makeNullConst(INT4OID, -1, InvalidOid);
		else if (column_position(given->target->columns, name) >= 0)
			value = stored_value(given->pstate, (Node *) column_ref(EXCLUDED_ALIAS, name), attr);
		else if (strcmp(name, "rb_branch") == 0)
			value = stored_value(given->pstate, rowbranch_target_value("layer"), attr);
		else if (strcmp(name, "rb_seq") == 0)
			value = stored_value(given->pstate, rowbranch_target_value("seq"), attr);
		else
			value = (Node *) makeConst(attr->atttypid, -1, InvalidOid, attr->attlen, (Datum) 0, false, attr->attbyval);
		row->args = lappend(row->args, value);
	}
	row->row_typeid = RelationGetForm(given->target->data)->reltype;
	row->row_format = COERCE_IMPLICIT_CAST;
	row->location = -1;
	return rowbranch_claim_key_call((Node *) row, given->target->arbiter_oids);
}

static Node *
seen_row_hold(GivenRow *given)
{
	ColumnRef  *row = makeNode(ColumnRef);

	row->fields = list_make2(makeString(SEEN_ALIAS), makeNode(A_Star));
	row->location = -1;
	return rowbranch_hold_row_call(transformExpr(given->pstate, (Node *) row, given->pstate->p_expr_kind),
								   RelationGetForm(given->target->view)->reltype,
								   given->target->conflict->action == ONCONFLICT_UPDATE);
}

static Node *
rows_of(UpsertTarget *target, Relation pk)
{
	RangeSubselect *proposed = makeNode(RangeSubselect);
	SelectStmt *all = makeNode(SelectStmt);
	ColumnRef  *star = makeNode(ColumnRef);
	RangeVar   *own = makeRangeVar("rowbranch", pstrdup(RelationGetRelationName(target->data)), -1);
	RangeVar   *view = makeRangeVar(get_namespace_name(RelationGetNamespace(target->view)),
									pstrdup(RelationGetRelationName(target->view)), -1);
	SelectStmt *seen = makeNode(SelectStmt);
	ColumnRef  *seen_star = makeNode(ColumnRef);
	RangeSubselect *seen_row = makeNode(RangeSubselect);
	A_Const    *no_offset = makeNode(A_Const);
	A_Const    *always = makeNode(A_Const);
	JoinExpr   *with_own = makeNode(JoinExpr);
	JoinExpr   *with_view = makeNode(JoinExpr);

	always->val.boolval.type = T_Boolean;
	always->val.boolval.boolval = true;
	always->location = -1;
	star->fields = list_make1(makeNode(A_Star));
	star->location = -1;
	all->targetList = list_make1(res_target(NULL, (Node *) star));
	all->fromClause = list_make1(makeRangeVar(NULL, SOURCE_ALIAS(target), -1));
	proposed->subquery = (Node *) all;
	proposed->alias = makeAlias(EXCLUDED_ALIAS, list_copy(target->columns));
	own->alias = makeAlias(OWN_ALIAS, NIL);
	with_own->jointype = JOIN_LEFT;
	with_own->larg = (Node *) proposed;
	with_own->rarg = (Node *) own;
	with_own->quals = (Node *) makeBoolExpr(AND_EXPR,
											list_make2(operator_expr("=", (Node *) column_ref(OWN_ALIAS, "rb_branch"),
																	 rowbranch_target_value("layer")),
													   keys_equal(pk, target, OWN_ALIAS, EXCLUDED_ALIAS)), -1);
	if (target->is_streamed)
	{
		with_own->rarg = row_by_row(own, with_own->quals);
		with_own->quals = copyObject((Node *) always);
	}
	view->alias = makeAlias(SEEN_ALIAS, NIL);
	view->inh = true;
	seen_star->fields = list_make2(makeString(SEEN_ALIAS), makeNode(A_Star));
	seen_star->location = -1;
	seen->targetList = list_make1(res_target(NULL, (Node *) seen_star));
	seen->fromClause = list_make1(view);
	seen->whereClause = (Node *) makeBoolExpr(AND_EXPR,
											  list_make2(null_test((Node *) column_ref(OWN_ALIAS, "rb_branch"), IS_NULL),
														 keys_equal(pk, target, SEEN_ALIAS, EXCLUDED_ALIAS)), -1);
	no_offset->val.ival.type = T_Integer;
	no_offset->val.ival.ival = 0;
	no_offset->location = -1;
	seen->limitOffset = (Node *) no_offset;
	seen->limitOption = LIMIT_OPTION_COUNT;
	seen_row->lateral = true;
	seen_row->subquery = (Node *) seen;
	seen_row->alias = makeAlias(target->refname, NIL);
	with_view->jointype = JOIN_LEFT;
	with_view->larg = (Node *) with_own;
	with_view->rarg = (Node *) seen_row;
	with_view->quals = (Node *) always;
	return (Node *) with_view;
}

static Node *
row_by_row(RangeVar *own, Node *quals)
{
	RangeSubselect *own_row = makeNode(RangeSubselect);
	SelectStmt *select = makeNode(SelectStmt);
	A_Const    *no_offset = makeNode(A_Const);

	select->targetList = list_make2(res_target("rb_branch", (Node *) column_ref(OWN_ALIAS, "rb_branch")),
									res_target("rb_dead", (Node *) column_ref(OWN_ALIAS, "rb_dead")));
	select->fromClause = list_make1(own);
	select->whereClause = quals;
	no_offset->val.ival.type = T_Integer;
	no_offset->val.ival.ival = 0;
	no_offset->location = -1;
	select->limitOffset = (Node *) no_offset;
	select->limitOption = LIMIT_OPTION_COUNT;
	own_row->lateral = true;
	own_row->subquery = (Node *) select;
	own_row->alias = makeAlias(OWN_ALIAS, NIL);
	return (Node *) own_row;
}

static Node *
proposed_value(UpsertTarget *target, Relation pk, const char *name, bool is_update)
{
	SubLink    *own = makeNode(SubLink);
	SubLink    *given = makeNode(SubLink);
	SelectStmt *own_select = makeNode(SelectStmt);
	SelectStmt *given_select = makeNode(SelectStmt);
	RangeVar   *was = makeRangeVar("rowbranch", pstrdup(RelationGetRelationName(target->data)), -1);

	if (!is_update)
		return (Node *) column_ref(EXCLUDED_ALIAS, name);
	was->alias = makeAlias(WAS_ALIAS, NIL);
	own_select->targetList = list_make1(res_target(NULL, typed_const("1", "int4")));
	own_select->fromClause = list_make1(was);
	own_select->whereClause = (Node *) makeBoolExpr(AND_EXPR,
													list_make2(operator_expr("=", (Node *) column_ref(WAS_ALIAS, "rb_branch"),
																			 (Node *) column_ref(EXCLUDED_ALIAS, "rb_branch")),
															   keys_equal(pk, target, WAS_ALIAS, EXCLUDED_ALIAS)), -1);
	own->subLinkType = EXISTS_SUBLINK;
	own->subselect = (Node *) own_select;
	own->location = -1;
	given_select->targetList = list_make1(res_target(NULL, source_column(target,name)));
	given_select->fromClause = list_make1(makeRangeVar(NULL, SOURCE_ALIAS(target), -1));
	given_select->whereClause = keys_equal(pk, target, SOURCE_ALIAS(target), EXCLUDED_ALIAS);
	given->subLinkType = EXPR_SUBLINK;
	given->subselect = (Node *) given_select;
	given->location = -1;
	return case_when((Node *) own, (Node *) column_ref(EXCLUDED_ALIAS, name), (Node *) given);
}

static Node *
with_proposed(Node *expr, UpsertTarget *target, Relation pk, const char *column)
{
	SubLink    *sublink = makeNode(SubLink);
	SelectStmt *outer = makeNode(SelectStmt);
	SelectStmt *inner = makeNode(SelectStmt);
	RangeSubselect *proposed = makeNode(RangeSubselect);
	Node	   *value = column != NULL ? assigned_to(target, column, expr) : expr;
	ListCell   *cell;

	if (!refers_to_excluded(expr, NULL))
		return value;
	foreach(cell, target->view_columns)
		inner->targetList = lappend(inner->targetList,
									res_target(strVal(lfirst(cell)), proposed_value(target, pk, strVal(lfirst(cell)), true)));
	proposed->subquery = (Node *) inner;
	proposed->alias = makeAlias(EXCLUDED_ALIAS, NIL);
	outer->targetList = list_make1(res_target(NULL, value));
	outer->fromClause = list_make1(proposed);
	sublink->subLinkType = EXPR_SUBLINK;
	sublink->subselect = (Node *) outer;
	sublink->location = -1;
	return (Node *) sublink;
}

static ReturningClause *
returning_of(ReturningClause *returning, UpsertTarget *target)
{
	ReturningClause *expanded;
	ListCell   *cell;

	if (returning == NULL)
		return NULL;
	expanded = makeNode(ReturningClause);
	foreach(cell, returning->exprs)
	{
		ResTarget  *item = lfirst_node(ResTarget, cell);
		const char *relation = target->refname;
		ListCell   *column;

		if (is_old_or_new_star(item->val, target))
			relation = strVal(linitial(((ColumnRef *) item->val)->fields));
		else if (!is_row_star(item->val, target->refname))
		{
			item = copyObject(item);
			if (item->name == NULL)
				item->name = FigureColname(item->val);
			rowbranch_map_old(item->val, target->refname);
			expanded->exprs = lappend(expanded->exprs, item);
			continue;
		}
		foreach(column, target->view_columns)
		{
			ColumnRef  *value = column_ref(relation, strVal(lfirst(column)));

			rowbranch_map_old((Node *) value, target->refname);
			expanded->exprs = lappend(expanded->exprs, res_target(strVal(lfirst(column)), (Node *) value));
		}
	}
	return expanded;
}

static Node *
keys_equal(Relation pk, UpsertTarget *target, const char *left, const char *right)
{
	List	   *columns = NIL;

	for (int keyno = 1; keyno < pk->rd_index->indnkeyatts; keyno++)
	{
		char	   *name = get_attname(RelationGetRelid(target->data), pk->rd_index->indkey.values[keyno], false);
		Oid			type = pk->rd_opcintype[keyno];
		Oid			equality = get_opfamily_member(pk->rd_opfamily[keyno], type, type, BTEqualStrategyNumber);
		Oid			collation = pk->rd_indcollation[keyno];
		Node	   *existing = key_column(target, left, name);

		if (!OidIsValid(equality))
			elog(ERROR, "no equality operator for column \"%s\" of index \"%s\"", name, RelationGetRelationName(pk));
		if (OidIsValid(collation))
		{
			CollateClause *collate = makeNode(CollateClause);

			collate->arg = existing;
			collate->collname = qualified_collation(collation);
			collate->location = -1;
			existing = (Node *) collate;
		}
		columns = lappend(columns, rowbranch_operator_expr(equality, get_atttype(RelationGetRelid(target->data), pk->rd_index->indkey.values[keyno]),
														   existing, key_column(target, right, name)));
	}
	if (list_length(columns) == 1)
		return linitial(columns);
	return (Node *) makeBoolExpr(AND_EXPR, columns, -1);
}

static Node *
key_column(UpsertTarget *target, const char *relation, const char *name)
{
	if (strcmp(relation, SOURCE_ALIAS(target)) == 0 || strcmp(relation, EARLIER_ALIAS(target)) == 0)
		return source_column_in(target, relation, name);
	return (Node *) column_ref(relation, name);
}

static void
add_order(SelectStmt *proposed, UpsertTarget *target)
{
	FuncCall   *row_number = makeFuncCall(list_make2(makeString("pg_catalog"), makeString("row_number")), NIL,
										  COERCE_EXPLICIT_CALL, -1);
	WindowDef  *window = makeNode(WindowDef);

	window->frameOptions = FRAMEOPTION_DEFAULTS;
	window->location = -1;
	row_number->over = window;
	proposed->targetList = lappend(proposed->targetList, res_target(ORDER_COLUMN(target), (Node *) row_number));
}

static Node *
first_of_key(UpsertTarget *target, Relation pk)
{
	SelectStmt *earlier = makeNode(SelectStmt);
	RangeVar   *proposed = makeRangeVar(NULL, SOURCE_ALIAS(target), -1);

	proposed->alias = makeAlias(EARLIER_ALIAS(target), NIL);
	earlier->targetList = list_make1(res_target(NULL, typed_const("1", "int4")));
	earlier->fromClause = list_make1(proposed);
	earlier->whereClause = (Node *) makeBoolExpr(AND_EXPR,
												 list_make2(operator_expr("<", (Node *) column_ref(EARLIER_ALIAS(target), ORDER_COLUMN(target)),
																		  (Node *) column_ref(EXCLUDED_ALIAS, ORDER_COLUMN(target))),
															keys_equal(pk, target, EARLIER_ALIAS(target), EXCLUDED_ALIAS)), -1);
	return not_exists(earlier);
}

static List *
values_free(InsertStmt *insert, UpsertTarget *target)
{
	List	   *indexes = arbiter_indexes(insert, target);
	List	   *conditions = NIL;
	ListCell   *cell;

	foreach(cell, indexes)
		if (!((Relation) lfirst(cell))->rd_index->indisprimary)
			conditions = lappend(conditions, not_seen((Relation) lfirst(cell), target, EXCLUDED_ALIAS));
	if (!target->is_streamed)
		foreach(cell, indexes)
			conditions = lappend(conditions, no_earlier_free((Relation) lfirst(cell), target));
	foreach(cell, indexes)
		index_close((Relation) lfirst(cell), AccessShareLock);
	return conditions;
}

static Node *
not_seen(Relation index, UpsertTarget *target, const char *proposed)
{
	SelectStmt *existing = makeNode(SelectStmt);
	A_Const    *no_offset = makeNode(A_Const);

	existing->fromClause = list_make1(conflict_read(target));
	existing->whereClause = index_match(index, target, SEEN_ALIAS, false, proposed);
	if (index->rd_index->indisexclusion)
		return counts_none(existing);
	no_offset->val.ival.type = T_Integer;
	no_offset->val.ival.ival = 0;
	no_offset->location = -1;
	existing->targetList = list_make1(res_target(NULL, typed_const("1", "int4")));
	existing->limitOffset = (Node *) no_offset;
	existing->limitOption = LIMIT_OPTION_COUNT;
	return not_exists(existing);
}

static RangeVar *
conflict_read(UpsertTarget *target)
{
	RangeVar   *view = makeRangeVar(get_namespace_name(RelationGetNamespace(target->view)),
									pstrdup(RelationGetRelationName(target->view)), -1);

	view->alias = makeAlias(SEEN_ALIAS, NIL);
	target->conflict_read_aliases = lappend(target->conflict_read_aliases, view->alias);
	return view;
}

static Node *
no_earlier_free(Relation index, UpsertTarget *target)
{
	SelectStmt *earlier = makeNode(SelectStmt);
	RangeVar   *free = makeRangeVar(NULL, FREE_CTE(target), -1);

	free->alias = makeAlias(EARLIER_ALIAS(target), NIL);
	earlier->targetList = list_make1(res_target(NULL, typed_const("1", "int4")));
	earlier->fromClause = list_make1(free);
	earlier->whereClause = (Node *) makeBoolExpr(AND_EXPR,
												 list_make2(operator_expr("<", (Node *) column_ref(EARLIER_ALIAS(target), ORDER_COLUMN(target)),
																		  (Node *) column_ref(EXCLUDED_ALIAS, ORDER_COLUMN(target))),
															index_match(index, target, EARLIER_ALIAS(target), true, EXCLUDED_ALIAS)), -1);
	return not_exists(earlier);
}

static CommonTableExpr *
free_rows(InsertStmt *insert, UpsertTarget *target, const char *proposed_name)
{
	CommonTableExpr *cte = makeNode(CommonTableExpr);
	SelectStmt *free = makeNode(SelectStmt);
	RangeVar   *proposed = makeRangeVar(NULL, pstrdup(proposed_name), -1);
	ColumnRef  *star = makeNode(ColumnRef);
	List	   *indexes = arbiter_indexes(insert, target);
	List	   *conditions = NIL;
	ListCell   *cell;

	foreach(cell, indexes)
	{
		conditions = lappend(conditions, not_seen((Relation) lfirst(cell), target, EARLIER_ALIAS(target)));
		index_close((Relation) lfirst(cell), AccessShareLock);
	}
	star->fields = list_make1(makeNode(A_Star));
	star->location = -1;
	proposed->alias = makeAlias(EARLIER_ALIAS(target), NIL);
	free->targetList = list_make1(res_target(NULL, (Node *) star));
	free->fromClause = list_make1(proposed);
	free->whereClause = (Node *) makeBoolExpr(AND_EXPR, conditions, -1);
	cte->ctename = FREE_CTE(target);
	cte->ctematerialized = CTEMaterializeAlways;
	cte->ctequery = (Node *) free;
	cte->location = -1;
	return cte;
}

static Node *
counts_none(SelectStmt *select)
{
	FuncCall   *count = makeFuncCall(list_make2(makeString("pg_catalog"), makeString("count")), NIL, COERCE_EXPLICIT_CALL, -1);
	SubLink    *counted = makeNode(SubLink);

	count->agg_star = true;
	select->targetList = list_make1(res_target(NULL, (Node *) count));
	counted->subLinkType = EXPR_SUBLINK;
	counted->subselect = (Node *) select;
	counted->location = -1;
	return operator_expr("=", (Node *) counted, typed_const("0", "int8"));
}

static Node *
not_exists(SelectStmt *select)
{
	SubLink    *exists = makeNode(SubLink);

	exists->subLinkType = EXISTS_SUBLINK;
	exists->subselect = (Node *) select;
	exists->location = -1;
	return (Node *) makeBoolExpr(NOT_EXPR, list_make1(exists), -1);
}

static Relation
primary_key_of(Relation data)
{
	List	   *indexes = RelationGetIndexList(data);
	ListCell   *cell;

	foreach(cell, indexes)
	{
		Relation	index = index_open(lfirst_oid(cell), AccessShareLock);

		if (index->rd_index->indisprimary)
			return index;
		index_close(index, AccessShareLock);
	}
	elog(ERROR, "rowbranch: storage table \"%s\" has no primary key", RelationGetRelationName(data));
	return NULL;
}

static ResTarget *
set_of(OnConflictClause *conflict, const char *name)
{
	ListCell   *cell;

	foreach(cell, conflict->targetList)
		if (strcmp(lfirst_node(ResTarget, cell)->name, name) == 0)
			return lfirst_node(ResTarget, cell);
	return NULL;
}

static Node *
case_when(Node *condition, Node *then, Node *otherwise)
{
	CaseExpr   *expr = makeNode(CaseExpr);
	CaseWhen   *when = makeNode(CaseWhen);

	when->expr = (Expr *) condition;
	when->result = (Expr *) then;
	when->location = -1;
	expr->args = list_make1(when);
	expr->defresult = (Expr *) otherwise;
	expr->location = -1;
	return (Node *) expr;
}

static Node *
assigned_to(UpsertTarget *target, const char *column, Node *value)
{
	SetRef	   *marked = (SetRef *) newNode(sizeof(SetRef), T_ColumnRef);

	marked->ref.fields = target->set_mark;
	marked->ref.location = -1;
	marked->value = value;
	marked->attnum = attnameAttNum(target->view, column, false);
	return (Node *) marked;
}

static Node *
null_test(Node *arg, NullTestType type)
{
	NullTest   *test = makeNode(NullTest);

	test->arg = (Expr *) arg;
	test->nulltesttype = type;
	test->location = -1;
	return (Node *) test;
}

static Node *
typed_const(const char *value, const char *type)
{
	TypeCast   *cast = makeNode(TypeCast);

	cast->arg = makeStringConst(pstrdup(value), -1);
	cast->typeName = makeTypeNameFromNameList(list_make2(makeString("pg_catalog"), makeString(pstrdup(type))));
	cast->location = -1;
	return (Node *) cast;
}

static Node *
operator_expr(const char *name, Node *left, Node *right)
{
	return (Node *) makeA_Expr(AEXPR_OP, list_make2(makeString("pg_catalog"), makeString(pstrdup(name))), left, right, -1);
}

static ResTarget *
res_target(const char *name, Node *value)
{
	ResTarget  *target = makeNode(ResTarget);

	target->name = name ? pstrdup(name) : NULL;
	target->val = value;
	target->location = -1;
	return target;
}

static InsertStmt *
insert_of_kept(InsertStmt *insert, UpsertTarget *target)
{
	InsertStmt *rewritten = makeNode(InsertStmt);
	SelectStmt *select = makeNode(SelectStmt);
	CommonTableExpr *proposed = proposed_rows(insert, target);
	RangeVar   *kept = makeRangeVar(NULL, KEPT_CTE(target), -1);
	SortBy	   *in_order = makeNode(SortBy);
	ListCell   *cell;

	rewritten->withClause = makeNode(WithClause);
	rewritten->withClause->location = -1;
	if (insert->withClause != NULL)
	{
		rewritten->withClause->ctes = list_copy(insert->withClause->ctes);
		rewritten->withClause->recursive = insert->withClause->recursive;
	}
	rewritten->withClause->ctes = list_concat(rewritten->withClause->ctes,
											  list_make3(proposed, free_rows(insert, target, PROPOSED_CTE(target)), kept_rows(insert, target)));
	rewritten->relation = insert->relation;
	rewritten->override = insert->override;
	rewritten->returningClause = insert->returningClause;
	foreach(cell, target->columns)
	{
		if (is_generated(target, strVal(lfirst(cell))))
			continue;
		rewritten->cols = lappend(rewritten->cols, res_target(strVal(lfirst(cell)), NULL));
		select->targetList = lappend(select->targetList,
									 res_target(NULL, source_column(target,strVal(lfirst(cell)))));
	}
	kept->alias = makeAlias(SOURCE_ALIAS(target), NIL);
	select->fromClause = list_make1(kept);
	in_order->node = (Node *) column_ref(SOURCE_ALIAS(target), ORDER_COLUMN(target));
	in_order->sortby_dir = SORTBY_DEFAULT;
	in_order->sortby_nulls = SORTBY_NULLS_DEFAULT;
	in_order->location = -1;
	select->sortClause = list_make1(in_order);
	rewritten->selectStmt = (Node *) select;
	return rewritten;
}

static CommonTableExpr *
proposed_rows(InsertStmt *insert, UpsertTarget *target)
{
	CommonTableExpr *proposed = makeNode(CommonTableExpr);

	proposed->ctename = PROPOSED_CTE(target);
	proposed->ctematerialized = CTEMaterializeAlways;
	proposed->ctequery = castNode(RangeSubselect, source_of(insert, target))->subquery;
	proposed->location = -1;
	add_order(castNode(SelectStmt, proposed->ctequery), target);
	return proposed;
}

static SelectStmt *
with_triggers(SelectStmt *given, UpsertTarget *target)
{
	SelectStmt *fired = makeNode(SelectStmt);
	SelectStmt *kept = makeNode(SelectStmt);
	RangeSubselect *given_rows = makeNode(RangeSubselect);
	RangeSubselect *fired_rows = makeNode(RangeSubselect);
	A_Const    *no_offset = makeNode(A_Const);
	A_Const    *dropped = makeNode(A_Const);

	if (!rowbranch_fires_before(target->view, target->data, TRIGGER_EVENT_INSERT))
		return given;
	given_rows->subquery = (Node *) given;
	given_rows->alias = makeAlias(GIVEN_ALIAS, NIL);
	target->fired_ref = column_ref(GIVEN_ALIAS, FIRED_COLUMN);
	fired->targetList = list_make1(res_target(FIRED_COLUMN, (Node *) target->fired_ref));
	fired->fromClause = list_make1(given_rows);
	no_offset->val.ival.type = T_Integer;
	no_offset->val.ival.ival = 0;
	no_offset->location = -1;
	fired->limitOffset = (Node *) no_offset;
	fired->limitOption = LIMIT_OPTION_COUNT;
	foreach_node(String, name, target->columns)
	{
		ColumnRef  *column = (ColumnRef *) source_column_in(target, FIRED_ALIAS, strVal(name));
		A_Indirection *value = makeNode(A_Indirection);

		value->arg = (Node *) column_ref(FIRED_ALIAS, FIRED_COLUMN);
		value->indirection = list_make1(makeString(pstrdup(strVal(name))));
		kept->targetList = lappend(kept->targetList, res_target(strVal(llast(column->fields)), (Node *) value));
	}
	fired_rows->subquery = (Node *) fired;
	fired_rows->alias = makeAlias(FIRED_ALIAS, NIL);
	kept->fromClause = list_make1(fired_rows);
	dropped->isnull = true;
	dropped->location = -1;
	kept->whereClause = (Node *) makeSimpleA_Expr(AEXPR_DISTINCT, "=", (Node *) column_ref(FIRED_ALIAS, FIRED_COLUMN),
												  (Node *) dropped, -1);
	return kept;
}

static SelectStmt *
with_generated(SelectStmt *given, UpsertTarget *target)
{
	SelectStmt *computed = makeNode(SelectStmt);
	RangeSubselect *rows = makeNode(RangeSubselect);
	ListCell   *cell;

	foreach(cell, target->columns)
	{
		char	   *name = strVal(lfirst(cell));
		ColumnRef  *column = (ColumnRef *) source_column_in(target, GIVEN_ALIAS, name);
		AttrNumber	attnum = get_attnum(RelationGetRelid(target->data), name);
		char	   *output = strVal(llast(column->fields));

		if (TupleDescAttr(RelationGetDescr(target->data), attnum - 1)->attgenerated == ATTRIBUTE_GENERATED_STORED ||
			(TupleDescAttr(RelationGetDescr(target->data), attnum - 1)->attgenerated == ATTRIBUTE_GENERATED_VIRTUAL &&
			 (is_excluded_read(target, name) || is_policy_read(target->data, name))))
		{
			column = column_ref(GIVEN_ALIAS, name);
			target->computed_refs = lappend(target->computed_refs, column);
		}
		computed->targetList = lappend(computed->targetList, res_target(output, (Node *) column));
	}
	if (target->computed_refs == NIL)
		return given;
	rows->subquery = (Node *) given;
	rows->alias = makeAlias(GIVEN_ALIAS, NIL);
	computed->fromClause = list_make1(rows);
	return computed;
}

static bool
is_excluded_read(UpsertTarget *target, const char *name)
{
	ColumnRead	read = {0};

	if (target->conflict == NULL || target->conflict->exclRelIndex == 0)
		return false;
	read.varno = target->conflict->exclRelIndex;
	read.attno = get_attnum(RelationGetRelid(target->view), name);
	return reads_column((Node *) target->conflict->onConflictSet, &read) || reads_column(target->conflict->onConflictWhere, &read);
}

static bool
is_policy_read(Relation data, const char *name)
{
	ColumnRead	read = {0};

	if (data->rd_rsdesc == NULL)
		return false;
	read.varno = 1;
	read.attno = get_attnum(RelationGetRelid(data), name);
	foreach_ptr(RowSecurityPolicy, policy, data->rd_rsdesc->policies)
	{
		if (reads_column((Node *) policy->qual, &read) || reads_column((Node *) policy->with_check_qual, &read))
			return true;
	}
	return false;
}

static bool
reads_column(Node *node, ColumnRead *read)
{
	bool		found;

	if (node == NULL)
		return false;
	if (IsA(node, Var))
		return ((Var *) node)->varno == read->varno && ((Var *) node)->varlevelsup == read->levels_up &&
			(((Var *) node)->varattno == read->attno || ((Var *) node)->varattno == InvalidAttrNumber);
	if (!IsA(node, Query))
		return expression_tree_walker(node, reads_column, read);
	read->levels_up++;
	found = query_tree_walker((Query *) node, reads_column, read, 0);
	read->levels_up--;
	return found;
}

static SelectStmt *
with_checks(SelectStmt *given, UpsertTarget *target)
{
	SelectStmt *checked = makeNode(SelectStmt);
	RangeSubselect *rows = makeNode(RangeSubselect);

	foreach_node(String, name, target->columns)
	{
		Node	   *column = source_column_in(target, CHECKED_ALIAS, strVal(name));

		checked->targetList = lappend(checked->targetList, res_target(strVal(llast(((ColumnRef *) column)->fields)), column));
	}
	rows->subquery = (Node *) given;
	rows->alias = makeAlias(CHECKED_ALIAS, NIL);
	checked->fromClause = list_make1(rows);
	target->check_ref = column_ref(CHECKED_ALIAS, CHECK_MARK);
	checked->whereClause = (Node *) target->check_ref;
	return checked;
}

static ParseState *
compute_generated(ParseState *pstate, UpsertTarget *target)
{
	ParseState *computing = rowbranch_copy_hooks(pstate);

	target->previous_hook = computing->p_pre_columnref_hook;
	computing->p_pre_columnref_hook = generated_column;
	analyzed_target = target;
	return computing;
}

static Node *
generated_column(ParseState *pstate, ColumnRef *cref)
{
	UpsertTarget *target = analyzed_target;
	GivenRow	given = {pstate, target};
	AttrNumber	attnum;
	Node	   *value;

	if (cref->fields == target->given_mark)
	{
		GivenRef   *ref = (GivenRef *) cref;

		return ref->items != NULL ? given_item(&given, ref) : given_column(&given, ref->number);
	}
	if (cref->fields == target->met_mark)
		return met_once(&given, (MetRef *) cref);
	if (cref->fields == target->set_mark)
		return set_value(&given, (SetRef *) cref);
	if (cref == target->check_ref)
		return given_row_check(&given);
	if (cref == target->fired_ref)
		return given_row_fired(&given);
	if (cref == target->claim_ref)
		return given_row_claim(&given);
	if (cref == target->hold_ref)
		return seen_row_hold(&given);
	if (!list_member_ptr(target->computed_refs, cref))
		return target->previous_hook ? target->previous_hook(pstate, cref) : NULL;
	attnum = attnameAttNum(target->data, strVal(llast(cref->fields)), false);
	value = on_given_columns(build_column_default(target->data, attnum), &given);
	return collated(value, TupleDescAttr(RelationGetDescr(target->data), attnum - 1)->attcollation);
}

static Node *
given_item(GivenRow *given, GivenRef *ref)
{
	GivenItems *items = ref->items;
	Node	   *value;

	if (items->analyzed == NIL)
		items->analyzed = transformExpressionList(given->pstate, items->raw, EXPR_KIND_VALUES, true);
	value = list_nth(items->analyzed, ref->number);
	if (IsA(value, SetToDefault))
		return default_value(given->target, list_nth_node(TargetEntry, given->target->given, ref->number)->resno);
	value = without_indirection(assigned(given, NULL, value, ref->number));
	assign_expr_collations(given->pstate, value);
	return collated(value, get_typcollation(exprType(value)));
}

static Node *
without_indirection(Node *value)
{
	for (;;)
	{
		Node	   *stored = value;

		while (IsA(stored, CoerceToDomain))
			stored = (Node *) ((CoerceToDomain *) stored)->arg;
		if (IsA(stored, FieldStore))
			value = linitial(((FieldStore *) stored)->newvals);
		else if (IsA(stored, SubscriptingRef) && ((SubscriptingRef *) stored)->refassgnexpr != NULL)
			value = (Node *) ((SubscriptingRef *) stored)->refassgnexpr;
		else
			return value;
	}
}

static Node *
given_column(GivenRow *given, AttrNumber attnum)
{
	UpsertTarget *target = given->target;
	Form_pg_attribute attr = TupleDescAttr(RelationGetDescr(target->view), attnum - 1);
	Node	   *value = NULL;

	if (!(target->draws_identity && is_identity(target, NameStr(attr->attname))))
	{
		foreach_node(TargetEntry, entry, target->given)
		{
			int			number = foreach_current_index(entry);

			if (entry->resno == attnum)
				value = assigned(given, value, source_item(given, number), number);
		}
	}
	if (value == NULL)
		value = default_value(target, attnum);
	assign_expr_collations(given->pstate, value);
	return collated(value, attr->attcollation);
}

static Node *
source_item(GivenRow *given, int number)
{
	ParseState *pstate = given->pstate;
	TargetEntry *entry = list_nth_node(TargetEntry, given->target->given, number);
	Node	   *item = transformExpr(pstate, (Node *) column_ref(RAW_ALIAS, psprintf("c%d", number + 1)), pstate->p_expr_kind);
	Query	   *source;
	Const	   *literal;

	if (given->target->is_values || contain_vars_of_level((Node *) entry->expr, 0))
		return item;
	source = rt_fetch(castNode(Var, item)->varno, pstate->p_rtable)->subquery;
	literal = (Const *) get_tle_by_resno(source->targetList, ((Var *) item)->varattno)->expr;
	if (!IsA(literal, Const) || literal->consttype != TEXTOID)
		return item;
	return (Node *) makeConst(UNKNOWNOID, -1, InvalidOid, -2,
							  literal->constisnull ? (Datum) 0 : CStringGetDatum(TextDatumGetCString(literal->constvalue)),
							  literal->constisnull, false);
}

static Node *
assigned(GivenRow *given, Node *base, Node *value, int number)
{
	ParseState *pstate = given->pstate;
	UpsertTarget *target = given->target;
	TargetEntry *entry = list_nth_node(TargetEntry, target->given, number);
	Form_pg_attribute attr = TupleDescAttr(RelationGetDescr(target->view), entry->resno - 1);
	List	   *indirection = NIL;
	List	   *visible = pstate->p_namespace;

	if (target->given_cols != NIL)
		indirection = copyObject(list_nth_node(ResTarget, target->given_cols, number)->indirection);
	while (base != NULL && IsA(base, CoerceToDomain))
		base = (Node *) ((CoerceToDomain *) base)->arg;
	if (base == NULL)
		base = (Node *) makeNullConst(attr->atttypid, attr->atttypmod, attr->attcollation);
	pstate->p_namespace = NIL;
	value = transformAssignmentIndirection(pstate, base, NameStr(attr->attname), false, attr->atttypid, attr->atttypmod,
										   attr->attcollation, indirection, list_head(indirection), value,
										   COERCION_ASSIGNMENT, -1);
	pstate->p_namespace = visible;
	return value;
}

static Node *
default_value(UpsertTarget *target, AttrNumber attnum)
{
	Form_pg_attribute attr = TupleDescAttr(RelationGetDescr(target->view), attnum - 1);
	Node	   *value = build_column_default(target->view, attnum);

	if (value == NULL)
		value = coerce_null_to_domain(attr->atttypid, attr->atttypmod, attr->attcollation, attr->attlen, attr->attbyval);
	return value;
}

static Node *
collated(Node *value, Oid collation)
{
	CollateExpr *collate;

	if (!OidIsValid(collation) || exprCollation(value) == collation)
		return value;
	collate = makeNode(CollateExpr);
	collate->arg = (Expr *) value;
	collate->collOid = collation;
	collate->location = -1;
	return (Node *) collate;
}

static Node *
met_once(GivenRow *given, MetRef *ref)
{
	ParseState *pstate = given->pstate;
	UpsertTarget *target = given->target;
	Node	   *applies = makeBoolConst(true, false);

	if (ref->where != NULL)
		applies = coerce_to_boolean(pstate, transformExpr(pstate, ref->where, pstate->p_expr_kind), "WHERE");
	foreach_oid(index, target->arbiters)
	{
		Node	   *key = transformExpr(pstate, index_key(target, index, ref->proposed), pstate->p_expr_kind);
		Node	   *order = (Node *) makeNullConst(INT8OID, -1, InvalidOid);

		if (ref->is_ordered)
			order = transformExpr(pstate, (Node *) column_ref(ref->proposed, ORDER_COLUMN(target)), pstate->p_expr_kind);
		applies = rowbranch_met_once_call(applies, index, key, order, ref->is_triggered);
	}
	return applies;
}

static Node *
index_key(UpsertTarget *target, Oid index, const char *proposed)
{
	char	   *sql = rowbranch_index_key_sql(index, CODE_PROPOSED);
	SelectStmt *select = (SelectStmt *) linitial_node(RawStmt, raw_parser(psprintf("SELECT %s", sql), RAW_PARSE_DEFAULT))->stmt;
	Node	   *key = own_references(linitial_node(ResTarget, select->targetList)->val);
	CodeSides	sides = {target, NULL, false, proposed};

	(void) replace_code_sides(key, &sides);
	return key;
}

static Node *
set_value(GivenRow *given, SetRef *ref)
{
	ParseState *pstate = given->pstate;
	Form_pg_attribute attr = TupleDescAttr(RelationGetDescr(given->target->view), ref->attnum - 1);
	Node	   *value = transformExpr(pstate, ref->value, pstate->p_expr_kind);

	value = coerce_to_target_type(pstate, value, exprType(value), attr->atttypid, attr->atttypmod, COERCION_ASSIGNMENT,
								  COERCE_IMPLICIT_CAST, -1);
	if (value == NULL)
		elog(ERROR, "rowbranch: column \"%s\" is set to a value of another type", NameStr(attr->attname));
	return value;
}

static Node *
given_row_check(GivenRow *given)
{
	TupleDesc	desc = RelationGetDescr(given->target->data);
	RowExpr    *row = makeNode(RowExpr);

	for (int i = 0; i < desc->natts; i++)
	{
		Form_pg_attribute attr = TupleDescAttr(desc, i);
		Node	   *value;

		if (attr->attisdropped)
			value = (Node *) makeNullConst(INT4OID, -1, InvalidOid);
		else if (column_position(given->target->columns, NameStr(attr->attname)) >= 0)
			value = given_value(given, CHECKED_ALIAS, attr);
		else
			value = (Node *) makeConst(attr->atttypid, -1, InvalidOid, attr->attlen, (Datum) 0, false, attr->attbyval);
		row->args = lappend(row->args, value);
	}
	row->row_typeid = RelationGetForm(given->target->data)->reltype;
	row->row_format = COERCE_IMPLICIT_CAST;
	row->location = -1;
	return rowbranch_row_checked_call((Node *) row);
}

static Node *
given_row_fired(GivenRow *given)
{
	TupleDesc	desc = RelationGetDescr(given->target->view);
	Oid			rowtype = RelationGetForm(given->target->view)->reltype;
	RowExpr    *row = makeNode(RowExpr);

	for (int i = 0; i < desc->natts; i++)
	{
		Form_pg_attribute attr = TupleDescAttr(desc, i);
		Node	   *value;

		if (attr->attisdropped)
			value = (Node *) makeNullConst(INT4OID, -1, InvalidOid);
		else if (is_generated(given->target, NameStr(attr->attname)))
			value = (Node *) makeNullConst(attr->atttypid, attr->atttypmod, attr->attcollation);
		else
			value = given_value(given, GIVEN_ALIAS, attr);
		row->args = lappend(row->args, value);
	}
	row->row_typeid = rowtype;
	row->row_format = COERCE_IMPLICIT_CAST;
	row->location = -1;
	return rowbranch_before_insert_call((Node *) row, rowtype);
}

static Node *
on_given_columns(Node *node, GivenRow *given)
{
	Relation	data = given->target->data;

	if (node == NULL)
		return NULL;
	if (!IsA(node, Var))
		return expression_tree_mutator(node, on_given_columns, given);
	if (((Var *) node)->varattno == TableOidAttributeNumber)
		return (Node *) makeConst(OIDOID, -1, InvalidOid, sizeof(Oid), ObjectIdGetDatum(RelationGetRelid(data)), false, true);
	return given_value(given, GIVEN_ALIAS, TupleDescAttr(RelationGetDescr(data), ((Var *) node)->varattno - 1));
}

static Node *
given_value(GivenRow *given, const char *relation, Form_pg_attribute attr)
{
	return stored_value(given->pstate, source_column_in(given->target, relation, NameStr(attr->attname)), attr);
}

static Node *
stored_value(ParseState *pstate, Node *raw, Form_pg_attribute attr)
{
	Node	   *column = transformExpr(pstate, raw, pstate->p_expr_kind);

	if (IsA(column, Var))
		((Var *) column)->varcollid = attr->attcollation;
	column = coerce_to_target_type(pstate, column, exprType(column), attr->atttypid, attr->atttypmod,
								   COERCION_ASSIGNMENT, COERCE_IMPLICIT_CAST, -1);
	if (column == NULL)
		elog(ERROR, "rowbranch: column \"%s\" of a proposed row has another type", NameStr(attr->attname));
	return column;
}

static CommonTableExpr *
kept_rows(InsertStmt *insert, UpsertTarget *target)
{
	const char *sql =
		"WITH RECURSIVE rowbranch_first AS MATERIALIZED ("
		"SELECT rowbranch_excluded.* FROM rowbranch_free AS rowbranch_excluded WHERE NOT EXISTS ("
		"SELECT 1 FROM rowbranch_free AS rowbranch_earlier "
		"WHERE rowbranch_earlier.rowbranch_order OPERATOR(pg_catalog.<) rowbranch_excluded.rowbranch_order AND match_mark)), "
		"rowbranch_open AS MATERIALIZED ("
		"SELECT rowbranch_excluded.* FROM rowbranch_free AS rowbranch_excluded "
		"WHERE NOT EXISTS (SELECT 1 FROM rowbranch_first AS rowbranch_earlier "
		"WHERE rowbranch_earlier.rowbranch_order OPERATOR(pg_catalog.=) rowbranch_excluded.rowbranch_order) "
		"AND NOT EXISTS (SELECT 1 FROM rowbranch_first AS rowbranch_earlier "
		"WHERE rowbranch_earlier.rowbranch_order OPERATOR(pg_catalog.<) rowbranch_excluded.rowbranch_order AND match_mark)), "
		"rowbranch_met AS MATERIALIZED ("
		"SELECT rowbranch_excluded.rowbranch_order, "
		"pg_catalog.row_number() OVER (ORDER BY rowbranch_excluded.rowbranch_order) AS rowbranch_step, "
		"ARRAY(SELECT rowbranch_earlier.rowbranch_order FROM rowbranch_open AS rowbranch_earlier "
		"WHERE rowbranch_earlier.rowbranch_order OPERATOR(pg_catalog.<) rowbranch_excluded.rowbranch_order AND match_mark) AS rowbranch_earlier_orders "
		"FROM rowbranch_open AS rowbranch_excluded), "
		"rowbranch_steps (rowbranch_step, rowbranch_orders) AS ("
		"SELECT 0::pg_catalog.int8, '{}'::pg_catalog.int8[] UNION ALL "
		"SELECT m.rowbranch_step, CASE WHEN m.rowbranch_earlier_orders OPERATOR(pg_catalog.&&) s.rowbranch_orders THEN s.rowbranch_orders "
		"ELSE s.rowbranch_orders OPERATOR(pg_catalog.||) m.rowbranch_order END "
		"FROM rowbranch_steps AS s JOIN rowbranch_met AS m ON m.rowbranch_step OPERATOR(pg_catalog.=) (s.rowbranch_step OPERATOR(pg_catalog.+) 1)) "
		"SELECT * FROM rowbranch_first UNION ALL "
		"SELECT * FROM rowbranch_open WHERE rowbranch_order OPERATOR(pg_catalog.=) ANY (("
		"SELECT s.rowbranch_orders FROM rowbranch_steps AS s ORDER BY s.rowbranch_step DESC LIMIT 1)::pg_catalog.int8[])";
	CommonTableExpr *cte = makeNode(CommonTableExpr);
	char	   *prefixed = text_to_cstring(DatumGetTextPP(DirectFunctionCall3Coll(replace_text, C_COLLATION_OID, CStringGetTextDatum(sql),
																				   CStringGetTextDatum(INTERNAL_PREFIX),
																				   CStringGetTextDatum(target->prefix))));
	SelectStmt *kept = (SelectStmt *) linitial_node(RawStmt, raw_parser(prefixed, RAW_PARSE_DEFAULT))->stmt;
	Relation	index = named_arbiter(target, insert->onConflictClause);

	(void) own_references((Node *) kept);
	(void) fill_match((Node *) kept, index_match(index, target, EARLIER_ALIAS(target), true, SOURCE_ALIAS(target)));
	index_close(index, AccessShareLock);
	cte->ctename = KEPT_CTE(target);
	cte->ctematerialized = CTEMaterializeDefault;
	cte->ctequery = (Node *) kept;
	cte->location = -1;
	return cte;
}

static bool
fill_match(Node *node, void *context)
{
	if (node == NULL)
		return false;
	if (IsA(node, BoolExpr))
	{
		ListCell   *cell;

		foreach(cell, ((BoolExpr *) node)->args)
		{
			ColumnRef  *ref = IsA(lfirst(cell), ColumnRef) ? lfirst_node(ColumnRef, cell) : NULL;

			if (ref != NULL && list_length(ref->fields) == 1 && strcmp(strVal(linitial(ref->fields)), MATCH_MARK) == 0)
				lfirst(cell) = copyObject((Node *) context);
		}
	}
	return raw_expression_tree_walker(node, fill_match, context);
}

static void
carry_insert_permissions(Query *rewritten, Query *original)
{
	RTEPermissionInfo *from = getRTEPermissionInfo(original->rteperminfos, rt_fetch(original->resultRelation, original->rtable));
	RTEPermissionInfo *to = getRTEPermissionInfo(rewritten->rteperminfos, rt_fetch(rewritten->resultRelation, rewritten->rtable));

	to->requiredPerms = from->requiredPerms;
	to->checkAsUser = from->checkAsUser;
	to->selectedCols = bms_copy(from->selectedCols);
	to->insertedCols = bms_copy(from->insertedCols);
}

static bool
read_conflicts_as_owner(Node *node, void *context)
{
	UpsertTarget *target = (UpsertTarget *) context;

	if (node == NULL)
		return false;
	if (IsA(node, Query))
	{
		Query	   *query = (Query *) node;

		foreach_node(RangeTblEntry, rte, query->rtable)
		{
			if (!list_member_ptr(target->conflict_read_aliases, rte->alias))
				continue;
			rte->securityQuals = list_make1(makeBoolConst(true, false));
			getRTEPermissionInfo(query->rteperminfos, rte)->checkAsUser =
				target->is_stored_as_given ? rowbranch_schema_owner() : target->view->rd_rel->relowner;
		}
		return query_tree_walker(query, read_conflicts_as_owner, context, 0);
	}
	return expression_tree_walker(node, read_conflicts_as_owner, context);
}

static MergeStmt *
merge_of_upsert(InsertStmt *insert, UpsertTarget *target)
{
	OnConflictClause *conflict = insert->onConflictClause;
	MergeStmt  *merge = makeNode(MergeStmt);
	MergeWhenClause *add = makeNode(MergeWhenClause);
	ListCell   *cell;

	merge->relation = insert->relation;
	merge->joinCondition = conflict_condition(insert, target, target->refname, false, SOURCE_ALIAS(target));
	merge->returningClause = target_only_stars(insert->returningClause, target->refname);
	merge->withClause = insert->withClause;
	if (conflict->action == ONCONFLICT_NOTHING)
	{
		CommonTableExpr *proposed = proposed_rows(insert, target);

		merge->withClause = makeNode(WithClause);
		if (insert->withClause != NULL)
		{
			merge->withClause->ctes = list_copy(insert->withClause->ctes);
			merge->withClause->recursive = insert->withClause->recursive;
		}
		merge->withClause->ctes = lappend(merge->withClause->ctes, proposed);
		merge->withClause->location = -1;
		merge->sourceRelation = first_unmatched(insert, target);
	}
	else
		merge->sourceRelation = source_of(insert, target);

	if (conflict->action == ONCONFLICT_UPDATE)
	{
		MergeWhenClause *update = makeNode(MergeWhenClause);

		replace_excluded((Node *) conflict->targetList, target);
		replace_excluded(conflict->whereClause, target);
		update->matchKind = MERGE_WHEN_MATCHED;
		update->commandType = CMD_UPDATE;
		update->override = OVERRIDING_NOT_SET;
		update->condition = conflict->whereClause;
		update->targetList = conflict->targetList;
		merge->mergeWhenClauses = lappend(merge->mergeWhenClauses, update);
		if (!target->is_single)
		{
			bool		is_triggered = rowbranch_fires_before(target->view, target->data, TRIGGER_EVENT_UPDATE);
			bool		is_ordered = is_triggered || conflict->whereClause != NULL;

			if (is_ordered)
				add_order(castNode(SelectStmt, castNode(RangeSubselect, merge->sourceRelation)->subquery), target);
			target->arbiters = index_oids(arbiter_indexes(insert, target));
			update->condition = met_ref(target, SOURCE_ALIAS(target), conflict->whereClause, is_ordered, is_triggered);
			add->condition = met_ref(target, SOURCE_ALIAS(target), NULL, false, false);
		}
	}

	add->matchKind = MERGE_WHEN_NOT_MATCHED_BY_TARGET;
	add->commandType = CMD_INSERT;
	add->override = insert->override;
	foreach(cell, target->columns)
	{
		ResTarget  *column = makeNode(ResTarget);

		if (is_generated(target, strVal(lfirst(cell))))
			continue;
		column->name = strVal(lfirst(cell));
		column->location = -1;
		add->targetList = lappend(add->targetList, column);
		add->values = lappend(add->values, source_column(target,strVal(lfirst(cell))));
	}
	merge->mergeWhenClauses = lappend(merge->mergeWhenClauses, add);
	return merge;
}

static List *
index_oids(List *indexes)
{
	List	   *oids = NIL;

	foreach_ptr(RelationData, index, indexes)
	{
		oids = lappend_oid(oids, RelationGetRelid(index));
		index_close(index, AccessShareLock);
	}
	return oids;
}

static Node *
met_ref(UpsertTarget *target, const char *proposed, Node *where, bool is_ordered, bool is_triggered)
{
	MetRef	   *marked = (MetRef *) newNode(sizeof(MetRef), T_ColumnRef);

	marked->ref.fields = target->met_mark;
	marked->ref.location = -1;
	marked->proposed = proposed;
	marked->where = where;
	marked->is_ordered = is_ordered;
	marked->is_triggered = is_triggered;
	return (Node *) marked;
}

static Node *
first_unmatched(InsertStmt *insert, UpsertTarget *target)
{
	RangeSubselect *source = makeNode(RangeSubselect);
	SelectStmt *kept = makeNode(SelectStmt);
	SelectStmt *earlier = makeNode(SelectStmt);
	SelectStmt *existing = makeNode(SelectStmt);
	RangeVar   *proposed = makeRangeVar(NULL, PROPOSED_CTE(target), -1);
	RangeVar   *earlier_rows = makeRangeVar(NULL, PROPOSED_CTE(target), -1);
	ColumnRef  *star = makeNode(ColumnRef);

	existing->targetList = list_make1(res_target(NULL, typed_const("1", "int4")));
	existing->fromClause = list_make1(conflict_read(target));
	existing->whereClause = conflict_condition(insert, target, SEEN_ALIAS, false, EARLIER_ALIAS(target));

	earlier_rows->alias = makeAlias(EARLIER_ALIAS(target), NIL);
	earlier->targetList = list_make1(res_target(NULL, typed_const("1", "int4")));
	earlier->fromClause = list_make1(earlier_rows);
	earlier->whereClause = (Node *) makeBoolExpr(AND_EXPR,
												 list_make3(operator_expr("<", (Node *) column_ref(EARLIER_ALIAS(target), ORDER_COLUMN(target)),
																		  (Node *) column_ref(SOURCE_ALIAS(target), ORDER_COLUMN(target))),
															conflict_condition(insert, target, EARLIER_ALIAS(target), true, SOURCE_ALIAS(target)),
															not_exists(existing)), -1);

	star->fields = list_make1(makeNode(A_Star));
	star->location = -1;
	proposed->alias = makeAlias(SOURCE_ALIAS(target), NIL);
	kept->targetList = list_make1(res_target(NULL, (Node *) star));
	kept->fromClause = list_make1(proposed);
	kept->whereClause = not_exists(earlier);
	source->subquery = (Node *) kept;
	source->alias = makeAlias(SOURCE_ALIAS(target), NIL);
	return (Node *) source;
}

static ReturningClause *
target_only_stars(ReturningClause *returning, const char *refname)
{
	ListCell   *cell;

	if (returning == NULL)
		return NULL;
	foreach(cell, returning->exprs)
	{
		ResTarget  *output = lfirst_node(ResTarget, cell);
		ColumnRef  *star;

		if (!IsA(output->val, ColumnRef))
			continue;
		star = (ColumnRef *) output->val;
		if (list_length(star->fields) == 1 && IsA(linitial(star->fields), A_Star))
			star->fields = lcons(makeString(pstrdup(refname)), star->fields);
	}
	return returning;
}

static List *
insert_columns(Query *query, Relation view)
{
	List	   *columns = NIL;
	TupleDesc	desc = RelationGetDescr(view);

	foreach_node(TargetEntry, entry, query->targetList)
		if (column_position(columns, entry->resname) < 0)
			columns = lappend(columns, makeString(entry->resname));
	for (int i = 0; i < desc->natts; i++)
	{
		char	   *name = NameStr(TupleDescAttr(desc, i)->attname);

		if (!TupleDescAttr(desc, i)->attisdropped && column_position(columns, name) < 0)
			columns = lappend(columns, makeString(pstrdup(name)));
	}
	return columns;
}

static Node *
source_of(InsertStmt *insert, UpsertTarget *target)
{
	SelectStmt *assigned_rows = makeNode(SelectStmt);
	RangeSubselect *source = makeNode(RangeSubselect);

	foreach_node(String, name, target->columns)
		assigned_rows->targetList = lappend(assigned_rows->targetList,
											res_target(psprintf("%s_%d", SOURCE_ALIAS(target), foreach_current_index(name) + 1),
													   given_ref(target, NULL, attnameAttNum(target->view, strVal(name), false))));
	if (insert->selectStmt != NULL)
	{
		SelectStmt *select = castNode(SelectStmt, insert->selectStmt);
		RangeSubselect *given = makeNode(RangeSubselect);
		List	   *names = NIL;

		for (int number = 1; number <= list_length(target->given); number++)
			names = lappend(names, makeString(psprintf("c%d", number)));
		if (target->is_values)
			select->valuesLists = marked_values(target, select->valuesLists);
		given->subquery = (Node *) select;
		given->alias = makeAlias(RAW_ALIAS, names);
		assigned_rows->fromClause = list_make1(given);
	}
	source->subquery = (Node *) with_checks(with_generated(with_triggers(assigned_rows, target), target), target);
	source->alias = makeAlias(SOURCE_ALIAS(target), NIL);
	return (Node *) source;
}

static bool
is_values_list(SelectStmt *select)
{
	return select->valuesLists != NIL && select->sortClause == NIL && select->limitOffset == NULL && select->limitCount == NULL &&
		select->lockingClause == NIL && select->withClause == NULL;
}

static List *
marked_values(UpsertTarget *target, List *rows)
{
	List	   *marked_rows = NIL;

	foreach_ptr(List, row, rows)
	{
		GivenItems *items = palloc0_object(GivenItems);
		List	   *marked = NIL;

		items->raw = row;
		for (int number = 0; number < list_length(target->given); number++)
			marked = lappend(marked, given_ref(target, items, number));
		marked_rows = lappend(marked_rows, marked);
	}
	return marked_rows;
}

static Node *
given_ref(UpsertTarget *target, GivenItems *items, int number)
{
	GivenRef   *marked = (GivenRef *) newNode(sizeof(GivenRef), T_ColumnRef);

	marked->ref.fields = target->given_mark;
	marked->ref.location = -1;
	marked->items = items;
	marked->number = number;
	return (Node *) marked;
}

static bool
is_identity(UpsertTarget *target, const char *name)
{
	AttrNumber	attnum = get_attnum(RelationGetRelid(target->data), name);

	return TupleDescAttr(RelationGetDescr(target->data), attnum - 1)->attidentity != '\0';
}

static bool
is_generated(UpsertTarget *target, const char *name)
{
	AttrNumber	attnum = get_attnum(RelationGetRelid(target->data), name);

	return TupleDescAttr(RelationGetDescr(target->data), attnum - 1)->attgenerated != '\0';
}

static Node *
default_of(Relation view, AttrNumber attnum)
{
	Node	   *cooked = build_column_default(view, attnum);
	List	   *statements;
	A_Const    *null_value;

	if (cooked != NULL)
	{
		statements = raw_parser(psprintf("SELECT %s", deparse_expression(cooked, NIL, false, false)), RAW_PARSE_DEFAULT);
		return own_references(linitial_node(ResTarget, castNode(SelectStmt, linitial_node(RawStmt, statements)->stmt)->targetList)->val);
	}
	null_value = makeNode(A_Const);
	null_value->isnull = true;
	null_value->location = -1;
	return (Node *) null_value;
}

static Node *
conflict_condition(InsertStmt *insert, UpsertTarget *target, const char *existing, bool is_proposed, const char *proposed)
{
	List	   *indexes = arbiter_indexes(insert, target);
	List	   *matches = NIL;
	ListCell   *cell;

	foreach(cell, indexes)
	{
		Relation	index = (Relation) lfirst(cell);

		matches = lappend(matches, index_match(index, target, existing, is_proposed, proposed));
		index_close(index, AccessShareLock);
	}
	if (matches == NIL)
	{
		A_Const    *never = makeNode(A_Const);

		never->val.boolval.type = T_Boolean;
		never->val.boolval.boolval = false;
		never->location = -1;
		return (Node *) never;
	}
	if (list_length(matches) == 1)
		return linitial(matches);
	return (Node *) makeBoolExpr(OR_EXPR, matches, -1);
}

static List *
arbiter_indexes(InsertStmt *insert, UpsertTarget *target)
{
	InferClause *infer = insert->onConflictClause->infer;
	List	   *chosen = NIL;

	if (infer != NULL && infer->conname != NULL)
		return list_make1(named_arbiter(target, insert->onConflictClause));
	if (infer != NULL)
		return inferred_indexes(target);
	foreach_oid(oid, RelationGetIndexList(target->data))
	{
		Relation	index = index_open(oid, AccessShareLock);
		bool		is_arbiter;

		refuse_deferred_arbiters(list_make1(index));
		if (index->rd_index->indisexclusion)
			is_arbiter = is_exclusion_on(index, target);
		else
			is_arbiter = index->rd_index->indisunique && index->rd_index->indimmediate && is_index_on(index, target);
		if (is_arbiter)
			chosen = lappend(chosen, index);
		else
			index_close(index, AccessShareLock);
	}
	return chosen;
}

static Relation
named_arbiter(UpsertTarget *target, OnConflictClause *conflict)
{
	const char *name = conflict->infer->conname;
	Oid			oid = constraint_arbiter(RelationGetRelid(target->data), name);
	Relation	index;

	if (!OidIsValid(oid))
		oid = exclusion_arbiter(RelationGetRelid(target->data), name);
	if (!OidIsValid(oid))
		ereport(ERROR,
				(errcode(ERRCODE_UNDEFINED_OBJECT),
				 errmsg("constraint \"%s\" for table \"%s\" does not exist", name,
						RelationGetRelationName(target->view))));
	index = index_open(oid, AccessShareLock);
	if (index->rd_index->indisexclusion && conflict->action == ONCONFLICT_UPDATE)
		ereport(ERROR,
				(errcode(ERRCODE_WRONG_OBJECT_TYPE),
				 errmsg("ON CONFLICT DO UPDATE not supported with exclusion constraints")));
	refuse_deferred_arbiters(list_make1(index));
	return index;
}

static bool
is_exclusion_named(InsertStmt *insert, UpsertTarget *target)
{
	OnConflictClause *conflict = insert->onConflictClause;
	Relation	index;
	bool		is_exclusion;

	if (conflict->infer == NULL || conflict->infer->conname == NULL)
		return false;
	index = named_arbiter(target, conflict);
	is_exclusion = index->rd_index->indisexclusion;
	index_close(index, AccessShareLock);
	return is_exclusion;
}

static List *
inferred_indexes(UpsertTarget *target)
{
	List	   *elements = (List *) eval_const_expressions(NULL, on_data_columns((Node *) target->conflict->arbiterElems, target));
	Node	   *where = on_data_columns(target->conflict->arbiterWhere, target);
	List	   *implied = NIL;
	Bitmapset  *columns = NULL;
	List	   *expressions = NIL;
	List	   *chosen = NIL;

	if (where != NULL)
		implied = make_ands_implicit(canonicalize_qual((Expr *) eval_const_expressions(NULL, where), false));
	foreach_node(InferenceElem, element, elements)
	{
		if (IsA(element->expr, Var))
			columns = bms_add_member(columns, ((Var *) element->expr)->varattno);
		else
			expressions = lappend(expressions, element->expr);
	}
	foreach_oid(oid, RelationGetIndexList(target->data))
	{
		Relation	index = index_open(oid, AccessShareLock);

		if (is_inferred(index, attnameAttNum(target->data, "rb_branch", false), elements, columns, expressions, implied))
			chosen = lappend(chosen, index);
		else
			index_close(index, AccessShareLock);
	}
	if (chosen == NIL)
		ereport(ERROR,
				(errcode(ERRCODE_INVALID_COLUMN_REFERENCE),
				 errmsg("there is no unique or exclusion constraint matching the ON CONFLICT specification")));
	refuse_deferred_arbiters(chosen);
	return chosen;
}

static void
refuse_deferred_arbiters(List *indexes)
{
	foreach_ptr(RelationData, index, indexes)
	{
		if (!index->rd_index->indimmediate || rowbranch_index_is_deferred_unique(index))
			ereport(ERROR,
					(errcode(ERRCODE_OBJECT_NOT_IN_PREREQUISITE_STATE),
					 errmsg("ON CONFLICT does not support deferrable unique constraints/exclusion constraints as arbiters")));
	}
}

static bool
is_inferred(Relation index, AttrNumber branch, List *elements, Bitmapset *columns, List *expressions, List *implied)
{
	Form_pg_index form = index->rd_index;
	Bitmapset  *indexed = NULL;
	List	   *index_expressions;

	if (!form->indisvalid || !(form->indisunique || rowbranch_index_is_deferred_unique(index)) || form->indisexclusion || !form->indimmediate || form->indnkeyatts < 2 ||
		form->indkey.values[0] != branch)
		return false;
	for (int keyno = 1; keyno < form->indnkeyatts; keyno++)
		if (form->indkey.values[keyno] != 0)
			indexed = bms_add_member(indexed, form->indkey.values[keyno]);
	if (!bms_equal(indexed, columns))
		return false;
	index_expressions = RelationGetIndexExpressions(index);
	foreach_node(InferenceElem, element, elements)
	{
		if (!is_collation_opclass_match(element, index, index_expressions))
			return false;
		if (!IsA(element->expr, Var) && !OidIsValid(element->infercollid) && !OidIsValid(element->inferopclass) &&
			!list_member(index_expressions, element->expr))
			return false;
	}
	if (list_difference(index_expressions, expressions) != NIL)
		return false;
	return predicate_implied_by(rowbranch_index_user_conjuncts(index), implied, false);
}

static bool
is_collation_opclass_match(InferenceElem *element, Relation index, List *index_expressions)
{
	Oid			family = InvalidOid;
	Oid			input_type = InvalidOid;
	int			expression_slot = 0;

	if (!OidIsValid(element->infercollid) && !OidIsValid(element->inferopclass))
		return true;
	if (OidIsValid(element->inferopclass))
	{
		family = get_opclass_family(element->inferopclass);
		input_type = get_opclass_input_type(element->inferopclass);
	}
	for (int keyno = 0; keyno < index->rd_index->indnkeyatts; keyno++)
	{
		AttrNumber	attnum = index->rd_index->indkey.values[keyno];
		Node	   *expression = attnum == 0 ? list_nth(index_expressions, expression_slot++) : NULL;

		if (OidIsValid(element->inferopclass) && (family != index->rd_opfamily[keyno] || input_type != index->rd_opcintype[keyno]))
			continue;
		if (OidIsValid(element->infercollid) && element->infercollid != index->rd_indcollation[keyno])
			continue;
		if (IsA(element->expr, Var) ? ((Var *) element->expr)->varattno == attnum : equal(element->expr, expression))
			return true;
	}
	return false;
}

static Node *
on_data_columns(Node *node, UpsertTarget *target)
{
	Var		   *var;

	if (node == NULL)
		return NULL;
	if (!IsA(node, Var) || ((Var *) node)->varlevelsup != 0 || ((Var *) node)->varno != target->result_relation)
		return expression_tree_mutator(node, on_data_columns, target);
	var = copyObject((Var *) node);
	if (var->varattno == 0)
		ereport(ERROR,
				(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
				 errmsg("whole row unique index inference specifications are not supported")));
	var->varattno = attnameAttNum(target->data, NameStr(TupleDescAttr(RelationGetDescr(target->view), var->varattno - 1)->attname),
								  false);
	var->varno = 1;
	var->varnosyn = 1;
	var->varattnosyn = var->varattno;
	return (Node *) var;
}

static bool
is_index_on(Relation index, UpsertTarget *target)
{
	Form_pg_index form = index->rd_index;

	if (form->indnkeyatts < 2 || form->indkey.values[0] != attnameAttNum(target->data, "rb_branch", false))
		return false;
	for (int keyno = 1; keyno < form->indnkeyatts; keyno++)
	{
		AttrNumber	attnum = form->indkey.values[keyno];

		if (attnum > 0 && column_position(target->columns, get_attname(RelationGetRelid(target->data), attnum, false)) < 0)
			return false;
	}
	if (!is_code_index(index))
		return true;
	foreach_node(String, column, rowbranch_index_code_columns(RelationGetRelid(index)))
	{
		if (column_position(target->columns, strVal(column)) < 0)
			return false;
	}
	return true;
}

static bool
is_exclusion_on(Relation index, UpsertTarget *target)
{
	for (int keyno = 0; keyno < index->rd_index->indnkeyatts; keyno++)
	{
		AttrNumber	attnum = index->rd_index->indkey.values[keyno];
		char	   *name;

		if (attnum <= 0)
			continue;
		name = get_attname(RelationGetRelid(target->data), attnum, false);
		if (strcmp(name, "rb_branch") != 0 && column_position(target->columns, name) < 0)
			return false;
	}
	foreach_node(String, column, rowbranch_index_code_columns(RelationGetRelid(index)))
	{
		if (column_position(target->columns, strVal(column)) < 0)
			return false;
	}
	return true;
}

static bool
has_exclusion_constraint(Relation data)
{
	List	   *indexes = RelationGetIndexList(data);
	ListCell   *cell;
	bool		found = false;

	foreach(cell, indexes)
	{
		Relation	index = index_open(lfirst_oid(cell), AccessShareLock);

		found = found || index->rd_index->indisexclusion;
		index_close(index, AccessShareLock);
	}
	return found;
}

static bool
is_code_index(Relation index)
{
	for (int keyno = 1; keyno < index->rd_index->indnkeyatts; keyno++)
	{
		if (index->rd_index->indkey.values[keyno] == 0)
			return true;
	}
	return rowbranch_index_is_partial(RelationGetRelid(index));
}

static Node *
index_match(Relation index, UpsertTarget *target, const char *existing, bool is_proposed, const char *proposed)
{
	List	   *columns = NIL;

	if (index->rd_index->indisexclusion)
		return exclusion_match(index, target, existing, is_proposed, proposed);
	if (is_code_index(index))
		return code_match(index, target, existing, is_proposed, proposed);
	for (int keyno = 1; keyno < index->rd_index->indnkeyatts; keyno++)
		columns = lappend(columns, column_match(index, keyno, target, existing, is_proposed, proposed));
	if (list_length(columns) == 1)
		return linitial(columns);
	return (Node *) makeBoolExpr(AND_EXPR, columns, -1);
}

static Node *
exclusion_match(Relation index, UpsertTarget *target, const char *existing, bool is_proposed, const char *proposed)
{
	Oid		   *operators;
	Oid		   *procedures;
	uint16	   *strategies;
	List	   *columns = NIL;

	if (is_code_index(index))
		return code_match(index, target, existing, is_proposed, proposed);
	RelationGetExclusionInfo(index, &operators, &procedures, &strategies);
	for (int keyno = 0; keyno < index->rd_index->indnkeyatts; keyno++)
	{
		AttrNumber	attnum = index->rd_index->indkey.values[keyno];
		char	   *name;

		if (attnum <= 0)
			continue;
		name = get_attname(RelationGetRelid(target->data), attnum, false);
		if (strcmp(name, "rb_branch") == 0)
			continue;
		columns = lappend(columns, rowbranch_operator_expr(operators[keyno], get_atttype(RelationGetRelid(target->data), attnum),
														   existing_column(index, keyno, target, existing, is_proposed),
														   key_column(target, proposed, name)));
	}
	if (list_length(columns) == 1)
		return linitial(columns);
	return (Node *) makeBoolExpr(AND_EXPR, columns, -1);
}

static Node *
code_match(Relation index, UpsertTarget *target, const char *existing, bool is_proposed, const char *proposed)
{
	char	   *sql = rowbranch_index_match_sql(RelationGetRelid(index), CODE_EXISTING, CODE_PROPOSED);
	SelectStmt *select = (SelectStmt *) linitial_node(RawStmt, raw_parser(psprintf("SELECT %s", sql), RAW_PARSE_DEFAULT))->stmt;
	Node	   *match = own_references(linitial_node(ResTarget, select->targetList)->val);
	CodeSides	sides = {target, existing, is_proposed, proposed};

	(void) replace_code_sides(match, &sides);
	return match;
}

static bool
replace_code_sides(Node *node, CodeSides *sides)
{
	ColumnRef  *ref;
	const char *side;
	const char *column;
	Node	   *replacement;

	if (node == NULL)
		return false;
	if (!IsA(node, ColumnRef))
		return raw_expression_tree_walker(node, replace_code_sides, sides);
	ref = (ColumnRef *) node;
	if (list_length(ref->fields) != 2 || !IsA(linitial(ref->fields), String) || !IsA(lsecond(ref->fields), String))
		return false;
	side = strVal(linitial(ref->fields));
	column = strVal(lsecond(ref->fields));
	if (strcmp(side, CODE_EXISTING) == 0)
		replacement = sides->is_proposed ? source_column_in(sides->target, sides->existing, column)
			: (Node *) column_ref(sides->existing, column);
	else if (strcmp(side, CODE_PROPOSED) == 0)
		replacement = key_column(sides->target, sides->proposed, column);
	else
		return false;
	ref->fields = ((ColumnRef *) replacement)->fields;
	return false;
}

static Node *
column_match(Relation index, int keyno, UpsertTarget *target, const char *existing_rel, bool is_proposed,
			 const char *proposed_rel)
{
	AttrNumber	attnum = index->rd_index->indkey.values[keyno];
	char	   *name = get_attname(RelationGetRelid(target->data), attnum, false);
	Oid			type = index->rd_opcintype[keyno];
	Oid			equality = get_opfamily_member(index->rd_opfamily[keyno], type, type, BTEqualStrategyNumber);
	Node	   *existing = existing_column(index, keyno, target, existing_rel, is_proposed);
	Node	   *proposed = key_column(target, proposed_rel, name);
	Node	   *equal;
	NullTest   *existing_null = makeNode(NullTest);
	NullTest   *proposed_null = makeNode(NullTest);

	if (!OidIsValid(equality))
		elog(ERROR, "no equality operator for column \"%s\" of index \"%s\"", name, RelationGetRelationName(index));
	equal = rowbranch_operator_expr(equality, get_atttype(RelationGetRelid(target->data), attnum), existing, proposed);
	if (!index->rd_index->indnullsnotdistinct)
		return equal;
	existing_null->arg = (Expr *) (is_proposed ? source_column_in(target, existing_rel, name)
								   : (Node *) column_ref(existing_rel, name));
	existing_null->nulltesttype = IS_NULL;
	existing_null->location = -1;
	proposed_null->arg = (Expr *) key_column(target, proposed_rel, name);
	proposed_null->nulltesttype = IS_NULL;
	proposed_null->location = -1;
	return (Node *) makeBoolExpr(OR_EXPR,
								 list_make2(equal, makeBoolExpr(AND_EXPR, list_make2(existing_null, proposed_null), -1)), -1);
}

static Node *
existing_column(Relation index, int keyno, UpsertTarget *target, const char *existing_rel, bool is_proposed)
{
	AttrNumber	attnum = index->rd_index->indkey.values[keyno];
	char	   *name = get_attname(RelationGetRelid(target->data), attnum, false);
	Oid			collation = index->rd_indcollation[keyno];
	Node	   *existing = is_proposed ? source_column_in(target, existing_rel, name)
		: (Node *) column_ref(existing_rel, name);
	CollateClause *collate;

	if (!OidIsValid(collation) || collation == TupleDescAttr(RelationGetDescr(target->data), attnum - 1)->attcollation)
		return existing;
	collate = makeNode(CollateClause);
	collate->arg = existing;
	collate->collname = qualified_collation(collation);
	collate->location = -1;
	return (Node *) collate;
}

static bool
replace_excluded(Node *node, UpsertTarget *target)
{
	ColumnRef  *ref;

	if (node == NULL)
		return false;
	if (!IsA(node, ColumnRef))
		return raw_expression_tree_walker(node, replace_excluded, target);
	ref = (ColumnRef *) node;
	if (list_length(ref->fields) < 2 || !IsA(linitial(ref->fields), String) ||
		strcmp(strVal(linitial(ref->fields)), "excluded") != 0)
		return false;
	if (IsA(lsecond(ref->fields), String))
		ref->fields = list_concat(((ColumnRef *) source_column(target,strVal(lsecond(ref->fields))))->fields,
								  list_copy_tail(ref->fields, 2));
	else
		ref->fields = lcons(makeString(SOURCE_ALIAS(target)), list_copy_tail(ref->fields, 1));
	return false;
}

static Node *
source_column(UpsertTarget *target, const char *name)
{
	return source_column_in(target, SOURCE_ALIAS(target), name);
}

static Node *
source_column_in(UpsertTarget *target, const char *relation, const char *name)
{
	int			position = column_position(target->columns, name);

	if (position < 0)
		ereport(ERROR,
				(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
				 errmsg("INSERT ... ON CONFLICT on a branched table needs column \"%s\" in the INSERT's column list", name)));
	return (Node *) column_ref(relation, psprintf("%s_%d", SOURCE_ALIAS(target), position + 1));
}

static ColumnRef *
column_ref(const char *relation, const char *column)
{
	ColumnRef  *ref = makeNode(ColumnRef);

	ref->fields = list_make2(makeString(pstrdup(relation)), makeString(pstrdup(column)));
	ref->location = -1;
	return ref;
}

static int
column_position(List *columns, const char *name)
{
	ListCell   *cell;

	foreach(cell, columns)
		if (strcmp(strVal(lfirst(cell)), name) == 0)
			return foreach_current_index(cell);
	return -1;
}

static List *
qualified_collation(Oid collid)
{
	HeapTuple	tuple = SearchSysCache1(COLLOID, ObjectIdGetDatum(collid));
	Form_pg_collation form;
	List	   *name;

	if (!HeapTupleIsValid(tuple))
		elog(ERROR, "cache lookup failed for collation %u", collid);
	form = (Form_pg_collation) GETSTRUCT(tuple);
	name = list_make2(makeString(get_namespace_name(form->collnamespace)), makeString(pstrdup(NameStr(form->collname))));
	ReleaseSysCache(tuple);
	return name;
}

ParseState *
rowbranch_copy_hooks(ParseState *pstate)
{
	ParseState *copy = make_parsestate(NULL);
	CallerHooks *hooks;

	copy->p_sourcetext = pstate->p_sourcetext;
	copy->p_queryEnv = pstate->p_queryEnv;
	copy->p_resolve_unknowns = pstate->p_resolve_unknowns;
	copy->p_pre_columnref_hook = pstate->p_pre_columnref_hook;
	copy->p_post_columnref_hook = pstate->p_post_columnref_hook;
	copy->p_paramref_hook = pstate->p_paramref_hook;
	copy->p_coerce_param_hook = pstate->p_coerce_param_hook;
	copy->p_ref_hook_state = pstate->p_ref_hook_state;
	if (pstate->p_post_columnref_hook == callers_post_column_ref)
		return copy;
	hooks = palloc(sizeof(CallerHooks));
	hooks->pre = pstate->p_pre_columnref_hook;
	hooks->post = pstate->p_post_columnref_hook;
	hooks->param = pstate->p_paramref_hook;
	hooks->coerce = pstate->p_coerce_param_hook;
	hooks->state = pstate->p_ref_hook_state;
	copy->p_pre_columnref_hook = callers_pre_column_ref;
	copy->p_post_columnref_hook = callers_post_column_ref;
	copy->p_paramref_hook = hooks->param ? callers_param_ref : NULL;
	copy->p_coerce_param_hook = hooks->coerce ? callers_coerce_param : NULL;
	copy->p_ref_hook_state = hooks;
	return copy;
}

static Node *
callers_pre_column_ref(ParseState *pstate, ColumnRef *cref)
{
	CallerHooks *hooks = (CallerHooks *) pstate->p_ref_hook_state;
	Node	   *node;

	if (hooks->pre == NULL || cref->location < 0)
		return NULL;
	pstate->p_ref_hook_state = hooks->state;
	node = hooks->pre(pstate, cref);
	pstate->p_ref_hook_state = hooks;
	return node;
}

static Node *
callers_post_column_ref(ParseState *pstate, ColumnRef *cref, Node *var)
{
	CallerHooks *hooks = (CallerHooks *) pstate->p_ref_hook_state;
	Node	   *node;

	if (hooks->post == NULL || cref->location < 0)
		return NULL;
	pstate->p_ref_hook_state = hooks->state;
	node = hooks->post(pstate, cref, var);
	pstate->p_ref_hook_state = hooks;
	return node;
}

static Node *
callers_param_ref(ParseState *pstate, ParamRef *pref)
{
	CallerHooks *hooks = (CallerHooks *) pstate->p_ref_hook_state;
	Node	   *node;

	pstate->p_ref_hook_state = hooks->state;
	node = hooks->param(pstate, pref);
	pstate->p_ref_hook_state = hooks;
	return node;
}

static Node *
callers_coerce_param(ParseState *pstate, Param *param, Oid targetTypeId, int32 targetTypeMod, int location)
{
	CallerHooks *hooks = (CallerHooks *) pstate->p_ref_hook_state;
	Node	   *node;

	pstate->p_ref_hook_state = hooks->state;
	node = hooks->coerce(pstate, param, targetTypeId, targetTypeMod, location);
	pstate->p_ref_hook_state = hooks;
	return node;
}

static Node *
own_references(Node *node)
{
	(void) mark_own_reference(node, NULL);
	return node;
}

static bool
mark_own_reference(Node *node, void *context)
{
	if (node == NULL)
		return false;
	if (IsA(node, ColumnRef))
		((ColumnRef *) node)->location = -1;
	return raw_expression_tree_walker(node, mark_own_reference, context);
}
