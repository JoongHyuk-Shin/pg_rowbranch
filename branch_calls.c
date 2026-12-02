#include "postgres.h"

#include "access/genam.h"
#include "access/htup_details.h"
#include "access/relation.h"
#include "access/table.h"
#include "access/xact.h"
#include "catalog/dependency.h"
#include "catalog/indexing.h"
#include "catalog/namespace.h"
#include "catalog/objectaddress.h"
#include "catalog/pg_attrdef.h"
#include "catalog/pg_class.h"
#include "catalog/pg_constraint.h"
#include "catalog/pg_depend.h"
#include "catalog/pg_description.h"
#include "catalog/pg_index.h"
#include "catalog/pg_inherits.h"
#include "catalog/pg_namespace.h"
#include "catalog/pg_policy.h"
#include "catalog/pg_proc.h"
#include "catalog/pg_rewrite.h"
#include "catalog/pg_trigger.h"
#include "catalog/pg_type.h"
#include "executor/spi.h"
#include "fmgr.h"
#include "funcapi.h"
#include "miscadmin.h"
#include "storage/lmgr.h"
#include "utils/acl.h"
#include "utils/builtins.h"
#include "utils/fmgroids.h"
#include "utils/lsyscache.h"
#include "utils/rel.h"
#include "utils/rls.h"
#include "utils/snapmgr.h"
#include "utils/syscache.h"
#include "utils/tuplestore.h"

#include "deferred.h"
#include "fkeys.h"
#include "upsert.h"
#include "writer.h"

PG_FUNCTION_INFO_V1(rowbranch_enable);
PG_FUNCTION_INFO_V1(rowbranch_disable);
PG_FUNCTION_INFO_V1(rowbranch_diff);
PG_FUNCTION_INFO_V1(rowbranch_conflicts);
PG_FUNCTION_INFO_V1(rowbranch_swap_row_types);
PG_FUNCTION_INFO_V1(rowbranch_is_policed);
PG_FUNCTION_INFO_V1(rowbranch_passing_as);

typedef struct TypeIdentity
{
	NameData	name;
	Oid			namespace;
	Oid			owner;
	Oid			relid;
	Oid			array;
	NameData	array_name;
	Oid			array_namespace;
	Oid			array_owner;
} TypeIdentity;

typedef enum DefinitionKey
{
	KEY_TABLE,
	KEY_CLASS_CATALOG,
	KEY_TYPE_CATALOG,
	KEY_ROW_TYPE,
	KEY_ARRAY_TYPE,
	KEY_COUNT
} DefinitionKey;

typedef struct DefinitionRows
{
	Oid			catalog;
	Oid			index;
	int			nkeys;
	AttrNumber	columns[2];
	DefinitionKey keys[2];
} DefinitionRows;

static const DefinitionRows definition_rows[] = {
	{RelationRelationId, ClassOidIndexId, 1, {Anum_pg_class_oid}, {KEY_TABLE}},
	{AttributeRelationId, AttributeRelidNumIndexId, 1, {Anum_pg_attribute_attrelid}, {KEY_TABLE}},
	{AttrDefaultRelationId, AttrDefaultIndexId, 1, {Anum_pg_attrdef_adrelid}, {KEY_TABLE}},
	{ConstraintRelationId, ConstraintRelidTypidNameIndexId, 1, {Anum_pg_constraint_conrelid}, {KEY_TABLE}},
	{IndexRelationId, IndexIndrelidIndexId, 1, {Anum_pg_index_indrelid}, {KEY_TABLE}},
	{InheritsRelationId, InheritsRelidSeqnoIndexId, 1, {Anum_pg_inherits_inhrelid}, {KEY_TABLE}},
	{InheritsRelationId, InheritsParentIndexId, 1, {Anum_pg_inherits_inhparent}, {KEY_TABLE}},
	{TriggerRelationId, TriggerRelidNameIndexId, 1, {Anum_pg_trigger_tgrelid}, {KEY_TABLE}},
	{PolicyRelationId, PolicyPolrelidPolnameIndexId, 1, {Anum_pg_policy_polrelid}, {KEY_TABLE}},
	{RewriteRelationId, RewriteRelRulenameIndexId, 1, {Anum_pg_rewrite_ev_class}, {KEY_TABLE}},
	{DescriptionRelationId, DescriptionObjIndexId, 2, {Anum_pg_description_objoid, Anum_pg_description_classoid}, {KEY_TABLE, KEY_CLASS_CATALOG}},
	{DependRelationId, DependDependerIndexId, 2, {Anum_pg_depend_classid, Anum_pg_depend_objid}, {KEY_CLASS_CATALOG, KEY_TABLE}},
	{DependRelationId, DependReferenceIndexId, 2, {Anum_pg_depend_refclassid, Anum_pg_depend_refobjid}, {KEY_CLASS_CATALOG, KEY_TABLE}},
	{DependRelationId, DependReferenceIndexId, 2, {Anum_pg_depend_refclassid, Anum_pg_depend_refobjid}, {KEY_TYPE_CATALOG, KEY_ROW_TYPE}},
	{DependRelationId, DependReferenceIndexId, 2, {Anum_pg_depend_refclassid, Anum_pg_depend_refobjid}, {KEY_TYPE_CATALOG, KEY_ARRAY_TYPE}},
};

