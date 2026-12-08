\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_seen;
DROP ROLE IF EXISTS rb_seen_bob;
CREATE DATABASE rb_seen;
CREATE ROLE rb_seen_bob;
\c rb_seen :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TYPE pair AS (id int, code int);
CREATE TABLE source (k int, x int);
INSERT INTO source SELECT k, k * 100 FROM generate_series(1, 30) k;
CREATE TABLE marks (rowbranch_paired int);
INSERT INTO marks VALUES (1);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE "seen" (id int PRIMARY KEY, code int UNIQUE, amount int, low text, rowbranch_seen int DEFAULT 7);
INSERT INTO "seen" (id, code, amount, low) SELECT k, k * 10, k, 'l' || k FROM generate_series(1, 12) k;
CREATE UNIQUE INDEX ON "seen" (lower(low)) WHERE amount > 0;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE "seen_twin" (id int PRIMARY KEY, code int UNIQUE, amount int, low text, rowbranch_seen int DEFAULT 7);
INSERT INTO "seen_twin" (id, code, amount, low) SELECT k, k * 10, k, 'l' || k FROM generate_series(1, 12) k;
CREATE UNIQUE INDEX ON "seen_twin" (lower(low)) WHERE amount > 0;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('"seen"');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE "ints" (id int PRIMARY KEY, code int UNIQUE, amount int, low text, "c1" int DEFAULT 7, "c2" int DEFAULT 7, "excluded" int DEFAULT 7, "match_mark" int DEFAULT 7, "new" int DEFAULT 7, "old" int DEFAULT 7, "rowbranch_1" int DEFAULT 7, "rowbranch_2" int DEFAULT 7, "rowbranch_apply" int DEFAULT 7, "rowbranch_assigned" int DEFAULT 7, "rowbranch_before" int DEFAULT 7, "rowbranch_begin" int DEFAULT 7, "rowbranch_book" int DEFAULT 7, "rowbranch_candidate" int DEFAULT 7, "rowbranch_chain_changed" int DEFAULT 7, "rowbranch_check" int DEFAULT 7, "rowbranch_checked" int DEFAULT 7, "rowbranch_checks_insert" int DEFAULT 7, "rowbranch_checks_update" int DEFAULT 7, "rowbranch_claim" int DEFAULT 7, "rowbranch_code_existing" int DEFAULT 7, "rowbranch_code_proposed" int DEFAULT 7, "rowbranch_collect" int DEFAULT 7, "rowbranch_configuration_loaded" int DEFAULT 7, "rowbranch_default" int DEFAULT 7, "rowbranch_deferred" int DEFAULT 7, "rowbranch_delete" int DEFAULT 7, "rowbranch_deleted" int DEFAULT 7, "rowbranch_earlier" int DEFAULT 7, "rowbranch_excluded" int DEFAULT 7, "rowbranch_excluded_1" int DEFAULT 7, "rowbranch_excluded_2" int DEFAULT 7, "rowbranch_finish" int DEFAULT 7, "rowbranch_fire_queued" int DEFAULT 7, "rowbranch_fired" int DEFAULT 7, "rowbranch_free" int DEFAULT 7, "rowbranch_generate" int DEFAULT 7, "rowbranch_given" int DEFAULT 7, "rowbranch_hold" int DEFAULT 7, "rowbranch_inherited" int DEFAULT 7, "rowbranch_insert" int DEFAULT 7, "rowbranch_joined" int DEFAULT 7, "rowbranch_kept" int DEFAULT 7, "rowbranch_key" int DEFAULT 7, "rowbranch_key_" int DEFAULT 7, "rowbranch_key_1" int DEFAULT 7, "rowbranch_lock" int DEFAULT 7, "rowbranch_locked" int DEFAULT 7, "rowbranch_merge_check" int DEFAULT 7, "rowbranch_merge_delete" int DEFAULT 7, "rowbranch_merge_update" int DEFAULT 7, "rowbranch_met" int DEFAULT 7, "rowbranch_moved" int DEFAULT 7, "rowbranch_moved_from" int DEFAULT 7, "rowbranch_moved_new" int DEFAULT 7, "rowbranch_moved_old" int DEFAULT 7, "rowbranch_moving_" int DEFAULT 7, "rowbranch_multi" int DEFAULT 7, "rowbranch_nested_insert" int DEFAULT 7, "rowbranch_nested_upsert" int DEFAULT 7, "rowbranch_null" int DEFAULT 7, "rowbranch_old" int DEFAULT 7, "rowbranch_open" int DEFAULT 7, "rowbranch_own" int DEFAULT 7, "rowbranch_paired" int DEFAULT 7, "rowbranch_proposed" int DEFAULT 7, "rowbranch_row" int DEFAULT 7, "rowbranch_rows_before" int DEFAULT 7, "rowbranch_seen" int DEFAULT 7, "rowbranch_source" int DEFAULT 7, "rowbranch_steps" int DEFAULT 7, "rowbranch_storage_rows" int DEFAULT 7, "rowbranch_swap_" int DEFAULT 7, "rowbranch_update" int DEFAULT 7, "rowbranch_update_key" int DEFAULT 7, "rowbranch_upsert" int DEFAULT 7, "rowbranch_vacate_key" int DEFAULT 7, "rowbranch_was" int DEFAULT 7, "rowbranch_write_target" int DEFAULT 7, "view_source" int DEFAULT 7);
INSERT INTO "ints" (id, code, amount, low) SELECT k, k * 10, k, 'l' || k FROM generate_series(1, 12) k;
CREATE UNIQUE INDEX ON "ints" (lower(low)) WHERE amount > 0;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE "ints_twin" (id int PRIMARY KEY, code int UNIQUE, amount int, low text, "c1" int DEFAULT 7, "c2" int DEFAULT 7, "excluded" int DEFAULT 7, "match_mark" int DEFAULT 7, "new" int DEFAULT 7, "old" int DEFAULT 7, "rowbranch_1" int DEFAULT 7, "rowbranch_2" int DEFAULT 7, "rowbranch_apply" int DEFAULT 7, "rowbranch_assigned" int DEFAULT 7, "rowbranch_before" int DEFAULT 7, "rowbranch_begin" int DEFAULT 7, "rowbranch_book" int DEFAULT 7, "rowbranch_candidate" int DEFAULT 7, "rowbranch_chain_changed" int DEFAULT 7, "rowbranch_check" int DEFAULT 7, "rowbranch_checked" int DEFAULT 7, "rowbranch_checks_insert" int DEFAULT 7, "rowbranch_checks_update" int DEFAULT 7, "rowbranch_claim" int DEFAULT 7, "rowbranch_code_existing" int DEFAULT 7, "rowbranch_code_proposed" int DEFAULT 7, "rowbranch_collect" int DEFAULT 7, "rowbranch_configuration_loaded" int DEFAULT 7, "rowbranch_default" int DEFAULT 7, "rowbranch_deferred" int DEFAULT 7, "rowbranch_delete" int DEFAULT 7, "rowbranch_deleted" int DEFAULT 7, "rowbranch_earlier" int DEFAULT 7, "rowbranch_excluded" int DEFAULT 7, "rowbranch_excluded_1" int DEFAULT 7, "rowbranch_excluded_2" int DEFAULT 7, "rowbranch_finish" int DEFAULT 7, "rowbranch_fire_queued" int DEFAULT 7, "rowbranch_fired" int DEFAULT 7, "rowbranch_free" int DEFAULT 7, "rowbranch_generate" int DEFAULT 7, "rowbranch_given" int DEFAULT 7, "rowbranch_hold" int DEFAULT 7, "rowbranch_inherited" int DEFAULT 7, "rowbranch_insert" int DEFAULT 7, "rowbranch_joined" int DEFAULT 7, "rowbranch_kept" int DEFAULT 7, "rowbranch_key" int DEFAULT 7, "rowbranch_key_" int DEFAULT 7, "rowbranch_key_1" int DEFAULT 7, "rowbranch_lock" int DEFAULT 7, "rowbranch_locked" int DEFAULT 7, "rowbranch_merge_check" int DEFAULT 7, "rowbranch_merge_delete" int DEFAULT 7, "rowbranch_merge_update" int DEFAULT 7, "rowbranch_met" int DEFAULT 7, "rowbranch_moved" int DEFAULT 7, "rowbranch_moved_from" int DEFAULT 7, "rowbranch_moved_new" int DEFAULT 7, "rowbranch_moved_old" int DEFAULT 7, "rowbranch_moving_" int DEFAULT 7, "rowbranch_multi" int DEFAULT 7, "rowbranch_nested_insert" int DEFAULT 7, "rowbranch_nested_upsert" int DEFAULT 7, "rowbranch_null" int DEFAULT 7, "rowbranch_old" int DEFAULT 7, "rowbranch_open" int DEFAULT 7, "rowbranch_own" int DEFAULT 7, "rowbranch_paired" int DEFAULT 7, "rowbranch_proposed" int DEFAULT 7, "rowbranch_row" int DEFAULT 7, "rowbranch_rows_before" int DEFAULT 7, "rowbranch_seen" int DEFAULT 7, "rowbranch_source" int DEFAULT 7, "rowbranch_steps" int DEFAULT 7, "rowbranch_storage_rows" int DEFAULT 7, "rowbranch_swap_" int DEFAULT 7, "rowbranch_update" int DEFAULT 7, "rowbranch_update_key" int DEFAULT 7, "rowbranch_upsert" int DEFAULT 7, "rowbranch_vacate_key" int DEFAULT 7, "rowbranch_was" int DEFAULT 7, "rowbranch_write_target" int DEFAULT 7, "view_source" int DEFAULT 7);
INSERT INTO "ints_twin" (id, code, amount, low) SELECT k, k * 10, k, 'l' || k FROM generate_series(1, 12) k;
CREATE UNIQUE INDEX ON "ints_twin" (lower(low)) WHERE amount > 0;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('"ints"');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE "pairs" (id int PRIMARY KEY, code int UNIQUE, amount int, low text, "c1" pair DEFAULT ROW(1, 10)::pair, "c2" pair DEFAULT ROW(1, 10)::pair, "excluded" pair DEFAULT ROW(1, 10)::pair, "match_mark" pair DEFAULT ROW(1, 10)::pair, "new" pair DEFAULT ROW(1, 10)::pair, "old" pair DEFAULT ROW(1, 10)::pair, "rowbranch_1" pair DEFAULT ROW(1, 10)::pair, "rowbranch_2" pair DEFAULT ROW(1, 10)::pair, "rowbranch_apply" pair DEFAULT ROW(1, 10)::pair, "rowbranch_assigned" pair DEFAULT ROW(1, 10)::pair, "rowbranch_before" pair DEFAULT ROW(1, 10)::pair, "rowbranch_begin" pair DEFAULT ROW(1, 10)::pair, "rowbranch_book" pair DEFAULT ROW(1, 10)::pair, "rowbranch_candidate" pair DEFAULT ROW(1, 10)::pair, "rowbranch_chain_changed" pair DEFAULT ROW(1, 10)::pair, "rowbranch_check" pair DEFAULT ROW(1, 10)::pair, "rowbranch_checked" pair DEFAULT ROW(1, 10)::pair, "rowbranch_checks_insert" pair DEFAULT ROW(1, 10)::pair, "rowbranch_checks_update" pair DEFAULT ROW(1, 10)::pair, "rowbranch_claim" pair DEFAULT ROW(1, 10)::pair, "rowbranch_code_existing" pair DEFAULT ROW(1, 10)::pair, "rowbranch_code_proposed" pair DEFAULT ROW(1, 10)::pair, "rowbranch_collect" pair DEFAULT ROW(1, 10)::pair, "rowbranch_configuration_loaded" pair DEFAULT ROW(1, 10)::pair, "rowbranch_default" pair DEFAULT ROW(1, 10)::pair, "rowbranch_deferred" pair DEFAULT ROW(1, 10)::pair, "rowbranch_delete" pair DEFAULT ROW(1, 10)::pair, "rowbranch_deleted" pair DEFAULT ROW(1, 10)::pair, "rowbranch_earlier" pair DEFAULT ROW(1, 10)::pair, "rowbranch_excluded" pair DEFAULT ROW(1, 10)::pair, "rowbranch_excluded_1" pair DEFAULT ROW(1, 10)::pair, "rowbranch_excluded_2" pair DEFAULT ROW(1, 10)::pair, "rowbranch_finish" pair DEFAULT ROW(1, 10)::pair, "rowbranch_fire_queued" pair DEFAULT ROW(1, 10)::pair, "rowbranch_fired" pair DEFAULT ROW(1, 10)::pair, "rowbranch_free" pair DEFAULT ROW(1, 10)::pair, "rowbranch_generate" pair DEFAULT ROW(1, 10)::pair, "rowbranch_given" pair DEFAULT ROW(1, 10)::pair, "rowbranch_hold" pair DEFAULT ROW(1, 10)::pair, "rowbranch_inherited" pair DEFAULT ROW(1, 10)::pair, "rowbranch_insert" pair DEFAULT ROW(1, 10)::pair, "rowbranch_joined" pair DEFAULT ROW(1, 10)::pair, "rowbranch_kept" pair DEFAULT ROW(1, 10)::pair, "rowbranch_key" pair DEFAULT ROW(1, 10)::pair, "rowbranch_key_" pair DEFAULT ROW(1, 10)::pair, "rowbranch_key_1" pair DEFAULT ROW(1, 10)::pair, "rowbranch_lock" pair DEFAULT ROW(1, 10)::pair, "rowbranch_locked" pair DEFAULT ROW(1, 10)::pair, "rowbranch_merge_check" pair DEFAULT ROW(1, 10)::pair, "rowbranch_merge_delete" pair DEFAULT ROW(1, 10)::pair, "rowbranch_merge_update" pair DEFAULT ROW(1, 10)::pair, "rowbranch_met" pair DEFAULT ROW(1, 10)::pair, "rowbranch_moved" pair DEFAULT ROW(1, 10)::pair, "rowbranch_moved_from" pair DEFAULT ROW(1, 10)::pair, "rowbranch_moved_new" pair DEFAULT ROW(1, 10)::pair, "rowbranch_moved_old" pair DEFAULT ROW(1, 10)::pair, "rowbranch_moving_" pair DEFAULT ROW(1, 10)::pair, "rowbranch_multi" pair DEFAULT ROW(1, 10)::pair, "rowbranch_nested_insert" pair DEFAULT ROW(1, 10)::pair, "rowbranch_nested_upsert" pair DEFAULT ROW(1, 10)::pair, "rowbranch_null" pair DEFAULT ROW(1, 10)::pair, "rowbranch_old" pair DEFAULT ROW(1, 10)::pair, "rowbranch_open" pair DEFAULT ROW(1, 10)::pair, "rowbranch_own" pair DEFAULT ROW(1, 10)::pair, "rowbranch_paired" pair DEFAULT ROW(1, 10)::pair, "rowbranch_proposed" pair DEFAULT ROW(1, 10)::pair, "rowbranch_row" pair DEFAULT ROW(1, 10)::pair, "rowbranch_rows_before" pair DEFAULT ROW(1, 10)::pair, "rowbranch_seen" pair DEFAULT ROW(1, 10)::pair, "rowbranch_source" pair DEFAULT ROW(1, 10)::pair, "rowbranch_steps" pair DEFAULT ROW(1, 10)::pair, "rowbranch_storage_rows" pair DEFAULT ROW(1, 10)::pair, "rowbranch_swap_" pair DEFAULT ROW(1, 10)::pair, "rowbranch_update" pair DEFAULT ROW(1, 10)::pair, "rowbranch_update_key" pair DEFAULT ROW(1, 10)::pair, "rowbranch_upsert" pair DEFAULT ROW(1, 10)::pair, "rowbranch_vacate_key" pair DEFAULT ROW(1, 10)::pair, "rowbranch_was" pair DEFAULT ROW(1, 10)::pair, "rowbranch_write_target" pair DEFAULT ROW(1, 10)::pair, "view_source" pair DEFAULT ROW(1, 10)::pair);
INSERT INTO "pairs" (id, code, amount, low) SELECT k, k * 10, k, 'l' || k FROM generate_series(1, 12) k;
CREATE UNIQUE INDEX ON "pairs" (lower(low)) WHERE amount > 0;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE "pairs_twin" (id int PRIMARY KEY, code int UNIQUE, amount int, low text, "c1" pair DEFAULT ROW(1, 10)::pair, "c2" pair DEFAULT ROW(1, 10)::pair, "excluded" pair DEFAULT ROW(1, 10)::pair, "match_mark" pair DEFAULT ROW(1, 10)::pair, "new" pair DEFAULT ROW(1, 10)::pair, "old" pair DEFAULT ROW(1, 10)::pair, "rowbranch_1" pair DEFAULT ROW(1, 10)::pair, "rowbranch_2" pair DEFAULT ROW(1, 10)::pair, "rowbranch_apply" pair DEFAULT ROW(1, 10)::pair, "rowbranch_assigned" pair DEFAULT ROW(1, 10)::pair, "rowbranch_before" pair DEFAULT ROW(1, 10)::pair, "rowbranch_begin" pair DEFAULT ROW(1, 10)::pair, "rowbranch_book" pair DEFAULT ROW(1, 10)::pair, "rowbranch_candidate" pair DEFAULT ROW(1, 10)::pair, "rowbranch_chain_changed" pair DEFAULT ROW(1, 10)::pair, "rowbranch_check" pair DEFAULT ROW(1, 10)::pair, "rowbranch_checked" pair DEFAULT ROW(1, 10)::pair, "rowbranch_checks_insert" pair DEFAULT ROW(1, 10)::pair, "rowbranch_checks_update" pair DEFAULT ROW(1, 10)::pair, "rowbranch_claim" pair DEFAULT ROW(1, 10)::pair, "rowbranch_code_existing" pair DEFAULT ROW(1, 10)::pair, "rowbranch_code_proposed" pair DEFAULT ROW(1, 10)::pair, "rowbranch_collect" pair DEFAULT ROW(1, 10)::pair, "rowbranch_configuration_loaded" pair DEFAULT ROW(1, 10)::pair, "rowbranch_default" pair DEFAULT ROW(1, 10)::pair, "rowbranch_deferred" pair DEFAULT ROW(1, 10)::pair, "rowbranch_delete" pair DEFAULT ROW(1, 10)::pair, "rowbranch_deleted" pair DEFAULT ROW(1, 10)::pair, "rowbranch_earlier" pair DEFAULT ROW(1, 10)::pair, "rowbranch_excluded" pair DEFAULT ROW(1, 10)::pair, "rowbranch_excluded_1" pair DEFAULT ROW(1, 10)::pair, "rowbranch_excluded_2" pair DEFAULT ROW(1, 10)::pair, "rowbranch_finish" pair DEFAULT ROW(1, 10)::pair, "rowbranch_fire_queued" pair DEFAULT ROW(1, 10)::pair, "rowbranch_fired" pair DEFAULT ROW(1, 10)::pair, "rowbranch_free" pair DEFAULT ROW(1, 10)::pair, "rowbranch_generate" pair DEFAULT ROW(1, 10)::pair, "rowbranch_given" pair DEFAULT ROW(1, 10)::pair, "rowbranch_hold" pair DEFAULT ROW(1, 10)::pair, "rowbranch_inherited" pair DEFAULT ROW(1, 10)::pair, "rowbranch_insert" pair DEFAULT ROW(1, 10)::pair, "rowbranch_joined" pair DEFAULT ROW(1, 10)::pair, "rowbranch_kept" pair DEFAULT ROW(1, 10)::pair, "rowbranch_key" pair DEFAULT ROW(1, 10)::pair, "rowbranch_key_" pair DEFAULT ROW(1, 10)::pair, "rowbranch_key_1" pair DEFAULT ROW(1, 10)::pair, "rowbranch_lock" pair DEFAULT ROW(1, 10)::pair, "rowbranch_locked" pair DEFAULT ROW(1, 10)::pair, "rowbranch_merge_check" pair DEFAULT ROW(1, 10)::pair, "rowbranch_merge_delete" pair DEFAULT ROW(1, 10)::pair, "rowbranch_merge_update" pair DEFAULT ROW(1, 10)::pair, "rowbranch_met" pair DEFAULT ROW(1, 10)::pair, "rowbranch_moved" pair DEFAULT ROW(1, 10)::pair, "rowbranch_moved_from" pair DEFAULT ROW(1, 10)::pair, "rowbranch_moved_new" pair DEFAULT ROW(1, 10)::pair, "rowbranch_moved_old" pair DEFAULT ROW(1, 10)::pair, "rowbranch_moving_" pair DEFAULT ROW(1, 10)::pair, "rowbranch_multi" pair DEFAULT ROW(1, 10)::pair, "rowbranch_nested_insert" pair DEFAULT ROW(1, 10)::pair, "rowbranch_nested_upsert" pair DEFAULT ROW(1, 10)::pair, "rowbranch_null" pair DEFAULT ROW(1, 10)::pair, "rowbranch_old" pair DEFAULT ROW(1, 10)::pair, "rowbranch_open" pair DEFAULT ROW(1, 10)::pair, "rowbranch_own" pair DEFAULT ROW(1, 10)::pair, "rowbranch_paired" pair DEFAULT ROW(1, 10)::pair, "rowbranch_proposed" pair DEFAULT ROW(1, 10)::pair, "rowbranch_row" pair DEFAULT ROW(1, 10)::pair, "rowbranch_rows_before" pair DEFAULT ROW(1, 10)::pair, "rowbranch_seen" pair DEFAULT ROW(1, 10)::pair, "rowbranch_source" pair DEFAULT ROW(1, 10)::pair, "rowbranch_steps" pair DEFAULT ROW(1, 10)::pair, "rowbranch_storage_rows" pair DEFAULT ROW(1, 10)::pair, "rowbranch_swap_" pair DEFAULT ROW(1, 10)::pair, "rowbranch_update" pair DEFAULT ROW(1, 10)::pair, "rowbranch_update_key" pair DEFAULT ROW(1, 10)::pair, "rowbranch_upsert" pair DEFAULT ROW(1, 10)::pair, "rowbranch_vacate_key" pair DEFAULT ROW(1, 10)::pair, "rowbranch_was" pair DEFAULT ROW(1, 10)::pair, "rowbranch_write_target" pair DEFAULT ROW(1, 10)::pair, "view_source" pair DEFAULT ROW(1, 10)::pair);
INSERT INTO "pairs_twin" (id, code, amount, low) SELECT k, k * 10, k, 'l' || k FROM generate_series(1, 12) k;
CREATE UNIQUE INDEX ON "pairs_twin" (lower(low)) WHERE amount > 0;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('"pairs"');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE "bools" (id int PRIMARY KEY, code int UNIQUE, amount int, low text, "c1" boolean DEFAULT false, "c2" boolean DEFAULT false, "excluded" boolean DEFAULT false, "match_mark" boolean DEFAULT false, "new" boolean DEFAULT false, "old" boolean DEFAULT false, "rowbranch_1" boolean DEFAULT false, "rowbranch_2" boolean DEFAULT false, "rowbranch_apply" boolean DEFAULT false, "rowbranch_assigned" boolean DEFAULT false, "rowbranch_before" boolean DEFAULT false, "rowbranch_begin" boolean DEFAULT false, "rowbranch_book" boolean DEFAULT false, "rowbranch_candidate" boolean DEFAULT false, "rowbranch_chain_changed" boolean DEFAULT false, "rowbranch_check" boolean DEFAULT false, "rowbranch_checked" boolean DEFAULT false, "rowbranch_checks_insert" boolean DEFAULT false, "rowbranch_checks_update" boolean DEFAULT false, "rowbranch_claim" boolean DEFAULT false, "rowbranch_code_existing" boolean DEFAULT false, "rowbranch_code_proposed" boolean DEFAULT false, "rowbranch_collect" boolean DEFAULT false, "rowbranch_configuration_loaded" boolean DEFAULT false, "rowbranch_default" boolean DEFAULT false, "rowbranch_deferred" boolean DEFAULT false, "rowbranch_delete" boolean DEFAULT false, "rowbranch_deleted" boolean DEFAULT false, "rowbranch_earlier" boolean DEFAULT false, "rowbranch_excluded" boolean DEFAULT false, "rowbranch_excluded_1" boolean DEFAULT false, "rowbranch_excluded_2" boolean DEFAULT false, "rowbranch_finish" boolean DEFAULT false, "rowbranch_fire_queued" boolean DEFAULT false, "rowbranch_fired" boolean DEFAULT false, "rowbranch_free" boolean DEFAULT false, "rowbranch_generate" boolean DEFAULT false, "rowbranch_given" boolean DEFAULT false, "rowbranch_hold" boolean DEFAULT false, "rowbranch_inherited" boolean DEFAULT false, "rowbranch_insert" boolean DEFAULT false, "rowbranch_joined" boolean DEFAULT false, "rowbranch_kept" boolean DEFAULT false, "rowbranch_key" boolean DEFAULT false, "rowbranch_key_" boolean DEFAULT false, "rowbranch_key_1" boolean DEFAULT false, "rowbranch_lock" boolean DEFAULT false, "rowbranch_locked" boolean DEFAULT false, "rowbranch_merge_check" boolean DEFAULT false, "rowbranch_merge_delete" boolean DEFAULT false, "rowbranch_merge_update" boolean DEFAULT false, "rowbranch_met" boolean DEFAULT false, "rowbranch_moved" boolean DEFAULT false, "rowbranch_moved_from" boolean DEFAULT false, "rowbranch_moved_new" boolean DEFAULT false, "rowbranch_moved_old" boolean DEFAULT false, "rowbranch_moving_" boolean DEFAULT false, "rowbranch_multi" boolean DEFAULT false, "rowbranch_nested_insert" boolean DEFAULT false, "rowbranch_nested_upsert" boolean DEFAULT false, "rowbranch_null" boolean DEFAULT false, "rowbranch_old" boolean DEFAULT false, "rowbranch_open" boolean DEFAULT false, "rowbranch_own" boolean DEFAULT false, "rowbranch_paired" boolean DEFAULT false, "rowbranch_proposed" boolean DEFAULT false, "rowbranch_row" boolean DEFAULT false, "rowbranch_rows_before" boolean DEFAULT false, "rowbranch_seen" boolean DEFAULT false, "rowbranch_source" boolean DEFAULT false, "rowbranch_steps" boolean DEFAULT false, "rowbranch_storage_rows" boolean DEFAULT false, "rowbranch_swap_" boolean DEFAULT false, "rowbranch_update" boolean DEFAULT false, "rowbranch_update_key" boolean DEFAULT false, "rowbranch_upsert" boolean DEFAULT false, "rowbranch_vacate_key" boolean DEFAULT false, "rowbranch_was" boolean DEFAULT false, "rowbranch_write_target" boolean DEFAULT false, "view_source" boolean DEFAULT false);
INSERT INTO "bools" (id, code, amount, low) SELECT k, k * 10, k, 'l' || k FROM generate_series(1, 12) k;
CREATE UNIQUE INDEX ON "bools" (lower(low)) WHERE amount > 0;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE "bools_twin" (id int PRIMARY KEY, code int UNIQUE, amount int, low text, "c1" boolean DEFAULT false, "c2" boolean DEFAULT false, "excluded" boolean DEFAULT false, "match_mark" boolean DEFAULT false, "new" boolean DEFAULT false, "old" boolean DEFAULT false, "rowbranch_1" boolean DEFAULT false, "rowbranch_2" boolean DEFAULT false, "rowbranch_apply" boolean DEFAULT false, "rowbranch_assigned" boolean DEFAULT false, "rowbranch_before" boolean DEFAULT false, "rowbranch_begin" boolean DEFAULT false, "rowbranch_book" boolean DEFAULT false, "rowbranch_candidate" boolean DEFAULT false, "rowbranch_chain_changed" boolean DEFAULT false, "rowbranch_check" boolean DEFAULT false, "rowbranch_checked" boolean DEFAULT false, "rowbranch_checks_insert" boolean DEFAULT false, "rowbranch_checks_update" boolean DEFAULT false, "rowbranch_claim" boolean DEFAULT false, "rowbranch_code_existing" boolean DEFAULT false, "rowbranch_code_proposed" boolean DEFAULT false, "rowbranch_collect" boolean DEFAULT false, "rowbranch_configuration_loaded" boolean DEFAULT false, "rowbranch_default" boolean DEFAULT false, "rowbranch_deferred" boolean DEFAULT false, "rowbranch_delete" boolean DEFAULT false, "rowbranch_deleted" boolean DEFAULT false, "rowbranch_earlier" boolean DEFAULT false, "rowbranch_excluded" boolean DEFAULT false, "rowbranch_excluded_1" boolean DEFAULT false, "rowbranch_excluded_2" boolean DEFAULT false, "rowbranch_finish" boolean DEFAULT false, "rowbranch_fire_queued" boolean DEFAULT false, "rowbranch_fired" boolean DEFAULT false, "rowbranch_free" boolean DEFAULT false, "rowbranch_generate" boolean DEFAULT false, "rowbranch_given" boolean DEFAULT false, "rowbranch_hold" boolean DEFAULT false, "rowbranch_inherited" boolean DEFAULT false, "rowbranch_insert" boolean DEFAULT false, "rowbranch_joined" boolean DEFAULT false, "rowbranch_kept" boolean DEFAULT false, "rowbranch_key" boolean DEFAULT false, "rowbranch_key_" boolean DEFAULT false, "rowbranch_key_1" boolean DEFAULT false, "rowbranch_lock" boolean DEFAULT false, "rowbranch_locked" boolean DEFAULT false, "rowbranch_merge_check" boolean DEFAULT false, "rowbranch_merge_delete" boolean DEFAULT false, "rowbranch_merge_update" boolean DEFAULT false, "rowbranch_met" boolean DEFAULT false, "rowbranch_moved" boolean DEFAULT false, "rowbranch_moved_from" boolean DEFAULT false, "rowbranch_moved_new" boolean DEFAULT false, "rowbranch_moved_old" boolean DEFAULT false, "rowbranch_moving_" boolean DEFAULT false, "rowbranch_multi" boolean DEFAULT false, "rowbranch_nested_insert" boolean DEFAULT false, "rowbranch_nested_upsert" boolean DEFAULT false, "rowbranch_null" boolean DEFAULT false, "rowbranch_old" boolean DEFAULT false, "rowbranch_open" boolean DEFAULT false, "rowbranch_own" boolean DEFAULT false, "rowbranch_paired" boolean DEFAULT false, "rowbranch_proposed" boolean DEFAULT false, "rowbranch_row" boolean DEFAULT false, "rowbranch_rows_before" boolean DEFAULT false, "rowbranch_seen" boolean DEFAULT false, "rowbranch_source" boolean DEFAULT false, "rowbranch_steps" boolean DEFAULT false, "rowbranch_storage_rows" boolean DEFAULT false, "rowbranch_swap_" boolean DEFAULT false, "rowbranch_update" boolean DEFAULT false, "rowbranch_update_key" boolean DEFAULT false, "rowbranch_upsert" boolean DEFAULT false, "rowbranch_vacate_key" boolean DEFAULT false, "rowbranch_was" boolean DEFAULT false, "rowbranch_write_target" boolean DEFAULT false, "view_source" boolean DEFAULT false);
INSERT INTO "bools_twin" (id, code, amount, low) SELECT k, k * 10, k, 'l' || k FROM generate_series(1, 12) k;
CREATE UNIQUE INDEX ON "bools_twin" (lower(low)) WHERE amount > 0;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('"bools"');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE "excluded" (id int PRIMARY KEY, code int UNIQUE, amount int, low text);
INSERT INTO "excluded" (id, code, amount, low) SELECT k, k * 10, k, 'l' || k FROM generate_series(1, 12) k;
CREATE UNIQUE INDEX ON "excluded" (lower(low)) WHERE amount > 0;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE "excluded_twin" (id int PRIMARY KEY, code int UNIQUE, amount int, low text);
INSERT INTO "excluded_twin" (id, code, amount, low) SELECT k, k * 10, k, 'l' || k FROM generate_series(1, 12) k;
CREATE UNIQUE INDEX ON "excluded_twin" (lower(low)) WHERE amount > 0;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('"excluded"');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE "alias" (id int PRIMARY KEY, code int UNIQUE, amount int, low text);
INSERT INTO "alias" (id, code, amount, low) SELECT k, k * 10, k, 'l' || k FROM generate_series(1, 12) k;
CREATE UNIQUE INDEX ON "alias" (lower(low)) WHERE amount > 0;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE "alias_twin" (id int PRIMARY KEY, code int UNIQUE, amount int, low text);
INSERT INTO "alias_twin" (id, code, amount, low) SELECT k, k * 10, k, 'l' || k FROM generate_series(1, 12) k;
CREATE UNIQUE INDEX ON "alias_twin" (lower(low)) WHERE amount > 0;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('"alias"');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE hidden (id int PRIMARY KEY, code int, amount int, low text);
INSERT INTO hidden VALUES (1, 10, 1, 'apple'), (2, 20, 2, 'pear');
GRANT SELECT (id, code, amount), INSERT (id, amount), UPDATE (id, amount), DELETE ON hidden TO rb_seen_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE blind_hidden (id int PRIMARY KEY, code int, amount int, low text);
INSERT INTO blind_hidden VALUES (1, 10, 1, 'apple'), (2, 20, 2, 'pear');
GRANT SELECT (amount), UPDATE (amount), DELETE ON blind_hidden TO rb_seen_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE made_hidden (id text PRIMARY KEY, code int, amount int, low text, rowbranch_inherited int GENERATED ALWAYS AS (amount + 1) STORED);
INSERT INTO made_hidden VALUES ('1000', 10, 1, 'a'), ('2', 20, 2, 'b');
GRANT SELECT, INSERT, UPDATE ON made_hidden TO rb_seen_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE maden_hidden (id int PRIMARY KEY, code int, amount int, low text, rowbranch_inherited int GENERATED ALWAYS AS (amount + 1) STORED);
INSERT INTO maden_hidden VALUES (1000, 10, 1, 'a'), (2, 20, 2, 'b');
GRANT SELECT, INSERT, UPDATE ON maden_hidden TO rb_seen_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE hidden_twin (id int PRIMARY KEY, code int, amount int, low text);
INSERT INTO hidden_twin VALUES (1, 10, 1, 'apple'), (2, 20, 2, 'pear');
GRANT SELECT (id, code, amount), INSERT (id, amount), UPDATE (id, amount), DELETE ON hidden_twin TO rb_seen_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE blind_hidden_twin (id int PRIMARY KEY, code int, amount int, low text);
INSERT INTO blind_hidden_twin VALUES (1, 10, 1, 'apple'), (2, 20, 2, 'pear');
GRANT SELECT (amount), UPDATE (amount), DELETE ON blind_hidden_twin TO rb_seen_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE made_hidden_twin (id text PRIMARY KEY, code int, amount int, low text, rowbranch_inherited int GENERATED ALWAYS AS (amount + 1) STORED);
INSERT INTO made_hidden_twin VALUES ('1000', 10, 1, 'a'), ('2', 20, 2, 'b');
GRANT SELECT, INSERT, UPDATE ON made_hidden_twin TO rb_seen_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE maden_hidden_twin (id int PRIMARY KEY, code int, amount int, low text, rowbranch_inherited int GENERATED ALWAYS AS (amount + 1) STORED);
INSERT INTO maden_hidden_twin VALUES (1000, 10, 1, 'a'), (2, 20, 2, 'b');
GRANT SELECT, INSERT, UPDATE ON maden_hidden_twin TO rb_seen_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
GRANT SELECT ON marks, source TO rb_seen_bob;
SELECT rowbranch.enable(t) FROM unnest('{hidden,blind_hidden,made_hidden,maden_hidden}'::regclass[]) t;
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE made_hidden ENABLE ROW LEVEL SECURITY;
CREATE POLICY p ON made_hidden USING (true) WITH CHECK (rowbranch_inherited < 100);
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE made_hidden_twin ENABLE ROW LEVEL SECURITY;
CREATE POLICY p ON made_hidden_twin USING (true) WITH CHECK (rowbranch_inherited < 100);
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE maden_hidden ENABLE ROW LEVEL SECURITY;
CREATE POLICY p ON maden_hidden USING (true) WITH CHECK (rowbranch_inherited < 100);
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE maden_hidden_twin ENABLE ROW LEVEL SECURITY;
CREATE POLICY p ON maden_hidden_twin USING (true) WITH CHECK (rowbranch_inherited < 100);
\o
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO seen AS t (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO seen_twin AS t (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
INSERT INTO seen AS t (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO seen_twin AS t (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO seen (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO UPDATE SET low = excluded.low || 'x' WHERE seen.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO seen_twin (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO UPDATE SET low = excluded.low || 'x' WHERE seen_twin.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
INSERT INTO seen (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO UPDATE SET low = excluded.low || 'x' WHERE seen.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO seen_twin (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO UPDATE SET low = excluded.low || 'x' WHERE seen_twin.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO seen (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "seen" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO seen_twin (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "seen_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
INSERT INTO seen (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "seen" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO seen_twin (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "seen_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO seen AS t (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO seen_twin AS t (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
INSERT INTO seen AS t (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO seen_twin AS t (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO seen (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET low = excluded.low || 'x' WHERE seen.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO seen_twin (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET low = excluded.low || 'x' WHERE seen_twin.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
INSERT INTO seen (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET low = excluded.low || 'x' WHERE seen.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO seen_twin (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET low = excluded.low || 'x' WHERE seen_twin.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO seen (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "seen" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO seen_twin (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "seen_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
INSERT INTO seen (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "seen" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO seen_twin (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "seen_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO seen AS t (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO seen_twin AS t (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
INSERT INTO seen AS t (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO seen_twin AS t (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO seen (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO UPDATE SET low = excluded.low || 'x' WHERE seen.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO seen_twin (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO UPDATE SET low = excluded.low || 'x' WHERE seen_twin.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
INSERT INTO seen (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO UPDATE SET low = excluded.low || 'x' WHERE seen.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO seen_twin (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO UPDATE SET low = excluded.low || 'x' WHERE seen_twin.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO seen (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "seen" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO seen_twin (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "seen_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
INSERT INTO seen (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "seen" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO seen_twin (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "seen_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO seen (id, code, amount, low) SELECT k + 10, k * 10, x, 'n' || k FROM source WHERE k IN (2, 15, 20) ON CONFLICT DO NOTHING RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO seen_twin (id, code, amount, low) SELECT k + 10, k * 10, x, 'n' || k FROM source WHERE k IN (2, 15, 20) ON CONFLICT DO NOTHING RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
INSERT INTO seen (id, code, amount, low) SELECT k + 10, k * 10, x, 'n' || k FROM source WHERE k IN (2, 15, 20) ON CONFLICT DO NOTHING RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO seen_twin (id, code, amount, low) SELECT k + 10, k * 10, x, 'n' || k FROM source WHERE k IN (2, 15, 20) ON CONFLICT DO NOTHING RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO seen (id, code, amount, low) OVERRIDING USER VALUE VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = 8 RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO seen_twin (id, code, amount, low) OVERRIDING USER VALUE VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = 8 RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
INSERT INTO seen (id, code, amount, low) OVERRIDING USER VALUE VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = 8 RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO seen_twin (id, code, amount, low) OVERRIDING USER VALUE VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = 8 RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
WITH w AS (INSERT INTO seen (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = 8 RETURNING *) SELECT * FROM w \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
WITH w AS (INSERT INTO seen_twin (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = 8 RETURNING *) SELECT * FROM w \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
WITH w AS (INSERT INTO seen (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = 8 RETURNING *) SELECT * FROM w \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
WITH w AS (INSERT INTO seen_twin (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = 8 RETURNING *) SELECT * FROM w \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE seen t SET amount = s.x FROM source s WHERE s.k = t.id AND s.k < 4 RETURNING t.*, old.amount, s.x \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE seen_twin t SET amount = s.x FROM source s WHERE s.k = t.id AND s.k < 4 RETURNING t.*, old.amount, s.x \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
UPDATE seen t SET amount = s.x FROM source s WHERE s.k = t.id AND s.k < 4 RETURNING t.*, old.amount, s.x \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE seen_twin t SET amount = s.x FROM source s WHERE s.k = t.id AND s.k < 4 RETURNING t.*, old.amount, s.x \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE seen t SET id = t.id + 500 WHERE id < 4 RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE seen_twin t SET id = t.id + 500 WHERE id < 4 RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
UPDATE seen t SET id = t.id + 500 WHERE id < 4 RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE seen_twin t SET id = t.id + 500 WHERE id < 4 RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
DELETE FROM seen t USING source s WHERE s.k = t.id AND s.k > 9 RETURNING t.*, s.* \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
DELETE FROM seen_twin t USING source s WHERE s.k = t.id AND s.k > 9 RETURNING t.*, s.* \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
DELETE FROM seen t USING source s WHERE s.k = t.id AND s.k > 9 RETURNING t.*, s.* \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
DELETE FROM seen_twin t USING source s WHERE s.k = t.id AND s.k > 9 RETURNING t.*, s.* \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
SELECT * FROM seen WHERE id < 4 ORDER BY id FOR UPDATE;
SELECT 'row', id, code, amount, low FROM "seen" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
SELECT * FROM seen_twin WHERE id < 4 ORDER BY id FOR UPDATE;
SELECT 'row', id, code, amount, low FROM "seen_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
SELECT * FROM seen WHERE id < 4 ORDER BY id FOR UPDATE;
SELECT 'row', id, code, amount, low FROM "seen" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
SELECT * FROM seen_twin WHERE id < 4 ORDER BY id FOR UPDATE;
SELECT 'row', id, code, amount, low FROM "seen_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
MERGE INTO seen t USING source s ON t.id = s.k AND s.k < 3 WHEN MATCHED THEN UPDATE SET amount = s.x RETURNING t.* \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
MERGE INTO seen_twin t USING source s ON t.id = s.k AND s.k < 3 WHEN MATCHED THEN UPDATE SET amount = s.x RETURNING t.* \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
MERGE INTO seen t USING source s ON t.id = s.k AND s.k < 3 WHEN MATCHED THEN UPDATE SET amount = s.x RETURNING t.* \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
MERGE INTO seen_twin t USING source s ON t.id = s.k AND s.k < 3 WHEN MATCHED THEN UPDATE SET amount = s.x RETURNING t.* \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "seen_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO ints AS t (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO ints_twin AS t (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
INSERT INTO ints AS t (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO ints_twin AS t (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO ints (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO UPDATE SET low = excluded.low || 'x' WHERE ints.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO ints_twin (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO UPDATE SET low = excluded.low || 'x' WHERE ints_twin.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
INSERT INTO ints (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO UPDATE SET low = excluded.low || 'x' WHERE ints.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO ints_twin (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO UPDATE SET low = excluded.low || 'x' WHERE ints_twin.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO ints (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "ints" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO ints_twin (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "ints_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
INSERT INTO ints (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "ints" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO ints_twin (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "ints_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO ints AS t (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO ints_twin AS t (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
INSERT INTO ints AS t (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO ints_twin AS t (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO ints (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET low = excluded.low || 'x' WHERE ints.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO ints_twin (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET low = excluded.low || 'x' WHERE ints_twin.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
INSERT INTO ints (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET low = excluded.low || 'x' WHERE ints.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO ints_twin (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET low = excluded.low || 'x' WHERE ints_twin.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO ints (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "ints" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO ints_twin (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "ints_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
INSERT INTO ints (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "ints" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO ints_twin (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "ints_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO ints AS t (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO ints_twin AS t (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
INSERT INTO ints AS t (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO ints_twin AS t (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO ints (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO UPDATE SET low = excluded.low || 'x' WHERE ints.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO ints_twin (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO UPDATE SET low = excluded.low || 'x' WHERE ints_twin.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
INSERT INTO ints (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO UPDATE SET low = excluded.low || 'x' WHERE ints.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO ints_twin (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO UPDATE SET low = excluded.low || 'x' WHERE ints_twin.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO ints (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "ints" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO ints_twin (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "ints_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
INSERT INTO ints (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "ints" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO ints_twin (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "ints_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO ints (id, code, amount, low) SELECT k + 10, k * 10, x, 'n' || k FROM source WHERE k IN (2, 15, 20) ON CONFLICT DO NOTHING RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO ints_twin (id, code, amount, low) SELECT k + 10, k * 10, x, 'n' || k FROM source WHERE k IN (2, 15, 20) ON CONFLICT DO NOTHING RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
INSERT INTO ints (id, code, amount, low) SELECT k + 10, k * 10, x, 'n' || k FROM source WHERE k IN (2, 15, 20) ON CONFLICT DO NOTHING RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO ints_twin (id, code, amount, low) SELECT k + 10, k * 10, x, 'n' || k FROM source WHERE k IN (2, 15, 20) ON CONFLICT DO NOTHING RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO ints (id, code, amount, low) OVERRIDING USER VALUE VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = 8 RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO ints_twin (id, code, amount, low) OVERRIDING USER VALUE VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = 8 RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
INSERT INTO ints (id, code, amount, low) OVERRIDING USER VALUE VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = 8 RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO ints_twin (id, code, amount, low) OVERRIDING USER VALUE VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = 8 RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
WITH w AS (INSERT INTO ints (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = 8 RETURNING *) SELECT * FROM w \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
WITH w AS (INSERT INTO ints_twin (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = 8 RETURNING *) SELECT * FROM w \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
WITH w AS (INSERT INTO ints (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = 8 RETURNING *) SELECT * FROM w \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
WITH w AS (INSERT INTO ints_twin (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = 8 RETURNING *) SELECT * FROM w \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE ints t SET amount = s.x FROM source s WHERE s.k = t.id AND s.k < 4 RETURNING t.*, old.amount, s.x \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE ints_twin t SET amount = s.x FROM source s WHERE s.k = t.id AND s.k < 4 RETURNING t.*, old.amount, s.x \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
UPDATE ints t SET amount = s.x FROM source s WHERE s.k = t.id AND s.k < 4 RETURNING t.*, old.amount, s.x \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE ints_twin t SET amount = s.x FROM source s WHERE s.k = t.id AND s.k < 4 RETURNING t.*, old.amount, s.x \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE ints t SET id = t.id + 500 WHERE id < 4 RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE ints_twin t SET id = t.id + 500 WHERE id < 4 RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
UPDATE ints t SET id = t.id + 500 WHERE id < 4 RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE ints_twin t SET id = t.id + 500 WHERE id < 4 RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
DELETE FROM ints t USING source s WHERE s.k = t.id AND s.k > 9 RETURNING t.*, s.* \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
DELETE FROM ints_twin t USING source s WHERE s.k = t.id AND s.k > 9 RETURNING t.*, s.* \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
DELETE FROM ints t USING source s WHERE s.k = t.id AND s.k > 9 RETURNING t.*, s.* \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
DELETE FROM ints_twin t USING source s WHERE s.k = t.id AND s.k > 9 RETURNING t.*, s.* \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
SELECT * FROM ints WHERE id < 4 ORDER BY id FOR UPDATE;
SELECT 'row', id, code, amount, low FROM "ints" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
SELECT * FROM ints_twin WHERE id < 4 ORDER BY id FOR UPDATE;
SELECT 'row', id, code, amount, low FROM "ints_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
SELECT * FROM ints WHERE id < 4 ORDER BY id FOR UPDATE;
SELECT 'row', id, code, amount, low FROM "ints" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
SELECT * FROM ints_twin WHERE id < 4 ORDER BY id FOR UPDATE;
SELECT 'row', id, code, amount, low FROM "ints_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
MERGE INTO ints t USING source s ON t.id = s.k AND s.k < 3 WHEN MATCHED THEN UPDATE SET amount = s.x RETURNING t.* \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
MERGE INTO ints_twin t USING source s ON t.id = s.k AND s.k < 3 WHEN MATCHED THEN UPDATE SET amount = s.x RETURNING t.* \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
MERGE INTO ints t USING source s ON t.id = s.k AND s.k < 3 WHEN MATCHED THEN UPDATE SET amount = s.x RETURNING t.* \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
MERGE INTO ints_twin t USING source s ON t.id = s.k AND s.k < 3 WHEN MATCHED THEN UPDATE SET amount = s.x RETURNING t.* \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "ints_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO pairs AS t (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO pairs_twin AS t (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
INSERT INTO pairs AS t (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO pairs_twin AS t (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO pairs (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO UPDATE SET low = excluded.low || 'x' WHERE pairs.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO pairs_twin (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO UPDATE SET low = excluded.low || 'x' WHERE pairs_twin.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
INSERT INTO pairs (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO UPDATE SET low = excluded.low || 'x' WHERE pairs.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO pairs_twin (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO UPDATE SET low = excluded.low || 'x' WHERE pairs_twin.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO pairs (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "pairs" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO pairs_twin (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "pairs_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
INSERT INTO pairs (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "pairs" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO pairs_twin (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "pairs_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO pairs AS t (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO pairs_twin AS t (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
INSERT INTO pairs AS t (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO pairs_twin AS t (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO pairs (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET low = excluded.low || 'x' WHERE pairs.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO pairs_twin (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET low = excluded.low || 'x' WHERE pairs_twin.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
INSERT INTO pairs (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET low = excluded.low || 'x' WHERE pairs.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO pairs_twin (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET low = excluded.low || 'x' WHERE pairs_twin.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO pairs (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "pairs" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO pairs_twin (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "pairs_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
INSERT INTO pairs (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "pairs" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO pairs_twin (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "pairs_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO pairs AS t (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO pairs_twin AS t (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
INSERT INTO pairs AS t (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO pairs_twin AS t (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO pairs (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO UPDATE SET low = excluded.low || 'x' WHERE pairs.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO pairs_twin (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO UPDATE SET low = excluded.low || 'x' WHERE pairs_twin.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
INSERT INTO pairs (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO UPDATE SET low = excluded.low || 'x' WHERE pairs.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO pairs_twin (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO UPDATE SET low = excluded.low || 'x' WHERE pairs_twin.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO pairs (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "pairs" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO pairs_twin (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "pairs_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
INSERT INTO pairs (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "pairs" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO pairs_twin (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "pairs_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO pairs (id, code, amount, low) SELECT k + 10, k * 10, x, 'n' || k FROM source WHERE k IN (2, 15, 20) ON CONFLICT DO NOTHING RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO pairs_twin (id, code, amount, low) SELECT k + 10, k * 10, x, 'n' || k FROM source WHERE k IN (2, 15, 20) ON CONFLICT DO NOTHING RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
INSERT INTO pairs (id, code, amount, low) SELECT k + 10, k * 10, x, 'n' || k FROM source WHERE k IN (2, 15, 20) ON CONFLICT DO NOTHING RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO pairs_twin (id, code, amount, low) SELECT k + 10, k * 10, x, 'n' || k FROM source WHERE k IN (2, 15, 20) ON CONFLICT DO NOTHING RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO pairs (id, code, amount, low) OVERRIDING USER VALUE VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = 8 RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO pairs_twin (id, code, amount, low) OVERRIDING USER VALUE VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = 8 RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
INSERT INTO pairs (id, code, amount, low) OVERRIDING USER VALUE VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = 8 RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO pairs_twin (id, code, amount, low) OVERRIDING USER VALUE VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = 8 RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
WITH w AS (INSERT INTO pairs (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = 8 RETURNING *) SELECT * FROM w \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
WITH w AS (INSERT INTO pairs_twin (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = 8 RETURNING *) SELECT * FROM w \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
WITH w AS (INSERT INTO pairs (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = 8 RETURNING *) SELECT * FROM w \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
WITH w AS (INSERT INTO pairs_twin (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = 8 RETURNING *) SELECT * FROM w \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE pairs t SET amount = s.x FROM source s WHERE s.k = t.id AND s.k < 4 RETURNING t.*, old.amount, s.x \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE pairs_twin t SET amount = s.x FROM source s WHERE s.k = t.id AND s.k < 4 RETURNING t.*, old.amount, s.x \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
UPDATE pairs t SET amount = s.x FROM source s WHERE s.k = t.id AND s.k < 4 RETURNING t.*, old.amount, s.x \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE pairs_twin t SET amount = s.x FROM source s WHERE s.k = t.id AND s.k < 4 RETURNING t.*, old.amount, s.x \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE pairs t SET id = t.id + 500 WHERE id < 4 RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE pairs_twin t SET id = t.id + 500 WHERE id < 4 RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
UPDATE pairs t SET id = t.id + 500 WHERE id < 4 RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE pairs_twin t SET id = t.id + 500 WHERE id < 4 RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
DELETE FROM pairs t USING source s WHERE s.k = t.id AND s.k > 9 RETURNING t.*, s.* \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
DELETE FROM pairs_twin t USING source s WHERE s.k = t.id AND s.k > 9 RETURNING t.*, s.* \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
DELETE FROM pairs t USING source s WHERE s.k = t.id AND s.k > 9 RETURNING t.*, s.* \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
DELETE FROM pairs_twin t USING source s WHERE s.k = t.id AND s.k > 9 RETURNING t.*, s.* \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
SELECT * FROM pairs WHERE id < 4 ORDER BY id FOR UPDATE;
SELECT 'row', id, code, amount, low FROM "pairs" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
SELECT * FROM pairs_twin WHERE id < 4 ORDER BY id FOR UPDATE;
SELECT 'row', id, code, amount, low FROM "pairs_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
SELECT * FROM pairs WHERE id < 4 ORDER BY id FOR UPDATE;
SELECT 'row', id, code, amount, low FROM "pairs" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
SELECT * FROM pairs_twin WHERE id < 4 ORDER BY id FOR UPDATE;
SELECT 'row', id, code, amount, low FROM "pairs_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
MERGE INTO pairs t USING source s ON t.id = s.k AND s.k < 3 WHEN MATCHED THEN UPDATE SET amount = s.x RETURNING t.* \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
MERGE INTO pairs_twin t USING source s ON t.id = s.k AND s.k < 3 WHEN MATCHED THEN UPDATE SET amount = s.x RETURNING t.* \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
MERGE INTO pairs t USING source s ON t.id = s.k AND s.k < 3 WHEN MATCHED THEN UPDATE SET amount = s.x RETURNING t.* \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
MERGE INTO pairs_twin t USING source s ON t.id = s.k AND s.k < 3 WHEN MATCHED THEN UPDATE SET amount = s.x RETURNING t.* \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "pairs_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO bools AS t (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO bools_twin AS t (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
INSERT INTO bools AS t (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO bools_twin AS t (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO bools (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO UPDATE SET low = excluded.low || 'x' WHERE bools.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO bools_twin (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO UPDATE SET low = excluded.low || 'x' WHERE bools_twin.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
INSERT INTO bools (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO UPDATE SET low = excluded.low || 'x' WHERE bools.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO bools_twin (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO UPDATE SET low = excluded.low || 'x' WHERE bools_twin.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO bools (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "bools" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO bools_twin (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "bools_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
INSERT INTO bools (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "bools" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO bools_twin (id, code, amount, low) VALUES (3, 777, 5, 'zz'), (302, 302, 6, 'zx') ON CONFLICT (id) DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "bools_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO bools AS t (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO bools_twin AS t (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
INSERT INTO bools AS t (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO bools_twin AS t (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO bools (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET low = excluded.low || 'x' WHERE bools.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO bools_twin (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET low = excluded.low || 'x' WHERE bools_twin.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
INSERT INTO bools (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET low = excluded.low || 'x' WHERE bools.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO bools_twin (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET low = excluded.low || 'x' WHERE bools_twin.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO bools (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "bools" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO bools_twin (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "bools_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
INSERT INTO bools (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "bools" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO bools_twin (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "bools_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO bools AS t (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO bools_twin AS t (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
INSERT INTO bools AS t (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO bools_twin AS t (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO bools (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO UPDATE SET low = excluded.low || 'x' WHERE bools.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO bools_twin (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO UPDATE SET low = excluded.low || 'x' WHERE bools_twin.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
INSERT INTO bools (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO UPDATE SET low = excluded.low || 'x' WHERE bools.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO bools_twin (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO UPDATE SET low = excluded.low || 'x' WHERE bools_twin.amount < 5 RETURNING id, low, rowbranch_seen \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO bools (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "bools" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO bools_twin (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "bools_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
INSERT INTO bools (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "bools" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO bools_twin (id, code, amount, low) VALUES (301, 3010, 5, 'L3'), (302, 302, 6, 'zx') ON CONFLICT (lower(low)) WHERE amount > 0 DO NOTHING RETURNING *;
SELECT 'row', id, code, amount, low FROM "bools_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO bools (id, code, amount, low) SELECT k + 10, k * 10, x, 'n' || k FROM source WHERE k IN (2, 15, 20) ON CONFLICT DO NOTHING RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO bools_twin (id, code, amount, low) SELECT k + 10, k * 10, x, 'n' || k FROM source WHERE k IN (2, 15, 20) ON CONFLICT DO NOTHING RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
INSERT INTO bools (id, code, amount, low) SELECT k + 10, k * 10, x, 'n' || k FROM source WHERE k IN (2, 15, 20) ON CONFLICT DO NOTHING RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO bools_twin (id, code, amount, low) SELECT k + 10, k * 10, x, 'n' || k FROM source WHERE k IN (2, 15, 20) ON CONFLICT DO NOTHING RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO bools (id, code, amount, low) OVERRIDING USER VALUE VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = 8 RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO bools_twin (id, code, amount, low) OVERRIDING USER VALUE VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = 8 RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
INSERT INTO bools (id, code, amount, low) OVERRIDING USER VALUE VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = 8 RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO bools_twin (id, code, amount, low) OVERRIDING USER VALUE VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = 8 RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
WITH w AS (INSERT INTO bools (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = 8 RETURNING *) SELECT * FROM w \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
WITH w AS (INSERT INTO bools_twin (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = 8 RETURNING *) SELECT * FROM w \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
WITH w AS (INSERT INTO bools (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = 8 RETURNING *) SELECT * FROM w \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
WITH w AS (INSERT INTO bools_twin (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = 8 RETURNING *) SELECT * FROM w \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE bools t SET amount = s.x FROM source s WHERE s.k = t.id AND s.k < 4 RETURNING t.*, old.amount, s.x \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE bools_twin t SET amount = s.x FROM source s WHERE s.k = t.id AND s.k < 4 RETURNING t.*, old.amount, s.x \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
UPDATE bools t SET amount = s.x FROM source s WHERE s.k = t.id AND s.k < 4 RETURNING t.*, old.amount, s.x \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE bools_twin t SET amount = s.x FROM source s WHERE s.k = t.id AND s.k < 4 RETURNING t.*, old.amount, s.x \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE bools t SET id = t.id + 500 WHERE id < 4 RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE bools_twin t SET id = t.id + 500 WHERE id < 4 RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
UPDATE bools t SET id = t.id + 500 WHERE id < 4 RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE bools_twin t SET id = t.id + 500 WHERE id < 4 RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
DELETE FROM bools t USING source s WHERE s.k = t.id AND s.k > 9 RETURNING t.*, s.* \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
DELETE FROM bools_twin t USING source s WHERE s.k = t.id AND s.k > 9 RETURNING t.*, s.* \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
DELETE FROM bools t USING source s WHERE s.k = t.id AND s.k > 9 RETURNING t.*, s.* \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
DELETE FROM bools_twin t USING source s WHERE s.k = t.id AND s.k > 9 RETURNING t.*, s.* \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
SELECT * FROM bools WHERE id < 4 ORDER BY id FOR UPDATE;
SELECT 'row', id, code, amount, low FROM "bools" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
SELECT * FROM bools_twin WHERE id < 4 ORDER BY id FOR UPDATE;
SELECT 'row', id, code, amount, low FROM "bools_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
SELECT * FROM bools WHERE id < 4 ORDER BY id FOR UPDATE;
SELECT 'row', id, code, amount, low FROM "bools" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
SELECT * FROM bools_twin WHERE id < 4 ORDER BY id FOR UPDATE;
SELECT 'row', id, code, amount, low FROM "bools_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
MERGE INTO bools t USING source s ON t.id = s.k AND s.k < 3 WHEN MATCHED THEN UPDATE SET amount = s.x RETURNING t.* \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
MERGE INTO bools_twin t USING source s ON t.id = s.k AND s.k < 3 WHEN MATCHED THEN UPDATE SET amount = s.x RETURNING t.* \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
MERGE INTO bools t USING source s ON t.id = s.k AND s.k < 3 WHEN MATCHED THEN UPDATE SET amount = s.x RETURNING t.* \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
MERGE INTO bools_twin t USING source s ON t.id = s.k AND s.k < 3 WHEN MATCHED THEN UPDATE SET amount = s.x RETURNING t.* \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "bools_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
INSERT INTO ints (id, code, amount, low) VALUES (601, 30, 5, 'zy'), (602, 602, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = 8 RETURNING id, amount \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
INSERT INTO pairs (id, code, amount, low) VALUES (601, 30, 5, 'zy'), (602, 602, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = 8 RETURNING id, amount \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
INSERT INTO bools (id, code, amount, low) VALUES (601, 30, 5, 'zy'), (602, 602, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = 8 RETURNING id, amount \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SELECT tbl, pk, op FROM rowbranch.diff('f') ORDER BY 1, 2::text;
SELECT count(*) FROM rowbranch.conflicts('f');
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE hidden SET amount = 11 WHERE id = 1 AND EXISTS (SELECT m.* FROM marks m, hidden s WHERE s.low = 'apple') RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE hidden_twin SET amount = 11 WHERE id = 1 AND EXISTS (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'apple') RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE hidden SET amount = 11 WHERE id = 1 AND EXISTS (SELECT m.* FROM marks m, hidden s WHERE s.low = 'apple') RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE hidden_twin SET amount = 11 WHERE id = 1 AND EXISTS (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'apple') RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE hidden_twin SET amount = 11 WHERE id = 1 AND EXISTS (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'apple') RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE hidden SET amount = (SELECT m.* FROM marks m, hidden s WHERE s.low = 'apple') WHERE id = 1 RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE hidden_twin SET amount = (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'apple') WHERE id = 1 RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE hidden SET amount = (SELECT m.* FROM marks m, hidden s WHERE s.low = 'apple') WHERE id = 1 RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE hidden_twin SET amount = (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'apple') WHERE id = 1 RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE hidden_twin SET amount = (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'apple') WHERE id = 1 RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE hidden t SET amount = 11 FROM source s WHERE s.k = t.id AND EXISTS (SELECT m.* FROM marks m, hidden s WHERE s.low = 'apple') RETURNING t.id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE hidden_twin t SET amount = 11 FROM source s WHERE s.k = t.id AND EXISTS (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'apple') RETURNING t.id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE hidden t SET amount = 11 FROM source s WHERE s.k = t.id AND EXISTS (SELECT m.* FROM marks m, hidden s WHERE s.low = 'apple') RETURNING t.id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE hidden_twin t SET amount = 11 FROM source s WHERE s.k = t.id AND EXISTS (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'apple') RETURNING t.id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE hidden_twin t SET amount = 11 FROM source s WHERE s.k = t.id AND EXISTS (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'apple') RETURNING t.id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE hidden SET id = 100 WHERE id = 1 AND EXISTS (SELECT m.* FROM marks m, hidden s WHERE s.low = 'apple') RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE hidden_twin SET id = 100 WHERE id = 1 AND EXISTS (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'apple') RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE hidden SET id = 100 WHERE id = 1 AND EXISTS (SELECT m.* FROM marks m, hidden s WHERE s.low = 'apple') RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE hidden_twin SET id = 100 WHERE id = 1 AND EXISTS (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'apple') RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE hidden_twin SET id = 100 WHERE id = 1 AND EXISTS (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'apple') RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
DELETE FROM hidden WHERE id = 1 AND EXISTS (SELECT m.* FROM marks m, hidden s WHERE s.low = 'apple') RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
DELETE FROM hidden_twin WHERE id = 1 AND EXISTS (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'apple') RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_seen_bob;
BEGIN;
DELETE FROM hidden WHERE id = 1 AND EXISTS (SELECT m.* FROM marks m, hidden s WHERE s.low = 'apple') RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
DELETE FROM hidden_twin WHERE id = 1 AND EXISTS (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'apple') RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
DELETE FROM hidden_twin WHERE id = 1 AND EXISTS (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'apple') RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
WITH w AS (UPDATE hidden SET amount = 11 WHERE id = 1 AND EXISTS (SELECT m.* FROM marks m, hidden s WHERE s.low = 'apple') RETURNING id) SELECT * FROM w;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
WITH w AS (UPDATE hidden_twin SET amount = 11 WHERE id = 1 AND EXISTS (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'apple') RETURNING id) SELECT * FROM w;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_seen_bob;
BEGIN;
WITH w AS (UPDATE hidden SET amount = 11 WHERE id = 1 AND EXISTS (SELECT m.* FROM marks m, hidden s WHERE s.low = 'apple') RETURNING id) SELECT * FROM w;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
WITH w AS (UPDATE hidden_twin SET amount = 11 WHERE id = 1 AND EXISTS (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'apple') RETURNING id) SELECT * FROM w;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
WITH w AS (UPDATE hidden_twin SET amount = 11 WHERE id = 1 AND EXISTS (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'apple') RETURNING id) SELECT * FROM w;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
MERGE INTO hidden t USING source s ON t.id = s.k AND EXISTS (SELECT m.* FROM marks m, hidden s WHERE s.low = 'apple') WHEN MATCHED THEN UPDATE SET amount = 11;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
MERGE INTO hidden_twin t USING source s ON t.id = s.k AND EXISTS (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'apple') WHEN MATCHED THEN UPDATE SET amount = 11;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_seen_bob;
BEGIN;
MERGE INTO hidden t USING source s ON t.id = s.k AND EXISTS (SELECT m.* FROM marks m, hidden s WHERE s.low = 'apple') WHEN MATCHED THEN UPDATE SET amount = 11;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
MERGE INTO hidden_twin t USING source s ON t.id = s.k AND EXISTS (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'apple') WHEN MATCHED THEN UPDATE SET amount = 11;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
MERGE INTO hidden_twin t USING source s ON t.id = s.k AND EXISTS (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'apple') WHEN MATCHED THEN UPDATE SET amount = 11;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
INSERT INTO hidden (id, amount) VALUES (1, 4) ON CONFLICT (id) DO UPDATE SET amount = 77 WHERE EXISTS (SELECT m.* FROM marks m, hidden s WHERE s.low = 'apple') RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
INSERT INTO hidden_twin (id, amount) VALUES (1, 4) ON CONFLICT (id) DO UPDATE SET amount = 77 WHERE EXISTS (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'apple') RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_seen_bob;
BEGIN;
INSERT INTO hidden (id, amount) VALUES (1, 4) ON CONFLICT (id) DO UPDATE SET amount = 77 WHERE EXISTS (SELECT m.* FROM marks m, hidden s WHERE s.low = 'apple') RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
INSERT INTO hidden_twin (id, amount) VALUES (1, 4) ON CONFLICT (id) DO UPDATE SET amount = 77 WHERE EXISTS (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'apple') RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
INSERT INTO hidden_twin (id, amount) VALUES (1, 4) ON CONFLICT (id) DO UPDATE SET amount = 77 WHERE EXISTS (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'apple') RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE hidden SET amount = 11 WHERE id = 1 AND EXISTS (SELECT m.* FROM marks m, hidden s WHERE s.low = 'nothing') RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE hidden_twin SET amount = 11 WHERE id = 1 AND EXISTS (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'nothing') RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE hidden SET amount = 11 WHERE id = 1 AND EXISTS (SELECT m.* FROM marks m, hidden s WHERE s.low = 'nothing') RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE hidden_twin SET amount = 11 WHERE id = 1 AND EXISTS (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'nothing') RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE hidden_twin SET amount = 11 WHERE id = 1 AND EXISTS (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'nothing') RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE hidden SET amount = (SELECT m.* FROM marks m, hidden s WHERE s.low = 'nothing') WHERE id = 1 RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE hidden_twin SET amount = (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'nothing') WHERE id = 1 RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE hidden SET amount = (SELECT m.* FROM marks m, hidden s WHERE s.low = 'nothing') WHERE id = 1 RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE hidden_twin SET amount = (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'nothing') WHERE id = 1 RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE hidden_twin SET amount = (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'nothing') WHERE id = 1 RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE hidden t SET amount = 11 FROM source s WHERE s.k = t.id AND EXISTS (SELECT m.* FROM marks m, hidden s WHERE s.low = 'nothing') RETURNING t.id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE hidden_twin t SET amount = 11 FROM source s WHERE s.k = t.id AND EXISTS (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'nothing') RETURNING t.id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE hidden t SET amount = 11 FROM source s WHERE s.k = t.id AND EXISTS (SELECT m.* FROM marks m, hidden s WHERE s.low = 'nothing') RETURNING t.id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE hidden_twin t SET amount = 11 FROM source s WHERE s.k = t.id AND EXISTS (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'nothing') RETURNING t.id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE hidden_twin t SET amount = 11 FROM source s WHERE s.k = t.id AND EXISTS (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'nothing') RETURNING t.id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE hidden SET id = 100 WHERE id = 1 AND EXISTS (SELECT m.* FROM marks m, hidden s WHERE s.low = 'nothing') RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE hidden_twin SET id = 100 WHERE id = 1 AND EXISTS (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'nothing') RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE hidden SET id = 100 WHERE id = 1 AND EXISTS (SELECT m.* FROM marks m, hidden s WHERE s.low = 'nothing') RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE hidden_twin SET id = 100 WHERE id = 1 AND EXISTS (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'nothing') RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE hidden_twin SET id = 100 WHERE id = 1 AND EXISTS (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'nothing') RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
DELETE FROM hidden WHERE id = 1 AND EXISTS (SELECT m.* FROM marks m, hidden s WHERE s.low = 'nothing') RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
DELETE FROM hidden_twin WHERE id = 1 AND EXISTS (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'nothing') RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_seen_bob;
BEGIN;
DELETE FROM hidden WHERE id = 1 AND EXISTS (SELECT m.* FROM marks m, hidden s WHERE s.low = 'nothing') RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
DELETE FROM hidden_twin WHERE id = 1 AND EXISTS (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'nothing') RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
DELETE FROM hidden_twin WHERE id = 1 AND EXISTS (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'nothing') RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
WITH w AS (UPDATE hidden SET amount = 11 WHERE id = 1 AND EXISTS (SELECT m.* FROM marks m, hidden s WHERE s.low = 'nothing') RETURNING id) SELECT * FROM w;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
WITH w AS (UPDATE hidden_twin SET amount = 11 WHERE id = 1 AND EXISTS (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'nothing') RETURNING id) SELECT * FROM w;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_seen_bob;
BEGIN;
WITH w AS (UPDATE hidden SET amount = 11 WHERE id = 1 AND EXISTS (SELECT m.* FROM marks m, hidden s WHERE s.low = 'nothing') RETURNING id) SELECT * FROM w;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
WITH w AS (UPDATE hidden_twin SET amount = 11 WHERE id = 1 AND EXISTS (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'nothing') RETURNING id) SELECT * FROM w;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
WITH w AS (UPDATE hidden_twin SET amount = 11 WHERE id = 1 AND EXISTS (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'nothing') RETURNING id) SELECT * FROM w;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
MERGE INTO hidden t USING source s ON t.id = s.k AND EXISTS (SELECT m.* FROM marks m, hidden s WHERE s.low = 'nothing') WHEN MATCHED THEN UPDATE SET amount = 11;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
MERGE INTO hidden_twin t USING source s ON t.id = s.k AND EXISTS (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'nothing') WHEN MATCHED THEN UPDATE SET amount = 11;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_seen_bob;
BEGIN;
MERGE INTO hidden t USING source s ON t.id = s.k AND EXISTS (SELECT m.* FROM marks m, hidden s WHERE s.low = 'nothing') WHEN MATCHED THEN UPDATE SET amount = 11;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
MERGE INTO hidden_twin t USING source s ON t.id = s.k AND EXISTS (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'nothing') WHEN MATCHED THEN UPDATE SET amount = 11;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
MERGE INTO hidden_twin t USING source s ON t.id = s.k AND EXISTS (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'nothing') WHEN MATCHED THEN UPDATE SET amount = 11;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
INSERT INTO hidden (id, amount) VALUES (1, 4) ON CONFLICT (id) DO UPDATE SET amount = 77 WHERE EXISTS (SELECT m.* FROM marks m, hidden s WHERE s.low = 'nothing') RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
INSERT INTO hidden_twin (id, amount) VALUES (1, 4) ON CONFLICT (id) DO UPDATE SET amount = 77 WHERE EXISTS (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'nothing') RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_seen_bob;
BEGIN;
INSERT INTO hidden (id, amount) VALUES (1, 4) ON CONFLICT (id) DO UPDATE SET amount = 77 WHERE EXISTS (SELECT m.* FROM marks m, hidden s WHERE s.low = 'nothing') RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
INSERT INTO hidden_twin (id, amount) VALUES (1, 4) ON CONFLICT (id) DO UPDATE SET amount = 77 WHERE EXISTS (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'nothing') RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
INSERT INTO hidden_twin (id, amount) VALUES (1, 4) ON CONFLICT (id) DO UPDATE SET amount = 77 WHERE EXISTS (SELECT m.* FROM marks m, hidden_twin s WHERE s.low = 'nothing') RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE hidden SET amount = 11 WHERE id = 1 AND EXISTS (SELECT m.* FROM marks m, hidden s WHERE s.code = 10) RETURNING id, amount;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE hidden_twin SET amount = 11 WHERE id = 1 AND EXISTS (SELECT m.* FROM marks m, hidden_twin s WHERE s.code = 10) RETURNING id, amount;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE hidden SET amount = 11 WHERE id = 1 AND EXISTS (SELECT m.* FROM marks m, hidden s WHERE s.code = 10) RETURNING id, amount;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE hidden_twin SET amount = 11 WHERE id = 1 AND EXISTS (SELECT m.* FROM marks m, hidden_twin s WHERE s.code = 10) RETURNING id, amount;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE blind_hidden t SET amount = s.x FROM source s WHERE s.k = t.amount RETURNING t.amount, s.x \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE blind_hidden_twin t SET amount = s.x FROM source s WHERE s.k = t.amount RETURNING t.amount, s.x \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE blind_hidden t SET amount = s.x FROM source s WHERE s.k = t.amount RETURNING t.amount, s.x \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
UPDATE blind_hidden_twin t SET amount = s.x FROM source s WHERE s.k = t.amount RETURNING t.amount, s.x \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
DELETE FROM blind_hidden t USING source s WHERE s.k = t.amount AND s.k = 2 RETURNING t.amount, s.x;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
DELETE FROM blind_hidden_twin t USING source s WHERE s.k = t.amount AND s.k = 2 RETURNING t.amount, s.x;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_seen_bob;
BEGIN;
DELETE FROM blind_hidden t USING source s WHERE s.k = t.amount AND s.k = 2 RETURNING t.amount, s.x;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
DELETE FROM blind_hidden_twin t USING source s WHERE s.k = t.amount AND s.k = 2 RETURNING t.amount, s.x;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
INSERT INTO made_hidden VALUES ('1000', 1, 4, 'x') ON CONFLICT (id) DO UPDATE SET amount = excluded.amount RETURNING *;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
INSERT INTO made_hidden_twin VALUES ('1000', 1, 4, 'x') ON CONFLICT (id) DO UPDATE SET amount = excluded.amount RETURNING *;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_seen_bob;
BEGIN;
INSERT INTO made_hidden VALUES ('1000', 1, 4, 'x') ON CONFLICT (id) DO UPDATE SET amount = excluded.amount RETURNING *;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
INSERT INTO made_hidden_twin VALUES ('1000', 1, 4, 'x') ON CONFLICT (id) DO UPDATE SET amount = excluded.amount RETURNING *;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
INSERT INTO made_hidden VALUES ('2', 1, 4, 'x') ON CONFLICT (id) DO UPDATE SET amount = 500 RETURNING *;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
INSERT INTO made_hidden_twin VALUES ('2', 1, 4, 'x') ON CONFLICT (id) DO UPDATE SET amount = 500 RETURNING *;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_seen_bob;
BEGIN;
INSERT INTO made_hidden VALUES ('2', 1, 4, 'x') ON CONFLICT (id) DO UPDATE SET amount = 500 RETURNING *;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
INSERT INTO made_hidden_twin VALUES ('2', 1, 4, 'x') ON CONFLICT (id) DO UPDATE SET amount = 500 RETURNING *;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
INSERT INTO maden_hidden VALUES (1000, 1, 4, 'x') ON CONFLICT (id) DO UPDATE SET amount = excluded.amount RETURNING *;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
INSERT INTO maden_hidden_twin VALUES (1000, 1, 4, 'x') ON CONFLICT (id) DO UPDATE SET amount = excluded.amount RETURNING *;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_seen_bob;
BEGIN;
INSERT INTO maden_hidden VALUES (1000, 1, 4, 'x') ON CONFLICT (id) DO UPDATE SET amount = excluded.amount RETURNING *;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
INSERT INTO maden_hidden_twin VALUES (1000, 1, 4, 'x') ON CONFLICT (id) DO UPDATE SET amount = excluded.amount RETURNING *;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
INSERT INTO maden_hidden VALUES (2, 1, 4, 'x') ON CONFLICT (id) DO UPDATE SET amount = 500 RETURNING *;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
INSERT INTO maden_hidden_twin VALUES (2, 1, 4, 'x') ON CONFLICT (id) DO UPDATE SET amount = 500 RETURNING *;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_seen_bob;
BEGIN;
INSERT INTO maden_hidden VALUES (2, 1, 4, 'x') ON CONFLICT (id) DO UPDATE SET amount = 500 RETURNING *;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_seen_bob;
BEGIN;
INSERT INTO maden_hidden_twin VALUES (2, 1, 4, 'x') ON CONFLICT (id) DO UPDATE SET amount = 500 RETURNING *;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE alias AS excluded SET amount = excluded.amount + 1 WHERE excluded.id < 4 RETURNING excluded.*, old.amount \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "alias" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE alias_twin AS excluded SET amount = excluded.amount + 1 WHERE excluded.id < 4 RETURNING excluded.*, old.amount \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "alias_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
UPDATE alias AS excluded SET amount = excluded.amount + 1 WHERE excluded.id < 4 RETURNING excluded.*, old.amount \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "alias" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE alias_twin AS excluded SET amount = excluded.amount + 1 WHERE excluded.id < 4 RETURNING excluded.*, old.amount \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "alias_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE alias AS excluded SET amount = 9 WHERE excluded.id = 3;
SELECT 'row', id, code, amount, low FROM "alias" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE alias_twin AS excluded SET amount = 9 WHERE excluded.id = 3;
SELECT 'row', id, code, amount, low FROM "alias_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
UPDATE alias AS excluded SET amount = 9 WHERE excluded.id = 3;
SELECT 'row', id, code, amount, low FROM "alias" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE alias_twin AS excluded SET amount = 9 WHERE excluded.id = 3;
SELECT 'row', id, code, amount, low FROM "alias_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE alias AS excluded SET id = excluded.id + 100 WHERE excluded.id < 4 RETURNING excluded.id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "alias" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE alias_twin AS excluded SET id = excluded.id + 100 WHERE excluded.id < 4 RETURNING excluded.id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "alias_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
UPDATE alias AS excluded SET id = excluded.id + 100 WHERE excluded.id < 4 RETURNING excluded.id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "alias" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE alias_twin AS excluded SET id = excluded.id + 100 WHERE excluded.id < 4 RETURNING excluded.id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "alias_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE alias AS excluded SET amount = s.x FROM source s WHERE s.k = excluded.id AND s.k < 4 RETURNING excluded.id, s.x \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "alias" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE alias_twin AS excluded SET amount = s.x FROM source s WHERE s.k = excluded.id AND s.k < 4 RETURNING excluded.id, s.x \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "alias_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
UPDATE alias AS excluded SET amount = s.x FROM source s WHERE s.k = excluded.id AND s.k < 4 RETURNING excluded.id, s.x \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "alias" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE alias_twin AS excluded SET amount = s.x FROM source s WHERE s.k = excluded.id AND s.k < 4 RETURNING excluded.id, s.x \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "alias_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
DELETE FROM alias AS excluded WHERE excluded.id > 9 RETURNING excluded.id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "alias" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
DELETE FROM alias_twin AS excluded WHERE excluded.id > 9 RETURNING excluded.id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "alias_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
DELETE FROM alias AS excluded WHERE excluded.id > 9 RETURNING excluded.id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "alias" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
DELETE FROM alias_twin AS excluded WHERE excluded.id > 9 RETURNING excluded.id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "alias_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
MERGE INTO alias AS excluded USING source s ON excluded.id = s.k AND s.k < 3 WHEN MATCHED THEN UPDATE SET amount = excluded.amount + s.x RETURNING excluded.id, s.k \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "alias" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
MERGE INTO alias_twin AS excluded USING source s ON excluded.id = s.k AND s.k < 3 WHEN MATCHED THEN UPDATE SET amount = excluded.amount + s.x RETURNING excluded.id, s.k \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "alias_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
MERGE INTO alias AS excluded USING source s ON excluded.id = s.k AND s.k < 3 WHEN MATCHED THEN UPDATE SET amount = excluded.amount + s.x RETURNING excluded.id, s.k \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "alias" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
MERGE INTO alias_twin AS excluded USING source s ON excluded.id = s.k AND s.k < 3 WHEN MATCHED THEN UPDATE SET amount = excluded.amount + s.x RETURNING excluded.id, s.k \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "alias_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE alias t SET amount = excluded.x FROM source excluded WHERE excluded.k = t.id AND excluded.k < 4 RETURNING t.id, excluded.x \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "alias" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE alias_twin t SET amount = excluded.x FROM source excluded WHERE excluded.k = t.id AND excluded.k < 4 RETURNING t.id, excluded.x \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "alias_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
UPDATE alias t SET amount = excluded.x FROM source excluded WHERE excluded.k = t.id AND excluded.k < 4 RETURNING t.id, excluded.x \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "alias" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE alias_twin t SET amount = excluded.x FROM source excluded WHERE excluded.k = t.id AND excluded.k < 4 RETURNING t.id, excluded.x \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "alias_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE alias t SET amount = a.x FROM source a JOIN source b USING (k) AS rowbranch_key WHERE a.k = t.id AND a.k < 4 RETURNING t.id, a.x \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "alias" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE alias_twin t SET amount = a.x FROM source a JOIN source b USING (k) AS rowbranch_key WHERE a.k = t.id AND a.k < 4 RETURNING t.id, a.x \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "alias_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
UPDATE alias t SET amount = a.x FROM source a JOIN source b USING (k) AS rowbranch_key WHERE a.k = t.id AND a.k < 4 RETURNING t.id, a.x \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "alias" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE alias_twin t SET amount = a.x FROM source a JOIN source b USING (k) AS rowbranch_key WHERE a.k = t.id AND a.k < 4 RETURNING t.id, a.x \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "alias_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
DELETE FROM alias t USING source a JOIN source b USING (k) AS rowbranch_key WHERE a.k = t.id AND a.k < 4 RETURNING t.id, b.x \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "alias" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
DELETE FROM alias_twin t USING source a JOIN source b USING (k) AS rowbranch_key WHERE a.k = t.id AND a.k < 4 RETURNING t.id, b.x \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "alias_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
DELETE FROM alias t USING source a JOIN source b USING (k) AS rowbranch_key WHERE a.k = t.id AND a.k < 4 RETURNING t.id, b.x \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "alias" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
DELETE FROM alias_twin t USING source a JOIN source b USING (k) AS rowbranch_key WHERE a.k = t.id AND a.k < 4 RETURNING t.id, b.x \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "alias_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE alias t SET amount = x FROM (SELECT k, x FROM source) WHERE k = t.id AND k < 4 RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "alias" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE alias_twin t SET amount = x FROM (SELECT k, x FROM source) WHERE k = t.id AND k < 4 RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "alias_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
UPDATE alias t SET amount = x FROM (SELECT k, x FROM source) WHERE k = t.id AND k < 4 RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "alias" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE alias_twin t SET amount = x FROM (SELECT k, x FROM source) WHERE k = t.id AND k < 4 RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "alias_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE alias unnamed_subquery SET amount = x FROM (VALUES (1, 7), (2, 8)) AS v (k, x) WHERE v.k = unnamed_subquery.id RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "alias" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE alias_twin unnamed_subquery SET amount = x FROM (VALUES (1, 7), (2, 8)) AS v (k, x) WHERE v.k = unnamed_subquery.id RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "alias_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
UPDATE alias unnamed_subquery SET amount = x FROM (VALUES (1, 7), (2, 8)) AS v (k, x) WHERE v.k = unnamed_subquery.id RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "alias" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE alias_twin unnamed_subquery SET amount = x FROM (VALUES (1, 7), (2, 8)) AS v (k, x) WHERE v.k = unnamed_subquery.id RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "alias_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
DELETE FROM alias t USING (SELECT k, x FROM source), (VALUES (1), (2)) WHERE k = t.id AND column1 = k RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "alias" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
DELETE FROM alias_twin t USING (SELECT k, x FROM source), (VALUES (1), (2)) WHERE k = t.id AND column1 = k RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "alias_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
DELETE FROM alias t USING (SELECT k, x FROM source), (VALUES (1), (2)) WHERE k = t.id AND column1 = k RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "alias" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
DELETE FROM alias_twin t USING (SELECT k, x FROM source), (VALUES (1), (2)) WHERE k = t.id AND column1 = k RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "alias_twin" ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE excluded SET amount = excluded.amount + 1 WHERE id < 4 RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "excluded" ORDER BY id;
ROLLBACK;
\c
BEGIN;
ALTER TABLE excluded RENAME TO kept;
ALTER TABLE excluded_twin RENAME TO excluded;
UPDATE excluded SET amount = excluded.amount + 1 WHERE id < 4 RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM excluded ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
UPDATE excluded SET amount = excluded.amount + 1 WHERE id < 4 RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "excluded" ORDER BY id;
ROLLBACK;
\c
BEGIN;
ALTER TABLE excluded RENAME TO kept;
ALTER TABLE excluded_twin RENAME TO excluded;
UPDATE excluded SET amount = excluded.amount + 1 WHERE id < 4 RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM excluded ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
DELETE FROM excluded WHERE excluded.id < 4 RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "excluded" ORDER BY id;
ROLLBACK;
\c
BEGIN;
ALTER TABLE excluded RENAME TO kept;
ALTER TABLE excluded_twin RENAME TO excluded;
DELETE FROM excluded WHERE excluded.id < 4 RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM excluded ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
DELETE FROM excluded WHERE excluded.id < 4 RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "excluded" ORDER BY id;
ROLLBACK;
\c
BEGIN;
ALTER TABLE excluded RENAME TO kept;
ALTER TABLE excluded_twin RENAME TO excluded;
DELETE FROM excluded WHERE excluded.id < 4 RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM excluded ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
UPDATE excluded SET id = id + 100 WHERE id < 4 RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "excluded" ORDER BY id;
ROLLBACK;
\c
BEGIN;
ALTER TABLE excluded RENAME TO kept;
ALTER TABLE excluded_twin RENAME TO excluded;
UPDATE excluded SET id = id + 100 WHERE id < 4 RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM excluded ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
UPDATE excluded SET id = id + 100 WHERE id < 4 RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "excluded" ORDER BY id;
ROLLBACK;
\c
BEGIN;
ALTER TABLE excluded RENAME TO kept;
ALTER TABLE excluded_twin RENAME TO excluded;
UPDATE excluded SET id = id + 100 WHERE id < 4 RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM excluded ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SET search_path = public;
BEGIN;
INSERT INTO excluded AS t (id, code) VALUES (3, 777), (301, 301) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "excluded" ORDER BY id;
ROLLBACK;
\c
BEGIN;
ALTER TABLE excluded RENAME TO kept;
ALTER TABLE excluded_twin RENAME TO excluded;
INSERT INTO excluded AS t (id, code) VALUES (3, 777), (301, 301) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM excluded ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
SET search_path = public;
BEGIN;
INSERT INTO excluded AS t (id, code) VALUES (3, 777), (301, 301) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM "excluded" ORDER BY id;
ROLLBACK;
\c
BEGIN;
ALTER TABLE excluded RENAME TO kept;
ALTER TABLE excluded_twin RENAME TO excluded;
INSERT INTO excluded AS t (id, code) VALUES (3, 777), (301, 301) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT 'row', id, code, amount, low FROM excluded ORDER BY id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
SELECT rowbranch.merge('f');
SELECT id, amount FROM ints WHERE id IN (3, 602) ORDER BY id;
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_seen;
DROP OWNED BY rb_seen_bob;
DROP ROLE rb_seen_bob;
