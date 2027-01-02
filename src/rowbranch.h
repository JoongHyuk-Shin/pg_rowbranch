#ifndef ROWBRANCH_H
#define ROWBRANCH_H

#include "postgres.h"

#include "access/tupdesc.h"
#include "catalog/objectaccess.h"
#include "commands/trigger.h"
#include "executor/spi.h"
#include "nodes/execnodes.h"
#include "nodes/pathnodes.h"
#include "nodes/plannodes.h"
#include "storage/dsm.h"
#include "tcop/dest.h"
#include "tcop/utility.h"
#include "utils/resowner.h"
#include "utils/snapshot.h"

#include "versions.h"

#define LAYER_NUMBER_ATTNO 1
#define LAYER_DEAD_ATTNO 2
#define LAYER_FIXED_COLUMNS 2
#define COLUMNS_OF_A_VERSION 5
#define CALL_OF_A_BRANCH_WRITE (-2)
#define ANY_TABLE InvalidOid
#define NOT_NULL_CHECK_PREFIX "!rb_not_null_"
#define RIGHTS_TO_WRITE (ACL_INSERT | ACL_UPDATE | ACL_DELETE)
#define VALUE_IS_FREE_NAME "rb_value: that no inherited row holds the unique value of the row, as named by pg_rowbranch"
#define MET_BY_NAME "rb_met_by"
#define TARGETS_NAME "rb_targets"
#define REFUSED_BY_NAME "rb_refused_by"
#define NO_CHECK_IS_ASKED 0
#define FIRST_CHECK 1
#define RECORD_DIED_SEQ 4
#define ROWBRANCH_COST_OF_A_PAGE_SEEN_BEFORE (20 * cpu_tuple_cost)

typedef enum RowbranchStorageColumns
{
	NO_FIXED_COLUMN = 0,
	COLUMN_OF_THE_LAYER = 1 << 0,
	COLUMNS_OF_A_DEATH = 1 << 1,
	FIRST_COLUMNS_OF_A_LAYER = 1 << 2
} RowbranchStorageColumns;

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
	bool		is_part_of_a_merge;
	EState	   *estate;
	ResourceOwner owner;
	const char *branch_written;
	CommandId	command;
	struct RowbranchStatement *caller;
} RowbranchStatement;

typedef enum TableReads
{
	READS_AS_THE_ROLE,
	READS_PAST_POLICIES,
	READS_PAST_RIGHTS
} TableReads;

typedef struct RowsGiven RowsGiven;
typedef struct KeptRows KeptRows;
typedef struct UniqueIndexesAskedLate UniqueIndexesAskedLate;

typedef struct RowbranchRowEvent
{
	Relation	layer;
	TupleTableSlot *new_layer_row;
	Relation	table;
	TupleTableSlot *old_row;
	TupleTableSlot *new_row;
	Bitmapset  *assigned;
	bool		is_of_a_layer_left_behind;
} RowbranchRowEvent;

typedef struct RowbranchReference
{
	Oid			table_oid;
	int32		layer;
	int			column_count;
	const AttrNumber *columns;
	const Oid  *equality;
	const Oid  *types;
	const Datum *values;
} RowbranchReference;

typedef struct ValueWatched ValueWatched;

typedef enum RowbranchAskedKind
{
	A_STATEMENT,
	A_FUNCTION,
	TRIGGERS_THAT_WAITED
} RowbranchAskedKind;

typedef enum RowbranchKeyStatement
{
	NO_KEY_STATEMENT,
	STATEMENT_OF_THE_KEY,
	STATEMENT_OF_A_RULE
} RowbranchKeyStatement;

typedef struct RowbranchAsked
{
	RowbranchAskedKind kind;
	PlannedStmt *statement;
	Oid			function_oid;
	Oid			user;
	int			security_context;
	bool		is_inside_a_trigger;
	List	   *writers_by_rules;
	struct RowbranchAsked *outer;
} RowbranchAsked;

typedef struct RowbranchPin
{
	int64		seq;
	FullTransactionId xid;
	Datum		snapshot;
} RowbranchPin;

