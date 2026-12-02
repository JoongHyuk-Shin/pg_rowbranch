#include "postgres.h"

#include "access/htup_details.h"
#include "access/relation.h"
#include "access/sysattr.h"
#include "catalog/dependency.h"
#include "catalog/heap.h"
#include "catalog/namespace.h"
#include "catalog/pg_class.h"
#include "catalog/pg_namespace.h"
#include "catalog/pg_proc_d.h"
#include "catalog/pg_type_d.h"
#include "commands/defrem.h"
#include "commands/extension.h"
#include "commands/tablecmds.h"
#include "executor/spi.h"
#include "miscadmin.h"
#include "nodes/makefuncs.h"
#include "nodes/nodeFuncs.h"
#include "optimizer/optimizer.h"
#include "parser/parse_coerce.h"
#include "parser/parse_collate.h"
#include "parser/parse_expr.h"
#include "parser/parse_relation.h"
#include "parser/parse_type.h"
#include "parser/parser.h"
#include "rewrite/rewriteHandler.h"
#include "storage/lmgr.h"
#include "tcop/utility.h"
#include "utils/acl.h"
#include "utils/array.h"
#include "utils/builtins.h"
#include "utils/guc.h"
#include "utils/lsyscache.h"
#include "utils/rel.h"
#include "utils/ruleutils.h"
#include "utils/syscache.h"

#include "alter.h"
#include "dead_nulls.h"
#include "constraints.h"
#include "deferred.h"
#include "fkeys.h"
#include "identity.h"
#include "indexes.h"
#include "upsert.h"

struct ColumnChange
{
	Oid			view;
	Oid			data;
	Oid			base;
	AlterTableStmt *rewritten;
	AlterTableStmt *base_stmt;
	List	   *added;
	List	   *generated;
	List	   *recomputed;
	List	   *retyped;
	List	   *identities;
	List	   *always;
	List	   *serial_columns;
	List	   *serial_sequences;
	bool		cascade;
	Datum		attnums;
};

struct DropReach
{
	List	   *data;
	List	   *suffixes;
	List	   *in_use;
	DropBehavior behavior;
};

static const char *const reserved_columns[] = {"rb_branch", "rb_seq", "rb_dead", "rb_until", "rb_old", "rb_new", "rb_was", "rb_parent"};

PG_FUNCTION_INFO_V1(rowbranch_reserved_columns);

static int	action_pass(AlterTableCmd *cmd);
static int	split_pass(AlterTableCmd *cmd);
static LOCKMODE split_lock_level(List *cmds);
static bool has_column_key(List *cmds);
static List *column_keys_apart(List *cmds, Oid view, List **column_keys);
static bool is_unique_or_foreign(Constraint *constraint);
static AlterTableCmd *column_key_action(Constraint *key, const char *column);
static void apply_key_attribute(Constraint *key, Constraint *attribute);
static bool is_stored_generated(ColumnDef *column);
static bool is_virtual_column(Oid data, const char *name);
static void check_retyped_once(List *cmds);
static AlterTableStmt *single_action(AlterTableStmt *stmt, AlterTableCmd *cmd);
static bool has_column_change(AlterTableStmt *stmt);
static bool is_column_alter(AlterTableCmd *cmd);
static void check_column_name(const char *name, Oid view);
static void check_reserved_column(const char *name);
static void check_column_definition(ColumnDef *column);
static void check_constraint_names(Oid view, Oid data, ColumnDef *column);
static bool is_named_constraint_row(Constraint *constraint);
static AlterTableCmd *base_column(ColumnDef *column);
static void name_column_checks(ColumnChange *change);
static char *check_column(Node *expr);
static bool column_refs(Node *node, List **columns);
static Datum begin_change(ColumnChange *change, List *dropped);
static void check_key_conversion(ColumnChange *change, List *converting);
static char *conversion_sql(Relation rel, AlterTableCmd *cmd);
static Node *retyped_value(Relation rel, AlterTableCmd *cmd, Form_pg_attribute attribute);
static Node *recomputed_value(Relation rel, AlterTableCmd *cmd, Form_pg_attribute attribute);
static ParseState *column_parsestate(Relation rel);
static bool reads_system_column(Node *expr);
static bool is_computed(Relation rel, const char *name);
static char **first_row(const char *sql, int columns);
static ArrayType *text_array_of(List *names);
static void check_view_drop(DropStmt *stmt);
static bool is_branched_name(List *name);
static Oid	branched_drop_target(List *name);
static void check_drop_owner(const RangeVar *relation, Oid relid, Oid oldrelid, void *arg);
static char *drop_branched(List *views, List *rest, DropBehavior behavior);
static void drop_storage(List *views, List *data, List *suffixes, List *others, DropBehavior behavior);
static char *name_in_use(Oid data);
static void add_storage_relation(ObjectAddresses *objects, Oid schema, const char *prefix, const char *suffix);
static ArrayType *oid_array_of(List *oids);
static void draw_from_sequence(ColumnChange *change, ColumnDef *column);
static Oid	serial_type_of(TypeName *type);
static void make_serial(ColumnChange *change, ColumnDef *column, Oid type);
static Constraint *nextval_default(const char *sequence);
static char *identity_sequence(Constraint *identity);
static void run_as_caller(const char *sql);
static void fill_dead_nulls(ColumnChange *change);
static void claim_constraint_names(ColumnChange *change);
static void fill_drawn(ColumnChange *change);
static void recompute_base(ColumnChange *change);
static void check_rewritten_indexes(ColumnChange *change);
static void end_change(ColumnChange *change);
static void own_serial_sequences(ColumnChange *change);
static Oid	relation_owner(Oid relid);

static int	bookkeeping_depth = 0;

#define COLUMN_KEY_PASS 8
#define LAST_PASS 9
#define OWNER_PASS 10

List *
rowbranch_alter_split(AlterTableStmt *stmt, List **column_keys)
{
	List	   *actions = NIL;
	List	   *cmds;
	Oid			view;

	*column_keys = NIL;
	if (stmt->relation == NULL || (list_length(stmt->cmds) < 2 && !has_column_key(stmt->cmds)))
		return NIL;
	foreach_node(AlterTableCmd, cmd, stmt->cmds)
	{
		if (action_pass(cmd) < 0)
			return NIL;
	}
	view = RangeVarGetRelid(stmt->relation, NoLock, true);
	if (!OidIsValid(view) || !OidIsValid(rowbranch_data_of(view)))
		return NIL;
	if (!object_ownercheck(RelationRelationId, view, GetUserId()))
		aclcheck_error(ACLCHECK_NOT_OWNER, OBJECT_TABLE, get_rel_name(view));
	LockRelationOid(view, split_lock_level(stmt->cmds));
	check_retyped_once(stmt->cmds);
	cmds = column_keys_apart(stmt->cmds, view, column_keys);
	for (int pass = 0; pass <= OWNER_PASS; pass++)
	{
		AlterTableStmt *rewriting = NULL;

		foreach_node(AlterTableCmd, cmd, cmds)
		{
			AlterTableStmt *action;

			if (split_pass(cmd) != pass)
				continue;
			if (rewriting != NULL)
			{
				rewriting->cmds = lappend(rewriting->cmds, copyObject(cmd));
				continue;
			}
			action = single_action(stmt, cmd);
			if (cmd->subtype == AT_AlterColumnType || cmd->subtype == AT_SetExpression)
				rewriting = action;
			actions = lappend(actions, action);
		}
	}
	if (list_length(actions) == 1 && list_length(stmt->cmds) > 1)
		return NIL;
	return actions;
}

bool
rowbranch_alter_splittable(List *cmds)
{
	foreach_node(AlterTableCmd, cmd, cmds)
	{
		if (action_pass(cmd) < 0)
			return false;
	}
	return true;
}