static void run_body(FunctionCallInfo fcinfo, const char *name, ObjectType objtype, Oid data, LOCKMODE lockmode);
static void lock_owned(Oid relid, ObjectType objtype, LOCKMODE lockmode);
static void refuse_older_snapshot(Oid relid);
static bool definition_changed(Oid relid, Snapshot old, Snapshot latest);
static bool rows_differ(Oid catalog, Oid index, int nkeys, const AttrNumber *columns, const Oid *values, Snapshot old, Snapshot latest);
static List *visible_rows(Relation catalog, Oid index, int nkeys, const AttrNumber *columns, const Oid *values, Snapshot snapshot);
static void check_swappable(Oid relid);
static void swap_reltypes(Oid first, Oid second, Oid *first_type, Oid *second_type);
static TypeIdentity identity_of(Oid type);
static void set_identity(Oid type, const char *name, Oid namespace, Oid owner, Oid relid);
static FmgrInfo *body_of(FunctionCallInfo fcinfo, const char *name);
static void rows_for_caller(FunctionCallInfo fcinfo, const char *query);
static Oid	schema_owner(void);

Datum
rowbranch_enable(PG_FUNCTION_ARGS)
{
	run_body(fcinfo, "enable_body", PG_ARGISNULL(0) ? OBJECT_TABLE : get_relkind_objtype(get_rel_relkind(PG_GETARG_OID(0))), InvalidOid,
			 AccessExclusiveLock);
	PG_RETURN_VOID();
}

Datum
rowbranch_disable(PG_FUNCTION_ARGS)
{
	Oid			data = PG_ARGISNULL(0) ? InvalidOid : rowbranch_data_of(PG_GETARG_OID(0));

	run_body(fcinfo, "disable_body", OBJECT_TABLE, data, NoLock);
	if (rowbranch_is_in_use(data))
		rowbranch_refuse_in_use(get_rel_name(data), "disable");
	PG_RETURN_VOID();
}

Datum
rowbranch_diff(PG_FUNCTION_ARGS)
{
	rows_for_caller(fcinfo, "SELECT * FROM rowbranch.diff_for($1, $2)");
	return (Datum) 0;
}

Datum
rowbranch_conflicts(PG_FUNCTION_ARGS)
{
	rows_for_caller(fcinfo, "SELECT * FROM rowbranch.conflicts_for($1, $2)");
	return (Datum) 0;
}

Datum
rowbranch_is_policed(PG_FUNCTION_ARGS)
{
	PG_RETURN_BOOL(check_enable_rls(PG_GETARG_OID(0), PG_GETARG_OID(1), true) == RLS_ENABLED);
}

