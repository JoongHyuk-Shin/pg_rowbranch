#include "postgres.h"

#include "access/attmap.h"
#include "access/relation.h"
#include "access/sysattr.h"
#include "access/genam.h"
#include "access/htup_details.h"
#include "access/table.h"
#include "access/xact.h"
#include "catalog/dependency.h"
#include "catalog/pg_namespace.h"
#include "catalog/pg_attrdef.h"
#include "catalog/pg_attribute.h"
#include "catalog/pg_collation.h"
#include "catalog/pg_depend.h"
#include "catalog/pg_inherits.h"
#include "catalog/pg_constraint.h"
#include "storage/lmgr.h"
#include "tcop/pquery.h"
#include "tcop/utility.h"
#include "utils/memutils.h"
#include "utils/snapmgr.h"
#include "rewrite/rewriteManip.h"
#include "catalog/heap.h"
#include "catalog/index.h"
#include "catalog/indexing.h"
#include "catalog/namespace.h"
#include "catalog/objectaddress.h"
#include "catalog/objectaccess.h"
#include "catalog/pg_opclass.h"
#include "catalog/pg_operator.h"
#include "catalog/pg_proc.h"
#include "commands/comment.h"
#include "commands/extension.h"
#include "catalog/pg_am.h"
#include "catalog/pg_class.h"
#include "catalog/pg_trigger.h"
#include "catalog/pg_type.h"
#include "commands/defrem.h"
#include "commands/event_trigger.h"
#include "commands/tablecmds.h"
#include "commands/trigger.h"
#include "common/hashfn.h"
#include "executor/spi.h"
#include "fmgr.h"
#include "funcapi.h"
#include "miscadmin.h"
#include "nodes/makefuncs.h"
#include "nodes/nodeFuncs.h"
#include "nodes/readfuncs.h"
#include "optimizer/optimizer.h"
#include "parser/parse_coerce.h"
#include "parser/parse_func.h"
#include "parser/parse_utilcmd.h"
#include "parser/parser.h"
#include "replication/logicalworker.h"
#include "utils/acl.h"
#include "utils/array.h"
#include "utils/builtins.h"
#include "utils/fmgroids.h"
#include "utils/guc.h"
#include "utils/fmgrprotos.h"
#include "utils/hsearch.h"
#include "utils/inval.h"
#include "utils/lsyscache.h"
#include "utils/rel.h"
#include "utils/syscache.h"
#include "utils/tuplestore.h"

#include "rowbranch.h"

PG_FUNCTION_INFO_V1(rowbranch_enable);
PG_FUNCTION_INFO_V1(rowbranch_disable);
PG_FUNCTION_INFO_V1(rowbranch_bind_to_table);
PG_FUNCTION_INFO_V1(rowbranch_unbind_from_table);
PG_FUNCTION_INFO_V1(rowbranch_enabled_tables);
PG_FUNCTION_INFO_V1(rowbranch_has_another_owner);
PG_FUNCTION_INFO_V1(rowbranch_look_at_columns);
PG_FUNCTION_INFO_V1(rowbranch_drop_beside);
PG_FUNCTION_INFO_V1(rowbranch_add_system_triggers);
PG_FUNCTION_INFO_V1(rowbranch_leave_applied_row_out);
PG_FUNCTION_INFO_V1(rowbranch_alter_as_the_owner);
PG_FUNCTION_INFO_V1(rowbranch_is_cast_on_assignment);
PG_FUNCTION_INFO_V1(rowbranch_copy_missing_value);
PG_FUNCTION_INFO_V1(rowbranch_copy_generation_expression);
PG_FUNCTION_INFO_V1(rowbranch_generation_expression_is_copied);
PG_FUNCTION_INFO_V1(rowbranch_expressions_are_copied);
PG_FUNCTION_INFO_V1(rowbranch_copy_check);
PG_FUNCTION_INFO_V1(rowbranch_check_is_copied);
PG_FUNCTION_INFO_V1(rowbranch_copy_index);
PG_FUNCTION_INFO_V1(rowbranch_method_that_excludes);
PG_FUNCTION_INFO_V1(rowbranch_is_kept_by_known_code);
PG_FUNCTION_INFO_V1(rowbranch_drop_copy);
PG_FUNCTION_INFO_V1(rowbranch_hold_to_follow);
PG_FUNCTION_INFO_V1(rowbranch_hold_if_free);
PG_FUNCTION_INFO_V1(rowbranch_table_is_held);
PG_FUNCTION_INFO_V1(rowbranch_is_an_index_made_now);
PG_FUNCTION_INFO_V1(rowbranch_wait_for_a_validation);
PG_FUNCTION_INFO_V1(rowbranch_has_column_made_from_tableoid);

typedef struct CopyOutOfStep
{
	Oid			table;
	Oid			to_copy;
	Oid			beside;
	char	   *named;
	Oid			to_drop;
	bool		unique_among_live_rows;
	char	   *excludes_by;
	bool		for_writes;
} CopyOutOfStep;

typedef struct LookOfColumn
{
	int32		number;
	NameData	name;
	Oid			type;
	int32		type_modifier;
	Oid			collation;
	int32		generated;
} LookOfColumn;

typedef struct EnabledTable
{
	Oid			table_oid;
	Oid			history_oid;
	Oid			layer_oid;
	Oid			layer_history_oid;
} EnabledTable;

typedef struct EnabledHere
{
	Oid			table_oid;
	FullTransactionId enabled_by;
	CommandId	enabled_at;
} EnabledHere;

static const char some_versions_have_no_key[] = "some versions have no key";

static HTAB *tables_enabled_here = NULL;

static void require_own_storage_table_or_view_of_a_branch(Oid beside_oid, Oid table_oid);
static void make_storage(Oid table_oid);
static bool is_bound_in(Snapshot snapshot, Oid beside_oid, Oid table_oid);
static void find_beside(HTAB *tables, const char *prefix, size_t place, Oid storage_schema);
static Oid	owner_of(Oid relation_oid);
static void call_body_for_the_owner_of(Oid table_oid, char *body_name);
static void require_table_of_the_caller(Oid table_oid);
static Oid	number_in_the_name_of(Oid beside_oid);
static CreateTrigStmt *trigger_calling(char *trigger_name, char *function_name);
static void add_system_trigger(Oid table_oid, CreateTrigStmt *trigger, char fires_when, ArrayType *beside);
static void require_owner(Oid relation_oid);
static void refuse_enabled_tables_joined(Oid child_oid, Oid parent_oid);
static bool has_a_layer(Oid table_oid);
static bool inherits_from(Oid child_oid, Oid parent_oid);
static void refuse_stored_expression_that_reads_tableoid(Oid table_oid, int attnum);
static bool reads_system_column(char *stored_expression);
static void keep_trigger_firing(Oid trigger_oid);
static List *copies_out_of_step(Oid table_oid, MemoryContext kept_in);
static void start_the_next_transaction(MemoryContext of_the_portal);
static bool is_written_by_the_statement(HeapTuple row);
static void drop_concurrently(Oid copy_oid);
static void make_copy(Oid index_oid, Oid table_oid, Oid beside_oid, char *named, bool unique_among_live_rows, const char *excludes_by, bool for_writes, bool concurrently);
static bool add_layers_left_out(List **conditions, Oid layer_oid, Oid index_oid);
static Node *condition_of_versions(Oid history_oid, bool for_writes, Node *condition_of_the_index);
static bool every_version_has_a_key(Oid history_oid, Oid index_oid);
static void index_versions_with_a_key(IndexStmt *copy, Oid history_oid);
static IndexStmt *index_of_layers_left_out(IndexStmt *copy);
static void define_copy(IndexStmt *copy, Oid beside_oid, Oid index_oid, Oid table_oid);
static void exclude_the_same_values(IndexStmt *copy, Relation unique_index, Oid beside_oid);
static IndexElem *is_null(Node *column);
static void read_domains_as_their_enums(IndexStmt *copy, Relation index_of_the_table, Oid beside_oid);
static Node *column_as_its_base_type(Oid beside_oid, AttrNumber attnum);
static Node *column_with_null_as_a_value(Oid beside_oid, AttrNumber attnum);
static List *qualified_name_of_the_operator(Oid operator_oid);
static void exclude_among_one_branch(IndexStmt *copy, const char *excludes_by, Oid beside_oid);
static bool every_operator_is_of(ArrayType *operators, oidvector *classes, Oid access_method, int strategy);
static bool every_class_is_known(HeapTuple index);
static bool every_type_is_known(HeapTuple index);
static bool is_known_type(Oid type_oid, bool of_an_extension_too);
static bool is_known_object(Oid catalog, Oid object, bool of_an_extension_too);
static void note_a_copy_dropped(Oid copy_oid);
static AttrMap *places_beside(Relation table, Relation index, Oid beside_oid);
static void add_columns_read_by(HeapTuple index, AttrNumber stored_as, Bitmapset **columns_read);
static void drop_checks_that_read(Relation beside, AttrNumber attnum);
static void require_columns_beside(Relation table, Bitmapset *columns_read, Relation beside, int fixed);
static bool move_columns_walker(Node *node, void *places);
static Node *stored_expression(Oid table_oid, int attnum);
static Node *check_of_the_layer(Node *expression, Oid layer_oid);
static Node *check_expression(Oid constraint_oid, Oid *relation_oid);
static bool is_not_null(HeapTuple constraint);
static Node *column_is_not_null(Oid table_oid, AttrNumber attnum);

Datum
rowbranch_enable(PG_FUNCTION_ARGS)
{
	PreventCommandIfReadOnly("rowbranch.enable()");
	rowbranch_change_behind_the_gate(make_storage, PG_GETARG_OID(0));
	PG_RETURN_VOID();
}

static void
make_storage(Oid table_oid)
{
	require_table_of_the_caller(table_oid);
	call_body_for_the_owner_of(table_oid, "wait_for_validations");
	LockRelationOid(table_oid, ShareRowExclusiveLock);
	call_body_for_the_owner_of(table_oid, "wait_for_validations");
	call_body_for_the_owner_of(table_oid, "enable_body");
}

Datum
rowbranch_disable(PG_FUNCTION_ARGS)
{
	PreventCommandIfReadOnly("rowbranch.disable()");
	call_body_for_the_owner_of(PG_GETARG_OID(0), "disable_and_follow");
	PG_RETURN_VOID();
}

Datum
rowbranch_bind_to_table(PG_FUNCTION_ARGS)
{
	ObjectAddress beside = {RelationRelationId, PG_GETARG_OID(0), 0};
	ObjectAddress table = {RelationRelationId, PG_GETARG_OID(1), 0};

	rowbranch_only_the_extension_body("bind_to_table");
	rowbranch_require_relation(table.objectId);
	require_own_storage_table_or_view_of_a_branch(beside.objectId, table.objectId);
	require_owner(table.objectId);
	recordDependencyOn(&beside, &table, getExtensionOfObject(RelationRelationId, table.objectId) == get_extension_oid("pg_rowbranch", false) ?
					   DEPENDENCY_INTERNAL : DEPENDENCY_AUTO);
	PG_RETURN_VOID();
}

static void
require_own_storage_table_or_view_of_a_branch(Oid beside_oid, Oid table_oid)
{
	Oid			schema_oid = get_namespace_oid("rowbranch", false);

	if (get_rel_relkind(beside_oid) == RELKIND_VIEW && get_rel_namespace(beside_oid) == schema_oid && OidIsValid(number_in_the_name_of(beside_oid)) &&
		(table_oid == ANY_TABLE || table_oid == get_relname_relid("branch_list", schema_oid)))
		require_owner(beside_oid);
	else
		rowbranch_require_own_storage_table(beside_oid, table_oid, NO_FIXED_COLUMN);
}

