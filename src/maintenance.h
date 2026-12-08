#ifndef ROWBRANCH_MAINTENANCE_H
#define ROWBRANCH_MAINTENANCE_H

#include "nodes/params.h"
#include "nodes/parsenodes.h"
#include "nodes/plannodes.h"
#include "storage/lockdefs.h"

struct QueryEnvironment;

extern List *rowbranch_reindex_storage(ReindexStmt *stmt, bool *concurrently);
extern ClusterStmt *rowbranch_cluster_storage(ClusterStmt *stmt);
extern void rowbranch_check_unused(Oid view, Oid data, LOCKMODE lockmode, const char *command);
extern CreateStatsStmt *rowbranch_statistics_storage(CreateStatsStmt *stmt, const char *queryString, bool *existed);
extern void rowbranch_statistics_owned(CreateStatsStmt *rewritten, Oid owner);
extern bool rowbranch_storage_options(AlterTableStmt *stmt, PlannedStmt *pstmt, const char *queryString, ParamListInfo params,
									  struct QueryEnvironment *queryEnv);

#endif
