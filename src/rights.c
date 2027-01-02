#include "postgres.h"

#include "access/genam.h"
#include "access/relation.h"
#include "access/table.h"
#include "access/transam.h"
#include "catalog/index.h"
#include "catalog/namespace.h"
#include "catalog/pg_aggregate.h"
#include "catalog/pg_cast.h"
#include "catalog/pg_class.h"
#include "catalog/pg_constraint.h"
#include "catalog/pg_depend.h"
#include "catalog/pg_index.h"
#include "catalog/pg_language.h"
#include "catalog/pg_operator.h"
#include "catalog/pg_proc.h"
#include "catalog/pg_rewrite.h"
#include "catalog/pg_type.h"
#include "executor/executor.h"
#include "executor/nodeModifyTable.h"
#include "funcapi.h"
#include "miscadmin.h"
#include "nodes/makefuncs.h"
#include "nodes/nodeFuncs.h"
#include "optimizer/optimizer.h"
#include "parser/parse_coerce.h"
#include "parser/parsetree.h"
#include "rewrite/rewriteHandler.h"
#include "rewrite/rowsecurity.h"
#include "storage/lmgr.h"
#include "utils/acl.h"
#include "utils/builtins.h"
#include "utils/fmgroids.h"
#include "utils/guc.h"
#include "utils/guc_tables.h"
#include "utils/hsearch.h"
#include "utils/inval.h"
#include "utils/lsyscache.h"
#include "utils/memutils.h"
#include "utils/regproc.h"
#include "utils/rel.h"
#include "utils/rls.h"
#include "utils/syscache.h"
#include "utils/varlena.h"

#include "rowbranch.h"

PG_FUNCTION_INFO_V1(rowbranch_refuse_code_without_a_path_of);
PG_FUNCTION_INFO_V1(rowbranch_require_a_reader_of_every_row);

typedef struct PathOfAFunction
{
	const char *path;
	bool		puts_temporary_objects_last;
	Oid			chosen_as;
} PathOfAFunction;

typedef struct FunctionWithSettings
{
	PathOfAFunction path;
	PathOfAFunction path_on_a_branch;
	Datum		kept_by_the_previous_hook;
} FunctionWithSettings;

typedef struct QuestionAboutATable
{
	Oid			table_oid;
	Oid			role_oid;
	uint32		may_do_without_a_path;
	uint32		is_about_the_indexes_alone;
} QuestionAboutATable;

typedef struct TableAskedAbout
{
	QuestionAboutATable question;
	uint64		asked_at;
	Oid			without_a_path;
	bool		can_look_up_names;
} TableAskedAbout;

typedef struct RolesOfCode
{
	Oid			runs_as;
	Oid			reads_as;
} RolesOfCode;

typedef struct ObjectRead
{
	Oid			catalog_oid;
	Oid			oid;
	RolesOfCode roles;
} ObjectRead;

typedef struct FoundFunction
{
	bool		may_do_without_a_path;
	bool		can_look_up_names;
	bool		makes_columns_nobody_names;
	bool		is_given_columns_not_read;
	Oid			oid;
	RolesOfCode roles;
	List	   *roles_turning_records_into_json;
	List	   *types_of_columns;
	List	   *read;
} FoundFunction;

typedef struct CastsLookedUp
{
	List	   *targets;
	List	   *types;
} CastsLookedUp;

static fmgr_hook_type previous_fmgr_hook = NULL;
static PathOfAFunction *paths_of_functions = NULL;
static int	path_count = 0;
static int	path_room = 0;
static HTAB *tables_asked_about = NULL;
static uint64 catalog_changes = 1;

static void follow_a_function_with_settings(FmgrHookEventType event, FmgrInfo *function, Datum *kept);
static PathOfAFunction path_of_a_function(const char *path, MemoryContext kept_in);
static const char *path_set_by(HeapTuple function_tuple);
static const char *with_temporary_objects_last(const char *path);
static bool puts_temporary_objects_last(const char *path);
static List *schemas_named_in(const char *path);
static void note_a_path(PathOfAFunction path);
static bool is_under_a_path_its_role_chose(void);
static bool is_under_the_path_of_the_session(void);
static bool matches_rows_a_policy_hides(Oid table_oid, List *rights_asked_for);
static bool writes_over_rows_of(Oid table_oid, List *rights_asked_for);
static void refuse_to_tell_columns_not_read(Oid table_oid);
static bool goes_through_a_view_of_another(List *rights_asked_for, AclMode to_write);
static TableAskedAbout *ask_about(Oid table_oid);
static TableAskedAbout *answer_to(QuestionAboutATable question);
static void note_a_changed_relation(Datum arg, Oid relation_oid);
static void note_a_changed_object(Datum arg, int cache_id, uint32 hash_value);
static FoundFunction find_function_without_a_path(QuestionAboutATable question);
static bool find_in_indexes(Relation table, FoundFunction *found);
static bool find_in_the_index(Relation index, FoundFunction *found);
static bool find_in_the_type(Oid type_oid, FoundFunction *found);
static bool find_in_the_columns(Oid relation_oid, FoundFunction *found);
static bool find_in_the_domain(Oid domain_oid, FoundFunction *found);
static bool find_walker(Node *node, void *found);
static bool makes_a_value_of_its_type(Node *node);
static bool find_in_what_is_read(RangeTblEntry *read, FoundFunction *found);
static void note_the_columns_made_by(Node *node, FoundFunction *found);
static List *types_of_what_is_read(RangeTblEntry *read);
static bool find_in_the_casts_made_by(Node *node, FoundFunction *found);
static List *types_given_to(Node *node);
static bool note_the_casts_looked_up_in(Oid function_oid, void *casts_looked_up);
static void note_the_casts_in_the_steps_of(Oid aggregate_oid, CastsLookedUp *casts);
static bool find_in_the_cast(Oid type_oid, Oid target, FoundFunction *found);
static bool find_in_the_casts_of_unnamed_rows(FoundFunction *found);
static bool find_in_every_cast_to_json(FoundFunction *found);
static bool find_in_the_casts_of_the_columns(Oid relation_oid, FoundFunction *found);
static bool find_in_the_defaults(FuncExpr *call, FoundFunction *found);
static bool lacks_a_path(Oid function_oid, void *found_function);
static bool gives_columns_nobody_names(HeapTuple function_tuple);
static bool can_be_a_record(Oid type_oid);
static bool find_in_what_it_names(Oid catalog_oid, Oid object_oid, FoundFunction *found);
static bool find_in_the_relation(Oid relation_oid, FoundFunction *found);
static bool find_in_the_view(Relation view, FoundFunction *found);
static bool find_in_the_policies(Relation read, FoundFunction *found);
static bool is_asked_of(RowSecurityPolicy *policy, Oid role_oid);
static bool is_first_read_of(Oid catalog_oid, Oid object_oid, FoundFunction *found);
static bool can_look_up_names(Relation layer);
static void compute_index_as_it_was_made(Relation index, IndexInfo *shape, EState *estate, bool looks_up_names);
static ExprState *under_a_safe_path(ExprState *made, EState *estate);
static Datum compute_under_a_safe_path(ExprState *asked, ExprContext *row_read, bool *is_null);
static bool refuse_walker(Node *node, void *context);
static void refuse_beside(Oid layer_oid);
static bool is_question_about_a_value(WithCheckOption *check);

