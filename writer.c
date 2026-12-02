#include "postgres.h"

#include "access/genam.h"
#include "access/htup_details.h"
#include "access/table.h"
#include "access/xact.h"
#include "catalog/namespace.h"
#include "catalog/pg_class.h"
#include "catalog/pg_index.h"
#include "catalog/pg_namespace.h"
#include "catalog/pg_proc.h"
#include "catalog/pg_type.h"
#include "commands/trigger.h"
#include "executor/spi.h"
#include "executor/executor.h"
#include "fmgr.h"
#include "miscadmin.h"
#include "nodes/nodeFuncs.h"
#include "optimizer/planner.h"
#include "parser/parsetree.h"
#include "utils/acl.h"
#include "utils/array.h"
#include "utils/builtins.h"
#include "utils/guc.h"
#include "utils/guc_tables.h"
#include "utils/lsyscache.h"
#include "utils/memutils.h"
#include "utils/rel.h"
#include "utils/syscache.h"

#include "alter.h"
#include "counter.h"
#include "triggers.h"
#include "writer.h"
#include "writes.h"

struct WriterScope
{
	Oid			writer;
	bool		is_callers;
	char	   *search_path;
	SubTransactionId subxid;
	uint64		stamp;
	List	   *storage;
	struct WriterScope *next;
};

typedef enum CodeKind
{
	CODE_TRANSPARENT,
	CODE_EXTENSION,
	CODE_OWN_RIGHTS,
	CODE_TABLE,
} CodeKind;

typedef struct CodeFrame
{
	CodeKind	kind;
	Datum	   *call;
	Oid			definer;
	Oid			role;
	bool		is_callers;
	bool		is_switched;
	Oid			save_userid;
	int			save_sec;
	char	   *search_path;
	struct CodeFrame *next;
} CodeFrame;

typedef struct PostponedCheck
{
	Oid			child;
	NameData	key;
	int32		branch;
	bool		is_deferrable;
	ArrayType  *vals;
	Oid			writer;
} PostponedCheck;

typedef struct FiringWrite
{
	bool		is_cascaded;
	List	   *postponed;
	struct FiringWrite *outer;
} FiringWrite;

static FiringWrite *firing = NULL;
static QueryDesc *cascaded_query = NULL;
static bool is_cascade_starting = false;
static WriterScope *scopes = NULL;
static CodeFrame *frames = NULL;
static uint64 code_clock = 0;
static Oid	firing_role = InvalidOid;
static uint64 firing_stamp = 0;
static char *finishing_path = NULL;
static ExecutorRun_hook_type prev_executor_run_hook = NULL;
static ExecutorFinish_hook_type prev_executor_finish_hook = NULL;
static planner_hook_type prev_planner_hook = NULL;
static needs_fmgr_hook_type prev_needs_fmgr_hook = NULL;
static fmgr_hook_type prev_fmgr_hook = NULL;

PG_FUNCTION_INFO_V1(rowbranch_as_writer);
PG_FUNCTION_INFO_V1(rowbranch_merge);
PG_FUNCTION_INFO_V1(rowbranch_drop_branch);
PG_FUNCTION_INFO_V1(rowbranch_cascade);
PG_FUNCTION_INFO_V1(rowbranch_postpone_check);
PG_FUNCTION_INFO_V1(rowbranch_writing_role);
PG_FUNCTION_INFO_V1(rowbranch_run_code_as);
PG_FUNCTION_INFO_V1(rowbranch_note_write);
PG_FUNCTION_INFO_V1(rowbranch_least_seq);

static Datum call_as_writer(FunctionCallInfo fcinfo, const char *body, Oid rettype);
static PlannedStmt *refuse_storage_rules(Query *parse, const char *query_string, int cursorOptions,
										 ParamListInfo boundParams);
static bool is_rule_action(Query *query);
static bool reads_others_storage(Node *node, void *context);
static WriterScope *push_scope(List *storage, bool is_callers);
static List *storage_of(Oid data);
static List *enabled_storage(void);
static List *open_scope_indexes(void);
static List *open_indexes_as_writer(WriterScope *scope, Oid relid);
static bool is_index_code_loaded(Relation index);
static void close_indexes(List *opened);
static void run_as_writer(QueryDesc *queryDesc, ScanDirection direction, uint64 count);
static void finish_as_writer(QueryDesc *queryDesc);
static void finish_write(QueryDesc *queryDesc, FiringWrite *write);
static void store_parts(QueryDesc *queryDesc);
static void check_postponed(FiringWrite *write);
static bool is_write(PlannedStmt *stmt);
static int	become_writer(WriterScope *scope, Oid *save_userid, int *save_sec);
static void next_run(QueryDesc *queryDesc, ScanDirection direction, uint64 count);
static void next_finish(QueryDesc *queryDesc);
static WriterScope *scope_of(PlannedStmt *stmt);
static FmgrInfo *body_of(FunctionCallInfo fcinfo, const char *name, int nargs, Oid rettype);
static void writer_xact_callback(XactEvent event, void *arg);
static void writer_subxact_callback(SubXactEvent event, SubTransactionId mySubid,
									SubTransactionId parentSubid, void *arg);
