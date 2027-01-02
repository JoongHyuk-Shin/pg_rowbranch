#include "postgres.h"

#include <math.h>

#include "access/attmap.h"
#include "access/genam.h"
#include "access/htup_details.h"
#include "access/sysattr.h"
#include "access/parallel.h"
#include "access/stratnum.h"
#include "access/table.h"
#include "access/tableam.h"
#include "access/xact.h"
#include "catalog/dependency.h"
#include "catalog/namespace.h"
#include "catalog/pg_authid.h"
#include "commands/extension.h"
#include "catalog/pg_class.h"
#include "catalog/pg_collation.h"
#include "catalog/pg_constraint.h"
#include "catalog/pg_language_d.h"
#include "catalog/pg_namespace.h"
#include "catalog/pg_operator.h"
#include "catalog/pg_proc.h"
#include "catalog/pg_statistic.h"
#include "catalog/pg_trigger.h"
#include "catalog/pg_type.h"
#include "commands/trigger.h"
#include "executor/executor.h"
#include "executor/instrument.h"
#include "executor/nodeModifyTable.h"
#include "executor/tuptable.h"
#include "fmgr.h"
#include "miscadmin.h"
#include "nodes/execnodes.h"
#include "nodes/makefuncs.h"
#include "nodes/nodeFuncs.h"
#include "nodes/value.h"
#include "optimizer/clauses.h"
#include "optimizer/cost.h"
#include "optimizer/optimizer.h"
#include "optimizer/pathnode.h"
#include "optimizer/paths.h"
#include "optimizer/plancat.h"
#include "optimizer/planner.h"
#include "optimizer/prep.h"
#include "optimizer/restrictinfo.h"
#include "parser/analyze.h"
#include "parser/parse_coerce.h"
#include "parser/parse_func.h"
#include "parser/parse_oper.h"
#include "parser/parse_relation.h"
#include "parser/parsetree.h"
#include "replication/logicalworker.h"
#include "replication/walsender.h"
#include "rewrite/rewriteHandler.h"
#include "rewrite/rewriteManip.h"
#include "rewrite/rowsecurity.h"
#include "storage/bufpage.h"
#include "storage/lmgr.h"
#include "tcop/tcopprot.h"
#include "utils/acl.h"
#include "utils/array.h"
#include "utils/builtins.h"
#include "utils/datum.h"
#include "utils/fmgroids.h"
#include "utils/guc.h"
#include "utils/hsearch.h"
#include "utils/inval.h"
#include "utils/memutils.h"
#include "utils/lsyscache.h"
#include "utils/plancache.h"
#include "utils/rel.h"
#include "utils/relcache.h"
#include "utils/rls.h"
#include "utils/ruleutils.h"
#include "utils/selfuncs.h"
#include "utils/snapmgr.h"
#include "utils/syscache.h"
#include "utils/tuplestore.h"
#include "utils/typcache.h"

#include "rowbranch.h"

PG_FUNCTION_INFO_V1(rowbranch_forget_plans);
PG_FUNCTION_INFO_V1(rowbranch_kept_key);
PG_FUNCTION_INFO_V1(rowbranch_session_branch);
PG_FUNCTION_INFO_V1(rowbranch_raise_check_of_view);

#define MAIN_ARM_ALIAS "rb_main"
#define CLAIM_ALIAS "rb_claim"
#define INHERITED_ALIAS "rb_inherited"
#define KEYS_MET_ALIAS "rb_key"
#define POLICED_ALIAS "rb_policed "
#define ONLY_INHERITED_ALIAS "rb_only_inherited "
#define PAGES_PLANNED_AT_LEAST 10
#define FEWEST_ROWS_THAT_GO_BACK 100
#define GIVEN_ALIAS "rb_given"
#define MOVED_ALIAS "rb_moved"
#define CARRIED_NAME "rb_carried"
#define BRANCH_LIST_NAME 1
#define BRANCH_LIST_LAYER 2
#define BRANCH_LIST_PIN 4
#define BRANCH_LIST_IS_TAG 5
#define BRANCH_LOCK_MARK "rb_lock: the entry that holds the lock of the branch for a write, as named by pg_rowbranch"
#define MAIN_ARM_MARK "rb_main: the arm of a branch read over the table itself, as named by pg_rowbranch"
#define GIVER_ARM_MARK "rb_giver: the table itself in the rows the branch given by a merge reads, as named by pg_rowbranch"
#define ONLY_INHERITED_MARK "rb_only_inherited: the table in a lock that leaves out the rows of the branch itself, as named by pg_rowbranch"
#define CLAIM_MARK "rb_claim: the copy of inherited rows ahead of a branch write, as named by pg_rowbranch"
#define LOCK_CLAIM_MARK "rb_claim: the copy of inherited rows ahead of a row lock on a branch, as named by pg_rowbranch"
#define CLAIM_OF_A_TRUNCATE_MARK "rb_claim: the inherited rows a TRUNCATE on a branch marks as deleted, as named by pg_rowbranch"
#define PERMISSION_HOLDER_MARK "rb_checked: the entry that keeps the privileges of the table checked, as named by pg_rowbranch"
#define GIVEN_MARK "rb_given: the rows an INSERT ... ON CONFLICT gives, computed once, as named by pg_rowbranch"
#define MOVED_MARK "rb_moved: the rows an UPDATE of a key leaves at their old keys, as named by pg_rowbranch"
#define MOVED_MARK_WITH_PLACES MOVED_MARK ", with the place of each"
#define STATED_MARK "rb_stated: the rows an INSERT or an UPDATE on a branch writes, as named by pg_rowbranch"
#define DELETE_MARK "rb_gone: the rows a DELETE on a branch marks as deleted, as named by pg_rowbranch"
#define UPSERT_MARK "rb_upsert: the rows an INSERT ... ON CONFLICT DO UPDATE writes, as named by pg_rowbranch"
#define MERGE_MARK "rb_merge: the rows a MERGE on a branch writes, as named by pg_rowbranch"
#define KEY_IS_FREE_NAME "rb_key: that no inherited row holds the key of the row, as named by pg_rowbranch"
#define ROWS_THAT_MEET " each under its own command"
#define NEW_KEYS_MARK "rb_row: the rows an UPDATE of a key puts at their new keys, as named by pg_rowbranch"

StaticAssertDecl(sizeof(MOVED_MARK) > NAMEDATALEN, "a statement must not be able to name a WITH query as the moved rows are named");
StaticAssertDecl(sizeof(NEW_KEYS_MARK) > NAMEDATALEN, "a statement must not be able to write the mark of the rows at their new keys");
StaticAssertDecl(sizeof(MAIN_ARM_MARK) > NAMEDATALEN, "a statement must not be able to write the mark of the table arm");
StaticAssertDecl(sizeof(GIVER_ARM_MARK) > NAMEDATALEN, "a statement must not be able to write the mark of the table arm of the branch given");
StaticAssertDecl(sizeof(CLAIM_MARK) > NAMEDATALEN, "a statement must not be able to write the mark of the claim");
StaticAssertDecl(sizeof(LOCK_CLAIM_MARK) > NAMEDATALEN, "a statement must not be able to write the mark of the claim ahead of a lock");
StaticAssertDecl(sizeof(PERMISSION_HOLDER_MARK) > NAMEDATALEN, "a statement must not be able to write the mark of the privilege holder");
StaticAssertDecl(sizeof(GIVEN_MARK) > NAMEDATALEN, "a statement must not be able to name a WITH query as the given rows are named");
StaticAssertDecl(sizeof(ONLY_INHERITED_MARK) > NAMEDATALEN, "a statement must not be able to write the mark of a lock of inherited rows only");
#define TEMPLATE_CHECKS_AHEAD_OF_VALUES 2
#define PARKED_INDEX 1000000

typedef enum TemplateKind
{
	BRANCH_READ,
	CLAIM,
	LAYER_WRITE,
	CLAIM_GIVEN,
	LAYER_MOVE,
	CLAIM_GIVEN_VALUES,
	CLAIM_WITH_OWN_ROWS,
	CLAIM_GIVEN_WITH_OWN_ROWS,
	CLAIM_GIVEN_VALUES_WITH_OWN_ROWS
} TemplateKind;

typedef struct ConflictTarget
{
	bool		is_the_key;
	bool		is_every_index;
	List	   *other_indexes;
} ConflictTarget;

typedef struct OwnStatement
{
	Oid			role_to_run_as;
	Oid			role_asked_about;
	TableReads	table_reads;
} OwnStatement;

typedef struct KeyQuestion
{
	ExprState  *key_is_free;
	ExprState  *constraint;
	ResultRelInfo *written;
	EState	   *estate;
	bool		is_put_off;
} KeyQuestion;

typedef struct KeyOfAnAction
{
	ExprState  *condition;
	ResultRelInfo *written;
	EState	   *estate;
} KeyOfAnAction;

typedef struct RouteContext
{
	List	   *routed_reads;
	List	   *permission_holders;
	List	   *outer_with_queries;
	Query	   *statement;
	List	   *lock_claims;
	List	   *claims_ahead_of_with_queries;
	List	   *claims_behind_with_queries;
	List	   *questions_to_the_policies;
	int			depth;
} RouteContext;

typedef struct AbsentSide
{
	VarReturningType side;
	Index		target_index;
	int			sublevels_up;
	bool		only_of_a_tombstone;
} AbsentSide;

typedef struct ValuesOfTheMove
{
	Index		target_index;
	Index		put_index;
	Index		moved_rows_index;
	AttrNumber	last_new_value;
	int			sublevels_up;
	List	   *carried;
} ValuesOfTheMove;

typedef struct SystemColumnSearch
{
	Index		range_table_index;
	int			sublevels_up;
	AttrNumber	found;
} SystemColumnSearch;

typedef struct TemplateKey
{
	Oid			table_oid;
	int			kind;
	char		branch[NAMEDATALEN];
} TemplateKey;

typedef struct CachedTemplate
{
	TemplateKey key;
	Query	   *query;
} CachedTemplate;

typedef struct CteLevelContext
{
	int			depth;
	int			levels_added;
	List	   *statement_with_queries;
	const char *new_name;
	List	   *outer_with_queries;
} CteLevelContext;

typedef struct MoveUnderWay
{
	PlanState  *put;
	Oid			table_oid;
	int			nest_level;
} MoveUnderWay;

typedef struct WithQueryRead
{
	PlanState  *rows;
	ExecProcNodeMtd read_next;
	CommandId	command;
	CommandId  *command_now;
} WithQueryRead;

uint64		rowbranch_copies_made = 0;

static get_relation_stats_hook_type previous_get_relation_stats_hook = NULL;

static bool open_unions_walker(Node *node, void *context);
static void open_arms(Query *read, Node *setop);
static void open_arm(Query *arm);
static List *paths_through_only(PlannerInfo *root, RelOptInfo *rel, IndexOptInfo *index);
static void give_the_read_its_function(Query *arm);
static void expect_calls(Plan *node, double times, double share, int processes);
static void expect_calls_of_each(List *nodes, double times, double share, int processes);
static bool find_the_read(Node *node, void *call);
static bool is_the_read(Node *node);
static bool note_expected_calls(Node *node, void *calls);
static double rows_asked_about(Scan *scan, int processes);
static bool give_a_branch_read_the_statistics_of_its_table(PlannerInfo *root, RangeTblEntry *entry, AttrNumber attnum, VariableStatData *found);
static bool leave_the_statistics_out(PlannerInfo *root, RangeTblEntry *entry, AttrNumber attnum, VariableStatData *found);
static void tell_the_share_of_one_layer(PlannerInfo *root, RangeTblEntry *entry, VariableStatData *found);
static bool names_one_key(PlannerInfo *root, RelOptInfo *rel, AttrNumber by_column);
static bool is_the_key_of_one_branch(PlannerInfo *root, RelOptInfo *rel, AttrNumber attnum);
static int	columns_of_the_key(PlannerInfo *root, RelOptInfo *rel, IndexOptInfo *index);
static RangeTblEntry *read_of_the_arm(PlannerInfo *root, RangeTblEntry *entry);
static Index index_of_entry(PlannerInfo *root, RangeTblEntry *entry);
static void use_every_index_of_an_arm(PlannerInfo *root, RelOptInfo *rel, Index index, RangeTblEntry *entry);
static void leave_out_the_rows_of_other_branches(PlannerInfo *root, RelOptInfo *read);
static void expect_the_rows_claimed(PlannerInfo *root, RelOptInfo *rel, RangeTblEntry *entry);
static bool is_asked_for_each_outer_row(PlannerInfo *root, RelOptInfo *rel);
static double rows_claimed_by(PlannerGlobal *plans, int plan_id, Oid layer_oid);
static Index level_after_the_questions(PlannerInfo *root, RelOptInfo *rel);
static void charge_for_the_question(PlannerInfo *root, RelOptInfo *rel);
static void read_main_in_the_order_of_its_key(PlannerInfo *root, RelOptInfo *rel, const RowbranchPrice *price);
static void charge_for_going_back_to_pages(PlannerInfo *root, RelOptInfo *rel);
static void keep_the_cheapest_paths(RelOptInfo *rel);
static List *questions_of_the_read(RelOptInfo *rel, List **asked_first);
static double times_a_path_is_begun(PlannerInfo *root, Path *path);
static double processes_sharing(Path *path);
static bool is_along(Path *path, AttrNumber key_column);
static void note_rows_asked_about(PlannerInfo *root, RelOptInfo *rel);
static double share_through_an_index(PlannerInfo *root, RelOptInfo *rel, Path *path, List *asked_first);
static void gather_index_conditions(Path *path, List **conditions);
static void wait_for_the_first_row(List *ordered_paths);
static void sort_a_layer_told_by_distance(PlannerInfo *root, RelOptInfo *rel, RangeTblEntry *entry);
static void sort_an_arm_without_rows(PlannerInfo *root, RelOptInfo *rel, RangeTblEntry *entry);
static bool died_after_walker(Node *node, void *pin_seq);
static void read_a_layer_in_the_order_of_its_key(PlannerInfo *root, RelOptInfo *rel);
static RestrictInfo *condition_on_the_layer(RangeTblEntry *entry, RelOptInfo *rel);
static void put_conditions_of_the_branch_first(RangeTblEntry *branch_read);

static List *moves_under_way = NIL;
static List *with_queries_read = NIL;

static const char *const template_functions[] = {"branch_sql", "claim_sql", "write_sql", "claim_given_sql", "move_sql", "claim_given_values_sql",
	"claim_with_own_rows_sql", "claim_given_with_own_rows_sql", "claim_given_values_with_own_rows_sql"};

typedef struct BranchSetting
{
	Oid			storage;
	bool		is_set_by_a_statement;
	bool		is_main_for_a_statement;
	Oid			altered_oid;
} BranchSetting;

static post_parse_analyze_hook_type previous_post_parse_analyze_hook = NULL;
static planner_hook_type previous_planner_hook = NULL;
#if PG_VERSION_NUM >= 190000
static build_simple_rel_hook_type previous_build_simple_rel_hook = NULL;
#else
static get_relation_info_hook_type previous_get_relation_info_hook = NULL;
#endif
static set_rel_pathlist_hook_type previous_set_rel_pathlist_hook = NULL;
static needs_fmgr_hook_type previous_needs_fmgr_hook = NULL;
static ExecutorStart_hook_type previous_executor_start_hook = NULL;
static ExecutorRun_hook_type previous_executor_run_hook = NULL;
static ExecutorFinish_hook_type previous_executor_finish_hook = NULL;
bool		rowbranch_follows_what_is_there_now = false;
static char *session_branch = NULL;
static Oid	storage_last_seen = InvalidOid;
static Oid *storage_the_branch_is_of = NULL;
static bool branch_is_set_by_a_statement = false;
static bool goes_to_main_for_a_statement = false;
static bool is_on_main_for_a_statement = false;
static Oid	altered_by_the_statement = InvalidOid;
static const char write_on_main_for_a_statement[] = "\"%s\" cannot be written inside an ALTER TABLE from a session on a branch";
static HTAB *cached_reads = NULL;
static MemoryContext cached_reads_context = NULL;
static uint64 cached_reads_generation = 0;
static bool cache_callbacks_registered = false;
static uint64 pins_taken_before_this_transaction = 0;
static bool next_statement_is_own = false;
static bool next_plan_is_for_a_call = false;
static bool plans_for_a_call = false;
static const char *path_the_next_own_statement_runs_under = NULL;
static Oid	role_the_next_own_statement_runs_as = InvalidOid;
static Oid	role_the_next_own_statement_asks_about = InvalidOid;
static TableReads table_reads_of_the_next_own_statement = READS_AS_THE_ROLE;

static bool note_the_extension(char **new_value, void **extra, GucSource source);
static void note_the_storage(Oid storage_namespace);
static void branch_changed(const char *new_value, void *extra);
static const char *branch_named(const char *setting);
static void end_analysis_of_own_statement(ParseState *pstate, Query *statement, SINCE_19(const) JumbleState *jstate);
static PlannedStmt *route_planner(Query *parse, const char *query_string, int cursor_options, ParamListInfo bound_params ALSO_SINCE_19(ExplainState *explained));
static void add_arbiters(PlannedStmt *plan, Plan *node);
static List *every_index_that_holds(Oid layer_oid);
static const char *copies_met_by(RangeTblEntry *target, bool *rows_meet_each_other);
static Query *route_write(Query *write, RouteContext *context, CmdType *reported_command);
static bool branch_row_lock_walker(Node *node, void *context);
static void refuse_to_move_a_key_that_is_met(Oid table_oid);
static void refuse_to_move_keys_an_action_follows(Oid table_oid);
static void route_writes_in_with(Query *statement, RouteContext *context);
static void leave_keys_where_none_can_move(Query *write, Relation table);
static void leave_keys_assigned_in(List *assignments, Index target_index, Relation table);
static bool is_refused_to_move_keys(Relation table);
static bool is_followed_by_an_action(Trigger *trigger);
static bool is_routable_write(Query *write, Relation table);
static bool moves_a_key_that_is_met(Query *write, Relation table);
static bool merge_assigns_key(Query *merge, Relation table);
static bool has_action(Query *merge, CmdType command);
static bool policies_do_not_tell_actions_apart(Query *merge);
static List *policy_checks_of(Query *merge, WCOKind kind);
static bool assigns_key(List *assignments, Index target_index, Relation table);
static bool is_kept_key(TargetEntry *assignment, Index target_index, Relation table);
static Oid	kept_key_function(void);
static Bitmapset *columns_the_key_is_made_of(Relation table);
static bool assigns_from_one_subquery(Query *write);
static bool current_of_walker(Node *node, void *context);
static Oid	lock_branch_for_write(LOCKMODE mode);
static int32 layer_of_the_branch_now(void);
static Oid	lock_relation_of_the_branch_now(void);
static RangeTblEntry *branch_lock_holder_of(Oid lock_oid, LOCKMODE mode);
static CommonTableExpr *claim_of(Query *write, Relation table, bool reach_can_be_read, bool locks_own_rows, RouteContext *context);
static void mark_as_deleted(Query *claim);
static void take_stored_columns_along(Query *claim, Relation table);
static TargetEntry *add_to_the_claimed_rows(Query *claim, const char *source_name, const char *column_name);
static void claim_what_the_policies_leave_to_the_statement(Query *claimed_rows, RangeTblEntry *inherited, Query *write, RouteContext *context);
static bool reaches_one_row_at_most(Query *write, Relation table);
static bool is_fixed_by(Node *condition, AttrNumber attno, Oid operator_family, Index target_index);
static bool tells_the_rows_it_changes(Query *merge);
static bool may_leave_a_matched_row(Query *merge);
static CommonTableExpr *claim_of_rows_without_source(Query *merge, Relation table, bool reach_can_be_read, RouteContext *context);
static Query *reach_of(Query *write);
static bool read_again_walker(Node *node, void *context);
static void claim_what_the_statement_reaches(Query *claimed_rows, RangeTblEntry *inherited, Query *write, Relation table,
											 bool leaves_own_rows, RouteContext *context);
static void leave_own_rows_with_a_source(Query *claimed_rows, NullTest *is_without_source);
static void leave_own_rows_no_action_changes(Query *claimed_rows, Query *merge);
static void leave_own_rows_unless(Query *claimed_rows, CaseExpr *changed);
static bool raise_cte_levels_walker(Node *node, void *context_pointer);
static void count_reference(List *with_queries, const char *name);
static void take_rows_in_key_order(Query *claimed_rows, Relation table, Index target_index);
static void keep_one_row_per_key(Query *claimed_rows);
static void prefer_a_row_that_changes(Query *claimed_rows);
static ConflictTarget conflict_target_of(Query *write, Relation table);
static List *valid_ones_of(List *indexes);
static bool is_over_periods(Oid key_index);
static void refuse_index_not_held(ConflictTarget *met, Query *layer_write, Relation table);
static Oid index_of_the_check(Query *layer_write, int nth, const char **copy_name);
static CommonTableExpr *claim_of_given_rows(Query *write, Relation table, ConflictTarget *met, Query *layer_write, bool is_policed, RouteContext *context);
static void tell_rows_the_policies_hide(Query *claim, Query *write, ConflictTarget *met, Query *layer_write, RouteContext *context);
static Expr *check_that_refuses_the_row_met(Query *write);
static Expr *integer_constant(int32 value);
static Expr *list_of_the_targets(ConflictTarget *met, Query *layer_write);
static List *copies_of_the_target(ConflictTarget *met, Query *layer_write);
static Oid	role_that_writes(Query *write);
static void move_given_rows_to_with_query(Query *write, Relation table);
static Bitmapset *generated_columns_of(Relation table, Bitmapset *among);
static Query *rows_with_generated_columns(RangeTblEntry *rows, List *row_columns, Relation table, Bitmapset *generated);
static RangeTblEntry *inert_entry(void);
static void point_at_given_rows(Query *own_text);
static Query *move_rows_to_new_keys(Query *write, Relation table, Query *put, RouteContext *context);
static List *return_from_the_put(Query *write, Query *put);
static Node *returned_value_mutator(Node *node, void *context_pointer);
static bool is_held_by_a_restricting_key(Relation table);
static void carry_to_the_put(List *values, CommonTableExpr *moved_rows, Query *put);
static void read_carried_value(RangeTblEntry *rows, Var *value, CommonTableExpr *moved_rows);
static List *values_at_the_new_key(List *assignments, Relation table, Index target_index);
static void check_as_an_inserted_row(Query *put, List *checks_of_the_update, Index target_index);
static Query *move_target_to_layer(Query *write, Relation table, Query *layer_write, RouteContext *context);
static Oid	layer_written_by(Query *layer_write);
static void refuse_columns_changed_after_enable(Oid table_oid, Oid layer_oid);
static RTEPermissionInfo *layer_permission_of(Oid layer_oid, RTEPermissionInfo *table_permission);
static void raise_view_checks_without_the_row(Query *write);
static RangeTblEntry *permission_holder_of(Oid table_oid, Index permission_index);
static List *names_for_errors(Relation table, Oid layer_oid, Query *layer_write);
static Bitmapset *layer_columns_of(Bitmapset *table_columns);
static void route_actions(Query *merge, Query *layer_write, RouteContext *context);
static void refuse_a_taken_key_as_the_row_is_set(OnConflictExpr *conflict);
static void keep_policies_to_their_actions(Query *merge);
static Expr *action_is_an_update(Oid collation);
static Node *merge_action_mutator(Node *node, void *context_pointer);
static void add_layer_columns(Query *write, Query *layer_write);
static void add_branch_key_checks(Query *write, Query *layer_write, RouteContext *context);
static void fold_stated_conflict(Query *write, OnConflictExpr *stated, Relation table, ConflictTarget *met, Query *layer_write, RouteContext *context);
static void act_on_the_row_found(OnConflictExpr *folded, Expr *action, ConflictTarget *met, Query *layer_write);
static void keep_arms_of(OnConflictExpr *folded, List *indexes, Query *layer_write, Expr *action);
static void ask_about_hidden_rows(Query *write, ConflictTarget *met);
static Expr *first_known(Expr *answer, Expr *otherwise);
static char *mark_of_the_insert(OnConflictExpr *stated, ConflictTarget *met, Query *layer_write);
static Oid	primary_key_index_of(Oid table_oid);
static AttrMap *layer_attnos_of(int table_columns);
static Query *only_where_a_row_is(Query *rows, Index target_index);
static Expr *choose_by_tombstone(Var *tombstone_flag, Expr *of_a_tombstone, Expr *of_a_row);
static Var *tombstone_flag_of(Index target_index, Index sublevels_up, VarReturningType side);
static void keep_to_own_rows(Query *write, Query *layer_write);
static void put_own_rows_first(RangeTblEntry *target, Node *own_rows);
static void hold_unique_values(Query *write, Query *layer_write, RouteContext *context);
static bool writes_column_of(Query *write, Oid index_oid);
static bool assigns_column_of(List *assignments, Oid index_oid);
static void mark_dead_instead_of_delete(Query *write);
static void mark_target(Query *write, const char *mark);
static void return_null_for(Query *write, VarReturningType absent_side, bool only_of_a_tombstone);
static Node *absent_side_mutator(Node *node, void *context_pointer);
static Query *given_rows_of(Query *insert);
static bool route_walker(Node *node, void *context_pointer);
static bool is_read_of_enabled_table(Query *query, Index range_table_index, RouteContext *context);
static void lock_rows_of_the_branch(Query *query, RouteContext *context);
static bool reaches_what_a_claim_cannot_read(Query *query, Query *statement, int depth);
static bool merge_support_walker(Node *node, void *context);
static Query *claim_ahead_of_lock(Query *query, Index locked_index, bool reach_can_be_read, RouteContext *context);
static void number_columns_as_in_the_layer(Query *query, Index locked_index);
static void lock_the_layer_instead(Query *query, Index locked_index, RouteContext *context);
static bool tells_rows_without_a_match(Query *write);
static void keep_unions_of_the_user_apart(Query *write);
static void keep_apart_if_it_unites_rows_of_the_branch(Query *rows);
static bool unites_rows_of_the_branch(Query *rows);
static bool branch_read_walker(Node *node, void *context);
static void route_reference(Query *query, RangeTblEntry *reference, RouteContext *context);
static Query *template_of(Oid table_oid, TemplateKind kind);
static bool is_pin_of_the_branch_now(int64 pin);
static bool lock_relations_walker(Node *node, void *context);
static void remember_read(TemplateKey *key, Query *read);
static void forget_cached_reads(void);
static void forget_on_relation_change(Datum arg, Oid relation_oid);
static void forget_at_transaction_end(XactEvent event, void *arg);
static void forget_on_subtransaction_abort(SubXactEvent event, SubTransactionId subtransaction, SubTransactionId parent, void *arg);
static void forget_an_undone_branch(void);
static Query *build_template(Oid table_oid, TemplateKind kind, int64 *built_for_pin);
static bool own_statement_walker(Node *node, void *context);
static void let_read_what_is_stored(Node *node);
static void go_past_the_policies(Query *statement, OwnStatement *own);
static void put_rows_to_the_policies(Query *statement, Index range_table_index, Oid asking_role);
static Query *question_to_the_policies(const char *asked, Oid table_oid, Oid asking_role);
static void compute_stored_columns(RangeTblEntry *row, Oid table_oid);
static void put_claims_of_locks_in_their_order(Query *statement, RouteContext *context);
static bool refuse_unpermitted_write_walker(Node *node, void *context);
static bool is_closed_to_the_user(Query *query, RangeTblEntry *reference);
static Snapshot snapshot_of_the_branch_list(void);
static bool own_text_walker(Node *node, void *context);
static void refuse_a_system_column(Query *query, Index range_table_index);
static AttrNumber system_column_named(Query *query, Index range_table_index);
static bool system_column_walker(Node *node, void *context_pointer);
static bool keeps_sql_function_whole(Oid function_oid);
static void refuse_what_is_not_routed(QueryDesc *query_desc, int eflags);
static void refuse_writes_on_main_for_a_statement(PlannedStmt *statement);
static void refuse_rule_statement_on_enabled_table(PlannedStmt *rule_statement);
static void refuse_snapshot_older_than_the_rows(QueryDesc *query_desc);
static void refuse_reads_of_key_statement(PlannedStmt *key_statement);
static void note_writes_of_key_statement(PlannedStmt *key_statement);
static void refuse_reference_left_on_main(RangeTblEntry *reference, bool is_written);
static bool is_key_statement_of_postgres(QueryDesc *query_desc, int eflags);
static bool is_started_by_a_key(QueryDesc *query_desc, int eflags);
static bool is_table_arm(RangeTblEntry *reference, int64 *planned_pin);
static bool snapshot_shows_pin(Snapshot snapshot, int64 pin);
static bool read_listed_branch(Snapshot snapshot, int64 *listed_pin, int32 *listed_layer, bool *is_tag);
static void refuse_writes_of_a_branch_inside_a_rewrite(PlannedStmt *statement);
static void refuse_writes_of_a_branch_given(PlannedStmt *statement);
static void refuse_write_on_a_tag(void);
static bool asks_for_a_key_to_write(PlannerInfo *root);
#if PG_VERSION_NUM >= 190000
static void plan_small_relation_as_ten_pages(PlannerInfo *root, RelOptInfo *rel, RangeTblEntry *reference);
#else
static void plan_small_relation_as_ten_pages(PlannerInfo *root, Oid relation_oid, bool inhparent, RelOptInfo *rel);
#endif
static void plan_as_ten_pages(PlannerInfo *root, Oid relation_oid, RelOptInfo *rel);
static void run_with_the_statement_noted(QueryDesc *query_desc, ScanDirection direction, uint64 count);
static void finish_with_the_statement_noted(QueryDesc *query_desc);
static RowbranchStatement statement_of(QueryDesc *query_desc, RowbranchStatement *caller);
static bool writes_a_layer(PlannedStmt *statement);
static bool is_of_a_merge(QueryDesc *query_desc);
static bool is_part_of_a_merge(QueryDesc *query_desc);
static void watch_writes_of(QueryDesc *query_desc);
static void claim_before_run(QueryDesc *query_desc, ScanDirection direction, uint64 count);
static void run_claims_of(QueryDesc *query_desc);
static void refuse_what_a_writer_cannot_compute(PlanState *node, List *rights_asked_for);
static bool locks_the_rows_it_meets(ModifyTableState *writer);
static void prepare_to_write(PlanState *node, EState *estate, bool is_path_of_another);
static void meet_the_copies_first(ModifyTableState *writer, EState *estate);
static void compute_every_generated_column(ResultRelInfo *written, EState *estate);
static void compute_no_generated_column_of_a_deleted_row(ResultRelInfo *written, EState *estate);
static void share_the_key_of_a_row_met(ResultRelInfo *written);
static void tell_triggers_the_columns_changed(ResultRelInfo *written, EState *estate);
static void ask_no_exclusion_again(ResultRelInfo *written, Bitmapset *changed);
static void take_keys_from_those_who_share_them(ModifyTableState *writer, EState *estate);
static void ask_for_the_key_after_the_constraints(ResultRelInfo *written, EState *estate);
static void compile_the_constraints(ResultRelInfo *written, EState *estate);
static bool take_keys_as_actions_are_chosen(List *actions, ResultRelInfo *written, EState *estate);
static bool may_take_a_row_off_its_key(MergeAction *action, ResultRelInfo *written, EState *estate);
static Datum choose_the_action_and_take_the_key(ExprState *asked, ExprContext *row_read, bool *is_null);
static ExprState *answered_by(ExprStateEvalFunc function, void *asked_about, uint8 flags, EState *estate);
static Datum refuse_a_null_and_then_ask_for_the_key(ExprState *asked, ExprContext *row_read, bool *is_null);
static Datum put_the_key_question_off(ExprState *asked, ExprContext *row_read, bool *is_null);
static Datum ask_the_constraint_and_then_the_key(ExprState *asked, ExprContext *row_read, bool *is_null);
static bool may_change_a_key(ModifyTableState *writer, EState *estate);
static bool has_a_column_of_a_key(const Bitmapset *assigned, ResultRelInfo *written);
static bool takes_keys(ResultRelInfo *written);
static bool takes_keys_of_the_rows_of(ModifyTableState *claim, EState *estate);
static void take_the_key_of(TupleTableSlot *row, PlanState *rows);
static void take_the_key_at(ItemPointerData place, ResultRelInfo *written, EState *estate);
static ModifyTableState *writer_of(PlanState *rows);
static TupleTableSlot *each_row_once_its_key_is_taken(PlanState *rows);
static void copy_rows_as_they_are_stored(ModifyTableState *claim);
static TupleTableSlot *each_row_under_its_own_command(PlanState *rows);
static TupleTableSlot *each_added_row_under_its_own_command(PlanState *rows);
static void finish_with_the_errors_of_the_table(QueryDesc *query_desc);
static void refuse_rows_given_to_a_partition(EState *estate);
static void raise_as_of_the_table(QueryDesc *query_desc, MemoryContext caller_context);
static void raise_reference_of_every_branch(ErrorData *raised);
static void raise_lock_of_the_table(ErrorData *raised, List *names);
static void raise_not_null_of_the_table(ErrorData *raised, List *names, Oid table_oid, EState *estate);
static char *column_left_null(ErrorData *raised, Oid table_oid);
static bool may_read_the_whole_table(Oid table_oid);
static void raise_check_of_the_table(ErrorData *raised, List *names, Oid table_oid, EState *estate);
static char *failing_row_of_the_table(ErrorData *raised, Oid table_oid, EState *estate);
static TupleTableSlot *row_with_a_null_in(ErrorData *raised, EState *estate);
static void raise_unique_of_the_table(ErrorData *raised, List *names, Oid table_oid);
static void raise_exclusion_of_the_table(ErrorData *raised, List *names, Oid table_oid);
static char *without_the_layer_of_a_key(char *detail, const char *layer_name, const char *ahead, const char *columns);
static char *without_leading_values(const char *detail, const char *opening, int values);
static List *claims_not_run(EState *estate);
static List *puts_not_prepared(QueryDesc *query_desc);
static bool is_stopped_with_rows_to_put(QueryDesc *query_desc);
static void note_move_under_way(PlanState *put);
static void forget_moves_from(int nest_level);
static bool is_being_moved(Oid table_oid);
static void refuse_rows_of_branches_under_a_move(PlannedStmt *statement);
static void forget_move(PlanState *put);
static TupleTableSlot *put_after_the_move(PlanState *put);
static bool move_walker(PlanState *node, void *context);
static CommandId *keep_with_queries_from_seeing_claims(QueryDesc *query_desc, CommandId first_claim_command);
static bool with_query_walker(PlanState *node, void *context);
static bool locking_walker(PlanState *node, void *context);
static TupleTableSlot *read_at_its_command(PlanState *rows);
static void forget_with_queries_of(void *estate);
static bool write_read_walker(PlanState *node, void *context);
static void read_to_the_end(CteScanState *reader);
static bool is_write_marked(PlanState *node, EState *estate, CmdType operation, const char *mark);
static void run_claim(ModifyTableState *claim, EState *estate, CommandId claim_command);
static void copy_every_row(ModifyTableState *claim);
static bool is_written_by(ModifyTableState *claim, TupleTableSlot *row_met);
static void refuse_another_row(Oid table_oid);
static TupleTableSlot *compute_at_statement_command(PlanState *rows);
static bool is_claim(ModifyTableState *writer, EState *estate);
static bool is_marked_as_a_claim(RangeTblEntry *target);
static bool is_claim_ahead_of_lock(ModifyTableState *claim, EState *estate);
static bool is_marked(RangeTblEntry *reference, const char *mark);
static int	column_count_of(Oid relation_oid);
static bool is_on_branch(void);
static bool is_a_branch_named(void);
static bool was_kept_beside(Oid table_oid);
static void refuse_table_left_behind(Oid table_oid);

void
rowbranch_install_routing(void)
{
	DefineCustomStringVariable("rowbranch.branch", "Branch whose rows this session reads and writes.", NULL,
							   &session_branch, "", PGC_USERSET, 0, note_the_extension, branch_changed, NULL);
	MarkGUCPrefixReserved("rowbranch");
	previous_get_relation_stats_hook = get_relation_stats_hook;
	get_relation_stats_hook = give_a_branch_read_the_statistics_of_its_table;
	previous_post_parse_analyze_hook = post_parse_analyze_hook;
	post_parse_analyze_hook = end_analysis_of_own_statement;
	previous_planner_hook = planner_hook;
	planner_hook = route_planner;
#if PG_VERSION_NUM >= 190000
	previous_build_simple_rel_hook = build_simple_rel_hook;
	build_simple_rel_hook = plan_small_relation_as_ten_pages;
#else
	previous_get_relation_info_hook = get_relation_info_hook;
	get_relation_info_hook = plan_small_relation_as_ten_pages;
#endif
	previous_set_rel_pathlist_hook = set_rel_pathlist_hook;
	set_rel_pathlist_hook = use_every_index_of_an_arm;
	previous_needs_fmgr_hook = needs_fmgr_hook;
	needs_fmgr_hook = keeps_sql_function_whole;
	previous_executor_start_hook = ExecutorStart_hook;
	ExecutorStart_hook = refuse_what_is_not_routed;
	previous_executor_run_hook = ExecutorRun_hook;
	ExecutorRun_hook = run_with_the_statement_noted;
	previous_executor_finish_hook = ExecutorFinish_hook;
	ExecutorFinish_hook = finish_with_the_statement_noted;
}

