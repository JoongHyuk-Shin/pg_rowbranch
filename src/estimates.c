#include "postgres.h"

#include "access/htup_details.h"
#include "access/table.h"
#include "catalog/namespace.h"
#include "catalog/pg_statistic.h"
#include "utils/lsyscache.h"
#include "utils/rel.h"
#include "utils/selfuncs.h"
#include "utils/syscache.h"

#include "estimates.h"

static get_relation_stats_hook_type previous_stats_hook = NULL;

static bool layer_column_stats(PlannerInfo *root, RangeTblEntry *rte, AttrNumber attnum, VariableStatData *vardata);
static bool is_unanalyzed_layer_column(Oid relid, AttrNumber attnum);
static HeapTuple one_value_stats(Oid relid, AttrNumber attnum);

void
rowbranch_estimates_init(void)
{
	previous_stats_hook = get_relation_stats_hook;
	get_relation_stats_hook = layer_column_stats;
}

static bool
layer_column_stats(PlannerInfo *root, RangeTblEntry *rte, AttrNumber attnum, VariableStatData *vardata)
{
	if (previous_stats_hook != NULL && previous_stats_hook(root, rte, attnum, vardata))
		return true;
	if (rte->rtekind != RTE_RELATION || rte->inh || !is_unanalyzed_layer_column(rte->relid, attnum))
		return false;
	vardata->statsTuple = one_value_stats(rte->relid, attnum);
	vardata->freefunc = heap_freetuple;
	vardata->acl_ok = true;
	return true;
}

static bool
is_unanalyzed_layer_column(Oid relid, AttrNumber attnum)
{
	Oid			schema = get_namespace_oid("rowbranch", true);
	char	   *table;
	char	   *column;
	HeapTuple	gathered;

	if (attnum <= 0 || !OidIsValid(schema) || get_rel_namespace(relid) != schema)
		return false;
	table = get_rel_name(relid);
	if (table == NULL || (strncmp(table, "data_", 5) != 0 && strncmp(table, "base_", 5) != 0))
		return false;
	column = get_attname(relid, attnum, true);
	if (column == NULL || strcmp(column, "rb_branch") != 0)
		return false;
	gathered = SearchSysCache3(STATRELATTINH, ObjectIdGetDatum(relid), Int16GetDatum(attnum), BoolGetDatum(false));
	if (!HeapTupleIsValid(gathered))
		return true;
	ReleaseSysCache(gathered);
	return false;
}

static HeapTuple
one_value_stats(Oid relid, AttrNumber attnum)
{
	Datum		values[Natts_pg_statistic] = {0};
	bool		nulls[Natts_pg_statistic] = {0};
	Relation	statistic = table_open(StatisticRelationId, AccessShareLock);
	HeapTuple	stats;

	values[Anum_pg_statistic_starelid - 1] = ObjectIdGetDatum(relid);
	values[Anum_pg_statistic_staattnum - 1] = Int16GetDatum(attnum);
	values[Anum_pg_statistic_stainherit - 1] = BoolGetDatum(false);
	values[Anum_pg_statistic_stanullfrac - 1] = Float4GetDatum(0.0);
	values[Anum_pg_statistic_stawidth - 1] = Int32GetDatum(sizeof(int32));
	values[Anum_pg_statistic_stadistinct - 1] = Float4GetDatum(1.0);
	for (int slot = 0; slot < STATISTIC_NUM_SLOTS; slot++)
	{
		nulls[Anum_pg_statistic_stanumbers1 - 1 + slot] = true;
		nulls[Anum_pg_statistic_stavalues1 - 1 + slot] = true;
	}
	stats = heap_form_tuple(RelationGetDescr(statistic), values, nulls);
	table_close(statistic, AccessShareLock);
	return stats;
}
