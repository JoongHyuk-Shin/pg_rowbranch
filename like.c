#include "postgres.h"

#include "access/attmap.h"
#include "access/genam.h"
#include "access/relation.h"
#include "access/toast_compression.h"
#include "access/xact.h"
#include "catalog/dependency.h"
#include "catalog/namespace.h"
#include "catalog/pg_class.h"
#include "catalog/pg_constraint.h"
#include "catalog/pg_statistic_ext.h"
#include "catalog/pg_type_d.h"
#include "commands/comment.h"
#include "commands/sequence.h"
#include "miscadmin.h"
#include "nodes/makefuncs.h"
#include "nodes/nodeFuncs.h"
#include "parser/parse_utilcmd.h"
#include "rewrite/rewriteManip.h"
#include "storage/lmgr.h"
#include "tcop/dest.h"
#include "tcop/utility.h"
#include "utils/acl.h"
#include "utils/array.h"
#include "utils/builtins.h"
#include "utils/lsyscache.h"
#include "utils/regproc.h"
#include "utils/rel.h"
#include "utils/syscache.h"

#include "alter.h"
#include "constraints.h"
#include "like.h"
#include "upsert.h"

#define STORAGE_ATTNO MaxAttrNumber

typedef struct LikeSource
{
	TableLikeClause *clause;
	Oid			view;
	Oid			data;
	List	   *not_null_names;
} LikeSource;

struct LikeCopy
{
	CreateStmt *stmt;
	List	   *sources;
	bool		expanded;
};

static LikeCopy *creating = NULL;

static bool has_branched_source(CreateStmt *stmt);
static Oid	branched_view(RangeVar *relation, LOCKMODE lockmode);
static bool is_skipped(CreateStmt *stmt);
static bool is_key_statement(AlterTableStmt *stmt, RangeVar *created);
static LikeSource *open_source(TableLikeClause *clause);
static List *source_columns(LikeSource *source);
static Constraint *identity_constraint(Relation view, Relation data, Form_pg_attribute stored);
static bool is_always_identity(Relation view, const char *column);
static Form_pg_attribute stored_attribute(Relation data, const char *name);
static List *not_null_constraints(LikeSource *source);
static RangeVar *created_table(RangeVar *relation, Oid *relid);
static List *source_statements(LikeSource *source, RangeVar *table, Oid relid);
static AttrMap *storage_map(Relation data, Oid relid);
static List *default_commands(bits32 options, Relation view, Relation data, Oid relid, AttrMap *map);
static List *check_commands(bits32 options, Relation view, Relation data, AttrMap *map, RangeVar *table, List **comments);
static List *index_statements(bits32 options, Relation data, RangeVar *table, AttrMap *map);
static bool strip_storage(IndexStmt *stmt);
static bool is_unique_constraint(Oid index);
static List *user_opclass(Oid index);
static char *user_method(Oid index);
static List *comment_statements(LikeSource *source, Relation view, RangeVar *table);
static List *statistics_statements(bits32 options, Relation view, Relation data, RangeVar *table, Oid relid, AttrMap *map);
static CreateStatsStmt *statistics_statement(Oid statistics, Relation view, RangeVar *table, Oid relid, AttrMap *map);
static CommentStmt *comment_statement(ObjectType kind, RangeVar *table, const char *name, char *comment);
static Node *mapped(Node *expression, AttrMap *map, const char *what, const char *name, Relation view);
static bool is_storage_column(const char *name);
static bool has_storage_var(Node *node, void *context);
static void run_statement(Node *stmt, PlannedStmt *pstmt, const char *queryString, ParamListInfo params);

LikeCopy *
rowbranch_like_begin(CreateStmt *stmt)
{
	LikeCopy   *copy;
	List	   *elements = NIL;

	if (!has_branched_source(stmt) || is_skipped(stmt))
		return NULL;
	copy = palloc0(sizeof(LikeCopy));
	copy->stmt = copyObject(stmt);
	foreach_ptr(Node, element, copy->stmt->tableElts)
	{
		LikeSource *source = IsA(element, TableLikeClause) ? open_source((TableLikeClause *) element) : NULL;

		if (source == NULL)
		{
			elements = lappend(elements, element);
			continue;
		}
		elements = list_concat(elements, source_columns(source));
		copy->sources = lappend(copy->sources, source);
	}
	copy->stmt->tableElts = elements;
	return copy;
}

CreateStmt *
rowbranch_like_statement(LikeCopy *copy)
{
	return copy->stmt;
}

