#include "postgres.h"

#include "access/htup_details.h"
#include "access/sequence.h"
#include "access/xact.h"
#include "access/xlog.h"
#include "access/xloginsert.h"
#include "catalog/pg_sequence.h"
#include "commands/sequence.h"
#include "fmgr.h"
#include "miscadmin.h"
#include "storage/bufmgr.h"
#include "tcop/utility.h"
#include "utils/acl.h"
#include "utils/rel.h"
#include "utils/syscache.h"

#include "counter.h"

#define COUNTER_SEQ_MAGIC 0x1717
#define COUNTER_LOG_VALS 32

PG_FUNCTION_INFO_V1(rowbranch_draw);

static Form_pg_sequence_data read_counter_tuple(Relation seqrel, Buffer *buf, HeapTuple seqdatatuple);

Datum
rowbranch_draw(PG_FUNCTION_ARGS)
{
	PG_RETURN_INT64(rowbranch_draw_counter(PG_GETARG_OID(0)));
}

int64
rowbranch_draw_counter(Oid relid)
{
	Relation	seqrel = sequence_open(relid, RowExclusiveLock);
	HeapTuple	pgstuple;
	Form_pg_sequence pgsform;
	int64		incby;
	int64		maxv;
	Buffer		buf;
	Page		page;
	HeapTupleData seqdatatuple;
	Form_pg_sequence_data seq;
	int64		next;
	int64		drawn;
	int64		fetch;
	int64		log;
	bool		have_drawn;
	bool		logit = false;

	if (pg_class_aclcheck(relid, GetUserId(), ACL_USAGE | ACL_UPDATE) != ACLCHECK_OK)
		ereport(ERROR,
				(errcode(ERRCODE_INSUFFICIENT_PRIVILEGE),
				 errmsg("permission denied for sequence %s", RelationGetRelationName(seqrel))));
	if (!seqrel->rd_islocaltemp)
		PreventCommandIfReadOnly("nextval()");
	PreventCommandIfParallelMode("nextval()");

	pgstuple = SearchSysCache1(SEQRELID, ObjectIdGetDatum(relid));
	if (!HeapTupleIsValid(pgstuple))
		elog(ERROR, "cache lookup failed for sequence %u", relid);
	pgsform = (Form_pg_sequence) GETSTRUCT(pgstuple);
	incby = pgsform->seqincrement;
	maxv = pgsform->seqmax;
	if (incby <= 0 || pgsform->seqcycle)
		elog(ERROR, "rowbranch: counter \"%s\" must ascend without cycling", RelationGetRelationName(seqrel));
	ReleaseSysCache(pgstuple);

	seq = read_counter_tuple(seqrel, &buf, &seqdatatuple);
	page = BufferGetPage(buf);
	next = drawn = seq->last_value;
	have_drawn = !seq->is_called;
	fetch = have_drawn ? 0 : 1;
	log = seq->log_cnt;
	if (log < fetch || !seq->is_called || PageGetLSN(page) <= GetRedoRecPtr())
	{
		fetch = log = fetch + COUNTER_LOG_VALS;
		logit = true;
	}
	while (fetch > 0)
	{
		if ((maxv >= 0 && next > maxv - incby) || (maxv < 0 && next + incby > maxv))
		{
			if (have_drawn)
				break;
			ereport(ERROR,
					(errcode(ERRCODE_SEQUENCE_GENERATOR_LIMIT_EXCEEDED),
					 errmsg("nextval: reached maximum value of sequence \"%s\" (%" PRId64 ")",
							RelationGetRelationName(seqrel), maxv)));
		}
		next += incby;
		fetch--;
		if (!have_drawn)
		{
			log--;
			drawn = next;
			have_drawn = true;
		}
	}
	log -= fetch;

	if (logit && RelationNeedsWAL(seqrel))
		GetTopTransactionId();

	START_CRIT_SECTION();
	MarkBufferDirty(buf);
	if (logit && RelationNeedsWAL(seqrel))
	{
		xl_seq_rec	xlrec;
		XLogRecPtr	recptr;

		XLogBeginInsert();
		XLogRegisterBuffer(0, buf, REGBUF_WILL_INIT);
		seq->last_value = next;
		seq->is_called = true;
		seq->log_cnt = 0;
		xlrec.locator = seqrel->rd_locator;
		XLogRegisterData(&xlrec, sizeof(xl_seq_rec));
		XLogRegisterData(seqdatatuple.t_data, seqdatatuple.t_len);
		recptr = XLogInsert(RM_SEQ_ID, XLOG_SEQ_LOG);
		PageSetLSN(page, recptr);
	}
	seq->last_value = drawn;
	seq->is_called = true;
	seq->log_cnt = log;
	END_CRIT_SECTION();

	UnlockReleaseBuffer(buf);
	sequence_close(seqrel, NoLock);
	return drawn;
}

static Form_pg_sequence_data
read_counter_tuple(Relation seqrel, Buffer *buf, HeapTuple seqdatatuple)
{
	Page		page;
	ItemId		lp;

	*buf = ReadBuffer(seqrel, 0);
	LockBuffer(*buf, BUFFER_LOCK_EXCLUSIVE);
	page = BufferGetPage(*buf);
	if (*(uint32 *) PageGetSpecialPointer(page) != COUNTER_SEQ_MAGIC)
		elog(ERROR, "bad magic number in sequence \"%s\": %08X", RelationGetRelationName(seqrel),
			 *(uint32 *) PageGetSpecialPointer(page));
	lp = PageGetItemId(page, FirstOffsetNumber);
	seqdatatuple->t_data = (HeapTupleHeader) PageGetItem(page, lp);
	seqdatatuple->t_len = ItemIdGetLength(lp);
	if (HeapTupleHeaderGetRawXmax(seqdatatuple->t_data) != InvalidTransactionId)
	{
		HeapTupleHeaderSetXmax(seqdatatuple->t_data, InvalidTransactionId);
		seqdatatuple->t_data->t_infomask &= ~HEAP_XMAX_COMMITTED;
		seqdatatuple->t_data->t_infomask |= HEAP_XMAX_INVALID;
		MarkBufferDirtyHint(*buf, true);
	}
	return (Form_pg_sequence_data) GETSTRUCT(seqdatatuple);
}
