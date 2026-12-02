#include "postgres.h"

#include "access/genam.h"
#include "access/htup_details.h"
#include "access/relation.h"
#include "access/stratnum.h"
#include "access/xact.h"
#include "catalog/namespace.h"
#include "catalog/objectaccess.h"
#include "catalog/pg_am_d.h"
#include "catalog/pg_attribute.h"
#include "catalog/pg_class.h"
#include "catalog/pg_constraint.h"
#include "catalog/pg_inherits.h"
#include "catalog/pg_namespace_d.h"
#include "catalog/pg_type_d.h"
#include "commands/defrem.h"
#include "commands/extension.h"
#include "executor/spi.h"
#include "fmgr.h"
#include "miscadmin.h"
#include "nodes/makefuncs.h"
#include "parser/parse_coerce.h"
#include "storage/lmgr.h"
#include "tcop/utility.h"
#include "utils/acl.h"
#include "utils/array.h"
#include "utils/builtins.h"
#include "utils/guc.h"
#include "utils/inval.h"
#include "utils/lsyscache.h"
#include "utils/rel.h"
#include "utils/snapmgr.h"
#include "utils/syscache.h"

#include "alter.h"
#include "constraints.h"
#include "deferred.h"
#include "fkeys.h"
#include "indexes.h"
#include "upsert.h"
#include "writer.h"

typedef struct KeySide
{
	int			count;
	char	   *names[INDEX_MAX_KEYS];
	Oid			types[INDEX_MAX_KEYS];
	Oid			collations[INDEX_MAX_KEYS];
	Oid			opfamilies[INDEX_MAX_KEYS];
	Oid			opcintypes[INDEX_MAX_KEYS];
} KeySide;

typedef struct KeyPlan
{
	Oid			child;
	Oid			child_store;
	Oid			parent;
	Oid			parent_data;
	char	   *name;
	KeySide		fk;
	KeySide		pk;
	KeySide		delete_set;
	Datum		pf[INDEX_MAX_KEYS];
	Datum		pp[INDEX_MAX_KEYS];
	Datum		ff[INDEX_MAX_KEYS];
} KeyPlan;

typedef struct PlainDrop
{
	Oid			rel;
	AttrNumber	attnum;
	char	   *column;
	bool		cascade;
} PlainDrop;

static Oid	plain_parent(KeyPlan *plan);
static bool is_plain_parent(KeyPlan *plan);
static void check_kind(KeyPlan *plan, Constraint *constraint);
static bool is_checking_action(char action);
static void refuse_key(KeyPlan *plan, const char *what);
static void check_persistence(KeyPlan *plan);
static char *key_name(KeyPlan *plan, Constraint *constraint);
static bool is_name_used(KeyPlan *plan, const char *name);
static char *name_addition(List *columns);
static List *text_array_names(ArrayType *array);
static void key_columns(Oid relid, List *names, KeySide *side);
static void delete_set_columns(KeyPlan *plan, List *names);
static void referenced_columns(KeyPlan *plan, List *names);
static void primary_key_of(KeyPlan *plan, KeySide *side);
static bool is_matching_key(KeyPlan *plan, Oid indexoid, KeySide *named, bool *found_deferrable);
static bool is_storage_column(KeyPlan *plan, AttrNumber attnum);
static void check_references(KeyPlan *plan, Oid role);
static void check_generated(KeyPlan *plan, Constraint *constraint);
static void key_operators(KeyPlan *plan, List *fk_names, List *pk_names);
static void check_collations(KeyPlan *plan, int column);
static void check_operator(KeyPlan *plan, Oid operator);
static void record_key(KeyPlan *plan, Constraint *constraint);
static ArrayType *name_array(KeySide *side);
static bool is_plain_key_command(Oid relid, AlterTableCmd *cmd);
static bool is_dropped_with_column(Oid relid, AlterTableCmd *cmd, List *earlier);
static bool is_new_column_with_key(Oid relid, AlterTableCmd *cmd);
static bool is_key_to_branched(Constraint *constraint);
static ArrayType *retyped_columns(List *cmds);
static void forget_plain_parent(Oid relid, bool cascade, List *named);
static bool is_column_dropped(Oid rel, AttrNumber attnum);
static void watch_relation_drops(ObjectAccessType access, Oid classId, Oid objectId, int subId, void *arg);
static bool is_cascading(Node *stmt);
static ArrayType *oid_list_array(List *oids);
static ArrayType *text_list_array(List *names);

static object_access_hook_type prev_object_access_hook = NULL;
static KeyDrops *key_drops = NULL;
static int	own_ddl_depth = 0;

PG_FUNCTION_INFO_V1(rowbranch_check_key_types);
PG_FUNCTION_INFO_V1(rowbranch_referenced_keys);

void
rowbranch_add_foreign_key(Oid child, Constraint *constraint)
{
	KeyPlan		plan;
	Oid			child_data = rowbranch_data_of(child);

	memset(&plan, 0, sizeof(plan));
	plan.child = child;
	plan.child_store = OidIsValid(child_data) ? child_data : child;
	plan.parent = RangeVarGetRelid(constraint->pktable, NoLock, false);
	plan.parent_data = rowbranch_data_of(plan.parent);
	if (!OidIsValid(plan.parent_data))
		plan.parent_data = plain_parent(&plan);
	check_kind(&plan, constraint);
	plan.name = key_name(&plan, constraint);
	check_persistence(&plan);
	LockRelationOid(plan.child_store, ShareRowExclusiveLock);
	LockRelationOid(plan.parent, ShareRowExclusiveLock);
	LockRelationOid(plan.parent_data, ShareRowExclusiveLock);
	key_columns(child, constraint->fk_attrs, &plan.fk);
	delete_set_columns(&plan, constraint->fk_del_set_cols);
	referenced_columns(&plan, constraint->pk_attrs);
	check_references(&plan, GetUserId());
	check_generated(&plan, constraint);
	key_operators(&plan, constraint->fk_attrs, constraint->pk_attrs);
	record_key(&plan, constraint);
	if (OidIsValid(child_data))
		CacheInvalidateRelcacheByRelid(child);
	CacheInvalidateRelcacheByRelid(plan.parent);
	CommandCounterIncrement();
}

Datum
rowbranch_check_key_types(PG_FUNCTION_ARGS)
{
	KeyPlan		plan;

	memset(&plan, 0, sizeof(plan));
	plan.child = PG_GETARG_OID(0);
	plan.child_store = plan.child;
	plan.parent = PG_GETARG_OID(1);
	plan.parent_data = rowbranch_data_of(plan.parent);
	if (!OidIsValid(plan.parent_data))
		plan.parent_data = plan.parent;
	plan.name = text_to_cstring(PG_GETARG_TEXT_PP(2));
	key_columns(plan.child, text_array_names(PG_GETARG_ARRAYTYPE_P(3)), &plan.fk);
	referenced_columns(&plan, text_array_names(PG_GETARG_ARRAYTYPE_P(4)));
	check_references(&plan, rowbranch_code_role());
	key_operators(&plan, NIL, NIL);
	PG_RETURN_VOID();
}

