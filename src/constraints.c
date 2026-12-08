#include "postgres.h"

#include "access/amapi.h"
#include "access/attmap.h"
#include "access/relation.h"
#include "access/reloptions.h"
#include "access/table.h"
#include "access/tableam.h"
#include "catalog/dependency.h"
#include "catalog/index.h"
#include "catalog/namespace.h"
#include "catalog/pg_am_d.h"
#include "catalog/pg_class.h"
#include "commands/comment.h"
#include "catalog/pg_constraint.h"
#include "catalog/pg_namespace_d.h"
#include "catalog/pg_opclass.h"
#include "catalog/pg_tablespace_d.h"
#include "catalog/pg_type_d.h"
#include "commands/defrem.h"
#include "commands/tablecmds.h"
#include "commands/tablespace.h"
#include "executor/executor.h"
#include "fmgr.h"
#include "miscadmin.h"
#include "nodes/makefuncs.h"
#include "nodes/nodeFuncs.h"
#include "optimizer/optimizer.h"
#include "parser/parse_coerce.h"
#include "parser/parse_collate.h"
#include "parser/parse_expr.h"
#include "parser/parse_oper.h"
#include "parser/parse_relation.h"
#include "parser/parse_target.h"
#include "parser/parser.h"
#include "rewrite/rewriteManip.h"
#include "storage/lmgr.h"
#include "tcop/utility.h"
#include "utils/acl.h"
#include "utils/builtins.h"
#include "utils/inval.h"
#include "utils/lsyscache.h"
#include "utils/regproc.h"
#include "utils/rel.h"
#include "utils/ruleutils.h"
#include "utils/snapmgr.h"
#include "utils/syscache.h"

#include "alter.h"
#include "dead_nulls.h"
#include "constraints.h"
#include "deferred.h"
#include "fkeys.h"
#include "indexes.h"
#include "upsert.h"

static bool is_constraint_command(AlterTableCmd *cmd);
static Oid	locked_target(AlterTableStmt *stmt);
static LOCKMODE constraint_lock_level(AlterTableCmd *cmd);
static void check_owner(Oid view);
static void check_schema_create(Oid view);
static void refuse(Oid view, const char *what);
static void alter_constraint(Oid view, ATAlterConstraint *cmdcon);
static char deferral_of(Oid conoid);
static char constraint_kind(Oid view, const char *name);
static void comment_constraint(Oid view, Oid data, const char *name, char kind, const char *comment);
static bool is_user_constraint(Oid view, Oid conoid);
static Oid	named_constraint(Oid view, Oid relid, const char *name);
static bool is_storage_not_null(Oid view, Oid conoid);
static void add_check(Oid view, AlterTableStmt *stmt, AlterTableCmd *cmd, PlannedStmt *pstmt, const char *queryString,
					  ParamListInfo params, QueryEnvironment *queryEnv);
static void add_not_null(Oid view, AlterTableStmt *stmt, AlterTableCmd *cmd, PlannedStmt *pstmt, const char *queryString,
						 ParamListInfo params, QueryEnvironment *queryEnv);
static void add_exclusion(Oid view, AlterTableStmt *stmt, AlterTableCmd *cmd, PlannedStmt *pstmt, const char *queryString,
						  ParamListInfo params, QueryEnvironment *queryEnv);
static bool is_branchable_exclusion(const char *method);
static void check_method_options(Constraint *constraint, const char *method);
static const char *replace_method(Oid view, Oid data, const char *method, Constraint *branched, Oid *user_class);
static Oid	branched_class(Oid opclass, Oid operator);
static Oid	element_type(Oid view, Oid data, IndexElem *element);
static bool names_storage_column(Node *node, void *context);
static char *choose_exclusion_name(Oid view, Constraint *constraint);
static Constraint *branch_template(const char *method);
static Oid	exclusion_named(Oid data, const char *name);
static void drop_exclusion(Oid view, Oid conoid, AlterTableStmt *stmt, AlterTableCmd *cmd, PlannedStmt *pstmt,
						   const char *queryString, ParamListInfo params, QueryEnvironment *queryEnv);
static AttrNumber user_column(Oid view, Oid data, const char *name);
static void drop_base_not_null(AlterTableStmt *stmt, Oid data, const char *column, PlannedStmt *pstmt, const char *queryString,
							   ParamListInfo params, QueryEnvironment *queryEnv);
static Node *not_null_test(Oid data, AttrNumber attnum);
static Node *with_dead(Oid data, Node *expr);
static Constraint *cooked_check(Oid view, Oid relid, Constraint *constraint, Node **expr);
static void check_columns(Oid view, Oid relid, Node *expr);
static char *choose_check_name(Oid view, Oid data, Node *expr);
static IndexStmt *unique_index_of(Oid view, AlterTableStmt *stmt, Constraint *constraint);
static void rename_check(Oid view, Oid data, const char *name, const char *newname);
static bool rename_plain_key(Oid relid, RenameStmt *stmt);
static void rename_exclusion(Oid view, Oid conoid, const char *newname);
static Oid	constraint_arbiter(Oid data, const char *name);
static void drop_constraint(Oid view, AlterTableStmt *stmt, AlterTableCmd *cmd, PlannedStmt *pstmt, const char *queryString,
							ParamListInfo params, QueryEnvironment *queryEnv);
static void validate_constraint(Oid view, AlterTableStmt *stmt, AlterTableCmd *cmd, PlannedStmt *pstmt, const char *queryString,
								ParamListInfo params, QueryEnvironment *queryEnv);
static void check_saved_versions(Oid view, Oid data, const char *name, Node *expr, const char *column);
static AlterTableStmt *storage_stmt(AlterTableStmt *stmt, Oid relid, AlterTableCmd *cmd);

PG_FUNCTION_INFO_V1(rowbranch_check_definition);

Oid
rowbranch_constraint_view(AlterTableStmt *stmt)
{
	bool		has_constraint = false;
	Oid			view;

	foreach_node(AlterTableCmd, cmd, stmt->cmds)
		has_constraint |= is_constraint_command(cmd);
	if (!has_constraint || stmt->relation == NULL)
		return InvalidOid;
	view = locked_target(stmt);
	if (!OidIsValid(view) || !OidIsValid(rowbranch_data_of(view)))
		return InvalidOid;
	if (list_length(stmt->cmds) > 1)
		rowbranch_refuse_mixed(view);
	return view;
}

static Oid
locked_target(AlterTableStmt *stmt)
{
	Oid			relid = RangeVarGetRelid(stmt->relation, NoLock, true);
	const char *tag = CreateCommandName((Node *) stmt);

	if (!OidIsValid(relid) || get_rel_namespace(relid) == get_namespace_oid("rowbranch", true))
		return relid;
	PreventCommandIfReadOnly(tag);
	PreventCommandIfParallelMode(tag);
	PreventCommandDuringRecovery(tag);
	if (get_rel_relkind(relid) != RELKIND_VIEW)
		return AlterTableLookupRelation(stmt, AlterTableGetLockLevel(stmt->cmds));
	if (!object_ownercheck(RelationRelationId, relid, GetUserId()))
		return relid;
	LockRelationOid(relid, constraint_lock_level(linitial_node(AlterTableCmd, stmt->cmds)));
	return RangeVarGetRelid(stmt->relation, NoLock, true);
}

