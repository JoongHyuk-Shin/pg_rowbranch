#include "postgres.h"

#include "access/genam.h"
#include "access/htup_details.h"
#include "access/stratnum.h"
#include "access/sysattr.h"
#include "access/xact.h"
#include "catalog/dependency.h"
#include "catalog/index.h"
#include "catalog/namespace.h"
#include "catalog/pg_am_d.h"
#include "catalog/pg_class.h"
#include "catalog/pg_index.h"
#include "catalog/pg_namespace.h"
#include "catalog/pg_operator.h"
#include "catalog/pg_tablespace_d.h"
#include "catalog/pg_type_d.h"
#include "commands/comment.h"
#include "commands/defrem.h"
#include "commands/tablecmds.h"
#include "commands/tablespace.h"
#include "funcapi.h"
#include "miscadmin.h"
#include "nodes/makefuncs.h"
#include "nodes/nodeFuncs.h"
#include "optimizer/optimizer.h"
#include "parser/parse_utilcmd.h"
#include "storage/lmgr.h"
#include "tcop/utility.h"
#include "utils/acl.h"
#include "utils/array.h"
#include "utils/builtins.h"
#include "utils/inval.h"
#include "utils/lsyscache.h"
#include "utils/rel.h"
#include "utils/ruleutils.h"
#include "utils/snapmgr.h"
#include "utils/syscache.h"

#include "alter.h"
#include "constraints.h"
#include "deferred.h"
#include "fkeys.h"
#include "indexes.h"
#include "same.h"
#include "upsert.h"
#include "writer.h"

static void check_create_owner(const RangeVar *relation, Oid relid, Oid oldrelid, void *arg);
static void check_schema_create(Oid view);
static void validate_concurrently(Oid view, Oid data, const char *storage);
static Oid	index_for_constraint(Oid view, const char *name);
static void check_default_sorting(Relation index, const char *name);
static void check_index_columns(Oid view, IndexStmt *stmt);
static bool is_plain_unique(IndexStmt *stmt);
static char *choose_index_name(Oid view, IndexStmt *stmt);
static void check_layer_duplicates(Oid view, IndexStmt *stmt, const char *name);
static void make_per_branch(IndexStmt *stmt);
static Oid	view_of(Oid data);
static Oid	branched_index(List *name);
static Oid	index_named(Oid schema, const char *name);
static char *user_index_name(Oid index);
static void name_index(const char *storage, const char *name, bool is_constraint, char deferral);
static void lock_named_index(Oid index, LOCKMODE lockmode, const char *name);
static void statistics_column(Oid index, AlterTableCmd *cmd, const char *name);
static void plain_unique_drops(DropStmt *stmt, List *names);
static void check_concurrent_drop(DropStmt *stmt, bool is_top_level);
static void check_drop_index(Oid index, Oid view, const char *name);
static void after_change(Oid view, Oid index);
static bool is_unique_index(Oid index);
static bool is_exclusion_index(Oid index);
static bool is_deferred_index(Oid index);
static Oid	storage_schema(void);
static List *stored_code(HeapTuple tuple, AttrNumber attribute);
static List *user_predicate(HeapTuple tuple, Oid relid);
static bool is_dead_filter(Node *clause, Oid relid);
static List *code_columns(Oid relid, List *expressions, List *predicate);
static Node *without_domains(Node *node, void *context);
static char *predicate_sql(List *predicate, List *context);
static Node *user_key(Relation index, int keyno, List *expressions, ListCell **expression);
static char *guarded_key(char *key, const char *guard);
static Oid	equality_operator(Relation index, int keyno);

PG_FUNCTION_INFO_V1(rowbranch_index_terms);

Oid
rowbranch_constraint_index(Oid data, const char *name)
{
	Oid			argtypes[2] = {OIDOID, NAMEOID};
	Datum		args[2];

	if (!OidIsValid(storage_schema()))
		return InvalidOid;
	args[0] = ObjectIdGetDatum(data);
	args[1] = DirectFunctionCall1(namein, CStringGetDatum(name));
	return DatumGetObjectId(rowbranch_bookkeeping("SELECT rowbranch.constraint_index($1, $2)", 2, argtypes, args));
}

void
rowbranch_drop_index(Oid view, Oid index, DropBehavior behavior)
{
	Oid			data = IndexGetRelation(index, false);
	ObjectAddress object;

	LockRelationOid(data, AccessExclusiveLock);
	LockRelationOid(index, AccessExclusiveLock);
	ObjectAddressSet(object, RelationRelationId, index);
	performDeletion(&object, behavior, 0);
	CommandCounterIncrement();
	rowbranch_bookkeeping("SELECT rowbranch.forget_index_names()", 0, NULL, NULL);
	after_change(view, InvalidOid);
}

Oid
rowbranch_index_view(IndexStmt *stmt)
{
	Oid			relid = RangeVarGetRelid(stmt->relation, NoLock, true);

	if (!OidIsValid(relid) || !OidIsValid(rowbranch_data_of(relid)))
		return InvalidOid;
	return relid;
}

IndexStmt *
rowbranch_index_begin(Oid view, IndexStmt *stmt, bool is_top_level, const char *queryString, char **name)
{
	IndexStmt  *rewritten;
	Oid			locked;
	Oid			data;
	LOCKMODE	lockmode = stmt->concurrent ? ShareUpdateExclusiveLock : ShareLock;

	PreventCommandIfReadOnly("CREATE INDEX");
	PreventCommandIfParallelMode("CREATE INDEX");
	PreventCommandDuringRecovery("CREATE INDEX");
	if (stmt->concurrent)
		PreventInTransactionBlock(is_top_level, "CREATE INDEX CONCURRENTLY");
	locked = RangeVarGetRelidExtended(stmt->relation, lockmode, 0, check_create_owner, NULL);
	data = rowbranch_data_of(locked);
	if (locked != view || !OidIsValid(data))
		ereport(ERROR,
				(errcode(ERRCODE_OBJECT_NOT_IN_PREREQUISITE_STATE),
				 errmsg("table \"%s\" changed while CREATE INDEX was looking it up", stmt->relation->relname)));
	LockRelationOid(data, lockmode);
	if (rowbranch_is_in_use(data))
	{
		transformIndexStmt(view, copyObject(stmt), queryString);
		rowbranch_refuse_in_use(get_rel_name(view), "CREATE INDEX");
	}
	check_schema_create(view);
	if (stmt->tableSpace != NULL)
	{
		Oid			tablespace = get_tablespace_oid(stmt->tableSpace, false);
		AclResult	aclresult = object_aclcheck(TableSpaceRelationId, tablespace, GetUserId(), ACL_CREATE);

		if (aclresult != ACLCHECK_OK)
			aclcheck_error(aclresult, OBJECT_TABLESPACE, stmt->tableSpace);
	}
	check_index_columns(view, stmt);
	if (stmt->idxname != NULL && rowbranch_is_index_name_taken(get_rel_namespace(view), stmt->idxname))
	{
		if (!stmt->if_not_exists)
			ereport(ERROR,
					(errcode(ERRCODE_DUPLICATE_TABLE),
					 errmsg("relation \"%s\" already exists", stmt->idxname)));
		ereport(NOTICE,
				(errcode(ERRCODE_DUPLICATE_TABLE),
				 errmsg("relation \"%s\" already exists, skipping", stmt->idxname)));
		return NULL;
	}
	*name = stmt->idxname != NULL ? pstrdup(stmt->idxname) : choose_index_name(view, stmt);
	rewritten = copyObject(stmt);
	rewritten->relation = makeRangeVar("rowbranch", get_rel_name(data), stmt->relation->location);
	rewritten->idxname = rowbranch_free_storage_name(*name);
	if (rewritten->concurrent)
		name_index(rewritten->idxname, *name, false, 'n');
	if (rewritten->unique)
	{
		if (is_plain_unique(rewritten))
			check_layer_duplicates(view, rewritten, *name);
		make_per_branch(rewritten);
	}
	if (rewritten->deferrable)
	{
		rewritten->unique = false;
		rewritten->deferrable = false;
		rewritten->initdeferred = false;
	}
	return rewritten;
}

