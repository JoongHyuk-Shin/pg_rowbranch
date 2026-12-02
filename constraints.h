#ifndef ROWBRANCH_CONSTRAINTS_H
#define ROWBRANCH_CONSTRAINTS_H

#include "nodes/params.h"
#include "nodes/parsenodes.h"
#include "nodes/plannodes.h"

struct QueryEnvironment;

extern Oid	rowbranch_constraint_view(AlterTableStmt *stmt);
extern IndexStmt *rowbranch_constraint_run(Oid view, AlterTableStmt *stmt, PlannedStmt *pstmt, const char *queryString,
										   ParamListInfo params, struct QueryEnvironment *queryEnv);
extern bool rowbranch_constraint_rename(RenameStmt *stmt);
extern bool rowbranch_comment_on_constraint(CommentStmt *stmt);
extern void rowbranch_comment_view_constraint(Oid conoid, Oid data, const char *name);
extern void rowbranch_check_constraint_name(Oid view, Oid data, const char *name);
extern bool rowbranch_is_constraint_name_used(Oid view, Oid data, const char *name);
extern void rowbranch_claim_constraint_name(Oid view, Oid data, const char *name);
extern char *rowbranch_check_name(Oid view, Oid data, const char *column, List *taken);
extern Node *rowbranch_check_without_dead(Oid relid, Node *expr);
extern void rowbranch_check_key_parent_not_in_use(Oid data, const char *name);

#endif