static bool needs_code_hook(Oid function);
static void code_hook(FmgrHookEventType event, FmgrInfo *flinfo, Datum *private);
static void enter_code(Oid function, Datum *call);
static void leave_code(Datum *call);
static void restore_search_path(char *search_path);
static void check_execute(Oid function, Oid role);
static bool is_trigger_function(Oid function);
static char *search_path_outside(Oid function);
static bool sets_search_path(Oid function);
static CodeKind code_kind(Oid function);
static CodeFrame *rights_frame(void);
static bool should_run_as_writer(CodeFrame *frame);
static WriterScope *latest_scope(void);
static Oid	latest_writer(void);
static CodeFrame *push_frame(CodeKind kind, Datum *call);
static void pop_frame(Datum *call);
static void list_in_setting(Oid data, const char *kind, bool is_kept, const char *item, const char *separator);
static void set_write_setting(Oid data, const char *kind, const char *value);

void
rowbranch_writer_init(void)
{
	prev_executor_run_hook = ExecutorRun_hook;
	ExecutorRun_hook = run_as_writer;
	prev_executor_finish_hook = ExecutorFinish_hook;
	ExecutorFinish_hook = finish_as_writer;
	prev_planner_hook = planner_hook;
	planner_hook = refuse_storage_rules;
	prev_needs_fmgr_hook = needs_fmgr_hook;
	needs_fmgr_hook = needs_code_hook;
	prev_fmgr_hook = fmgr_hook;
	fmgr_hook = code_hook;
	RegisterXactCallback(writer_xact_callback, NULL);
	RegisterSubXactCallback(writer_subxact_callback, NULL);
}

void
rowbranch_table_code_begin(Oid role)
{
	CodeFrame  *frame = push_frame(CODE_EXTENSION, NULL);

	frame->definer = rowbranch_extension_owner();
	frame->role = role;
}

void
rowbranch_caller_code_begin(Oid caller)
{
	rowbranch_table_code_begin(caller);
	frames->is_callers = true;
}

void
rowbranch_table_code_end(void)
{
	pop_frame(NULL);
}

WriterScope *
rowbranch_writer_enter(Oid data)
{
	return push_scope(storage_of(data), false);
}

WriterScope *
rowbranch_caller_enter(Oid data)
{
	return push_scope(OidIsValid(data) ? list_make1_oid(data) : NIL, true);
}

void
rowbranch_writer_leave(WriterScope *scope)
{
	WriterScope **link = &scopes;

	while (*link != NULL && *link != scope)
		link = &(*link)->next;
	if (*link == NULL)
		return;
	*link = scope->next;
	list_free(scope->storage);
	pfree(scope->search_path);
	pfree(scope);
}

Datum
rowbranch_merge(PG_FUNCTION_ARGS)
{
	return call_as_writer(fcinfo, "merge_body", INT8OID);
}

Datum
rowbranch_drop_branch(PG_FUNCTION_ARGS)
{
	return call_as_writer(fcinfo, "drop_branch_body", VOIDOID);
}

Datum
rowbranch_as_writer(PG_FUNCTION_ARGS)
{
	TriggerData *trigdata = (TriggerData *) fcinfo->context;
	LOCAL_FCINFO(call, 0);
	WriterScope *scope;
	Datum		result;

	if (!CALLED_AS_TRIGGER(fcinfo) || trigdata->tg_trigger->tgnargs != 1)
		elog(ERROR, "rowbranch.as_writer must be a trigger naming one function of schema rowbranch");
	InitFunctionCallInfoData(*call, body_of(fcinfo, trigdata->tg_trigger->tgargs[0], 0, TRIGGEROID), 0, InvalidOid,
							 (Node *) trigdata, NULL);
	scope = rowbranch_writer_enter(RelationGetRelid(trigdata->tg_relation));
	PG_TRY();
	{
		result = FunctionCallInvoke(call);
	}
	PG_FINALLY();
	{
		rowbranch_writer_leave(scope);
	}
	PG_END_TRY();
	fcinfo->isnull = call->isnull;
	return result;
}