Datum
rowbranch_passing_as(PG_FUNCTION_ARGS)
{
	char	   *query = text_to_cstring(PG_GETARG_TEXT_PP(1));
	Oid			argtypes[1] = {get_fn_expr_argtype(fcinfo->flinfo, 2)};
	Datum		values[1] = {PG_GETARG_DATUM(2)};
	Datum		passing = (Datum) 0;
	bool		isnull = true;
	Oid			save_userid;
	int			save_sec;

	GetUserIdAndSecContext(&save_userid, &save_sec);
	SetUserIdAndSecContext(PG_GETARG_OID(0), save_sec | SECURITY_LOCAL_USERID_CHANGE);
	PG_TRY();
	{
		SPI_connect();
		if (SPI_execute_with_args(query, 1, argtypes, values, NULL, true, 1) != SPI_OK_SELECT || SPI_processed != 1)
			elog(ERROR, "SPI_execute_with_args failed for \"%s\"", query);
		passing = SPI_getbinval(SPI_tuptable->vals[0], SPI_tuptable->tupdesc, 1, &isnull);
		if (!isnull)
			passing = SPI_datumTransfer(passing, false, -1);
		SPI_finish();
	}
	PG_FINALLY();
	{
		SetUserIdAndSecContext(save_userid, save_sec);
	}
	PG_END_TRY();
	if (isnull)
		PG_RETURN_NULL();
	PG_RETURN_DATUM(passing);
}

Datum
rowbranch_swap_row_types(PG_FUNCTION_ARGS)
{
	Oid			first = PG_GETARG_OID(0);
	Oid			second = PG_GETARG_OID(1);
	Oid			first_type;
	Oid			second_type;
	TypeIdentity first_id;
	TypeIdentity second_id;
	char		parked[NAMEDATALEN];
	char		parked_array[NAMEDATALEN];

	LockRelationOid(first, AccessExclusiveLock);
	LockRelationOid(second, AccessExclusiveLock);
	check_swappable(first);
	check_swappable(second);
	swap_reltypes(first, second, &first_type, &second_type);
	first_id = identity_of(first_type);
	second_id = identity_of(second_type);
	snprintf(parked, sizeof(parked), "rowbranch_swap_%u", second_type);
	snprintf(parked_array, sizeof(parked_array), "rowbranch_swap_%u", second_id.array);
	set_identity(second_type, parked, second_id.namespace, second_id.owner, second_id.relid);
	set_identity(second_id.array, parked_array, second_id.array_namespace, second_id.array_owner, InvalidOid);
	CommandCounterIncrement();
	set_identity(first_type, NameStr(second_id.name), second_id.namespace, second_id.owner, second);
	set_identity(first_id.array, NameStr(second_id.array_name), second_id.array_namespace, second_id.array_owner, InvalidOid);
	CommandCounterIncrement();
	set_identity(second_type, NameStr(first_id.name), first_id.namespace, first_id.owner, first);
	set_identity(second_id.array, NameStr(first_id.array_name), first_id.array_namespace, first_id.array_owner, InvalidOid);
	changeDependencyFor(TypeRelationId, first_type, RelationRelationId, first, second);
	changeDependencyFor(TypeRelationId, second_type, RelationRelationId, second, first);
	CommandCounterIncrement();
	PG_RETURN_VOID();
}

static void
rows_for_caller(FunctionCallInfo fcinfo, const char *query)
{
	ReturnSetInfo *rsinfo = (ReturnSetInfo *) fcinfo->resultinfo;
	Oid			argtypes[2] = {TEXTOID, OIDOID};
	Datum		values[2] = {PG_ARGISNULL(0) ? (Datum) 0 : PG_GETARG_DATUM(0), ObjectIdGetDatum(GetUserId())};
	char		nulls[2] = {PG_ARGISNULL(0) ? 'n' : ' ', ' '};
	Oid			save_userid;
	int			save_sec;
	WriterScope *scope;

	InitMaterializedSRF(fcinfo, 0);
	GetUserIdAndSecContext(&save_userid, &save_sec);
	scope = rowbranch_writer_enter(InvalidOid);
	SetUserIdAndSecContext(schema_owner(), save_sec | SECURITY_LOCAL_USERID_CHANGE);
	PG_TRY();
	{
		SPI_connect();
		if (SPI_execute_with_args(query, 2, argtypes, values, nulls, true, 0) != SPI_OK_SELECT)
			elog(ERROR, "SPI_execute_with_args failed for \"%s\"", query);
		for (uint64 row = 0; row < SPI_processed; row++)
			tuplestore_puttuple(rsinfo->setResult, SPI_tuptable->vals[row]);
		SPI_finish();
	}
	PG_FINALLY();
	{
		SetUserIdAndSecContext(save_userid, save_sec);
		rowbranch_writer_leave(scope);
	}
	PG_END_TRY();
}