void
rowbranch_index_build_concurrently(Oid view, IndexStmt *stmt, const char *queryString)
{
	Oid			data = rowbranch_data_of(view);
	LockRelId	view_lock = {view, MyDatabaseId};
	LockRelId	data_lock = {data, MyDatabaseId};

	LockRelationIdForSession(&view_lock, ShareUpdateExclusiveLock);
	LockRelationIdForSession(&data_lock, ShareUpdateExclusiveLock);
	DefineIndex(data, transformIndexStmt(data, stmt, queryString), InvalidOid, InvalidOid, InvalidOid, -1,
				false, false, true, false, false);
	if (stmt->unique)
		validate_concurrently(view, data, stmt->idxname);
	UnlockRelationIdForSession(&data_lock, ShareUpdateExclusiveLock);
	UnlockRelationIdForSession(&view_lock, ShareUpdateExclusiveLock);
}

void
rowbranch_index_end(Oid view, IndexStmt *stmt, const char *name, bool is_constraint, char deferral)
{
	Oid			index;

	CommandCounterIncrement();
	index = get_relname_relid(stmt->idxname, storage_schema());
	if (!OidIsValid(index) || IndexGetRelation(index, true) != rowbranch_data_of(view))
		return;
	name_index(stmt->idxname, name, is_constraint, deferral);
	if (deferral != 'n')
		after_change(view, index);
	else if (stmt->unique && is_unique_index(index))
		after_change(view, index);
}

Node *
rowbranch_drop_indexes(DropStmt *stmt, bool is_top_level)
{
	List	   *rest = NIL;
	List	   *indexes = NIL;
	List	   *views = NIL;
	List	   *rebuilt = NIL;
	ObjectAddresses *objects;
	DropStmt   *remaining;
	ListCell   *index_cell;
	ListCell   *view_cell;
	LOCKMODE	lockmode = stmt->concurrent ? ShareUpdateExclusiveLock : AccessExclusiveLock;
	LockRelId	view_lock = {InvalidOid, MyDatabaseId};

	foreach_node(List, name, stmt->objects)
	{
		Oid			index = branched_index(name);

		if (!OidIsValid(index))
			rest = lappend(rest, name);
		else if (!list_member_oid(indexes, index))
		{
			indexes = lappend_oid(indexes, index);
			views = lappend_oid(views, view_of(IndexGetRelation(index, false)));
		}
	}
	plain_unique_drops(stmt, rest);
	if (indexes == NIL)
		return (Node *) stmt;
	PreventCommandIfReadOnly("DROP INDEX");
	PreventCommandIfParallelMode("DROP INDEX");
	PreventCommandDuringRecovery("DROP INDEX");
	if (stmt->concurrent)
		check_concurrent_drop(stmt, is_top_level);
	objects = new_object_addresses();
	forboth(index_cell, indexes, view_cell, views)
	{
		Oid			index = lfirst_oid(index_cell);
		Oid			view = lfirst_oid(view_cell);
		Oid			data = IndexGetRelation(index, false);
		char	   *name = user_index_name(index);
		ObjectAddress object;

		check_drop_index(index, view, name);
		LockRelationOid(view, lockmode);
		LockRelationOid(data, lockmode);
		LockRelationOid(index, lockmode);
		if (!SearchSysCacheExists1(RELOID, ObjectIdGetDatum(index)) || IndexGetRelation(index, true) != data)
			ereport(ERROR,
					(errcode(ERRCODE_UNDEFINED_OBJECT),
					 errmsg("index \"%s\" does not exist", name)));
		if (is_unique_index(index) && !list_member_oid(rebuilt, view))
			rebuilt = lappend_oid(rebuilt, view);
		rowbranch_drop_unique_keys(index, psprintf("index %s", name), stmt->behavior == DROP_CASCADE);
		ObjectAddressSet(object, RelationRelationId, index);
		add_exact_object_address(&object, objects);
		view_lock.relId = view;
	}
	if (stmt->concurrent)
		LockRelationIdForSession(&view_lock, ShareUpdateExclusiveLock);
	performMultipleDeletions(objects, stmt->behavior, stmt->concurrent ? PERFORM_DELETION_CONCURRENTLY : 0);
	if (stmt->concurrent)
		PushActiveSnapshot(GetTransactionSnapshot());
	CommandCounterIncrement();
	rowbranch_bookkeeping("SELECT rowbranch.forget_index_names()", 0, NULL, NULL);
	foreach_oid(view, rebuilt)
		after_change(view, InvalidOid);
	if (stmt->concurrent)
	{
		PopActiveSnapshot();
		UnlockRelationIdForSession(&view_lock, ShareUpdateExclusiveLock);
	}
	if (rest == NIL)
		return NULL;
	remaining = copyObject(stmt);
	remaining->objects = rest;
	return (Node *) remaining;
}

bool
rowbranch_rename_index(RenameStmt *stmt)
{
	Oid			index;
	Oid			view;
	bool		is_rebuilt;

	if (stmt->renameType != OBJECT_INDEX || stmt->relation == NULL)
		return false;
	index = rowbranch_named_index(stmt->relation);
	if (!OidIsValid(index))
		return false;
	PreventCommandIfReadOnly("ALTER INDEX");
	PreventCommandIfParallelMode("ALTER INDEX");
	PreventCommandDuringRecovery("ALTER INDEX");
	view = rowbranch_index_view_of(index);
	if (!object_ownercheck(RelationRelationId, index, GetUserId()))
		aclcheck_error(ACLCHECK_NOT_OWNER, OBJECT_INDEX, stmt->relation->relname);
	is_rebuilt = is_unique_index(index) || is_exclusion_index(index);
	LockRelationOid(view, is_rebuilt ? AccessExclusiveLock : ShareUpdateExclusiveLock);
	rowbranch_check_index_name_free(view, stmt->newname);
	rowbranch_rename_branched_index(view, index, stmt->newname);
	return true;
}