Datum
rowbranch_forget_plans(PG_FUNCTION_ARGS)
{
	rowbranch_only_the_extension_body("forget_plans");
	if (SearchSysCacheExists1(RELOID, ObjectIdGetDatum(PG_GETARG_OID(0))))
		CacheInvalidateRelcacheByRelid(PG_GETARG_OID(0));
	PG_RETURN_VOID();
}

Datum
rowbranch_raise_check_of_view(PG_FUNCTION_ARGS)
{
	ereport(ERROR,
			(errcode(ERRCODE_WITH_CHECK_OPTION_VIOLATION),
			 errmsg("new row violates check option for view \"%s\"", text_to_cstring(PG_GETARG_TEXT_PP(0)))));
	PG_RETURN_BOOL(false);
}

static bool
note_the_extension(char **new_value, void **extra, GucSource source)
{
	BranchSetting *setting = guc_malloc(LOG, sizeof(BranchSetting));
	bool		is_main_for_a_statement = goes_to_main_for_a_statement;

	goes_to_main_for_a_statement = false;
	if (setting == NULL)
		return false;
	setting->storage = InvalidOid;
	setting->is_set_by_a_statement = source >= PGC_S_SESSION;
	setting->is_main_for_a_statement = is_main_for_a_statement;
	setting->altered_oid = is_main_for_a_statement ? altered_by_the_statement : InvalidOid;
	if (IsTransactionState() && OidIsValid(MyDatabaseId))
	{
		note_the_storage(get_namespace_oid("rowbranch_storage", true));
		setting->storage = storage_last_seen;
	}
	*extra = setting;
	return true;
}

static void
note_the_storage(Oid storage_namespace)
{
	if (OidIsValid(storage_namespace))
		storage_last_seen = storage_namespace;
}

void
rowbranch_tie_the_branch_to_the_extension_there_is(void)
{
	*storage_the_branch_is_of = InvalidOid;
}

static void
branch_changed(const char *new_value, void *extra)
{
	BranchSetting *setting = extra;
	bool		is_as_it_was = session_branch != NULL && strcmp(branch_named(session_branch), branch_named(new_value)) == 0 &&
		(branch_is_set_by_a_statement == setting->is_set_by_a_statement || !(IsLogicalWorker() || am_walsender));

	storage_the_branch_is_of = &setting->storage;
	branch_is_set_by_a_statement = setting->is_set_by_a_statement;
	altered_by_the_statement = setting->altered_oid;
	is_on_main_for_a_statement = setting->is_main_for_a_statement;
	if (!is_as_it_was)
		ResetPlanCache();
}

static const char *
branch_named(const char *setting)
{
	return setting[0] == '\0' ? "main" : setting;
}

void
rowbranch_go_to_main_for_a_statement(Oid altered_oid, bool refuses_writes)
{
	altered_by_the_statement = altered_oid;
	goes_to_main_for_a_statement = refuses_writes;
	(void) set_config_option("rowbranch.branch", "main", PGC_USERSET, PGC_S_SESSION, GUC_ACTION_SAVE, true, 0, false);
}

bool
rowbranch_is_on_main_for_a_statement(void)
{
	return is_on_main_for_a_statement;
}

void
rowbranch_refuse_a_write_on_main_for_a_statement(Oid table_oid)
{
	ereport(ERROR,
			(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
			 errmsg(write_on_main_for_a_statement, get_rel_name(table_oid)),
			 errdetail("An ALTER TABLE runs on main, so the write would go there."),
			 table_oid == altered_by_the_statement ? 0 : errhint("Run the ALTER TABLE from a session on main, or give the function that writes a SET clause for rowbranch.branch.")));
}

bool
rowbranch_is_of_a_write_on_main_for_a_statement(ErrorData *raised)
{
	return raised->message_id != NULL && strcmp(raised->message_id, write_on_main_for_a_statement) == 0;
}

void
rowbranch_mark_next_statement_own(bool marked, const char *path_to_run_under, Oid role_to_run_as, TableReads table_reads)
{
	next_statement_is_own = marked;
	next_plan_is_for_a_call = marked;
	path_the_next_own_statement_runs_under = marked ? path_to_run_under : NULL;
	role_the_next_own_statement_runs_as = marked ? role_to_run_as : InvalidOid;
	role_the_next_own_statement_asks_about = role_the_next_own_statement_runs_as;
	table_reads_of_the_next_own_statement = table_reads;
}

void
rowbranch_ask_the_policies_about(Oid role)
{
	role_the_next_own_statement_asks_about = role;
}

static void
end_analysis_of_own_statement(ParseState *pstate, Query *statement, SINCE_19(const) JumbleState *jstate)
{
	bool		is_own = next_statement_is_own;
	const char *path_to_run_under = path_the_next_own_statement_runs_under;
	OwnStatement own = {.role_to_run_as = role_the_next_own_statement_runs_as,.role_asked_about = role_the_next_own_statement_asks_about,
	.table_reads = table_reads_of_the_next_own_statement};

	next_statement_is_own = false;
	path_the_next_own_statement_runs_under = NULL;
	role_the_next_own_statement_runs_as = InvalidOid;
	if (is_own)
		(void) own_statement_walker((Node *) statement, &own);
	if (OidIsValid(own.role_to_run_as))
	{
		Oid			analysing_role;
		int			security_context;

		GetUserIdAndSecContext(&analysing_role, &security_context);
		SetUserIdAndSecContext(own.role_to_run_as, security_context | SECURITY_LOCAL_USERID_CHANGE);
	}
	if (path_to_run_under != NULL)
		(void) set_config_option("search_path", path_to_run_under, PGC_USERSET, PGC_S_SESSION, GUC_ACTION_SAVE, true, 0, false);
	if (previous_post_parse_analyze_hook)
		previous_post_parse_analyze_hook(pstate, statement, jstate);
}

static bool
own_statement_walker(Node *node, void *context)
{
	if (node == NULL)
		return false;
	if (IsA(node, Query))
	{
		Query	   *statement = (Query *) node;
		Oid			extension_schema = get_namespace_oid("rowbranch", false);
		Oid			storage_schema = get_namespace_oid("rowbranch_storage", false);
		OwnStatement *own = context;
		ListCell   *cell;

		foreach(cell, statement->rteperminfos)
		{
			RTEPermissionInfo *permission = lfirst_node(RTEPermissionInfo, cell);
			Oid			schema_of_relation = get_rel_namespace(permission->relid);

			if (schema_of_relation == extension_schema || schema_of_relation == storage_schema)
				permission->checkAsUser = rowbranch_owner_of_relation(permission->relid);
			else if (OidIsValid(own->role_to_run_as) && own->table_reads != READS_PAST_RIGHTS &&
					 object_aclcheck(NamespaceRelationId, schema_of_relation, own->role_to_run_as, ACL_USAGE) != ACLCHECK_OK)
				aclcheck_error(ACLCHECK_NO_PRIV, OBJECT_SCHEMA, get_namespace_name(schema_of_relation));
		}
		if (own->table_reads != READS_AS_THE_ROLE)
			go_past_the_policies(statement, own);
		give_the_read_its_function(statement);
		foreach_node(RangeTblEntry, reference, statement->rtable)
		{
			if (reference->rtekind == RTE_RELATION && is_marked(reference, MAIN_ARM_ALIAS))
				reference->eref->aliasname = pstrdup(GIVER_ARM_MARK);
			else if (reference->rtekind == RTE_RELATION && is_marked(reference, ONLY_INHERITED_ALIAS))
				reference->eref->aliasname = pstrdup(ONLY_INHERITED_MARK);
		}
		(void) query_tree_walker(statement, own_statement_walker, context, 0);
		for (int index = 1; index <= list_length(statement->rtable); index++)
			if (rt_fetch(index, statement->rtable)->rtekind == RTE_SUBQUERY && is_marked(rt_fetch(index, statement->rtable), POLICED_ALIAS))
				put_rows_to_the_policies(statement, index, own->role_asked_about);
		return false;
	}
	let_read_what_is_stored(node);
	return expression_tree_walker(node, own_statement_walker, context);
}

static void
let_read_what_is_stored(Node *node)
{
	FuncExpr   *call = (FuncExpr *) node;

	if (IsA(node, FuncExpr) && get_func_namespace(call->funcid) == get_namespace_oid("rowbranch", false) && strcmp(get_func_name(call->funcid), "rows_holding") == 0)
		call->location = CALL_OF_A_BRANCH_WRITE;
}

static void
go_past_the_policies(Query *statement, OwnStatement *own)
{
	foreach_node(RTEPermissionInfo, permission, statement->rteperminfos)
	{
		if (OidIsValid(permission->checkAsUser))
			continue;
		permission->checkAsUser = own->role_to_run_as;
		if (own->table_reads == READS_PAST_POLICIES && !ExecCheckOneRelPerms(permission))
			aclcheck_error(ACLCHECK_NO_PRIV, OBJECT_TABLE, get_rel_name(permission->relid));
		permission->checkAsUser = BOOTSTRAP_SUPERUSERID;
	}
}

static void
put_rows_to_the_policies(Query *statement, Index range_table_index, Oid asking_role)
{
	RangeTblEntry *rows = rt_fetch(range_table_index, statement->rtable);
	char	   *asked = pstrdup(rows->eref->aliasname + strlen(POLICED_ALIAS));
	char	   *table_behind = strrchr(asked, ' ');
	Oid			table_oid = (Oid) strtoul(table_behind + 1, NULL, 10);
	Query	   *question;

	*table_behind = '\0';
	if (strcmp(asked, "combined to") == 0)
	{
		compute_stored_columns(rows, table_oid);
		asked = "updated to";
	}
	question = question_to_the_policies(asked, table_oid, asking_role);
	rows->securityQuals = (List *) question->jointree->quals;
	rows->security_barrier = true;
	ChangeVarNodes((Node *) rows->securityQuals, 1, range_table_index, 0);
	statement->hasSubLinks |= question->hasSubLinks;
}

static Query *
question_to_the_policies(const char *asked, Oid table_oid, Oid asking_role)
{
	Query	   *question = makeNode(Query);
	RangeTblEntry *row = makeNode(RangeTblEntry);
	RTEPermissionInfo *permission;
	bool		asks_about_a_new_row = strcmp(asked, "inserted") == 0 || strcmp(asked, "updated to") == 0;
	List	   *conditions;
	List	   *checks;
	Relation	table;

	row->rtekind = RTE_RELATION;
	row->relid = table_oid;
	row->relkind = get_rel_relkind(table_oid);
	row->rellockmode = AccessShareLock;
	row->eref = makeAlias(get_rel_name(table_oid), NIL);
	question->rtable = list_make1(row);
	permission = addRTEPermissionInfo(&question->rteperminfos, row);
	permission->checkAsUser = asking_role;
	question->commandType = CMD_SELECT;
	if (strcmp(asked, "seen") != 0)
	{
		question->resultRelation = 1;
		question->commandType = strcmp(asked, "inserted") == 0 ? CMD_INSERT : strncmp(asked, "updated", strlen("updated")) == 0 ? CMD_UPDATE : CMD_DELETE;
	}
	if (strcmp(asked, "inserted") != 0 && strcmp(asked, "dropped") != 0)
		permission->requiredPerms = ACL_SELECT;
	get_row_security_policies(question, row, 1, &conditions, &checks, &question->hasRowSecurity, &question->hasSubLinks);
	if (asks_about_a_new_row)
	{
		conditions = NIL;
		foreach_node(WithCheckOption, check, checks)
			conditions = lappend(conditions, check->qual);
	}
	table = table_open(table_oid, AccessShareLock);
	question->jointree = makeFromExpr(NIL, expand_generated_columns_in_expr((Node *) conditions, table, 1));
	table_close(table, NoLock);
	if (system_column_named(question, 1) != InvalidAttrNumber)
		ereport(ERROR,
				(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
				 errmsg("a row-level security policy of \"%s\" that reads a system column cannot be applied to the rows of a branch", get_rel_name(table_oid))));
	if (question->hasSubLinks)
		AcquireRewriteLocks(question, true, false);
	return question;
}

static void
compute_stored_columns(RangeTblEntry *row, Oid table_oid)
{
	Relation	table = table_open(table_oid, AccessShareLock);
	List	   *columns_given = copyObject(row->subquery->targetList);

	foreach_node(TargetEntry, column, row->subquery->targetList)
	{
		if (TupleDescAttr(RelationGetDescr(table), column->resno - 1)->attgenerated == ATTRIBUTE_GENERATED_STORED)
			column->expr = (Expr *) ReplaceVarsFromTargetList(build_generation_expression(table, column->resno), 1, 0, row, columns_given,
															  0, REPLACEVARS_REPORT_ERROR, 0, NULL);
	}
	table_close(table, NoLock);
}

static bool
open_unions_walker(Node *node, void *context)
{
	if (node == NULL)
		return false;
	if (IsA(node, Query))
	{
		Query	   *query = (Query *) node;

		if (query->setOperations != NULL && ((SetOperationStmt *) query->setOperations)->op == SETOP_UNION && ((SetOperationStmt *) query->setOperations)->all)
			open_arms(query, query->setOperations);
		return query_tree_walker(query, open_unions_walker, context, 0);
	}
	return expression_tree_walker(node, open_unions_walker, context);
}

static void
open_arms(Query *read, Node *setop)
{
	if (IsA(setop, SetOperationStmt))
	{
		open_arms(read, ((SetOperationStmt *) setop)->larg);
		open_arms(read, ((SetOperationStmt *) setop)->rarg);
		return;
	}
	open_arm(rt_fetch(((RangeTblRef *) setop)->rtindex, read->rtable)->subquery);
}

static void
open_arm(Query *arm)
{
	RangeTblEntry *entry;

	if (list_length(arm->rtable) != 1 || arm->jointree->quals == NULL)
		return;
	entry = linitial_node(RangeTblEntry, arm->rtable);
	if (entry->rtekind != RTE_RELATION)
		return;
	entry->securityQuals = lappend(entry->securityQuals, arm->jointree->quals);
	arm->jointree->quals = NULL;
}

static bool
give_a_branch_read_the_statistics_of_its_table(PlannerInfo *root, RangeTblEntry *entry, AttrNumber attnum, VariableStatData *found)
{
	bool		is_read;
	bool		is_arm;
	RangeTblEntry *read;

	if (previous_get_relation_stats_hook && previous_get_relation_stats_hook(root, entry, attnum, found))
		return true;
	if (leave_the_statistics_out(root, entry, attnum, found))
		return true;
	if (plans_for_a_call && entry->rtekind == RTE_RELATION && attnum == LAYER_NUMBER_ATTNO && rowbranch_is_layer(entry->relid))
	{
		found->statsTuple = SearchSysCache3(STATRELATTINH, ObjectIdGetDatum(entry->relid), Int16GetDatum(attnum), BoolGetDatum(false));
		found->freefunc = ReleaseSysCache;
		if (HeapTupleIsValid(found->statsTuple))
			tell_the_share_of_one_layer(root, entry, found);
		return true;
	}
	if (!is_on_branch() || attnum <= 0)
		return false;
	is_read = entry->rtekind == RTE_SUBQUERY && OidIsValid(entry->relid) && entry->relkind == RELKIND_RELATION;
	read = is_read ? entry : read_of_the_arm(root, entry);
	is_arm = !is_read && read != NULL;
	if (!is_read && !is_arm)
		return false;
	found->statsTuple = SearchSysCache3(STATRELATTINH, ObjectIdGetDatum(entry->relid), Int16GetDatum(attnum), BoolGetDatum(false));
	found->freefunc = ReleaseSysCache;
	found->acl_ok = list_length(read->securityQuals) <= 1 && pg_class_aclcheck(read->relid, GetUserId(), ACL_SELECT) == ACLCHECK_OK;
	if (is_arm && attnum == LAYER_NUMBER_ATTNO && HeapTupleIsValid(found->statsTuple) && rowbranch_is_layer(entry->relid))
		tell_the_share_of_one_layer(root, entry, found);
	return true;
}

static bool
leave_the_statistics_out(PlannerInfo *root, RangeTblEntry *entry, AttrNumber attnum, VariableStatData *found)
{
	RelOptInfo *rel;

	if (entry->rtekind != RTE_RELATION || attnum <= 0 || !rowbranch_is_kept_beside_a_table(entry->relid))
		return false;
	rel = find_base_rel_noerr(root, index_of_entry(root, entry));
	if (!plans_for_a_call && (rel == NULL || !names_one_key(root, rel, InvalidAttrNumber)))
		return false;
	if (strcmp(get_attname(entry->relid, attnum, false), "rb_layer") == 0)
		return false;
	found->statsTuple = NULL;
	if (plans_for_a_call || names_one_key(root, rel, attnum))
		found->statsTuple = rowbranch_statistics_in_the_table(entry->relid, attnum);
	found->freefunc = ReleaseSysCache;
	found->isunique = rel != NULL && is_the_key_of_one_branch(root, rel, attnum);
	return true;
}

static void
tell_the_share_of_one_layer(PlannerInfo *root, RangeTblEntry *entry, VariableStatData *found)
{
	RelOptInfo *rel = find_base_rel_noerr(root, index_of_entry(root, entry));
	RestrictInfo *of_the_layer = rel == NULL ? NULL : condition_on_the_layer(entry, rel);
	double		rows;
	HeapTuple	counted;

	if (of_the_layer == NULL || names_one_key(root, rel, InvalidAttrNumber))
		return;
	rows = rowbranch_entries_counted_for_the_plan(entry->relid, DatumGetInt32(lsecond_node(Const, castNode(OpExpr, of_the_layer->clause)->args)->constvalue));
	rows = Max(rows, rel->tuples * PAGES_PLANNED_AT_LEAST / rel->pages);
	counted = heap_copytuple(found->statsTuple);
	((Form_pg_statistic) GETSTRUCT(counted))->stanullfrac = 1 - Min(1, rows / rel->tuples);
	ReleaseSysCache(found->statsTuple);
	found->statsTuple = counted;
	found->freefunc = heap_freetuple;
}

static bool
names_one_key(PlannerInfo *root, RelOptInfo *rel, AttrNumber by_column)
{
	foreach_node(IndexOptInfo, index, rel->indexlist)
	{
		int			key_columns = columns_of_the_key(root, rel, index);
		bool		is_of_the_key = key_columns > 0 && by_column == InvalidAttrNumber;
		bool		is_given = true;

		for (int column = 0; column < key_columns; column++)
			is_of_the_key |= index->indexkeys[column] == by_column;
		for (int column = 0; column < key_columns && is_of_the_key && is_given; column++)
			is_given = rowbranch_is_column_given(rel, index->indexkeys[column]);
		if (is_of_the_key && is_given)
			return true;
	}
	return false;
}

static bool
is_the_key_of_one_branch(PlannerInfo *root, RelOptInfo *rel, AttrNumber attnum)
{
	Oid			storage_oid = planner_rt_fetch(rel->relid, root)->relid;

	foreach_node(IndexOptInfo, index, rel->indexlist)
	{
		int			key_columns = columns_of_the_key(root, rel, index);

		if (key_columns > 0 && index->indexkeys[key_columns - 1] == attnum &&
			(key_columns == 1 || (key_columns == 2 && strcmp(get_attname(storage_oid, index->indexkeys[0], false), "rb_layer") == 0)))
			return true;
	}
	return false;
}

static int
columns_of_the_key(PlannerInfo *root, RelOptInfo *rel, IndexOptInfo *index)
{
	if (index->indpred != NIL)
		return 0;
	if (index->unique)
		return index->nkeycolumns;
	return index->indexkeys[index->nkeycolumns - 1] == RECORD_DIED_SEQ && !rowbranch_is_layer(planner_rt_fetch(rel->relid, root)->relid) ? index->nkeycolumns - 1 : 0;
}

static RangeTblEntry *
read_of_the_arm(PlannerInfo *root, RangeTblEntry *entry)
{
	AppendRelInfo *arm;
	RangeTblEntry *read;

	if (entry->rtekind != RTE_RELATION || entry->securityQuals == NIL || root->append_rel_array == NULL)
		return NULL;
	arm = root->append_rel_array[index_of_entry(root, entry)];
	read = arm == NULL ? NULL : root->simple_rte_array[arm->parent_relid];
	return read != NULL && read->rtekind == RTE_SUBQUERY && OidIsValid(read->relid) && read->relkind == RELKIND_RELATION ? read : NULL;
}

static Index
index_of_entry(PlannerInfo *root, RangeTblEntry *entry)
{
	Index		index = root->simple_rel_array_size - 1;

	while (index > 0 && root->simple_rte_array[index] != entry)
		index--;
	return index;
}

static void
use_every_index_of_an_arm(PlannerInfo *root, RelOptInfo *rel, Index index, RangeTblEntry *entry)
{
	if (previous_set_rel_pathlist_hook)
		previous_set_rel_pathlist_hook(root, rel, index, entry);
	if (!is_on_branch() || IS_DUMMY_REL(rel))
		return;
	if (entry->rtekind == RTE_RELATION && entry->securityQuals != NIL &&
		(rel->reloptkind == RELOPT_OTHER_MEMBER_REL || get_rel_namespace(entry->relid) == get_namespace_oid("rowbranch_storage", true)) &&
		root->qual_security_level > 0 && rel->baserestrict_min_security == 0)
	{
		List	   *paths = rel->pathlist;
		List	   *partial_paths = rel->partial_pathlist;

		rel->baserestrict_min_security = level_after_the_questions(root, rel);
		rel->pathlist = rel->partial_pathlist = NIL;
		create_index_paths(root, rel);
		read_a_layer_in_the_order_of_its_key(root, rel);
		rel->pathlist = list_concat(paths, rel->pathlist);
		rel->partial_pathlist = list_concat(partial_paths, rel->partial_pathlist);
		if (rel->reloptkind == RELOPT_OTHER_MEMBER_REL)
		{
			charge_for_the_question(root, rel);
			charge_for_going_back_to_pages(root, rel);
		}
		keep_the_cheapest_paths(rel);
	}
	if (rel->reloptkind == RELOPT_OTHER_MEMBER_REL && entry->rtekind == RTE_RELATION && entry->securityQuals != NIL)
	{
		wait_for_the_first_row(rel->pathlist);
		wait_for_the_first_row(rel->partial_pathlist);
		sort_a_layer_told_by_distance(root, rel, entry);
		sort_an_arm_without_rows(root, rel, entry);
	}
	if (entry->rtekind == RTE_RELATION)
		note_rows_asked_about(root, rel);
	if (entry->rtekind == RTE_SUBQUERY && entry->inh && OidIsValid(entry->relid))
		leave_out_the_rows_of_other_branches(root, rel);
	if (entry->rtekind == RTE_RELATION && rel->reloptkind == RELOPT_BASEREL)
		expect_the_rows_claimed(root, rel, entry);
}

static void
expect_the_rows_claimed(PlannerInfo *root, RelOptInfo *rel, RangeTblEntry *entry)
{
	double		claimed = 0;

	if (!rowbranch_is_layer(entry->relid) || names_one_key(root, rel, InvalidAttrNumber) || is_asked_for_each_outer_row(root, rel))
		return;
	for (PlannerInfo *statement = root; statement != NULL; statement = statement->parent_root)
	{
		foreach_int(plan_id, statement->cte_plan_ids)
			claimed += rows_claimed_by(root->glob, plan_id, entry->relid);
	}
	rel->rows = Max(rel->rows, claimed);
	foreach_ptr(Path, path, rel->pathlist)
	{
		if (path->param_info == NULL)
			path->rows = Max(path->rows, claimed);
	}
}

static bool
is_asked_for_each_outer_row(PlannerInfo *root, RelOptInfo *rel)
{
	Bitmapset  *asked = NULL;

	foreach_node(RestrictInfo, condition, rel->baserestrictinfo)
		asked = bms_join(asked, pull_paramids(condition->clause));
	for (PlannerInfo *outer = root->parent_root; outer != NULL; outer = outer->parent_root)
	{
		foreach_node(PlannerParamItem, given, outer->plan_params)
		{
			if (bms_is_member(given->paramId, asked))
				return true;
		}
	}
	return false;
}

static double
rows_claimed_by(PlannerGlobal *plans, int plan_id, Oid layer_oid)
{
	Plan	   *claim = plan_id > 0 ? list_nth(plans->subplans, plan_id - 1) : NULL;
	RangeTblEntry *target;

	if (claim == NULL || !IsA(claim, ModifyTable))
		return 0;
	target = rt_fetch(linitial_int(((ModifyTable *) claim)->resultRelations), list_nth_node(PlannerInfo, plans->subroots, plan_id - 1)->parse->rtable);
	return target->relid == layer_oid && is_marked_as_a_claim(target) ? outerPlan(claim)->plan_rows : 0;
}

static void
leave_out_the_rows_of_other_branches(PlannerInfo *root, RelOptInfo *read)
{
	foreach_node(AppendRelInfo, arm, root->append_rel_list)
	{
		RelOptInfo *rel = arm->parent_relid == read->relid ? root->simple_rel_array[arm->child_relid] : NULL;
		RestrictInfo *of_the_layer = rel != NULL && rel->rtekind == RTE_RELATION ? condition_on_the_layer(root->simple_rte_array[rel->relid], rel) : NULL;

		if (of_the_layer != NULL)
			read->tuples -= rel->tuples * (1 - clause_selectivity(root, (Node *) of_the_layer, 0, JOIN_INNER, NULL));
	}
}

static Index
level_after_the_questions(PlannerInfo *root, RelOptInfo *rel)
{
	Index		level = root->qual_security_level;

	foreach_node(RestrictInfo, clause, rel->baserestrictinfo)
	{
		if (clause->security_level > 0 && !is_the_read((Node *) clause->clause))
			level = Min(level, clause->security_level);
	}
	return level;
}

static void
charge_for_the_question(PlannerInfo *root, RelOptInfo *rel)
{
	List	   *asked_first;
	List	   *questions = questions_of_the_read(rel, &asked_first);
	RowbranchPrice *prices = palloc_array(RowbranchPrice, list_length(questions));
	double		rows_of_the_table;

	if (questions == NIL || rowbranch_is_about_one_key(root, linitial_node(FuncExpr, questions)->args))
		return;
	foreach_node(FuncExpr, question, questions)
		prices[foreach_current_index(question)] = rowbranch_price_of_the_keys(question);
	read_main_in_the_order_of_its_key(root, rel, &prices[0]);
	rows_of_the_table = rel->tuples * clauselist_selectivity(root, asked_first, rel->relid, JOIN_INNER, NULL);
	foreach_ptr(Path, path, list_concat_copy(rel->pathlist, rel->partial_pathlist))
	{
		bool		is_through_an_index = IsA(path, IndexPath) || IsA(path, BitmapHeapPath);
		double		times = times_a_path_is_begun(root, path);
		double		rows = times * (is_through_an_index ? rel->tuples * share_through_an_index(root, rel, path, asked_first) : rows_of_the_table);

		for (int question = 0; question < list_length(questions); question++)
		{
			Cost		once;
			Cost		of_the_rows = rowbranch_cost_of_asking(&prices[question], rows, Max(1, rel->tuples),
															  is_along(path, prices[question].first_key_column), path->parallel_workers > 0, &once);

			path->total_cost += (once + of_the_rows / processes_sharing(path)) / times;
		}
	}
}

static void
read_main_in_the_order_of_its_key(PlannerInfo *root, RelOptInfo *rel, const RowbranchPrice *price)
{
	if (!price->can_be_read_in_order || (price->can_be_held && price->is_held_whole))
		return;
	foreach_node(IndexOptInfo, index, rel->indexlist)
	{
		Path	   *in_parallel;

		if (index->indexkeys[0] != price->first_key_column || !index->unique || index->sortopfamily == NULL || index->indpred != NIL)
			continue;
		rel->pathlist = lappend(rel->pathlist, create_index_path(root, index, NIL, NIL, NIL, NIL, ForwardScanDirection, false, rel->lateral_relids, 1, false));
		if (!index->amcanparallel || !rel->consider_parallel || rel->lateral_relids != NULL)
			continue;
		in_parallel = (Path *) create_index_path(root, index, NIL, NIL, NIL, NIL, ForwardScanDirection, false, NULL, 1, true);
		if (in_parallel->parallel_workers > 0)
			rel->partial_pathlist = lappend(rel->partial_pathlist, in_parallel);
	}
}

static void
charge_for_going_back_to_pages(PlannerInfo *root, RelOptInfo *rel)
{
	foreach_ptr(Path, path, list_concat_copy(rel->pathlist, rel->partial_pathlist))
	{
		double		times = times_a_path_is_begun(root, path);
		Cost		index_startup;
		Cost		index_total;
		Selectivity share;
		double		correlation;
		double		pages;

		if (path->pathtype != T_IndexScan || times * rel->tuples * ((IndexPath *) path)->indexselectivity < FEWEST_ROWS_THAT_GO_BACK)
			continue;
		((IndexPath *) path)->indexinfo->amcostestimate(root, (IndexPath *) path, times, &index_startup, &index_total, &share, &correlation, &pages);
		path->total_cost += rel->tuples * share * (1 - correlation * correlation) * ROWBRANCH_COST_OF_A_PAGE_SEEN_BEFORE / processes_sharing(path);
	}
}

static void
keep_the_cheapest_paths(RelOptInfo *rel)
{
	List	   *paths = rel->pathlist;
	List	   *partial_paths = rel->partial_pathlist;

	rel->pathlist = rel->partial_pathlist = NIL;
	foreach_ptr(Path, path, paths)
		add_path(rel, path);
	foreach_ptr(Path, path, partial_paths)
		add_partial_path(rel, path);
}

static List *
questions_of_the_read(RelOptInfo *rel, List **asked_first)
{
	List	   *questions = NIL;

	*asked_first = NIL;
	foreach_node(RestrictInfo, clause, rel->baserestrictinfo)
	{
		FuncExpr   *call = NULL;
		bool		is_told_by_the_sequence = clause->security_level == 0 && is_orclause(clause->clause);

		if (find_the_read((Node *) clause->clause, &call))
			questions = lappend(questions, call);
		else if (!is_told_by_the_sequence && (clause->leakproof || clause->security_level == 0))
			*asked_first = lappend(*asked_first, clause);
	}
	return questions;
}

static double
times_a_path_is_begun(PlannerInfo *root, Path *path)
{
	double		times = 0;
	int			outer = -1;

	while (path->param_info != NULL && (outer = bms_next_member(path->param_info->ppi_req_outer, outer)) >= 0)
	{
		RelOptInfo *outer_rel = outer < root->simple_rel_array_size ? root->simple_rel_array[outer] : NULL;

		if (outer_rel != NULL && (times == 0 || outer_rel->rows < times))
			times = outer_rel->rows;
	}
	return Max(1, times);
}

static double
processes_sharing(Path *path)
{
	double		of_the_leader = parallel_leader_participation ? 1.0 - 0.3 * path->parallel_workers : 0;

	return path->parallel_workers == 0 ? 1 : path->parallel_workers + Max(0, of_the_leader);
}

static bool
is_along(Path *path, AttrNumber key_column)
{
	IndexOptInfo *index = IsA(path, IndexPath) ? ((IndexPath *) path)->indexinfo : NULL;

	return index != NULL && (index->indexkeys[0] == key_column || (index->unique && index->nkeycolumns > 1 && index->indexkeys[1] == key_column));
}

static void
note_rows_asked_about(PlannerInfo *root, RelOptInfo *rel)
{
	List	   *asked_first;
	List	   *of_the_read = questions_of_the_read(rel, &asked_first);
	double		rows;

	if (of_the_read == NIL)
		return;
	rows = rel->tuples * clauselist_selectivity(root, asked_first, rel->relid, JOIN_INNER, NULL);
	foreach_ptr(Path, path, list_concat_copy(rel->pathlist, rel->partial_pathlist))
	{
		if (path->param_info == NULL && (IsA(path, IndexPath) || IsA(path, BitmapHeapPath)))
			rows = Min(rows, rel->tuples * share_through_an_index(root, rel, path, asked_first));
	}
	(void) note_expected_calls((Node *) of_the_read, &rows);
}

static double
share_through_an_index(PlannerInfo *root, RelOptInfo *rel, Path *path, List *asked_first)
{
	Path	   *of_the_index = IsA(path, BitmapHeapPath) ? ((BitmapHeapPath *) path)->bitmapqual : path;
	List	   *told_by_the_index = NIL;
	Cost		cost;
	Selectivity share;

	cost_bitmap_tree_node(of_the_index, &cost, &share);
	gather_index_conditions(of_the_index, &told_by_the_index);
	return share * clauselist_selectivity(root, list_difference_ptr(asked_first, told_by_the_index), rel->relid, JOIN_INNER, NULL);
}

static void
gather_index_conditions(Path *path, List **conditions)
{
	if (IsA(path, IndexPath))
	{
		foreach_node(IndexClause, clause, ((IndexPath *) path)->indexclauses)
			*conditions = lappend(*conditions, clause->rinfo);
		return;
	}
	foreach_ptr(Path, part, IsA(path, BitmapAndPath) ? ((BitmapAndPath *) path)->bitmapquals : ((BitmapOrPath *) path)->bitmapquals)
		gather_index_conditions(part, conditions);
}

static void
wait_for_the_first_row(List *ordered_paths)
{
	foreach_ptr(Path, path, ordered_paths)
	{
		if (path->pathkeys != NIL)
			path->startup_cost += (path->total_cost - path->startup_cost) / Max(1, path->rows);
	}
}

static void
sort_a_layer_told_by_distance(PlannerInfo *root, RelOptInfo *rel, RangeTblEntry *entry)
{
	RestrictInfo *of_the_layer = rowbranch_is_layer(entry->relid) ? condition_on_the_layer(entry, rel) : NULL;
	List	   *distances = NIL;
	List	   *orders = NIL;
	Path	   *cheapest = NULL;
	double		counted;
	double		share_there;

	if (of_the_layer == NULL)
		return;
	foreach_ptr(Path, path, rel->pathlist)
	{
		if (path->param_info != NULL)
			continue;
		if (IsA(path, IndexPath) && ((IndexPath *) path)->indexorderbys != NIL)
		{
			distances = lappend(distances, path);
			orders = list_append_unique_ptr(orders, path->pathkeys);
		}
		else if (cheapest == NULL || compare_path_costs(path, cheapest, TOTAL_COST) < 0)
			cheapest = path;
	}
	if (distances == NIL || cheapest == NULL)
		return;
	counted = rowbranch_entries_counted_for_the_plan(entry->relid, DatumGetInt32(lsecond_node(Const, castNode(OpExpr, of_the_layer->clause)->args)->constvalue));
	share_there = Min(1, counted * rel->pages / (rel->tuples * PAGES_PLANNED_AT_LEAST));
	foreach_ptr(Path, path, distances)
		path->startup_cost += (path->total_cost - path->startup_cost) / Max(1, path->rows * share_there);
	foreach_ptr(List, order, orders)
		rel->pathlist = lappend(rel->pathlist, create_sort_path(root, rel, cheapest, order, -1));
}

