#include "postgres.h"

#include "access/parallel.h"
#include "access/xact.h"
#include "fmgr.h"
#include "miscadmin.h"
#include "storage/condition_variable.h"
#include "storage/dsm.h"
#include "storage/ipc.h"
#include "storage/lwlock.h"
#include "storage/proc.h"
#include "storage/shmem.h"
#include "utils/snapmgr.h"
#include "utils/wait_event.h"

#include "rowbranch.h"

#define SETS_AT_ONCE 1024
#define SHARED_SETS_NAME "pg_rowbranch hidden keys"

typedef struct SharedSet
{
	int			holders;
	RowbranchSetState state;
	int			leader;
	TransactionId xmin;
	TransactionId xmax;
	uint32		running;
	int32		running_below;
	CommandId	command;
	RowbranchSetName name;
	dsm_handle	handle;
	ConditionVariable finished;
} SharedSet;

typedef struct SharedSets
{
	Size		most_bytes;
	SharedSet	sets[SETS_AT_ONCE];
} SharedSets;

static SharedSets *shared = NULL;
static LWLock *lock = NULL;
static uint32 wait_event = 0;

static int	leader_of_this_process(void);
static bool is_of_this_scan(SharedSet *set, const RowbranchSetName *name);
static int32 running_below(Snapshot snapshot);

void
rowbranch_request_shared_sets(void)
{
	RequestAddinShmemSpace(MAXALIGN(sizeof(SharedSets)));
	RequestNamedLWLockTranche(SHARED_SETS_NAME, 1);
}

void
rowbranch_attach_shared_sets(void)
{
	bool		found;

	shared = ShmemInitStruct(SHARED_SETS_NAME, sizeof(SharedSets), &found);
	lock = &GetNamedLWLockTranche(SHARED_SETS_NAME)->lock;
	if (found)
		return;
	memset(shared, 0, sizeof(SharedSets));
	for (int at = 0; at < SETS_AT_ONCE; at++)
		ConditionVariableInit(&shared->sets[at].finished);
}

bool
rowbranch_sets_are_shared(void)
{
	return shared != NULL && (IsParallelWorker() || IsInParallelMode());
}

static int
leader_of_this_process(void)
{
	return IsParallelWorker() ? MyProc->lockGroupLeader->pid : MyProcPid;
}

static bool
is_of_this_scan(SharedSet *set, const RowbranchSetName *name)
{
	Snapshot	snapshot = GetActiveSnapshot();

	return set->holders > 0 && set->leader == leader_of_this_process() && set->command == snapshot->curcid &&
		set->xmin == snapshot->xmin && set->xmax == snapshot->xmax && set->running == snapshot->xcnt && set->running_below == running_below(snapshot) &&
		set->name.relation == name->relation && set->name.layer == name->layer && set->name.pin == name->pin && set->name.at_pin == name->at_pin;
}

static int32
running_below(Snapshot snapshot)
{
	return snapshot->suboverflowed ? 0 : snapshot->subxcnt;
}

int
rowbranch_hold_shared_set(const RowbranchSetName *name, bool may_be_built_here, RowbranchSetState *state)
{
	Snapshot	snapshot = GetActiveSnapshot();
	int			held = -1;
	int			unused = -1;

	*state = SET_IS_NOT_THERE;
	LWLockAcquire(lock, LW_EXCLUSIVE);
	for (int at = 0; at < SETS_AT_ONCE && held < 0; at++)
	{
		if (is_of_this_scan(&shared->sets[at], name))
			held = at;
		else if (unused < 0 && shared->sets[at].holders == 0)
			unused = at;
	}
	if (held >= 0)
	{
		*state = shared->sets[held].state;
		shared->sets[held].holders++;
	}
	else if (may_be_built_here && unused >= 0)
	{
		SharedSet  *set = &shared->sets[unused];

		held = unused;
		*state = SET_IS_BUILT_HERE;
		set->holders = 1;
		set->state = SET_IS_BEING_BUILT;
		set->leader = leader_of_this_process();
		set->xmin = snapshot->xmin;
		set->xmax = snapshot->xmax;
		set->running = snapshot->xcnt;
		set->running_below = running_below(snapshot);
		set->command = snapshot->curcid;
		set->name = *name;
		set->handle = DSM_HANDLE_INVALID;
	}
	LWLockRelease(lock);
	return held;
}

void
rowbranch_finish_shared_set(int at, dsm_segment *segment)
{
	SharedSet  *set = &shared->sets[at];

	if (segment != NULL)
		dsm_pin_segment(segment);
	LWLockAcquire(lock, LW_EXCLUSIVE);
	set->handle = segment == NULL ? DSM_HANDLE_INVALID : dsm_segment_handle(segment);
	set->state = segment == NULL ? SET_CANNOT_BE_HELD : SET_IS_THERE;
	if (segment != NULL)
		shared->most_bytes = Max(shared->most_bytes, dsm_segment_map_length(segment));
	LWLockRelease(lock);
	ConditionVariableBroadcast(&set->finished);
}

dsm_handle
rowbranch_wait_for_shared_set(int at)
{
	SharedSet  *set = &shared->sets[at];
	RowbranchSetState state;
	dsm_handle	handle;

	if (wait_event == 0)
		wait_event = WaitEventExtensionNew("RowbranchHiddenKeys");
	ConditionVariablePrepareToSleep(&set->finished);
	for (;;)
	{
		LWLockAcquire(lock, LW_SHARED);
		state = set->state;
		handle = set->handle;
		LWLockRelease(lock);
		if (state != SET_IS_BEING_BUILT)
			break;
		ConditionVariableSleep(&set->finished, wait_event);
	}
	ConditionVariableCancelSleep();
	return state == SET_IS_THERE ? handle : DSM_HANDLE_INVALID;
}

void
rowbranch_let_go_of_shared_set(int at, bool is_left_unfinished)
{
	SharedSet  *set = &shared->sets[at];
	dsm_handle	unused = DSM_HANDLE_INVALID;

	LWLockAcquire(lock, LW_EXCLUSIVE);
	if (is_left_unfinished)
		set->state = SET_CANNOT_BE_HELD;
	if (--set->holders == 0)
	{
		unused = set->handle;
		set->handle = DSM_HANDLE_INVALID;
	}
	LWLockRelease(lock);
	if (is_left_unfinished)
		ConditionVariableBroadcast(&set->finished);
	if (unused != DSM_HANDLE_INVALID)
		dsm_unpin_segment(unused);
}

PGDLLEXPORT Size
rowbranch_most_bytes_of_shared_sets(bool is_begun_anew, int *sets_now)
{
	Size		most;

	*sets_now = 0;
	if (shared == NULL)
		return 0;
	LWLockAcquire(lock, LW_EXCLUSIVE);
	most = shared->most_bytes;
	if (is_begun_anew)
		shared->most_bytes = 0;
	for (int at = 0; at < SETS_AT_ONCE; at++)
		*sets_now += shared->sets[at].holders > 0;
	LWLockRelease(lock);
	return most;
}
