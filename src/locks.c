#include "postgres.h"

#include "access/genam.h"
#include "access/heapam.h"
#include "access/tupconvert.h"
#include "access/relation.h"
#include "access/table.h"
#include "access/tableam.h"
#include "access/xact.h"
#include "catalog/namespace.h"
#include "common/hashfn.h"
#include "catalog/pg_class.h"
#include "catalog/pg_namespace.h"
#include "catalog/pg_proc.h"
#include "catalog/pg_type_d.h"
#include "executor/executor.h"
#include "executor/spi.h"
#include "funcapi.h"
#include "miscadmin.h"
#include "lib/stringinfo.h"
#include "nodes/makefuncs.h"
#include "nodes/nodeFuncs.h"
#include "optimizer/clauses.h"
#include "optimizer/optimizer.h"
#include "parser/analyze.h"
#include "parser/parse_clause.h"
#include "parser/parse_relation.h"
#include "parser/parser.h"
#include "parser/parsetree.h"
#include "rewrite/rewriteHandler.h"
#include "rewrite/rewriteManip.h"
#include "storage/lmgr.h"
#include "storage/lock.h"
#include "storage/proc.h"
#include "utils/acl.h"
#include "utils/array.h"
#include "utils/builtins.h"
#include "utils/datum.h"
#include "utils/guc.h"
#include "utils/hsearch.h"
#include "utils/lsyscache.h"
#include "utils/rel.h"
#include "utils/snapmgr.h"
#include "utils/syscache.h"
#include "utils/typcache.h"

#include "alter.h"
#include "counter.h"
#include "errors.h"
#include "locks.h"
#include "proposed.h"
#include "upsert.h"
#include "writes.h"

#define LOCK_TEMPLATE "SELECT %s FROM (SELECT rowbranch.lock_row(%s, %u::oid, %d, %d) AS rowbranch_locked " \
	"FROM %s AS " LOCK_CANDIDATE " OFFSET 0) AS " LOCK_ALIAS

typedef struct OtherRefs
{
	Index		rti;
	int			depth;
} OtherRefs;

typedef struct LockTarget
{
	Oid			data;
	Oid			view;
	int32		layer;
	int64		seq;
	int			nlevels;
	int32	   *levels;
	int64	   *bounds;
	bool	   *readable;
	AttrNumber *view_attnos;
	ExprState **generated;
	ExprContext *econtext;
	AttrNumber	branch_attno;
	AttrNumber	seq_attno;
	AttrNumber	dead_attno;
	MemoryContext cxt;
	HTAB	   *outcomes;
} LockTarget;

typedef struct LockOutcomes
{
	uint32		hash;
	List	   *outcomes;
} LockOutcomes;

typedef struct LockOutcome
{
	Datum	   *key;
	bool		locked;
	Datum	   *values;
	bool	   *nulls;
} LockOutcome;

PG_FUNCTION_INFO_V1(rowbranch_lock_row);
PG_FUNCTION_INFO_V1(rowbranch_hold_row);

static ExecutorStart_hook_type prev_executor_start_hook = NULL;

static LockTarget *lock_target(FunctionCallInfo fcinfo, Oid view_oid, Oid data, TupleDesc view, bool is_internal);
static bool is_internal_call(FunctionCallInfo fcinfo);
static void generation_states(LockTarget *target, Relation rel, TupleDesc view);
static bool is_still_inherited(Relation rel, Relation index, LockTarget *target, TupleDesc view, Datum *candidate, bool *candidate_nulls);
static bool is_copy_of(Relation rel, LockTarget *target, TupleDesc view, TupleTableSlot *slot, Datum *values, bool *nulls);
static void read_layer(LockTarget *target, MemoryContext cxt);
static bool lock_one(Relation rel, Relation index, LockTarget *target, TupleDesc view, Datum *candidate, LockClauseStrength strength,
					 LockWaitPolicy policy, Datum *values, bool *nulls);
static bool layer_row(Relation rel, Relation index, ScanKey keys, int32 layer, TupleTableSlot *slot, TransactionId *xwait);
static HeapTuple inherited_version(Relation rel, Relation index, ScanKey keys, LockTarget *target);
static bool is_key_generated(Relation rel, Relation index);
static HeapTuple history_version(Relation rel, Relation index, ScanKey keys, int32 level, int64 bound);
static void view_values(LockTarget *target, TupleDesc view, TupleTableSlot *slot, Datum *values, bool *nulls);
static LockOutcome *earlier_outcome(LockTarget *target, Relation index, ScanKey keys, uint32 *hash);
static void keep_outcome(LockTarget *target, Relation index, ScanKey keys, uint32 hash, TupleDesc view, bool locked,
						 Datum *values, bool *nulls);
static bool is_waited_for(TransactionId xwait, Relation rel, ItemPointer tid, LockWaitPolicy policy);
static void key_scan(Relation rel, Relation index, TupleDesc view, Datum *candidate, ScanKey keys);
static bool insert_copy(Relation rel, Relation index, LockTarget *target, HeapTuple version);
static int	view_column(TupleDesc view, const char *name);
static LockTupleMode tuple_lock_mode(LockClauseStrength strength);
static Oid	schema_owner(void);
static void start_statement(QueryDesc *queryDesc, int eflags);
static bool is_write_with_locks(PlannedStmt *stmt);
static CommandId copy_command_id(void);
static bool lock_levels(Node *node, void *context);
static void lock_query(Query *query, bool is_nullable);
static bool is_pulled_nullable(Query *query, Index rti, bool is_nullable);
static bool is_flat(Query *query);
static bool is_on_nullable_side(Node *jtnode, Index rti, bool is_nullable, Relids nonnullable);
static void expand_locked_views(Query *query);
static void expand_view(Query *query, RowMarkClause *mark, RangeTblEntry *rte);
static Query *view_query(Relation view);
static bool reaches_enabled(Query *query, Node *jtnode);
static void mark_for_locking(Query *query, Node *jtnode, LockClauseStrength strength, LockWaitPolicy policy);
static void push_view_quals(Query *query, Index rti, RangeTblEntry *rte, Query *action, bool is_barrier);
static void lock_level(Query *query, bool is_nullable);
static void lock_reference(Query *query, RowMarkClause *mark, RangeTblEntry *rte, Oid data);
static Query *analyze_lock(RangeTblEntry *rte, Oid data, RowMarkClause *mark);
static bool is_virtual_column(Relation storage, const char *name);
static void compute_virtual_columns(Query *locked, TupleDesc view, Relation storage);
static List *candidate_quals(Query *query, Index rti);
static bool collect_join_quals(Node *jtnode, Index rti, List **quals);
static bool refers_beyond(Node *node, OtherRefs *context);
static void move_sort(Query *query, Index rti, Query *candidates);
static void drop_permission(Query *query, RangeTblEntry *rte);

typedef struct AllowedHold
{
	Oid			data;
	bool		is_removed;
} AllowedHold;

#define MAIN_LAYER 1
#define HELD_VALUE 1
#define HELD_REFERENCED 2
#define HELD_REMOVED 3
#define HELD_ROW 4
#define MAX_HELD_VALUES (max_locks_per_xact * 8)

PG_FUNCTION_INFO_V1(rowbranch_key_hash);
PG_FUNCTION_INFO_V1(rowbranch_hold_key);
PG_FUNCTION_INFO_V1(rowbranch_hold_removed_row);
PG_FUNCTION_INFO_V1(rowbranch_hold_kept_row);
PG_FUNCTION_INFO_V1(rowbranch_keeps_snapshot);
PG_FUNCTION_INFO_V1(rowbranch_check_latest);

static LocalTransactionId holding_lxid = InvalidLocalTransactionId;
static int	held_values = 0;

static void check_may_hold(Oid data, bool is_removed);
static bool hold_value(Oid data, int32 layer, bool is_removed, uint32 hash, uint16 kind, LockWaitPolicy policy);
static bool hold_all(LOCKTAG *all);
static void hold_listed_row(FunctionCallInfo fcinfo, bool is_removed, const char *name);
static bool is_removed_since_snapshot(Relation rel, Relation index, int32 layer, Datum *values);
static bool is_row_held(Relation rel, Relation index, LockTarget *target, ScanKey keys, LockClauseStrength strength,
						LockWaitPolicy policy);
static uint32 primary_key_hash(Relation rel, Relation index, Datum *values);
static char *late_check(Oid child, Name name, bool is_referenced);
static char *violation(const char *check, int32 layer, ArrayType *vals, bool is_latest);


void
rowbranch_rewrite_locks(Query *query)
{
	lock_levels((Node *) query, NULL);
}

void
rowbranch_locks_init(void)
{
	prev_executor_start_hook = ExecutorStart_hook;
	ExecutorStart_hook = start_statement;
}

