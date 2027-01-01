#include "postgres.h"

#include "access/htup_details.h"
#include "access/table.h"
#include "access/tableam.h"
#include "access/transam.h"
#include "access/xact.h"
#include "catalog/namespace.h"
#include "catalog/pg_type.h"
#include "commands/sequence.h"
#include "executor/spi.h"
#include "executor/tuptable.h"
#include "fmgr.h"
#include "funcapi.h"
#include "miscadmin.h"
#include "parser/parse_func.h"
#include "port/atomics.h"
#include "storage/ipc.h"
#include "storage/lmgr.h"
#include "storage/proc.h"
#include "storage/shmem.h"
#include "storage/spin.h"
#include "utils/builtins.h"
#include "utils/fmgrprotos.h"
#include "utils/inval.h"
#include "utils/lsyscache.h"
#include "utils/rel.h"
#include "utils/snapmgr.h"
#include "utils/syscache.h"

#include "rowbranch.h"

PG_FUNCTION_INFO_V1(rowbranch_pin_reserve);
PG_FUNCTION_INFO_V1(rowbranch_take_pin);
PG_FUNCTION_INFO_V1(rowbranch_take_pin_of_a_tag);
PG_FUNCTION_INFO_V1(rowbranch_next_layer);
PG_FUNCTION_INFO_V1(rowbranch_pin_state);

#define DATABASE_SLOTS 64
#define SEQS_BETWEEN_PINS INT64CONST(4294967296)

typedef struct DatabasePins
{
	Oid			database;
	pg_atomic_uint64 newest_pin_seq;
	pg_atomic_uint32 pins_being_taken;
	pg_atomic_uint32 newest_pin_seq_loaded;
} DatabasePins;

typedef struct RowbranchShared
{
	slock_t		slot_lock;
	DatabasePins slots[DATABASE_SLOTS];
} RowbranchShared;

static RowbranchShared *shared_state = NULL;
static DatabasePins *database_pins = NULL;
static shmem_request_hook_type previous_shmem_request_hook = NULL;
static shmem_startup_hook_type previous_shmem_startup_hook = NULL;
static bool pin_reserved = false;
static LocalTransactionId reserved_in_transaction = InvalidLocalTransactionId;
static bool callbacks_registered = false;
static FullTransactionId own_pin_xid = {0};
static int64 own_pin_seq = 0;
static uint64 pins_taken = 0;

static DatabasePins *slot_of_this_database(bool is_wanted);
static void free_slots_of_dropped_databases(void);
static int64 newest_pin_seq(DatabasePins *pins);
static int64 take_pin(Datum *tables_enabled);
static Datum tables_enabled_in_the_snapshot(void);
static int64 number_after_the_last_of(Oid sequence, int64 at_least, int64 step);

static void
request_shared_memory(void)
{
	if (previous_shmem_request_hook)
		previous_shmem_request_hook();
	RequestAddinShmemSpace(MAXALIGN(sizeof(RowbranchShared)));
	rowbranch_request_shared_sets();
}

static void
attach_shared_memory(void)
{
	bool		found;
	int			slot;

	if (previous_shmem_startup_hook)
		previous_shmem_startup_hook();
	rowbranch_attach_shared_sets();
	shared_state = ShmemInitStruct("pg_rowbranch", sizeof(RowbranchShared), &found);
	if (found)
		return;
	SpinLockInit(&shared_state->slot_lock);
	for (slot = 0; slot < DATABASE_SLOTS; slot++)
	{
		shared_state->slots[slot].database = InvalidOid;
		pg_atomic_init_u64(&shared_state->slots[slot].newest_pin_seq, 0);
		pg_atomic_init_u32(&shared_state->slots[slot].pins_being_taken, 0);
		pg_atomic_init_u32(&shared_state->slots[slot].newest_pin_seq_loaded, 0);
	}
}

void
rowbranch_install_shared_memory_hooks(void)
{
	previous_shmem_request_hook = shmem_request_hook;
	shmem_request_hook = request_shared_memory;
	previous_shmem_startup_hook = shmem_startup_hook;
	shmem_startup_hook = attach_shared_memory;
}

static DatabasePins *
pins_of_this_database(void)
{
	if (database_pins != NULL)
		return database_pins;
	database_pins = slot_of_this_database(true);
	if (database_pins == NULL)
	{
		free_slots_of_dropped_databases();
		database_pins = slot_of_this_database(true);
	}
	if (database_pins == NULL)
		ereport(ERROR,
				(errcode(ERRCODE_CONFIGURATION_LIMIT_EXCEEDED),
				 errmsg("pg_rowbranch keeps pins for at most %d databases of one server at a time", DATABASE_SLOTS)));
	return database_pins;
}