static void
sort_an_arm_without_rows(PlannerInfo *root, RelOptInfo *rel, RangeTblEntry *entry)
{
	List	   *orders = NIL;
	List	   *made = NIL;
	Path	   *cheapest = NULL;
	Path	   *cheapest_shared = NULL;
	Const	   *pin_seq = NULL;

	if (get_rel_namespace(entry->relid) != get_namespace_oid("rowbranch_storage", true) || strncmp(get_rel_name(entry->relid), "layer_", strlen("layer_")) == 0)
		return;
	foreach_ptr(Path, path, rel->pathlist)
	{
		if (path->param_info != NULL)
			continue;
		if (path->pathkeys != NIL && !list_member_ptr(orders, path->pathkeys))
			orders = lappend(orders, path->pathkeys);
		if (cheapest == NULL || compare_path_costs(path, cheapest, TOTAL_COST) < 0)
			cheapest = path;
	}
	foreach_ptr(Path, path, rel->partial_pathlist)
	{
		if (cheapest_shared == NULL || compare_path_costs(path, cheapest_shared, TOTAL_COST) < 0)
			cheapest_shared = path;
	}
	if (orders == NIL || !died_after_walker((Node *) extract_actual_clauses(rel->baserestrictinfo, false), &pin_seq) ||
		rowbranch_ends_with_a_record_after(entry->relid, DatumGetInt64(pin_seq->constvalue)))
		return;
	foreach_ptr(Path, path, rel->pathlist)
	{
		if (path->pathkeys != NIL)
			path->startup_cost = path->total_cost;
	}
	foreach_ptr(List, order, orders)
	{
		double		rows;

		made = lappend(made, create_sort_path(root, rel, cheapest, order, -1));
		if (cheapest_shared == NULL)
			continue;
		rows = cheapest_shared->rows * cheapest_shared->parallel_workers;
		made = lappend(made, create_gather_merge_path(root, rel, (Path *) create_sort_path(root, rel, cheapest_shared, order, -1), rel->reltarget, order, NULL, &rows));
	}
	rel->pathlist = list_concat(rel->pathlist, made);
}

static bool
died_after_walker(Node *node, void *pin_seq)
{
	OpExpr	   *compared = (OpExpr *) node;

	if (node == NULL)
		return false;
	if (IsA(node, OpExpr) && compared->opfuncid == F_INT8GT && IsA(linitial(compared->args), Var) && IsA(lsecond(compared->args), Const) &&
		linitial_node(Var, compared->args)->varattno == RECORD_DIED_SEQ)
	{
		*(Const **) pin_seq = lsecond_node(Const, compared->args);
		return true;
	}
	return expression_tree_walker(node, died_after_walker, pin_seq);
}

static void
read_a_layer_in_the_order_of_its_key(PlannerInfo *root, RelOptInfo *rel)
{
	RangeTblEntry *entry = root->simple_rte_array[rel->relid];
	RestrictInfo *of_the_layer;

	if (!has_useful_pathkeys(root, rel) || get_rel_namespace(entry->relid) != get_namespace_oid("rowbranch_storage", true))
		return;
	of_the_layer = condition_on_the_layer(entry, rel);
	if (of_the_layer == NULL)
		return;
	foreach_node(IndexOptInfo, index, rel->indexlist)
	{
		IndexOptInfo behind_the_layer;
		List	   *made = NIL;
		List	   *with_every_condition;

		if (index->sortopfamily == NULL || index->nkeycolumns < 2 || index->indexkeys[0] != ((Var *) linitial(((OpExpr *) of_the_layer->clause)->args))->varattno ||
			(index->indpred != NIL && !index->predOK))
			continue;
		with_every_condition = paths_through_only(root, rel, index);
		memcpy(&behind_the_layer, index, sizeof(IndexOptInfo));
		behind_the_layer.nkeycolumns--;
		behind_the_layer.ncolumns--;
		behind_the_layer.indexkeys++;
		behind_the_layer.indexcollations++;
		behind_the_layer.opfamily++;
		behind_the_layer.opcintype++;
		behind_the_layer.sortopfamily++;
		behind_the_layer.reverse_sort++;
		behind_the_layer.nulls_first++;
		behind_the_layer.indextlist = list_copy_tail(index->indextlist, 1);
		for (int way = 0; way < 2; way++)
		{
			ScanDirection direction = way == 0 ? ForwardScanDirection : BackwardScanDirection;
			List	   *order = truncate_useless_pathkeys(root, rel, build_index_pathkeys(root, &behind_the_layer, direction));
			IndexClause *clause = makeNode(IndexClause);

			if (order == NIL)
				continue;
			foreach_ptr(Path, path, with_every_condition)
			{
				IndexPath  *known = (IndexPath *) path;
				IndexPath  *ordered;

				if (!IsA(path, IndexPath) || known->indexclauses == NIL || path->pathkeys != NIL || path->param_info != NULL)
					continue;
				ordered = makeNode(IndexPath);
				memcpy(ordered, known, sizeof(IndexPath));
				ordered->indexinfo = index;
				ordered->path.parent = rel;
				ordered->indexscandir = direction;
				ordered->path.pathkeys = order;
				made = lappend(made, ordered);
			}
			clause->rinfo = of_the_layer;
			clause->indexquals = list_make1(of_the_layer);
			clause->indexcol = 0;
			made = lappend(made, create_index_path(root, index, list_make1(clause), NIL, NIL, order, direction, false, rel->lateral_relids, 1.0, false));
		}
		foreach_ptr(Path, path, made)
			add_path(rel, path);
	}
}

static RestrictInfo *
condition_on_the_layer(RangeTblEntry *entry, RelOptInfo *rel)
{
	foreach_node(RestrictInfo, clause, rel->baserestrictinfo)
	{
		OpExpr	   *compared = (OpExpr *) clause->clause;

		if (clause->security_level == 0 && IsA(compared, OpExpr) && compared->opno == Int4EqualOperator && IsA(linitial(compared->args), Var) &&
			IsA(lsecond(compared->args), Const) && strcmp(get_attname(entry->relid, ((Var *) linitial(compared->args))->varattno, false), "rb_layer") == 0)
			return clause;
	}
	return NULL;
}

static List *
paths_through_only(PlannerInfo *root, RelOptInfo *rel, IndexOptInfo *index)
{
	RelOptInfo	alone;
	IndexOptInfo only_in_order;

	memcpy(&alone, rel, sizeof(RelOptInfo));
	memcpy(&only_in_order, index, sizeof(IndexOptInfo));
	only_in_order.rel = &alone;
	only_in_order.amhasgetbitmap = false;
	alone.indexlist = list_make1(&only_in_order);
	alone.pathlist = NIL;
	alone.partial_pathlist = NIL;
	alone.joininfo = NIL;
	alone.has_eclass_joins = false;
	alone.consider_parallel = false;
	create_index_paths(root, &alone);
	return alone.pathlist;
}

static void
give_the_read_its_function(Query *arm)
{
	Node	   *conditions = arm->jointree == NULL ? NULL : arm->jointree->quals;
	Oid			any_arguments[1] = {InvalidOid};

	if (conditions == NULL)
		return;
	foreach_ptr(FuncExpr, call, is_andclause(conditions) ? ((BoolExpr *) conditions)->args : list_make1(conditions))
	{
		if (!IsA(call, FuncExpr) || get_func_namespace(call->funcid) != get_namespace_oid("rowbranch", false) ||
			strcmp(get_func_name(call->funcid), "ask_if_inherited") != 0)
			continue;
		call->funcid = LookupFuncName(list_make2(makeString("rowbranch"), makeString("is_inherited")), -1, any_arguments, false);
		call->args = lcons(makeNullConst(INTERNALOID, -1, InvalidOid), call->args);
	}
}

static void
expect_calls(Plan *node, double times, double share, int processes)
{
	double		share_below = share;

	if (node == NULL)
		return;
	check_stack_depth();
	switch (nodeTag(node))
	{
		case T_SeqScan:
		case T_IndexScan:
		case T_IndexOnlyScan:
		case T_BitmapHeapScan:
		case T_TidScan:
		case T_TidRangeScan:
		case T_SampleScan:
			{
				double		calls = rows_asked_about((Scan *) node, processes) * times * share;

				(void) note_expected_calls((Node *) node->qual, &calls);
				return;
			}
		case T_Append:
			expect_calls_of_each(((Append *) node)->appendplans, times, share, processes);
			return;
		case T_MergeAppend:
			expect_calls_of_each(((MergeAppend *) node)->mergeplans, times, share, processes);
			return;
		case T_SubqueryScan:
			expect_calls(((SubqueryScan *) node)->subplan, times, share, processes);
			return;
		case T_CustomScan:
			expect_calls_of_each(((CustomScan *) node)->custom_plans, times, share, processes);
			return;
		case T_NestLoop:
			expect_calls(outerPlan(node), times, share, processes);
			expect_calls(innerPlan(node), -fabs(times) * Max(1, outerPlan(node)->plan_rows * share), 1, processes);
			return;
		case T_Gather:
			processes = ((Gather *) node)->num_workers + 1;
			break;
		case T_GatherMerge:
			processes = ((GatherMerge *) node)->num_workers + 1;
			break;
		case T_Limit:
			share_below = share * Min(1, node->plan_rows / Max(1, outerPlan(node)->plan_rows));
			break;
		case T_Sort:
		case T_Agg:
		case T_Hash:
		case T_Material:
		case T_WindowAgg:
			share_below = 1;
			break;
		default:
			break;
	}
	expect_calls(outerPlan(node), times, share_below, processes);
	expect_calls(innerPlan(node), times, share_below, processes);
}

static void
expect_calls_of_each(List *nodes, double times, double share, int processes)
{
	foreach_ptr(Plan, node, nodes)
		expect_calls(node, times, share, processes);
}

static double
rows_asked_about(Scan *scan, int processes)
{
	FuncExpr   *call = NULL;
	Const	   *asked_about;

	if (!find_the_read((Node *) scan->plan.qual, &call))
		return 0;
	asked_about = lsecond_node(Const, call->args);
	if (asked_about->constisnull || (!IsA(scan, SeqScan) && !scan->plan.parallel_aware && !bms_is_empty(scan->plan.allParam)))
		return 2 * scan->plan.plan_rows;
	return DatumGetFloat8(asked_about->constvalue) / (scan->plan.parallel_aware ? processes : 1);
}

static bool
find_the_read(Node *node, void *call)
{
	if (node == NULL)
		return false;
	if (is_the_read(node))
	{
		*(FuncExpr **) call = (FuncExpr *) node;
		return true;
	}
	return expression_tree_walker(node, find_the_read, call);
}

static bool
is_the_read(Node *node)
{
	return IsA(node, FuncExpr) && list_length(((FuncExpr *) node)->args) > 1 && IsA(linitial(((FuncExpr *) node)->args), Const) &&
		linitial_node(Const, ((FuncExpr *) node)->args)->consttype == INTERNALOID;
}

static bool
note_expected_calls(Node *node, void *calls)
{
	if (node == NULL)
		return false;
	if (is_the_read(node))
		lsecond(((FuncExpr *) node)->args) = makeConst(FLOAT8OID, -1, InvalidOid, sizeof(float8), Float8GetDatum(rint(*(double *) calls)), false, FLOAT8PASSBYVAL);
	return expression_tree_walker(node, note_expected_calls, calls);
}

static void
put_conditions_of_the_branch_first(RangeTblEntry *branch_read)
{
	branch_read->securityQuals = lcons(makeBoolConst(true, false), branch_read->securityQuals);
}

static PlannedStmt *
route_planner(Query *parse, const char *query_string, int cursor_options, ParamListInfo bound_params ALSO_SINCE_19(ExplainState *explained))
{
	CmdType		reported_command = CMD_UNKNOWN;
	PlannedStmt *plan;
	ListCell   *cell;
	bool		is_rule_statement_of_key_action = is_on_branch() && InNoForceRLSOperation() && parse->querySource != QSRC_ORIGINAL;
	bool		asks_again = is_on_branch() && rowbranch_has_a_volatile_condition(parse);
	bool		caller_plans_for_a_call = plans_for_a_call;

	plans_for_a_call = next_plan_is_for_a_call;
	next_plan_is_for_a_call = false;
	rowbranch_begin_plan();
	if (is_on_branch() && (!InNoForceRLSOperation() || rowbranch_relay_is_under_way()))
	{
		RouteContext context = {NIL};

		refuse_unpermitted_write_walker((Node *) parse, NULL);
		parse = route_write(parse, &context, &reported_command);
		route_writes_in_with(parse, &context);
		context.statement = parse;
		route_walker((Node *) parse, &context);
		foreach(cell, context.lock_claims)
			route_walker(lfirst(cell), &context);
		context.depth = 1;
		foreach(cell, context.questions_to_the_policies)
			route_walker(lfirst(cell), &context);
		put_claims_of_locks_in_their_order(parse, &context);
		rowbranch_refuse_code_without_a_path_in(parse);
	}
	if (is_a_branch_named() && !is_on_branch())
		cursor_options &= ~CURSOR_OPT_PARALLEL_OK;
	if (previous_planner_hook)
		plan = previous_planner_hook(parse, query_string, cursor_options, bound_params ALSO_SINCE_19(explained));
	else
		plan = standard_planner(parse, query_string, cursor_options, bound_params ALSO_SINCE_19(explained));
	plans_for_a_call = caller_plans_for_a_call;
	if (is_on_branch())
	{
		expect_calls(plan->planTree, 1, 1, 1);
		foreach(cell, plan->subplans)
			expect_calls(lfirst(cell), 1, 1, 1);
	}
	if (is_rule_statement_of_key_action)
		refuse_rule_statement_on_enabled_table(plan);
	add_arbiters(plan, plan->planTree);
	foreach(cell, plan->subplans)
		add_arbiters(plan, lfirst(cell));
	if (is_on_branch())
		rowbranch_hold_sources_through_a_wait(plan, asks_again);
	if (reported_command != CMD_UNKNOWN)
		plan->commandType = reported_command;
	return plan;
}

static void
put_claims_of_locks_in_their_order(Query *statement, RouteContext *context)
{
	List	   *ahead = list_copy(context->claims_ahead_of_with_queries);
	List	   *others = list_difference_ptr(list_difference_ptr(statement->cteList, ahead), context->claims_behind_with_queries);

	statement->cteList = list_concat(list_concat(ahead, others), context->claims_behind_with_queries);
}

static bool
refuse_unpermitted_write_walker(Node *node, void *context)
{
	if (node == NULL)
		return false;
	if (IsA(node, Query))
	{
		Query	   *query = (Query *) node;

		for (int index = 1; index <= list_length(query->rtable); index++)
		{
			RangeTblEntry *reference = rt_fetch(index, query->rtable);

			if ((index == query->resultRelation || get_parse_rowmark(query, index) != NULL) &&
				reference->rtekind == RTE_RELATION && rowbranch_is_enabled_table(reference->relid) &&
				is_closed_to_the_user(query, reference))
				aclcheck_error(ACLCHECK_NO_PRIV, OBJECT_TABLE, get_rel_name(reference->relid));
		}
		return query_tree_walker(query, refuse_unpermitted_write_walker, context, 0);
	}
	return expression_tree_walker(node, refuse_unpermitted_write_walker, context);
}

static bool
is_closed_to_the_user(Query *query, RangeTblEntry *reference)
{
	return reference->perminfoindex != 0 && !ExecCheckOneRelPerms(getRTEPermissionInfo(query->rteperminfos, reference));
}

static void
refuse_rule_statement_on_enabled_table(PlannedStmt *rule_statement)
{
	ListCell   *cell;

	foreach(cell, rule_statement->rtable)
	{
		RangeTblEntry *reference = lfirst_node(RangeTblEntry, cell);

		if (reference->rtekind == RTE_RELATION && rowbranch_is_enabled_table(reference->relid))
			ereport(ERROR,
					(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
					 errmsg("a rule's statement that names \"%s\" cannot run inside a foreign key's action from a session on branch \"%s\"",
							get_rel_name(reference->relid), session_branch)));
	}
}

static void
add_arbiters(PlannedStmt *plan, Plan *node)
{
	ModifyTable *writer = (ModifyTable *) node;
	RangeTblEntry *target;
	const char *copies;

	if (node == NULL || !IsA(node, ModifyTable) || writer->operation != CMD_INSERT || writer->onConflictAction != ONCONFLICT_UPDATE)
		return;
	target = rt_fetch(linitial_int(writer->resultRelations), plan->rtable);
	if (is_marked_as_a_claim(target))
		writer->arbiterIndexes = every_index_that_holds(target->relid);
	copies = copies_met_by(target, NULL);
	while (copies != NULL && *copies == ' ')
	{
		char	   *behind;

		writer->arbiterIndexes = list_append_unique_oid(writer->arbiterIndexes, (Oid) strtoul(copies + 1, &behind, 10));
		copies = behind;
	}
}

static List *
every_index_that_holds(Oid layer_oid)
{
	Relation	layer = table_open(layer_oid, NoLock);
	List	   *holding = NIL;

	foreach_oid(index_oid, RelationGetIndexList(layer))
	{
		Relation	index = index_open(index_oid, AccessShareLock);

		if (index->rd_index->indimmediate && (index->rd_index->indisexclusion || index->rd_index->indisprimary ||
											   (index->rd_index->indisunique && rowbranch_rows_given == NULL)))
			holding = lappend_oid(holding, index_oid);
		index_close(index, NoLock);
	}
	table_close(layer, NoLock);
	return holding;
}

static const char *
copies_met_by(RangeTblEntry *target, bool *rows_meet_each_other)
{
	const char *behind_the_mark;
	bool		rows_meet;

	if (is_marked(target, UPSERT_MARK))
		behind_the_mark = target->eref->aliasname + strlen(UPSERT_MARK);
	else if (is_marked(target, STATED_MARK))
		behind_the_mark = target->eref->aliasname + strlen(STATED_MARK);
	else
		return NULL;
	if (*behind_the_mark == '\0')
		return NULL;
	rows_meet = strncmp(behind_the_mark, ROWS_THAT_MEET, strlen(ROWS_THAT_MEET)) == 0;
	if (rows_meet_each_other != NULL)
		*rows_meet_each_other = rows_meet;
	return behind_the_mark + (rows_meet ? strlen(ROWS_THAT_MEET) : 1);
}

static Query *
route_write(Query *write, RouteContext *context, CmdType *reported_command)
{
	RangeTblEntry *target;
	Relation	table;
	Query	   *layer_write;
	CommonTableExpr *claim = NULL;
	Oid			branch_lock;
	LOCKMODE	lock_mode;
	bool		moves_keys;
	bool		is_policed = false;
	int			with_queries_given;
	ConflictTarget met = {false};
	CommonTableExpr *claim_without_source = NULL;

	if (write->resultRelation == 0)
		return write;
	target = rt_fetch(write->resultRelation, write->rtable);
	if (target->rtekind != RTE_RELATION || !rowbranch_is_enabled_table(target->relid))
		return write;
	refuse_a_system_column(write, write->resultRelation);
	table = table_open(target->relid, NoLock);
	leave_keys_where_none_can_move(write, table);
	if (!is_routable_write(write, table))
	{
		table_close(table, NoLock);
		return write;
	}
	if (write->onConflict != NULL && write->onConflict->action != ONCONFLICT_NOTHING && write->onConflict->action != ONCONFLICT_UPDATE)
		ereport(ERROR,
				(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
				 errmsg("INSERT ... ON CONFLICT DO SELECT on \"%s\" is not supported from a session on branch \"%s\"",
						RelationGetRelationName(table), session_branch)));
	moves_keys = write->commandType == CMD_UPDATE && assigns_key(write->targetList, write->resultRelation, table);
	if (moves_keys && (branch_row_lock_walker((Node *) write->targetList, NULL) ||
					   (rowbranch_with_query_walker((Node *) write->targetList, NULL) &&
						branch_row_lock_walker((Node *) list_concat_copy(context->outer_with_queries, write->cteList), NULL))))
		ereport(ERROR,
				(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
				 errmsg("a key of \"%s\" cannot be updated from a session on branch \"%s\" together with a value read by a subquery that locks rows",
						RelationGetRelationName(table), session_branch)));
	lock_mode = moves_keys ? ShareRowExclusiveLock : RowExclusiveLock;
	branch_lock = lock_branch_for_write(lock_mode);
	if (moves_a_key_that_is_met(write, table))
		refuse_to_move_a_key_that_is_met(RelationGetRelid(table));
	layer_write = template_of(RelationGetRelid(table), moves_keys ? LAYER_MOVE : LAYER_WRITE);
	if (write->commandType != CMD_INSERT)
	{
		bool		reads_once = rowbranch_read_sources_once(write, context->outer_with_queries);

		if (write->commandType == CMD_MERGE)
			claim_without_source = claim_of_rows_without_source(write, table, reads_once, context);
		claim = claim_of(write, table, reads_once, !moves_keys && (write->commandType != CMD_MERGE || tells_the_rows_it_changes(write)), context);
	}
	else if (write->onConflict != NULL)
	{
		met = conflict_target_of(write, table);
		refuse_index_not_held(&met, layer_write, table);
		is_policed = check_enable_rls(target->relid, role_that_writes(write), true) == RLS_ENABLED;
		claim = claim_of_given_rows(write, table, &met, layer_write, is_policed, context);
	}
	with_queries_given = list_length(write->cteList);
	if (moves_keys)
	{
		write = move_rows_to_new_keys(write, table, layer_write, context);
		*reported_command = CMD_UPDATE;
	}
	else if (write->commandType == CMD_MERGE)
	{
		write = move_target_to_layer(write, table, layer_write, context);
		route_actions(write, layer_write, context);
	}
	else if ((write = move_target_to_layer(write, table, layer_write, context))->commandType == CMD_INSERT)
	{
		OnConflictExpr *stated = write->onConflict;

		add_layer_columns(write, layer_write);
		add_branch_key_checks(write, layer_write, context);
		hold_unique_values(write, layer_write, context);
		if (stated != NULL)
		{
			fold_stated_conflict(write, stated, table, &met, layer_write, context);
			if (is_policed)
				ask_about_hidden_rows(write, &met);
		}
		else
			keep_arms_of(write->onConflict, NIL, layer_write, NULL);
		mark_target(write, mark_of_the_insert(stated, &met, layer_write));
		return_null_for(write, VAR_RETURNING_OLD, stated != NULL && stated->action == ONCONFLICT_UPDATE);
	}
	else
	{
		keep_to_own_rows(write, layer_write);
		mark_target(write, write->commandType == CMD_DELETE ? DELETE_MARK : STATED_MARK);
		if (write->commandType == CMD_UPDATE)
			hold_unique_values(write, layer_write, context);
		if (write->commandType == CMD_DELETE)
		{
			mark_dead_instead_of_delete(write);
			return_null_for(write, VAR_RETURNING_NEW, false);
			*reported_command = CMD_DELETE;
		}
	}
	if (claim != NULL)
	{
		write->cteList = list_insert_nth(write->cteList, moves_keys ? with_queries_given : list_length(write->cteList), claim);
		write->hasModifyingCTE = true;
	}
	if (claim_without_source != NULL)
		write->cteList = lappend(write->cteList, claim_without_source);
	if (OidIsValid(branch_lock))
		write->rtable = lappend(write->rtable, branch_lock_holder_of(branch_lock, lock_mode));
	table_close(table, NoLock);
	return write;
}

static bool
branch_row_lock_walker(Node *node, void *context)
{
	if (node == NULL)
		return false;
	if (IsA(node, Query))
	{
		Query	   *query = (Query *) node;

		foreach_node(RowMarkClause, row_mark, query->rowMarks)
		{
			RangeTblEntry *locked = rt_fetch(row_mark->rti, query->rtable);

			if (locked->rtekind == RTE_RELATION && (rowbranch_is_enabled_table(locked->relid) || rowbranch_is_layer(locked->relid)))
				return true;
		}
		return query_tree_walker(query, branch_row_lock_walker, context, 0);
	}
	return expression_tree_walker(node, branch_row_lock_walker, context);
}

Datum
rowbranch_session_branch(PG_FUNCTION_ARGS)
{
	rowbranch_only_the_extension_body("session_branch");
	if (is_on_main_for_a_statement)
		ereport(ERROR,
				(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
				 errmsg("a call about the branch of the session cannot be made inside an ALTER TABLE from a session on a branch"),
				 errdetail("An ALTER TABLE runs on main, so the call would be about main."),
				 errhint("Run the ALTER TABLE from a session on main, or give the function that makes the call a SET clause for rowbranch.branch.")));
	PG_RETURN_TEXT_P(cstring_to_text(is_on_branch() ? session_branch : "main"));
}

Datum
rowbranch_kept_key(PG_FUNCTION_ARGS)
{
	Oid			table_oid = PG_GETARG_OID(0);
	TypeCacheEntry *type;

	if (PG_ARGISNULL(0) || PG_ARGISNULL(1) || PG_ARGISNULL(2))
		PG_RETURN_NULL();
	type = lookup_type_cache(get_fn_expr_argtype(fcinfo->flinfo, 1), 0);
	if (!datum_image_eq(PG_GETARG_DATUM(1), PG_GETARG_DATUM(2), type->typbyval, type->typlen))
	{
		rowbranch_require_relation(table_oid);
		refuse_to_move_a_key_that_is_met(table_oid);
	}
	PG_RETURN_DATUM(PG_GETARG_DATUM(2));
}

static void
refuse_to_move_a_key_that_is_met(Oid table_oid)
{
	refuse_to_move_keys_an_action_follows(table_oid);
	rowbranch_refuse_to_move_keys_under_triggers(table_oid);
	ereport(ERROR,
			(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
			 errmsg("a key of \"%s\" cannot be updated from a session on branch \"%s\" by INSERT ... ON CONFLICT or MERGE",
					get_rel_name(table_oid), session_branch)));
}

static void
refuse_to_move_keys_an_action_follows(Oid table_oid)
{
	Relation	table = table_open(table_oid, AccessShareLock);
	TriggerDesc *triggers = table->trigdesc;

	for (int nth = 0; triggers != NULL && nth < triggers->numtriggers; nth++)
	{
		Trigger    *trigger = &triggers->triggers[nth];

		if (is_followed_by_an_action(trigger))
			ereport(ERROR,
					(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
					 errmsg("a key of \"%s\" cannot be updated from a session on branch \"%s\" while foreign key \"%s\" of \"%s\" has an ON UPDATE action",
							RelationGetRelationName(table), session_branch, get_constraint_name(trigger->tgconstraint),
							get_rel_name(trigger->tgconstrrelid))));
	}
	table_close(table, NoLock);
}

static bool
is_followed_by_an_action(Trigger *trigger)
{
	return RI_FKey_trigger_type(trigger->tgfoid) == RI_TRIGGER_PK && TRIGGER_FOR_UPDATE(trigger->tgtype) &&
		trigger->tgfoid != F_RI_FKEY_NOACTION_UPD && trigger->tgfoid != F_RI_FKEY_RESTRICT_UPD && rowbranch_is_enabled_table(trigger->tgconstrrelid);
}

static void
route_writes_in_with(Query *statement, RouteContext *context)
{
	ListCell   *cell;

	context->outer_with_queries = statement->cteList;
	foreach(cell, statement->cteList)
	{
		CommonTableExpr *with_query = lfirst_node(CommonTableExpr, cell);
		Query	   *part = castNode(Query, with_query->ctequery);
		CmdType		reported_command;

		if (part->commandType != CMD_SELECT)
			with_query->ctequery = (Node *) route_write(part, context, &reported_command);
	}
	context->outer_with_queries = NIL;
}

static void
leave_keys_where_none_can_move(Query *write, Relation table)
{
	if (write->commandType == CMD_INSERT && write->onConflict != NULL)
		leave_keys_assigned_in(write->onConflict->onConflictSet, write->resultRelation, table);
	else if (write->commandType == CMD_UPDATE && is_refused_to_move_keys(table))
		leave_keys_assigned_in(write->targetList, write->resultRelation, table);
	foreach_node(MergeAction, action, write->mergeActionList)
	{
		if (action->commandType == CMD_UPDATE)
			leave_keys_assigned_in(action->targetList, write->resultRelation, table);
	}
}

static void
leave_keys_assigned_in(List *assignments, Index target_index, Relation table)
{
	Bitmapset  *key_attnos = RelationGetIndexAttrBitmap(table, INDEX_ATTR_BITMAP_PRIMARY_KEY);

	foreach_node(TargetEntry, assignment, assignments)
	{
		Form_pg_attribute column;
		Expr	   *kept;

		if (assignment->resjunk || !bms_is_member(assignment->resno - FirstLowInvalidHeapAttributeNumber, key_attnos))
			continue;
		column = TupleDescAttr(RelationGetDescr(table), assignment->resno - 1);
		kept = (Expr *) makeVar(target_index, assignment->resno, column->atttypid, column->atttypmod, column->attcollation, 0);
		assignment->expr = (Expr *) makeFuncExpr(kept_key_function(), column->atttypid,
												 list_make3(makeConst(REGCLASSOID, -1, InvalidOid, sizeof(Oid), ObjectIdGetDatum(RelationGetRelid(table)), false, true),
															kept, assignment->expr),
												 column->attcollation, column->attcollation, COERCE_EXPLICIT_CALL);
	}
}

static Oid
kept_key_function(void)
{
	Oid			argument_types[] = {REGCLASSOID, ANYELEMENTOID, ANYELEMENTOID};

	return rowbranch_function_named("kept_key", argument_types, lengthof(argument_types));
}

Oid
rowbranch_function_named(const char *function_name, Oid *argument_types, int argument_count)
{
	return GetSysCacheOid3(PROCNAMEARGSNSP, Anum_pg_proc_oid, CStringGetDatum(function_name),
						   PointerGetDatum(buildoidvector(argument_types, argument_count)), ObjectIdGetDatum(get_namespace_oid("rowbranch", false)));
}

static bool
is_refused_to_move_keys(Relation table)
{
	TriggerDesc *triggers = table->trigdesc;

	for (int nth = 0; triggers != NULL && nth < triggers->numtriggers; nth++)
	{
		Trigger    *trigger = &triggers->triggers[nth];

		if (is_followed_by_an_action(trigger) || (!trigger->tgisinternal && TRIGGER_FOR_UPDATE(trigger->tgtype) && rowbranch_fires_in_the_session(trigger)))
			return true;
	}
	return false;
}

static bool
is_routable_write(Query *write, Relation table)
{
	switch (write->commandType)
	{
		case CMD_INSERT:
			return true;
		case CMD_UPDATE:
			return !current_of_walker(write->jointree->quals, NULL) &&
				!(assigns_key(write->targetList, write->resultRelation, table) && assigns_from_one_subquery(write));
		case CMD_DELETE:
			return !current_of_walker(write->jointree->quals, NULL);
		case CMD_MERGE:
			return policies_do_not_tell_actions_apart(write);
		default:
			return false;
	}
}

static bool
moves_a_key_that_is_met(Query *write, Relation table)
{
	return (write->onConflict != NULL && assigns_key(write->onConflict->onConflictSet, write->resultRelation, table)) ||
		merge_assigns_key(write, table);
}

static bool
merge_assigns_key(Query *merge, Relation table)
{
	foreach_node(MergeAction, action, merge->mergeActionList)
	{
		if (action->commandType == CMD_UPDATE && assigns_key(action->targetList, merge->resultRelation, table))
			return true;
	}
	return false;
}

static bool
policies_do_not_tell_actions_apart(Query *merge)
{
	return !has_action(merge, CMD_DELETE) || !has_action(merge, CMD_UPDATE) ||
		equal(policy_checks_of(merge, WCO_RLS_MERGE_UPDATE_CHECK), policy_checks_of(merge, WCO_RLS_MERGE_DELETE_CHECK));
}

static bool
has_action(Query *merge, CmdType command)
{
	foreach_node(MergeAction, action, merge->mergeActionList)
	{
		if (action->commandType == command)
			return true;
	}
	return false;
}

static List *
policy_checks_of(Query *merge, WCOKind kind)
{
	List	   *checks = NIL;

	foreach_node(WithCheckOption, check, merge->withCheckOptions)
	{
		if (check->kind == kind)
			checks = lappend(checks, list_make2(check->qual, makeString(check->polname != NULL ? check->polname : "")));
	}
	return checks;
}

static bool
assigns_key(List *assignments, Index target_index, Relation table)
{
	Bitmapset  *made_of = columns_the_key_is_made_of(table);
	ListCell   *cell;

	foreach(cell, assignments)
	{
		TargetEntry *assignment = lfirst_node(TargetEntry, cell);

		if (!assignment->resjunk && bms_is_member(assignment->resno - FirstLowInvalidHeapAttributeNumber, made_of) &&
			!is_kept_key(assignment, target_index, table))
			return true;
	}
	return false;
}

static bool
is_kept_key(TargetEntry *assignment, Index target_index, Relation table)
{
	FuncExpr   *call = (FuncExpr *) assignment->expr;
	Const	   *compared_table;
	Var		   *compared_key;

	if (!IsA(call, FuncExpr) || call->funcid != kept_key_function())
		return false;
	compared_table = linitial(call->args);
	compared_key = lsecond(call->args);
	return IsA(compared_table, Const) && !compared_table->constisnull && DatumGetObjectId(compared_table->constvalue) == RelationGetRelid(table) &&
		IsA(compared_key, Var) && compared_key->varno == target_index && compared_key->varattno == assignment->resno && compared_key->varlevelsup == 0;
}

static Bitmapset *
columns_the_key_is_made_of(Relation table)
{
	Bitmapset  *key_attnos = RelationGetIndexAttrBitmap(table, INDEX_ATTR_BITMAP_PRIMARY_KEY);
	Bitmapset  *made_of = bms_copy(key_attnos);

	for (int member = -1; (member = bms_next_member(key_attnos, member)) >= 0;)
	{
		AttrNumber	attno = member + FirstLowInvalidHeapAttributeNumber;

		if (TupleDescAttr(RelationGetDescr(table), attno - 1)->attgenerated != '\0')
			pull_varattnos(build_generation_expression(table, attno), 1, &made_of);
	}
	return made_of;
}

static bool
assigns_from_one_subquery(Query *write)
{
	ListCell   *cell;

	foreach(cell, write->targetList)
	{
		if (lfirst_node(TargetEntry, cell)->resjunk)
			return true;
	}
	return false;
}

static bool
current_of_walker(Node *node, void *context)
{
	if (node == NULL)
		return false;
	if (IsA(node, CurrentOfExpr))
		return true;
	if (IsA(node, Query))
		return false;
	return expression_tree_walker(node, current_of_walker, context);
}

static Oid
lock_branch_for_write(LOCKMODE mode)
{
	for (;;)
	{
		Oid			lock_oid = lock_relation_of_the_branch_now();

		if (!OidIsValid(lock_oid))
			return InvalidOid;
		LockRelationOid(lock_oid, mode);
		if (lock_relation_of_the_branch_now() == lock_oid)
			return lock_oid;
		UnlockRelationOid(lock_oid, mode);
	}
}

void
rowbranch_hold_back_writers_of_the_branch(void)
{
	(void) lock_branch_for_write(ShareRowExclusiveLock);
}

void
rowbranch_wait_for_whoever_holds_back_writers(void)
{
	(void) lock_branch_for_write(RowExclusiveLock);
}

static int32
layer_of_the_branch_now(void)
{
	int64		listed_pin;
	int32		listed_layer = 0;
	bool		is_tag;

	PushActiveSnapshot(snapshot_of_the_branch_list());
	(void) read_listed_branch(GetActiveSnapshot(), &listed_pin, &listed_layer, &is_tag);
	PopActiveSnapshot();
	return listed_layer;
}

static Oid
lock_relation_of_the_branch_now(void)
{
	int64		listed_pin;
	int32		listed_layer;
	bool		is_listed;
	bool		is_tag;
	Oid			lock_oid;

	PushActiveSnapshot(snapshot_of_the_branch_list());
	is_listed = read_listed_branch(GetActiveSnapshot(), &listed_pin, &listed_layer, &is_tag);
	PopActiveSnapshot();
	if (!is_listed)
		return InvalidOid;
	if (is_tag)
		refuse_write_on_a_tag();
	lock_oid = get_relname_relid(psprintf("branch_%d", listed_layer), get_namespace_oid("rowbranch", false));
	if (!OidIsValid(lock_oid))
		ereport(ERROR,
				(errcode(ERRCODE_T_R_SERIALIZATION_FAILURE),
				 errmsg("could not serialize access to branch \"%s\" due to a concurrent create, merge or drop", session_branch),
				 errdetail("The branch is listed and its lock relation rowbranch.branch_%d is not there.", listed_layer)));
	return lock_oid;
}

static RangeTblEntry *
branch_lock_holder_of(Oid lock_oid, LOCKMODE mode)
{
	RangeTblEntry *holder = makeNode(RangeTblEntry);

	holder->rtekind = RTE_SUBQUERY;
	holder->subquery = makeNode(Query);
	holder->subquery->commandType = CMD_SELECT;
	holder->subquery->jointree = makeFromExpr(NIL, NULL);
	holder->relid = lock_oid;
	holder->relkind = RELKIND_VIEW;
	holder->rellockmode = mode;
	holder->inh = false;
	holder->inFromCl = false;
	holder->eref = makeAlias(BRANCH_LOCK_MARK, list_make2(makeString(get_rel_name(lock_oid)), makeString(pstrdup(session_branch))));
	return holder;
}

