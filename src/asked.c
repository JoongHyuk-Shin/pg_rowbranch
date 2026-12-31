#include "postgres.h"

#include "access/xact.h"
#include "catalog/pg_class.h"
#include "catalog/pg_proc.h"
#include "fmgr.h"
#include "miscadmin.h"
#include "tcop/utility.h"
#include "utils/fmgrprotos.h"
#include "utils/lsyscache.h"
#include "utils/memutils.h"
#include "utils/syscache.h"

#include "rowbranch.h"

typedef struct StandIn
{
	Oid			user;
	Oid			role;
	SubTransactionId noted_in;
} StandIn;

static fmgr_hook_type previous_fmgr_hook = NULL;
static ProcessUtility_hook_type previous_process_utility_hook = NULL;
static RowbranchAsked *innermost = NULL;
static RowbranchAsked *spare = NULL;
static List *stand_ins = NIL;

static void note_function_with_rights_of_its_own(FmgrHookEventType event, FmgrInfo *function, Datum *argument);
static void note_utility_that_fires_triggers(PlannedStmt *statement, const char *query_string, bool read_only_tree,
											 ProcessUtilityContext context, ParamListInfo params, QueryEnvironment *query_environment,
											 DestReceiver *dest, QueryCompletion *completion);
static List *roles_behind(const RowbranchAsked *asked);
static List *roles_that_write(const RowbranchAsked *asked);
static List *roles_noted_for(Oid user);
static RowbranchAsked *past_functions_that_lend_nothing(RowbranchAsked *asked);
static bool lends_the_rights_of_its_owner(Oid function_oid);
static void forget_stand_ins(XactEvent event, void *argument);
static void forget_stand_ins_of(SubXactEvent event, SubTransactionId ended, SubTransactionId parent, void *argument);

void
rowbranch_install_asking(void)
{
	previous_fmgr_hook = fmgr_hook;
	fmgr_hook = note_function_with_rights_of_its_own;
	previous_process_utility_hook = ProcessUtility_hook;
	ProcessUtility_hook = note_utility_that_fires_triggers;
	RegisterXactCallback(forget_stand_ins, NULL);
	RegisterSubXactCallback(forget_stand_ins_of, NULL);
}

void
rowbranch_begin_asking(RowbranchAsked *asked, RowbranchAskedKind kind, PlannedStmt *statement)
{
	asked->kind = kind;
	asked->statement = statement;
	asked->function_oid = InvalidOid;
	asked->is_inside_a_trigger = DatumGetInt32(DirectFunctionCall1(pg_trigger_depth, (Datum) 0)) > 0;
	asked->writers_by_rules = NIL;
	asked->outer = innermost;
	GetUserIdAndSecContext(&asked->user, &asked->security_context);
	innermost = asked;
}

void
rowbranch_end_asking(RowbranchAsked *asked)
{
	innermost = asked->outer;
}

static void
note_function_with_rights_of_its_own(FmgrHookEventType event, FmgrInfo *function, Datum *argument)
{
	RowbranchAsked *asked = event == FHET_START ? spare : innermost;

	if (previous_fmgr_hook)
		previous_fmgr_hook(event, function, argument);
	if (event == FHET_START)
	{
		if (asked == NULL)
			asked = MemoryContextAlloc(TopMemoryContext, sizeof(RowbranchAsked));
		else
			spare = asked->outer;
		rowbranch_begin_asking(asked, A_FUNCTION, NULL);
		asked->function_oid = function->fn_oid;
		return;
	}
	if (asked == NULL)
		return;
	rowbranch_end_asking(asked);
	asked->outer = spare;
	spare = asked;
}

static void
note_utility_that_fires_triggers(PlannedStmt *statement, const char *query_string, bool read_only_tree,
								 ProcessUtilityContext context, ParamListInfo params, QueryEnvironment *query_environment,
								 DestReceiver *dest, QueryCompletion *completion)
{
	Node	   *utility = statement->utilityStmt;
	bool		fires_what_waited = IsA(utility, ConstraintsSetStmt);
	RowbranchAsked asked;

	if (!fires_what_waited && !IsA(utility, CopyStmt) && !IsA(utility, TruncateStmt))
	{
		previous_process_utility_hook(statement, query_string, read_only_tree, context, params, query_environment, dest, completion);
		return;
	}
	rowbranch_begin_asking(&asked, fires_what_waited ? TRIGGERS_THAT_WAITED : A_STATEMENT, NULL);
	PG_TRY();
	{
		previous_process_utility_hook(statement, query_string, read_only_tree, context, params, query_environment, dest, completion);
	}
	PG_FINALLY();
	{
		rowbranch_end_asking(&asked);
	}
	PG_END_TRY();
}

List *
rowbranch_roles_asked(void)
{
	RowbranchAsked now;

	rowbranch_begin_asking(&now, A_STATEMENT, NULL);
	rowbranch_end_asking(&now);
	return roles_behind(&now);
}

