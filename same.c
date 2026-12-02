#include "postgres.h"

#include "catalog/pg_operator.h"
#include "catalog/pg_type.h"
#include "fmgr.h"
#include "nodes/makefuncs.h"
#include "nodes/nodeFuncs.h"
#include "nodes/supportnodes.h"
#include "parser/parse_coerce.h"
#include "parser/parse_oper.h"
#include "utils/array.h"
#include "utils/builtins.h"
#include "utils/lsyscache.h"
#include "utils/regproc.h"
#include "utils/syscache.h"
#include "utils/typcache.h"

#include "same.h"

PG_FUNCTION_INFO_V1(rowbranch_same);
PG_FUNCTION_INFO_V1(rowbranch_differ);
PG_FUNCTION_INFO_V1(rowbranch_same_any);
PG_FUNCTION_INFO_V1(rowbranch_operator_named);
PG_FUNCTION_INFO_V1(rowbranch_operator_sql);
PG_FUNCTION_INFO_V1(rowbranch_infix_resolves);
PG_FUNCTION_INFO_V1(rowbranch_same_support);
PG_FUNCTION_INFO_V1(rowbranch_operator_named_support);
PG_FUNCTION_INFO_V1(rowbranch_same_any_support);
PG_FUNCTION_INFO_V1(rowbranch_differ_support);

static OpExpr *equality_clause(Node *request, bool is_distinct);
static Oid	named_operator(const char *spelled, Oid left, Oid right, bool is_optional);
static List *operator_name(const char *spelled);
static bool is_resolved(List *name, Oid type, Oid opno);
static List *qualified_operator(Oid opno);
static bool is_same(FunctionCallInfo fcinfo);
static TypeCacheEntry *equality_entry(Oid typid);
static Node *function_call(Oid opno, Oid type, Node *left, Node *right);
static Node *as_base(Node *arg, Oid type);
static Node *as_input(Node *arg, Oid input);

Node *
rowbranch_operator_expr(Oid opno, Oid type, Node *left, Node *right)
{
	List	   *name = qualified_operator(opno);

	if (!OidIsValid(type) || is_resolved(name, type, opno))
		return (Node *) makeA_Expr(AEXPR_OP, name, left, right, -1);
	return function_call(opno, type, left, right);
}

char *
rowbranch_operator_text(Oid opno, Oid type, const char *left, const char *right)
{
	List	   *name = qualified_operator(opno);
	Oid			function;
	Oid			base = getBaseType(type);

	if (is_resolved(name, type, opno))
		return psprintf("(%s) OPERATOR(%s.%s) (%s)", left, quote_identifier(strVal(linitial(name))), strVal(lsecond(name)), right);
	if (base != type)
	{
		left = psprintf("(%s)::%s", left, format_type_be_qualified(base));
		right = psprintf("(%s)::%s", right, format_type_be_qualified(base));
	}
	function = get_opcode(opno);
	return psprintf("%s.%s(%s, %s)", quote_identifier(get_namespace_name(get_func_namespace(function))),
					quote_identifier(get_func_name(function)), left, right);
}

Node *
rowbranch_equal_expr(Oid type, Node *left, Node *right)
{
	Oid			opno = OidIsValid(type) ? lookup_type_cache(type, TYPECACHE_EQ_OPR)->eq_opr : InvalidOid;

	if (!OidIsValid(opno))
		return (Node *) makeSimpleA_Expr(AEXPR_OP, "=", left, right, -1);
	return rowbranch_operator_expr(opno, type, left, right);
}

Datum
rowbranch_same(PG_FUNCTION_ARGS)
{
	PG_RETURN_BOOL(is_same(fcinfo));
}

Datum
rowbranch_differ(PG_FUNCTION_ARGS)
{
	if (PG_ARGISNULL(0) || PG_ARGISNULL(1))
		PG_RETURN_BOOL(PG_ARGISNULL(0) != PG_ARGISNULL(1));
	PG_RETURN_BOOL(!is_same(fcinfo));
}