bool
rowbranch_is_bound_to_table(Oid beside_oid, Oid table_oid)
{
	return is_bound_in(NULL, beside_oid, table_oid);
}

static bool
is_bound_in(Snapshot snapshot, Oid beside_oid, Oid table_oid)
{
	static HTAB *bound = NULL;
	ScanKeyData beside_is[2];
	Relation	dependencies;
	SysScanDesc scan;
	HeapTuple	dependency;

	if (!OidIsValid(beside_oid))
		return false;
	if (bound == NULL)
	{
		HASHCTL		control = {.keysize = sizeof(Oid), .entrysize = sizeof(Oid)};

		bound = hash_create("pg_rowbranch relations beside tables", 64, &control, HASH_ELEM | HASH_BLOBS);
	}
	if (hash_search(bound, &beside_oid, HASH_FIND, NULL) != NULL)
		return true;
	dependencies = table_open(DependRelationId, AccessShareLock);
	ScanKeyInit(&beside_is[0], Anum_pg_depend_classid, BTEqualStrategyNumber, F_OIDEQ, ObjectIdGetDatum(RelationRelationId));
	ScanKeyInit(&beside_is[1], Anum_pg_depend_objid, BTEqualStrategyNumber, F_OIDEQ, ObjectIdGetDatum(beside_oid));
	scan = systable_beginscan(dependencies, DependDependerIndexId, true, snapshot, 2, beside_is);
	while (HeapTupleIsValid(dependency = systable_getnext(scan)))
	{
		Form_pg_depend named = (Form_pg_depend) GETSTRUCT(dependency);

		if (named->refclassid == RelationRelationId && named->refobjid == table_oid && named->deptype == DEPENDENCY_AUTO)
			hash_search(bound, &beside_oid, HASH_ENTER, NULL);
	}
	systable_endscan(scan);
	table_close(dependencies, AccessShareLock);
	return hash_search(bound, &beside_oid, HASH_FIND, NULL) != NULL;
}

Datum
rowbranch_enabled_tables(PG_FUNCTION_ARGS)
{
	ReturnSetInfo *returned = (ReturnSetInfo *) fcinfo->resultinfo;
	HASHCTL		control = {.keysize = sizeof(Oid), .entrysize = sizeof(EnabledTable), .hcxt = CurrentMemoryContext};
	Oid			storage_schema = get_namespace_oid("rowbranch_storage", false);
	HTAB	   *tables = hash_create("pg_rowbranch enabled tables", 64, &control, HASH_ELEM | HASH_BLOBS | HASH_CONTEXT);
	HASH_SEQ_STATUS every_table;
	EnabledTable *table;
	List	   *enabled = NIL;

	rowbranch_only_the_extension_body("enabled_tables");
	InitMaterializedSRF(fcinfo, 0);
	find_beside(tables, "hist_", offsetof(EnabledTable, history_oid), storage_schema);
	find_beside(tables, "layer_", offsetof(EnabledTable, layer_oid), storage_schema);
	find_beside(tables, "lhist_", offsetof(EnabledTable, layer_history_oid), storage_schema);
	hash_seq_init(&every_table, tables);
	while ((table = hash_seq_search(&every_table)) != NULL)
	{
		if (OidIsValid(table->history_oid) && OidIsValid(table->layer_history_oid) && is_bound_in(GetActiveSnapshot(), table->layer_oid, table->table_oid))
			enabled = lappend_oid(enabled, table->table_oid);
	}
	list_sort(enabled, list_oid_cmp);
	foreach_oid(table_oid, enabled)
	{
		bool		nulls[4] = {false};
		Datum		row[4];

		table = hash_search(tables, &table_oid, HASH_FIND, NULL);
		row[0] = ObjectIdGetDatum(table->table_oid);
		row[1] = ObjectIdGetDatum(table->history_oid);
		row[2] = ObjectIdGetDatum(table->layer_oid);
		row[3] = ObjectIdGetDatum(table->layer_history_oid);
		tuplestore_putvalues(returned->setResult, returned->setDesc, row, nulls);
	}
	hash_destroy(tables);
	return (Datum) 0;
}

static void
find_beside(HTAB *tables, const char *prefix, size_t place, Oid storage_schema)
{
	Relation	classes = table_open(RelationRelationId, AccessShareLock);
	char	   *behind_the_prefix = pstrdup(prefix);
	NameData	from;
	NameData	before;
	ScanKeyData named[2];
	SysScanDesc scan;
	HeapTuple	class_tuple;

	behind_the_prefix[strlen(prefix) - 1]++;
	namestrcpy(&from, prefix);
	namestrcpy(&before, behind_the_prefix);
	ScanKeyInit(&named[0], Anum_pg_class_relname, BTGreaterEqualStrategyNumber, F_NAMEGE, NameGetDatum(&from));
	ScanKeyInit(&named[1], Anum_pg_class_relname, BTLessStrategyNumber, F_NAMELT, NameGetDatum(&before));
	scan = systable_beginscan(classes, ClassNameNspIndexId, true, GetActiveSnapshot(), 2, named);
	while (HeapTupleIsValid(class_tuple = systable_getnext(scan)))
	{
		Form_pg_class beside = (Form_pg_class) GETSTRUCT(class_tuple);
		Oid			table_oid = strtoul(NameStr(beside->relname) + strlen(prefix), NULL, 10);
		EnabledTable *table;
		bool		is_known;

		if (beside->relnamespace != storage_schema || strcmp(NameStr(beside->relname), psprintf("%s%u", prefix, table_oid)) != 0)
			continue;
		table = hash_search(tables, &table_oid, HASH_ENTER, &is_known);
		if (!is_known)
			*table = (EnabledTable) {.table_oid = table_oid};
		*(Oid *) ((char *) table + place) = beside->oid;
	}
	systable_endscan(scan);
	table_close(classes, AccessShareLock);
}

Datum
rowbranch_look_at_columns(PG_FUNCTION_ARGS)
{
	int32		fixed = PG_GETARG_INT32(1);
	Relation	attributes;
	uint64		columns = 0;
	uint64		not_null = 0;
	bool		has_generated = false;
	TupleDesc	returned;
	Datum		seen[3];
	bool		nulls[3] = {false};
	ScanKeyData of_the_relation[2];
	SysScanDesc scan;
	HeapTuple	attribute_tuple;

	rowbranch_only_the_extension_body("look_at_columns");
	if (get_call_result_type(fcinfo, NULL, &returned) != TYPEFUNC_COMPOSITE)
		elog(ERROR, "rowbranch.look_at_columns() returns a row");
	attributes = table_open(AttributeRelationId, AccessShareLock);
	ScanKeyInit(&of_the_relation[0], Anum_pg_attribute_attrelid, BTEqualStrategyNumber, F_OIDEQ, PG_GETARG_DATUM(0));
	ScanKeyInit(&of_the_relation[1], Anum_pg_attribute_attnum, BTGreaterStrategyNumber, F_INT2GT, Int16GetDatum(fixed));
	scan = systable_beginscan(attributes, AttributeRelidNumIndexId, true, GetActiveSnapshot(), 2, of_the_relation);
	while (HeapTupleIsValid(attribute_tuple = systable_getnext(scan)))
	{
		Form_pg_attribute attribute = (Form_pg_attribute) GETSTRUCT(attribute_tuple);
		LookOfColumn look = {.number = attribute->attnum - fixed};

		if (attribute->attisdropped)
			columns ^= hash_bytes_uint32_extended(look.number, 1);
		else
		{
			look.name = attribute->attname;
			look.type = attribute->atttypid;
			look.type_modifier = attribute->atttypmod;
			look.collation = attribute->attcollation;
			look.generated = attribute->attgenerated;
			columns ^= hash_bytes_extended((const unsigned char *) &look, sizeof(look), 0);
		}
		if (attribute->attnotnull)
			not_null ^= hash_bytes_uint32_extended(look.number, 0);
		has_generated |= attribute->attgenerated != '\0';
	}
	systable_endscan(scan);
	table_close(attributes, AccessShareLock);
	seen[0] = Int64GetDatum((int64) columns);
	seen[1] = Int64GetDatum((int64) not_null);
	seen[2] = BoolGetDatum(has_generated);
	return HeapTupleGetDatum(heap_form_tuple(BlessTupleDesc(returned), seen, nulls));
}

Datum
rowbranch_has_another_owner(PG_FUNCTION_ARGS)
{
	Oid			owner_beside;
	Oid			owner;

	rowbranch_only_the_extension_body("has_another_owner");
	owner_beside = owner_of(PG_GETARG_OID(0));
	owner = owner_of(PG_GETARG_OID(1));
	PG_RETURN_BOOL(OidIsValid(owner_beside) && OidIsValid(owner) && owner_beside != owner);
}

static Oid
owner_of(Oid relation_oid)
{
	HeapTuple	relation = SearchSysCache1(RELOID, ObjectIdGetDatum(relation_oid));
	Oid			owner;

	if (!HeapTupleIsValid(relation))
		return InvalidOid;
	owner = ((Form_pg_class) GETSTRUCT(relation))->relowner;
	ReleaseSysCache(relation);
	return owner;
}

Datum
rowbranch_unbind_from_table(PG_FUNCTION_ARGS)
{
	Oid			beside_oid = PG_GETARG_OID(0);

	rowbranch_only_the_extension_body("unbind_from_table");
	require_own_storage_table_or_view_of_a_branch(beside_oid, ANY_TABLE);
	deleteDependencyRecordsForClass(RelationRelationId, beside_oid, RelationRelationId, DEPENDENCY_INTERNAL);
	PG_RETURN_VOID();
}

Datum
rowbranch_drop_beside(PG_FUNCTION_ARGS)
{
	ObjectAddresses *beside = new_object_addresses();

	rowbranch_only_the_extension_body("drop_beside");
	for (int nth = 0; nth < PG_NARGS(); nth++)
	{
		ObjectAddress relation = {RelationRelationId, PG_GETARG_OID(nth), 0};

		rowbranch_require_own_storage_table(relation.objectId, ANY_TABLE, NO_FIXED_COLUMN);
		add_exact_object_address(&relation, beside);
	}
	performMultipleDeletions(beside, DROP_RESTRICT, PERFORM_DELETION_INTERNAL);
	free_object_addresses(beside);
	PG_RETURN_VOID();
}

Datum
rowbranch_leave_applied_row_out(PG_FUNCTION_ARGS)
{
	TriggerData *call = rowbranch_fired_for_a_row(fcinfo, "leave_applied_row_out", true);
	Oid			schema_oid = RelationGetNamespace(call->tg_relation);

	if (schema_oid != get_namespace_oid("rowbranch", false) && schema_oid != get_namespace_oid("rowbranch_storage", false))
		ereport(ERROR,
				(errcode(ERRCODE_WRONG_OBJECT_TYPE),
				 errmsg("\"%s\" is not a table of pg_rowbranch", RelationGetRelationName(call->tg_relation))));
	if (IsLogicalWorker() && rowbranch_statement.caller == NULL)
		return PointerGetDatum(NULL);
	return PointerGetDatum(TRIGGER_FIRED_BY_UPDATE(call->tg_event) ? call->tg_newtuple : call->tg_trigtuple);
}

