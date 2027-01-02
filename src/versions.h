#ifndef ROWBRANCH_VERSIONS_H
#define ROWBRANCH_VERSIONS_H

#include "postgres.h"

#if PG_VERSION_NUM < 180000 || PG_VERSION_NUM >= 200000
#error "pg_rowbranch needs PostgreSQL 18 or 19"
#endif

#include "access/genam.h"
#include "access/tableam.h"
#include "catalog/index.h"
#include "commands/defrem.h"
#include "executor/executor.h"
#include "nodes/plannodes.h"
#include "utils/typcache.h"

#if PG_VERSION_NUM >= 190000
#include "commands/repack.h"

#define SINCE_19(...) __VA_ARGS__
#define ALSO_SINCE_19(...) , __VA_ARGS__

#define table_beginscan(table, snapshot, key_count, keys) \
	table_beginscan(table, snapshot, key_count, keys, SO_NONE)
#define table_beginscan_bm(table, snapshot, key_count, keys) \
	table_beginscan_bm(table, snapshot, key_count, keys, SO_NONE)
#define table_index_fetch_begin(table) \
	table_index_fetch_begin(table, SO_NONE)
#define index_beginscan(table, index, snapshot, instrument, key_count, order_count) \
	index_beginscan(table, index, snapshot, instrument, key_count, order_count, SO_NONE)
#define table_tuple_delete(table, place, command, snapshot, crosscheck, waits, failure, changes_partition) \
	table_tuple_delete(table, place, command, (changes_partition) ? TABLE_DELETE_CHANGING_PARTITION : 0, snapshot, crosscheck, waits, failure)
#define table_tuple_update(table, place, slot, command, snapshot, crosscheck, waits, failure, lock_mode, update_indexes) \
	table_tuple_update(table, place, slot, command, 0, snapshot, crosscheck, waits, failure, lock_mode, update_indexes)
#define ExecInsertIndexTuples(written, slot, estate, is_update, no_duplicate_error, conflict, arbiters, only_summarizing) \
	ExecInsertIndexTuples(written, estate, \
						  ((is_update) ? EIIT_IS_UPDATE : 0) | ((no_duplicate_error) ? EIIT_NO_DUPE_ERROR : 0) | ((only_summarizing) ? EIIT_ONLY_SUMMARIZING : 0), \
						  slot, arbiters, conflict)
#define DefineIndex(...) DefineIndex(NULL, __VA_ARGS__)
#define DomainHasConstraints(type_oid) DomainHasConstraints(type_oid, NULL)
#define index_build(table, index, shape, is_reindex, is_parallel) \
	index_build(table, index, shape, is_reindex, is_parallel, true)
#define finish_heap_swap(old, new, is_catalog, swaps_toast, checks, is_internal, frozen, cutoff, persistence) \
	finish_heap_swap(old, new, is_catalog, swaps_toast, checks, is_internal, true, frozen, cutoff, persistence)
#else
#include "commands/cluster.h"

#define SINCE_19(...)
#define ALSO_SINCE_19(...)
#define TupleDescFinalize(columns) ((void) 0)
#endif

static inline List *
rowbranch_relations_written_by(PlannedStmt *statement)
{
#if PG_VERSION_NUM >= 190000
	List	   *written = NIL;
	int			relation = -1;

	while ((relation = bms_next_member(statement->resultRelationRelids, relation)) >= 0)
		written = lappend_int(written, relation);
	return written;
#else
	return statement->resultRelations;
#endif
}

#endif
