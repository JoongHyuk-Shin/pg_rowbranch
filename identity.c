#include "postgres.h"

#include "access/genam.h"
#include "access/htup_details.h"
#include "access/table.h"
#include "access/xact.h"
#include "catalog/dependency.h"
#include "catalog/indexing.h"
#include "catalog/namespace.h"
#include "catalog/pg_attrdef.h"
#include "catalog/pg_attribute.h"
#include "catalog/pg_class.h"
#include "catalog/pg_depend.h"
#include "catalog/pg_namespace.h"
#include "catalog/pg_proc.h"
#include "catalog/pg_type_d.h"
#include "commands/defrem.h"
#include "commands/extension.h"
#include "commands/tablecmds.h"
#include "miscadmin.h"
#include "nodes/makefuncs.h"
#include "nodes/nodeFuncs.h"
#include "optimizer/optimizer.h"
#include "storage/lmgr.h"
#include "tcop/utility.h"
#include "utils/acl.h"
#include "utils/builtins.h"
#include "utils/fmgroids.h"
#include "utils/fmgrprotos.h"
#include "utils/lsyscache.h"
#include "utils/syscache.h"
#include "utils/varlena.h"

#include "alter.h"
#include "identity.h"
#include "upsert.h"

PG_FUNCTION_INFO_V1(rowbranch_serial_sequence);
PG_FUNCTION_INFO_V1(rowbranch_place_sequence);

typedef struct SerialSwap
{
	bool		looked_up;
	Oid			replacement;
} SerialSwap;

static bool is_identity_action(AlterTableCmd *cmd);
static void alter_identity(Oid view, Oid data, AlterTableCmd *cmd, PlannedStmt *pstmt, const char *queryString,
						   ParamListInfo params, QueryEnvironment *queryEnv);
static bool check_identity_column(Oid view, Oid data, AlterTableCmd *cmd);
pg_noreturn static void refuse_column(int sqlstate, const char *format, const char *column, Oid view);
static AlterTableCmd *storage_identity_cmd(Oid view, AlterTableCmd *cmd, char *generated);
static char *free_sequence_name(Oid view, const char *column, Oid schema);
static void drop_storage_default(Oid data, const char *column, PlannedStmt *pstmt, const char *queryString,
								 ParamListInfo params, QueryEnvironment *queryEnv);
static void alter_storage_as_owner(Oid data, AlterTableCmd *cmd, PlannedStmt *pstmt, const char *queryString,
								   ParamListInfo params, QueryEnvironment *queryEnv);
static bool swap_serial_sequence(Node *node, SerialSwap *swap);
static void swap_plan(Plan *plan, SerialSwap *swap);
static List *plan_expressions(Plan *plan);
static List *plan_children(Plan *plan);
static Oid	serial_sequence_function(void);
static void place_sequence(Oid seq, Oid schema, const char *name);
static List *identity_sequences(Oid data);
static DefElem *sequence_name_option(List *options);
static DefElem *owned_by_option(List *options);
static Oid	owned_sequence(Oid relid, AttrNumber attnum);

static Oid	identity_adding = InvalidOid;