void
rowbranch_watch_functions_with_settings(void)
{
	previous_fmgr_hook = fmgr_hook;
	fmgr_hook = follow_a_function_with_settings;
	CacheRegisterRelcacheCallback(note_a_changed_relation, (Datum) 0);
	CacheRegisterSyscacheCallback(PROCOID, note_a_changed_object, (Datum) 0);
	CacheRegisterSyscacheCallback(CONSTROID, note_a_changed_object, (Datum) 0);
	CacheRegisterSyscacheCallback(CASTSOURCETARGET, note_a_changed_object, (Datum) 0);
	CacheRegisterSyscacheCallback(AUTHOID, note_a_changed_object, (Datum) 0);
	CacheRegisterSyscacheCallback(AUTHMEMMEMROLE, note_a_changed_object, (Datum) 0);
}

static void
follow_a_function_with_settings(FmgrHookEventType event, FmgrInfo *function, Datum *kept)
{
	FunctionWithSettings *followed = (FunctionWithSettings *) DatumGetPointer(*kept);

	if (followed == NULL)
	{
		HeapTuple	function_tuple = SearchSysCache1(PROCOID, ObjectIdGetDatum(function->fn_oid));

		if (!HeapTupleIsValid(function_tuple))
			elog(ERROR, "cache lookup failed for function %u", function->fn_oid);
		followed = MemoryContextAllocZero(function->fn_mcxt, sizeof(FunctionWithSettings));
		if (((Form_pg_proc) GETSTRUCT(function_tuple))->pronamespace != get_namespace_oid("rowbranch", true) && path_set_by(function_tuple) != NULL)
			followed->path = path_of_a_function(namespace_search_path, function->fn_mcxt);
		ReleaseSysCache(function_tuple);
		*kept = PointerGetDatum(followed);
	}
	if (previous_fmgr_hook)
		previous_fmgr_hook(event, function, &followed->kept_by_the_previous_hook);
	if (followed->path.path == NULL)
		return;
	if (event != FHET_START)
		path_count--;
	else if (GetUserId() == GetOuterUserId() || followed->path.puts_temporary_objects_last || (rowbranch_branch_of_the_session() == NULL && !rowbranch_is_in_a_merge_or_a_resolve()))
		note_a_path(followed->path);
	else
	{
		if (followed->path_on_a_branch.path == NULL)
			followed->path_on_a_branch = path_of_a_function(with_temporary_objects_last(followed->path.path), function->fn_mcxt);
		(void) set_config_option("search_path", followed->path_on_a_branch.path, PGC_USERSET, PGC_S_SESSION, GUC_ACTION_SAVE, true, 0, false);
		note_a_path(followed->path_on_a_branch);
	}
}

static PathOfAFunction
path_of_a_function(const char *path, MemoryContext kept_in)
{
	return (PathOfAFunction) {.path = MemoryContextStrdup(kept_in, path),.puts_temporary_objects_last = puts_temporary_objects_last(path)};
}

static const char *
path_set_by(HeapTuple function_tuple)
{
	bool		is_null;
	Datum		settings = SysCacheGetAttr(PROCOID, function_tuple, Anum_pg_proc_proconfig, &is_null);
	const char *path = NULL;

	if (!is_null)
	{
		ListCell   *name;
		ListCell   *value;
		List	   *names;
		List	   *values;

		TransformGUCArray(DatumGetArrayTypeP(settings), &names, &values);
		forboth(name, names, value, values)
		{
			if (pg_strcasecmp(lfirst(name), "search_path") == 0)
				path = lfirst(value);
		}
	}
	return path;
}

static const char *
with_temporary_objects_last(const char *path)
{
	List	   *schemas = schemas_named_in(path);

	if (list_member(schemas, makeString("pg_temp")))
		return path;
	return schemas == NIL ? "pg_temp" : psprintf("%s, pg_temp", path);
}

static bool
puts_temporary_objects_last(const char *path)
{
	List	   *schemas = schemas_named_in(path);
	String	   *temporary = makeString("pg_temp");

	return schemas != NIL && equal(llast(schemas), temporary) && !list_member(list_truncate(schemas, list_length(schemas) - 1), temporary);
}

static List *
schemas_named_in(const char *path)
{
	List	   *names;
	List	   *schemas = NIL;

	(void) SplitIdentifierString(pstrdup(path), ',', &names);
	foreach_ptr(char, name, names)
		schemas = lappend(schemas, makeString(name));
	return schemas;
}

static void
note_a_path(PathOfAFunction path)
{
	if (paths_of_functions == NULL)
	{
		path_room = 8;
		paths_of_functions = MemoryContextAlloc(TopMemoryContext, path_room * sizeof(PathOfAFunction));
	}
	else if (path_count == path_room)
	{
		paths_of_functions = repalloc(paths_of_functions, 2 * path_room * sizeof(PathOfAFunction));
		path_room *= 2;
	}
	path.chosen_as = GetUserId();
	paths_of_functions[path_count++] = path;
}

bool
rowbranch_has_the_rights_of_another_role(void)
{
	return GetUserId() != GetOuterUserId() || !is_under_a_path_its_role_chose();
}

int
rowbranch_enter_a_safe_path(void)
{
	int			settings_of_the_caller = NewGUCNestLevel();

	if (!is_under_a_path_its_role_chose())
		RestrictSearchPath();
	return settings_of_the_caller;
}

static bool
is_under_a_path_its_role_chose(void)
{
	PathOfAFunction *innermost = path_count == 0 ? NULL : &paths_of_functions[path_count - 1];

	if (GetUserId() == GetOuterUserId())
		return is_under_the_path_of_the_session();
	return innermost != NULL && innermost->chosen_as == GetUserId() && strcmp(innermost->path, namespace_search_path) == 0 &&
		innermost->puts_temporary_objects_last;
}

