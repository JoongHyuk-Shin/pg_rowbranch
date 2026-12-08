#ifndef ROWBRANCH_SAME_H
#define ROWBRANCH_SAME_H

#include "nodes/parsenodes.h"

extern Node *rowbranch_operator_expr(Oid opno, Oid type, Node *left, Node *right);
extern Node *rowbranch_equal_expr(Oid type, Node *left, Node *right);
extern char *rowbranch_operator_text(Oid opno, Oid type, const char *left, const char *right);

#endif