Datum
rowbranch_same_any(PG_FUNCTION_ARGS)
{
	Oid			typid = get_fn_expr_argtype(fcinfo->flinfo, 0);
	TypeCacheEntry *entry = equality_entry(typid);
	ArrayType  *values = PG_GETARG_ARRAYTYPE_P(1);
	Datum	   *elements;
	bool	   *nulls;
	int			count;
	bool		has_null = false;

	deconstruct_array(values, typid, entry->typlen, entry->typbyval, entry->typalign, &elements, &nulls, &count);
	for (int i = 0; i < count; i++)
	{
		if (nulls[i])
			has_null = true;
		else if (DatumGetBool(FunctionCall2Coll(&entry->eq_opr_finfo, PG_GET_COLLATION(), PG_GETARG_DATUM(0), elements[i])))
			PG_RETURN_BOOL(true);
	}
	if (has_null)
		PG_RETURN_NULL();
	PG_RETURN_BOOL(false);
}

Datum
rowbranch_operator_named(PG_FUNCTION_ARGS)
{
	Oid			opno = named_operator(text_to_cstring(PG_GETARG_TEXT_PP(0)), get_fn_expr_argtype(fcinfo->flinfo, 1),
									  get_fn_expr_argtype(fcinfo->flinfo, 2), false);

	PG_RETURN_DATUM(OidFunctionCall2Coll(get_opcode(opno), PG_GET_COLLATION(), PG_GETARG_DATUM(1), PG_GETARG_DATUM(2)));
}

Datum
rowbranch_operator_sql(PG_FUNCTION_ARGS)
{
	char	   *spelled = text_to_cstring(PG_GETARG_TEXT_PP(0));
	char	   *left = text_to_cstring(PG_GETARG_TEXT_PP(1));
	char	   *right = text_to_cstring(PG_GETARG_TEXT_PP(2));
	Operator	found = oper(NULL, operator_name(spelled), PG_GETARG_OID(3), PG_GETARG_OID(4), true, -1);
	Oid			opno = InvalidOid;
	Oid			function;

	if (found != NULL)
		ReleaseSysCache(found);
	else
		opno = named_operator(spelled, PG_GETARG_OID(3), PG_GETARG_OID(4), true);
	if (!OidIsValid(opno))
		PG_RETURN_TEXT_P(cstring_to_text(psprintf("%s %s %s", left, spelled, right)));
	function = get_opcode(opno);
	PG_RETURN_TEXT_P(cstring_to_text(psprintf("%s.%s(%s, %s)", quote_identifier(get_namespace_name(get_func_namespace(function))),
											  quote_identifier(get_func_name(function)), left, right)));
}

Datum
rowbranch_infix_resolves(PG_FUNCTION_ARGS)
{
	Operator	found = oper(NULL, operator_name(text_to_cstring(PG_GETARG_TEXT_PP(0))), PG_GETARG_OID(1), PG_GETARG_OID(2), true, -1);

	if (found == NULL)
		PG_RETURN_BOOL(false);
	ReleaseSysCache(found);
	PG_RETURN_BOOL(true);
}

Datum
rowbranch_same_support(PG_FUNCTION_ARGS)
{
	PG_RETURN_POINTER(equality_clause((Node *) PG_GETARG_POINTER(0), false));
}