static CommonTableExpr *
claim_of(Query *write, Relation table, bool reach_can_be_read, bool locks_own_rows, RouteContext *context)
{
	bool		reach_is_read = reach_can_be_read && !contain_volatile_functions((Node *) reach_of(write)) && !read_again_walker((Node *) reach_of(write), NULL);
	bool		is_one_row = reach_is_read && reaches_one_row_at_most(write, table);
	bool		with_own_rows = locks_own_rows && reach_is_read && !is_one_row;
	bool		leaves_own_rows = with_own_rows && write->commandType == CMD_MERGE && may_leave_a_matched_row(write);
	Query	   *claim = template_of(RelationGetRelid(table), with_own_rows ? CLAIM_WITH_OWN_ROWS : CLAIM);
	Query	   *claimed_rows = given_rows_of(claim);
	RangeTblEntry *inherited = linitial_node(RangeTblEntry, claimed_rows->rtable);
	CommonTableExpr *with_query = makeNode(CommonTableExpr);

	inherited->relid = RelationGetRelid(table);
	inherited->relkind = RELKIND_RELATION;
	inherited->rellockmode = AccessShareLock;
	claim->canSetTag = false;
	take_stored_columns_along(claim, table);
	if (rowbranch_rows_are_truncated)
		mark_as_deleted(claim);
	context->routed_reads = lappend(context->routed_reads, inherited->subquery);
	if (reach_is_read)
		claim_what_the_statement_reaches(claimed_rows, inherited, write, table, leaves_own_rows, context);
	else
		claim_what_the_policies_leave_to_the_statement(claimed_rows, inherited, write, context);
	if (!is_one_row)
		take_rows_in_key_order(claimed_rows, table, reach_is_read ? write->resultRelation : 1);
	if (list_length(claimed_rows->jointree->fromlist) != 1 || !IsA(linitial(claimed_rows->jointree->fromlist), RangeTblRef))
		keep_one_row_per_key(claimed_rows);
	if (leaves_own_rows)
		prefer_a_row_that_changes(claimed_rows);
	with_query->ctename = CLAIM_ALIAS;
	with_query->ctematerialized = CTEMaterializeDefault;
	with_query->ctequery = (Node *) claim;
	with_query->location = -1;
	return with_query;
}

static void
mark_as_deleted(Query *claim)
{
	RangeTblEntry *target = rt_fetch(claim->resultRelation, claim->rtable);

	list_nth_node(TargetEntry, claim->targetList, LAYER_DEAD_ATTNO - 1)->expr = (Expr *) makeBoolConst(true, false);
	target->eref = makeAlias(CLAIM_OF_A_TRUNCATE_MARK, target->eref->colnames);
}

static void
take_stored_columns_along(Query *claim, Relation table)
{
	Bitmapset  *stored = generated_columns_of(table, NULL);

	for (int attno = -1; (attno = bms_next_member(stored, attno)) >= 0;)
	{
		TargetEntry *carried = add_to_the_claimed_rows(claim, INHERITED_ALIAS, NameStr(TupleDescAttr(RelationGetDescr(table), attno - 1)->attname));
		int			place = 0;

		carried->resno = attno + LAYER_FIXED_COLUMNS;
		while (place < list_length(claim->targetList) && list_nth_node(TargetEntry, claim->targetList, place)->resno < carried->resno)
			place++;
		claim->targetList = list_insert_nth(claim->targetList, place, carried);
	}
}

static TargetEntry *
add_to_the_claimed_rows(Query *claim, const char *source_name, const char *column_name)
{
	Query	   *claimed_rows = given_rows_of(claim);
	TargetEntry *added = NULL;
	AttrNumber	resno = 0;

	foreach_node(RangeTblEntry, source, claimed_rows->rtable)
	{
		if (source->rtekind != RTE_SUBQUERY || strcmp(source->eref->aliasname, source_name) != 0)
			continue;
		foreach_node(TargetEntry, column, source->subquery->targetList)
		{
			if (!column->resjunk && strcmp(column->resname, column_name) == 0)
				added = makeTargetEntry((Expr *) makeVarFromTargetEntry(foreach_current_index(source) + 1, column), 0, pstrdup(column_name), false);
		}
	}
	if (added == NULL)
		elog(ERROR, "the text of a claim has no column \"%s\"", column_name);
	foreach_node(TargetEntry, column, claimed_rows->targetList)
	{
		if (!column->resjunk)
			resno++;
	}
	claimed_rows->targetList = list_insert_nth(claimed_rows->targetList, resno, added);
	foreach_node(TargetEntry, column, claimed_rows->targetList)
		column->resno = foreach_current_index(column) + 1;
	foreach_node(RangeTblEntry, source, claim->rtable)
	{
		if (source->rtekind != RTE_SUBQUERY)
			continue;
		source->eref->colnames = lappend(source->eref->colnames, makeString(pstrdup(column_name)));
		return makeTargetEntry((Expr *) makeVarFromTargetEntry(foreach_current_index(source) + 1, added), 0, pstrdup(column_name), false);
	}
	return NULL;
}

static void
claim_what_the_policies_leave_to_the_statement(Query *claimed_rows, RangeTblEntry *inherited, Query *write, RouteContext *context)
{
	List	   *conditions = copyObject(rt_fetch(write->resultRelation, write->rtable)->securityQuals);
	CteLevelContext levels = {.levels_added = 2,.statement_with_queries = write->cteList,
	.outer_with_queries = context->outer_with_queries};

	if (conditions == NIL)
		return;
	ChangeVarNodes((Node *) conditions, write->resultRelation, 1, 0);
	inherited->securityQuals = conditions;
	put_conditions_of_the_branch_first(inherited);
	claimed_rows->hasSubLinks |= write->hasSubLinks;
	query_tree_walker(claimed_rows, raise_cte_levels_walker, &levels, QTW_EXAMINE_RTES_BEFORE);
}

static bool
reaches_one_row_at_most(Query *write, Relation table)
{
	List	   *sources = write->jointree->fromlist;
	List	   *conditions = make_ands_implicit((Expr *) write->jointree->quals);
	bool		is_one_row = false;

	if (write->commandType == CMD_INSERT)
		return sources == NIL && !write->hasTargetSRFs;
	if (write->commandType == CMD_MERGE || list_length(sources) != 1 || !IsA(linitial(sources), RangeTblRef))
		return false;
	foreach_oid(index_oid, RelationGetIndexList(table))
	{
		Relation	index = index_open(index_oid, AccessShareLock);
		int			columns_fixed = 0;

		if (index->rd_index->indisunique && index->rd_index->indimmediate && index->rd_index->indisvalid &&
			heap_attisnull(index->rd_indextuple, Anum_pg_index_indpred, NULL))
		{
			for (int nth = 0; nth < index->rd_index->indnkeyatts; nth++)
			{
				foreach_ptr(Node, condition, conditions)
				{
					if (!is_fixed_by(condition, index->rd_index->indkey.values[nth], index->rd_opfamily[nth], write->resultRelation))
						continue;
					columns_fixed++;
					break;
				}
			}
			is_one_row = columns_fixed == index->rd_index->indnkeyatts;
		}
		index_close(index, NoLock);
		if (is_one_row)
			return true;
	}
	return false;
}

static bool
is_fixed_by(Node *condition, AttrNumber attno, Oid operator_family, Index target_index)
{
	OpExpr	   *equality = (OpExpr *) condition;

	if (attno == 0 || !IsA(condition, OpExpr) || list_length(equality->args) != 2 ||
		get_op_opfamily_strategy(equality->opno, operator_family) != BTEqualStrategyNumber)
		return false;
	for (int side = 0; side < 2; side++)
	{
		Node	   *column = list_nth(equality->args, side);

		while (IsA(column, RelabelType))
			column = (Node *) ((RelabelType *) column)->arg;
		if (IsA(column, Var) && ((Var *) column)->varno == target_index && ((Var *) column)->varlevelsup == 0 &&
			((Var *) column)->varattno == attno && !contain_vars_of_level(list_nth(equality->args, 1 - side), 0))
			return true;
	}
	return false;
}

static bool
tells_the_rows_it_changes(Query *merge)
{
	bool		changes_a_matched_row = false;

	foreach_node(MergeAction, action, merge->mergeActionList)
	{
		if (action->matchKind != MERGE_WHEN_MATCHED)
			continue;
		if (contain_volatile_functions(action->qual) || read_again_walker(action->qual, NULL))
			return false;
		changes_a_matched_row |= action->commandType != CMD_NOTHING;
	}
	return changes_a_matched_row;
}

static bool
may_leave_a_matched_row(Query *merge)
{
	foreach_node(MergeAction, action, merge->mergeActionList)
	{
		if (action->matchKind == MERGE_WHEN_MATCHED)
			return action->qual != NULL || action->commandType == CMD_NOTHING;
	}
	return false;
}

static Query *
reach_of(Query *write)
{
	Query	   *reach = makeNode(Query);

	reach->commandType = CMD_SELECT;
	reach->rtable = write->rtable;
	reach->jointree = write->jointree;
	if (write->commandType == CMD_MERGE)
	{
		RangeTblRef *target = makeNode(RangeTblRef);

		target->rtindex = write->resultRelation;
		reach->jointree = makeFromExpr(lappend(list_copy(write->jointree->fromlist), target), write->mergeJoinCondition);
	}
	return reach;
}

static bool
read_again_walker(Node *node, void *context)
{
	if (node == NULL)
		return false;
	if (IsA(node, TableSampleClause))
		return ((TableSampleClause *) node)->repeatable == NULL;
	if (IsA(node, Query))
		return ((Query *) node)->rowMarks != NIL || query_tree_walker((Query *) node, read_again_walker, context, 0);
	return expression_tree_walker(node, read_again_walker, context);
}

static CommonTableExpr *
claim_of_rows_without_source(Query *merge, Relation table, bool reach_can_be_read, RouteContext *context)
{
	Query	   *reach = makeNode(Query);
	RangeTblRef *target = makeNode(RangeTblRef);
	JoinExpr   *with_source = makeNode(JoinExpr);
	RangeTblEntry *joined = makeNode(RangeTblEntry);
	NullTest   *is_without_source = makeNode(NullTest);
	Node	   *source = linitial(merge->jointree->fromlist);
	Index		source_index = IsA(source, JoinExpr) ? ((JoinExpr *) source)->rtindex : castNode(RangeTblRef, source)->rtindex;
	List	   *conditions = NIL;
	bool		reaches_every_row = false;
	Var		   *source_row;
	CommonTableExpr *claim;

	foreach_node(MergeAction, action, merge->mergeActionList)
	{
		if (action->matchKind != MERGE_WHEN_NOT_MATCHED_BY_SOURCE || action->commandType == CMD_NOTHING)
			continue;
		if (action->qual == NULL)
			reaches_every_row = true;
		conditions = lappend(conditions, action->qual);
	}
	if (conditions == NIL)
		return NULL;
	joined->rtekind = RTE_JOIN;
	joined->jointype = with_source->jointype = JOIN_LEFT;
	joined->eref = makeAlias("rb_with_source", NIL);
	joined->inFromCl = true;
	memcpy(reach, merge, sizeof(Query));
	reach->commandType = CMD_SELECT;
	reach->rtable = lappend(list_copy(merge->rtable), joined);
	target->rtindex = merge->resultRelation;
	with_source->larg = (Node *) target;
	with_source->rarg = source;
	with_source->quals = merge->mergeJoinCondition;
	with_source->rtindex = list_length(reach->rtable);
	source_row = makeWholeRowVar(rt_fetch(source_index, merge->rtable), source_index, 0, false);
	source_row->varnullingrels = bms_make_singleton(with_source->rtindex);
	is_without_source->arg = (Expr *) source_row;
	is_without_source->nulltesttype = IS_NULL;
	is_without_source->location = -1;
	reach->jointree = makeFromExpr(list_make1(with_source), reaches_every_row ? NULL : (Node *) make_orclause(conditions));
	claim = claim_of(reach, table, reach_can_be_read, true, context);
	leave_own_rows_with_a_source(given_rows_of(castNode(Query, claim->ctequery)), is_without_source);
	return claim;
}

static void
leave_own_rows_with_a_source(Query *claimed_rows, NullTest *is_without_source)
{
	CaseExpr   *changed = makeNode(CaseExpr);
	CaseWhen   *when_without = makeNode(CaseWhen);

	if (IsA(list_nth_node(TargetEntry, claimed_rows->targetList, LAYER_DEAD_ATTNO - 1)->expr, Const))
		return;
	when_without->expr = (Expr *) is_without_source;
	when_without->result = (Expr *) makeBoolConst(true, false);
	when_without->location = -1;
	changed->args = list_make1(when_without);
	leave_own_rows_unless(claimed_rows, changed);
}

static void
claim_what_the_statement_reaches(Query *claimed_rows, RangeTblEntry *inherited, Query *write, Relation table,
								 bool leaves_own_rows, RouteContext *context)
{
	Index		target_index = write->resultRelation;
	RangeTblEntry *target = rt_fetch(target_index, write->rtable);
	CteLevelContext levels = {.levels_added = 2,.statement_with_queries = write->cteList,
	.outer_with_queries = context->outer_with_queries};

	claimed_rows->rtable = copyObject(write->rtable);
	inherited->securityQuals = copyObject(target->securityQuals);
	put_conditions_of_the_branch_first(inherited);
	list_nth_cell(claimed_rows->rtable, target_index - 1)->ptr_value = inherited;
	claimed_rows->rteperminfos = copyObject(write->rteperminfos);
	claimed_rows->jointree = copyObject(reach_of(write)->jointree);
	claimed_rows->hasSubLinks |= write->hasSubLinks;
	ChangeVarNodes((Node *) claimed_rows->targetList, 1, target_index, 0);
	if (leaves_own_rows)
		leave_own_rows_no_action_changes(claimed_rows, write);
	query_tree_walker(claimed_rows, raise_cte_levels_walker, &levels, QTW_EXAMINE_RTES_BEFORE);
}

static void
leave_own_rows_no_action_changes(Query *claimed_rows, Query *merge)
{
	CaseExpr   *changed = makeNode(CaseExpr);

	foreach_node(MergeAction, action, merge->mergeActionList)
	{
		CaseWhen   *when_taken = makeNode(CaseWhen);

		if (action->matchKind != MERGE_WHEN_MATCHED)
			continue;
		when_taken->expr = action->qual == NULL ? (Expr *) makeBoolConst(true, false) : (Expr *) copyObject(action->qual);
		when_taken->result = (Expr *) makeBoolConst(true, action->commandType == CMD_NOTHING);
		when_taken->location = -1;
		changed->args = lappend(changed->args, when_taken);
	}
	leave_own_rows_unless(claimed_rows, changed);
}

static void
leave_own_rows_unless(Query *claimed_rows, CaseExpr *changed)
{
	TargetEntry *own_row = list_nth_node(TargetEntry, claimed_rows->targetList, LAYER_DEAD_ATTNO - 1);
	CaseExpr   *claimed = makeNode(CaseExpr);
	CaseWhen   *when_own = makeNode(CaseWhen);

	changed->casetype = claimed->casetype = BOOLOID;
	changed->location = claimed->location = when_own->location = -1;
	changed->defresult = (Expr *) makeBoolConst(false, true);
	when_own->expr = own_row->expr;
	when_own->result = (Expr *) changed;
	claimed->args = list_make1(when_own);
	claimed->defresult = (Expr *) makeBoolConst(false, false);
	own_row->expr = (Expr *) claimed;
}

static bool
raise_cte_levels_walker(Node *node, void *context_pointer)
{
	CteLevelContext *context = (CteLevelContext *) context_pointer;

	if (node == NULL)
		return false;
	if (IsA(node, RangeTblEntry))
	{
		RangeTblEntry *reference = (RangeTblEntry *) node;

		if (reference->rtekind != RTE_CTE || reference->ctelevelsup < context->depth)
			return false;
		if (reference->ctelevelsup == context->depth)
			count_reference(context->statement_with_queries, reference->ctename);
		if (reference->ctelevelsup == context->depth + 1)
			count_reference(context->outer_with_queries, reference->ctename);
		reference->ctelevelsup += context->levels_added;
		if (context->new_name != NULL)
			reference->ctename = pstrdup(context->new_name);
		return false;
	}
	if (IsA(node, Query))
	{
		bool		found;

		context->depth++;
		found = query_tree_walker((Query *) node, raise_cte_levels_walker, context, QTW_EXAMINE_RTES_BEFORE);
		context->depth--;
		return found;
	}
	return expression_tree_walker(node, raise_cte_levels_walker, context);
}

static void
count_reference(List *with_queries, const char *name)
{
	ListCell   *cell;

	foreach(cell, with_queries)
	{
		CommonTableExpr *with_query = lfirst_node(CommonTableExpr, cell);

		if (strcmp(with_query->ctename, name) == 0)
			with_query->cterefcount++;
	}
}

static void
take_rows_in_key_order(Query *claimed_rows, Relation table, Index target_index)
{
	TupleDesc	columns = RelationGetDescr(table);
	Relation	key_index = index_open(RelationGetPrimaryKeyIndex(table, false), AccessShareLock);

	for (int nth = 0; nth < key_index->rd_index->indnkeyatts; nth++)
	{
		AttrNumber	attno = key_index->rd_index->indkey.values[nth];
		Form_pg_attribute attribute = TupleDescAttr(columns, attno - 1);
		SortGroupClause *in_order = makeNode(SortGroupClause);
		TargetEntry *key_column = NULL;
		ListCell   *cell;

		foreach(cell, claimed_rows->targetList)
		{
			TargetEntry *column = lfirst_node(TargetEntry, cell);

			if (IsA(column->expr, Var) && ((Var *) column->expr)->varno == target_index && ((Var *) column->expr)->varattno == attno)
				key_column = column;
		}
		if (key_column == NULL)
		{
			Var		   *value = makeVar(target_index, attno, attribute->atttypid, attribute->atttypmod, attribute->attcollation, 0);

			key_column = makeTargetEntry((Expr *) value, list_length(claimed_rows->targetList) + 1, NULL, true);
			claimed_rows->targetList = lappend(claimed_rows->targetList, key_column);
		}
		key_column->ressortgroupref = in_order->tleSortGroupRef = nth + 1;
		get_sort_group_operators(attribute->atttypid, true, true, false,
								 &in_order->sortop, &in_order->eqop, NULL, &in_order->hashable);
		claimed_rows->sortClause = lappend(claimed_rows->sortClause, in_order);
	}
	index_close(key_index, NoLock);
}

static void
keep_one_row_per_key(Query *claimed_rows)
{
	claimed_rows->distinctClause = copyObject(claimed_rows->sortClause);
	claimed_rows->hasDistinctOn = true;
}

static void
prefer_a_row_that_changes(Query *claimed_rows)
{
	TargetEntry *own_row = list_nth_node(TargetEntry, claimed_rows->targetList, LAYER_DEAD_ATTNO - 1);
	SortGroupClause *in_order = makeNode(SortGroupClause);

	own_row->ressortgroupref = in_order->tleSortGroupRef = list_length(claimed_rows->sortClause) + 1;
	get_sort_group_operators(BOOLOID, true, true, false, &in_order->sortop, &in_order->eqop, NULL, &in_order->hashable);
	claimed_rows->sortClause = lappend(claimed_rows->sortClause, in_order);
}

static ConflictTarget
conflict_target_of(Query *write, Relation table)
{
	OnConflictExpr *conflict = copyObject(write->onConflict);
	Oid			key_index = RelationGetPrimaryKeyIndex(table, false);
	ConflictTarget met = {0};
	PlannerInfo *root;
	List	   *indexes;

	if (conflict->arbiterElems == NIL && !OidIsValid(conflict->constraint))
	{
		met.is_the_key = met.is_every_index = true;
		return met;
	}
	root = makeNode(PlannerInfo);
	root->glob = makeNode(PlannerGlobal);
	root->parse = makeNode(Query);
	memcpy(root->parse, write, sizeof(Query));
	root->parse->onConflict = conflict;
	SINCE_19(get_relation_notnullatts(root, table);)
	conflict->arbiterElems = (List *) eval_const_expressions(root, (Node *) conflict->arbiterElems);
	conflict->arbiterWhere = (Node *) make_ands_implicit(canonicalize_qual((Expr *) eval_const_expressions(root, conflict->arbiterWhere), false));
	indexes = valid_ones_of(infer_arbiter_indexes(root));
	met.is_the_key = list_member_oid(indexes, key_index);
	met.other_indexes = met.is_the_key && is_over_periods(key_index) ? indexes : list_delete_oid(indexes, key_index);
	return met;
}

static List *
valid_ones_of(List *indexes)
{
	List	   *valid = NIL;

	foreach_oid(index_oid, indexes)
	{
		Relation	index = index_open(index_oid, AccessShareLock);

		if (index->rd_index->indisvalid)
			valid = lappend_oid(valid, index_oid);
		index_close(index, NoLock);
	}
	return valid;
}

static bool
is_over_periods(Oid key_index)
{
	Relation	index = index_open(key_index, AccessShareLock);
	bool		excludes = index->rd_index->indisexclusion;

	index_close(index, NoLock);
	return excludes;
}

static void
refuse_index_not_held(ConflictTarget *met, Query *layer_write, Relation table)
{
	List	   *held = NIL;
	const char *copy_name;
	ListCell   *cell;

	for (int nth = TEMPLATE_CHECKS_AHEAD_OF_VALUES; nth < list_length(layer_write->returningList); nth++)
		held = lappend_oid(held, index_of_the_check(layer_write, nth, &copy_name));
	foreach(cell, met->is_every_index ? RelationGetIndexList(table) : list_difference_oid(met->other_indexes, held))
	{
		Relation	index = index_open(lfirst_oid(cell), AccessShareLock);

		if (met->is_every_index && index->rd_index->indimmediate)
		{
			index_close(index, NoLock);
			continue;
		}
		if (!index->rd_index->indimmediate)
			ereport(ERROR,
					(errcode(ERRCODE_OBJECT_NOT_IN_PREREQUISITE_STATE),
					 errmsg("ON CONFLICT does not support deferrable unique constraints/exclusion constraints as arbiters"),
					 errtableconstraint(table, RelationGetRelationName(index))));
		ereport(ERROR,
				(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
				 errmsg("INSERT ... ON CONFLICT on index \"%s\" of \"%s\" is not supported from a session on branch \"%s\"",
						RelationGetRelationName(index), RelationGetRelationName(table), session_branch)));
	}
}

static Oid
index_of_the_check(Query *layer_write, int nth, const char **copy_name)
{
	char	   *index_and_copy = list_nth_node(TargetEntry, layer_write->returningList, nth)->resname;

	*copy_name = strchr(index_and_copy, ' ') + 1;
	return (Oid) strtoul(index_and_copy, NULL, 10);
}

static CommonTableExpr *
claim_of_given_rows(Query *write, Relation table, ConflictTarget *met, Query *layer_write, bool is_policed, RouteContext *context)
{
	bool		by_values_too = !met->is_the_key || met->is_every_index || met->other_indexes != NIL;
	bool		is_one_row = reaches_one_row_at_most(write, table);
	Query	   *claim = template_of(RelationGetRelid(table), by_values_too ? (is_one_row ? CLAIM_GIVEN_VALUES : CLAIM_GIVEN_VALUES_WITH_OWN_ROWS) :
									is_one_row ? CLAIM_GIVEN : CLAIM_GIVEN_WITH_OWN_ROWS);
	CommonTableExpr *with_query = makeNode(CommonTableExpr);

	if (is_one_row)
		given_rows_of(claim)->sortClause = NIL;
	move_given_rows_to_with_query(write, table);
	claim->canSetTag = false;
	take_stored_columns_along(claim, table);
	if (is_policed)
		tell_rows_the_policies_hide(claim, write, met, layer_write, context);
	point_at_given_rows(claim);
	context->routed_reads = lappend(context->routed_reads, claim);
	with_query->ctename = CLAIM_ALIAS;
	with_query->ctematerialized = CTEMaterializeDefault;
	with_query->ctequery = (Node *) claim;
	with_query->location = -1;
	return with_query;
}

static void
tell_rows_the_policies_hide(Query *claim, Query *write, ConflictTarget *met, Query *layer_write, RouteContext *context)
{
	Expr	   *refused_by = check_that_refuses_the_row_met(write);
	Query	   *inherited = NULL;
	bool		is_told_the_index = false;
	const char *told[] = {MET_BY_NAME, REFUSED_BY_NAME};

	foreach_node(RangeTblEntry, source, given_rows_of(claim)->rtable)
	{
		if (source->rtekind != RTE_SUBQUERY)
			continue;
		if (strcmp(source->eref->aliasname, INHERITED_ALIAS) == 0)
			inherited = source->subquery;
		foreach_node(String, column_name, source->eref->colnames)
			is_told_the_index |= strcmp(strVal(column_name), MET_BY_NAME) == 0;
	}
	if (inherited->setOperations != NULL)
		inherited = linitial_node(RangeTblEntry, inherited->rtable)->subquery;
	inherited->hasSubLinks |= checkExprHasSubLink((Node *) refused_by);
	foreach_node(TargetEntry, column, inherited->targetList)
	{
		if (column->resname != NULL && strcmp(column->resname, REFUSED_BY_NAME) == 0)
			column->expr = refused_by;
	}
	context->questions_to_the_policies = lappend(context->questions_to_the_policies, refused_by);
	for (int nth = is_told_the_index ? 0 : 1; nth < lengthof(told); nth++)
	{
		TargetEntry *carried = add_to_the_claimed_rows(claim, nth == 0 ? KEYS_MET_ALIAS : INHERITED_ALIAS, told[nth]);

		carried->resno = list_length(claim->targetList) + 1;
		carried->resjunk = true;
		claim->targetList = lappend(claim->targetList, carried);
	}
	claim->targetList = lappend(claim->targetList, makeTargetEntry(list_of_the_targets(met, layer_write), list_length(claim->targetList) + 1, TARGETS_NAME, true));
}

static Expr *
check_that_refuses_the_row_met(Query *write)
{
	CaseExpr   *number = makeNode(CaseExpr);

	if (write->onConflict->action == ONCONFLICT_NOTHING)
		return integer_constant(NO_CHECK_IS_ASKED);
	number->casetype = INT4OID;
	number->defresult = (Expr *) makeNullConst(INT4OID, -1, InvalidOid);
	number->location = -1;
	foreach_node(WithCheckOption, check, write->withCheckOptions)
	{
		BooleanTest *is_refused = makeNode(BooleanTest);
		CaseWhen   *when_refused = makeNode(CaseWhen);

		if (check->kind != WCO_RLS_CONFLICT_CHECK)
			continue;
		is_refused->arg = copyObject((Expr *) check->qual);
		is_refused->booltesttype = IS_NOT_TRUE;
		is_refused->location = -1;
		when_refused->expr = (Expr *) is_refused;
		when_refused->result = integer_constant(list_length(number->args) + FIRST_CHECK);
		when_refused->location = -1;
		number->args = lappend(number->args, when_refused);
	}
	ChangeVarNodes((Node *) number, write->resultRelation, 1, 0);
	return (Expr *) number;
}

static Expr *
integer_constant(int32 value)
{
	return (Expr *) makeConst(INT4OID, -1, InvalidOid, sizeof(int32), Int32GetDatum(value), false, true);
}

static Expr *
list_of_the_targets(ConflictTarget *met, Query *layer_write)
{
	List	   *copies = copies_of_the_target(met, layer_write);
	Datum	   *listed = palloc_array(Datum, list_length(copies));

	foreach_oid(copy_oid, copies)
		listed[foreach_current_index(copy_oid)] = ObjectIdGetDatum(copy_oid);
	return (Expr *) makeConst(OIDARRAYOID, -1, InvalidOid, -1, PointerGetDatum(construct_array_builtin(listed, list_length(copies), OIDOID)), false, false);
}

static List *
copies_of_the_target(ConflictTarget *met, Query *layer_write)
{
	Oid			storage_schema = get_namespace_oid("rowbranch_storage", false);
	List	   *copies = NIL;

	for (int nth = TEMPLATE_CHECKS_AHEAD_OF_VALUES; nth < list_length(layer_write->returningList); nth++)
	{
		const char *copy_name;
		Oid			index_oid = index_of_the_check(layer_write, nth, &copy_name);

		if (met->is_every_index || list_member_oid(met->other_indexes, index_oid))
			copies = lappend_oid(copies, get_relname_relid(copy_name, storage_schema));
	}
	return copies;
}

static Oid
role_that_writes(Query *write)
{
	RTEPermissionInfo *permission = getRTEPermissionInfo(write->rteperminfos, rt_fetch(write->resultRelation, write->rtable));

	return OidIsValid(permission->checkAsUser) ? permission->checkAsUser : GetUserId();
}

static void
move_given_rows_to_with_query(Query *write, Relation table)
{
	TupleDesc	columns = RelationGetDescr(table);
	Query	   *given = makeNode(Query);
	CommonTableExpr *with_query = makeNode(CommonTableExpr);
	RangeTblEntry *reference = makeNode(RangeTblEntry);
	RangeTblRef *from_given = makeNode(RangeTblRef);
	CteLevelContext levels = {0, 1, NIL, NULL};
	Index		excluded_index = write->onConflict->exclRelIndex;
	Index		reference_index = list_length(write->rtable) + 1;
	List	   *statement_entries = NIL;
	List	   *taken = NIL;
	List	   *names = NIL;
	Index		range_table_index = 0;
	AttrNumber	given_attno = 0;
	Bitmapset  *generated;
	ListCell   *cell;

	given->commandType = CMD_SELECT;
	given->querySource = write->querySource;
	given->canSetTag = true;
	given->hasSubLinks = write->hasSubLinks;
	given->rteperminfos = list_copy(write->rteperminfos);
	given->jointree = write->jointree;
	foreach(cell, write->rtable)
	{
		RangeTblEntry *entry = lfirst_node(RangeTblEntry, cell);
		bool		stays;

		range_table_index++;
		stays = range_table_index == write->resultRelation || range_table_index == excluded_index;
		given->rtable = lappend(given->rtable, stays ? inert_entry() : entry);
		statement_entries = lappend(statement_entries, stays ? entry : inert_entry());
	}
	for (int column = 0; column < columns->natts; column++)
	{
		Form_pg_attribute attribute = TupleDescAttr(columns, column);
		char	   *name = pstrdup(NameStr(attribute->attname));
		TargetEntry *assigned;
		Expr	   *value;
		Var		   *given_value;

		if (attribute->attisdropped || attribute->attgenerated != '\0')
			continue;
		assigned = get_tle_by_resno(write->targetList, attribute->attnum);
		value = assigned != NULL ? assigned->expr :
			(Expr *) coerce_null_to_domain(attribute->atttypid, attribute->atttypmod, attribute->attcollation,
										  attribute->attlen, attribute->attbyval);
		given->targetList = lappend(given->targetList, makeTargetEntry(value, ++given_attno, name, false));
		given_value = makeVar(reference_index, given_attno, exprType((Node *) value), exprTypmod((Node *) value),
							  exprCollation((Node *) value), 0);
		taken = lappend(taken, makeTargetEntry((Expr *) given_value, attribute->attnum, name, false));
	}
	generated = generated_columns_of(table, NULL);
	if (generated != NULL)
	{
		RangeTblEntry *values = makeNode(RangeTblEntry);

		levels.levels_added = 2;
		values->rtekind = RTE_SUBQUERY;
		values->subquery = given;
		values->eref = makeAlias(GIVEN_ALIAS, NIL);
		values->inFromCl = true;
		query_tree_walker(given, raise_cte_levels_walker, &levels, QTW_EXAMINE_RTES_BEFORE);
		given = rows_with_generated_columns(values, given->targetList, table, generated);
	}
	else
		query_tree_walker(given, raise_cte_levels_walker, &levels, QTW_EXAMINE_RTES_BEFORE);
	foreach(cell, given->targetList)
	{
		TargetEntry *column = lfirst_node(TargetEntry, cell);

		names = lappend(names, makeString(column->resname));
		with_query->ctecoltypes = lappend_oid(with_query->ctecoltypes, exprType((Node *) column->expr));
		with_query->ctecoltypmods = lappend_int(with_query->ctecoltypmods, exprTypmod((Node *) column->expr));
		with_query->ctecolcollations = lappend_oid(with_query->ctecolcollations, exprCollation((Node *) column->expr));
	}
	with_query->ctename = GIVEN_MARK;
	with_query->ctecolnames = names;
	with_query->ctematerialized = CTEMaterializeAlways;
	with_query->ctequery = (Node *) given;
	with_query->cterefcount = 2;
	with_query->location = -1;
	reference->rtekind = RTE_CTE;
	reference->ctename = GIVEN_MARK;
	reference->coltypes = with_query->ctecoltypes;
	reference->coltypmods = with_query->ctecoltypmods;
	reference->colcollations = with_query->ctecolcollations;
	reference->eref = makeAlias(GIVEN_ALIAS, names);
	reference->inFromCl = true;
	from_given->rtindex = reference_index;
	write->rtable = lappend(statement_entries, reference);
	write->targetList = taken;
	write->jointree = makeFromExpr(list_make1(from_given), NULL);
	write->cteList = lappend(write->cteList, with_query);
}

static Bitmapset *
generated_columns_of(Relation table, Bitmapset *among)
{
	TupleDesc	columns = RelationGetDescr(table);
	Bitmapset  *generated = NULL;

	for (AttrNumber attno = 1; attno <= columns->natts; attno++)
	{
		Form_pg_attribute attribute = TupleDescAttr(columns, attno - 1);

		if (!attribute->attisdropped && attribute->attgenerated == ATTRIBUTE_GENERATED_STORED &&
			(among == NULL || bms_is_member(attno - FirstLowInvalidHeapAttributeNumber, among)))
			generated = bms_add_member(generated, attno);
	}
	return generated;
}

static Query *
rows_with_generated_columns(RangeTblEntry *rows, List *row_columns, Relation table, Bitmapset *generated)
{
	TupleDesc	columns = RelationGetDescr(table);
	AttrMap    *positions = make_attrmap(columns->natts);
	Query	   *keyed = makeNode(Query);
	RangeTblRef *from_rows = makeNode(RangeTblRef);
	AttrNumber	position = 0;
	ListCell   *cell;

	keyed->commandType = CMD_SELECT;
	keyed->canSetTag = true;
	keyed->rtable = list_make1(rows);
	from_rows->rtindex = 1;
	keyed->jointree = makeFromExpr(list_make1(from_rows), NULL);
	foreach(cell, row_columns)
	{
		TargetEntry *column = lfirst_node(TargetEntry, cell);
		Var		   *value = makeVar(1, column->resno, exprType((Node *) column->expr), exprTypmod((Node *) column->expr),
									exprCollation((Node *) column->expr), 0);

		rows->eref->colnames = lappend(rows->eref->colnames, makeString(pstrdup(column->resname)));
		keyed->targetList = lappend(keyed->targetList, makeTargetEntry((Expr *) value, column->resno, pstrdup(column->resname), false));
	}
	for (int column = 0; column < columns->natts; column++)
	{
		Form_pg_attribute attribute = TupleDescAttr(columns, column);

		if (!attribute->attisdropped && attribute->attgenerated == '\0')
			positions->attnums[column] = ++position;
	}
	for (int attno = -1; (attno = bms_next_member(generated, attno)) >= 0;)
	{
		Form_pg_attribute attribute = TupleDescAttr(columns, attno - 1);
		Node	   *value;
		bool		found_whole_row;

		value = build_generation_expression(table, attno);
		value = map_variable_attnos(value, 1, 0, positions, InvalidOid, &found_whole_row);
		keyed->targetList = lappend(keyed->targetList,
									makeTargetEntry((Expr *) value, list_length(keyed->targetList) + 1,
													pstrdup(NameStr(attribute->attname)), false));
	}
	return keyed;
}

static RangeTblEntry *
inert_entry(void)
{
	RangeTblEntry *entry = makeNode(RangeTblEntry);

	entry->rtekind = RTE_RESULT;
	entry->eref = makeAlias("rb_moved", NIL);
	return entry;
}

static void
point_at_given_rows(Query *own_text)
{
	CteLevelContext levels = {0, 1, NIL, GIVEN_MARK};

	own_text->cteList = NIL;
	query_tree_walker(own_text, raise_cte_levels_walker, &levels, QTW_EXAMINE_RTES_BEFORE);
}