void
rowbranch_check_column_bases(AlterTableStmt *stmt, List *column_keys)
{
	Oid			view;

	if (column_keys == NIL)
		return;
	view = RangeVarGetRelid(stmt->relation, NoLock, false);
	foreach_node(Constraint, key, column_keys)
	{
		Oid			argtypes[3] = {REGCLASSOID, NAMEOID, BOOLOID};
		Datum		args[3];
		bool		is_unique = key->contype == CONSTR_UNIQUE;

		args[0] = ObjectIdGetDatum(view);
		args[1] = DirectFunctionCall1(namein, CStringGetDatum(strVal(linitial(is_unique ? key->keys : key->fk_attrs))));
		args[2] = BoolGetDatum(key->nulls_not_distinct);
		if (is_unique)
			rowbranch_bookkeeping("SELECT rowbranch.check_base_unique($1, $2, $3)", 3, argtypes, args);
		else
			rowbranch_check_keys_as_caller("SELECT rowbranch.check_base_references($1, $2)", 2, argtypes, args);
	}
}

void
rowbranch_refuse_mixed(Oid view)
{
	ereport(ERROR,
			(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
			 errmsg("ALTER TABLE on branched table \"%s\" cannot run these actions in one statement", get_rel_name(view)),
			 errdetail("Several actions in one statement may be ADD COLUMN, DROP COLUMN, ALTER COLUMN ... TYPE, SET EXPRESSION, "
					   "DROP EXPRESSION, SET DEFAULT, "
					   "DROP DEFAULT, SET NOT NULL, DROP NOT NULL, ADD CONSTRAINT ... CHECK, UNIQUE, NOT NULL, EXCLUDE or FOREIGN KEY, "
					   "DROP CONSTRAINT, VALIDATE CONSTRAINT, ENABLE and DISABLE TRIGGER, OWNER TO, SET and RESET "
					   "of storage parameters, ALTER COLUMN ... SET STATISTICS, SET STORAGE, SET COMPRESSION, SET and RESET of "
					   "attribute options, CLUSTER ON, SET WITHOUT CLUSTER, REPLICA IDENTITY, SET TABLESPACE, SET ACCESS METHOD, "
					   "SET LOGGED, SET UNLOGGED, and the identity actions ADD GENERATED, SET GENERATED, "
					   "SET <sequence option>, RESTART and DROP IDENTITY.")));
}

Datum
rowbranch_reserved_columns(PG_FUNCTION_ARGS)
{
	Datum		names[lengthof(reserved_columns)];

	for (int i = 0; i < lengthof(reserved_columns); i++)
		names[i] = DirectFunctionCall1(namein, CStringGetDatum(reserved_columns[i]));
	PG_RETURN_ARRAYTYPE_P(construct_array_builtin(names, lengthof(reserved_columns), NAMEOID));
}

ColumnChange *
rowbranch_alter_begin(AlterTableStmt *stmt)
{
	ColumnChange *change;
	List	   *dropped = NIL;
	List	   *converting = NIL;
	Oid			view;
	Oid			data;

	if (stmt->relation == NULL || !has_column_change(stmt))
		return NULL;
	view = RangeVarGetRelid(stmt->relation, NoLock, true);
	if (!OidIsValid(view))
		return NULL;
	data = rowbranch_data_of(view);
	if (!OidIsValid(data))
		return NULL;
	if (!object_ownercheck(RelationRelationId, view, GetUserId()))
		aclcheck_error(ACLCHECK_NOT_OWNER, OBJECT_TABLE, get_rel_name(view));
	LockRelationOid(view, AccessExclusiveLock);
	stmt = copyObject(stmt);
	change = palloc0(sizeof(ColumnChange));
	change->view = view;
	change->data = data;
	change->base = base_of(data);
	change->base_stmt = makeNode(AlterTableStmt);
	change->base_stmt->relation = makeRangeVar("rowbranch", get_rel_name(change->base), -1);
	change->base_stmt->objtype = OBJECT_TABLE;
	foreach_node(AlterTableCmd, cmd, stmt->cmds)
	{
		if (is_column_alter(cmd))
		{
			check_column_name(cmd->name, view);
			change->base_stmt->cmds = lappend(change->base_stmt->cmds, copyObject(cmd));
			if (cmd->subtype == AT_AlterColumnType)
			{
				change->retyped = lappend(change->retyped, cmd->name);
				converting = lappend(converting, cmd);
			}
		}
		else if (cmd->subtype == AT_AddColumn)
		{
			ColumnDef  *column = castNode(ColumnDef, cmd->def);

			check_reserved_column(column->colname);
			check_column_definition(column);
			if (get_attnum(data, column->colname) != InvalidAttrNumber)
				continue;
			check_constraint_names(view, data, column);
			draw_from_sequence(change, column);
			change->added = lappend(change->added, pstrdup(column->colname));
			change->base_stmt->cmds = lappend(change->base_stmt->cmds, base_column(column));
			if (is_stored_generated(column))
				change->generated = lappend(change->generated, pstrdup(column->colname));
		}
		else if (cmd->subtype == AT_SetExpression || cmd->subtype == AT_DropExpression)
		{
			check_column_name(cmd->name, view);
			if (cmd->subtype == AT_SetExpression)
			{
				if (is_virtual_column(data, cmd->name))
					change->base_stmt->cmds = lappend(change->base_stmt->cmds, copyObject(cmd));
				else
					change->recomputed = lappend(change->recomputed, pstrdup(cmd->name));
				converting = lcons(cmd, converting);
			}
		}
		else if (cmd->subtype == AT_DropColumn)
		{
			dropped = lappend(dropped, cmd->name);
			change->cascade |= cmd->behavior == DROP_CASCADE;
		}
		else
			rowbranch_refuse_mixed(view);
	}
	change->attnums = begin_change(change, dropped);
	check_key_conversion(change, converting);
	change->rewritten = copyObject(stmt);
	change->rewritten->relation = makeRangeVar("rowbranch", get_rel_name(data), stmt->relation->location);
	change->rewritten->relation->inh = stmt->relation->inh;
	name_column_checks(change);
	return change;
}

void
rowbranch_alter_run(ColumnChange *change, PlannedStmt *pstmt, const char *queryString, ParamListInfo params,
					QueryEnvironment *queryEnv)
{
	Oid			outer;

	PreventCommandIfReadOnly("ALTER TABLE");
	PreventCommandIfParallelMode("ALTER TABLE");
	PreventCommandDuringRecovery("ALTER TABLE");
	fill_dead_nulls(change);
	claim_constraint_names(change);
	outer = rowbranch_identity_adding(change->identities != NIL ? change->data : InvalidOid);
	PG_TRY();
	{
		alter_storage(change->rewritten, change->data, pstmt, queryString, params, queryEnv);
	}
	PG_FINALLY();
	{
		rowbranch_identity_adding(outer);
	}
	PG_END_TRY();
	if (change->base_stmt->cmds != NIL)
		alter_storage(change->base_stmt, change->base, pstmt, queryString, params, queryEnv);
	if (change->generated != NIL)
	{
		AlterTableStmt *plain = copyObject(change->base_stmt);

		plain->cmds = NIL;
		foreach_ptr(char, name, change->generated)
		{
			AlterTableCmd *cmd = makeNode(AlterTableCmd);

			cmd->subtype = AT_DropExpression;
			cmd->name = name;
			plain->cmds = lappend(plain->cmds, cmd);
		}
		alter_storage(plain, change->base, pstmt, queryString, params, queryEnv);
	}
	if (change->added != NIL)
		fill_drawn(change);
	if (change->recomputed != NIL)
		recompute_base(change);
}

static void
fill_dead_nulls(ColumnChange *change)
{
	foreach_node(AlterTableCmd, cmd, change->rewritten->cmds)
	{
		if (cmd->subtype == AT_SetNotNull)
			rowbranch_fill_dead_nulls(change->data, cmd->name);
		else if (cmd->subtype == AT_AddConstraint && castNode(Constraint, cmd->def)->contype == CONSTR_NOTNULL)
			rowbranch_fill_dead_nulls(change->data, strVal(linitial(castNode(Constraint, cmd->def)->keys)));
	}
}

