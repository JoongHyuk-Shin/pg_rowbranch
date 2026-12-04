#include "postgres.h"

#include "access/genam.h"
#include "access/relation.h"
#include "access/stratnum.h"
#include "access/table.h"
#include "access/tableam.h"
#include "access/transam.h"
#include "access/xact.h"
#include "catalog/namespace.h"
#include "executor/tuptable.h"
#include "fmgr.h"
#include "funcapi.h"
#include "utils/fmgroids.h"
#include "utils/inval.h"
#include "utils/lsyscache.h"
#include "utils/rel.h"
#include "utils/snapmgr.h"
#include "utils/tuplestore.h"

#include "current_branch.h"
#include "keyed.h"
#include "upsert.h"

typedef struct Storage
{
	Relation	rel;
	Relation	index;
	TupleTableSlot *slot;
	AttrNumber *columns;
	AttrNumber	seq;
	AttrNumber	dead;
	AttrNumber	until;
} Storage;

typedef struct Tables
{
	bool		is_valid;
	Oid			rowtype;
	Oid			data;
	Oid			base;
} Tables;

typedef struct Probe
{
	Datum		key;
	RegProcedure equal;
	Oid			collation;
	Snapshot	snapshot;
} Probe;

static Tables tables;

PG_FUNCTION_INFO_V1(rowbranch_keyed_row);
PG_FUNCTION_INFO_V1(rowbranch_seen_by_statement);

static void forget_tables(Datum arg, Oid relid);
static const Tables *tables_of(Oid rowtype);

static void open_storage(Storage *storage, Oid relid, TupleDesc row);
static void close_storage(Storage *storage);
static TupleTableSlot *visible_version(Storage *storage, Probe *probe, int32 layer, int64 bound, bool *is_dead);
static void put_row(ReturnSetInfo *rsinfo, Storage *storage, TupleTableSlot *slot);
static AttrNumber column_named(Relation rel, const char *name);

void
rowbranch_keyed_init(void)
{
	CacheRegisterRelcacheCallback(forget_tables, (Datum) 0);
}

Datum
rowbranch_keyed_row(PG_FUNCTION_ARGS)
{
	ReturnSetInfo *rsinfo = (ReturnSetInfo *) fcinfo->resultinfo;
	const Tables *found = tables_of(get_fn_expr_argtype(fcinfo->flinfo, 0));
	const int32 *layers;
	const int64 *bounds;
	int			depth;
	Storage		storage[2] = {0};
	Probe		probe;

	if (found == NULL || PG_ARGISNULL(1))
		elog(ERROR, "rowbranch.keyed_row needs a row of an enabled table and a key");
	InitMaterializedSRF(fcinfo, MAT_SRF_USE_EXPECTED_DESC);
	depth = rowbranch_session_chain(&layers, &bounds);
	open_storage(&storage[0], found->data, rsinfo->setDesc);
	probe.key = PG_GETARG_DATUM(1);
	probe.equal = get_opcode(get_opfamily_member(storage[0].index->rd_opfamily[1], storage[0].index->rd_opcintype[1],
												 storage[0].index->rd_opcintype[1], BTEqualStrategyNumber));
	probe.collation = storage[0].index->rd_indcollation[1];
	probe.snapshot = GetActiveSnapshot();
	for (int level = 0; level < depth; level++)
	{
		bool		is_dead = false;
		Storage    *source = &storage[0];
		TupleTableSlot *slot = visible_version(source, &probe, layers[level], level == 0 ? PG_INT64_MAX : bounds[level],
											   &is_dead);

		if (slot == NULL && level > 0)
		{
			source = &storage[1];
			if (source->rel == NULL)
				open_storage(source, found->base, rsinfo->setDesc);
			slot = visible_version(source, &probe, layers[level], bounds[level], &is_dead);
		}
		if (slot == NULL)
			continue;
		if (!is_dead)
			put_row(rsinfo, source, slot);
		break;
	}
	if (storage[1].rel != NULL)
		close_storage(&storage[1]);
	close_storage(&storage[0]);
	return (Datum) 0;
}

Datum
rowbranch_seen_by_statement(PG_FUNCTION_ARGS)
{
	TransactionId xmin = DatumGetTransactionId(PG_GETARG_DATUM(0));

	if (!TransactionIdIsNormal(xmin) || TransactionIdIsCurrentTransactionId(xmin))
		PG_RETURN_BOOL(true);
	PG_RETURN_BOOL(!XidInMVCCSnapshot(xmin, GetActiveSnapshot()));
}