bool
rowbranch_identity_alter(AlterTableStmt *stmt, PlannedStmt *pstmt, const char *queryString, ParamListInfo params,
						 QueryEnvironment *queryEnv, QueryCompletion *qc)
{
	bool		identity = false;
	bool		other = false;
	Oid			view;
	Oid			data;

	if (stmt->relation == NULL || stmt->objtype != OBJECT_TABLE)
		return false;
	foreach_node(AlterTableCmd, cmd, stmt->cmds)
	{
		if (is_identity_action(cmd))
			identity = true;
		else
			other = true;
	}
	if (!identity)
		return false;
	view = RangeVarGetRelid(stmt->relation, NoLock, true);
	if (!OidIsValid(view))
		return false;
	data = rowbranch_data_of(view);
	if (!OidIsValid(data))
		return false;
	if (other && !rowbranch_alter_splittable(stmt->cmds))
		rowbranch_refuse_mixed(view);
	if (other)
		return false;
	if (!object_ownercheck(RelationRelationId, view, GetUserId()))
		aclcheck_error(ACLCHECK_NOT_OWNER, OBJECT_TABLE, get_rel_name(view));
	PreventCommandIfReadOnly("ALTER TABLE");
	PreventCommandIfParallelMode("ALTER TABLE");
	PreventCommandDuringRecovery("ALTER TABLE");
	LockRelationOid(view, AccessExclusiveLock);
	foreach_node(AlterTableCmd, cmd, stmt->cmds)
	{
		alter_identity(view, data, cmd, pstmt, queryString, params, queryEnv);
		CommandCounterIncrement();
	}
	if (qc)
		SetQueryCompletion(qc, CMDTAG_ALTER_TABLE, 0);
	return true;
}

void
rowbranch_swap_serial_sequence(PlannedStmt *stmt)
{
	SerialSwap	swap = {false, InvalidOid};

	swap_plan(stmt->planTree, &swap);
	foreach_ptr(Plan, subplan, stmt->subplans)
		swap_plan(subplan, &swap);
}

PlannedStmt *
rowbranch_swap_call_arguments(PlannedStmt *pstmt)
{
	CallStmt   *call = copyObject(castNode(CallStmt, pstmt->utilityStmt));
	SerialSwap	swap = {false, InvalidOid};
	PlannedStmt *swapped;
	AclResult	aclresult = object_aclcheck(ProcedureRelationId, call->funcexpr->funcid, GetUserId(), ACL_EXECUTE);

	if (aclresult != ACLCHECK_OK)
		aclcheck_error(aclresult, OBJECT_PROCEDURE, get_func_name(call->funcexpr->funcid));
	call->funcexpr->args = (List *) expression_planner((Expr *) call->funcexpr->args);
	swap_serial_sequence((Node *) call->funcexpr->args, &swap);
	if (!OidIsValid(swap.replacement))
		return pstmt;
	swapped = palloc(sizeof(PlannedStmt));
	memcpy(swapped, pstmt, sizeof(PlannedStmt));
	swapped->utilityStmt = (Node *) call;
	return swapped;
}

Oid
rowbranch_schema_move_of(AlterObjectSchemaStmt *stmt)
{
	Oid			view;

	if (stmt->relation == NULL || (stmt->objectType != OBJECT_TABLE && stmt->objectType != OBJECT_VIEW))
		return InvalidOid;
	view = RangeVarGetRelid(stmt->relation, NoLock, true);
	if (!OidIsValid(view) || !OidIsValid(rowbranch_data_of(view)))
		return InvalidOid;
	return view;
}

void
rowbranch_schema_move_follow(Oid view)
{
	Oid			schema = get_rel_namespace(view);

	foreach_oid(seq, identity_sequences(rowbranch_data_of(view)))
		place_sequence(seq, schema, get_rel_name(seq));
}

Oid
rowbranch_identity_adding(Oid data)
{
	Oid			outer = identity_adding;

	identity_adding = data;
	return outer;
}