static LOCKMODE
constraint_lock_level(AlterTableCmd *cmd)
{
	return cmd->subtype == AT_ValidateConstraint ? ShareUpdateExclusiveLock : AccessExclusiveLock;
}

IndexStmt *
rowbranch_constraint_run(Oid view, AlterTableStmt *stmt, PlannedStmt *pstmt, const char *queryString,
						 ParamListInfo params, QueryEnvironment *queryEnv)
{
	AlterTableCmd *cmd = linitial_node(AlterTableCmd, stmt->cmds);
	Constraint *constraint;

	PreventCommandIfReadOnly("ALTER TABLE");
	PreventCommandIfParallelMode("ALTER TABLE");
	PreventCommandDuringRecovery("ALTER TABLE");
	check_owner(view);
	LockRelationOid(view, constraint_lock_level(cmd));
	if (cmd->subtype == AT_ValidateConstraint)
	{
		validate_constraint(view, stmt, cmd, pstmt, queryString, params, queryEnv);
		return NULL;
	}
	if (cmd->subtype == AT_AlterConstraint)
	{
		alter_constraint(view, castNode(ATAlterConstraint, cmd->def));
		return NULL;
	}
	if (cmd->subtype == AT_DropConstraint)
	{
		drop_constraint(view, stmt, cmd, pstmt, queryString, params, queryEnv);
		return NULL;
	}
	constraint = castNode(Constraint, cmd->def);
	if (constraint->without_overlaps)
		refuse(view, "add a primary key or unique constraint WITHOUT OVERLAPS");
	if ((constraint->deferrable || constraint->initdeferred) && constraint->contype != CONSTR_FOREIGN &&
		constraint->contype != CONSTR_EXCLUSION && (constraint->contype != CONSTR_UNIQUE || constraint->indexname != NULL))
		refuse(view, "add a deferrable constraint");
	switch (constraint->contype)
	{
		case CONSTR_CHECK:
			add_check(view, stmt, cmd, pstmt, queryString, params, queryEnv);
			return NULL;
		case CONSTR_NOTNULL:
			add_not_null(view, stmt, cmd, pstmt, queryString, params, queryEnv);
			return NULL;
		case CONSTR_UNIQUE:
			return unique_index_of(view, stmt, constraint);
		case CONSTR_PRIMARY:
			refuse(view, "add a primary key");
			break;
		case CONSTR_EXCLUSION:
			add_exclusion(view, stmt, cmd, pstmt, queryString, params, queryEnv);
			return NULL;
		case CONSTR_FOREIGN:
			rowbranch_add_foreign_key(view, constraint);
			return NULL;
		default:
			refuse(view, "add this kind of constraint");
			break;
	}
	return NULL;
}

bool
rowbranch_constraint_rename(RenameStmt *stmt)
{
	Oid			view;
	Oid			data;
	Oid			index;
	Oid			conoid;

	if (stmt->renameType != OBJECT_TABCONSTRAINT || stmt->relation == NULL)
		return false;
	view = RangeVarGetRelid(stmt->relation, NoLock, true);
	if (!OidIsValid(view))
		return false;
	if (!OidIsValid(rowbranch_data_of(view)))
		return rename_plain_key(view, stmt);
	PreventCommandIfReadOnly("ALTER TABLE");
	PreventCommandIfParallelMode("ALTER TABLE");
	PreventCommandDuringRecovery("ALTER TABLE");
	check_owner(view);
	LockRelationOid(view, AccessExclusiveLock);
	data = rowbranch_data_of(view);
	index = constraint_arbiter(data, stmt->subname);
	if (OidIsValid(index))
	{
		rowbranch_check_index_name_free(view, stmt->newname);
		rowbranch_check_constraint_name(view, data, stmt->newname);
		rowbranch_rename_branched_index(view, index, stmt->newname);
		return true;
	}
	conoid = exclusion_named(data, stmt->subname);
	if (OidIsValid(conoid))
	{
		rowbranch_check_index_name_free(view, stmt->newname);
		rowbranch_check_constraint_name(view, data, stmt->newname);
		rename_exclusion(view, conoid, stmt->newname);
		return true;
	}
	if (rowbranch_has_foreign_key(data, stmt->subname))
	{
		rowbranch_check_constraint_name(view, data, stmt->newname);
		rowbranch_rename_foreign_key(view, stmt->subname, stmt->newname);
		return true;
	}
	conoid = get_relation_constraint_oid(data, stmt->subname, true);
	if (OidIsValid(conoid) && get_constraint_type(conoid) == CONSTRAINT_TRIGGER)
	{
		rowbranch_check_constraint_name(view, data, stmt->newname);
		rowbranch_claim_constraint_name(view, data, stmt->newname);
		RenameConstraintById(conoid, stmt->newname);
		rowbranch_rename_deferral(view, stmt->subname, stmt->newname);
		return true;
	}
	if (OidIsValid(conoid) && is_user_constraint(view, conoid))
	{
		rowbranch_check_constraint_name(view, data, stmt->newname);
		rename_check(view, data, stmt->subname, stmt->newname);
		return true;
	}
	ereport(ERROR,
			(errcode(ERRCODE_UNDEFINED_OBJECT),
			 errmsg("constraint \"%s\" for table \"%s\" does not exist", stmt->subname, get_rel_name(view))));
}

bool
rowbranch_comment_on_constraint(CommentStmt *stmt)
{
	List	   *names;
	const char *name;
	Oid			view;
	Oid			data;
	char		kind;

	if (stmt->objtype != OBJECT_TABCONSTRAINT)
		return false;
	names = castNode(List, stmt->object);
	name = strVal(llast(names));
	view = RangeVarGetRelid(makeRangeVarFromNameList(list_copy_head(names, list_length(names) - 1)), NoLock, true);
	if (!OidIsValid(view) || !OidIsValid(rowbranch_data_of(view)))
		return false;
	PreventCommandIfReadOnly("COMMENT");
	PreventCommandIfParallelMode("COMMENT");
	PreventCommandDuringRecovery("COMMENT");
	LockRelationOid(view, ShareUpdateExclusiveLock);
	data = rowbranch_data_of(view);
	kind = constraint_kind(view, name);
	if (kind == '\0')
		ereport(ERROR,
				(errcode(ERRCODE_UNDEFINED_OBJECT),
				 errmsg("constraint \"%s\" for table \"%s\" does not exist", name, get_rel_name(view))));
	if (!object_ownercheck(RelationRelationId, view, GetUserId()))
		aclcheck_error(ACLCHECK_NOT_OWNER, OBJECT_TABCONSTRAINT, get_rel_name(view));
	comment_constraint(view, data, name, kind, stmt->comment);
	return true;
}

void
rowbranch_comment_view_constraint(Oid conoid, Oid data, const char *name)
{
	Oid			argtypes[2] = {OIDOID, NAMEOID};
	Datum		args[2];
	Datum		comment;

	args[0] = ObjectIdGetDatum(data);
	args[1] = DirectFunctionCall1(namein, CStringGetDatum(name));
	comment = rowbranch_bookkeeping("SELECT rowbranch.constraint_comment($1, $2)", 2, argtypes, args);
	if (comment != (Datum) 0)
		CreateComments(conoid, ConstraintRelationId, 0, TextDatumGetCString(comment));
}