Datum
rowbranch_add_system_triggers(PG_FUNCTION_ARGS)
{
	Oid			table_oid = PG_GETARG_OID(0);
	ArrayType  *beside;
	CreateTrigStmt *recording = trigger_calling("rowbranch_history", "record_history");
	CreateTrigStmt *truncating = trigger_calling("rowbranch_truncate", "record_truncate");

	rowbranch_only_the_extension_body("add_system_triggers");
	beside = PG_GETARG_ARRAYTYPE_P(3);
	rowbranch_require_relation(table_oid);
	if (array_contains_nulls(beside))
		ereport(ERROR,
				(errcode(ERRCODE_NULL_VALUE_NOT_ALLOWED),
				 errmsg("rowbranch.add_system_triggers() takes the relations beside a table, not NULL")));
	for (int nth = 0; nth < ArrayGetNItems(ARR_NDIM(beside), ARR_DIMS(beside)); nth++)
		rowbranch_require_storage_table(((Oid *) ARR_DATA_PTR(beside))[nth], table_oid, NO_FIXED_COLUMN);
	recording->args = list_make2(makeString(text_to_cstring(PG_GETARG_TEXT_PP(1))), makeString(text_to_cstring(PG_GETARG_TEXT_PP(2))));
	recording->row = true;
	recording->timing = TRIGGER_TYPE_AFTER;
	recording->events = TRIGGER_TYPE_INSERT | TRIGGER_TYPE_UPDATE | TRIGGER_TYPE_DELETE;
	add_system_trigger(table_oid, recording, TRIGGER_FIRES_ALWAYS, beside);
	truncating->args = copyObject(recording->args);
	truncating->row = false;
	truncating->timing = TRIGGER_TYPE_BEFORE;
	truncating->events = TRIGGER_TYPE_TRUNCATE;
	add_system_trigger(table_oid, truncating, TRIGGER_FIRES_ALWAYS, beside);
	rowbranch_note_rewritten(table_oid, GetCurrentCommandId(false));
	PG_RETURN_VOID();
}

static object_access_hook_type previous_object_access_hook = NULL;
static TimestampTz statement_that_loaded_the_library = 0;

static void mark_as_repacked(Oid dropped_oid);

static void
follow_catalog_change(ObjectAccessType access, Oid class_oid, Oid object_oid, int sub_id, void *argument)
{
	if (previous_object_access_hook)
		previous_object_access_hook(access, class_oid, object_oid, sub_id, argument);
	rowbranch_note_what_is_done(access, class_oid, object_oid, argument);
	if (access == OAT_DROP && class_oid == RelationRelationId && sub_id == 0 && (((ObjectAccessDrop *) argument)->dropflags & PERFORM_DELETION_INTERNAL) != 0)
		rowbranch_note_an_index_made_again(object_oid);
	if (access == OAT_POST_ALTER && class_oid == RelationRelationId && sub_id > 0)
		rowbranch_note_the_names_to_be_given_again(object_oid);
	if (access == OAT_POST_CREATE && class_oid == RelationRelationId && sub_id == 0)
		rowbranch_note_an_index_that_is_back(object_oid);
	if (access == OAT_POST_CREATE && class_oid == AttrDefaultRelationId)
		refuse_stored_expression_that_reads_tableoid(object_oid, sub_id);
	if (access == OAT_DROP && class_oid == RelationRelationId && sub_id == 0)
		rowbranch_refuse_while_checks_wait(object_oid, "DROP TABLE");
	if (access == OAT_DROP && class_oid == RelationRelationId && sub_id == 0 && rowbranch_is_repacking_concurrently)
		mark_as_repacked(object_oid);
	if (access == OAT_DROP && class_oid == ConstraintRelationId)
		rowbranch_ask_as_a_constraint_is_dropped(object_oid);
	if (access == OAT_POST_ALTER && class_oid == TriggerRelationId)
		keep_trigger_firing(object_oid);
	if (access == OAT_POST_ALTER && class_oid == InheritsRelationId)
		refuse_enabled_tables_joined(object_oid, ((ObjectAccessPostAlter *) argument)->auxiliary_id);
	if (access == OAT_TRUNCATE && class_oid == RelationRelationId)
		rowbranch_ask_the_bindings_about_a_truncate(object_oid, "main");
}

static void
mark_as_repacked(Oid dropped_oid)
{
	HeapTuple	dropped = SearchSysCache1(RELOID, ObjectIdGetDatum(dropped_oid));
	Oid			table_oid = HeapTupleIsValid(dropped) ? ((Form_pg_class) GETSTRUCT(dropped))->relrewrite : InvalidOid;

	if (HeapTupleIsValid(dropped))
		ReleaseSysCache(dropped);
	if (OidIsValid(table_oid) && rowbranch_is_enabled_table(table_oid))
		rowbranch_mark_as_replaced(table_oid, "REPACK");
}

static void
refuse_enabled_tables_joined(Oid child_oid, Oid parent_oid)
{
	Oid			enabled_oid = has_a_layer(parent_oid) ? parent_oid : InvalidOid;

	if (get_rel_relkind(parent_oid) == RELKIND_PARTITIONED_TABLE && has_a_layer(child_oid))
		enabled_oid = child_oid;
	if (OidIsValid(enabled_oid) && inherits_from(child_oid, parent_oid))
		ereport(ERROR,
				(errcode(ERRCODE_WRONG_OBJECT_TYPE),
				 errmsg("table %s is enabled for branching and cannot be a partition or have children",
						DatumGetCString(DirectFunctionCall1(regclassout, ObjectIdGetDatum(enabled_oid))))));
}

static bool
has_a_layer(Oid table_oid)
{
	Oid			storage_namespace = get_namespace_oid("rowbranch_storage", true);

	return rowbranch_is_bound_to_table(get_relname_relid(psprintf("layer_%u", table_oid), storage_namespace), table_oid);
}

static bool
inherits_from(Oid child_oid, Oid parent_oid)
{
	Relation	inheritance = table_open(InheritsRelationId, AccessShareLock);
	ScanKeyData child_is;
	SysScanDesc scan;
	HeapTuple	link;
	bool		is_found = false;

	ScanKeyInit(&child_is, Anum_pg_inherits_inhrelid, BTEqualStrategyNumber, F_OIDEQ, ObjectIdGetDatum(child_oid));
	scan = systable_beginscan(inheritance, InheritsRelidSeqnoIndexId, true, SnapshotSelf, 1, &child_is);
	while (!is_found && HeapTupleIsValid(link = systable_getnext(scan)))
		is_found = ((Form_pg_inherits) GETSTRUCT(link))->inhparent == parent_oid;
	systable_endscan(scan);
	table_close(inheritance, AccessShareLock);
	return is_found;
}

static void
refuse_stored_expression_that_reads_tableoid(Oid table_oid, int attnum)
{
	Relation	expressions;
	ScanKeyData keys[2];
	SysScanDesc scan;
	HeapTuple	tuple;

	if (!rowbranch_is_enabled_table(table_oid))
		return;
	expressions = table_open(AttrDefaultRelationId, AccessShareLock);
	ScanKeyInit(&keys[0], Anum_pg_attrdef_adrelid, BTEqualStrategyNumber, F_OIDEQ, ObjectIdGetDatum(table_oid));
	ScanKeyInit(&keys[1], Anum_pg_attrdef_adnum, BTEqualStrategyNumber, F_INT2EQ, Int16GetDatum(attnum));
	scan = systable_beginscan(expressions, AttrDefaultIndexId, true, SnapshotSelf, 2, keys);
	while (HeapTupleIsValid(tuple = systable_getnext(scan)))
	{
		bool		is_null;
		Datum		stored = heap_getattr(tuple, Anum_pg_attrdef_adbin, RelationGetDescr(expressions), &is_null);

		if (!is_null && reads_system_column(TextDatumGetCString(stored)))
			ereport(ERROR,
					(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
					 errmsg("table %s, enabled for branching, cannot have a generated column that reads tableoid",
							quote_qualified_identifier(get_namespace_name(get_rel_namespace(table_oid)), get_rel_name(table_oid)))));
	}
	systable_endscan(scan);
	table_close(expressions, AccessShareLock);
}

Datum
rowbranch_has_column_made_from_tableoid(PG_FUNCTION_ARGS)
{
	Relation	table;
	TupleConstr *constraints;
	bool		is_found = false;

	rowbranch_only_the_extension_body("has_column_made_from_tableoid");
	rowbranch_require_relation(PG_GETARG_OID(0));
	table = relation_open(PG_GETARG_OID(0), ShareRowExclusiveLock);
	constraints = RelationGetDescr(table)->constr;
	for (int i = 0; constraints != NULL && i < constraints->num_defval && !is_found; i++)
		is_found = reads_system_column(constraints->defval[i].adbin);
	relation_close(table, NoLock);
	PG_RETURN_BOOL(is_found);
}

static bool
reads_system_column(char *stored_expression)
{
	Bitmapset  *columns_read = NULL;

	pull_varattnos(stringToNode(stored_expression), 1, &columns_read);
	return !bms_is_empty(columns_read) && bms_next_member(columns_read, -1) < -FirstLowInvalidHeapAttributeNumber;
}

static void
keep_trigger_firing(Oid trigger_oid)
{
	Oid			extension;
	Relation	triggers;
	ScanKeyData key;
	SysScanDesc scan;
	HeapTuple	tuple;
	bool		of_the_extension;

	extension = get_extension_oid("pg_rowbranch", true);
	if (!OidIsValid(extension))
		return;
	triggers = table_open(TriggerRelationId, RowExclusiveLock);
	ScanKeyInit(&key, Anum_pg_trigger_oid, BTEqualStrategyNumber, F_OIDEQ, ObjectIdGetDatum(trigger_oid));
	scan = systable_beginscan(triggers, TriggerOidIndexId, true, NULL, 1, &key);
	tuple = systable_getnext(scan);
	of_the_extension = HeapTupleIsValid(tuple) &&
		getExtensionOfObject(ProcedureRelationId, ((Form_pg_trigger) GETSTRUCT(tuple))->tgfoid) == extension;
	systable_endscan(scan);
	if (of_the_extension)
	{
		CommandCounterIncrement();
		scan = systable_beginscan(triggers, TriggerOidIndexId, true, NULL, 1, &key);
		tuple = systable_getnext(scan);
		if (HeapTupleIsValid(tuple) && ((Form_pg_trigger) GETSTRUCT(tuple))->tgenabled != TRIGGER_FIRES_ALWAYS)
		{
			HeapTuple	always = heap_copytuple(tuple);

			((Form_pg_trigger) GETSTRUCT(always))->tgenabled = TRIGGER_FIRES_ALWAYS;
			CatalogTupleUpdate(triggers, &always->t_self, always);
			heap_freetuple(always);
		}
		systable_endscan(scan);
	}
	table_close(triggers, RowExclusiveLock);
}

void
rowbranch_follow_catalog_changes(void)
{
	previous_object_access_hook = object_access_hook;
	object_access_hook = follow_catalog_change;
	statement_that_loaded_the_library = GetCurrentStatementStartTimestamp();
}

void
rowbranch_refuse_tables_joined_ahead_of_the_library(void)
{
	Relation	inheritance;
	SysScanDesc scan;
	HeapTuple	link;

	if (statement_that_loaded_the_library != GetCurrentStatementStartTimestamp())
		return;
	inheritance = table_open(InheritsRelationId, AccessShareLock);
	scan = systable_beginscan(inheritance, InvalidOid, false, NULL, 0, NULL);
	while (HeapTupleIsValid(link = systable_getnext(scan)))
	{
		if (TransactionIdIsCurrentTransactionId(HeapTupleHeaderGetXmin(link->t_data)))
			refuse_enabled_tables_joined(((Form_pg_inherits) GETSTRUCT(link))->inhrelid, ((Form_pg_inherits) GETSTRUCT(link))->inhparent);
	}
	systable_endscan(scan);
	table_close(inheritance, AccessShareLock);
}

bool
rowbranch_this_transaction_enabled_after(Oid table_oid, CommandId command)
{
	EnabledHere *enabled;

	if (tables_enabled_here == NULL)
		return false;
	enabled = hash_search(tables_enabled_here, &table_oid, HASH_FIND, NULL);
	return enabled != NULL &&
		FullTransactionIdEquals(enabled->enabled_by, GetTopFullTransactionIdIfAny()) &&
		command < enabled->enabled_at;
}