static bool
is_under_the_path_of_the_session(void)
{
	static struct config_generic *path_in_force = NULL;

	if (path_in_force == NULL)
		path_in_force = find_option("search_path", false, false, ERROR);
	return path_in_force->source < PGC_S_INTERACTIVE || path_in_force->srole == GetOuterUserId() || path_in_force->srole == GetSessionUserId();
}

Datum
rowbranch_refuse_code_without_a_path_of(PG_FUNCTION_ARGS)
{
	rowbranch_require_relation(PG_GETARG_OID(0));
	rowbranch_refuse_code_without_a_path(PG_GETARG_OID(0));
	PG_RETURN_BOOL(true);
}

void
rowbranch_refuse_code_without_a_path(Oid table_oid)
{
	Oid			without_a_path;

	if (rowbranch_rows_are_truncated || !rowbranch_has_the_rights_of_another_role())
		return;
	rowbranch_require_the_preload();
	without_a_path = ask_about(table_oid)->without_a_path;
	if (!OidIsValid(without_a_path))
		return;
	ereport(ERROR,
			(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
			 errmsg("a branch cannot compute function %s for the rows of table \"%s\" with the rights of role \"%s\" under the search_path in force",
					format_procedure_qualified(without_a_path), get_rel_name(table_oid), GetUserNameFromId(GetUserId(), false)),
			 errdetail("The function has no search_path of its own, or one that names pg_temp before its end, so another role can have made what the names in it find."),
			 errhint("Give the function one that ends in pg_temp, with ALTER FUNCTION %s SET search_path = ..., pg_temp.", format_procedure_qualified(without_a_path))));
}

void
rowbranch_refuse_to_tell_rows_not_read(Oid table_oid, List *rights_asked_for, bool locks_the_rows_it_meets, bool is_a_merge)
{
	bool		may_reach_rows_not_read = rowbranch_may_reach_rows_not_read(table_oid, rights_asked_for) ||
		(locks_the_rows_it_meets && goes_through_a_view_of_another(rights_asked_for, ACL_INSERT)) ||
		(is_a_merge && matches_rows_a_policy_hides(table_oid, rights_asked_for));
	Oid			without_a_path;

	if (!may_reach_rows_not_read || rowbranch_reads_every_row(table_oid))
	{
		if (locks_the_rows_it_meets || writes_over_rows_of(table_oid, rights_asked_for))
			refuse_to_tell_columns_not_read(table_oid);
		return;
	}
	without_a_path = rowbranch_index_code_without_a_path(table_oid, true);
	if (!OidIsValid(without_a_path))
		return;
	ereport(ERROR,
			(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
			 errmsg("role \"%s\", which may not read every row of table \"%s\", cannot write rows on a branch without reading them", GetUserNameFromId(GetUserId(), false), get_rel_name(table_oid)),
			 errdetail("The branch would compute function %s of an index for them, which has no search_path of its own.", format_procedure_qualified(without_a_path)),
			 errhint("Write the table itself and read a column of it, or give the function a search_path that ends in pg_temp, with ALTER FUNCTION %s SET search_path = ..., pg_temp.", format_procedure_qualified(without_a_path))));
}

static bool
matches_rows_a_policy_hides(Oid table_oid, List *rights_asked_for)
{
	foreach_node(RTEPermissionInfo, asked_for, rights_asked_for)
	{
		if (asked_for->relid == table_oid && (asked_for->requiredPerms & ACL_SELECT) == 0)
			return check_enable_rls(table_oid, InvalidOid, true) == RLS_ENABLED;
	}
	return false;
}

static bool
writes_over_rows_of(Oid table_oid, List *rights_asked_for)
{
	foreach_node(RTEPermissionInfo, asked_for, rights_asked_for)
	{
		if (asked_for->relid == table_oid && (asked_for->requiredPerms & (ACL_UPDATE | ACL_DELETE)) != 0)
			return true;
	}
	return false;
}

static void
refuse_to_tell_columns_not_read(Oid table_oid)
{
	Relation	table;
	FoundFunction found = {.is_given_columns_not_read = true,.roles = {GetUserId(), GetUserId()}};

	if (rowbranch_reads_every_column(table_oid))
		return;
	table = table_open(table_oid, AccessShareLock);
	(void) find_in_indexes(table, &found);
	table_close(table, NoLock);
	if (!OidIsValid(found.oid))
		return;
	ereport(ERROR,
			(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
			 errmsg("role \"%s\", which may not read every column of table \"%s\", cannot update, delete or lock its rows on a branch", GetUserNameFromId(GetUserId(), false), get_rel_name(table_oid)),
			 errdetail("The branch would compute function %s of an index from a column that the role may not read, and the function has no search_path of its own.", format_procedure_qualified(found.oid)),
			 errhint("Give the function a search_path that ends in pg_temp, with ALTER FUNCTION %s SET search_path = ..., pg_temp.", format_procedure_qualified(found.oid))));
}

bool
rowbranch_may_reach_rows_not_read(Oid table_oid, List *rights_asked_for)
{
	bool		is_asked_to_read = true;
	bool		is_read_as_it_is_written;
	Relation	table;

	if (goes_through_a_view_of_another(rights_asked_for, ACL_UPDATE | ACL_DELETE))
		return true;
	foreach_node(RTEPermissionInfo, asked_for, rights_asked_for)
	{
		if ((asked_for->requiredPerms & (ACL_UPDATE | ACL_DELETE)) == 0 || rowbranch_is_layer(asked_for->relid))
			continue;
		if ((asked_for->requiredPerms & ACL_SELECT) == 0)
			is_asked_to_read = false;
	}
	if (is_asked_to_read)
		return false;
	table = table_open(table_oid, CheckRelationOidLockedByMe(table_oid, AccessShareLock, true) ? NoLock : AccessShareLock);
	is_read_as_it_is_written = pg_class_aclcheck(table_oid, GetUserId(), ACL_SELECT) == ACLCHECK_OK;
	foreach_ptr(RowSecurityPolicy, policy, table->rd_rsdesc == NULL ? NIL : table->rd_rsdesc->policies)
		is_read_as_it_is_written &= policy->polcmd == '*';
	table_close(table, NoLock);
	return !is_read_as_it_is_written;
}

