#include "postgres.h"

#include "access/htup_details.h"
#include "access/relation.h"
#include "access/reloptions.h"
#include "access/xact.h"
#include "catalog/namespace.h"
#include "catalog/pg_class.h"
#include "catalog/pg_namespace.h"
#include "catalog/pg_statistic_ext.h"
#include "catalog/pg_tablespace_d.h"
#include "commands/alter.h"
#include "commands/defrem.h"
#include "commands/tablecmds.h"
#include "commands/tablespace.h"
#include "miscadmin.h"
#include "nodes/makefuncs.h"
#include "nodes/nodeFuncs.h"
#include "parser/parse_utilcmd.h"
#include "storage/lmgr.h"
#include "tcop/utility.h"
#include "utils/acl.h"
#include "utils/lsyscache.h"
#include "utils/rel.h"
#include "utils/syscache.h"

#include "alter.h"
#include "deferred.h"
#include "indexes.h"
#include "maintenance.h"
#include "upsert.h"

static Oid	enabled_view(const RangeVar *relation, Oid *data);
static void check_maintain(Oid view, ObjectType objtype, const char *name);
static void check_maintain_table(const RangeVar *relation, Oid relid, Oid oldrelid, void *arg);
static void check_own_table(const RangeVar *relation, Oid relid, Oid oldrelid, void *arg);
static void check_tablespace(List *params);
static void check_concurrent(bool concurrently, Oid view);
static bool is_concurrent(List *params);
static ReindexStmt *reindex_of(ReindexStmt *stmt, Oid relid);
static bool has_cluster_options(List *params);
static bool is_open(Oid relid, LOCKMODE lockmode);
static void check_clustered(Oid view, Oid data);
static void check_statistics_columns(Oid view, CreateStatsStmt *stmt, const char *queryString);
static char *choose_statistics_name(Oid view, List *exprs, Oid schema);
static bool is_storage_option(AlterTableCmd *cmd);
static bool is_column_option(AlterTableCmd *cmd);
static bool is_base_option(AlterTableCmd *cmd);
static void check_option_targets(AlterTableStmt *stmt, Oid view, Oid data);
static const char *option_index_name(AlterTableCmd *cmd);
static void name_storage_indexes(AlterTableStmt *rewritten, Oid view, Oid data);
static AlterTableStmt *storage_stmt(AlterTableStmt *stmt, Oid relid, bool for_data);
static void keep_fillfactor(Oid data, PlannedStmt *pstmt, const char *queryString, ParamListInfo params,
							QueryEnvironment *queryEnv);
static bool has_fillfactor(Oid relid);

List *
rowbranch_reindex_storage(ReindexStmt *stmt, bool *concurrently)
{
	Oid			data;
	Oid			view;
	Oid			index;

	if (stmt->relation == NULL)
		return NIL;
	*concurrently = is_concurrent(stmt->params);
	if (stmt->kind == REINDEX_OBJECT_TABLE)
	{
		view = enabled_view(stmt->relation, &data);
		if (!OidIsValid(view))
			return NIL;
		check_maintain(view, OBJECT_TABLE, stmt->relation->relname);
		check_tablespace(stmt->params);
		check_concurrent(*concurrently, view);
		return list_make2(reindex_of(stmt, data), reindex_of(stmt, base_of(data)));
	}
	if (stmt->kind != REINDEX_OBJECT_INDEX)
		return NIL;
	index = rowbranch_named_index(stmt->relation);
	if (!OidIsValid(index))
		return NIL;
	check_maintain(rowbranch_index_view_of(index), OBJECT_INDEX, stmt->relation->relname);
	check_tablespace(stmt->params);
	check_concurrent(*concurrently, rowbranch_index_view_of(index));
	return list_make1(reindex_of(stmt, index));
}