Datum
rowbranch_lock_row(PG_FUNCTION_ARGS)
{
	HeapTupleHeader candidate = PG_GETARG_HEAPTUPLEHEADER(0);
	Oid			data = PG_GETARG_OID(1);
	LockClauseStrength strength = (LockClauseStrength) PG_GETARG_INT32(2);
	LockWaitPolicy policy = (LockWaitPolicy) PG_GETARG_INT32(3);
	ReturnSetInfo *rsinfo = (ReturnSetInfo *) fcinfo->resultinfo;
	TupleDesc	view = lookup_rowtype_tupdesc(HeapTupleHeaderGetTypeId(candidate), HeapTupleHeaderGetTypMod(candidate));
	LockTarget *target;
	HeapTupleData tuple;
	Datum	   *candidate_values = palloc(view->natts * sizeof(Datum));
	bool	   *candidate_nulls = palloc(view->natts * sizeof(bool));
	Datum	   *values = palloc(view->natts * sizeof(Datum));
	bool	   *nulls = palloc(view->natts * sizeof(bool));
	Relation	rel;
	Relation	index;

	InitMaterializedSRF(fcinfo, 0);
	target = lock_target(fcinfo, get_typ_typrelid(HeapTupleHeaderGetTypeId(candidate)), data, view, is_internal_call(fcinfo));
	tuple.t_len = HeapTupleHeaderGetDatumLength(candidate);
	ItemPointerSetInvalid(&tuple.t_self);
	tuple.t_tableOid = InvalidOid;
	tuple.t_data = candidate;
	heap_deform_tuple(&tuple, view, candidate_values, candidate_nulls);

	rel = table_open(data, RowExclusiveLock);
	index = index_open(RelationGetPrimaryKeyIndex(rel, false), RowExclusiveLock);
	if (lock_one(rel, index, target, view, candidate_values, strength, policy, values, nulls))
	{
		for (int i = 0; i < view->natts; i++)
			nulls[i] = nulls[i] || !target->readable[i];
		tuplestore_putvalues(rsinfo->setResult, rsinfo->setDesc, values, nulls);
	}
	index_close(index, RowExclusiveLock);
	table_close(rel, RowExclusiveLock);
	ReleaseTupleDesc(view);
	return (Datum) 0;
}

Node *
rowbranch_hold_row_call(Node *row, Oid rowtype, bool is_copied)
{
	Oid			argtypes[2] = {RECORDOID, BOOLOID};

	return rowbranch_internal_call("hold_row", argtypes,
								   list_make2(rowbranch_checked_type(row, rowtype), makeBoolConst(is_copied, false)), BOOLOID,
								   COERCE_IMPLICIT_CAST);
}

Datum
rowbranch_hold_row(PG_FUNCTION_ARGS)
{
	HeapTupleHeader candidate;
	TupleDesc	view;
	Oid			view_oid;
	LockTarget *target;
	HeapTupleData tuple;
	Datum	   *candidate_values;
	bool	   *candidate_nulls;
	Datum	   *values;
	bool	   *nulls;
	Relation	rel;
	Relation	index;
	bool		held;

	if (!is_internal_call(fcinfo))
		ereport(ERROR,
				(errcode(ERRCODE_INSUFFICIENT_PRIVILEGE),
				 errmsg("rowbranch.hold_row runs only inside INSERT ... ON CONFLICT on a branched table")));
	candidate = PG_GETARG_HEAPTUPLEHEADER(0);
	view = lookup_rowtype_tupdesc(HeapTupleHeaderGetTypeId(candidate), HeapTupleHeaderGetTypMod(candidate));
	view_oid = get_typ_typrelid(HeapTupleHeaderGetTypeId(candidate));
	candidate_values = palloc_array(Datum, view->natts);
	candidate_nulls = palloc_array(bool, view->natts);
	values = palloc_array(Datum, view->natts);
	nulls = palloc_array(bool, view->natts);
	target = fcinfo->flinfo->fn_extra;
	if (target == NULL || target->view != view_oid)
		target = lock_target(fcinfo, view_oid, rowbranch_data_of(view_oid), view, true);
	tuple.t_len = HeapTupleHeaderGetDatumLength(candidate);
	ItemPointerSetInvalid(&tuple.t_self);
	tuple.t_tableOid = InvalidOid;
	tuple.t_data = candidate;
	heap_deform_tuple(&tuple, view, candidate_values, candidate_nulls);
	rel = table_open(target->data, RowExclusiveLock);
	index = index_open(RelationGetPrimaryKeyIndex(rel, false), RowExclusiveLock);
	if (PG_GETARG_BOOL(1))
		held = lock_one(rel, index, target, view, candidate_values, LCS_FORNOKEYUPDATE, LockWaitBlock, values, nulls);
	else
		held = is_still_inherited(rel, index, target, view, candidate_values, candidate_nulls);
	index_close(index, RowExclusiveLock);
	table_close(rel, RowExclusiveLock);
	ReleaseTupleDesc(view);
	PG_RETURN_BOOL(held);
}

static bool
is_still_inherited(Relation rel, Relation index, LockTarget *target, TupleDesc view, Datum *candidate, bool *candidate_nulls)
{
	ScanKey		keys = palloc_array(ScanKeyData, IndexRelationGetNumberOfKeyAttributes(index));
	TupleTableSlot *slot = table_slot_create(rel, NULL);
	bool		is_inherited;

	key_scan(rel, index, view, candidate, keys);
	for (;;)
	{
		TransactionId xwait = InvalidTransactionId;
		ItemPointerData tid;

		CHECK_FOR_INTERRUPTS();
		is_inherited = !layer_row(rel, index, keys, target->layer, slot, &xwait);
		if (is_inherited || !TransactionIdIsValid(xwait))
			break;
		is_inherited = is_copy_of(rel, target, view, slot, candidate, candidate_nulls);
		if (is_inherited)
			break;
		tid = slot->tts_tid;
		ExecClearTuple(slot);
		XactLockTableWait(xwait, rel, &tid, XLTW_Lock);
	}
	ExecDropSingleTupleTableSlot(slot);
	return is_inherited;
}

static bool
is_copy_of(Relation rel, LockTarget *target, TupleDesc view, TupleTableSlot *slot, Datum *values, bool *nulls)
{
	HeapTupleHeader row = ExecFetchSlotHeapTuple(slot, false, NULL)->t_data;
	bool		isnull;

	if (DatumGetBool(slot_getattr(slot, target->dead_attno, &isnull)) ||
		((row->t_infomask & HEAP_XMAX_INVALID) == 0 && !HEAP_XMAX_IS_LOCKED_ONLY(row->t_infomask)))
		return false;
	for (int i = 0; i < view->natts; i++)
	{
		AttrNumber	attno = target->view_attnos[i];
		Form_pg_attribute attr = attno == InvalidAttrNumber ? NULL : TupleDescAttr(RelationGetDescr(rel), attno - 1);
		Datum		value;

		if (attr == NULL || attr->attgenerated != '\0')
			continue;
		value = slot_getattr(slot, attno, &isnull);
		if (isnull != nulls[i] || (!isnull && !datum_image_eq(value, values[i], attr->attbyval, attr->attlen)))
			return false;
	}
	return true;
}

static bool
is_internal_call(FunctionCallInfo fcinfo)
{
	FuncExpr   *call = (FuncExpr *) fcinfo->flinfo->fn_expr;

	return call != NULL && IsA(call, FuncExpr) && call->funcformat == COERCE_IMPLICIT_CAST;
}

static LockTarget *
lock_target(FunctionCallInfo fcinfo, Oid view_oid, Oid data, TupleDesc view, bool is_internal)
{
	LockTarget *target = fcinfo->flinfo->fn_extra;
	Oid			user = GetUserId();
	Relation	rel;

	if (target != NULL && target->data == data && target->view == view_oid)
		return target;
	if (!OidIsValid(view_oid) || rowbranch_data_of(view_oid) != data)
		ereport(ERROR,
				(errcode(ERRCODE_INVALID_PARAMETER_VALUE),
				 errmsg("relation %u is not the storage table of the row's table", data)));
	if (!is_internal && pg_class_aclcheck(view_oid, user, ACL_UPDATE) != ACLCHECK_OK
		&& pg_attribute_aclcheck_all(view_oid, user, ACL_UPDATE, ACLMASK_ANY) != ACLCHECK_OK)
		aclcheck_error(ACLCHECK_NO_PRIV, OBJECT_TABLE, get_rel_name(view_oid));
	target = MemoryContextAllocZero(fcinfo->flinfo->fn_mcxt, sizeof(LockTarget));
	target->data = data;
	target->view = view_oid;
	target->readable = MemoryContextAlloc(fcinfo->flinfo->fn_mcxt, Max(view->natts, 1) * sizeof(bool));
	target->view_attnos = MemoryContextAlloc(fcinfo->flinfo->fn_mcxt, Max(view->natts, 1) * sizeof(AttrNumber));
	rel = table_open(data, AccessShareLock);
	for (int i = 0; i < view->natts; i++)
	{
		target->readable[i] = is_internal || pg_class_aclcheck(view_oid, user, ACL_SELECT) == ACLCHECK_OK
			|| pg_attribute_aclcheck(view_oid, i + 1, user, ACL_SELECT) == ACLCHECK_OK;
		target->view_attnos[i] = TupleDescAttr(view, i)->attisdropped ? InvalidAttrNumber
			: attnameAttNum(rel, NameStr(TupleDescAttr(view, i)->attname), true);
	}
	target->branch_attno = attnameAttNum(rel, "rb_branch", false);
	target->seq_attno = attnameAttNum(rel, "rb_seq", false);
	target->dead_attno = attnameAttNum(rel, "rb_dead", false);
	target->cxt = fcinfo->flinfo->fn_mcxt;
	target->generated = MemoryContextAllocZero(fcinfo->flinfo->fn_mcxt, Max(view->natts, 1) * sizeof(ExprState *));
	if (!is_internal)
		generation_states(target, rel, view);
	table_close(rel, AccessShareLock);
	read_layer(target, fcinfo->flinfo->fn_mcxt);
	fcinfo->flinfo->fn_extra = target;
	return target;
}