AlterSeqStmt *
rowbranch_identity_link_begin(AlterSeqStmt *stmt, List **placement)
{
	DefElem    *owned_by;
	List	   *column;
	Oid			seq;
	char		passing[NAMEDATALEN];
	AlterSeqStmt *linked;

	*placement = NIL;
	if (!OidIsValid(identity_adding) || !stmt->for_identity)
		return NULL;
	owned_by = owned_by_option(stmt->options);
	if (owned_by == NULL)
		return NULL;
	column = castNode(List, owned_by->arg);
	if (list_length(column) != 3 || strcmp(strVal(linitial(column)), "rowbranch") == 0 ||
		strcmp(strVal(lsecond(column)), get_rel_name(identity_adding)) != 0)
		return NULL;
	seq = RangeVarGetRelid(stmt->sequence, NoLock, false);
	*placement = list_make3(makeInteger((int) seq), makeInteger((int) get_rel_namespace(seq)), makeString(pstrdup(get_rel_name(seq))));
	snprintf(passing, sizeof(passing), "rowbranch_moving_%u", seq);
	place_sequence(seq, get_rel_namespace(identity_adding), passing);
	linked = copyObject(stmt);
	linked->sequence = makeRangeVar("rowbranch", pstrdup(passing), -1);
	owned_by_option(linked->options)->arg = (Node *) list_make3(makeString("rowbranch"), lsecond(column), lthird(column));
	return linked;
}

void
rowbranch_identity_link_end(List *placement)
{
	place_sequence((Oid) intVal(linitial(placement)), (Oid) intVal(lsecond(placement)), strVal(lthird(placement)));
}

AlterTableStmt *
rowbranch_identity_restore_begin(AlterTableStmt *stmt, List **placements)
{
	Oid			relid;
	AlterTableStmt *rewritten;

	*placements = NIL;
	if (stmt->relation == NULL || stmt->objtype != OBJECT_TABLE)
		return NULL;
	relid = RangeVarGetRelid(stmt->relation, NoLock, true);
	if (!OidIsValid(relid) || get_rel_namespace(relid) != get_namespace_oid("rowbranch", true))
		return NULL;
	rewritten = copyObject(stmt);
	foreach_node(AlterTableCmd, cmd, rewritten->cmds)
	{
		DefElem    *option;
		RangeVar   *named;
		Oid			schema;
		AclResult	aclresult;

		if (cmd->subtype != AT_AddIdentity)
			continue;
		option = sequence_name_option(castNode(Constraint, cmd->def)->options);
		if (option == NULL)
			continue;
		named = makeRangeVarFromNameList(castNode(List, option->arg));
		if (named->schemaname == NULL)
			continue;
		schema = LookupCreationNamespace(named->schemaname);
		if (schema == get_rel_namespace(relid))
			continue;
		aclresult = object_aclcheck(NamespaceRelationId, schema, GetUserId(), ACL_CREATE);
		if (aclresult != ACLCHECK_OK)
			aclcheck_error(aclresult, OBJECT_SCHEMA, named->schemaname);
		*placements = lappend(*placements, list_make3(makeString(pstrdup(cmd->name)), makeInteger((int) schema),
													  makeString(pstrdup(named->relname))));
		option->arg = (Node *) list_make2(makeString("rowbranch"),
										  makeString(free_sequence_name(relid, cmd->name, get_rel_namespace(relid))));
	}
	return *placements == NIL ? NULL : rewritten;
}

void
rowbranch_identity_restore_end(AlterTableStmt *stmt, List *placements)
{
	Oid			relid = RangeVarGetRelid(stmt->relation, NoLock, false);

	foreach_node(List, placement, placements)
	{
		AttrNumber	attnum = get_attnum(relid, strVal(linitial(placement)));

		place_sequence(owned_sequence(relid, attnum), (Oid) intVal(lsecond(placement)), strVal(lthird(placement)));
	}
}

Datum
rowbranch_place_sequence(PG_FUNCTION_ARGS)
{
	place_sequence(PG_GETARG_OID(0), PG_GETARG_OID(1), NameStr(*PG_GETARG_NAME(2)));
	PG_RETURN_VOID();
}

