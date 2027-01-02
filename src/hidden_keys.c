#include "postgres.h"

#include <math.h>

#include "access/genam.h"
#include "access/htup_details.h"
#include "access/nbtree.h"
#include "access/relation.h"
#include "access/table.h"
#include "access/tableam.h"
#include "access/tupmacs.h"
#include "access/visibilitymap.h"
#include "catalog/index.h"
#include "catalog/namespace.h"
#include "catalog/pg_statistic.h"
#include "catalog/pg_type.h"
#include "common/hashfn.h"
#include "fmgr.h"
#include "funcapi.h"
#include "miscadmin.h"
#include "nodes/nodeFuncs.h"
#include "nodes/supportnodes.h"
#include "nodes/tidbitmap.h"
#include "optimizer/cost.h"
#include "optimizer/optimizer.h"
#include "port/pg_bitutils.h"
#include "storage/bufmgr.h"
#include "storage/lmgr.h"
#include "utils/builtins.h"
#include "utils/datum.h"
#include "utils/fmgroids.h"
#include "utils/guc.h"
#include "utils/lsyscache.h"
#include "utils/memutils.h"
#include "utils/rel.h"
#include "utils/resowner.h"
#include "utils/snapmgr.h"
#include "utils/sortsupport.h"
#include "utils/syscache.h"
#include "utils/typcache.h"
#include "utils/xid8.h"

#include "rowbranch.h"

PG_FUNCTION_INFO_V1(rowbranch_is_inherited);
PG_FUNCTION_INFO_V1(rowbranch_is_inherited_support);
PG_FUNCTION_INFO_V1(rowbranch_only_in_a_read);
PG_FUNCTION_INFO_V1(rowbranch_hidden_keys_read);

#define EXPECTED_ARGUMENT 1
#define RECORDS_ARGUMENT 2
#define RECORDS_LAYER_ARGUMENT 3
#define LAYER_ARGUMENT 4
#define LAYER_ID_ARGUMENT 5
#define PIN_SEQ_ARGUMENT 6
#define PIN_XID_ARGUMENT 7
#define PIN_SNAPSHOT_ARGUMENT 8
#define AT_PIN_ARGUMENT 9
#define FIRST_KEY_ARGUMENT 10
#define RECORD_BORN_XID 1
#define RECORD_BORN_SEQ 2
#define RECORD_DIED_XID 3
#define RECORD_ABSENT 5
#define RECORD_LAYER 6
#define RECORDS 0
#define LAYER 1
#define SHORTEST_WINDOW 32
#define LONGEST_WINDOW 1024
#define WINDOW_BYTES 131072
#define KEYS_IN_ORDER_BEFORE_A_WINDOW 4
#define MOST_KEYS_IN_ORDER_ASKED_FOR 4096
#define STRAYS_BEFORE_A_WINDOW_IS_LEFT 4
#define KEYS_READ_FOR_ONE_PROBE 8
#define CALLS_BEFORE_A_SET_IS_WEIGHED 32
#define SHARE_OF_A_PASS_LOOKED_FOR_FIRST 0.125
#define COST_OF_A_PROBE 25.0
#define COMPARISONS_OF_A_PROBE 10
#define PAGES_OF_A_PROBE 2
#define COST_BESIDE_OTHER_PROCESSES 1.25
#define COST_OF_A_ROW_FETCHED 5.0
#define COST_OF_A_ROW_SCANNED 2.0
#define COST_OF_A_PAGE_SCANNED 4.0
#define COST_OF_A_PLACE_KEPT 0.6
#define COST_OF_ASKING_A_SET 0.5
#define COST_OF_A_KEY_FOUND_IN_A_SET 1.0
#define COST_OF_ASKING_BITS 0.2
#define OPERATORS_FOR_A_COST_OF_ONE 5
#define OPERATORS_FOR_A_ROW 4
#define BYTES_FOR_A_KEY_HELD 12
#define SMALL_BITMAP_BYTES 65536
#define SLOTS_FOR_A_KEY 1.5
#define SLOTS_FOR_A_KEY_OF_A_FEW 4.0
#define FEW_KEYS 8192
#define FEWEST_SLOTS_FOR_A_KEY 1.15
#define MOST_FILLED 0.92
#define FEWEST_SLOTS 64
#define MOST_SLOTS UINT64CONST(1073741824)
#define FEWEST_TAG_BITS 4
#define SAME_TAGS_BEFORE_A_ROW_IS_READ 3
#define EVERY_HASH UINT64CONST(4294967296)
#define NOT_HASHED PG_UINT64_MAX
#define SHARE_BETWEEN_TWO_STATISTICS 0.01
#define SAMPLED_KEYS 16
#define PAGES_REMEMBERED 16384
#define LAST_PAGES_READ 4
#define RECORD_PAGES_SAMPLED 8
#define PAGES_COUNTED 64
#define LEAVES_SAMPLED 32
#define LEAVES_SAMPLED_UNDER_A_PAGE 16
#define STEP_THAT_FOLLOWS_NO_PERIOD 0.6180339887498949
#define LEFT_WITHIN_THE_ERROR 0.05
#define ONLY_PROBES (-2)
#define WINDOWS_AT_ONCE (-3)

typedef enum Answer
{
	NOT_THERE,
	SHOWN,
	HIDDEN,
	BEFORE_THE_WINDOW,
	AFTER_THE_WINDOW,
	NOT_HELD
} Answer;

typedef enum KeyForm
{
	KEY_IS_ONE_NUMBER,
	KEY_IS_ITS_BYTES,
	KEY_IS_COMPARED
} KeyForm;

typedef struct Reader
{
	Relation	relation;
	Relation	index;
	IndexScanDesc scan;
	TupleTableSlot *row;
	Buffer		visible_map;
	bool		has_compared;
	ScanDirection direction;
	int			conditions_count;
	ScanKeyData conditions[INDEX_MAX_KEYS + 1];
	ScanKeyData members[INDEX_MAX_KEYS];
} Reader;

typedef struct Window
{
	bool		is_used;
	ScanDirection direction;
	int			asked_for;
	int			keys_in_order_needed;
	int			strays;
	int			position;
	int			count;
	int			read;
	int			answered;
	int			last_absent;
	Datum	   *keys;
	char	   *found;
	Datum	   *from;
	bool		has_next;
	Datum	   *next;
	char		next_found;
	Datum	   *sought;
	MemoryContext copies;
	MemoryContext copies_of_next;
	MemoryContext copy_of_sought;
} Window;

typedef enum SetForm
{
	KEYS_ARE_BITS,
	KEYS_ARE_NUMBERS,
	KEYS_ARE_PLACES_OF_ROWS
} SetForm;

typedef struct KeySet
{
	SetForm		form;
	uint64		count;
	Size		bytes;
	bool		tells_shown;
	uint64		first_bit;
	uint64		bits;
	bool		has_zero;
	int			slot_bytes;
	int			place_bits;
	BlockNumber blocks;
	uint64		slots;
	uint64		hashes_held;
	uint64		slots_for_a_hash;
	char		kept[FLEXIBLE_ARRAY_MEMBER];
} KeySet;

typedef struct HeldSet
{
	RowbranchSetName name;
	MemoryContext query;
	CommandId	command;
	uint64		copies_made;
	MemoryContext context;
	ResourceOwner owner;
	int			shared_at;
	bool		is_built_here;
	bool		is_settled;
	bool		is_full;
	uint64		met;
	KeySet	   *keys;
	dsm_segment *segment;
	AttrNumber	column_of_the_layer;
	AttrNumber	columns[INDEX_MAX_KEYS];
	Relation	relation;
	Buffer		page;
	BlockNumber block;
	Buffer	   *pages_seen_in;
	MemoryContextCallback forget;
	struct HeldSet *next;
} HeldSet;

typedef enum Pass
{
	THROUGH_THE_INDEX,
	THROUGH_THE_ROWS_OF_THE_LAYER,
	THROUGH_THE_TABLE
} Pass;

typedef struct Side
{
	bool		is_there;
	Oid			relation_oid;
	Oid			index_oid;
	bool		by_layer;
	int32		layer_id;
	AttrNumber	died_seq_in_index;
	Reader		probe;
	Reader		in_order;
	Window		window;
	double		cost_of_looking;
	double		cost_when_last_weighed;
	double		keys_met;
	HeldSet    *held;
} Side;

typedef struct Inherited
{
	int64		pin_seq;
	uint64		pin_xid;
	Datum		pin_snapshot;
	bool		at_pin;
	int			keys;
	int			width;
	KeyForm		form;
	bool		has_references;
	bool		can_read_keys;
	bool		can_hold_keys;
	double		cost_of_a_comparison;
	double		cost_of_a_probe;
	Oid			key_types[INDEX_MAX_KEYS];
	int			packed_bytes[INDEX_MAX_KEYS];
	RegProcedure equal[INDEX_MAX_KEYS];
	RegProcedure not_less[INDEX_MAX_KEYS];
	RegProcedure not_more[INDEX_MAX_KEYS];
	Oid			collations[INDEX_MAX_KEYS];
	SortSupportData order[INDEX_MAX_KEYS];
	FmgrInfo	hash[INDEX_MAX_KEYS];
	CompactAttribute columns[INDEX_MAX_KEYS];
	bool		nothing_hidden;
	bool		has_every_set;
	bool		compares_by_fixed_names;
	bool		asks_no_row;
	double		expected;
	bool		expects_repeated_scans;
	double		asked;
	double		probes;
	double		asked_by_earlier_scans;
	double		asked_before_sets_are_weighed;
	double		asked_when_last_weighed;
	bool		has_last;
	Datum		last[INDEX_MAX_KEYS];
	MemoryContext copy_of_last;
	int			keys_in_order;
	ScanDirection way;
	bool		is_in_a_gap;
	Datum	   *gap_from;
	Datum	   *gap_to;
	Side		sides[2];
	MemoryContext context;
	MemoryContext scratch;
	int			calls_since_reset;
	MemoryContext query;
	CommandId	command;
	uint64		copies_made;
	ResourceOwner owner;
	MemoryContextCallback forget;
	struct Inherited *next;
} Inherited;

typedef struct LayerEnd
{
	BlockNumber leaf;
	int			item;
	int			items;
	BlockNumber above;
	int			child;
	double		place;
} LayerEnd;

typedef struct LayerCounted
{
	uint64		plan;
	Oid			relation_oid;
	int32		layer_id;
	double		entries;
	double		share_in_the_table;
} LayerCounted;

typedef struct KeysRead
{
	int64		probes;
	int64		windows;
	int64		keys_in_order;
	int64		keys_whole;
	int64		sets;
	int64		bytes;
	int64		sets_in_part;
} KeysRead;

int			rowbranch_probes_before_hash = -1;

static uint64 plans_begun = 0;
static LayerCounted layers_counted[64];
static Inherited *live = NULL;
static HeldSet *held_sets = NULL;
static bool is_registered = false;
static KeysRead of_the_statement;

static Inherited *begin_inherited(FunctionCallInfo fcinfo);
static void expect_only_this_scan(Inherited *state);
static Inherited *shared_with(FunctionCallInfo fcinfo);
static void begin_side(Inherited *state, int side, Oid relation_oid, bool by_layer, int32 layer_id);
static Oid	table_beside(Oid storage_oid);
static AttrNumber column_of_index(Oid index_oid, AttrNumber column);
static Oid	key_index_of(Oid relation_oid);
static void describe_keys(Inherited *state, FmgrInfo *called);
static int	bytes_when_packed(Oid type);
static uint64 packed(Inherited *state, const Datum *columns);
static void forget_inherited(void *arg);
static bool is_hidden_by_looking(Inherited *state, const Datum *columns, Datum *key);
static bool needs_the_order(Inherited *state);
static bool is_looked_up_in_order(Side *looked_in);
static void note_order(Inherited *state, Datum *key);
static Answer ask_side(Inherited *state, int side, const Datum *columns, Datum *key);
static bool is_still_in_the_gap(Inherited *state, const Datum *key);
static void note_a_gap(Inherited *state);
static void begin_window(Inherited *state, int side, const Datum *columns, Datum *key);
static void seek(Inherited *state, Side *looked_in, const Datum *columns);
static void turn_reader(Inherited *state, Side *looked_in);
static void compare_once(ScanKey conditions, int count);
static void read_window(Inherited *state, int side);
static void keep_in_window(Inherited *state, Window *window, const Datum *key, char found);
static void copy_key(Inherited *state, MemoryContext into, Datum *copy, const Datum *key);
static void move_window(Inherited *state, int side, const Datum *columns, const Datum *key);
static Answer ask_window(Inherited *state, int side, const Datum *columns, Datum *key);
static Answer look_in_window(Inherited *state, Window *window, const Datum *key);
static int	order_in_window(Inherited *state, Window *window, const Datum *left, const Datum *right);
static int	compare_keys(Inherited *state, const Datum *left, const Datum *right);
static Answer probe(Inherited *state, int side, const Datum *columns);
static bool index_tells_it_died_after(Inherited *state, int side, Reader *reader, ItemPointer place);
static ItemPointer next_place(Inherited *state, Reader *reader, ScanDirection direction);
static Answer next_key(Inherited *state, int side, Reader *reader, ScanDirection direction, Datum *key, bool *is_there);
static Answer meaning_of(Inherited *state, TupleTableSlot *record);
static bool is_after_pin(Inherited *state, TupleTableSlot *record, AttrNumber xid_attno, AttrNumber seq_attno);
static void open_reader(Inherited *state, int side, Reader *reader, int key_conditions, bool wants_keys);
static void close_reader(Reader *reader);
static void close_readers(Inherited *state);
static void note_released(ResourceReleasePhase phase, bool is_commit, bool is_top_level, void *arg);
static void weigh_sets(Inherited *state);
static bool is_worth_a_pass(Inherited *state, int side);
static double share_that_fits(double keys, bool is_shared);
static Size memory_of_a_set(bool is_shared);
static double entries_of_side(Side *looked_in, bool is_planned);
static double keys_wanted(Inherited *state, int side, double entries, bool *is_told);
static Pass cheapest_pass(Inherited *state, int side, double entries, double *cost);
static void hold_set(Inherited *state, int side, bool may_be_built, bool may_wait);
static HeldSet *set_of_this_process(Inherited *state, const RowbranchSetName *name);
static HeldSet *begin_set(Inherited *state, const RowbranchSetName *name, Side *looked_in);
static void forget_held_set(void *arg);
static void let_go_of_set(HeldSet *held);
static dsm_segment *segment_in_this_process(dsm_handle handle);
static void leave_segment(HeldSet *held);
static void build_set(Inherited *state, int side, HeldSet *held);
static RowbranchSetName name_of_set(Inherited *state, int side);
static bool is_same_set(const RowbranchSetName *one, const RowbranchSetName *other);
static bool choose_form(Inherited *state, int side, double entries, bool is_told, Size left, KeySet *chosen);
static void find_ends(Inherited *state, int side, uint64 *first, uint64 *last);
static void make_room(HeldSet *held, const KeySet *chosen);
static void collect_keys(Inherited *state, int side, HeldSet *held, Pass pass);
static void collect_from_the_index(Inherited *state, int side, HeldSet *held);
static void collect_from_rows(Inherited *state, int side, HeldSet *held, Pass pass);
static TIDBitmap *places_in_the_layer(Side *looked_in);
static void add_row(Inherited *state, int side, HeldSet *held, TupleTableSlot *row);
static void add_key(Inherited *state, HeldSet *held, const Datum *key, Answer found, ItemPointer place);
static bool add_number(KeySet *keys, uint64 number);
static bool add_place(Inherited *state, HeldSet *held, const Datum *key, bool is_shown, ItemPointer place);
static uint64 slot_at(const KeySet *keys, uint64 slot);
static uint64 tag_of(const KeySet *keys, uint32 hash);
static uint32 hash_key(Inherited *state, const Datum *key);
static uint32 hash_of_bytes(Datum value, const CompactAttribute *column);
static Answer ask_sets(Inherited *state, const Datum *key);
static Answer ask_set(Inherited *state, HeldSet *held, const Datum *key, uint64 *hash_of_the_key);
static Answer ask_places(Inherited *state, HeldSet *held, const Datum *key, uint64 *hash_of_the_key);
static bool is_key_of_row(Inherited *state, HeldSet *held, uint64 number, const Datum *key);
static void go_to_page(HeldSet *held, BlockNumber block);
static double share_hidden(List *arguments);
static Datum argument_of(List *arguments, int argument, bool *is_there);
static double rows_of(Oid relation_oid);
static LayerCounted *counted_for_the_plan(Oid relation_oid, int32 layer_id);
static double entries_of_layer(Oid relation_oid, int32 layer_id);
static LayerEnd end_of_layer(Relation index, int32 layer_id, bool is_end);
static double entries_between(Relation index, LayerEnd *start, LayerEnd *end);
static int	items_of_leaf(Relation index, BlockNumber leaf);
static double keys_died_after(Oid records_oid, int64 pin_seq, int keys);
static double share_above(Oid relation_oid, AttrNumber attno, int64 bound);
static double share_new_after(Oid records_oid, int32 layer_id, int64 pin_seq);
static double different_values(Oid relation_oid, AttrNumber attno, double rows);
static double share_left(double by_the_layer, double by_records, Oid records, Oid layer, int32 layer_id, int keys);
static Oid	primary_key_of(Oid relation_oid);
static double share_of_layer_keys_in(Oid table_oid, Oid index_oid, Oid layer_oid, int32 layer_id, int keys);
static bool key_at(Relation index, double place, Datum *key, int keys);