static void
generation_states(LockTarget *target, Relation rel, TupleDesc view)
{
	MemoryContext oldcxt = MemoryContextSwitchTo(target->cxt);

	for (int i = 0; i < view->natts; i++)
	{
		AttrNumber	attno = target->view_attnos[i];

		if (attno == InvalidAttrNumber || TupleDescAttr(RelationGetDescr(rel), attno - 1)->attgenerated != ATTRIBUTE_GENERATED_VIRTUAL)
			continue;
		target->generated[i] = ExecInitExpr(expression_planner((Expr *) build_generation_expression(rel, attno)), NULL);
		if (target->econtext == NULL)
			target->econtext = CreateStandaloneExprContext();
	}
	MemoryContextSwitchTo(oldcxt);
}

static void
read_layer(LockTarget *target, MemoryContext cxt)
{
	Oid			save_userid;
	int			save_sec;
	bool		isnull;
	Datum		layer;

	GetUserIdAndSecContext(&save_userid, &save_sec);
	SetUserIdAndSecContext(schema_owner(), save_sec | SECURITY_LOCAL_USERID_CHANGE);
	PG_TRY();
	{
		if (SPI_connect() != SPI_OK_CONNECT)
			elog(ERROR, "rowbranch: SPI_connect failed");
		if (SPI_execute("SELECT n.layer FROM rowbranch.branch_names n WHERE n.name = rowbranch.current_branch_name() FOR SHARE",
						false, 0) != SPI_OK_SELECT)
			elog(ERROR, "rowbranch: reading the branch of a lock failed");
		if (SPI_processed != 1)
			ereport(ERROR,
					(errcode(MAKE_SQLSTATE('R', 'B', '4', '0', '4')),
					 errmsg("branch \"%s\" does not exist", GetConfigOption("rowbranch.branch", true, false))));
		layer = SPI_getbinval(SPI_tuptable->vals[0], SPI_tuptable->tupdesc, 1, &isnull);
		target->layer = DatumGetInt32(layer);
		if (SPI_execute_with_args("SELECT 1 FROM rowbranch.branch_list b WHERE b.id = $1 FOR SHARE", 1, (Oid[]) {INT4OID},
								  (Datum[]) {layer}, NULL, false, 0) != SPI_OK_SELECT)
			elog(ERROR, "rowbranch: locking the layer of a lock failed");
		target->seq = rowbranch_draw_counter(get_relname_relid("write_seq", get_namespace_oid("rowbranch", false)));
		if (SPI_execute_with_args("SELECT c.branch_id, c.bound FROM rowbranch.chain_of($1, 9223372036854775807) c "
								  "WHERE c.depth > 0 ORDER BY c.depth", 1, (Oid[]) {INT4OID}, (Datum[]) {layer}, NULL, false, 0)
			!= SPI_OK_SELECT)
			elog(ERROR, "rowbranch: reading the chain of layer %d failed", target->layer);
		target->nlevels = (int) SPI_processed;
		target->levels = MemoryContextAlloc(cxt, Max(target->nlevels, 1) * sizeof(int32));
		target->bounds = MemoryContextAlloc(cxt, Max(target->nlevels, 1) * sizeof(int64));
		for (int i = 0; i < target->nlevels; i++)
		{
			target->levels[i] = DatumGetInt32(SPI_getbinval(SPI_tuptable->vals[i], SPI_tuptable->tupdesc, 1, &isnull));
			target->bounds[i] = DatumGetInt64(SPI_getbinval(SPI_tuptable->vals[i], SPI_tuptable->tupdesc, 2, &isnull));
		}
		SPI_finish();
	}
	PG_FINALLY();
	{
		SetUserIdAndSecContext(save_userid, save_sec);
	}
	PG_END_TRY();
}

static bool
lock_one(Relation rel, Relation index, LockTarget *target, TupleDesc view, Datum *candidate, LockClauseStrength strength,
		 LockWaitPolicy policy, Datum *values, bool *nulls)
{
	int			nkeys = IndexRelationGetNumberOfKeyAttributes(index);
	ScanKey		keys = palloc(nkeys * sizeof(ScanKeyData));
	TupleTableSlot *slot = table_slot_create(rel, NULL);
	uint8		flags = TUPLE_LOCK_FLAG_LOCK_UPDATE_IN_PROGRESS;
	bool		locked = false;
	LockOutcome *earlier;
	uint32		hash;

	if (!IsolationUsesXactSnapshot())
		flags |= TUPLE_LOCK_FLAG_FIND_LAST_VERSION;
	key_scan(rel, index, view, candidate, keys);
	earlier = earlier_outcome(target, index, keys, &hash);
	if (earlier != NULL)
	{
		ExecDropSingleTupleTableSlot(slot);
		memcpy(values, earlier->values, view->natts * sizeof(Datum));
		memcpy(nulls, earlier->nulls, view->natts * sizeof(bool));
		return earlier->locked;
	}
	for (bool is_held = is_row_held(rel, index, target, keys, strength, policy); is_held;)
	{
		TransactionId xwait = InvalidTransactionId;
		ItemPointerData tid;
		TM_FailureData tmfd;
		TM_Result	result;
		HeapTuple	version;
		bool		isnull;
		bool		is_inherited;

		CHECK_FOR_INTERRUPTS();
		is_inherited = !layer_row(rel, index, keys, target->layer, slot, &xwait);
		if (!is_inherited && TransactionIdIsValid(xwait) && strength == LCS_FORKEYSHARE)
			is_inherited = !DatumGetBool(slot_getattr(slot, target->dead_attno, &isnull));
		if (is_inherited)
		{
			version = inherited_version(rel, index, keys, target);
			if (version == NULL)
				break;
			if (strength != LCS_FORKEYSHARE && !insert_copy(rel, index, target, version))
				continue;
			ExecForceStoreHeapTuple(version, slot, false);
			view_values(target, view, slot, values, nulls);
			locked = true;
			break;
		}
		tid = slot->tts_tid;
		ExecClearTuple(slot);
		if (TransactionIdIsValid(xwait))
		{
			if (!is_waited_for(xwait, rel, &tid, policy))
				break;
			continue;
		}
		result = table_tuple_lock(rel, &tid, GetActiveSnapshot(), slot, GetCurrentCommandId(false), tuple_lock_mode(strength),
								  policy, flags, &tmfd);
		if (result == TM_Ok && IsolationUsesXactSnapshot() && !table_tuple_satisfies_snapshot(rel, slot, GetTransactionSnapshot()))
			result = TM_Updated;
		if (result == TM_WouldBlock || result == TM_SelfModified)
			break;
		if ((result == TM_Updated || result == TM_Deleted) && IsolationUsesXactSnapshot())
			ereport(ERROR,
					(errcode(ERRCODE_T_R_SERIALIZATION_FAILURE),
					 errmsg("could not serialize access due to concurrent update")));
		if (result == TM_Deleted)
			continue;
		if (result != TM_Ok)
			elog(ERROR, "rowbranch: unexpected result %d of locking a row of %s", (int) result, RelationGetRelationName(rel));
		if (DatumGetBool(slot_getattr(slot, target->dead_attno, &isnull)))
			break;
		view_values(target, view, slot, values, nulls);
		locked = true;
		break;
	}
	ExecDropSingleTupleTableSlot(slot);
	keep_outcome(target, index, keys, hash, view, locked, values, nulls);
	return locked;
}

static LockOutcome *
earlier_outcome(LockTarget *target, Relation index, ScanKey keys, uint32 *hash)
{
	int			nkeys = IndexRelationGetNumberOfKeyAttributes(index);
	LockOutcomes *bucket;

	*hash = 0;
	for (int i = 1; i < nkeys; i++)
	{
		Form_pg_attribute attr = TupleDescAttr(RelationGetDescr(index), i);

		*hash = hash_combine(*hash, datum_image_hash(keys[i].sk_argument, attr->attbyval, attr->attlen));
	}
	if (target->outcomes == NULL)
		return NULL;
	bucket = hash_search(target->outcomes, hash, HASH_FIND, NULL);
	if (bucket == NULL)
		return NULL;
	foreach_ptr(LockOutcome, outcome, bucket->outcomes)
	{
		bool		is_same = true;

		for (int i = 1; i < nkeys && is_same; i++)
		{
			Form_pg_attribute attr = TupleDescAttr(RelationGetDescr(index), i);

			is_same = datum_image_eq(outcome->key[i], keys[i].sk_argument, attr->attbyval, attr->attlen);
		}
		if (is_same)
			return outcome;
	}
	return NULL;
}