static bool
goes_through_a_view_of_another(List *rights_asked_for, AclMode to_write)
{
	bool		writes_a_view = false;
	bool		has_rights_of_another = false;

	foreach_node(RTEPermissionInfo, asked_for, rights_asked_for)
	{
		if ((asked_for->requiredPerms & to_write) == 0 || rowbranch_is_layer(asked_for->relid))
			continue;
		writes_a_view |= get_rel_relkind(asked_for->relid) == RELKIND_VIEW;
		has_rights_of_another |= OidIsValid(asked_for->checkAsUser) && asked_for->checkAsUser != GetUserId();
	}
	return writes_a_view && has_rights_of_another;
}

Oid
rowbranch_index_code_without_a_path(Oid table_oid, bool also_under_a_path_of_the_role)
{
	QuestionAboutATable question = {.table_oid = table_oid,.role_oid = GetUserId(),.is_about_the_indexes_alone = true};

	question.may_do_without_a_path = !also_under_a_path_of_the_role && is_under_a_path_its_role_chose();
	return answer_to(question)->without_a_path;
}

bool
rowbranch_reads_every_row(Oid table_oid)
{
	return check_enable_rls(table_oid, InvalidOid, true) != RLS_ENABLED && rowbranch_reads_every_column(table_oid);
}

bool
rowbranch_reads_every_column(Oid table_oid)
{
	return pg_class_aclcheck(table_oid, GetUserId(), ACL_SELECT) == ACLCHECK_OK ||
		pg_attribute_aclcheck_all(table_oid, GetUserId(), ACL_SELECT, ACLMASK_ALL) == ACLCHECK_OK;
}

bool
rowbranch_reads_the_columns_of(Relation copy, Oid table_oid, int columns_ahead)
{
	Bitmapset  *computed_from = NULL;

	pull_varattnos(rowbranch_index_code_as_it_was_made(copy, Anum_pg_index_indexprs), 1, &computed_from);
	pull_varattnos(rowbranch_index_code_as_it_was_made(copy, Anum_pg_index_indpred), 1, &computed_from);
	for (int member = columns_ahead - FirstLowInvalidHeapAttributeNumber; (member = bms_next_member(computed_from, member)) >= 0;)
	{
		if (pg_attribute_aclcheck(table_oid, member + FirstLowInvalidHeapAttributeNumber - columns_ahead, GetUserId(), ACL_SELECT) != ACLCHECK_OK)
			return false;
	}
	return true;
}

Datum
rowbranch_require_a_reader_of_every_row(PG_FUNCTION_ARGS)
{
	Oid			table_oid = PG_GETARG_OID(0);

	rowbranch_require_relation(table_oid);
	if (rowbranch_reads_every_row(table_oid))
		PG_RETURN_BOOL(true);
	ereport(ERROR,
			(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
			 errmsg("role \"%s\", which may not read every row of table \"%s\", cannot write a value of an index on an expression or with a condition on a branch", GetUserNameFromId(GetUserId(), false), get_rel_name(table_oid)),
			 errdetail("The history holds rows of the table without their values in the index, as a function of the index has no search_path of its own."),
			 errhint("Write as a role that reads every row. To let this role write again, give the function a search_path, with ALTER FUNCTION ... SET search_path, drop the index and make it again.")));
}

static TableAskedAbout *
ask_about(Oid table_oid)
{
	return answer_to((QuestionAboutATable) {.table_oid = table_oid,.role_oid = GetUserId(),.may_do_without_a_path = is_under_a_path_its_role_chose()});
}

static TableAskedAbout *
answer_to(QuestionAboutATable question)
{
	uint64		asked_at = catalog_changes;
	TableAskedAbout *asked;
	FoundFunction found;

	if (tables_asked_about == NULL)
	{
		HASHCTL		shape = {.keysize = sizeof(QuestionAboutATable),.entrysize = sizeof(TableAskedAbout),.hcxt = TopMemoryContext};

		tables_asked_about = hash_create("tables asked about functions without a path", 16, &shape, HASH_ELEM | HASH_BLOBS | HASH_CONTEXT);
	}
	asked = hash_search(tables_asked_about, &question, HASH_FIND, NULL);
	if (asked != NULL && asked->asked_at == asked_at)
		return asked;
	found = find_function_without_a_path(question);
	asked = hash_search(tables_asked_about, &question, HASH_ENTER, NULL);
	asked->asked_at = asked_at;
	asked->without_a_path = found.oid;
	asked->can_look_up_names = found.can_look_up_names;
	return asked;
}

static void
note_a_changed_relation(Datum arg, Oid relation_oid)
{
	catalog_changes++;
}

static void
note_a_changed_object(Datum arg, int cache_id, uint32 hash_value)
{
	catalog_changes++;
}

static FoundFunction
find_function_without_a_path(QuestionAboutATable question)
{
	Relation	table = table_open(question.table_oid, AccessShareLock);
	TupleDesc	columns = RelationGetDescr(table);
	TupleConstr *computed = columns->constr;
	FoundFunction found = {.may_do_without_a_path = question.may_do_without_a_path,.roles = {GetUserId(), GetUserId()}};
	bool		is_found = find_in_indexes(table, &found);

	if (question.is_about_the_indexes_alone)
	{
		table_close(table, NoLock);
		return found;
	}
	for (int nth = 0; computed != NULL && nth < computed->num_defval && !is_found; nth++)
	{
		if (TupleDescAttr(columns, computed->defval[nth].adnum - 1)->attgenerated != '\0')
			is_found = find_walker(stringToNode(computed->defval[nth].adbin), &found);
	}
	for (int nth = 0; computed != NULL && nth < computed->num_check && !is_found; nth++)
		is_found = computed->check[nth].ccenforced && find_walker(stringToNode(computed->check[nth].ccbin), &found);
	is_found = is_found || find_in_the_columns(question.table_oid, &found);
	if (!is_found)
		(void) find_in_the_casts_of_unnamed_rows(&found);
	table_close(table, NoLock);
	return found;
}

static bool
find_in_indexes(Relation table, FoundFunction *found)
{
	bool		is_found = false;

	foreach_oid(index_oid, RelationGetIndexList(table))
	{
		Relation	index = index_open(index_oid, AccessShareLock);

		is_found = (index->rd_index->indisunique || index->rd_index->indisexclusion) &&
			!(found->is_given_columns_not_read && rowbranch_reads_the_columns_of(index, RelationGetRelid(table), 0)) &&
			find_in_the_index(index, found);
		index_close(index, NoLock);
		if (is_found)
			break;
	}
	return is_found;
}

static bool
find_in_the_index(Relation index, FoundFunction *found)
{
	return find_walker(rowbranch_index_code_as_it_was_made(index, Anum_pg_index_indexprs), found) ||
		find_walker(rowbranch_index_code_as_it_was_made(index, Anum_pg_index_indpred), found);
}

