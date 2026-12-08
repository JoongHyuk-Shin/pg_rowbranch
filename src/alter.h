#ifndef ROWBRANCH_ALTER_H
#define ROWBRANCH_ALTER_H

#include "nodes/params.h"
#include "nodes/parsenodes.h"
#include "nodes/plannodes.h"

typedef struct ColumnChange ColumnChange;
typedef struct DropReach DropReach;
struct QueryEnvironment;

extern List *rowbranch_alter_split(AlterTableStmt *stmt, List **column_keys);
extern bool rowbranch_alter_splittable(List *cmds);
extern void rowbranch_check_column_bases(AlterTableStmt *stmt, List *column_keys);
extern List *rowbranch_take_column_keys(ColumnDef *column, bool (*is_key) (Constraint *constraint));
extern void rowbranch_refuse_mixed(Oid view);
extern ColumnChange *rowbranch_alter_begin(AlterTableStmt *stmt);
extern void rowbranch_alter_run(ColumnChange *change, PlannedStmt *pstmt, const char *queryString, ParamListInfo params,
								struct QueryEnvironment *queryEnv);
extern void rowbranch_alter_end(ColumnChange *change);
extern Oid	rowbranch_owner_change_of(AlterTableStmt *stmt);
extern void rowbranch_owner_follow(Oid view);
extern Oid	rowbranch_rename_column_of(RenameStmt *stmt);
extern void rowbranch_rename_follow(Oid view, RenameStmt *stmt);
extern Node *rowbranch_drop_tables(DropStmt *stmt, char **in_use);
extern DropReach *rowbranch_drop_reach(Node *stmt);
extern void rowbranch_drop_reached(DropReach *reach);
extern Datum rowbranch_bookkeeping(const char *sql, int nargs, Oid *argtypes, Datum *args);
extern Oid	rowbranch_extension_owner(void);
extern void alter_storage(AlterTableStmt *stmt, Oid relid, PlannedStmt *pstmt, const char *queryString,
						  ParamListInfo params, struct QueryEnvironment *queryEnv);
extern Oid	base_of(Oid data);

#endif
