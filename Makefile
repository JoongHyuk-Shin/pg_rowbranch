MODULE_big = pg_rowbranch
OBJS = src/pg_rowbranch.o src/upsert.o src/locks.o src/utility.o src/generated.o src/alter.o src/writes.o src/triggers.o src/storage_rows.o \
	src/current_branch.o src/indexes.o src/branch_calls.o src/writer.o src/constraints.o src/fkeys.o src/maintenance.o src/deferred.o \
	src/policies.o src/like.o src/errors.o src/keyed.o src/estimates.o src/counter.o src/identity.o src/live_checks.o src/dead_nulls.o \
	src/proposed.o src/restore.o src/same.o src/fast_insert.o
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