bool
rowbranch_has_code_without_a_path(Relation index, bool also_under_a_path_of_the_role)
{
	FoundFunction found = {.may_do_without_a_path = !also_under_a_path_of_the_role && is_under_a_path_its_role_chose(),.roles = {GetUserId(), GetUserId()}};

	return find_in_the_index(index, &found);
}

static bool
find_in_the_type(Oid type_oid, FoundFunction *found)
{
	HeapTuple	type_tuple;
	Form_pg_type type;

	if (!is_first_read_of(TypeRelationId, type_oid, found))
		return false;
	type_tuple = SearchSysCacheCopy1(TYPEOID, ObjectIdGetDatum(type_oid));
	if (!HeapTupleIsValid(type_tuple))
		elog(ERROR, "cache lookup failed for type %u", type_oid);
	type = (Form_pg_type) GETSTRUCT(type_tuple);
	if (type->typtype == TYPTYPE_DOMAIN)
		return find_in_the_domain(type_oid, found) || find_in_the_type(type->typbasetype, found);
	if (type->typtype == TYPTYPE_RANGE)
		return find_in_the_type(get_range_subtype(type_oid), found);
	if (type->typtype == TYPTYPE_MULTIRANGE)
		return find_in_the_type(get_multirange_range(type_oid), found);
	if (IsTrueArrayType(type))
		return find_in_the_type(type->typelem, found);
	return OidIsValid(type->typrelid) && find_in_the_columns(type->typrelid, found);
}

static bool
find_in_the_columns(Oid relation_oid, FoundFunction *found)
{
	Relation	relation = relation_open(relation_oid, AccessShareLock);
	bool		is_found = false;

	for (int column = 0; column < RelationGetDescr(relation)->natts && !is_found; column++)
	{
		if (!TupleDescAttr(RelationGetDescr(relation), column)->attisdropped)
			is_found = find_in_the_type(TupleDescAttr(RelationGetDescr(relation), column)->atttypid, found);
	}
	relation_close(relation, NoLock);
	return is_found;
}

static bool
find_in_the_domain(Oid domain_oid, FoundFunction *found)
{
	Relation	constraints = table_open(ConstraintRelationId, AccessShareLock);
	bool		is_found = false;
	HeapTuple	constraint;
	ScanKeyData of_the_domain;
	SysScanDesc scan;

	ScanKeyInit(&of_the_domain, Anum_pg_constraint_contypid, BTEqualStrategyNumber, F_OIDEQ, ObjectIdGetDatum(domain_oid));
	scan = systable_beginscan(constraints, ConstraintTypidIndexId, true, NULL, 1, &of_the_domain);
	while (!is_found && HeapTupleIsValid(constraint = systable_getnext(scan)))
	{
		bool		is_null;
		Datum		code = heap_getattr(constraint, Anum_pg_constraint_conbin, RelationGetDescr(constraints), &is_null);

		is_found = !is_null && find_walker(stringToNode(TextDatumGetCString(code)), found);
	}
	systable_endscan(scan);
	table_close(constraints, AccessShareLock);
	return is_found;
}

static bool
find_walker(Node *node, void *found)
{
	if (node == NULL)
		return false;
	if (check_functions_in_node(node, lacks_a_path, found))
		return true;
	if (IsA(node, Query))
		return query_tree_walker((Query *) node, find_walker, found, QTW_EXAMINE_RTES_BEFORE);
	note_the_columns_made_by(node, found);
	if (IsA(node, RangeTblEntry))
		return find_in_what_is_read((RangeTblEntry *) node, found);
	if (find_in_the_casts_made_by(node, found))
		return true;
	if (IsA(node, FuncExpr) && find_in_the_defaults((FuncExpr *) node, found))
		return true;
	if (makes_a_value_of_its_type(node) && find_in_the_type(exprType(node), found))
		return true;
	return expression_tree_walker(node, find_walker, found);
}

static bool
makes_a_value_of_its_type(Node *node)
{
	switch (nodeTag(node))
	{
		case T_FuncExpr:
		case T_OpExpr:
		case T_CoerceToDomain:
		case T_CoerceViaIO:
		case T_JsonExpr:
			return true;
		default:
			return false;
	}
}

static bool
find_in_what_is_read(RangeTblEntry *read, FoundFunction *found)
{
	List	   *made_from_text = read->rtekind == RTE_TABLEFUNC ? list_copy(read->coltypes) : NIL;

	if (read->rtekind == RTE_RELATION)
		return find_in_the_relation(read->relid, found);
	foreach_node(RangeTblFunction, call, read->functions)
		made_from_text = list_concat(made_from_text, call->funccoltypes);
	foreach_oid(type_oid, made_from_text)
	{
		if (find_in_the_type(type_oid, found))
			return true;
	}
	return false;
}

static void
note_the_columns_made_by(Node *node, FoundFunction *found)
{
	if (IsA(node, TargetEntry))
		found->types_of_columns = list_append_unique_oid(found->types_of_columns, exprType((Node *) ((TargetEntry *) node)->expr));
	else if (IsA(node, RangeTblEntry))
		found->types_of_columns = list_concat_unique_oid(found->types_of_columns, types_of_what_is_read((RangeTblEntry *) node));
	else if ((IsA(node, RowExpr) || IsA(node, FuncExpr) || IsA(node, OpExpr)) && exprType(node) == RECORDOID)
	{
		TupleDesc	columns = get_expr_result_tupdesc(node, true);

		for (int nth = 0; columns != NULL && nth < columns->natts; nth++)
			found->types_of_columns = list_append_unique_oid(found->types_of_columns, TupleDescAttr(columns, nth)->atttypid);
	}
}

static List *
types_of_what_is_read(RangeTblEntry *read)
{
	List	   *types = list_copy(read->coltypes);

	foreach_ptr(Node, column, read->joinaliasvars)
		types = lappend_oid(types, exprType(column));
	foreach_node(RangeTblFunction, call, read->functions)
		types = lappend_oid(list_concat(types, call->funccoltypes), exprType(call->funcexpr));
	return types;
}

static bool
find_in_the_casts_made_by(Node *node, FoundFunction *found)
{
	CastsLookedUp casts = {.targets = IsA(node, JsonConstructorExpr) ? list_make1_oid(JSONOID) : NIL};

	(void) check_functions_in_node(node, note_the_casts_looked_up_in, &casts);
	casts.types = list_concat(casts.types, types_given_to(node));
	foreach_oid(target, casts.targets)
	{
		foreach_oid(type_oid, casts.types)
		{
			if (find_in_the_cast(type_oid, target, found))
				return true;
		}
	}
	return false;
}