static void
keep_outcome(LockTarget *target, Relation index, ScanKey keys, uint32 hash, TupleDesc view, bool locked,
			 Datum *values, bool *nulls)
{
	int			nkeys = IndexRelationGetNumberOfKeyAttributes(index);
	MemoryContext oldcxt = MemoryContextSwitchTo(target->cxt);
	LockOutcome *outcome = palloc0(sizeof(LockOutcome));
	LockOutcomes *bucket;
	bool		found;

	if (target->outcomes == NULL)
	{
		HASHCTL		ctl = {.keysize = sizeof(uint32), .entrysize = sizeof(LockOutcomes), .hcxt = target->cxt};

		target->outcomes = hash_create("rowbranch lock outcomes", 64, &ctl, HASH_ELEM | HASH_BLOBS | HASH_CONTEXT);
	}
	outcome->key = palloc0(nkeys * sizeof(Datum));
	for (int i = 1; i < nkeys; i++)
	{
		Form_pg_attribute attr = TupleDescAttr(RelationGetDescr(index), i);

		outcome->key[i] = datumCopy(keys[i].sk_argument, attr->attbyval, attr->attlen);
	}
	outcome->locked = locked;
	outcome->values = palloc0(Max(view->natts, 1) * sizeof(Datum));
	outcome->nulls = palloc0(Max(view->natts, 1) * sizeof(bool));
	for (int i = 0; locked && i < view->natts; i++)
	{
		outcome->nulls[i] = nulls[i];
		if (!nulls[i])
			outcome->values[i] = datumCopy(values[i], TupleDescAttr(view, i)->attbyval, TupleDescAttr(view, i)->attlen);
	}
	bucket = hash_search(target->outcomes, &hash, HASH_ENTER, &found);
	if (!found)
		bucket->outcomes = NIL;
	bucket->outcomes = lappend(bucket->outcomes, outcome);
	MemoryContextSwitchTo(oldcxt);
}

static bool
layer_row(Relation rel, Relation index, ScanKey keys, int32 layer, TupleTableSlot *slot, TransactionId *xwait)
{
	int			nkeys = IndexRelationGetNumberOfKeyAttributes(index);
	SnapshotData dirty;
	IndexScanDesc scan;
	bool		found;

	keys[0].sk_argument = Int32GetDatum(layer);
	InitDirtySnapshot(dirty);
	scan = index_beginscan(rel, index, &dirty, NULL, nkeys, 0);
	index_rescan(scan, keys, nkeys, NULL, 0);
	found = index_getnext_slot(scan, ForwardScanDirection, slot);
	if (found && TransactionIdIsValid(dirty.xmin))
		*xwait = dirty.xmin;
	index_endscan(scan);
	return found;
}

static HeapTuple
inherited_version(Relation rel, Relation index, ScanKey keys, LockTarget *target)
{
	int			nkeys = IndexRelationGetNumberOfKeyAttributes(index);
	TupleTableSlot *slot = table_slot_create(rel, NULL);
	HeapTuple	found = NULL;
	bool		is_generated = is_key_generated(rel, index);
	bool		isnull;

	for (int level = 0; level < target->nlevels && found == NULL; level++)
	{
		IndexScanDesc scan;
		bool		has_row;

		keys[0].sk_argument = Int32GetDatum(target->levels[level]);
		scan = index_beginscan(rel, index, GetActiveSnapshot(), NULL, nkeys, 0);
		index_rescan(scan, keys, nkeys, NULL, 0);
		has_row = index_getnext_slot(scan, ForwardScanDirection, slot);
		index_endscan(scan);
		if (has_row && DatumGetInt64(slot_getattr(slot, target->seq_attno, &isnull)) <= target->bounds[level])
			found = ExecCopySlotHeapTuple(slot);
		else if (has_row || is_generated)
			found = history_version(rel, index, keys, target->levels[level], target->bounds[level]);
		ExecClearTuple(slot);
	}
	ExecDropSingleTupleTableSlot(slot);
	if (found != NULL && DatumGetBool(heap_getattr(found, target->dead_attno, RelationGetDescr(rel), &isnull)))
		return NULL;
	return found;
}

static bool
is_key_generated(Relation rel, Relation index)
{
	for (int i = 0; i < IndexRelationGetNumberOfKeyAttributes(index); i++)
		if (TupleDescAttr(RelationGetDescr(rel), index->rd_index->indkey.values[i] - 1)->attgenerated != '\0')
			return true;
	return false;
}

static HeapTuple
history_version(Relation rel, Relation index, ScanKey keys, int32 level, int64 bound)
{
	int			nkeys = IndexRelationGetNumberOfKeyAttributes(index);
	Relation	base = table_open(base_of(RelationGetRelid(rel)), AccessShareLock);
	Relation	base_index = index_open(RelationGetPrimaryKeyIndex(base, false), AccessShareLock);
	TupleTableSlot *slot = table_slot_create(base, NULL);
	AttrNumber	seq_attno = attnameAttNum(base, "rb_seq", false);
	AttrNumber	until_attno = attnameAttNum(base, "rb_until", false);
	IndexScanDesc scan;
	HeapTuple	found = NULL;
	bool		isnull;

	keys[0].sk_argument = Int32GetDatum(level);
	scan = index_beginscan(base, base_index, GetActiveSnapshot(), NULL, nkeys, 0);
	index_rescan(scan, keys, nkeys, NULL, 0);
	while (found == NULL && index_getnext_slot(scan, ForwardScanDirection, slot))
		if (DatumGetInt64(slot_getattr(slot, seq_attno, &isnull)) <= bound
			&& DatumGetInt64(slot_getattr(slot, until_attno, &isnull)) > bound)
			found = execute_attr_map_tuple(ExecCopySlotHeapTuple(slot),
										   convert_tuples_by_name(RelationGetDescr(base), RelationGetDescr(rel)));
	index_endscan(scan);
	ExecDropSingleTupleTableSlot(slot);
	index_close(base_index, AccessShareLock);
	table_close(base, AccessShareLock);
	return found;
}

static void
view_values(LockTarget *target, TupleDesc view, TupleTableSlot *slot, Datum *values, bool *nulls)
{
	slot_getallattrs(slot);
	for (int i = 0; i < view->natts; i++)
	{
		AttrNumber	attno = target->view_attnos[i];
		Datum		value = (Datum) 0;

		if (target->generated[i] != NULL)
		{
			target->econtext->ecxt_scantuple = slot;
			value = ExecEvalExprSwitchContext(target->generated[i], target->econtext, &nulls[i]);
		}
		else
		{
			nulls[i] = attno == InvalidAttrNumber || slot->tts_isnull[attno - 1];
			if (!nulls[i])
				value = slot->tts_values[attno - 1];
		}
		values[i] = nulls[i] ? (Datum) 0 : datumCopy(value, TupleDescAttr(view, i)->attbyval, TupleDescAttr(view, i)->attlen);
	}
	if (target->econtext != NULL)
		ResetExprContext(target->econtext);
}

static bool
is_waited_for(TransactionId xwait, Relation rel, ItemPointer tid, LockWaitPolicy policy)
{
	if (policy == LockWaitBlock)
	{
		XactLockTableWait(xwait, rel, tid, XLTW_Lock);
		return true;
	}
	if (ConditionalXactLockTableWait(xwait, false))
		return true;
	if (policy == LockWaitSkip)
		return false;
	ereport(ERROR,
			(errcode(ERRCODE_LOCK_NOT_AVAILABLE),
			 errmsg("could not obtain lock on row in relation \"%s\"", RelationGetRelationName(rel))));
	return false;
}

static void
key_scan(Relation rel, Relation index, TupleDesc view, Datum *candidate, ScanKey keys)
{
	int			nkeys = IndexRelationGetNumberOfKeyAttributes(index);

	for (int i = 0; i < nkeys; i++)
	{
		const char *column = NameStr(TupleDescAttr(RelationGetDescr(rel), index->rd_index->indkey.values[i] - 1)->attname);
		Oid			equal = get_opfamily_member(index->rd_opfamily[i], index->rd_opcintype[i], index->rd_opcintype[i],
												BTEqualStrategyNumber);
		int			source = view_column(view, column);

		if (i > 0 && source < 0)
			elog(ERROR, "rowbranch: key column %s of %s is not in its view", column, RelationGetRelationName(rel));
		if (!OidIsValid(equal))
			elog(ERROR, "rowbranch: no equality operator for key column %s of %s", column, RelationGetRelationName(rel));
		ScanKeyEntryInitialize(&keys[i], 0, i + 1, BTEqualStrategyNumber, InvalidOid, index->rd_indcollation[i],
							   get_opcode(equal), i == 0 ? (Datum) 0 : candidate[source]);
	}
}