void
rowbranch_require_the_preload(void)
{
	if (shared_state == NULL)
		ereport(ERROR,
				(errcode(ERRCODE_OBJECT_NOT_IN_PREREQUISITE_STATE),
				 errmsg("pg_rowbranch must be loaded through shared_preload_libraries"),
				 errhint("Add pg_rowbranch to the setting shared_preload_libraries and restart the server.")));
}

static DatabasePins *
slot_of_this_database(bool is_wanted)
{
	DatabasePins *found = NULL;
	int			slot;

	rowbranch_require_the_preload();
	SpinLockAcquire(&shared_state->slot_lock);
	for (slot = 0; slot < DATABASE_SLOTS && found == NULL; slot++)
	{
		if (shared_state->slots[slot].database == MyDatabaseId)
			found = &shared_state->slots[slot];
	}
	for (slot = 0; is_wanted && slot < DATABASE_SLOTS && found == NULL; slot++)
	{
		if (shared_state->slots[slot].database == InvalidOid)
		{
			shared_state->slots[slot].database = MyDatabaseId;
			found = &shared_state->slots[slot];
		}
	}
	SpinLockRelease(&shared_state->slot_lock);
	return found;
}

static void
free_slots_of_dropped_databases(void)
{
	Oid			databases[DATABASE_SLOTS];
	int			slot;

	SpinLockAcquire(&shared_state->slot_lock);
	for (slot = 0; slot < DATABASE_SLOTS; slot++)
		databases[slot] = shared_state->slots[slot].database;
	SpinLockRelease(&shared_state->slot_lock);
	AcceptInvalidationMessages();
	for (slot = 0; slot < DATABASE_SLOTS; slot++)
	{
		if (!OidIsValid(databases[slot]) || SearchSysCacheExists1(DATABASEOID, ObjectIdGetDatum(databases[slot])))
			continue;
		SpinLockAcquire(&shared_state->slot_lock);
		if (shared_state->slots[slot].database == databases[slot])
		{
			pg_atomic_write_u64(&shared_state->slots[slot].newest_pin_seq, 0);
			pg_atomic_write_u32(&shared_state->slots[slot].pins_being_taken, 0);
			pg_atomic_write_u32(&shared_state->slots[slot].newest_pin_seq_loaded, 0);
			shared_state->slots[slot].database = InvalidOid;
		}
		SpinLockRelease(&shared_state->slot_lock);
	}
}

static void
publish_pin_seq(DatabasePins *pins, int64 pin_seq)
{
	uint64		published = pg_atomic_read_u64(&pins->newest_pin_seq);

	while (published < (uint64) pin_seq &&
		   !pg_atomic_compare_exchange_u64(&pins->newest_pin_seq, &published, (uint64) pin_seq))
		;
}

static void
load_newest_pin_seq(DatabasePins *pins)
{
	Relation	stored_pins = table_open(get_relname_relid("pins", get_namespace_oid("rowbranch", false)), AccessShareLock);
	TupleTableSlot *stored_pin = table_slot_create(stored_pins, NULL);
	TableScanDesc scan = table_beginscan(stored_pins, SnapshotAny, 0, NULL);
	int64		newest_stored_seq = 0;

	while (table_scan_getnextslot(scan, ForwardScanDirection, stored_pin))
	{
		bool		is_null;

		newest_stored_seq = Max(newest_stored_seq, DatumGetInt64(slot_getattr(stored_pin, 1, &is_null)));
	}
	table_endscan(scan);
	ExecDropSingleTupleTableSlot(stored_pin);
	table_close(stored_pins, AccessShareLock);
	publish_pin_seq(pins, newest_stored_seq);
	pg_atomic_write_u32(&pins->newest_pin_seq_loaded, 1);
}

bool
rowbranch_no_pin_can_need(int64 born_seq)
{
	if (rowbranch_is_a_pin_reserved())
		return false;
	return born_seq > newest_pin_seq(pins_of_this_database());
}

bool
rowbranch_is_a_pin_reserved(void)
{
	DatabasePins *pins = pins_of_this_database();

	return pg_atomic_read_membarrier_u32(&pins->pins_being_taken) != 0;
}