ClusterStmt *
rowbranch_cluster_storage(ClusterStmt *stmt)
{
	Oid			data;
	Oid			view;
	Oid			locked;
	Oid			index = InvalidOid;
	ClusterStmt *rewritten;

	if (stmt->relation == NULL)
		return NULL;
	view = enabled_view(stmt->relation, &data);
	if (!OidIsValid(view))
		return NULL;
	locked = RangeVarGetRelidExtended(stmt->relation, AccessExclusiveLock, 0, check_maintain_table, NULL);
	if (locked != view || rowbranch_data_of(locked) != data)
		ereport(ERROR,
				(errcode(ERRCODE_OBJECT_NOT_IN_PREREQUISITE_STATE),
				 errmsg("table \"%s\" changed while CLUSTER was looking it up", stmt->relation->relname)));
	if (stmt->indexname == NULL)
		check_clustered(view, data);
	else
	{
		index = rowbranch_table_index(view, data, stmt->indexname);
		if (!OidIsValid(index))
			ereport(ERROR,
					(errcode(ERRCODE_UNDEFINED_OBJECT),
					 errmsg("index \"%s\" for table \"%s\" does not exist", stmt->indexname, stmt->relation->relname)));
	}
	if (has_cluster_options(stmt->params))
		rowbranch_check_unused(view, data, AccessExclusiveLock, "CLUSTER");
	rewritten = copyObject(stmt);
	rewritten->relation = makeRangeVar("rowbranch", get_rel_name(data), stmt->relation->location);
	if (stmt->indexname != NULL)
		rewritten->indexname = get_rel_name(index);
	return rewritten;
}

void
rowbranch_check_unused(Oid view, Oid data, LOCKMODE lockmode, const char *command)
{
	if (is_open(view, lockmode) || is_open(data, lockmode))
		ereport(ERROR,
				(errcode(ERRCODE_OBJECT_IN_USE),
				 errmsg("cannot %s \"%s\" because it is being used by active queries in this session", command, get_rel_name(view))));
	rowbranch_check_not_in_use(view, command);
}

CreateStatsStmt *
rowbranch_statistics_storage(CreateStatsStmt *stmt, const char *queryString, bool *existed)
{
	RangeVar   *relation;
	Oid			data;
	Oid			view;
	Oid			locked;
	Oid			schema;
	char	   *name;
	AclResult	aclresult;
	CreateStatsStmt *rewritten;

	if (list_length(stmt->relations) != 1 || !IsA(linitial(stmt->relations), RangeVar))
		return NULL;
	relation = linitial_node(RangeVar, stmt->relations);
	view = enabled_view(relation, &data);
	if (!OidIsValid(view))
		return NULL;
	locked = RangeVarGetRelidExtended(relation, ShareUpdateExclusiveLock, 0, check_own_table, NULL);
	if (locked != view || rowbranch_data_of(locked) != data)
		ereport(ERROR,
				(errcode(ERRCODE_OBJECT_NOT_IN_PREREQUISITE_STATE),
				 errmsg("table \"%s\" changed while CREATE STATISTICS was looking it up", relation->relname)));
	check_statistics_columns(view, stmt, queryString);
	if (stmt->defnames != NIL)
		schema = QualifiedNameGetCreationNamespace(stmt->defnames, &name);
	else
	{
		schema = get_rel_namespace(view);
		name = choose_statistics_name(view, stmt->exprs, schema);
	}
	aclresult = object_aclcheck(NamespaceRelationId, schema, GetUserId(), ACL_CREATE);
	if (aclresult != ACLCHECK_OK)
		aclcheck_error(aclresult, OBJECT_SCHEMA, get_namespace_name(schema));
	*existed = SearchSysCacheExists2(STATEXTNAMENSP, CStringGetDatum(name), ObjectIdGetDatum(schema));
	rewritten = copyObject(stmt);
	rewritten->defnames = list_make2(makeString(get_namespace_name(schema)), makeString(name));
	rewritten->relations = list_make1(makeRangeVar("rowbranch", get_rel_name(data), relation->location));
	return rewritten;
}

void
rowbranch_statistics_owned(CreateStatsStmt *rewritten, Oid owner)
{
	Oid			statistics;

	CommandCounterIncrement();
	statistics = get_statistics_object_oid(rewritten->defnames, false);
	AlterObjectOwner_internal(StatisticExtRelationId, statistics, owner);
	CommandCounterIncrement();
}