void
rowbranch_note_rewritten(Oid relation_oid, CommandId before)
{
	EnabledHere *enabled;

	if (tables_enabled_here == NULL)
	{
		HASHCTL		control;

		memset(&control, 0, sizeof(control));
		control.keysize = sizeof(Oid);
		control.entrysize = sizeof(EnabledHere);
		tables_enabled_here = hash_create("pg_rowbranch tables enabled by this backend", 16, &control, HASH_ELEM | HASH_BLOBS);
	}
	enabled = hash_search(tables_enabled_here, &relation_oid, HASH_ENTER, NULL);
	enabled->enabled_by = GetTopFullTransactionId();
	enabled->enabled_at = before;
}

static void
call_body_for_the_owner_of(Oid table_oid, char *body_name)
{
	Oid			argument_types[2] = {REGCLASSOID, TEXTOID};
	bool		followed_in_the_caller = rowbranch_follows_what_is_there_now;
	Datum		name_the_caller_sees;
	Oid			caller;
	int			caller_security_context;

	require_table_of_the_caller(table_oid);
	name_the_caller_sees = CStringGetTextDatum(DatumGetCString(DirectFunctionCall1(regclassout, ObjectIdGetDatum(table_oid))));
	GetUserIdAndSecContext(&caller, &caller_security_context);
	SetUserIdAndSecContext(rowbranch_owner_of_the_extension_schema(), caller_security_context | SECURITY_LOCAL_USERID_CHANGE);
	rowbranch_follows_what_is_there_now = true;
	PG_TRY();
	{
		Oid			body = LookupFuncName(list_make2(makeString("rowbranch"), makeString(body_name)), 2, argument_types, true);

		if (!OidIsValid(body))
			rowbranch_refuse_a_database_of_0_1();
		(void) OidFunctionCall2(body, ObjectIdGetDatum(table_oid), name_the_caller_sees);
	}
	PG_FINALLY();
	{
		rowbranch_follows_what_is_there_now = followed_in_the_caller;
		SetUserIdAndSecContext(caller, caller_security_context);
	}
	PG_END_TRY();
}

static void
require_table_of_the_caller(Oid table_oid)
{
	rowbranch_require_relation(table_oid);
	require_owner(table_oid);
}

Datum
rowbranch_alter_as_the_owner(PG_FUNCTION_ARGS)
{
	Oid			beside_oid = PG_GETARG_OID(0);
	PlannedStmt *wrapper = makeNode(PlannedStmt);
	AlterTableUtilityContext context = {.pstmt = wrapper,.relid = beside_oid};
	char	   *alteration;
	Node	   *statement;
	int			settings_level;
	Oid			caller;
	int			caller_context;
	RowbranchStandIn stand_in = {0};
	RowbranchStandIn *standing_in_in_the_caller = rowbranch_standing_in;

	rowbranch_only_the_extension_body("alter_as_the_owner");
	rowbranch_refuse_while_checks_wait(beside_oid, "ALTER TABLE");
	LockRelationOid(beside_oid, AccessExclusiveLock);
	if (!SearchSysCacheExists1(RELOID, ObjectIdGetDatum(beside_oid)))
		PG_RETURN_VOID();
	rowbranch_require_storage_table(beside_oid, ANY_TABLE, NO_FIXED_COLUMN);
	alteration = psprintf("ALTER TABLE %s %s", quote_qualified_identifier(get_namespace_name(get_rel_namespace(beside_oid)), get_rel_name(beside_oid)),
						  text_to_cstring(PG_GETARG_TEXT_PP(1)));
	statement = rowbranch_only_statement_of(alteration, T_AlterTableStmt, "ALTER TABLE");
	context.queryString = alteration;
	wrapper->commandType = CMD_UTILITY;
	wrapper->utilityStmt = statement;
	settings_level = NewGUCNestLevel();
	GetUserIdAndSecContext(&caller, &caller_context);
	SetUserIdAndSecContext(rowbranch_owner_of_relation(beside_oid), caller_context | SECURITY_RESTRICTED_OPERATION);
	RestrictSearchPath();
	rowbranch_quiet_event_triggers();
	EventTriggerInhibitCommandCollection();
	if (rowbranch_is_keeping_in_step())
		rowbranch_standing_in = &stand_in;
	PG_TRY();
	{
		rowbranch_drop_copies_without_some_versions(beside_oid);
		AlterTable((AlterTableStmt *) statement, AccessExclusiveLock, &context);
	}
	PG_FINALLY();
	{
		rowbranch_standing_in = standing_in_in_the_caller;
		EventTriggerUndoInhibitCommandCollection();
	}
	PG_END_TRY();
	AtEOXact_GUC(false, settings_level);
	SetUserIdAndSecContext(caller, caller_context);
	CommandCounterIncrement();
	rowbranch_leave_rechecks_to_the_relay(beside_oid);
	PG_RETURN_VOID();
}

Node *
rowbranch_only_statement_of(const char *text, NodeTag expected, const char *shown_as)
{
	List	   *statements = raw_parser(text, RAW_PARSE_DEFAULT);
	Node	   *statement = list_length(statements) == 1 ? linitial_node(RawStmt, statements)->stmt : NULL;

	if (statement == NULL || nodeTag(statement) != expected)
		ereport(ERROR,
				(errcode(ERRCODE_SYNTAX_ERROR),
				 errmsg("\"%s\" is not one %s statement", text, shown_as)));
	return statement;
}

Datum
rowbranch_is_cast_on_assignment(PG_FUNCTION_ARGS)
{
	Oid			from_type = PG_GETARG_OID(0);
	Oid			to_type = PG_GETARG_OID(1);

	rowbranch_only_the_extension_body("is_cast_on_assignment");
	rowbranch_require_type(from_type);
	rowbranch_require_type(to_type);
	PG_RETURN_BOOL(can_coerce_type(1, &from_type, &to_type, COERCION_ASSIGNMENT));
}

Datum
rowbranch_copy_missing_value(PG_FUNCTION_ARGS)
{
	Oid			table_oid = PG_GETARG_OID(0);
	int			table_attnum = PG_GETARG_INT32(1);
	Oid			beside_oid = PG_GETARG_OID(2);
	int			beside_attnum = PG_GETARG_INT32(3);
	Relation	table;
	Relation	beside;
	Datum		stored_default;
	bool		has_none;

	rowbranch_only_the_extension_body("copy_missing_value");
	rowbranch_require_relation(table_oid);
	rowbranch_require_own_storage_table(beside_oid, table_oid, NO_FIXED_COLUMN);
	table = table_open(table_oid, AccessShareLock);
	beside = table_open(beside_oid, AccessExclusiveLock);
	if (table_attnum < 1 || table_attnum > RelationGetDescr(table)->natts ||
		beside_attnum < 1 || beside_attnum > RelationGetDescr(beside)->natts ||
		getBaseType(TupleDescAttr(RelationGetDescr(table), table_attnum - 1)->atttypid) != TupleDescAttr(RelationGetDescr(beside), beside_attnum - 1)->atttypid)
		ereport(ERROR,
				(errcode(ERRCODE_DATATYPE_MISMATCH),
				 errmsg("column %d of \"%s\" is not the column %d of \"%s\"", beside_attnum, RelationGetRelationName(beside),
						table_attnum, RelationGetRelationName(table))));
	stored_default = getmissingattr(RelationGetDescr(table), table_attnum, &has_none);
	if (!has_none)
		StoreAttrMissingVal(beside, beside_attnum, stored_default);
	table_close(beside, NoLock);
	table_close(table, NoLock);
	PG_RETURN_VOID();
}

Datum
rowbranch_copy_generation_expression(PG_FUNCTION_ARGS)
{
	Oid			table_oid = PG_GETARG_OID(0);
	int			table_attnum = PG_GETARG_INT32(1);
	Oid			beside_oid = PG_GETARG_OID(2);
	int			fixed = PG_GETARG_INT32(3);
	Relation	table;
	Relation	beside;
	int64		beside_attnum = (int64) table_attnum + fixed;
	AttrMap    *places;
	Node	   *expression;
	Bitmapset  *columns_read = NULL;
	Oid			placeholder_oid;
	bool		found_whole_row;

	rowbranch_only_the_extension_body("copy_generation_expression");
	rowbranch_require_relation(table_oid);
	rowbranch_require_own_storage_table(beside_oid, table_oid, NO_FIXED_COLUMN);
	table = table_open(table_oid, AccessShareLock);
	beside = table_open(beside_oid, AccessExclusiveLock);
	if (table_attnum < 1 || table_attnum > RelationGetDescr(table)->natts ||
		beside_attnum < 1 || beside_attnum > RelationGetDescr(beside)->natts ||
		TupleDescAttr(RelationGetDescr(table), table_attnum - 1)->attgenerated == '\0' ||
		TupleDescAttr(RelationGetDescr(table), table_attnum - 1)->attgenerated !=
		TupleDescAttr(RelationGetDescr(beside), beside_attnum - 1)->attgenerated)
		ereport(ERROR,
				(errcode(ERRCODE_DATATYPE_MISMATCH),
				 errmsg("column " INT64_FORMAT " of \"%s\" is not generated as the column %d of \"%s\"", beside_attnum,
						RelationGetRelationName(beside), table_attnum, RelationGetRelationName(table))));
	pull_varattnos(TupleDescGetDefault(RelationGetDescr(table), table_attnum), 1, &columns_read);
	require_columns_beside(table, bms_add_member(columns_read, table_attnum - FirstLowInvalidHeapAttributeNumber), beside, fixed);
	places = make_attrmap(RelationGetDescr(table)->natts);
	for (int place = 0; place < places->maplen; place++)
		places->attnums[place] = place + 1 + fixed;
	expression = map_variable_attnos(TupleDescGetDefault(RelationGetDescr(table), table_attnum), 1, 0, places, InvalidOid,
									 &found_whole_row);
	placeholder_oid = GetAttrDefaultOid(beside_oid, table_attnum + fixed);
	(void) deleteDependencyRecordsFor(AttrDefaultRelationId, placeholder_oid, false);
	CommandCounterIncrement();
	RemoveAttrDefault(beside_oid, table_attnum + fixed, DROP_RESTRICT, false, true);
	(void) StoreAttrDefault(beside, table_attnum + fixed, expression, true);
	drop_checks_that_read(beside, table_attnum + fixed);
	CommandCounterIncrement();
	table_close(beside, NoLock);
	table_close(table, NoLock);
	PG_RETURN_VOID();
}

static void
drop_checks_that_read(Relation beside, AttrNumber attnum)
{
	TupleConstr *constraints = RelationGetDescr(beside)->constr;
	ObjectAddresses *checks = new_object_addresses();

	for (int nth = 0; constraints != NULL && nth < constraints->num_check; nth++)
	{
		Bitmapset  *columns_read = NULL;
		ObjectAddress check;

		pull_varattnos(stringToNode(constraints->check[nth].ccbin), 1, &columns_read);
		if (!bms_is_member(attnum - FirstLowInvalidHeapAttributeNumber, columns_read))
			continue;
		ObjectAddressSet(check, ConstraintRelationId, get_relation_constraint_oid(RelationGetRelid(beside), constraints->check[nth].ccname, false));
		add_exact_object_address(&check, checks);
	}
	performMultipleDeletions(checks, DROP_RESTRICT, PERFORM_DELETION_INTERNAL);
	free_object_addresses(checks);
}

Datum
rowbranch_generation_expression_is_copied(PG_FUNCTION_ARGS)
{
	Oid			table_oid = PG_GETARG_OID(0);
	int			table_attnum = PG_GETARG_INT32(1);
	Oid			beside_oid = PG_GETARG_OID(2);
	int			fixed = PG_GETARG_INT32(3);
	Node	   *expression_of_table;
	Node	   *expression_beside;

	rowbranch_only_the_extension_body("generation_expression_is_copied");
	expression_of_table = stored_expression(table_oid, table_attnum);
	expression_beside = stored_expression(beside_oid, table_attnum + fixed);
	(void) move_columns_walker(expression_of_table, &fixed);
	PG_RETURN_BOOL(expression_of_table == NULL || expression_beside == NULL || equal(expression_of_table, expression_beside));
}

