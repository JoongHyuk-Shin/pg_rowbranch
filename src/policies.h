#ifndef ROWBRANCH_POLICIES_H
#define ROWBRANCH_POLICIES_H

#include "nodes/params.h"
#include "nodes/parsenodes.h"
#include "executor/tuptable.h"
#include "fmgr.h"
#include "utils/relcache.h"

typedef struct PolicyWrite
{
	Oid			view;
	Oid			data;
	CmdType		command;
	bool		is_merge;
	AclMode		required;
	Oid			check_as;
	OnConflictExpr *conflict;
	const char *proposed_cte;
	bool		is_stored_as_given;
} PolicyWrite;

extern void rowbranch_policy_write_begin(Query *query, Oid data, PolicyWrite *write);
extern void rowbranch_policy_write_end(Query *query, PolicyWrite *write);
extern void rowbranch_policy_upsert_end(Query *query, PolicyWrite *write);
extern bool rowbranch_policies_before_plan(Query *parse, ParamListInfo bound_params, List **inval_items);
extern Node *rowbranch_policy_utility(Node *stmt, bool *is_storage);

#endif