Datum
rowbranch_serial_sequence(PG_FUNCTION_ARGS)
{
	LOCAL_FCINFO(inner, 2);
	Datum		found;
	Oid			view;
	Oid			data;
	AttrNumber	attnum;
	Oid			seq;

	InitFunctionCallInfoData(*inner, NULL, 2, PG_GET_COLLATION(), NULL, NULL);
	inner->args[0] = fcinfo->args[0];
	inner->args[1] = fcinfo->args[1];
	found = pg_get_serial_sequence(inner);
	if (!inner->isnull)
		PG_RETURN_DATUM(found);
	view = RangeVarGetRelid(makeRangeVarFromNameList(textToQualifiedNameList(PG_GETARG_TEXT_PP(0))), NoLock, false);
	data = rowbranch_data_of(view);
	if (!OidIsValid(data))
		PG_RETURN_NULL();
	attnum = get_attnum(data, text_to_cstring(PG_GETARG_TEXT_PP(1)));
	seq = attnum > 0 ? owned_sequence(data, attnum) : InvalidOid;
	if (!OidIsValid(seq))
		PG_RETURN_NULL();
	PG_RETURN_TEXT_P(cstring_to_text(quote_qualified_identifier(get_namespace_name(get_rel_namespace(seq)), get_rel_name(seq))));
}

static bool
is_identity_action(AlterTableCmd *cmd)
{
	return cmd->subtype == AT_AddIdentity || cmd->subtype == AT_SetIdentity || cmd->subtype == AT_DropIdentity;
}

static void
alter_identity(Oid view, Oid data, AlterTableCmd *cmd, PlannedStmt *pstmt, const char *queryString,
			   ParamListInfo params, QueryEnvironment *queryEnv)
{
	char		generated = '\0';
	AlterTableCmd *storage;

	if (!check_identity_column(view, data, cmd))
		return;
	storage = storage_identity_cmd(view, cmd, &generated);
	if (cmd->subtype == AT_DropIdentity)
		rowbranch_identity_changed(view, cmd->name, "drop", generated);
	if (cmd->subtype == AT_AddIdentity)
		drop_storage_default(data, cmd->name, pstmt, queryString, params, queryEnv);
	alter_storage_as_owner(data, storage, pstmt, queryString, params, queryEnv);
	if (cmd->subtype == AT_AddIdentity)
	{
		Oid			seq = owned_sequence(data, get_attnum(data, cmd->name));

		place_sequence(seq, get_rel_namespace(view), get_rel_name(seq));
	}
	if (cmd->subtype != AT_DropIdentity)
		rowbranch_identity_changed(view, cmd->name, cmd->subtype == AT_AddIdentity ? "add" : "set", generated);
}

static bool
check_identity_column(Oid view, Oid data, AlterTableCmd *cmd)
{
	AttrNumber	attnum = get_attnum(view, cmd->name);
	HeapTuple	tuple;
	Form_pg_attribute stored;
	bool		is_identity;
	bool		is_not_null;

	if (attnum <= 0)
		refuse_column(ERRCODE_UNDEFINED_COLUMN, "column \"%s\" of relation \"%s\" does not exist", cmd->name, view);
	tuple = SearchSysCacheAttName(data, cmd->name);
	if (!HeapTupleIsValid(tuple))
		elog(ERROR, "column \"%s\" of view \"%s\" has no column in its storage table", cmd->name, get_rel_name(view));
	stored = (Form_pg_attribute) GETSTRUCT(tuple);
	is_identity = stored->attidentity != '\0';
	is_not_null = stored->attnotnull;
	ReleaseSysCache(tuple);
	if (cmd->subtype == AT_AddIdentity)
	{
		if (!is_not_null)
			refuse_column(ERRCODE_OBJECT_NOT_IN_PREREQUISITE_STATE,
						  "column \"%s\" of relation \"%s\" must be declared NOT NULL before identity can be added", cmd->name, view);
		if (is_identity)
			refuse_column(ERRCODE_OBJECT_NOT_IN_PREREQUISITE_STATE, "column \"%s\" of relation \"%s\" is already an identity column",
						  cmd->name, view);
		if (OidIsValid(GetAttrDefaultOid(view, attnum)))
			refuse_column(ERRCODE_OBJECT_NOT_IN_PREREQUISITE_STATE, "column \"%s\" of relation \"%s\" already has a default value",
						  cmd->name, view);
		return true;
	}
	if (is_identity)
		return true;
	if (cmd->subtype == AT_DropIdentity && cmd->missing_ok)
	{
		ereport(NOTICE,
				(errmsg("column \"%s\" of relation \"%s\" is not an identity column, skipping", cmd->name, get_rel_name(view))));
		return false;
	}
	refuse_column(ERRCODE_OBJECT_NOT_IN_PREREQUISITE_STATE, "column \"%s\" of relation \"%s\" is not an identity column", cmd->name, view);
	return false;
}