bool
rowbranch_alter_index(AlterTableStmt *stmt, PlannedStmt *pstmt, const char *queryString, ParamListInfo params,
					  QueryEnvironment *queryEnv)
{
	Oid			index;
	AlterTableStmt *rewritten;

	if (stmt->objtype != OBJECT_INDEX || stmt->relation == NULL)
		return false;
	index = rowbranch_named_index(stmt->relation);
	if (!OidIsValid(index))
		return false;
	PreventCommandIfReadOnly("ALTER INDEX");
	PreventCommandIfParallelMode("ALTER INDEX");
	PreventCommandDuringRecovery("ALTER INDEX");
	if (!object_ownercheck(RelationRelationId, index, GetUserId()))
		aclcheck_error(ACLCHECK_NOT_OWNER, OBJECT_INDEX, stmt->relation->relname);
	lock_named_index(index, AlterTableGetLockLevel(stmt->cmds), stmt->relation->relname);
	rewritten = copyObject(stmt);
	rewritten->relation = makeRangeVar("rowbranch", get_rel_name(index), stmt->relation->location);
	foreach_node(AlterTableCmd, cmd, rewritten->cmds)
	{
		if (cmd->subtype == AT_SetStatistics)
			statistics_column(index, cmd, stmt->relation->relname);
	}
	alter_storage(rewritten, index, pstmt, queryString, params, queryEnv);
	return true;
}

bool
rowbranch_comment_on_index(CommentStmt *stmt)
{
	RangeVar   *relation;
	Oid			index;

	if (stmt->objtype != OBJECT_INDEX)
		return false;
	relation = makeRangeVarFromNameList(castNode(List, stmt->object));
	index = rowbranch_named_index(relation);
	if (!OidIsValid(index))
		return false;
	PreventCommandIfReadOnly("COMMENT");
	PreventCommandIfParallelMode("COMMENT");
	PreventCommandDuringRecovery("COMMENT");
	lock_named_index(index, ShareUpdateExclusiveLock, relation->relname);
	if (!object_ownercheck(RelationRelationId, index, GetUserId()))
		aclcheck_error(ACLCHECK_NOT_OWNER, OBJECT_INDEX, relation->relname);
	CreateComments(index, RelationRelationId, 0, stmt->comment);
	return true;
}

void
rowbranch_check_index_name_free(Oid view, const char *name)
{
	if (rowbranch_is_index_name_taken(get_rel_namespace(view), name))
		ereport(ERROR,
				(errcode(ERRCODE_DUPLICATE_TABLE),
				 errmsg("relation \"%s\" already exists", name)));
}

void
rowbranch_rename_branched_index(Oid view, Oid index, const char *name)
{
	char	   *storage;
	char	   *old_storage;
	Oid			argtypes[3] = {NAMEOID, NAMEOID, NAMEOID};
	Datum		args[3];

	LockRelationOid(index, ShareUpdateExclusiveLock);
	if (is_deferred_index(index))
		rowbranch_rename_deferral(view, user_index_name(index), name);
	old_storage = get_rel_name(index);
	storage = rowbranch_free_storage_name(name);
	RenameRelationInternal(index, storage, false, true);
	CommandCounterIncrement();
	args[0] = DirectFunctionCall1(namein, CStringGetDatum(old_storage));
	args[1] = DirectFunctionCall1(namein, CStringGetDatum(storage));
	args[2] = DirectFunctionCall1(namein, CStringGetDatum(name));
	rowbranch_bookkeeping("SELECT rowbranch.index_renamed($1, $2, $3)", 3, argtypes, args);
	CommandCounterIncrement();
	if (is_unique_index(index) || is_exclusion_index(index) || is_deferred_index(index))
		after_change(view, InvalidOid);
}

void
rowbranch_index_to_constraint(Oid view, const char *index_name, const char *conname)
{
	Oid			index = index_for_constraint(view, index_name);
	char	   *current = user_index_name(index);
	const char *name = conname != NULL ? conname : current;
	bool		is_renamed = strcmp(name, current) != 0;

	if (is_renamed)
	{
		ereport(NOTICE,
				(errmsg("ALTER TABLE / ADD CONSTRAINT USING INDEX will rename index \"%s\" to \"%s\"", current, name)));
		rowbranch_check_index_name_free(view, name);
	}
	rowbranch_check_constraint_name(view, rowbranch_data_of(view), name);
	name_index(get_rel_name(index), current, true, 'n');
	CommandCounterIncrement();
	if (is_renamed)
		rowbranch_rename_branched_index(view, index, name);
}

Oid
rowbranch_index_view_of(Oid index)
{
	return view_of(IndexGetRelation(index, false));
}

Oid
rowbranch_table_index(Oid view, Oid data, const char *name)
{
	Oid			index = index_named(get_rel_namespace(view), name);

	if (!OidIsValid(index) || IndexGetRelation(index, true) != data)
		return InvalidOid;
	return index;
}