static void
run_body(FunctionCallInfo fcinfo, const char *name, ObjectType objtype, Oid data, LOCKMODE lockmode)
{
	LOCAL_FCINFO(call, 1);
	WriterScope *scope;

	if (!PG_ARGISNULL(0) && !object_ownercheck(RelationRelationId, PG_GETARG_OID(0), GetUserId()))
		aclcheck_error(ACLCHECK_NOT_OWNER, objtype, get_rel_name(PG_GETARG_OID(0)));
	if (!PG_ARGISNULL(0) && lockmode != NoLock)
	{
		lock_owned(PG_GETARG_OID(0), objtype, lockmode);
		refuse_older_snapshot(PG_GETARG_OID(0));
	}
	InitFunctionCallInfoData(*call, body_of(fcinfo, name), 1, PG_GET_COLLATION(), NULL, NULL);
	call->args[0] = fcinfo->args[0];
	scope = rowbranch_caller_enter(data);
	rowbranch_own_ddl_begin();
	PG_TRY();
	{
		(void) FunctionCallInvoke(call);
	}
	PG_FINALLY();
	{
		rowbranch_own_ddl_end();
		rowbranch_writer_leave(scope);
	}
	PG_END_TRY();
}

static void
lock_owned(Oid relid, ObjectType objtype, LOCKMODE lockmode)
{
	LockRelationOid(relid, lockmode);
	if (!SearchSysCacheExists1(RELOID, ObjectIdGetDatum(relid)))
		ereport(ERROR,
				(errcode(ERRCODE_UNDEFINED_TABLE),
				 errmsg("relation with OID %u does not exist", relid)));
	if (!object_ownercheck(RelationRelationId, relid, GetUserId()))
		aclcheck_error(ACLCHECK_NOT_OWNER, objtype, get_rel_name(relid));
}

static void
refuse_older_snapshot(Oid relid)
{
	Snapshot	old;
	Snapshot	latest;
	bool		changed;
	Oid			branch_names;

	if (!IsolationUsesXactSnapshot())
		return;
	branch_names = get_relname_relid("branch_names", get_namespace_oid("rowbranch", false));
	LockRelationOid(branch_names, ShareLock);
	old = RegisterSnapshot(GetTransactionSnapshot());
	latest = RegisterSnapshot(GetLatestSnapshot());
	changed = definition_changed(relid, old, latest) ||
		rows_differ(branch_names, InvalidOid, 0, NULL, NULL, old, latest);
	UnregisterSnapshot(latest);
	UnregisterSnapshot(old);
	if (changed)
		ereport(ERROR,
				(errcode(ERRCODE_T_R_SERIALIZATION_FAILURE),
				 errmsg("could not serialize access due to concurrent change of table %s", get_rel_name(relid)),
				 errdetail("Another transaction changed the definition of the table, or the list of branches, and committed after this transaction's snapshot was taken."),
				 errhint("Call rowbranch.enable() again in a new transaction.")));
}

static bool
definition_changed(Oid relid, Snapshot old, Snapshot latest)
{
	Oid			values[KEY_COUNT];
	Relation	table;
	List	   *indexes;
	bool		changed = false;

	values[KEY_TABLE] = relid;
	values[KEY_CLASS_CATALOG] = RelationRelationId;
	values[KEY_TYPE_CATALOG] = TypeRelationId;
	values[KEY_ROW_TYPE] = get_rel_type_id(relid);
	values[KEY_ARRAY_TYPE] = get_array_type(values[KEY_ROW_TYPE]);
	for (int i = 0; i < lengthof(definition_rows) && !changed; i++)
	{
		const DefinitionRows *rows = &definition_rows[i];
		Oid			key_values[2] = {values[rows->keys[0]], rows->nkeys > 1 ? values[rows->keys[1]] : InvalidOid};

		changed = rows_differ(rows->catalog, rows->index, rows->nkeys, rows->columns, key_values, old, latest);
	}
	table = relation_open(relid, NoLock);
	indexes = RelationGetIndexList(table);
	relation_close(table, NoLock);
	foreach_oid(index, indexes)
	{
		AttrNumber	column = Anum_pg_class_oid;

		changed = changed || rows_differ(RelationRelationId, ClassOidIndexId, 1, &column, &index, old, latest);
	}
	return changed;
}