static Query *
move_rows_to_new_keys(Query *write, Relation table, Query *put, RouteContext *context)
{
	CommonTableExpr *moved_rows = linitial_node(CommonTableExpr, put->cteList);
	RangeTblEntry *moved_rows_read = linitial_node(RangeTblEntry, given_rows_of(put)->rtable);
	Node	   *inherits_key = (Node *) linitial_node(TargetEntry, put->returningList)->expr;
	Node	   *own_rows = (Node *) lsecond_node(TargetEntry, put->returningList)->expr;
	CaseWhen   *when_inherited = linitial_node(CaseWhen, castNode(CaseExpr, inherits_key)->args);
	Query	   *key_probe = castNode(Query, castNode(SubLink, when_inherited->expr)->subselect);
	WithCheckOption *key_is_free = makeNode(WithCheckOption);
	Index		target_index = write->resultRelation;
	CteLevelContext levels = {.levels_added = 1};
	RangeTblEntry *target;
	Bitmapset  *generated_of_the_key;
	List	   *carried;
	bool		tells_places = is_held_by_a_restricting_key(table);

	write = move_target_to_layer(write, table, put, context);
	target = rt_fetch(put->resultRelation, put->rtable);
	target->eref = makeAlias(NEW_KEYS_MARK, target->eref->colnames);
	context->routed_reads = lappend(context->routed_reads, linitial_node(RangeTblEntry, key_probe->rtable)->subquery);
	key_is_free->kind = WCO_RLS_INSERT_CHECK;
	key_is_free->relname = pstrdup(RelationGetRelationName(table));
	key_is_free->polname = pstrdup(KEY_IS_FREE_NAME);
	key_is_free->qual = inherits_key;
	check_as_an_inserted_row(put, write->withCheckOptions, target_index);
	put->withCheckOptions = lappend(put->withCheckOptions, key_is_free);
	hold_unique_values(put, put, context);
	carried = return_from_the_put(write, put);
	if (tells_places)
		carried = lappend(carried, makeVar(target_index, SelfItemPointerAttributeNumber, TIDOID, -1, InvalidOid, 0));
	put->cteList = list_concat(write->cteList, put->cteList);
	put->hasModifyingCTE = true;
	put->canSetTag = write->canSetTag;
	put->queryId = write->queryId;
	put->stmt_location = write->stmt_location;
	put->stmt_len = write->stmt_len;
	target = rt_fetch(target_index, write->rtable);
	target->eref = makeAlias(tells_places ? MOVED_MARK_WITH_PLACES : MOVED_MARK, target->eref->colnames);
	ChangeVarNodes(own_rows, put->resultRelation, target_index, 0);
	put_own_rows_first(target, own_rows);
	write->returningList = values_at_the_new_key(write->targetList, table, target_index);
	generated_of_the_key = generated_columns_of(table, RelationGetIndexAttrBitmap(table, INDEX_ATTR_BITMAP_PRIMARY_KEY));
	if (generated_of_the_key != NULL)
	{
		RangeTblEntry *moved = copyObject(moved_rows_read);
		List	   *names = NIL;
		ListCell   *cell;

		moved->ctelevelsup++;
		moved->eref = makeAlias(MOVED_ALIAS, NIL);
		moved->coltypes = NIL;
		moved->coltypmods = NIL;
		moved->colcollations = NIL;
		foreach(cell, write->returningList)
		{
			TargetEntry *column = lfirst_node(TargetEntry, cell);

			names = lappend(names, makeString(pstrdup(column->resname)));
			moved->coltypes = lappend_oid(moved->coltypes, exprType((Node *) column->expr));
			moved->coltypmods = lappend_int(moved->coltypmods, exprTypmod((Node *) column->expr));
			moved->colcollations = lappend_oid(moved->colcollations, exprCollation((Node *) column->expr));
		}
		moved_rows->ctecolnames = names;
		moved_rows->ctecoltypes = moved->coltypes;
		moved_rows->ctecoltypmods = moved->coltypmods;
		moved_rows->ctecolcollations = moved->colcollations;
		moved_rows_read->rtekind = RTE_SUBQUERY;
		moved_rows_read->subquery = rows_with_generated_columns(moved, write->returningList, table, generated_of_the_key);
		moved_rows_read->ctename = NULL;
		moved_rows_read->coltypes = NIL;
		moved_rows_read->coltypmods = NIL;
		moved_rows_read->colcollations = NIL;
		moved_rows_read = moved;
	}
	write->targetList = list_make1(makeTargetEntry((Expr *) makeBoolConst(true, false), LAYER_DEAD_ATTNO, "rb_dead", false));
	write->withCheckOptions = NIL;
	write->cteList = NIL;
	write->canSetTag = false;
	query_tree_walker(write, raise_cte_levels_walker, &levels, QTW_EXAMINE_RTES_BEFORE);
	moved_rows->ctename = MOVED_MARK;
	moved_rows->ctequery = (Node *) write;
	moved_rows_read->ctename = MOVED_MARK;
	if (carried != NIL)
		carry_to_the_put(carried, moved_rows, put);
	return put;
}

static bool
is_held_by_a_restricting_key(Relation table)
{
	TriggerDesc *triggers = table->trigdesc;

	for (int nth = 0; triggers != NULL && nth < triggers->numtriggers; nth++)
	{
		if (triggers->triggers[nth].tgfoid == F_RI_FKEY_RESTRICT_UPD)
			return true;
	}
	return false;
}

static List *
return_from_the_put(Query *write, Query *put)
{
	Index		moved_rows_index = linitial_node(RangeTblRef, put->jointree->fromlist)->rtindex;
	ValuesOfTheMove context = {.target_index = write->resultRelation,.put_index = put->resultRelation,.moved_rows_index = moved_rows_index,
	.last_new_value = list_length(rt_fetch(moved_rows_index, put->rtable)->eref->colnames)};

	put->returningList = (List *) returned_value_mutator((Node *) write->returningList, &context);
	return context.carried;
}

static Node *
returned_value_mutator(Node *node, void *context_pointer)
{
	ValuesOfTheMove *context = context_pointer;

	if (node == NULL)
		return NULL;
	if (IsA(node, ReturningExpr))
		return returned_value_mutator((Node *) ((ReturningExpr *) node)->retexpr, context);
	if (IsA(node, Var))
	{
		Var		   *value = copyObject((Var *) node);

		if (value->varlevelsup != context->sublevels_up)
			return (Node *) value;
		if (value->varno == context->target_index && value->varreturningtype != VAR_RETURNING_OLD)
		{
			value->varno = context->put_index;
			value->varnosyn = context->put_index;
			return (Node *) value;
		}
		value->varlevelsup = 0;
		context->carried = list_append_unique(context->carried, value);
		foreach_node(Var, carried, context->carried)
		{
			if (equal(carried, value))
				return (Node *) makeVar(context->moved_rows_index, context->last_new_value + foreach_current_index(carried) + 1,
										value->vartype, value->vartypmod, value->varcollid, context->sublevels_up);
		}
	}
	if (IsA(node, Query))
	{
		Query	   *subquery;

		context->sublevels_up++;
		subquery = query_tree_mutator((Query *) node, returned_value_mutator, context, 0);
		context->sublevels_up--;
		return (Node *) subquery;
	}
	return expression_tree_mutator(node, returned_value_mutator, context);
}

static void
carry_to_the_put(List *values, CommonTableExpr *moved_rows, Query *put)
{
	Query	   *move = castNode(Query, moved_rows->ctequery);
	RangeTblEntry *rows = rt_fetch(linitial_node(RangeTblRef, put->jointree->fromlist)->rtindex, put->rtable);

	foreach_node(Var, value, values)
	{
		move->returningList = lappend(move->returningList,
									  makeTargetEntry((Expr *) value, list_length(move->returningList) + 1, pstrdup(CARRIED_NAME), false));
		moved_rows->ctecolnames = lappend(moved_rows->ctecolnames, makeString(pstrdup(CARRIED_NAME)));
		moved_rows->ctecoltypes = lappend_oid(moved_rows->ctecoltypes, value->vartype);
		moved_rows->ctecoltypmods = lappend_int(moved_rows->ctecoltypmods, value->vartypmod);
		moved_rows->ctecolcollations = lappend_oid(moved_rows->ctecolcollations, value->varcollid);
		read_carried_value(rows, value, moved_rows);
	}
	put->limitCount = (Node *) makeConst(INT8OID, -1, InvalidOid, sizeof(int64), Int64GetDatum(PG_INT64_MAX), false, FLOAT8PASSBYVAL);
}

static void
read_carried_value(RangeTblEntry *rows, Var *value, CommonTableExpr *moved_rows)
{
	if (rows->rtekind == RTE_CTE)
	{
		rows->coltypes = moved_rows->ctecoltypes;
		rows->coltypmods = moved_rows->ctecoltypmods;
		rows->colcollations = moved_rows->ctecolcollations;
	}
	else
	{
		Query	   *reader = rows->subquery;
		RangeTblEntry *read = linitial_node(RangeTblEntry, reader->rtable);
		Var		   *passed_on;

		read_carried_value(read, value, moved_rows);
		passed_on = makeVar(1, list_length(read->eref->colnames), value->vartype, value->vartypmod, value->varcollid, 0);
		reader->targetList = list_insert_nth(reader->targetList, list_length(rows->eref->colnames),
											 makeTargetEntry((Expr *) passed_on, 0, pstrdup(CARRIED_NAME), false));
		foreach_node(TargetEntry, column, reader->targetList)
			column->resno = foreach_current_index(column) + 1;
	}
	rows->eref->colnames = lappend(rows->eref->colnames, makeString(pstrdup(CARRIED_NAME)));
}

static List *
values_at_the_new_key(List *assignments, Relation table, Index target_index)
{
	TupleDesc	columns = RelationGetDescr(table);
	List	   *values = NIL;

	for (int column = 0; column < columns->natts; column++)
	{
		Form_pg_attribute attribute = TupleDescAttr(columns, column);
		AttrNumber	layer_attno = attribute->attnum + LAYER_FIXED_COLUMNS;
		TargetEntry *assigned;
		Expr	   *value;

		if (attribute->attisdropped || attribute->attgenerated != '\0')
			continue;
		assigned = get_tle_by_resno(assignments, layer_attno);
		value = assigned != NULL ? assigned->expr :
			(Expr *) makeVar(target_index, layer_attno, attribute->atttypid, attribute->atttypmod, attribute->attcollation, 0);
		values = lappend(values, makeTargetEntry(value, list_length(values) + 1, pstrdup(NameStr(attribute->attname)), false));
	}
	return values;
}

static void
check_as_an_inserted_row(Query *put, List *checks_of_the_update, Index target_index)
{
	ListCell   *cell;

	foreach(cell, checks_of_the_update)
	{
		WithCheckOption *check = lfirst_node(WithCheckOption, cell);

		ChangeVarNodes(check->qual, target_index, put->resultRelation, 0);
		if (check->kind != WCO_VIEW_CHECK)
			check->kind = WCO_RLS_INSERT_CHECK;
		put->withCheckOptions = lappend(put->withCheckOptions, check);
	}
}

static Query *
move_target_to_layer(Query *write, Relation table, Query *layer_write, RouteContext *context)
{
	Index		target_index = write->resultRelation;
	Oid			layer_oid = layer_written_by(layer_write);
	RTEPermissionInfo *table_permission = getRTEPermissionInfo(write->rteperminfos, rt_fetch(target_index, write->rtable));
	RTEPermissionInfo *layer_permission = layer_permission_of(layer_oid, table_permission);
	int			table_columns = RelationGetDescr(table)->natts;
	AttrMap    *layer_attnos = layer_attnos_of(table_columns);
	bool		found_whole_row;
	RangeTblEntry *target;
	RangeTblEntry *holder;
	ListCell   *cell;

	refuse_columns_changed_after_enable(RelationGetRelid(table), layer_oid);
	write = (Query *) map_variable_attnos((Node *) write, target_index, 0, layer_attnos, get_rel_type_id(layer_oid), &found_whole_row);
	raise_view_checks_without_the_row(write);
	foreach(cell, write->targetList)
	{
		TargetEntry *assignment = lfirst_node(TargetEntry, cell);

		if (!assignment->resjunk)
			assignment->resno += LAYER_FIXED_COLUMNS;
	}
	layer_permission->updatedCols = layer_columns_of(table_permission->updatedCols);
	if (write->commandType == CMD_DELETE)
		layer_permission->updatedCols = bms_add_member(layer_permission->updatedCols, LAYER_DEAD_ATTNO - FirstLowInvalidHeapAttributeNumber);
	if (write->commandType == CMD_MERGE)
		layer_permission->updatedCols = bms_add_member(layer_permission->updatedCols, LAYER_DEAD_ATTNO - FirstLowInvalidHeapAttributeNumber);
	if (write->commandType == CMD_INSERT || write->commandType == CMD_MERGE)
	{
		layer_permission->requiredPerms |= ACL_INSERT;
		layer_permission->insertedCols = bms_add_range(NULL, LAYER_NUMBER_ATTNO - FirstLowInvalidHeapAttributeNumber,
													   table_columns + LAYER_FIXED_COLUMNS - FirstLowInvalidHeapAttributeNumber);
	}
	write->rteperminfos = lappend(write->rteperminfos, layer_permission);
	target = rt_fetch(target_index, write->rtable);
	holder = permission_holder_of(RelationGetRelid(table), target->perminfoindex);
	holder->eref->colnames = names_for_errors(table, layer_oid, layer_write);
	context->permission_holders = lappend(context->permission_holders, holder);
	write->rtable = lappend(write->rtable, holder);
	target->relid = layer_oid;
	target->inh = false;
	target->perminfoindex = list_length(write->rteperminfos);
	return write;
}

static Oid
layer_written_by(Query *layer_write)
{
	return rt_fetch(layer_write->resultRelation, layer_write->rtable)->relid;
}

static void
refuse_columns_changed_after_enable(Oid table_oid, Oid layer_oid)
{
	if (column_count_of(layer_oid) != column_count_of(table_oid) + LAYER_FIXED_COLUMNS)
		ereport(ERROR,
				(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
				 errmsg("the columns of \"%s\" changed after rowbranch.enable()", get_rel_name(table_oid))));
}

static RTEPermissionInfo *
layer_permission_of(Oid layer_oid, RTEPermissionInfo *table_permission)
{
	RTEPermissionInfo *layer_permission = makeNode(RTEPermissionInfo);

	layer_permission->relid = layer_oid;
	layer_permission->checkAsUser = rowbranch_owner_of_relation(layer_oid);
	layer_permission->requiredPerms = ACL_SELECT | ACL_UPDATE;
	layer_permission->selectedCols = layer_columns_of(table_permission->selectedCols);
	layer_permission->selectedCols = bms_add_member(layer_permission->selectedCols, LAYER_NUMBER_ATTNO - FirstLowInvalidHeapAttributeNumber);
	layer_permission->selectedCols = bms_add_member(layer_permission->selectedCols, LAYER_DEAD_ATTNO - FirstLowInvalidHeapAttributeNumber);
	return layer_permission;
}

static void
raise_view_checks_without_the_row(Query *write)
{
	Oid			text_type = TEXTOID;
	Oid			raise_check = GetSysCacheOid3(PROCNAMEARGSNSP, Anum_pg_proc_oid, CStringGetDatum("raise_check_of_view"),
											  PointerGetDatum(buildoidvector(&text_type, 1)),
											  ObjectIdGetDatum(get_namespace_oid("rowbranch", false)));
	ListCell   *cell;

	foreach(cell, write->withCheckOptions)
	{
		WithCheckOption *check = lfirst_node(WithCheckOption, cell);
		CaseWhen   *when_held = makeNode(CaseWhen);
		CaseExpr   *held_or_raised = makeNode(CaseExpr);
		Const	   *view_name;

		if (check->kind != WCO_VIEW_CHECK || check->qual == NULL)
			continue;
		view_name = makeConst(TEXTOID, -1, DEFAULT_COLLATION_OID, -1, CStringGetTextDatum(check->relname), false, false);
		when_held->expr = (Expr *) check->qual;
		when_held->result = (Expr *) makeBoolConst(true, false);
		when_held->location = -1;
		held_or_raised->casetype = BOOLOID;
		held_or_raised->args = list_make1(when_held);
		held_or_raised->defresult = (Expr *) makeFuncExpr(raise_check, BOOLOID, list_make1(view_name), InvalidOid,
														 DEFAULT_COLLATION_OID, COERCE_EXPLICIT_CALL);
		held_or_raised->location = -1;
		check->qual = (Node *) held_or_raised;
	}
}

static RangeTblEntry *
permission_holder_of(Oid table_oid, Index permission_index)
{
	RangeTblEntry *holder = makeNode(RangeTblEntry);

	holder->rtekind = RTE_RELATION;
	holder->relid = table_oid;
	holder->relkind = RELKIND_RELATION;
	holder->rellockmode = AccessShareLock;
	holder->perminfoindex = permission_index;
	holder->inh = false;
	holder->inFromCl = false;
	rowbranch_note_planned_for_the_branch(holder);
	return holder;
}

void
rowbranch_note_planned_for_the_branch(RangeTblEntry *reference)
{
	reference->alias = makeAlias(session_branch, NIL);
	reference->eref = makeAlias(PERMISSION_HOLDER_MARK, NIL);
}

const char *
rowbranch_branch_planned_for(RangeTblEntry *reference)
{
	return is_marked(reference, PERMISSION_HOLDER_MARK) ? reference->alias->aliasname : "main";
}

static List *
names_for_errors(Relation table, Oid layer_oid, Query *layer_write)
{
	List	   *names = list_make3(makeString(get_namespace_name(RelationGetNamespace(table))),
								   makeString(pstrdup(RelationGetRelationName(table))),
								   makeString(get_rel_name(layer_oid)));

	for (int nth = TEMPLATE_CHECKS_AHEAD_OF_VALUES; nth < list_length(layer_write->returningList); nth++)
	{
		char	   *carried = list_nth_node(TargetEntry, layer_write->returningList, nth)->resname;

		names = lappend(names, makeString(pstrdup(strchr(carried, ' ') + 1)));
		names = lappend(names, makeString(get_rel_name((Oid) strtoul(carried, NULL, 10))));
	}
	return names;
}

static Bitmapset *
layer_columns_of(Bitmapset *table_columns)
{
	Bitmapset  *layer_columns = NULL;
	int			member = -1;

	while ((member = bms_next_member(table_columns, member)) >= 0)
	{
		int			attno = member + FirstLowInvalidHeapAttributeNumber;

		if (attno > 0)
			layer_columns = bms_add_member(layer_columns, attno + LAYER_FIXED_COLUMNS - FirstLowInvalidHeapAttributeNumber);
	}
	return layer_columns;
}

static void
route_actions(Query *merge, Query *layer_write, RouteContext *context)
{
	Index		target_index = merge->resultRelation;
	Node	   *own_rows = copyObject((Node *) lsecond_node(TargetEntry, layer_write->returningList)->expr);
	Expr	   *layer_number = linitial_node(TargetEntry, given_rows_of(layer_write)->targetList)->expr;
	int			commands = 0;
	AbsentSide	named = {.target_index = merge->resultRelation};

	ChangeVarNodes(own_rows, layer_write->resultRelation, target_index, 0);
	keep_policies_to_their_actions(merge);
	put_own_rows_first(rt_fetch(target_index, merge->rtable), own_rows);
	foreach_node(MergeAction, action, merge->mergeActionList)
	{
		commands |= 1 << action->commandType;
		if (action->matchKind == MERGE_WHEN_NOT_MATCHED_BY_SOURCE)
			action->qual = make_and_qual(copyObject(own_rows), action->qual);
		foreach_node(TargetEntry, assignment, action->targetList)
		{
			if (!assignment->resjunk)
				assignment->resno += LAYER_FIXED_COLUMNS;
		}
		if (action->commandType == CMD_INSERT)
			action->targetList = lcons(makeTargetEntry(copyObject(layer_number), LAYER_NUMBER_ATTNO, "rb_layer", false),
									   lcons(makeTargetEntry((Expr *) makeBoolConst(false, false), LAYER_DEAD_ATTNO, "rb_dead", false),
											 action->targetList));
	}
	if (has_action(merge, CMD_INSERT))
	{
		add_branch_key_checks(merge, layer_write, context);
		keep_arms_of(merge->onConflict, NIL, layer_write, NULL);
		refuse_a_taken_key_as_the_row_is_set(merge->onConflict);
	}
	hold_unique_values(merge, layer_write, context);
	foreach_node(MergeAction, action, merge->mergeActionList)
	{
		if (action->commandType != CMD_DELETE)
			continue;
		action->commandType = CMD_UPDATE;
		action->targetList = list_make1(makeTargetEntry((Expr *) makeBoolConst(true, false), LAYER_DEAD_ATTNO, "rb_dead", false));
	}
	mark_target(merge, psprintf("%s%d", MERGE_MARK, commands));
	return_null_for(merge, VAR_RETURNING_OLD, true);
	return_null_for(merge, VAR_RETURNING_NEW, true);
	merge->returningList = (List *) merge_action_mutator((Node *) merge->returningList, &named);
}

static void
refuse_a_taken_key_as_the_row_is_set(OnConflictExpr *conflict)
{
	CaseExpr   *revives_or_refuses = castNode(CaseExpr, conflict->onConflictWhere);
	TargetEntry *tombstone_flag = get_tle_by_resno(conflict->onConflictSet, LAYER_DEAD_ATTNO);

	linitial_node(CaseWhen, revives_or_refuses->args)->result = tombstone_flag->expr;
	tombstone_flag->expr = (Expr *) revives_or_refuses;
	conflict->onConflictWhere = NULL;
}

static void
keep_policies_to_their_actions(Query *merge)
{
	bool		deletes_alone = has_action(merge, CMD_DELETE) && !has_action(merge, CMD_UPDATE);
	List	   *kept = NIL;

	foreach_node(WithCheckOption, check, merge->withCheckOptions)
	{
		if (deletes_alone && check->kind == WCO_RLS_MERGE_UPDATE_CHECK)
			continue;
		if (deletes_alone && check->kind == WCO_RLS_MERGE_DELETE_CHECK)
			check->kind = WCO_RLS_MERGE_UPDATE_CHECK;
		else if (check->kind == WCO_RLS_UPDATE_CHECK)
			check->qual = (Node *) make_orclause(list_make3(make_notclause(action_is_an_update(DEFAULT_COLLATION_OID)),
															tombstone_flag_of(merge->resultRelation, 0, VAR_RETURNING_DEFAULT),
															check->qual));
		kept = lappend(kept, check);
	}
	merge->withCheckOptions = kept;
}

static Expr *
action_is_an_update(Oid collation)
{
	MergeSupportFunc *action = makeNode(MergeSupportFunc);
	OpExpr	   *is_an_update;

	action->msftype = TEXTOID;
	action->msfcollid = collation;
	action->location = -1;
	is_an_update = (OpExpr *) make_opclause(TextEqualOperator, BOOLOID, false, (Expr *) action,
											(Expr *) makeConst(TEXTOID, -1, collation, -1, CStringGetTextDatum("UPDATE"), false, false),
											InvalidOid, collation);
	is_an_update->opfuncid = F_TEXTEQ;
	return (Expr *) is_an_update;
}

static Node *
merge_action_mutator(Node *node, void *context_pointer)
{
	AbsentSide *context = context_pointer;
	MergeSupportFunc *action;
	CaseExpr   *named;
	CaseWhen   *when_deleted;

	if (node == NULL)
		return NULL;
	if (IsA(node, Query))
	{
		Query	   *subquery;

		context->sublevels_up++;
		subquery = query_tree_mutator((Query *) node, merge_action_mutator, context, 0);
		context->sublevels_up--;
		return (Node *) subquery;
	}
	if (!IsA(node, MergeSupportFunc))
		return expression_tree_mutator(node, merge_action_mutator, context_pointer);
	action = (MergeSupportFunc *) node;
	when_deleted = makeNode(CaseWhen);
	when_deleted->expr = make_andclause(list_make2(action_is_an_update(action->msfcollid), tombstone_flag_of(context->target_index, context->sublevels_up, VAR_RETURNING_NEW)));
	when_deleted->result = (Expr *) makeConst(TEXTOID, -1, action->msfcollid, -1, CStringGetTextDatum("DELETE"), false, false);
	when_deleted->location = -1;
	named = makeNode(CaseExpr);
	named->casetype = TEXTOID;
	named->casecollid = action->msfcollid;
	named->args = list_make1(when_deleted);
	named->defresult = (Expr *) action;
	named->location = -1;
	return (Node *) named;
}

static void
add_layer_columns(Query *write, Query *layer_write)
{
	Expr	   *layer_number = linitial_node(TargetEntry, given_rows_of(layer_write)->targetList)->expr;
	TargetEntry *in_layer = makeTargetEntry(layer_number, LAYER_NUMBER_ATTNO, "rb_layer", false);
	TargetEntry *alive = makeTargetEntry((Expr *) makeBoolConst(false, false), LAYER_DEAD_ATTNO, "rb_dead", false);

	write->targetList = lcons(in_layer, lcons(alive, write->targetList));
}

static void
add_branch_key_checks(Query *write, Query *layer_write, RouteContext *context)
{
	Index		target_index = write->resultRelation;
	Index		template_target = layer_write->resultRelation;
	OnConflictExpr *conflict = layer_write->onConflict;
	Index		template_excluded = conflict->exclRelIndex;
	RangeTblEntry *excluded = rt_fetch(template_excluded, layer_write->rtable);
	Node	   *inherits_key = (Node *) linitial_node(TargetEntry, layer_write->returningList)->expr;
	CaseWhen   *when_inherited = linitial_node(CaseWhen, castNode(CaseExpr, inherits_key)->args);
	Query	   *key_probe = castNode(Query, castNode(SubLink, when_inherited->expr)->subselect);
	WithCheckOption *key_is_free = makeNode(WithCheckOption);
	Index		excluded_index;

	context->routed_reads = lappend(context->routed_reads, linitial_node(RangeTblEntry, key_probe->rtable)->subquery);
	if (excluded->perminfoindex != 0)
	{
		write->rteperminfos = lappend(write->rteperminfos, getRTEPermissionInfo(layer_write->rteperminfos, excluded));
		excluded->perminfoindex = list_length(write->rteperminfos);
	}
	write->rtable = lappend(write->rtable, excluded);
	excluded_index = list_length(write->rtable);
	ChangeVarNodes((Node *) conflict, template_excluded, PARKED_INDEX, 0);
	ChangeVarNodes((Node *) conflict, template_target, target_index, 0);
	ChangeVarNodes((Node *) conflict, PARKED_INDEX, excluded_index, 0);
	conflict->exclRelIndex = excluded_index;
	write->onConflict = conflict;
	ChangeVarNodes(inherits_key, template_target, target_index, 0);
	key_is_free->kind = WCO_RLS_INSERT_CHECK;
	key_is_free->relname = get_rel_name(excluded->relid);
	key_is_free->polname = pstrdup(KEY_IS_FREE_NAME);
	key_is_free->qual = inherits_key;
	write->withCheckOptions = lappend(write->withCheckOptions, key_is_free);
	write->hasSubLinks = true;
}

static void
fold_stated_conflict(Query *write, OnConflictExpr *stated, Relation table, ConflictTarget *met, Query *layer_write, RouteContext *context)
{
	OnConflictExpr *folded = write->onConflict;
	Index		target_index = write->resultRelation;
	Oid			layer_row_type = get_rel_type_id(rt_fetch(target_index, write->rtable)->relid);
	AttrMap    *layer_attnos = layer_attnos_of(RelationGetDescr(table)->natts);
	RangeTblEntry *holder;
	bool		found_whole_row;
	ListCell   *cell;

	if (stated->action == ONCONFLICT_NOTHING)
	{
		act_on_the_row_found(folded, (Expr *) makeBoolConst(false, false), met, layer_write);
		return;
	}
	stated->onConflictSet = (List *) map_variable_attnos((Node *) stated->onConflictSet, stated->exclRelIndex, 0, layer_attnos,
														 layer_row_type, &found_whole_row);
	stated->onConflictWhere = map_variable_attnos(stated->onConflictWhere, stated->exclRelIndex, 0, layer_attnos,
												  layer_row_type, &found_whole_row);
	ChangeVarNodes((Node *) stated->onConflictSet, stated->exclRelIndex, folded->exclRelIndex, 0);
	ChangeVarNodes(stated->onConflictWhere, stated->exclRelIndex, folded->exclRelIndex, 0);
	holder = permission_holder_of(RelationGetRelid(table), rt_fetch(stated->exclRelIndex, write->rtable)->perminfoindex);
	context->permission_holders = lappend(context->permission_holders, holder);
	list_nth_cell(write->rtable, stated->exclRelIndex - 1)->ptr_value = holder;
	foreach_node(WithCheckOption, check, write->withCheckOptions)
	{
		if (check->kind == WCO_RLS_CONFLICT_CHECK)
			check->qual = (Node *) make_orclause(list_make2(tombstone_flag_of(target_index, 0, VAR_RETURNING_DEFAULT), check->qual));
	}
	act_on_the_row_found(folded, stated->onConflictWhere != NULL ? (Expr *) stated->onConflictWhere : (Expr *) makeBoolConst(true, false), met, layer_write);
	foreach(cell, folded->onConflictSet)
	{
		TargetEntry *taken = lfirst_node(TargetEntry, cell);
		TargetEntry *assigned;
		Expr	   *of_a_row;

		if (taken->resno <= LAYER_FIXED_COLUMNS)
			continue;
		assigned = get_tle_by_resno(stated->onConflictSet, taken->resno - LAYER_FIXED_COLUMNS);
		of_a_row = assigned != NULL ? assigned->expr :
			(Expr *) makeVar(target_index, taken->resno, exprType((Node *) taken->expr), exprTypmod((Node *) taken->expr),
							 exprCollation((Node *) taken->expr), 0);
		taken->expr = choose_by_tombstone(tombstone_flag_of(target_index, 0, VAR_RETURNING_DEFAULT), taken->expr, of_a_row);
	}
	foreach_node(TargetEntry, several_columns, stated->onConflictSet)
	{
		SubLink    *read;

		if (!several_columns->resjunk)
			continue;
		read = castNode(SubLink, several_columns->expr);
		if (contain_vars_of_level(read->subselect, 1))
			read->subselect = (Node *) only_where_a_row_is(castNode(Query, read->subselect), target_index);
		several_columns->resno = list_length(folded->onConflictSet) + 1;
		folded->onConflictSet = lappend(folded->onConflictSet, several_columns);
	}
}

static Query *
only_where_a_row_is(Query *rows, Index target_index)
{
	Query	   *guarded = makeNode(Query);
	RangeTblEntry *source = addRangeTableEntryForSubquery(make_parsestate(NULL), rows, makeAlias("rb_rows", NIL), false, true)->p_rte;
	RangeTblRef *from = makeNode(RangeTblRef);
	List	   *names;
	List	   *columns;
	ListCell   *name;
	ListCell   *column;

	IncrementVarSublevelsUp((Node *) rows, 1, 1);
	from->rtindex = 1;
	guarded->commandType = CMD_SELECT;
	guarded->canSetTag = true;
	guarded->rtable = list_make1(source);
	guarded->jointree = makeFromExpr(list_make1(from), (Node *) make_notclause((Expr *) tombstone_flag_of(target_index, 1, VAR_RETURNING_DEFAULT)));
	expandRTE(source, 1, 0, VAR_RETURNING_DEFAULT, -1, false, &names, &columns);
	forboth(name, names, column, columns)
		guarded->targetList = lappend(guarded->targetList, makeTargetEntry(lfirst(column), list_length(guarded->targetList) + 1, strVal(lfirst(name)), false));
	return guarded;
}

static void
act_on_the_row_found(OnConflictExpr *folded, Expr *action, ConflictTarget *met, Query *layer_write)
{
	if (met->is_the_key)
		castNode(CaseExpr, folded->onConflictWhere)->defresult = action;
	keep_arms_of(folded, met->is_the_key ? NIL : met->other_indexes, layer_write, action);
}

static void
keep_arms_of(OnConflictExpr *folded, List *indexes, Query *layer_write, Expr *action)
{
	CaseExpr   *applies = castNode(CaseExpr, folded->onConflictWhere);
	List	   *kept = list_make1(linitial(applies->args));
	const char *copy_name;

	for (int nth = 1; nth < list_length(applies->args); nth++)
	{
		CaseWhen   *arm = list_nth_node(CaseWhen, applies->args, nth);

		if (!list_member_oid(indexes, index_of_the_check(layer_write, TEMPLATE_CHECKS_AHEAD_OF_VALUES + nth - 1, &copy_name)))
			continue;
		arm->result = copyObject(action);
		kept = lappend(kept, arm);
	}
	applies->args = kept;
}

static void
ask_about_hidden_rows(Query *write, ConflictTarget *met)
{
	OnConflictExpr *folded = write->onConflict;
	Index		target_index = write->resultRelation;
	Oid			layer_oid = rt_fetch(target_index, write->rtable)->relid;
	List	   *arms = castNode(CaseExpr, folded->onConflictWhere)->args;
	int			nth_check = FIRST_CHECK;

	foreach_node(WithCheckOption, check, write->withCheckOptions)
	{
		if (check->polname != NULL && strcmp(check->polname, KEY_IS_FREE_NAME) == 0)
		{
			CaseWhen   *when_inherited = linitial_node(CaseWhen, castNode(CaseExpr, check->qual)->args);

			when_inherited->expr = first_known(rowbranch_ask_whether_the_key_is_in_the_way(layer_oid, target_index, met->is_the_key), when_inherited->expr);
		}
		if (check->kind == WCO_RLS_CONFLICT_CHECK)
			check->qual = (Node *) first_known(rowbranch_ask_whether_the_policies_let_it_pass(layer_oid, target_index, nth_check++), (Expr *) check->qual);
	}
	for (int nth = 1; nth < list_length(arms); nth++)
		list_nth_node(CaseWhen, arms, nth)->expr = (Expr *) makeBoolConst(true, false);
}

static Expr *
first_known(Expr *answer, Expr *otherwise)
{
	CoalesceExpr *known = makeNode(CoalesceExpr);

	known->coalescetype = BOOLOID;
	known->args = list_make2(answer, otherwise);
	known->location = -1;
	return (Expr *) known;
}

static char *
mark_of_the_insert(OnConflictExpr *stated, ConflictTarget *met, Query *layer_write)
{
	StringInfoData mark;

	initStringInfo(&mark);
	appendStringInfoString(&mark, stated != NULL && stated->action == ONCONFLICT_UPDATE ? UPSERT_MARK : STATED_MARK);
	appendStringInfoString(&mark, stated == NULL || stated->action == ONCONFLICT_NOTHING ? ROWS_THAT_MEET : " ");
	if (stated == NULL)
		return mark.data;
	appendStringInfo(&mark, " %u", primary_key_index_of(layer_written_by(layer_write)));
	foreach_oid(copy_oid, copies_of_the_target(met, layer_write))
		appendStringInfo(&mark, " %u", copy_oid);
	return mark.data;
}

static Oid
primary_key_index_of(Oid table_oid)
{
	Relation	table = table_open(table_oid, AccessShareLock);
	Oid			key_index = RelationGetPrimaryKeyIndex(table, false);

	table_close(table, NoLock);
	return key_index;
}

static AttrMap *
layer_attnos_of(int table_columns)
{
	AttrMap    *layer_attnos = make_attrmap(table_columns);

	for (int column = 0; column < table_columns; column++)
		layer_attnos->attnums[column] = column + 1 + LAYER_FIXED_COLUMNS;
	return layer_attnos;
}

static Expr *
choose_by_tombstone(Var *tombstone_flag, Expr *of_a_tombstone, Expr *of_a_row)
{
	CaseExpr   *chosen = makeNode(CaseExpr);
	CaseWhen   *when_tombstone = makeNode(CaseWhen);

	when_tombstone->expr = (Expr *) tombstone_flag;
	when_tombstone->result = of_a_tombstone;
	when_tombstone->location = -1;
	chosen->casetype = exprType((Node *) of_a_row);
	chosen->casecollid = exprCollation((Node *) of_a_row);
	chosen->args = list_make1(when_tombstone);
	chosen->defresult = of_a_row;
	chosen->location = -1;
	return (Expr *) chosen;
}

static Var *
tombstone_flag_of(Index target_index, Index sublevels_up, VarReturningType side)
{
	Var		   *tombstone_flag = makeVar(target_index, LAYER_DEAD_ATTNO, BOOLOID, -1, InvalidOid, sublevels_up);

	tombstone_flag->varreturningtype = side;
	return tombstone_flag;
}

static void
keep_to_own_rows(Query *write, Query *layer_write)
{
	Node	   *own_rows = (Node *) lsecond_node(TargetEntry, layer_write->returningList)->expr;

	ChangeVarNodes(own_rows, layer_write->resultRelation, write->resultRelation, 0);
	put_own_rows_first(rt_fetch(write->resultRelation, write->rtable), own_rows);
}