static bool
insert_copy(Relation rel, Relation index, LockTarget *target, HeapTuple version)
{
	TupleTableSlot *slot = table_slot_create(rel, NULL);
	EState	   *estate = CreateExecutorState();
	ResultRelInfo *info = makeNode(ResultRelInfo);
	bool		conflict = false;
	uint32		token;

	heap_deform_tuple(version, RelationGetDescr(rel), slot->tts_values, slot->tts_isnull);
	slot->tts_values[target->branch_attno - 1] = Int32GetDatum(target->layer);
	slot->tts_values[target->seq_attno - 1] = Int64GetDatum(target->seq);
	slot->tts_values[target->dead_attno - 1] = BoolGetDatum(false);
	ExecStoreVirtualTuple(slot);

	InitResultRelInfo(info, rel, 1, NULL, 0);
	ExecOpenIndices(info, true);
	token = SpeculativeInsertionLockAcquire(GetCurrentTransactionId());
	table_tuple_insert_speculative(rel, slot, copy_command_id(), 0, NULL, token);
	list_free(ExecInsertIndexTuples(info, slot, estate, false, true, &conflict, list_make1_oid(RelationGetRelid(index)), false));
	table_tuple_complete_speculative(rel, slot, token, !conflict);
	SpeculativeInsertionLockRelease(GetCurrentTransactionId());
	ExecCloseIndices(info);
	FreeExecutorState(estate);
	ExecDropSingleTupleTableSlot(slot);
	return !conflict;
}

static int
view_column(TupleDesc view, const char *name)
{
	for (int i = 0; i < view->natts; i++)
		if (!TupleDescAttr(view, i)->attisdropped && strcmp(NameStr(TupleDescAttr(view, i)->attname), name) == 0)
			return i;
	return -1;
}

static LockTupleMode
tuple_lock_mode(LockClauseStrength strength)
{
	switch (strength)
	{
		case LCS_FORKEYSHARE:
			return LockTupleKeyShare;
		case LCS_FORSHARE:
			return LockTupleShare;
		case LCS_FORNOKEYUPDATE:
			return LockTupleNoKeyExclusive;
		default:
			return LockTupleExclusive;
	}
}

static Oid
schema_owner(void)
{
	HeapTuple	tuple = SearchSysCache1(NAMESPACEOID, ObjectIdGetDatum(get_namespace_oid("rowbranch", false)));
	Oid			owner;

	if (!HeapTupleIsValid(tuple))
		elog(ERROR, "cache lookup failed for schema rowbranch");
	owner = ((Form_pg_namespace) GETSTRUCT(tuple))->nspowner;
	ReleaseSysCache(tuple);
	return owner;
}

static void
start_statement(QueryDesc *queryDesc, int eflags)
{
	if ((eflags & EXEC_FLAG_EXPLAIN_ONLY) == 0 && is_write_with_locks(queryDesc->plannedstmt))
	{
		(void) GetCurrentCommandId(true);
		CommandCounterIncrement();
	}
	if (prev_executor_start_hook)
		prev_executor_start_hook(queryDesc, eflags);
	else
		standard_ExecutorStart(queryDesc, eflags);
}

static bool
is_write_with_locks(PlannedStmt *stmt)
{
	ListCell   *cell;

	if (stmt->commandType == CMD_SELECT && !stmt->hasModifyingCTE)
		return false;
	foreach(cell, stmt->rtable)
	{
		RangeTblEntry *rte = lfirst_node(RangeTblEntry, cell);

		if (rte->alias != NULL && strcmp(rte->alias->aliasname, LOCK_ALIAS) == 0)
			return true;
	}
	return false;
}

static CommandId
copy_command_id(void)
{
	(void) GetCurrentCommandId(true);
	return GetActiveSnapshot()->curcid;
}

static bool
lock_levels(Node *node, void *context)
{
	if (node == NULL)
		return false;
	if (IsA(node, Query))
	{
		lock_query((Query *) node, false);
		return false;
	}
	return expression_tree_walker(node, lock_levels, context);
}

static void
lock_query(Query *query, bool is_nullable)
{
	ListCell   *cell;

	expand_locked_views(query);
	query_tree_walker(query, lock_levels, NULL, QTW_IGNORE_RT_SUBQUERIES);
	foreach(cell, query->rtable)
	{
		RangeTblEntry *rte = lfirst_node(RangeTblEntry, cell);

		if (rte->rtekind == RTE_SUBQUERY)
			lock_query(rte->subquery, is_pulled_nullable(query, foreach_current_index(cell) + 1, is_nullable));
	}
	lock_level(query, is_nullable);
}

static bool
is_pulled_nullable(Query *query, Index rti, bool is_nullable)
{
	RangeTblEntry *rte = rt_fetch(rti, query->rtable);

	if (get_parse_rowmark(query, rti) == NULL || !is_flat(rte->subquery))
		return false;
	return is_nullable || is_on_nullable_side((Node *) query->jointree, rti, false, NULL);
}

static bool
is_flat(Query *query)
{
	return query->setOperations == NULL && !query->hasAggs && query->groupClause == NIL && query->groupingSets == NIL &&
		query->havingQual == NULL && !query->hasWindowFuncs && query->distinctClause == NIL && query->limitCount == NULL &&
		query->limitOffset == NULL && !query->hasTargetSRFs && !query->hasForUpdate && query->cteList == NIL;
}

static bool
is_on_nullable_side(Node *jtnode, Index rti, bool is_nullable, Relids nonnullable)
{
	ListCell   *cell;
	JoinExpr   *join;
	bool		is_kept;

	if (jtnode == NULL)
		return false;
	if (IsA(jtnode, RangeTblRef))
		return is_nullable && ((RangeTblRef *) jtnode)->rtindex == rti;
	if (IsA(jtnode, FromExpr))
	{
		nonnullable = bms_union(nonnullable, find_nonnullable_rels(((FromExpr *) jtnode)->quals));
		foreach(cell, ((FromExpr *) jtnode)->fromlist)
			if (is_on_nullable_side(lfirst(cell), rti, is_nullable, nonnullable))
				return true;
		return false;
	}
	if (!IsA(jtnode, JoinExpr))
		return false;
	join = (JoinExpr *) jtnode;
	if (join->jointype == JOIN_INNER)
		nonnullable = bms_union(nonnullable, find_nonnullable_rels(join->quals));
	is_kept = bms_is_member(rti, nonnullable);
	return is_on_nullable_side(join->larg, rti, is_nullable || ((join->jointype == JOIN_RIGHT || join->jointype == JOIN_FULL) && !is_kept),
							   nonnullable) ||
		is_on_nullable_side(join->rarg, rti, is_nullable || ((join->jointype == JOIN_LEFT || join->jointype == JOIN_FULL) && !is_kept),
							nonnullable);
}

static void
expand_locked_views(Query *query)
{
	ListCell   *cell;

	foreach(cell, query->rowMarks)
	{
		RowMarkClause *mark = lfirst_node(RowMarkClause, cell);
		RangeTblEntry *rte = rt_fetch(mark->rti, query->rtable);

		if (rte->rtekind == RTE_RELATION && rte->relkind == RELKIND_VIEW && !OidIsValid(rowbranch_data_of(rte->relid)))
			expand_view(query, mark, rte);
	}
}

static void
expand_view(Query *query, RowMarkClause *mark, RangeTblEntry *rte)
{
	Relation	view = relation_open(rte->relid, AccessShareLock);
	Query	   *action = view_query(view);
	bool		is_barrier = RelationIsSecurityView(view);

	relation_close(view, NoLock);
	if (action == NULL || !reaches_enabled(action, (Node *) action->jointree))
		return;
	AcquireRewriteLocks(action, true, true);
	mark_for_locking(action, (Node *) action->jointree, mark->strength, mark->waitPolicy);
	push_view_quals(query, mark->rti, rte, action, is_barrier);
	rte->rtekind = RTE_SUBQUERY;
	rte->subquery = action;
	rte->security_barrier = is_barrier;
	rte->tablesample = NULL;
	rte->inh = false;
}

static Query *
view_query(Relation view)
{
	RuleLock   *rules = view->rd_rules;

	if (rules == NULL)
		return NULL;
	for (int i = 0; i < rules->numLocks; i++)
		if (rules->rules[i]->event == CMD_SELECT)
			return copyObject(linitial_node(Query, rules->rules[i]->actions));
	return NULL;
}

static bool
reaches_enabled(Query *query, Node *jtnode)
{
	ListCell   *cell;
	RangeTblEntry *rte;
	Relation	view;
	Query	   *action;

	if (jtnode == NULL)
		return false;
	if (IsA(jtnode, FromExpr))
	{
		foreach(cell, ((FromExpr *) jtnode)->fromlist)
			if (reaches_enabled(query, lfirst(cell)))
				return true;
		return false;
	}
	if (IsA(jtnode, JoinExpr))
		return reaches_enabled(query, ((JoinExpr *) jtnode)->larg) || reaches_enabled(query, ((JoinExpr *) jtnode)->rarg);
	if (!IsA(jtnode, RangeTblRef))
		return false;
	rte = rt_fetch(((RangeTblRef *) jtnode)->rtindex, query->rtable);
	if (rte->rtekind == RTE_SUBQUERY)
		return reaches_enabled(rte->subquery, (Node *) rte->subquery->jointree);
	if (rte->rtekind != RTE_RELATION || rte->relkind != RELKIND_VIEW)
		return false;
	if (OidIsValid(rowbranch_data_of(rte->relid)))
		return true;
	view = relation_open(rte->relid, AccessShareLock);
	action = view_query(view);
	relation_close(view, NoLock);
	return action != NULL && reaches_enabled(action, (Node *) action->jointree);
}