Datum
rowbranch_referenced_keys(PG_FUNCTION_ARGS)
{
	Oid			owner = PG_GETARG_OID(0);
	char	   *query = text_to_cstring(PG_GETARG_TEXT_PP(1));
	Datum		keys = PG_GETARG_DATUM(2);
	Oid			argtype = RECORDARRAYOID;
	int			save_nestlevel = NewGUCNestLevel();
	Datum		referenced;
	bool		isnull;

	SPI_connect();
	rowbranch_caller_code_begin(owner);
	PG_TRY();
	{
		SPIPlanPtr	serial_plan = SPI_prepare(query, 1, &argtype);
		Snapshot	latest = InvalidSnapshot;

		if (IsolationUsesXactSnapshot())
		{
			CommandCounterIncrement();
			latest = GetLatestSnapshot();
		}
		if (serial_plan == NULL || SPI_execute_snapshot(serial_plan, &keys, NULL, latest, InvalidSnapshot, false, true, 1) != SPI_OK_SELECT ||
			SPI_processed != 1)
			elog(ERROR, "%s returned no row", query);
	}
	PG_FINALLY();
	{
		rowbranch_table_code_end();
	}
	PG_END_TRY();
	referenced = SPI_getbinval(SPI_tuptable->vals[0], SPI_tuptable->tupdesc, 1, &isnull);
	if (!isnull)
		referenced = SPI_datumTransfer(referenced, false, -1);
	SPI_finish();
	AtEOXact_GUC(false, save_nestlevel);
	if (isnull)
		PG_RETURN_NULL();
	PG_RETURN_DATUM(referenced);
}

bool
rowbranch_drop_foreign_key(Oid child, const char *name)
{
	Oid			child_data = rowbranch_data_of(child);
	Oid			argtypes[2] = {REGCLASSOID, TEXTOID};
	Datum		args[2];
	Oid			parent;

	args[0] = ObjectIdGetDatum(OidIsValid(child_data) ? child_data : child);
	args[1] = CStringGetTextDatum(name);
	parent = DatumGetObjectId(rowbranch_bookkeeping("SELECT rowbranch.drop_foreign_key($1, $2::name)", 2, argtypes, args));
	if (!OidIsValid(parent))
		return false;
	if (OidIsValid(child_data))
		CacheInvalidateRelcacheByRelid(child);
	CacheInvalidateRelcacheByRelid(parent);
	CommandCounterIncrement();
	return true;
}

void
rowbranch_rename_foreign_key(Oid view, const char *name, const char *newname)
{
	Oid			data = rowbranch_data_of(view);
	Oid			argtypes[3] = {REGCLASSOID, NAMEOID, NAMEOID};
	Datum		args[3];
	Oid			parent;

	args[0] = ObjectIdGetDatum(OidIsValid(data) ? data : view);
	args[1] = DirectFunctionCall1(namein, CStringGetDatum(name));
	args[2] = DirectFunctionCall1(namein, CStringGetDatum(newname));
	rowbranch_rename_deferral(view, name, newname);
	parent = DatumGetObjectId(rowbranch_bookkeeping("SELECT rowbranch.rename_foreign_key($1, $2, $3)", 3, argtypes, args));
	CacheInvalidateRelcacheByRelid(view);
	CacheInvalidateRelcacheByRelid(parent);
	CommandCounterIncrement();
}

void
rowbranch_defer_foreign_key(Oid view, const char *name, char deferral)
{
	Oid			argtypes[3] = {REGCLASSOID, NAMEOID, CHAROID};
	Datum		args[3];
	Oid			parent;

	args[0] = ObjectIdGetDatum(rowbranch_data_of(view));
	args[1] = DirectFunctionCall1(namein, CStringGetDatum(name));
	args[2] = CharGetDatum(deferral);
	parent = DatumGetObjectId(rowbranch_bookkeeping("SELECT rowbranch.defer_foreign_key($1, $2, $3)", 3, argtypes, args));
	CacheInvalidateRelcacheByRelid(view);
	CacheInvalidateRelcacheByRelid(parent);
	CommandCounterIncrement();
}

bool
rowbranch_validate_foreign_key(Oid view, const char *name)
{
	Oid			data = rowbranch_data_of(view);
	Oid			argtypes[2] = {REGCLASSOID, TEXTOID};
	Datum		args[2];
	Oid			parent;

	args[0] = ObjectIdGetDatum(data);
	args[1] = CStringGetTextDatum(name);
	parent = DatumGetObjectId(rowbranch_bookkeeping("SELECT (SELECT k.parent FROM rowbranch.foreign_keys k WHERE k.child = $1 AND k.name = $2::name)",
													2, argtypes, args));
	if (!OidIsValid(parent))
		return false;
	LockRelationOid(data, ShareUpdateExclusiveLock);
	LockRelationOid(base_of(data), ShareUpdateExclusiveLock);
	LockRelationOid(parent, RowShareLock);
	rowbranch_check_keys_as_caller("SELECT rowbranch.validate_foreign_key($1, $2::name)", 2, argtypes, args);
	return true;
}