static void
put_own_rows_first(RangeTblEntry *target, Node *own_rows)
{
	target->securityQuals = lcons(copyObject(own_rows), target->securityQuals);
}

static void
hold_unique_values(Query *write, Query *layer_write, RouteContext *context)
{
	for (int nth = TEMPLATE_CHECKS_AHEAD_OF_VALUES; nth < list_length(layer_write->returningList); nth++)
	{
		TargetEntry *carried = list_nth_node(TargetEntry, layer_write->returningList, nth);
		CaseWhen   *when_held = linitial_node(CaseWhen, castNode(CaseExpr, carried->expr)->args);
		WithCheckOption *value_is_free;

		if (!writes_column_of(write, (Oid) strtoul(carried->resname, NULL, 10)))
			continue;
		context->routed_reads = lappend(context->routed_reads, castNode(SubLink, when_held->expr)->subselect);
		if (layer_write->resultRelation != write->resultRelation)
			ChangeVarNodes((Node *) carried->expr, layer_write->resultRelation, write->resultRelation, 0);
		value_is_free = makeNode(WithCheckOption);
		value_is_free->kind = WCO_VIEW_CHECK;
		value_is_free->relname = get_rel_name(rt_fetch(write->resultRelation, write->rtable)->relid);
		value_is_free->polname = pstrdup(VALUE_IS_FREE_NAME);
		value_is_free->qual = (Node *) carried->expr;
		write->withCheckOptions = lappend(write->withCheckOptions, value_is_free);
		write->hasSubLinks = true;
	}
}

static bool
writes_column_of(Query *write, Oid index_oid)
{
	if (write->commandType == CMD_UPDATE)
		return assigns_column_of(write->targetList, index_oid);
	if (write->commandType == CMD_INSERT || has_action(write, CMD_INSERT))
		return true;
	foreach_node(MergeAction, action, write->mergeActionList)
	{
		if (action->commandType == CMD_UPDATE && assigns_column_of(action->targetList, index_oid))
			return true;
	}
	return false;
}

static bool
assigns_column_of(List *assignments, Oid index_oid)
{
	Relation	held_by = index_open(index_oid, AccessShareLock);
	Bitmapset  *read_attnos = NULL;
	bool		assigns = rowbranch_trigger_may_assign(held_by->rd_index->indrelid);
	ListCell   *cell;

	for (int place = 0; place < held_by->rd_index->indnkeyatts; place++)
		if (held_by->rd_index->indkey.values[place] != 0)
			read_attnos = bms_add_member(read_attnos, held_by->rd_index->indkey.values[place] - FirstLowInvalidHeapAttributeNumber);
	pull_varattnos((Node *) RelationGetIndexExpressions(held_by), 1, &read_attnos);
	pull_varattnos((Node *) RelationGetIndexPredicate(held_by), 1, &read_attnos);
	for (int member = -1; (member = bms_next_member(read_attnos, member)) >= 0;)
	{
		AttrNumber	attno = member + FirstLowInvalidHeapAttributeNumber;

		if (attno > 0 && get_attgenerated(held_by->rd_index->indrelid, attno) != '\0')
			assigns = true;
	}
	index_close(held_by, AccessShareLock);
	foreach(cell, assignments)
	{
		TargetEntry *assignment = lfirst_node(TargetEntry, cell);

		if (!assignment->resjunk &&
			bms_is_member(assignment->resno - LAYER_FIXED_COLUMNS - FirstLowInvalidHeapAttributeNumber, read_attnos))
			assigns = true;
	}
	return assigns;
}

static void
mark_dead_instead_of_delete(Query *write)
{
	write->commandType = CMD_UPDATE;
	write->targetList = list_make1(makeTargetEntry((Expr *) makeBoolConst(true, false), LAYER_DEAD_ATTNO, "rb_dead", false));
}

static void
mark_target(Query *write, const char *mark)
{
	RangeTblEntry *target = rt_fetch(write->resultRelation, write->rtable);

	target->eref = makeAlias(mark, target->eref->colnames);
}

static void
return_null_for(Query *write, VarReturningType absent_side, bool only_of_a_tombstone)
{
	AbsentSide	context = {.side = absent_side,.target_index = write->resultRelation,.sublevels_up = 0,
	.only_of_a_tombstone = only_of_a_tombstone};

	write->returningList = (List *) absent_side_mutator((Node *) write->returningList, &context);
}

static Node *
absent_side_mutator(Node *node, void *context_pointer)
{
	AbsentSide *context = context_pointer;
	bool		is_of_the_side = false;

	if (node == NULL)
		return NULL;
	if (IsA(node, Var))
	{
		Var		   *var = (Var *) node;

		if (var->varlevelsup != context->sublevels_up || var->varno != context->target_index || var->varreturningtype != context->side)
			return node;
		is_of_the_side = true;
	}
	if (IsA(node, ReturningExpr))
	{
		ReturningExpr *wrapped = (ReturningExpr *) node;

		is_of_the_side = wrapped->retlevelsup == context->sublevels_up && wrapped->retold == (context->side == VAR_RETURNING_OLD);
	}
	if (is_of_the_side)
	{
		Expr	   *absent = (Expr *) makeNullConst(exprType(node), exprTypmod(node), exprCollation(node));

		if (!context->only_of_a_tombstone)
			return (Node *) absent;
		return (Node *) choose_by_tombstone(tombstone_flag_of(context->target_index, context->sublevels_up, context->side),
											absent, (Expr *) node);
	}
	if (IsA(node, Query))
	{
		Query	   *subquery;

		context->sublevels_up++;
		subquery = query_tree_mutator((Query *) node, absent_side_mutator, context, 0);
		context->sublevels_up--;
		return (Node *) subquery;
	}
	return expression_tree_mutator(node, absent_side_mutator, context);
}

static Query *
given_rows_of(Query *insert)
{
	ListCell   *cell;

	foreach(cell, insert->rtable)
	{
		RangeTblEntry *reference = lfirst_node(RangeTblEntry, cell);

		if (reference->rtekind == RTE_SUBQUERY)
			return reference->subquery;
	}
	elog(ERROR, "write template has no source query");
}

static bool
route_walker(Node *node, void *context_pointer)
{
	RouteContext *context = (RouteContext *) context_pointer;

	if (node == NULL)
		return false;
	if (IsA(node, Query))
	{
		Query	   *query = (Query *) node;
		ListCell   *cell;
		int			range_table_index = 0;
		bool		stopped;

		if (list_member_ptr(context->routed_reads, query))
			return false;
		lock_rows_of_the_branch(query, context);
		foreach(cell, query->rtable)
		{
			range_table_index++;
			if (is_read_of_enabled_table(query, range_table_index, context))
				route_reference(query, lfirst_node(RangeTblEntry, cell), context);
		}
		context->depth++;
		if (tells_rows_without_a_match(query))
			keep_unions_of_the_user_apart(query);
		stopped = query_tree_walker(query, route_walker, context, 0);
		context->depth--;
		return stopped;
	}
	return expression_tree_walker(node, route_walker, context);
}

static bool
tells_rows_without_a_match(Query *write)
{
	foreach_node(MergeAction, action, write->mergeActionList)
	{
		if (action->matchKind == MERGE_WHEN_NOT_MATCHED_BY_TARGET)
			return true;
	}
	foreach_node(CommonTableExpr, given, write->cteList)
	{
		if (tells_rows_without_a_match(castNode(Query, given->ctequery)))
			return true;
	}
	return false;
}

static void
keep_unions_of_the_user_apart(Query *write)
{
	foreach_node(RangeTblEntry, source, write->rtable)
	{
		if (source->rtekind == RTE_SUBQUERY && source->relkind != RELKIND_RELATION)
			keep_apart_if_it_unites_rows_of_the_branch(source->subquery);
	}
	foreach_node(CommonTableExpr, given, write->cteList)
	{
		if (!given->cterecursive)
			keep_apart_if_it_unites_rows_of_the_branch(castNode(Query, given->ctequery));
	}
}

static void
keep_apart_if_it_unites_rows_of_the_branch(Query *rows)
{
	if (rows->commandType == CMD_SELECT && rows->limitOffset == NULL && unites_rows_of_the_branch(rows))
		rows->limitOffset = (Node *) makeConst(INT8OID, -1, InvalidOid, sizeof(int64), Int64GetDatum(0), false, FLOAT8PASSBYVAL);
}

static bool
unites_rows_of_the_branch(Query *rows)
{
	if (rows->setOperations != NULL)
		return branch_read_walker((Node *) rows, NULL);
	foreach_node(RangeTblEntry, source, rows->rtable)
	{
		if (source->rtekind == RTE_SUBQUERY && source->relkind != RELKIND_RELATION && unites_rows_of_the_branch(source->subquery))
			return true;
	}
	foreach_node(CommonTableExpr, given, rows->cteList)
	{
		if (unites_rows_of_the_branch(castNode(Query, given->ctequery)))
			return true;
	}
	return false;
}

static bool
branch_read_walker(Node *node, void *context)
{
	if (node == NULL)
		return false;
	if (IsA(node, RangeTblEntry))
	{
		RangeTblEntry *source = (RangeTblEntry *) node;

		return source->rtekind == RTE_CTE || (source->rtekind == RTE_SUBQUERY && source->relkind == RELKIND_RELATION) ||
			(source->rtekind == RTE_RELATION && rowbranch_is_enabled_table(source->relid));
	}
	if (IsA(node, Query))
		return query_tree_walker((Query *) node, branch_read_walker, context, QTW_EXAMINE_RTES_BEFORE);
	return expression_tree_walker(node, branch_read_walker, context);
}

static bool
is_read_of_enabled_table(Query *query, Index range_table_index, RouteContext *context)
{
	RangeTblEntry *reference = rt_fetch(range_table_index, query->rtable);

	if (reference->rtekind != RTE_RELATION || reference->relkind != RELKIND_RELATION ||
		range_table_index == query->resultRelation || !rowbranch_is_enabled_table(reference->relid) ||
		is_marked(reference, GIVER_ARM_MARK) || list_member_ptr(context->permission_holders, reference))
		return false;
	refuse_a_system_column(query, range_table_index);
	if (reference->tablesample != NULL)
		ereport(ERROR,
				(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
				 errmsg("TABLESAMPLE of \"%s\" is not supported on a branch", get_rel_name(reference->relid))));
	return true;
}

static void
lock_rows_of_the_branch(Query *query, RouteContext *context)
{
	Query	   *statement = context->statement;
	List	   *locked_indexes = NIL;
	ListCell   *cell;
	Oid			branch_lock;
	bool		reach_can_be_read;

	foreach(cell, query->rowMarks)
	{
		Index		locked_index = lfirst_node(RowMarkClause, cell)->rti;

		if (is_read_of_enabled_table(query, locked_index, context))
			locked_indexes = lappend_int(locked_indexes, locked_index);
	}
	if (locked_indexes == NIL)
		return;
	CheckSelectLocking(query, linitial_node(RowMarkClause, query->rowMarks)->strength);
	branch_lock = lock_branch_for_write(RowExclusiveLock);
	if (OidIsValid(branch_lock))
		statement->rtable = lappend(statement->rtable, branch_lock_holder_of(branch_lock, RowExclusiveLock));
	reach_can_be_read = !reaches_what_a_claim_cannot_read(query, statement, context->depth);
	if (context->depth == 0 && !rowbranch_read_sources_once(query, NIL))
		reach_can_be_read = false;
	foreach(cell, locked_indexes)
	{
		Query	   *claim = claim_ahead_of_lock(query, lfirst_int(cell), reach_can_be_read, context);

		context->lock_claims = lappend(context->lock_claims, claim);
	}
	foreach(cell, locked_indexes)
		number_columns_as_in_the_layer(query, lfirst_int(cell));
	foreach(cell, locked_indexes)
		lock_the_layer_instead(query, lfirst_int(cell), context);
}

static bool
reaches_what_a_claim_cannot_read(Query *query, Query *statement, int depth)
{
	Query	   *reach = reach_of(query);

	for (int above = 1; above <= depth; above++)
	{
		if (contain_vars_of_level((Node *) reach, above))
			return true;
	}
	if (merge_support_walker((Node *) reach, NULL))
		return true;
	return (depth > 0 || statement->hasModifyingCTE) &&
		query_tree_walker(reach, rowbranch_with_query_walker, NULL, QTW_EXAMINE_RTES_BEFORE);
}

static bool
merge_support_walker(Node *node, void *context)
{
	if (node == NULL)
		return false;
	if (IsA(node, MergeSupportFunc))
		return true;
	if (IsA(node, Query))
		return query_tree_walker((Query *) node, merge_support_walker, context, 0);
	return expression_tree_walker(node, merge_support_walker, context);
}

bool
rowbranch_with_query_walker(Node *node, void *context)
{
	if (node == NULL)
		return false;
	if (IsA(node, RangeTblEntry))
		return ((RangeTblEntry *) node)->rtekind == RTE_CTE;
	if (IsA(node, Query))
		return query_tree_walker((Query *) node, rowbranch_with_query_walker, context, QTW_EXAMINE_RTES_BEFORE);
	return expression_tree_walker(node, rowbranch_with_query_walker, context);
}

static Query *
claim_ahead_of_lock(Query *query, Index locked_index, bool reach_can_be_read, RouteContext *context)
{
	Relation	table = table_open(rt_fetch(locked_index, query->rtable)->relid, NoLock);
	RowMarkClause *row_mark = get_parse_rowmark(query, locked_index);
	bool		locks_every_row = row_mark->strength >= LCS_FORNOKEYUPDATE && row_mark->waitPolicy == LockWaitBlock &&
		query->limitCount == NULL && query->limitOffset == NULL && !is_marked(rt_fetch(locked_index, query->rtable), ONLY_INHERITED_MARK);
	Query	   *as_write = makeNode(Query);
	CommonTableExpr *with_query;
	Query	   *claim;

	*as_write = *query;
	as_write->resultRelation = locked_index;
	with_query = claim_of(as_write, table, reach_can_be_read, locks_every_row, context);
	claim = castNode(Query, with_query->ctequery);
	rt_fetch(claim->resultRelation, claim->rtable)->eref->aliasname = pstrdup(LOCK_CLAIM_MARK);
	context->statement->cteList = lappend(context->statement->cteList, with_query);
	if (context->depth > 0)
		context->claims_ahead_of_with_queries = lcons(with_query, context->claims_ahead_of_with_queries);
	else
		context->claims_behind_with_queries = lcons(with_query, context->claims_behind_with_queries);
	table_close(table, NoLock);
	return claim;
}

static void
number_columns_as_in_the_layer(Query *query, Index locked_index)
{
	Oid			table_oid = rt_fetch(locked_index, query->rtable)->relid;
	Oid			layer_oid = layer_written_by(template_of(table_oid, LAYER_WRITE));
	bool		found_whole_row;
	Query	   *numbered;

	refuse_columns_changed_after_enable(table_oid, layer_oid);
	numbered = (Query *) map_variable_attnos((Node *) query, locked_index, 0, layer_attnos_of(column_count_of(table_oid)),
											 get_rel_type_id(layer_oid), &found_whole_row);
	query->targetList = numbered->targetList;
	query->jointree = numbered->jointree;
	query->rtable = numbered->rtable;
}

static void
lock_the_layer_instead(Query *query, Index locked_index, RouteContext *context)
{
	RangeTblEntry *locked = rt_fetch(locked_index, query->rtable);
	Relation	table = table_open(locked->relid, NoLock);
	Query	   *layer_write = template_of(locked->relid, LAYER_WRITE);
	Oid			layer_oid = layer_written_by(layer_write);
	Node	   *is_own_row = (Node *) lsecond_node(TargetEntry, layer_write->returningList)->expr;
	RangeTblEntry *holder = permission_holder_of(locked->relid, locked->perminfoindex);

	query->rteperminfos = lappend(query->rteperminfos,
								  layer_permission_of(layer_oid, getRTEPermissionInfo(query->rteperminfos, locked)));
	holder->eref->colnames = names_for_errors(table, layer_oid, layer_write);
	context->permission_holders = lappend(context->permission_holders, holder);
	query->rtable = lappend(query->rtable, holder);
	LockRelationOid(layer_oid, locked->rellockmode);
	locked->relid = layer_oid;
	locked->inh = false;
	locked->perminfoindex = list_length(query->rteperminfos);
	ChangeVarNodes(is_own_row, layer_write->resultRelation, locked_index, 0);
	if (is_marked(locked, ONLY_INHERITED_MARK))
		is_own_row = makeBoolConst(false, false);
	locked->securityQuals = lcons(is_own_row, locked->securityQuals);
	table_close(table, NoLock);
}

static void
route_reference(Query *query, RangeTblEntry *reference, RouteContext *context)
{
	Query	   *read = template_of(reference->relid, BRANCH_READ);

	if (list_length(read->targetList) != column_count_of(reference->relid))
		ereport(ERROR,
				(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
				 errmsg("the columns of \"%s\" changed after rowbranch.enable()", get_rel_name(reference->relid))));
	if (reference->perminfoindex != 0)
	{
		RangeTblEntry *holder = permission_holder_of(reference->relid, reference->perminfoindex);

		context->permission_holders = lappend(context->permission_holders, holder);
		query->rtable = lappend(query->rtable, holder);
	}
	reference->rtekind = RTE_SUBQUERY;
	reference->subquery = read;
	reference->perminfoindex = 0;
	reference->inh = false;
	reference->security_barrier = false;
	put_conditions_of_the_branch_first(reference);
	context->routed_reads = lappend(context->routed_reads, read);
}

static Query *
template_of(Oid table_oid, TemplateKind kind)
{
	bool		is_cacheable = strlen(session_branch) < NAMEDATALEN && !IsInParallelMode();
	uint64		generation_before;
	int64		built_for_pin;
	TemplateKey key;
	Query	   *read;

	if (!cache_callbacks_registered)
	{
		CacheRegisterRelcacheCallback(forget_on_relation_change, (Datum) 0);
		RegisterXactCallback(forget_at_transaction_end, NULL);
		RegisterSubXactCallback(forget_on_subtransaction_abort, NULL);
		cache_callbacks_registered = true;
	}
	if (is_cacheable)
	{
		memset(&key, 0, sizeof(key));
		key.table_oid = table_oid;
		key.kind = kind;
		strlcpy(key.branch, session_branch, NAMEDATALEN);
		if (cached_reads != NULL)
		{
			CachedTemplate *cached = hash_search(cached_reads, &key, HASH_FIND, NULL);

			if (cached != NULL)
			{
				generation_before = cached_reads_generation;
				read = copyObject(cached->query);
				query_tree_walker(read, lock_relations_walker, NULL, QTW_EXAMINE_RTES_BEFORE);
				if (generation_before == cached_reads_generation)
					return read;
			}
		}
	}
	for (;;)
	{
		generation_before = cached_reads_generation;
		read = build_template(table_oid, kind, &built_for_pin);
		if (generation_before == cached_reads_generation || is_pin_of_the_branch_now(built_for_pin))
			break;
	}
	if (is_cacheable && generation_before == cached_reads_generation)
		remember_read(&key, read);
	return read;
}

static bool
is_pin_of_the_branch_now(int64 pin)
{
	bool		is_current;

	PushActiveSnapshot(snapshot_of_the_branch_list());
	is_current = snapshot_shows_pin(GetActiveSnapshot(), pin);
	PopActiveSnapshot();
	return is_current;
}

static bool
lock_relations_walker(Node *node, void *context)
{
	if (node == NULL)
		return false;
	if (IsA(node, RangeTblEntry))
	{
		RangeTblEntry *reference = (RangeTblEntry *) node;

		if (reference->rtekind == RTE_RELATION)
			LockRelationOid(reference->relid, reference->rellockmode);
		return false;
	}
	if (IsA(node, Query))
		return query_tree_walker((Query *) node, lock_relations_walker, context, QTW_EXAMINE_RTES_BEFORE);
	return expression_tree_walker(node, lock_relations_walker, context);
}

static void
remember_read(TemplateKey *key, Query *read)
{
	MemoryContext caller_context;
	Query	   *kept_read;
	CachedTemplate *cached;

	if (cached_reads_context == NULL)
		cached_reads_context = AllocSetContextCreate(TopMemoryContext, "pg_rowbranch branch reads", ALLOCSET_DEFAULT_SIZES);
	if (cached_reads == NULL)
	{
		HASHCTL		control;

		control.keysize = sizeof(TemplateKey);
		control.entrysize = sizeof(CachedTemplate);
		control.hcxt = cached_reads_context;
		cached_reads = hash_create("pg_rowbranch branch reads", 32, &control, HASH_ELEM | HASH_BLOBS | HASH_CONTEXT);
	}
	caller_context = MemoryContextSwitchTo(cached_reads_context);
	kept_read = copyObject(read);
	MemoryContextSwitchTo(caller_context);
	cached = hash_search(cached_reads, key, HASH_ENTER, NULL);
	cached->query = kept_read;
}

static void
forget_cached_reads(void)
{
	cached_reads_generation++;
	cached_reads = NULL;
	if (cached_reads_context != NULL)
		MemoryContextReset(cached_reads_context);
}

static void
forget_on_relation_change(Datum arg, Oid relation_oid)
{
	forget_cached_reads();
}

static void
forget_at_transaction_end(XactEvent event, void *arg)
{
	bool		is_undone = event == XACT_EVENT_ABORT || event == XACT_EVENT_PARALLEL_ABORT || event == XACT_EVENT_PREPARE;
	bool		is_ended = is_undone || event == XACT_EVENT_COMMIT || event == XACT_EVENT_PARALLEL_COMMIT;

	if (is_undone && rowbranch_pins_taken_by_this_session() != pins_taken_before_this_transaction)
		forget_an_undone_branch();
	if (is_ended)
	{
		pins_taken_before_this_transaction = rowbranch_pins_taken_by_this_session();
		forget_moves_from(0);
	}
}

static void
forget_on_subtransaction_abort(SubXactEvent event, SubTransactionId subtransaction, SubTransactionId parent, void *arg)
{
	if (event == SUBXACT_EVENT_ABORT_SUB && rowbranch_pins_taken_by_this_session() != pins_taken_before_this_transaction)
		forget_an_undone_branch();
	if (event == SUBXACT_EVENT_ABORT_SUB)
		forget_moves_from(GetCurrentTransactionNestLevel());
}

static void
forget_an_undone_branch(void)
{
	forget_cached_reads();
	ResetPlanCache();
}

static Query *
build_template(Oid table_oid, TemplateKind kind, int64 *built_for_pin)
{
	Oid			argument_types[2] = {REGCLASSOID, TEXTOID};
	Datum		branch = CStringGetTextDatum(session_branch);
	int			settings_level = NewGUCNestLevel();
	Oid			caller;
	int			caller_security_context;
	Oid			template_sql;
	Oid			pin_sql;
	char	   *template_text;
	List	   *rewritten;

	GetUserIdAndSecContext(&caller, &caller_security_context);
	SetUserIdAndSecContext(rowbranch_owner_of_the_extension_schema(), caller_security_context | SECURITY_LOCAL_USERID_CHANGE);
	template_sql = LookupFuncName(list_make2(makeString("rowbranch"), makeString((char *) template_functions[kind])),
								  2, argument_types, false);
	pin_sql = LookupFuncName(list_make2(makeString("rowbranch"), makeString("branch_pin")), 1, &argument_types[1], false);
	PushActiveSnapshot(snapshot_of_the_branch_list());
	(void) set_config_option("search_path", "pg_catalog, pg_temp", PGC_USERSET, PGC_S_SESSION, GUC_ACTION_SAVE, true, 0, false);
	rowbranch_read_catalogs_by_their_indexes();
	template_text = TextDatumGetCString(OidFunctionCall2(template_sql, ObjectIdGetDatum(table_oid), branch));
	*built_for_pin = DatumGetInt64(OidFunctionCall1(pin_sql, branch));
	rewritten = pg_analyze_and_rewrite_fixedparams(linitial_node(RawStmt, pg_parse_query(template_text)),
												   template_text, NULL, 0, NULL);
	(void) own_text_walker(linitial(rewritten), built_for_pin);
	AtEOXact_GUC(true, settings_level);
	PopActiveSnapshot();
	SetUserIdAndSecContext(caller, caller_security_context);
	(void) open_unions_walker(linitial(rewritten), NULL);
	return linitial_node(Query, rewritten);
}

void
rowbranch_read_catalogs_by_their_indexes(void)
{
	(void) set_config_option("enable_indexscan", "on", PGC_USERSET, PGC_S_SESSION, GUC_ACTION_SAVE, true, 0, false);
}

Oid
rowbranch_owner_of_the_extension_schema(void)
{
	HeapTuple	schema_tuple = SearchSysCache1(NAMESPACEOID, ObjectIdGetDatum(get_namespace_oid("rowbranch", false)));
	Oid			owner = ((Form_pg_namespace) GETSTRUCT(schema_tuple))->nspowner;

	ReleaseSysCache(schema_tuple);
	return owner;
}

void
rowbranch_only_the_extension_body(const char *function_name)
{
	if (GetUserId() != rowbranch_owner_of_the_extension_schema() && !superuser())
		ereport(ERROR,
				(errcode(ERRCODE_INSUFFICIENT_PRIVILEGE),
				 errmsg("rowbranch.%s() runs only as part of a call of the extension", function_name)));
}

static Snapshot
snapshot_of_the_branch_list(void)
{
	if (!IsInParallelMode())
		return GetLatestSnapshot();
	return ActiveSnapshotSet() ? GetActiveSnapshot() : GetTransactionSnapshot();
}

static bool
own_text_walker(Node *node, void *context)
{
	if (node == NULL)
		return false;
	if (IsA(node, RangeTblEntry))
	{
		RangeTblEntry *reference = (RangeTblEntry *) node;

		reference->securityQuals = NIL;
		if (reference->rtekind == RTE_RELATION && is_marked(reference, MAIN_ARM_ALIAS))
			reference->eref->aliasname = psprintf("%s" INT64_FORMAT, MAIN_ARM_MARK, *(int64 *) context);
		else if (reference->rtekind == RTE_RELATION && is_marked(reference, CLAIM_ALIAS))
			reference->eref->aliasname = pstrdup(CLAIM_MARK);
		return false;
	}
	if (IsA(node, Query))
	{
		Query	   *text = (Query *) node;
		ListCell   *cell;

		text->hasRowSecurity = false;
		give_the_read_its_function(text);
		foreach(cell, text->rteperminfos)
		{
			RTEPermissionInfo *permission = lfirst_node(RTEPermissionInfo, cell);

			permission->checkAsUser = rowbranch_owner_of_relation(permission->relid);
		}
		return query_tree_walker(text, own_text_walker, context, QTW_EXAMINE_RTES_BEFORE);
	}
	let_read_what_is_stored(node);
	return expression_tree_walker(node, own_text_walker, context);
}

Oid
rowbranch_owner_of_relation(Oid relation_oid)
{
	HeapTuple	class_tuple = SearchSysCache1(RELOID, ObjectIdGetDatum(relation_oid));
	Oid			owner;

	if (!HeapTupleIsValid(class_tuple))
		elog(ERROR, "cache lookup failed for relation %u", relation_oid);
	owner = ((Form_pg_class) GETSTRUCT(class_tuple))->relowner;
	ReleaseSysCache(class_tuple);
	return owner;
}

static void
refuse_a_system_column(Query *query, Index range_table_index)
{
	Oid			table_oid = rt_fetch(range_table_index, query->rtable)->relid;
	AttrNumber	named = system_column_named(query, range_table_index);

	if (named != InvalidAttrNumber)
		ereport(ERROR,
				(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
				 errmsg("system column \"%s\" of \"%s\" cannot be read on a branch", get_attname(table_oid, named, false), get_rel_name(table_oid))));
}

static AttrNumber
system_column_named(Query *query, Index range_table_index)
{
	SystemColumnSearch search = {.range_table_index = range_table_index};

	query_tree_walker(query, system_column_walker, &search, 0);
	return search.found;
}

static bool
system_column_walker(Node *node, void *context_pointer)
{
	SystemColumnSearch *search = context_pointer;

	if (node == NULL)
		return false;
	if (IsA(node, Var))
	{
		Var		   *var = (Var *) node;

		if (var->varlevelsup != search->sublevels_up || var->varno != search->range_table_index || var->varattno >= 0)
			return false;
		search->found = var->varattno;
		return true;
	}
	if (IsA(node, Query))
	{
		bool		found;

		search->sublevels_up++;
		found = query_tree_walker((Query *) node, system_column_walker, search, 0);
		search->sublevels_up--;
		return found;
	}
	return expression_tree_walker(node, system_column_walker, search);
}

static bool
keeps_sql_function_whole(Oid function_oid)
{
	HeapTuple	function_tuple;
	bool		may_read_a_table;

	if (previous_needs_fmgr_hook && previous_needs_fmgr_hook(function_oid))
		return true;
	if (!is_on_branch())
		return false;
	function_tuple = SearchSysCache1(PROCOID, ObjectIdGetDatum(function_oid));
	if (!HeapTupleIsValid(function_tuple))
		return false;
	may_read_a_table = ((Form_pg_proc) GETSTRUCT(function_tuple))->prolang == SQLlanguageId &&
		((Form_pg_proc) GETSTRUCT(function_tuple))->proretset;
	ReleaseSysCache(function_tuple);
	return may_read_a_table;
}

static void
refuse_what_is_not_routed(QueryDesc *query_desc, int eflags)
{
	bool		only_reads = query_desc->operation == CMD_SELECT && !query_desc->plannedstmt->hasModifyingCTE;
	bool		claims_as_it_starts = only_reads && rowbranch_relations_written_by(query_desc->plannedstmt) != NIL && (eflags & EXEC_FLAG_EXPLAIN_ONLY) == 0;
	bool		is_asked_as_of_now = rowbranch_follows_what_is_there_now && IsolationUsesXactSnapshot() && !IsInParallelMode();
	RowbranchKeyStatement starting = is_started_by_a_key(query_desc, eflags) ? rowbranch_kind_of_key_statement(query_desc->plannedstmt) : NO_KEY_STATEMENT;

	if (moves_under_way != NIL)
		refuse_rows_of_branches_under_a_move(query_desc->plannedstmt);
	refuse_snapshot_older_than_the_rows(query_desc);
	if (is_on_main_for_a_statement && (eflags & EXEC_FLAG_EXPLAIN_ONLY) == 0)
		refuse_writes_on_main_for_a_statement(query_desc->plannedstmt);
	if (rowbranch_rewrite.watch != NULL && (eflags & EXEC_FLAG_EXPLAIN_ONLY) == 0 && !is_started_by_a_key(query_desc, eflags))
		refuse_writes_of_a_branch_inside_a_rewrite(query_desc->plannedstmt);
	if (!claims_as_it_starts && (eflags & EXEC_FLAG_EXPLAIN_ONLY) == 0)
		refuse_writes_of_a_branch_given(query_desc->plannedstmt);
	if (is_on_branch() && !is_key_statement_of_postgres(query_desc, eflags))
	{
		PlannedStmt *statement = query_desc->plannedstmt;
		List	   *written = rowbranch_relations_written_by(statement);
		ListCell   *cell;
		int			range_table_index = 0;
		int64		planned_pin;
		int64		shown_pin = 0;
		int64		listed_pin;
		int32		listed_layer;
		bool		is_tag;

		foreach(cell, statement->rtable)
		{
			RangeTblEntry *reference = lfirst_node(RangeTblEntry, cell);

			range_table_index++;
			if (reference->rtekind != RTE_RELATION || reference->relkind != RELKIND_RELATION ||
				!rowbranch_is_enabled_table(reference->relid))
				continue;
			if (is_marked(reference, PERMISSION_HOLDER_MARK) || is_marked(reference, GIVER_ARM_MARK))
				continue;
			if (list_member_int(written, range_table_index) && !IsParallelWorker() &&
				read_listed_branch(query_desc->snapshot, &listed_pin, &listed_layer, &is_tag) && is_tag)
				refuse_write_on_a_tag();
			if (list_member_int(written, range_table_index) || !is_table_arm(reference, &planned_pin))
				refuse_reference_left_on_main(reference, list_member_int(written, range_table_index));
			if (planned_pin != shown_pin && !IsParallelWorker() && !snapshot_shows_pin(query_desc->snapshot, planned_pin))
			{
				AcceptInvalidationMessages();
				ereport(ERROR,
						(errcode(ERRCODE_T_R_SERIALIZATION_FAILURE),
						 errmsg("could not serialize access to branch \"%s\" due to a concurrent create, merge or drop",
								session_branch)));
			}
			shown_pin = planned_pin;
		}
	}
	else if (is_on_branch() && query_desc->operation != CMD_SELECT)
	{
		refuse_reads_of_key_statement(query_desc->plannedstmt);
		note_writes_of_key_statement(query_desc->plannedstmt);
	}
	if (starting != NO_KEY_STATEMENT && !only_reads)
		rowbranch_ask_the_bindings_about_a_key_action(query_desc->plannedstmt, starting);
	if (claims_as_it_starts)
		AfterTriggerBeginQuery();
	if (is_asked_as_of_now)
	{
		UnregisterSnapshot(query_desc->snapshot);
		query_desc->snapshot = RegisterSnapshot(GetLatestSnapshot());
		PushActiveSnapshot(query_desc->snapshot);
	}
	rowbranch_note_start_of_a_key_statement(starting);
	PG_TRY();
	{
		if (previous_executor_start_hook)
			previous_executor_start_hook(query_desc, eflags);
		else
			standard_ExecutorStart(query_desc, eflags);
	}
	PG_FINALLY();
	{
		rowbranch_note_start_of_a_key_statement(NO_KEY_STATEMENT);
	}
	PG_END_TRY();
	if (is_asked_as_of_now)
		PopActiveSnapshot();
	if (is_of_a_merge(query_desc))
		rowbranch_silence_triggers(query_desc->estate);
	if (is_part_of_a_merge(query_desc))
		rowbranch_leave_rows_given_to_their_parents(query_desc->estate);
	if (claims_as_it_starts)
	{
		run_claims_of(query_desc);
		AfterTriggerEndQuery(query_desc->estate);
	}
}

static void
refuse_writes_on_main_for_a_statement(PlannedStmt *statement)
{
	foreach_int(written, rowbranch_relations_written_by(statement))
	{
		Oid			table_oid = rt_fetch(written, statement->rtable)->relid;

		if (rowbranch_is_enabled_table(table_oid))
			rowbranch_refuse_a_write_on_main_for_a_statement(table_oid);
	}
}

static void
refuse_writes_of_a_branch_inside_a_rewrite(PlannedStmt *statement)
{
	foreach_int(written, rowbranch_relations_written_by(statement))
	{
		Oid			relation_oid = rt_fetch(written, statement->rtable)->relid;

		if (rowbranch_is_layer(relation_oid))
			rowbranch_refuse_a_write_inside_a_rewrite(relation_oid);
	}
}

static void
refuse_writes_of_a_branch_given(PlannedStmt *statement)
{
	ListCell   *cell;

	foreach(cell, rowbranch_relations_written_by(statement))
	{
		Oid			written_oid = rt_fetch(lfirst_int(cell), statement->rtable)->relid;

		if (is_on_branch() && rowbranch_is_layer(written_oid))
			rowbranch_refuse_write_of_a_branch_given(session_branch);
		else if (rowbranch_is_enabled_table(written_oid))
			rowbranch_refuse_write_of_a_branch_given(NULL);
	}
}

static void
refuse_snapshot_older_than_the_rows(QueryDesc *query_desc)
{
	Oid			storage_schema = get_namespace_oid("rowbranch_storage", true);
	ListCell   *cell;

	if (IsParallelWorker() || !OidIsValid(storage_schema) || query_desc->snapshot == InvalidSnapshot || !IsMVCCSnapshot(query_desc->snapshot))
		return;
	foreach(cell, query_desc->plannedstmt->rtable)
	{
		RangeTblEntry *reference = lfirst_node(RangeTblEntry, cell);
		char	   *relation_name;
		Oid			table_oid;

		if (reference->rtekind != RTE_RELATION || reference->relkind != RELKIND_RELATION ||
			get_rel_namespace(reference->relid) != storage_schema)
			continue;
		relation_name = get_rel_name(reference->relid);
		if (relation_name == NULL || strncmp(relation_name, "hist_", strlen("hist_")) != 0)
			continue;
		table_oid = atooid(relation_name + strlen("hist_"));
		rowbranch_refuse_snapshot_older_than_the_mark(query_desc->snapshot, table_oid);
	}
}

