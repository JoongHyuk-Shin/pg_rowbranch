#include "postgres.h"

#include "access/genam.h"
#include "access/htup_details.h"
#include "access/stratnum.h"
#include "access/table.h"
#include "access/tupdesc.h"
#include "catalog/pg_am.h"
#include "catalog/pg_amop.h"
#include "catalog/pg_amproc.h"
#include "catalog/pg_language_d.h"
#include "catalog/pg_proc.h"
#include "catalog/pg_type.h"
#include "fmgr.h"
#include "miscadmin.h"
#include "nodes/makefuncs.h"
#include "nodes/nodeFuncs.h"
#include "nodes/pathnodes.h"
#include "nodes/supportnodes.h"
#include "optimizer/optimizer.h"
#include "parser/parse_coerce.h"
#include "utils/builtins.h"
#include "utils/catcache.h"
#include "utils/guc.h"
#include "utils/lsyscache.h"
#include "utils/rel.h"
#include "utils/syscache.h"
#include "utils/typcache.h"

#include "rowbranch.h"

PG_FUNCTION_INFO_V1(rowbranch_same_key_support);
PG_FUNCTION_INFO_V1(rowbranch_same_value_support);
PG_FUNCTION_INFO_V1(rowbranch_same_key);
PG_FUNCTION_INFO_V1(rowbranch_is_compared_by_names);
PG_FUNCTION_INFO_V1(rowbranch_is_given_to_names_by);