LikeCopy *
rowbranch_like_enter(LikeCopy *copy)
{
	LikeCopy   *outer = creating;

	creating = copy;
	return outer;
}

void
rowbranch_like_leave(LikeCopy *outer)
{
	creating = outer;
}

void
rowbranch_like_before_keys(AlterTableStmt *stmt, PlannedStmt *pstmt, const char *queryString, ParamListInfo params)
{
	if (creating != NULL && !creating->expanded && is_key_statement(stmt, creating->stmt->relation))
		rowbranch_like_end(creating, pstmt, queryString, params);
}

void
rowbranch_like_end(LikeCopy *copy, PlannedStmt *pstmt, const char *queryString, ParamListInfo params)
{
	Oid			relid;
	RangeVar   *table;

	if (copy->expanded || copy->sources == NIL)
		return;
	copy->expanded = true;
	CommandCounterIncrement();
	table = created_table(copy->stmt->relation, &relid);
	foreach_ptr(LikeSource, source, copy->sources)
	{
		foreach_ptr(Node, statement, source_statements(source, table, relid))
			run_statement(statement, pstmt, queryString, params);
	}
}

static bool
has_branched_source(CreateStmt *stmt)
{
	foreach_ptr(Node, element, stmt->tableElts)
	{
		if (IsA(element, TableLikeClause) && OidIsValid(branched_view(((TableLikeClause *) element)->relation, NoLock)))
			return true;
	}
	return false;
}

static Oid
branched_view(RangeVar *relation, LOCKMODE lockmode)
{
	Oid			relid = RangeVarGetRelid(relation, lockmode, true);

	if (!OidIsValid(relid) || !OidIsValid(rowbranch_data_of(relid)))
		return InvalidOid;
	return relid;
}

static bool
is_skipped(CreateStmt *stmt)
{
	Oid			namespace;

	if (!stmt->if_not_exists)
		return false;
	namespace = RangeVarGetCreationNamespace(stmt->relation);
	return OidIsValid(get_relname_relid(stmt->relation->relname, namespace));
}

static bool
is_key_statement(AlterTableStmt *stmt, RangeVar *created)
{
	if (stmt->cmds == NIL || strcmp(stmt->relation->relname, created->relname) != 0 ||
		(stmt->relation->schemaname != NULL && created->schemaname != NULL && strcmp(stmt->relation->schemaname, created->schemaname) != 0))
		return false;
	foreach_node(AlterTableCmd, command, stmt->cmds)
	{
		if (command->subtype != AT_AddConstraint || !IsA(command->def, Constraint) ||
			((Constraint *) command->def)->contype != CONSTR_FOREIGN)
			return false;
	}
	return true;
}

static LikeSource *
open_source(TableLikeClause *clause)
{
	Oid			view = branched_view(clause->relation, AccessShareLock);
	LikeSource *source;
	AclResult	aclresult;

	if (!OidIsValid(view))
		return NULL;
	aclresult = pg_class_aclcheck(view, GetUserId(), ACL_SELECT);
	if (aclresult != ACLCHECK_OK)
		aclcheck_error(aclresult, OBJECT_TABLE, get_rel_name(view));
	source = palloc0(sizeof(LikeSource));
	source->clause = clause;
	source->view = view;
	source->data = rowbranch_data_of(view);
	LockRelationOid(source->data, AccessShareLock);
	return source;
}

static List *
source_columns(LikeSource *source)
{
	Relation	view = relation_open(source->view, NoLock);
	Relation	data = relation_open(source->data, NoLock);
	TupleDesc	desc = RelationGetDescr(view);
	bits32		options = source->clause->options;
	List	   *columns = NIL;

	for (int i = 0; i < desc->natts; i++)
	{
		Form_pg_attribute attribute = TupleDescAttr(desc, i);
		Form_pg_attribute stored;
		ColumnDef  *def;

		if (attribute->attisdropped)
			continue;
		stored = stored_attribute(data, NameStr(attribute->attname));
		def = makeColumnDef(NameStr(attribute->attname), attribute->atttypid, attribute->atttypmod, attribute->attcollation);
		if (stored->atthasdef && stored->attgenerated && (options & CREATE_TABLE_LIKE_GENERATED))
			def->generated = stored->attgenerated;
		if (stored->attidentity && (options & CREATE_TABLE_LIKE_IDENTITY))
			def->constraints = list_make1(identity_constraint(view, data, stored));
		def->storage = (options & CREATE_TABLE_LIKE_STORAGE) ? stored->attstorage : 0;
		if ((options & CREATE_TABLE_LIKE_COMPRESSION) && CompressionMethodIsValid(stored->attcompression))
			def->compression = pstrdup(GetCompressionMethodName(stored->attcompression));
		columns = lappend(columns, def);
	}
	relation_close(data, NoLock);
	relation_close(view, NoLock);
	return list_concat(columns, not_null_constraints(source));
}

