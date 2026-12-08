#ifndef ROWBRANCH_WRITER_H
#define ROWBRANCH_WRITER_H

typedef struct WriterScope WriterScope;

extern void rowbranch_writer_init(void);
extern WriterScope *rowbranch_writer_enter(Oid data);
extern WriterScope *rowbranch_caller_enter(Oid data);
extern void rowbranch_writer_leave(WriterScope *scope);
extern void rowbranch_table_code_begin(Oid role);
extern void rowbranch_caller_code_begin(Oid caller);
extern void rowbranch_table_code_end(void);
extern Oid	rowbranch_code_role(void);
extern Oid	rowbranch_writing_role_oid(void);

#endif