Datum
rowbranch_index_terms(PG_FUNCTION_ARGS)
{
	Oid			index = PG_GETARG_OID(0);
	char	   *alias = PG_ARGISNULL(1) ? NULL : text_to_cstring(PG_GETARG_TEXT_PP(1));
	HeapTuple	tuple = SearchSysCache1(INDEXRELID, ObjectIdGetDatum(index));
	Form_pg_index form;
	Oid			relid;
	List	   *context;
	List	   *expressions;
	List	   *predicate;
	ListCell   *expression;
	Datum	   *keys;
	Datum	   *labels;
	Datum	   *bare_keys;
	Datum	   *columns;
	int			nkeys = 0;
	int			ncolumns = 0;
	List	   *column_names;
	char	   *where = NULL;
	oidvector  *collations;
	bool		is_recollated = false;
	TupleDesc	desc;
	Datum		values[6];
	bool		nulls[6] = {false};

	if (!HeapTupleIsValid(tuple))
		elog(ERROR, "cache lookup failed for index %u", index);
	if (get_call_result_type(fcinfo, NULL, &desc) != TYPEFUNC_COMPOSITE)
		elog(ERROR, "rowbranch: index_terms must return a record");
	form = (Form_pg_index) GETSTRUCT(tuple);
	relid = form->indrelid;
	collations = (oidvector *) DatumGetPointer(SysCacheGetAttrNotNull(INDEXRELID, tuple, Anum_pg_index_indcollation));
	context = deparse_context_for(alias != NULL ? alias : get_rel_name(relid), relid);
	expressions = stored_code(tuple, Anum_pg_index_indexprs);
	predicate = user_predicate(tuple, relid);
	expression = list_head(expressions);
	keys = palloc(sizeof(Datum) * Max(form->indnkeyatts, 1));
	labels = palloc(sizeof(Datum) * Max(form->indnkeyatts, 1));
	bare_keys = palloc(sizeof(Datum) * Max(form->indnkeyatts, 1));
	for (int i = 0; i < form->indnkeyatts; i++)
	{
		AttrNumber	attnum = form->indkey.values[i];
		char	   *label;
		char	   *key;
		char	   *bare;
		Oid			collation;

		if (attnum != 0)
		{
			char	   *name = get_attname(relid, attnum, false);
			Oid			type;
			int32		typmod;

			if (strcmp(name, "rb_branch") == 0)
				continue;
			label = (char *) quote_identifier(name);
			key = alias != NULL ? psprintf("%s.%s", quote_identifier(alias), label) : label;
			bare = key;
			get_atttypetypmodcoll(relid, attnum, &type, &typmod, &collation);
		}
		else
		{
			Node	   *code = lfirst(expression);

			expression = lnext(expressions, expression);
			label = deparse_expression(code, context, false, false);
			key = psprintf("(%s)", deparse_expression(code, context, alias != NULL, false));
			bare = psprintf("(%s)", deparse_expression(without_domains(code, NULL), context, alias != NULL, false));
			collation = exprCollation(code);
		}
		if (OidIsValid(collations->values[i]) && collations->values[i] != collation)
		{
			key = psprintf("(%s COLLATE %s)", key, generate_collation_name(collations->values[i]));
			bare = psprintf("(%s COLLATE %s)", bare, generate_collation_name(collations->values[i]));
			is_recollated = true;
		}
		keys[nkeys] = CStringGetTextDatum(key);
		bare_keys[nkeys] = CStringGetTextDatum(bare);
		labels[nkeys++] = CStringGetTextDatum(label);
	}
	foreach_ptr(Node, clause, predicate)
	{
		char	   *text = psprintf("(%s)", deparse_expression(clause, context, alias != NULL, false));

		where = where == NULL ? text : psprintf("%s AND %s", where, text);
	}
	column_names = NIL;
	for (int i = 0; i < form->indnkeyatts; i++)
	{
		AttrNumber	attnum = form->indkey.values[i];

		if (attnum > 0 && strcmp(get_attname(relid, attnum, false), "rb_branch") != 0)
			column_names = list_append_unique(column_names, makeString(get_attname(relid, attnum, false)));
	}
	column_names = list_concat_unique(column_names, code_columns(relid, expressions, predicate));
	columns = palloc(sizeof(Datum) * Max(list_length(column_names), 1));
	foreach_node(String, name, column_names)
		columns[ncolumns++] = CStringGetTextDatum(quote_identifier(strVal(name)));
	values[0] = PointerGetDatum(construct_array_builtin(keys, nkeys, TEXTOID));
	values[1] = PointerGetDatum(construct_array_builtin(labels, nkeys, TEXTOID));
	values[2] = where != NULL ? CStringGetTextDatum(where) : (Datum) 0;
	nulls[2] = where == NULL;
	values[3] = PointerGetDatum(construct_array_builtin(columns, ncolumns, TEXTOID));
	values[4] = BoolGetDatum(expressions == NIL && predicate == NIL && !is_recollated);
	values[5] = PointerGetDatum(construct_array_builtin(bare_keys, nkeys, TEXTOID));
	ReleaseSysCache(tuple);
	PG_RETURN_DATUM(HeapTupleGetDatum(heap_form_tuple(BlessTupleDesc(desc), values, nulls)));
}

List *
rowbranch_index_code_columns(Oid index)
{
	HeapTuple	tuple = SearchSysCache1(INDEXRELID, ObjectIdGetDatum(index));
	Oid			relid;
	List	   *columns;

	if (!HeapTupleIsValid(tuple))
		elog(ERROR, "cache lookup failed for index %u", index);
	relid = ((Form_pg_index) GETSTRUCT(tuple))->indrelid;
	columns = code_columns(relid, stored_code(tuple, Anum_pg_index_indexprs), user_predicate(tuple, relid));
	ReleaseSysCache(tuple);
	return columns;
}

char *
rowbranch_index_match_sql(Oid indexoid, const char *existing, const char *proposed)
{
	Relation	index = index_open(indexoid, AccessShareLock);
	HeapTuple	tuple = SearchSysCache1(INDEXRELID, ObjectIdGetDatum(indexoid));
	Oid			relid = index->rd_index->indrelid;
	List	   *existing_context = deparse_context_for(existing, relid);
	List	   *proposed_context = deparse_context_for(proposed, relid);
	List	   *expressions;
	List	   *predicate;
	char	   *proposed_guard = NULL;
	ListCell   *expression;
	StringInfoData match;
	Oid		   *exclusion_operators = NULL;
	Oid		   *exclusion_procedures;
	uint16	   *exclusion_strategies;

	if (!HeapTupleIsValid(tuple))
		elog(ERROR, "cache lookup failed for index %u", indexoid);
	if (index->rd_index->indisexclusion)
		RelationGetExclusionInfo(index, &exclusion_operators, &exclusion_procedures, &exclusion_strategies);
	expressions = stored_code(tuple, Anum_pg_index_indexprs);
	expression = list_head(expressions);
	predicate = user_predicate(tuple, relid);
	if (predicate != NIL)
		proposed_guard = predicate_sql(predicate, proposed_context);
	initStringInfo(&match);
	foreach_ptr(Node, clause, predicate)
		appendStringInfo(&match, "(%s) AND (%s) AND ", deparse_expression(clause, existing_context, true, false),
						 deparse_expression(clause, proposed_context, true, false));
	for (int keyno = 0; keyno < index->rd_index->indnkeyatts; keyno++)
	{
		AttrNumber	attnum = index->rd_index->indkey.values[keyno];
		Node	   *code = user_key(index, keyno, expressions, &expression);
		char	   *lhs;
		char	   *rhs;
		char	   *equal;

		if (code == NULL)
			continue;
		lhs = deparse_expression(code, existing_context, true, false);
		rhs = deparse_expression(code, proposed_context, true, false);
		if (attnum == 0)
			rhs = guarded_key(rhs, proposed_guard);
		if (OidIsValid(index->rd_indcollation[keyno]) && index->rd_indcollation[keyno] != exprCollation(code))
			lhs = psprintf("(%s) COLLATE %s", lhs, generate_collation_name(index->rd_indcollation[keyno]));
		equal = rowbranch_operator_text(exclusion_operators != NULL ? exclusion_operators[keyno] : equality_operator(index, keyno),
										exprType(code), lhs, rhs);
		if (index->rd_index->indnullsnotdistinct)
			appendStringInfo(&match, "(%s OR (%s) IS NULL AND (%s) IS NULL) AND ", equal, lhs, rhs);
		else
			appendStringInfo(&match, "%s AND ", equal);
	}
	appendStringInfoString(&match, "true");
	ReleaseSysCache(tuple);
	index_close(index, AccessShareLock);
	return match.data;
}