static Constraint *
identity_constraint(Relation view, Relation data, Form_pg_attribute stored)
{
	Constraint *constraint = makeNode(Constraint);

	constraint->contype = CONSTR_IDENTITY;
	constraint->generated_when = is_always_identity(view, NameStr(stored->attname)) ?
		ATTRIBUTE_IDENTITY_ALWAYS : ATTRIBUTE_IDENTITY_BY_DEFAULT;
	constraint->options = sequence_options(getIdentitySequence(data, stored->attnum, false));
	constraint->location = -1;
	return constraint;
}

static bool
is_always_identity(Relation view, const char *column)
{
	for (int i = 0; view->trigdesc != NULL && i < view->trigdesc->numtriggers; i++)
	{
		Trigger    *trigger = &view->trigdesc->triggers[i];

		if (strcmp(trigger->tgname, "rowbranch_generate") != 0)
			continue;
		for (int arg = 1; arg < trigger->tgnargs; arg++)
		{
			if (strcmp(trigger->tgargs[arg], column) == 0)
				return true;
		}
	}
	return false;
}

static Form_pg_attribute
stored_attribute(Relation data, const char *name)
{
	AttrNumber	attnum = get_attnum(RelationGetRelid(data), name);

	if (attnum <= 0)
		elog(ERROR, "column \"%s\" is missing from storage table \"%s\"", name, RelationGetRelationName(data));
	return TupleDescAttr(RelationGetDescr(data), attnum - 1);
}

static List *
not_null_constraints(LikeSource *source)
{
	char	   *storage_prefix = psprintf("%s_", get_rel_name(source->data));
	List	   *kept = NIL;

	foreach_node(Constraint, constraint, RelationGetNotNullConstraints(source->data, false, true))
	{
		if (is_storage_column(strVal(linitial(constraint->keys))))
			continue;
		if (strncmp(constraint->conname, storage_prefix, strlen(storage_prefix)) == 0)
			constraint->conname = NULL;
		else
			source->not_null_names = lappend(source->not_null_names, makeString(pstrdup(constraint->conname)));
		kept = lappend(kept, constraint);
	}
	return kept;
}

static RangeVar *
created_table(RangeVar *relation, Oid *relid)
{
	Oid			namespace = RangeVarGetCreationNamespace(relation);

	*relid = get_relname_relid(relation->relname, namespace);
	if (!OidIsValid(*relid))
		elog(ERROR, "table \"%s\" made by CREATE TABLE ... LIKE was not found", relation->relname);
	return makeRangeVar(get_namespace_name(namespace), pstrdup(relation->relname), -1);
}

static List *
source_statements(LikeSource *source, RangeVar *table, Oid relid)
{
	Relation	view = relation_open(source->view, NoLock);
	Relation	data = relation_open(source->data, NoLock);
	bits32		options = source->clause->options;
	AttrMap    *map = storage_map(data, relid);
	AlterTableStmt *alter = makeNode(AlterTableStmt);
	List	   *check_comments = NIL;
	List	   *statements = NIL;

	alter->relation = copyObject(table);
	alter->objtype = OBJECT_TABLE;
	alter->cmds = list_concat(default_commands(options, view, data, relid, map),
							  check_commands(options, view, data, map, table, &check_comments));
	if (alter->cmds != NIL)
		statements = lappend(statements, alter);
	statements = list_concat(statements, check_comments);
	statements = list_concat(statements, index_statements(options, data, table, map));
	statements = list_concat(statements, comment_statements(source, view, table));
	statements = list_concat(statements, statistics_statements(options, view, data, table, relid, map));
	relation_close(data, NoLock);
	relation_close(view, NoLock);
	return statements;
}

static AttrMap *
storage_map(Relation data, Oid relid)
{
	TupleDesc	desc = RelationGetDescr(data);
	AttrMap    *map = make_attrmap(desc->natts);

	for (int i = 0; i < desc->natts; i++)
	{
		Form_pg_attribute attribute = TupleDescAttr(desc, i);

		if (attribute->attisdropped)
			continue;
		if (is_storage_column(NameStr(attribute->attname)))
			map->attnums[i] = STORAGE_ATTNO;
		else
			map->attnums[i] = get_attnum(relid, NameStr(attribute->attname));
	}
	return map;
}