typedef struct RowbranchKeyChange RowbranchKeyChange;
typedef struct RowbranchKeyChanger RowbranchKeyChanger;
typedef struct RowbranchKeyFinder RowbranchKeyFinder;

#define RELATIONS_BESIDE 3

typedef struct RowbranchBesides
{
	Oid			oids[RELATIONS_BESIDE];
	int			fixed_columns[RELATIONS_BESIDE];
} RowbranchBesides;

typedef struct RowbranchDrawing
{
	Oid			table_oid;
	AttrNumber	columns_before;
	RelFileNumber stored_in;
	Oid			drawn_by;
	int			security_context;
	char	   *path;
	bool		refuses_writes;
	bool		is_under_way;
	int			drawn_in;
	ItemPointerData drawn_at;
	struct RowbranchDrawing *outer;
} RowbranchDrawing;

typedef struct RowbranchWatch
{
	Oid			table_oid;
	Oid			layer_oid;
	bool		is_written;
	struct RowbranchWatch *outer;
} RowbranchWatch;

typedef struct RowbranchStandIn
{
	List	   *without_history;
} RowbranchStandIn;

typedef struct RowbranchIndexMadeAgain
{
	Oid			table_oid;
	Oid			index_oid;
	char	   *name;
	char	   *taken_as;
} RowbranchIndexMadeAgain;

typedef struct RowbranchRewrite
{
	Oid			followed;
	bool		is_an_alter;
	bool		is_beside_the_table;
	AlterTableStmt *statement;
	RelFileNumber stored_in;
	const char *hint;
	List	   *copies_dropped;
	List	   *made_again;
	List	   *made_again_around;
	List	   *named_to_be_made_again;
	uint64		rows_kept_before;
	char	   *decisions_kept;
	RowbranchWatch *watch;
	RowbranchDrawing *drawing;
	Oid			tried_on;
	bool		is_past_the_catalog;
} RowbranchRewrite;

typedef struct RowbranchUtilityCall
{
	PlannedStmt *statement;
	const char *query_string;
	bool		read_only_tree;
	ProcessUtilityContext context;
	ParamListInfo params;
	QueryEnvironment *query_environment;
	DestReceiver *dest;
	QueryCompletion *completion;
	ProcessUtility_hook_type run;
} RowbranchUtilityCall;

typedef struct Recording Recording;

typedef struct RowbranchRecordings
{
	MemoryContext lasting;
	List	   *rights_asked_for;
	Recording  *open;
	struct RowbranchRecordings *outer;
} RowbranchRecordings;

extern RowbranchRecordings *rowbranch_recordings;

typedef struct RowbranchPartitionGainingKeys
{
	Oid			piece;
	Datum		keys_valid_before;
	bool		is_put_on;
} RowbranchPartitionGainingKeys;

typedef struct RowbranchSetName
{
	Oid			relation;
	int32		layer;
	int64		pin;
	bool		at_pin;
} RowbranchSetName;

typedef enum RowbranchSetState
{
	SET_IS_NOT_THERE,
	SET_IS_BUILT_HERE,
	SET_IS_BEING_BUILT,
	SET_IS_THERE,
	SET_CANNOT_BE_HELD
} RowbranchSetState;

typedef struct RowbranchPrice
{
	bool		is_asked[2];
	bool		can_be_held;
	bool		can_be_read_in_order;
	AttrNumber	first_key_column;
	double		keys[2];
	double		share_held[2];
	double		share_held_by_several[2];
	bool		is_held_whole;
	Cost		of_a_look;
	Cost		of_gathering[2];
	Cost		of_a_key_found[2];
	Cost		of_asking_what_is_held;
} RowbranchPrice;

extern RowbranchRewrite rowbranch_rewrite;
extern RowbranchStandIn *rowbranch_standing_in;
extern RowbranchStatement rowbranch_statement;
extern bool rowbranch_writes_are_copies;
extern bool rowbranch_follows_what_is_there_now;
extern bool rowbranch_rows_are_truncated;
extern bool rowbranch_is_repacking_concurrently;
extern PGDLLEXPORT int rowbranch_probes_before_hash;
extern uint64 rowbranch_copies_made;
extern DestReceiver *rowbranch_destination_of_a_merge;
extern RowsGiven *rowbranch_rows_given;