static List *
types_given_to(Node *node)
{
	List	   *arguments = NIL;
	List	   *types = NIL;

	if (IsA(node, FuncExpr))
		arguments = ((FuncExpr *) node)->args;
	else if (IsA(node, OpExpr))
		arguments = ((OpExpr *) node)->args;
	else if (IsA(node, Aggref))
		arguments = list_concat_copy(((Aggref *) node)->aggdirectargs, ((Aggref *) node)->args);
	else if (IsA(node, WindowFunc))
		arguments = ((WindowFunc *) node)->args;
	else if (IsA(node, JsonConstructorExpr))
		arguments = ((JsonConstructorExpr *) node)->args;
	foreach_ptr(Node, argument, arguments)
		types = lappend_oid(types, exprType(IsA(argument, TargetEntry) ? (Node *) ((TargetEntry *) argument)->expr : argument));
	return types;
}

static bool
note_the_casts_looked_up_in(Oid function_oid, void *casts_looked_up)
{
	CastsLookedUp *casts = casts_looked_up;
	HeapTuple	function_tuple = SearchSysCacheCopy1(PROCOID, ObjectIdGetDatum(function_oid));
	Form_pg_proc function;

	if (!HeapTupleIsValid(function_tuple))
		elog(ERROR, "cache lookup failed for function %u", function_oid);
	function = (Form_pg_proc) GETSTRUCT(function_tuple);
	if (function_oid >= FirstNormalObjectId)
	{
		if (function->prokind == PROKIND_AGGREGATE)
			note_the_casts_in_the_steps_of(function_oid, casts);
	}
	else if (function->prorettype == JSONOID || function->prorettype == JSONBOID)
		casts->targets = lappend_oid(casts->targets, JSONOID);
	else if (function->prolang == SQLlanguageId)
		casts->targets = lappend_oid(casts->targets, TEXTOID);
	return false;
}

static void
note_the_casts_in_the_steps_of(Oid aggregate_oid, CastsLookedUp *casts)
{
	HeapTuple	aggregate_tuple = SearchSysCacheCopy1(AGGFNOID, ObjectIdGetDatum(aggregate_oid));
	Form_pg_aggregate aggregate;
	Oid			steps[5];

	if (!HeapTupleIsValid(aggregate_tuple))
		elog(ERROR, "cache lookup failed for aggregate %u", aggregate_oid);
	aggregate = (Form_pg_aggregate) GETSTRUCT(aggregate_tuple);
	steps[0] = aggregate->aggtransfn;
	steps[1] = aggregate->aggfinalfn;
	steps[2] = aggregate->aggmtransfn;
	steps[3] = aggregate->aggminvtransfn;
	steps[4] = aggregate->aggmfinalfn;
	for (int nth = 0; nth < lengthof(steps); nth++)
	{
		if (OidIsValid(steps[nth]))
			(void) note_the_casts_looked_up_in(steps[nth], casts);
	}
	casts->types = lappend_oid(casts->types, aggregate->aggtranstype);
	if (OidIsValid(aggregate->aggmtranstype))
		casts->types = lappend_oid(casts->types, aggregate->aggmtranstype);
}

static bool
find_in_the_cast(Oid type_oid, Oid target, FoundFunction *found)
{
	Oid			cast_from = getBaseType(type_oid);
	Oid			element = get_element_type(cast_from);
	Oid			cast_by;

	check_stack_depth();
	if (target == JSONOID && (cast_from == RECORDOID || cast_from == RECORDARRAYOID))
		found->roles_turning_records_into_json = list_append_unique_oid(found->roles_turning_records_into_json, found->roles.runs_as);
	if (cast_from < FirstNormalObjectId)
		return false;
	if (target == JSONOID && OidIsValid(element))
		return find_in_the_cast(element, target, found);
	if (target == JSONOID && type_is_rowtype(cast_from))
		return find_in_the_casts_of_the_columns(get_typ_typrelid(cast_from), found);
	return find_coercion_pathway(target, cast_from, COERCION_EXPLICIT, &cast_by) == COERCION_PATH_FUNC && lacks_a_path(cast_by, found);
}

static bool
find_in_the_casts_of_unnamed_rows(FoundFunction *found)
{
	foreach_oid(role_oid, found->roles_turning_records_into_json)
	{
		found->roles = (RolesOfCode) {.runs_as = role_oid,.reads_as = role_oid};
		foreach_oid(type_oid, found->types_of_columns)
		{
			if (find_in_the_cast(type_oid, JSONOID, found))
				return true;
		}
		if (found->makes_columns_nobody_names && find_in_every_cast_to_json(found))
			return true;
	}
	return false;
}

static bool
find_in_every_cast_to_json(FoundFunction *found)
{
	Relation	casts = table_open(CastRelationId, AccessShareLock);
	SysScanDesc scan = systable_beginscan(casts, InvalidOid, false, NULL, 0, NULL);
	bool		is_found = false;
	HeapTuple	cast_tuple;

	while (!is_found && HeapTupleIsValid(cast_tuple = systable_getnext(scan)))
	{
		Form_pg_cast cast = (Form_pg_cast) GETSTRUCT(cast_tuple);

		is_found = cast->casttarget == JSONOID && OidIsValid(cast->castfunc) && lacks_a_path(cast->castfunc, found);
	}
	systable_endscan(scan);
	table_close(casts, AccessShareLock);
	return is_found;
}

static bool
find_in_the_casts_of_the_columns(Oid relation_oid, FoundFunction *found)
{
	Relation	relation = relation_open(relation_oid, AccessShareLock);
	bool		is_found = false;

	for (int column = 0; column < RelationGetDescr(relation)->natts && !is_found; column++)
	{
		if (!TupleDescAttr(RelationGetDescr(relation), column)->attisdropped)
			is_found = find_in_the_cast(TupleDescAttr(RelationGetDescr(relation), column)->atttypid, JSONOID, found);
	}
	relation_close(relation, NoLock);
	return is_found;
}

static bool
find_in_the_defaults(FuncExpr *call, FoundFunction *found)
{
	HeapTuple	function_tuple = SearchSysCacheCopy1(PROCOID, ObjectIdGetDatum(call->funcid));

	if (!HeapTupleIsValid(function_tuple))
		elog(ERROR, "cache lookup failed for function %u", call->funcid);
	return ((Form_pg_proc) GETSTRUCT(function_tuple))->pronargs > list_length(call->args) &&
		find_walker((Node *) expand_function_arguments(call->args, false, call->funcresulttype, function_tuple), found);
}

