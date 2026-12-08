#ifndef ROWBRANCH_DEAD_NULLS_H
#define ROWBRANCH_DEAD_NULLS_H

#include "utils/relcache.h"

extern void rowbranch_fill_dead_nulls(Oid data, const char *column);
extern bool rowbranch_is_unvalidated_not_null(Relation data, const char *column);

#endif
