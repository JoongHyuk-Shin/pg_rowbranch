#include "postgres.h"

#include "access/genam.h"
#include "access/stratnum.h"
#include "access/table.h"
#include "access/tableam.h"
#include "catalog/pg_am.h"
#include "catalog/pg_type.h"
#include "commands/defrem.h"
#include "executor/executor.h"
#include "miscadmin.h"
#include "nodes/makefuncs.h"
#include "nodes/nodeFuncs.h"
#include "optimizer/optimizer.h"
#include "parser/parse_coerce.h"
#include "parser/parse_collate.h"
#include "utils/builtins.h"
#include "utils/lsyscache.h"
#include "utils/rel.h"
#include "utils/snapmgr.h"

#include "rowbranch.h"

struct RowbranchKeyChange
{
	Oid			table_oid;
	AttrNumber	attnum;
	char	   *name;
	Oid			type;
	int32		type_modifier;
	Oid			collation;
	Oid			new_type;
	int32		new_type_modifier;
	Oid			new_collation;
	Oid			equality;
};

typedef struct KeyColumn
{
	RowbranchKeyChange *change;
	AttrNumber	attnum;
	ExprState  *changed;
	ExprState  *is_the_same_key;
} KeyColumn;

struct RowbranchKeyChanger
{
	EState	   *estate;
	List	   *columns;
};

struct RowbranchKeyFinder
{
	Relation	key;
	IndexScanDesc scan;
	ScanKeyData sought[INDEX_MAX_KEYS];
	TupleTableSlot *found;
};

static Oid	equality_of_the_two_types(Relation table, const RowbranchKeyChange *change);
static Node *changed_key(const RowbranchKeyChange *change, int fixed_columns);
static Expr *is_the_same_key(const RowbranchKeyChange *change, int fixed_columns);
static void refuse(const RowbranchKeyChange *change, const char *hint);

RowbranchKeyChange *
rowbranch_change_of_a_key(Relation table, AttrNumber attnum, Oid new_type, int32 new_type_modifier, Oid new_collation)
{
	Form_pg_attribute column = TupleDescAttr(RelationGetDescr(table), attnum - 1);
	RowbranchKeyChange *change = palloc0(sizeof(RowbranchKeyChange));

	change->table_oid = RelationGetRelid(table);
	change->attnum = attnum;
	change->name = pstrdup(NameStr(column->attname));
	change->type = column->atttypid;
	change->type_modifier = column->atttypmod;
	change->collation = column->attcollation;
	change->new_type = new_type;
	change->new_type_modifier = new_type_modifier;
	change->new_collation = new_collation;
	change->equality = equality_of_the_two_types(table, change);
	if (!OidIsValid(change->equality))
		refuse(change, "The two types are not in one operator family of the key's index, so equal keys may not stay equal.");
	if (change->collation != new_collation && !(get_collation_isdeterministic(change->collation) && get_collation_isdeterministic(new_collation)))
		refuse(change, "One of the two collations is not deterministic, so equal keys may not stay equal.");
	if (contain_mutable_functions((Node *) is_the_same_key(change, 0)))
		refuse(change, "What the new type makes of a key depends on a setting, such as the time zone.");
	return change;
}

static Oid
equality_of_the_two_types(Relation table, const RowbranchKeyChange *change)
{
	Relation	key = index_open(RelationGetPrimaryKeyIndex(table, false), AccessShareLock);
	Oid			new_class = GetDefaultOpClass(change->new_type, BTREE_AM_OID);
	Oid			equality = InvalidOid;

	for (int position = 0; position < IndexRelationGetNumberOfKeyAttributes(key); position++)
	{
		if (key->rd_index->indkey.values[position] != change->attnum || !OidIsValid(new_class))
			continue;
		if (IsPolymorphicType(key->rd_opcintype[position]) && getBaseType(change->type) != getBaseType(change->new_type))
			continue;
		equality = get_opfamily_member(key->rd_opfamily[position], key->rd_opcintype[position], get_opclass_input_type(new_class), BTEqualStrategyNumber);
	}
	index_close(key, NoLock);
	return equality;
}

static Node *
changed_key(const RowbranchKeyChange *change, int fixed_columns)
{
	Node	   *kept = (Node *) makeVar(1, change->attnum + fixed_columns, change->type, change->type_modifier, change->collation, 0);
	Node	   *changed = coerce_to_target_type(NULL, kept, change->type, change->new_type, change->new_type_modifier, COERCION_ASSIGNMENT, COERCE_IMPLICIT_CAST, -1);

	assign_expr_collations(NULL, changed);
	return changed;
}

static Expr *
is_the_same_key(const RowbranchKeyChange *change, int fixed_columns)
{
	Node	   *kept = (Node *) makeVar(1, change->attnum + fixed_columns, change->type, change->type_modifier, change->collation, 0);
	Oid			kept_as;
	Oid			changed_as;
	Expr	   *same;

	op_input_types(change->equality, &kept_as, &changed_as);
	same = make_opclause(change->equality, BOOLOID, false, rowbranch_as_operand(kept, kept_as),
						 rowbranch_as_operand(changed_key(change, fixed_columns), changed_as), InvalidOid, change->collation);
	set_opfuncid((OpExpr *) same);
	return same;
}

static void
refuse(const RowbranchKeyChange *change, const char *hint)
{
	rowbranch_refuse_beside_a_branch(change->table_oid,
									 psprintf("change its key column \"%s\" from %s to %s", change->name,
											  format_type_with_typemod(change->type, change->type_modifier),
											  format_type_with_typemod(change->new_type, change->new_type_modifier)),
									 hint);
}