Datum
rowbranch_is_inherited(PG_FUNCTION_ARGS)
{
	Inherited  *state = fcinfo->flinfo->fn_extra;
	Datum		columns[INDEX_MAX_KEYS];
	Datum		number;
	Datum	   *key = columns;
	bool		is_hidden;
	int			settings_level = 0;
	MemoryContext caller;

	if (state == NULL)
		state = begin_inherited(fcinfo);
	if (state->nothing_hidden)
		PG_RETURN_BOOL(true);
	state->asked++;
	for (int i = 0; i < state->keys; i++)
		columns[i] = PG_GETARG_DATUM(FIRST_KEY_ARGUMENT + i);
	if (state->form == KEY_IS_ONE_NUMBER)
	{
		number = UInt64GetDatum(packed(state, columns));
		key = &number;
		if (state->asks_no_row)
			PG_RETURN_BOOL(ask_sets(state, key) != HIDDEN);
	}
	if (state->compares_by_fixed_names)
		settings_level = rowbranch_begin_fixed_names();
	caller = MemoryContextSwitchTo(state->scratch);
	if (state->has_every_set)
		is_hidden = ask_sets(state, key) == HIDDEN;
	else
		is_hidden = is_hidden_by_looking(state, columns, key);
	MemoryContextSwitchTo(caller);
	if (state->compares_by_fixed_names)
		AtEOXact_GUC(false, settings_level);
	if (++state->calls_since_reset >= 256)
	{
		state->calls_since_reset = 0;
		MemoryContextReset(state->scratch);
	}
	PG_RETURN_BOOL(!is_hidden);
}

Datum
rowbranch_only_in_a_read(PG_FUNCTION_ARGS)
{
	ereport(ERROR,
			(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
			 errmsg("function \"%s\" is called only by a read of a branch", get_func_name(fcinfo->flinfo->fn_oid))));
	PG_RETURN_NULL();
}

Datum
rowbranch_hidden_keys_read(PG_FUNCTION_ARGS)
{
	TupleDesc	columns;
	Datum		values[7];
	bool		nulls[7] = {false};

	rowbranch_only_the_extension_body("hidden_keys_read");
	if (get_call_result_type(fcinfo, NULL, &columns) != TYPEFUNC_COMPOSITE)
		elog(ERROR, "return type must be a row type");
	values[0] = Int64GetDatum(of_the_statement.probes);
	values[1] = Int64GetDatum(of_the_statement.windows);
	values[2] = Int64GetDatum(of_the_statement.keys_in_order);
	values[3] = Int64GetDatum(of_the_statement.keys_whole);
	values[4] = Int64GetDatum(of_the_statement.sets);
	values[5] = Int64GetDatum(of_the_statement.bytes);
	values[6] = Int64GetDatum(of_the_statement.sets_in_part);
	PG_RETURN_DATUM(HeapTupleGetDatum(heap_form_tuple(BlessTupleDesc(columns), values, nulls)));
}

static Inherited *
begin_inherited(FunctionCallInfo fcinfo)
{
	MemoryContext caller;
	Inherited  *state = shared_with(fcinfo);
	double		expected = PG_ARGISNULL(EXPECTED_ARGUMENT) ? 0 : PG_GETARG_FLOAT8(EXPECTED_ARGUMENT);

	if (state != NULL)
	{
		if (state->asked - state->asked_by_earlier_scans >= CALLS_BEFORE_A_SET_IS_WEIGHED)
			expect_only_this_scan(state);
		state->expected += fabs(expected);
		state->expects_repeated_scans |= expected < 0;
		fcinfo->flinfo->fn_extra = state;
		return state;
	}
	if (live == NULL)
		memset(&of_the_statement, 0, sizeof(of_the_statement));
	caller = MemoryContextSwitchTo(fcinfo->flinfo->fn_mcxt);
	state = palloc0_object(Inherited);
	state->query = fcinfo->flinfo->fn_mcxt;
	state->command = GetActiveSnapshot()->curcid;
	state->copies_made = rowbranch_copies_made;
	state->context = AllocSetContextCreate(fcinfo->flinfo->fn_mcxt, "keys hidden from a branch", ALLOCSET_DEFAULT_SIZES);
	state->scratch = AllocSetContextCreate(state->context, "key looked up", ALLOCSET_SMALL_SIZES);
	state->pin_seq = PG_ARGISNULL(PIN_SEQ_ARGUMENT) ? 0 : PG_GETARG_INT64(PIN_SEQ_ARGUMENT);
	state->pin_xid = PG_ARGISNULL(PIN_XID_ARGUMENT) ? 0 : U64FromFullTransactionId(PG_GETARG_FULLTRANSACTIONID(PIN_XID_ARGUMENT));
	state->pin_snapshot = PG_ARGISNULL(PIN_SNAPSHOT_ARGUMENT) ? (Datum) 0 : datumCopy(PG_GETARG_DATUM(PIN_SNAPSHOT_ARGUMENT), false, -1);
	state->at_pin = PG_GETARG_BOOL(AT_PIN_ARGUMENT);
	state->keys = PG_NARGS() - FIRST_KEY_ARGUMENT;
	state->expected = fabs(expected);
	state->expects_repeated_scans = expected < 0;
	if (!PG_ARGISNULL(RECORDS_ARGUMENT))
		begin_side(state, RECORDS, PG_GETARG_OID(RECORDS_ARGUMENT), !PG_ARGISNULL(RECORDS_LAYER_ARGUMENT),
				   PG_ARGISNULL(RECORDS_LAYER_ARGUMENT) ? 0 : PG_GETARG_INT32(RECORDS_LAYER_ARGUMENT));
	if (!PG_ARGISNULL(LAYER_ARGUMENT))
		begin_side(state, LAYER, PG_GETARG_OID(LAYER_ARGUMENT), true, PG_GETARG_INT32(LAYER_ID_ARGUMENT));
	state->nothing_hidden = !state->sides[RECORDS].is_there && !state->sides[LAYER].is_there;
	if (!state->nothing_hidden)
	{
		describe_keys(state, fcinfo->flinfo);
		state->compares_by_fixed_names = rowbranch_compares_keys_by_fixed_names(table_beside(state->sides[state->sides[LAYER].is_there ? LAYER : RECORDS].relation_oid));
	}
	if (!is_registered)
	{
		RegisterResourceReleaseCallback(note_released, NULL);
		is_registered = true;
	}
	state->next = live;
	live = state;
	state->forget.func = forget_inherited;
	state->forget.arg = state;
	MemoryContextRegisterResetCallback(state->context, &state->forget);
	fcinfo->flinfo->fn_extra = state;
	MemoryContextSwitchTo(caller);
	return state;
}

static void
expect_only_this_scan(Inherited *state)
{
	state->asked_by_earlier_scans = state->asked;
	state->expected = state->asked;
	state->expects_repeated_scans = false;
	state->asked_when_last_weighed = 0;
	if (rowbranch_probes_before_hash == -1)
		state->asked_before_sets_are_weighed = state->asked + CALLS_BEFORE_A_SET_IS_WEIGHED;
}

static Inherited *
shared_with(FunctionCallInfo fcinfo)
{
	Oid			records = PG_ARGISNULL(RECORDS_ARGUMENT) ? InvalidOid : PG_GETARG_OID(RECORDS_ARGUMENT);
	int32		records_layer = PG_ARGISNULL(RECORDS_LAYER_ARGUMENT) ? 0 : PG_GETARG_INT32(RECORDS_LAYER_ARGUMENT);
	Oid			layer = PG_ARGISNULL(LAYER_ARGUMENT) ? InvalidOid : PG_GETARG_OID(LAYER_ARGUMENT);
	int32		layer_id = PG_ARGISNULL(LAYER_ID_ARGUMENT) ? 0 : PG_GETARG_INT32(LAYER_ID_ARGUMENT);

	for (Inherited *state = live; state != NULL; state = state->next)
	{
		if (state->query == fcinfo->flinfo->fn_mcxt && state->command == GetActiveSnapshot()->curcid && state->copies_made == rowbranch_copies_made &&
			state->sides[RECORDS].relation_oid == records && state->sides[RECORDS].layer_id == records_layer &&
			state->sides[LAYER].relation_oid == layer && state->sides[LAYER].layer_id == layer_id &&
			state->pin_seq == (PG_ARGISNULL(PIN_SEQ_ARGUMENT) ? 0 : PG_GETARG_INT64(PIN_SEQ_ARGUMENT)) &&
			state->at_pin == PG_GETARG_BOOL(AT_PIN_ARGUMENT))
			return state;
	}
	return NULL;
}

static void
begin_side(Inherited *state, int side, Oid relation_oid, bool by_layer, int32 layer_id)
{
	Side	   *looked_in = &state->sides[side];
	Relation	relation = table_open(relation_oid, AccessShareLock);

	looked_in->relation_oid = relation_oid;
	looked_in->by_layer = by_layer;
	looked_in->layer_id = layer_id;
	looked_in->is_there = RelationGetNumberOfBlocks(relation) > 0;
	looked_in->window.keys_in_order_needed = rowbranch_probes_before_hash == WINDOWS_AT_ONCE ? 0 : KEYS_IN_ORDER_BEFORE_A_WINDOW;
	table_close(relation, NoLock);
	if (!looked_in->is_there)
		return;
	looked_in->index_oid = key_index_of(relation_oid);
	if (side == RECORDS)
		looked_in->died_seq_in_index = column_of_index(looked_in->index_oid, RECORD_DIED_SEQ);
}

static AttrNumber
column_of_index(Oid index_oid, AttrNumber column)
{
	Relation	index = index_open(index_oid, NoLock);
	AttrNumber	place = InvalidAttrNumber;

	for (int i = 0; i < index->rd_index->indnatts; i++)
	{
		if (index->rd_index->indkey.values[i] == column)
			place = i + 1;
	}
	index_close(index, NoLock);
	return place;
}

static Oid
table_beside(Oid storage_oid)
{
	return atooid(strrchr(get_rel_name(storage_oid), '_') + 1);
}

static Oid
key_index_of(Oid relation_oid)
{
	char	   *relation_name = get_rel_name(relation_oid);
	Oid			index_oid;

	if (strncmp(relation_name, "layer_", strlen("layer_")) == 0)
	{
		Relation	relation = table_open(relation_oid, NoLock);

		RelationGetIndexList(relation);
		index_oid = RelationGetPrimaryKeyIndex(relation, false);
		table_close(relation, NoLock);
	}
	else
		index_oid = get_relname_relid(psprintf("%s_key", relation_name), get_rel_namespace(relation_oid));
	if (!OidIsValid(index_oid))
		elog(ERROR, "no index on the key of %u", relation_oid);
	LockRelationOid(index_oid, AccessShareLock);
	return index_oid;
}

HeapTuple
rowbranch_statistics_in_the_table(Oid storage_oid, AttrNumber attnum)
{
	Oid			table_oid = table_beside(storage_oid);

	return SearchSysCache3(STATRELATTINH, ObjectIdGetDatum(table_oid), Int16GetDatum(get_attnum(table_oid, get_attname(storage_oid, attnum, false))), BoolGetDatum(false));
}