static void
mark_for_locking(Query *query, Node *jtnode, LockClauseStrength strength, LockWaitPolicy policy)
{
	ListCell   *cell;
	RangeTblEntry *rte;
	Index		rti;

	if (jtnode == NULL)
		return;
	if (IsA(jtnode, FromExpr))
	{
		foreach(cell, ((FromExpr *) jtnode)->fromlist)
			mark_for_locking(query, lfirst(cell), strength, policy);
		return;
	}
	if (IsA(jtnode, JoinExpr))
	{
		mark_for_locking(query, ((JoinExpr *) jtnode)->larg, strength, policy);
		mark_for_locking(query, ((JoinExpr *) jtnode)->rarg, strength, policy);
		return;
	}
	if (!IsA(jtnode, RangeTblRef))
		return;
	rti = ((RangeTblRef *) jtnode)->rtindex;
	rte = rt_fetch(rti, query->rtable);
	if (rte->rtekind == RTE_RELATION)
	{
		applyLockingClause(query, rti, strength, policy, true);
		getRTEPermissionInfo(query->rteperminfos, rte)->requiredPerms |= ACL_SELECT_FOR_UPDATE;
	}
	else if (rte->rtekind == RTE_SUBQUERY)
	{
		applyLockingClause(query, rti, strength, policy, true);
		mark_for_locking(rte->subquery, (Node *) rte->subquery->jointree, strength, policy);
	}
}

static void
push_view_quals(Query *query, Index rti, RangeTblEntry *rte, Query *action, bool is_barrier)
{
	ListCell   *cell;

	if (!is_flat(action))
		return;
	foreach(cell, candidate_quals(query, rti))
	{
		Node	   *qual = copyObject((Node *) lfirst(cell));

		IncrementVarSublevelsUp(qual, 1, 1);
		qual = ReplaceVarsFromTargetList(qual, rti, 0, rte, action->targetList, 0, REPLACEVARS_REPORT_ERROR, 0, NULL);
		if (contain_volatile_functions(qual) || (is_barrier && contain_leaked_vars(qual)))
			continue;
		action->jointree->quals = make_and_qual(action->jointree->quals, qual);
		action->hasSubLinks = action->hasSubLinks || checkExprHasSubLink(qual);
	}
}

static void
lock_level(Query *query, bool is_nullable)
{
	ListCell   *cell;

	foreach(cell, query->rowMarks)
	{
		RowMarkClause *mark = lfirst_node(RowMarkClause, cell);
		RangeTblEntry *rte = rt_fetch(mark->rti, query->rtable);
		Oid			data;

		if (rte->rtekind != RTE_RELATION)
			continue;
		data = rowbranch_data_of(rte->relid);
		if (!OidIsValid(data))
			continue;
		CheckSelectLocking(query, mark->strength);
		if (is_nullable || is_on_nullable_side((Node *) query->jointree, mark->rti, false, NULL))
			ereport(ERROR,
					(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
					 errmsg("%s cannot be applied to the nullable side of an outer join", LCS_asString(mark->strength))));
		lock_reference(query, mark, rte, data);
		query->rowMarks = foreach_delete_current(query->rowMarks, cell);
	}
}

static void
lock_reference(Query *query, RowMarkClause *mark, RangeTblEntry *rte, Oid data)
{
	Query	   *locked = analyze_lock(rte, data, mark);
	RangeTblEntry *lock_rte = rt_fetch(1, locked->rtable);
	RTEPermissionInfo *original = getRTEPermissionInfo(query->rteperminfos, rte);
	RTEPermissionInfo *perms;
	Query	   *candidates;
	RangeTblEntry *view;
	List	   *quals;

	if (lock_rte->rtekind != RTE_SUBQUERY)
		elog(ERROR, "rowbranch: rewritten lock lost its candidates");
	candidates = lock_rte->subquery;
	castNode(FuncExpr, linitial_node(TargetEntry, candidates->targetList)->expr)->funcformat = COERCE_IMPLICIT_CAST;
	view = rt_fetch(1, candidates->rtable);
	perms = getRTEPermissionInfo(candidates->rteperminfos, view);
	perms->requiredPerms = original->requiredPerms;
	perms->selectedCols = bms_copy(original->selectedCols);
	perms->checkAsUser = original->checkAsUser;
	view->rellockmode = rte->rellockmode;

	quals = candidate_quals(query, mark->rti);
	if (quals != NIL)
	{
		Node	   *pushed = copyObject((Node *) make_ands_explicit(quals));

		ChangeVarNodes(pushed, mark->rti, 1, 0);
		IncrementVarSublevelsUp(pushed, 2, 1);
		candidates->jointree->quals = pushed;
		candidates->hasSubLinks = checkExprHasSubLink(pushed);
	}
	if (list_length(query->jointree->fromlist) == 1 && IsA(linitial(query->jointree->fromlist), RangeTblRef)
		&& linitial_node(RangeTblRef, query->jointree->fromlist)->rtindex == mark->rti)
		move_sort(query, mark->rti, candidates);

	drop_permission(query, rte);
	rte->rtekind = RTE_SUBQUERY;
	rte->subquery = locked;
	rte->security_barrier = false;
	rte->relid = InvalidOid;
	rte->relkind = 0;
	rte->rellockmode = NoLock;
	rte->tablesample = NULL;
	rte->inh = false;
}

static Query *
analyze_lock(RangeTblEntry *rte, Oid data, RowMarkClause *mark)
{
	Relation	view = relation_open(rte->relid, NoLock);
	TupleDesc	desc = RelationGetDescr(view);
	Relation	storage = table_open(data, AccessShareLock);
	ParseState *pstate = make_parsestate(NULL);
	StringInfoData columns;
	StringInfoData candidate;
	char	   *view_name;
	char	   *sql;
	RawStmt    *raw;
	Oid			save_userid;
	int			save_sec;
	Query	   *locked;
	bool		has_virtual = false;

	initStringInfo(&columns);
	initStringInfo(&candidate);
	for (int i = 0; i < desc->natts; i++)
	{
		const char *name = quote_identifier(NameStr(TupleDescAttr(desc, i)->attname));

		if (i > 0)
			appendStringInfoString(&columns, ", ");
		if (TupleDescAttr(desc, i)->attisdropped)
		{
			appendStringInfoString(&columns, "NULL::pg_catalog.int4");
			continue;
		}
		appendStringInfo(&columns, "(rowbranch_lock.rowbranch_locked).%s", name);
		if (candidate.len > 0)
			appendStringInfoString(&candidate, ", ");
		if (is_virtual_column(storage, NameStr(TupleDescAttr(desc, i)->attname)))
		{
			has_virtual = true;
			appendStringInfoString(&candidate, "NULL");
		}
		else
			appendStringInfo(&candidate, LOCK_CANDIDATE ".%s", name);
	}
	view_name = quote_qualified_identifier(get_namespace_name(RelationGetNamespace(view)), RelationGetRelationName(view));
	sql = psprintf(LOCK_TEMPLATE, columns.data,
				   has_virtual ? psprintf("ROW(%s)::%s", candidate.data, view_name) : LOCK_CANDIDATE ".*",
				   data, (int) mark->strength, (int) mark->waitPolicy, view_name);
	relation_close(view, NoLock);
	raw = linitial_node(RawStmt, raw_parser(sql, RAW_PARSE_DEFAULT));
	pstate->p_sourcetext = sql;
	GetUserIdAndSecContext(&save_userid, &save_sec);
	SetUserIdAndSecContext(schema_owner(), save_sec | SECURITY_LOCAL_USERID_CHANGE);
	PG_TRY();
	{
		locked = transformTopLevelStmt(pstate, raw);
	}
	PG_FINALLY();
	{
		SetUserIdAndSecContext(save_userid, save_sec);
	}
	PG_END_TRY();
	free_parsestate(pstate);
	if (has_virtual)
		compute_virtual_columns(locked, desc, storage);
	table_close(storage, AccessShareLock);
	return locked;
}

static bool
is_virtual_column(Relation storage, const char *name)
{
	AttrNumber	attno = attnameAttNum(storage, name, true);

	return attno > 0 && TupleDescAttr(RelationGetDescr(storage), attno - 1)->attgenerated == ATTRIBUTE_GENERATED_VIRTUAL;
}

