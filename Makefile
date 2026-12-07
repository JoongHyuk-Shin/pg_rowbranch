MODULE_big = pg_rowbranch
OBJS = pg_rowbranch.o upsert.o locks.o utility.o generated.o alter.o writes.o triggers.o storage_rows.o current_branch.o indexes.o branch_calls.o writer.o constraints.o fkeys.o maintenance.o deferred.o policies.o like.o errors.o keyed.o estimates.o counter.o identity.o live_checks.o dead_nulls.o proposed.o restore.o same.o fast_insert.o
EXTENSION = pg_rowbranch
DATA = pg_rowbranch--0.1.sql

SUITE := $(shell cat test/suite)
REGRESS := $(foreach name,$(SUITE),$(if $(wildcard test/sql/$(name).sql),$(name)))
ISOLATION := $(foreach name,$(SUITE),$(if $(wildcard test/specs/$(name).spec),$(name)))
PROVE_TESTS := $(foreach name,$(SUITE),$(if $(wildcard test/t/$(name).pl),test/t/$(name).pl))
ifneq ($(PROVE_TESTS),)
TAP_TESTS = 1
endif
REGRESS_OPTS = --inputdir=test --expecteddir=test
ISOLATION_OPTS = --inputdir=test
NO_LOCALE = 1
ENCODING = UTF8

PG_CONFIG ?= pg_config
PGXS := $(shell $(PG_CONFIG) --pgxs)
include $(PGXS)