static void
describe_keys(Inherited *state, FmgrInfo *called)
{
	Side	   *described = state->sides[LAYER].is_there ? &state->sides[LAYER] : &state->sides[RECORDS];
	Relation	index = index_open(described->index_oid, NoLock);
	int			bytes = 0;
	bool		is_costly = false;

	state->can_read_keys = true;
	state->can_hold_keys = rowbranch_probes_before_hash >= -1;
	state->asked_before_sets_are_weighed = rowbranch_probes_before_hash == -1 ? CALLS_BEFORE_A_SET_IS_WEIGHED : HUGE_VAL;
	for (int i = 0; i < state->keys; i++)
	{
		int			column = i + (described->by_layer ? 1 : 0);
		Oid			type = getBaseType(get_fn_expr_argtype(called, FIRST_KEY_ARGUMENT + i));
		Oid			family = index->rd_opfamily[column];
		Oid			opclass_type = index->rd_opcintype[column];
		TypeCacheEntry *entry = lookup_type_cache(type, TYPECACHE_EQ_OPR_FINFO | TYPECACHE_HASH_PROC_FINFO);

		state->key_types[i] = type;
		state->collations[i] = index->rd_indcollation[column];
		state->columns[i] = *TupleDescCompactAttr(RelationGetDescr(index), column);
		state->equal[i] = entry->eq_opr_finfo.fn_oid;
		state->not_less[i] = get_opcode(get_opfamily_member(family, opclass_type, opclass_type, BTGreaterEqualStrategyNumber));
		state->not_more[i] = get_opcode(get_opfamily_member(family, opclass_type, opclass_type, BTLessEqualStrategyNumber));
		state->order[i].ssup_cxt = state->context;
		state->order[i].ssup_collation = state->collations[i];
		state->order[i].ssup_attno = column + 1;
		PrepareSortSupportFromIndexRel(index, false, &state->order[i]);
		state->has_references |= !entry->typbyval;
		state->can_read_keys &= type != NAMEOID && (state->keys > 1 || (OidIsValid(state->not_less[i]) && OidIsValid(state->not_more[i])));
		if (OidIsValid(entry->hash_proc_finfo.fn_oid))
			fmgr_info_copy(&state->hash[i], &entry->hash_proc_finfo, state->context);
		is_costly |= OidIsValid(state->collations[i]) && state->order[i].ssup_extra != NULL;
		state->packed_bytes[i] = bytes_when_packed(type);
		bytes += state->packed_bytes[i] == 0 ? sizeof(uint64) + 1 : state->packed_bytes[i];
	}
	if (bytes <= sizeof(uint64))
		state->form = KEY_IS_ONE_NUMBER;
	else
	{
		state->form = _bt_allequalimage(index, false) ? KEY_IS_ITS_BYTES : KEY_IS_COMPARED;
		for (int i = 0; i < state->keys; i++)
		{
			if (state->key_types[i] == BPCHAROID || state->key_types[i] == NAMEOID)
				state->form = KEY_IS_COMPARED;
		}
		for (int i = 0; state->form == KEY_IS_COMPARED && i < state->keys; i++)
			state->can_hold_keys &= OidIsValid(state->hash[i].fn_oid);
	}
	state->cost_of_a_comparison = state->form == KEY_IS_ONE_NUMBER ? 0 : is_costly ? 2.5 : 0.25;
	state->cost_of_a_probe = COST_OF_A_PROBE + COMPARISONS_OF_A_PROBE * state->cost_of_a_comparison;
	if (rowbranch_sets_are_shared())
		state->cost_of_a_probe *= COST_BESIDE_OTHER_PROCESSES;
	state->width = state->form == KEY_IS_ONE_NUMBER ? 1 : state->keys;
	state->copy_of_last = AllocSetContextCreate(state->context, "last key looked up", ALLOCSET_SMALL_SIZES);
	index_close(index, NoLock);
}

static int
bytes_when_packed(Oid type)
{
	switch (type)
	{
		case BOOLOID:
			return 1;
		case INT2OID:
			return 2;
		case INT4OID:
		case OIDOID:
		case DATEOID:
			return 4;
		case INT8OID:
		case TIMEOID:
		case TIMESTAMPOID:
		case TIMESTAMPTZOID:
			return 8;
		default:
			return 0;
	}
}

static uint64
packed(Inherited *state, const Datum *columns)
{
	uint64		number = 0;

	for (int i = 0; i < state->keys; i++)
	{
		switch (state->packed_bytes[i])
		{
			case 1:
				number = (number << 8) | (uint64) DatumGetBool(columns[i]);
				break;
			case 2:
				number = (number << 16) | ((uint16) DatumGetInt16(columns[i]) ^ 0x8000);
				break;
			case 4:
				number = (number << 32) | (state->key_types[i] == OIDOID ? DatumGetObjectId(columns[i]) : ((uint32) DatumGetInt32(columns[i]) ^ 0x80000000));
				break;
			default:
				number = (uint64) DatumGetInt64(columns[i]) ^ UINT64CONST(0x8000000000000000);
		}
	}
	return number;
}

static void
forget_inherited(void *arg)
{
	Inherited **link = &live;

	close_readers(arg);
	while (*link != NULL && *link != arg)
		link = &(*link)->next;
	if (*link != NULL)
		*link = (*link)->next;
}

static bool
is_hidden_by_looking(Inherited *state, const Datum *columns, Datum *key)
{
	Answer		answer = NOT_THERE;

	if (state->can_hold_keys && (state->asked >= state->asked_before_sets_are_weighed || (rowbranch_probes_before_hash >= 0 && state->probes >= rowbranch_probes_before_hash)))
	{
		weigh_sets(state);
		if (state->has_every_set)
			return ask_sets(state, key) == HIDDEN;
	}
	if (state->is_in_a_gap && is_still_in_the_gap(state, key))
		return false;
	if (needs_the_order(state))
		note_order(state, key);
	for (int side = 0; side < 2 && answer == NOT_THERE; side++)
	{
		if (state->sides[side].is_there)
			answer = ask_side(state, side, columns, key);
	}
	if (answer == NOT_THERE && state->sides[RECORDS].is_there && state->sides[LAYER].is_there)
		note_a_gap(state);
	return answer == HIDDEN;
}

static bool
needs_the_order(Inherited *state)
{
	if (!state->can_read_keys || rowbranch_probes_before_hash == ONLY_PROBES || rowbranch_probes_before_hash >= 0)
		return false;
	return is_looked_up_in_order(&state->sides[RECORDS]) || is_looked_up_in_order(&state->sides[LAYER]);
}

static bool
is_looked_up_in_order(Side *looked_in)
{
	return looked_in->is_there && !looked_in->window.is_used && (looked_in->held == NULL || looked_in->held->keys->hashes_held < EVERY_HASH);
}

static void
note_order(Inherited *state, Datum *key)
{
	int			order = state->has_last ? compare_keys(state, key, state->last) : 0;
	ScanDirection way = order >= 0 ? ForwardScanDirection : BackwardScanDirection;

	if (order != 0 || !state->has_last)
	{
		state->keys_in_order = way == state->way ? state->keys_in_order + 1 : 1;
		state->way = way;
	}
	MemoryContextReset(state->copy_of_last);
	copy_key(state, state->copy_of_last, state->last, key);
	state->has_last = true;
}

static Answer
ask_side(Inherited *state, int side, const Datum *columns, Datum *key)
{
	Side	   *looked_in = &state->sides[side];
	Window	   *window = &looked_in->window;
	uint64		hash = NOT_HASHED;
	Answer		answer = looked_in->held == NULL ? NOT_HELD : ask_set(state, looked_in->held, key, &hash);

	if (answer <= HIDDEN)
		return answer;
	if (!window->is_used && needs_the_order(state) && state->keys_in_order >= window->keys_in_order_needed)
		begin_window(state, side, columns, key);
	if (window->is_used)
		answer = ask_window(state, side, columns, key);
	if (answer > HIDDEN)
		answer = probe(state, side, columns);
	if (answer != NOT_THERE)
		looked_in->keys_met++;
	return answer;
}

static bool
is_still_in_the_gap(Inherited *state, const Datum *key)
{
	Window	   *window = &state->sides[RECORDS].window;

	state->is_in_a_gap = (state->gap_to == NULL || order_in_window(state, window, key, state->gap_to) < 0) &&
		order_in_window(state, window, key, state->gap_from) > 0;
	for (int side = 0; side < 2; side++)
		state->sides[side].cost_of_looking += state->cost_of_a_comparison;
	if (!state->is_in_a_gap)
		return false;
	window->answered++;
	state->sides[LAYER].window.answered++;
	return true;
}

static void
note_a_gap(Inherited *state)
{
	Datum	   *from[2];
	Datum	   *to[2];
	bool		is_the_same = true;

	for (int side = 0; side < 2; side++)
	{
		Window	   *window = &state->sides[side].window;

		if (!window->is_used || window->direction != state->sides[RECORDS].window.direction)
			return;
		is_the_same &= window->last_absent == window->position;
		window->last_absent = window->position;
		from[side] = window->position == 0 ? window->from : window->keys + (window->position - 1) * state->width;
		to[side] = window->position < window->count ? window->keys + window->position * state->width : window->has_next ? window->next : NULL;
	}
	if (!is_the_same)
		return;
	state->gap_from = order_in_window(state, &state->sides[RECORDS].window, from[RECORDS], from[LAYER]) >= 0 ? from[RECORDS] : from[LAYER];
	if (to[RECORDS] == NULL || to[LAYER] == NULL)
		state->gap_to = to[RECORDS] == NULL ? to[LAYER] : to[RECORDS];
	else
		state->gap_to = order_in_window(state, &state->sides[RECORDS].window, to[RECORDS], to[LAYER]) <= 0 ? to[RECORDS] : to[LAYER];
	state->is_in_a_gap = true;
}

static void
begin_window(Inherited *state, int side, const Datum *columns, Datum *key)
{
	Side	   *looked_in = &state->sides[side];
	Window	   *window = &looked_in->window;

	if (window->keys == NULL)
	{
		MemoryContext caller = MemoryContextSwitchTo(state->context);

		window->from = palloc_array(Datum, state->width);
		window->next = palloc_array(Datum, state->width);
		window->sought = palloc_array(Datum, state->keys);
		window->keys = palloc_array(Datum, (LONGEST_WINDOW + 1) * state->width);
		window->found = palloc_array(char, LONGEST_WINDOW + 1);
		window->copies = AllocSetContextCreate(state->context, "keys in order", ALLOCSET_SMALL_SIZES);
		window->copies_of_next = AllocSetContextCreate(state->context, "keys in order after them", ALLOCSET_SMALL_SIZES);
		window->copy_of_sought = AllocSetContextCreate(state->context, "first key in order", ALLOCSET_SMALL_SIZES);
		MemoryContextSwitchTo(caller);
	}
	if (looked_in->in_order.relation == NULL)
		open_reader(state, side, &looked_in->in_order, 1, true);
	window->is_used = true;
	window->direction = state->way;
	window->asked_for = SHORTEST_WINDOW;
	window->strays = 0;
	move_window(state, side, columns, key);
}

static void
move_window(Inherited *state, int side, const Datum *columns, const Datum *key)
{
	Side	   *looked_in = &state->sides[side];
	Window	   *window = &looked_in->window;

	seek(state, looked_in, columns);
	looked_in->cost_of_looking += state->cost_of_a_probe;
	MemoryContextReset(window->copies_of_next);
	copy_key(state, window->copies_of_next, window->next, key);
	window->next_found = NOT_THERE;
	read_window(state, side);
}

static void
seek(Inherited *state, Side *looked_in, const Datum *columns)
{
	Window	   *window = &looked_in->window;
	Reader	   *reader = &looked_in->in_order;
	ScanKey		sought = state->keys == 1 ? &reader->conditions[reader->conditions_count - 1] : reader->members;
	bool		is_turned = reader->direction != window->direction;
	MemoryContext caller;

	MemoryContextReset(window->copy_of_sought);
	caller = MemoryContextSwitchTo(window->copy_of_sought);
	for (int i = 0; i < state->keys; i++)
		window->sought[i] = datumCopy(columns[i], state->columns[i].attbyval, state->columns[i].attlen);
	MemoryContextSwitchTo(state->context);
	if (is_turned)
		turn_reader(state, looked_in);
	MemoryContextSwitchTo(caller);
	for (int i = 0; i < state->keys; i++)
		sought[i].sk_argument = window->sought[i];
	if (is_turned)
		compare_once(sought, state->keys);
	reader->direction = window->direction;
	index_rescan(reader->scan, reader->conditions, reader->conditions_count, NULL, 0);
}

static void
turn_reader(Inherited *state, Side *looked_in)
{
	Reader	   *reader = &looked_in->in_order;
	ScanKey		from = &reader->conditions[reader->conditions_count - 1];
	bool		is_forward = looked_in->window.direction == ForwardScanDirection;
	StrategyNumber strategy = is_forward ? BTGreaterEqualStrategyNumber : BTLessEqualStrategyNumber;
	int			first = looked_in->by_layer ? 1 : 0;

	if (state->keys == 1)
	{
		ScanKeyEntryInitialize(from, 0, first + 1, strategy, InvalidOid, state->collations[0], is_forward ? state->not_less[0] : state->not_more[0], (Datum) 0);
		return;
	}
	for (int i = 0; i < state->keys; i++)
		ScanKeyEntryInitialize(&reader->members[i], SK_ROW_MEMBER | (i == state->keys - 1 ? SK_ROW_END : 0), first + i + 1, strategy, InvalidOid,
							   state->collations[i], index_getprocid(reader->index, first + i + 1, BTORDER_PROC), (Datum) 0);
	memset(from, 0, sizeof(ScanKeyData));
	from->sk_flags = SK_ROW_HEADER;
	from->sk_attno = first + 1;
	from->sk_strategy = strategy;
	from->sk_argument = PointerGetDatum(reader->members);
}

static void
compare_once(ScanKey conditions, int count)
{
	for (int i = 0; i < count; i++)
		(void) FunctionCall2Coll(&conditions[i].sk_func, conditions[i].sk_collation, conditions[i].sk_argument, conditions[i].sk_argument);
}