static void
refuse_column(int sqlstate, const char *format, const char *column, Oid view)
{
	ereport(ERROR, (errcode(sqlstate), errmsg_internal(format, column, get_rel_name(view))));
}

static AlterTableCmd *
storage_identity_cmd(Oid view, AlterTableCmd *cmd, char *generated)
{
	AlterTableCmd *storage = copyObject(cmd);

	if (cmd->subtype == AT_AddIdentity)
	{
		Constraint *identity = castNode(Constraint, storage->def);

		*generated = identity->generated_when;
		identity->generated_when = ATTRIBUTE_IDENTITY_BY_DEFAULT;
		identity->options = rowbranch_storage_sequence_options(view, cmd->name, identity->options, get_namespace_oid("rowbranch", false));
	}
	else if (cmd->subtype == AT_SetIdentity)
	{
		List	   *options = NIL;

		foreach_node(DefElem, option, castNode(List, storage->def))
		{
			if (strcmp(option->defname, "generated") == 0)
			{
				*generated = (char) defGetInt32(option);
				option = makeDefElem(option->defname, (Node *) makeInteger(ATTRIBUTE_IDENTITY_BY_DEFAULT), option->location);
			}
			options = lappend(options, option);
		}
		storage->def = (Node *) options;
	}
	return storage;
}

List *
rowbranch_storage_sequence_options(Oid view, const char *column, List *options, Oid schema)
{
	char	   *target = get_namespace_name(schema);
	DefElem    *option = sequence_name_option(options);
	RangeVar   *named;

	if (option == NULL)
		return lappend(options, makeDefElem("sequence_name",
											(Node *) list_make2(makeString(target),
																makeString(free_sequence_name(view, column, get_namespace_oid("rowbranch", false)))),
											-1));
	named = makeRangeVarFromNameList(castNode(List, option->arg));
	if (named->schemaname != NULL && LookupCreationNamespace(named->schemaname) != get_rel_namespace(view))
		ereport(ERROR,
				(errcode(ERRCODE_UNDEFINED_TABLE),
				 errmsg("relation \"%s.%s\" does not exist", named->schemaname, get_rel_name(view))));
	option->arg = (Node *) list_make2(makeString(target), makeString(named->relname));
	return options;
}

static char *
free_sequence_name(Oid view, const char *column, Oid schema)
{
	char		label[NAMEDATALEN];
	int			pass = 0;

	strlcpy(label, "seq", sizeof(label));
	for (;;)
	{
		char	   *name = makeObjectName(get_rel_name(view), column, label);

		if (!OidIsValid(get_relname_relid(name, get_rel_namespace(view))) && !OidIsValid(get_relname_relid(name, schema)))
			return name;
		snprintf(label, sizeof(label), "seq%d", ++pass);
	}
}

static void
drop_storage_default(Oid data, const char *column, PlannedStmt *pstmt, const char *queryString,
					 ParamListInfo params, QueryEnvironment *queryEnv)
{
	AlterTableCmd *drop;

	if (!OidIsValid(GetAttrDefaultOid(data, get_attnum(data, column))))
		return;
	drop = makeNode(AlterTableCmd);
	drop->subtype = AT_ColumnDefault;
	drop->name = pstrdup(column);
	drop->def = NULL;
	alter_storage_as_owner(data, drop, pstmt, queryString, params, queryEnv);
}