void
rowbranch_check_keys_as_caller(const char *sql, int nargs, Oid *argtypes, Datum *args)
{
	rowbranch_caller_code_begin(GetUserId());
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

bool
rowbranch_has_foreign_key(Oid store, const char *name)
{
	Oid			argtypes[2] = {REGCLASSOID, TEXTOID};
	Datum		args[2];

	args[0] = ObjectIdGetDatum(store);
	args[1] = CStringGetTextDatum(name);
	return DatumGetBool(rowbranch_bookkeeping("SELECT EXISTS (SELECT 1 FROM rowbranch.foreign_keys k WHERE k.child = $1 AND k.name = $2::name)",
											  2, argtypes, args));
}

AlterTableStmt *
rowbranch_plain_keys_split(AlterTableStmt *stmt, List **keys, Oid *relid)
{
	AlterTableStmt *rest;
	char		relkind;

	*keys = NIL;
	*relid = InvalidOid;
	if (stmt->relation == NULL || stmt->objtype != OBJECT_TABLE || !OidIsValid(get_namespace_oid("rowbranch", true)))
		return stmt;
	*relid = RangeVarGetRelid(stmt->relation, NoLock, true);
	relkind = OidIsValid(*relid) ? get_rel_relkind(*relid) : '\0';
	if (relkind != RELKIND_RELATION && relkind != RELKIND_PARTITIONED_TABLE)
		return stmt;
	rest = copyObject(stmt);
	rest->cmds = NIL;
	foreach_node(AlterTableCmd, cmd, stmt->cmds)
	{
		if (is_plain_key_command(*relid, cmd) && !is_dropped_with_column(*relid, cmd, rest->cmds))
			*keys = lappend(*keys, cmd);
		else if (is_new_column_with_key(*relid, cmd))
		{
			AlterTableCmd *bare = copyObject(cmd);

			*keys = list_concat(*keys, rowbranch_take_column_keys(castNode(ColumnDef, bare->def), is_key_to_branched));
			rest->cmds = lappend(rest->cmds, bare);
		}
		else
			rest->cmds = lappend(rest->cmds, cmd);
	}
	if (*keys == NIL)
		return stmt;
	return rest->cmds == NIL ? NULL : rest;
}

void
rowbranch_plain_keys_run(Oid relid, List *keys)
{
	List	   *dropped = NIL;

	PreventCommandIfReadOnly("ALTER TABLE");
	PreventCommandIfParallelMode("ALTER TABLE");
	PreventCommandDuringRecovery("ALTER TABLE");
	if (!object_ownercheck(RelationRelationId, relid, GetUserId()))
		aclcheck_error(ACLCHECK_NOT_OWNER, OBJECT_TABLE, get_rel_name(relid));
	CommandCounterIncrement();
	foreach_node(AlterTableCmd, cmd, keys)
	{
		if (cmd->subtype == AT_DropConstraint)
		{
			bool		is_named_before = list_member(dropped, makeString(cmd->name));

			LockRelationOid(relid, AccessExclusiveLock);
			dropped = lappend(dropped, makeString(cmd->name));
			rowbranch_check_key_parent_not_in_use(relid, cmd->name);
			if (rowbranch_drop_foreign_key(relid, cmd->name) || !is_named_before)
				continue;
			if (!cmd->missing_ok)
				ereport(ERROR,
						(errcode(ERRCODE_UNDEFINED_OBJECT),
						 errmsg("constraint \"%s\" of relation \"%s\" does not exist", cmd->name, get_rel_name(relid))));
			ereport(NOTICE,
					(errmsg("constraint \"%s\" of relation \"%s\" does not exist, skipping", cmd->name, get_rel_name(relid))));
		}
		else
		{
			if (get_rel_relkind(relid) == RELKIND_PARTITIONED_TABLE || get_rel_relispartition(relid))
				ereport(ERROR,
						(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
						 errmsg("a foreign key to a branched table cannot come from partitioned table or partition \"%s\"",
								get_rel_name(relid))));
			LockRelationOid(relid, ShareRowExclusiveLock);
			rowbranch_add_foreign_key(relid, castNode(Constraint, cmd->def));
		}
	}
}

void
rowbranch_forget_plain_children(DropStmt *stmt)
{
	Oid			argtypes[1] = {OIDOID};
	Datum		args[1];

	List	   *named = NIL;

	if (stmt->removeType != OBJECT_TABLE || !OidIsValid(get_namespace_oid("rowbranch", true)))
		return;
	foreach_node(List, name, stmt->objects)
	{
		Oid			relid = RangeVarGetRelid(makeRangeVarFromNameList(name), NoLock, true);

		if (OidIsValid(relid))
			named = lappend_oid(named, relid);
	}
	foreach_oid(relid, named)
	{
		char		relkind = get_rel_relkind(relid);

		if (relkind != RELKIND_RELATION && relkind != RELKIND_PARTITIONED_TABLE)
			continue;
		if (rowbranch_is_in_use(relid) && object_ownercheck(RelationRelationId, relid, GetUserId()))
			rowbranch_refuse_in_use(get_rel_name(relid), "DROP TABLE");
		args[0] = ObjectIdGetDatum(relid);
		if (DatumGetBool(rowbranch_bookkeeping("SELECT EXISTS (SELECT 1 FROM rowbranch.foreign_keys k WHERE k.child::oid = $1)",
											   1, argtypes, args)))
		{
			PreventCommandIfReadOnly("DROP TABLE");
			PreventCommandIfParallelMode("DROP TABLE");
			PreventCommandDuringRecovery("DROP TABLE");
			rowbranch_bookkeeping("SELECT rowbranch.forget_plain_child($1)", 1, argtypes, args);
		}
		forget_plain_parent(relid, stmt->behavior == DROP_CASCADE, named);
	}
}

void
rowbranch_rename_plain_column(RenameStmt *stmt)
{
	Oid			argtypes[3] = {OIDOID, TEXTOID, TEXTOID};
	Datum		args[3];
	Oid			relid;
	List	   *renamed;

	if (stmt->renameType != OBJECT_COLUMN || stmt->relation == NULL || !OidIsValid(get_namespace_oid("rowbranch", true)))
		return;
	relid = RangeVarGetRelid(stmt->relation, NoLock, true);
	if (!OidIsValid(relid))
		return;
	renamed = stmt->relation->inh ? find_all_inheritors(relid, NoLock, NULL) : list_make1_oid(relid);
	args[1] = CStringGetTextDatum(stmt->subname);
	args[2] = CStringGetTextDatum(stmt->newname);
	foreach_oid(rel, renamed)
	{
		if (get_rel_relkind(rel) != RELKIND_RELATION || OidIsValid(rowbranch_data_of(rel)))
			continue;
		args[0] = ObjectIdGetDatum(rel);
		rowbranch_bookkeeping("SELECT rowbranch.rename_plain_column($1, $2, $3)", 3, argtypes, args);
	}
}

List *
rowbranch_plain_drops_begin(AlterTableStmt *stmt, Oid relid)
{
	List	   *drops = NIL;
	List	   *reached = NIL;

	if (!OidIsValid(relid))
		return NIL;
	foreach_node(AlterTableCmd, cmd, stmt->cmds)
	{
		if (cmd->subtype != AT_DropColumn)
			continue;
		if (reached == NIL)
			reached = stmt->relation->inh ? find_all_inheritors(relid, NoLock, NULL) : list_make1_oid(relid);
		foreach_oid(rel, reached)
		{
			AttrNumber	attnum = get_attnum(rel, cmd->name);
			PlainDrop  *drop;

			if (attnum <= 0 || get_rel_relkind(rel) != RELKIND_RELATION || OidIsValid(rowbranch_data_of(rel)))
				continue;
			drop = palloc(sizeof(PlainDrop));
			drop->rel = rel;
			drop->attnum = attnum;
			drop->column = cmd->name;
			drop->cascade = cmd->behavior == DROP_CASCADE;
			drops = lappend(drops, drop);
		}
	}
	return drops;
}

void
rowbranch_plain_drops_end(List *drops)
{
	Oid			argtypes[3] = {REGCLASSOID, TEXTOID, BOOLOID};
	Datum		args[3];

	if (drops != NIL)
		CommandCounterIncrement();
	foreach_ptr(PlainDrop, drop, drops)
	{
		if (!is_column_dropped(drop->rel, drop->attnum))
			continue;
		args[0] = ObjectIdGetDatum(drop->rel);
		args[1] = CStringGetTextDatum(drop->column);
		args[2] = BoolGetDatum(drop->cascade);
		rowbranch_bookkeeping("SELECT rowbranch.drop_column_keys($1, ARRAY[$2::name], $3)", 3, argtypes, args);
		CommandCounterIncrement();
	}
}

void
rowbranch_plain_unique_drops(AlterTableStmt *stmt, Oid relid)
{
	if (!OidIsValid(relid) || get_rel_relkind(relid) != RELKIND_RELATION || !object_ownercheck(RelationRelationId, relid, GetUserId()))
		return;
	foreach_node(AlterTableCmd, cmd, stmt->cmds)
	{
		Oid			conoid;
		char		contype;
		Oid			index;

		if (cmd->subtype != AT_DropConstraint)
			continue;
		conoid = get_relation_constraint_oid(relid, cmd->name, true);
		if (!OidIsValid(conoid))
			continue;
		contype = get_constraint_type(conoid);
		index = get_constraint_index(conoid);
		if ((contype != CONSTRAINT_PRIMARY && contype != CONSTRAINT_UNIQUE) || !OidIsValid(index))
			continue;
		LockRelationOid(relid, AccessExclusiveLock);
		rowbranch_drop_unique_keys(index, psprintf("constraint %s on table %s", cmd->name, get_rel_name(relid)),
								   cmd->behavior == DROP_CASCADE);
	}
}

void
rowbranch_drop_unique_keys(Oid index, const char *object, bool cascade)
{
	Oid			argtypes[3] = {OIDOID, TEXTOID, BOOLOID};
	Datum		args[3];
	Datum	   *touched;
	int			count;

	if (own_ddl_depth > 0 || !OidIsValid(get_extension_oid("pg_rowbranch", true)) ||
		!OidIsValid(get_relname_relid("foreign_keys", get_namespace_oid("rowbranch", true))))
		return;
	args[0] = ObjectIdGetDatum(index);
	args[1] = CStringGetTextDatum(object);
	args[2] = BoolGetDatum(cascade);
	deconstruct_array_builtin(DatumGetArrayTypeP(rowbranch_bookkeeping("SELECT rowbranch.drop_unique_keys($1, $2, $3)", 3, argtypes, args)),
							  OIDOID, &touched, NULL, &count);
	for (int i = 0; i < count; i++)
		CacheInvalidateRelcacheByRelid(DatumGetObjectId(touched[i]));
	if (count > 0)
		CommandCounterIncrement();
}

void
rowbranch_own_ddl_begin(void)
{
	own_ddl_depth++;
}

void
rowbranch_own_ddl_end(void)
{
	own_ddl_depth--;
}

static bool
is_column_dropped(Oid rel, AttrNumber attnum)
{
	HeapTuple	tuple = SearchSysCache2(ATTNUM, ObjectIdGetDatum(rel), Int16GetDatum(attnum));
	bool		dropped;

	if (!HeapTupleIsValid(tuple))
		return false;
	dropped = ((Form_pg_attribute) GETSTRUCT(tuple))->attisdropped;
	ReleaseSysCache(tuple);
	return dropped;
}

void
rowbranch_fkeys_init(void)
{
	prev_object_access_hook = object_access_hook;
	object_access_hook = watch_relation_drops;
}

void
rowbranch_key_drops_begin(KeyDrops *drops)
{
	drops->tables = NIL;
	drops->table_names = NIL;
	drops->column_rels = NIL;
	drops->column_names = NIL;
	drops->cxt = CurrentMemoryContext;
	drops->outer = key_drops;
	key_drops = drops;
}

void
rowbranch_key_drops_end(KeyDrops *drops)
{
	key_drops = drops->outer;
}

void
rowbranch_forget_dropped_keys(KeyDrops *drops, Node *stmt)
{
	Oid			argtypes[5] = {OIDARRAYOID, TEXTARRAYOID, OIDARRAYOID, TEXTARRAYOID, BOOLOID};
	Datum		args[5];

	if (drops->tables == NIL && drops->column_rels == NIL)
		return;
	if (!OidIsValid(get_extension_oid("pg_rowbranch", true)) ||
		!OidIsValid(get_relname_relid("foreign_keys", get_namespace_oid("rowbranch", true))))
		return;
	CommandCounterIncrement();
	args[0] = PointerGetDatum(oid_list_array(drops->tables));
	args[1] = PointerGetDatum(text_list_array(drops->table_names));
	args[2] = PointerGetDatum(oid_list_array(drops->column_rels));
	args[3] = PointerGetDatum(text_list_array(drops->column_names));
	args[4] = BoolGetDatum(is_cascading(stmt));
	rowbranch_bookkeeping("SELECT rowbranch.forget_dropped_keys($1, $2, $3, $4, $5)", 5, argtypes, args);
	CommandCounterIncrement();
}

static void
watch_relation_drops(ObjectAccessType access, Oid classId, Oid objectId, int subId, void *arg)
{
	char	   *name;
	MemoryContext caller;

	if (prev_object_access_hook)
		prev_object_access_hook(access, classId, objectId, subId, arg);
	if (access != OAT_DROP || classId != RelationRelationId || key_drops == NULL || subId < 0 ||
		get_rel_relkind(objectId) != RELKIND_RELATION)
		return;
	name = subId == 0 ? get_rel_name(objectId) : get_attname(objectId, (AttrNumber) subId, true);
	if (name == NULL)
		return;
	caller = MemoryContextSwitchTo(key_drops->cxt);
	if (subId == 0)
	{
		key_drops->tables = lappend_oid(key_drops->tables, objectId);
		key_drops->table_names = lappend(key_drops->table_names, pstrdup(name));
	}
	else
	{
		key_drops->column_rels = lappend_oid(key_drops->column_rels, objectId);
		key_drops->column_names = lappend(key_drops->column_names, pstrdup(name));
	}
	MemoryContextSwitchTo(caller);
}

static bool
is_cascading(Node *stmt)
{
	if (IsA(stmt, DropStmt))
		return ((DropStmt *) stmt)->behavior == DROP_CASCADE;
	if (IsA(stmt, DropOwnedStmt))
		return ((DropOwnedStmt *) stmt)->behavior == DROP_CASCADE;
	if (IsA(stmt, AlterTableStmt))
	{
		foreach_node(AlterTableCmd, cmd, ((AlterTableStmt *) stmt)->cmds)
		{
			if (cmd->behavior == DROP_CASCADE)
				return true;
		}
		return false;
	}
	return true;
}

static ArrayType *
oid_list_array(List *oids)
{
	Datum	   *items = palloc(sizeof(Datum) * Max(list_length(oids), 1));
	int			count = 0;

	foreach_oid(oid, oids)
		items[count++] = ObjectIdGetDatum(oid);
	return construct_array_builtin(items, count, OIDOID);
}

static ArrayType *
text_list_array(List *names)
{
	Datum	   *items = palloc(sizeof(Datum) * Max(list_length(names), 1));
	int			count = 0;

	foreach_ptr(char, name, names)
		items[count++] = CStringGetTextDatum(name);
	return construct_array_builtin(items, count, TEXTOID);
}

void
rowbranch_check_retyped_keys(AlterTableStmt *stmt)
{
	Oid			argtypes[2] = {REGCLASSOID, TEXTARRAYOID};
	Datum		args[2];
	ArrayType  *columns = retyped_columns(stmt->cmds);
	Oid			relid;

	if (columns == NULL || stmt->relation == NULL || !OidIsValid(get_namespace_oid("rowbranch", true)))
		return;
	relid = RangeVarGetRelid(stmt->relation, NoLock, true);
	if (!OidIsValid(relid))
		return;
	CommandCounterIncrement();
	args[1] = PointerGetDatum(columns);
	foreach_oid(rel, find_all_inheritors(relid, NoLock, NULL))
	{
		Oid			data = rowbranch_data_of(rel);

		args[0] = ObjectIdGetDatum(OidIsValid(data) ? data : rel);
		rowbranch_check_keys_as_caller("SELECT rowbranch.check_retyped_keys($1, $2)", 2, argtypes, args);
	}
}

static ArrayType *
retyped_columns(List *cmds)
{
	Datum	   *names = palloc(sizeof(Datum) * list_length(cmds));
	int			count = 0;

	foreach_node(AlterTableCmd, cmd, cmds)
	{
		if (cmd->subtype == AT_AlterColumnType)
			names[count++] = CStringGetTextDatum(quote_identifier(cmd->name));
	}
	return count == 0 ? NULL : construct_array_builtin(names, count, TEXTOID);
}

static void
forget_plain_parent(Oid relid, bool cascade, List *named)
{
	Oid			argtypes[3] = {OIDOID, BOOLOID, OIDARRAYOID};
	Datum		args[3];
	Datum	   *oids = palloc(sizeof(Datum) * list_length(named));
	int			count = 0;

	args[0] = ObjectIdGetDatum(relid);
	if (!DatumGetBool(rowbranch_bookkeeping("SELECT EXISTS (SELECT 1 FROM rowbranch.foreign_keys k WHERE k.parent::oid = $1)",
											1, argtypes, args)))
		return;
	PreventCommandIfReadOnly("DROP TABLE");
	PreventCommandIfParallelMode("DROP TABLE");
	PreventCommandDuringRecovery("DROP TABLE");
	foreach_oid(other, named)
		oids[count++] = ObjectIdGetDatum(other);
	args[1] = BoolGetDatum(cascade);
	args[2] = PointerGetDatum(construct_array_builtin(oids, count, OIDOID));
	rowbranch_bookkeeping("SELECT rowbranch.forget_plain_parent($1, $2, $3)", 3, argtypes, args);
}

static Oid
plain_parent(KeyPlan *plan)
{
	char		relkind = get_rel_relkind(plan->parent);

	if (relkind == RELKIND_PARTITIONED_TABLE || (relkind == RELKIND_RELATION && get_rel_relispartition(plan->parent)))
		ereport(ERROR,
				(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
				 errmsg("a foreign key of branched table \"%s\" cannot reference partitioned table or partition \"%s\"",
						get_rel_name(plan->child), get_rel_name(plan->parent))));
	if (relkind != RELKIND_RELATION)
		ereport(ERROR,
				(errcode(ERRCODE_WRONG_OBJECT_TYPE),
				 errmsg("referenced relation \"%s\" is not a table", get_rel_name(plan->parent))));
	return plan->parent;
}

static bool
is_plain_parent(KeyPlan *plan)
{
	return plan->parent_data == plan->parent;
}

static void
check_kind(KeyPlan *plan, Constraint *constraint)
{
	if (!constraint->is_enforced)
		refuse_key(plan, "be NOT ENFORCED");
	if (!constraint->initially_valid && plan->child_store == plan->child)
		refuse_key(plan, "be NOT VALID when it comes from a table that is not branched");
	if ((constraint->deferrable || constraint->initdeferred) && plan->child_store == plan->child)
		refuse_key(plan, "be deferrable when it comes from a table that is not branched");
	if (constraint->fk_matchtype != FKCONSTR_MATCH_SIMPLE && constraint->fk_matchtype != FKCONSTR_MATCH_FULL)
		refuse_key(plan, "use a match type other than MATCH SIMPLE or MATCH FULL");
	if (constraint->fk_with_period || constraint->pk_with_period)
		refuse_key(plan, "use PERIOD");
	if (is_plain_parent(plan))
	{
		if (constraint->deferrable || constraint->initdeferred)
			refuse_key(plan, "be deferrable");
		if (!is_checking_action(constraint->fk_upd_action) || !is_checking_action(constraint->fk_del_action))
			refuse_key(plan, "have an ON UPDATE or ON DELETE action other than NO ACTION or RESTRICT");
		return;
	}
	if (plan->child_store == plan->child &&
		(!is_checking_action(constraint->fk_upd_action) || !is_checking_action(constraint->fk_del_action)))
		refuse_key(plan, "have an ON UPDATE or ON DELETE action other than NO ACTION or RESTRICT when it comes from a table that is not branched");
}

static bool
is_checking_action(char action)
{
	return action == FKCONSTR_ACTION_NOACTION || action == FKCONSTR_ACTION_RESTRICT;
}

static void
refuse_key(KeyPlan *plan, const char *what)
{
	if (is_plain_parent(plan))
		ereport(ERROR,
				(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
				 errmsg("a foreign key of branched table \"%s\" to table \"%s\", which is not branched, cannot %s",
						get_rel_name(plan->child), get_rel_name(plan->parent), what)));
	ereport(ERROR,
			(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
			 errmsg("a foreign key to branched table \"%s\" cannot %s", get_rel_name(plan->parent), what)));
}

static void
check_persistence(KeyPlan *plan)
{
	char		child = get_rel_persistence(plan->child_store);

	if (child == RELPERSISTENCE_TEMP)
		ereport(ERROR,
				(errcode(ERRCODE_INVALID_TABLE_DEFINITION),
				 errmsg("constraints on temporary tables may reference only temporary tables")));
	if (child == RELPERSISTENCE_PERMANENT && get_rel_persistence(plan->parent_data) != RELPERSISTENCE_PERMANENT)
		ereport(ERROR,
				(errcode(ERRCODE_INVALID_TABLE_DEFINITION),
				 errmsg("constraints on permanent tables may reference only permanent tables")));
}

static char *
key_name(KeyPlan *plan, Constraint *constraint)
{
	char	   *addition;
	char		label[NAMEDATALEN];

	if (constraint->conname != NULL)
	{
		if (is_name_used(plan, constraint->conname))
			ereport(ERROR,
					(errcode(ERRCODE_DUPLICATE_OBJECT),
					 errmsg("constraint \"%s\" for relation \"%s\" already exists", constraint->conname, get_rel_name(plan->child))));
		return constraint->conname;
	}
	addition = name_addition(constraint->fk_attrs);
	strlcpy(label, "fkey", sizeof(label));
	for (int pass = 1;; pass++)
	{
		char	   *candidate = makeObjectName(get_rel_name(plan->child), addition, label);

		if (!ConstraintNameExists(candidate, get_rel_namespace(plan->child)) && !is_name_used(plan, candidate))
			return candidate;
		snprintf(label, sizeof(label), "fkey%d", pass);
	}
}

static bool
is_name_used(KeyPlan *plan, const char *name)
{
	if (plan->child_store != plan->child)
		return rowbranch_is_constraint_name_used(plan->child, plan->child_store, name);
	return ConstraintNameIsUsed(CONSTRAINT_RELATION, plan->child, name) || rowbranch_has_foreign_key(plan->child, name);
}

static char *
name_addition(List *columns)
{
	char		buf[NAMEDATALEN * 2];
	int			buflen = 0;

	buf[0] = '\0';
	foreach_node(String, column, columns)
	{
		if (buflen > 0)
			buf[buflen++] = '_';
		strlcpy(buf + buflen, strVal(column), NAMEDATALEN);
		buflen += strlen(buf + buflen);
		if (buflen >= NAMEDATALEN)
			break;
	}
	return pstrdup(buf);
}

static List *
text_array_names(ArrayType *array)
{
	Datum	   *elems;
	int			count;
	List	   *names = NIL;

	deconstruct_array_builtin(array, TEXTOID, &elems, NULL, &count);
	for (int i = 0; i < count; i++)
		names = lappend(names, makeString(TextDatumGetCString(elems[i])));
	return names;
}

static void
key_columns(Oid relid, List *names, KeySide *side)
{
	foreach_node(String, name, names)
	{
		AttrNumber	attnum = get_attnum(relid, strVal(name));
		int32		typmod;

		if (attnum == InvalidAttrNumber)
			ereport(ERROR,
					(errcode(ERRCODE_UNDEFINED_COLUMN),
					 errmsg("column \"%s\" referenced in foreign key constraint does not exist", strVal(name))));
		if (attnum < 0)
			ereport(ERROR,
					(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
					 errmsg("system columns cannot be used in foreign keys")));
		if (side->count >= INDEX_MAX_KEYS)
			ereport(ERROR,
					(errcode(ERRCODE_TOO_MANY_COLUMNS),
					 errmsg("cannot have more than %d keys in a foreign key", INDEX_MAX_KEYS)));
		side->names[side->count] = pstrdup(strVal(name));
		get_atttypetypmodcoll(relid, attnum, &side->types[side->count], &typmod, &side->collations[side->count]);
		side->count++;
	}
}

static void
delete_set_columns(KeyPlan *plan, List *names)
{
	KeySide		named;

	memset(&named, 0, sizeof(named));
	key_columns(plan->child, names, &named);
	for (int i = 0; i < named.count; i++)
	{
		AttrNumber	attnum = get_attnum(plan->child, named.names[i]);
		bool		is_key_column = false;
		bool		is_repeated = false;

		for (int j = 0; j < plan->fk.count; j++)
			is_key_column |= get_attnum(plan->child, plan->fk.names[j]) == attnum;
		if (!is_key_column)
			ereport(ERROR,
					(errcode(ERRCODE_INVALID_COLUMN_REFERENCE),
					 errmsg("column \"%s\" referenced in ON DELETE SET action must be part of foreign key", named.names[i])));
		for (int j = 0; j < plan->delete_set.count; j++)
			is_repeated |= get_attnum(plan->child, plan->delete_set.names[j]) == attnum;
		if (!is_repeated)
			plan->delete_set.names[plan->delete_set.count++] = named.names[i];
	}
}

static void
referenced_columns(KeyPlan *plan, List *names)
{
	KeySide		named;
	Relation	rel;
	List	   *indexes;
	bool		found_deferrable = false;

	if (names == NIL)
	{
		primary_key_of(plan, &plan->pk);
		return;
	}
	memset(&named, 0, sizeof(named));
	key_columns(plan->parent, names, &named);
	for (int i = 0; i < named.count; i++)
	{
		for (int j = 0; j < i; j++)
		{
			if (strcmp(named.names[i], named.names[j]) == 0)
				ereport(ERROR,
						(errcode(ERRCODE_INVALID_FOREIGN_KEY),
						 errmsg("foreign key referenced-columns list must not contain duplicates")));
		}
	}
	rel = relation_open(plan->parent_data, AccessShareLock);
	indexes = RelationGetIndexList(rel);
	relation_close(rel, AccessShareLock);
	foreach_oid(indexoid, indexes)
	{
		if (is_matching_key(plan, indexoid, &named, &found_deferrable))
		{
			plan->pk = named;
			return;
		}
	}
	if (found_deferrable)
		ereport(ERROR,
				(errcode(ERRCODE_OBJECT_NOT_IN_PREREQUISITE_STATE),
				 errmsg("cannot use a deferrable unique constraint for referenced table \"%s\"", get_rel_name(plan->parent))));
	ereport(ERROR,
			(errcode(ERRCODE_INVALID_FOREIGN_KEY),
			 errmsg("there is no unique constraint matching given keys for referenced table \"%s\"", get_rel_name(plan->parent))));
}

static void
primary_key_of(KeyPlan *plan, KeySide *side)
{
	Relation	rel = relation_open(plan->parent_data, AccessShareLock);
	Oid			indexoid = RelationGetPrimaryKeyIndex(rel, true);
	Relation	index;
	int32		typmod;

	if (!OidIsValid(indexoid))
		ereport(ERROR,
				(errcode(ERRCODE_UNDEFINED_OBJECT),
				 errmsg("there is no primary key for referenced table \"%s\"", get_rel_name(plan->parent))));
	index = index_open(indexoid, AccessShareLock);
	if (!index->rd_index->indimmediate)
		ereport(ERROR,
				(errcode(ERRCODE_OBJECT_NOT_IN_PREREQUISITE_STATE),
				 errmsg("cannot use a deferrable primary key for referenced table \"%s\"", get_rel_name(plan->parent))));
	if (index->rd_rel->relam != BTREE_AM_OID)
		elog(ERROR, "primary key of \"%s\" is not a btree index", RelationGetRelationName(rel));
	for (int i = 0; i < index->rd_index->indnkeyatts; i++)
	{
		AttrNumber	attnum = index->rd_index->indkey.values[i];

		if (is_storage_column(plan, attnum))
			continue;
		side->names[side->count] = get_attname(plan->parent_data, attnum, false);
		get_atttypetypmodcoll(plan->parent_data, attnum, &side->types[side->count], &typmod, &side->collations[side->count]);
		side->opfamilies[side->count] = index->rd_opfamily[i];
		side->opcintypes[side->count] = index->rd_opcintype[i];
		side->count++;
	}
	index_close(index, AccessShareLock);
	relation_close(rel, AccessShareLock);
}

static bool
is_matching_key(KeyPlan *plan, Oid indexoid, KeySide *named, bool *found_deferrable)
{
	Relation	index = index_open(indexoid, AccessShareLock);
	Form_pg_index form = index->rd_index;
	bool		used[INDEX_MAX_KEYS] = {0};
	Oid			opfamilies[INDEX_MAX_KEYS];
	Oid			opcintypes[INDEX_MAX_KEYS];
	int			count = 0;
	bool		matches;
	bool		is_deferred = !is_plain_parent(plan) && rowbranch_index_is_deferred_unique(index);

	matches = (form->indisunique || is_deferred) && form->indisvalid && index->rd_rel->relam == BTREE_AM_OID
		&& RelationGetIndexExpressions(index) == NIL
		&& (is_plain_parent(plan) ? RelationGetIndexPredicate(index) == NIL : rowbranch_index_user_conjuncts(index) == NIL);
	for (int i = 0; matches && i < form->indnkeyatts; i++)
	{
		AttrNumber	attnum = form->indkey.values[i];
		char	   *name;
		int			j = 0;

		if (is_storage_column(plan, attnum))
			continue;
		name = get_attname(form->indrelid, attnum, false);
		while (j < named->count && strcmp(named->names[j], name) != 0)
			j++;
		matches = j < named->count && !used[j];
		if (!matches)
			break;
		used[j] = true;
		opfamilies[j] = index->rd_opfamily[i];
		opcintypes[j] = index->rd_opcintype[i];
		count++;
	}
	matches = matches && count == named->count;
	if (matches && (!form->indimmediate || is_deferred))
	{
		*found_deferrable = true;
		matches = false;
	}
	for (int j = 0; matches && j < named->count; j++)
	{
		named->opfamilies[j] = opfamilies[j];
		named->opcintypes[j] = opcintypes[j];
	}
	index_close(index, AccessShareLock);
	return matches;
}

static bool
is_storage_column(KeyPlan *plan, AttrNumber attnum)
{
	return !is_plain_parent(plan) && attnum > 0 && strcmp(get_attname(plan->parent_data, attnum, false), "rb_branch") == 0;
}

static void
check_references(KeyPlan *plan, Oid role)
{
	AclResult	aclresult = pg_class_aclcheck(plan->parent, role, ACL_REFERENCES);

	if (aclresult == ACLCHECK_OK)
		return;
	for (int i = 0; i < plan->pk.count; i++)
	{
		aclresult = pg_attribute_aclcheck(plan->parent, get_attnum(plan->parent, plan->pk.names[i]), role, ACL_REFERENCES);
		if (aclresult != ACLCHECK_OK)
			aclcheck_error(aclresult, OBJECT_TABLE, get_rel_name(plan->parent));
	}
}

static void
check_generated(KeyPlan *plan, Constraint *constraint)
{
	for (int i = 0; i < plan->fk.count; i++)
	{
		char		generated = get_attgenerated(plan->child_store, get_attnum(plan->child_store, plan->fk.names[i]));

		if (generated == '\0')
			continue;
		if (constraint->fk_upd_action == FKCONSTR_ACTION_SETNULL || constraint->fk_upd_action == FKCONSTR_ACTION_SETDEFAULT ||
			constraint->fk_upd_action == FKCONSTR_ACTION_CASCADE)
			ereport(ERROR,
					(errcode(ERRCODE_SYNTAX_ERROR),
					 errmsg("invalid %s action for foreign key constraint containing generated column", "ON UPDATE")));
		if (constraint->fk_del_action == FKCONSTR_ACTION_SETNULL || constraint->fk_del_action == FKCONSTR_ACTION_SETDEFAULT)
			ereport(ERROR,
					(errcode(ERRCODE_SYNTAX_ERROR),
					 errmsg("invalid %s action for foreign key constraint containing generated column", "ON DELETE")));
		if (generated == ATTRIBUTE_GENERATED_VIRTUAL)
			ereport(ERROR,
					(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
					 errmsg("foreign key constraints on virtual generated columns are not supported")));
	}
}

static void
key_operators(KeyPlan *plan, List *fk_names, List *pk_names)
{
	if (plan->fk.count != plan->pk.count)
		ereport(ERROR,
				(errcode(ERRCODE_INVALID_FOREIGN_KEY),
				 errmsg("number of referencing and referenced columns for foreign key disagree")));
	for (int i = 0; i < plan->pk.count; i++)
	{
		Oid			opfamily = plan->pk.opfamilies[i];
		Oid			opcintype = plan->pk.opcintypes[i];
		Oid			fktyped = getBaseType(plan->fk.types[i]);
		Oid			pp = get_opfamily_member(opfamily, opcintype, opcintype, BTEqualStrategyNumber);
		Oid			pf = get_opfamily_member(opfamily, opcintype, fktyped, BTEqualStrategyNumber);
		Oid			ff = OidIsValid(pf) ? get_opfamily_member(opfamily, fktyped, fktyped, BTEqualStrategyNumber) : InvalidOid;

		if (!(OidIsValid(pf) && OidIsValid(ff)))
		{
			Oid			inputs[2] = {plan->pk.types[i], plan->fk.types[i]};
			Oid			targets[2] = {opcintype, opcintype};

			if (can_coerce_type(2, inputs, targets, COERCION_IMPLICIT))
				pf = ff = pp;
		}
		if (!(OidIsValid(pf) && OidIsValid(ff)))
			ereport(ERROR,
					(errcode(ERRCODE_DATATYPE_MISMATCH),
					 errmsg("foreign key constraint \"%s\" cannot be implemented", plan->name),
					 errdetail("Key columns \"%s\" of the referencing table and \"%s\" of the referenced table are of incompatible types: %s and %s.",
							   plan->fk.names[i], plan->pk.names[i], format_type_be(plan->fk.types[i]), format_type_be(plan->pk.types[i]))));
		check_collations(plan, i);
		check_operator(plan, pp);
		check_operator(plan, pf);
		check_operator(plan, ff);
		plan->pp[i] = ObjectIdGetDatum(pp);
		plan->pf[i] = ObjectIdGetDatum(pf);
		plan->ff[i] = ObjectIdGetDatum(ff);
	}
}

static void
check_collations(KeyPlan *plan, int column)
{
	Oid			fkcoll = plan->fk.collations[column];
	Oid			pkcoll = plan->pk.collations[column];

	if (!OidIsValid(fkcoll) || !OidIsValid(pkcoll) || fkcoll == pkcoll)
		return;
	if (get_collation_isdeterministic(fkcoll) && get_collation_isdeterministic(pkcoll))
		return;
	ereport(ERROR,
			(errcode(ERRCODE_COLLATION_MISMATCH),
			 errmsg("foreign key constraint \"%s\" cannot be implemented", plan->name),
			 errdetail("Key columns \"%s\" of the referencing table and \"%s\" of the referenced table "
					   "have incompatible collations: \"%s\" and \"%s\".  "
					   "If either collation is nondeterministic, then both collations have to be the same.",
					   plan->fk.names[column], plan->pk.names[column], get_collation_name(fkcoll), get_collation_name(pkcoll))));
}

static void
check_operator(KeyPlan *plan, Oid operator)
{
	if (get_func_namespace(get_opcode(operator)) != PG_CATALOG_NAMESPACE)
		refuse_key(plan, "compare its columns with an operator outside pg_catalog");
}

static void
record_key(KeyPlan *plan, Constraint *constraint)
{
	Oid			argtypes[15] = {REGCLASSOID, TEXTOID, REGCLASSOID, TEXTARRAYOID, TEXTARRAYOID,
		OIDARRAYOID, OIDARRAYOID, OIDARRAYOID, CHAROID, CHAROID, BOOLOID, CHAROID, TEXTARRAYOID, BOOLOID, BOOLOID};
	Datum		args[15];
	int			count = plan->pk.count;

	args[0] = ObjectIdGetDatum(plan->child_store);
	args[1] = CStringGetTextDatum(plan->name);
	args[2] = ObjectIdGetDatum(plan->parent_data);
	args[3] = PointerGetDatum(name_array(&plan->fk));
	args[4] = PointerGetDatum(name_array(&plan->pk));
	args[5] = PointerGetDatum(construct_array_builtin(plan->pf, count, OIDOID));
	args[6] = PointerGetDatum(construct_array_builtin(plan->pp, count, OIDOID));
	args[7] = PointerGetDatum(construct_array_builtin(plan->ff, count, OIDOID));
	args[8] = CharGetDatum(constraint->fk_upd_action);
	args[9] = CharGetDatum(constraint->fk_del_action);
	args[10] = BoolGetDatum(constraint->initially_valid);
	args[11] = CharGetDatum(constraint->initdeferred ? 'd' : constraint->deferrable ? 'i' : 'n');
	args[12] = PointerGetDatum(name_array(&plan->delete_set));
	args[13] = BoolGetDatum(constraint->fk_matchtype == FKCONSTR_MATCH_FULL);
	args[14] = BoolGetDatum(constraint->pk_attrs == NIL);
	rowbranch_check_keys_as_caller("SELECT rowbranch.add_foreign_key($1, $2::name, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14, $15)", 15,
								   argtypes, args);
}

static ArrayType *
name_array(KeySide *side)
{
	Datum	   *names = palloc(sizeof(Datum) * side->count);

	for (int i = 0; i < side->count; i++)
		names[i] = CStringGetTextDatum(quote_identifier(side->names[i]));
	return construct_array_builtin(names, side->count, TEXTOID);
}

static bool
is_plain_key_command(Oid relid, AlterTableCmd *cmd)
{
	if (cmd->subtype == AT_AddConstraint && cmd->def != NULL && IsA(cmd->def, Constraint))
		return is_key_to_branched((Constraint *) cmd->def);
	if (cmd->subtype == AT_DropConstraint)
	{
		Oid			conoid = get_relation_constraint_oid(relid, cmd->name, true);

		return (!OidIsValid(conoid) || rowbranch_is_key_deferral(conoid)) && rowbranch_has_foreign_key(relid, cmd->name);
	}
	return false;
}

static bool
is_dropped_with_column(Oid relid, AlterTableCmd *cmd, List *earlier)
{
	Oid			argtypes[3] = {OIDOID, TEXTOID, TEXTOID};
	Datum		args[3];

	if (cmd->subtype != AT_DropConstraint)
		return false;
	args[0] = ObjectIdGetDatum(relid);
	args[1] = CStringGetTextDatum(cmd->name);
	foreach_node(AlterTableCmd, before, earlier)
	{
		if (before->subtype != AT_DropColumn)
			continue;
		args[2] = CStringGetTextDatum(before->name);
		if (DatumGetBool(rowbranch_bookkeeping("SELECT EXISTS (SELECT 1 FROM rowbranch.foreign_keys k "
											   "WHERE k.child::oid = $1 AND k.name = $2::name AND quote_ident($3) = ANY (k.child_cols))",
											   3, argtypes, args)))
			return true;
	}
	return false;
}

static bool
is_new_column_with_key(Oid relid, AlterTableCmd *cmd)
{
	ColumnDef  *column;

	if (cmd->subtype != AT_AddColumn)
		return false;
	column = castNode(ColumnDef, cmd->def);
	if (cmd->missing_ok && get_attnum(relid, column->colname) != InvalidAttrNumber)
		return false;
	foreach_node(Constraint, constraint, column->constraints)
	{
		if (is_key_to_branched(constraint))
			return true;
	}
	return false;
}

static bool
is_key_to_branched(Constraint *constraint)
{
	Oid			parent;

	if (constraint->contype != CONSTR_FOREIGN)
		return false;
	parent = RangeVarGetRelid(constraint->pktable, NoLock, true);
	return OidIsValid(parent) && OidIsValid(rowbranch_data_of(parent));
}