static bool
lacks_a_path(Oid function_oid, void *found_function)
{
	FoundFunction *found = found_function;
	HeapTuple	function_tuple;
	Oid			language;
	bool		is_made_of_others;
	bool		has_no_body;
	Datum		body_as_text;
	Node	   *body;
	const char *path;
	Oid			runs_as;
	RolesOfCode roles_outside = found->roles;
	bool		is_found;

	if (function_oid < FirstNormalObjectId)
	{
		found->can_look_up_names |= func_volatile(function_oid) != PROVOLATILE_IMMUTABLE;
		return false;
	}
	function_tuple = SearchSysCache1(PROCOID, ObjectIdGetDatum(function_oid));
	if (!HeapTupleIsValid(function_tuple))
		elog(ERROR, "cache lookup failed for function %u", function_oid);
	language = ((Form_pg_proc) GETSTRUCT(function_tuple))->prolang;
	body_as_text = SysCacheGetAttr(PROCOID, function_tuple, Anum_pg_proc_prosqlbody, &has_no_body);
	body = has_no_body ? NULL : stringToNode(TextDatumGetCString(body_as_text));
	is_made_of_others = body != NULL || ((Form_pg_proc) GETSTRUCT(function_tuple))->prokind == PROKIND_AGGREGATE;
	path = path_set_by(function_tuple);
	found->makes_columns_nobody_names |= (path != NULL || !is_made_of_others) && gives_columns_nobody_names(function_tuple);
	runs_as = ((Form_pg_proc) GETSTRUCT(function_tuple))->prosecdef ? ((Form_pg_proc) GETSTRUCT(function_tuple))->proowner : found->roles.runs_as;
	ReleaseSysCache(function_tuple);
	if (path != NULL && puts_temporary_objects_last(with_temporary_objects_last(path)))
		return false;
	if (path == NULL && is_made_of_others)
	{
		found->roles = (RolesOfCode) {.runs_as = runs_as,.reads_as = runs_as};
		is_found = is_first_read_of(ProcedureRelationId, function_oid, found) && (find_in_what_it_names(ProcedureRelationId, function_oid, found) || find_walker(body, found));
		found->roles = roles_outside;
		return is_found;
	}
	found->can_look_up_names = true;
	if (path == NULL && (found->may_do_without_a_path || language == INTERNALlanguageId || language == ClanguageId))
		return false;
	found->oid = function_oid;
	return true;
}

static bool
gives_columns_nobody_names(HeapTuple function_tuple)
{
	TupleDesc	columns = build_function_result_tupdesc_t(function_tuple);

	if (columns == NULL)
		return can_be_a_record(((Form_pg_proc) GETSTRUCT(function_tuple))->prorettype);
	for (int nth = 0; nth < columns->natts; nth++)
	{
		if (can_be_a_record(TupleDescAttr(columns, nth)->atttypid))
			return true;
	}
	return false;
}

static bool
can_be_a_record(Oid type_oid)
{
	return type_oid == RECORDOID || IsPolymorphicType(type_oid);
}

static bool
find_in_what_it_names(Oid catalog_oid, Oid object_oid, FoundFunction *found)
{
	Relation	dependencies = table_open(DependRelationId, AccessShareLock);
	bool		is_found = false;
	HeapTuple	dependency_tuple;
	ScanKeyData of_the_object[2];
	SysScanDesc scan;

	ScanKeyInit(&of_the_object[0], Anum_pg_depend_classid, BTEqualStrategyNumber, F_OIDEQ, ObjectIdGetDatum(catalog_oid));
	ScanKeyInit(&of_the_object[1], Anum_pg_depend_objid, BTEqualStrategyNumber, F_OIDEQ, ObjectIdGetDatum(object_oid));
	scan = systable_beginscan(dependencies, DependDependerIndexId, true, NULL, 2, of_the_object);
	while (!is_found && HeapTupleIsValid(dependency_tuple = systable_getnext(scan)))
	{
		Form_pg_depend dependency = (Form_pg_depend) GETSTRUCT(dependency_tuple);

		if (dependency->refclassid == ProcedureRelationId)
			is_found = lacks_a_path(dependency->refobjid, found);
		else if (dependency->refclassid == OperatorRelationId)
			is_found = lacks_a_path(get_opcode(dependency->refobjid), found);
		else if (dependency->refclassid == TypeRelationId)
			is_found = find_in_the_type(dependency->refobjid, found);
	}
	systable_endscan(scan);
	table_close(dependencies, AccessShareLock);
	return is_found;
}

static bool
find_in_the_relation(Oid relation_oid, FoundFunction *found)
{
	Relation	relation;
	bool		is_found;

	if (!is_first_read_of(RelationRelationId, relation_oid, found))
		return false;
	relation = relation_open(relation_oid, AccessShareLock);
	is_found = relation->rd_rel->relkind == RELKIND_VIEW ? find_in_the_view(relation, found) : find_in_the_policies(relation, found);
	relation_close(relation, NoLock);
	return is_found;
}

static bool
find_in_the_view(Relation view, FoundFunction *found)
{
	Oid			reads_outside_as = found->roles.reads_as;
	bool		is_found;

	found->roles.reads_as = RelationHasSecurityInvoker(view) ? found->roles.runs_as : view->rd_rel->relowner;
	is_found = find_in_what_it_names(RewriteRelationId, view->rd_rules->rules[0]->ruleId, found) || find_walker((Node *) get_view_query(view), found);
	found->roles.reads_as = reads_outside_as;
	return is_found;
}

static bool
find_in_the_policies(Relation read, FoundFunction *found)
{
	Oid			reader = found->roles.reads_as;

	if (read->rd_rsdesc == NULL || has_bypassrls_privilege(reader) ||
		(!read->rd_rel->relforcerowsecurity && object_ownercheck(RelationRelationId, RelationGetRelid(read), reader)))
		return false;
	foreach_ptr(RowSecurityPolicy, policy, read->rd_rsdesc->policies)
	{
		if ((policy->polcmd == '*' || policy->polcmd == ACL_SELECT_CHR) && is_asked_of(policy, reader) && find_walker((Node *) policy->qual, found))
			return true;
	}
	return false;
}

static bool
is_asked_of(RowSecurityPolicy *policy, Oid role_oid)
{
	Oid		   *roles = (Oid *) ARR_DATA_PTR(policy->roles);

	for (int nth = 0; nth < ARR_DIMS(policy->roles)[0]; nth++)
	{
		if (roles[nth] == ACL_ID_PUBLIC || has_privs_of_role(role_oid, roles[nth]))
			return true;
	}
	return false;
}