Datum
rowbranch_note_write(PG_FUNCTION_ARGS)
{
	Oid			data = PG_GETARG_OID(0);
	bool		is_upsert = PG_GETARG_BOOL(1);
	bool		is_checked = PG_GETARG_BOOL(2);
	char	   *skips = PG_ARGISNULL(3) ? NULL : text_to_cstring(PG_GETARG_TEXT_PP(3));
	bool		is_assigned = PG_GETARG_BOOL(4);
	char	   *statement = PG_ARGISNULL(5) ? NULL : psprintf(INT64_FORMAT, PG_GETARG_INT64(5));
	int64		drawn = rowbranch_draw_counter(get_relname_relid("write_seq", get_namespace_oid("rowbranch", false)));
	char	   *seq = psprintf(INT64_FORMAT, drawn);
	char	   *noted = GetConfigOptionByName(psprintf("rowbranch.statement_%u", data), NULL, true);
	bool		is_kept = statement != NULL && noted != NULL && strcmp(noted, statement) == 0;

	if (!is_kept)
	{
		set_write_setting(data, "statement", statement != NULL ? statement : "");
		set_write_setting(data, "assigned", "");
	}
	if (is_assigned)
		list_in_setting(data, "assigned", true, seq, " ");
	list_in_setting(data, "write", is_kept, seq, " ");
	if (is_upsert || !is_kept)
		list_in_setting(data, "upsert", is_kept, is_upsert ? seq : NULL, " ");
	if (is_upsert || is_checked || !is_kept)
		list_in_setting(data, "checked", is_kept, is_upsert || is_checked ? seq : NULL, " ");
	if (skips != NULL || !is_kept)
		list_in_setting(data, "skip", is_kept, skips != NULL ? psprintf("%s %s", seq, skips) : NULL, ",");
	PG_RETURN_INT64(drawn);
}

Datum
rowbranch_least_seq(PG_FUNCTION_ARGS)
{
	Datum	   *seqs;
	bool	   *nulls;
	int			count;
	bool		is_found = false;
	int64		least = 0;

	deconstruct_array(PG_GETARG_ARRAYTYPE_P(0), INT8OID, sizeof(int64), FLOAT8PASSBYVAL, TYPALIGN_DOUBLE, &seqs, &nulls, &count);
	for (int i = 0; i < count; i++)
	{
		if (nulls[i] || (is_found && DatumGetInt64(seqs[i]) >= least))
			continue;
		least = DatumGetInt64(seqs[i]);
		is_found = true;
	}
	if (!is_found)
		PG_RETURN_NULL();
	PG_RETURN_INT64(least);
}

Datum
rowbranch_cascade(PG_FUNCTION_ARGS)
{
	Oid			view = PG_GETARG_OID(0);
	char	   *query = text_to_cstring(PG_GETARG_TEXT_PP(1));
	Oid			argtypes[1] = {TEXTARRAYOID};
	Datum		values[1] = {PG_GETARG_DATUM(2)};
	HeapTuple	tuple = SearchSysCache1(RELOID, ObjectIdGetDatum(view));
	QueryDesc  *outer_cascaded = cascaded_query;
	Oid			owner;
	Oid			save_userid;
	int			save_sec;
	int			save_nestlevel;

	if (!HeapTupleIsValid(tuple))
		elog(ERROR, "cache lookup failed for relation %u", view);
	owner = ((Form_pg_class) GETSTRUCT(tuple))->relowner;
	ReleaseSysCache(tuple);
	GetUserIdAndSecContext(&save_userid, &save_sec);
	save_nestlevel = NewGUCNestLevel();
	if (finishing_path != NULL)
		(void) set_config_option("search_path", finishing_path, PGC_USERSET, PGC_S_SESSION,
								 GUC_ACTION_SAVE, true, 0, false);
	SetUserIdAndSecContext(owner, save_sec | SECURITY_LOCAL_USERID_CHANGE | SECURITY_NOFORCE_RLS);
	SPI_connect();
	is_cascade_starting = true;
	PG_TRY();
	{
		if (SPI_execute_with_args(query, 1, argtypes, values, NULL, false, 0) < 0)
			elog(ERROR, "cascaded write on \"%s\" failed", get_rel_name(view));
	}
	PG_FINALLY();
	{
		is_cascade_starting = false;
		cascaded_query = outer_cascaded;
	}
	PG_END_TRY();
	SPI_finish();
	AtEOXact_GUC(false, save_nestlevel);
	SetUserIdAndSecContext(save_userid, save_sec);
	PG_RETURN_VOID();
}

Datum
rowbranch_postpone_check(PG_FUNCTION_ARGS)
{
	bool		is_unfinished = PG_GETARG_BOOL(4);
	FiringWrite *write = firing;
	PostponedCheck *check;
	MemoryContext oldcxt;

	if (write == NULL || (!is_unfinished && !write->is_cascaded))
		PG_RETURN_BOOL(false);
	while (write != NULL && write->is_cascaded)
		write = write->outer;
	if (write == NULL)
		PG_RETURN_BOOL(false);
	oldcxt = MemoryContextSwitchTo(TopTransactionContext);
	check = palloc(sizeof(PostponedCheck));
	check->child = PG_GETARG_OID(0);
	check->key = *PG_GETARG_NAME(1);
	check->branch = PG_GETARG_INT32(2);
	check->is_deferrable = PG_GETARG_BOOL(3);
	check->vals = PG_GETARG_ARRAYTYPE_P_COPY(5);
	check->writer = latest_writer();
	if (!OidIsValid(check->writer))
		check->writer = GetUserId();
	write->postponed = lappend(write->postponed, check);
	MemoryContextSwitchTo(oldcxt);
	PG_RETURN_BOOL(true);
}

