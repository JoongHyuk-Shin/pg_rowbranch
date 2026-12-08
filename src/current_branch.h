#ifndef ROWBRANCH_CURRENT_BRANCH_H
#define ROWBRANCH_CURRENT_BRANCH_H

#include "nodes/parsenodes.h"

#define INHERITED_ALIAS "rowbranch_inherited"
#define OWN_CTE "rowbranch_own"

extern void rowbranch_current_branch_init(void);
extern Oid	rowbranch_prune_arms(Query *parse);
extern bool rowbranch_is_on_main(void);
extern int	rowbranch_session_chain(const int32 **layers, const int64 **bounds);

#endif
