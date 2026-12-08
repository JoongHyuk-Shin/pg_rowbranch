#include "postgres.h"

#include "access/genam.h"
#include "access/stratnum.h"
#include "access/table.h"
#include "access/tableam.h"
#include "access/xact.h"
#include "catalog/namespace.h"
#include "catalog/pg_class.h"
#include "catalog/pg_proc.h"
#include "catalog/pg_type.h"
#include "commands/trigger.h"
#include "executor/tuptable.h"
#include "fmgr.h"
#include "funcapi.h"
#include "miscadmin.h"
#include "nodes/makefuncs.h"
#include "nodes/nodeFuncs.h"
#include "parser/parsetree.h"
#include "rewrite/rewriteManip.h"
#include "storage/proc.h"
#include "utils/array.h"
#include "utils/builtins.h"
#include "utils/datum.h"
#include "utils/fmgroids.h"
#include "utils/guc.h"
#include "utils/inval.h"
#include "utils/lsyscache.h"
#include "utils/memutils.h"
#include "utils/plancache.h"
#include "utils/rel.h"
#include "utils/relcache.h"
#include "utils/snapmgr.h"
#include "utils/syscache.h"
#include "utils/tuplestore.h"

#include "current_branch.h"
#include "upsert.h"

#define ERRCODE_BRANCH_NOT_FOUND MAKE_SQLSTATE('R', 'B', '4', '0', '4')

typedef struct Chain
{
	bool		valid;
	LocalTransactionId lxid;
	SubTransactionId subxid;
	CommandId	curcid;
	TransactionId xmax;
	uint32		xcnt;
	int32		subxcnt;
	char	   *name;
	int			depth;
	int			room;
	int32	   *layers;
	int64	   *bounds;
} Chain;

typedef struct ArmPruning
{
	Oid			schema;
	Oid			branch_id;
	Oid			branch_id_within;
	int			depth;
	bool		is_pruned;
	bool		is_split_write;
} ArmPruning;

#define ALL_ARMS 3

static Chain chain;
static char *branch_setting = NULL;

PG_FUNCTION_INFO_V1(rowbranch_current_branch_id);
PG_FUNCTION_INFO_V1(rowbranch_branch_id_within);
PG_FUNCTION_INFO_V1(rowbranch_layer_at);
PG_FUNCTION_INFO_V1(rowbranch_bound_at);
PG_FUNCTION_INFO_V1(rowbranch_chain_levels);
PG_FUNCTION_INFO_V1(rowbranch_chain_layers);
PG_FUNCTION_INFO_V1(rowbranch_level_of);
PG_FUNCTION_INFO_V1(rowbranch_bound_of);
PG_FUNCTION_INFO_V1(rowbranch_chain_changed);

static void assign_branch(const char *newval, void *extra);
static const char *branch_name(const char *setting);
static bool prune_walker(Node *node, void *context);
static bool is_branch_view(RangeTblEntry *rte);
static void prune_view(Query *view, ArmPruning *pruning);
static void prune_own_arm(Query *view, ArmPruning *pruning);
static bool is_split_write(Query *parse);
static void find_pruning_functions(ArmPruning *pruning);
static int	planned_depth(void);
static bool guard_walker(Node *node, void *context);
static Oid	rowbranch_function(Oid schema, const char *name, int nargs);
static const Chain *session_chain(void);
static int	level_of(const Chain *levels, int32 layer);
static bool chain_is_current(const char *name, Snapshot snapshot);
static bool resolve_chain(const char *name, Snapshot snapshot);
static void add_level(int32 layer, int64 bound);
static bool fetch_by_key(const char *table, RegProcedure equal, Datum key, int natts, Datum *values, bool *nulls);

void
rowbranch_current_branch_init(void)
{
	DefineCustomStringVariable("rowbranch.branch", "Branch whose rows the session reads and writes; empty means main.",
							   NULL, &branch_setting, "", PGC_USERSET, GUC_NOT_IN_SAMPLE, NULL, assign_branch, NULL);
}