Datum
rowbranch_operator_named_support(PG_FUNCTION_ARGS)
{
	Node	   *request = (Node *) PG_GETARG_POINTER(0);
	FuncExpr   *call;
	Const	   *spelled;
	Node	   *left;
	Node	   *right;
	Oid			opno;
	Oid			left_input;
	Oid			right_input;
	OpExpr	   *clause;

	if (!IsA(request, SupportRequestSimplify))
		PG_RETURN_POINTER(NULL);
	call = ((SupportRequestSimplify *) request)->fcall;
	spelled = linitial(call->args);
	left = lsecond(call->args);
	right = lthird(call->args);
	if (!IsA(spelled, Const) || spelled->constisnull)
		PG_RETURN_POINTER(NULL);
	opno = named_operator(TextDatumGetCString(spelled->constvalue), exprType(left), exprType(right), true);
	if (!OidIsValid(opno) || get_op_rettype(opno) != BOOLOID)
		PG_RETURN_POINTER(NULL);
	op_input_types(opno, &left_input, &right_input);
	clause = (OpExpr *) make_opclause(opno, BOOLOID, false, (Expr *) as_input(left, left_input), (Expr *) as_input(right, right_input),
									  InvalidOid, call->inputcollid);
	clause->location = call->location;
	set_opfuncid(clause);
	PG_RETURN_POINTER(clause);
}

Datum
rowbranch_same_any_support(PG_FUNCTION_ARGS)
{
	Node	   *request = (Node *) PG_GETARG_POINTER(0);
	FuncExpr   *call;
	Node	   *left;
	Oid			opno;
	Oid			left_input;
	Oid			right_input;
	ScalarArrayOpExpr *clause;

	if (!IsA(request, SupportRequestSimplify))
		PG_RETURN_POINTER(NULL);
	call = ((SupportRequestSimplify *) request)->fcall;
	left = linitial(call->args);
	opno = lookup_type_cache(exprType(left), TYPECACHE_EQ_OPR)->eq_opr;
	if (!OidIsValid(opno) || get_array_type(exprType(left)) != exprType(lsecond(call->args)))
		PG_RETURN_POINTER(NULL);
	op_input_types(opno, &left_input, &right_input);
	if (IsPolymorphicType(left_input))
		left_input = exprType(left);
	if (IsPolymorphicType(right_input))
		right_input = exprType(left);
	if (!OidIsValid(get_array_type(right_input)))
		PG_RETURN_POINTER(NULL);
	clause = makeNode(ScalarArrayOpExpr);
	clause->opno = opno;
	clause->opfuncid = get_opcode(opno);
	clause->useOr = true;
	clause->inputcollid = call->inputcollid;
	clause->args = list_make2(as_input(left, left_input), as_input(lsecond(call->args), get_array_type(right_input)));
	clause->location = call->location;
	PG_RETURN_POINTER(clause);
}

Datum
rowbranch_differ_support(PG_FUNCTION_ARGS)
{
	PG_RETURN_POINTER(equality_clause((Node *) PG_GETARG_POINTER(0), true));
}

static OpExpr *
equality_clause(Node *request, bool is_distinct)
{
	FuncExpr   *call;
	Node	   *left;
	Node	   *right;
	Oid			opno;
	Oid			left_input;
	Oid			right_input;
	OpExpr	   *clause;

	if (!IsA(request, SupportRequestSimplify))
		return NULL;
	call = ((SupportRequestSimplify *) request)->fcall;
	left = linitial(call->args);
	right = lsecond(call->args);
	opno = lookup_type_cache(exprType(left), TYPECACHE_EQ_OPR)->eq_opr;
	if (!OidIsValid(opno) || exprType(right) != exprType(left))
		return NULL;
	op_input_types(opno, &left_input, &right_input);
	clause = is_distinct ? (OpExpr *) makeNode(DistinctExpr) : makeNode(OpExpr);
	clause->opno = opno;
	clause->opresulttype = BOOLOID;
	clause->opretset = false;
	clause->opcollid = InvalidOid;
	clause->inputcollid = call->inputcollid;
	clause->args = list_make2(as_input(left, left_input), as_input(right, right_input));
	clause->location = call->location;
	set_opfuncid(clause);
	return clause;
}