RowbranchKeyChanger *
rowbranch_changer_of_keys(List *changes, int fixed_columns)
{
	RowbranchKeyChanger *changer = palloc0(sizeof(RowbranchKeyChanger));

	changer->estate = CreateExecutorState();
	foreach_ptr(RowbranchKeyChange, change, changes)
	{
		KeyColumn  *column = palloc0(sizeof(KeyColumn));

		column->change = change;
		column->attnum = change->attnum + fixed_columns;
		column->changed = ExecPrepareExpr((Expr *) changed_key(change, fixed_columns), changer->estate);
		column->is_the_same_key = ExecPrepareExpr(is_the_same_key(change, fixed_columns), changer->estate);
		changer->columns = lappend(changer->columns, column);
	}
	return changer;
}

void
rowbranch_change_the_key(RowbranchKeyChanger *changer, TupleTableSlot *row, TupleTableSlot *changed_row)
{
	ExprContext *context = GetPerTupleExprContext(changer->estate);

	ResetExprContext(context);
	context->ecxt_scantuple = row;
	foreach_ptr(KeyColumn, column, changer->columns)
	{
		bool		is_null;
		Datum		is_same = ExecEvalExprSwitchContext(column->is_the_same_key, context, &is_null);

		if (is_null || !DatumGetBool(is_same))
			refuse(column->change, "The new type would give a key another value.");
		if (changed_row != NULL)
			changed_row->tts_values[column->attnum - 1] = ExecEvalExprSwitchContext(column->changed, context, &changed_row->tts_isnull[column->attnum - 1]);
	}
}

void
rowbranch_end_changing_keys(RowbranchKeyChanger *changer)
{
	FreeExecutorState(changer->estate);
}

void
rowbranch_ask_every_key_to_stay(Relation relation, List *changes, int fixed_columns)
{
	RowbranchKeyChanger *changer = rowbranch_changer_of_keys(changes, fixed_columns);
	Snapshot	now = RegisterSnapshot(GetLatestSnapshot());
	TableScanDesc scan = table_beginscan(relation, now, 0, NULL);
	TupleTableSlot *row = table_slot_create(relation, NULL);

	while (table_scan_getnextslot(scan, ForwardScanDirection, row))
	{
		CHECK_FOR_INTERRUPTS();
		rowbranch_change_the_key(changer, row, NULL);
	}
	ExecDropSingleTupleTableSlot(row);
	table_endscan(scan);
	UnregisterSnapshot(now);
	rowbranch_end_changing_keys(changer);
}

bool
rowbranch_has_a_row_of_the_key(Relation table, HeapTuple row, TupleDesc columns, int fixed_columns, Snapshot now)
{
	RowbranchKeyFinder *finder = rowbranch_finder_of_keys(table, now);
	TupleTableSlot *sought = MakeSingleTupleTableSlot(columns, &TTSOpsHeapTuple);
	bool		is_there;

	ExecStoreHeapTuple(row, sought, false);
	is_there = rowbranch_row_of_the_key(finder, sought, fixed_columns) != NULL;
	ExecDropSingleTupleTableSlot(sought);
	rowbranch_end_finding(finder);
	return is_there;
}

RowbranchKeyFinder *
rowbranch_finder_of_keys(Relation table, Snapshot now)
{
	RowbranchKeyFinder *finder = palloc0(sizeof(RowbranchKeyFinder));

	finder->key = index_open(RelationGetPrimaryKeyIndex(table, false), AccessShareLock);
	finder->scan = index_beginscan(table, finder->key, now, NULL, IndexRelationGetNumberOfKeyAttributes(finder->key), 0);
	finder->found = table_slot_create(table, NULL);
	for (int position = 0; position < IndexRelationGetNumberOfKeyAttributes(finder->key); position++)
	{
		Oid			input = finder->key->rd_opcintype[position];

		ScanKeyEntryInitialize(&finder->sought[position], 0, position + 1, BTEqualStrategyNumber, input, finder->key->rd_indcollation[position],
							   get_opcode(get_opfamily_member(finder->key->rd_opfamily[position], input, input, BTEqualStrategyNumber)), (Datum) 0);
	}
	return finder;
}

TupleTableSlot *
rowbranch_row_of_the_key(RowbranchKeyFinder *finder, TupleTableSlot *row, int fixed_columns)
{
	int			key_columns = IndexRelationGetNumberOfKeyAttributes(finder->key);
	bool		is_null;

	for (int position = 0; position < key_columns; position++)
		finder->sought[position].sk_argument = slot_getattr(row, finder->key->rd_index->indkey.values[position] + fixed_columns, &is_null);
	index_rescan(finder->scan, finder->sought, key_columns, NULL, 0);
	return index_getnext_slot(finder->scan, ForwardScanDirection, finder->found) ? finder->found : NULL;
}

bool
rowbranch_is_of_the_key_sought(RowbranchKeyFinder *finder, TupleTableSlot *row, int fixed_columns)
{
	for (int position = 0; position < IndexRelationGetNumberOfKeyAttributes(finder->key); position++)
	{
		ScanKey		sought = &finder->sought[position];
		bool		is_null;

		if (!DatumGetBool(FunctionCall2Coll(&sought->sk_func, sought->sk_collation, sought->sk_argument,
											slot_getattr(row, finder->key->rd_index->indkey.values[position] + fixed_columns, &is_null))))
			return false;
	}
	return true;
}

void
rowbranch_end_finding(RowbranchKeyFinder *finder)
{
	index_endscan(finder->scan);
	ExecDropSingleTupleTableSlot(finder->found);
	index_close(finder->key, NoLock);
}