Oid
rowbranch_prune_arms(Query *parse)
{
	ArmPruning	pruning = {0};

	pruning.depth = -1;
	pruning.is_split_write = is_split_write(parse);
	prune_walker((Node *) parse, &pruning);
	return pruning.is_pruned ? get_relname_relid("branch_names", pruning.schema) : InvalidOid;
}

bool
rowbranch_is_on_main(void)
{
	return planned_depth() == 1;
}

Datum
rowbranch_branch_id_within(PG_FUNCTION_ARGS)
{
	int32		planned = PG_GETARG_INT32(0);
	const Chain *levels = session_chain();

	if (levels->depth > planned)
	{
		ResetPlanCache();
		ereport(ERROR, (errcode(ERRCODE_T_R_SERIALIZATION_FAILURE),
						errmsg("branch \"%s\" has %d levels, more than the %d this statement was planned for",
							   branch_name(branch_setting), levels->depth, planned),
						errdetail("Another transaction dropped the branch and made it again, or merged it, after the statement was planned."),
						errhint("Run the statement again.")));
	}
	PG_RETURN_INT32(levels->layers[0]);
}

Datum
rowbranch_chain_changed(PG_FUNCTION_ARGS)
{
	TriggerData *trigdata = (TriggerData *) fcinfo->context;

	if (!CALLED_AS_TRIGGER(fcinfo))
		elog(ERROR, "rowbranch_chain_changed must be called as a trigger");
	CacheInvalidateRelcache(trigdata->tg_relation);
	return PointerGetDatum(NULL);
}

static void
assign_branch(const char *newval, void *extra)
{
	if (strcmp(branch_name(newval), branch_name(branch_setting)) != 0)
		ResetPlanCache();
}

static const char *
branch_name(const char *setting)
{
	return setting == NULL || setting[0] == '\0' ? "main" : setting;
}

static bool
prune_walker(Node *node, void *context)
{
	if (node == NULL)
		return false;
	if (IsA(node, Query))
		return query_tree_walker((Query *) node, prune_walker, context, QTW_EXAMINE_RTES_BEFORE);
	if (IsA(node, RangeTblEntry))
	{
		RangeTblEntry *rte = (RangeTblEntry *) node;

		if (((ArmPruning *) context)->is_split_write && is_branch_view(rte) && rte->alias != NULL &&
			strcmp(rte->alias->aliasname, INHERITED_ALIAS) == 0)
			prune_own_arm(rte->subquery, (ArmPruning *) context);
		else if (is_branch_view(rte))
			prune_view(rte->subquery, (ArmPruning *) context);
		return false;
	}
	return expression_tree_walker(node, prune_walker, context);
}

static bool
is_branch_view(RangeTblEntry *rte)
{
	SetOperationStmt *top;
	SetOperationStmt *inner;

	if (rte->rtekind != RTE_SUBQUERY || rte->relkind != RELKIND_VIEW || !OidIsValid(rte->relid) || rte->subquery == NULL ||
		list_length(rte->subquery->rtable) != ALL_ARMS || rte->subquery->setOperations == NULL ||
		!IsA(rte->subquery->setOperations, SetOperationStmt))
		return false;
	top = (SetOperationStmt *) rte->subquery->setOperations;
	if (top->op != SETOP_UNION || !top->all || !IsA(top->larg, SetOperationStmt) || !IsA(top->rarg, RangeTblRef) ||
		((RangeTblRef *) top->rarg)->rtindex != 3)
		return false;
	inner = (SetOperationStmt *) top->larg;
	if (inner->op != SETOP_UNION || !inner->all || !IsA(inner->larg, RangeTblRef) || !IsA(inner->rarg, RangeTblRef) ||
		((RangeTblRef *) inner->larg)->rtindex != 1 || ((RangeTblRef *) inner->rarg)->rtindex != 2)
		return false;
	return OidIsValid(rowbranch_data_of(rte->relid));
}