static Oid
named_operator(const char *spelled, Oid left, Oid right, bool is_optional)
{
	List	   *name = operator_name(spelled);
	Operator	found = oper(NULL, name, left, right, true, -1);
	Oid			opno;

	if (found != NULL)
	{
		opno = oprid(found);
		ReleaseSysCache(found);
		return opno;
	}
	opno = left == right ? lookup_type_cache(left, TYPECACHE_EQ_OPR)->eq_opr : InvalidOid;
	if (OidIsValid(opno) && equal(qualified_operator(opno), name))
		return opno;
	if (!is_optional)
		oper(NULL, name, left, right, false, -1);
	return InvalidOid;
}

static List *
operator_name(const char *spelled)
{
	size_t		length = strlen(spelled);
	const char *dot = strrchr(spelled, '.');

	if (length < 11 || strncmp(spelled, "OPERATOR(", 9) != 0 || spelled[length - 1] != ')' || dot == NULL)
		ereport(ERROR,
				(errcode(ERRCODE_INVALID_PARAMETER_VALUE),
				 errmsg("invalid operator name \"%s\"", spelled)));
	return lappend(stringToQualifiedNameList(pnstrdup(spelled + 9, dot - spelled - 9), NULL),
				   makeString(pnstrdup(dot + 1, spelled + length - 1 - dot - 1)));
}

static bool
is_resolved(List *name, Oid type, Oid opno)
{
	Operator	found = oper(NULL, name, type, type, true, -1);
	bool		is_match;

	if (found == NULL)
		return false;
	is_match = !OidIsValid(opno) || oprid(found) == opno;
	ReleaseSysCache(found);
	return is_match;
}

static List *
qualified_operator(Oid opno)
{
	HeapTuple	tuple = SearchSysCache1(OPEROID, ObjectIdGetDatum(opno));
	Form_pg_operator form;
	List	   *name;

	if (!HeapTupleIsValid(tuple))
		elog(ERROR, "cache lookup failed for operator %u", opno);
	form = (Form_pg_operator) GETSTRUCT(tuple);
	name = list_make2(makeString(get_namespace_name(form->oprnamespace)), makeString(pstrdup(NameStr(form->oprname))));
	ReleaseSysCache(tuple);
	return name;
}

static bool
is_same(FunctionCallInfo fcinfo)
{
	TypeCacheEntry *entry = equality_entry(get_fn_expr_argtype(fcinfo->flinfo, 0));

	return DatumGetBool(FunctionCall2Coll(&entry->eq_opr_finfo, PG_GET_COLLATION(), PG_GETARG_DATUM(0), PG_GETARG_DATUM(1)));
}

static TypeCacheEntry *
equality_entry(Oid typid)
{
	TypeCacheEntry *entry = lookup_type_cache(typid, TYPECACHE_EQ_OPR_FINFO);

	if (!OidIsValid(entry->eq_opr_finfo.fn_oid))
		ereport(ERROR,
				(errcode(ERRCODE_UNDEFINED_FUNCTION),
				 errmsg("could not identify an equality operator for type %s", format_type_be(typid))));
	return entry;
}

static Node *
function_call(Oid opno, Oid type, Node *left, Node *right)
{
	Oid			function = get_opcode(opno);

	return (Node *) makeFuncCall(list_make2(makeString(get_namespace_name(get_func_namespace(function))), makeString(get_func_name(function))),
								 list_make2(as_base(left, type), as_base(right, type)), COERCE_EXPLICIT_CALL, -1);
}

static Node *
as_base(Node *arg, Oid type)
{
	Oid			base = getBaseType(type);
	TypeCast   *cast;

	if (base == type)
		return arg;
	cast = makeNode(TypeCast);
	cast->arg = arg;
	cast->typeName = makeTypeNameFromOid(base, -1);
	cast->location = -1;
	return (Node *) cast;
}

static Node *
as_input(Node *arg, Oid input)
{
	Oid			typid = exprType(arg);

	if (typid == input || (IsPolymorphicType(input) && getBaseType(typid) == typid))
		return arg;
	return coerce_type(NULL, arg, typid, input, -1, COERCION_IMPLICIT, COERCE_IMPLICIT_CAST, -1);
}