static void
read_window(Inherited *state, int side)
{
	Side	   *looked_in = &state->sides[side];
	Window	   *window = &looked_in->window;
	MemoryContext emptied = window->copies;
	Datum	   *from = window->from;

	of_the_statement.windows++;
	window->copies = window->copies_of_next;
	window->copies_of_next = emptied;
	MemoryContextReset(emptied);
	window->from = window->next;
	window->next = from;
	window->position = 0;
	window->last_absent = -1;
	window->count = 0;
	window->read = 0;
	window->answered = 0;
	window->has_next = false;
	if (window->next_found != NOT_THERE)
		keep_in_window(state, window, window->from, window->next_found);
	for (;;)
	{
		Datum		key[INDEX_MAX_KEYS];
		bool		is_there;
		Answer		found = next_key(state, side, &looked_in->in_order, window->direction, key, &is_there);

		if (!is_there)
			break;
		window->read++;
		of_the_statement.keys_in_order++;
		if (side == RECORDS && window->count > 0 && compare_keys(state, window->keys + (window->count - 1) * state->width, key) == 0)
		{
			window->found[window->count - 1] = Max(window->found[window->count - 1], found);
			continue;
		}
		if (window->read > window->asked_for || window->count >= LONGEST_WINDOW ||
			(state->has_references && MemoryContextMemAllocated(window->copies, false) > WINDOW_BYTES))
		{
			copy_key(state, window->copies_of_next, window->next, key);
			window->next_found = found;
			window->has_next = true;
			break;
		}
		if (side == RECORDS || found != NOT_THERE)
			keep_in_window(state, window, key, found);
	}
}

static void
keep_in_window(Inherited *state, Window *window, const Datum *key, char found)
{
	copy_key(state, window->copies, window->keys + window->count * state->width, key);
	window->found[window->count++] = found;
}

static void
copy_key(Inherited *state, MemoryContext into, Datum *copy, const Datum *key)
{
	MemoryContext caller;

	if (state->form == KEY_IS_ONE_NUMBER)
	{
		copy[0] = key[0];
		return;
	}
	caller = MemoryContextSwitchTo(into);
	for (int i = 0; i < state->keys; i++)
		copy[i] = datumCopy(key[i], state->columns[i].attbyval, state->columns[i].attlen);
	MemoryContextSwitchTo(caller);
}

static Answer
ask_window(Inherited *state, int side, const Datum *columns, Datum *key)
{
	Window	   *window = &state->sides[side].window;
	int			consumed = window->position;
	bool		is_passed = consumed >= window->count - window->count / 4;
	Answer		answer = look_in_window(state, window, key);
	bool		has_paid = window->answered * KEYS_READ_FOR_ONE_PROBE >= window->read;

	state->sides[side].cost_of_looking += state->cost_of_a_comparison;
	if (answer == AFTER_THE_WINDOW && is_passed && has_paid)
	{
		window->asked_for = Min(window->asked_for * 2, LONGEST_WINDOW);
		read_window(state, side);
		answer = look_in_window(state, window, key);
	}
	if (answer > HIDDEN && has_paid)
	{
		window->asked_for = Max(SHORTEST_WINDOW, consumed);
		move_window(state, side, columns, key);
		answer = look_in_window(state, window, key);
	}
	if (answer <= HIDDEN)
	{
		window->answered++;
		window->strays = 0;
		return answer;
	}
	if (++window->strays >= STRAYS_BEFORE_A_WINDOW_IS_LEFT)
	{
		window->is_used = false;
		if (rowbranch_probes_before_hash != WINDOWS_AT_ONCE)
			window->keys_in_order_needed = has_paid ? KEYS_IN_ORDER_BEFORE_A_WINDOW : Min(window->keys_in_order_needed * 2, MOST_KEYS_IN_ORDER_ASKED_FOR);
		state->keys_in_order = 0;
		state->has_last = false;
	}
	return answer;
}

static Answer
look_in_window(Inherited *state, Window *window, const Datum *key)
{
	int			width = state->width;
	int			low = window->position;
	int			high;
	int			step = 1;
	int			order = -1;

	while (low < window->count && (order = order_in_window(state, window, key, window->keys + low * width)) > 0)
	{
		low += step;
		step *= 2;
	}
	if (low < window->count && order == 0)
	{
		window->position = low;
		return window->found[low];
	}
	if (low > window->position)
	{
		high = Min(low, window->count);
		low = low - step / 2 + 1;
	}
	else
	{
		if (low == window->count && window->has_next && order_in_window(state, window, key, window->next) >= 0)
			return AFTER_THE_WINDOW;
		order = order_in_window(state, window, key, low == 0 ? window->from : window->keys + (low - 1) * width);
		if (order > 0 || (order == 0 && low == 0))
			return NOT_THERE;
		if (order == 0)
			return window->found[low - 1];
		if (low == 0 || order_in_window(state, window, key, window->from) < 0)
			return BEFORE_THE_WINDOW;
		high = low - 1;
		low = 0;
	}
	while (low < high)
	{
		int			middle = low + (high - low) / 2;

		order = order_in_window(state, window, key, window->keys + middle * width);
		if (order == 0)
		{
			window->position = middle;
			return window->found[middle];
		}
		if (order > 0)
			low = middle + 1;
		else
			high = middle;
	}
	window->position = low;
	if (low == window->count && window->has_next && order_in_window(state, window, key, window->next) >= 0)
		return AFTER_THE_WINDOW;
	return NOT_THERE;
}

static int
order_in_window(Inherited *state, Window *window, const Datum *left, const Datum *right)
{
	int			order = compare_keys(state, left, right);

	return window->direction == ForwardScanDirection ? order : -order;
}

static int
compare_keys(Inherited *state, const Datum *left, const Datum *right)
{
	if (state->form == KEY_IS_ONE_NUMBER)
		return DatumGetUInt64(*left) < DatumGetUInt64(*right) ? -1 : DatumGetUInt64(*left) > DatumGetUInt64(*right);
	for (int i = 0; i < state->keys; i++)
	{
		int			order = state->order[i].comparator(left[i], right[i], &state->order[i]);

		if (order != 0)
			return order > 0 ? 1 : -1;
	}
	return 0;
}

static Answer
probe(Inherited *state, int side, const Datum *columns)
{
	Reader	   *reader = &state->sides[side].probe;
	Answer		answer = NOT_THERE;
	ItemPointer place;

	of_the_statement.probes++;
	state->probes++;
	state->sides[side].cost_of_looking += state->cost_of_a_probe;
	if (reader->relation == NULL)
		open_reader(state, side, reader, state->keys, side == LAYER || (state->sides[side].died_seq_in_index > 0 && !state->at_pin));
	for (int i = 0; i < state->keys; i++)
		reader->conditions[reader->conditions_count - state->keys + i].sk_argument = columns[i];
	if (!reader->has_compared)
		compare_once(&reader->conditions[reader->conditions_count - state->keys], state->keys);
	reader->has_compared = true;
	index_rescan(reader->scan, reader->conditions, reader->conditions_count, NULL, 0);
	if (side == LAYER)
	{
		while (answer == NOT_THERE && (place = next_place(state, reader, ForwardScanDirection)) != NULL)
		{
			if (VM_ALL_VISIBLE(reader->relation, ItemPointerGetBlockNumber(place), &reader->visible_map) || index_fetch_heap(reader->scan, reader->row))
				answer = HIDDEN;
		}
		return answer;
	}
	while (answer != HIDDEN && (place = next_place(state, reader, ForwardScanDirection)) != NULL)
	{
		if (index_tells_it_died_after(state, side, reader, place))
			answer = HIDDEN;
		else if (index_fetch_heap(reader->scan, reader->row))
			answer = Max(answer, meaning_of(state, reader->row));
	}
	return answer;
}

static bool
index_tells_it_died_after(Inherited *state, int side, Reader *reader, ItemPointer place)
{
	AttrNumber	column = state->sides[side].died_seq_in_index;
	bool		is_null;

	return column > 0 && !state->at_pin && VM_ALL_VISIBLE(reader->relation, ItemPointerGetBlockNumber(place), &reader->visible_map) &&
		DatumGetInt64(index_getattr(reader->scan->xs_itup, column, reader->scan->xs_itupdesc, &is_null)) > state->pin_seq;
}

static ItemPointer
next_place(Inherited *state, Reader *reader, ScanDirection direction)
{
	MemoryContext caller = MemoryContextSwitchTo(state->context);
	ItemPointer place = index_getnext_tid(reader->scan, direction);

	MemoryContextSwitchTo(caller);
	return place;
}

static Answer
next_key(Inherited *state, int side, Reader *reader, ScanDirection direction, Datum *key, bool *is_there)
{
	int			first = state->sides[side].by_layer ? 1 : 0;
	ItemPointer place;

	while ((place = next_place(state, reader, direction)) != NULL)
	{
		Answer		found = HIDDEN;
		Datum		columns[INDEX_MAX_KEYS];
		bool		is_null;

		CHECK_FOR_INTERRUPTS();
		state->sides[side].cost_of_looking++;
		if (side == LAYER ? !VM_ALL_VISIBLE(reader->relation, ItemPointerGetBlockNumber(place), &reader->visible_map) : !index_tells_it_died_after(state, side, reader, place))
		{
			state->sides[side].cost_of_looking += COST_OF_A_ROW_FETCHED;
			if (!index_fetch_heap(reader->scan, reader->row))
				continue;
			if (side == RECORDS)
				found = meaning_of(state, reader->row);
		}
		for (int i = 0; i < state->keys; i++)
			columns[i] = index_getattr(reader->scan->xs_itup, first + i + 1, reader->scan->xs_itupdesc, &is_null);
		if (state->form == KEY_IS_ONE_NUMBER)
			key[0] = UInt64GetDatum(packed(state, columns));
		else
			memcpy(key, columns, state->keys * sizeof(Datum));
		*is_there = true;
		return found;
	}
	*is_there = false;
	return NOT_THERE;
}

static Answer
meaning_of(Inherited *state, TupleTableSlot *record)
{
	bool		is_null;

	if (!is_after_pin(state, record, RECORD_DIED_XID, RECORD_DIED_SEQ))
		return NOT_THERE;
	if (!state->at_pin)
		return HIDDEN;
	return !is_after_pin(state, record, RECORD_BORN_XID, RECORD_BORN_SEQ) && !DatumGetBool(slot_getattr(record, RECORD_ABSENT, &is_null)) ? HIDDEN : SHOWN;
}

static bool
is_after_pin(Inherited *state, TupleTableSlot *record, AttrNumber xid_attno, AttrNumber seq_attno)
{
	bool		is_null;
	Datum		xid;

	if (DatumGetInt64(slot_getattr(record, seq_attno, &is_null)) > state->pin_seq)
		return true;
	xid = slot_getattr(record, xid_attno, &is_null);
	return U64FromFullTransactionId(DatumGetFullTransactionId(xid)) != state->pin_xid &&
		!DatumGetBool(DirectFunctionCall2(pg_visible_in_snapshot, xid, state->pin_snapshot));
}

static void
open_reader(Inherited *state, int side, Reader *reader, int key_conditions, bool wants_keys)
{
	Side	   *looked_in = &state->sides[side];
	MemoryContext caller = MemoryContextSwitchTo(state->context);
	int			count = 0;

	state->owner = CurrentResourceOwner;
	reader->relation = table_open(looked_in->relation_oid, NoLock);
	reader->index = index_open(looked_in->index_oid, NoLock);
	if (looked_in->by_layer)
	{
		ScanKeyInit(&reader->conditions[count], count + 1, BTEqualStrategyNumber, F_INT4EQ, Int32GetDatum(looked_in->layer_id));
		count++;
	}
	for (int i = 0; i < key_conditions; i++)
	{
		ScanKeyEntryInitialize(&reader->conditions[count], 0, count + 1, BTEqualStrategyNumber, InvalidOid, state->collations[i], state->equal[i], (Datum) 0);
		count++;
	}
	reader->has_compared = false;
	reader->direction = NoMovementScanDirection;
	reader->conditions_count = count;
	reader->row = table_slot_create(reader->relation, NULL);
	reader->visible_map = InvalidBuffer;
	reader->scan = index_beginscan(reader->relation, reader->index, GetActiveSnapshot(), NULL, count, 0);
	reader->scan->xs_want_itup = wants_keys;
	index_rescan(reader->scan, reader->conditions, count, NULL, 0);
	MemoryContextSwitchTo(caller);
}

static void
close_reader(Reader *reader)
{
	if (reader->relation == NULL)
		return;
	index_endscan(reader->scan);
	ExecDropSingleTupleTableSlot(reader->row);
	if (BufferIsValid(reader->visible_map))
		ReleaseBuffer(reader->visible_map);
	index_close(reader->index, NoLock);
	table_close(reader->relation, NoLock);
	reader->relation = NULL;
}

static void
close_readers(Inherited *state)
{
	ResourceOwner caller = CurrentResourceOwner;

	if (state->owner == NULL)
		return;
	CurrentResourceOwner = state->owner;
	for (int side = 0; side < 2; side++)
	{
		close_reader(&state->sides[side].probe);
		close_reader(&state->sides[side].in_order);
	}
	state->owner = NULL;
	CurrentResourceOwner = caller;
}

static void
note_released(ResourceReleasePhase phase, bool is_commit, bool is_top_level, void *arg)
{
	if (phase != RESOURCE_RELEASE_BEFORE_LOCKS)
		return;
	for (Inherited *state = live; state != NULL; state = state->next)
	{
		if (state->owner == CurrentResourceOwner)
			state->owner = NULL;
	}
	for (HeldSet *held = held_sets; held != NULL; held = held->next)
	{
		if (held->owner == CurrentResourceOwner)
			let_go_of_set(held);
	}
}

