#ifndef ROWBRANCH_FKEYS_H
#define ROWBRANCH_FKEYS_H

#include "nodes/parsenodes.h"

typedef struct KeyDrops
{
	List	   *tables;
	List	   *table_names;
	List	   *column_rels;
	List	   *column_names;
	MemoryContext cxt;
	struct KeyDrops *outer;
} KeyDrops;

extern void rowbranch_add_foreign_key(Oid child, Constraint *constraint);
extern bool rowbranch_drop_foreign_key(Oid child, const char *name);
extern void rowbranch_rename_foreign_key(Oid view, const char *name, const char *newname);
extern void rowbranch_defer_foreign_key(Oid view, const char *name, char deferral);
extern bool rowbranch_validate_foreign_key(Oid view, const char *name);
extern void rowbranch_check_keys_as_caller(const char *sql, int nargs, Oid *argtypes, Datum *args);
extern bool rowbranch_has_foreign_key(Oid child, const char *name);
extern AlterTableStmt *rowbranch_plain_keys_split(AlterTableStmt *stmt, List **keys, Oid *relid);
extern void rowbranch_plain_keys_run(Oid relid, List *keys);
extern void rowbranch_forget_plain_children(DropStmt *stmt);
extern void rowbranch_rename_plain_column(RenameStmt *stmt);
extern List *rowbranch_plain_drops_begin(AlterTableStmt *stmt, Oid relid);
extern void rowbranch_plain_drops_end(List *drops);
extern void rowbranch_plain_unique_drops(AlterTableStmt *stmt, Oid relid);
extern void rowbranch_drop_unique_keys(Oid index, const char *object, bool cascade);
extern void rowbranch_own_ddl_begin(void);
extern void rowbranch_own_ddl_end(void);
extern void rowbranch_check_retyped_keys(AlterTableStmt *stmt);
extern void rowbranch_fkeys_init(void);
extern void rowbranch_key_drops_begin(KeyDrops *drops);
extern void rowbranch_key_drops_end(KeyDrops *drops);
extern void rowbranch_forget_dropped_keys(KeyDrops *drops, Node *stmt);

#endif