Datum
rowbranch_expressions_are_copied(PG_FUNCTION_ARGS)
{
	const int	fixed[] = {0, 5, LAYER_FIXED_COLUMNS, 7};
	Node	   *expression;
	bool		are_copied = true;

	rowbranch_only_the_extension_body("expressions_are_copied");
	expression = stringToNode(TextDatumGetCString(PG_GETARG_DATUM(0)));
	for (int beside = 1; beside < lengthof(fixed) && are_copied; beside++)
	{
		int			places = fixed[beside] - fixed[beside - 1];

		(void) move_columns_walker(expression, &places);
		are_copied = equal(expression, stringToNode(TextDatumGetCString(PG_GETARG_DATUM(beside))));
	}
	PG_RETURN_BOOL(are_copied);
}

static bool
move_columns_walker(Node *node, void *places)
{
	if (node == NULL)
		return false;
	if (IsA(node, Var) && ((Var *) node)->varattno > 0)
	{
		((Var *) node)->varattno += *(int *) places;
		((Var *) node)->varattnosyn += *(int *) places;
	}
	return expression_tree_walker(node, move_columns_walker, places);
}

static Node *
stored_expression(Oid table_oid, int attnum)
{
	Relation	expressions = table_open(AttrDefaultRelationId, AccessShareLock);
	ScanKeyData keys[2];
	SysScanDesc scan;
	HeapTuple	tuple;
	Node	   *expression = NULL;

	ScanKeyInit(&keys[0], Anum_pg_attrdef_adrelid, BTEqualStrategyNumber, F_OIDEQ, ObjectIdGetDatum(table_oid));
	ScanKeyInit(&keys[1], Anum_pg_attrdef_adnum, BTEqualStrategyNumber, F_INT2EQ, Int16GetDatum(attnum));
	scan = systable_beginscan(expressions, AttrDefaultIndexId, true, NULL, 2, keys);
	while (HeapTupleIsValid(tuple = systable_getnext(scan)))
	{
		bool		is_null;
		Datum		stored = heap_getattr(tuple, Anum_pg_attrdef_adbin, RelationGetDescr(expressions), &is_null);

		if (!is_null)
			expression = stringToNode(TextDatumGetCString(stored));
	}
	systable_endscan(scan);
	table_close(expressions, AccessShareLock);
	return expression;
}

Datum
rowbranch_copy_check(PG_FUNCTION_ARGS)
{
	Oid			constraint_oid = PG_GETARG_OID(0);
	Oid			layer_oid = PG_GETARG_OID(1);
	Oid			table_oid;
	Node	   *expression;
	Constraint *copy = makeNode(Constraint);
	Bitmapset  *columns_read = NULL;
	Relation	table;
	Relation	layer;
	HeapTuple	constraint;

	rowbranch_only_the_extension_body("copy_check");
	expression = check_expression(constraint_oid, &table_oid);
	if (expression == NULL)
		ereport(ERROR,
				(errcode(ERRCODE_UNDEFINED_OBJECT),
				 errmsg("constraint with OID %u does not exist", constraint_oid)));
	if (!OidIsValid(table_oid))
		ereport(ERROR,
				(errcode(ERRCODE_WRONG_OBJECT_TYPE),
				 errmsg("constraint \"%s\" is not a constraint of a table", get_constraint_name(constraint_oid))));
	rowbranch_require_own_storage_table(layer_oid, table_oid, FIRST_COLUMNS_OF_A_LAYER);
	layer = table_open(layer_oid, AccessExclusiveLock);
	if (layer->rd_refcnt != 1)
		ereport(ERROR,
				(errcode(ERRCODE_OBJECT_IN_USE),
				 errmsg("cannot add a constraint to \"%s\" because it is being used by active queries in this session", RelationGetRelationName(layer))));
	table = table_open(table_oid, AccessShareLock);
	pull_varattnos(expression, 1, &columns_read);
	require_columns_beside(table, columns_read, layer, LAYER_FIXED_COLUMNS);
	table_close(table, NoLock);
	copy->contype = CONSTR_CHECK;
	copy->cooked_expr = nodeToString(check_of_the_layer(expression, layer_oid));
	copy->is_enforced = true;
	constraint = SearchSysCache1(CONSTROID, ObjectIdGetDatum(constraint_oid));
	if (!HeapTupleIsValid(constraint))
		elog(ERROR, "cache lookup failed for constraint %u", constraint_oid);
	copy->conname = is_not_null(constraint) ? psprintf(NOT_NULL_CHECK_PREFIX "%05d", extractNotNullColumn(constraint)) : get_constraint_name(constraint_oid);
	copy->initially_valid = ((Form_pg_constraint) GETSTRUCT(constraint))->convalidated;
	ReleaseSysCache(constraint);
	(void) AddRelationNewConstraints(layer, NIL, list_make1(copy), false, true, true, NULL);
	CommandCounterIncrement();
	table_close(layer, NoLock);
	PG_RETURN_VOID();
}

Datum
rowbranch_check_is_copied(PG_FUNCTION_ARGS)
{
	Oid			table_oid;
	Oid			layer_oid;
	Node	   *expression;
	Node	   *copy;

	rowbranch_only_the_extension_body("check_is_copied");
	expression = check_expression(PG_GETARG_OID(0), &table_oid);
	copy = check_expression(PG_GETARG_OID(1), &layer_oid);
	PG_RETURN_BOOL(expression == NULL || copy == NULL || equal(check_of_the_layer(expression, layer_oid), copy));
}

static Node *
check_of_the_layer(Node *expression, Oid layer_oid)
{
	Node	   *is_dead = (Node *) makeVar(1, get_attnum(layer_oid, "rb_dead"), BOOLOID, -1, InvalidOid, 0);
	int			places = LAYER_FIXED_COLUMNS;

	(void) move_columns_walker(expression, &places);
	return (Node *) makeBoolExpr(OR_EXPR, list_make2(is_dead, expression), -1);
}

static Node *
check_expression(Oid constraint_oid, Oid *relation_oid)
{
	HeapTuple	constraint = SearchSysCache1(CONSTROID, ObjectIdGetDatum(constraint_oid));
	Node	   *expression;

	if (!HeapTupleIsValid(constraint))
		return NULL;
	if (((Form_pg_constraint) GETSTRUCT(constraint))->contype != CONSTRAINT_CHECK && !is_not_null(constraint))
		ereport(ERROR,
				(errcode(ERRCODE_WRONG_OBJECT_TYPE),
				 errmsg("constraint \"%s\" is not a CHECK or NOT NULL constraint", NameStr(((Form_pg_constraint) GETSTRUCT(constraint))->conname))));
	*relation_oid = ((Form_pg_constraint) GETSTRUCT(constraint))->conrelid;
	if (is_not_null(constraint))
		expression = column_is_not_null(*relation_oid, extractNotNullColumn(constraint));
	else
		expression = stringToNode(TextDatumGetCString(SysCacheGetAttrNotNull(CONSTROID, constraint, Anum_pg_constraint_conbin)));
	ReleaseSysCache(constraint);
	return expression;
}

static bool
is_not_null(HeapTuple constraint)
{
	return ((Form_pg_constraint) GETSTRUCT(constraint))->contype == CONSTRAINT_NOTNULL;
}

static Node *
column_is_not_null(Oid table_oid, AttrNumber attnum)
{
	HeapTuple	attribute = SearchSysCacheAttNum(table_oid, attnum);
	Form_pg_attribute column;
	NullTest   *is_given;

	if (!HeapTupleIsValid(attribute))
		return NULL;
	column = (Form_pg_attribute) GETSTRUCT(attribute);
	is_given = makeNode(NullTest);
	is_given->arg = (Expr *) makeVar(1, attnum, column->atttypid, column->atttypmod, column->attcollation, 0);
	is_given->nulltesttype = IS_NOT_NULL;
	is_given->location = -1;
	ReleaseSysCache(attribute);
	return (Node *) is_given;
}

Datum
rowbranch_copy_index(PG_FUNCTION_ARGS)
{
	Oid			index_oid;
	Oid			table_oid;
	Oid			beside_oid;
	bool		unique_among_live_rows;
	char	   *excludes_by = PG_ARGISNULL(4) ? NULL : NameStr(*PG_GETARG_NAME(4));

	rowbranch_only_the_extension_body("copy_index");
	if (PG_ARGISNULL(0) || PG_ARGISNULL(1) || PG_ARGISNULL(2) || PG_ARGISNULL(3))
		ereport(ERROR,
				(errcode(ERRCODE_NULL_VALUE_NOT_ALLOWED),
				 errmsg("rowbranch.copy_index() takes an index, a relation, a name and whether live rows are unique, not NULL")));
	index_oid = PG_GETARG_OID(0);
	beside_oid = PG_GETARG_OID(1);
	unique_among_live_rows = PG_GETARG_BOOL(3);
	table_oid = IndexGetRelation(index_oid, true);
	rowbranch_require_own_storage_table(beside_oid, table_oid, unique_among_live_rows || excludes_by != NULL ? FIRST_COLUMNS_OF_A_LAYER : NO_FIXED_COLUMN);
	make_copy(index_oid, table_oid, beside_oid, NameStr(*PG_GETARG_NAME(2)), unique_among_live_rows, excludes_by, PG_GETARG_BOOL(5), false);
	PG_RETURN_VOID();
}

Datum
rowbranch_hold_to_follow(PG_FUNCTION_ARGS)
{
	rowbranch_only_the_extension_body("hold_to_follow");
	LockRelationOid(PG_GETARG_OID(0), AccessExclusiveLock);
	PG_RETURN_VOID();
}

Datum
rowbranch_hold_if_free(PG_FUNCTION_ARGS)
{
	rowbranch_only_the_extension_body("hold_if_free");
	PG_RETURN_BOOL(ConditionalLockRelationOid(PG_GETARG_OID(0), ShareUpdateExclusiveLock) &&
				   ConditionalLockRelationOid(PG_GETARG_OID(1), AccessExclusiveLock));
}

Datum
rowbranch_table_is_held(PG_FUNCTION_ARGS)
{
	rowbranch_only_the_extension_body("table_is_held");
	PG_RETURN_BOOL(CheckRelationOidLockedByMe(PG_GETARG_OID(0), ShareLock, true));
}

Datum
rowbranch_is_an_index_made_now(PG_FUNCTION_ARGS)
{
	HeapTuple	index;
	HeapTuple	first_column;
	bool		is_made_now;

	rowbranch_only_the_extension_body("is_an_index_made_now");
	index = SearchSysCache1(INDEXRELID, PG_GETARG_DATUM(0));
	first_column = SearchSysCache2(ATTNUM, PG_GETARG_DATUM(0), Int16GetDatum(1));
	is_made_now = HeapTupleIsValid(index) && HeapTupleIsValid(first_column) && is_written_by_the_statement(index) &&
		(rowbranch_index_statement.makes_anew || is_written_by_the_statement(first_column));
	if (HeapTupleIsValid(index))
		ReleaseSysCache(index);
	if (HeapTupleIsValid(first_column))
		ReleaseSysCache(first_column);
	PG_RETURN_BOOL(is_made_now);
}

static bool
is_written_by_the_statement(HeapTuple row)
{
	TransactionId writer = HeapTupleHeaderGetXmin(row->t_data);

	return TransactionIdIsCurrentTransactionId(writer) ||
		(TransactionIdIsValid(rowbranch_index_statement.since) && TransactionIdIsNormal(writer) && TransactionIdFollowsOrEquals(writer, rowbranch_index_statement.since));
}

