#ifndef ROWBRANCH_IDENTITY_H
#define ROWBRANCH_IDENTITY_H

#include "nodes/parsenodes.h"
#include "nodes/params.h"
#include "nodes/plannodes.h"
#include "tcop/cmdtag.h"
#include "utils/queryenvironment.h"

extern bool rowbranch_identity_alter(AlterTableStmt *stmt, PlannedStmt *pstmt, const char *queryString, ParamListInfo params,
									 QueryEnvironment *queryEnv, QueryCompletion *qc);
extern void rowbranch_swap_serial_sequence(PlannedStmt *stmt);
extern PlannedStmt *rowbranch_swap_call_arguments(PlannedStmt *pstmt);
extern Oid	rowbranch_schema_move_of(AlterObjectSchemaStmt *stmt);
extern void rowbranch_schema_move_follow(Oid view);
extern Oid	rowbranch_identity_adding(Oid data);
extern AlterSeqStmt *rowbranch_identity_link_begin(AlterSeqStmt *stmt, List **placement);
extern void rowbranch_identity_link_end(List *placement);
extern AlterTableStmt *rowbranch_identity_restore_begin(AlterTableStmt *stmt, List **placements);
extern void rowbranch_identity_restore_end(AlterTableStmt *stmt, List *placements);
extern List *rowbranch_storage_sequence_options(Oid view, const char *column, List *options, Oid schema);
extern void rowbranch_identity_changed(Oid view, const char *column, const char *action, char generated);

#endif