bool
rowbranch_storage_options(AlterTableStmt *stmt, PlannedStmt *pstmt, const char *queryString, ParamListInfo params,
						  QueryEnvironment *queryEnv)
{
	Oid			data;
	Oid			view;
	LOCKMODE	lockmode;
	AlterTableStmt *data_stmt;
	AlterTableStmt *base_stmt;

	if (stmt->objtype != OBJECT_TABLE || stmt->relation == NULL || stmt->cmds == NIL)
		return false;
	foreach_node(AlterTableCmd, cmd, stmt->cmds)
	{
		if (!is_storage_option(cmd))
			return false;
	}
	view = enabled_view(stmt->relation, &data);
	if (!OidIsValid(view))
		return false;
	if (!object_ownercheck(RelationRelationId, view, GetUserId()))
		aclcheck_error(ACLCHECK_NOT_OWNER, OBJECT_TABLE, get_rel_name(view));
	PreventCommandIfReadOnly("ALTER TABLE");
	PreventCommandIfParallelMode("ALTER TABLE");
	PreventCommandDuringRecovery("ALTER TABLE");
	lockmode = AlterTableGetLockLevel(stmt->cmds);
	LockRelationOid(view, lockmode);
	check_option_targets(stmt, view, data);
	data_stmt = storage_stmt(stmt, data, true);
	name_storage_indexes(data_stmt, view, data);
	alter_storage(data_stmt, data, pstmt, queryString, params, queryEnv);
	base_stmt = storage_stmt(stmt, base_of(data), false);
	if (base_stmt->cmds != NIL)
		alter_storage(base_stmt, base_of(data), pstmt, queryString, params, queryEnv);
	keep_fillfactor(data, pstmt, queryString, params, queryEnv);
	return true;
}

static Oid
enabled_view(const RangeVar *relation, Oid *data)
{
	Oid			view = RangeVarGetRelid(relation, NoLock, true);

	*data = OidIsValid(view) ? rowbranch_data_of(view) : InvalidOid;
	return OidIsValid(*data) ? view : InvalidOid;
}

static void
check_maintain(Oid view, ObjectType objtype, const char *name)
{
	AclResult	aclresult = pg_class_aclcheck(view, GetUserId(), ACL_MAINTAIN);

	if (aclresult != ACLCHECK_OK)
		aclcheck_error(aclresult, objtype, name);
}

static void
check_maintain_table(const RangeVar *relation, Oid relid, Oid oldrelid, void *arg)
{
	if (OidIsValid(relid))
		check_maintain(relid, OBJECT_TABLE, relation->relname);
}

static void
check_own_table(const RangeVar *relation, Oid relid, Oid oldrelid, void *arg)
{
	if (OidIsValid(relid) && !object_ownercheck(RelationRelationId, relid, GetUserId()))
		aclcheck_error(ACLCHECK_NOT_OWNER, OBJECT_TABLE, relation->relname);
}

static void
check_tablespace(List *params)
{
	foreach_node(DefElem, option, params)
	{
		Oid			tablespace;
		AclResult	aclresult;

		if (strcmp(option->defname, "tablespace") != 0)
			continue;
		tablespace = get_tablespace_oid(defGetString(option), false);
		aclresult = object_aclcheck(TableSpaceRelationId, tablespace, GetUserId(), ACL_CREATE);
		if (aclresult != ACLCHECK_OK)
			aclcheck_error(aclresult, OBJECT_TABLESPACE, get_tablespace_name(tablespace));
	}
}

static void
check_concurrent(bool concurrently, Oid view)
{
	if (concurrently &&
		object_aclcheck(NamespaceRelationId, get_namespace_oid("rowbranch", false), GetUserId(), ACL_USAGE) != ACLCHECK_OK)
		ereport(ERROR,
				(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
				 errmsg("REINDEX CONCURRENTLY of branched table \"%s\" needs USAGE on schema rowbranch", get_rel_name(view)),
				 errdetail("It commits in the middle of the statement, so it runs as the caller and names the tables that hold the rows."),
				 errhint("Use REINDEX without CONCURRENTLY.")));
}

static bool
is_concurrent(List *params)
{
	bool		concurrently = false;

	foreach_node(DefElem, option, params)
	{
		if (strcmp(option->defname, "concurrently") == 0)
			concurrently = defGetBoolean(option);
	}
	return concurrently;
}