Datum
rowbranch_wait_for_a_validation(PG_FUNCTION_ARGS)
{
	rowbranch_only_the_extension_body("wait_for_a_validation");
	LockRelationOid(PG_GETARG_OID(0), ShareUpdateExclusiveLock);
	PG_RETURN_VOID();
}

Datum
rowbranch_drop_copy(PG_FUNCTION_ARGS)
{
	Oid			table_oid = PG_GETARG_OID(0);
	ObjectAddress copy = {RelationRelationId, PG_GETARG_OID(1), 0};
	Oid			constraint_oid;
	Oid			beside_oid;

	rowbranch_only_the_extension_body("drop_copy");
	constraint_oid = get_index_constraint(copy.objectId);
	beside_oid = IndexGetRelation(copy.objectId, true);
	if (!OidIsValid(beside_oid) || !CheckRelationOidLockedByMe(table_oid, AccessExclusiveLock, true))
		PG_RETURN_VOID();
	rowbranch_require_own_storage_table(beside_oid, table_oid, NO_FIXED_COLUMN);
	LockRelationOid(beside_oid, AccessExclusiveLock);
	if (rowbranch_rewrite.is_beside_the_table)
		note_a_copy_dropped(copy.objectId);
	if (OidIsValid(constraint_oid))
		ObjectAddressSet(copy, ConstraintRelationId, constraint_oid);
	if (OidIsValid(constraint_oid) || SearchSysCacheExists1(RELOID, ObjectIdGetDatum(copy.objectId)))
		performDeletion(&copy, DROP_RESTRICT, PERFORM_DELETION_INTERNAL);
	PG_RETURN_VOID();
}

void
rowbranch_drop_copies_without_some_versions(Oid history_oid)
{
	Relation	history = table_open(history_oid, AccessExclusiveLock);
	List	   *copies = RelationGetIndexList(history);

	table_close(history, NoLock);
	foreach_oid(copy_oid, copies)
	{
		ObjectAddress copy = {RelationRelationId, copy_oid, 0};
		char	   *comment = GetComment(copy_oid, RelationRelationId, 0);

		if (comment != NULL && strcmp(comment, some_versions_have_no_key) == 0)
			performDeletion(&copy, DROP_RESTRICT, PERFORM_DELETION_INTERNAL);
	}
	CommandCounterIncrement();
}

static void
note_a_copy_dropped(Oid copy_oid)
{
	MemoryContext caller_context = MemoryContextSwitchTo(TopTransactionContext);

	rowbranch_rewrite.copies_dropped = lappend(rowbranch_rewrite.copies_dropped, makeString(get_rel_name(copy_oid)));
	MemoryContextSwitchTo(caller_context);
}

void
rowbranch_bring_in_copies_behind_a_concurrent_statement(Oid table_oid)
{
	MemoryContext of_the_portal = ActivePortal->portalContext;

	foreach_ptr(CopyOutOfStep, one, copies_out_of_step(table_oid, of_the_portal))
	{
		start_the_next_transaction(of_the_portal);
		if (OidIsValid(one->to_drop))
			drop_concurrently(one->to_drop);
		else if (one->unique_among_live_rows)
		{
			Oid			argument_types[2] = {REGCLASSOID, REGCLASSOID};
			Datum		arguments[2] = {ObjectIdGetDatum(one->table), ObjectIdGetDatum(one->to_copy)};

			rowbranch_call_as_the_owner_of_the_schema("refuse_values_held_twice", 2, argument_types, arguments);
			make_copy(one->to_copy, one->table, one->beside, one->named, true, one->excludes_by, false, false);
		}
		else
			make_copy(one->to_copy, one->table, one->beside, one->named, false, NULL, one->for_writes, true);
	}
}

static List *
copies_out_of_step(Oid table_oid, MemoryContext kept_in)
{
	List	   *found = NIL;
	Oid			one_table[] = {OIDOID};
	Datum		the_table[] = {ObjectIdGetDatum(table_oid)};
	Oid			caller;
	int			caller_security_context;

	GetUserIdAndSecContext(&caller, &caller_security_context);
	SetUserIdAndSecContext(rowbranch_owner_of_the_extension_schema(), caller_security_context | SECURITY_LOCAL_USERID_CHANGE);
	PG_TRY();
	{
		SPI_connect();
		if (SPI_execute_with_args("SELECT e.relid, s.to_copy, s.beside, s.named, s.to_drop, s.unique_among_live_rows, s.excludes_by, s.for_writes"
								  "  FROM rowbranch.enabled e"
								  " CROSS JOIN LATERAL rowbranch.copies_out_of_step(e.relid, e.history, e.layer, e.layer_history) AS s"
								  " WHERE e.relid = $1",
								  1, one_table, the_table, NULL, true, 0) != SPI_OK_SELECT)
			elog(ERROR, "could not list the index copies that are out of step");
		for (uint64 row = 0; row < SPI_processed; row++)
		{
			HeapTuple	listed = SPI_tuptable->vals[row];
			TupleDesc	columns = SPI_tuptable->tupdesc;
			MemoryContext of_the_query = MemoryContextSwitchTo(kept_in);
			CopyOutOfStep *one = palloc0(sizeof(CopyOutOfStep));
			bool		is_null;
			Datum		named;

			one->table = DatumGetObjectId(SPI_getbinval(listed, columns, 1, &is_null));
			one->to_copy = DatumGetObjectId(SPI_getbinval(listed, columns, 2, &is_null));
			one->beside = DatumGetObjectId(SPI_getbinval(listed, columns, 3, &is_null));
			named = SPI_getbinval(listed, columns, 4, &is_null);
			one->named = is_null ? NULL : pstrdup(NameStr(*DatumGetName(named)));
			one->to_drop = DatumGetObjectId(SPI_getbinval(listed, columns, 5, &is_null));
			one->unique_among_live_rows = DatumGetBool(SPI_getbinval(listed, columns, 6, &is_null)) && !is_null;
			named = SPI_getbinval(listed, columns, 7, &is_null);
			one->excludes_by = is_null ? NULL : pstrdup(NameStr(*DatumGetName(named)));
			one->for_writes = DatumGetBool(SPI_getbinval(listed, columns, 8, &is_null)) && !is_null;
			found = lappend(found, one);
			MemoryContextSwitchTo(of_the_query);
		}
		SPI_finish();
	}
	PG_FINALLY();
	{
		SetUserIdAndSecContext(caller, caller_security_context);
	}
	PG_END_TRY();
	return found;
}

static void
start_the_next_transaction(MemoryContext of_the_portal)
{
	if (ActiveSnapshotSet())
		PopActiveSnapshot();
	CommitTransactionCommand();
	StartTransactionCommand();
	MemoryContextSwitchTo(of_the_portal);
	ActivePortal->portalSnapshot = NULL;
	EnsurePortalSnapshotExists();
}

static void
drop_concurrently(Oid copy_oid)
{
	ObjectAddress copy = {RelationRelationId, copy_oid, 0};
	ObjectAddresses *copy_alone = new_object_addresses();
	Oid			beside_oid = IndexGetRelation(copy_oid, true);

	if (!OidIsValid(beside_oid))
		return;
	LockRelationOid(beside_oid, ShareUpdateExclusiveLock);
	if (!SearchSysCacheExists1(RELOID, ObjectIdGetDatum(copy_oid)))
		return;
	add_exact_object_address(&copy, copy_alone);
	performMultipleDeletions(copy_alone, DROP_RESTRICT, PERFORM_DELETION_CONCURRENTLY | PERFORM_DELETION_INTERNAL);
}

static void
make_copy(Oid index_oid, Oid table_oid, Oid beside_oid, char *named, bool unique_among_live_rows, const char *excludes_by, bool for_writes, bool concurrently)
{
	Relation	table = try_table_open(table_oid, AccessShareLock);
	Relation	index_of_the_table;
	IndexStmt  *copy;
	bool		is_deferrable;
	bool		has_layers_left_out = false;
	bool		has_every_key;
	IndexStmt  *of_the_rest = NULL;

	if (table == NULL)
		return;
	index_of_the_table = try_index_open(index_oid, AccessShareLock);
	if (index_of_the_table == NULL)
	{
		table_close(table, NoLock);
		return;
	}
	LockRelationOid(beside_oid, concurrently ? ShareUpdateExclusiveLock : ShareLock);
	if (!SearchSysCacheExists1(RELOID, ObjectIdGetDatum(beside_oid)) ||
		OidIsValid(get_relname_relid(named, get_rel_namespace(beside_oid))))
	{
		table_close(table, NoLock);
		index_close(index_of_the_table, NoLock);
		return;
	}
	has_every_key = !for_writes || every_version_has_a_key(beside_oid, index_oid);
	concurrently = concurrently && has_every_key;
	copy = generateClonedIndexStmt(NULL, index_of_the_table, places_beside(table, index_of_the_table, beside_oid), NULL);
	table_close(table, NoLock);
	copy->idxname = named;
	copy->concurrent = concurrently;
	is_deferrable = unique_among_live_rows && !index_of_the_table->rd_index->indimmediate;
	if (unique_among_live_rows)
	{
		List	   *conditions = list_make1(makeBoolExpr(NOT_EXPR, list_make1(makeVar(1, get_attnum(beside_oid, "rb_dead"), BOOLOID, -1, InvalidOid, 0)), -1));

		has_layers_left_out = add_layers_left_out(&conditions, beside_oid, index_oid);
		if (copy->whereClause != NULL)
			conditions = lappend(conditions, copy->whereClause);
		copy->whereClause = (Node *) make_ands_explicit(conditions);
	}
	else
	{
		copy->unique = false;
		copy->nulls_not_distinct = false;
		copy->whereClause = condition_of_versions(beside_oid, for_writes, copy->whereClause);
	}
	copy->iswithoutoverlaps = false;
	copy->primary = false;
	copy->unique = copy->unique && !index_of_the_table->rd_index->indisexclusion;
	copy->isconstraint = false;
	copy->deferrable = is_deferrable;
	copy->initdeferred = is_deferrable;
	if (is_deferrable && copy->unique)
		exclude_the_same_values(copy, index_of_the_table, beside_oid);
	if (excludes_by != NULL && list_length(copy->excludeOpNames) != list_length(copy->indexParams))
		ereport(ERROR,
				(errcode(ERRCODE_WRONG_OBJECT_TYPE),
				 errmsg("index \"%s\" does not exclude rows by an operator for each of its columns", RelationGetRelationName(index_of_the_table))));
	if (is_deferrable && excludes_by == NULL)
		ereport(ERROR,
				(errcode(ERRCODE_WRONG_OBJECT_TYPE),
				 errmsg("index \"%s\" is deferrable and cannot be copied without a method that excludes", RelationGetRelationName(index_of_the_table))));
	if (excludes_by != NULL)
	{
		read_domains_as_their_enums(copy, index_of_the_table, beside_oid);
		exclude_among_one_branch(copy, excludes_by, beside_oid);
	}
	else
		copy->excludeOpNames = NIL;
	copy->tableSpace = NULL;
	copy->reset_default_tblspc = true;
	if (excludes_by == NULL && index_of_the_table->rd_rel->relam == BTREE_AM_OID && get_attnum(beside_oid, "rb_layer") != InvalidAttrNumber &&
		list_length(copy->indexParams) + list_length(copy->indexIncludingParams) < INDEX_MAX_KEYS)
	{
		IndexElem  *layer = makeNode(IndexElem);

		layer->name = "rb_layer";
		copy->indexParams = lcons(layer, copy->indexParams);
	}
	index_close(index_of_the_table, NoLock);
	if (has_layers_left_out)
		of_the_rest = index_of_layers_left_out(copy);
	if (concurrently)
		DefineIndex(beside_oid, copy, InvalidOid, InvalidOid, InvalidOid, -1, false, false, true, false, true);
	else if (!has_every_key)
		index_versions_with_a_key(copy, beside_oid);
	else
		define_copy(copy, beside_oid, index_oid, table_oid);
	if (of_the_rest != NULL)
		define_copy(of_the_rest, beside_oid, index_oid, table_oid);
	if (is_deferrable)
		rowbranch_leave_rechecks_to_the_relay(beside_oid);
}