char *
rowbranch_index_key_sql(Oid indexoid, const char *proposed)
{
	Relation	index = index_open(indexoid, AccessShareLock);
	HeapTuple	tuple = SearchSysCache1(INDEXRELID, ObjectIdGetDatum(indexoid));
	List	   *context = deparse_context_for(proposed, index->rd_index->indrelid);
	List	   *expressions;
	List	   *predicate;
	ListCell   *expression;
	const char *separator = "";
	StringInfoData key;

	if (!HeapTupleIsValid(tuple))
		elog(ERROR, "cache lookup failed for index %u", indexoid);
	expressions = stored_code(tuple, Anum_pg_index_indexprs);
	expression = list_head(expressions);
	predicate = user_predicate(tuple, index->rd_index->indrelid);
	initStringInfo(&key);
	appendStringInfoString(&key, "ROW(");
	for (int keyno = 0; keyno < index->rd_index->indnkeyatts; keyno++)
	{
		Node	   *code = user_key(index, keyno, expressions, &expression);

		if (code == NULL)
			continue;
		appendStringInfo(&key, "%s%s", separator, deparse_expression(code, context, true, false));
		separator = ", ";
	}
	appendStringInfoChar(&key, ')');
	ReleaseSysCache(tuple);
	index_close(index, AccessShareLock);
	return predicate == NIL ? key.data : guarded_key(key.data, predicate_sql(predicate, context));
}

static Node *
user_key(Relation index, int keyno, List *expressions, ListCell **expression)
{
	AttrNumber	attnum = index->rd_index->indkey.values[keyno];
	Oid			relid = index->rd_index->indrelid;
	Bitmapset  *attnos = NULL;
	Node	   *code;

	if (attnum != 0)
	{
		Oid			type;
		int32		typmod;
		Oid			collation;

		if (strcmp(get_attname(relid, attnum, false), "rb_branch") == 0)
			return NULL;
		get_atttypetypmodcoll(relid, attnum, &type, &typmod, &collation);
		return (Node *) makeVar(1, attnum, type, typmod, collation, 0);
	}
	code = without_domains(lfirst(*expression), NULL);
	*expression = lnext(expressions, *expression);
	pull_varattnos(code, 1, &attnos);
	if (bms_is_member(get_attnum(relid, "rb_branch") - FirstLowInvalidHeapAttributeNumber, attnos))
		return NULL;
	return code;
}

bool
rowbranch_index_is_partial(Oid index)
{
	HeapTuple	tuple = SearchSysCache1(INDEXRELID, ObjectIdGetDatum(index));
	bool		is_partial;

	if (!HeapTupleIsValid(tuple))
		elog(ERROR, "cache lookup failed for index %u", index);
	is_partial = user_predicate(tuple, ((Form_pg_index) GETSTRUCT(tuple))->indrelid) != NIL;
	ReleaseSysCache(tuple);
	return is_partial;
}

bool
rowbranch_index_is_deferred_unique(Relation index)
{
	Form_pg_index form = index->rd_index;
	Oid			argtypes[1] = {OIDOID};
	Datum		args[1];
	AttrNumber	branch;

	if (form->indisunique || form->indisexclusion || form->indnkeyatts < 2 || RelationGetForm(index)->relnamespace != storage_schema())
		return false;
	branch = get_attnum(form->indrelid, "rb_branch");
	if (branch == InvalidAttrNumber || form->indkey.values[0] != branch)
		return false;
	args[0] = ObjectIdGetDatum(RelationGetRelid(index));
	return DatumGetChar(rowbranch_bookkeeping("SELECT rowbranch.index_deferral($1)", 1, argtypes, args)) != 'n';
}

List *
rowbranch_index_user_conjuncts(Relation index)
{
	List	   *kept = NIL;

	foreach_ptr(Node, clause, RelationGetIndexPredicate(index))
	{
		if (!is_dead_filter(clause, index->rd_index->indrelid))
			kept = lappend(kept, clause);
	}
	return kept;
}

static Oid
view_of(Oid data)
{
	Oid			argtypes[1] = {OIDOID};
	Datum		args[1];

	args[0] = ObjectIdGetDatum(data);
	return DatumGetObjectId(rowbranch_bookkeeping("SELECT rowbranch.view_of($1)", 1, argtypes, args));
}

static void
check_create_owner(const RangeVar *relation, Oid relid, Oid oldrelid, void *arg)
{
	if (OidIsValid(relid) && !object_ownercheck(RelationRelationId, relid, GetUserId()))
		aclcheck_error(ACLCHECK_NOT_OWNER, OBJECT_TABLE, relation->relname);
}

static void
check_schema_create(Oid view)
{
	Oid			schema = get_rel_namespace(view);
	AclResult	aclresult = object_aclcheck(NamespaceRelationId, schema, GetUserId(), ACL_CREATE);

	if (aclresult != ACLCHECK_OK)
		aclcheck_error(aclresult, OBJECT_SCHEMA, get_namespace_name(schema));
}

static void
validate_concurrently(Oid view, Oid data, const char *storage)
{
	Oid			index;
	LOCKTAG    *view_tag;
	LOCKTAG    *data_tag;
	Oid			argtypes[2] = {REGCLASSOID, REGCLASSOID};
	Datum		args[2];

	CommandCounterIncrement();
	index = get_relname_relid(storage, storage_schema());
	PushActiveSnapshot(GetTransactionSnapshot());
	index_set_state_flags(index, INDEX_DROP_CLEAR_VALID);
	CommandCounterIncrement();
	after_change(view, InvalidOid);
	PopActiveSnapshot();
	CommitTransactionCommand();
	StartTransactionCommand();
	view_tag = palloc(sizeof(LOCKTAG));
	data_tag = palloc(sizeof(LOCKTAG));
	SET_LOCKTAG_RELATION(*view_tag, MyDatabaseId, view);
	SET_LOCKTAG_RELATION(*data_tag, MyDatabaseId, data);
	WaitForLockersMultiple(list_make2(view_tag, data_tag), ShareLock, false);
	PushActiveSnapshot(GetTransactionSnapshot());
	args[0] = ObjectIdGetDatum(view);
	args[1] = ObjectIdGetDatum(index);
	rowbranch_bookkeeping_as_owner(view, "SELECT rowbranch.index_duplicates($1, $2)", 2, argtypes, args);
	index_set_state_flags(index, INDEX_CREATE_SET_VALID);
	CacheInvalidateRelcacheByRelid(data);
	PopActiveSnapshot();
}