Datum
rowbranch_writing_role(PG_FUNCTION_ARGS)
{
	PG_RETURN_OID(rowbranch_writing_role_oid());
}

Oid
rowbranch_writing_role_oid(void)
{
	Oid			role = latest_writer();

	return OidIsValid(role) ? role : GetUserId();
}

Oid
rowbranch_code_role(void)
{
	CodeFrame  *frame = rights_frame();

	return should_run_as_writer(frame) ? frame->role : GetUserId();
}

Datum
rowbranch_run_code_as(PG_FUNCTION_ARGS)
{
	CodeFrame  *frame = rights_frame();

	if (frame != NULL && frame->kind == CODE_EXTENSION && frame->definer == GetUserId())
		frame->role = PG_GETARG_OID(0);
	PG_RETURN_VOID();
}

static Datum
call_as_writer(FunctionCallInfo fcinfo, const char *body, Oid rettype)
{
	LOCAL_FCINFO(call, 1);
	WriterScope *scope;
	Datum		result;

	InitFunctionCallInfoData(*call, body_of(fcinfo, body, 1, rettype), 1, PG_GET_COLLATION(), NULL, NULL);
	call->args[0] = fcinfo->args[0];
	scope = rowbranch_writer_enter(InvalidOid);
	PG_TRY();
	{
		result = FunctionCallInvoke(call);
	}
	PG_FINALLY();
	{
		rowbranch_writer_leave(scope);
	}
	PG_END_TRY();
	fcinfo->isnull = call->isnull;
	return result;
}

static PlannedStmt *
refuse_storage_rules(Query *parse, const char *query_string, int cursorOptions, ParamListInfo boundParams)
{
	ListCell   *cell;
	bool		refused = is_rule_action(parse) && reads_others_storage((Node *) parse, NULL);
	List	   *opened;
	PlannedStmt *plan;

	foreach(cell, parse->cteList)
	{
		Query	   *cte = (Query *) ((CommonTableExpr *) lfirst(cell))->ctequery;

		refused = refused || (is_rule_action(cte) && reads_others_storage((Node *) cte, NULL));
	}
	if (refused)
		ereport(ERROR,
				(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
				 errmsg("rules on the storage of a branched table are not supported"),
				 errdetail("A rule on a table of schema rowbranch runs only for the role that owns that table.")));
	opened = open_scope_indexes();
	if (prev_planner_hook)
		plan = prev_planner_hook(parse, query_string, cursorOptions, boundParams);
	else
		plan = standard_planner(parse, query_string, cursorOptions, boundParams);
	close_indexes(opened);
	return plan;
}

static bool
is_rule_action(Query *query)
{
	return query->querySource == QSRC_INSTEAD_RULE || query->querySource == QSRC_QUAL_INSTEAD_RULE ||
		query->querySource == QSRC_NON_INSTEAD_RULE;
}

static bool
reads_others_storage(Node *node, void *context)
{
	Oid			schema = get_namespace_oid("rowbranch", true);
	ListCell   *cell;

	if (node == NULL)
		return false;
	if (!IsA(node, Query))
		return expression_tree_walker(node, reads_others_storage, context);
	foreach(cell, ((Query *) node)->rtable)
	{
		RangeTblEntry *rte = lfirst(cell);
		HeapTuple	tuple;
		Oid			owner;

		if (rte->rtekind != RTE_RELATION || get_rel_namespace(rte->relid) != schema)
			continue;
		tuple = SearchSysCache1(RELOID, ObjectIdGetDatum(rte->relid));
		if (!HeapTupleIsValid(tuple))
			elog(ERROR, "cache lookup failed for relation %u", rte->relid);
		owner = ((Form_pg_class) GETSTRUCT(tuple))->relowner;
		ReleaseSysCache(tuple);
		if (owner != GetUserId())
			return true;
	}
	return query_tree_walker((Query *) node, reads_others_storage, context, 0);
}

static WriterScope *
push_scope(List *storage, bool is_callers)
{
	MemoryContext oldcxt = MemoryContextSwitchTo(TopTransactionContext);
	WriterScope *scope = palloc(sizeof(WriterScope));

	scope->writer = GetUserId();
	scope->is_callers = is_callers;
	scope->search_path = pstrdup(namespace_search_path);
	scope->subxid = GetCurrentSubTransactionId();
	scope->stamp = ++code_clock;
	scope->storage = list_copy(storage);
	scope->next = scopes;
	scopes = scope;
	MemoryContextSwitchTo(oldcxt);
	list_free(storage);
	return scope;
}