static Node *
condition_of_versions(Oid history_oid, bool for_writes, Node *condition_of_the_index)
{
	const char *marks[] = {"rb_absent", for_writes ? "rb_dead" : NULL};
	List	   *conditions = NIL;

	for (int nth = 0; nth < lengthof(marks); nth++)
	{
		AttrNumber	mark = marks[nth] == NULL ? InvalidAttrNumber : get_attnum(history_oid, marks[nth]);

		if (AttributeNumberIsValid(mark))
			conditions = lappend(conditions, makeBoolExpr(NOT_EXPR, list_make1(makeVar(1, mark, BOOLOID, -1, InvalidOid, 0)), -1));
	}
	if (for_writes && condition_of_the_index != NULL)
		conditions = lappend(conditions, condition_of_the_index);
	return conditions == NIL ? NULL : (Node *) make_ands_explicit(conditions);
}

static bool
every_version_has_a_key(Oid history_oid, Oid index_oid)
{
	MemoryContext caller_context = CurrentMemoryContext;
	ResourceOwner caller_owner = CurrentResourceOwner;
	Oid			argument_types[2] = {REGCLASSOID, REGCLASSOID};
	Datum		arguments[2] = {ObjectIdGetDatum(history_oid), ObjectIdGetDatum(index_oid)};
	volatile bool has_every_key = true;

	BeginInternalSubTransaction(NULL);
	MemoryContextSwitchTo(caller_context);
	PG_TRY();
	{
		(void) rowbranch_call_as_the_owner_of_the_schema("compute_for_every_version", lengthof(argument_types), argument_types, arguments);
		ReleaseCurrentSubTransaction();
	}
	PG_CATCH();
	{
		ErrorData  *raised;

		MemoryContextSwitchTo(caller_context);
		raised = CopyErrorData();
		FlushErrorState();
		RollbackAndReleaseCurrentSubTransaction();
		if (rowbranch_is_of_the_server(raised))
			ReThrowError(raised);
		has_every_key = false;
	}
	PG_END_TRY();
	MemoryContextSwitchTo(caller_context);
	CurrentResourceOwner = caller_owner;
	return has_every_key;
}

static void
index_versions_with_a_key(IndexStmt *copy, Oid history_oid)
{
	Oid			copy_oid = DefineIndex(history_oid, copy, InvalidOid, InvalidOid, InvalidOid, -1, false, false, true, true, true).objectId;

	rowbranch_index_the_versions(history_oid, copy_oid);
	CreateComments(copy_oid, RelationRelationId, 0, some_versions_have_no_key);
}

static bool
add_layers_left_out(List **conditions, Oid layer_oid, Oid index_oid)
{
	Oid			argument_types[2] = {REGCLASSOID, REGCLASSOID};
	Datum		arguments[2] = {ObjectIdGetDatum(layer_oid), ObjectIdGetDatum(index_oid)};
	Datum		left_out = rowbranch_call_as_the_owner_of_the_schema("layers_left_out_of_a_copy", 2, argument_types, arguments);
	ScalarArrayOpExpr *is_of_another_layer;

	if (ARR_NDIM(DatumGetArrayTypeP(left_out)) == 0)
		return false;
	is_of_another_layer = makeNode(ScalarArrayOpExpr);
	is_of_another_layer->opno = get_negator(Int4EqualOperator);
	is_of_another_layer->args = list_make2(makeVar(1, get_attnum(layer_oid, "rb_layer"), INT4OID, -1, InvalidOid, 0),
										   makeConst(INT4ARRAYOID, -1, InvalidOid, -1, left_out, false, false));
	is_of_another_layer->location = -1;
	*conditions = lappend(*conditions, is_of_another_layer);
	return true;
}

static IndexStmt *
index_of_layers_left_out(IndexStmt *copy)
{
	IndexStmt  *of_the_rest = copyObject(copy);
	ScalarArrayOpExpr *is_of_a_layer_left_out = lsecond_node(ScalarArrayOpExpr, castNode(BoolExpr, of_the_rest->whereClause)->args);

	of_the_rest->idxname = psprintf("%s_rest", copy->idxname);
	is_of_a_layer_left_out->opno = Int4EqualOperator;
	is_of_a_layer_left_out->useOr = true;
	of_the_rest->unique = false;
	of_the_rest->isconstraint = false;
	of_the_rest->deferrable = false;
	of_the_rest->initdeferred = false;
	of_the_rest->excludeOpNames = NIL;
	return of_the_rest;
}

static void
define_copy(IndexStmt *copy, Oid beside_oid, Oid index_oid, Oid table_oid)
{
	MemoryContext caller_context = CurrentMemoryContext;
	char	   *names[2][2] = {{copy->idxname, get_rel_name(index_oid)}, {get_rel_name(beside_oid), get_rel_name(table_oid)}};

	PG_TRY();
	{
		DefineIndex(beside_oid, copy, InvalidOid, InvalidOid, InvalidOid, -1, false, false, true, false, true);
	}
	PG_CATCH();
	{
		ErrorData  *raised;

		MemoryContextSwitchTo(caller_context);
		raised = CopyErrorData();
		FlushErrorState();
		if (raised->detail != NULL && strstr(raised->detail, names[1][0]) != NULL)
			raised->detail = NULL;
		for (int name = 0; name < lengthof(names); name++)
			raised->message = TextDatumGetCString(DirectFunctionCall3Coll(replace_text, C_COLLATION_OID, CStringGetTextDatum(raised->message),
																		  CStringGetTextDatum(names[name][0]), CStringGetTextDatum(names[name][1])));
		ReThrowError(raised);
	}
	PG_END_TRY();
}

static void
exclude_the_same_values(IndexStmt *copy, Relation unique_index, Oid beside_oid)
{
	int			place = 0;
	List	   *nulls_apart = NIL;

	foreach_node(IndexElem, element, copy->indexParams)
	{
		Oid			equality = get_opfamily_member(unique_index->rd_opfamily[place], unique_index->rd_opcintype[place], unique_index->rd_opcintype[place], BTEqualStrategyNumber);

		if (copy->nulls_not_distinct)
		{
			element->expr = column_with_null_as_a_value(beside_oid, get_attnum(beside_oid, element->name));
			element->name = NULL;
			element->opclass = element->opclassopts = NIL;
			if (IsA(element->expr, ArrayExpr))
				equality = ARRAY_EQ_OP;
			else
				nulls_apart = lappend(nulls_apart, is_null(linitial(castNode(CoalesceExpr, element->expr)->args)));
		}
		copy->excludeOpNames = lappend(copy->excludeOpNames, qualified_name_of_the_operator(equality));
		place++;
	}
	foreach_node(IndexElem, element, nulls_apart)
	{
		copy->indexParams = lappend(copy->indexParams, element);
		copy->excludeOpNames = lappend(copy->excludeOpNames, qualified_name_of_the_operator(BooleanEqualOperator));
	}
	copy->unique = false;
	copy->nulls_not_distinct = false;
}

static IndexElem *
is_null(Node *column)
{
	IndexElem  *element = makeNode(IndexElem);
	NullTest   *test = makeNode(NullTest);

	test->arg = (Expr *) copyObject(column);
	test->nulltesttype = IS_NULL;
	test->location = -1;
	element->expr = (Node *) test;
	return element;
}

static void
read_domains_as_their_enums(IndexStmt *copy, Relation index_of_the_table, Oid beside_oid)
{
	int			place = 0;

	foreach_node(IndexElem, element, copy->indexParams)
	{
		if (element->name != NULL && index_of_the_table->rd_opcintype[place] == ANYENUMOID)
		{
			element->expr = column_as_its_base_type(beside_oid, get_attnum(beside_oid, element->name));
			element->name = NULL;
		}
		place++;
	}
}

static Node *
column_as_its_base_type(Oid beside_oid, AttrNumber attnum)
{
	Oid			type_oid;
	int32		modifier;
	Oid			collation_oid;

	get_atttypetypmodcoll(beside_oid, attnum, &type_oid, &modifier, &collation_oid);
	return applyRelabelType((Node *) makeVar(1, attnum, type_oid, modifier, collation_oid, 0), getBaseType(type_oid), -1, collation_oid, COERCE_EXPLICIT_CAST, -1, false);
}

static Node *
column_with_null_as_a_value(Oid beside_oid, AttrNumber attnum)
{
	Oid			type_oid;
	int32		modifier;
	Oid			collation_oid;
	Node	   *column;
	Oid			array_type;

	get_atttypetypmodcoll(beside_oid, attnum, &type_oid, &modifier, &collation_oid);
	column = (Node *) makeVar(1, attnum, type_oid, modifier, collation_oid, 0);
	array_type = get_array_type(type_oid);
	if (OidIsValid(array_type))
	{
		ArrayExpr  *around_it = makeNode(ArrayExpr);

		around_it->element_typeid = type_oid;
		around_it->array_typeid = array_type;
		around_it->array_collid = collation_oid;
		around_it->elements = list_make1(column);
		around_it->location = -1;
		return (Node *) around_it;
	}
	else
	{
		CoalesceExpr *or_empty = makeNode(CoalesceExpr);

		or_empty->coalescetype = type_oid;
		or_empty->coalescecollid = collation_oid;
		or_empty->args = list_make2(column, makeConst(type_oid, -1, collation_oid, -1, PointerGetDatum(construct_empty_array(get_element_type(type_oid))), false, false));
		or_empty->location = -1;
		return (Node *) or_empty;
	}
}

static List *
qualified_name_of_the_operator(Oid operator_oid)
{
	HeapTuple	tuple = SearchSysCache1(OPEROID, ObjectIdGetDatum(operator_oid));
	Form_pg_operator found = (Form_pg_operator) GETSTRUCT(tuple);
	List	   *name = list_make2(makeString(get_namespace_name(found->oprnamespace)), makeString(pstrdup(NameStr(found->oprname))));

	ReleaseSysCache(tuple);
	return name;
}

static void
exclude_among_one_branch(IndexStmt *copy, const char *excludes_by, Oid beside_oid)
{
	bool		by_ranges = strcmp(excludes_by, "gist") == 0;
	IndexElem  *layer = makeNode(IndexElem);

	if (strcmp(copy->accessMethod, excludes_by) != 0)
	{
		copy->options = NIL;
		foreach_node(IndexElem, element, copy->indexParams)
			element->opclass = element->opclassopts = NIL;
	}
	copy->accessMethod = pstrdup(excludes_by);
	copy->isconstraint = true;
	if (by_ranges)
	{
		Var		   *number = makeVar(1, get_attnum(beside_oid, "rb_layer"), INT4OID, -1, InvalidOid, 0);

		layer->expr = (Node *) makeFuncExpr(F_INT4RANGE_INT4_INT4_TEXT, INT4RANGEOID,
											list_make3(number, copyObject(number), makeConst(TEXTOID, -1, DEFAULT_COLLATION_OID, -1, CStringGetTextDatum("[]"), false, false)),
											InvalidOid, InvalidOid, COERCE_EXPLICIT_CALL);
	}
	else
		layer->name = "rb_layer";
	copy->indexParams = lcons(layer, copy->indexParams);
	copy->excludeOpNames = lcons(list_make2(makeString("pg_catalog"), makeString(by_ranges ? "&&" : "=")), copy->excludeOpNames);
}