static void
compute_virtual_columns(Query *locked, TupleDesc view, Relation storage)
{
	List	   *stored = NIL;
	RangeTblEntry *rte = makeNode(RangeTblEntry);

	rte->rtekind = RTE_RELATION;
	rte->relid = RelationGetRelid(storage);
	rte->eref = makeAlias(RelationGetRelationName(storage), NIL);
	for (int i = 0; i < view->natts; i++)
	{
		AttrNumber	attno;

		if (TupleDescAttr(view, i)->attisdropped)
			continue;
		attno = attnameAttNum(storage, NameStr(TupleDescAttr(view, i)->attname), true);
		if (attno > 0 && TupleDescAttr(RelationGetDescr(storage), attno - 1)->attgenerated == '\0')
			stored = lappend(stored, makeTargetEntry(copyObject(list_nth_node(TargetEntry, locked->targetList, i)->expr),
													 attno, NULL, false));
	}
	for (int i = 0; i < view->natts; i++)
	{
		const char *name = NameStr(TupleDescAttr(view, i)->attname);
		Node	   *generation;

		if (TupleDescAttr(view, i)->attisdropped || !is_virtual_column(storage, name))
			continue;
		generation = build_generation_expression(storage, attnameAttNum(storage, name, false));
		list_nth_node(TargetEntry, locked->targetList, i)->expr =
			(Expr *) ReplaceVarsFromTargetList(generation, 1, 0, rte, stored, 0, REPLACEVARS_REPORT_ERROR, 0, NULL);
	}
}

static List *
candidate_quals(Query *query, Index rti)
{
	List	   *conjuncts = list_copy(make_ands_implicit((Expr *) query->jointree->quals));
	List	   *quals = NIL;
	ListCell   *cell;

	foreach(cell, query->jointree->fromlist)
		if (collect_join_quals(lfirst(cell), rti, &conjuncts))
			break;
	foreach(cell, conjuncts)
	{
		OtherRefs	context = {rti, 0};

		if (!refers_beyond(lfirst(cell), &context))
			quals = lappend(quals, lfirst(cell));
	}
	return quals;
}

static bool
collect_join_quals(Node *jtnode, Index rti, List **quals)
{
	JoinExpr   *join;
	bool		found;

	if (IsA(jtnode, RangeTblRef))
		return ((RangeTblRef *) jtnode)->rtindex == rti;
	if (!IsA(jtnode, JoinExpr))
		return false;
	join = (JoinExpr *) jtnode;
	found = collect_join_quals(join->larg, rti, quals) || collect_join_quals(join->rarg, rti, quals);
	if (found && join->jointype == JOIN_INNER)
		*quals = list_concat(*quals, make_ands_implicit((Expr *) join->quals));
	return found;
}

static bool
refers_beyond(Node *node, OtherRefs *context)
{
	bool		found;

	if (node == NULL)
		return false;
	if (IsA(node, Var))
		return ((Var *) node)->varlevelsup == context->depth && ((Var *) node)->varno != context->rti;
	if (IsA(node, Aggref) || IsA(node, GroupingFunc) || IsA(node, WindowFunc))
		return true;
	if (IsA(node, RangeTblEntry))
		return ((RangeTblEntry *) node)->rtekind == RTE_CTE && ((RangeTblEntry *) node)->ctelevelsup >= context->depth;
	if (!IsA(node, Query))
		return expression_tree_walker(node, refers_beyond, context);
	context->depth++;
	found = query_tree_walker((Query *) node, refers_beyond, context, QTW_EXAMINE_RTES_BEFORE);
	context->depth--;
	return found;
}

static void
move_sort(Query *query, Index rti, Query *candidates)
{
	ListCell   *cell;

	foreach(cell, query->sortClause)
	{
		Var		   *var = (Var *) get_sortgroupclause_tle(lfirst_node(SortGroupClause, cell), query->targetList)->expr;

		if (!IsA(var, Var) || var->varno != rti || var->varlevelsup != 0 || var->varattno <= 0)
			return;
	}
	foreach(cell, query->sortClause)
	{
		SortGroupClause *sort = copyObject(lfirst_node(SortGroupClause, cell));
		Node	   *var = copyObject((Node *) get_sortgroupclause_tle(sort, query->targetList)->expr);
		TargetEntry *entry;

		ChangeVarNodes(var, rti, 1, 0);
		entry = makeTargetEntry((Expr *) var, list_length(candidates->targetList) + 1, NULL, true);
		sort->tleSortGroupRef = assignSortGroupRef(entry, candidates->targetList);
		candidates->targetList = lappend(candidates->targetList, entry);
		candidates->sortClause = lappend(candidates->sortClause, sort);
	}
	query->sortClause = NIL;
}

static void
drop_permission(Query *query, RangeTblEntry *rte)
{
	Index		dropped = rte->perminfoindex;
	ListCell   *cell;

	if (dropped == 0)
		return;
	query->rteperminfos = list_delete_nth_cell(query->rteperminfos, dropped - 1);
	foreach(cell, query->rtable)
	{
		RangeTblEntry *other = lfirst_node(RangeTblEntry, cell);

		if (other->perminfoindex > dropped)
			other->perminfoindex--;
	}
	rte->perminfoindex = 0;
}

Datum
rowbranch_key_hash(PG_FUNCTION_ARGS)
{
	ArrayType  *parts = PG_GETARG_ARRAYTYPE_P(1);
	uint32		hash = murmurhash32((uint32) PG_GETARG_INT32(0));
	Datum	   *values;
	bool	   *nulls;
	int			count;

	deconstruct_array_builtin(parts, INT4OID, &values, &nulls, &count);
	for (int i = 0; i < count; i++)
		hash = hash_combine(hash, nulls[i] ? 0 : (uint32) DatumGetInt32(values[i]));
	PG_RETURN_INT32((int32) hash);
}

Datum
rowbranch_hold_key(PG_FUNCTION_ARGS)
{
	Oid			data = PG_GETARG_OID(0);
	int32		layer = PG_GETARG_INT32(1);
	bool		is_removed = PG_GETARG_BOOL(2);
	AllowedHold *allowed = fcinfo->flinfo->fn_extra;
	Datum	   *hashes;
	bool	   *nulls;
	int			count;

	if (layer == MAIN_LAYER)
		PG_RETURN_BOOL(true);
	if (allowed == NULL || allowed->data != data || allowed->is_removed != is_removed)
	{
		check_may_hold(data, is_removed);
		allowed = MemoryContextAlloc(fcinfo->flinfo->fn_mcxt, sizeof(AllowedHold));
		allowed->data = data;
		allowed->is_removed = is_removed;
		fcinfo->flinfo->fn_extra = allowed;
	}
	deconstruct_array_builtin(PG_GETARG_ARRAYTYPE_P(3), INT4OID, &hashes, &nulls, &count);
	for (int i = 0; i < count; i++)
		hold_value(data, layer, is_removed, (uint32) DatumGetInt32(hashes[i]), HELD_VALUE, LockWaitBlock);
	PG_RETURN_BOOL(true);
}

Datum
rowbranch_hold_removed_row(PG_FUNCTION_ARGS)
{
	hold_listed_row(fcinfo, true, "hold_removed_row");
	PG_RETURN_BOOL(true);
}

Datum
rowbranch_hold_kept_row(PG_FUNCTION_ARGS)
{
	hold_listed_row(fcinfo, false, "hold_kept_row");
	PG_RETURN_BOOL(true);
}

static void
hold_listed_row(FunctionCallInfo fcinfo, bool is_removed, const char *name)
{
	Oid			data = PG_GETARG_OID(0);
	int32		layer = PG_GETARG_INT32(1);
	Relation	rel;
	Relation	index;
	Datum	   *values;
	bool		is_complete = true;

	if (layer == MAIN_LAYER)
		return;
	if (fcinfo->flinfo->fn_extra == NULL || *(Oid *) fcinfo->flinfo->fn_extra != data)
	{
		check_may_hold(data, is_removed);
		fcinfo->flinfo->fn_extra = MemoryContextAlloc(fcinfo->flinfo->fn_mcxt, sizeof(Oid));
		*(Oid *) fcinfo->flinfo->fn_extra = data;
	}
	rel = table_open(data, AccessShareLock);
	index = index_open(RelationGetPrimaryKeyIndex(rel, false), AccessShareLock);
	if (PG_NARGS() != IndexRelationGetNumberOfKeyAttributes(index) + 1)
		elog(ERROR, "rowbranch: %s needs the %d primary key columns of %s",
			 name, IndexRelationGetNumberOfKeyAttributes(index) - 1, RelationGetRelationName(rel));
	values = palloc0_array(Datum, IndexRelationGetNumberOfKeyAttributes(index));
	for (int i = 1; i < IndexRelationGetNumberOfKeyAttributes(index); i++)
	{
		Oid			type = TupleDescAttr(RelationGetDescr(rel), index->rd_index->indkey.values[i] - 1)->atttypid;

		if (get_fn_expr_argtype(fcinfo->flinfo, i + 1) != type)
			elog(ERROR, "rowbranch: argument %d of %s is not of the type of the primary key column", i + 2, name);
		values[i] = PG_GETARG_DATUM(i + 1);
		is_complete = is_complete && !PG_ARGISNULL(i + 1);
	}
	if (is_complete)
		hold_value(data, layer, is_removed, primary_key_hash(rel, index, values), HELD_ROW, LockWaitBlock);
	if (is_complete && !is_removed && IsolationUsesXactSnapshot() && is_removed_since_snapshot(rel, index, layer, values))
		ereport(ERROR,
				(errcode(ERRCODE_T_R_SERIALIZATION_FAILURE),
				 errmsg("could not serialize access due to concurrent update")));
	index_close(index, AccessShareLock);
	table_close(rel, AccessShareLock);
}