static void
note_writes_of_key_statement(PlannedStmt *key_statement)
{
	ListCell   *cell;

	foreach(cell, rowbranch_relations_written_by(key_statement))
	{
		if (rowbranch_is_enabled_table(rt_fetch(lfirst_int(cell), key_statement->rtable)->relid))
			rowbranch_note_key_statement_of_the_table();
	}
}

static void
refuse_reads_of_key_statement(PlannedStmt *key_statement)
{
	ListCell   *cell;
	int			range_table_index = 0;

	foreach(cell, key_statement->rtable)
	{
		RangeTblEntry *reference = lfirst_node(RangeTblEntry, cell);

		range_table_index++;
		if (reference->rtekind == RTE_RELATION && rowbranch_is_enabled_table(reference->relid) &&
			!list_member_int(rowbranch_relations_written_by(key_statement), range_table_index))
			refuse_reference_left_on_main(reference, false);
	}
}

static void
refuse_reference_left_on_main(RangeTblEntry *reference, bool is_written)
{
	ResetPlanCache();
	if (is_written)
		rowbranch_refuse_write_of_main(get_rel_name(reference->relid));
	ereport(ERROR,
			(errcode(ERRCODE_OBJECT_NOT_IN_PREREQUISITE_STATE),
			 errmsg("statement would read \"%s\" of main from a session on branch \"%s\"",
					get_rel_name(reference->relid), session_branch)));
}

void
rowbranch_refuse_write_of_main(char *table_name)
{
	ereport(ERROR,
			(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
			 errmsg("this way of writing \"%s\" from a session on branch \"%s\" is not supported yet", table_name, session_branch)));
}

static void
refuse_rows_of_branches_under_a_move(PlannedStmt *statement)
{
	Oid			storage_schema = get_namespace_oid("rowbranch_storage", true);
	ListCell   *cell;

	foreach(cell, statement->rtable)
	{
		RangeTblEntry *reference = lfirst_node(RangeTblEntry, cell);
		char	   *relation_name;

		if (reference->rtekind != RTE_RELATION || get_rel_namespace(reference->relid) != storage_schema)
			continue;
		relation_name = get_rel_name(reference->relid);
		if (relation_name == NULL ||
			(strncmp(relation_name, "layer_", strlen("layer_")) != 0 && strncmp(relation_name, "lhist_", strlen("lhist_")) != 0))
			continue;
		if (is_being_moved(atooid(relation_name + strlen("layer_"))))
			ereport(ERROR,
					(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
					 errmsg("the rows of \"%s\" on its branches cannot be read or written inside an UPDATE of its key columns",
							get_rel_name(atooid(relation_name + strlen("layer_"))))));
	}
}

static bool
is_key_statement_of_postgres(QueryDesc *query_desc, int eflags)
{
	return !rowbranch_relay_is_under_way() && is_started_by_a_key(query_desc, eflags);
}

static bool
is_started_by_a_key(QueryDesc *query_desc, int eflags)
{
	return InNoForceRLSOperation() && (eflags & EXEC_FLAG_SKIP_TRIGGERS) != 0 && (query_desc->dest == NULL || query_desc->dest->mydest != DestSQLFunction);
}

static bool
is_table_arm(RangeTblEntry *reference, int64 *planned_pin)
{
	size_t		mark_length = strlen(MAIN_ARM_MARK);

	if (reference->eref == NULL || strncmp(reference->eref->aliasname, MAIN_ARM_MARK, mark_length) != 0)
		return false;
	*planned_pin = strtoll(reference->eref->aliasname + mark_length, NULL, 10);
	return true;
}

static bool
snapshot_shows_pin(Snapshot snapshot, int64 pin)
{
	int64		listed_pin;
	int32		listed_layer;
	bool		is_tag;

	return read_listed_branch(snapshot, &listed_pin, &listed_layer, &is_tag) && listed_pin == pin;
}

static void
refuse_write_on_a_tag(void)
{
	ereport(ERROR,
			(errcode(ERRCODE_READ_ONLY_SQL_TRANSACTION),
			 errmsg("tag \"%s\" cannot be written", session_branch),
			 errhint("A tag is one moment of main, kept as it was. A session writes on a branch.")));
}

static bool
read_listed_branch(Snapshot snapshot, int64 *listed_pin, int32 *listed_layer, bool *is_tag)
{
	Relation	branch_list = table_open(get_relname_relid("branch_list", get_namespace_oid("rowbranch", false)), AccessShareLock);
	TupleDesc	columns = RelationGetDescr(branch_list);
	ScanKeyData name_is;
	SysScanDesc listed_branches;
	HeapTuple	listed;
	bool		is_listed;

	ScanKeyEntryInitialize(&name_is, 0, BRANCH_LIST_NAME, BTEqualStrategyNumber, InvalidOid,
						   TupleDescAttr(columns, BRANCH_LIST_NAME - 1)->attcollation, F_TEXTEQ,
						   CStringGetTextDatum(session_branch));
	listed_branches = systable_beginscan(branch_list, RelationGetPrimaryKeyIndex(branch_list, false), true,
										 snapshot, 1, &name_is);
	listed = systable_getnext(listed_branches);
	is_listed = HeapTupleIsValid(listed);
	if (is_listed)
	{
		bool		is_null;

		*listed_pin = DatumGetInt64(heap_getattr(listed, BRANCH_LIST_PIN, columns, &is_null));
		*listed_layer = DatumGetInt32(heap_getattr(listed, BRANCH_LIST_LAYER, columns, &is_null));
		*is_tag = DatumGetBool(heap_getattr(listed, BRANCH_LIST_IS_TAG, columns, &is_null));
	}
	systable_endscan(listed_branches);
	table_close(branch_list, AccessShareLock);
	return is_listed;
}

static bool
asks_for_a_key_to_write(PlannerInfo *root)
{
	for (PlannerInfo *writer = root->parent_root; writer != NULL; writer = writer->parent_root)
	{
		Query	   *write = writer->parse;
		bool		is_claim_of_rows = write->resultRelation != 0 && is_marked_as_a_claim(rt_fetch(write->resultRelation, write->rtable));

		if (is_claim_of_rows && (writer->parent_root == NULL || writer->parent_root->parse->commandType != CMD_INSERT))
			return false;
		if (write->commandType != CMD_SELECT)
			return true;
	}
	return false;
}

#if PG_VERSION_NUM >= 190000
static void
plan_small_relation_as_ten_pages(PlannerInfo *root, RelOptInfo *rel, RangeTblEntry *reference)
{
	if (previous_build_simple_rel_hook)
		previous_build_simple_rel_hook(root, rel, reference);
	if (reference->rtekind == RTE_RELATION)
		plan_as_ten_pages(root, reference->relid, rel);
}
#else
static void
plan_small_relation_as_ten_pages(PlannerInfo *root, Oid relation_oid, bool inhparent, RelOptInfo *rel)
{
	if (previous_get_relation_info_hook)
		previous_get_relation_info_hook(root, relation_oid, inhparent, rel);
	plan_as_ten_pages(root, relation_oid, rel);
}
#endif

static void
plan_as_ten_pages(PlannerInfo *root, Oid relation_oid, RelOptInfo *rel)
{
	int64		planned_pin;

	if (get_rel_namespace(relation_oid) == get_namespace_oid("rowbranch_storage", true))
	{
		rowbranch_leave_copies_for_writes_out(rel, relation_oid);
		foreach_node(IndexOptInfo, index, rel->indexlist)
		{
			index->tuples = Max(index->tuples, index->pages);
			if (index->indpred == NIL)
				rel->tuples = Max(rel->tuples, Min(index->tuples, rel->pages));
		}
	}
	else if (!is_table_arm(root->simple_rte_array[rel->relid], &planned_pin))
		return;
	else if (!asks_for_a_key_to_write(root))
	{
		rel->pages = Max(rel->pages, PAGES_PLANNED_AT_LEAST);
		return;
	}
	if (rel->pages >= PAGES_PLANNED_AT_LEAST && rel->tuples >= MaxHeapTuplesPerPage * PAGES_PLANNED_AT_LEAST)
		return;
	if (rel->pages > 0 && rel->pages < PAGES_PLANNED_AT_LEAST && rel->tuples > 0)
		rel->tuples = rint(rel->tuples * PAGES_PLANNED_AT_LEAST / rel->pages);
	else
	{
		Relation	relation = table_open(relation_oid, NoLock);
		int32		row_bytes = get_rel_data_width(relation, rel->attr_widths - rel->min_attr) + MAXALIGN(SizeofHeapTupleHeader) + sizeof(ItemIdData);

		rel->tuples = Max(rel->tuples, rint((double) (BLCKSZ - SizeOfPageHeaderData) / row_bytes * PAGES_PLANNED_AT_LEAST));
		table_close(relation, NoLock);
	}
	rel->pages = Max(rel->pages, PAGES_PLANNED_AT_LEAST);
}

bool
rowbranch_is_layer(Oid relation_oid)
{
	char	   *relation_name;

	if (get_rel_namespace(relation_oid) != get_namespace_oid("rowbranch_storage", true))
		return false;
	relation_name = get_rel_name(relation_oid);
	return relation_name != NULL && strncmp(relation_name, "layer_", strlen("layer_")) == 0;
}

static void
run_with_the_statement_noted(QueryDesc *query_desc, ScanDirection direction, uint64 count)
{
	RowbranchStatement statement_of_the_caller = rowbranch_statement;
	RowbranchAsked asked;
	int			security_context;
	bool		is_relayed = rowbranch_run_as_nested_in_the_relay(&security_context);
	bool		is_asked_as_of_now = GetActiveSnapshot() != query_desc->snapshot;

	rowbranch_statement = statement_of(query_desc, &statement_of_the_caller);
	rowbranch_begin_asking(&asked, A_STATEMENT, query_desc->plannedstmt);
	PG_TRY();
	{
		if (is_asked_as_of_now)
			PushActiveSnapshot(query_desc->snapshot);
		watch_writes_of(query_desc);
		claim_before_run(query_desc, direction, count);
		if (is_asked_as_of_now)
			PopActiveSnapshot();
	}
	PG_FINALLY();
	{
		rowbranch_end_asking(&asked);
		rowbranch_statement = statement_of_the_caller;
		rowbranch_go_on_with_the_relay(is_relayed, security_context);
	}
	PG_END_TRY();
}

static void
finish_with_the_statement_noted(QueryDesc *query_desc)
{
	RowbranchStatement statement_of_the_caller = rowbranch_statement;
	RowbranchRecordings recordings = {.lasting = query_desc->estate->es_query_cxt,.rights_asked_for = query_desc->plannedstmt->permInfos,.outer = rowbranch_recordings};
	RowbranchAsked asked;
	int			security_context;
	bool		is_relayed = rowbranch_run_as_nested_in_the_relay(&security_context);

	rowbranch_statement = statement_of(query_desc, &statement_of_the_caller);
	rowbranch_recordings = &recordings;
	rowbranch_begin_asking(&asked, A_STATEMENT, query_desc->plannedstmt);
	PG_TRY();
	{
		finish_with_the_errors_of_the_table(query_desc);
		refuse_rows_given_to_a_partition(query_desc->estate);
		rowbranch_take_out_the_hidden_rows(query_desc->estate);
		rowbranch_close_recordings(&recordings);
	}
	PG_FINALLY();
	{
		rowbranch_end_asking(&asked);
		rowbranch_recordings = recordings.outer;
		rowbranch_statement = statement_of_the_caller;
		rowbranch_go_on_with_the_relay(is_relayed, security_context);
	}
	PG_END_TRY();
}

static void
refuse_rows_given_to_a_partition(EState *estate)
{
	if (!is_on_branch())
		return;
	foreach_ptr(ResultRelInfo, partition, estate->es_tuple_routing_result_relations)
	{
		if (rowbranch_is_enabled_table(RelationGetRelid(partition->ri_RelationDesc)))
			rowbranch_refuse_write_of_main(RelationGetRelationName(partition->ri_RelationDesc));
	}
}

static RowbranchStatement
statement_of(QueryDesc *query_desc, RowbranchStatement *caller)
{
	EState	   *estate = query_desc->estate;
	RowbranchStatement statement = {
		.writes = is_on_branch() && !rowbranch_writes_are_copies ? ROWS_ARE_WRITTEN_AS_STATED : ROWS_ARE_COPIED,
		.is_of_a_merge = is_of_a_merge(query_desc),
		.is_part_of_a_merge = is_part_of_a_merge(query_desc),
		.estate = estate,
		.owner = CurrentResourceOwner,
		.branch_written = is_on_branch() && writes_a_layer(query_desc->plannedstmt) ? MemoryContextStrdup(estate->es_query_cxt, session_branch) : NULL,
		.caller = caller,
	};

	statement.writes_as_stated = statement.writes == ROWS_ARE_WRITTEN_AS_STATED;
	return statement;
}

static bool
writes_a_layer(PlannedStmt *statement)
{
	ListCell   *cell;

	foreach(cell, rowbranch_relations_written_by(statement))
	{
		if (rowbranch_is_layer(rt_fetch(lfirst_int(cell), statement->rtable)->relid))
			return true;
	}
	return false;
}

static bool
is_of_a_merge(QueryDesc *query_desc)
{
	return query_desc->dest != NULL && query_desc->dest == rowbranch_destination_of_a_merge;
}

static bool
is_part_of_a_merge(QueryDesc *query_desc)
{
	if (query_desc->estate->es_top_eflags & EXEC_FLAG_SKIP_TRIGGERS)
		return rowbranch_statement.is_part_of_a_merge;
	return is_of_a_merge(query_desc);
}

static void
watch_writes_of(QueryDesc *query_desc)
{
	List	   *writers;
	ListCell   *cell;

	if (rowbranch_statement.writes != ROWS_ARE_WRITTEN_AS_STATED)
		return;
	writers = list_concat(list_make1(query_desc->planstate), query_desc->estate->es_subplanstates);
	foreach(cell, writers)
	{
		ModifyTableState *writer = lfirst(cell);

		if (writer != NULL && IsA(writer, ModifyTableState) && rowbranch_is_layer(RelationGetRelid(writer->resultRelInfo->ri_RelationDesc)))
			rowbranch_watch_write(writer, rowbranch_statement.is_of_a_merge);
	}
}

void
rowbranch_ask_no_check(ModifyTableState *writer)
{
	ResultRelInfo *written = writer->resultRelInfo;
	TupleConstr *constraints = RelationGetDescr(written->ri_RelationDesc)->constr;

	if (constraints != NULL && constraints->num_check > 0)
		written->ri_CheckConstraintExprs = MemoryContextAllocZero(writer->ps.state->es_query_cxt, constraints->num_check * sizeof(ExprState *));
}

void
rowbranch_refuse_rows_left_on_no_branch(ModifyTableState *writer)
{
	Relation	layer = writer->resultRelInfo->ri_RelationDesc;

	foreach_node(RangeTblEntry, holder, writer->ps.state->es_range_table)
	{
		if (is_marked(holder, BRANCH_LOCK_MARK) && !SearchSysCacheExists1(RELOID, ObjectIdGetDatum(holder->relid)) &&
			rowbranch_has_a_row_of(layer, atoi(strVal(linitial(holder->eref->colnames)) + strlen("branch_"))))
			ereport(ERROR,
					(errcode(ERRCODE_TRIGGERED_DATA_CHANGE_VIOLATION),
					 errmsg("branch \"%s\" was dropped by an operation triggered by the current command", strVal(lsecond(holder->eref->colnames))),
					 errdetail("The rows that the command writes to \"%s\" after that would be on no branch.", get_rel_name(rowbranch_table_of_the_layer(layer))),
					 errhint("Drop the branch after the command, or in an AFTER trigger.")));
	}
}

int
rowbranch_commands_stated(ModifyTableState *writer)
{
	ModifyTable *plan = (ModifyTable *) writer->ps.plan;
	RangeTblEntry *target = exec_rt_fetch(linitial_int(plan->resultRelations), writer->ps.state);

	if (is_marked(target, MERGE_MARK))
		return atoi(target->eref->aliasname + strlen(MERGE_MARK));
	if (is_marked(target, UPSERT_MARK))
		return 1 << CMD_INSERT | 1 << CMD_UPDATE;
	if (is_marked(target, DELETE_MARK))
		return 1 << CMD_DELETE;
	return is_marked(target, STATED_MARK) ? 1 << plan->operation : 0;
}

static void
claim_before_run(QueryDesc *query_desc, ScanDirection direction, uint64 count)
{
	MemoryContext caller_context = CurrentMemoryContext;
	UniqueIndexesAskedLate *volatile late = NULL;

	PG_TRY();
	{
		late = rowbranch_ask_unique_indexes_late(query_desc->estate, false);
		run_claims_of(query_desc);
		if (previous_executor_run_hook)
			previous_executor_run_hook(query_desc, direction, count);
		else
			standard_ExecutorRun(query_desc, direction, count);
		if (count != 0 && is_stopped_with_rows_to_put(query_desc))
			ereport(ERROR,
					(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
					 errmsg("UPDATE of a key column from a session on branch \"%s\" cannot be stopped after " UINT64_FORMAT " rows",
							session_branch, count)));
		rowbranch_leave_unique_indexes_to_the_end(late);
	}
	PG_CATCH();
	{
		rowbranch_ask_unique_indexes_at_once(late);
		raise_as_of_the_table(query_desc, caller_context);
		PG_RE_THROW();
	}
	PG_END_TRY();
}

static void
refuse_what_a_writer_cannot_compute(PlanState *node, List *rights_asked_for)
{
	Relation	written;
	bool		is_a_merge;

	if (node == NULL || !IsA(node, ModifyTableState))
		return;
	written = ((ModifyTableState *) node)->resultRelInfo->ri_RelationDesc;
	if (!rowbranch_is_layer(RelationGetRelid(written)))
		return;
	rowbranch_refuse_code_without_a_path(rowbranch_table_of_the_layer(written));
	is_a_merge = ((ModifyTableState *) node)->operation == CMD_MERGE;
	rowbranch_refuse_to_tell_rows_not_read(rowbranch_table_of_the_layer(written), rights_asked_for, is_a_merge || locks_the_rows_it_meets((ModifyTableState *) node), is_a_merge);
}

static bool
locks_the_rows_it_meets(ModifyTableState *writer)
{
	ModifyTable *plan = (ModifyTable *) writer->ps.plan;

	return is_marked(exec_rt_fetch(linitial_int(plan->resultRelations), writer->ps.state), STATED_MARK ROWS_THAT_MEET " ");
}

static void
prepare_to_write(PlanState *node, EState *estate, bool is_path_of_another)
{
	ModifyTableState *writer = (ModifyTableState *) node;

	if (node == NULL || !IsA(node, ModifyTableState))
		return;
	meet_the_copies_first(writer, estate);
	if (rowbranch_commands_stated(writer) == 1 << CMD_DELETE)
		compute_no_generated_column_of_a_deleted_row(writer->resultRelInfo, estate);
	if (rowbranch_commands_stated(writer) == 1 << CMD_INSERT)
		share_the_key_of_a_row_met(writer->resultRelInfo);
	if (rowbranch_commands_stated(writer) & 1 << CMD_UPDATE)
		tell_triggers_the_columns_changed(writer->resultRelInfo, estate);
	if (rowbranch_commands_stated(writer) & 1 << CMD_UPDATE && !(rowbranch_commands_stated(writer) & 1 << CMD_INSERT) &&
		!rowbranch_trigger_may_assign(rowbranch_table_of_the_layer(writer->resultRelInfo->ri_RelationDesc)))
		ask_no_exclusion_again(writer->resultRelInfo, ExecGetAllUpdatedCols(writer->resultRelInfo, estate));
	take_keys_from_those_who_share_them(writer, estate);
	if (is_path_of_another && rowbranch_is_layer(RelationGetRelid(writer->resultRelInfo->ri_RelationDesc)))
		rowbranch_compute_under_a_safe_path(writer);
	ask_for_the_key_after_the_constraints(writer->resultRelInfo, estate);
}

static void
ask_no_exclusion_again(ResultRelInfo *written, Bitmapset *changed)
{
	if (written->ri_IndexRelationDescs == NULL)
		ExecOpenIndices(written, written->ri_onConflictArbiterIndexes != NIL);
	for (int nth = 0; nth < written->ri_NumIndices; nth++)
	{
		IndexInfo  *held_by = written->ri_IndexRelationInfo[nth];
		Bitmapset  *read = NULL;

		if (held_by->ii_ExclusionOps == NULL)
			continue;
		for (int place = 0; place < held_by->ii_NumIndexKeyAttrs; place++)
			read = bms_add_member(read, held_by->ii_IndexAttrNumbers[place] - FirstLowInvalidHeapAttributeNumber);
		pull_varattnos((Node *) held_by->ii_Expressions, 1, &read);
		pull_varattnos((Node *) held_by->ii_Predicate, 1, &read);
		if (!bms_overlap(read, changed))
			held_by->ii_ExclusionOps = NULL;
	}
}

static void
take_keys_from_those_who_share_them(ModifyTableState *writer, EState *estate)
{
	ResultRelInfo *written = writer->resultRelInfo;
	PlanState  *rows = outerPlanState(writer);
	bool		is_for_every_row = true;

	if (!may_change_a_key(writer, estate))
		return;
	if (writer->operation == CMD_MERGE)
	{
		is_for_every_row &= take_keys_as_actions_are_chosen(written->ri_MergeActions[MERGE_WHEN_MATCHED], written, estate);
		is_for_every_row &= take_keys_as_actions_are_chosen(written->ri_MergeActions[MERGE_WHEN_NOT_MATCHED_BY_SOURCE], written, estate);
	}
	else if (writer->operation != CMD_INSERT)
		rows->ExecProcNode = each_row_once_its_key_is_taken;
	if (is_for_every_row)
		written->ri_extraUpdatedCols = bms_add_member(written->ri_extraUpdatedCols, LAYER_NUMBER_ATTNO - FirstLowInvalidHeapAttributeNumber);
}

static bool
take_keys_as_actions_are_chosen(List *actions, ResultRelInfo *written, EState *estate)
{
	bool		is_for_every_row = true;

	foreach_node(MergeActionState, action, actions)
	{
		KeyOfAnAction *key;

		if (action->mas_action->commandType == CMD_NOTHING)
			continue;
		if (!may_take_a_row_off_its_key(action->mas_action, written, estate))
		{
			is_for_every_row = false;
			continue;
		}
		key = MemoryContextAlloc(estate->es_query_cxt, sizeof(KeyOfAnAction));
		key->condition = action->mas_whenqual;
		key->written = written;
		key->estate = estate;
		action->mas_whenqual = answered_by(choose_the_action_and_take_the_key, key, EEO_FLAG_IS_QUAL, estate);
	}
	return is_for_every_row;
}

static bool
may_take_a_row_off_its_key(MergeAction *action, ResultRelInfo *written, EState *estate)
{
	Bitmapset  *assigned = bms_copy(ExecGetExtraUpdatedCols(written, estate));

	foreach_int(attno, action->updateColnos)
		assigned = bms_add_member(assigned, attno - FirstLowInvalidHeapAttributeNumber);
	return bms_is_member(LAYER_DEAD_ATTNO - FirstLowInvalidHeapAttributeNumber, assigned) || has_a_column_of_a_key(assigned, written);
}

static Datum
choose_the_action_and_take_the_key(ExprState *asked, ExprContext *row_read, bool *is_null)
{
	KeyOfAnAction *key = asked->evalfunc_private;
	bool		is_chosen = ExecQual(key->condition, row_read);

	if (is_chosen)
		take_the_key_at(row_read->ecxt_scantuple->tts_tid, key->written, key->estate);
	*is_null = false;
	return BoolGetDatum(is_chosen);
}

static void
ask_for_the_key_after_the_constraints(ResultRelInfo *written, EState *estate)
{
	TupleConstr *constraints = RelationGetDescr(written->ri_RelationDesc)->constr;
	ListCell   *stated;
	ListCell   *compiled;

	if (constraints == NULL)
		return;
	forboth(stated, written->ri_WithCheckOptions, compiled, written->ri_WithCheckOptionExprs)
	{
		const char *name = lfirst_node(WithCheckOption, stated)->polname;
		KeyQuestion *question;
		ExprState **last_constraint;

		if (name == NULL || strcmp(name, KEY_IS_FREE_NAME) != 0)
			continue;
		question = MemoryContextAllocZero(estate->es_query_cxt, sizeof(KeyQuestion));
		question->key_is_free = lfirst(compiled);
		if (constraints->num_check == 0)
		{
			question->written = written;
			question->estate = estate;
			lfirst(compiled) = answered_by(refuse_a_null_and_then_ask_for_the_key, question, EEO_FLAG_IS_QUAL, estate);
			continue;
		}
		compile_the_constraints(written, estate);
		last_constraint = &written->ri_CheckConstraintExprs[constraints->num_check - 1];
		question->constraint = *last_constraint;
		lfirst(compiled) = answered_by(put_the_key_question_off, question, EEO_FLAG_IS_QUAL, estate);
		*last_constraint = answered_by(ask_the_constraint_and_then_the_key, question, 0, estate);
	}
}

static void
compile_the_constraints(ResultRelInfo *written, EState *estate)
{
	Relation	layer = written->ri_RelationDesc;
	TupleConstr *constraints = RelationGetDescr(layer)->constr;
	MemoryContext caller_context = MemoryContextSwitchTo(estate->es_query_cxt);

	written->ri_CheckConstraintExprs = palloc0_array(ExprState *, constraints->num_check);
	for (int nth = 0; nth < constraints->num_check; nth++)
		written->ri_CheckConstraintExprs[nth] = ExecPrepareExpr((Expr *) expand_generated_columns_in_expr(stringToNode(constraints->check[nth].ccbin), layer, 1), estate);
	MemoryContextSwitchTo(caller_context);
}

static ExprState *
answered_by(ExprStateEvalFunc function, void *asked_about, uint8 flags, EState *estate)
{
	MemoryContext caller_context = MemoryContextSwitchTo(estate->es_query_cxt);
	ExprState  *asked = makeNode(ExprState);

	asked->evalfunc = function;
	asked->evalfunc_private = asked_about;
	asked->flags = flags;
	MemoryContextSwitchTo(caller_context);
	return asked;
}

static Datum
refuse_a_null_and_then_ask_for_the_key(ExprState *asked, ExprContext *row_read, bool *is_null)
{
	KeyQuestion *question = asked->evalfunc_private;

	ExecConstraints(question->written, row_read->ecxt_scantuple, question->estate);
	return ExecEvalExpr(question->key_is_free, row_read, is_null);
}

static Datum
put_the_key_question_off(ExprState *asked, ExprContext *row_read, bool *is_null)
{
	((KeyQuestion *) asked->evalfunc_private)->is_put_off = true;
	*is_null = false;
	return BoolGetDatum(true);
}

static Datum
ask_the_constraint_and_then_the_key(ExprState *asked, ExprContext *row_read, bool *is_null)
{
	KeyQuestion *question = asked->evalfunc_private;
	Datum		is_met = ExecEvalExpr(question->constraint, row_read, is_null);

	if ((!*is_null && !DatumGetBool(is_met)) || !question->is_put_off)
		return is_met;
	question->is_put_off = false;
	return ExecEvalExpr(question->key_is_free, row_read, is_null);
}

static bool
may_change_a_key(ModifyTableState *writer, EState *estate)
{
	int			commands = rowbranch_commands_stated(writer);

	if (commands & 1 << CMD_DELETE || is_write_marked(&writer->ps, estate, CMD_UPDATE, MOVED_MARK))
		return true;
	if (!(commands & 1 << CMD_UPDATE))
		return false;
	return has_a_column_of_a_key(ExecGetAllUpdatedCols(writer->resultRelInfo, estate), writer->resultRelInfo);
}

static bool
has_a_column_of_a_key(const Bitmapset *assigned, ResultRelInfo *written)
{
	Relation	table = table_open(rowbranch_table_of_the_layer(written->ri_RelationDesc), NoLock);
	bool		is_of_a_key = bms_overlap(rowbranch_columns_of_the_table(assigned), RelationGetIndexAttrBitmap(table, INDEX_ATTR_BITMAP_KEY));

	table_close(table, NoLock);
	return is_of_a_key;
}

static bool
takes_keys(ResultRelInfo *written)
{
	return bms_is_member(LAYER_NUMBER_ATTNO - FirstLowInvalidHeapAttributeNumber, written->ri_extraUpdatedCols);
}

static bool
takes_keys_of_the_rows_of(ModifyTableState *claim, EState *estate)
{
	Oid			layer_oid = RelationGetRelid(claim->resultRelInfo->ri_RelationDesc);
	ListCell   *cell;

	foreach(cell, estate->es_opened_result_relations)
	{
		ResultRelInfo *written = lfirst(cell);

		if (RelationGetRelid(written->ri_RelationDesc) == layer_oid && takes_keys(written))
			return true;
	}
	for (Index nth = 0; estate->es_rowmarks != NULL && nth < estate->es_range_table_size; nth++)
	{
		if (estate->es_rowmarks[nth] != NULL && estate->es_rowmarks[nth]->relid == layer_oid && estate->es_rowmarks[nth]->markType == ROW_MARK_EXCLUSIVE)
			return true;
	}
	return false;
}

static void
take_the_key_of(TupleTableSlot *row, PlanState *rows)
{
	ModifyTableState *writer = writer_of(rows);
	Datum		found_at;
	bool		is_null;

	if (writer == NULL || !takes_keys(writer->resultRelInfo))
		return;
	found_at = ExecGetJunkAttribute(row, writer->resultRelInfo->ri_RowIdAttNo, &is_null);
	take_the_key_at(*(ItemPointer) DatumGetPointer(found_at), writer->resultRelInfo, rows->state);
}

static void
take_the_key_at(ItemPointerData place, ResultRelInfo *written, EState *estate)
{
	TupleTableSlot *locked = ExecGetTriggerOldSlot(estate, written);
	TM_FailureData unused;

	(void) table_tuple_lock(written->ri_RelationDesc, &place, estate->es_snapshot, locked, estate->es_output_cid,
							LockTupleExclusive, LockWaitBlock, TUPLE_LOCK_FLAG_FIND_LAST_VERSION, &unused);
	ExecClearTuple(locked);
}

static ModifyTableState *
writer_of(PlanState *rows)
{
	ModifyTableState *writer = rowbranch_statement.writer;

	if (writer != NULL && outerPlanState(writer) == rows)
		return writer;
	foreach_node(ModifyTableState, of_a_with_query, rows->state->es_auxmodifytables)
	{
		if (outerPlanState(of_a_with_query) == rows)
			return of_a_with_query;
	}
	return NULL;
}

static TupleTableSlot *
each_row_once_its_key_is_taken(PlanState *rows)
{
	TupleTableSlot *row = compute_at_statement_command(rows);

	if (!TupIsNull(row))
		take_the_key_of(row, rows);
	return row;
}

static void
meet_the_copies_first(ModifyTableState *writer, EState *estate)
{
	PlanState  *node = &writer->ps;
	ResultRelInfo *written;
	RangeTblEntry *target;
	bool		rows_meet_each_other;

	if (writer->operation == CMD_MERGE && ((ModifyTable *) node->plan)->onConflictAction == ONCONFLICT_UPDATE)
	{
		compute_every_generated_column(writer->resultRelInfo, estate);
		if (writer->resultRelInfo->ri_IndexRelationDescs == NULL)
			ExecOpenIndices(writer->resultRelInfo, true);
		outerPlanState(writer)->ExecProcNode = each_added_row_under_its_own_command;
	}
	if (writer->operation != CMD_INSERT)
		return;
	target = exec_rt_fetch(linitial_int(((ModifyTable *) node->plan)->resultRelations), estate);
	if (copies_met_by(target, &rows_meet_each_other) == NULL)
		return;
	written = writer->resultRelInfo;
	if (is_marked(target, UPSERT_MARK))
		compute_every_generated_column(written, estate);
	if (written->ri_IndexRelationDescs == NULL)
		ExecOpenIndices(written, true);
	for (int nth = 0; nth + 1 < written->ri_NumIndices; nth++)
	{
		Relation	index = written->ri_IndexRelationDescs[nth];
		IndexInfo  *index_info = written->ri_IndexRelationInfo[nth];

		if (!index->rd_index->indisprimary)
			continue;
		written->ri_IndexRelationDescs[nth] = written->ri_IndexRelationDescs[nth + 1];
		written->ri_IndexRelationInfo[nth] = written->ri_IndexRelationInfo[nth + 1];
		written->ri_IndexRelationDescs[nth + 1] = index;
		written->ri_IndexRelationInfo[nth + 1] = index_info;
	}
	if (rows_meet_each_other)
		outerPlanState(writer)->ExecProcNode = each_row_under_its_own_command;
}

static void
compute_every_generated_column(ResultRelInfo *written, EState *estate)
{
	List	   *permissions = estate->es_rteperminfos;

	if (written->ri_extraUpdatedCols_valid)
		return;
	estate->es_rteperminfos = copyObject(permissions);
	getRTEPermissionInfo(estate->es_rteperminfos, exec_rt_fetch(written->ri_RangeTableIndex, estate))->updatedCols = NULL;
	ExecInitGenerated(written, estate, CMD_UPDATE);
	estate->es_rteperminfos = permissions;
}

static void
compute_no_generated_column_of_a_deleted_row(ResultRelInfo *written, EState *estate)
{
	(void) ExecGetAllUpdatedCols(written, estate);
	written->ri_NumGeneratedNeededU = 0;
}

static void
share_the_key_of_a_row_met(ResultRelInfo *written)
{
	written->ri_extraUpdatedCols_valid = true;
}

static void
tell_triggers_the_columns_changed(ResultRelInfo *written, EState *estate)
{
	Relation	layer = written->ri_RelationDesc;
	Relation	table = table_open(rowbranch_table_of_the_layer(layer), NoLock);
	bool		may_change_any = table->trigdesc != NULL && table->trigdesc->trig_update_before_row;
	Bitmapset  *stated = ExecGetUpdatedCols(written, estate);

	table_close(table, NoLock);
	(void) ExecGetAllUpdatedCols(written, estate);
	for (int column = 0; !may_change_any && column < RelationGetDescr(layer)->natts; column++)
	{
		Bitmapset  *made_of = NULL;

		if (TupleDescAttr(RelationGetDescr(layer), column)->attgenerated == '\0')
			continue;
		pull_varattnos(build_column_default(layer, column + 1), 1, &made_of);
		if (!bms_overlap(made_of, stated))
			written->ri_extraUpdatedCols = bms_del_member(written->ri_extraUpdatedCols, column + 1 - FirstLowInvalidHeapAttributeNumber);
	}
}

static TupleTableSlot *
each_row_under_its_own_command(PlanState *rows)
{
	EState	   *estate = rows->state;
	TupleTableSlot *row = compute_at_statement_command(rows);

	if (!TupIsNull(row))
	{
		CommandCounterIncrement();
		estate->es_output_cid = GetCurrentCommandId(true);
	}
	return row;
}

static TupleTableSlot *
each_added_row_under_its_own_command(PlanState *rows)
{
	EState	   *estate = rows->state;
	TupleTableSlot *row = compute_at_statement_command(rows);
	bool		is_not_matched;

	if (TupIsNull(row))
		return row;
	(void) ExecGetJunkAttribute(row, ExecFindJunkAttributeInTlist(rows->plan->targetlist, "ctid"), &is_not_matched);
	estate->es_output_cid = estate->es_snapshot->curcid;
	if (is_not_matched)
	{
		CommandCounterIncrement();
		estate->es_output_cid = GetCurrentCommandId(true);
	}
	return row;
}

List *
rowbranch_indexes_the_statement_answers_for(void)
{
	ModifyTableState *writer = rowbranch_statement.writer;
	const char *copies;
	List	   *indexes = NIL;

	if (writer == NULL)
		return NIL;
	copies = copies_met_by(exec_rt_fetch(linitial_int(((ModifyTable *) writer->ps.plan)->resultRelations), writer->ps.state), NULL);
	while (copies != NULL && *copies == ' ')
	{
		char	   *behind;

		indexes = lappend_oid(indexes, (Oid) strtoul(copies + 1, &behind, 10));
		copies = behind;
	}
	return indexes;
}

Oid
rowbranch_role_that_inserts(ModifyTableState *writer, Oid table_oid)
{
	EState	   *estate = writer->ps.state;

	foreach_node(RangeTblEntry, holder, estate->es_range_table)
	{
		RTEPermissionInfo *permission;

		if (holder->relid != table_oid || holder->perminfoindex == 0 || !is_marked(holder, PERMISSION_HOLDER_MARK))
			continue;
		permission = getRTEPermissionInfo(estate->es_rteperminfos, holder);
		if (permission->requiredPerms & ACL_INSERT && OidIsValid(permission->checkAsUser))
			return permission->checkAsUser;
	}
	return GetUserId();
}