static List *
storage_of(Oid data)
{
	return OidIsValid(data) ? list_make2_oid(data, base_of(data)) : enabled_storage();
}

static List *
enabled_storage(void)
{
	Relation	enabled = table_open(get_relname_relid("enabled", get_namespace_oid("rowbranch", false)), AccessShareLock);
	AttrNumber	data_rel = get_attnum(RelationGetRelid(enabled), "data_rel");
	AttrNumber	base_rel = get_attnum(RelationGetRelid(enabled), "base_rel");
	Snapshot	snapshot = RegisterSnapshot(GetLatestSnapshot());
	SysScanDesc scan = systable_beginscan(enabled, InvalidOid, false, snapshot, 0, NULL);
	List	   *storage = NIL;
	HeapTuple	tuple;
	bool		isnull;

	while (HeapTupleIsValid(tuple = systable_getnext(scan)))
	{
		storage = lappend_oid(storage, DatumGetObjectId(heap_getattr(tuple, data_rel, RelationGetDescr(enabled), &isnull)));
		storage = lappend_oid(storage, DatumGetObjectId(heap_getattr(tuple, base_rel, RelationGetDescr(enabled), &isnull)));
	}
	systable_endscan(scan);
	UnregisterSnapshot(snapshot);
	table_close(enabled, NoLock);
	return storage;
}

static List *
open_scope_indexes(void)
{
	List	   *opened = NIL;
	List	   *seen = NIL;

	for (WriterScope *scope = scopes; scope != NULL; scope = scope->next)
	{
		ListCell   *cell;

		if (scope->is_callers)
			continue;
		foreach(cell, scope->storage)
		{
			if (list_member_oid(seen, lfirst_oid(cell)))
				continue;
			seen = lappend_oid(seen, lfirst_oid(cell));
			if (scope->writer != GetUserId())
				opened = list_concat(opened, open_indexes_as_writer(scope, lfirst_oid(cell)));
		}
	}
	list_free(seen);
	return opened;
}

static List *
open_indexes_as_writer(WriterScope *scope, Oid relid)
{
	List	   *opened = NIL;
	bool		is_loaded = true;
	Relation	table;
	ListCell   *cell;
	Oid			save_userid;
	int			save_sec;
	int			save_nestlevel;

	table = table_open(relid, AccessShareLock);
	foreach(cell, RelationGetIndexList(table))
	{
		Relation	index = index_open(lfirst_oid(cell), AccessShareLock);

		opened = lappend(opened, index);
		is_loaded = is_loaded && is_index_code_loaded(index);
	}
	table_close(table, NoLock);
	if (is_loaded)
		return opened;
	save_nestlevel = become_writer(scope, &save_userid, &save_sec);
	foreach(cell, opened)
	{
		(void) RelationGetIndexExpressions(lfirst(cell));
		(void) RelationGetIndexPredicate(lfirst(cell));
	}
	AtEOXact_GUC(false, save_nestlevel);
	SetUserIdAndSecContext(save_userid, save_sec);
	return opened;
}

static bool
is_index_code_loaded(Relation index)
{
	return (index->rd_indexprs != NIL || heap_attisnull(index->rd_indextuple, Anum_pg_index_indexprs, NULL)) &&
		(index->rd_indpred != NIL || heap_attisnull(index->rd_indextuple, Anum_pg_index_indpred, NULL));
}

static void
close_indexes(List *opened)
{
	ListCell   *cell;

	foreach(cell, opened)
		index_close(lfirst(cell), NoLock);
	list_free(opened);
}

static void
run_as_writer(QueryDesc *queryDesc, ScanDirection direction, uint64 count)
{
	WriterScope *scope = scope_of(queryDesc->plannedstmt);
	Oid			save_userid;
	int			save_sec;
	int			save_nestlevel;

	if (is_cascade_starting && is_write(queryDesc->plannedstmt))
	{
		is_cascade_starting = false;
		cascaded_query = queryDesc;
	}
	if (scope == NULL)
	{
		next_run(queryDesc, direction, count);
		return;
	}
	save_nestlevel = become_writer(scope, &save_userid, &save_sec);
	next_run(queryDesc, direction, count);
	AtEOXact_GUC(false, save_nestlevel);
	SetUserIdAndSecContext(save_userid, save_sec);
}