static bool
rows_differ(Oid catalog, Oid index, int nkeys, const AttrNumber *columns, const Oid *values, Snapshot old, Snapshot latest)
{
	Relation	rel = table_open(catalog, AccessShareLock);
	List	   *old_rows = visible_rows(rel, index, nkeys, columns, values, old);
	List	   *latest_rows = visible_rows(rel, index, nkeys, columns, values, latest);
	bool		differ = list_length(old_rows) != list_length(latest_rows);

	for (int i = 0; i < list_length(old_rows) && !differ; i++)
		differ = !ItemPointerEquals(list_nth(old_rows, i), list_nth(latest_rows, i));
	table_close(rel, AccessShareLock);
	return differ;
}

static List *
visible_rows(Relation catalog, Oid index, int nkeys, const AttrNumber *columns, const Oid *values, Snapshot snapshot)
{
	ScanKeyData keys[2];
	SysScanDesc scan;
	HeapTuple	tuple;
	List	   *rows = NIL;

	for (int i = 0; i < nkeys; i++)
		ScanKeyInit(&keys[i], columns[i], BTEqualStrategyNumber, F_OIDEQ, ObjectIdGetDatum(values[i]));
	scan = systable_beginscan(catalog, index, OidIsValid(index), snapshot, nkeys, keys);
	while (HeapTupleIsValid(tuple = systable_getnext(scan)))
	{
		ItemPointer row = palloc(sizeof(ItemPointerData));

		ItemPointerCopy(&tuple->t_self, row);
		rows = lappend(rows, row);
	}
	systable_endscan(scan);
	return rows;
}

static FmgrInfo *
body_of(FunctionCallInfo fcinfo, const char *name)
{
	FmgrInfo   *body = fcinfo->flinfo->fn_extra;
	Oid			argtypes[1] = {REGCLASSOID};
	Oid			function;

	if (body != NULL)
		return body;
	function = GetSysCacheOid3(PROCNAMEARGSNSP, Anum_pg_proc_oid, CStringGetDatum(name),
							   PointerGetDatum(buildoidvector(argtypes, 1)),
							   ObjectIdGetDatum(get_namespace_oid("rowbranch", false)));
	if (!OidIsValid(function))
		elog(ERROR, "function rowbranch.%s(regclass) does not exist", name);
	body = MemoryContextAlloc(fcinfo->flinfo->fn_mcxt, sizeof(FmgrInfo));
	fmgr_info_cxt(function, body, fcinfo->flinfo->fn_mcxt);
	fcinfo->flinfo->fn_extra = body;
	return body;
}

static Oid
schema_owner(void)
{
	HeapTuple	tuple = SearchSysCache1(NAMESPACEOID, ObjectIdGetDatum(get_namespace_oid("rowbranch", false)));
	Oid			owner;

	if (!HeapTupleIsValid(tuple))
		elog(ERROR, "schema rowbranch does not exist");
	owner = ((Form_pg_namespace) GETSTRUCT(tuple))->nspowner;
	ReleaseSysCache(tuple);
	return owner;
}

static void
check_swappable(Oid relid)
{
	Oid			argtypes[1] = {OIDOID};
	Datum		values[1] = {ObjectIdGetDatum(relid)};
	bool		isnull;
	bool		is_member;
	char	   *holder;

	if (!object_ownercheck(RelationRelationId, relid, GetUserId()))
		aclcheck_error(ACLCHECK_NOT_OWNER, get_relkind_objtype(get_rel_relkind(relid)), get_rel_name(relid));
	SPI_connect();
	if (SPI_execute_with_args("SELECT (c.relkind = 'r' AND c.relnamespace = 'rowbranch'::pg_catalog.regnamespace "
							  "AND pg_catalog.starts_with(c.relname::pg_catalog.text, 'data_')) "
							  "OR (c.relkind = 'v' AND EXISTS (SELECT 1 FROM pg_catalog.pg_trigger t "
							  "WHERE t.tgrelid = c.oid AND t.tgname = 'rowbranch_apply')), "
							  "rowbranch.row_type_holder(c.reltype) FROM pg_catalog.pg_class c WHERE c.oid = $1",
							  1, argtypes, values, NULL, true, 1) != SPI_OK_SELECT || SPI_processed != 1)
		elog(ERROR, "relation %u does not exist", relid);
	is_member = DatumGetBool(SPI_getbinval(SPI_tuptable->vals[0], SPI_tuptable->tupdesc, 1, &isnull));
	if (isnull || !is_member)
		ereport(ERROR,
				(errcode(ERRCODE_WRONG_OBJECT_TYPE),
				 errmsg("\"%s\" is neither the storage table nor the view of an enabled table", get_rel_name(relid))));
	holder = SPI_getvalue(SPI_tuptable->vals[0], SPI_tuptable->tupdesc, 2);
	if (holder != NULL)
		ereport(ERROR,
				(errcode(MAKE_SQLSTATE('R', 'B', '4', '0', '0')),
				 errmsg("the row type of \"%s\" is stored in column %s, which branches do not support", get_rel_name(relid), holder),
				 errdetail("The view of an enabled table takes over the table's row type, and values of that type stored in a column "
						   "would be read with the view's columns.")));
	SPI_finish();
}

