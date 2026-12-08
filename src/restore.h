#ifndef ROWBRANCH_RESTORE_H
#define ROWBRANCH_RESTORE_H

#include "nodes/nodes.h"
#include "tcop/utility.h"

typedef struct RestoredObject
{
	Oid			data;
	Oid			view;
	bool		is_index;
} RestoredObject;

extern void rowbranch_restore_init(void);
extern RestoredObject rowbranch_restore_begin(Node *stmt, ProcessUtilityContext context);
extern void rowbranch_restore_end(RestoredObject restored);

#endif