List *
rowbranch_roles_asked_about_a_key_action(void)
{
	const RowbranchAsked *acting = past_functions_that_lend_nothing(innermost);

	return acting != NULL ? roles_that_write(acting) : rowbranch_roles_asked();
}

static List *
roles_behind(const RowbranchAsked *asked)
{
	const RowbranchAsked *outer = past_functions_that_lend_nothing(asked->outer);
	List	   *roles = NIL;

	if (asked->kind == A_FUNCTION)
		return list_make1_oid(asked->user);
	if (outer == NULL || outer->kind == TRIGGERS_THAT_WAITED)
		roles = asked->is_inside_a_trigger ? roles_noted_for(asked->user) : NIL;
	else if (asked->user == outer->user)
		roles = roles_behind(outer);
	else if ((asked->security_context & SECURITY_LOCAL_USERID_CHANGE) == 0)
		roles = NIL;
	else if ((asked->security_context & ~outer->security_context & SECURITY_RESTRICTED_OPERATION) == 0)
		roles = roles_that_write(outer);
	return list_append_unique_oid(roles, asked->user);
}

static List *
roles_that_write(const RowbranchAsked *asked)
{
	List	   *permissions = asked->statement != NULL ? asked->statement->permInfos : NIL;
	List	   *roles = NIL;

	foreach_node(RTEPermissionInfo, permission, permissions)
	{
		if ((permission->requiredPerms & RIGHTS_TO_WRITE) == 0 || get_rel_relkind(permission->relid) == RELKIND_VIEW || rowbranch_is_kept_by_the_extension(permission->relid))
			continue;
		roles = list_concat_unique_oid(roles, OidIsValid(permission->checkAsUser) ? list_make1_oid(permission->checkAsUser) : roles_behind(asked));
	}
	return list_concat_unique_oid(roles != NIL ? roles : roles_behind(asked), asked->writers_by_rules);
}

static List *
roles_noted_for(Oid user)
{
	List	   *roles = NIL;

	foreach_ptr(StandIn, stand_in, stand_ins)
	{
		if (stand_in->user == user)
			roles = lappend_oid(roles, stand_in->role);
	}
	return roles;
}

static RowbranchAsked *
past_functions_that_lend_nothing(RowbranchAsked *asked)
{
	while (asked != NULL && asked->kind == A_FUNCTION && !lends_the_rights_of_its_owner(asked->function_oid))
		asked = asked->outer;
	return asked;
}

static bool
lends_the_rights_of_its_owner(Oid function_oid)
{
	HeapTuple	function_tuple = SearchSysCache1(PROCOID, ObjectIdGetDatum(function_oid));
	bool		lends;

	if (!HeapTupleIsValid(function_tuple))
		return false;
	lends = ((Form_pg_proc) GETSTRUCT(function_tuple))->prosecdef;
	ReleaseSysCache(function_tuple);
	return lends;
}

void
rowbranch_note_who_is_asked(Oid role)
{
	const RowbranchAsked *acting = past_functions_that_lend_nothing(innermost);
	Oid			user = GetUserId();
	MemoryContext caller_context;
	StandIn    *stand_in;

	if (acting == NULL || acting->user == user || role == user || list_member_oid(roles_noted_for(user), role))
		return;
	caller_context = MemoryContextSwitchTo(TopTransactionContext);
	stand_in = palloc(sizeof(StandIn));
	*stand_in = (StandIn) {.user = user,.role = role,.noted_in = GetCurrentSubTransactionId()};
	stand_ins = lappend(stand_ins, stand_in);
	MemoryContextSwitchTo(caller_context);
}

void
rowbranch_note_who_writes_by_a_rule(PlannedStmt *statement)
{
	RowbranchAsked *acting = past_functions_that_lend_nothing(innermost);
	RowbranchAsked of_the_rule;
	List	   *writers;
	MemoryContext caller_context;

	if (acting == NULL)
		return;
	rowbranch_begin_asking(&of_the_rule, A_STATEMENT, statement);
	rowbranch_end_asking(&of_the_rule);
	writers = roles_that_write(&of_the_rule);
	caller_context = MemoryContextSwitchTo(TopTransactionContext);
	acting->writers_by_rules = list_concat_unique_oid(acting->writers_by_rules, writers);
	MemoryContextSwitchTo(caller_context);
}

static void
forget_stand_ins(XactEvent event, void *argument)
{
	if (event == XACT_EVENT_COMMIT || event == XACT_EVENT_ABORT || event == XACT_EVENT_PREPARE)
		stand_ins = NIL;
}

static void
forget_stand_ins_of(SubXactEvent event, SubTransactionId ended, SubTransactionId parent, void *argument)
{
	if (event != SUBXACT_EVENT_ABORT_SUB)
		return;
	foreach_ptr(StandIn, stand_in, stand_ins)
	{
		if (stand_in->noted_in >= ended)
			stand_ins = foreach_delete_current(stand_ins, stand_in);
	}
}