static void
weigh_sets(Inherited *state)
{
	bool		is_forced = rowbranch_probes_before_hash >= 0;
	bool		is_begun = is_forced || state->asked_when_last_weighed > 0;
	int			sides_there = 0;
	int			sides_held = 0;
	double		keys_held = 0;

	bool		is_worth_it[2];

	state->asked_before_sets_are_weighed = is_forced ? HUGE_VAL : state->asked * 2 - state->asked_by_earlier_scans;
	for (int side = 0; side < 2; side++)
	{
		is_worth_it[side] = is_begun && state->sides[side].is_there && state->sides[side].held == NULL && (is_forced || is_worth_a_pass(state, side));
		state->sides[side].cost_when_last_weighed = state->sides[side].cost_of_looking;
	}
	state->asked_when_last_weighed = state->asked;
	if (!is_begun)
		return;
	for (int turn = 0; turn < 2; turn++)
	{
		for (int side = 0; side < 2; side++)
		{
			if (state->sides[side].is_there && state->sides[side].held == NULL)
				hold_set(state, side, is_worth_it[side], turn == 1);
		}
	}
	state->asks_no_row = true;
	for (int side = 0; side < 2; side++)
	{
		HeldSet    *held = state->sides[side].held;

		sides_there += state->sides[side].is_there;
		if (held == NULL || held->keys->hashes_held < EVERY_HASH)
			continue;
		sides_held++;
		keys_held += held->keys->count;
		state->asks_no_row &= held->keys->form != KEYS_ARE_PLACES_OF_ROWS;
	}
	state->has_every_set = sides_held == sides_there;
	state->asks_no_row &= state->has_every_set;
	state->nothing_hidden = state->has_every_set && keys_held == 0;
	if (state->has_every_set)
		close_readers(state);
	if (is_forced)
		state->can_hold_keys = false;
}

static bool
is_worth_a_pass(Inherited *state, int side)
{
	Side	   *looked_in = &state->sides[side];
	double		to_come = Max(0, state->expected - state->asked);
	double		entries = entries_of_side(looked_in, false);
	bool		is_told;
	double		wanted = keys_wanted(state, side, entries, &is_told);
	double		held = is_told ? share_that_fits(wanted, rowbranch_sets_are_shared()) : 1;
	double		of_asking = state->form == KEY_IS_ONE_NUMBER ? COST_OF_ASKING_BITS : COST_OF_ASKING_A_SET + COST_OF_A_KEY_FOUND_IN_A_SET * looked_in->keys_met / state->asked;
	double		of_keeping = state->form == KEY_IS_ONE_NUMBER ? 0 : COST_OF_A_PLACE_KEPT * wanted;
	double		of_the_pass;
	double		of_one_look = (looked_in->cost_of_looking - looked_in->cost_when_last_weighed) / (state->asked - state->asked_when_last_weighed);

	(void) cheapest_pass(state, side, entries, &of_the_pass);
	if (state->expects_repeated_scans && looked_in->cost_of_looking < of_the_pass * SHARE_OF_A_PASS_LOOKED_FOR_FIRST)
		return false;
	return Max(looked_in->cost_of_looking, to_come * of_one_look) * held > of_the_pass + of_keeping + to_come * of_asking;
}

static double
share_that_fits(double keys, bool is_shared)
{
	return Min(1, memory_of_a_set(is_shared) / (keys * sizeof(uint32) * FEWEST_SLOTS_FOR_A_KEY));
}

static Size
memory_of_a_set(bool is_shared)
{
	return get_hash_memory_limit() * (is_shared ? 1 + max_parallel_workers_per_gather : 1);
}

static double
entries_of_side(Side *looked_in, bool is_planned)
{
	if (!looked_in->by_layer)
		return Max(FEWEST_SLOTS, rows_of(looked_in->relation_oid));
	return Max(FEWEST_SLOTS, (is_planned ? rowbranch_entries_counted_for_the_plan : entries_of_layer) (looked_in->relation_oid, looked_in->layer_id));
}

static double
keys_wanted(Inherited *state, int side, double entries, bool *is_told)
{
	Oid			records = state->sides[side].relation_oid;
	double		share;

	*is_told = side == LAYER || SearchSysCacheExists3(STATRELATTINH, ObjectIdGetDatum(records), Int16GetDatum(RECORD_DIED_SEQ), BoolGetDatum(false));
	if (side == LAYER || !*is_told)
		return entries;
	share = share_above(records, RECORD_DIED_SEQ, state->pin_seq) + SHARE_BETWEEN_TWO_STATISTICS;
	return Max(FEWEST_SLOTS, entries * Min(1, share));
}

static Pass
cheapest_pass(Inherited *state, int side, double entries, double *cost)
{
	Side	   *looked_in = &state->sides[side];
	Relation	relation = table_open(looked_in->relation_oid, NoLock);
	double		pages = Max(1, RelationGetNumberOfBlocks(relation));
	double		rows = Max(entries, rows_of(looked_in->relation_oid));
	double		told_by_the_index = 1;
	double		costs[3];
	BlockNumber visible;
	Pass		cheapest = THROUGH_THE_TABLE;

	visibilitymap_count(relation, &visible, NULL);
	table_close(relation, NoLock);
	if (side == RECORDS)
		told_by_the_index = looked_in->died_seq_in_index > 0 && !state->at_pin ? share_above(looked_in->relation_oid, RECORD_DIED_SEQ, state->pin_seq) : 0;
	costs[THROUGH_THE_INDEX] = state->can_read_keys ? entries * (1 + COST_OF_A_ROW_FETCHED * (1 - told_by_the_index * visible / pages)) : HUGE_VAL;
	costs[THROUGH_THE_ROWS_OF_THE_LAYER] = looked_in->by_layer ? entries * (1 + COST_OF_A_ROW_SCANNED) + Min(pages, entries) * COST_OF_A_PAGE_SCANNED : HUGE_VAL;
	costs[THROUGH_THE_TABLE] = rows * COST_OF_A_ROW_SCANNED + pages * COST_OF_A_PAGE_SCANNED;
	for (int pass = 0; pass < lengthof(costs); pass++)
	{
		if (costs[pass] < costs[cheapest])
			cheapest = pass;
	}
	*cost = costs[cheapest];
	return cheapest;
}

static void
hold_set(Inherited *state, int side, bool may_be_built, bool may_wait)
{
	Side	   *looked_in = &state->sides[side];
	RowbranchSetName name = name_of_set(state, side);
	HeldSet    *held = set_of_this_process(state, &name);
	RowbranchSetState found = SET_IS_NOT_THERE;

	if (held == NULL)
	{
		held = begin_set(state, &name, looked_in);
		if (rowbranch_sets_are_shared())
			held->shared_at = rowbranch_hold_shared_set(&name, may_be_built, &found);
		held->is_built_here = found == SET_IS_BUILT_HERE;
		if (held->shared_at < 0 && !may_be_built)
		{
			MemoryContextDelete(held->context);
			return;
		}
		if (held->shared_at < 0 || held->is_built_here)
			build_set(state, side, held);
	}
	if (!held->is_settled && found != SET_IS_THERE && found != SET_CANNOT_BE_HELD && !(may_wait && may_be_built))
	{
		if (may_wait)
			MemoryContextDelete(held->context);
		return;
	}
	if (!held->is_settled)
	{
		dsm_handle	handle = rowbranch_wait_for_shared_set(held->shared_at);

		held->segment = handle == DSM_HANDLE_INVALID ? NULL : segment_in_this_process(handle);
		held->keys = held->segment == NULL ? NULL : dsm_segment_address(held->segment);
		held->is_settled = true;
	}
	looked_in->held = held->keys == NULL ? NULL : held;
}

static HeldSet *
set_of_this_process(Inherited *state, const RowbranchSetName *name)
{
	for (HeldSet *held = held_sets; held != NULL; held = held->next)
	{
		if (held->query == state->query && held->command == state->command && held->copies_made == state->copies_made && is_same_set(&held->name, name))
			return held;
	}
	return NULL;
}

static HeldSet *
begin_set(Inherited *state, const RowbranchSetName *name, Side *looked_in)
{
	MemoryContext context = AllocSetContextCreate(state->query, "set of keys hidden from a branch", ALLOCSET_SMALL_SIZES);
	HeldSet    *held = MemoryContextAllocZero(context, sizeof(HeldSet));
	Relation	index = index_open(looked_in->index_oid, NoLock);

	held->column_of_the_layer = index->rd_index->indkey.values[0];
	for (int i = 0; i < state->keys; i++)
		held->columns[i] = index->rd_index->indkey.values[i + (looked_in->by_layer ? 1 : 0)];
	index_close(index, NoLock);
	held->name = *name;
	held->query = state->query;
	held->command = state->command;
	held->copies_made = state->copies_made;
	held->context = context;
	held->owner = CurrentResourceOwner;
	held->shared_at = -1;
	held->next = held_sets;
	held_sets = held;
	held->forget.func = forget_held_set;
	held->forget.arg = held;
	MemoryContextRegisterResetCallback(context, &held->forget);
	return held;
}

static void
forget_held_set(void *arg)
{
	HeldSet    *held = arg;
	HeldSet   **link = &held_sets;
	ResourceOwner caller = CurrentResourceOwner;

	while (*link != held)
		link = &(*link)->next;
	*link = held->next;
	if (held->owner == NULL)
		return;
	CurrentResourceOwner = held->owner;
	if (held->relation != NULL)
	{
		if (BufferIsValid(held->page))
			ReleaseBuffer(held->page);
		table_close(held->relation, NoLock);
	}
	CurrentResourceOwner = caller;
	let_go_of_set(held);
}

static void
let_go_of_set(HeldSet *held)
{
	int			shared_at = held->shared_at;

	held->owner = NULL;
	held->shared_at = -1;
	leave_segment(held);
	if (shared_at >= 0)
		rowbranch_let_go_of_shared_set(shared_at, held->is_built_here && !held->is_settled);
}

static dsm_segment *
segment_in_this_process(dsm_handle handle)
{
	dsm_segment *segment = dsm_find_mapping(handle);

	if (segment != NULL)
		return segment;
	segment = dsm_attach(handle);
	if (segment != NULL)
		dsm_pin_mapping(segment);
	return segment;
}

static void
leave_segment(HeldSet *held)
{
	dsm_segment *segment = held->segment;

	held->segment = NULL;
	for (HeldSet *other = held_sets; other != NULL && segment != NULL; other = other->next)
	{
		if (other->segment == segment)
			segment = NULL;
	}
	if (segment != NULL)
		dsm_detach(segment);
}

static void
build_set(Inherited *state, int side, HeldSet *held)
{
	double		entries = entries_of_side(&state->sides[side], false);
	double		cost;
	Pass		pass = cheapest_pass(state, side, entries, &cost);
	KeySet		chosen;
	bool		is_told;
	bool		is_counted = false;
	double		wanted = keys_wanted(state, side, entries, &is_told);

	while (choose_form(state, side, wanted, is_told, memory_of_a_set(held->shared_at >= 0), &chosen))
	{
		make_room(held, &chosen);
		if (held->keys == NULL)
			break;
		collect_keys(state, side, held, pass);
		if (!held->is_full)
			break;
		if (held->segment != NULL)
			leave_segment(held);
		else
			pfree(held->keys);
		held->keys = NULL;
		wanted = is_counted ? wanted * 2 : Max(FEWEST_SLOTS, held->met);
		is_told = is_counted = true;
	}
	if (held->shared_at >= 0)
		rowbranch_finish_shared_set(held->shared_at, held->segment);
	held->is_settled = true;
	if (held->keys == NULL)
		return;
	of_the_statement.sets++;
	of_the_statement.bytes += held->keys->bytes;
	of_the_statement.sets_in_part += held->keys->hashes_held < EVERY_HASH;
}

static RowbranchSetName
name_of_set(Inherited *state, int side)
{
	Side	   *looked_in = &state->sides[side];
	RowbranchSetName name = {looked_in->relation_oid, looked_in->layer_id, side == RECORDS ? state->pin_seq : 0, side == RECORDS && state->at_pin};

	return name;
}

static bool
is_same_set(const RowbranchSetName *one, const RowbranchSetName *other)
{
	return one->relation == other->relation && one->layer == other->layer && one->pin == other->pin && one->at_pin == other->at_pin;
}

static bool
choose_form(Inherited *state, int side, double entries, bool is_told, Size left, KeySet *chosen)
{
	double		room = (double) left - MAXALIGN(sizeof(KeySet));
	Relation	relation = table_open(state->sides[side].relation_oid, NoLock);
	uint64		last = 0;
	double		share_held;

	memset(chosen, 0, sizeof(KeySet));
	chosen->tells_shown = side == RECORDS && state->at_pin;
	chosen->blocks = RelationGetNumberOfBlocks(relation);
	chosen->hashes_held = EVERY_HASH;
	table_close(relation, NoLock);
	if (state->form == KEY_IS_ONE_NUMBER)
		find_ends(state, side, &chosen->first_bit, &last);
	if (state->form == KEY_IS_ONE_NUMBER &&
		(last - chosen->first_bit) / 8 < Min(room / (chosen->tells_shown ? 2 : 1), Max(SMALL_BITMAP_BYTES, entries * BYTES_FOR_A_KEY_HELD)))
	{
		chosen->form = KEYS_ARE_BITS;
		chosen->bits = last - chosen->first_bit + 1;
		chosen->bytes = chosen->bits / 8 * (chosen->tells_shown ? 2 : 1) + 2;
	}
	else if (state->form == KEY_IS_ONE_NUMBER && !chosen->tells_shown && entries * FEWEST_SLOTS_FOR_A_KEY <= Min(MOST_SLOTS, room / sizeof(uint64)))
	{
		chosen->form = KEYS_ARE_NUMBERS;
		chosen->slot_bytes = sizeof(uint64);
	}
	else
	{
		chosen->form = KEYS_ARE_PLACES_OF_ROWS;
		chosen->place_bits = pg_leftmost_one_pos64((uint64) chosen->blocks * MaxHeapTuplesPerPage + MaxHeapTuplesPerPage) + 1;
		chosen->slot_bytes = chosen->place_bits + 1 + FEWEST_TAG_BITS <= 32 ? sizeof(uint32) : sizeof(uint64);
	}
	if (chosen->form != KEYS_ARE_BITS)
	{
		if (room < (double) FEWEST_SLOTS * chosen->slot_bytes)
			return false;
		chosen->slots = Min(Min(entries * (entries <= FEW_KEYS ? SLOTS_FOR_A_KEY_OF_A_FEW : SLOTS_FOR_A_KEY), MOST_SLOTS), room / chosen->slot_bytes);
		share_held = chosen->slots / (entries * FEWEST_SLOTS_FOR_A_KEY);
		if (share_held < 1 && is_told)
			chosen->hashes_held = Max(1, EVERY_HASH * share_held);
		chosen->slots_for_a_hash = (chosen->slots << 32) / chosen->hashes_held;
		chosen->bytes = chosen->slots * chosen->slot_bytes;
	}
	chosen->bytes += MAXALIGN(sizeof(KeySet));
	return true;
}

