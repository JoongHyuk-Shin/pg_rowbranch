#ifndef ROWBRANCH_H
#define ROWBRANCH_H

#include "postgres.h"

#include "access/tupdesc.h"
#include "commands/trigger.h"
#include "nodes/execnodes.h"
#include "nodes/plannodes.h"
#include "tcop/dest.h"
#include "utils/snapshot.h"

#define LAYER_NUMBER_ATTNO 1
#define LAYER_DEAD_ATTNO 2
#define LAYER_FIXED_COLUMNS 2

typedef enum RowbranchWriteKind
{
	ROWS_ARE_COPIED,
	ROWS_ARE_WRITTEN_AS_STATED,
	KEYS_ARE_MOVED
} RowbranchWriteKind;

typedef struct RowbranchStatement
{
	RowbranchWriteKind writes;
	bool		writes_as_stated;
	ModifyTableState *writer;
	bool		is_of_a_merge;
	const char *branch_written;
	struct RowbranchStatement *caller;
} RowbranchStatement;

typedef enum TableReads
{
	READS_AS_THE_ROLE,
	READS_PAST_POLICIES,
	READS_PAST_RIGHTS
} TableReads;

typedef struct RowsGiven RowsGiven;

typedef struct RowbranchRowEvent
{
	Relation	layer;
	TupleTableSlot *new_layer_row;
	Relation	table;
	Oid			only_constraint;
	TupleTableSlot *old_row;
	TupleTableSlot *new_row;
	Bitmapset  *assigned;
	bool		was_old_row_written_by_this_transaction;
	bool		is_of_a_layer_left_behind;
} RowbranchRowEvent;

extern RowbranchStatement rowbranch_statement;
extern bool rowbranch_writes_are_copies;
extern DestReceiver *rowbranch_destination_of_a_merge;
extern RowsGiven *rowbranch_rows_given;

extern void rowbranch_install_shared_memory_hooks(void);
extern void rowbranch_bring_in_copies_behind_a_concurrent_statement(Oid table_oid);
extern void rowbranch_change_behind_the_gate(void (*change) (Oid table_oid), Oid table_oid);
extern void rowbranch_call_as_the_owner_of_the_schema(char *function_name, int argument_count, Oid *argument_types, Datum *arguments);
extern void rowbranch_install_routing(void);
extern void rowbranch_install_copy_routing(void);
extern const char *rowbranch_branch_of_the_session(void);
extern char *rowbranch_name_of_the_branch_at(int32 layer);
extern Oid	rowbranch_owner_of_relation(Oid relation_oid);
extern void rowbranch_require_own_storage_relation(Oid beside_oid);
extern bool rowbranch_is_bound_to_table(Oid beside_oid, Oid table_oid);
extern void rowbranch_note_a_command_that_copies(CommandId command);
extern void rowbranch_note_lock_under_way(EState *estate, int32 layer);
extern bool rowbranch_relay_is_under_way(void);
extern bool rowbranch_run_as_nested_in_the_relay(int *security_context);
extern void rowbranch_go_on_with_the_relay(bool is_relayed, int security_context);
extern bool rowbranch_set_relay_under_way(bool under_way);
extern Oid	rowbranch_table_of_the_layer(Relation layer);
extern bool rowbranch_is_dead(TupleTableSlot *layer_row);
extern TupleTableSlot *rowbranch_empty_row_of(Relation table, TupleDesc columns);
extern TupleTableSlot *rowbranch_store_row_of_the_table(TupleTableSlot *row, TupleTableSlot *layer_row);
extern Bitmapset *rowbranch_columns_of_the_table(const Bitmapset *layer_columns);
extern bool rowbranch_is_key_still_there(Relation table, TupleTableSlot *old_row, Oid key_oid);
extern void rowbranch_leave_rows_given_to_their_parents(EState *estate);
extern void rowbranch_end_giving(RowsGiven *given_next);
extern void rowbranch_call_key_action(TriggerData *fired, Oid function_oid);
extern void rowbranch_ask_no_check(ModifyTableState *writer);
extern int	rowbranch_commands_stated(ModifyTableState *writer);
extern bool rowbranch_fires_in_the_session(Trigger *trigger);
extern Trigger *rowbranch_copy_trigger(Relation table, Oid trigger_oid);
extern bool rowbranch_trigger_may_assign(Oid table_oid);
extern void rowbranch_refuse_to_move_keys_under_triggers(Oid table_oid);
extern void rowbranch_silence_triggers(EState *estate);
extern bool rowbranch_call_before_row_triggers(RowbranchRowEvent *event, HeapTuple *replaced);
extern void rowbranch_call_after_row_trigger(RowbranchRowEvent *event, Trigger *trigger);
extern void rowbranch_put_in_transition_tables(RowbranchRowEvent *event);
extern void rowbranch_watch_write(ModifyTableState *writer, bool is_of_a_merge);
extern void rowbranch_call_truncate_triggers(Oid table_oid, bool is_over);
extern void rowbranch_note_key_statement_of_the_table(void);
extern bool rowbranch_is_enabled_table(Oid table_oid);
extern void rowbranch_refuse_snapshot_older_than_the_mark(Snapshot snapshot, Oid table_oid);
extern Oid	rowbranch_owner_of_the_extension_schema(void);
extern void rowbranch_mark_next_statement_own(bool marked, const char *path_to_run_under, Oid role_to_run_as, TableReads table_reads);
extern bool rowbranch_no_pin_can_need(int64 born_seq);
extern int64 rowbranch_seq_of_a_write(int64 newest_seq_of_the_key, bool adds_a_record);
extern bool rowbranch_this_transaction_pinned_after(int64 seq);
extern uint64 rowbranch_pins_taken_by_this_session(void);
extern bool rowbranch_this_transaction_left_rows_without_history(void);
extern bool rowbranch_this_transaction_enabled_after(Oid table_oid, CommandId command);
extern void rowbranch_follow_catalog_changes(void);
extern void rowbranch_hold_back_writers_of_the_branch(void);
extern void rowbranch_wait_for_whoever_holds_back_writers(void);
extern bool rowbranch_truncate_restarts_identity(void);
extern void rowbranch_install_recheck_nodes(void);
extern void rowbranch_tie_the_branch_to_the_extension_there_is(void);
extern void rowbranch_hold_sources_through_a_wait(PlannedStmt *plan);
extern bool rowbranch_read_sources_once(Query *reader, List *outer_with_queries);
extern bool rowbranch_is_same_value(Datum one, Datum other, Form_pg_attribute column);
extern bool rowbranch_with_query_walker(Node *node, void *context);

#endif