extern bool rowbranch_ends_with_a_record_after(Oid records_oid, int64 pin_seq);
extern void rowbranch_begin_plan(void);
extern double rowbranch_entries_counted_for_the_plan(Oid relation_oid, int32 layer_id);
extern HeapTuple rowbranch_statistics_in_the_table(Oid storage_oid, AttrNumber attnum);
extern bool rowbranch_is_about_one_key(PlannerInfo *root, List *arguments);
extern bool rowbranch_is_column_given(RelOptInfo *rel, AttrNumber attno);
extern RowbranchPrice rowbranch_price_of_the_keys(FuncExpr *call);
extern Cost rowbranch_cost_of_asking(const RowbranchPrice *price, double rows, double rows_of_the_table, bool is_along_the_key, bool is_of_several, Cost *once);
extern void rowbranch_request_shared_sets(void);
extern void rowbranch_attach_shared_sets(void);
extern bool rowbranch_sets_are_shared(void);
extern int	rowbranch_hold_shared_set(const RowbranchSetName *name, bool may_be_built_here, RowbranchSetState *state);
extern void rowbranch_finish_shared_set(int at, dsm_segment *segment);
extern dsm_handle rowbranch_wait_for_shared_set(int at);
extern void rowbranch_let_go_of_shared_set(int at, bool is_left_unfinished);
extern PGDLLEXPORT Size rowbranch_most_bytes_of_shared_sets(bool is_begun_anew, int *sets_now);
extern void rowbranch_install_shared_memory_hooks(void);
extern void rowbranch_bring_in_copies_behind_a_concurrent_statement(Oid table_oid);

typedef struct RowbranchIndexStatement
{
	TransactionId since;
	bool		makes_anew;
} RowbranchIndexStatement;