static void
find_ends(Inherited *state, int side, uint64 *first, uint64 *last)
{
	Reader		reader = {0};
	bool		is_there = true;

	*first = *last = 0;
	open_reader(state, side, &reader, 0, true);
	for (int end = 0; end < 2 && is_there; end++)
	{
		Datum		key[INDEX_MAX_KEYS];

		index_rescan(reader.scan, reader.conditions, reader.conditions_count, NULL, 0);
		(void) next_key(state, side, &reader, end == 0 ? ForwardScanDirection : BackwardScanDirection, key, &is_there);
		if (is_there)
			*(end == 0 ? first : last) = DatumGetUInt64(key[0]);
	}
	close_reader(&reader);
}

static void
make_room(HeldSet *held, const KeySet *chosen)
{
	if (held->shared_at < 0)
		held->keys = MemoryContextAllocExtended(held->context, chosen->bytes, MCXT_ALLOC_HUGE | MCXT_ALLOC_ZERO);
	else
	{
		held->segment = dsm_create(chosen->bytes, DSM_CREATE_NULL_IF_MAXSEGMENTS);
		if (held->segment == NULL)
			return;
		dsm_pin_mapping(held->segment);
		held->keys = dsm_segment_address(held->segment);
		memset(held->keys, 0, chosen->bytes);
	}
	memcpy(held->keys, chosen, offsetof(KeySet, kept));
}

static void
collect_keys(Inherited *state, int side, HeldSet *held, Pass pass)
{
	MemoryContext caller = MemoryContextSwitchTo(state->scratch);

	held->met = 0;
	held->is_full = false;
	if (pass == THROUGH_THE_INDEX)
		collect_from_the_index(state, side, held);
	else
		collect_from_rows(state, side, held, pass);
	MemoryContextSwitchTo(caller);
}

static void
collect_from_the_index(Inherited *state, int side, HeldSet *held)
{
	Reader		reader = {0};
	int			read = 0;

	open_reader(state, side, &reader, 0, true);
	for (;;)
	{
		Datum		key[INDEX_MAX_KEYS];
		bool		is_there;
		Answer		found = next_key(state, side, &reader, ForwardScanDirection, key, &is_there);

		if (!is_there)
			break;
		of_the_statement.keys_whole++;
		if (found != NOT_THERE)
			add_key(state, held, key, found, &reader.scan->xs_heaptid);
		if (++read % 1024 == 0)
			MemoryContextReset(state->scratch);
	}
	close_reader(&reader);
}

static void
collect_from_rows(Inherited *state, int side, HeldSet *held, Pass pass)
{
	MemoryContext caller = MemoryContextSwitchTo(held->context);
	Relation	relation = table_open(held->name.relation, NoLock);
	TupleTableSlot *row = table_slot_create(relation, NULL);
	TIDBitmap  *places = pass == THROUGH_THE_ROWS_OF_THE_LAYER ? places_in_the_layer(&state->sides[side]) : NULL;
	Snapshot	snapshot = GetActiveSnapshot();
	TableScanDesc scan = places == NULL ? table_beginscan(relation, snapshot, 0, NULL) : table_beginscan_bm(relation, snapshot, 0, NULL);
	bool		is_rechecked;
	uint64		lossy_pages = 0;
	uint64		exact_pages = 0;
	int			read = 0;

	if (places != NULL)
		scan->st.rs_tbmiterator = tbm_begin_iterate(places, NULL, InvalidDsaPointer);
	MemoryContextSwitchTo(caller);
	while (places == NULL ? table_scan_getnextslot(scan, ForwardScanDirection, row) : table_scan_bitmap_next_tuple(scan, row, &is_rechecked, &lossy_pages, &exact_pages))
	{
		CHECK_FOR_INTERRUPTS();
		add_row(state, side, held, row);
		if (++read % 1024 == 0)
			MemoryContextReset(state->scratch);
	}
	if (places != NULL)
		tbm_end_iterate(&scan->st.rs_tbmiterator);
	table_endscan(scan);
	if (places != NULL)
		tbm_free(places);
	ExecDropSingleTupleTableSlot(row);
	table_close(relation, NoLock);
}

static TIDBitmap *
places_in_the_layer(Side *looked_in)
{
	Relation	index = index_open(looked_in->index_oid, NoLock);
	IndexScanDesc scan = index_beginscan_bitmap(index, GetActiveSnapshot(), NULL, 1);
	TIDBitmap  *places = tbm_create(work_mem * (Size) 1024, NULL);
	ScanKeyData of_the_layer;

	ScanKeyInit(&of_the_layer, 1, BTEqualStrategyNumber, F_INT4EQ, Int32GetDatum(looked_in->layer_id));
	index_rescan(scan, &of_the_layer, 1, NULL, 0);
	(void) index_getbitmap(scan, places);
	index_endscan(scan);
	index_close(index, NoLock);
	return places;
}

static void
add_row(Inherited *state, int side, HeldSet *held, TupleTableSlot *row)
{
	Datum		columns[INDEX_MAX_KEYS];
	Datum		number;
	Answer		found = HIDDEN;
	bool		is_null;

	if (state->sides[side].by_layer && DatumGetInt32(slot_getattr(row, held->column_of_the_layer,&is_null)) != held->name.layer)
		return;
	of_the_statement.keys_whole++;
	if (side == RECORDS)
		found = meaning_of(state, row);
	if (found == NOT_THERE)
		return;
	for (int i = 0; i < state->keys; i++)
		columns[i] = slot_getattr(row, held->columns[i], &is_null);
	if (state->form == KEY_IS_ONE_NUMBER)
		number = UInt64GetDatum(packed(state, columns));
	add_key(state, held, state->form == KEY_IS_ONE_NUMBER ? &number : columns, found, &row->tts_tid);
}

static void
add_key(Inherited *state, HeldSet *held, const Datum *key, Answer found, ItemPointer place)
{
	KeySet	   *keys = held->keys;

	held->met++;
	if (held->is_full)
		return;
	if (keys->form == KEYS_ARE_NUMBERS)
		held->is_full = !add_number(keys, DatumGetUInt64(key[0]));
	else if (keys->form == KEYS_ARE_PLACES_OF_ROWS)
		held->is_full = !add_place(state, held, key, found == SHOWN, place);
	else
	{
		uint64		bit = DatumGetUInt64(key[0]) - keys->first_bit;

		if (bit >= keys->bits)
			elog(ERROR, "a key of relation %u is outside the ends of its index", held->name.relation);
		if (keys->tells_shown)
			bit = bit * 2 + (found == SHOWN);
		keys->kept[bit / BITS_PER_BYTE] |= 1 << (bit % BITS_PER_BYTE);
		keys->count++;
	}
}

static bool
add_number(KeySet *keys, uint64 number)
{
	uint64	   *slots = (uint64 *) keys->kept;
	uint64		slot = ((murmurhash64(number) >> 32) * keys->slots_for_a_hash) >> 32;

	if (number == 0)
	{
		keys->count += !keys->has_zero;
		keys->has_zero = true;
		return true;
	}
	while (slots[slot] != 0 && slots[slot] != number)
		slot = slot + 1 == keys->slots ? 0 : slot + 1;
	if (slots[slot] == number)
		return true;
	if (keys->count + 1 > keys->slots * MOST_FILLED)
		return false;
	slots[slot] = number;
	keys->count++;
	return true;
}

static bool
add_place(Inherited *state, HeldSet *held, const Datum *key, bool is_shown, ItemPointer place)
{
	KeySet	   *keys = held->keys;
	uint32		hash = hash_key(state, key);
	uint64		tag = tag_of(keys, hash);
	uint64		number = (uint64) ItemPointerGetBlockNumber(place) * MaxHeapTuplesPerPage + ItemPointerGetOffsetNumber(place);
	uint64		slot = (hash * keys->slots_for_a_hash) >> 32;
	uint64		kept;
	int			same_tags = 0;

	if (hash >= keys->hashes_held)
		return true;
	if (ItemPointerGetBlockNumber(place) >= keys->blocks || ItemPointerGetOffsetNumber(place) > MaxHeapTuplesPerPage)
		elog(ERROR, "a row of relation %u is at an unexpected place", held->name.relation);
	while ((kept = slot_at(keys, slot)) != 0)
	{
		if (kept >> (keys->place_bits + 1) == tag && ((kept >> keys->place_bits) & 1) == is_shown && ++same_tags >= SAME_TAGS_BEFORE_A_ROW_IS_READ &&
			is_key_of_row(state, held, kept & ((UINT64CONST(1) << keys->place_bits) - 1), key))
			return true;
		slot = slot + 1 == keys->slots ? 0 : slot + 1;
	}
	if (keys->count + 1 > keys->slots * MOST_FILLED)
		return false;
	kept = number | ((uint64) is_shown << keys->place_bits) | (tag << (keys->place_bits + 1));
	if (keys->slot_bytes == sizeof(uint32))
		((uint32 *) keys->kept)[slot] = (uint32) kept;
	else
		((uint64 *) keys->kept)[slot] = kept;
	keys->count++;
	return true;
}

static uint64
slot_at(const KeySet *keys, uint64 slot)
{
	return keys->slot_bytes == sizeof(uint32) ? ((const uint32 *) keys->kept)[slot] : ((const uint64 *) keys->kept)[slot];
}

static uint64
tag_of(const KeySet *keys, uint32 hash)
{
	int			bits = Min(32, keys->slot_bytes * BITS_PER_BYTE - keys->place_bits - 1);

	return (hash * 0x9E3779B1U) >> (32 - bits);
}

static uint32
hash_key(Inherited *state, const Datum *key)
{
	uint32		hash = 0;

	if (state->form == KEY_IS_ONE_NUMBER)
		return (uint32) (murmurhash64(DatumGetUInt64(key[0])) >> 32);
	for (int i = 0; i < state->keys; i++)
		hash = hash_combine(hash, state->form == KEY_IS_ITS_BYTES ? hash_of_bytes(key[i], &state->columns[i]) :
							DatumGetUInt32(FunctionCall1Coll(&state->hash[i], state->collations[i], key[i])));
	return murmurhash32(hash);
}

static uint32
hash_of_bytes(Datum value, const CompactAttribute *column)
{
	struct varlena *unpacked;

	if (column->attbyval)
		return (uint32) (murmurhash64((uint64) value) >> 32);
	if (column->attlen > 0)
		return hash_bytes((const unsigned char *) DatumGetPointer(value), column->attlen);
	unpacked = PG_DETOAST_DATUM_PACKED(value);
	return hash_bytes((const unsigned char *) VARDATA_ANY(unpacked), VARSIZE_ANY_EXHDR(unpacked));
}

static Answer
ask_sets(Inherited *state, const Datum *key)
{
	Answer		answer = NOT_THERE;
	uint64		hash = NOT_HASHED;

	for (int side = 0; side < 2 && answer == NOT_THERE; side++)
	{
		if (state->sides[side].is_there)
			answer = ask_set(state, state->sides[side].held, key, &hash);
	}
	return answer;
}

static Answer
ask_set(Inherited *state, HeldSet *held, const Datum *key, uint64 *hash_of_the_key)
{
	const KeySet *keys = held->keys;

	if (keys->form == KEYS_ARE_PLACES_OF_ROWS)
		return ask_places(state, held, key, hash_of_the_key);
	if (keys->form == KEYS_ARE_NUMBERS)
	{
		const uint64 *slots = (const uint64 *) keys->kept;
		uint64		number = DatumGetUInt64(key[0]);
		uint64		slot = ((murmurhash64(number) >> 32) * keys->slots_for_a_hash) >> 32;

		if (number == 0)
			return keys->has_zero ? HIDDEN : NOT_THERE;
		while (slots[slot] != 0 && slots[slot] != number)
			slot = slot + 1 == keys->slots ? 0 : slot + 1;
		return slots[slot] == number ? HIDDEN : NOT_THERE;
	}
	else
	{
		uint64		bit = DatumGetUInt64(key[0]) - keys->first_bit;

		if (bit >= keys->bits)
			return NOT_THERE;
		if (!keys->tells_shown)
			return keys->kept[bit / BITS_PER_BYTE] & (1 << (bit % BITS_PER_BYTE)) ? HIDDEN : NOT_THERE;
		bit *= 2;
		if (keys->kept[bit / BITS_PER_BYTE] & (1 << (bit % BITS_PER_BYTE)))
			return HIDDEN;
		return keys->kept[bit / BITS_PER_BYTE] & (2 << (bit % BITS_PER_BYTE)) ? SHOWN : NOT_THERE;
	}
}

static Answer
ask_places(Inherited *state, HeldSet *held, const Datum *key, uint64 *hash_of_the_key)
{
	const KeySet *keys = held->keys;
	uint32		hash;
	uint64		tag;
	uint64		slot;
	uint64		kept;
	Answer		answer = NOT_THERE;

	if (*hash_of_the_key == NOT_HASHED)
		*hash_of_the_key = hash_key(state, key);
	hash = (uint32) *hash_of_the_key;
	if (hash >= keys->hashes_held)
		return NOT_HELD;
	tag = tag_of(keys, hash);
	slot = (hash * keys->slots_for_a_hash) >> 32;
	while (answer != HIDDEN && (kept = slot_at(keys, slot)) != 0)
	{
		if (kept >> (keys->place_bits + 1) == tag && is_key_of_row(state, held, kept & ((UINT64CONST(1) << keys->place_bits) - 1), key))
			answer = Max(answer, (kept >> keys->place_bits) & 1 ? SHOWN : HIDDEN);
		slot = slot + 1 == keys->slots ? 0 : slot + 1;
	}
	return answer;
}

