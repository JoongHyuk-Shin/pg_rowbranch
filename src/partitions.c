#include "postgres.h"

#include "access/xact.h"
#include "catalog/namespace.h"
#include "catalog/pg_type.h"
#include "commands/tablecmds.h"

#include "rowbranch.h"

static void ask_ahead_of_a_partition_taken_off(AlterTableStmt *alter, RangeVar *named);
static RowbranchPartitionPutOn note_partition_put_on(RangeVar *named);

RowbranchPartitionPutOn
rowbranch_ask_ahead_of_a_change_of_partitions(AlterTableStmt *alter)
{
	RowbranchPartitionPutOn put_on = {InvalidOid};
	AlterTableCmd *command = linitial_node(AlterTableCmd, alter->cmds);

	if (alter->objtype != OBJECT_TABLE)
		return put_on;
	if (command->subtype == AT_DetachPartition)
		ask_ahead_of_a_partition_taken_off(alter, castNode(PartitionCmd, command->def)->name);
	if (command->subtype == AT_AttachPartition)
		put_on = note_partition_put_on(castNode(PartitionCmd, command->def)->name);
	return put_on;
}

void
rowbranch_ask_behind_a_partition_put_on(RowbranchPartitionPutOn put_on)
{
	Oid			argument_types[2] = {OIDOID, OIDARRAYOID};
	Datum		arguments[2] = {ObjectIdGetDatum(put_on.piece), put_on.keys_valid_before};

	if (!OidIsValid(put_on.piece) || put_on.keys_valid_before == (Datum) 0)
		return;
	CommandCounterIncrement();
	rowbranch_call_as_the_owner_of_the_schema("refuse_rows_of_a_partition_put_on", 2, argument_types, arguments);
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

static RowbranchPartitionPutOn
note_partition_put_on(RangeVar *named)
{
	Oid			argument_types[1] = {OIDOID};
	RowbranchPartitionPutOn put_on = {RangeVarGetRelid(named, NoLock, true)};
	Datum		arguments[1] = {ObjectIdGetDatum(put_on.piece)};

	if (OidIsValid(put_on.piece))
		put_on.keys_valid_before = rowbranch_call_as_the_owner_of_the_schema("valid_keys_of", 1, argument_types, arguments);
	return put_on;
}
