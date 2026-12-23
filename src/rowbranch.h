#ifndef ROWBRANCH_H
#define ROWBRANCH_H

#include "postgres.h"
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

extern RowbranchWriteKind rowbranch_write_under_way;
extern bool rowbranch_writes_are_copies;

extern void rowbranch_install_shared_memory_hooks(void);
extern void rowbranch_bring_in_copies_behind_a_concurrent_statement(Oid table_oid);
extern void rowbranch_call_as_the_owner_of_the_schema(char *function_name, int argument_count, Oid *argument_types, Datum *arguments);
extern void rowbranch_install_routing(void);
extern void rowbranch_install_copy_routing(void);
extern const char *rowbranch_branch_of_the_session(void);
extern char *rowbranch_name_of_the_branch_at(int32 layer);
extern Oid	rowbranch_owner_of_relation(Oid relation_oid);
extern void rowbranch_require_own_storage_relation(Oid beside_oid);
extern bool rowbranch_relay_is_under_way(void);
extern bool rowbranch_run_as_nested_in_the_relay(int *security_context);
extern void rowbranch_go_on_with_the_relay(bool is_relayed, int security_context);
extern void rowbranch_note_key_statement_of_the_table(void);
extern bool rowbranch_is_enabled_table(Oid table_oid);
extern void rowbranch_refuse_snapshot_older_than_the_mark(Snapshot snapshot, Oid table_oid);
extern Oid	rowbranch_owner_of_the_extension_schema(void);
extern void rowbranch_mark_next_statement_own(bool marked, const char *path_to_run_under, Oid role_to_run_as);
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

#endif