int64
rowbranch_seq_of_a_write(int64 newest_seq_of_the_key, bool adds_a_record)
{
	int64		after_the_newest_pin = newest_pin_seq(pins_of_this_database()) + 1;
	int64		after_the_key = newest_seq_of_the_key + (adds_a_record ? 1 : 0);
	int64		seq = Max(after_the_newest_pin, after_the_key);

	if (seq % SEQS_BETWEEN_PINS == 0)
		ereport(ERROR,
				(errcode(ERRCODE_PROGRAM_LIMIT_EXCEEDED),
				 errmsg("a row cannot keep more than %lld versions between two branches or tags", (long long) SEQS_BETWEEN_PINS - 1)));
	return seq;
}

static int64
newest_pin_seq(DatabasePins *pins)
{
	if (pg_atomic_read_u32(&pins->newest_pin_seq_loaded) == 0)
		load_newest_pin_seq(pins);
	return (int64) pg_atomic_read_u64(&pins->newest_pin_seq);
}

uint64
rowbranch_pins_taken_by_this_session(void)
{
	return pins_taken;
}

bool
rowbranch_this_transaction_pinned_after(int64 seq)
{
	return FullTransactionIdIsValid(own_pin_xid) &&
		FullTransactionIdEquals(own_pin_xid, GetTopFullTransactionIdIfAny()) &&
		own_pin_seq > seq;
}

static void
release_pin_reservation(void)
{
	if (pin_reserved && database_pins != NULL)
		pg_atomic_fetch_sub_u32(&database_pins->pins_being_taken, 1);
	pin_reserved = false;
}

static void
release_reservation_at_exit(int code, Datum arg)
{
	release_pin_reservation();
}

static void
release_reservation_at_abort(XactEvent event, void *arg)
{
	if (event == XACT_EVENT_ABORT)
		release_pin_reservation();
}

static void
reserve_pin(DatabasePins *pins)
{
	if (!callbacks_registered)
	{
		before_shmem_exit(release_reservation_at_exit, (Datum) 0);
		RegisterXactCallback(release_reservation_at_abort, NULL);
		callbacks_registered = true;
	}
	pg_atomic_fetch_add_u32(&pins->pins_being_taken, 1);
	pin_reserved = true;
	reserved_in_transaction = MyProc->vxid.lxid;
}

static void
store_pin(int64 pin_seq, char *snapshot_text)
{
	Oid			argument_types[4] = {INT8OID, TEXTOID, TEXTOID, TEXTOID};
	Datum		arguments[4];

	arguments[0] = Int64GetDatum(pin_seq);
	arguments[1] = CStringGetTextDatum(snapshot_text);
	arguments[2] = CStringGetTextDatum(psprintf(UINT64_FORMAT, U64FromFullTransactionId(GetTopFullTransactionId())));
	arguments[3] = CStringGetTextDatum(GetUserNameFromId(GetOuterUserId(), false));
	if (SPI_connect() != SPI_OK_CONNECT)
		elog(ERROR, "could not connect to SPI");
	if (SPI_execute_with_args("INSERT INTO rowbranch.pins (seq, snapshot, xid, taken_by) VALUES ($1, $2::pg_snapshot, $3::xid8, $4::name)",
							  4, argument_types, arguments, NULL, false, 0) != SPI_OK_INSERT)
		elog(ERROR, "could not store the pin");
	SPI_finish();
}

Datum
rowbranch_pin_reserve(PG_FUNCTION_ARGS)
{
	DatabasePins *pins;

	rowbranch_only_the_extension_body("pin_reserve");
	pins = pins_of_this_database();
	if (pin_reserved)
		ereport(ERROR,
				(errcode(ERRCODE_OBJECT_NOT_IN_PREREQUISITE_STATE),
				 errmsg("this session already reserved a pin")));
	if (IsTransactionBlock())
		ereport(ERROR,
				(errcode(ERRCODE_ACTIVE_SQL_TRANSACTION),
				 errmsg("rowbranch.pin_reserve() cannot run inside a transaction block")));
	reserve_pin(pins);
	PG_RETURN_VOID();
}

Datum
rowbranch_take_pin(PG_FUNCTION_ARGS)
{
	rowbranch_only_the_extension_body("take_pin");
	PG_RETURN_INT64(take_pin(NULL));
}

Datum
rowbranch_take_pin_of_a_tag(PG_FUNCTION_ARGS)
{
	TupleDesc	result_type;
	Datum		values[2];
	bool		nulls[2] = {false, false};

	rowbranch_only_the_extension_body("take_pin_of_a_tag");
	if (get_call_result_type(fcinfo, NULL, &result_type) != TYPEFUNC_COMPOSITE)
		elog(ERROR, "rowbranch.take_pin_of_a_tag() must return a row");
	values[0] = Int64GetDatum(take_pin(&values[1]));
	PG_RETURN_DATUM(HeapTupleGetDatum(heap_form_tuple(BlessTupleDesc(result_type), values, nulls)));
}