static Oid
index_for_constraint(Oid view, const char *name)
{
	Oid			schema = get_rel_namespace(view);
	Oid			data = rowbranch_data_of(view);
	Oid			index = index_named(schema, name);
	Relation	rel;
	Form_pg_index form;

	if (!OidIsValid(index))
		index = get_relname_relid(name, schema);
	if (!OidIsValid(index))
		ereport(ERROR,
				(errcode(ERRCODE_UNDEFINED_OBJECT),
				 errmsg("index \"%s\" does not exist", name)));
	rel = index_open(index, AccessShareLock);
	form = rel->rd_index;
	if (form->indisprimary || OidIsValid(get_index_constraint(index)) ||
		(form->indrelid == data && rowbranch_constraint_index(data, user_index_name(index)) == index))
		ereport(ERROR,
				(errcode(ERRCODE_OBJECT_NOT_IN_PREREQUISITE_STATE),
				 errmsg("index \"%s\" is already associated with a constraint", name)));
	if (form->indrelid != data)
		ereport(ERROR,
				(errcode(ERRCODE_OBJECT_NOT_IN_PREREQUISITE_STATE),
				 errmsg("index \"%s\" does not belong to table \"%s\"", name, get_rel_name(view))));
	if (!form->indisvalid)
		ereport(ERROR,
				(errcode(ERRCODE_OBJECT_NOT_IN_PREREQUISITE_STATE),
				 errmsg("index \"%s\" is not valid", name)));
	if (!form->indisunique)
		ereport(ERROR,
				(errcode(ERRCODE_WRONG_OBJECT_TYPE),
				 errmsg("\"%s\" is not a unique index", name),
				 errdetail("Cannot create a primary key or unique constraint using such an index.")));
	if (RelationGetIndexExpressions(rel) != NIL)
		ereport(ERROR,
				(errcode(ERRCODE_WRONG_OBJECT_TYPE),
				 errmsg("index \"%s\" contains expressions", name),
				 errdetail("Cannot create a primary key or unique constraint using such an index.")));
	if (rowbranch_index_is_partial(index))
		ereport(ERROR,
				(errcode(ERRCODE_WRONG_OBJECT_TYPE),
				 errmsg("\"%s\" is a partial index", name),
				 errdetail("Cannot create a primary key or unique constraint using such an index.")));
	if (!form->indimmediate)
		ereport(ERROR,
				(errcode(ERRCODE_WRONG_OBJECT_TYPE),
				 errmsg("\"%s\" is a deferrable index", name),
				 errdetail("Cannot create a non-deferrable constraint using a deferrable index.")));
	if (rel->rd_rel->relam != BTREE_AM_OID)
		ereport(ERROR,
				(errcode(ERRCODE_WRONG_OBJECT_TYPE),
				 errmsg("index \"%s\" is not a btree", name)));
	check_default_sorting(rel, name);
	index_close(rel, NoLock);
	return index;
}

static void
check_default_sorting(Relation index, const char *name)
{
	Oid			relid = index->rd_index->indrelid;
	oidvector  *indclass = (oidvector *) DatumGetPointer(SysCacheGetAttrNotNull(INDEXRELID, index->rd_indextuple,
																			   Anum_pg_index_indclass));

	for (int keyno = 1; keyno < index->rd_index->indnkeyatts; keyno++)
	{
		Oid			type;
		int32		typmod;
		Oid			collation;

		get_atttypetypmodcoll(relid, index->rd_index->indkey.values[keyno], &type, &typmod, &collation);
		if (indclass->values[keyno] != GetDefaultOpClass(type, index->rd_rel->relam) ||
			collation != index->rd_indcollation[keyno] ||
			get_attoptions(RelationGetRelid(index), keyno + 1) != (Datum) 0 ||
			index->rd_indoption[keyno] != 0)
			ereport(ERROR,
					(errcode(ERRCODE_WRONG_OBJECT_TYPE),
					 errmsg("index \"%s\" column number %d does not have default sorting behavior", name, keyno),
					 errdetail("Cannot create a primary key or unique constraint using such an index.")));
	}
}

static void
check_index_columns(Oid view, IndexStmt *stmt)
{
	foreach_node(IndexElem, elem, list_concat_copy(stmt->indexParams, stmt->indexIncludingParams))
	{
		if (elem->name != NULL && get_attnum(view, elem->name) == InvalidAttrNumber)
			ereport(ERROR,
					(errcode(ERRCODE_UNDEFINED_COLUMN),
					 errmsg("column \"%s\" does not exist", elem->name)));
	}
}

static bool
is_plain_unique(IndexStmt *stmt)
{
	foreach_node(IndexElem, elem, stmt->indexParams)
	{
		if (elem->expr != NULL)
			return false;
	}
	return stmt->whereClause == NULL;
}

static char *
choose_index_name(Oid view, IndexStmt *stmt)
{
	char	   *columns = NULL;
	char		label[NAMEDATALEN];

	foreach_node(IndexElem, elem, stmt->indexParams)
	{
		const char *part = elem->indexcolname ? elem->indexcolname : elem->name ? elem->name : "expr";

		columns = columns == NULL ? pstrdup(part) : psprintf("%s_%s", columns, part);
	}
	strlcpy(label, stmt->unique ? "key" : "idx", sizeof(label));
	for (int pass = 1;; pass++)
	{
		char	   *candidate = makeObjectName(get_rel_name(view), columns, label);

		if (!rowbranch_is_index_name_taken(get_rel_namespace(view), candidate))
			return candidate;
		snprintf(label, sizeof(label), "%s%d", stmt->unique ? "key" : "idx", pass);
	}
}

bool
rowbranch_is_index_name_taken(Oid schema, const char *name)
{
	return OidIsValid(get_relname_relid(name, schema)) || OidIsValid(index_named(schema, name));
}

char *
rowbranch_free_storage_name(const char *name)
{
	Oid			argtypes[2] = {NAMEOID, OIDOID};
	Datum		args[2];

	args[0] = DirectFunctionCall1(namein, CStringGetDatum(name));
	args[1] = ObjectIdGetDatum(storage_schema());
	return pstrdup(NameStr(*DatumGetName(rowbranch_bookkeeping("SELECT rowbranch.free_name($1, $2)", 2, argtypes, args))));
}

static void
check_layer_duplicates(Oid view, IndexStmt *stmt, const char *name)
{
	Oid			argtypes[4] = {REGCLASSOID, NAMEOID, TEXTARRAYOID, BOOLOID};
	Datum		args[4];
	Datum	   *names = palloc(sizeof(Datum) * list_length(stmt->indexParams));
	int			nnames = 0;

	foreach_node(IndexElem, elem, stmt->indexParams)
		names[nnames++] = CStringGetTextDatum(elem->name);
	args[0] = ObjectIdGetDatum(view);
	args[1] = DirectFunctionCall1(namein, CStringGetDatum(name));
	args[2] = PointerGetDatum(construct_array_builtin(names, nnames, TEXTOID));
	args[3] = BoolGetDatum(stmt->nulls_not_distinct);
	rowbranch_bookkeeping("SELECT rowbranch.layer_duplicates($1, $2, $3, $4)", 4, argtypes, args);
}