static ReindexStmt *
reindex_of(ReindexStmt *stmt, Oid relid)
{
	ReindexStmt *rewritten = copyObject(stmt);

	rewritten->relation = makeRangeVar("rowbranch", get_rel_name(relid), stmt->relation->location);
	return rewritten;
}

static bool
has_cluster_options(List *params)
{
	foreach_node(DefElem, option, params)
	{
		if (strcmp(option->defname, "verbose") != 0)
			return false;
		(void) defGetBoolean(option);
	}
	return true;
}

static bool
is_open(Oid relid, LOCKMODE lockmode)
{
	Relation	rel = relation_open(relid, lockmode);
	bool		found = rel->rd_refcnt > 1;

	relation_close(rel, NoLock);
	return found;
}

static void
check_clustered(Oid view, Oid data)
{
	Relation	rel = relation_open(data, AccessExclusiveLock);
	bool		found = false;

	foreach_oid(index, RelationGetIndexList(rel))
		found |= get_index_isclustered(index);
	relation_close(rel, NoLock);
	if (!found)
		ereport(ERROR,
				(errcode(ERRCODE_UNDEFINED_OBJECT),
				 errmsg("there is no previously clustered index for table \"%s\"", get_rel_name(view))));
}

static void
check_statistics_columns(Oid view, CreateStatsStmt *stmt, const char *queryString)
{
	foreach_node(StatsElem, elem, stmt->exprs)
	{
		if (elem->name != NULL && get_attnum(view, elem->name) <= 0)
			ereport(ERROR,
					(errcode(ERRCODE_UNDEFINED_COLUMN),
					 errmsg("column \"%s\" does not exist", elem->name)));
	}
	transformStatsStmt(view, copyObject(stmt), queryString);
}

static char *
choose_statistics_name(Oid view, List *exprs, Oid schema)
{
	char		columns[NAMEDATALEN * 2];
	int			length = 0;
	char		label[NAMEDATALEN];

	columns[0] = '\0';
	foreach_node(StatsElem, elem, exprs)
	{
		if (length > 0)
			columns[length++] = '_';
		strlcpy(columns + length, elem->name != NULL ? elem->name : "expr", NAMEDATALEN);
		length += strlen(columns + length);
		if (length >= NAMEDATALEN)
			break;
	}
	strlcpy(label, "stat", sizeof(label));
	for (int pass = 1;; pass++)
	{
		char	   *candidate = makeObjectName(get_rel_name(view), columns, label);

		if (!SearchSysCacheExists2(STATEXTNAMENSP, CStringGetDatum(candidate), ObjectIdGetDatum(schema)))
			return candidate;
		snprintf(label, sizeof(label), "stat%d", pass);
	}
}

static bool
is_storage_option(AlterTableCmd *cmd)
{
	switch (cmd->subtype)
	{
		case AT_SetRelOptions:
		case AT_ResetRelOptions:
		case AT_SetStatistics:
		case AT_SetStorage:
		case AT_SetCompression:
		case AT_SetOptions:
		case AT_ResetOptions:
		case AT_ClusterOn:
		case AT_DropCluster:
		case AT_ReplicaIdentity:
		case AT_SetTableSpace:
		case AT_SetAccessMethod:
		case AT_SetLogged:
		case AT_SetUnLogged:
			return true;
		default:
			return false;
	}
}

static bool
is_column_option(AlterTableCmd *cmd)
{
	switch (cmd->subtype)
	{
		case AT_SetStatistics:
		case AT_SetStorage:
		case AT_SetCompression:
		case AT_SetOptions:
		case AT_ResetOptions:
			return true;
		default:
			return false;
	}
}

static bool
is_base_option(AlterTableCmd *cmd)
{
	switch (cmd->subtype)
	{
		case AT_SetRelOptions:
		case AT_ResetRelOptions:
		case AT_SetStorage:
		case AT_SetCompression:
		case AT_SetTableSpace:
		case AT_SetAccessMethod:
		case AT_SetLogged:
		case AT_SetUnLogged:
			return true;
		default:
			return false;
	}
}