static bool
is_removed_since_snapshot(Relation rel, Relation index, int32 layer, Datum *values)
{
	int			nkeys = IndexRelationGetNumberOfKeyAttributes(index);
	ScanKey		keys = palloc(nkeys * sizeof(ScanKeyData));
	TupleTableSlot *slot = table_slot_create(rel, NULL);
	TransactionId xwait = InvalidTransactionId;
	bool		is_removed = false;
	bool		isnull;

	for (int i = 0; i < nkeys; i++)
	{
		Oid			equal = get_opfamily_member(index->rd_opfamily[i], index->rd_opcintype[i], index->rd_opcintype[i],
												BTEqualStrategyNumber);

		ScanKeyEntryInitialize(&keys[i], 0, i + 1, BTEqualStrategyNumber, InvalidOid, index->rd_indcollation[i],
							   get_opcode(equal), values[i]);
	}
	if (layer_row(rel, index, keys, layer, slot, &xwait) && !TransactionIdIsValid(xwait))
		is_removed = DatumGetBool(slot_getattr(slot, attnameAttNum(rel, "rb_dead", false), &isnull))
			&& !table_tuple_satisfies_snapshot(rel, slot, GetTransactionSnapshot());
	ExecDropSingleTupleTableSlot(slot);
	return is_removed;
}

static bool
is_row_held(Relation rel, Relation index, LockTarget *target, ScanKey keys, LockClauseStrength strength, LockWaitPolicy policy)
{
	Datum	   *values;

	if (target->layer == MAIN_LAYER || (strength != LCS_FORKEYSHARE && strength != LCS_FORUPDATE))
		return true;
	values = palloc0_array(Datum, IndexRelationGetNumberOfKeyAttributes(index));
	for (int i = 1; i < IndexRelationGetNumberOfKeyAttributes(index); i++)
		values[i] = keys[i].sk_argument;
	if (hold_value(target->data, target->layer, strength == LCS_FORUPDATE, primary_key_hash(rel, index, values), HELD_ROW, policy))
		return true;
	if (policy == LockWaitSkip)
		return false;
	ereport(ERROR,
			(errcode(ERRCODE_LOCK_NOT_AVAILABLE),
			 errmsg("could not obtain lock on row in relation \"%s\"", RelationGetRelationName(rel))));
	return false;
}

static uint32
primary_key_hash(Relation rel, Relation index, Datum *values)
{
	uint32		hash = 0;

	for (int i = 1; i < IndexRelationGetNumberOfKeyAttributes(index); i++)
	{
		Oid			type = TupleDescAttr(RelationGetDescr(rel), index->rd_index->indkey.values[i] - 1)->atttypid;
		TypeCacheEntry *entry = lookup_type_cache(type, TYPECACHE_HASH_PROC_FINFO);
		uint32		part = 0;

		if (OidIsValid(entry->hash_proc))
			part = DatumGetUInt32(FunctionCall1Coll(&entry->hash_proc_finfo, index->rd_indcollation[i], values[i]));
		hash = hash_combine(hash, part);
	}
	return hash;
}

static void
check_may_hold(Oid data, bool is_removed)
{
	Oid			user = GetUserId();
	Oid			view;

	if (pg_class_aclcheck(data, user, ACL_UPDATE) == ACLCHECK_OK)
		return;
	view = is_removed ? rowbranch_user_rel_of(data) : InvalidOid;
	if (!OidIsValid(view) ||
		(pg_class_aclcheck(view, user, ACL_UPDATE | ACL_DELETE) != ACLCHECK_OK &&
		 pg_attribute_aclcheck_all(view, user, ACL_UPDATE, ACLMASK_ANY) != ACLCHECK_OK))
		aclcheck_error(ACLCHECK_NO_PRIV, OBJECT_FUNCTION, "hold_key");
}

static bool
hold_value(Oid data, int32 layer, bool is_removed, uint32 hash, uint16 kind, LockWaitPolicy policy)
{
	LOCKTAG		value;
	LOCKTAG		mine;
	LOCKTAG		other;
	bool		is_waiting = policy == LockWaitBlock;
	LockAcquireResult acquired;

	SET_LOCKTAG_OBJECT(value, MyDatabaseId, data, hash_combine(murmurhash32((uint32) layer), hash), kind);
	SET_LOCKTAG_OBJECT(mine, MyDatabaseId, data, (uint32) layer, is_removed ? HELD_REMOVED : HELD_REFERENCED);
	SET_LOCKTAG_OBJECT(other, MyDatabaseId, data, (uint32) layer, is_removed ? HELD_REFERENCED : HELD_REMOVED);
	if (holding_lxid != MyProc->vxid.lxid)
	{
		holding_lxid = MyProc->vxid.lxid;
		held_values = 0;
	}
	if (LockHeldByMe(&mine, ShareLock, false))
		return true;
	if (LockAcquire(&other, RowExclusiveLock, false, !is_waiting) == LOCKACQUIRE_NOT_AVAIL)
		return false;
	if (held_values >= max_locks_per_xact && hold_all(&mine))
		return true;
	acquired = LockAcquire(&value, is_removed ? RowExclusiveLock : ShareLock, false, !is_waiting);
	if (acquired == LOCKACQUIRE_OK)
		held_values++;
	return acquired != LOCKACQUIRE_NOT_AVAIL;
}

static bool
hold_all(LOCKTAG *all)
{
	bool		waits = held_values >= MAX_HELD_VALUES;

	if (!waits && held_values % max_locks_per_xact != 0)
		return false;
	return LockAcquire(all, ShareLock, false, !waits) != LOCKACQUIRE_NOT_AVAIL;
}

Datum
rowbranch_keeps_snapshot(PG_FUNCTION_ARGS)
{
	PG_RETURN_BOOL(IsolationUsesXactSnapshot());
}

Datum
rowbranch_check_latest(PG_FUNCTION_ARGS)
{
	Oid			child = PG_GETARG_OID(0);
	Name		name = PG_GETARG_NAME(1);
	int32		layer = PG_GETARG_INT32(2);
	bool		is_referenced = PG_GETARG_BOOL(3);
	ArrayType  *vals = PG_GETARG_ARRAYTYPE_P(4);
	Oid			argtypes[4] = {OIDOID, NAMEOID, TEXTOID, BOOLOID};
	Datum		args[4] = {ObjectIdGetDatum(child), NameGetDatum(name), (Datum) 0, BoolGetDatum(false)};
	char	   *check;
	char	   *found;
	char	   *restricts = NULL;

	SPI_connect();
	check = late_check(child, name, is_referenced);
	found = check == NULL ? NULL : violation(check, layer, vals, true);
	if (found != NULL && SPI_tuptable->tupdesc->natts > 1)
		restricts = SPI_getvalue(SPI_tuptable->vals[0], SPI_tuptable->tupdesc, 2);
	if (found != NULL && violation(check, layer, vals, false) == NULL)
	{
		args[2] = CStringGetTextDatum(found);
		args[3] = BoolGetDatum(restricts != NULL && strcmp(restricts, "t") == 0);
		if (is_referenced)
			SPI_execute_with_args("SELECT rowbranch.raise_referenced(k, $3, $4) FROM rowbranch.foreign_keys k "
								  "WHERE k.child::pg_catalog.oid = $1 AND k.name = $2 AND k.on_delete IN ('a', 'r') AND k.on_update IN ('a', 'r')",
								  4, argtypes, args, NULL, false, 0);
		ereport(ERROR,
				(errcode(ERRCODE_T_R_SERIALIZATION_FAILURE),
				 errmsg("could not serialize access due to concurrent update")));
	}
	SPI_finish();
	PG_RETURN_VOID();
}

static char *
late_check(Oid child, Name name, bool is_referenced)
{
	Oid			argtypes[3] = {OIDOID, NAMEOID, BOOLOID};
	Datum		args[3] = {ObjectIdGetDatum(child), NameGetDatum(name), BoolGetDatum(is_referenced)};

	if (SPI_execute_with_args("SELECT rowbranch.late_check_sql(k, $3, $3) FROM rowbranch.foreign_keys k "
							  "WHERE k.child::pg_catalog.oid = $1 AND k.name = $2",
							  3, argtypes, args, NULL, true, 1) != SPI_OK_SELECT || SPI_processed == 0)
		return NULL;
	return SPI_getvalue(SPI_tuptable->vals[0], SPI_tuptable->tupdesc, 1);
}

static char *
violation(const char *check, int32 layer, ArrayType *vals, bool is_latest)
{
	Oid			argtypes[2] = {INT4OID, TEXTARRAYOID};
	Datum		args[2] = {Int32GetDatum(layer), PointerGetDatum(vals)};
	SPIPlanPtr	plan = SPI_prepare(check, 2, argtypes);

	if (plan == NULL || SPI_execute_snapshot(plan, args, NULL, is_latest ? GetLatestSnapshot() : GetTransactionSnapshot(),
											 InvalidSnapshot, false, false, 1) != SPI_OK_SELECT)
		elog(ERROR, "rowbranch: the check of a foreign key under another snapshot failed");
	return SPI_processed == 0 ? NULL : SPI_getvalue(SPI_tuptable->vals[0], SPI_tuptable->tupdesc, 1);
}