static void
make_per_branch(IndexStmt *stmt)
{
	IndexElem  *branch = makeNode(IndexElem);
	ColumnRef  *dead = makeNode(ColumnRef);
	Node	   *where = stmt->whereClause;

	branch->name = "rb_branch";
	branch->ordering = SORTBY_DEFAULT;
	branch->nulls_ordering = SORTBY_NULLS_DEFAULT;
	stmt->indexParams = lcons(branch, stmt->indexParams);
	dead->fields = list_make1(makeString("rb_dead"));
	dead->location = -1;
	stmt->whereClause = (Node *) makeBoolExpr(NOT_EXPR, list_make1(dead), -1);
	if (where != NULL)
		stmt->whereClause = (Node *) makeBoolExpr(AND_EXPR, list_make2(stmt->whereClause, where), -1);
}

static Oid
branched_index(List *name)
{
	return rowbranch_named_index(makeRangeVarFromNameList(name));
}

Oid
rowbranch_named_index(const RangeVar *relation)
{
	List	   *schemas;

	if (!OidIsValid(storage_schema()))
		return InvalidOid;
	if (relation->schemaname != NULL)
		schemas = list_make1_oid(get_namespace_oid(relation->schemaname, true));
	else
		schemas = fetch_search_path(false);
	foreach_oid(schema, schemas)
	{
		Oid			index;

		if (!OidIsValid(schema) || OidIsValid(get_relname_relid(relation->relname, schema)))
			return InvalidOid;
		index = index_named(schema, relation->relname);
		if (OidIsValid(index))
			return index;
	}
	return InvalidOid;
}

static Oid
index_named(Oid schema, const char *name)
{
	Oid			argtypes[2] = {OIDOID, NAMEOID};
	Datum		args[2];

	if (!OidIsValid(storage_schema()))
		return InvalidOid;
	args[0] = ObjectIdGetDatum(schema);
	args[1] = DirectFunctionCall1(namein, CStringGetDatum(name));
	return DatumGetObjectId(rowbranch_bookkeeping("SELECT rowbranch.index_named($1, $2)", 2, argtypes, args));
}

static char *
user_index_name(Oid index)
{
	Oid			argtypes[1] = {OIDOID};
	Datum		args[1];

	args[0] = ObjectIdGetDatum(index);
	return pstrdup(NameStr(*DatumGetName(rowbranch_bookkeeping("SELECT rowbranch.user_index_name($1)", 1, argtypes, args))));
}

static void
name_index(const char *storage, const char *name, bool is_constraint, char deferral)
{
	Oid			argtypes[4] = {NAMEOID, NAMEOID, BOOLOID, CHAROID};
	Datum		args[4];

	args[0] = DirectFunctionCall1(namein, CStringGetDatum(storage));
	args[1] = DirectFunctionCall1(namein, CStringGetDatum(name));
	args[2] = BoolGetDatum(is_constraint);
	args[3] = CharGetDatum(deferral);
	rowbranch_bookkeeping("SELECT rowbranch.name_index($1, $2, $3, $4)", 4, argtypes, args);
}

static void
lock_named_index(Oid index, LOCKMODE lockmode, const char *name)
{
	LockRelationOid(index, lockmode);
	if (!SearchSysCacheExists1(RELOID, ObjectIdGetDatum(index)))
		ereport(ERROR,
				(errcode(ERRCODE_UNDEFINED_TABLE),
				 errmsg("relation \"%s\" does not exist", name)));
}

static void
statistics_column(Oid index, AlterTableCmd *cmd, const char *name)
{
	HeapTuple	tuple;
	Form_pg_index form;
	int			hidden;
	int			natts;
	AttrNumber	attnum;

	if (cmd->def != NULL && intVal(cmd->def) < -1)
		return;
	tuple = SearchSysCache1(INDEXRELID, ObjectIdGetDatum(index));
	if (!HeapTupleIsValid(tuple))
		elog(ERROR, "cache lookup failed for index %u", index);
	form = (Form_pg_index) GETSTRUCT(tuple);
	hidden = form->indkey.values[0] == get_attnum(form->indrelid, "rb_branch") ? 1 : 0;
	natts = form->indnatts;
	ReleaseSysCache(tuple);
	attnum = cmd->name != NULL ? get_attnum(index, cmd->name) : cmd->num + hidden;
	if (attnum <= hidden || attnum > natts)
	{
		if (cmd->name != NULL)
			ereport(ERROR,
					(errcode(ERRCODE_UNDEFINED_COLUMN),
					 errmsg("column \"%s\" of relation \"%s\" does not exist", cmd->name, name)));
		ereport(ERROR,
				(errcode(ERRCODE_UNDEFINED_COLUMN),
				 errmsg("column number %d of relation \"%s\" does not exist", cmd->num, name)));
	}
	if (cmd->name == NULL)
		cmd->num = attnum;
}

static void
plain_unique_drops(DropStmt *stmt, List *names)
{
	LOCKMODE	lockmode = stmt->concurrent ? ShareUpdateExclusiveLock : AccessExclusiveLock;

	foreach_node(List, name, names)
	{
		Oid			index = RangeVarGetRelid(makeRangeVarFromNameList(name), NoLock, true);
		Oid			table;

		if (!OidIsValid(index) || get_rel_relkind(index) != RELKIND_INDEX || OidIsValid(get_index_constraint(index)))
			continue;
		table = IndexGetRelation(index, false);
		if (get_rel_relkind(table) != RELKIND_RELATION ||
			(!object_ownercheck(RelationRelationId, index, GetUserId()) &&
			 !object_ownercheck(NamespaceRelationId, get_rel_namespace(index), GetUserId())))
			continue;
		LockRelationOid(table, lockmode);
		rowbranch_drop_unique_keys(index, psprintf("index %s", get_rel_name(index)), stmt->behavior == DROP_CASCADE);
	}
}

static void
check_concurrent_drop(DropStmt *stmt, bool is_top_level)
{
	PreventInTransactionBlock(is_top_level, "DROP INDEX CONCURRENTLY");
	if (list_length(stmt->objects) != 1)
		ereport(ERROR,
				(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
				 errmsg("DROP INDEX CONCURRENTLY does not support dropping multiple objects")));
	if (stmt->behavior == DROP_CASCADE)
		ereport(ERROR,
				(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
				 errmsg("DROP INDEX CONCURRENTLY does not support CASCADE")));
}