static bool
is_key_of_row(Inherited *state, HeldSet *held, uint64 number, const Datum *key)
{
	BlockNumber block = (number - 1) / MaxHeapTuplesPerPage;
	Page		page;
	ItemId		item;
	HeapTupleData row = {0};
	Datum		columns[INDEX_MAX_KEYS];
	bool		is_null;

	if (!BufferIsValid(held->page) || block != held->block)
		go_to_page(held, block);
	page = BufferGetPage(held->page);
	item = PageGetItemId(page, (number - 1) % MaxHeapTuplesPerPage + 1);
	if (ItemIdIsRedirected(item))
		item = PageGetItemId(page, ItemIdGetRedirect(item));
	if (!ItemIdIsNormal(item))
		elog(ERROR, "a row of relation %u is gone from its place", held->name.relation);
	row.t_len = ItemIdGetLength(item);
	row.t_data = (HeapTupleHeader) PageGetItem(page, item);
	for (int i = 0; i < state->keys; i++)
		columns[i] = heap_getattr(&row, held->columns[i], RelationGetDescr(held->relation), &is_null);
	if (state->form == KEY_IS_ONE_NUMBER)
		return packed(state, columns) == DatumGetUInt64(key[0]);
	if (state->form == KEY_IS_COMPARED)
		return compare_keys(state, columns, key) == 0;
	for (int i = 0; i < state->keys; i++)
	{
		if (!datum_image_eq(columns[i], key[i], state->columns[i].attbyval, state->columns[i].attlen))
			return false;
	}
	return true;
}

static void
go_to_page(HeldSet *held, BlockNumber block)
{
	ResourceOwner caller = CurrentResourceOwner;
	Buffer	   *last_seen_in;

	CurrentResourceOwner = held->owner;
	if (held->relation == NULL)
	{
		held->relation = table_open(held->name.relation, NoLock);
		held->pages_seen_in = MemoryContextAllocZero(held->context, PAGES_REMEMBERED * sizeof(Buffer));
	}
	last_seen_in = &held->pages_seen_in[block % PAGES_REMEMBERED];
	if (BufferIsValid(held->page))
		ReleaseBuffer(held->page);
	if (BufferIsValid(*last_seen_in) && ReadRecentBuffer(held->relation->rd_locator, MAIN_FORKNUM, block, *last_seen_in))
		held->page = *last_seen_in;
	else
		held->page = *last_seen_in = ReadBuffer(held->relation, block);
	held->block = block;
	LockBuffer(held->page, BUFFER_LOCK_SHARE);
	LockBuffer(held->page, BUFFER_LOCK_UNLOCK);
	CurrentResourceOwner = caller;
}

Datum
rowbranch_is_inherited_support(PG_FUNCTION_ARGS)
{
	Node	   *request = (Node *) PG_GETARG_POINTER(0);

	if (IsA(request, SupportRequestSelectivity))
	{
		SupportRequestSelectivity *asked = (SupportRequestSelectivity *) request;

		asked->selectivity = rowbranch_is_about_one_key(asked->root, asked->args) ? 1.0 : 1.0 - share_hidden(asked->args);
		PG_RETURN_POINTER(asked);
	}
	if (IsA(request, SupportRequestCost))
	{
		SupportRequestCost *asked = (SupportRequestCost *) request;

		asked->startup = 0;
		asked->per_tuple = OPERATORS_FOR_A_ROW * cpu_operator_cost;
		PG_RETURN_POINTER(asked);
	}
	PG_RETURN_POINTER(NULL);
}

bool
rowbranch_is_about_one_key(PlannerInfo *root, List *arguments)
{
	for (int argument = FIRST_KEY_ARGUMENT; argument < list_length(arguments); argument++)
	{
		Node	   *key = strip_implicit_coercions(list_nth(arguments, argument));

		if (!IsA(key, Var) || root == NULL || root->simple_rel_array == NULL || root->simple_rel_array[((Var *) key)->varno] == NULL ||
			!rowbranch_is_column_given(root->simple_rel_array[((Var *) key)->varno], ((Var *) key)->varattno))
			return false;
	}
	return true;
}

bool
rowbranch_is_column_given(RelOptInfo *rel, AttrNumber attno)
{
	foreach_node(RestrictInfo, clause, rel->baserestrictinfo)
	{
		OpExpr	   *compared = (OpExpr *) clause->clause;
		Node	   *column;

		if (!IsA(compared, OpExpr) || list_length(compared->args) != 2 || bms_is_empty(clause->left_relids) == bms_is_empty(clause->right_relids))
			continue;
		column = strip_implicit_coercions(bms_is_empty(clause->left_relids) ? lsecond(compared->args) : linitial(compared->args));
		if (IsA(column, Var) && ((Var *) column)->varattno == attno && op_mergejoinable(compared->opno, exprType(linitial(compared->args))))
			return true;
	}
	return false;
}

RowbranchPrice
rowbranch_price_of_the_keys(FuncExpr *call)
{
	RowbranchPrice price = {.is_held_whole = true};
	MemoryContext caller = CurrentMemoryContext;
	Inherited	state = {.context = AllocSetContextCreate(caller, "price of the keys hidden from a branch", ALLOCSET_SMALL_SIZES)};
	FmgrInfo	called = {.fn_expr = (Node *) call};
	bool		is_by_layer;
	bool		is_there;
	bool		is_null;
	Datum		relation;
	int32		layer_id;
	int			sides = 0;

	MemoryContextSwitchTo(state.context);
	state.keys = list_length(call->args) - FIRST_KEY_ARGUMENT;
	state.pin_seq = DatumGetInt64(argument_of(call->args, PIN_SEQ_ARGUMENT, &is_null));
	state.at_pin = DatumGetBool(argument_of(call->args, AT_PIN_ARGUMENT, &is_null));
	relation = argument_of(call->args, RECORDS_ARGUMENT, &is_there);
	layer_id = DatumGetInt32(argument_of(call->args, RECORDS_LAYER_ARGUMENT, &is_by_layer));
	if (is_there)
		begin_side(&state, RECORDS, DatumGetObjectId(relation), is_by_layer, layer_id);
	relation = argument_of(call->args, LAYER_ARGUMENT, &is_there);
	layer_id = DatumGetInt32(argument_of(call->args, LAYER_ID_ARGUMENT, &is_null));
	if (is_there)
		begin_side(&state, LAYER, DatumGetObjectId(relation), true, layer_id);
	if (state.sides[RECORDS].is_there || state.sides[LAYER].is_there)
		describe_keys(&state, &called);
	for (int side = 0; side < 2; side++)
	{
		double		entries;
		double		of_the_pass;
		double		of_keeping = state.form == KEY_IS_ONE_NUMBER ? 0 : COST_OF_A_PLACE_KEPT;
		bool		is_told;

		if (!state.sides[side].is_there)
			continue;
		sides++;
		entries = entries_of_side(&state.sides[side], true);
		price.is_asked[side] = true;
		price.keys[side] = keys_wanted(&state, side, entries, &is_told);
		price.share_held[side] = is_told ? share_that_fits(price.keys[side], false) : 1;
		price.share_held_by_several[side] = is_told ? share_that_fits(price.keys[side], true) : 1;
		price.is_held_whole &= price.share_held[side] == 1;
		price.of_a_key_found[side] = state.form == KEY_IS_ONE_NUMBER ? 0 : ROWBRANCH_COST_OF_A_PAGE_SEEN_BEFORE;
		(void) cheapest_pass(&state, side, entries, &of_the_pass);
		price.of_gathering[side] = (of_the_pass + of_keeping * price.keys[side]) * OPERATORS_FOR_A_COST_OF_ONE * cpu_operator_cost;
	}
	if (IsA(list_nth(call->args, FIRST_KEY_ARGUMENT), Var))
		price.first_key_column = list_nth_node(Var, call->args, FIRST_KEY_ARGUMENT)->varattno;
	price.of_a_look = state.cost_of_a_probe * OPERATORS_FOR_A_COST_OF_ONE * cpu_operator_cost + PAGES_OF_A_PROBE * ROWBRANCH_COST_OF_A_PAGE_SEEN_BEFORE;
	price.can_be_held = state.can_hold_keys;
	price.can_be_read_in_order = state.can_read_keys;
	price.of_asking_what_is_held = OPERATORS_FOR_A_ROW * cpu_operator_cost / Max(1, sides);
	MemoryContextSwitchTo(caller);
	MemoryContextDelete(state.context);
	return price;
}

Cost
rowbranch_cost_of_asking(const RowbranchPrice *price, double rows, double rows_of_the_table, bool is_along_the_key, bool is_of_several, Cost *once)
{
	Cost		of_a_key_read = COST_OF_A_PROBE / KEYS_READ_FOR_ONE_PROBE * OPERATORS_FOR_A_COST_OF_ONE * cpu_operator_cost;
	Cost		of_asking = rows * price->of_asking_what_is_held;
	Cost		beside_the_operators = 0;

	*once = 0;
	for (int side = 0; side < 2; side++)
	{
		double		found = rows * Min(1, price->keys[side] / rows_of_the_table);
		Cost		of_looking = rows * price->of_a_look;
		Cost		when_held;

		if (!price->is_asked[side])
			continue;
		if (is_along_the_key && price->can_be_read_in_order)
			of_looking = Min(of_looking, of_asking + found * of_a_key_read);
		when_held = of_asking + found * price->of_a_key_found[side] + of_looking * (1 - (is_of_several ? price->share_held_by_several : price->share_held)[side]);
		if (price->can_be_held && rows >= CALLS_BEFORE_A_SET_IS_WEIGHED && price->of_gathering[side] + when_held < of_looking)
		{
			*once += price->of_gathering[side];
			of_looking = when_held;
		}
		beside_the_operators += Max(0, of_looking - of_asking);
	}
	return beside_the_operators;
}

static double
share_hidden(List *arguments)
{
	bool		has_records;
	bool		has_records_layer;
	bool		has_layer;
	bool		is_null;
	Oid			records = DatumGetObjectId(argument_of(arguments, RECORDS_ARGUMENT, &has_records));
	int32		records_layer = DatumGetInt32(argument_of(arguments, RECORDS_LAYER_ARGUMENT, &has_records_layer));
	Oid			layer = DatumGetObjectId(argument_of(arguments, LAYER_ARGUMENT, &has_layer));
	int64		pin_seq = DatumGetInt64(argument_of(arguments, PIN_SEQ_ARGUMENT, &is_null));
	int			keys = list_length(arguments) - FIRST_KEY_ARGUMENT;
	double		hidden = 0;
	double		died = 0;
	double		left;
	double		rows;
	int32		layer_id = DatumGetInt32(argument_of(arguments, LAYER_ID_ARGUMENT, &is_null));

	if (!has_records && !has_layer)
		return 0;
	if (has_records)
		LockRelationOid(records, AccessShareLock);
	if (has_layer)
		LockRelationOid(layer, AccessShareLock);
	if (has_records_layer && !has_layer)
	{
		Oid			layer_beside = get_relname_relid(psprintf("layer_%u", table_beside(records)), get_rel_namespace(records));

		rows = rowbranch_entries_counted_for_the_plan(layer_beside, records_layer);
		hidden = rowbranch_entries_counted_for_the_plan(records, records_layer);
		hidden = Min(hidden, rows) * share_above(records, RECORD_DIED_SEQ, pin_seq);
		return rows <= 0 ? 0 : Min(1.0, hidden / rows);
	}
	rows = rows_of(table_beside(has_layer ? layer : records));
	if (rows <= 0)
		return 0;
	if (has_layer)
	{
		LayerCounted *counted = counted_for_the_plan(layer, layer_id);

		if (counted->share_in_the_table < 0)
			counted->share_in_the_table = counted->entries > rows / 4 ? share_of_layer_keys_in(table_beside(layer), primary_key_of(table_beside(layer)), layer, layer_id, keys) : 1;
		hidden = counted->entries * counted->share_in_the_table;
	}
	if (has_layer && has_records_layer)
		hidden -= rowbranch_entries_counted_for_the_plan(records, records_layer) * share_new_after(records, records_layer, pin_seq);
	if (has_records && !has_records_layer)
		died = keys_died_after(records, pin_seq, keys);
	left = share_left(Min(1.0, Max(0, hidden) / rows), Min(1.0, died / rows), records, layer, layer_id, keys);
	return left < LEFT_WITHIN_THE_ERROR ? 1.0 : 1.0 - left;
}

static double
share_left(double by_the_layer, double by_records, Oid records, Oid layer, int32 layer_id, int keys)
{
	double		by_both = by_the_layer * by_records;

	if (Min(by_the_layer, by_records) > LEFT_WITHIN_THE_ERROR)
		by_both = by_the_layer * share_of_layer_keys_in(records, key_index_of(records), layer, layer_id, keys);
	return Max(0, 1.0 - by_the_layer - by_records + Min(by_records, by_both));
}

static Datum
argument_of(List *arguments, int argument, bool *is_there)
{
	Const	   *given = list_nth(arguments, argument);

	*is_there = IsA(given, Const) && !given->constisnull;
	return *is_there ? given->constvalue : (Datum) 0;
}

static double
rows_of(Oid relation_oid)
{
	Relation	relation = table_open(relation_oid, AccessShareLock);
	BlockNumber blocks = RelationGetNumberOfBlocks(relation);
	double		rows = relation->rd_rel->reltuples;

	if (blocks == 0)
		rows = 0;
	else if (rows <= 0 || relation->rd_rel->relpages == 0)
		rows = blocks * 50.0;
	else
		rows = Max(1, rows / relation->rd_rel->relpages * blocks);
	table_close(relation, NoLock);
	return rows;
}

void
rowbranch_begin_plan(void)
{
	plans_begun++;
}

double
rowbranch_entries_counted_for_the_plan(Oid relation_oid, int32 layer_id)
{
	return counted_for_the_plan(relation_oid, layer_id)->entries;
}

static LayerCounted *
counted_for_the_plan(Oid relation_oid, int32 layer_id)
{
	LayerCounted *counted = &layers_counted[(relation_oid + (uint32) layer_id) % lengthof(layers_counted)];

	if (counted->plan != plans_begun || counted->relation_oid != relation_oid || counted->layer_id != layer_id)
		*counted = (LayerCounted) {plans_begun, relation_oid, layer_id, entries_of_layer(relation_oid, layer_id), -1};
	return counted;
}

