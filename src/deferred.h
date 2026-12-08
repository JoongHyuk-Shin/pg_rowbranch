#ifndef ROWBRANCH_DEFERRED_H
#define ROWBRANCH_DEFERRED_H

#include "access/htup.h"
#include "access/tupdesc.h"
#include "commands/trigger.h"
#include "nodes/parsenodes.h"

typedef struct QueuedTrigger
{
	Oid			data;
	Oid			key;
	Oid			trigger;
	TriggerEvent event;
	HeapTuple	oldtuple;
	HeapTuple	newtuple;
} QueuedTrigger;

typedef struct RemadeView
{
	Oid			data;
	Oid			view;
} RemadeView;

extern void rowbranch_rename_deferral(Oid view, const char *name, const char *newname);
extern void rowbranch_alter_not_in_use(AlterTableStmt *stmt);
extern void rowbranch_check_not_in_use(Oid view, const char *command);
extern bool rowbranch_is_in_use(Oid data);
extern void rowbranch_refuse_in_use(const char *table, const char *command);
extern bool rowbranch_dropping_tables(bool is_dropping);
extern RemadeView rowbranch_remaking_view(RemadeView remade);
extern Oid	rowbranch_find_deferral(Oid view, const char *name);
extern bool rowbranch_is_key_deferral(Oid constraint);
extern bool rowbranch_queue_trigger(const QueuedTrigger *queued, TupleDesc desc);

#endif
