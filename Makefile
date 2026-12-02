MODULE_big = pg_rowbranch
OBJS = pg_rowbranch.o upsert.o locks.o utility.o generated.o alter.o writes.o triggers.o storage_rows.o current_branch.o indexes.o branch_calls.o writer.o constraints.o fkeys.o maintenance.o deferred.o policies.o like.o errors.o keyed.o estimates.o counter.o identity.o live_checks.o dead_nulls.o proposed.o restore.o same.o
EXTENSION = pg_rowbranch
DATA = pg_rowbranch--0.1.sql

PG_CONFIG ?= pg_config
PGXS := $(shell $(PG_CONFIG) --pgxs)
include $(PGXS)