static void
claim_constraint_names(ColumnChange *change)
{
	foreach_node(AlterTableCmd, cmd, change->rewritten->cmds)
	{
		ColumnDef  *column;

		if (cmd->subtype != AT_AddColumn)
			continue;
		column = castNode(ColumnDef, cmd->def);
		if (get_attnum(change->data, column->colname) != InvalidAttrNumber)
			continue;
		foreach_node(Constraint, constraint, column->constraints)
		{
			if (is_named_constraint_row(constraint))
				rowbranch_claim_constraint_name(change->view, change->data, constraint->conname);
		}
	}
}

void
rowbranch_alter_end(ColumnChange *change)
{
	check_rewritten_indexes(change);
	end_change(change);
	own_serial_sequences(change);
	foreach_ptr(char, name, change->always)
		rowbranch_identity_changed(change->view, name, "add", ATTRIBUTE_IDENTITY_ALWAYS);
}

Oid
rowbranch_owner_change_of(AlterTableStmt *stmt)
{
	bool		owner = false;
	bool		other = false;
	Oid			view;

	foreach_node(AlterTableCmd, cmd, stmt->cmds)
	{
		if (cmd->subtype == AT_ChangeOwner)
			owner = true;
		else
			other = true;
	}
	if (!owner || stmt->relation == NULL)
		return InvalidOid;
	view = RangeVarGetRelid(stmt->relation, NoLock, true);
	if (!OidIsValid(view) || !OidIsValid(rowbranch_data_of(view)))
		return InvalidOid;
	if (other)
		ereport(ERROR,
				(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
				 errmsg("ALTER TABLE on branched table \"%s\" can change the owner only in a statement of its own",
						get_rel_name(view))));
	return view;
}

void
rowbranch_owner_follow(Oid view)
{
	Oid			data = rowbranch_data_of(view);
	Oid			owner;

	CommandCounterIncrement();
	owner = relation_owner(view);
	ATExecChangeOwner(data, owner, true, AccessExclusiveLock);
	ATExecChangeOwner(base_of(data), owner, true, AccessExclusiveLock);
	CommandCounterIncrement();
}

Oid
rowbranch_rename_column_of(RenameStmt *stmt)
{
	Oid			view;
	Oid			data;

	if (stmt->renameType != OBJECT_COLUMN || stmt->relation == NULL)
		return InvalidOid;
	view = RangeVarGetRelid(stmt->relation, NoLock, true);
	if (!OidIsValid(view))
		return InvalidOid;
	data = rowbranch_data_of(view);
	if (!OidIsValid(data))
		return InvalidOid;
	if (!object_ownercheck(RelationRelationId, view, GetUserId()))
		aclcheck_error(ACLCHECK_NOT_OWNER, OBJECT_TABLE, get_rel_name(view));
	LockRelationOid(view, AccessExclusiveLock);
	if (get_attnum(view, stmt->subname) != InvalidAttrNumber)
		check_reserved_column(stmt->newname);
	if (get_attnum(view, stmt->subname) != InvalidAttrNumber && get_attnum(data, stmt->newname) != InvalidAttrNumber)
		ereport(ERROR,
				(errcode(ERRCODE_DUPLICATE_COLUMN),
				 errmsg("column \"%s\" of relation \"%s\" already exists", stmt->newname, get_rel_name(view))));
	return view;
}

void
rowbranch_rename_follow(Oid view, RenameStmt *stmt)
{
	Oid			argtypes[3] = {REGCLASSOID, NAMEOID, NAMEOID};
	Datum		args[3];

	CommandCounterIncrement();
	args[0] = ObjectIdGetDatum(view);
	args[1] = DirectFunctionCall1(namein, CStringGetDatum(stmt->subname));
	args[2] = DirectFunctionCall1(namein, CStringGetDatum(stmt->newname));
	rowbranch_bookkeeping("SELECT rowbranch.rename_column($1, $2, $3)", 3, argtypes, args);
}

Node *
rowbranch_drop_tables(DropStmt *stmt, char **in_use)
{
	List	   *views = NIL;
	List	   *rest = NIL;
	bool		branched = false;
	DropStmt   *remaining;

	if (stmt->removeType == OBJECT_VIEW)
		check_view_drop(stmt);
	if (stmt->removeType != OBJECT_TABLE)
		return (Node *) stmt;
	foreach_node(List, name, stmt->objects)
		branched |= is_branched_name(name);
	if (!branched)
		return (Node *) stmt;
	PreventCommandIfReadOnly("DROP TABLE");
	PreventCommandIfParallelMode("DROP TABLE");
	PreventCommandDuringRecovery("DROP TABLE");
	foreach_node(List, name, stmt->objects)
	{
		Oid			view = branched_drop_target(name);

		if (!OidIsValid(view))
			rest = lappend(rest, name);
		else if (!list_member_oid(views, view))
			views = lappend_oid(views, view);
	}
	if (views == NIL)
		return (Node *) stmt;
	*in_use = drop_branched(views, rest, stmt->behavior);
	if (rest == NIL)
		return NULL;
	remaining = copyObject(stmt);
	remaining->objects = rest;
	return (Node *) remaining;
}

static int
action_pass(AlterTableCmd *cmd)
{
	switch (cmd->subtype)
	{
		case AT_DropColumn:
		case AT_DropConstraint:
		case AT_DropNotNull:
		case AT_DropIdentity:
		case AT_DropExpression:
			return 0;
		case AT_AddIdentity:
			return 6;
		case AT_SetIdentity:
			return LAST_PASS;
		case AT_AlterColumnType:
			return 1;
		case AT_AddColumn:
			return 2;
		case AT_SetExpression:
			return 3;
		case AT_SetNotNull:
			return 4;
		case AT_ColumnDefault:
			return cmd->def != NULL ? 6 : 0;
		case AT_AddConstraint:
			switch (castNode(Constraint, cmd->def)->contype)
			{
				case CONSTR_UNIQUE:
				case CONSTR_EXCLUSION:
					return 5;
				case CONSTR_CHECK:
				case CONSTR_NOTNULL:
				case CONSTR_FOREIGN:
					return 7;
				default:
					return -1;
			}
		case AT_ChangeOwner:
			return OWNER_PASS;
		case AT_ValidateConstraint:
		case AT_EnableTrig:
		case AT_EnableAlwaysTrig:
		case AT_EnableReplicaTrig:
		case AT_DisableTrig:
		case AT_EnableTrigAll:
		case AT_DisableTrigAll:
		case AT_EnableTrigUser:
		case AT_DisableTrigUser:
		case AT_SetRelOptions:
		case AT_ResetRelOptions:
		case AT_SetStatistics:
		case AT_SetStorage:
		case AT_SetCompression:
		case AT_SetOptions:
		case AT_ResetOptions:
		case AT_ClusterOn:
		case AT_DropCluster:
		case AT_ReplicaIdentity:
		case AT_SetTableSpace:
		case AT_SetAccessMethod:
		case AT_SetLogged:
		case AT_SetUnLogged:
			return LAST_PASS;
		default:
			return -1;
	}
}

static int
split_pass(AlterTableCmd *cmd)
{
	if (cmd->subtype == AT_AddConstraint && castNode(Constraint, cmd->def)->contype == CONSTR_FOREIGN)
		return COLUMN_KEY_PASS;
	return action_pass(cmd);
}

static LOCKMODE
split_lock_level(List *cmds)
{
	foreach_node(AlterTableCmd, cmd, cmds)
	{
		if (cmd->subtype == AT_AddConstraint)
			return AccessExclusiveLock;
	}
	return AlterTableGetLockLevel(cmds);
}

static bool
has_column_key(List *cmds)
{
	foreach_node(AlterTableCmd, cmd, cmds)
	{
		if (cmd->subtype != AT_AddColumn)
			continue;
		foreach_node(Constraint, constraint, castNode(ColumnDef, cmd->def)->constraints)
		{
			if (is_unique_or_foreign(constraint))
				return true;
		}
	}
	return false;
}