static void
alter_storage_as_owner(Oid data, AlterTableCmd *cmd, PlannedStmt *pstmt, const char *queryString,
					   ParamListInfo params, QueryEnvironment *queryEnv)
{
	AlterTableStmt *stmt = makeNode(AlterTableStmt);
	Oid			save_userid;
	int			save_sec_context;

	stmt->relation = makeRangeVar("rowbranch", get_rel_name(data), -1);
	stmt->objtype = OBJECT_TABLE;
	stmt->cmds = list_make1(cmd);
	GetUserIdAndSecContext(&save_userid, &save_sec_context);
	SetUserIdAndSecContext(rowbranch_extension_owner(),
						   save_sec_context | SECURITY_LOCAL_USERID_CHANGE | SECURITY_RESTRICTED_OPERATION);
	alter_storage(stmt, data, pstmt, queryString, params, queryEnv);
	SetUserIdAndSecContext(save_userid, save_sec_context);
}

void
rowbranch_identity_changed(Oid view, const char *column, const char *action, char generated)
{
	Oid			argtypes[4] = {REGCLASSOID, NAMEOID, TEXTOID, CHAROID};
	Datum		args[4];

	args[0] = ObjectIdGetDatum(view);
	args[1] = DirectFunctionCall1(namein, CStringGetDatum(column));
	args[2] = CStringGetTextDatum(action);
	args[3] = CharGetDatum(generated);
	rowbranch_bookkeeping("SELECT rowbranch.identity_changed($1, $2, $3, $4)", 4, argtypes, args);
}

static bool
swap_serial_sequence(Node *node, SerialSwap *swap)
{
	if (node == NULL)
		return false;
	if (IsA(node, FuncExpr) && ((FuncExpr *) node)->funcid == F_PG_GET_SERIAL_SEQUENCE)
	{
		if (!swap->looked_up)
		{
			swap->replacement = serial_sequence_function();
			swap->looked_up = true;
		}
		if (OidIsValid(swap->replacement))
			((FuncExpr *) node)->funcid = swap->replacement;
	}
	if (IsA(node, Query))
		return query_tree_walker((Query *) node, swap_serial_sequence, swap, 0);
	return expression_tree_walker(node, swap_serial_sequence, swap);
}

static void
swap_plan(Plan *plan, SerialSwap *swap)
{
	if (plan == NULL)
		return;
	swap_serial_sequence((Node *) plan->targetlist, swap);
	swap_serial_sequence((Node *) plan->qual, swap);
	swap_serial_sequence((Node *) plan->initPlan, swap);
	swap_serial_sequence((Node *) plan_expressions(plan), swap);
	swap_plan(plan->lefttree, swap);
	swap_plan(plan->righttree, swap);
	foreach_ptr(Plan, child, plan_children(plan))
		swap_plan(child, swap);
}