static List *
default_commands(bits32 options, Relation view, Relation data, Oid relid, AttrMap *map)
{
	TupleDesc	desc = RelationGetDescr(view);
	List	   *commands = NIL;

	for (int i = 0; i < desc->natts; i++)
	{
		Form_pg_attribute attribute = TupleDescAttr(desc, i);
		Form_pg_attribute stored;
		Node	   *expression = NULL;
		AlterTableCmd *command;

		if (attribute->attisdropped)
			continue;
		stored = stored_attribute(data, NameStr(attribute->attname));
		if (stored->attgenerated && stored->atthasdef && (options & CREATE_TABLE_LIKE_GENERATED))
			expression = TupleDescGetDefault(RelationGetDescr(data), stored->attnum);
		else if (!stored->attgenerated && !stored->attidentity && attribute->atthasdef && (options & CREATE_TABLE_LIKE_DEFAULTS))
			expression = TupleDescGetDefault(desc, attribute->attnum);
		if (expression == NULL)
			continue;
		command = makeNode(AlterTableCmd);
		command->subtype = AT_CookedColumnDefault;
		command->num = get_attnum(relid, NameStr(attribute->attname));
		command->def = mapped(expression, map, "Generation expression for column", NameStr(attribute->attname), view);
		commands = lappend(commands, command);
	}
	return commands;
}

static List *
check_commands(bits32 options, Relation view, Relation data, AttrMap *map, RangeVar *table, List **comments)
{
	TupleConstr *constr = RelationGetDescr(data)->constr;
	List	   *commands = NIL;

	if (!(options & CREATE_TABLE_LIKE_CONSTRAINTS) || constr == NULL)
		return NIL;
	for (int i = 0; i < constr->num_check; i++)
	{
		ConstrCheck *check = &constr->check[i];
		Node	   *expression = mapped(rowbranch_check_without_dead(RelationGetRelid(data), stringToNode(check->ccbin)), map, "Constraint",
									check->ccname, view);
		Constraint *constraint;
		AlterTableCmd *command;
		char	   *comment;

		if (has_storage_var(expression, NULL))
			continue;
		constraint = makeNode(Constraint);
		constraint->contype = CONSTR_CHECK;
		constraint->conname = pstrdup(check->ccname);
		constraint->location = -1;
		constraint->is_enforced = check->ccenforced;
		constraint->initially_valid = check->ccenforced;
		constraint->is_no_inherit = check->ccnoinherit;
		constraint->cooked_expr = nodeToString(expression);
		constraint->skip_validation = true;
		command = makeNode(AlterTableCmd);
		command->subtype = AT_AddConstraint;
		command->def = (Node *) constraint;
		commands = lappend(commands, command);
		comment = (options & CREATE_TABLE_LIKE_COMMENTS) ?
			GetComment(get_relation_constraint_oid(RelationGetRelid(data), check->ccname, false), ConstraintRelationId, 0) : NULL;
		if (comment != NULL)
			*comments = lappend(*comments, comment_statement(OBJECT_TABCONSTRAINT, table, check->ccname, comment));
	}
	return commands;
}

static List *
index_statements(bits32 options, Relation data, RangeVar *table, AttrMap *map)
{
	List	   *statements = NIL;

	if (!(options & CREATE_TABLE_LIKE_INDEXES) || !data->rd_rel->relhasindex)
		return NIL;
	foreach_oid(index_oid, RelationGetIndexList(data))
	{
		Relation	index = index_open(index_oid, AccessShareLock);
		IndexStmt  *stmt = generateClonedIndexStmt(copyObject(table), index, map, NULL);
		char	   *method = user_method(index_oid);

		index_close(index, AccessShareLock);
		if (!strip_storage(stmt))
			continue;
		if (method != NULL)
			stmt->accessMethod = method;
		if (method != NULL && strcmp(method, "spgist") == 0)
			linitial_node(IndexElem, stmt->indexParams)->opclass = user_opclass(index_oid);
		if (stmt->unique && !stmt->primary && !stmt->isconstraint)
			stmt->isconstraint = is_unique_constraint(index_oid);
		if (options & CREATE_TABLE_LIKE_COMMENTS)
			stmt->idxcomment = GetComment(index_oid, RelationRelationId, 0);
		statements = lappend(statements, stmt);
	}
	return statements;
}