List *
rowbranch_take_column_keys(ColumnDef *column, bool (*is_key) (Constraint *constraint))
{
	List	   *kept = NIL;
	List	   *actions = NIL;
	Constraint *key = NULL;

	foreach_node(Constraint, constraint, column->constraints)
	{
		if (is_key(constraint))
		{
			key = copyObject(constraint);
			actions = lappend(actions, column_key_action(key, column->colname));
		}
		else if (key != NULL && constraint->contype >= CONSTR_ATTR_DEFERRABLE)
			apply_key_attribute(key, constraint);
		else
		{
			key = NULL;
			kept = lappend(kept, constraint);
		}
	}
	column->constraints = kept;
	return actions;
}

static List *
column_keys_apart(List *cmds, Oid view, List **column_keys)
{
	List	   *apart = NIL;

	foreach_node(AlterTableCmd, cmd, cmds)
	{
		AlterTableCmd *bare;
		ColumnDef  *column;
		List	   *actions;

		if (cmd->subtype != AT_AddColumn)
		{
			apart = lappend(apart, cmd);
			continue;
		}
		bare = copyObject(cmd);
		column = castNode(ColumnDef, bare->def);
		actions = rowbranch_take_column_keys(column, is_unique_or_foreign);
		apart = lappend(apart, bare);
		if (cmd->missing_ok && get_attnum(view, column->colname) != InvalidAttrNumber)
			continue;
		foreach_node(AlterTableCmd, action, actions)
		{
			apart = lappend(apart, action);
			*column_keys = lappend(*column_keys, action->def);
		}
	}
	return apart;
}

static bool
is_unique_or_foreign(Constraint *constraint)
{
	return constraint->contype == CONSTR_UNIQUE || constraint->contype == CONSTR_FOREIGN;
}

static AlterTableCmd *
column_key_action(Constraint *key, const char *column)
{
	AlterTableCmd *cmd = makeNode(AlterTableCmd);

	if (key->contype == CONSTR_UNIQUE)
		key->keys = list_make1(makeString(pstrdup(column)));
	else
		key->fk_attrs = list_make1(makeString(pstrdup(column)));
	cmd->subtype = AT_AddConstraint;
	cmd->def = (Node *) key;
	return cmd;
}

static void
apply_key_attribute(Constraint *key, Constraint *attribute)
{
	switch (attribute->contype)
	{
		case CONSTR_ATTR_DEFERRABLE:
			key->deferrable = true;
			break;
		case CONSTR_ATTR_DEFERRED:
			key->initdeferred = true;
			break;
		case CONSTR_ATTR_ENFORCED:
		case CONSTR_ATTR_NOT_ENFORCED:
			if (key->contype != CONSTR_FOREIGN)
				ereport(ERROR,
						(errcode(ERRCODE_SYNTAX_ERROR),
						 errmsg("misplaced %s clause", attribute->contype == CONSTR_ATTR_ENFORCED ? "ENFORCED" : "NOT ENFORCED")));
			key->is_enforced = attribute->contype == CONSTR_ATTR_ENFORCED;
			key->skip_validation = !key->is_enforced;
			key->initially_valid = key->is_enforced;
			break;
		default:
			break;
	}
}

static bool
is_stored_generated(ColumnDef *column)
{
	foreach_node(Constraint, constraint, column->constraints)
	{
		if (constraint->contype == CONSTR_GENERATED && constraint->generated_kind == ATTRIBUTE_GENERATED_STORED)
			return true;
	}
	return false;
}

static bool
is_virtual_column(Oid data, const char *name)
{
	AttrNumber	attnum = get_attnum(data, name);
	Relation	rel;
	bool		is_virtual;

	if (attnum <= 0)
		return false;
	rel = relation_open(data, AccessShareLock);
	is_virtual = TupleDescAttr(RelationGetDescr(rel), attnum - 1)->attgenerated == ATTRIBUTE_GENERATED_VIRTUAL;
	relation_close(rel, AccessShareLock);
	return is_virtual;
}

static void
check_retyped_once(List *cmds)
{
	List	   *retyped = NIL;

	foreach_node(AlterTableCmd, cmd, cmds)
	{
		if (cmd->subtype != AT_AlterColumnType)
			continue;
		if (list_member(retyped, makeString(cmd->name)))
			ereport(ERROR,
					(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
					 errmsg("cannot alter type of column \"%s\" twice", cmd->name)));
		retyped = lappend(retyped, makeString(cmd->name));
	}
}

static AlterTableStmt *
single_action(AlterTableStmt *stmt, AlterTableCmd *cmd)
{
	AlterTableStmt *single = makeNode(AlterTableStmt);

	single->relation = copyObject(stmt->relation);
	single->objtype = stmt->objtype;
	single->missing_ok = stmt->missing_ok;
	single->cmds = list_make1(copyObject(cmd));
	return single;
}

static bool
has_column_change(AlterTableStmt *stmt)
{
	foreach_node(AlterTableCmd, cmd, stmt->cmds)
	{
		switch (cmd->subtype)
		{
			case AT_AddColumn:
			case AT_DropColumn:
			case AT_SetNotNull:
			case AT_DropNotNull:
			case AT_AlterColumnType:
			case AT_SetStatistics:
			case AT_SetStorage:
			case AT_SetExpression:
			case AT_DropExpression:
				return true;
			default:
				break;
		}
	}
	return false;
}

static bool
is_column_alter(AlterTableCmd *cmd)
{
	return cmd->subtype == AT_SetNotNull || cmd->subtype == AT_DropNotNull || cmd->subtype == AT_AlterColumnType;
}

static void
check_column_name(const char *name, Oid view)
{
	if (strcmp(name, "rb_branch") == 0 || strcmp(name, "rb_seq") == 0 || strcmp(name, "rb_dead") == 0)
		ereport(ERROR,
				(errcode(ERRCODE_UNDEFINED_COLUMN),
				 errmsg("column \"%s\" of relation \"%s\" does not exist", name, get_rel_name(view))));
}

static void
check_reserved_column(const char *name)
{
	StringInfoData names;

	for (int i = 0; i < lengthof(reserved_columns); i++)
	{
		if (strcmp(name, reserved_columns[i]) != 0)
			continue;
		initStringInfo(&names);
		for (int j = 0; j < lengthof(reserved_columns); j++)
			appendStringInfo(&names, "%s%s", j == 0 ? "" : ", ", reserved_columns[j]);
		ereport(ERROR,
				(errcode(ERRCODE_DUPLICATE_COLUMN),
				 errmsg("column name \"%s\" conflicts with a column name that branches use", name),
				 errdetail("A branched table cannot have a column named %s.", names.data)));
	}
}

static void
check_column_definition(ColumnDef *column)
{
	foreach_node(Constraint, constraint, column->constraints)
	{
		bool		refused;

		switch (constraint->contype)
		{
			case CONSTR_PRIMARY:
			case CONSTR_UNIQUE:
			case CONSTR_FOREIGN:
			case CONSTR_EXCLUSION:
				refused = true;
				break;
			default:
				refused = false;
				break;
		}
		if (refused)
			ereport(ERROR,
					(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
					 errmsg("column \"%s\" cannot be added to a branched table with this constraint", column->colname),
					 errdetail("A branched table takes new columns with DEFAULT, NOT NULL, NULL, CHECK, COLLATE, UNIQUE, "
							   "REFERENCES, identity and GENERATED ALWAYS AS (...).")));
	}
}

static void
check_constraint_names(Oid view, Oid data, ColumnDef *column)
{
	foreach_node(Constraint, constraint, column->constraints)
	{
		if (is_named_constraint_row(constraint))
			rowbranch_check_constraint_name(view, data, constraint->conname);
	}
}

static bool
is_named_constraint_row(Constraint *constraint)
{
	return constraint->conname != NULL && (constraint->contype == CONSTR_CHECK || constraint->contype == CONSTR_NOTNULL);
}