static List *
plan_expressions(Plan *plan)
{
	switch (nodeTag(plan))
	{
		case T_Result:
			return list_make1(((Result *) plan)->resconstantqual);
		case T_SampleScan:
			return list_make1(((SampleScan *) plan)->tablesample);
		case T_IndexScan:
			return list_make4(((IndexScan *) plan)->indexqual, ((IndexScan *) plan)->indexqualorig,
							  ((IndexScan *) plan)->indexorderby, ((IndexScan *) plan)->indexorderbyorig);
		case T_IndexOnlyScan:
			return list_make3(((IndexOnlyScan *) plan)->indexqual, ((IndexOnlyScan *) plan)->recheckqual,
							  ((IndexOnlyScan *) plan)->indexorderby);
		case T_BitmapIndexScan:
			return list_make2(((BitmapIndexScan *) plan)->indexqual, ((BitmapIndexScan *) plan)->indexqualorig);
		case T_BitmapHeapScan:
			return list_make1(((BitmapHeapScan *) plan)->bitmapqualorig);
		case T_TidScan:
			return list_make1(((TidScan *) plan)->tidquals);
		case T_TidRangeScan:
			return list_make1(((TidRangeScan *) plan)->tidrangequals);
		case T_FunctionScan:
			return list_make1(((FunctionScan *) plan)->functions);
		case T_TableFuncScan:
			return list_make1(((TableFuncScan *) plan)->tablefunc);
		case T_ValuesScan:
			return list_make1(((ValuesScan *) plan)->values_lists);
		case T_ForeignScan:
			return list_make2(((ForeignScan *) plan)->fdw_exprs, ((ForeignScan *) plan)->fdw_recheck_quals);
		case T_CustomScan:
			return list_make1(((CustomScan *) plan)->custom_exprs);
		case T_ModifyTable:
			{
				ModifyTable *modify = (ModifyTable *) plan;

				return list_make5(modify->withCheckOptionLists, modify->returningLists, modify->onConflictSet,
								  modify->onConflictWhere, list_make2(modify->mergeActionLists, modify->mergeJoinConditions));
			}
		case T_NestLoop:
			return list_make1(((Join *) plan)->joinqual);
		case T_MergeJoin:
			return list_make2(((Join *) plan)->joinqual, ((MergeJoin *) plan)->mergeclauses);
		case T_HashJoin:
			return list_make3(((Join *) plan)->joinqual, ((HashJoin *) plan)->hashclauses, ((HashJoin *) plan)->hashkeys);
		case T_Hash:
			return list_make1(((Hash *) plan)->hashkeys);
		case T_Limit:
			return list_make2(((Limit *) plan)->limitOffset, ((Limit *) plan)->limitCount);
		case T_WindowAgg:
			return list_make4(((WindowAgg *) plan)->startOffset, ((WindowAgg *) plan)->endOffset,
							  ((WindowAgg *) plan)->runCondition, ((WindowAgg *) plan)->runConditionOrig);
		case T_Memoize:
			return list_make1(((Memoize *) plan)->param_exprs);
		default:
			return NIL;
	}
}

static List *
plan_children(Plan *plan)
{
	switch (nodeTag(plan))
	{
		case T_Append:
			return ((Append *) plan)->appendplans;
		case T_MergeAppend:
			return ((MergeAppend *) plan)->mergeplans;
		case T_BitmapAnd:
			return ((BitmapAnd *) plan)->bitmapplans;
		case T_BitmapOr:
			return ((BitmapOr *) plan)->bitmapplans;
		case T_SubqueryScan:
			return list_make1(((SubqueryScan *) plan)->subplan);
		case T_CustomScan:
			return ((CustomScan *) plan)->custom_plans;
		case T_Agg:
			return ((Agg *) plan)->chain;
		default:
			return NIL;
	}
}

static Oid
serial_sequence_function(void)
{
	Oid			extension = get_extension_oid("pg_rowbranch", true);
	Oid			argtypes[2] = {TEXTOID, TEXTOID};
	Oid			function;

	if (!OidIsValid(extension))
		return InvalidOid;
	function = GetSysCacheOid3(PROCNAMEARGSNSP, Anum_pg_proc_oid, CStringGetDatum("serial_sequence"),
							   PointerGetDatum(buildoidvector(argtypes, 2)), ObjectIdGetDatum(get_extension_schema(extension)));
	if (!OidIsValid(function) || getExtensionOfObject(ProcedureRelationId, function) != extension)
		return InvalidOid;
	return function;
}