extern RowbranchIndexStatement rowbranch_index_statement;
extern void rowbranch_change_behind_the_gate(void (*change) (Oid table_oid), Oid table_oid);
extern uint64 rowbranch_rows_kept_so_far(void);
extern void rowbranch_refuse_write_of_a_branch_given(const char *branch);
extern void rowbranch_drop_rows_kept_after(uint64 number);
extern bool rowbranch_has_a_row_of(Relation layer, int32 layer_id);
extern bool rowbranch_is_in_a_merge_or_a_resolve(void);
extern Datum rowbranch_call_as_the_owner_of_the_schema(char *function_name, int argument_count, Oid *argument_types, Datum *arguments);
extern void rowbranch_install_routing(void);
extern void rowbranch_install_copy_routing(void);
extern void rowbranch_install_bindings(void);
extern void rowbranch_ask_the_bindings_about_a_truncate(Oid table_oid, const char *branch);
extern void rowbranch_ask_the_bindings_about_a_call(const char *function_name);
extern RowbranchKeyStatement rowbranch_kind_of_key_statement(PlannedStmt *statement);
extern void rowbranch_ask_the_bindings_about_a_key_action(PlannedStmt *action, RowbranchKeyStatement kind);
extern void rowbranch_note_start_of_a_key_statement(RowbranchKeyStatement starting);
extern bool rowbranch_is_kept_by_the_extension(Oid relation_oid);
extern Oid	rowbranch_enabled_table_under(Oid table_oid);
extern void rowbranch_install_asking(void);
extern void rowbranch_begin_asking(RowbranchAsked *asked, RowbranchAskedKind kind, PlannedStmt *statement);
extern void rowbranch_end_asking(RowbranchAsked *asked);
extern List *rowbranch_roles_asked(void);
extern List *rowbranch_roles_asked_about_a_key_action(void);
extern void rowbranch_note_who_is_asked(Oid role);
extern void rowbranch_note_who_writes_by_a_rule(PlannedStmt *statement);
extern const char *rowbranch_branch_planned_for(RangeTblEntry *reference);
extern void rowbranch_note_planned_for_the_branch(RangeTblEntry *reference);
extern const char *rowbranch_branch_of_the_session(void);
extern void rowbranch_refuse_write_of_main(char *table_name);
extern void rowbranch_require_the_preload(void);
extern void rowbranch_go_to_main_for_a_statement(Oid altered_oid, bool refuses_writes);
extern bool rowbranch_is_on_main_for_a_statement(void);
extern void rowbranch_refuse_a_write_on_main_for_a_statement(Oid table_oid);
extern bool rowbranch_is_of_a_write_on_main_for_a_statement(ErrorData *raised);
extern char *rowbranch_name_of_the_branch_at(int32 layer);
extern Oid	rowbranch_owner_of_relation(Oid relation_oid);
extern void rowbranch_require_relation(Oid relation_oid);
extern void rowbranch_require_type(Oid type_oid);
extern void rowbranch_require_storage_table(Oid beside_oid, Oid table_oid, int columns_read);
extern void rowbranch_require_own_storage_table(Oid beside_oid, Oid table_oid, int columns_read);
extern Node *rowbranch_only_statement_of(const char *text, NodeTag expected, const char *shown_as);
extern bool rowbranch_is_bound_to_table(Oid beside_oid, Oid table_oid);
extern void rowbranch_note_a_command_that_copies(CommandId command);
extern bool rowbranch_is_written_by_this_transaction(HeapTuple layer_row);
extern void rowbranch_refuse_while_checks_wait(Oid relation_oid, const char *statement);
extern bool rowbranch_is_a_copy(HeapTuple layer_row);
extern void rowbranch_watch_functions_with_settings(void);
extern bool rowbranch_has_the_rights_of_another_role(void);
extern int	rowbranch_enter_a_safe_path(void);
extern void rowbranch_refuse_code_without_a_path(Oid table_oid);
extern void rowbranch_refuse_code_without_a_path_in(Query *statement);
extern void rowbranch_compute_under_a_safe_path(ModifyTableState *writer);
extern void rowbranch_compute_indexes_under_a_safe_path(ResultRelInfo *written, EState *estate);
extern IndexInfo *rowbranch_shape_under_a_safe_path(Relation index, EState *estate);
extern void rowbranch_note_lock_under_way(EState *estate, int32 layer);
extern void rowbranch_note_moved_row(EState *estate, Oid layer_oid, TupleTableSlot *moved);
extern Oid	rowbranch_function_named(const char *function_name, Oid *argument_types, int argument_count);
extern TupleTableSlot *rowbranch_each_row_to_claim(PlanState *rows);
extern void rowbranch_put_in_the_way(TupleTableSlot *layer_row, Oid met_by, ModifyTableState *writer);
extern void rowbranch_take_out_the_hidden_rows(EState *estate);
extern bool rowbranch_is_of_a_hidden_row(Relation layer, ItemPointer place);
extern Expr *rowbranch_ask_whether_the_key_is_in_the_way(Oid layer_oid, Index row_index, bool key_is_the_target);
extern Expr *rowbranch_ask_whether_the_policies_let_it_pass(Oid layer_oid, Index row_index, int nth_check);
extern Oid	rowbranch_role_that_inserts(ModifyTableState *writer, Oid table_oid);
extern bool rowbranch_relay_is_under_way(void);
extern bool rowbranch_writes_the_branch_at(int32 layer_number);
extern bool rowbranch_is_plan_for_now(SPIPlanPtr plan);
extern bool rowbranch_run_as_nested_in_the_relay(int *security_context);
extern void rowbranch_go_on_with_the_relay(bool is_relayed, int security_context);
extern bool rowbranch_set_relay_under_way(bool under_way);
extern Oid	rowbranch_table_of_the_layer(Relation layer);
extern bool rowbranch_is_layer(Oid relation_oid);
extern bool rowbranch_is_kept_beside_a_table(Oid relation_oid);
extern bool rowbranch_is_dead(TupleTableSlot *layer_row);
extern TupleTableSlot *rowbranch_empty_row_of(Relation table, TupleDesc columns);
extern TupleTableSlot *rowbranch_store_row_of_the_table(TupleTableSlot *row, TupleTableSlot *layer_row);
extern Bitmapset *rowbranch_columns_of_the_table(const Bitmapset *layer_columns);
extern bool rowbranch_lock_the_row_held(const RowbranchReference *reference);
extern bool rowbranch_is_key_still_there(Relation table, TupleTableSlot *old_row, Oid key_oid);
extern void rowbranch_leave_rows_given_to_their_parents(EState *estate);
extern void rowbranch_end_giving(RowsGiven *given_next);
extern void rowbranch_call_key_action(TriggerData *fired, Oid function_oid);
extern void rowbranch_ask_for_the_referenced_row(TriggerData *fired);
extern void rowbranch_note_key_broken(Oid constraint, Oid table_of_the_child, bool lacks_its_parent, bool is_restricted, Datum child);
extern KeptRows *rowbranch_keep_children(Oid table_oid);
extern void rowbranch_keep_child(KeptRows *children, Datum child);
extern const char *rowbranch_name_of_kept_rows(KeptRows *kept);
extern void rowbranch_note_that_values_met(void);
extern bool rowbranch_have_values_met(void);
extern UniqueIndexesAskedLate *rowbranch_ask_unique_indexes_late(EState *estate, bool goes_on);
extern void rowbranch_ask_unique_indexes_at_once(UniqueIndexesAskedLate *late);
extern void rowbranch_leave_unique_indexes_to_the_end(UniqueIndexesAskedLate *late);
extern void rowbranch_ask_unique_indexes_again(UniqueIndexesAskedLate *late);
extern void rowbranch_ask_no_check(ModifyTableState *writer);
extern void rowbranch_refuse_rows_left_on_no_branch(ModifyTableState *writer);
extern int	rowbranch_commands_stated(ModifyTableState *writer);
extern TriggerData *rowbranch_fired_for_a_row(FunctionCallInfo fcinfo, const char *function_name, bool is_before);
extern bool rowbranch_fires_in_the_session(Trigger *trigger);
extern Trigger *rowbranch_copy_trigger(Relation table, Oid trigger_oid);
extern bool rowbranch_trigger_may_assign(Oid table_oid);
extern void rowbranch_refuse_to_move_keys_under_triggers(Oid table_oid);
extern void rowbranch_silence_triggers(EState *estate);
extern List *rowbranch_indexes_the_statement_answers_for(void);
extern void rowbranch_go_back_to_the_statement(void);
extern void rowbranch_go_behind_the_triggers(void);
extern bool rowbranch_call_before_row_triggers(RowbranchRowEvent *event, HeapTuple *replaced);
extern void rowbranch_call_after_row_trigger(RowbranchRowEvent *event, Trigger *trigger);
extern ValueWatched *rowbranch_watch_the_value(Relation table, Oid index_oid, ModifyTableState *writer);
extern bool rowbranch_is_asked_about_the_value(ValueWatched *watched, Relation table, ModifyTableState *writer, TupleTableSlot *old_row, TupleTableSlot *new_row);
extern void rowbranch_ask_about_the_value(RowbranchRowEvent *event, Oid index_oid);
extern void rowbranch_leave_rechecks_to_the_relay(Oid beside_oid);
extern void rowbranch_drop_copies_without_some_versions(Oid history_oid);
extern void rowbranch_put_in_transition_tables(RowbranchRowEvent *event);
extern void rowbranch_watch_write(ModifyTableState *writer, bool is_of_a_merge);
extern void rowbranch_call_truncate_triggers(Oid table_oid, bool is_over);
extern void rowbranch_note_key_statement_of_the_table(void);
extern bool rowbranch_is_enabled_table(Oid table_oid);
extern void rowbranch_close_recordings(RowbranchRecordings *recordings);
extern void rowbranch_close_every_recording(void);
extern void rowbranch_fire_after_triggers(EState *estate);
extern void rowbranch_mark_as_replaced(Oid table_oid, const char *statement);
extern void rowbranch_refuse_snapshot_older_than_the_mark(Snapshot snapshot, Oid table_oid);
extern void rowbranch_refuse_snapshot_older_than_any_mark(Snapshot snapshot);
extern Oid	rowbranch_owner_of_the_extension_schema(void);
pg_noreturn extern void rowbranch_refuse_a_database_of_0_1(void);
extern void rowbranch_only_the_extension_body(const char *function_name);
extern void rowbranch_mark_next_statement_own(bool marked, const char *path_to_run_under, Oid role_to_run_as, TableReads table_reads);
extern void rowbranch_ask_the_policies_about(Oid role);
extern bool rowbranch_no_pin_can_need(int64 born_seq);
extern int64 rowbranch_seq_of_a_write(int64 newest_seq_of_the_key, bool adds_a_record);
extern bool rowbranch_this_transaction_pinned_after(int64 seq);
extern uint64 rowbranch_pins_taken_by_this_session(void);
extern bool rowbranch_this_transaction_left_rows_without_history(void);
extern bool rowbranch_this_transaction_enabled_after(Oid table_oid, CommandId command);
extern void rowbranch_note_rewritten(Oid relation_oid, CommandId before);
extern bool rowbranch_delete_record(Relation history, ItemPointer place, Snapshot now);
extern bool rowbranch_is_a_pin_reserved(void);
extern Snapshot rowbranch_snapshot_ahead_of_the_pins(bool waits, TransactionId *seen_by_every_pin);
extern uint64 rowbranch_delete_what_is_not_read(Oid table_oid, Snapshot ahead_of_the_pins, TransactionId seen_by_every_pin, bool waits);
extern bool rowbranch_pass_the_gate(bool passes);
extern bool rowbranch_is_keeping_in_step(void);
extern void rowbranch_rewrite_what_is_beside(PlannedStmt *statement, const char *query_string);
extern void rowbranch_stop_behind_the_catalog(void);
extern void rowbranch_note_the_names_to_be_given_again(Oid table_oid);
extern void rowbranch_note_an_index_made_again(Oid index_oid);
extern void rowbranch_note_an_index_that_is_back(Oid index_oid);
extern void rowbranch_refuse_to_lose_a_copy(void);
extern void rowbranch_note_the_rows_rewritten(void);
extern void rowbranch_run_utility(const RowbranchUtilityCall *call);
extern void rowbranch_renew_the_decisions(void);
extern void rowbranch_note_a_write(Oid relation_oid);
extern bool rowbranch_is_getting_values(Oid relation_oid);
extern void rowbranch_refuse_a_write_while_values_are_given(void);
extern void rowbranch_refuse_a_write_inside_a_rewrite(Oid relation_oid);
extern void rowbranch_bring_in_step_behind_a_rewrite(void);
extern void rowbranch_bring_in_step(void);
extern void rowbranch_run_the_gate_behind(Node *statement);
extern void rowbranch_keep_a_rewrite_from_branches(Oid table_oid);
extern int	rowbranch_keep_event_triggers_from_the_storage(Node *statement);
extern bool rowbranch_is_about_the_storage(Node *statement);
extern void rowbranch_quiet_event_triggers(void);
extern void rowbranch_begin_standing_in(RowbranchStandIn *stand_in, Node *statement);
extern void rowbranch_do_what_event_triggers_do(Node *statement);
extern void rowbranch_note_what_is_done(ObjectAccessType access, Oid class_oid, Oid object_oid, void *argument);
extern Expr *rowbranch_as_operand(Node *key, Oid operand_type);
extern RowbranchKeyChange *rowbranch_change_of_a_key(Relation table, AttrNumber attnum, Oid new_type, int32 new_type_modifier, Oid new_collation);
extern RowbranchKeyChanger *rowbranch_changer_of_keys(List *changes, int fixed_columns);
extern void rowbranch_change_the_key(RowbranchKeyChanger *changer, TupleTableSlot *row, TupleTableSlot *changed_row);
extern void rowbranch_end_changing_keys(RowbranchKeyChanger *changer);
extern bool rowbranch_has_a_row_of_the_key(Relation table, HeapTuple row, TupleDesc columns, int fixed_columns, Snapshot now);
extern RowbranchKeyFinder *rowbranch_finder_of_keys(Relation table, Snapshot now);
extern TupleTableSlot *rowbranch_row_of_the_key(RowbranchKeyFinder *finder, TupleTableSlot *row, int fixed_columns);
extern bool rowbranch_is_of_the_key_sought(RowbranchKeyFinder *finder, TupleTableSlot *row, int fixed_columns);
extern void rowbranch_end_finding(RowbranchKeyFinder *finder);
extern bool rowbranch_is_of_the_server(ErrorData *raised);
extern void rowbranch_give_what_was_drawn(RowbranchDrawing *noted, const RowbranchBesides *beside);
extern void rowbranch_follow_what_is_drawn(void);
extern void rowbranch_leave_the_branch_ahead_of_the_library(AlterTableStmt *alter);
extern void rowbranch_return_to_the_branch_left_ahead_of_the_library(void);
extern void rowbranch_refuse_a_concurrent_detach_in_a_transaction(Node *statement, bool is_top_level);
extern Oid	rowbranch_partition_taken_off;
extern RowbranchPartitionGainingKeys rowbranch_ask_ahead_of_a_change_of_partitions(AlterTableStmt *alter);
extern void rowbranch_ask_behind_a_change_of_partitions(RowbranchPartitionGainingKeys partition);
extern void rowbranch_ask_as_a_constraint_is_dropped(Oid constraint_oid);
extern void rowbranch_ask_every_key_to_stay(Relation relation, List *changes, int fixed_columns);
extern void rowbranch_refuse_beside_a_branch(Oid table_oid, char *refused, const char *hint);
extern void rowbranch_follow_catalog_changes(void);
extern void rowbranch_refuse_tables_joined_ahead_of_the_library(void);
extern void rowbranch_hold_back_writers_of_the_branch(void);
extern void rowbranch_wait_for_whoever_holds_back_writers(void);
extern bool rowbranch_truncate_restarts_identity(void);
extern void rowbranch_install_recheck_nodes(void);
extern void rowbranch_tie_the_branch_to_the_extension_there_is(void);
extern void rowbranch_hold_sources_through_a_wait(PlannedStmt *plan, bool asks_again);
extern bool rowbranch_has_a_volatile_condition(Query *statement);
extern bool rowbranch_read_sources_once(Query *reader, List *outer_with_queries);
extern bool rowbranch_is_same_value(Datum one, Datum other, Form_pg_attribute column);
extern bool rowbranch_with_query_walker(Node *node, void *context);
extern void rowbranch_index_the_versions(Oid history_oid, Oid index_oid);
extern Node *rowbranch_index_code_as_it_was_made(Relation index, AttrNumber attno);
extern bool rowbranch_has_code_without_a_path(Relation index, bool also_under_a_path_of_the_role);
extern void rowbranch_leave_copies_for_writes_out(RelOptInfo *rel, Oid history_oid);
extern void rowbranch_note_versions_without_keys(Oid table_oid, List *copies);
extern void rowbranch_refuse_to_tell_rows_not_read(Oid table_oid, List *rights_asked_for, bool locks_the_rows_it_meets, bool is_a_merge);
extern bool rowbranch_may_reach_rows_not_read(Oid table_oid, List *rights_asked_for);
extern Oid	rowbranch_index_code_without_a_path(Oid table_oid, bool also_under_a_path_of_the_role);
extern bool rowbranch_reads_every_row(Oid table_oid);
extern bool rowbranch_compares_keys_by_fixed_names(Oid table_oid);
extern int	rowbranch_begin_fixed_names(void);
extern bool rowbranch_reads_every_column(Oid table_oid);
extern bool rowbranch_reads_the_columns_of(Relation copy, Oid table_oid, int columns_ahead);
extern void rowbranch_read_catalogs_by_their_indexes(void);

#endif