static void
finish_as_writer(QueryDesc *queryDesc)
{
	WriterScope *scope = scope_of(queryDesc->plannedstmt);
	char	   *outer_path = finishing_path;
	Oid			outer_role = firing_role;
	uint64		outer_stamp = firing_stamp;
	FiringWrite *outer_write = firing;
	FiringWrite write = {.is_cascaded = queryDesc == cascaded_query, .postponed = NIL, .outer = firing};
	Oid			save_userid;
	int			save_sec;
	int			save_nestlevel;

	if (!is_write(queryDesc->plannedstmt))
	{
		next_finish(queryDesc);
		return;
	}
	finishing_path = pstrdup(namespace_search_path);
	firing = &write;
	PG_TRY();
	{
		if (scope == NULL)
			finish_write(queryDesc, &write);
		else
		{
			save_nestlevel = become_writer(scope, &save_userid, &save_sec);
			finish_write(queryDesc, &write);
			AtEOXact_GUC(false, save_nestlevel);
			SetUserIdAndSecContext(save_userid, save_sec);
		}
	}
	PG_FINALLY();
	{
		finishing_path = outer_path;
		firing_role = outer_role;
		firing_stamp = outer_stamp;
		firing = outer_write;
	}
	PG_END_TRY();
}

static void
finish_write(QueryDesc *queryDesc, FiringWrite *write)
{
	firing_role = GetUserId();
	firing_stamp = ++code_clock;
	if (list_length(queryDesc->plannedstmt->resultRelations) > 1)
		store_parts(queryDesc);
	next_finish(queryDesc);
	if (write->postponed != NIL)
		check_postponed(write);
}

static void
store_parts(QueryDesc *queryDesc)
{
	EState	   *estate = queryDesc->estate;
	MemoryContext oldcxt = MemoryContextSwitchTo(estate->es_query_cxt);

	if (queryDesc->totaltime)
		InstrStartNode(queryDesc->totaltime);
	estate->es_direction = ForwardScanDirection;
	foreach_ptr(PlanState, part, estate->es_auxmodifytables)
	{
		TupleTableSlot *returned;

		do
		{
			ResetPerTupleExprContext(estate);
			returned = ExecProcNode(part);
		} while (!TupIsNull(returned));
	}
	rowbranch_store_pending(estate->es_query_cxt);
	if (queryDesc->totaltime)
		InstrStopNode(queryDesc->totaltime, 0);
	MemoryContextSwitchTo(oldcxt);
}

static void
check_postponed(FiringWrite *write)
{
	Oid			argtypes[6] = {OIDOID, NAMEOID, INT4OID, BOOLOID, TEXTARRAYOID, OIDOID};
	Oid			function = GetSysCacheOid3(PROCNAMEARGSNSP, Anum_pg_proc_oid, CStringGetDatum("check_postponed"),
										   PointerGetDatum(buildoidvector(argtypes, lengthof(argtypes))),
										   ObjectIdGetDatum(get_namespace_oid("rowbranch", false)));
	List	   *checks = write->postponed;
	ListCell   *cell;

	if (!OidIsValid(function))
		elog(ERROR, "function rowbranch.check_postponed does not exist");
	write->postponed = NIL;
	foreach(cell, checks)
	{
		PostponedCheck *check = lfirst(cell);

		OidFunctionCall6(function, ObjectIdGetDatum(check->child), NameGetDatum(&check->key), Int32GetDatum(check->branch),
						 BoolGetDatum(check->is_deferrable), PointerGetDatum(check->vals), ObjectIdGetDatum(check->writer));
		pfree(check->vals);
	}
	list_free_deep(checks);
}

static bool
is_write(PlannedStmt *stmt)
{
	return stmt != NULL && stmt->resultRelations != NIL;
}

static int
become_writer(WriterScope *scope, Oid *save_userid, int *save_sec)
{
	int			save_nestlevel;

	GetUserIdAndSecContext(save_userid, save_sec);
	save_nestlevel = NewGUCNestLevel();
	(void) set_config_option("search_path", scope->search_path, PGC_USERSET, PGC_S_SESSION,
							 GUC_ACTION_SAVE, true, 0, false);
	SetUserIdAndSecContext(scope->writer, *save_sec | SECURITY_LOCAL_USERID_CHANGE);
	return save_nestlevel;
}

static void
next_run(QueryDesc *queryDesc, ScanDirection direction, uint64 count)
{
	if (prev_executor_run_hook)
		prev_executor_run_hook(queryDesc, direction, count);
	else
		standard_ExecutorRun(queryDesc, direction, count);
}

static void
next_finish(QueryDesc *queryDesc)
{
	if (prev_executor_finish_hook)
		prev_executor_finish_hook(queryDesc);
	else
		standard_ExecutorFinish(queryDesc);
}

static WriterScope *
scope_of(PlannedStmt *stmt)
{
	ListCell   *cell;

	if (scopes == NULL || stmt == NULL || stmt->resultRelations == NIL)
		return NULL;
	for (WriterScope *scope = scopes; scope != NULL; scope = scope->next)
		foreach(cell, stmt->resultRelations)
		{
			Oid			relid = rt_fetch(lfirst_int(cell), stmt->rtable)->relid;

			if (list_member_oid(scope->storage, relid))
				return rowbranch_is_rewritten(stmt) ? NULL : scope;
		}
	return NULL;
}

