MODULE_big = pg_rowbranch
OBJS = src/module.o src/pins.o src/history.o src/routing.o src/sources.o src/storage.o src/calls.o src/changes.o src/values.o src/copy.o src/columns.o src/partitions.o src/stand_in.o src/first_release.o src/keys.o src/relay.o src/held.o src/actions.o src/triggers.o src/deferred.o src/recheck.o src/rewrite.o src/rekey.o src/draw.o src/prune.o src/late.o src/bound.o src/asked.o src/rights.o src/hidden.o src/hidden_keys.o src/shared_sets.o src/stored.o
SHLIB_LINK = $(filter -lintl, $(LIBS))
EXTENSION = pg_rowbranch
DATA = pg_rowbranch--0.2.sql

REGRESS = history recording branch merge both_ways resolve policies own_branch by_column merge_rules merge_sums same_values decided_as_shown check_constraints row_locks foreign_keys children_of_conflicts children_taken deletions_taken decided_at_once refused_rows refused_whole resolve_rows triggers conflict_targets merge_statement exclusion_constraints deferrable_constraints periods columns tags beside_ddl near_main rewrite alter_rows_read key_types drawn_columns exchanged_values domains alter_on_a_branch without_event_triggers event_triggers prune old_statistics private_functions hidden_keys rows_not_shown upserts_past_hidden_rows stored_keys column_names
REGRESS_OPTS = --inputdir=test --expecteddir=test
NO_LOCALE = 1
ENCODING = UTF8

PG_CONFIG ?= pg_config
PGXS := $(shell $(PG_CONFIG) --pgxs)
include $(PGXS)
