#include "postgres.h"

#include "access/genam.h"
#include "access/stratnum.h"
#include "access/table.h"
#include "access/tableam.h"
#include "access/transam.h"
#include "access/xact.h"
#include "catalog/namespace.h"
#include "catalog/pg_class.h"
#include "catalog/pg_namespace.h"
#include "catalog/pg_operator.h"
#include "catalog/pg_proc.h"
#include "catalog/pg_type.h"
#include "miscadmin.h"
#include "parser/parse_coerce.h"
#include "storage/lmgr.h"
#include "utils/acl.h"
#include "utils/fmgroids.h"
#include "utils/lsyscache.h"
#include "utils/rel.h"
#include "utils/relcache.h"
#include "utils/snapmgr.h"
#include "utils/syscache.h"

#include "rowbranch.h"

static bool may_lock_rows(Oid role, Oid table_oid);
static bool lock_row_in_the_layer(Relation layer, const RowbranchReference *reference);
static Relation open_index_of_the_key(Relation layer, const RowbranchReference *reference, ScanKey conditions);
static bool is_searched_by(Relation index, Relation layer, const RowbranchReference *reference, ScanKey conditions);
static bool is_newer_than_the_snapshot(Relation index);
static bool set_condition(ScanKey conditions, Relation index, Relation layer, const RowbranchReference *reference, int nth);
static bool may_compare(Oid equality, Oid left_type, Oid right_type);
static bool lock_row(Relation layer, TupleTableSlot *row);

bool
rowbranch_lock_the_row_held(const RowbranchReference *reference)
{
	Oid			owner;
	Oid			caller;
	int			caller_context;
	bool		is_locked;
	Relation	layer;

	LockRelationOid(reference->table_oid, RowShareLock);
	owner = rowbranch_owner_of_relation(reference->table_oid);
	if (XactReadOnly || !rowbranch_is_enabled_table(reference->table_oid) || !may_lock_rows(owner, reference->table_oid))
		return false;
	layer = table_open(get_relname_relid(psprintf("layer_%u", reference->table_oid), get_namespace_oid("rowbranch_storage", false)), RowShareLock);
	GetUserIdAndSecContext(&caller, &caller_context);
	SetUserIdAndSecContext(owner, caller_context | SECURITY_LOCAL_USERID_CHANGE);
	PushActiveSnapshot(GetTransactionSnapshot());
	is_locked = lock_row_in_the_layer(layer, reference);
	PopActiveSnapshot();
	SetUserIdAndSecContext(caller, caller_context);
	table_close(layer, NoLock);
	return is_locked;
}

static bool
may_lock_rows(Oid role, Oid table_oid)
{
	return pg_class_aclmask(table_oid, role, ACL_SELECT | ACL_UPDATE, ACLMASK_ALL) == (ACL_SELECT | ACL_UPDATE) &&
		object_aclcheck(NamespaceRelationId, get_rel_namespace(table_oid), role, ACL_USAGE) == ACLCHECK_OK;
}

static bool
lock_row_in_the_layer(Relation layer, const RowbranchReference *reference)
{
	ScanKeyData conditions[INDEX_MAX_KEYS];
	Relation	index = open_index_of_the_key(layer, reference, conditions);
	TupleTableSlot *row;
	IndexScanDesc scan;
	bool		is_locked;

	if (index == NULL)
		return false;
	row = table_slot_create(layer, NULL);
	scan = index_beginscan(layer, index, GetActiveSnapshot(), NULL, reference->column_count + 1, 0);
	index_rescan(scan, conditions, reference->column_count + 1, NULL, 0);
	is_locked = index_getnext_slot(scan, ForwardScanDirection, row) && !rowbranch_is_dead(row) && lock_row(layer, row);
	index_endscan(scan);
	ExecDropSingleTupleTableSlot(row);
	index_close(index, NoLock);
	return is_locked;
}

static Relation
open_index_of_the_key(Relation layer, const RowbranchReference *reference, ScanKey conditions)
{
	foreach_oid(index_oid, RelationGetIndexList(layer))
	{
		Relation	index = index_open(index_oid, RowShareLock);

		if (is_searched_by(index, layer, reference, conditions))
			return index;
		index_close(index, NoLock);
	}
	return NULL;
}

static bool
is_searched_by(Relation index, Relation layer, const RowbranchReference *reference, ScanKey conditions)
{
	Form_pg_index form = index->rd_index;

	if (!form->indisvalid || is_newer_than_the_snapshot(index) || form->indnkeyatts != reference->column_count + 1 || form->indkey.values[0] != LAYER_NUMBER_ATTNO)
		return false;
	ScanKeyInit(&conditions[0], 1, BTEqualStrategyNumber, F_INT4EQ, Int32GetDatum(reference->layer));
	for (int nth = 0; nth < reference->column_count; nth++)
	{
		if (!set_condition(conditions, index, layer, reference, nth))
			return false;
	}
	return true;
}

static bool
is_newer_than_the_snapshot(Relation index)
{
	return index->rd_index->indcheckxmin && !TransactionIdPrecedes(HeapTupleHeaderGetXmin(index->rd_indextuple->t_data), TransactionXmin);
}

static bool
set_condition(ScanKey conditions, Relation index, Relation layer, const RowbranchReference *reference, int nth)
{
	AttrNumber	column = reference->columns[nth] + LAYER_FIXED_COLUMNS;
	Oid			equality = reference->equality[nth];
	Oid			left_type;
	Oid			right_type;
	int			place = 1;

	while (place < index->rd_index->indnkeyatts && index->rd_index->indkey.values[place] != column)
		place++;
	op_input_types(equality, &left_type, &right_type);
	if (place == index->rd_index->indnkeyatts || index->rd_indcollation[place] != TupleDescAttr(RelationGetDescr(layer), column - 1)->attcollation ||
		get_op_opfamily_strategy(equality, index->rd_opfamily[place]) != BTEqualStrategyNumber || !IsBinaryCoercible(reference->types[nth], right_type) ||
		!may_compare(equality, left_type, right_type))
		return false;
	ScanKeyEntryInitialize(&conditions[place], 0, place + 1, BTEqualStrategyNumber, right_type, index->rd_indcollation[place], get_opcode(equality), reference->values[nth]);
	return true;
}

static bool
may_compare(Oid equality, Oid left_type, Oid right_type)
{
	Oid			schemas[] = {
		GetSysCacheOid1(OPEROID, Anum_pg_operator_oprnamespace, ObjectIdGetDatum(equality)),
		GetSysCacheOid1(TYPEOID, Anum_pg_type_typnamespace, ObjectIdGetDatum(left_type)),
		GetSysCacheOid1(TYPEOID, Anum_pg_type_typnamespace, ObjectIdGetDatum(right_type)),
	};

	for (int nth = 0; nth < lengthof(schemas); nth++)
	{
		if (object_aclcheck(NamespaceRelationId, schemas[nth], GetUserId(), ACL_USAGE) != ACLCHECK_OK)
			return false;
	}
	return object_aclcheck(ProcedureRelationId, get_opcode(equality), GetUserId(), ACL_EXECUTE) == ACLCHECK_OK;
}

static bool
lock_row(Relation layer, TupleTableSlot *row)
{
	ItemPointerData place = row->tts_tid;
	TM_FailureData unused;

	return table_tuple_lock(layer, &place, GetActiveSnapshot(), row, GetCurrentCommandId(true), LockTupleKeyShare, LockWaitBlock,
							TUPLE_LOCK_FLAG_LOCK_UPDATE_IN_PROGRESS, &unused) == TM_Ok;
}