static FmgrInfo *
body_of(FunctionCallInfo fcinfo, const char *name, int nargs, Oid rettype)
{
	FmgrInfo   *body = fcinfo->flinfo->fn_extra;
	Oid			argtypes[1] = {TEXTOID};
	Oid			function;

	if (body != NULL)
		return body;
	function = GetSysCacheOid3(PROCNAMEARGSNSP, Anum_pg_proc_oid, CStringGetDatum(name),
							   PointerGetDatum(buildoidvector(argtypes, nargs)),
							   ObjectIdGetDatum(get_namespace_oid("rowbranch", false)));
	if (!OidIsValid(function) || get_func_rettype(function) != rettype)
		elog(ERROR, "function rowbranch.%s does not exist", name);
	body = MemoryContextAlloc(fcinfo->flinfo->fn_mcxt, sizeof(FmgrInfo));
	fmgr_info_cxt(function, body, fcinfo->flinfo->fn_mcxt);
	fcinfo->flinfo->fn_extra = body;
	return body;
}

static void
writer_xact_callback(XactEvent event, void *arg)
{
	if (event == XACT_EVENT_COMMIT || event == XACT_EVENT_ABORT ||
		event == XACT_EVENT_PARALLEL_COMMIT || event == XACT_EVENT_PARALLEL_ABORT ||
		event == XACT_EVENT_PREPARE)
	{
		scopes = NULL;
		frames = NULL;
		firing_role = InvalidOid;
		firing_stamp = 0;
	}
}

static void
writer_subxact_callback(SubXactEvent event, SubTransactionId mySubid,
						SubTransactionId parentSubid, void *arg)
{
	if (event != SUBXACT_EVENT_ABORT_SUB)
		return;
	while (scopes != NULL && scopes->subxid >= mySubid)
		scopes = scopes->next;
}

static bool
needs_code_hook(Oid function)
{
	CodeKind	kind;

	if (prev_needs_fmgr_hook && prev_needs_fmgr_hook(function))
		return true;
	if (frames == NULL)
		return false;
	kind = code_kind(function);
	if (kind == CODE_TABLE)
		return should_run_as_writer(rights_frame());
	return kind != CODE_TRANSPARENT;
}

static void
code_hook(FmgrHookEventType event, FmgrInfo *flinfo, Datum *private)
{
	if (prev_fmgr_hook)
		prev_fmgr_hook(event, flinfo, private);
	if (event == FHET_START)
		enter_code(flinfo->fn_oid, private);
	else if (event == FHET_END)
		leave_code(private);
	else
		pop_frame(private);
}

static void
enter_code(Oid function, Datum *call)
{
	CodeKind	kind = code_kind(function);
	bool		is_users = kind == CODE_TABLE || kind == CODE_OWN_RIGHTS;
	CodeFrame  *rights = rights_frame();
	bool		is_switched = kind == CODE_TABLE && should_run_as_writer(rights);
	Oid			role = is_switched ? rights->role : InvalidOid;
	CodeFrame  *frame;

	if (is_users && rights != NULL && rights->is_callers && !is_trigger_function(function))
		check_execute(function, rights->role);
	frame = push_frame(kind, call);
	frame->definer = GetUserId();
	if (kind == CODE_EXTENSION)
	{
		frame->role = latest_writer();
		frame->is_callers = latest_scope() != NULL && latest_scope()->is_callers;
	}
	if (is_users && rights != NULL && rights->kind == CODE_EXTENSION)
		frame->search_path = search_path_outside(function);
	if (!is_switched)
		return;
	frame->is_switched = true;
	GetUserIdAndSecContext(&frame->save_userid, &frame->save_sec);
	SetUserIdAndSecContext(role, frame->save_sec | SECURITY_LOCAL_USERID_CHANGE);
}

static void
leave_code(Datum *call)
{
	char	   *search_path = NULL;

	if (frames != NULL && frames->call == call)
	{
		if (frames->is_switched)
			SetUserIdAndSecContext(frames->save_userid, frames->save_sec);
		search_path = frames->search_path;
		frames->search_path = NULL;
	}
	pop_frame(call);
	if (search_path != NULL)
		restore_search_path(search_path);
}

static void
restore_search_path(char *search_path)
{
	CodeFrame  *rights = rights_frame();

	if (rights != NULL && rights->definer == GetUserId() && strcmp(search_path, namespace_search_path) != 0)
		(void) set_config_option("search_path", search_path, PGC_USERSET, PGC_S_SESSION, GUC_ACTION_LOCAL, true, 0, false);
	pfree(search_path);
}