static AlterTableCmd *
base_column(ColumnDef *column)
{
	ColumnDef  *copy = copyObject(column);
	AlterTableCmd *cmd = makeNode(AlterTableCmd);

	copy->constraints = NIL;
	foreach_node(Constraint, constraint, column->constraints)
	{
		if (constraint->contype == CONSTR_DEFAULT)
			copy->constraints = lappend(copy->constraints, copyObject(constraint));
		else if (constraint->contype == CONSTR_GENERATED)
			copy->constraints = lappend(copy->constraints, copyObject(constraint));
		else if (constraint->contype == CONSTR_IDENTITY)
			copy->constraints = lappend(copy->constraints, nextval_default(identity_sequence(constraint)));
	}
	cmd->subtype = AT_AddColumn;
	cmd->def = (Node *) copy;
	return cmd;
}

static void
draw_from_sequence(ColumnChange *change, ColumnDef *column)
{
	Oid			serial_type = serial_type_of(column->typeName);

	if (OidIsValid(serial_type))
		make_serial(change, column, serial_type);
	foreach_node(Constraint, constraint, column->constraints)
	{
		if (constraint->contype != CONSTR_IDENTITY)
			continue;
		change->identities = lappend(change->identities, pstrdup(column->colname));
		if (constraint->generated_when == ATTRIBUTE_IDENTITY_ALWAYS)
			change->always = lappend(change->always, pstrdup(column->colname));
		constraint->generated_when = ATTRIBUTE_IDENTITY_BY_DEFAULT;
		constraint->options = rowbranch_storage_sequence_options(change->view, column->colname, constraint->options,
																 get_rel_namespace(change->view));
	}
}

static Oid
serial_type_of(TypeName *type)
{
	char	   *name;

	if (type == NULL || type->pct_type || type->arrayBounds != NIL)
		return InvalidOid;
	if (list_length(type->names) == 2 && strcmp(strVal(linitial(type->names)), "pg_catalog") == 0)
		name = strVal(lsecond(type->names));
	else if (list_length(type->names) == 1)
		name = strVal(linitial(type->names));
	else
		return InvalidOid;
	if (strcmp(name, "smallserial") == 0 || strcmp(name, "serial2") == 0)
		return INT2OID;
	if (strcmp(name, "serial") == 0 || strcmp(name, "serial4") == 0)
		return INT4OID;
	if (strcmp(name, "bigserial") == 0 || strcmp(name, "serial8") == 0)
		return INT8OID;
	return InvalidOid;
}

static void
make_serial(ColumnChange *change, ColumnDef *column, Oid type)
{
	Oid			namespace = get_rel_namespace(change->view);
	Oid			owner = relation_owner(change->view);
	char	   *name = ChooseRelationName(get_rel_name(change->view), column->colname, "seq", namespace, false);
	char	   *qualified = quote_qualified_identifier(get_namespace_name(namespace), name);
	Oid			sequence;

	run_as_caller(psprintf("CREATE SEQUENCE %s AS %s", qualified, format_type_be(type)));
	sequence = get_relname_relid(name, namespace);
	if (relation_owner(sequence) != owner)
		run_as_caller(psprintf("ALTER SEQUENCE %s OWNER TO %s", qualified, quote_identifier(GetUserNameFromId(owner, false))));
	column->typeName = makeTypeNameFromOid(type, -1);
	column->constraints = lappend(column->constraints, nextval_default(qualified));
	column->constraints = lappend(column->constraints, makeNotNullConstraint(makeString(pstrdup(column->colname))));
	change->serial_sequences = lappend_oid(change->serial_sequences, sequence);
	change->serial_columns = lappend(change->serial_columns, pstrdup(column->colname));
}

static Constraint *
nextval_default(const char *sequence)
{
	A_Const    *name = makeNode(A_Const);
	TypeCast   *cast = makeNode(TypeCast);
	Constraint *constraint = makeNode(Constraint);

	name->val.node.type = T_String;
	name->val.sval.sval = pstrdup(sequence);
	name->location = -1;
	cast->typeName = SystemTypeName("regclass");
	cast->arg = (Node *) name;
	cast->location = -1;
	constraint->contype = CONSTR_DEFAULT;
	constraint->location = -1;
	constraint->raw_expr = (Node *) makeFuncCall(SystemFuncName("nextval"), list_make1(cast), COERCE_EXPLICIT_CALL, -1);
	return constraint;
}

static char *
identity_sequence(Constraint *identity)
{
	foreach_node(DefElem, option, identity->options)
	{
		List	   *names;

		if (strcmp(option->defname, "sequence_name") != 0)
			continue;
		names = castNode(List, option->arg);
		if (list_length(names) == 1)
			names = list_make2(makeString("rowbranch"), linitial(names));
		return NameListToQuotedString(names);
	}
	elog(ERROR, "identity column has no sequence name");
}

static void
run_as_caller(const char *sql)
{
	if (SPI_connect() != SPI_OK_CONNECT)
		elog(ERROR, "SPI_connect failed");
	if (SPI_execute(sql, false, 0) != SPI_OK_UTILITY)
		elog(ERROR, "%s failed", sql);
	SPI_finish();
}

static void
name_column_checks(ColumnChange *change)
{
	List	   *taken = NIL;

	foreach_node(AlterTableCmd, cmd, change->rewritten->cmds)
	{
		ColumnDef  *column;

		if (cmd->subtype != AT_AddColumn)
			continue;
		column = castNode(ColumnDef, cmd->def);
		if (get_attnum(change->data, column->colname) != InvalidAttrNumber)
			continue;
		foreach_node(Constraint, constraint, column->constraints)
		{
			if (constraint->contype != CONSTR_CHECK)
				continue;
			if (constraint->conname == NULL)
				constraint->conname = rowbranch_check_name(change->view, change->data, check_column(constraint->raw_expr), taken);
			taken = lappend(taken, makeString(constraint->conname));
		}
	}
}

static char *
check_column(Node *expr)
{
	List	   *columns = NIL;

	column_refs(expr, &columns);
	if (list_length(columns) != 1 || !IsA(linitial(columns), String))
		return NULL;
	return strVal(linitial(columns));
}

static bool
column_refs(Node *node, List **columns)
{
	if (node == NULL)
		return false;
	if (IsA(node, ColumnRef))
	{
		Node	   *field = llast(castNode(ColumnRef, node)->fields);

		if (!list_member(*columns, field))
			*columns = lappend(*columns, field);
		return false;
	}
	return raw_expression_tree_walker(node, column_refs, columns);
}

static Datum
begin_change(ColumnChange *change, List *dropped)
{
	Oid			argtypes[5] = {REGCLASSOID, TEXTARRAYOID, TEXTARRAYOID, TEXTARRAYOID, BOOLOID};
	Datum		args[5];

	args[0] = ObjectIdGetDatum(change->view);
	args[1] = PointerGetDatum(text_array_of(dropped));
	args[2] = PointerGetDatum(text_array_of(change->retyped));
	args[3] = PointerGetDatum(text_array_of(change->recomputed));
	args[4] = BoolGetDatum(change->cascade);
	return rowbranch_bookkeeping("SELECT rowbranch.alter_begin($1, $2, $3, $4, $5)", 5, argtypes, args);
}

static ArrayType *
text_array_of(List *names)
{
	Datum	   *items = palloc(sizeof(Datum) * Max(list_length(names), 1));
	int			i = 0;

	foreach_ptr(char, name, names)
		items[i++] = CStringGetTextDatum(name);
	return construct_array_builtin(items, i, TEXTOID);
}