static void
prune_view(Query *view, ArmPruning *pruning)
{
	SetOperationStmt *top = (SetOperationStmt *) view->setOperations;

	find_pruning_functions(pruning);
	if (pruning->depth <= 0 || pruning->depth >= ALL_ARMS)
		return;
	view->rtable = list_truncate(view->rtable, pruning->depth);
	if (pruning->depth == 1)
	{
		view->jointree = makeFromExpr(list_make1(((SetOperationStmt *) top->larg)->larg), NULL);
		view->setOperations = NULL;
	}
	else
		view->setOperations = top->larg;
	query_tree_walker(view, guard_walker, pruning, 0);
	pruning->is_pruned = true;
}

static void
prune_own_arm(Query *view, ArmPruning *pruning)
{
	SetOperationStmt *top = (SetOperationStmt *) view->setOperations;
	SetOperationStmt *inner = (SetOperationStmt *) top->larg;

	find_pruning_functions(pruning);
	ChangeVarNodes((Node *) view->targetList, ((RangeTblRef *) inner->larg)->rtindex, ((RangeTblRef *) inner->rarg)->rtindex, 0);
	if (pruning->depth > 0 && pruning->depth < ALL_ARMS)
	{
		view->rtable = list_truncate(view->rtable, 2);
		view->jointree = makeFromExpr(list_make1(inner->rarg), NULL);
		view->setOperations = NULL;
		query_tree_walker(view, guard_walker, pruning, 0);
		pruning->is_pruned = true;
		return;
	}
	top = copyObject(top);
	top->larg = inner->rarg;
	view->setOperations = (Node *) top;
}

static bool
is_split_write(Query *parse)
{
	Oid			schema = get_namespace_oid("rowbranch", true);

	if (parse->commandType != CMD_INSERT || parse->resultRelation <= 0 || !OidIsValid(schema) ||
		get_rel_namespace(rt_fetch(parse->resultRelation, parse->rtable)->relid) != schema)
		return false;
	foreach_node(CommonTableExpr, cte, parse->cteList)
	{
		Query	   *own = (Query *) cte->ctequery;

		if (strcmp(cte->ctename, OWN_CTE) == 0 && IsA(own, Query) && own->commandType == CMD_UPDATE &&
			own->resultRelation > 0 && rt_fetch(own->resultRelation, own->rtable)->relid ==
			rt_fetch(parse->resultRelation, parse->rtable)->relid)
			return true;
	}
	return false;
}

static void
find_pruning_functions(ArmPruning *pruning)
{
	if (pruning->depth >= 0)
		return;
	pruning->schema = get_namespace_oid("rowbranch", false);
	pruning->branch_id = rowbranch_function(pruning->schema, "current_branch_id", 0);
	pruning->branch_id_within = rowbranch_function(pruning->schema, "branch_id_within", 1);
	pruning->depth = OidIsValid(pruning->branch_id) && OidIsValid(pruning->branch_id_within) ? planned_depth() : 0;
}

static int
planned_depth(void)
{
	const char *name = branch_name(branch_setting);
	Snapshot	snapshot = ActiveSnapshotSet() ? GetActiveSnapshot() : NULL;

	if (snapshot == NULL || snapshot->snapshot_type != SNAPSHOT_MVCC)
		snapshot = NULL;
	if (snapshot != NULL && chain_is_current(name, snapshot))
		return chain.depth;
	return resolve_chain(name, snapshot) ? chain.depth : 0;
}

static bool
guard_walker(Node *node, void *context)
{
	ArmPruning *pruning = (ArmPruning *) context;

	if (node == NULL)
		return false;
	if (IsA(node, Query))
		return query_tree_walker((Query *) node, guard_walker, context, 0);
	if (IsA(node, FuncExpr) && ((FuncExpr *) node)->funcid == pruning->branch_id)
	{
		FuncExpr   *call = (FuncExpr *) node;

		call->funcid = pruning->branch_id_within;
		call->args = list_make1(makeConst(INT4OID, -1, InvalidOid, sizeof(int32), Int32GetDatum(pruning->depth), false, true));
		return false;
	}
	return expression_tree_walker(node, guard_walker, context);
}

static Oid
rowbranch_function(Oid schema, const char *name, int nargs)
{
	Oid			argtypes[1] = {INT4OID};

	return GetSysCacheOid3(PROCNAMEARGSNSP, Anum_pg_proc_oid, CStringGetDatum(name),
						   PointerGetDatum(buildoidvector(argtypes, nargs)), ObjectIdGetDatum(schema));
}