static bool
is_first_read_of(Oid catalog_oid, Oid object_oid, FoundFunction *found)
{
	ObjectRead *object = palloc(sizeof(ObjectRead));

	check_stack_depth();
	*object = (ObjectRead) {.catalog_oid = catalog_oid,.oid = object_oid,.roles = found->roles};
	foreach_ptr(ObjectRead, read_before, found->read)
	{
		if (memcmp(read_before, object, sizeof(ObjectRead)) == 0)
			return false;
	}
	found->read = lappend(found->read, object);
	return true;
}

void
rowbranch_compute_under_a_safe_path(ModifyTableState *writer)
{
	ResultRelInfo *written = writer->resultRelInfo;
	EState	   *estate = writer->ps.state;
	ListCell   *check;
	ListCell   *asked;

	if (written->ri_IndexRelationDescs == NULL)
		ExecOpenIndices(written, ((ModifyTable *) writer->ps.plan)->onConflictAction != ONCONFLICT_NONE);
	rowbranch_compute_indexes_under_a_safe_path(written, estate);
	if (!can_look_up_names(written->ri_RelationDesc))
		return;
	if (writer->operation != CMD_UPDATE && written->ri_GeneratedExprsI == NULL)
		ExecInitGenerated(written, estate, CMD_INSERT);
	for (int column = 0; column < RelationGetDescr(written->ri_RelationDesc)->natts; column++)
	{
		if (written->ri_GeneratedExprsI != NULL)
			written->ri_GeneratedExprsI[column] = under_a_safe_path(written->ri_GeneratedExprsI[column], estate);
		if (written->ri_GeneratedExprsU != NULL)
			written->ri_GeneratedExprsU[column] = under_a_safe_path(written->ri_GeneratedExprsU[column], estate);
	}
	forboth(check, written->ri_WithCheckOptions, asked, written->ri_WithCheckOptionExprs)
	{
		if (is_question_about_a_value(lfirst(check)))
			lfirst(asked) = under_a_safe_path(lfirst(asked), estate);
	}
}

static bool
can_look_up_names(Relation layer)
{
	return ask_about(rowbranch_table_of_the_layer(layer))->can_look_up_names;
}

void
rowbranch_compute_indexes_under_a_safe_path(ResultRelInfo *written, EState *estate)
{
	bool		looks_up_names = !rowbranch_is_layer(RelationGetRelid(written->ri_RelationDesc)) || can_look_up_names(written->ri_RelationDesc);

	for (int nth = 0; nth < written->ri_NumIndices; nth++)
		compute_index_as_it_was_made(written->ri_IndexRelationDescs[nth], written->ri_IndexRelationInfo[nth], estate, looks_up_names);
}

static void
compute_index_as_it_was_made(Relation index, IndexInfo *shape, EState *estate, bool looks_up_names)
{
	if (shape->ii_ExpressionsState == NIL)
	{
		foreach_ptr(Expr, expression, (List *) rowbranch_index_code_as_it_was_made(index, Anum_pg_index_indexprs))
		{
			ExprState  *made = ExecPrepareExpr(expression, estate);
			ExprState  *computed = looks_up_names ? under_a_safe_path(made, estate) : made;
			MemoryContext caller_context = MemoryContextSwitchTo(estate->es_query_cxt);

			shape->ii_ExpressionsState = lappend(shape->ii_ExpressionsState, computed);
			MemoryContextSwitchTo(caller_context);
		}
	}
	if (shape->ii_PredicateState == NULL)
	{
		ExprState  *made = ExecPrepareQual(make_ands_implicit((Expr *) rowbranch_index_code_as_it_was_made(index, Anum_pg_index_indpred)), estate);

		shape->ii_PredicateState = looks_up_names ? under_a_safe_path(made, estate) : made;
	}
}

IndexInfo *
rowbranch_shape_under_a_safe_path(Relation index, EState *estate)
{
	IndexInfo  *shape = BuildIndexInfo(index);

	compute_index_as_it_was_made(index, shape, estate, true);
	return shape;
}

Node *
rowbranch_index_code_as_it_was_made(Relation index, AttrNumber attno)
{
	bool		is_null;
	Datum		code = SysCacheGetAttr(INDEXRELID, index->rd_indextuple, attno, &is_null);

	return is_null ? NULL : stringToNode(TextDatumGetCString(code));
}

static ExprState *
under_a_safe_path(ExprState *made, EState *estate)
{
	ExprState  *asked;
	MemoryContext caller_context;

	if (made == NULL || made->evalfunc == compute_under_a_safe_path)
		return made;
	caller_context = MemoryContextSwitchTo(estate->es_query_cxt);
	asked = makeNode(ExprState);
	asked->evalfunc = compute_under_a_safe_path;
	asked->evalfunc_private = made;
	asked->flags = made->flags & EEO_FLAG_IS_QUAL;
	MemoryContextSwitchTo(caller_context);
	return asked;
}

static Datum
compute_under_a_safe_path(ExprState *asked, ExprContext *row_read, bool *is_null)
{
	int			settings_of_the_caller = rowbranch_enter_a_safe_path();
	Datum		computed = ExecEvalExpr((ExprState *) asked->evalfunc_private, row_read, is_null);

	AtEOXact_GUC(false, settings_of_the_caller);
	return computed;
}

void
rowbranch_refuse_code_without_a_path_in(Query *statement)
{
	if (rowbranch_has_the_rights_of_another_role())
		(void) refuse_walker((Node *) statement, NULL);
}

static bool
refuse_walker(Node *node, void *context)
{
	if (node == NULL)
		return false;
	if (IsA(node, Query))
	{
		Query	   *statement = (Query *) node;
		Oid			written = statement->resultRelation > 0 ? rt_fetch(statement->resultRelation, statement->rtable)->relid : InvalidOid;

		if (OidIsValid(written) && rowbranch_is_layer(written))
			refuse_beside(written);
		return query_tree_walker(statement, refuse_walker, context, 0);
	}
	return expression_tree_walker(node, refuse_walker, context);
}

static void
refuse_beside(Oid layer_oid)
{
	Relation	layer = relation_open(layer_oid, AccessShareLock);

	rowbranch_refuse_code_without_a_path(rowbranch_table_of_the_layer(layer));
	relation_close(layer, NoLock);
}

static bool
is_question_about_a_value(WithCheckOption *check)
{
	return check->polname != NULL && strcmp(check->polname, VALUE_IS_FREE_NAME) == 0;
}