static void
check_key_conversion(ColumnChange *change, List *converting)
{
	Relation	rel;
	List	   *columns = NIL;
	List	   *conversions = NIL;
	Oid			argtypes[3] = {REGCLASSOID, TEXTARRAYOID, TEXTARRAYOID};
	Datum		args[3];
	Datum		queries;
	Datum	   *texts;
	int			ntexts;
	char	  **found;

	if (converting == NIL)
		return;
	rel = relation_open(change->data, AccessShareLock);
	foreach_node(AlterTableCmd, cmd, converting)
	{
		char	   *conversion;

		if (cmd->subtype == AT_SetExpression && !is_computed(rel, cmd->name))
			continue;
		conversion = conversion_sql(rel, cmd);
		if (conversion == NULL)
		{
			relation_close(rel, AccessShareLock);
			return;
		}
		columns = lappend(columns, cmd->name);
		conversions = lappend(conversions, conversion);
	}
	relation_close(rel, AccessShareLock);
	args[0] = ObjectIdGetDatum(change->view);
	args[1] = PointerGetDatum(text_array_of(columns));
	args[2] = PointerGetDatum(text_array_of(conversions));
	queries = rowbranch_bookkeeping("SELECT rowbranch.key_conversion_sql($1, $2, $3)", 3, argtypes, args);
	if (queries == (Datum) 0)
		return;
	deconstruct_array_builtin(DatumGetArrayTypeP(queries), TEXTOID, &texts, NULL, &ntexts);
	Assert(ntexts == 4);
	found = first_row(TextDatumGetCString(texts[0]), 1);
	if (found != NULL)
		ereport(ERROR,
				(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
				 change->retyped != NIL ?
				 errmsg("cannot change the type of the primary key of table %s: the conversion gives the stored versions of key (%s)=(%s) different values",
						get_rel_name(change->view), TextDatumGetCString(texts[3]), found[0]) :
				 errmsg("cannot change the expression of the primary key of table %s: it gives the stored versions of key (%s)=(%s) different values",
						get_rel_name(change->view), TextDatumGetCString(texts[3]), found[0]),
				 errdetail("A branch's own version of a row would no longer hide the version its parent holds.")));
	found = first_row(TextDatumGetCString(texts[1]), 2);
	if (found != NULL)
		ereport(ERROR,
				(errcode(ERRCODE_UNIQUE_VIOLATION),
				 errmsg("could not create unique index \"%s\"", TextDatumGetCString(texts[2])),
				 errdetail("Key (%s)=(%s) is duplicated on branch %s.", TextDatumGetCString(texts[3]), found[1],
						   quote_literal_cstr(found[0]))));
}

static char *
conversion_sql(Relation rel, AlterTableCmd *cmd)
{
	HeapTuple	tuple = SearchSysCacheCopyAttName(RelationGetRelid(rel), cmd->name);
	Form_pg_attribute attribute;
	Node	   *value;
	int			save_nestlevel;
	char	   *text;

	if (!HeapTupleIsValid(tuple))
		return NULL;
	attribute = (Form_pg_attribute) GETSTRUCT(tuple);
	if (cmd->subtype == AT_SetExpression)
		value = recomputed_value(rel, cmd, attribute);
	else
		value = retyped_value(rel, cmd, attribute);
	if (value == NULL)
		return NULL;
	save_nestlevel = NewGUCNestLevel();
	RestrictSearchPath();
	text = deparse_expression(value, deparse_context_for("d", RelationGetRelid(rel)), true, true);
	AtEOXact_GUC(false, save_nestlevel);
	return text;
}

static Node *
retyped_value(Relation rel, AlterTableCmd *cmd, Form_pg_attribute attribute)
{
	ColumnDef  *def = castNode(ColumnDef, cmd->def);
	ParseState *pstate;
	Oid			targettype;
	int32		targettypmod;
	Node	   *transform;

	if (attribute->attgenerated != '\0' && def->raw_default != NULL)
		return NULL;
	pstate = column_parsestate(rel);
	typenameTypeIdAndMod(pstate, def->typeName, &targettype, &targettypmod);
	if (def->raw_default != NULL)
		transform = transformExpr(pstate, copyObject(def->raw_default), EXPR_KIND_ALTER_COL_TRANSFORM);
	else
		transform = (Node *) makeVar(1, attribute->attnum, attribute->atttypid, attribute->atttypmod,
									 attribute->attcollation, 0);
	transform = coerce_to_target_type(pstate, transform, exprType(transform), targettype, targettypmod,
									  COERCION_ASSIGNMENT, COERCE_IMPLICIT_CAST, -1);
	if (transform != NULL)
		assign_expr_collations(pstate, transform);
	return transform;
}

static Node *
recomputed_value(Relation rel, AlterTableCmd *cmd, Form_pg_attribute attribute)
{
	Node	   *expr = cookDefault(column_parsestate(rel), copyObject(cmd->def), attribute->atttypid,
								   attribute->atttypmod, NameStr(attribute->attname), attribute->attgenerated);

	return reads_system_column(expr) ? NULL : expr;
}

static ParseState *
column_parsestate(Relation rel)
{
	ParseState *pstate = make_parsestate(NULL);

	addNSItemToQuery(pstate, addRangeTableEntryForRelation(pstate, rel, AccessShareLock, NULL, false, true), false, true, true);
	return pstate;
}

static bool
reads_system_column(Node *expr)
{
	Bitmapset  *attnums = NULL;

	pull_varattnos(expr, 1, &attnums);
	return bms_next_member(attnums, -1) >= 0 && bms_next_member(attnums, -1) < -FirstLowInvalidHeapAttributeNumber;
}

static bool
is_computed(Relation rel, const char *name)
{
	AttrNumber	attnum = get_attnum(RelationGetRelid(rel), name);

	return attnum != InvalidAttrNumber && TupleDescAttr(RelationGetDescr(rel), attnum - 1)->attgenerated == ATTRIBUTE_GENERATED_STORED;
}

static char **
first_row(const char *sql, int columns)
{
	MemoryContext caller = CurrentMemoryContext;
	char	  **values = NULL;
	Oid			save_userid;
	int			save_sec_context;
	int			save_nestlevel;
	SPIPlanPtr	plan;

	if (SPI_connect() != SPI_OK_CONNECT)
		elog(ERROR, "SPI_connect failed");
	GetUserIdAndSecContext(&save_userid, &save_sec_context);
	SetUserIdAndSecContext(rowbranch_extension_owner(),
						   save_sec_context | SECURITY_LOCAL_USERID_CHANGE | SECURITY_RESTRICTED_OPERATION);
	save_nestlevel = NewGUCNestLevel();
	RestrictSearchPath();
	plan = SPI_prepare(sql, 0, NULL);
	SetUserIdAndSecContext(save_userid, save_sec_context);
	if (plan == NULL)
		elog(ERROR, "SPI_prepare failed for %s", sql);
	if (SPI_execute_plan(plan, NULL, NULL, false, 1) != SPI_OK_SELECT)
		elog(ERROR, "%s did not run as a query", sql);
	AtEOXact_GUC(false, save_nestlevel);
	if (SPI_processed > 0)
	{
		values = MemoryContextAlloc(caller, sizeof(char *) * columns);
		for (int i = 0; i < columns; i++)
		{
			char	   *value = SPI_getvalue(SPI_tuptable->vals[0], SPI_tuptable->tupdesc, i + 1);

			values[i] = MemoryContextStrdup(caller, value != NULL ? value : "null");
		}
	}
	SPI_finish();
	return values;
}

static void
check_view_drop(DropStmt *stmt)
{
	if (bookkeeping_depth > 0)
		return;
	foreach_node(List, name, stmt->objects)
	{
		if (is_branched_name(name))
			ereport(ERROR,
					(errcode(ERRCODE_WRONG_OBJECT_TYPE),
					 errmsg("\"%s\" is not a view", makeRangeVarFromNameList(name)->relname),
					 errhint("Use DROP TABLE to remove a table.")));
	}
}

static bool
is_branched_name(List *name)
{
	Oid			relid = RangeVarGetRelid(makeRangeVarFromNameList(name), NoLock, true);

	return OidIsValid(relid) && OidIsValid(rowbranch_data_of(relid));
}

static Oid
branched_drop_target(List *name)
{
	Oid			view;

	if (!is_branched_name(name))
		return InvalidOid;
	view = RangeVarGetRelidExtended(makeRangeVarFromNameList(name), AccessExclusiveLock, RVR_MISSING_OK,
									check_drop_owner, NULL);
	if (!OidIsValid(view) || !OidIsValid(rowbranch_data_of(view)))
		return InvalidOid;
	return view;
}