static bool
strip_storage(IndexStmt *stmt)
{
	List	   *params = NIL;
	List	   *operators = NIL;
	List	   *predicate = NIL;
	int			position = 0;

	foreach_node(IndexElem, param, stmt->indexParams)
	{
		bool		is_storage = param->expr != NULL ? has_storage_var(param->expr, NULL) : is_storage_column(param->name);

		if (!is_storage)
		{
			params = lappend(params, param);
			if (stmt->excludeOpNames != NIL)
				operators = lappend(operators, list_nth(stmt->excludeOpNames, position));
		}
		position++;
	}
	if (stmt->whereClause != NULL)
	{
		foreach_ptr(Node, clause, make_ands_implicit((Expr *) stmt->whereClause))
		{
			if (!has_storage_var(clause, NULL))
				predicate = lappend(predicate, clause);
		}
	}
	stmt->indexParams = params;
	stmt->excludeOpNames = operators;
	stmt->whereClause = predicate != NIL ? (Node *) make_ands_explicit(predicate) : NULL;
	return params != NIL;
}

static bool
is_unique_constraint(Oid index)
{
	Oid			argtypes[1] = {OIDOID};
	Datum		args[1];

	args[0] = ObjectIdGetDatum(index);
	return DatumGetBool(rowbranch_bookkeeping("SELECT EXISTS (SELECT 1 FROM rowbranch.index_names m JOIN pg_class c ON c.relname = m.storage_name "
											  "AND c.relnamespace = 'rowbranch'::regnamespace WHERE c.oid = $1 AND m.is_constraint)",
											  1, argtypes, args));
}

static List *
user_opclass(Oid index)
{
	Oid			argtypes[1] = {OIDOID};
	Datum		args[1];
	char	   *opclass;

	args[0] = ObjectIdGetDatum(index);
	opclass = TextDatumGetCString(rowbranch_bookkeeping("SELECT coalesce((SELECT m.opclass FROM rowbranch.index_names m JOIN pg_class c "
														"ON c.relname = m.storage_name AND c.relnamespace = 'rowbranch'::regnamespace "
														"WHERE c.oid = $1), '')", 1, argtypes, args));
	return opclass[0] != '\0' ? stringToQualifiedNameList(opclass, NULL) : NIL;
}

static char *
user_method(Oid index)
{
	Oid			argtypes[1] = {OIDOID};
	Datum		args[1];
	char	   *method;

	args[0] = ObjectIdGetDatum(index);
	method = TextDatumGetCString(rowbranch_bookkeeping("SELECT coalesce((SELECT m.method::text FROM rowbranch.index_names m JOIN pg_class c "
													   "ON c.relname = m.storage_name AND c.relnamespace = 'rowbranch'::regnamespace "
													   "WHERE c.oid = $1), '')", 1, argtypes, args));
	return method[0] != '\0' ? method : NULL;
}

static List *
comment_statements(LikeSource *source, Relation view, RangeVar *table)
{
	TupleDesc	desc = RelationGetDescr(view);
	List	   *statements = NIL;

	if (!(source->clause->options & CREATE_TABLE_LIKE_COMMENTS))
		return NIL;
	for (int i = 0; i < desc->natts; i++)
	{
		Form_pg_attribute attribute = TupleDescAttr(desc, i);
		char	   *comment;

		if (attribute->attisdropped)
			continue;
		comment = GetComment(RelationGetRelid(view), RelationRelationId, attribute->attnum);
		if (comment != NULL)
			statements = lappend(statements, comment_statement(OBJECT_COLUMN, table, NameStr(attribute->attname), comment));
	}
	foreach_node(String, name, source->not_null_names)
	{
		char	   *comment = GetComment(get_relation_constraint_oid(source->data, strVal(name), false), ConstraintRelationId, 0);

		if (comment != NULL)
			statements = lappend(statements, comment_statement(OBJECT_TABCONSTRAINT, table, strVal(name), comment));
	}
	return statements;
}

static List *
statistics_statements(bits32 options, Relation view, Relation data, RangeVar *table, Oid relid, AttrMap *map)
{
	List	   *statements = NIL;

	if (!(options & CREATE_TABLE_LIKE_STATISTICS))
		return NIL;
	foreach_oid(statistics, RelationGetStatExtList(data))
	{
		CreateStatsStmt *stmt = statistics_statement(statistics, view, table, relid, map);

		if (options & CREATE_TABLE_LIKE_COMMENTS)
			stmt->stxcomment = GetComment(statistics, StatisticExtRelationId, 0);
		statements = lappend(statements, stmt);
	}
	return statements;
}