static Selectivity share_of_a_unique_value(SupportRequestSelectivity *asked);
static bool is_compared_by_names(Oid compared_type);
static bool is_operator_run_by_names(Oid operator_oid);
static bool has_family_with_names(Oid family_oid, Oid left_type, Oid right_type);
static bool is_written_with_names(Oid function_oid);
static bool has_a_part_compared_by_names(Oid compared_type);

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
	PG_RETURN_POINTER(make_opclause(equality, BOOLOID, false, rowbranch_as_operand(left, left_type), rowbranch_as_operand(right, right_type),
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
	PG_RETURN_POINTER(list_make1(make_opclause(equality, BOOLOID, false, rowbranch_as_operand(indexed, indexed_type), rowbranch_as_operand(other, indexed_type),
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

Datum
rowbranch_is_compared_by_names(PG_FUNCTION_ARGS)
{
	rowbranch_only_the_extension_body("is_compared_by_names");
	rowbranch_require_type(PG_GETARG_OID(0));
	PG_RETURN_BOOL(is_compared_by_names(PG_GETARG_OID(0)));
}

Datum
rowbranch_is_given_to_names_by(PG_FUNCTION_ARGS)
{
	Oid			operand_type;
	Oid			operator_oid = PG_GETARG_OID(1);
	Oid			taken_types[2];
	Oid			cast_function;

	rowbranch_only_the_extension_body("is_given_to_names_by");
	rowbranch_require_type(PG_GETARG_OID(0));
	if (!SearchSysCacheExists1(OPEROID, ObjectIdGetDatum(operator_oid)))
		ereport(ERROR,
				(errcode(ERRCODE_UNDEFINED_FUNCTION),
				 errmsg("operator with OID %u does not exist", operator_oid)));
	operand_type = getBaseType(PG_GETARG_OID(0));
	op_input_types(operator_oid, &taken_types[0], &taken_types[1]);
	for (int side = 0; side < 2; side++)
	{
		if (find_coercion_pathway(taken_types[side], operand_type, COERCION_IMPLICIT, &cast_function) == COERCION_PATH_FUNC && is_written_with_names(cast_function))
			PG_RETURN_BOOL(true);
	}
	PG_RETURN_BOOL(is_operator_run_by_names(operator_oid));
}

bool
rowbranch_compares_keys_by_fixed_names(Oid table_oid)
{
	Relation	table;
	Relation	key;
	bool		is_by_names = false;

	if (rowbranch_reads_every_row(table_oid))
		return false;
	table = table_open(table_oid, AccessShareLock);
	key = index_open(RelationGetPrimaryKeyIndex(table, false), AccessShareLock);
	for (int position = 0; position < IndexRelationGetNumberOfKeyAttributes(key) && !is_by_names; position++)
		is_by_names = is_compared_by_names(get_atttype(table_oid, key->rd_index->indkey.values[position]));
	index_close(key, NoLock);
	table_close(table, NoLock);
	return is_by_names;
}

int
rowbranch_begin_fixed_names(void)
{
	int			settings_level = NewGUCNestLevel();

	RestrictSearchPath();
	return settings_level;
}

static bool
is_compared_by_names(Oid compared_type)
{
	Oid			base_type = getBaseType(compared_type);
	TypeCacheEntry *type = lookup_type_cache(base_type, TYPECACHE_EQ_OPR | TYPECACHE_RANGE_INFO);

	check_stack_depth();
	if (OidIsValid(type->eq_opr) && is_operator_run_by_names(type->eq_opr))
		return true;
	if (type->rngelemtype != NULL && is_written_with_names(type->rng_cmp_proc_finfo.fn_oid))
		return true;
	return has_a_part_compared_by_names(base_type);
}

static bool
is_operator_run_by_names(Oid operator_oid)
{
	CatCList   *families = SearchSysCacheList1(AMOPOPID, ObjectIdGetDatum(operator_oid));
	bool		is_found = false;

	for (int nth = 0; nth < families->n_members && !is_found; nth++)
	{
		Form_pg_amop member = (Form_pg_amop) GETSTRUCT(&families->members[nth]->tuple);

		is_found = has_family_with_names(member->amopfamily, member->amoplefttype, member->amoprighttype);
	}
	ReleaseSysCacheList(families);
	return is_found;
}

static bool
has_family_with_names(Oid family_oid, Oid left_type, Oid right_type)
{
	CatCList   *operators = SearchSysCacheList1(AMOPSTRATEGY, ObjectIdGetDatum(family_oid));
	CatCList   *functions = SearchSysCacheList1(AMPROCNUM, ObjectIdGetDatum(family_oid));
	bool		is_found = false;

	for (int nth = 0; nth < operators->n_members && !is_found; nth++)
	{
		Form_pg_amop member = (Form_pg_amop) GETSTRUCT(&operators->members[nth]->tuple);

		is_found = (member->amoplefttype == left_type || member->amoplefttype == right_type) &&
			(member->amoprighttype == left_type || member->amoprighttype == right_type) && is_written_with_names(get_opcode(member->amopopr));
	}
	for (int nth = 0; nth < functions->n_members && !is_found; nth++)
	{
		Form_pg_amproc member = (Form_pg_amproc) GETSTRUCT(&functions->members[nth]->tuple);

		is_found = (member->amproclefttype == left_type || member->amproclefttype == right_type) &&
			(member->amprocrighttype == left_type || member->amprocrighttype == right_type) && is_written_with_names(member->amproc);
	}
	ReleaseSysCacheList(functions);
	ReleaseSysCacheList(operators);
	return is_found;
}

static bool
is_written_with_names(Oid function_oid)
{
	HeapTuple	function = SearchSysCache1(PROCOID, ObjectIdGetDatum(function_oid));
	bool		is_with_names;

	if (!HeapTupleIsValid(function))
		return false;
	is_with_names = ((Form_pg_proc) GETSTRUCT(function))->prolang != INTERNALlanguageId && ((Form_pg_proc) GETSTRUCT(function))->prolang != ClanguageId;
	ReleaseSysCache(function);
	return is_with_names;
}

static bool
has_a_part_compared_by_names(Oid compared_type)
{
	TupleDesc	attributes;
	bool		is_found = false;

	if (OidIsValid(get_element_type(compared_type)))
		return is_compared_by_names(get_element_type(compared_type));
	if (type_is_range(compared_type))
		return is_compared_by_names(get_range_subtype(compared_type));
	if (type_is_multirange(compared_type))
		return is_compared_by_names(get_multirange_range(compared_type));
	if (get_typtype(compared_type) != TYPTYPE_COMPOSITE)
		return false;
	attributes = lookup_rowtype_tupdesc_copy(compared_type, -1);
	for (int nth = 0; nth < attributes->natts && !is_found; nth++)
		is_found = !TupleDescAttr(attributes, nth)->attisdropped && is_compared_by_names(TupleDescAttr(attributes, nth)->atttypid);
	return is_found;
}

Expr *
rowbranch_as_operand(Node *key, Oid operand_type)
{
	Node	   *operand = coerce_type(NULL, key, exprType(key), operand_type, -1, COERCION_IMPLICIT, COERCE_IMPLICIT_CAST, -1);

	if (operand != key)
		exprSetCollation(operand, exprCollation(key));
	return (Expr *) operand;
}
