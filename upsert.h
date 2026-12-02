#ifndef ROWBRANCH_UPSERT_H
#define ROWBRANCH_UPSERT_H

#include "nodes/parsenodes.h"

extern void rowbranch_upsert_init(void);
extern Oid	rowbranch_data_of(Oid relid);

#endif
