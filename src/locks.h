#ifndef ROWBRANCH_LOCKS_H
#define ROWBRANCH_LOCKS_H

#include "nodes/parsenodes.h"

#define LOCK_ALIAS "rowbranch_lock"
#define LOCK_CANDIDATE "rowbranch_candidate"

extern void rowbranch_rewrite_locks(Query *query);
extern Node *rowbranch_hold_row_call(Node *row, Oid rowtype, bool is_copied);
extern void rowbranch_locks_init(void);

#endif