void
rowbranch_go_back_to_the_statement(void)
{
	ModifyTableState *writer = rowbranch_statement.writer;

	if (writer != NULL && writer->operation == CMD_INSERT && rowbranch_commands_stated(writer) & 1 << CMD_UPDATE)
		writer->ps.state->es_output_cid = writer->ps.state->es_snapshot->curcid;
}

void
rowbranch_go_behind_the_triggers(void)
{
	ModifyTableState *writer = rowbranch_statement.writer;
	ExecProcNodeMtd rows;

	if (writer == NULL || outerPlanState(writer) == NULL)
		return;
	rows = outerPlanState(writer)->ExecProcNode;
	if ((rows != each_row_under_its_own_command && rows != each_added_row_under_its_own_command) ||
		writer->ps.state->es_output_cid == GetCurrentCommandId(false))
		return;
	CommandCounterIncrement();
	writer->ps.state->es_output_cid = GetCurrentCommandId(true);
}

static void
run_claims_of(QueryDesc *query_desc)
{
	EState	   *estate = query_desc->estate;
	List	   *claims = claims_not_run(estate);
	List	   *puts = puts_not_prepared(query_desc);
	CommandId	next_claim_command;
	CommandId  *command_now = NULL;
	ListCell   *cell;
	bool		is_path_of_another = rowbranch_has_the_rights_of_another_role();

	refuse_what_a_writer_cannot_compute(query_desc->planstate, query_desc->plannedstmt->permInfos);
	foreach(cell, estate->es_subplanstates)
		refuse_what_a_writer_cannot_compute(lfirst(cell), query_desc->plannedstmt->permInfos);
	prepare_to_write(query_desc->planstate, estate, is_path_of_another);
	foreach(cell, estate->es_subplanstates)
		prepare_to_write(lfirst(cell), estate, is_path_of_another);
	if (claims == NIL && puts == NIL)
		return;
	next_claim_command = GetCurrentCommandId(true);
	foreach(cell, claims)
	{
		CommandCounterIncrement();
		(void) GetCurrentCommandId(true);
	}
	estate->es_output_cid = GetCurrentCommandId(true);
	estate->es_snapshot->curcid = estate->es_output_cid;
	if (puts != NIL)
	{
		CommandCounterIncrement();
		(void) GetCurrentCommandId(true);
	}
	foreach(cell, puts)
	{
		if (rowbranch_statement.writes == ROWS_ARE_WRITTEN_AS_STATED && !rowbranch_statement.is_of_a_merge)
			rowbranch_refuse_to_move_keys_under_triggers(rowbranch_table_of_the_layer(lfirst_node(ModifyTableState, cell)->resultRelInfo->ri_RelationDesc));
		((PlanState *) lfirst(cell))->ExecProcNode = put_after_the_move;
	}
	foreach(cell, claims)
	{
		ModifyTableState *claim = lfirst_node(ModifyTableState, cell);

		rowbranch_ask_no_check(claim);
		copy_rows_as_they_are_stored(claim);
		ask_no_exclusion_again(claim->resultRelInfo, NULL);
		if (!is_marked(exec_rt_fetch(claim->resultRelInfo->ri_RangeTableIndex, estate), CLAIM_OF_A_TRUNCATE_MARK))
			outerPlanState(claim)->ExecProcNode = rowbranch_each_row_to_claim;
		(void) ExecGetAllUpdatedCols(claim->resultRelInfo, estate);
		if (takes_keys_of_the_rows_of(claim, estate))
			claim->resultRelInfo->ri_extraUpdatedCols = bms_add_member(claim->resultRelInfo->ri_extraUpdatedCols, LAYER_NUMBER_ATTNO - FirstLowInvalidHeapAttributeNumber);
	}
	if (claims != NIL)
		command_now = keep_with_queries_from_seeing_claims(query_desc, next_claim_command);
	if (estate->es_top_eflags & EXEC_FLAG_SKIP_TRIGGERS)
		AfterTriggerBeginQuery();
	foreach(cell, claims)
	{
		if (!is_claim_ahead_of_lock(lfirst(cell), estate))
			continue;
		rowbranch_note_lock_under_way(estate, layer_of_the_branch_now());
		run_claim(lfirst(cell), estate, *command_now = next_claim_command++);
	}
	foreach(cell, claims)
	{
		if (!is_claim_ahead_of_lock(lfirst(cell), estate))
			run_claim(lfirst(cell), estate, *command_now = next_claim_command++);
	}
	if (claims != NIL)
		*command_now = estate->es_snapshot->curcid;
	if (estate->es_top_eflags & EXEC_FLAG_SKIP_TRIGGERS)
		rowbranch_fire_after_triggers(estate);
}

static bool
is_stopped_with_rows_to_put(QueryDesc *query_desc)
{
	EState	   *estate = query_desc->estate;
	MemoryContext caller_context;
	TupleTableSlot *next_row;

	if (!is_write_marked(query_desc->planstate, estate, CMD_INSERT, NEW_KEYS_MARK))
		return false;
	caller_context = MemoryContextSwitchTo(estate->es_query_cxt);
	next_row = ExecProcNode(query_desc->planstate);
	MemoryContextSwitchTo(caller_context);
	return !TupIsNull(next_row);
}

static void
finish_with_the_errors_of_the_table(QueryDesc *query_desc)
{
	MemoryContext caller_context = CurrentMemoryContext;
	UniqueIndexesAskedLate *volatile late = NULL;

	PG_TRY();
	{
		late = rowbranch_ask_unique_indexes_late(query_desc->estate, true);
		if (previous_executor_finish_hook)
			previous_executor_finish_hook(query_desc);
		else
			standard_ExecutorFinish(query_desc);
		rowbranch_ask_unique_indexes_again(late);
	}
	PG_CATCH();
	{
		rowbranch_ask_unique_indexes_at_once(late);
		raise_as_of_the_table(query_desc, caller_context);
		PG_RE_THROW();
	}
	PG_END_TRY();
}

static void
raise_as_of_the_table(QueryDesc *query_desc, MemoryContext caller_context)
{
	MemoryContext error_context = MemoryContextSwitchTo(caller_context);
	ErrorData  *raised = CopyErrorData();
	ListCell   *cell;

	foreach(cell, query_desc->plannedstmt->rtable)
	{
		RangeTblEntry *holder = lfirst_node(RangeTblEntry, cell);

		if (raised->sqlerrcode != ERRCODE_LOCK_NOT_AVAILABLE)
			break;
		if (is_marked(holder, PERMISSION_HOLDER_MARK) && list_length(holder->eref->colnames) >= 3)
			raise_lock_of_the_table(raised, holder->eref->colnames);
	}
	foreach(cell, query_desc->plannedstmt->rtable)
	{
		RangeTblEntry *holder = lfirst_node(RangeTblEntry, cell);

		if (raised->schema_name == NULL || raised->table_name == NULL || strcmp(raised->schema_name, "rowbranch_storage") != 0)
			break;
		if (!is_marked(holder, PERMISSION_HOLDER_MARK) || list_length(holder->eref->colnames) < 3 ||
			strcmp(strVal(lthird(holder->eref->colnames)), raised->table_name) != 0)
			continue;
		raise_not_null_of_the_table(raised, holder->eref->colnames, holder->relid, query_desc->estate);
		raise_check_of_the_table(raised, holder->eref->colnames, holder->relid, query_desc->estate);
		raise_unique_of_the_table(raised, holder->eref->colnames, holder->relid);
		raise_exclusion_of_the_table(raised, holder->eref->colnames, holder->relid);
	}
	if (raised->schema_name != NULL && raised->table_name != NULL && strcmp(raised->schema_name, "rowbranch_storage") == 0 &&
		strncmp(raised->table_name, "layer_", strlen("layer_")) == 0)
	{
		Oid			table_oid = atooid(raised->table_name + strlen("layer_"));
		List	   *names = list_make2(makeString(get_namespace_name(get_rel_namespace(table_oid))), makeString(get_rel_name(table_oid)));

		raise_not_null_of_the_table(raised, names, table_oid, query_desc->estate);
		raise_check_of_the_table(raised, names, table_oid, query_desc->estate);
	}
	raise_reference_of_every_branch(raised);
	FreeErrorData(raised);
	MemoryContextSwitchTo(error_context);
}

static void
raise_reference_of_every_branch(ErrorData *raised)
{
	Oid			referencing;
	Oid			referenced;
	HeapTuple	constraint;

	if (!is_on_branch() || (raised->sqlerrcode != ERRCODE_FOREIGN_KEY_VIOLATION && raised->sqlerrcode != ERRCODE_RESTRICT_VIOLATION) ||
		raised->hint != NULL || raised->schema_name == NULL || raised->table_name == NULL || raised->constraint_name == NULL)
		return;
	referencing = get_relname_relid(raised->table_name, get_namespace_oid(raised->schema_name, true));
	if (!OidIsValid(referencing) || rowbranch_is_enabled_table(referencing))
		return;
	constraint = SearchSysCache1(CONSTROID, ObjectIdGetDatum(get_relation_constraint_oid(referencing, raised->constraint_name, true)));
	if (!HeapTupleIsValid(constraint))
		return;
	referenced = ((Form_pg_constraint) GETSTRUCT(constraint))->confrelid;
	ReleaseSysCache(constraint);
	if (!rowbranch_is_enabled_table(referenced))
		return;
	raised->hint = psprintf(_("Table \"%s\" is not enabled for branching, so it has the same rows on every branch."), raised->table_name);
	FlushErrorState();
	ReThrowError(raised);
}

static void
raise_lock_of_the_table(ErrorData *raised, List *names)
{
	char	   *quoted_layer = psprintf("\"%s\"", strVal(lthird(names)));
	char	   *named = strstr(raised->message, quoted_layer);

	if (named == NULL)
		return;
	FlushErrorState();
	ereport(ERROR,
			(errcode(ERRCODE_LOCK_NOT_AVAILABLE),
			 errmsg_internal("%.*s\"%s\"%s", (int) (named - raised->message), raised->message, strVal(lsecond(names)),
							 named + strlen(quoted_layer))));
}

static void
raise_not_null_of_the_table(ErrorData *raised, List *names, Oid table_oid, EState *estate)
{
	char	   *column = column_left_null(raised, table_oid);
	char	   *detail;

	if (column == NULL)
		return;
	detail = failing_row_of_the_table(raised, table_oid, estate);
	FlushErrorState();
	ereport(ERROR,
			(errcode(ERRCODE_NOT_NULL_VIOLATION),
			 errmsg("null value in column \"%s\" of relation \"%s\" violates not-null constraint", column, strVal(lsecond(names))),
			 detail ? errdetail_internal("%s", detail) : 0,
			 err_generic_string(PG_DIAG_SCHEMA_NAME, strVal(linitial(names))),
			 err_generic_string(PG_DIAG_TABLE_NAME, strVal(lsecond(names))),
			 err_generic_string(PG_DIAG_COLUMN_NAME, column)));
}

static char *
column_left_null(ErrorData *raised, Oid table_oid)
{
	if (raised->sqlerrcode == ERRCODE_NOT_NULL_VIOLATION)
		return raised->column_name;
	if (raised->sqlerrcode == ERRCODE_CHECK_VIOLATION && raised->constraint_name != NULL &&
		strncmp(raised->constraint_name, NOT_NULL_CHECK_PREFIX, strlen(NOT_NULL_CHECK_PREFIX)) == 0)
		return get_attname(table_oid, atoi(raised->constraint_name + strlen(NOT_NULL_CHECK_PREFIX)), true);
	return NULL;
}

static void
raise_check_of_the_table(ErrorData *raised, List *names, Oid table_oid, EState *estate)
{
	char	   *detail;

	if (raised->sqlerrcode != ERRCODE_CHECK_VIOLATION || raised->constraint_name == NULL)
		return;
	detail = failing_row_of_the_table(raised, table_oid, estate);
	FlushErrorState();
	ereport(ERROR,
			(errcode(ERRCODE_CHECK_VIOLATION),
			 errmsg("new row for relation \"%s\" violates check constraint \"%s\"", strVal(lsecond(names)), raised->constraint_name),
			 detail ? errdetail_internal("%s", detail) : 0,
			 err_generic_string(PG_DIAG_SCHEMA_NAME, strVal(linitial(names))),
			 err_generic_string(PG_DIAG_TABLE_NAME, strVal(lsecond(names))),
			 err_generic_string(PG_DIAG_CONSTRAINT_NAME, raised->constraint_name)));
}

static char *
failing_row_of_the_table(ErrorData *raised, Oid table_oid, EState *estate)
{
	TupleTableSlot *row;

	if (raised->detail == NULL || !may_read_the_whole_table(table_oid))
		return NULL;
	row = raised->sqlerrcode == ERRCODE_CHECK_VIOLATION ? GetPerTupleExprContext(estate)->ecxt_scantuple : row_with_a_null_in(raised, estate);
	if (row == NULL)
		return NULL;
	return without_leading_values(psprintf(_("Failing row contains %s."), ExecBuildSlotValueDescription(table_oid, row, row->tts_tupleDescriptor, NULL, 64)),
								  "(", LAYER_FIXED_COLUMNS);
}

static TupleTableSlot *
row_with_a_null_in(ErrorData *raised, EState *estate)
{
	ListCell   *cell;

	foreach(cell, estate->es_opened_result_relations)
	{
		ResultRelInfo *written = lfirst(cell);
		TupleTableSlot *rows[] = {written->ri_newTupleSlot, written->ri_onConflict ? written->ri_onConflict->oc_ProjSlot : NULL};

		if (strcmp(RelationGetRelationName(written->ri_RelationDesc), raised->table_name) != 0)
			continue;
		for (int nth = 0; nth < lengthof(rows); nth++)
		{
			if (!TupIsNull(rows[nth]) && slot_attisnull(rows[nth], get_attnum(RelationGetRelid(written->ri_RelationDesc), raised->column_name)))
				return rows[nth];
		}
	}
	return NULL;
}

static bool
may_read_the_whole_table(Oid table_oid)
{
	return pg_class_aclcheck(table_oid, GetUserId(), ACL_SELECT) == ACLCHECK_OK &&
		check_enable_rls(table_oid, InvalidOid, true) != RLS_ENABLED;
}

static void
raise_unique_of_the_table(ErrorData *raised, List *names, Oid table_oid)
{
	for (int nth = 3; raised->sqlerrcode == ERRCODE_UNIQUE_VIOLATION && raised->constraint_name != NULL && nth + 1 < list_length(names); nth += 2)
	{
		char	   *detail = raised->detail;

		if (strcmp(strVal(list_nth(names, nth)), raised->constraint_name) != 0)
			continue;
		if (check_enable_rls(table_oid, InvalidOid, true) == RLS_ENABLED)
			detail = NULL;
		if (detail != NULL && (strstr(detail, "(rb_layer, ") != NULL || strstr(detail, "(\"rb_layer\", ") != NULL))
			detail = without_leading_values(without_leading_values(detail, "=(", 1), "(", 1);
		FlushErrorState();
		ereport(ERROR,
				(errcode(ERRCODE_UNIQUE_VIOLATION),
				 errmsg("duplicate key value violates unique constraint \"%s\"", strVal(list_nth(names, nth + 1))),
				 detail ? errdetail_internal("%s", detail) : 0,
				 err_generic_string(PG_DIAG_SCHEMA_NAME, strVal(linitial(names))),
				 err_generic_string(PG_DIAG_TABLE_NAME, strVal(lsecond(names))),
				 err_generic_string(PG_DIAG_CONSTRAINT_NAME, strVal(list_nth(names, nth + 1)))));
	}
}

static void
raise_exclusion_of_the_table(ErrorData *raised, List *names, Oid table_oid)
{
	static const char *const layer_names[] = {"(rb_layer, ", "(int4range(rb_layer, rb_layer, '[]'::text), ",
	"(\"rb_layer\", ", "(\"int4range\"(\"rb_layer\", \"rb_layer\", '[]'::\"text\"), "};

	for (int nth = 3; raised->sqlerrcode == ERRCODE_EXCLUSION_VIOLATION && raised->constraint_name != NULL && nth + 1 < list_length(names); nth += 2)
	{
		char	   *detail = raised->detail;
		char	   *columns;

		if (strcmp(strVal(list_nth(names, nth)), raised->constraint_name) != 0)
			continue;
		columns = pg_get_indexdef_columns(get_relname_relid(strVal(list_nth(names, nth + 1)), get_rel_namespace(table_oid)), true);
		for (int form = 0; detail != NULL && form < lengthof(layer_names); form++)
			detail = without_the_layer_of_a_key(without_the_layer_of_a_key(detail, layer_names[form], " conflicts with existing key ", columns), layer_names[form], "Key ", columns);
		if (check_enable_rls(table_oid, InvalidOid, true) == RLS_ENABLED)
			detail = _("Key conflicts with existing key.");
		FlushErrorState();
		ereport(ERROR,
				(errcode(ERRCODE_EXCLUSION_VIOLATION),
				 errmsg("conflicting key value violates exclusion constraint \"%s\"", strVal(list_nth(names, nth + 1))),
				 detail ? errdetail_internal("%s", detail) : 0,
				 err_generic_string(PG_DIAG_SCHEMA_NAME, strVal(linitial(names))),
				 err_generic_string(PG_DIAG_TABLE_NAME, strVal(lsecond(names))),
				 err_generic_string(PG_DIAG_CONSTRAINT_NAME, strVal(list_nth(names, nth + 1)))));
	}
}

static char *
without_the_layer_of_a_key(char *detail, const char *layer_name, const char *ahead, const char *columns)
{
	char	   *key = strstr(detail, psprintf("%s%s", ahead, layer_name));
	char	   *names;

	if (key == NULL)
		return detail;
	names = key + strlen(ahead) + strlen(layer_name);
	return psprintf("%.*s%s(%s%s", (int) (key - detail), detail, ahead, columns, strstr(without_leading_values(names, ")=(", 1), ")=("));
}

static char *
without_leading_values(const char *detail, const char *opening, int values)
{
	const char *opened = strstr(detail, opening);
	const char *rest;

	if (opened == NULL)
		return pstrdup(detail);
	rest = opened + strlen(opening);
	for (int value = 0; value < values; value++)
	{
		const char *next = strstr(rest, ", ");

		if (next == NULL)
			return pstrdup(detail);
		rest = next + 2;
	}
	return psprintf("%.*s%s", (int) (opened + strlen(opening) - detail), detail, rest);
}

static List *
claims_not_run(EState *estate)
{
	List	   *claims = NIL;
	ListCell   *cell;

	foreach(cell, estate->es_subplanstates)
	{
		ModifyTableState *writer = (ModifyTableState *) lfirst(cell);

		if (writer != NULL && IsA(writer, ModifyTableState) && !writer->mt_done && is_claim(writer, estate))
			claims = lappend(claims, writer);
	}
	return claims;
}

static List *
puts_not_prepared(QueryDesc *query_desc)
{
	EState	   *estate = query_desc->estate;
	List	   *writers = list_concat(list_make1(query_desc->planstate), estate->es_subplanstates);
	List	   *puts = NIL;
	ListCell   *cell;

	foreach(cell, writers)
	{
		PlanState  *writer = lfirst(cell);

		if (is_write_marked(writer, estate, CMD_INSERT, NEW_KEYS_MARK) && writer->ExecProcNode != put_after_the_move)
			puts = lappend(puts, writer);
	}
	return puts;
}

static TupleTableSlot *
put_after_the_move(PlanState *put)
{
	EState	   *estate = put->state;
	CommandId	command_of_the_caller = estate->es_output_cid;
	RowbranchWriteKind write_of_the_statement = rowbranch_statement.writes;
	ModifyTableState *write_that_reads_it = rowbranch_statement.writer;
	TupleTableSlot *row;

	note_move_under_way(put);
	if (rowbranch_statement.writes_as_stated)
		rowbranch_statement.writes = KEYS_ARE_MOVED;
	rowbranch_statement.writer = castNode(ModifyTableState, put);
	estate->es_output_cid = estate->es_snapshot->curcid;
	(void) move_walker(outerPlanState(put), NULL);
	estate->es_output_cid = estate->es_snapshot->curcid + 1;
	if (put->instrument)
		InstrStartNode(put->instrument);
	row = put->ExecProcNodeReal(put);
	if (put->instrument)
		InstrStopNode(put->instrument, TupIsNull(row) ? 0.0 : 1.0);
	estate->es_output_cid = command_of_the_caller;
	rowbranch_statement.writes = write_of_the_statement;
	rowbranch_statement.writer = write_that_reads_it;
	if (TupIsNull(row))
		forget_move(put);
	return row;
}

static void
note_move_under_way(PlanState *put)
{
	MemoryContext caller_context;
	MoveUnderWay *move;
	ListCell   *cell;

	foreach(cell, moves_under_way)
	{
		if (((MoveUnderWay *) lfirst(cell))->put == put)
			return;
	}
	caller_context = MemoryContextSwitchTo(TopMemoryContext);
	move = palloc(sizeof(MoveUnderWay));
	move->put = put;
	move->table_oid = atooid(RelationGetRelationName(castNode(ModifyTableState, put)->resultRelInfo->ri_RelationDesc) + strlen("layer_"));
	move->nest_level = GetCurrentTransactionNestLevel();
	moves_under_way = lappend(moves_under_way, move);
	MemoryContextSwitchTo(caller_context);
}

static void
forget_move(PlanState *put)
{
	ListCell   *cell;

	foreach(cell, moves_under_way)
	{
		if (((MoveUnderWay *) lfirst(cell))->put == put)
			moves_under_way = foreach_delete_current(moves_under_way, cell);
	}
}

static void
forget_moves_from(int nest_level)
{
	ListCell   *cell;

	foreach(cell, moves_under_way)
	{
		if (((MoveUnderWay *) lfirst(cell))->nest_level >= nest_level)
			moves_under_way = foreach_delete_current(moves_under_way, cell);
	}
}

static bool
is_being_moved(Oid table_oid)
{
	ListCell   *cell;

	foreach(cell, moves_under_way)
	{
		if (((MoveUnderWay *) lfirst(cell))->table_oid == table_oid)
			return true;
	}
	return false;
}

static bool
move_walker(PlanState *node, void *context)
{
	if (node == NULL)
		return false;
	if (IsA(node, CteScanState))
	{
		if (is_write_marked(((CteScanState *) node)->cteplanstate, node->state, CMD_UPDATE, MOVED_MARK))
			read_to_the_end((CteScanState *) node);
		return false;
	}
	return planstate_tree_walker(node, move_walker, context);
}

static CommandId *
keep_with_queries_from_seeing_claims(QueryDesc *query_desc, CommandId first_claim_command)
{
	EState	   *estate = query_desc->estate;
	WithQueryRead commands = {.command = first_claim_command,.command_now = MemoryContextAlloc(estate->es_query_cxt, sizeof(CommandId))};
	MemoryContextCallback *at_the_end = MemoryContextAlloc(estate->es_query_cxt, sizeof(MemoryContextCallback));
	ListCell   *cell;

	at_the_end->func = forget_with_queries_of;
	at_the_end->arg = estate;
	MemoryContextRegisterResetCallback(estate->es_query_cxt, at_the_end);
	(void) with_query_walker(query_desc->planstate, &commands);
	foreach(cell, estate->es_subplanstates)
		(void) with_query_walker(lfirst(cell), &commands);
	return commands.command_now;
}

static bool
with_query_walker(PlanState *node, void *context)
{
	WithQueryRead *read;
	PlanState  *rows;
	MemoryContext caller_context;

	if (node == NULL)
		return false;
	if (!IsA(node, CteScanState))
		return planstate_tree_walker(node, with_query_walker, context);
	rows = ((CteScanState *) node)->cteplanstate;
	if (rows->ExecProcNode == read_at_its_command)
		return false;
	read = MemoryContextAlloc(node->state->es_query_cxt, sizeof(WithQueryRead));
	*read = *(WithQueryRead *) context;
	read->rows = rows;
	read->read_next = rows->ExecProcNode;
	if (IsA(rows, ModifyTableState))
		read->command = node->state->es_snapshot->curcid;
	else if (locking_walker(rows, NULL))
		read->command = InvalidCommandId;
	rows->ExecProcNode = read_at_its_command;
	caller_context = MemoryContextSwitchTo(TopMemoryContext);
	with_queries_read = lcons(read, with_queries_read);
	MemoryContextSwitchTo(caller_context);
	return false;
}

static bool
locking_walker(PlanState *node, void *context)
{
	return node != NULL && (IsA(node, LockRowsState) || planstate_tree_walker(node, locking_walker, context));
}

static TupleTableSlot *
read_at_its_command(PlanState *rows)
{
	EState	   *estate = rows->state;
	CommandId	command_read_at = estate->es_snapshot->curcid;
	CommandId	command_of_the_caller = estate->es_output_cid;
	WithQueryRead *read = NULL;
	TupleTableSlot *row;
	ListCell   *cell;

	foreach(cell, with_queries_read)
	{
		read = lfirst(cell);
		if (read->rows == rows)
			break;
	}
	if (read->command == InvalidCommandId)
		read->command = *read->command_now;
	estate->es_snapshot->curcid = read->command;
	estate->es_output_cid = read->command;
	rows->ExecProcNode = read->read_next;
	row = ExecProcNode(rows);
	read->read_next = rows->ExecProcNode;
	rows->ExecProcNode = read_at_its_command;
	estate->es_output_cid = command_of_the_caller;
	estate->es_snapshot->curcid = command_read_at;
	return row;
}

static void
forget_with_queries_of(void *estate)
{
	ListCell   *cell;

	foreach(cell, with_queries_read)
	{
		if (((WithQueryRead *) lfirst(cell))->rows->state == estate)
			with_queries_read = foreach_delete_current(with_queries_read, cell);
	}
}

static bool
write_read_walker(PlanState *node, void *context)
{
	if (node == NULL)
		return false;
	if (IsA(node, CteScanState))
	{
		CteScanState *reader = (CteScanState *) node;

		if (!IsA(reader->cteplanstate, ModifyTableState))
			return write_read_walker(reader->cteplanstate, context);
		read_to_the_end(reader);
		return false;
	}
	return planstate_tree_walker(node, write_read_walker, context);
}

static void
read_to_the_end(CteScanState *reader)
{
	CteScanState *leader = reader->leader;
	MemoryContext caller_context;
	TupleTableSlot *row;
	bool		tells_places = is_write_marked(leader->cteplanstate, leader->ss.ps.state, CMD_UPDATE, MOVED_MARK_WITH_PLACES);

	if (leader->eof_cte)
		return;
	caller_context = MemoryContextSwitchTo(leader->ss.ps.state->es_query_cxt);
	tuplestore_select_read_pointer(leader->cte_table, tuplestore_alloc_read_pointer(leader->cte_table, 0));
	for (row = ExecProcNode(leader->cteplanstate); !TupIsNull(row); row = ExecProcNode(leader->cteplanstate))
	{
		tuplestore_puttupleslot(leader->cte_table, row);
		if (tells_places)
			rowbranch_note_moved_row(leader->ss.ps.state, RelationGetRelid(castNode(ModifyTableState, leader->cteplanstate)->resultRelInfo->ri_RelationDesc), row);
	}
	leader->eof_cte = true;
	MemoryContextSwitchTo(caller_context);
}

static bool
is_write_marked(PlanState *node, EState *estate, CmdType operation, const char *mark)
{
	ModifyTable *plan;

	if (node == NULL || !IsA(node, ModifyTableState))
		return false;
	plan = (ModifyTable *) node->plan;
	return plan->operation == operation && list_length(plan->resultRelations) == 1 &&
		is_marked(exec_rt_fetch(linitial_int(plan->resultRelations), estate), mark);
}

static void
run_claim(ModifyTableState *claim, EState *estate, CommandId claim_command)
{
	CommandId	statement_command = estate->es_output_cid;
	RowbranchWriteKind write_of_the_statement = rowbranch_statement.writes;
	MemoryContext caller_context = MemoryContextSwitchTo(estate->es_query_cxt);

	(void) write_read_walker(&claim->ps, NULL);
	estate->es_snapshot->curcid = claim_command;
	estate->es_output_cid = claim_command;
	rowbranch_note_a_command_that_copies(claim_command);
	rowbranch_statement.writes = ROWS_ARE_COPIED;
	copy_every_row(claim);
	CommandCounterIncrement();
	rowbranch_statement.writes = write_of_the_statement;
	estate->es_snapshot->curcid = statement_command;
	estate->es_output_cid = statement_command;
	rowbranch_copies_made++;
	MemoryContextSwitchTo(caller_context);
}

static void
copy_every_row(ModifyTableState *claim)
{
	PG_TRY();
	{
		while (!TupIsNull(ExecProcNode(&claim->ps)))
			;
	}
	PG_CATCH();
	{
		if (geterrcode() != ERRCODE_CARDINALITY_VIOLATION || !is_written_by(claim, claim->resultRelInfo->ri_onConflict->oc_Existing))
			PG_RE_THROW();
		MemoryContextSwitchTo(claim->ps.state->es_query_cxt);
		FlushErrorState();
		refuse_another_row(rowbranch_table_of_the_layer(claim->resultRelInfo->ri_RelationDesc));
	}
	PG_END_TRY();
}

static bool
is_written_by(ModifyTableState *claim, TupleTableSlot *row_met)
{
	bool		is_null;

	return !TupIsNull(row_met) &&
		DatumGetCommandId(slot_getsysattr(row_met, MinCommandIdAttributeNumber, &is_null)) == claim->ps.state->es_output_cid;
}

static void
refuse_another_row(Oid table_oid)
{
	char	   *table = quote_qualified_identifier(get_namespace_name(get_rel_namespace(table_oid)), get_rel_name(table_oid));

	ereport(ERROR,
			(errcode(ERRCODE_UNIQUE_VIOLATION),
			 errmsg("a row of table %s has the value of another row of the branch under a unique index that is being dropped or made", table),
			 errhint("If no statement is dropping an index of the table any more, change the value of that other row in a statement of its own. Or drop the index, where the table has it, and run REINDEX TABLE CONCURRENTLY %s.", table)));
}

static void
copy_rows_as_they_are_stored(ModifyTableState *claim)
{
	EState	   *estate = claim->ps.state;
	ResultRelInfo *written = claim->resultRelInfo;
	MemoryContext caller_context = MemoryContextSwitchTo(estate->es_query_cxt);

	written->ri_GeneratedExprsI = palloc0_array(ExprState *, RelationGetDescr(written->ri_RelationDesc)->natts);
	written->ri_NumGeneratedNeededI = 1;
	written->ri_newTupleSlot = table_slot_create(written->ri_RelationDesc, &estate->es_tupleTable);
	written->ri_projectNewInfoValid = true;
	MemoryContextSwitchTo(caller_context);
}

static TupleTableSlot *
compute_at_statement_command(PlanState *rows)
{
	EState	   *estate = rows->state;
	CommandId	claim_command = estate->es_output_cid;
	TupleTableSlot *row;

	estate->es_output_cid = estate->es_snapshot->curcid;
	if (rows->instrument)
		InstrStartNode(rows->instrument);
	row = rows->ExecProcNodeReal(rows);
	if (rows->instrument)
		InstrStopNode(rows->instrument, TupIsNull(row) ? 0.0 : 1.0);
	estate->es_output_cid = claim_command;
	return row;
}

static bool
is_claim(ModifyTableState *writer, EState *estate)
{
	ModifyTable *plan = (ModifyTable *) writer->ps.plan;
	RangeTblEntry *target;

	if (plan->operation != CMD_INSERT || plan->canSetTag || list_length(plan->resultRelations) != 1)
		return false;
	target = exec_rt_fetch(linitial_int(plan->resultRelations), estate);
	return is_marked_as_a_claim(target);
}

static bool
is_marked_as_a_claim(RangeTblEntry *target)
{
	return is_marked(target, CLAIM_MARK) || is_marked(target, LOCK_CLAIM_MARK) || is_marked(target, CLAIM_OF_A_TRUNCATE_MARK);
}

static bool
is_claim_ahead_of_lock(ModifyTableState *claim, EState *estate)
{
	return is_marked(exec_rt_fetch(linitial_int(((ModifyTable *) claim->ps.plan)->resultRelations), estate), LOCK_CLAIM_MARK);
}

static bool
is_marked(RangeTblEntry *reference, const char *mark)
{
	return reference->eref != NULL && strncmp(reference->eref->aliasname, mark, strlen(mark)) == 0;
}

static int
column_count_of(Oid relation_oid)
{
	HeapTuple	class_tuple = SearchSysCache1(RELOID, ObjectIdGetDatum(relation_oid));
	int			column_count;

	if (!HeapTupleIsValid(class_tuple))
		elog(ERROR, "cache lookup failed for relation %u", relation_oid);
	column_count = ((Form_pg_class) GETSTRUCT(class_tuple))->relnatts;
	ReleaseSysCache(class_tuple);
	return column_count;
}

static bool
is_on_branch(void)
{
	if (!branch_is_set_by_a_statement && (IsLogicalWorker() || am_walsender))
		return false;
	return is_a_branch_named();
}

static bool
is_a_branch_named(void)
{
	return session_branch != NULL && session_branch[0] != '\0' && strcmp(session_branch, "main") != 0;
}

char *
rowbranch_name_of_the_branch_at(int32 layer)
{
	Relation	branch_list = table_open(get_relname_relid("branch_list", get_namespace_oid("rowbranch", false)), AccessShareLock);
	ScanKeyData layer_is;
	SysScanDesc listed_branches;
	HeapTuple	listed;
	char	   *name = NULL;

	ScanKeyInit(&layer_is, BRANCH_LIST_LAYER, BTEqualStrategyNumber, F_INT4EQ, Int32GetDatum(layer));
	listed_branches = systable_beginscan(branch_list, InvalidOid, false, NULL, 1, &layer_is);
	listed = systable_getnext(listed_branches);
	if (HeapTupleIsValid(listed))
	{
		bool		is_null;

		name = TextDatumGetCString(heap_getattr(listed, BRANCH_LIST_NAME, RelationGetDescr(branch_list), &is_null));
	}
	systable_endscan(listed_branches);
	table_close(branch_list, AccessShareLock);
	return name;
}

const char *
rowbranch_branch_of_the_session(void)
{
	return is_on_branch() ? session_branch : NULL;
}

bool
rowbranch_is_enabled_table(Oid table_oid)
{
	Oid			storage_namespace = get_namespace_oid("rowbranch_storage", true);
	Oid			layer_oid;
	char		layer_name[NAMEDATALEN];

	note_the_storage(storage_namespace);
	if (!OidIsValid(*storage_the_branch_is_of))
		*storage_the_branch_is_of = storage_last_seen;
	if (is_on_branch() && table_oid >= FirstNormalObjectId && !creating_extension && *storage_the_branch_is_of != storage_namespace)
		ereport(ERROR,
				(errcode(MAKE_SQLSTATE('R', 'B', '4', '0', '4')),
				 errmsg("branch \"%s\" does not exist", session_branch),
				 errdetail("The extension that this session has used was dropped.")));
	if (!OidIsValid(storage_namespace))
		return false;
	snprintf(layer_name, sizeof(layer_name), "layer_%u", table_oid);
	layer_oid = get_relname_relid(layer_name, storage_namespace);
	if (rowbranch_is_bound_to_table(layer_oid, table_oid))
		return true;
	if (OidIsValid(layer_oid) && is_on_branch() && was_kept_beside(table_oid))
		refuse_table_left_behind(table_oid);
	return false;
}

static bool
was_kept_beside(Oid table_oid)
{
	Relation	kept_beside = table_open(get_relname_relid("kept_beside", get_namespace_oid("rowbranch", false)), AccessShareLock);
	ScanKeyData table_is;
	SysScanDesc scan;
	bool		was_kept;

	ScanKeyInit(&table_is, 1, BTEqualStrategyNumber, F_OIDEQ, ObjectIdGetDatum(table_oid));
	scan = systable_beginscan(kept_beside, RelationGetPrimaryKeyIndex(kept_beside, false), true, NULL, 1, &table_is);
	was_kept = HeapTupleIsValid(systable_getnext(scan));
	systable_endscan(scan);
	table_close(kept_beside, AccessShareLock);
	return was_kept;
}

static void
refuse_table_left_behind(Oid table_oid)
{
	ereport(ERROR,
			(errcode(ERRCODE_OBJECT_NOT_IN_PREREQUISITE_STATE),
			 errmsg("the branches of table \"%s\" did not come through pg_upgrade", get_rel_name(table_oid)),
			 errhint("Drop the branches and tags made before it, those made from another branch first, and enable the table again. It holds the rows of main.")));
}
