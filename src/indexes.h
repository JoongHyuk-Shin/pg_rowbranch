#ifndef ROWBRANCH_INDEXES_H
#define ROWBRANCH_INDEXES_H

#include "nodes/params.h"
#include "nodes/parsenodes.h"
#include "nodes/plannodes.h"
#include "utils/relcache.h"

struct QueryEnvironment;

extern Oid	rowbranch_index_view(IndexStmt *stmt);
extern IndexStmt *rowbranch_index_begin(Oid view, IndexStmt *stmt, bool is_top_level, const char *queryString, char **name);
extern void rowbranch_index_build_concurrently(Oid view, IndexStmt *stmt, const char *queryString);
extern void rowbranch_index_end(Oid view, IndexStmt *stmt, const char *name, bool is_constraint, char deferral);
extern void rowbranch_bookkeeping_as_owner(Oid view, const char *sql, int nargs, Oid *argtypes, Datum *args);
extern Oid	rowbranch_constraint_index(Oid data, const char *name);
extern void rowbranch_drop_index(Oid view, Oid index, DropBehavior behavior);
extern Node *rowbranch_drop_indexes(DropStmt *stmt, bool is_top_level);
extern bool rowbranch_rename_index(RenameStmt *stmt);
extern bool rowbranch_alter_index(AlterTableStmt *stmt, PlannedStmt *pstmt, const char *queryString, ParamListInfo params,
								  struct QueryEnvironment *queryEnv);
extern bool rowbranch_comment_on_index(CommentStmt *stmt);
extern void rowbranch_check_index_name_free(Oid view, const char *name);
extern bool rowbranch_is_index_name_taken(Oid schema, const char *name);
extern char *rowbranch_free_storage_name(const char *name);
extern void rowbranch_rename_branched_index(Oid view, Oid index, const char *name);
extern void rowbranch_index_to_constraint(Oid view, const char *index_name, const char *conname);
extern Oid	rowbranch_named_index(const RangeVar *relation);
extern Oid	rowbranch_index_view_of(Oid index);
extern Oid	rowbranch_table_index(Oid view, Oid data, const char *name);
extern List *rowbranch_index_code_columns(Oid index);
extern bool rowbranch_index_is_partial(Oid index);
extern bool rowbranch_index_is_deferred_unique(Relation index);
extern List *rowbranch_index_user_conjuncts(Relation index);
extern char *rowbranch_index_match_sql(Oid indexoid, const char *existing, const char *proposed);
extern char *rowbranch_index_key_sql(Oid indexoid, const char *proposed);

#endif