Datum
rowbranch_method_that_excludes(PG_FUNCTION_ARGS)
{
	ArrayType  *operators;
	oidvector  *classes = (oidvector *) PG_GETARG_POINTER(1);
	Oid			access_method = PG_GETARG_OID(2);
	const char *method = NULL;

	rowbranch_only_the_extension_body("method_that_excludes");
	operators = PG_GETARG_ARRAYTYPE_P(0);
	if (array_contains_nulls(operators) || ArrayGetNItems(ARR_NDIM(operators), ARR_DIMS(operators)) > classes->dim1)
		ereport(ERROR,
				(errcode(ERRCODE_INVALID_PARAMETER_VALUE),
				 errmsg("rowbranch.method_that_excludes() takes an operator class for each operator")));
	if (access_method == GIST_AM_OID || access_method == BTREE_AM_OID)
		method = access_method == GIST_AM_OID ? "gist" : "btree";
	else if (every_operator_is_of(operators, classes, BTREE_AM_OID, BTEqualStrategyNumber))
		method = "btree";
	else if (every_operator_is_of(operators, classes, GIST_AM_OID, InvalidStrategy))
		method = "gist";
	if (method == NULL)
		PG_RETURN_NULL();
	PG_RETURN_DATUM(DirectFunctionCall1(namein, CStringGetDatum(method)));
}

static bool
every_operator_is_of(ArrayType *operators, oidvector *classes, Oid access_method, int strategy)
{
	Oid		   *operator = (Oid *) ARR_DATA_PTR(operators);
	int			key_columns = ArrayGetNItems(ARR_NDIM(operators), ARR_DIMS(operators));

	for (int place = 0; place < key_columns; place++)
	{
		Oid			family;
		Oid			type_oid;
		Oid			default_class = get_opclass_opfamily_and_input_type(classes->values[place], &family, &type_oid) ? GetDefaultOpClass(type_oid, access_method) : InvalidOid;
		int			found = OidIsValid(default_class) ? get_op_opfamily_strategy(operator[place], get_opclass_family(default_class)) : InvalidStrategy;

		if (found == InvalidStrategy || (strategy != InvalidStrategy && found != strategy))
			return false;
	}
	return true;
}

Datum
rowbranch_is_kept_by_known_code(PG_FUNCTION_ARGS)
{
	HeapTuple	index;
	bool		is_known;

	rowbranch_only_the_extension_body("is_kept_by_known_code");
	index = SearchSysCache1(INDEXRELID, ObjectIdGetDatum(PG_GETARG_OID(0)));
	if (!HeapTupleIsValid(index))
		PG_RETURN_BOOL(false);
	is_known = every_class_is_known(index) && every_type_is_known(index);
	ReleaseSysCache(index);
	PG_RETURN_BOOL(is_known);
}

static bool
every_class_is_known(HeapTuple index)
{
	Form_pg_index held = (Form_pg_index) GETSTRUCT(index);
	oidvector  *classes = (oidvector *) DatumGetPointer(SysCacheGetAttrNotNull(INDEXRELID, index, Anum_pg_index_indclass));

	for (int place = 0; place < held->indnkeyatts; place++)
	{
		if (!is_known_object(OperatorClassRelationId, classes->values[place], held->indisexclusion))
			return false;
	}
	return true;
}

static bool
every_type_is_known(HeapTuple index)
{
	Form_pg_index held = (Form_pg_index) GETSTRUCT(index);
	bool		has_no_expression;
	Datum		stored = SysCacheGetAttr(INDEXRELID, index, Anum_pg_index_indexprs, &has_no_expression);

	if (held->indisunique && held->indisexclusion)
		return true;
	for (int place = 0; place < held->indnatts; place++)
	{
		if (held->indkey.values[place] != 0 && !is_known_type(get_atttype(held->indrelid, held->indkey.values[place]), held->indisexclusion))
			return false;
	}
	if (has_no_expression)
		return true;
	foreach_ptr(Node, expression, (List *) stringToNode(TextDatumGetCString(stored)))
	{
		Oid			type_oid = exprType(expression);

		if (!is_known_type(type_oid, held->indisexclusion) || (type_oid >= FirstNormalObjectId && get_typtype(type_oid) == TYPTYPE_DOMAIN))
			return false;
	}
	return true;
}

static bool
is_known_type(Oid type_oid, bool of_an_extension_too)
{
	HeapTuple	type = SearchSysCache1(TYPEOID, ObjectIdGetDatum(type_oid));
	Form_pg_type held;
	bool		is_known;

	if (!HeapTupleIsValid(type))
		return false;
	held = (Form_pg_type) GETSTRUCT(type);
	if (held->typtype == TYPTYPE_DOMAIN)
		is_known = is_known_type(held->typbasetype, of_an_extension_too);
	else
		is_known = held->typtype == TYPTYPE_ENUM || is_known_object(TypeRelationId, type_oid, of_an_extension_too);
	ReleaseSysCache(type);
	return is_known;
}

static bool
is_known_object(Oid catalog, Oid object, bool of_an_extension_too)
{
	return object < FirstNormalObjectId || (of_an_extension_too && OidIsValid(getExtensionOfObject(catalog, object)));
}

static AttrMap *
places_beside(Relation table, Relation index, Oid beside_oid)
{
	AttrMap    *places = make_attrmap(RelationGetDescr(table)->natts);
	Relation	beside = table_open(beside_oid, NoLock);
	int			fixed_columns = RelationGetDescr(beside)->natts - RelationGetDescr(table)->natts;
	Bitmapset  *columns_read = NULL;

	for (int place = 0; place < index->rd_index->indnatts; place++)
		columns_read = bms_add_member(columns_read, index->rd_index->indkey.values[place] - FirstLowInvalidHeapAttributeNumber);
	add_columns_read_by(index->rd_indextuple, Anum_pg_index_indexprs, &columns_read);
	add_columns_read_by(index->rd_indextuple, Anum_pg_index_indpred, &columns_read);
	require_columns_beside(table, columns_read, beside, fixed_columns);
	table_close(beside, NoLock);
	for (int place = 0; place < places->maplen; place++)
		places->attnums[place] = place + 1 + fixed_columns;
	return places;
}

static void
add_columns_read_by(HeapTuple index, AttrNumber stored_as, Bitmapset **columns_read)
{
	bool		is_absent;
	Datum		stored = SysCacheGetAttr(INDEXRELID, index, stored_as, &is_absent);

	if (!is_absent)
		pull_varattnos(stringToNode(TextDatumGetCString(stored)), 1, columns_read);
}

static void
require_columns_beside(Relation table, Bitmapset *columns_read, Relation beside, int fixed)
{
	TupleDesc	columns = RelationGetDescr(table);
	TupleDesc	columns_beside = RelationGetDescr(beside);

	for (int member = -1; (member = bms_next_member(columns_read, member)) >= 0;)
	{
		int			place = member + FirstLowInvalidHeapAttributeNumber;
		int64		place_beside = (int64) place + fixed;

		if (place < 1)
			continue;
		if (place_beside < 1 || place_beside > columns_beside->natts ||
			TupleDescAttr(columns, place - 1)->atttypid != TupleDescAttr(columns_beside, place_beside - 1)->atttypid)
			ereport(ERROR,
					(errcode(ERRCODE_DATATYPE_MISMATCH),
					 errmsg("\"%s\" does not keep the column %d of \"%s\" as its column " INT64_FORMAT, RelationGetRelationName(beside), place,
							RelationGetRelationName(table), place_beside)));
	}
}

static CreateTrigStmt *
trigger_calling(char *trigger_name, char *function_name)
{
	CreateTrigStmt *trigger = makeNode(CreateTrigStmt);

	trigger->trigname = trigger_name;
	trigger->funcname = list_make2(makeString("rowbranch"), makeString(function_name));
	return trigger;
}

static void
add_system_trigger(Oid table_oid, CreateTrigStmt *trigger, char fires_when, ArrayType *beside)
{
	ObjectAddress made = CreateTriggerFiringOn(trigger, NULL, table_oid, InvalidOid, InvalidOid, InvalidOid, InvalidOid, InvalidOid,
											   NULL, true, false, fires_when);

	for (int nth = 0; nth < ArrayGetNItems(ARR_NDIM(beside), ARR_DIMS(beside)); nth++)
	{
		ObjectAddress relation = {RelationRelationId, ((Oid *) ARR_DATA_PTR(beside))[nth], 0};

		recordDependencyOn(&made, &relation, DEPENDENCY_INTERNAL);
	}
}

void
rowbranch_require_own_storage_table(Oid beside_oid, Oid table_oid, int columns_read)
{
	rowbranch_require_storage_table(beside_oid, table_oid, columns_read);
	require_owner(beside_oid);
}

void
rowbranch_require_storage_table(Oid beside_oid, Oid table_oid, int columns_read)
{
	static const struct
	{
		int			read_as;
		const char *name;
		Oid			type;
		AttrNumber	place;
	}			columns[] = {
		{COLUMN_OF_THE_LAYER, "rb_layer", INT4OID, InvalidAttrNumber},
		{COLUMNS_OF_A_DEATH, "rb_died_seq", INT8OID, InvalidAttrNumber},
		{COLUMNS_OF_A_DEATH, "rb_died_xid", XID8OID, InvalidAttrNumber},
		{FIRST_COLUMNS_OF_A_LAYER, "rb_layer", INT4OID, LAYER_NUMBER_ATTNO},
		{FIRST_COLUMNS_OF_A_LAYER, "rb_dead", BOOLOID, LAYER_DEAD_ATTNO},
	};
	bool		is_kept;

	rowbranch_require_relation(beside_oid);
	is_kept = get_rel_namespace(beside_oid) == get_namespace_oid("rowbranch_storage", false) && get_rel_relkind(beside_oid) == RELKIND_RELATION &&
		(table_oid == ANY_TABLE || number_in_the_name_of(beside_oid) == table_oid);
	for (int nth = 0; is_kept && nth < lengthof(columns); nth++)
	{
		AttrNumber	place = columns_read & columns[nth].read_as ? get_attnum(beside_oid, columns[nth].name) : InvalidAttrNumber;

		if (columns_read & columns[nth].read_as)
			is_kept = place != InvalidAttrNumber && get_atttype(beside_oid, place) == columns[nth].type &&
				(columns[nth].place == InvalidAttrNumber || columns[nth].place == place);
	}
	if (!is_kept)
		ereport(ERROR,
				(errcode(ERRCODE_WRONG_OBJECT_TYPE),
				 errmsg("\"%s\" is not a relation pg_rowbranch keeps beside %s", get_rel_name(beside_oid),
						table_oid == ANY_TABLE ? "a table" : psprintf("\"%s\"", get_rel_name(table_oid)))));
}

static Oid
number_in_the_name_of(Oid beside_oid)
{
	const char *kind_and_number = strchr(get_rel_name(beside_oid), '_');

	return kind_and_number == NULL ? InvalidOid : atooid(kind_and_number + 1);
}

void
rowbranch_require_relation(Oid relation_oid)
{
	if (!SearchSysCacheExists1(RELOID, ObjectIdGetDatum(relation_oid)))
		ereport(ERROR,
				(errcode(ERRCODE_UNDEFINED_TABLE),
				 errmsg("relation with OID %u does not exist", relation_oid)));
}

void
rowbranch_require_type(Oid type_oid)
{
	if (!SearchSysCacheExists1(TYPEOID, ObjectIdGetDatum(type_oid)))
		ereport(ERROR,
				(errcode(ERRCODE_UNDEFINED_OBJECT),
				 errmsg("type with OID %u does not exist", type_oid)));
}

static void
require_owner(Oid relation_oid)
{
	if (!object_ownercheck(RelationRelationId, relation_oid, GetUserId()))
		aclcheck_error(ACLCHECK_NOT_OWNER, get_relkind_objtype(get_rel_relkind(relation_oid)), get_rel_name(relation_oid));
}
