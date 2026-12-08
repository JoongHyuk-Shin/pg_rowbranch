#ifndef ROWBRANCH_TRIGGERS_H
#define ROWBRANCH_TRIGGERS_H

#include "commands/trigger.h"
#include "nodes/parsenodes.h"
#include "utils/rel.h"
#include "utils/tuplestore.h"

#include "deferred.h"

typedef struct UserTriggers UserTriggers;
typedef struct TransitionTables TransitionTables;
typedef struct SharedFiring SharedFiring;

typedef struct TriggerDrops
{
	List	   *datas;
	MemoryContext cxt;
	struct TriggerDrops *outer;
} TriggerDrops;

extern UserTriggers *rowbranch_user_triggers(Trigger *own, Relation view, MemoryContext cxt);
extern UserTriggers *rowbranch_view_triggers(Relation view, MemoryContext cxt);
extern bool rowbranch_has_after_rows(UserTriggers *triggers);
extern bool rowbranch_has_transition_tables(UserTriggers *triggers);
extern bool rowbranch_defers_after_rows(UserTriggers *triggers);
extern bool rowbranch_fires_before(Relation view, Relation data, TriggerEvent event);
extern HeapTuple rowbranch_fire_before(UserTriggers *triggers, TriggerData *trigdata);
extern void rowbranch_fire_statement(UserTriggers *triggers, Relation view, bool before, TriggerEvent event);
extern void rowbranch_fire_after(UserTriggers *triggers, Relation view, TriggerEvent event, HeapTuple oldtuple, HeapTuple newtuple);
extern void rowbranch_fire_deferred(FmgrInfo *cache, const QueuedTrigger *queued);
extern void rowbranch_fire_after_statement(UserTriggers *triggers, Relation view, TransitionTables *tables,
										   Tuplestorestate *written, TupleDesc desc, bool rows, TriggerEvent event, bool is_upsert);
extern bool rowbranch_share_before(MemoryContext statement, Oid view, bool is_storage, TriggerEvent event);
extern SharedFiring *rowbranch_shared_firing(MemoryContext statement, Oid view);
extern void rowbranch_share_after(SharedFiring *shared, UserTriggers *triggers, Relation view, Tuplestorestate *written,
								  TupleDesc desc, bool rows, TriggerEvent event, bool is_upsert);
extern TransitionTables *rowbranch_transition_tables(UserTriggers *triggers, TupleDesc viewdesc, Tuplestorestate *written,
													 TupleDesc desc);
extern void rowbranch_end_transition_tables(TransitionTables *tables);
extern TupleDesc rowbranch_written_desc(TupleDesc viewdesc);
extern void rowbranch_add_written(Tuplestorestate *written, TupleDesc desc, TupleDesc viewdesc, TriggerEvent event,
								  HeapTuple oldtuple, HeapTuple newtuple);
extern void rowbranch_storage_rows_init(void);
extern void rowbranch_check_moved(Relation view, Relation data, int layer, List *olds, List *news);
extern void rowbranch_store_pending(MemoryContext statement);
extern void rowbranch_end_pending(MemoryContext statement, bool has_fired);
extern Bitmapset *rowbranch_updated_columns(Oid view);
extern HeapTuple rowbranch_key_update_new(Oid view);
extern HeapTuple rowbranch_take_key_update_old(Oid view);
extern MemoryContext rowbranch_statement_context(void);
extern Node *rowbranch_claim_key_call(Node *row, List *arbiters);
extern CreateTrigStmt *rowbranch_create_trigger_begin(CreateTrigStmt *stmt, Oid *view);
extern void rowbranch_trigger_changed(Oid view, const char *name, const char *fires);
extern bool rowbranch_alter_triggers(AlterTableStmt *stmt);
extern Node *rowbranch_drop_trigger(DropStmt *stmt);
extern bool rowbranch_rename_trigger(RenameStmt *stmt);
extern bool rowbranch_comment_on_trigger(CommentStmt *stmt);
extern void rowbranch_triggers_init(void);
extern void rowbranch_trigger_drops_begin(TriggerDrops *drops);
extern void rowbranch_trigger_drops_end(TriggerDrops *drops);
extern void rowbranch_forget_dropped_triggers(TriggerDrops *drops);
extern EState *rowbranch_truncate_begin(List *views);
extern void rowbranch_truncate_end(EState *estate);

#endif
