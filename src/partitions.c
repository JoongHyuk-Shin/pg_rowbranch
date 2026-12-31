#include "postgres.h"

#include "access/xact.h"
#include "catalog/namespace.h"
#include "catalog/partition.h"
#include "catalog/pg_class.h"
#include "catalog/pg_type.h"
#include "commands/tablecmds.h"
#include "storage/lmgr.h"
#include "utils/lsyscache.h"
#include "utils/snapmgr.h"

#include "rowbranch.h"

static void ask_at_the_commit(Oid piece);
static void ask_ahead_of_the_commit(XactEvent event, void *arg);
static void refuse_to_take_off(Oid piece, Oid dropped);
static Oid	lock_the_partition(PartitionCmd *partition, Oid whole);
static void keep_to_what_is_locked(RangeVar *named, Oid relation_oid);
static bool validates_a_constraint(AlterTableStmt *alter);
static RowbranchPartitionGainingKeys note_valid_keys_of(Oid piece, bool is_put_on);

Oid			rowbranch_partition_taken_off = InvalidOid;
static Oid	asked_at_the_commit = InvalidOid;

void
rowbranch_refuse_a_concurrent_detach_in_a_transaction(Node *statement, bool is_top_level)
{
	AlterTableCmd *command;

	if (XactReadOnly || !IsA(statement, AlterTableStmt))
		return;
	command = linitial_node(AlterTableCmd, ((AlterTableStmt *) statement)->cmds);
	if (command->subtype == AT_DetachPartition && castNode(PartitionCmd, command->def)->concurrent)
		PreventInTransactionBlock(is_top_level, "ALTER TABLE ... DETACH CONCURRENTLY");
}

RowbranchPartitionGainingKeys
rowbranch_ask_ahead_of_a_change_of_partitions(AlterTableStmt *alter)
{
	RowbranchPartitionGainingKeys partition = {InvalidOid};
	AlterTableCmd *command = linitial_node(AlterTableCmd, alter->cmds);
	bool		takes_off = command->subtype == AT_DetachPartition;
	bool		puts_on = command->subtype == AT_AttachPartition;
	Oid			altered;

	if (!takes_off && !puts_on && !validates_a_constraint(alter))
		return partition;
	altered = AlterTableLookupRelation(alter, AlterTableGetLockLevel(alter->cmds));
	keep_to_what_is_locked(alter->relation, altered);
	if (takes_off && castNode(PartitionCmd, command->def)->concurrent)
		ask_at_the_commit(lock_the_partition(castNode(PartitionCmd, command->def), altered));
	else if (takes_off)
		rowbranch_partition_taken_off = lock_the_partition(castNode(PartitionCmd, command->def), altered);
	else if (puts_on)
		partition = note_valid_keys_of(lock_the_partition(castNode(PartitionCmd, command->def), altered), true);
	else
		partition = note_valid_keys_of(altered, false);
	return partition;
}

void
rowbranch_ask_behind_a_change_of_partitions(RowbranchPartitionGainingKeys partition)
{
	Oid			argument_types[3] = {OIDOID, OIDARRAYOID, BOOLOID};
	Datum		arguments[3] = {ObjectIdGetDatum(partition.piece), partition.keys_valid_before, BoolGetDatum(partition.is_put_on)};

	if (!OidIsValid(partition.piece) || partition.keys_valid_before == (Datum) 0)
		return;
	rowbranch_call_as_the_owner_of_the_schema("refuse_rows_of_a_partition", 3, argument_types, arguments);
}

void
rowbranch_ask_as_a_constraint_is_dropped(Oid constraint_oid)
{
	Oid			piece = rowbranch_partition_taken_off;

	rowbranch_partition_taken_off = InvalidOid;
	if (OidIsValid(piece))
		refuse_to_take_off(piece, constraint_oid);
}

static void
ask_at_the_commit(Oid piece)
{
	static bool is_registered = false;

	if (!is_registered)
		RegisterXactCallback(ask_ahead_of_the_commit, NULL);
	is_registered = true;
	asked_at_the_commit = piece;
}

static void
ask_ahead_of_the_commit(XactEvent event, void *arg)
{
	Oid			piece = asked_at_the_commit;

	asked_at_the_commit = InvalidOid;
	if (event != XACT_EVENT_PRE_COMMIT || !OidIsValid(piece))
		return;
	PushActiveSnapshot(GetTransactionSnapshot());
	refuse_to_take_off(piece, InvalidOid);
	PopActiveSnapshot();
}

static void
refuse_to_take_off(Oid piece, Oid dropped)
{
	Oid			argument_types[2] = {OIDOID, OIDOID};
	Datum		arguments[2] = {ObjectIdGetDatum(piece), ObjectIdGetDatum(dropped)};

	rowbranch_call_as_the_owner_of_the_schema("refuse_to_take_a_partition_off", 2, argument_types, arguments);
}

static Oid
lock_the_partition(PartitionCmd *partition, Oid whole)
{
	LOCKMODE	lock = partition->concurrent ? ShareUpdateExclusiveLock : AccessExclusiveLock;
	Oid			default_partition;
	Oid			piece;

	if (!OidIsValid(whole) || get_rel_relkind(whole) != RELKIND_PARTITIONED_TABLE)
		return InvalidOid;
	default_partition = get_default_partition_oid(whole);
	if (OidIsValid(default_partition) && partition->concurrent)
		return InvalidOid;
	if (OidIsValid(default_partition))
		LockRelationOid(default_partition, AccessExclusiveLock);
	piece = RangeVarGetRelid(partition->name, lock, true);
	keep_to_what_is_locked(partition->name, piece);
	return piece;
}

static void
keep_to_what_is_locked(RangeVar *named, Oid relation_oid)
{
	if (OidIsValid(relation_oid))
		named->schemaname = get_namespace_name(get_rel_namespace(relation_oid));
}

static bool
validates_a_constraint(AlterTableStmt *alter)
{
	foreach_node(AlterTableCmd, command, alter->cmds)
	{
		if (command->subtype == AT_ValidateConstraint)
			return true;
	}
	return false;
}

static RowbranchPartitionGainingKeys
note_valid_keys_of(Oid piece, bool is_put_on)
{
	Oid			argument_types[1] = {OIDOID};
	RowbranchPartitionGainingKeys partition = {.piece = piece,.is_put_on = is_put_on};
	Datum		arguments[1] = {ObjectIdGetDatum(piece)};

	if (OidIsValid(piece))
		partition.keys_valid_before = rowbranch_call_as_the_owner_of_the_schema("valid_keys_of", 1, argument_types, arguments);
	return partition;
}