static void
check_option_targets(AlterTableStmt *stmt, Oid view, Oid data)
{
	foreach_node(AlterTableCmd, cmd, stmt->cmds)
	{
		const char *index_name = option_index_name(cmd);

		if (is_column_option(cmd) && cmd->name != NULL && get_attnum(view, cmd->name) <= 0)
			ereport(ERROR,
					(errcode(ERRCODE_UNDEFINED_COLUMN),
					 errmsg("column \"%s\" of relation \"%s\" does not exist", cmd->name, get_rel_name(view))));
		if (index_name != NULL && !OidIsValid(rowbranch_table_index(view, data, index_name)))
			ereport(ERROR,
					(errcode(ERRCODE_UNDEFINED_OBJECT),
					 errmsg("index \"%s\" for table \"%s\" does not exist", index_name, get_rel_name(view))));
		if (cmd->subtype == AT_SetLogged || cmd->subtype == AT_SetUnLogged)
		{
			Oid			argtypes[2] = {REGCLASSOID, BOOLOID};
			Datum		args[2] = {ObjectIdGetDatum(view), BoolGetDatum(cmd->subtype == AT_SetLogged)};

			rowbranch_bookkeeping("SELECT rowbranch.check_persistence($1, $2)", 2, argtypes, args);
		}
	}
}

static const char *
option_index_name(AlterTableCmd *cmd)
{
	if (cmd->subtype == AT_ClusterOn)
		return cmd->name;
	if (cmd->subtype == AT_ReplicaIdentity && castNode(ReplicaIdentityStmt, cmd->def)->identity_type == REPLICA_IDENTITY_INDEX)
		return castNode(ReplicaIdentityStmt, cmd->def)->name;
	return NULL;
}

static void
name_storage_indexes(AlterTableStmt *rewritten, Oid view, Oid data)
{
	foreach_node(AlterTableCmd, cmd, rewritten->cmds)
	{
		const char *index_name = option_index_name(cmd);
		char	   *storage_name;

		if (index_name == NULL)
			continue;
		storage_name = get_rel_name(rowbranch_table_index(view, data, index_name));
		if (cmd->subtype == AT_ClusterOn)
			cmd->name = storage_name;
		else
			castNode(ReplicaIdentityStmt, cmd->def)->name = storage_name;
	}
}

static AlterTableStmt *
storage_stmt(AlterTableStmt *stmt, Oid relid, bool for_data)
{
	AlterTableStmt *rewritten = copyObject(stmt);

	rewritten->relation = makeRangeVar("rowbranch", get_rel_name(relid), stmt->relation->location);
	rewritten->relation->inh = stmt->relation->inh;
	rewritten->cmds = NIL;
	foreach_node(AlterTableCmd, cmd, stmt->cmds)
	{
		if (for_data || is_base_option(cmd))
			rewritten->cmds = lappend(rewritten->cmds, copyObject(cmd));
	}
	return rewritten;
}

static void
keep_fillfactor(Oid data, PlannedStmt *pstmt, const char *queryString, ParamListInfo params, QueryEnvironment *queryEnv)
{
	AlterTableStmt *stmt;
	AlterTableCmd *cmd;

	if (has_fillfactor(data))
		return;
	cmd = makeNode(AlterTableCmd);
	cmd->subtype = AT_SetRelOptions;
	cmd->def = (Node *) list_make1(makeDefElem("fillfactor", (Node *) makeInteger(50), -1));
	stmt = makeNode(AlterTableStmt);
	stmt->relation = makeRangeVar("rowbranch", get_rel_name(data), -1);
	stmt->objtype = OBJECT_TABLE;
	stmt->cmds = list_make1(cmd);
	alter_storage(stmt, data, pstmt, queryString, params, queryEnv);
}

static bool
has_fillfactor(Oid relid)
{
	HeapTuple	tuple = SearchSysCache1(RELOID, ObjectIdGetDatum(relid));
	bool		isnull;
	Datum		options;
	bool		found = false;

	if (!HeapTupleIsValid(tuple))
		elog(ERROR, "cache lookup failed for relation %u", relid);
	options = SysCacheGetAttr(RELOID, tuple, Anum_pg_class_reloptions, &isnull);
	if (!isnull)
	{
		foreach_node(DefElem, option, untransformRelOptions(options))
			found |= option->defnamespace == NULL && strcmp(option->defname, "fillfactor") == 0;
	}
	ReleaseSysCache(tuple);
	return found;
}