Datum
rowbranch_current_branch_id(PG_FUNCTION_ARGS)
{
	PG_RETURN_INT32(session_chain()->layers[0]);
}

Datum
rowbranch_layer_at(PG_FUNCTION_ARGS)
{
	int32		depth = PG_GETARG_INT32(0);
	const Chain *levels = session_chain();

	if (depth < 0 || depth >= levels->depth)
		PG_RETURN_NULL();
	PG_RETURN_INT32(levels->layers[depth]);
}

Datum
rowbranch_bound_at(PG_FUNCTION_ARGS)
{
	int32		depth = PG_GETARG_INT32(0);
	const Chain *levels = session_chain();

	if (depth < 0 || depth >= levels->depth)
		PG_RETURN_NULL();
	PG_RETURN_INT64(levels->bounds[depth]);
}

Datum
rowbranch_chain_layers(PG_FUNCTION_ARGS)
{
	const Chain *levels = session_chain();
	int			first = Max(PG_GETARG_INT32(0), 0);
	int			end = PG_GETARG_BOOL(1) ? levels->depth : levels->depth - 1;
	int			count = Max(end - first, 0);
	Datum	   *layers = palloc(Max(count, 1) * sizeof(Datum));

	for (int i = 0; i < count; i++)
		layers[i] = Int32GetDatum(levels->layers[first + i]);
	PG_RETURN_ARRAYTYPE_P(construct_array_builtin(layers, count, INT4OID));
}

Datum
rowbranch_level_of(PG_FUNCTION_ARGS)
{
	int			depth = level_of(session_chain(), PG_GETARG_INT32(0));

	if (depth < 0)
		PG_RETURN_NULL();
	PG_RETURN_INT32(depth);
}

Datum
rowbranch_bound_of(PG_FUNCTION_ARGS)
{
	const Chain *levels = session_chain();
	int			depth = level_of(levels, PG_GETARG_INT32(0));

	if (depth < 0)
		PG_RETURN_NULL();
	PG_RETURN_INT64(levels->bounds[depth]);
}

Datum
rowbranch_chain_levels(PG_FUNCTION_ARGS)
{
	ReturnSetInfo *rsinfo = (ReturnSetInfo *) fcinfo->resultinfo;
	const Chain *levels = session_chain();

	InitMaterializedSRF(fcinfo, 0);
	for (int depth = 0; depth < levels->depth; depth++)
	{
		Datum		values[3] = {Int32GetDatum(levels->layers[depth]), Int64GetDatum(levels->bounds[depth]), Int32GetDatum(depth)};
		bool		nulls[3] = {false, false, false};

		tuplestore_putvalues(rsinfo->setResult, rsinfo->setDesc, values, nulls);
	}
	return (Datum) 0;
}

int
rowbranch_session_chain(const int32 **layers, const int64 **bounds)
{
	const Chain *levels = session_chain();

	*layers = levels->layers;
	*bounds = levels->bounds;
	return levels->depth;
}

static const Chain *
session_chain(void)
{
	const char *name = branch_name(branch_setting);
	Snapshot	snapshot = ActiveSnapshotSet() ? GetActiveSnapshot() : NULL;

	if (snapshot == NULL || snapshot->snapshot_type != SNAPSHOT_MVCC)
		snapshot = NULL;
	if ((snapshot == NULL || !chain_is_current(name, snapshot)) && !resolve_chain(name, snapshot))
		ereport(ERROR, (errcode(ERRCODE_BRANCH_NOT_FOUND), errmsg("branch \"%s\" does not exist", name)));
	return &chain;
}

static int
level_of(const Chain *levels, int32 layer)
{
	for (int depth = 0; depth < levels->depth; depth++)
	{
		if (levels->layers[depth] == layer)
			return depth;
	}
	return -1;
}