static CreateStatsStmt *
statistics_statement(Oid statistics, Relation view, RangeVar *table, Oid relid, AttrMap *map)
{
	HeapTuple	tuple = SearchSysCache1(STATEXTOID, ObjectIdGetDatum(statistics));
	Form_pg_statistic_ext form;
	CreateStatsStmt *stmt = makeNode(CreateStatsStmt);
	ArrayType  *kinds;
	char	   *kind;
	Datum		expressions;
	bool		isnull;

	if (!HeapTupleIsValid(tuple))
		elog(ERROR, "cache lookup failed for statistics object %u", statistics);
	form = (Form_pg_statistic_ext) GETSTRUCT(tuple);
	kinds = DatumGetArrayTypeP(SysCacheGetAttrNotNull(STATEXTOID, tuple, Anum_pg_statistic_ext_stxkind));
	kind = (char *) ARR_DATA_PTR(kinds);
	for (int i = 0; i < ARR_DIMS(kinds)[0]; i++)
	{
		if (kind[i] == STATS_EXT_NDISTINCT)
			stmt->stat_types = lappend(stmt->stat_types, makeString("ndistinct"));
		else if (kind[i] == STATS_EXT_DEPENDENCIES)
			stmt->stat_types = lappend(stmt->stat_types, makeString("dependencies"));
		else if (kind[i] == STATS_EXT_MCV)
			stmt->stat_types = lappend(stmt->stat_types, makeString("mcv"));
	}
	for (int i = 0; i < form->stxkeys.dim1; i++)
	{
		StatsElem  *element = makeNode(StatsElem);

		element->name = get_attname(relid, map->attnums[form->stxkeys.values[i] - 1], false);
		stmt->exprs = lappend(stmt->exprs, element);
	}
	expressions = SysCacheGetAttr(STATEXTOID, tuple, Anum_pg_statistic_ext_stxexprs, &isnull);
	if (!isnull)
	{
		foreach_ptr(Node, expression, (List *) stringToNode(TextDatumGetCString(expressions)))
		{
			StatsElem  *element = makeNode(StatsElem);

			element->expr = mapped(expression, map, "Statistics object", NameStr(form->stxname), view);
			stmt->exprs = lappend(stmt->exprs, element);
		}
	}
	ReleaseSysCache(tuple);
	stmt->relations = list_make1(copyObject(table));
	stmt->transformed = true;
	return stmt;
}

static CommentStmt *
comment_statement(ObjectType kind, RangeVar *table, const char *name, char *comment)
{
	CommentStmt *stmt = makeNode(CommentStmt);

	stmt->objtype = kind;
	stmt->object = (Node *) list_make3(makeString(table->schemaname), makeString(table->relname), makeString(pstrdup(name)));
	stmt->comment = comment;
	return stmt;
}

static Node *
mapped(Node *expression, AttrMap *map, const char *what, const char *name, Relation view)
{
	bool		found_whole_row;
	Node	   *result = map_variable_attnos(expression, 1, 0, map, InvalidOid, &found_whole_row);

	if (found_whole_row)
		ereport(ERROR,
				(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
				 errmsg("cannot convert whole-row table reference"),
				 errdetail("%s \"%s\" contains a whole-row reference to table \"%s\".", what, name, RelationGetRelationName(view))));
	return result;
}

static bool
is_storage_column(const char *name)
{
	return strcmp(name, "rb_branch") == 0 || strcmp(name, "rb_seq") == 0 || strcmp(name, "rb_dead") == 0;
}

static bool
has_storage_var(Node *node, void *context)
{
	if (node == NULL)
		return false;
	if (IsA(node, Var))
		return ((Var *) node)->varattno == STORAGE_ATTNO;
	return expression_tree_walker(node, has_storage_var, context);
}

static void
run_statement(Node *stmt, PlannedStmt *pstmt, const char *queryString, ParamListInfo params)
{
	PlannedStmt *wrapper = makeNode(PlannedStmt);

	wrapper->commandType = CMD_UTILITY;
	wrapper->canSetTag = false;
	wrapper->utilityStmt = stmt;
	wrapper->stmt_location = pstmt->stmt_location;
	wrapper->stmt_len = pstmt->stmt_len;
	ProcessUtility(wrapper, queryString, false, PROCESS_UTILITY_SUBCOMMAND, params, NULL, None_Receiver, NULL);
	CommandCounterIncrement();
}