static double
entries_of_layer(Oid relation_oid, int32 layer_id)
{
	Relation	index = index_open(key_index_of(relation_oid), NoLock);
	LayerEnd	start = end_of_layer(index, layer_id, false);
	LayerEnd	end = end_of_layer(index, layer_id, true);
	double		entries = start.items == 0 ? 0 : start.leaf == end.leaf ? end.item - start.item : entries_between(index, &start, &end);

	index_close(index, NoLock);
	return Max(0, entries);
}

static LayerEnd
end_of_layer(Relation index, int32 layer_id, bool is_end)
{
	LayerEnd	end = {.leaf = InvalidBlockNumber, .above = InvalidBlockNumber};
	BTScanInsert sought = _bt_mkscankey(index, NULL);
	Buffer		buffer = _bt_getroot(index, NULL, BT_READ);
	double		width = 1;

	if (!BufferIsValid(buffer))
		return end;
	_bt_metaversion(index, &sought->heapkeyspace, &sought->allequalimage);
	sought->anynullkeys = false;
	sought->nextkey = is_end;
	sought->keysz = 1;
	sought->scantid = NULL;
	sought->scankeys[0].sk_flags &= ~SK_ISNULL;
	sought->scankeys[0].sk_argument = Int32GetDatum(layer_id);
	for (;;)
	{
		Page		page = BufferGetPage(buffer);
		BTPageOpaque opaque = BTPageGetOpaque(page);
		OffsetNumber first = P_FIRSTDATAKEY(opaque);
		OffsetNumber low = first;
		OffsetNumber high = PageGetMaxOffsetNumber(page) + 1;
		int			items = high - first;

		if (items <= 0 || P_IGNORE(opaque))
			break;
		while (low < high)
		{
			OffsetNumber middle = low + (high - low) / 2;

			if (_bt_compare(index, sought, page, middle) >= (is_end ? 0 : 1))
				low = middle + 1;
			else
				high = middle;
		}
		if (P_ISLEAF(opaque))
		{
			end.leaf = BufferGetBlockNumber(buffer);
			end.item = low - first;
			end.items = items;
			end.place += width * end.item / items;
			break;
		}
		low = low > first ? low - 1 : low;
		end.above = BufferGetBlockNumber(buffer);
		end.child = low - first;
		end.place += width * end.child / items;
		width /= items;
		buffer = _bt_relandgetbuf(index, buffer, BTreeTupleGetDownLink((IndexTuple) PageGetItem(page, PageGetItemId(page, low))), BT_READ);
	}
	_bt_relbuf(index, buffer);
	pfree(sought);
	return end;
}

static double
entries_between(Relation index, LayerEnd *start, LayerEnd *end)
{
	double		leaves = -1 - start->child;
	double		leaves_seen = 0;
	double		sampled = 0;
	int			samples = 0;
	BlockNumber block = start->above;
	bool		is_counted = false;

	for (int page_number = 0; page_number < PAGES_COUNTED && !is_counted && block != P_NONE && BlockNumberIsValid(block); page_number++)
	{
		Buffer		buffer = _bt_getbuf(index, block, BT_READ);
		Page		page = BufferGetPage(buffer);
		BTPageOpaque opaque = BTPageGetOpaque(page);
		OffsetNumber first = P_FIRSTDATAKEY(opaque);
		int			children = PageGetMaxOffsetNumber(page) + 1 - first;
		int			from = page_number == 0 ? start->child + 1 : 0;
		int			until = block == end->above ? end->child : children;
		BlockNumber within[LEAVES_SAMPLED_UNDER_A_PAGE];
		int			leaves_here = 0;

		is_counted = block == end->above;
		leaves += until;
		for (int leaf = 0; samples < LEAVES_SAMPLED && from < until && leaf < LEAVES_SAMPLED_UNDER_A_PAGE; leaf++)
			within[leaves_here++] = BTreeTupleGetDownLink((IndexTuple) PageGetItem(page, PageGetItemId(page, first + from + (int) ((until - from) * fmod((samples + leaf + 1) * STEP_THAT_FOLLOWS_NO_PERIOD, 1.0)))));
		block = opaque->btpo_next;
		_bt_relbuf(index, buffer);
		for (int leaf = 0; leaf < leaves_here; leaf++)
			sampled += (double) (until - from) / leaves_here * items_of_leaf(index, within[leaf]);
		leaves_seen += leaves_here > 0 ? until - from : 0;
		samples += leaves_here;
	}
	if (!is_counted)
		leaves = (end->place - start->place) * RelationGetNumberOfBlocks(index);
	if (samples == 0)
	{
		sampled = start->items + end->items;
		leaves_seen = 2;
	}
	return start->items - start->item + leaves * sampled / leaves_seen + end->item;
}

static int
items_of_leaf(Relation index, BlockNumber leaf)
{
	Buffer		buffer = _bt_getbuf(index, leaf, BT_READ);
	Page		page = BufferGetPage(buffer);
	int			items = PageGetMaxOffsetNumber(page) + 1 - P_FIRSTDATAKEY(BTPageGetOpaque(page));

	_bt_relbuf(index, buffer);
	return Max(0, items);
}

static double
keys_died_after(Oid records_oid, int64 pin_seq, int keys)
{
	double		rows = rows_of(records_oid);
	double		died;
	double		different = 1;
	Relation	index;

	if (rows == 0)
		return 0;
	died = rows * share_above(records_oid, RECORD_DIED_SEQ, pin_seq);
	if (died == 0)
		return 0;
	index = index_open(key_index_of(records_oid), NoLock);
	for (int i = 0; i < keys; i++)
		different *= different_values(records_oid, index->rd_index->indkey.values[i], rows);
	index_close(index, NoLock);
	return died * Min(1.0, different / rows);
}

bool
rowbranch_ends_with_a_record_after(Oid records_oid, int64 pin_seq)
{
	Relation	records = table_open(records_oid, NoLock);
	BlockNumber blocks = RelationGetNumberOfBlocks(records);
	bool		is_after = false;
	int			seen = 0;

	for (BlockNumber block = blocks; block > 0 && blocks - block < LAST_PAGES_READ && seen == 0; block--)
	{
		Buffer		buffer = ReadBuffer(records, block - 1);
		Page		page = BufferGetPage(buffer);

		LockBuffer(buffer, BUFFER_LOCK_SHARE);
		for (OffsetNumber place = FirstOffsetNumber; place <= PageGetMaxOffsetNumber(page); place++)
		{
			ItemId		item = PageGetItemId(page, place);
			HeapTupleData record = {0};
			bool		is_null;

			if (!ItemIdIsNormal(item))
				continue;
			record.t_len = ItemIdGetLength(item);
			record.t_data = (HeapTupleHeader) PageGetItem(page, item);
			is_after |= DatumGetInt64(heap_getattr(&record, RECORD_DIED_SEQ, RelationGetDescr(records), &is_null)) > pin_seq;
			seen++;
		}
		UnlockReleaseBuffer(buffer);
	}
	table_close(records, NoLock);
	return is_after;
}

static double
share_above(Oid relation_oid, AttrNumber attno, int64 bound)
{
	HeapTuple	statistics = SearchSysCache3(STATRELATTINH, ObjectIdGetDatum(relation_oid), Int16GetDatum(attno), BoolGetDatum(false));
	AttStatsSlot common;
	AttStatsSlot spread;
	double		share = 0;
	double		of_the_common = 0;

	if (!HeapTupleIsValid(statistics))
		return 0;
	if (get_attstatsslot(&common, statistics, STATISTIC_KIND_MCV, InvalidOid, ATTSTATSSLOT_VALUES | ATTSTATSSLOT_NUMBERS))
	{
		for (int i = 0; i < common.nvalues; i++)
		{
			of_the_common += common.numbers[i];
			if (DatumGetInt64(common.values[i]) > bound)
				share += common.numbers[i];
		}
		free_attstatsslot(&common);
	}
	if (get_attstatsslot(&spread, statistics, STATISTIC_KIND_HISTOGRAM, InvalidOid, ATTSTATSSLOT_VALUES))
	{
		int			above = 0;

		while (above < spread.nvalues && DatumGetInt64(spread.values[spread.nvalues - 1 - above]) > bound)
			above++;
		share += Max(0, 1 - of_the_common) * above / spread.nvalues;
		free_attstatsslot(&spread);
	}
	ReleaseSysCache(statistics);
	return Min(1.0, share);
}

static double
share_new_after(Oid records_oid, int32 layer_id, int64 pin_seq)
{
	Relation	records = table_open(records_oid, NoLock);
	BlockNumber blocks = RelationGetNumberOfBlocks(records);
	int			pages = Min(blocks, RECORD_PAGES_SAMPLED);
	int			of_the_layer = 0;
	int			are_new = 0;

	for (int page_number = 0; page_number < pages; page_number++)
	{
		Buffer		buffer = ReadBuffer(records, (BlockNumber) ((page_number + 0.5) * blocks / pages));
		Page		page = BufferGetPage(buffer);

		LockBuffer(buffer, BUFFER_LOCK_SHARE);
		for (OffsetNumber place = FirstOffsetNumber; place <= PageGetMaxOffsetNumber(page); place++)
		{
			ItemId		item = PageGetItemId(page, place);
			HeapTupleData record = {0};
			bool		is_null;

			if (!ItemIdIsNormal(item))
				continue;
			record.t_len = ItemIdGetLength(item);
			record.t_data = (HeapTupleHeader) PageGetItem(page, item);
			if (DatumGetInt32(heap_getattr(&record, RECORD_LAYER, RelationGetDescr(records), &is_null)) != layer_id)
				continue;
			of_the_layer++;
			if (DatumGetBool(heap_getattr(&record, RECORD_ABSENT, RelationGetDescr(records), &is_null)) &&
				DatumGetInt64(heap_getattr(&record, RECORD_DIED_SEQ, RelationGetDescr(records), &is_null)) > pin_seq)
				are_new++;
		}
		UnlockReleaseBuffer(buffer);
	}
	table_close(records, NoLock);
	return of_the_layer == 0 ? 0 : (double) are_new / of_the_layer;
}

static double
different_values(Oid relation_oid, AttrNumber attno, double rows)
{
	HeapTuple	statistics = SearchSysCache3(STATRELATTINH, ObjectIdGetDatum(relation_oid), Int16GetDatum(attno), BoolGetDatum(false));
	double		different = rows;

	if (HeapTupleIsValid(statistics))
	{
		different = ((Form_pg_statistic) GETSTRUCT(statistics))->stadistinct;
		if (different <= 0)
			different = different == 0 ? rows : -different * rows;
		ReleaseSysCache(statistics);
	}
	return Max(1, different);
}

static Oid
primary_key_of(Oid relation_oid)
{
	Relation	relation = table_open(relation_oid, NoLock);
	Oid			primary_key;

	RelationGetIndexList(relation);
	primary_key = RelationGetPrimaryKeyIndex(relation, false);
	table_close(relation, NoLock);
	return primary_key;
}

static double
share_of_layer_keys_in(Oid table_oid, Oid index_oid, Oid layer_oid, int32 layer_id, int keys)
{
	Relation	index_of_layer = index_open(key_index_of(layer_oid), NoLock);
	Relation	table = table_open(table_oid, NoLock);
	Relation	index;
	IndexScanDesc scan;
	ScanKeyData conditions[INDEX_MAX_KEYS];
	double		start = end_of_layer(index_of_layer, layer_id, false).place;
	double		end = end_of_layer(index_of_layer, layer_id, true).place;
	bool		compares_by_fixed_names = rowbranch_compares_keys_by_fixed_names(table_beside(layer_oid));
	int			settings_level = compares_by_fixed_names ? rowbranch_begin_fixed_names() : 0;
	int			asked = 0;
	int			found = 0;

	index = index_open(index_oid, AccessShareLock);
	for (int i = 0; i < keys; i++)
	{
		Oid			compared_as = index->rd_opcintype[i];
		Oid			equality = get_opfamily_member(index->rd_opfamily[i], compared_as, compared_as, BTEqualStrategyNumber);

		ScanKeyEntryInitialize(&conditions[i], 0, i + 1, BTEqualStrategyNumber, InvalidOid, index->rd_indcollation[i], get_opcode(equality), (Datum) 0);
	}
	scan = index_beginscan(table, index, GetActiveSnapshot(), NULL, keys, 0);
	for (int sample = 0; sample < SAMPLED_KEYS; sample++)
	{
		Datum		key[INDEX_MAX_KEYS];

		if (!key_at(index_of_layer, start + (end - start) * (sample + 0.5) / SAMPLED_KEYS, key, keys))
			continue;
		for (int i = 0; i < keys; i++)
			conditions[i].sk_argument = key[i];
		index_rescan(scan, conditions, keys, NULL, 0);
		asked++;
		if (index_getnext_tid(scan, ForwardScanDirection) != NULL)
			found++;
	}
	index_endscan(scan);
	if (compares_by_fixed_names)
		AtEOXact_GUC(false, settings_level);
	index_close(index, NoLock);
	table_close(table, NoLock);
	index_close(index_of_layer, NoLock);
	return asked == 0 ? 1.0 : (double) found / asked;
}

static bool
key_at(Relation index, double place, Datum *key, int keys)
{
	Buffer		buffer = _bt_getroot(index, NULL, BT_READ);
	bool		is_found = false;

	if (!BufferIsValid(buffer))
		return false;
	for (;;)
	{
		Page		page = BufferGetPage(buffer);
		BTPageOpaque opaque = BTPageGetOpaque(page);
		OffsetNumber first = P_FIRSTDATAKEY(opaque);
		int			items = PageGetMaxOffsetNumber(page) + 1 - first;
		int			item = Min(items - 1, (int) (place * items));
		IndexTuple	entry;

		if (items <= 0 || P_IGNORE(opaque))
			break;
		entry = (IndexTuple) PageGetItem(page, PageGetItemId(page, first + item));
		if (P_ISLEAF(opaque))
		{
			for (int i = 0; i < keys; i++)
			{
				CompactAttribute *column = TupleDescCompactAttr(RelationGetDescr(index), i + 1);
				bool		is_null;

				key[i] = datumCopy(index_getattr(entry, i + 2, RelationGetDescr(index), &is_null), column->attbyval, column->attlen);
			}
			is_found = true;
			break;
		}
		place = place * items - item;
		buffer = _bt_relandgetbuf(index, buffer, BTreeTupleGetDownLink(entry), BT_READ);
	}
	_bt_relbuf(index, buffer);
	return is_found;
}