static void
swap_reltypes(Oid first, Oid second, Oid *first_type, Oid *second_type)
{
	Relation	classes = table_open(RelationRelationId, RowExclusiveLock);
	HeapTuple	first_tuple = SearchSysCacheCopy1(RELOID, ObjectIdGetDatum(first));
	HeapTuple	second_tuple = SearchSysCacheCopy1(RELOID, ObjectIdGetDatum(second));
	Form_pg_class first_form;
	Form_pg_class second_form;

	if (!HeapTupleIsValid(first_tuple) || !HeapTupleIsValid(second_tuple))
		elog(ERROR, "cache lookup failed for relation %u or %u", first, second);
	first_form = (Form_pg_class) GETSTRUCT(first_tuple);
	second_form = (Form_pg_class) GETSTRUCT(second_tuple);
	*first_type = first_form->reltype;
	*second_type = second_form->reltype;
	if (!OidIsValid(*first_type) || !OidIsValid(*second_type))
		elog(ERROR, "relation %u or %u has no row type", first, second);
	first_form->reltype = *second_type;
	second_form->reltype = *first_type;
	CatalogTupleUpdate(classes, &first_tuple->t_self, first_tuple);
	CatalogTupleUpdate(classes, &second_tuple->t_self, second_tuple);
	heap_freetuple(first_tuple);
	heap_freetuple(second_tuple);
	table_close(classes, RowExclusiveLock);
}

static TypeIdentity
identity_of(Oid type)
{
	TypeIdentity identity;
	HeapTuple	tuple = SearchSysCache1(TYPEOID, ObjectIdGetDatum(type));
	Form_pg_type form;

	if (!HeapTupleIsValid(tuple))
		elog(ERROR, "cache lookup failed for type %u", type);
	form = (Form_pg_type) GETSTRUCT(tuple);
	identity.name = form->typname;
	identity.namespace = form->typnamespace;
	identity.owner = form->typowner;
	identity.relid = form->typrelid;
	identity.array = form->typarray;
	ReleaseSysCache(tuple);
	if (!OidIsValid(identity.array))
		elog(ERROR, "row type %u has no array type", type);
	tuple = SearchSysCache1(TYPEOID, ObjectIdGetDatum(identity.array));
	if (!HeapTupleIsValid(tuple))
		elog(ERROR, "cache lookup failed for type %u", identity.array);
	form = (Form_pg_type) GETSTRUCT(tuple);
	identity.array_name = form->typname;
	identity.array_namespace = form->typnamespace;
	identity.array_owner = form->typowner;
	ReleaseSysCache(tuple);
	return identity;
}

static void
set_identity(Oid type, const char *name, Oid namespace, Oid owner, Oid relid)
{
	Relation	types = table_open(TypeRelationId, RowExclusiveLock);
	HeapTuple	tuple = SearchSysCacheCopy1(TYPEOID, ObjectIdGetDatum(type));
	Form_pg_type form;

	if (!HeapTupleIsValid(tuple))
		elog(ERROR, "cache lookup failed for type %u", type);
	form = (Form_pg_type) GETSTRUCT(tuple);
	namestrcpy(&form->typname, name);
	form->typnamespace = namespace;
	form->typowner = owner;
	if (OidIsValid(relid))
		form->typrelid = relid;
	CatalogTupleUpdate(types, &tuple->t_self, tuple);
	heap_freetuple(tuple);
	table_close(types, RowExclusiveLock);
}