void
rowbranch_check_constraint_name(Oid view, Oid data, const char *name)
{
	if (rowbranch_is_constraint_name_used(view, data, name))
		ereport(ERROR,
				(errcode(ERRCODE_DUPLICATE_OBJECT),
				 errmsg("constraint \"%s\" for relation \"%s\" already exists", name, get_rel_name(view))));
}

bool
rowbranch_is_constraint_name_used(Oid view, Oid data, const char *name)
{
	return OidIsValid(named_constraint(view, data, name)) || OidIsValid(constraint_arbiter(data, name)) ||
		rowbranch_has_foreign_key(data, name) || OidIsValid(exclusion_named(data, name));
}

void
rowbranch_claim_constraint_name(Oid view, Oid data, const char *name)
{
	Oid			relids[2] = {data, base_of(data)};

	for (int i = 0; i < lengthof(relids); i++)
	{
		Oid			conoid = get_relation_constraint_oid(relids[i], name, true);
		HeapTuple	tuple;
		char	   *column;

		if (!OidIsValid(conoid) || !is_storage_not_null(view, conoid))
			continue;
		LockRelationOid(relids[i], AccessExclusiveLock);
		tuple = SearchSysCache1(CONSTROID, ObjectIdGetDatum(conoid));
		if (!HeapTupleIsValid(tuple))
			elog(ERROR, "cache lookup failed for constraint %u", conoid);
		column = get_attname(relids[i], extractNotNullColumn(tuple), false);
		ReleaseSysCache(tuple);
		RenameConstraintById(conoid, ChooseConstraintName(get_rel_name(relids[i]), column, "not_null", get_rel_namespace(relids[i]), NIL));
		CacheInvalidateRelcacheByRelid(relids[i]);
		CommandCounterIncrement();
	}
}

static bool
is_constraint_command(AlterTableCmd *cmd)
{
	return cmd->subtype == AT_AddConstraint || cmd->subtype == AT_DropConstraint ||
		cmd->subtype == AT_ValidateConstraint || cmd->subtype == AT_AlterConstraint;
}

