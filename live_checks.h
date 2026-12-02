#ifndef ROWBRANCH_LIVE_CHECKS_H
#define ROWBRANCH_LIVE_CHECKS_H

#include "nodes/nodes.h"

extern void rowbranch_live_checks_init(void);
extern Node *rowbranch_row_checked_call(Node *row);

#endif
