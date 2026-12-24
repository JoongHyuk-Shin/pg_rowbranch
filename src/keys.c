#include "postgres.h"

#include "access/stratnum.h"
#include "catalog/pg_am.h"
#include "catalog/pg_type.h"
#include "fmgr.h"
#include "nodes/makefuncs.h"
#include "nodes/nodeFuncs.h"
#include "nodes/pathnodes.h"
#include "nodes/supportnodes.h"
#include "optimizer/optimizer.h"
#include "parser/parse_coerce.h"
#include "utils/builtins.h"
#include "utils/lsyscache.h"
#include "utils/typcache.h"

PG_FUNCTION_INFO_V1(rowbranch_same_key_support);
PG_FUNCTION_INFO_V1(rowbranch_same_value_support);
PG_FUNCTION_INFO_V1(rowbranch_same_key);

static Selectivity share_of_a_unique_value(SupportRequestSelectivity *asked);
static Expr *as_operand(Node *key, Oid operand_type);

Datum
rowbranch_same_key_support(PG_FUNCTION_ARGS)
{
	Node	   *request = (Node *) PG_GETARG_POINTER(0);
	FuncExpr   *call;
	Node	   *left;
	Node	   *right;
	Oid			equality;
	Oid			left_type;
	Oid			right_type;

	if (!IsA(request, SupportRequestSimplify))
		PG_RETURN_POINTER(NULL);
	call = ((SupportRequestSimplify *) request)->fcall;
	left = linitial(call->args);
	right = lsecond(call->args);
	equality = lookup_type_cache(exprType(left), TYPECACHE_EQ_OPR)->eq_opr;
	if (!OidIsValid(equality))
		PG_RETURN_POINTER(NULL);
	op_input_types(equality, &left_type, &right_type);
	PG_RETURN_POINTER(make_opclause(equality, BOOLOID, false, as_operand(left, left_type), as_operand(right, right_type),
									InvalidOid, call->inputcollid));
}

Datum
rowbranch_same_value_support(PG_FUNCTION_ARGS)
{
	Node	   *request = (Node *) PG_GETARG_POINTER(0);
	SupportRequestIndexCondition *asked;
	FuncExpr   *call;
	Node	   *indexed;
	Node	   *other;
	Oid			indexed_type;
	Oid			equality;

	if (IsA(request, SupportRequestSelectivity))
	{
		((SupportRequestSelectivity *) request)->selectivity = share_of_a_unique_value((SupportRequestSelectivity *) request);
		PG_RETURN_POINTER(request);
	}
	if (!IsA(request, SupportRequestIndexCondition))
		PG_RETURN_POINTER(NULL);
	asked = (SupportRequestIndexCondition *) request;
	call = castNode(FuncExpr, asked->node);
	indexed = list_nth(call->args, asked->indexarg);
	other = list_nth(call->args, 1 - asked->indexarg);
	indexed_type = asked->index->opcintype[asked->indexcol];
	equality = get_opfamily_member(asked->opfamily, indexed_type, indexed_type, BTEqualStrategyNumber);
	if (!OidIsValid(equality) || asked->index->relam != BTREE_AM_OID ||
		(OidIsValid(asked->indexcollation) && asked->indexcollation != call->inputcollid) ||
		bms_is_member(asked->index->rel->relid, pull_varnos(asked->root, other)) || contain_volatile_functions(other))
		PG_RETURN_POINTER(NULL);
	asked->lossy = false;
	PG_RETURN_POINTER(list_make1(make_opclause(equality, BOOLOID, false, as_operand(indexed, indexed_type), as_operand(other, indexed_type),
											   InvalidOid, call->inputcollid)));
}

static Selectivity
share_of_a_unique_value(SupportRequestSelectivity *asked)
{
	Relids		compared = pull_varnos(asked->root, (Node *) asked->args);
	double		most_rows = 1;

	for (int relid = -1; (relid = bms_next_member(compared, relid)) > 0;)
	{
		if (asked->root->simple_rel_array[relid] != NULL)
			most_rows = Max(most_rows, asked->root->simple_rel_array[relid]->tuples);
	}
	return 1 / most_rows;
}

Datum
rowbranch_same_key(PG_FUNCTION_ARGS)
{
	Oid			key_type = get_fn_expr_argtype(fcinfo->flinfo, 0);
	TypeCacheEntry *type = lookup_type_cache(key_type, TYPECACHE_EQ_OPR_FINFO);

	if (!OidIsValid(type->eq_opr_finfo.fn_oid))
		ereport(ERROR,
				(errcode(ERRCODE_UNDEFINED_FUNCTION),
				 errmsg("could not identify an equality operator for type %s", format_type_be(key_type))));
	PG_RETURN_DATUM(FunctionCall2Coll(&type->eq_opr_finfo, PG_GET_COLLATION(), PG_GETARG_DATUM(0), PG_GETARG_DATUM(1)));
}

static Expr *
as_operand(Node *key, Oid operand_type)
{
	Node	   *operand = coerce_type(NULL, key, exprType(key), operand_type, -1, COERCION_IMPLICIT, COERCE_IMPLICIT_CAST, -1);

	if (operand != key)
		exprSetCollation(operand, exprCollation(key));
	return (Expr *) operand;
}
