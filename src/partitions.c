#include "postgres.h"

#include "access/xact.h"
#include "catalog/namespace.h"
#include "catalog/pg_type.h"
#include "commands/tablecmds.h"

#include "rowbranch.h"

static void ask_ahead_of_a_partition_taken_off(AlterTableStmt *alter, RangeVar *named);
static bool validates_a_constraint(AlterTableStmt *alter);
static RowbranchPartitionGainingKeys note_valid_keys_of(RangeVar *named, bool is_put_on);

void
rowbranch_refuse_a_concurrent_detach_in_a_transaction(Node *statement, bool is_top_level)
{
	AlterTableCmd *command;

	if (!IsA(statement, AlterTableStmt))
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

	if (command->subtype == AT_DetachPartition)
		ask_ahead_of_a_partition_taken_off(alter, castNode(PartitionCmd, command->def)->name);
	if (command->subtype == AT_AttachPartition)
		partition = note_valid_keys_of(castNode(PartitionCmd, command->def)->name, true);
	if (validates_a_constraint(alter))
		partition = note_valid_keys_of(alter->relation, false);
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

static void
ask_ahead_of_a_partition_taken_off(AlterTableStmt *alter, RangeVar *named)
{
	Oid			argument_types[2] = {OIDOID, OIDOID};
	Oid			whole = AlterTableLookupRelation(alter, AlterTableGetLockLevel(alter->cmds));
	Oid			piece = OidIsValid(whole) ? RangeVarGetRelid(named, AccessShareLock, true) : InvalidOid;
	Datum		arguments[2] = {ObjectIdGetDatum(piece), ObjectIdGetDatum(whole)};

	if (OidIsValid(piece))
		rowbranch_call_as_the_owner_of_the_schema("refuse_to_take_a_partition_off", 2, argument_types, arguments);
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
note_valid_keys_of(RangeVar *named, bool is_put_on)
{
	Oid			argument_types[1] = {OIDOID};
	RowbranchPartitionGainingKeys partition = {.piece = RangeVarGetRelid(named, NoLock, true),.is_put_on = is_put_on};
	Datum		arguments[1] = {ObjectIdGetDatum(partition.piece)};

	if (OidIsValid(partition.piece))
		partition.keys_valid_before = rowbranch_call_as_the_owner_of_the_schema("valid_keys_of", 1, argument_types, arguments);
	return partition;
}