static void
check_owner(Oid view)
{
	if (!object_ownercheck(RelationRelationId, view, GetUserId()))
		aclcheck_error(ACLCHECK_NOT_OWNER, OBJECT_TABLE, get_rel_name(view));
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
refuse(Oid view, const char *what)
{
	ereport(ERROR,
			(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
			 errmsg("ALTER TABLE on branched table \"%s\" cannot %s", get_rel_name(view), what)));
}

static void
alter_constraint(Oid view, ATAlterConstraint *cmdcon)
{
	Oid			data = rowbranch_data_of(view);
	char		kind = constraint_kind(view, cmdcon->conname);
	char		deferral;

	if (kind == '\0')
		ereport(ERROR,
				(errcode(ERRCODE_UNDEFINED_OBJECT),
				 errmsg("constraint \"%s\" of relation \"%s\" does not exist", cmdcon->conname, get_rel_name(view))));
	if (cmdcon->alterDeferrability && kind != CONSTRAINT_FOREIGN)
		ereport(ERROR,
				(errcode(ERRCODE_WRONG_OBJECT_TYPE),
				 errmsg("constraint \"%s\" of relation \"%s\" is not a foreign key constraint", cmdcon->conname, get_rel_name(view))));
	if (cmdcon->alterEnforceability && kind != CONSTRAINT_FOREIGN)
		ereport(ERROR,
				(errcode(ERRCODE_WRONG_OBJECT_TYPE),
				 errmsg("cannot alter enforceability of constraint \"%s\" of relation \"%s\"", cmdcon->conname, get_rel_name(view))));
	if (cmdcon->alterInheritability && kind != CONSTRAINT_NOTNULL)
		ereport(ERROR,
				(errcode(ERRCODE_WRONG_OBJECT_TYPE),
				 errmsg("constraint \"%s\" of relation \"%s\" is not a not-null constraint", cmdcon->conname, get_rel_name(view))));
	if (cmdcon->alterEnforceability || cmdcon->alterInheritability)
		refuse(view, "change whether a constraint is enforced or inherited");
	if (!cmdcon->alterDeferrability)
		return;
	deferral = !cmdcon->deferrable ? 'n' : cmdcon->initdeferred ? 'd' : 'i';
	if (rowbranch_has_foreign_key(data, cmdcon->conname))
		rowbranch_defer_foreign_key(view, cmdcon->conname, deferral);
	else if (deferral_of(get_relation_constraint_oid(data, cmdcon->conname, false)) != deferral)
		refuse(view, "change whether a foreign key made before enable() to a table that is not branched is deferrable");
}

static char
deferral_of(Oid conoid)
{
	HeapTuple	tuple = SearchSysCache1(CONSTROID, ObjectIdGetDatum(conoid));
	Form_pg_constraint con;
	char		deferral;

	if (!HeapTupleIsValid(tuple))
		elog(ERROR, "cache lookup failed for constraint %u", conoid);
	con = (Form_pg_constraint) GETSTRUCT(tuple);
	deferral = !con->condeferrable ? 'n' : con->condeferred ? 'd' : 'i';
	ReleaseSysCache(tuple);
	return deferral;
}

static char
constraint_kind(Oid view, const char *name)
{
	Oid			data = rowbranch_data_of(view);
	Oid			conoid;

	if (rowbranch_has_foreign_key(data, name))
		return CONSTRAINT_FOREIGN;
	if (OidIsValid(exclusion_named(data, name)))
		return CONSTRAINT_EXCLUSION;
	if (OidIsValid(constraint_arbiter(data, name)))
		return CONSTRAINT_UNIQUE;
	conoid = get_relation_constraint_oid(data, name, true);
	if (!OidIsValid(conoid) || (get_constraint_type(conoid) != CONSTRAINT_TRIGGER && !is_user_constraint(view, conoid)))
		return '\0';
	return get_constraint_type(conoid);
}

static void
comment_constraint(Oid view, Oid data, const char *name, char kind, const char *comment)
{
	Oid			argtypes[3] = {OIDOID, NAMEOID, TEXTOID};
	Datum		args[3];
	Oid			conoid;

	args[0] = ObjectIdGetDatum(data);
	args[1] = DirectFunctionCall1(namein, CStringGetDatum(name));
	args[2] = CStringGetTextDatum(comment == NULL ? "" : comment);
	if (kind == CONSTRAINT_FOREIGN && rowbranch_has_foreign_key(data, name))
		rowbranch_bookkeeping("SELECT rowbranch.comment_foreign_key($1, $2, nullif($3, ''))", 3, argtypes, args);
	else if (kind == CONSTRAINT_UNIQUE)
		rowbranch_bookkeeping("SELECT rowbranch.comment_index_constraint(c.relname, $2, nullif($3, '')) "
							  "FROM pg_catalog.pg_class c WHERE c.oid OPERATOR(pg_catalog.=) rowbranch.constraint_arbiter($1, $2)",
							  3, argtypes, args);
	else
	{
		conoid = kind == CONSTRAINT_EXCLUSION ? exclusion_named(data, name) : get_relation_constraint_oid(data, name, false);
		CreateComments(conoid, ConstraintRelationId, 0, comment);
	}
	conoid = get_relation_constraint_oid(view, name, true);
	if (OidIsValid(conoid) && get_constraint_type(conoid) != CONSTRAINT_EXCLUSION)
		CreateComments(conoid, ConstraintRelationId, 0, comment);
}

static bool
is_user_constraint(Oid view, Oid conoid)
{
	HeapTuple	tuple;
	Form_pg_constraint con;
	bool		is_user;

	tuple = SearchSysCache1(CONSTROID, ObjectIdGetDatum(conoid));
	if (!HeapTupleIsValid(tuple))
		elog(ERROR, "cache lookup failed for constraint %u", conoid);
	con = (Form_pg_constraint) GETSTRUCT(tuple);
	is_user = con->contype == CONSTRAINT_CHECK || con->contype == CONSTRAINT_FOREIGN ||
		(con->contype == CONSTRAINT_NOTNULL &&
		 get_attnum(view, get_attname(con->conrelid, extractNotNullColumn(tuple), false)) != InvalidAttrNumber);
	ReleaseSysCache(tuple);
	return is_user;
}

static Oid
named_constraint(Oid view, Oid relid, const char *name)
{
	Oid			conoid = get_relation_constraint_oid(relid, name, true);

	if (OidIsValid(conoid) && is_storage_not_null(view, conoid))
		return InvalidOid;
	return conoid;
}

static bool
is_storage_not_null(Oid view, Oid conoid)
{
	return get_constraint_type(conoid) == CONSTRAINT_NOTNULL && !is_user_constraint(view, conoid);
}

static void
add_check(Oid view, AlterTableStmt *stmt, AlterTableCmd *cmd, PlannedStmt *pstmt, const char *queryString,
		  ParamListInfo params, QueryEnvironment *queryEnv)
{
	Constraint *constraint = castNode(Constraint, cmd->def);
	Oid			data = rowbranch_data_of(view);
	Oid			base = base_of(data);
	AlterTableCmd *on_data = copyObject(cmd);
	AlterTableCmd *on_base = copyObject(cmd);
	Node	   *expr;
	Node	   *base_expr;
	Constraint *for_data;
	Constraint *for_base;

	for_data = cooked_check(view, data, constraint, &expr);
	if (constraint->conname == NULL)
		for_data->conname = choose_check_name(view, data, expr);
	else
		rowbranch_check_constraint_name(view, data, constraint->conname);
	rowbranch_claim_constraint_name(view, data, for_data->conname);
	on_data->def = (Node *) for_data;
	if (constraint->skip_validation || !constraint->is_enforced)
	{
		for_data->cooked_expr = nodeToString(with_dead(data, expr));
		alter_storage(storage_stmt(stmt, data, on_data), data, pstmt, queryString, params, queryEnv);
		return;
	}
	for_base = cooked_check(view, base, constraint, &base_expr);
	for_base->conname = for_data->conname;
	on_base->def = (Node *) for_base;
	alter_storage(storage_stmt(stmt, data, on_data), data, pstmt, queryString, params, queryEnv);
	alter_storage(storage_stmt(stmt, base, on_base), base, pstmt, queryString, params, queryEnv);
}

static void
add_not_null(Oid view, AlterTableStmt *stmt, AlterTableCmd *cmd, PlannedStmt *pstmt, const char *queryString,
			 ParamListInfo params, QueryEnvironment *queryEnv)
{
	Constraint *constraint = castNode(Constraint, cmd->def);
	Oid			data = rowbranch_data_of(view);
	Oid			base = base_of(data);
	char	   *column = strVal(linitial(constraint->keys));
	AttrNumber	attnum = user_column(view, data, column);
	AlterTableCmd *on_data = copyObject(cmd);
	Constraint *for_data = castNode(Constraint, on_data->def);
	HeapTuple	added;

	if (constraint->conname != NULL &&
		(OidIsValid(constraint_arbiter(data, constraint->conname)) || rowbranch_has_foreign_key(data, constraint->conname)))
		ereport(ERROR,
				(errcode(ERRCODE_DUPLICATE_OBJECT),
				 errmsg("constraint \"%s\" for relation \"%s\" already exists", constraint->conname, get_rel_name(view))));
	if (constraint->conname == NULL && !HeapTupleIsValid(findNotNullConstraintAttnum(data, attnum)))
		for_data->conname = ChooseConstraintName(get_rel_name(view), column, "not_null", get_rel_namespace(view), NIL);
	if (for_data->conname != NULL)
		rowbranch_claim_constraint_name(view, data, for_data->conname);
	rowbranch_fill_dead_nulls(data, column);
	alter_storage(storage_stmt(stmt, data, on_data), data, pstmt, queryString, params, queryEnv);
	if (constraint->skip_validation || HeapTupleIsValid(findNotNullConstraintAttnum(base, get_attnum(base, column))))
		return;
	added = findNotNullConstraintAttnum(data, attnum);
	for_data->conname = pstrdup(NameStr(((Form_pg_constraint) GETSTRUCT(added))->conname));
	alter_storage(storage_stmt(stmt, base, on_data), base, pstmt, queryString, params, queryEnv);
}

static void
add_exclusion(Oid view, AlterTableStmt *stmt, AlterTableCmd *cmd, PlannedStmt *pstmt, const char *queryString,
			  ParamListInfo params, QueryEnvironment *queryEnv)
{
	Constraint *constraint = castNode(Constraint, cmd->def);
	const char *method = constraint->access_method != NULL ? constraint->access_method : DEFAULT_INDEX_TYPE;
	const char *storage_method;
	Oid			user_class = InvalidOid;
	Oid			data = rowbranch_data_of(view);
	AlterTableCmd *on_data = copyObject(cmd);
	Constraint *branched = castNode(Constraint, on_data->def);
	Constraint *template;
	char	   *name;
	Oid			save_userid;
	int			save_sec_context;
	Oid			argtypes[5] = {REGCLASSOID, NAMEOID, NAMEOID, NAMEOID, OIDOID};
	Datum		args[5];

	if (!is_branchable_exclusion(method))
		refuse(view, "add an exclusion constraint of an index type other than gist, spgist, btree and hash");
	foreach_node(List, pair, constraint->exclusions)
		names_storage_column(linitial_node(IndexElem, pair)->expr, NULL);
	names_storage_column(constraint->where_clause, NULL);
	check_schema_create(view);
	check_method_options(constraint, method);
	foreach_node(List, pair, constraint->exclusions)
	{
		IndexElem  *element = linitial_node(IndexElem, pair);

		if (element->expr == NULL)
			user_column(view, data, element->name);
	}
	foreach_node(String, column, constraint->including)
		user_column(view, data, strVal(column));
	name = constraint->conname != NULL ? constraint->conname : choose_exclusion_name(view, constraint);
	rowbranch_check_index_name_free(view, name);
	rowbranch_check_constraint_name(view, data, name);
	if (constraint->indexspace != NULL)
	{
		AclResult	aclresult = object_aclcheck(TableSpaceRelationId, get_tablespace_oid(constraint->indexspace, false), GetUserId(),
												ACL_CREATE);

		if (aclresult != ACLCHECK_OK)
			aclcheck_error(aclresult, OBJECT_TABLESPACE, constraint->indexspace);
	}
	storage_method = replace_method(view, data, method, branched, &user_class);
	template = branch_template(storage_method);
	branched->conname = rowbranch_free_storage_name(name);
	rowbranch_claim_constraint_name(view, data, branched->conname);
	branched->access_method = template->access_method;
	branched->exclusions = lcons(linitial(template->exclusions), branched->exclusions);
	branched->where_clause = constraint->where_clause == NULL ? template->where_clause :
		(Node *) makeBoolExpr(AND_EXPR, list_make2(template->where_clause, branched->where_clause), -1);
	GetUserIdAndSecContext(&save_userid, &save_sec_context);
	SetUserIdAndSecContext(rowbranch_extension_owner(),
						   save_sec_context | SECURITY_LOCAL_USERID_CHANGE | SECURITY_RESTRICTED_OPERATION);
	alter_storage(storage_stmt(stmt, data, on_data), data, pstmt, queryString, params, queryEnv);
	SetUserIdAndSecContext(save_userid, save_sec_context);
	args[0] = ObjectIdGetDatum(view);
	args[1] = DirectFunctionCall1(namein, CStringGetDatum(branched->conname));
	args[2] = DirectFunctionCall1(namein, CStringGetDatum(name));
	args[3] = DirectFunctionCall1(namein, CStringGetDatum(strcmp(method, storage_method) != 0 ? method : ""));
	args[4] = ObjectIdGetDatum(user_class);
	rowbranch_bookkeeping_as_owner(view, "SELECT rowbranch.exclusion_added($1, $2, $3, nullif($4, ''), $5)", 5, argtypes, args);
	CommandCounterIncrement();
}

static bool
is_branchable_exclusion(const char *method)
{
	return strcmp(method, "gist") == 0 || strcmp(method, "spgist") == 0 || strcmp(method, "btree") == 0 || strcmp(method, "hash") == 0;
}

static void
check_method_options(Constraint *constraint, const char *method)
{
	IndexAmRoutine *routine = GetIndexAmRoutineByAmId(get_index_am_oid(method, false), false);

	if (!routine->amcanmulticol && list_length(constraint->exclusions) > 1)
		ereport(ERROR,
				(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
				 errmsg("access method \"%s\" does not support multicolumn indexes", method)));
	if (!routine->amcaninclude && constraint->including != NIL)
		ereport(ERROR,
				(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
				 errmsg("access method \"%s\" does not support included columns", method)));
	foreach_node(List, pair, constraint->exclusions)
	{
		IndexElem  *element = linitial_node(IndexElem, pair);

		if (!routine->amcanorder && element->ordering != SORTBY_DEFAULT)
			ereport(ERROR,
					(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
					 errmsg("access method \"%s\" does not support ASC/DESC options", method)));
		if (!routine->amcanorder && element->nulls_ordering != SORTBY_NULLS_DEFAULT)
			ereport(ERROR,
					(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
					 errmsg("access method \"%s\" does not support NULLS FIRST/LAST options", method)));
	}
	(void) index_reloptions(routine->amoptions, transformRelOptions((Datum) 0, constraint->options, NULL, NULL, false, false), true);
}

static const char *
replace_method(Oid view, Oid data, const char *method, Constraint *branched, Oid *user_class)
{
	List	   *pair = linitial_node(List, branched->exclusions);
	IndexElem  *element = linitial_node(IndexElem, pair);
	Oid			type;
	Oid			operator;
	Oid			opclass;
	HeapTuple	tuple;
	Form_pg_opclass form;

	if (strcmp(method, "hash") == 0)
		return "btree";
	if (strcmp(method, "spgist") != 0)
		return method;
	type = element_type(view, data, element);
	*user_class = ResolveOpClass(element->opclass, type, method, SPGIST_AM_OID);
	operator = compatible_oper_opid(lsecond_node(List, pair), type, type, false);
	if (get_commutator(operator) != operator)
		ereport(ERROR,
				(errcode(ERRCODE_WRONG_OBJECT_TYPE),
				 errmsg("operator %s is not commutative", format_operator(operator)),
				 errdetail("Only commutative operators can be used in exclusion constraints.")));
	if (get_op_opfamily_strategy(operator, get_opclass_family(*user_class)) == 0)
		ereport(ERROR,
				(errcode(ERRCODE_WRONG_OBJECT_TYPE),
				 errmsg("operator %s is not a member of operator family \"%s\"", format_operator(operator),
						get_opfamily_name(get_opclass_family(*user_class), false)),
				 errdetail("The exclusion operator must be related to the index operator class for the constraint.")));
	opclass = branched_class(*user_class, operator);
	if (!OidIsValid(opclass))
		refuse(view, "add an exclusion constraint with an operator that no gist or btree operator class of its type has");
	tuple = SearchSysCache1(CLAOID, ObjectIdGetDatum(opclass));
	form = (Form_pg_opclass) GETSTRUCT(tuple);
	element->opclass = list_make2(makeString(get_namespace_name(form->opcnamespace)), makeString(pstrdup(NameStr(form->opcname))));
	ReleaseSysCache(tuple);
	return get_am_name(get_opclass_method(opclass));
}

static Oid
branched_class(Oid opclass, Oid operator)
{
	Oid			argtypes[2] = {OIDOID, OIDOID};
	Datum		args[2] = {ObjectIdGetDatum(opclass), ObjectIdGetDatum(operator)};

	return DatumGetObjectId(rowbranch_bookkeeping("SELECT coalesce(rowbranch.branched_class($1, $2), 0::pg_catalog.oid)", 2, argtypes, args));
}

static Oid
element_type(Oid view, Oid data, IndexElem *element)
{
	ParseState *pstate;
	Relation	data_rel;
	Node	   *expr;

	if (element->expr == NULL)
		return get_atttype(data, user_column(view, data, element->name));
	pstate = make_parsestate(NULL);
	data_rel = table_open(data, AccessShareLock);
	addNSItemToQuery(pstate, addRangeTableEntryForRelation(pstate, data_rel, AccessShareLock, NULL, false, true), false, true, true);
	expr = transformExpr(pstate, copyObject(element->expr), EXPR_KIND_INDEX_EXPRESSION);
	table_close(data_rel, NoLock);
	free_parsestate(pstate);
	return exprType(expr);
}

static bool
names_storage_column(Node *node, void *context)
{
	if (node == NULL)
		return false;
	if (IsA(node, ColumnRef))
	{
		Node	   *last = llast(((ColumnRef *) node)->fields);

		if (IsA(last, String) && (strcmp(strVal(last), "rb_branch") == 0 || strcmp(strVal(last), "rb_seq") == 0 ||
								  strcmp(strVal(last), "rb_dead") == 0))
			ereport(ERROR,
					(errcode(ERRCODE_UNDEFINED_COLUMN),
					 errmsg("column \"%s\" does not exist", strVal(last))));
		return false;
	}
	return raw_expression_tree_walker(node, names_storage_column, context);
}

static char *
choose_exclusion_name(Oid view, Constraint *constraint)
{
	Oid			schema = get_rel_namespace(view);
	char	   *columns = NULL;
	char		label[NAMEDATALEN];

	foreach_node(List, pair, constraint->exclusions)
	{
		IndexElem  *element = linitial_node(IndexElem, pair);
		const char *column = element->name;

		if (column == NULL)
			column = element->indexcolname;
		if (column == NULL)
			column = FigureIndexColname(element->expr);
		if (column == NULL)
			column = "expr";
		columns = columns == NULL ? pstrdup(column) : psprintf("%s_%s", columns, column);
	}
	strlcpy(label, "excl", sizeof(label));
	for (int pass = 1;; pass++)
	{
		char	   *candidate = makeObjectName(get_rel_name(view), columns, label);

		if (!rowbranch_is_index_name_taken(schema, candidate) && !ConstraintNameExists(candidate, schema))
			return candidate;
		snprintf(label, sizeof(label), "excl%d", pass);
	}
}

static Constraint *
branch_template(const char *method)
{
	char	   *sql = psprintf("ALTER TABLE rowbranch.data ADD EXCLUDE USING %s (%s WITH OPERATOR(pg_catalog.=)) WHERE (NOT rb_dead)",
							   method, strcmp(method, "gist") == 0 ? "pg_catalog.int4range(rb_branch, rb_branch, '[]')" : "rb_branch");
	RawStmt    *raw = linitial_node(RawStmt, raw_parser(sql, RAW_PARSE_DEFAULT));
	AlterTableCmd *cmd = linitial_node(AlterTableCmd, castNode(AlterTableStmt, raw->stmt)->cmds);

	return castNode(Constraint, cmd->def);
}

static AttrNumber
user_column(Oid view, Oid data, const char *name)
{
	AttrNumber	attnum = get_attnum(data, name);

	if (attnum == InvalidAttrNumber || strcmp(name, "rb_branch") == 0 || strcmp(name, "rb_seq") == 0 ||
		strcmp(name, "rb_dead") == 0)
		ereport(ERROR,
				(errcode(ERRCODE_UNDEFINED_COLUMN),
				 errmsg("column \"%s\" of relation \"%s\" does not exist", name, get_rel_name(view))));
	return attnum;
}

static void
drop_base_not_null(AlterTableStmt *stmt, Oid data, const char *column, PlannedStmt *pstmt, const char *queryString,
				   ParamListInfo params, QueryEnvironment *queryEnv)
{
	Oid			base = base_of(data);
	AlterTableCmd *drop = makeNode(AlterTableCmd);

	if (!HeapTupleIsValid(findNotNullConstraintAttnum(base, get_attnum(base, column))))
		return;
	drop->subtype = AT_DropNotNull;
	drop->name = pstrdup(column);
	alter_storage(storage_stmt(stmt, base, drop), base, pstmt, queryString, params, queryEnv);
}

static Node *
not_null_test(Oid data, AttrNumber attnum)
{
	NullTest   *test = makeNode(NullTest);
	Oid			type;
	int32		typmod;
	Oid			collation;

	get_atttypetypmodcoll(data, attnum, &type, &typmod, &collation);
	test->arg = (Expr *) makeVar(1, attnum, type, typmod, collation, 0);
	test->nulltesttype = IS_NOT_NULL;
	test->location = -1;
	return (Node *) test;
}

static Node *
with_dead(Oid data, Node *expr)
{
	Var		   *dead = makeVar(1, get_attnum(data, "rb_dead"), BOOLOID, -1, InvalidOid, 0);

	return (Node *) makeBoolExpr(OR_EXPR, list_make2(dead, expr), -1);
}

Node *
rowbranch_check_without_dead(Oid relid, Node *expr)
{
	List	   *args;
	Node	   *first;

	if (!is_orclause(expr))
		return expr;
	args = ((BoolExpr *) expr)->args;
	first = linitial(args);
	if (!IsA(first, Var) || ((Var *) first)->varattno != get_attnum(relid, "rb_dead"))
		return expr;
	if (list_length(args) == 2)
		return lsecond(args);
	return (Node *) makeBoolExpr(OR_EXPR, list_delete_first(list_copy(args)), -1);
}

Datum
rowbranch_check_definition(PG_FUNCTION_ARGS)
{
	HeapTuple	tuple = SearchSysCache1(CONSTROID, ObjectIdGetDatum(PG_GETARG_OID(0)));
	Form_pg_constraint con;
	Node	   *expr;
	char	   *definition;

	if (!HeapTupleIsValid(tuple))
		elog(ERROR, "cache lookup failed for constraint %u", PG_GETARG_OID(0));
	con = (Form_pg_constraint) GETSTRUCT(tuple);
	expr = stringToNode(TextDatumGetCString(SysCacheGetAttrNotNull(CONSTROID, tuple, Anum_pg_constraint_conbin)));
	expr = rowbranch_check_without_dead(con->conrelid, expr);
	definition = psprintf("CHECK (%s)%s",
						  deparse_expression(expr, deparse_context_for(get_rel_name(con->conrelid), con->conrelid), false, false),
						  !con->conenforced ? " NOT ENFORCED" : con->convalidated ? "" : " NOT VALID");
	ReleaseSysCache(tuple);
	PG_RETURN_TEXT_P(cstring_to_text(definition));
}

static Constraint *
cooked_check(Oid view, Oid relid, Constraint *constraint, Node **expr)
{
	ParseState *pstate = make_parsestate(NULL);
	Relation	rel = relation_open(relid, AccessExclusiveLock);
	ParseNamespaceItem *nsitem = addRangeTableEntryForRelation(pstate, rel, AccessShareLock,
															   makeAlias(get_rel_name(view), NIL), false, true);
	Constraint *cooked = copyObject(constraint);

	addNSItemToQuery(pstate, nsitem, true, true, true);
	*expr = transformExpr(pstate, copyObject(constraint->raw_expr), EXPR_KIND_CHECK_CONSTRAINT);
	*expr = coerce_to_boolean(pstate, *expr, "CHECK");
	assign_expr_collations(pstate, *expr);
	check_columns(view, relid, *expr);
	CheckUsageOnTypesInSingleRelExpr(*expr, relid, GetUserId());
	relation_close(rel, NoLock);
	free_parsestate(pstate);
	cooked->raw_expr = NULL;
	cooked->cooked_expr = nodeToString(*expr);
	return cooked;
}

static void
check_columns(Oid view, Oid relid, Node *expr)
{
	foreach_node(Var, var, pull_var_clause(expr, 0))
	{
		char	   *name;

		if (var->varattno == InvalidAttrNumber)
			refuse(view, "add a CHECK constraint that uses the whole row");
		name = get_attname(relid, var->varattno, false);
		if (strcmp(name, "rb_branch") == 0 || strcmp(name, "rb_seq") == 0 || strcmp(name, "rb_dead") == 0)
			ereport(ERROR,
					(errcode(ERRCODE_UNDEFINED_COLUMN),
					 errmsg("column \"%s\" does not exist", name)));
	}
}

static char *
choose_check_name(Oid view, Oid data, Node *expr)
{
	List	   *vars = list_union(NIL, pull_var_clause(expr, 0));
	char	   *column = NULL;

	if (list_length(vars) == 1)
		column = get_attname(data, linitial_node(Var, vars)->varattno, true);
	return rowbranch_check_name(view, data, column, NIL);
}

char *
rowbranch_check_name(Oid view, Oid data, const char *column, List *taken)
{
	char		label[NAMEDATALEN];

	strlcpy(label, "check", sizeof(label));
	for (int pass = 1;; pass++)
	{
		char	   *candidate = makeObjectName(get_rel_name(view), column, label);

		if (!ConstraintNameExists(candidate, get_rel_namespace(view)) &&
			!ConstraintNameIsUsed(CONSTRAINT_RELATION, data, candidate) &&
			!OidIsValid(rowbranch_constraint_index(data, candidate)) && !rowbranch_has_foreign_key(data, candidate) &&
			!list_member(taken, makeString(candidate)))
			return candidate;
		snprintf(label, sizeof(label), "check%d", pass);
	}
}

static IndexStmt *
unique_index_of(Oid view, AlterTableStmt *stmt, Constraint *constraint)
{
	IndexStmt  *index = makeNode(IndexStmt);

	if (constraint->indexname != NULL)
	{
		rowbranch_index_to_constraint(view, constraint->indexname, constraint->conname);
		return NULL;
	}
	if (constraint->conname != NULL)
	{
		rowbranch_check_index_name_free(view, constraint->conname);
		rowbranch_check_constraint_name(view, rowbranch_data_of(view), constraint->conname);
	}
	index->idxname = constraint->conname;
	index->relation = copyObject(stmt->relation);
	index->accessMethod = constraint->access_method ? constraint->access_method : DEFAULT_INDEX_TYPE;
	index->tableSpace = constraint->indexspace;
	index->options = constraint->options;
	index->unique = true;
	index->deferrable = constraint->deferrable || constraint->initdeferred;
	index->initdeferred = constraint->initdeferred;
	index->nulls_not_distinct = constraint->nulls_not_distinct;
	foreach_node(String, key, constraint->keys)
	{
		IndexElem  *elem = makeNode(IndexElem);

		elem->name = pstrdup(strVal(key));
		elem->ordering = SORTBY_DEFAULT;
		elem->nulls_ordering = SORTBY_NULLS_DEFAULT;
		index->indexParams = lappend(index->indexParams, elem);
	}
	foreach_node(String, key, constraint->including)
	{
		IndexElem  *elem = makeNode(IndexElem);

		elem->name = pstrdup(strVal(key));
		index->indexIncludingParams = lappend(index->indexIncludingParams, elem);
	}
	return index;
}

static void
rename_check(Oid view, Oid data, const char *name, const char *newname)
{
	Oid			base = base_of(data);
	Oid			on_base = named_constraint(view, base, name);

	rowbranch_claim_constraint_name(view, data, newname);
	RenameConstraintById(get_relation_constraint_oid(data, name, false), newname);
	CacheInvalidateRelcacheByRelid(data);
	if (OidIsValid(on_base))
	{
		RenameConstraintById(on_base, newname);
		CacheInvalidateRelcacheByRelid(base);
	}
	CommandCounterIncrement();
}

static bool
rename_plain_key(Oid relid, RenameStmt *stmt)
{
	Oid			conoid;

	if (get_rel_relkind(relid) != RELKIND_RELATION || !OidIsValid(get_namespace_oid("rowbranch", true)))
		return false;
	conoid = get_relation_constraint_oid(relid, stmt->subname, true);
	if ((OidIsValid(conoid) && !rowbranch_is_key_deferral(conoid)) || !rowbranch_has_foreign_key(relid, stmt->subname))
		return false;
	PreventCommandIfReadOnly("ALTER TABLE");
	PreventCommandIfParallelMode("ALTER TABLE");
	PreventCommandDuringRecovery("ALTER TABLE");
	if (!object_ownercheck(RelationRelationId, relid, GetUserId()))
		aclcheck_error(ACLCHECK_NOT_OWNER, OBJECT_TABLE, get_rel_name(relid));
	LockRelationOid(relid, AccessExclusiveLock);
	if (!rowbranch_has_foreign_key(relid, stmt->subname))
		return false;
	if (ConstraintNameIsUsed(CONSTRAINT_RELATION, relid, stmt->newname) || rowbranch_has_foreign_key(relid, stmt->newname))
		ereport(ERROR,
				(errcode(ERRCODE_DUPLICATE_OBJECT),
				 errmsg("constraint \"%s\" for relation \"%s\" already exists", stmt->newname, get_rel_name(relid))));
	rowbranch_rename_foreign_key(relid, stmt->subname, stmt->newname);
	return true;
}

static void
rename_exclusion(Oid view, Oid conoid, const char *newname)
{
	rowbranch_claim_constraint_name(view, rowbranch_data_of(view), rowbranch_free_storage_name(newname));
	rowbranch_rename_branched_index(view, get_constraint_index(conoid), newname);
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

static void
drop_constraint(Oid view, AlterTableStmt *stmt, AlterTableCmd *cmd, PlannedStmt *pstmt, const char *queryString,
				ParamListInfo params, QueryEnvironment *queryEnv)
{
	Oid			data = rowbranch_data_of(view);
	Oid			conoid;
	Oid			index;

	conoid = exclusion_named(data, cmd->name);
	if (OidIsValid(conoid))
	{
		drop_exclusion(view, conoid, stmt, cmd, pstmt, queryString, params, queryEnv);
		return;
	}
	conoid = named_constraint(view, data, cmd->name);
	if (OidIsValid(conoid))
	{
		char		contype = get_constraint_type(conoid);

		if (contype == CONSTRAINT_NOTNULL)
		{
			HeapTuple	tuple = SearchSysCache1(CONSTROID, ObjectIdGetDatum(conoid));
			char	   *column = get_attname(data, extractNotNullColumn(tuple), false);

			ReleaseSysCache(tuple);
			alter_storage(storage_stmt(stmt, data, cmd), data, pstmt, queryString, params, queryEnv);
			drop_base_not_null(stmt, data, column, pstmt, queryString, params, queryEnv);
			return;
		}
		if (contype != CONSTRAINT_CHECK && contype != CONSTRAINT_FOREIGN)
			refuse(view, "drop a constraint other than CHECK, UNIQUE, NOT NULL, FOREIGN KEY or EXCLUDE");
		alter_storage(storage_stmt(stmt, data, cmd), data, pstmt, queryString, params, queryEnv);
		if (OidIsValid(named_constraint(view, base_of(data), cmd->name)))
			alter_storage(storage_stmt(stmt, base_of(data), cmd), base_of(data), pstmt, queryString, params, queryEnv);
		return;
	}
	index = rowbranch_constraint_index(data, cmd->name);
	if (OidIsValid(index))
	{
		rowbranch_drop_unique_keys(index, psprintf("constraint %s on table %s", cmd->name, get_rel_name(view)),
								   cmd->behavior == DROP_CASCADE);
		rowbranch_drop_index(view, index, cmd->behavior);
		return;
	}
	rowbranch_check_key_parent_not_in_use(data, cmd->name);
	if (rowbranch_drop_foreign_key(view, cmd->name))
		return;
	if (!cmd->missing_ok)
		ereport(ERROR,
				(errcode(ERRCODE_UNDEFINED_OBJECT),
				 errmsg("constraint \"%s\" of relation \"%s\" does not exist", cmd->name, get_rel_name(view))));
	ereport(NOTICE,
			(errmsg("constraint \"%s\" of relation \"%s\" does not exist, skipping", cmd->name, get_rel_name(view))));
}

void
rowbranch_check_key_parent_not_in_use(Oid data, const char *name)
{
	Oid			argtypes[2] = {REGCLASSOID, NAMEOID};
	Datum		args[2];
	Oid			parent;

	args[0] = ObjectIdGetDatum(data);
	args[1] = DirectFunctionCall1(namein, CStringGetDatum(name));
	parent = DatumGetObjectId(rowbranch_bookkeeping("SELECT coalesce((SELECT e.user_rel::oid FROM rowbranch.foreign_keys k "
													"JOIN rowbranch.enabled e ON e.data_rel = k.parent "
													"WHERE k.child = $1 AND k.name = $2), 0)::oid",
													2, argtypes, args));
	rowbranch_check_not_in_use(parent, "ALTER TABLE");
}

static Oid
exclusion_named(Oid data, const char *name)
{
	Oid			argtypes[2] = {OIDOID, NAMEOID};
	Datum		args[2];

	args[0] = ObjectIdGetDatum(data);
	args[1] = DirectFunctionCall1(namein, CStringGetDatum(name));
	return DatumGetObjectId(rowbranch_bookkeeping("SELECT rowbranch.exclusion_named($1, $2)", 2, argtypes, args));
}

static void
drop_exclusion(Oid view, Oid conoid, AlterTableStmt *stmt, AlterTableCmd *cmd, PlannedStmt *pstmt, const char *queryString,
			   ParamListInfo params, QueryEnvironment *queryEnv)
{
	Oid			data = rowbranch_data_of(view);
	AlterTableCmd *on_data = copyObject(cmd);
	Oid			argtypes[1] = {REGCLASSOID};
	Datum		args[1];

	on_data->name = get_constraint_name(conoid);
	alter_storage(storage_stmt(stmt, data, on_data), data, pstmt, queryString, params, queryEnv);
	rowbranch_bookkeeping("SELECT rowbranch.forget_index_names()", 0, NULL, NULL);
	args[0] = ObjectIdGetDatum(view);
	rowbranch_bookkeeping("SELECT rowbranch.rebuild($1)", 1, argtypes, args);
	CommandCounterIncrement();
}

static void
validate_constraint(Oid view, AlterTableStmt *stmt, AlterTableCmd *cmd, PlannedStmt *pstmt, const char *queryString,
					ParamListInfo params, QueryEnvironment *queryEnv)
{
	Oid			data = rowbranch_data_of(view);
	Oid			conoid = named_constraint(view, data, cmd->name);
	HeapTuple	tuple;
	Form_pg_constraint con;
	Node	   *expr;

	if (!OidIsValid(conoid) && rowbranch_validate_foreign_key(view, cmd->name))
		return;
	if (!OidIsValid(conoid) && !OidIsValid(rowbranch_constraint_index(data, cmd->name)))
		ereport(ERROR,
				(errcode(ERRCODE_UNDEFINED_OBJECT),
				 errmsg("constraint \"%s\" of relation \"%s\" does not exist", cmd->name, get_rel_name(view))));
	tuple = SearchSysCache1(CONSTROID, ObjectIdGetDatum(conoid));
	con = HeapTupleIsValid(tuple) ? (Form_pg_constraint) GETSTRUCT(tuple) : NULL;
	if (con == NULL || (con->contype != CONSTRAINT_FOREIGN && con->contype != CONSTRAINT_CHECK && con->contype != CONSTRAINT_NOTNULL))
		ereport(ERROR,
				(errcode(ERRCODE_WRONG_OBJECT_TYPE),
				 errmsg("cannot validate constraint \"%s\" of relation \"%s\"", cmd->name, get_rel_name(view)),
				 errdetail("This operation is not supported for this type of constraint.")));
	if (!con->conenforced)
		ereport(ERROR,
				(errcode(ERRCODE_OBJECT_NOT_IN_PREREQUISITE_STATE),
				 errmsg("cannot validate NOT ENFORCED constraint")));
	if (con->convalidated)
	{
		ReleaseSysCache(tuple);
		return;
	}
	if (con->contype == CONSTRAINT_NOTNULL)
	{
		AttrNumber	attnum = extractNotNullColumn(tuple);

		ReleaseSysCache(tuple);
		rowbranch_fill_dead_nulls(data, get_attname(data, attnum, false));
		alter_storage(storage_stmt(stmt, data, cmd), data, pstmt, queryString, params, queryEnv);
		check_saved_versions(view, data, cmd->name, not_null_test(data, attnum), get_attname(data, attnum, false));
		return;
	}
	if (con->contype != CONSTRAINT_CHECK)
		refuse(view, "validate a constraint other than CHECK or NOT NULL");
	expr = stringToNode(TextDatumGetCString(SysCacheGetAttrNotNull(CONSTROID, tuple, Anum_pg_constraint_conbin)));
	ReleaseSysCache(tuple);
	alter_storage(storage_stmt(stmt, data, cmd), data, pstmt, queryString, params, queryEnv);
	check_saved_versions(view, data, cmd->name, expr, NULL);
}

static void
check_saved_versions(Oid view, Oid data, const char *name, Node *expr, const char *column)
{
	Relation	view_rel = relation_open(view, NoLock);
	Relation	data_rel = table_open(data, NoLock);
	Relation	base = table_open(base_of(data), ShareUpdateExclusiveLock);
	AttrMap    *map = build_attrmap_by_name(RelationGetDescr(base), RelationGetDescr(data_rel), false);
	bool		found_whole_row;
	EState	   *estate = CreateExecutorState();
	ExprContext *econtext = GetPerTupleExprContext(estate);
	ExprState  *check = ExecPrepareExpr((Expr *) map_variable_attnos(expr, 1, 0, map, InvalidOid, &found_whole_row), estate);
	Snapshot	snapshot = RegisterSnapshot(GetLatestSnapshot());
	TupleTableSlot *slot = table_slot_create(base, NULL);
	TableScanDesc scan = table_beginscan(base, snapshot, 0, NULL);
	MemoryContext caller = MemoryContextSwitchTo(GetPerTupleMemoryContext(estate));

	econtext->ecxt_scantuple = slot;
	while (table_scan_getnextslot(scan, ForwardScanDirection, slot))
	{
		bool		holds = ExecCheck(check, econtext);

		if (!holds && column != NULL)
			ereport(ERROR,
					(errcode(ERRCODE_NOT_NULL_VIOLATION),
					 errmsg("column \"%s\" of relation \"%s\" contains null values", column, get_rel_name(view)),
					 errtablecol(view_rel, get_attnum(view, column))));
		if (!holds)
			ereport(ERROR,
					(errcode(ERRCODE_CHECK_VIOLATION),
					 errmsg("check constraint \"%s\" of relation \"%s\" is violated by some row", name, get_rel_name(view)),
					 errtableconstraint(view_rel, name)));
		ResetExprContext(econtext);
		CHECK_FOR_INTERRUPTS();
	}
	MemoryContextSwitchTo(caller);
	table_endscan(scan);
	UnregisterSnapshot(snapshot);
	ExecDropSingleTupleTableSlot(slot);
	FreeExecutorState(estate);
	table_close(base, NoLock);
	table_close(data_rel, NoLock);
	relation_close(view_rel, NoLock);
}

static AlterTableStmt *
storage_stmt(AlterTableStmt *stmt, Oid relid, AlterTableCmd *cmd)
{
	AlterTableStmt *rewritten = copyObject(stmt);

	rewritten->relation = makeRangeVar("rowbranch", get_rel_name(relid), stmt->relation->location);
	rewritten->relation->inh = stmt->relation->inh;
	rewritten->cmds = list_make1(copyObject(cmd));
	return rewritten;
}