static void
place_sequence(Oid seq, Oid schema, const char *name)
{
	Oid			current = get_rel_namespace(seq);

	LockRelationOid(seq, AccessExclusiveLock);
	if (current != schema)
	{
		char		passing[NAMEDATALEN];
		Relation	classes;

		snprintf(passing, sizeof(passing), "rowbranch_moving_%u", seq);
		if (strcmp(get_rel_name(seq), passing) != 0)
		{
			RenameRelationInternal(seq, passing, true, false);
			CommandCounterIncrement();
		}
		classes = table_open(RelationRelationId, RowExclusiveLock);
		AlterRelationNamespaceInternal(classes, seq, current, schema, true, new_object_addresses());
		table_close(classes, RowExclusiveLock);
		CommandCounterIncrement();
	}
	if (strcmp(get_rel_name(seq), name) != 0)
	{
		RenameRelationInternal(seq, name, true, false);
		CommandCounterIncrement();
	}
}

static List *
identity_sequences(Oid data)
{
	Relation	depend = table_open(DependRelationId, AccessShareLock);
	ScanKeyData key[2];
	SysScanDesc scan;
	HeapTuple	tuple;
	List	   *seqs = NIL;

	ScanKeyInit(&key[0], Anum_pg_depend_refclassid, BTEqualStrategyNumber, F_OIDEQ, ObjectIdGetDatum(RelationRelationId));
	ScanKeyInit(&key[1], Anum_pg_depend_refobjid, BTEqualStrategyNumber, F_OIDEQ, ObjectIdGetDatum(data));
	scan = systable_beginscan(depend, DependReferenceIndexId, true, NULL, 2, key);
	while (HeapTupleIsValid(tuple = systable_getnext(scan)))
	{
		Form_pg_depend found = (Form_pg_depend) GETSTRUCT(tuple);

		if (found->classid == RelationRelationId && found->objsubid == 0 && found->refobjsubid > 0 &&
			found->deptype == DEPENDENCY_INTERNAL && get_rel_relkind(found->objid) == RELKIND_SEQUENCE)
			seqs = lappend_oid(seqs, found->objid);
	}
	systable_endscan(scan);
	table_close(depend, AccessShareLock);
	return seqs;
}

static DefElem *
sequence_name_option(List *options)
{
	foreach_node(DefElem, option, options)
	{
		if (strcmp(option->defname, "sequence_name") == 0)
			return option;
	}
	return NULL;
}

static DefElem *
owned_by_option(List *options)
{
	foreach_node(DefElem, option, options)
	{
		if (strcmp(option->defname, "owned_by") == 0)
			return option;
	}
	return NULL;
}

static Oid
owned_sequence(Oid relid, AttrNumber attnum)
{
	Relation	depend = table_open(DependRelationId, AccessShareLock);
	ScanKeyData key[3];
	SysScanDesc scan;
	HeapTuple	tuple;
	Oid			seq = InvalidOid;

	ScanKeyInit(&key[0], Anum_pg_depend_refclassid, BTEqualStrategyNumber, F_OIDEQ, ObjectIdGetDatum(RelationRelationId));
	ScanKeyInit(&key[1], Anum_pg_depend_refobjid, BTEqualStrategyNumber, F_OIDEQ, ObjectIdGetDatum(relid));
	ScanKeyInit(&key[2], Anum_pg_depend_refobjsubid, BTEqualStrategyNumber, F_INT4EQ, Int32GetDatum(attnum));
	scan = systable_beginscan(depend, DependReferenceIndexId, true, NULL, 3, key);
	while (!OidIsValid(seq) && HeapTupleIsValid(tuple = systable_getnext(scan)))
	{
		Form_pg_depend found = (Form_pg_depend) GETSTRUCT(tuple);

		if (found->classid == RelationRelationId && found->objsubid == 0 &&
			(found->deptype == DEPENDENCY_AUTO || found->deptype == DEPENDENCY_INTERNAL) &&
			get_rel_relkind(found->objid) == RELKIND_SEQUENCE)
			seq = found->objid;
	}
	systable_endscan(scan);
	table_close(depend, AccessShareLock);
	return seq;
}