static void
check_execute(Oid function, Oid role)
{
	AclResult	aclresult = object_aclcheck(ProcedureRelationId, function, role, ACL_EXECUTE);

	if (aclresult != ACLCHECK_OK)
		aclcheck_error(aclresult, OBJECT_FUNCTION, get_func_name(function));
}

static bool
is_trigger_function(Oid function)
{
	Oid			rettype = get_func_rettype(function);

	return rettype == TRIGGEROID || rettype == EVENT_TRIGGEROID;
}

static char *
search_path_outside(Oid function)
{
	char	   *search_path = namespace_search_path;

	if (sets_search_path(function))
		search_path = find_option("search_path", false, false, ERROR)->stack->prior.val.stringval;
	return MemoryContextStrdup(TopTransactionContext, search_path);
}

static bool
sets_search_path(Oid function)
{
	HeapTuple	tuple = SearchSysCache1(PROCOID, ObjectIdGetDatum(function));
	bool		isnull;
	Datum		settings;
	List	   *names = NIL;
	List	   *values;
	ListCell   *cell;
	bool		sets = false;

	if (!HeapTupleIsValid(tuple))
		elog(ERROR, "cache lookup failed for function %u", function);
	settings = SysCacheGetAttr(PROCOID, tuple, Anum_pg_proc_proconfig, &isnull);
	if (!isnull)
		TransformGUCArray(DatumGetArrayTypeP(settings), &names, &values);
	ReleaseSysCache(tuple);
	foreach(cell, names)
		sets = sets || strcmp(lfirst(cell), "search_path") == 0;
	return sets;
}

static CodeKind
code_kind(Oid function)
{
	HeapTuple	tuple = SearchSysCache1(PROCOID, ObjectIdGetDatum(function));
	Form_pg_proc proc;
	CodeKind	kind;

	if (!HeapTupleIsValid(tuple))
		elog(ERROR, "cache lookup failed for function %u", function);
	proc = (Form_pg_proc) GETSTRUCT(tuple);
	if (proc->pronamespace == PG_CATALOG_NAMESPACE)
		kind = CODE_TRANSPARENT;
	else if (proc->pronamespace == get_namespace_oid("rowbranch", true))
		kind = proc->prosecdef ? CODE_EXTENSION : CODE_TRANSPARENT;
	else
		kind = proc->prosecdef ? CODE_OWN_RIGHTS : CODE_TABLE;
	ReleaseSysCache(tuple);
	return kind;
}

static CodeFrame *
rights_frame(void)
{
	CodeFrame  *frame = frames;

	while (frame != NULL && frame->kind == CODE_TRANSPARENT)
		frame = frame->next;
	return frame;
}

static bool
should_run_as_writer(CodeFrame *frame)
{
	return frame != NULL && frame->kind == CODE_EXTENSION && frame->definer == GetUserId() &&
		OidIsValid(frame->role) && frame->role != GetUserId();
}

static WriterScope *
latest_scope(void)
{
	return scopes != NULL && scopes->stamp > firing_stamp ? scopes : NULL;
}

static Oid
latest_writer(void)
{
	WriterScope *scope = latest_scope();

	return scope != NULL ? scope->writer : firing_role;
}

static CodeFrame *
push_frame(CodeKind kind, Datum *call)
{
	CodeFrame  *frame = MemoryContextAllocZero(TopTransactionContext, sizeof(CodeFrame));

	frame->kind = kind;
	frame->call = call;
	frame->next = frames;
	frames = frame;
	return frame;
}

static void
pop_frame(Datum *call)
{
	CodeFrame **link = &frames;
	CodeFrame  *frame;

	while (*link != NULL && (*link)->call != call)
		link = &(*link)->next;
	if (*link == NULL)
		return;
	frame = *link;
	*link = frame->next;
	if (frame->search_path != NULL)
		pfree(frame->search_path);
	pfree(frame);
}

static void
list_in_setting(Oid data, const char *kind, bool is_kept, const char *item, const char *separator)
{
	char	   *listed = is_kept ? GetConfigOptionByName(psprintf("rowbranch.%s_%u", kind, data), NULL, true) : NULL;
	StringInfoData value;

	initStringInfo(&value);
	if (listed != NULL)
		appendStringInfoString(&value, listed);
	if (item != NULL && value.len > 0)
		appendStringInfoString(&value, separator);
	if (item != NULL)
		appendStringInfoString(&value, item);
	set_write_setting(data, kind, value.data);
}

static void
set_write_setting(Oid data, const char *kind, const char *value)
{
	(void) set_config_option(psprintf("rowbranch.%s_%u", kind, data), value, superuser() ? PGC_SUSET : PGC_USERSET,
							 PGC_S_SESSION, GUC_ACTION_LOCAL, true, 0, false);
}