static int64
take_pin(Datum *tables_enabled)
{
	DatabasePins *pins = pins_of_this_database();
	Oid			write_seq = get_relname_relid("write_seq", get_namespace_oid("rowbranch", false));
	bool		at_transaction_snapshot = pin_reserved && IsolationUsesXactSnapshot() &&
		MyProc->vxid.lxid != reserved_in_transaction;
	char	   *volatile snapshot_text = NULL;
	volatile int64 pin_seq = 0;

	if (rowbranch_this_transaction_left_rows_without_history())
		ereport(ERROR,
				(errcode(ERRCODE_FEATURE_NOT_SUPPORTED),
				 errmsg("a branch cannot be made in the transaction that rewrote a table enabled for branching or made its history again")));
	if (!pin_reserved)
		reserve_pin(pins);
	PG_TRY();
	{
		if (at_transaction_snapshot)
			rowbranch_refuse_snapshot_older_than_any_mark(GetTransactionSnapshot());
		PushActiveSnapshot(at_transaction_snapshot ? GetTransactionSnapshot() : GetLatestSnapshot());
		snapshot_text = DatumGetCString(DirectFunctionCall1(pg_snapshot_out,
															DirectFunctionCall1Coll(pg_current_snapshot, InvalidOid, (Datum) 0)));
		if (tables_enabled != NULL)
			*tables_enabled = tables_enabled_in_the_snapshot();
		PopActiveSnapshot();
		pin_seq = number_after_the_last_of(write_seq, newest_pin_seq(pins), SEQS_BETWEEN_PINS);
		publish_pin_seq(pins, pin_seq);
	}
	PG_FINALLY();
	{
		release_pin_reservation();
	}
	PG_END_TRY();
	store_pin(pin_seq, snapshot_text);
	own_pin_xid = GetTopFullTransactionId();
	own_pin_seq = pin_seq;
	pins_taken++;
	return pin_seq;
}

static Datum
tables_enabled_in_the_snapshot(void)
{
	return OidFunctionCall0(LookupFuncName(list_make2(makeString("rowbranch"), makeString("oids_of_enabled_tables")), 0, NULL, false));
}

Datum
rowbranch_next_layer(PG_FUNCTION_ARGS)
{
	Oid			layer_seq = get_relname_relid("layer_seq", get_namespace_oid("rowbranch", false));

	rowbranch_only_the_extension_body("next_layer");
	PG_RETURN_DATUM(DirectFunctionCall1(int84, Int64GetDatum(number_after_the_last_of(layer_seq, 0, 1))));
}

static int64
number_after_the_last_of(Oid sequence, int64 at_least, int64 step)
{
	LOCAL_FCINFO(last_value, 1);
	Datum		last;
	int64		number;

	LockRelationOid(sequence, ShareUpdateExclusiveLock);
	InitFunctionCallInfoData(*last_value, NULL, 1, InvalidOid, NULL, NULL);
	last_value->args[0].value = ObjectIdGetDatum(sequence);
	last_value->args[0].isnull = false;
	last = pg_sequence_last_value(last_value);
	number = Max(last_value->isnull ? 0 : DatumGetInt64(last), at_least) + step;
	DirectFunctionCall2(setval_oid, ObjectIdGetDatum(sequence), Int64GetDatum(number));
	UnlockRelationOid(sequence, ShareUpdateExclusiveLock);
	return number;
}

Datum
rowbranch_pin_state(PG_FUNCTION_ARGS)
{
	DatabasePins *pins = database_pins != NULL ? database_pins : slot_of_this_database(false);
	TupleDesc	result_type;
	Datum		values[2];
	bool		nulls[2] = {false, false};

	if (get_call_result_type(fcinfo, NULL, &result_type) != TYPEFUNC_COMPOSITE)
		elog(ERROR, "rowbranch.pin_state() must return a row");
	values[0] = Int64GetDatum(pins == NULL ? 0 : (int64) pg_atomic_read_u64(&pins->newest_pin_seq));
	values[1] = Int32GetDatum(pins == NULL ? 0 : (int32) pg_atomic_read_u32(&pins->pins_being_taken));
	PG_RETURN_DATUM(HeapTupleGetDatum(heap_form_tuple(BlessTupleDesc(result_type), values, nulls)));
}
