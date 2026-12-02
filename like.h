#ifndef ROWBRANCH_LIKE_H
#define ROWBRANCH_LIKE_H

#include "nodes/params.h"
#include "nodes/parsenodes.h"
#include "nodes/plannodes.h"

typedef struct LikeCopy LikeCopy;

extern LikeCopy *rowbranch_like_begin(CreateStmt *stmt);
extern CreateStmt *rowbranch_like_statement(LikeCopy *copy);
extern LikeCopy *rowbranch_like_enter(LikeCopy *copy);
extern void rowbranch_like_leave(LikeCopy *outer);
extern void rowbranch_like_before_keys(AlterTableStmt *stmt, PlannedStmt *pstmt, const char *queryString, ParamListInfo params);
extern void rowbranch_like_end(LikeCopy *copy, PlannedStmt *pstmt, const char *queryString, ParamListInfo params);

#endif
