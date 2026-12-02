#ifndef ROWBRANCH_WRITES_H
#define ROWBRANCH_WRITES_H

#include "nodes/parsenodes.h"
#include "nodes/plannodes.h"
#include "parser/parse_node.h"
#include "utils/relcache.h"

#define UPDATE_MARKER "rowbranch_update"
#define DELETE_MARKER "rowbranch_delete"
#define UPSERT_MARKER "rowbranch_upsert"
#define INSERT_MARKER "rowbranch_insert"
#define SKIP_KEY "key"
#define SKIP_ANY "any"
#define SKIP_NONE "none"
#define MERGE_UPDATE_MARKER "rowbranch_merge_update"
#define MERGE_DELETE_MARKER "rowbranch_merge_delete"
#define KEY_MARKER "rowbranch_update_key"
#define NESTED_UPSERT_MARKER "rowbranch_nested_upsert"
#define NESTED_INSERT_MARKER "rowbranch_nested_insert"

extern void rowbranch_writes_init(void);
extern CmdType rowbranch_rewritten_command(PlannedStmt *stmt);
extern const char *rowbranch_rewritten_marker(PlannedStmt *stmt);
extern Index rowbranch_rewritten_result(PlannedStmt *stmt);
extern void rowbranch_nested_writes(PlannedStmt *stmt, List **datas, List **upserts);
extern bool rowbranch_is_rewritten(PlannedStmt *stmt);
extern void rowbranch_rewrite_write(ParseState *pstate, Query *query, Oid data, ParseLoc location);
extern bool rowbranch_holds_internal_name(Node *raw);
extern bool rowbranch_unqualify_target(Node *raw, RangeVar *relation, Query *query);
extern ParseState *rowbranch_copy_hooks(ParseState *pstate);
extern bool rowbranch_is_upsert_target(Relation view, Relation data, List **keys, List **generated, List **referenced,
									   bool *has_unique);
extern Bitmapset *rowbranch_unique_attnos(Relation data);
extern Query *rowbranch_analyze_rewritten(ParseState *pstate, InsertStmt *insert, Query *query, Oid view, Oid data);
extern Query *rowbranch_analyze_rewritten_in(ParseState *pstate, ParseState *parent, InsertStmt *insert, Query *query,
											 Oid view, Oid data);
extern Query *rowbranch_analyze_upsert(ParseState *pstate, ParseState *parent, InsertStmt *insert, Query *query,
									   Relation view, Oid data, List *keys, const char *refname);
extern void rowbranch_map_old(Node *node, const char *refname);
extern CommonTableExpr *rowbranch_target_cte(Relation data, bool is_upsert, bool is_checked, const char *marker, const char *skips);
extern Node *rowbranch_target_value(const char *field);
extern void rowbranch_qualify_columns(Node *node, List *columns, const char *refname);
extern Oid	rowbranch_schema_owner(void);
extern int	rowbranch_keep_callers_path(void);

#endif