static void
check_drop_owner(const RangeVar *relation, Oid relid, Oid oldrelid, void *arg)
{
	HeapTuple	tuple;
	Oid			schema;

	if (!OidIsValid(relid))
		return;
	tuple = SearchSysCache1(RELOID, ObjectIdGetDatum(relid));
	if (!HeapTupleIsValid(tuple))
		return;
	schema = ((Form_pg_class) GETSTRUCT(tuple))->relnamespace;
	ReleaseSysCache(tuple);
	if (!object_ownercheck(RelationRelationId, relid, GetUserId()) &&
		!object_ownercheck(NamespaceRelationId, schema, GetUserId()))
		aclcheck_error(ACLCHECK_NOT_OWNER, OBJECT_TABLE, relation->relname);
}

static char *
drop_branched(List *views, List *rest, DropBehavior behavior)
{
	List	   *data = NIL;
	List	   *suffixes = NIL;
	List	   *others = NIL;
	char	   *in_use = NULL;

	foreach_oid(view, views)
	{
		Oid			table = rowbranch_data_of(view);

		if (in_use == NULL)
			in_use = name_in_use(table);
		data = lappend_oid(data, table);
		suffixes = lappend(suffixes, get_rel_name(table) + strlen("data_"));
	}
	foreach_node(List, name, rest)
	{
		Oid			relid = RangeVarGetRelid(makeRangeVarFromNameList(name), NoLock, true);

		if (OidIsValid(relid))
			others = lappend_oid(others, relid);
	}
	drop_storage(views, data, suffixes, others, behavior);
	return in_use;
}

static char *
name_in_use(Oid data)
{
	Oid			argtypes[1] = {REGCLASSOID};
	Datum		args[1];

	if (!rowbranch_is_in_use(data))
		return NULL;
	args[0] = ObjectIdGetDatum(data);
	return TextDatumGetCString(rowbranch_bookkeeping("SELECT rowbranch.user_name($1)", 1, argtypes, args));
}

static void
drop_storage(List *views, List *data, List *suffixes, List *others, DropBehavior behavior)
{
	ObjectAddresses *objects = new_object_addresses();
	Oid			schema = get_namespace_oid("rowbranch", false);
	Datum	   *data_oids = palloc(sizeof(Datum) * Max(list_length(data), 1));
	Datum	   *suffix_texts = palloc(sizeof(Datum) * Max(list_length(data), 1));
	Datum	   *other_oids = palloc(sizeof(Datum) * Max(list_length(others), 1));
	Oid			argtypes[4] = {OIDARRAYOID, TEXTARRAYOID, OIDARRAYOID, BOOLOID};
	Datum		args[4];
	Datum	   *functions;
	int			ndata = 0;
	int			nothers = 0;
	int			nfunctions;
	ObjectAddress object;
	ListCell   *table;
	ListCell   *suffix;
	Datum		dropped = (Datum) 0;
	bool		outer;

	foreach_oid(view, views)
	{
		ObjectAddressSet(object, RelationRelationId, view);
		add_exact_object_address(&object, objects);
	}
	forboth(table, data, suffix, suffixes)
	{
		add_storage_relation(objects, schema, "data_", lfirst(suffix));
		add_storage_relation(objects, schema, "base_", lfirst(suffix));
		data_oids[ndata] = ObjectIdGetDatum(lfirst_oid(table));
		suffix_texts[ndata++] = CStringGetTextDatum(lfirst(suffix));
	}
	foreach_oid(relid, others)
		other_oids[nothers++] = ObjectIdGetDatum(relid);
	args[0] = PointerGetDatum(construct_array_builtin(data_oids, ndata, OIDOID));
	args[1] = PointerGetDatum(construct_array_builtin(suffix_texts, ndata, TEXTOID));
	args[2] = PointerGetDatum(construct_array_builtin(other_oids, nothers, OIDOID));
	args[3] = BoolGetDatum(behavior == DROP_CASCADE);
	outer = rowbranch_dropping_tables(true);
	PG_TRY();
	{
		dropped = rowbranch_bookkeeping("SELECT rowbranch.drop_tables($1, $2, $3, $4)", 4, argtypes, args);
	}
	PG_FINALLY();
	{
		rowbranch_dropping_tables(outer);
	}
	PG_END_TRY();
	deconstruct_array_builtin(DatumGetArrayTypeP(dropped), OIDOID, &functions, NULL, &nfunctions);
	for (int i = 0; i < nfunctions; i++)
	{
		ObjectAddressSet(object, ProcedureRelationId, DatumGetObjectId(functions[i]));
		add_exact_object_address(&object, objects);
	}
	CommandCounterIncrement();
	performMultipleDeletions(objects, behavior, 0);
	CommandCounterIncrement();
}

static void
add_storage_relation(ObjectAddresses *objects, Oid schema, const char *prefix, const char *suffix)
{
	Oid			relid = get_relname_relid(psprintf("%s%s", prefix, suffix), schema);
	ObjectAddress object;

	if (!OidIsValid(relid))
		return;
	ObjectAddressSet(object, RelationRelationId, relid);
	add_exact_object_address(&object, objects);
}

DropReach *
rowbranch_drop_reach(Node *stmt)
{
	List	   *schemas = NIL;
	List	   *roles = NIL;
	DropReach  *reach;
	Oid			argtypes[2] = {OIDARRAYOID, OIDARRAYOID};
	Datum		args[2];
	Datum	   *tables;
	int			ntables;

	if (!OidIsValid(get_extension_oid("pg_rowbranch", true)))
		return NULL;
	reach = palloc0(sizeof(DropReach));
	if (IsA(stmt, DropOwnedStmt))
	{
		reach->behavior = ((DropOwnedStmt *) stmt)->behavior;
		foreach_node(RoleSpec, role, ((DropOwnedStmt *) stmt)->roles)
		{
			Oid			roleid = get_rolespec_oid(role, true);

			if (OidIsValid(roleid))
				roles = lappend_oid(roles, roleid);
		}
	}
	else
	{
		reach->behavior = ((DropStmt *) stmt)->behavior;
		foreach_node(String, name, ((DropStmt *) stmt)->objects)
		{
			Oid			schema = get_namespace_oid(strVal(name), true);

			if (OidIsValid(schema))
				schemas = lappend_oid(schemas, schema);
		}
	}
	args[0] = PointerGetDatum(oid_array_of(schemas));
	args[1] = PointerGetDatum(oid_array_of(roles));
	deconstruct_array_builtin(DatumGetArrayTypeP(rowbranch_bookkeeping(
																	   "SELECT coalesce(array_agg(e.data_rel::oid ORDER BY e.data_rel), '{}') FROM rowbranch.enabled e "
																	   "JOIN pg_catalog.pg_class v ON v.oid = e.user_rel "
																	   "JOIN pg_catalog.pg_namespace n ON n.oid = v.relnamespace "
																	   "WHERE v.relnamespace = ANY ($1) OR v.relowner = ANY ($2) OR n.nspowner = ANY ($2)",
																	   2, argtypes, args)),
							  OIDOID, &tables, NULL, &ntables);
	for (int i = 0; i < ntables; i++)
	{
		Oid			table = DatumGetObjectId(tables[i]);

		reach->data = lappend_oid(reach->data, table);
		reach->suffixes = lappend(reach->suffixes, get_rel_name(table) + strlen("data_"));
		reach->in_use = lappend(reach->in_use, name_in_use(table));
	}
	return reach;
}

