#ifndef ROWBRANCH_PROPOSED_H
#define ROWBRANCH_PROPOSED_H

#include "access/htup.h"
#include "nodes/primnodes.h"
#include "utils/rel.h"

extern Node *rowbranch_internal_call(const char *name, const Oid *argtypes, List *args, Oid rettype, CoercionForm form);
extern Node *rowbranch_checked_type(Node *value, Oid type);
extern Node *rowbranch_before_insert_call(Node *row, Oid rowtype);
extern bool rowbranch_take_fired(Relation view, HeapTuple row);
extern Node *rowbranch_met_once_call(Node *applies, Oid index, Node *key, Node *order, bool is_triggered);
extern void rowbranch_apply_met(Relation view, bool is_updated);

#endif