static void
forget_tables(Datum arg, Oid relid)
{
	tables.is_valid = false;
}

static const Tables *
tables_of(Oid rowtype)
{
	Oid			view;

	if (tables.is_valid && tables.rowtype == rowtype)
		return &tables;
	tables.is_valid = false;
	view = get_typ_typrelid(rowtype);
	tables.data = OidIsValid(view) ? rowbranch_data_of(view) : InvalidOid;
	if (!OidIsValid(tables.data))
		return NULL;
	tables.base = get_relname_relid(psprintf("base_%s", get_rel_name(tables.data) + 5), get_rel_namespace(tables.data));
	tables.rowtype = rowtype;
	tables.is_valid = true;
	return &tables;
}

static void
open_storage(Storage *storage, Oid relid, TupleDesc row)
{
	if (!OidIsValid(relid))
		elog(ERROR, "rowbranch.keyed_row found no storage table");
	storage->rel = table_open(relid, AccessShareLock);
	storage->index = index_open(RelationGetPrimaryKeyIndex(storage->rel, false), AccessShareLock);
	storage->slot = table_slot_create(storage->rel, NULL);
	storage->columns = palloc(sizeof(AttrNumber) * row->natts);
	for (int i = 0; i < row->natts; i++)
		storage->columns[i] = TupleDescAttr(row, i)->attisdropped ? InvalidAttrNumber :
			column_named(storage->rel, NameStr(TupleDescAttr(row, i)->attname));
	storage->seq = column_named(storage->rel, "rb_seq");
	storage->dead = column_named(storage->rel, "rb_dead");
	storage->until = get_attnum(relid, "rb_until");
}

static void
close_storage(Storage *storage)
{
	ExecDropSingleTupleTableSlot(storage->slot);
	index_close(storage->index, AccessShareLock);
	table_close(storage->rel, AccessShareLock);
}

static TupleTableSlot *
visible_version(Storage *storage, Probe *probe, int32 layer, int64 bound, bool *is_dead)
{
	ScanKeyData keys[2];
	IndexScanDesc scan;
	TupleTableSlot *found = NULL;
	bool		isnull;

	ScanKeyInit(&keys[0], 1, BTEqualStrategyNumber, F_INT4EQ, Int32GetDatum(layer));
	ScanKeyInit(&keys[1], 2, BTEqualStrategyNumber, probe->equal, probe->key);
	keys[1].sk_collation = probe->collation;
	scan = index_beginscan(storage->rel, storage->index, probe->snapshot, NULL, 2, 0);
	index_rescan(scan, keys, 2, NULL, 0);
	while (found == NULL && index_getnext_slot(scan, ForwardScanDirection, storage->slot))
	{
		int64		seq = DatumGetInt64(slot_getattr(storage->slot, storage->seq, &isnull));
		Datum		until = storage->until == InvalidAttrNumber ? (Datum) 0 :
			slot_getattr(storage->slot, storage->until, &isnull);

		if (seq > bound || (storage->until != InvalidAttrNumber && !isnull && DatumGetInt64(until) <= bound))
			continue;
		*is_dead = DatumGetBool(slot_getattr(storage->slot, storage->dead, &isnull));
		found = storage->slot;
	}
	index_endscan(scan);
	return found;
}

static void
put_row(ReturnSetInfo *rsinfo, Storage *storage, TupleTableSlot *slot)
{
	int			natts = rsinfo->setDesc->natts;
	Datum	   *values = palloc(sizeof(Datum) * natts);
	bool	   *nulls = palloc(sizeof(bool) * natts);

	for (int i = 0; i < natts; i++)
	{
		nulls[i] = true;
		values[i] = (Datum) 0;
		if (storage->columns[i] != InvalidAttrNumber)
			values[i] = slot_getattr(slot, storage->columns[i], &nulls[i]);
	}
	tuplestore_putvalues(rsinfo->setResult, rsinfo->setDesc, values, nulls);
}

static AttrNumber
column_named(Relation rel, const char *name)
{
	AttrNumber	attnum = get_attnum(RelationGetRelid(rel), name);

	if (attnum == InvalidAttrNumber)
		elog(ERROR, "column \"%s\" is missing from storage table \"%s\"", name, RelationGetRelationName(rel));
	return attnum;
}