void
rowbranch_drop_reached(DropReach *reach)
{
	List	   *data = NIL;
	List	   *suffixes = NIL;
	Oid			argtypes[1] = {OIDARRAYOID};
	Datum		args[1];
	Datum	   *gone;
	int			ngone;
	char	   *in_use = NULL;
	ListCell   *table;
	ListCell   *suffix;
	ListCell   *name;

	if (reach == NULL || reach->data == NIL || !OidIsValid(get_extension_oid("pg_rowbranch", true)))
		return;
	args[0] = PointerGetDatum(oid_array_of(reach->data));
	deconstruct_array_builtin(DatumGetArrayTypeP(rowbranch_bookkeeping(
																	   "SELECT coalesce(array_agg(e.data_rel::oid), '{}') FROM rowbranch.enabled e "
																	   "WHERE e.data_rel::oid = ANY ($1) "
																	   "AND NOT EXISTS (SELECT 1 FROM pg_catalog.pg_class c WHERE c.oid = e.user_rel)",
																	   1, argtypes, args)),
							  OIDOID, &gone, NULL, &ngone);
	forthree(table, reach->data, suffix, reach->suffixes, name, reach->in_use)
	{
		for (int i = 0; i < ngone; i++)
		{
			if (DatumGetObjectId(gone[i]) != lfirst_oid(table))
				continue;
			if (in_use == NULL)
				in_use = lfirst(name);
			data = lappend_oid(data, lfirst_oid(table));
			suffixes = lappend(suffixes, lfirst(suffix));
		}
	}
	if (data != NIL)
		drop_storage(NIL, data, suffixes, NIL, reach->behavior);
	if (in_use != NULL)
		rowbranch_refuse_in_use(in_use, "DROP TABLE");
}

static ArrayType *
oid_array_of(List *oids)
{
	Datum	   *items = palloc(sizeof(Datum) * Max(list_length(oids), 1));
	int			i = 0;

	foreach_oid(oid, oids)
		items[i++] = ObjectIdGetDatum(oid);
	return construct_array_builtin(items, i, OIDOID);
}

void
alter_storage(AlterTableStmt *stmt, Oid relid, PlannedStmt *pstmt, const char *queryString,
			  ParamListInfo params, QueryEnvironment *queryEnv)
{
	AlterTableUtilityContext context;
	LOCKMODE	lockmode = AlterTableGetLockLevel(stmt->cmds);

	LockRelationOid(relid, lockmode);
	context.pstmt = pstmt;
	context.queryString = queryString;
	context.relid = relid;
	context.params = params;
	context.queryEnv = queryEnv;
	AlterTable(stmt, lockmode, &context);
	CommandCounterIncrement();
}

static void
fill_drawn(ColumnChange *change)
{
	Oid			argtypes[2] = {REGCLASSOID, TEXTARRAYOID};
	Datum		args[2];

	args[0] = ObjectIdGetDatum(change->view);
	args[1] = PointerGetDatum(text_array_of(change->added));
	rowbranch_bookkeeping("SELECT rowbranch.fill_drawn($1, $2)", 2, argtypes, args);
}

static void
recompute_base(ColumnChange *change)
{
	Oid			argtypes[2] = {REGCLASSOID, TEXTARRAYOID};
	Datum		args[2];
	Datum		update;

	args[0] = ObjectIdGetDatum(change->view);
	args[1] = PointerGetDatum(text_array_of(change->recomputed));
	update = rowbranch_bookkeeping("SELECT rowbranch.recompute_base_sql($1, $2)", 2, argtypes, args);
	if (update == (Datum) 0)
		return;
	if (SPI_connect() != SPI_OK_CONNECT)
		elog(ERROR, "SPI_connect failed");
	if (SPI_execute(TextDatumGetCString(update), false, 0) != SPI_OK_UPDATE)
		elog(ERROR, "recomputing the generated columns of the base table failed");
	SPI_finish();
	CommandCounterIncrement();
}

static void
check_rewritten_indexes(ColumnChange *change)
{
	List	   *rewritten = list_concat_copy(change->retyped, change->recomputed);
	Oid			argtypes[2] = {REGCLASSOID, TEXTARRAYOID};
	Datum		args[2];

	if (rewritten == NIL)
		return;
	args[0] = ObjectIdGetDatum(change->view);
	args[1] = PointerGetDatum(text_array_of(rewritten));
	rowbranch_bookkeeping_as_owner(change->view, "SELECT rowbranch.check_retyped_indexes($1, $2)", 2, argtypes, args);
}

static void
end_change(ColumnChange *change)
{
	Oid			argtypes[3] = {REGCLASSOID, INT2ARRAYOID, BOOLOID};
	Datum		args[3];
	RemadeView	outer = rowbranch_remaking_view((RemadeView) {.data = change->data, .view = change->view});

	args[0] = ObjectIdGetDatum(change->view);
	args[1] = change->attnums;
	args[2] = BoolGetDatum(change->cascade);
	PG_TRY();
	{
		rowbranch_bookkeeping("SELECT rowbranch.alter_end($1, $2, $3)", 3, argtypes, args);
	}
	PG_FINALLY();
	{
		rowbranch_remaking_view(outer);
	}
	PG_END_TRY();
}

static void
own_serial_sequences(ColumnChange *change)
{
	ListCell   *sequence;
	ListCell   *column;

	forboth(sequence, change->serial_sequences, column, change->serial_columns)
	{
		Oid			argtypes[3] = {REGCLASSOID, REGCLASSOID, NAMEOID};
		Datum		args[3];

		args[0] = ObjectIdGetDatum(lfirst_oid(sequence));
		args[1] = ObjectIdGetDatum(change->view);
		args[2] = DirectFunctionCall1(namein, CStringGetDatum(lfirst(column)));
		rowbranch_bookkeeping("SELECT rowbranch.own_sequences(ARRAY[ARRAY[$1::oid::text, $3::text]], $2)", 3, argtypes, args);
	}
}

Oid
base_of(Oid data)
{
	char	   *name = psprintf("base_%s", get_rel_name(data) + strlen("data_"));
	Oid			base = get_relname_relid(name, get_rel_namespace(data));

	if (!OidIsValid(base))
		elog(ERROR, "branched table \"%s\" has no base table", get_rel_name(data));
	return base;
}

static Oid
relation_owner(Oid relid)
{
	HeapTuple	tuple = SearchSysCache1(RELOID, ObjectIdGetDatum(relid));
	Oid			owner;

	if (!HeapTupleIsValid(tuple))
		elog(ERROR, "cache lookup failed for relation %u", relid);
	owner = ((Form_pg_class) GETSTRUCT(tuple))->relowner;
	ReleaseSysCache(tuple);
	return owner;
}

Datum
rowbranch_bookkeeping(const char *sql, int nargs, Oid *argtypes, Datum *args)
{
	Oid			save_userid;
	int			save_sec_context;
	int			save_nestlevel;
	Datum		value;
	bool		isnull;
	Form_pg_attribute att;
	int			executed;

	GetUserIdAndSecContext(&save_userid, &save_sec_context);
	SetUserIdAndSecContext(rowbranch_extension_owner(),
						   save_sec_context | SECURITY_LOCAL_USERID_CHANGE | SECURITY_RESTRICTED_OPERATION);
	save_nestlevel = NewGUCNestLevel();
	RestrictSearchPath();
	if (SPI_connect() != SPI_OK_CONNECT)
		elog(ERROR, "SPI_connect failed");
	bookkeeping_depth++;
	PG_TRY();
	{
		executed = SPI_execute_with_args(sql, nargs, argtypes, args, NULL, false, 1);
	}
	PG_FINALLY();
	{
		bookkeeping_depth--;
	}
	PG_END_TRY();
	if (executed != SPI_OK_SELECT || SPI_processed != 1)
		elog(ERROR, "%s returned no row", sql);
	att = TupleDescAttr(SPI_tuptable->tupdesc, 0);
	value = SPI_getbinval(SPI_tuptable->vals[0], SPI_tuptable->tupdesc, 1, &isnull);
	if (!isnull)
		value = SPI_datumTransfer(value, att->attbyval, att->attlen);
	SPI_finish();
	AtEOXact_GUC(false, save_nestlevel);
	SetUserIdAndSecContext(save_userid, save_sec_context);
	return isnull ? (Datum) 0 : value;
}

Oid
rowbranch_extension_owner(void)
{
	Oid			schema = get_namespace_oid("rowbranch", false);
	HeapTuple	tuple = SearchSysCache1(NAMESPACEOID, ObjectIdGetDatum(schema));
	Oid			owner;

	if (!HeapTupleIsValid(tuple))
		elog(ERROR, "cache lookup failed for schema %u", schema);
	owner = ((Form_pg_namespace) GETSTRUCT(tuple))->nspowner;
	ReleaseSysCache(tuple);
	return owner;
}