static bool
chain_is_current(const char *name, Snapshot snapshot)
{
	return chain.valid &&
		chain.lxid == MyProc->vxid.lxid &&
		chain.subxid == GetCurrentSubTransactionId() &&
		chain.curcid == snapshot->curcid &&
		chain.xmax == snapshot->xmax &&
		chain.xcnt == snapshot->xcnt &&
		chain.subxcnt == snapshot->subxcnt &&
		strcmp(chain.name, name) == 0;
}

static bool
resolve_chain(const char *name, Snapshot snapshot)
{
	Datum		values[3];
	bool		nulls[3];
	int32		layer;

	chain.valid = false;
	chain.depth = 0;
	if (!fetch_by_key("branch_names", F_TEXTEQ, CStringGetTextDatum(name), 2, values, nulls) || nulls[1])
		return false;
	layer = DatumGetInt32(values[1]);
	add_level(layer, PG_INT64_MAX);
	while (fetch_by_key("branch_list", F_INT4EQ, Int32GetDatum(layer), 3, values, nulls) && !nulls[1] && !nulls[2])
	{
		CHECK_FOR_INTERRUPTS();
		layer = DatumGetInt32(values[1]);
		add_level(layer, DatumGetInt64(values[2]));
	}
	if (snapshot == NULL)
		return true;
	if (chain.name != NULL)
		pfree(chain.name);
	chain.name = MemoryContextStrdup(TopMemoryContext, name);
	chain.lxid = MyProc->vxid.lxid;
	chain.subxid = GetCurrentSubTransactionId();
	chain.curcid = snapshot->curcid;
	chain.xmax = snapshot->xmax;
	chain.xcnt = snapshot->xcnt;
	chain.subxcnt = snapshot->subxcnt;
	chain.valid = true;
	return true;
}

static void
add_level(int32 layer, int64 bound)
{
	if (chain.depth == chain.room)
	{
		chain.room = Max(8, chain.room * 2);
		chain.layers = chain.layers == NULL ? MemoryContextAlloc(TopMemoryContext, chain.room * sizeof(int32))
			: repalloc(chain.layers, chain.room * sizeof(int32));
		chain.bounds = chain.bounds == NULL ? MemoryContextAlloc(TopMemoryContext, chain.room * sizeof(int64))
			: repalloc(chain.bounds, chain.room * sizeof(int64));
	}
	chain.layers[chain.depth] = layer;
	chain.bounds[chain.depth] = bound;
	chain.depth++;
}

static bool
fetch_by_key(const char *table, RegProcedure equal, Datum key, int natts, Datum *values, bool *nulls)
{
	Oid			relid = get_relname_relid(table, get_namespace_oid("rowbranch", false));
	bool		pushed = !ActiveSnapshotSet();
	Relation	rel;
	Relation	index;
	TupleTableSlot *slot;
	IndexScanDesc scan;
	ScanKeyData skey;
	bool		found;

	if (!OidIsValid(relid))
		elog(ERROR, "rowbranch.%s does not exist", table);
	rel = table_open(relid, AccessShareLock);
	index = index_open(RelationGetPrimaryKeyIndex(rel, false), AccessShareLock);
	ScanKeyInit(&skey, 1, BTEqualStrategyNumber, equal, key);
	skey.sk_collation = index->rd_indcollation[0];
	if (pushed)
		PushActiveSnapshot(GetTransactionSnapshot());
	slot = table_slot_create(rel, NULL);
	scan = index_beginscan(rel, index, GetActiveSnapshot(), NULL, 1, 0);
	index_rescan(scan, &skey, 1, NULL, 0);
	found = index_getnext_slot(scan, ForwardScanDirection, slot);
	for (int i = 0; found && i < natts; i++)
	{
		Form_pg_attribute attr = TupleDescAttr(slot->tts_tupleDescriptor, i);

		values[i] = slot_getattr(slot, i + 1, &nulls[i]);
		if (!nulls[i])
			values[i] = datumCopy(values[i], attr->attbyval, attr->attlen);
	}
	index_endscan(scan);
	ExecDropSingleTupleTableSlot(slot);
	if (pushed)
		PopActiveSnapshot();
	index_close(index, AccessShareLock);
	table_close(rel, AccessShareLock);
	return found;
}