static void
check_drop_index(Oid index, Oid view, const char *name)
{
	HeapTuple	tuple;
	bool		is_primary;

	if (!object_ownercheck(RelationRelationId, index, GetUserId()) &&
		!object_ownercheck(NamespaceRelationId, get_rel_namespace(view), GetUserId()))
		aclcheck_error(ACLCHECK_NOT_OWNER, OBJECT_INDEX, name);
	tuple = SearchSysCache1(INDEXRELID, ObjectIdGetDatum(index));
	if (!HeapTupleIsValid(tuple))
		elog(ERROR, "cache lookup failed for index %u", index);
	is_primary = ((Form_pg_index) GETSTRUCT(tuple))->indisprimary;
	ReleaseSysCache(tuple);
	if (is_primary || rowbranch_constraint_index(IndexGetRelation(index, false), name) == index)
		ereport(ERROR,
				(errcode(ERRCODE_DEPENDENT_OBJECTS_STILL_EXIST),
				 errmsg("cannot drop index %s because constraint %s on table %s requires it", name, name, get_rel_name(view)),
				 errhint("You can drop constraint %s on table %s instead.", name, get_rel_name(view))));
}

static void
after_change(Oid view, Oid index)
{
	Oid			argtypes[2] = {REGCLASSOID, REGCLASSOID};
	Datum		args[2];

	args[0] = ObjectIdGetDatum(view);
	args[1] = ObjectIdGetDatum(index);
	if (OidIsValid(index))
		rowbranch_bookkeeping_as_owner(view, "SELECT rowbranch.index_created($1, $2)", 2, argtypes, args);
	else
		rowbranch_bookkeeping("SELECT rowbranch.rebuild($1)", 1, argtypes, args);
	CommandCounterIncrement();
}

void
rowbranch_bookkeeping_as_owner(Oid view, const char *sql, int nargs, Oid *argtypes, Datum *args)
{
	HeapTuple	tuple = SearchSysCache1(RELOID, ObjectIdGetDatum(view));
	Oid			owner;

	if (!HeapTupleIsValid(tuple))
		elog(ERROR, "cache lookup failed for relation %u", view);
	owner = ((Form_pg_class) GETSTRUCT(tuple))->relowner;
	ReleaseSysCache(tuple);
	rowbranch_table_code_begin(owner);
	PG_TRY();
	{
		rowbranch_bookkeeping(sql, nargs, argtypes, args);
	}
	PG_FINALLY();
	{
		rowbranch_table_code_end();
	}
	PG_END_TRY();
}

static bool
is_deferred_index(Oid index)
{
	Relation	opened = index_open(index, AccessShareLock);
	bool		is_deferred = opened->rd_index->indisexclusion ? !opened->rd_index->indimmediate :
		rowbranch_index_is_deferred_unique(opened);

	index_close(opened, AccessShareLock);
	return is_deferred;
}

static bool
is_unique_index(Oid index)
{
	HeapTuple	tuple = SearchSysCache1(INDEXRELID, ObjectIdGetDatum(index));
	bool		is_unique;

	if (!HeapTupleIsValid(tuple))
		elog(ERROR, "cache lookup failed for index %u", index);
	is_unique = ((Form_pg_index) GETSTRUCT(tuple))->indisunique;
	ReleaseSysCache(tuple);
	return is_unique;
}

static bool
is_exclusion_index(Oid index)
{
	Relation	opened = index_open(index, AccessShareLock);
	bool		is_exclusion = opened->rd_index->indisexclusion;

	index_close(opened, AccessShareLock);
	return is_exclusion;
}

static Oid
storage_schema(void)
{
	return get_namespace_oid("rowbranch", true);
}

static List *
stored_code(HeapTuple tuple, AttrNumber attribute)
{
	bool		isnull;
	Datum		datum = SysCacheGetAttr(INDEXRELID, tuple, attribute, &isnull);
	Node	   *code;

	if (isnull)
		return NIL;
	code = stringToNode(TextDatumGetCString(datum));
	fix_opfuncids(code);
	if (attribute == Anum_pg_index_indpred)
		return make_ands_implicit((Expr *) code);
	return (List *) code;
}

static List *
user_predicate(HeapTuple tuple, Oid relid)
{
	List	   *kept = NIL;

	foreach_ptr(Node, clause, stored_code(tuple, Anum_pg_index_indpred))
	{
		if (!is_dead_filter(clause, relid))
			kept = lappend(kept, clause);
	}
	return kept;
}

static bool
is_dead_filter(Node *clause, Oid relid)
{
	BoolExpr   *negation = (BoolExpr *) clause;
	Var		   *var;
	char	   *name;

	if (!IsA(clause, BoolExpr) || negation->boolop != NOT_EXPR || !IsA(linitial(negation->args), Var))
		return false;
	var = linitial_node(Var, negation->args);
	name = var->varattno > 0 ? get_attname(relid, var->varattno, true) : NULL;
	return name != NULL && strcmp(name, "rb_dead") == 0;
}

static List *
code_columns(Oid relid, List *expressions, List *predicate)
{
	Bitmapset  *attnos = NULL;
	List	   *names = NIL;
	int			member = -1;

	pull_varattnos((Node *) expressions, 1, &attnos);
	pull_varattnos((Node *) predicate, 1, &attnos);
	while ((member = bms_next_member(attnos, member)) >= 0)
	{
		AttrNumber	attnum = member + FirstLowInvalidHeapAttributeNumber;
		char	   *name = attnum > 0 ? get_attname(relid, attnum, false) : NULL;

		if (name != NULL && strcmp(name, "rb_branch") != 0 && strcmp(name, "rb_seq") != 0 && strcmp(name, "rb_dead") != 0)
			names = lappend(names, makeString(name));
	}
	return names;
}

static Node *
without_domains(Node *node, void *context)
{
	if (node == NULL)
		return NULL;
	if (IsA(node, CoerceToDomain))
		return without_domains((Node *) ((CoerceToDomain *) node)->arg, context);
	return expression_tree_mutator(node, without_domains, context);
}

static char *
predicate_sql(List *predicate, List *context)
{
	StringInfoData sql;

	initStringInfo(&sql);
	foreach_ptr(Node, clause, predicate)
		appendStringInfo(&sql, "%s(%s)", sql.len > 0 ? " AND " : "", deparse_expression(clause, context, true, false));
	return sql.data;
}

static char *
guarded_key(char *key, const char *guard)
{
	if (guard == NULL)
		return key;
	return psprintf("CASE WHEN %s THEN %s END", guard, key);
}

static Oid
equality_operator(Relation index, int keyno)
{
	Oid			type = index->rd_opcintype[keyno];
	Oid			equality = get_opfamily_member(index->rd_opfamily[keyno], type, type, BTEqualStrategyNumber);

	if (!OidIsValid(equality))
		elog(ERROR, "no equality operator for key %d of index \"%s\"", keyno + 1, RelationGetRelationName(index));
	return equality;
}
