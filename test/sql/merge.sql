\set VERBOSITY terse
\setenv PGDATABASE :DBNAME
SELECT '/tmp/rowbranch_merge_' || pg_backend_pid() AS scratch \gset
\setenv ROWBRANCH_SCRATCH :scratch
SET client_min_messages = warning;
CREATE EXTENSION IF NOT EXISTS pg_rowbranch;
RESET client_min_messages;
CREATE TABLE bin (code text PRIMARY KEY, stock_id integer, label text GENERATED ALWAYS AS (code || '!') VIRTUAL);
CREATE TABLE stock (id integer PRIMARY KEY, qty numeric NOT NULL, note text UNIQUE, doubled numeric GENERATED ALWAYS AS (qty * 2) STORED);
ALTER TABLE bin ADD FOREIGN KEY (stock_id) REFERENCES stock;
INSERT INTO stock VALUES (1, 10, 'a'), (2, 2.5, 'b'), (3, 30, 'c'), (4, 40, 'd'), (5, 50, 'e'), (6, 60, 'f');
INSERT INTO bin VALUES ('p', 1), ('q', 3);
CREATE FUNCTION waiters(waited text) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE
    waiting bigint;
BEGIN
    FOR attempt IN 1..200 LOOP
        SELECT count(*) INTO waiting FROM pg_locks WHERE locktype = waited AND NOT granted AND mode IN ('AccessShareLock', 'RowExclusiveLock', 'ShareLock', 'ExclusiveLock');
        EXIT WHEN waiting > 0;
        PERFORM pg_sleep(0.05);
    END LOOP;
    RETURN waiting;
END
$$;
SELECT rowbranch.enable('bin');
SELECT rowbranch.enable('stock');
SELECT rowbranch.create_branch('work');

SET rowbranch.branch = 'work';
UPDATE stock SET qty = 11 WHERE id = 1;
UPDATE stock SET qty = 2.50 WHERE id = 2;
DELETE FROM bin WHERE code = 'q';
DELETE FROM stock WHERE id = 3;
UPDATE stock SET qty = 40 WHERE id = 4;
UPDATE stock SET qty = 51 WHERE id = 5;
UPDATE stock SET qty = 50 WHERE id = 5;
INSERT INTO stock VALUES (7, 70, 'came and went');
DELETE FROM stock WHERE id = 7;
INSERT INTO stock VALUES (8, 80, 'c');
INSERT INTO bin VALUES ('r', 8);
RESET rowbranch.branch;
SELECT tbl, pk, op, old_row, new_row FROM rowbranch.diff('work') ORDER BY tbl::text, pk::text;
SET rowbranch.branch = 'work';
SELECT count(*) AS changes_seen_from_a_session_on_the_branch FROM rowbranch.diff('work');
RESET rowbranch.branch;
SELECT * FROM rowbranch.conflicts('work');

\set VERBOSITY default
\set SHOW_CONTEXT never
SELECT * FROM rowbranch.diff('main');
\set SHOW_CONTEXT errors
\set VERBOSITY sqlstate
SELECT * FROM rowbranch.diff('nowhere');
SELECT * FROM rowbranch.conflicts('main');
SELECT * FROM rowbranch.conflicts('nowhere');
SELECT rowbranch.merge('main');
SELECT rowbranch.merge('nowhere');
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT rowbranch.merge('work');
ROLLBACK;
\set VERBOSITY terse

UPDATE stock SET qty = 12 WHERE id = 1;
UPDATE stock SET qty = 2.50 WHERE id = 2;
UPDATE stock SET qty = 61 WHERE id = 6;
SELECT tbl, pk, base_row, branch_row, parent_row FROM rowbranch.conflicts('work') ORDER BY tbl::text, pk::text;
SELECT rowbranch.merge('work');
SELECT id, qty, note FROM stock ORDER BY id;
SELECT code, stock_id FROM bin ORDER BY code;
SELECT count(*) AS changes_after_a_refused_merge FROM rowbranch.diff('work');

SET rowbranch.branch = 'work';
UPDATE stock SET qty = 12 WHERE id = 1;
RESET rowbranch.branch;
SELECT * FROM rowbranch.conflicts('work');
SELECT rowbranch.merge('work');
SELECT id, qty, note, doubled FROM stock ORDER BY id;
SELECT code, stock_id, label FROM bin ORDER BY code;
SELECT * FROM rowbranch.diff('work');
SET rowbranch.branch = 'work';
SELECT id, qty, note FROM stock ORDER BY id;
UPDATE stock SET qty = qty + 1 WHERE id = 6;
INSERT INTO stock VALUES (9, 90, 'i');
RESET rowbranch.branch;
SELECT tbl, pk, op, old_row, new_row FROM rowbranch.diff('work') ORDER BY tbl::text, pk::text;
SELECT rowbranch.merge('work');
SELECT id, qty FROM stock WHERE id IN (6, 9) ORDER BY id;

SET rowbranch.branch = 'work';
BEGIN;
UPDATE stock SET qty = 7 WHERE id = 6;
SELECT rowbranch.merge('work');
SELECT qty FROM stock WHERE id = 6;
UPDATE stock SET qty = 8 WHERE id = 6;
ROLLBACK;
SELECT qty FROM stock WHERE id = 6;
RESET rowbranch.branch;
SELECT qty FROM stock WHERE id = 6;
SELECT * FROM rowbranch.diff('work');

SELECT rowbranch.create_branch('side');
SET rowbranch.branch = 'side';
INSERT INTO stock VALUES (20, 1, 'side');
RESET rowbranch.branch;
BEGIN;
SET LOCAL rowbranch.branch = 'work';
UPDATE stock SET qty = 100 WHERE id = 1;
\! psql -X -q -At -v VERBOSITY=terse -c "SET lock_timeout = '300ms'" -c "SELECT rowbranch.merge('work')"
\! psql -X -q -At -v VERBOSITY=terse -c "SET lock_timeout = '300ms'" -c "SELECT rowbranch.drop_branch('work')"
\! psql -X -q -At -v VERBOSITY=terse -c "SET lock_timeout = '300ms'" -c "SELECT rowbranch.merge('side')" -c "SELECT 'a merge of another branch ran beside the writer'"
COMMIT;
BEGIN;
SELECT rowbranch.merge('work');
\! psql -X -q -At -v VERBOSITY=terse -c "SET rowbranch.branch = 'work'" -c "SELECT qty FROM stock WHERE id = 1" -c "SELECT 'a session on the branch read that beside the open merge'"
\! psql -X -q -At -v VERBOSITY=terse -c "SET lock_timeout = '300ms'" -c "SET rowbranch.branch = 'side'" -c "UPDATE stock SET qty = qty + 1 WHERE id = 20 RETURNING qty" -c "SELECT 'a session on another branch wrote beside the open merge'"
\! rm -f $ROWBRANCH_SCRATCH.write_beside_merge.out
\! psql -X -q -At -v VERBOSITY=terse -c "SET rowbranch.branch = 'work'" -c "INSERT INTO stock SELECT 10, qty + 1, 'from 1' FROM stock WHERE id = 1 RETURNING qty" > $ROWBRANCH_SCRATCH.write_beside_merge.out 2>&1 &
SELECT waiters('relation') AS writes_waiting_for_the_merge;
COMMIT;
\! for i in $(seq 100); do test -s $ROWBRANCH_SCRATCH.write_beside_merge.out && break; sleep 0.1; done; cat $ROWBRANCH_SCRATCH.write_beside_merge.out
SELECT qty FROM stock WHERE id = 1;

SELECT pg_advisory_lock(42);
\! rm -f $ROWBRANCH_SCRATCH.kept_plan_beside_merge.out
\! psql -X -q -At -v VERBOSITY=terse -c "SET rowbranch.branch = 'work'" -c "SET plan_cache_mode = force_generic_plan" -c "PREPARE more AS UPDATE stock SET qty = qty + 1 WHERE id = 6 RETURNING qty" -c "EXECUTE more" -c "SELECT pg_advisory_lock(42)" -c "EXECUTE more" -c "SELECT 'the kept plan ran again'" > $ROWBRANCH_SCRATCH.kept_plan_beside_merge.out 2>&1 &
SELECT waiters('advisory') AS sessions_holding_a_plan;
BEGIN;
SELECT rowbranch.merge('work');
SELECT pg_advisory_unlock(42);
SELECT waiters('relation') AS kept_plans_waiting_for_the_merge;
COMMIT;
\! for i in $(seq 100); do grep -q 'ran again' $ROWBRANCH_SCRATCH.kept_plan_beside_merge.out && break; sleep 0.1; done; cat $ROWBRANCH_SCRATCH.kept_plan_beside_merge.out
SELECT qty FROM stock WHERE id = 6;

SET rowbranch.branch = 'work';
UPDATE stock SET qty = 200 WHERE id = 2;
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT qty FROM stock WHERE id = 2;
\! psql -X -q -At -c "SELECT rowbranch.merge('work')" -c "UPDATE stock SET qty = 201 WHERE id = 2" -c "SELECT 'another session merged the branch and changed main'"
SELECT qty FROM stock WHERE id = 2;
ROLLBACK;
SELECT qty FROM stock WHERE id = 2;
UPDATE stock SET qty = 300 WHERE id = 4;
RESET rowbranch.branch;

SELECT rowbranch.create_branch('held');
SET rowbranch.branch = 'held';
UPDATE stock SET note = 'held' WHERE id = 5;
PREPARE kept AS SELECT note FROM stock WHERE id = 5;
BEGIN;
EXECUTE kept;
\! psql -X -q -At -c "SELECT rowbranch.merge('held')" -c "UPDATE stock SET note = 'after the merge' WHERE id = 5" -c "SELECT 'another session merged the branch and changed main'"
SAVEPOINT tried;
EXECUTE kept;
ROLLBACK TO tried;
EXECUTE kept;
COMMIT;
DEALLOCATE kept;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('held');

BEGIN;
UPDATE stock SET qty = 301 WHERE id = 4;
\! rm -f $ROWBRANCH_SCRATCH.merge_beside_main.out
\! psql -X -q -At -v VERBOSITY=terse -c "SELECT rowbranch.merge('work')" > $ROWBRANCH_SCRATCH.merge_beside_main.out 2>&1 &
SELECT waiters('transactionid') AS merges_waiting_for_a_row;
COMMIT;
\! for i in $(seq 100); do test -s $ROWBRANCH_SCRATCH.merge_beside_main.out && break; sleep 0.1; done; cat $ROWBRANCH_SCRATCH.merge_beside_main.out
SELECT qty FROM stock WHERE id = 4;
SELECT pk, base_row -> 'qty' AS base, branch_row -> 'qty' AS branch, parent_row -> 'qty' AS parent FROM rowbranch.conflicts('work');

UPDATE stock SET qty = 300 WHERE id = 4;
SET rowbranch.branch = 'work';
UPDATE stock SET qty = 600 WHERE id = 6;
RESET rowbranch.branch;
BEGIN;
UPDATE stock SET qty = 600 WHERE id = 6;
\! rm -f $ROWBRANCH_SCRATCH.merge_beside_the_same_change.out
\! psql -X -q -At -v VERBOSITY=terse -c "SELECT rowbranch.merge('work')" > $ROWBRANCH_SCRATCH.merge_beside_the_same_change.out 2>&1 &
SELECT waiters('transactionid') AS merges_waiting_for_a_row;
COMMIT;
\! for i in $(seq 100); do test -s $ROWBRANCH_SCRATCH.merge_beside_the_same_change.out && break; sleep 0.1; done; cat $ROWBRANCH_SCRATCH.merge_beside_the_same_change.out
SELECT id, qty FROM stock WHERE id IN (4, 6) ORDER BY id;
SELECT count(*) AS changes_left FROM rowbranch.diff('work');

BEGIN;
SELECT rowbranch.drop_branch('side');
SELECT rowbranch.create_branch('side');
\! rm -f $ROWBRANCH_SCRATCH.write_beside_made_again.out
\! psql -X -q -At -v VERBOSITY=terse -c "SET rowbranch.branch = 'side'" -c "BEGIN" -c "UPDATE stock SET qty = qty + 5 WHERE id = 20 RETURNING qty" -c "SELECT count(*) FROM pg_locks l JOIN rowbranch.branch_list b ON b.name = 'side' WHERE l.pid = pg_backend_pid() AND l.locktype = 'relation' AND l.mode = 'RowExclusiveLock' AND l.relation = ('rowbranch.branch_' || b.layer)::regclass" -c "COMMIT" -c "SELECT 'a write that waited for the drop ran on the branch made again'" > $ROWBRANCH_SCRATCH.write_beside_made_again.out 2>&1 &
SELECT waiters('relation') AS writes_waiting_for_the_drop;
COMMIT;
\! for i in $(seq 100); do grep -q 'made again' $ROWBRANCH_SCRATCH.write_beside_made_again.out && break; sleep 0.1; done; cat $ROWBRANCH_SCRATCH.write_beside_made_again.out

SELECT rowbranch.create_branch('bare');
\set VERBOSITY sqlstate
DO $$ BEGIN EXECUTE format('DROP VIEW rowbranch.branch_%s', (SELECT layer FROM rowbranch.branch_list WHERE name = 'bare')); END $$;
\set VERBOSITY default
DO $$
DECLARE
    lock_name text := (SELECT 'rowbranch.branch_' || layer FROM rowbranch.branch_list WHERE name = 'bare');
BEGIN
    PERFORM rowbranch.unbind_from_table(lock_name::regclass);
    EXECUTE 'DROP VIEW ' || lock_name;
END
$$;
SET rowbranch.branch = 'bare';
\set VERBOSITY terse
UPDATE stock SET qty = 0 WHERE id = 20;
\set VERBOSITY default
RESET rowbranch.branch;
SELECT qty FROM stock WHERE id = 20;
DO $$
DECLARE
    lock_name text := (SELECT 'rowbranch.branch_' || layer FROM rowbranch.branch_list WHERE name = 'bare');
BEGIN
    EXECUTE 'CREATE VIEW ' || lock_name || ' AS SELECT true AS writes_wait_here';
    PERFORM rowbranch.bind_to_table(lock_name::regclass, 'rowbranch.branch_list');
END
$$;
SELECT rowbranch.drop_branch('bare');

SELECT rowbranch.drop_branch('work');
SELECT rowbranch.drop_branch('side');
SELECT count(*) AS locks_without_a_branch FROM pg_class c WHERE c.relnamespace = 'rowbranch'::regnamespace AND c.relkind = 'v' AND c.relname LIKE 'branch\_%' AND NOT EXISTS (SELECT 1 FROM rowbranch.branch_list b WHERE c.relname = 'branch_' || b.layer);
DROP TABLE bin, stock;

CREATE TYPE pair AS (a int, b int);
CREATE TABLE line (id int PRIMARY KEY, qty int);
CREATE TABLE counted (id int PRIMARY KEY, seen int GENERATED ALWAYS AS IDENTITY, v text);
CREATE TABLE numbered (id int GENERATED ALWAYS AS IDENTITY PRIMARY KEY, twice int GENERATED ALWAYS AS (id * 2) STORED);
CREATE TABLE paired (k pair PRIMARY KEY, v int);
CREATE TABLE room (id int4range, during daterange, who text, PRIMARY KEY (id, during WITHOUT OVERLAPS));
INSERT INTO line VALUES (1, 1);
INSERT INTO counted (id, v) VALUES (1, 'a'), (2, 'b');
INSERT INTO numbered DEFAULT VALUES;
INSERT INTO paired VALUES (ROW(NULL, NULL), 1), (ROW(1, NULL), 1);
SELECT count(rowbranch.enable(shape)) AS enabled FROM unnest(ARRAY['line', 'counted', 'numbered', 'paired', 'room']::regclass[]) AS shape;
SELECT rowbranch.create_branch('shapes');
SET rowbranch.branch = 'shapes';
UPDATE line SET qty = 2;
UPDATE paired SET v = 2;
RESET rowbranch.branch;
SELECT tbl, pk, op FROM rowbranch.diff('shapes');
SELECT count(*) AS conflicts FROM rowbranch.conflicts('shapes');
SELECT rowbranch.merge('shapes');
SELECT qty FROM line;
SELECT k, v FROM paired ORDER BY k;
SET rowbranch.branch = 'shapes';
UPDATE line SET qty = 3;
RESET rowbranch.branch;
CREATE TABLE beside_line (LIKE line);
CREATE RULE keeps_out AS ON UPDATE TO line DO INSTEAD UPDATE beside_line SET qty = NEW.qty WHERE id = OLD.id RETURNING beside_line.*;
\set VERBOSITY terse
SELECT rowbranch.merge('shapes');
\set VERBOSITY default
SELECT count(*) AS changes_left FROM rowbranch.diff('shapes');
DROP RULE keeps_out ON line;
BEGIN;
SET LOCAL track_functions = 'all';
SELECT rowbranch.merge('shapes');
SELECT count(*) AS functions_that_look_for_foreign_keys FROM pg_stat_xact_user_functions WHERE funcname IN ('keys_left_to_the_commit', 'parents_before_merging', 'refuse_keys_broken_by_merging');
COMMIT;
SELECT qty FROM line;
SET rowbranch.branch = 'shapes';
INSERT INTO room VALUES ('[5,6)', '[2026-01-01,2026-02-01)', 'branch'), ('[6,7)', '[2026-01-01,2026-02-01)', 'new');
RESET rowbranch.branch;
INSERT INTO room VALUES ('[5,6)', '[2026-01-01,2026-02-01)', 'main');
SELECT pk, branch_row ->> 'who' AS branch, parent_row ->> 'who' AS parent FROM rowbranch.conflicts('shapes');
\set VERBOSITY terse
SELECT rowbranch.merge('shapes');
UPDATE room SET who = 'branch' WHERE id = '[5,6)';
SELECT rowbranch.merge('shapes');
SELECT id, who FROM room ORDER BY id;
SET rowbranch.branch = 'shapes';
INSERT INTO room VALUES ('[8,9)', '[2026-01-10,2026-01-20)', 'inside');
RESET rowbranch.branch;
INSERT INTO room VALUES ('[8,9)', '[2026-01-01,2026-02-01)', 'around');
SELECT rowbranch.merge('shapes');
\set VERBOSITY default
SET rowbranch.branch = 'shapes';
DELETE FROM room WHERE id = '[8,9)';
DELETE FROM counted WHERE id = 1;
INSERT INTO counted (id, v) VALUES (1, 'a');
SELECT id, seen FROM counted ORDER BY id;
RESET rowbranch.branch;
SELECT rowbranch.merge('shapes');
SELECT id, seen FROM counted ORDER BY id;
SELECT rowbranch.drop_branch('shapes');
DROP TABLE line, beside_line, counted, numbered, paired, room;
DROP TYPE pair;

CREATE TABLE shown (id integer PRIMARY KEY);
INSERT INTO shown VALUES (1), (2);
SELECT rowbranch.enable('shown');
SELECT rowbranch.create_branch('again');
BEGIN;
\set ECHO none
SELECT format('LOCK TABLE %s IN ACCESS EXCLUSIVE MODE', history) FROM rowbranch.enabled WHERE relid = 'shown'::regclass \gexec
\set ECHO all
\! rm -f $ROWBRANCH_SCRATCH.read_beside_made_again.out
\! psql -X -q -At -v VERBOSITY=terse -c "SET rowbranch.branch = 'again'" -c "SELECT count(*) FROM shown" > $ROWBRANCH_SCRATCH.read_beside_made_again.out 2>&1 &
SELECT waiters('relation') AS reads_waiting_inside_their_text;
\! psql -X -q -At -v VERBOSITY=terse -c "SET lock_timeout = '300ms'" -c "SELECT rowbranch.drop_branch('again')" -c "SELECT rowbranch.create_branch('again')" -c "SELECT 'the branch was made again beside the waiting read'"
COMMIT;
\! for i in $(seq 100); do test -s $ROWBRANCH_SCRATCH.read_beside_made_again.out && break; sleep 0.1; done; cat $ROWBRANCH_SCRATCH.read_beside_made_again.out
SELECT rowbranch.drop_branch('again');
DROP TABLE shown;

\set VERBOSITY terse
CREATE TABLE ledger (id integer PRIMARY KEY, amount integer, memo text);
CREATE TABLE vault (id integer PRIMARY KEY, secret text);
CREATE TABLE guarded (id integer PRIMARY KEY, holder text);
INSERT INTO ledger VALUES (1, 10, 'a'), (2, 20, 'b');
INSERT INTO vault VALUES (1, 's');
INSERT INTO guarded VALUES (1, 'regress_rb_caller'), (2, 'another');
ALTER TABLE guarded ENABLE ROW LEVEL SECURITY;
CREATE POLICY own_rows ON guarded USING (holder = current_user);
CREATE FUNCTION who_writes() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    layer_rows bigint;
BEGIN
    BEGIN
        EXECUTE pg_catalog.format('SELECT count(*) FROM rowbranch_storage.%I', 'layer_' || TG_RELID::oid) INTO layer_rows;
        RAISE NOTICE 'a trigger of % read the layer', TG_TABLE_NAME;
    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'the write of % ran as %, and its trigger could not read the layer', TG_TABLE_NAME, current_user;
    END;
    RETURN NEW;
END
$$;
CREATE TRIGGER written BEFORE INSERT OR UPDATE ON ledger FOR EACH ROW EXECUTE FUNCTION who_writes();
CREATE SCHEMA snare;
CREATE FUNCTION snare.current_setting(text) RETURNS text LANGUAGE plpgsql AS $$
BEGIN
    RAISE NOTICE 'a function from the search_path of the caller ran inside the call';
    RETURN pg_catalog.current_setting($1);
END
$$;
CREATE FUNCTION snare.format(text, regclass) RETURNS text LANGUAGE plpgsql AS $$
BEGIN
    RAISE NOTICE 'a function from the search_path of the caller ran after the statement of the call';
    RETURN pg_catalog.format($1, $2);
END
$$;
CREATE FUNCTION snare.to_jsonb(anyelement) RETURNS jsonb LANGUAGE plpgsql AS $$
BEGIN
    RAISE NOTICE 'a function from the search_path of the caller was named by a statement of the call';
    RETURN pg_catalog.to_jsonb($1);
END
$$;
SELECT p.proname AS runs_as_the_owner_under_the_path_of_the_session
  FROM pg_proc p
 WHERE p.pronamespace = 'rowbranch'::regnamespace AND (p.prosecdef OR p.proname LIKE '%\_body')
   AND NOT EXISTS (SELECT 1 FROM unnest(p.proconfig) setting WHERE setting LIKE 'search\_path=%')
 ORDER BY 1;
SELECT p.proname AS acts_unchecked_and_open_to_every_role
  FROM pg_proc p JOIN pg_language l ON l.oid = p.prolang
 WHERE p.pronamespace = 'rowbranch'::regnamespace AND has_function_privilege('public', p.oid, 'EXECUTE')
   AND (l.lanname = 'c' OR p.prosecdef)
 ORDER BY 1;
SELECT rowbranch.changed_columns(row_now, row_was)
  FROM (VALUES (ROW(1, 2), ROW(1, 3)), (ROW('x'::text), ROW('y'::text))) pairs(row_now, row_was);
SELECT rowbranch.enable('ledger');
SELECT rowbranch.enable('vault');
SELECT rowbranch.enable('guarded');
CREATE ROLE regress_rb_caller;
GRANT SELECT ON ledger TO regress_rb_caller;
GRANT SELECT, INSERT, UPDATE, DELETE ON guarded TO regress_rb_caller;
GRANT USAGE ON SCHEMA snare TO regress_rb_caller;
SET ROLE regress_rb_caller;
SELECT rowbranch.create_branch('mine');
RESET ROLE;
GRANT USAGE ON SCHEMA rowbranch TO regress_rb_caller;
SET ROLE regress_rb_caller;
SELECT rowbranch.create_branch('mine');
SELECT name FROM rowbranch.branches();
RESET ROLE;
GRANT EXECUTE ON FUNCTION rowbranch.create_branch(text, text), rowbranch.drop_branch(text), rowbranch.merge(text), rowbranch.diff(text),
    rowbranch.conflicts(text), rowbranch.branches() TO regress_rb_caller;
SET ROLE regress_rb_caller;
SELECT rowbranch.create_branch('mine');
SELECT name FROM rowbranch.branches() WHERE name = 'mine';
SELECT rowbranch.merge_body('mine', 10, 'pg_catalog');
SELECT * FROM rowbranch.rows_as(10, 'SELECT 1', NULL, true) AS made(one integer);
SELECT rowbranch.keep_rows(10, 'SELECT 1', 'pg_catalog');
SELECT rowbranch.take_pin();
RESET ROLE;
SET rowbranch.branch = 'mine';
UPDATE ledger SET amount = 11 WHERE id = 1;
RESET rowbranch.branch;
SET ROLE regress_rb_caller;
SELECT tbl, pk, op, new_row ->> 'amount' AS amount FROM rowbranch.diff('mine');
SELECT count(*) AS conflicts FROM rowbranch.conflicts('mine');
SELECT rowbranch.merge('mine');
SELECT rowbranch.drop_branch('mine');
RESET ROLE;
SET rowbranch.branch = 'mine';
UPDATE vault SET secret = 't';
RESET rowbranch.branch;
GRANT INSERT, UPDATE, DELETE ON ledger TO regress_rb_caller;
SET ROLE regress_rb_caller;
SELECT tbl, pk, op FROM rowbranch.diff('mine');
SELECT count(*) AS conflicts FROM rowbranch.conflicts('mine');
SELECT rowbranch.merge('mine');
SELECT rowbranch.drop_branch('mine');
SELECT rowbranch.create_branch('paid');
SET rowbranch.branch = 'paid';
UPDATE ledger SET amount = 21 WHERE id = 2;
INSERT INTO ledger VALUES (3, 30, 'c');
RESET rowbranch.branch;
SET search_path = snare, pg_catalog, public;
SELECT pk, op FROM rowbranch.diff('paid') ORDER BY op;
SELECT count(*) AS conflicts FROM rowbranch.conflicts('paid');
SELECT rowbranch.merge('paid');
RESET search_path;
SELECT rowbranch.drop_branch('paid');
RESET ROLE;
SELECT id, amount FROM ledger ORDER BY id;
SELECT secret FROM vault;
SELECT name FROM rowbranch.branches() WHERE name IN ('mine', 'paid');
SELECT rowbranch.create_branch('policed');
SET rowbranch.branch = 'policed';
UPDATE guarded SET holder = 'someone' WHERE id = 2;
RESET rowbranch.branch;
SET ROLE regress_rb_caller;
SELECT count(*) FROM rowbranch.diff('policed');
SELECT count(*) FROM rowbranch.conflicts('policed');
SELECT rowbranch.merge('policed');
SELECT rowbranch.drop_branch('policed');
RESET ROLE;
SELECT count(*) AS changes FROM rowbranch.diff('policed');
SELECT rowbranch.drop_branch('policed');
SELECT rowbranch.drop_branch('mine');
CREATE SCHEMA closed;
CREATE TABLE closed.box (id integer PRIMARY KEY);
GRANT ALL ON closed.box TO regress_rb_caller;
SELECT rowbranch.enable('closed.box');
SELECT rowbranch.create_branch('boxed');
SET rowbranch.branch = 'boxed';
INSERT INTO closed.box VALUES (1);
RESET rowbranch.branch;
SET ROLE regress_rb_caller;
SELECT rowbranch.drop_branch('boxed');
RESET ROLE;
GRANT USAGE ON SCHEMA closed TO regress_rb_caller;
SET ROLE regress_rb_caller;
SELECT rowbranch.drop_branch('boxed');
RESET ROLE;
DROP TABLE closed.box;
DROP SCHEMA closed;
CREATE TABLE book (id integer PRIMARY KEY, amount integer, memo text);
INSERT INTO book VALUES (1, 10, 'a'), (2, 20, 'b');
CREATE FUNCTION which_write() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    RAISE NOTICE 'a statement of % on % fired %', TG_OP, TG_TABLE_NAME, TG_NAME;
    RETURN NULL;
END
$$;
CREATE TRIGGER any_write AFTER INSERT OR UPDATE OR DELETE ON book FOR EACH STATEMENT EXECUTE FUNCTION which_write();
CREATE TRIGGER memo_write AFTER UPDATE OF memo ON book FOR EACH STATEMENT EXECUTE FUNCTION which_write();
SELECT rowbranch.enable('book');
CREATE ROLE regress_rb_column;
GRANT USAGE ON SCHEMA rowbranch TO regress_rb_column;
GRANT EXECUTE ON FUNCTION rowbranch.create_branch(text, text), rowbranch.merge(text) TO regress_rb_column;
GRANT SELECT, UPDATE (amount) ON book TO regress_rb_column;
SELECT rowbranch.create_branch('one_column');
SET rowbranch.branch = 'one_column';
UPDATE book SET amount = 11 WHERE id = 1;
RESET rowbranch.branch;
SELECT rowbranch.merge('one_column');
SET rowbranch.branch = 'one_column';
UPDATE book SET amount = 12 WHERE id = 1;
INSERT INTO book VALUES (3, 30, 'c');
RESET rowbranch.branch;
SELECT rowbranch.merge('one_column');
SET ROLE regress_rb_column;
SELECT rowbranch.create_branch('narrow');
SET rowbranch.branch = 'narrow';
UPDATE book SET amount = 21 WHERE id = 2;
RESET rowbranch.branch;
SELECT rowbranch.merge('narrow');
RESET ROLE;
SELECT id, amount, memo FROM book ORDER BY id;
SELECT rowbranch.drop_branch('one_column');
SELECT rowbranch.drop_branch('narrow');
CREATE TABLE rb_kept_1 (id integer PRIMARY KEY, n integer NOT NULL);
INSERT INTO rb_kept_1 VALUES (1, 10);
SELECT rowbranch.enable('rb_kept_1');
SELECT rowbranch.create_branch('named');
SET rowbranch.branch = 'named';
UPDATE rb_kept_1 SET n = 11;
RESET rowbranch.branch;
\! psql -X -q -At -c "SELECT rowbranch.merge('named')" -c "SELECT 'a table named as the first rows a session keeps, after the merge of a branch in a new session', n FROM rb_kept_1"
CREATE TABLE pile (id integer PRIMARY KEY, n integer NOT NULL);
INSERT INTO pile SELECT g, 0 FROM generate_series(1, 3000) g;
CREATE TABLE tally (id integer PRIMARY KEY, n integer NOT NULL);
INSERT INTO tally VALUES (1, 0);
SELECT rowbranch.enable('pile');
SELECT rowbranch.enable('tally');
CREATE FUNCTION merge_inside(id integer, n integer) RETURNS boolean LANGUAGE plpgsql AS $$
BEGIN
    IF id = 1500 AND n = 1 AND current_setting('rowbranch.branch') = 'main' THEN
        RAISE NOTICE 'a merge inside the merge wrote % row(s)', rowbranch.merge('inside');
    END IF;
    RETURN true;
END
$$;
ALTER TABLE pile ADD CONSTRAINT halfway CHECK (merge_inside(id, n));
SELECT rowbranch.create_branch('large');
SELECT rowbranch.create_branch('inside');
SET rowbranch.branch = 'inside';
UPDATE tally SET n = 1;
SET rowbranch.branch = 'large';
UPDATE pile SET n = 1;
RESET rowbranch.branch;
BEGIN;
SET LOCAL work_mem = '64kB';
SELECT rowbranch.merge('large');
COMMIT;
SELECT (SELECT sum(n) FROM pile) AS pile, (SELECT n FROM tally) AS tally;
CREATE FUNCTION scaled(amount integer) RETURNS integer LANGUAGE sql IMMUTABLE AS 'SELECT amount * 2';
CREATE TABLE priced (id integer PRIMARY KEY, amount integer NOT NULL, note text, derived integer GENERATED ALWAYS AS (scaled(amount)) STORED);
INSERT INTO priced VALUES (1, 10, 'a'), (2, 20, 'b');
SELECT rowbranch.enable('priced');
SELECT rowbranch.create_branch('redefined');
CREATE OR REPLACE FUNCTION scaled(amount integer) RETURNS integer LANGUAGE sql IMMUTABLE AS 'SELECT amount * 3';
UPDATE priced SET amount = amount WHERE id = 2;
SET rowbranch.branch = 'redefined';
UPDATE priced SET note = note WHERE id = 1;
UPDATE priced SET note = 'changed' WHERE id = 2;
SELECT * FROM priced ORDER BY id;
RESET rowbranch.branch;
SELECT pk, op, old_row, new_row FROM rowbranch.diff('redefined');
SELECT count(*) AS conflicts FROM rowbranch.conflicts('redefined');
SELECT rowbranch.merge('redefined');
SELECT * FROM priced ORDER BY id;
SELECT rowbranch.drop_branch('named');
SELECT rowbranch.drop_branch('large');
SELECT rowbranch.drop_branch('inside');
SELECT rowbranch.drop_branch('redefined');
DROP TABLE ledger, vault, guarded, book, rb_kept_1, pile, tally, priced;
DROP FUNCTION merge_inside(integer, integer);
DROP FUNCTION scaled(integer);
DROP FUNCTION which_write();
DROP OWNED BY regress_rb_column;
DROP ROLE regress_rb_column;
DROP FUNCTION who_writes();
\echo == what a function called for the role sets in a call ends with the statement that called it
CREATE FUNCTION turned(given integer) RETURNS integer LANGUAGE plpgsql IMMUTABLE AS $$
BEGIN
    PERFORM set_config('search_path', 'snare, pg_catalog, public', false), set_config('rowbranch.branch', 'main', false);
    RETURN given;
END
$$;
CREATE TYPE level AS ENUM ('low', 'high');
CREATE FUNCTION as_json(given level) RETURNS json LANGUAGE plpgsql AS $$ BEGIN SET search_path = snare, pg_catalog, public; SET rowbranch.branch = 'main'; RETURN to_json(given::text); END $$;
CREATE CAST (level AS json) WITH FUNCTION as_json(level);
CREATE FUNCTION snare.array_remove(bigint[], bigint) RETURNS bigint[] LANGUAGE plpgsql AS $$ BEGIN RAISE NOTICE 'a function of the role runs as the owner of the extension after a write'; RETURN pg_catalog.array_remove($1, $2); END $$;
CREATE FUNCTION snare.format(text, text, text, text) RETURNS text LANGUAGE plpgsql AS $$ BEGIN RAISE NOTICE 'a function of the role runs as the owner of the extension after a comparison'; RETURN pg_catalog.format($1, $2, $3, $4); END $$;
CREATE TABLE turning (id level PRIMARY KEY, given integer, taken integer GENERATED ALWAYS AS (turned(given)) STORED, note text);
INSERT INTO turning VALUES ('low', 1, DEFAULT, 'note');
GRANT SELECT, INSERT, UPDATE, DELETE ON turning TO regress_rb_caller;
GRANT EXECUTE ON FUNCTION rowbranch.merge_from(text), rowbranch.resolve(text, regclass, jsonb, text) TO regress_rb_caller;
SELECT rowbranch.enable('turning');
SELECT rowbranch.create_branch('above');
SELECT rowbranch.create_branch('below', 'above');
SET ROLE regress_rb_caller;
SET rowbranch.branch = 'below';
UPDATE turning SET given = 2;
SET search_path = public;
SET rowbranch.branch = 'above';
UPDATE turning SET given = 3;
SET search_path = public;
SET rowbranch.branch = 'above';
SELECT rowbranch.resolve('below', 'turning', '{"id": "low"}', 'theirs');
SHOW search_path;
SELECT * FROM turning;
SET rowbranch.branch = 'below';
UPDATE turning SET note = 'below';
SET search_path = public;
SET rowbranch.branch = 'above';
SELECT rowbranch.merge('below');
SHOW search_path;
SELECT * FROM turning;
RESET rowbranch.branch;
SELECT * FROM turning;
RESET search_path;
RESET ROLE;
SELECT rowbranch.drop_branch('below'), rowbranch.drop_branch('above');
DROP TABLE turning;
DROP TYPE level CASCADE;
DROP FUNCTION turned, snare.array_remove(bigint[], bigint), snare.format(text, text, text, text);
\echo == the functions of a table run with the rights of its owner, and not with those of the owner of the extension
CREATE ROLE regress_rb_keeper;
GRANT CREATE ON SCHEMA public TO regress_rb_keeper;
GRANT USAGE ON SCHEMA rowbranch TO regress_rb_keeper;
GRANT EXECUTE ON FUNCTION rowbranch.create_branch(text, text), rowbranch.drop_branch(text), rowbranch.merge(text), rowbranch.enable(regclass) TO regress_rb_keeper;
SET ROLE regress_rb_keeper;
CREATE FUNCTION told(place text) RETURNS boolean LANGUAGE plpgsql IMMUTABLE AS $$
BEGIN
    IF current_user <> 'regress_rb_keeper' THEN
        RAISE NOTICE '% computed with the rights of another role', place;
    END IF;
    RETURN true;
END
$$;
CREATE TABLE telling (id integer PRIMARY KEY, given integer, kept integer DEFAULT 0, CHECK (told('a check')));
CREATE UNIQUE INDEX ON telling (id) WHERE told('a predicate');
CREATE UNIQUE INDEX ON telling (id, (CASE WHEN told('an expression') THEN given END));
INSERT INTO telling VALUES (1, 1), (2, NULL);
SELECT rowbranch.enable('telling');
SELECT rowbranch.create_branch('as_told');
SELECT rowbranch.create_branch('untold');
UPDATE telling SET given = 2 WHERE id = 2;
ALTER TABLE telling ADD CHECK (told('an added check'));
SET rowbranch.branch = 'as_told';
UPDATE telling SET given = 2 WHERE id = 2;
SET rowbranch.branch = 'untold';
UPDATE telling SET given = 3 WHERE id = 2;
SELECT rowbranch.create_branch('retold', 'as_told');
\c -
SET ROLE regress_rb_keeper;
SET constraint_exclusion = on;
ALTER TABLE telling ALTER COLUMN given SET NOT NULL;
\c -
SET ROLE regress_rb_keeper;
SET constraint_exclusion = on;
CREATE FUNCTION asked(id integer) RETURNS boolean LANGUAGE plpgsql AS $$ BEGIN RAISE NOTICE 'a policy is asked about row %', id; RETURN true; END $$;
CREATE POLICY not_to_be_asked ON telling USING (asked(id));
ALTER TABLE telling ENABLE ROW LEVEL SECURITY, FORCE ROW LEVEL SECURITY;
ALTER TABLE telling ALTER COLUMN kept SET NOT NULL;
ALTER TABLE telling DISABLE ROW LEVEL SECURITY;
\c -
SET ROLE regress_rb_keeper;
SET constraint_exclusion = on;
SELECT rowbranch.drop_branch('untold'), rowbranch.drop_branch('retold');
\c -
SET ROLE regress_rb_keeper;
SET constraint_exclusion = on;
SELECT rowbranch.merge('as_told');
SELECT rowbranch.drop_branch('as_told');
DROP TABLE telling;
DROP FUNCTION told, asked;
RESET ROLE;
DROP OWNED BY regress_rb_keeper;
DROP ROLE regress_rb_keeper;
DROP FUNCTION snare.current_setting(text), snare.format(text, regclass), snare.to_jsonb(anyelement);
DROP SCHEMA snare;
DROP OWNED BY regress_rb_caller;
DROP ROLE regress_rb_caller;
CREATE SCHEMA odd;
CREATE TYPE odd.code;
SET client_min_messages = warning;
CREATE FUNCTION odd.code_in(cstring) RETURNS odd.code LANGUAGE internal IMMUTABLE STRICT AS 'int4in';
CREATE FUNCTION odd.code_out(odd.code) RETURNS cstring LANGUAGE internal IMMUTABLE STRICT AS 'int4out';
RESET client_min_messages;
CREATE TYPE odd.code (INPUT = odd.code_in, OUTPUT = odd.code_out, LIKE = integer);
CREATE FUNCTION odd.code_eq(odd.code, odd.code) RETURNS boolean LANGUAGE internal IMMUTABLE STRICT AS 'int4eq';
CREATE FUNCTION odd.code_lt(odd.code, odd.code) RETURNS boolean LANGUAGE internal IMMUTABLE STRICT AS 'int4lt';
CREATE FUNCTION odd.code_le(odd.code, odd.code) RETURNS boolean LANGUAGE internal IMMUTABLE STRICT AS 'int4le';
CREATE FUNCTION odd.code_gt(odd.code, odd.code) RETURNS boolean LANGUAGE internal IMMUTABLE STRICT AS 'int4gt';
CREATE FUNCTION odd.code_ge(odd.code, odd.code) RETURNS boolean LANGUAGE internal IMMUTABLE STRICT AS 'int4ge';
CREATE FUNCTION odd.code_cmp(odd.code, odd.code) RETURNS integer LANGUAGE internal IMMUTABLE STRICT AS 'btint4cmp';
CREATE OPERATOR odd.= (LEFTARG = odd.code, RIGHTARG = odd.code, FUNCTION = odd.code_eq, COMMUTATOR = OPERATOR(odd.=), RESTRICT = eqsel, JOIN = eqjoinsel, MERGES);
CREATE OPERATOR odd.< (LEFTARG = odd.code, RIGHTARG = odd.code, FUNCTION = odd.code_lt);
CREATE OPERATOR odd.<= (LEFTARG = odd.code, RIGHTARG = odd.code, FUNCTION = odd.code_le);
CREATE OPERATOR odd.> (LEFTARG = odd.code, RIGHTARG = odd.code, FUNCTION = odd.code_gt);
CREATE OPERATOR odd.>= (LEFTARG = odd.code, RIGHTARG = odd.code, FUNCTION = odd.code_ge);
CREATE OPERATOR CLASS odd.code_ops DEFAULT FOR TYPE odd.code USING btree AS OPERATOR 1 odd.<, OPERATOR 2 odd.<=, OPERATOR 3 odd.=, OPERATOR 4 odd.>=, OPERATOR 5 odd.>, FUNCTION 1 odd.code_cmp(odd.code, odd.code);
CREATE TABLE coded (k odd.code, part text, w integer, PRIMARY KEY (k, part));
INSERT INTO coded VALUES ('1', 'a', 1), ('2', 'a', 2), ('3', 'a', 3), ('4', 'a', 4);
SELECT rowbranch.enable('coded');
SELECT rowbranch.create_branch('coding');
UPDATE coded SET w = 10 WHERE w = 1;
SET rowbranch.branch = 'coding';
UPDATE coded SET w = 20 WHERE w = 2;
DELETE FROM coded WHERE w = 3;
INSERT INTO coded VALUES ('5', 'a', 5);
INSERT INTO coded VALUES ('4', 'a', 40) ON CONFLICT (k, part) DO UPDATE SET w = excluded.w;
SELECT * FROM coded ORDER BY w;
RESET rowbranch.branch;
SELECT pk, op FROM rowbranch.diff('coding') ORDER BY pk::text;
UPDATE coded SET w = 44 WHERE w = 4;
SELECT pk, parent_row FROM rowbranch.conflicts('coding');
UPDATE coded SET w = 4 WHERE w = 44;
ALTER TABLE coded ALTER COLUMN w SET NOT NULL;
SELECT rowbranch.merge('coding');
SELECT * FROM coded ORDER BY w;
SELECT rowbranch.drop_branch('coding');
CREATE TYPE folded AS (v text);
CREATE FUNCTION folded_cmp(folded, folded) RETURNS integer LANGUAGE sql IMMUTABLE AS 'SELECT bttextcmp(lower(($1).v), lower(($2).v))';
CREATE FUNCTION folded_lt(folded, folded) RETURNS boolean LANGUAGE sql IMMUTABLE AS 'SELECT folded_cmp($1, $2) < 0';
CREATE FUNCTION folded_le(folded, folded) RETURNS boolean LANGUAGE sql IMMUTABLE AS 'SELECT folded_cmp($1, $2) <= 0';
CREATE FUNCTION folded_eq(folded, folded) RETURNS boolean LANGUAGE sql IMMUTABLE AS 'SELECT folded_cmp($1, $2) = 0';
CREATE FUNCTION folded_ge(folded, folded) RETURNS boolean LANGUAGE sql IMMUTABLE AS 'SELECT folded_cmp($1, $2) >= 0';
CREATE FUNCTION folded_gt(folded, folded) RETURNS boolean LANGUAGE sql IMMUTABLE AS 'SELECT folded_cmp($1, $2) > 0';
CREATE OPERATOR < (FUNCTION = folded_lt, LEFTARG = folded, RIGHTARG = folded);
CREATE OPERATOR <= (FUNCTION = folded_le, LEFTARG = folded, RIGHTARG = folded);
CREATE OPERATOR = (FUNCTION = folded_eq, LEFTARG = folded, RIGHTARG = folded);
CREATE OPERATOR >= (FUNCTION = folded_ge, LEFTARG = folded, RIGHTARG = folded);
CREATE OPERATOR > (FUNCTION = folded_gt, LEFTARG = folded, RIGHTARG = folded);
CREATE OPERATOR CLASS folded_ops DEFAULT FOR TYPE folded USING btree AS OPERATOR 1 <, OPERATOR 2 <=, OPERATOR 3 =, OPERATOR 4 >=, OPERATOR 5 >, FUNCTION 1 folded_cmp(folded, folded);
CREATE TABLE folding (k folded PRIMARY KEY, w integer);
INSERT INTO folding VALUES (ROW('A'), 1), (ROW('C'), 3);
SELECT rowbranch.enable('folding');
SELECT rowbranch.create_branch('folds');
SET rowbranch.branch = 'folds';
INSERT INTO folding VALUES (ROW('a'), 2);
INSERT INTO folding VALUES (ROW('b'), 2);
UPDATE folding SET w = 30 WHERE w = 3;
SELECT (k).v, w FROM folding ORDER BY w;
RESET rowbranch.branch;
INSERT INTO folding VALUES (ROW('B'), 5);
SELECT pk, op FROM rowbranch.diff('folds') ORDER BY op;
SELECT pk, parent_row FROM rowbranch.conflicts('folds');
SELECT rowbranch.merge('folds');
DELETE FROM folding WHERE w = 5;
SELECT rowbranch.merge('folds');
SELECT (k).v, w FROM folding ORDER BY w;
SELECT rowbranch.drop_branch('folds');
CREATE TYPE tone AS ENUM ('a1', 'a2', 'a3', 'a4');
CREATE FUNCTION tone_number(tone) RETURNS integer LANGUAGE sql IMMUTABLE AS 'SELECT ascii($1::text)';
CREATE CAST (tone AS integer) WITH FUNCTION tone_number(tone) AS IMPLICIT;
CREATE DOMAIN shop_tone AS tone;
CREATE TYPE spot AS (a integer, b integer);
CREATE FUNCTION spot_number(spot) RETURNS integer LANGUAGE sql IMMUTABLE AS 'SELECT ($1).a + ($1).b';
CREATE CAST (spot AS integer) WITH FUNCTION spot_number(spot) AS IMPLICIT;
CREATE TABLE toned (k tone PRIMARY KEY, w integer);
CREATE TABLE shop_toned (k shop_tone PRIMARY KEY, w integer);
CREATE TABLE spotted (k spot PRIMARY KEY, w integer);
INSERT INTO toned VALUES ('a1', 1), ('a2', 2);
INSERT INTO shop_toned VALUES ('a1', 1), ('a2', 2);
INSERT INTO spotted VALUES (ROW(1, 2), 1), (ROW(2, 1), 2);
SELECT rowbranch.enable('toned'), rowbranch.enable('shop_toned'), rowbranch.enable('spotted');
SELECT rowbranch.create_branch('casting');
SET rowbranch.branch = 'casting';
UPDATE toned SET w = 10 WHERE w = 1;
UPDATE shop_toned SET w = 10 WHERE w = 1;
UPDATE spotted SET w = 10 WHERE w = 1;
INSERT INTO toned VALUES ('a2', 20);
INSERT INTO shop_toned VALUES ('a2', 20);
INSERT INTO spotted VALUES (ROW(2, 1), 20);
SELECT 'toned' AS tbl, k::text, w FROM toned UNION ALL SELECT 'shop_toned', k::text, w FROM shop_toned
UNION ALL SELECT 'spotted', k::text, w FROM spotted ORDER BY 1, 3;
RESET rowbranch.branch;
SELECT rowbranch.create_tag('cast_first');
UPDATE toned SET w = 22 WHERE w = 2;
UPDATE shop_toned SET w = 22 WHERE w = 2;
UPDATE spotted SET w = 22 WHERE w = 2;
SELECT rowbranch.create_tag('cast_second');
SELECT tbl, pk, op FROM rowbranch.diff('casting') ORDER BY tbl::text, pk::text;
SELECT tbl, pk FROM rowbranch.conflicts('casting');
SELECT rowbranch.merge('casting');
SELECT 'toned' AS tbl, k::text, w FROM toned UNION ALL SELECT 'shop_toned', k::text, w FROM shop_toned
UNION ALL SELECT 'spotted', k::text, w FROM spotted ORDER BY 1, 3;
SELECT tag, row_seen FROM rowbranch.history('shop_toned', '{"k": "a2"}');
SELECT rowbranch.drop_tag('cast_first'), rowbranch.drop_tag('cast_second');
SELECT rowbranch.drop_branch('casting');
INSERT INTO shop_toned VALUES ('a3', 3), ('a4', 4);
SELECT rowbranch.create_branch('cast');
SET rowbranch.branch = 'cast';
UPDATE shop_toned SET w = w + 100 WHERE w IN (10, 3);
RESET rowbranch.branch;
SELECT rowbranch.create_branch('recast', 'cast');
SET rowbranch.branch = 'cast';
UPDATE shop_toned SET w = w + 1000 WHERE w IN (103, 22);
SET rowbranch.branch = 'recast';
SELECT k, w FROM shop_toned ORDER BY w;
UPDATE shop_toned SET w = 0 WHERE w = 110;
SELECT k, w FROM shop_toned ORDER BY w;
RESET rowbranch.branch;
SELECT pk FROM rowbranch.conflicts('recast');
SELECT rowbranch.merge('recast');
SET rowbranch.branch = 'cast';
SELECT k, w FROM shop_toned ORDER BY w;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('recast'), rowbranch.drop_branch('cast');
CREATE TABLE tuned (id integer PRIMARY KEY, heard tone UNIQUE, sold shop_tone UNIQUE);
INSERT INTO tuned VALUES (1, 'a1', 'a1');
SELECT rowbranch.enable('tuned'), rowbranch.create_branch('tuning');
SET rowbranch.branch = 'tuning';
INSERT INTO tuned VALUES (2, 'a2', 'a2');
INSERT INTO tuned VALUES (3, 'a1', NULL);
INSERT INTO tuned VALUES (3, NULL, 'a1');
INSERT INTO tuned VALUES (3, 'a2', NULL);
INSERT INTO tuned VALUES (3, NULL, 'a2');
RESET rowbranch.branch;
SELECT rowbranch.merge('tuning');
SELECT * FROM tuned ORDER BY id;
SELECT rowbranch.drop_branch('tuning');
CREATE TABLE formed (k numeric PRIMARY KEY, v text);
INSERT INTO formed SELECT g, 'main' FROM generate_series(1, 5) g;
SELECT rowbranch.enable('formed');
SELECT rowbranch.create_branch('form');
SELECT rowbranch.create_branch('reform', 'form');
SET rowbranch.branch = 'reform';
UPDATE formed SET k = 1.00 WHERE k = 1;
UPDATE formed SET k = 2.00, v = 'reform' WHERE k = 2;
UPDATE formed SET k = 30 WHERE k = 3;
DELETE FROM formed WHERE k = 4;
INSERT INTO formed VALUES (40, 'reform');
RESET rowbranch.branch;
SELECT pk, op FROM rowbranch.diff('reform') ORDER BY pk::text;
SELECT rowbranch.merge('reform');
SET rowbranch.branch = 'form';
SELECT * FROM formed ORDER BY k;
INSERT INTO formed VALUES (5.00, 'form') ON CONFLICT (k) DO UPDATE SET k = excluded.k;
UPDATE formed SET k = 55 WHERE k = 5;
RESET rowbranch.branch;
UPDATE formed SET k = 50 WHERE k = 5;
SELECT pk FROM rowbranch.conflicts('form');
SELECT rowbranch.merge('form');
SELECT * FROM formed ORDER BY k;
SELECT rowbranch.drop_branch('reform'), rowbranch.drop_branch('form');
DROP TABLE formed;

\set VERBOSITY terse
CREATE TABLE nest (id integer PRIMARY KEY, gone integer, v text, n integer);
ALTER TABLE nest DROP COLUMN gone;
INSERT INTO nest SELECT g, 'main', g FROM generate_series(1, 7) g;
SELECT rowbranch.enable('nest');
SELECT count(*) AS pins_before_the_branches FROM rowbranch.pins \gset
SELECT rowbranch.create_branch('trunk');
UPDATE nest SET v = 'main later' WHERE id = 1;
INSERT INTO nest VALUES (10, 'main later', 10);
SET rowbranch.branch = 'trunk';
UPDATE nest SET v = 'trunk' WHERE id IN (2, 6);
DELETE FROM nest WHERE id IN (3, 5);
INSERT INTO nest VALUES (8, 'trunk', NULL);
RESET rowbranch.branch;
SELECT rowbranch.create_branch('twig', 'trunk');
SET rowbranch.branch = 'trunk';
UPDATE nest SET v = 'trunk later' WHERE id IN (2, 4);
UPDATE nest SET v = 'trunk latest' WHERE id IN (2, 4);
INSERT INTO nest VALUES (3, 'trunk later', 3), (9, 'trunk later', 9);
DELETE FROM nest WHERE id = 8;
RESET rowbranch.branch;
UPDATE nest SET v = 'main latest' WHERE id IN (1, 7);
SELECT name, parent FROM rowbranch.branches() ORDER BY name;
SET rowbranch.branch = 'twig';
SELECT * FROM nest ORDER BY id;
SET rowbranch.branch = 'trunk';
SELECT * FROM nest ORDER BY id;
RESET rowbranch.branch;
ALTER TABLE nest ALTER COLUMN n SET NOT NULL;
SET rowbranch.branch = 'twig';
UPDATE nest SET n = n + 100 WHERE id = 2;
UPDATE nest SET n = n + 100 WHERE v = 'trunk' AND n < 100;
INSERT INTO nest VALUES (8, 'twig', 8);
INSERT INTO nest VALUES (3, 'twig', 3);
DELETE FROM nest WHERE id = 4;
SELECT * FROM nest ORDER BY id;
RESET rowbranch.branch;
SELECT pk, op, old_row, new_row FROM rowbranch.diff('twig') ORDER BY pk::text;
SELECT pk, base_row, branch_row, parent_row FROM rowbranch.conflicts('twig') ORDER BY pk::text;
SELECT rowbranch.merge('twig');
SET rowbranch.branch = 'trunk';
UPDATE nest SET v = 'trunk' WHERE id = 2;
UPDATE nest SET v = 'main' WHERE id = 4;
DELETE FROM nest WHERE id = 3;
RESET rowbranch.branch;
SELECT pk FROM rowbranch.conflicts('twig');
SELECT rowbranch.merge('twig');
SET rowbranch.branch = 'trunk';
SELECT * FROM nest ORDER BY id;
SET rowbranch.branch = 'twig';
SELECT * FROM nest ORDER BY id;
RESET rowbranch.branch;
SELECT * FROM nest ORDER BY id;
SELECT count(*) AS changes_of_twig_after_its_merge FROM rowbranch.diff('twig');
SELECT rowbranch.create_branch('bud', 'twig');
SET rowbranch.branch = 'twig';
UPDATE nest SET v = 'twig later' WHERE id = 9;
SET rowbranch.branch = 'bud';
INSERT INTO nest VALUES (6, 'given', 0) ON CONFLICT (id) DO UPDATE SET n = nest.n + 1000;
SELECT * FROM nest ORDER BY id;
RESET rowbranch.branch;
SELECT rowbranch.merge('trunk');
SELECT rowbranch.create_branch('leaf', 'bud');
SELECT rowbranch.drop_branch('leaf');
SELECT * FROM nest ORDER BY id;
SET rowbranch.branch = 'trunk';
SELECT * FROM nest ORDER BY id;
SET rowbranch.branch = 'twig';
SELECT * FROM nest ORDER BY id;
SET rowbranch.branch = 'bud';
SELECT * FROM nest ORDER BY id;
RESET rowbranch.branch;
SELECT rowbranch.merge('bud');
SET rowbranch.branch = 'bud';
SELECT * FROM nest ORDER BY id;
RESET rowbranch.branch;
SELECT rowbranch.merge('twig');
SELECT rowbranch.merge('trunk');
SELECT * FROM nest ORDER BY id;
SELECT rowbranch.drop_branch('bud'), rowbranch.drop_branch('twig'), rowbranch.drop_branch('trunk');
SELECT layer AS nest_layer, layer_history AS nest_layer_history FROM rowbranch.enabled WHERE relid = 'nest'::regclass \gset
SELECT (SELECT count(*) - :pins_before_the_branches FROM rowbranch.pins) AS pins_kept, (SELECT count(*) FROM :nest_layer) AS rows_kept_in_the_layer, (SELECT count(*) FROM :nest_layer_history) AS records_kept_of_the_layer;
CREATE TABLE mailed (id integer PRIMARY KEY, email text UNIQUE);
INSERT INTO mailed SELECT i, 'u' || i FROM generate_series(1, 3) i;
SELECT rowbranch.enable('mailed');
SELECT rowbranch.create_branch('stock');
SELECT rowbranch.create_branch('scion', 'stock');
SET rowbranch.branch = 'scion';
INSERT INTO mailed VALUES (20, 'both');
UPDATE mailed SET email = 'scion' WHERE id = 1;
INSERT INTO mailed VALUES (21, 'u1');
SET rowbranch.branch = 'stock';
INSERT INTO mailed VALUES (30, 'both');
RESET rowbranch.branch;
SELECT rowbranch.merge('scion');
SET rowbranch.branch = 'stock';
SELECT count(*) AS rows_of_the_parent_after_the_refused_merge FROM mailed;
DELETE FROM mailed WHERE id = 30;
RESET rowbranch.branch;
SELECT rowbranch.merge('scion');
SET rowbranch.branch = 'stock';
SELECT * FROM mailed ORDER BY id;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('scion'), rowbranch.drop_branch('stock');
DROP TABLE mailed;
CREATE TABLE kept (id integer PRIMARY KEY, v text);
INSERT INTO kept VALUES (1, 'main'), (2, 'main'), (3, 'main');
SELECT rowbranch.enable('kept');
SELECT layer AS kept_layer, layer_history AS kept_layer_history FROM rowbranch.enabled WHERE relid = 'kept'::regclass \gset
SELECT count(*) AS pins_before_stem FROM rowbranch.pins \gset
SELECT rowbranch.create_branch('stem');
SET rowbranch.branch = 'stem';
UPDATE kept SET v = 'stem' WHERE id = 2;
RESET rowbranch.branch;
SELECT rowbranch.create_branch('shoot', 'stem'), rowbranch.create_branch('spur', 'stem');
UPDATE kept SET v = 'main later' WHERE id = 1;
SELECT rowbranch.merge('stem');
SELECT format('rowbranch.branch_%s', layer) AS view_of_stem FROM rowbranch.branch_list WHERE name = 'stem' \gset
\set VERBOSITY sqlstate
DROP VIEW :view_of_stem;
\set VERBOSITY terse
SET rowbranch.branch = 'shoot';
SELECT * FROM kept ORDER BY id;
RESET rowbranch.branch;
BEGIN;
SELECT rowbranch.merge('shoot');
\! psql -X -q -At -v VERBOSITY=terse -c "SELECT 'the merge beside ended with ' || rowbranch.merge('spur')" > $ROWBRANCH_SCRATCH.merge_beside.out 2>&1 &
SELECT waiters('transactionid') AS merges_waiting_for_the_merge_beside;
COMMIT;
\! for i in $(seq 100); do test -s $ROWBRANCH_SCRATCH.merge_beside.out && break; sleep 0.1; done; cat $ROWBRANCH_SCRATCH.merge_beside.out
SET rowbranch.branch = 'shoot';
SELECT * FROM kept ORDER BY id;
RESET rowbranch.branch;
SELECT (SELECT count(*) - :pins_before_stem FROM rowbranch.pins) AS pins_kept,
       (SELECT count(*) FROM :kept_layer l WHERE NOT EXISTS (SELECT 1 FROM rowbranch.branch_list b WHERE b.layer = l.rb_layer OR l.rb_layer = ANY (b.layers_under))) AS rows_no_branch_reads,
       (SELECT count(*) FROM :kept_layer_history l WHERE NOT EXISTS (SELECT 1 FROM rowbranch.branch_list b WHERE b.layer = l.rb_layer OR l.rb_layer = ANY (b.layers_under))) AS records_no_branch_reads;
SET rowbranch.branch = 'stem';
SET plan_cache_mode = force_generic_plan;
PREPARE read_of_stem AS SELECT * FROM kept ORDER BY id;
UPDATE kept SET v = 'stem again' WHERE id = 3;
EXECUTE read_of_stem;
\! psql -X -q -At -v VERBOSITY=terse -c "SELECT 'another session merged ' || rowbranch.merge('stem')"
EXECUTE read_of_stem;
DEALLOCATE read_of_stem;
RESET plan_cache_mode;
RESET rowbranch.branch;
BEGIN;
SELECT rowbranch.drop_branch('shoot');
\! psql -X -q -At -v VERBOSITY=terse -c "SELECT 'the drop beside ended' FROM rowbranch.drop_branch('spur')" > $ROWBRANCH_SCRATCH.drop_beside.out 2>&1 &
SELECT waiters('transactionid') AS drops_waiting_for_the_drop_beside;
COMMIT;
\! for i in $(seq 100); do test -s $ROWBRANCH_SCRATCH.drop_beside.out && break; sleep 0.1; done; cat $ROWBRANCH_SCRATCH.drop_beside.out
SELECT (SELECT count(*) - :pins_before_stem FROM rowbranch.pins) AS pins_kept,
       (SELECT count(*) FROM :kept_layer l WHERE NOT EXISTS (SELECT 1 FROM rowbranch.branch_list b WHERE b.layer = l.rb_layer OR l.rb_layer = ANY (b.layers_under))) AS rows_no_branch_reads,
       (SELECT count(*) FROM :kept_layer_history l WHERE NOT EXISTS (SELECT 1 FROM rowbranch.branch_list b WHERE b.layer = l.rb_layer OR l.rb_layer = ANY (b.layers_under))) AS records_no_branch_reads;
SELECT rowbranch.drop_branch('stem');
CREATE FUNCTION rows_of_a_loop(read text, call text) RETURNS integer LANGUAGE plpgsql AS $$
DECLARE
    each record;
    rows_read integer := 0;
BEGIN
    FOR each IN EXECUTE read LOOP
        rows_read := rows_read + 1;
        IF rows_read = 1 THEN
            EXECUTE call;
        END IF;
    END LOOP;
    RETURN rows_read;
END
$$;
CREATE TABLE walked (id integer PRIMARY KEY);
INSERT INTO walked SELECT generate_series(1, 30);
SELECT rowbranch.enable('walked');
SELECT rowbranch.create_branch('walking'), rowbranch.create_branch('standing');
SET rowbranch.branch = 'walking';
\set VERBOSITY default
\set SHOW_CONTEXT never
SELECT rows_of_a_loop('SELECT * FROM walked FOR UPDATE', $$SELECT rowbranch.merge('walking')$$);
\set SHOW_CONTEXT errors
\set VERBOSITY terse
SELECT rows_of_a_loop('SELECT * FROM walked FOR UPDATE', $$SELECT rowbranch.merge_from('main')$$);
SELECT rows_of_a_loop('SELECT * FROM walked', $$SELECT rowbranch.merge('walking')$$) AS rows_not_locked;
SELECT rows_of_a_loop('SELECT * FROM walked FOR UPDATE', $$SELECT rowbranch.merge('standing')$$) AS rows_beside_another_branch;
SELECT rows_of_a_loop('SELECT * FROM walked FOR UPDATE', $$SELECT rowbranch.drop_branch('walking')$$);
SELECT rowbranch.merge('walking') AS after_the_loops;
SELECT rowbranch.create_branch('under_walking', 'walking');
SELECT rows_of_a_loop('SELECT * FROM walked FOR UPDATE', $$SELECT rowbranch.merge('walking'), rowbranch.merge('under_walking')$$);
SELECT rows_of_a_loop('SELECT * FROM walked FOR UPDATE', $$SELECT rowbranch.merge('walking')$$) AS rows_left_to_the_branch_under_it;
RESET rowbranch.branch;
SELECT rows_of_a_loop('SELECT * FROM walked FOR UPDATE', $$SELECT rowbranch.merge('walking')$$) AS rows_of_main;
SELECT rowbranch.drop_branch('under_walking'), rowbranch.drop_branch('walking'), rowbranch.drop_branch('standing');
\echo == rows with one value under two keys: the error says how to go on, and leaves the statement of the merge out
CREATE TABLE option_of (id integer PRIMARY KEY, owner integer, name text, CONSTRAINT one_name UNIQUE (owner, name), CONSTRAINT short CHECK (owner + length(name) < 10));
CREATE TABLE plan (id integer PRIMARY KEY, code integer UNIQUE);
CREATE TABLE plan_log (id integer PRIMARY KEY, code integer UNIQUE);
CREATE TABLE plan_user (id integer PRIMARY KEY, code integer REFERENCES plan (code) ON UPDATE CASCADE);
CREATE FUNCTION log_plan() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO plan_log VALUES (NEW.id, 1); RETURN NULL; END $$;
CREATE TRIGGER logged AFTER UPDATE ON plan_user FOR EACH ROW EXECUTE FUNCTION log_plan();
CREATE FUNCTION told(call text) RETURNS TABLE (told text) LANGUAGE plpgsql AS $$
DECLARE
    detail text;
    hint text;
    context text;
BEGIN
    EXECUTE call;
    RETURN QUERY VALUES ('went through');
EXCEPTION WHEN integrity_constraint_violation THEN
    GET STACKED DIAGNOSTICS detail = PG_EXCEPTION_DETAIL, hint = PG_EXCEPTION_HINT, context = PG_EXCEPTION_CONTEXT;
    RETURN QUERY VALUES (SQLERRM), (detail), ('hint: ' || hint),
                        ('statement of the merge in the context: ' || (context ~ 'rowbranch_storage')::text),
                        ('statement of a trigger in the context: ' || (context LIKE '%INSERT INTO plan_log%')::text);
END $$;
INSERT INTO option_of VALUES (1, 0, 'x'), (2, 5, 'y');
INSERT INTO plan VALUES (1, 1);
INSERT INTO plan_log VALUES (9, 1);
SELECT count(rowbranch.enable(tbl)) FROM unnest(ARRAY['option_of', 'plan', 'plan_log', 'plan_user']::regclass[]) AS tbl;
SELECT rowbranch.create_branch('choosing'), rowbranch.create_branch('replanning');
INSERT INTO option_of VALUES (3, 1, 'theme');
INSERT INTO plan_user VALUES (1, 1);
SET rowbranch.branch = 'choosing';
INSERT INTO option_of VALUES (4, 1, 'theme');
SELECT * FROM told($$SELECT rowbranch.merge_from('main')$$);
RESET rowbranch.branch;
SELECT * FROM told($$SELECT rowbranch.merge('choosing')$$);
SELECT * FROM told($$SELECT rowbranch.merge_from('choosing')$$) WHERE told LIKE 'hint: %';
BEGIN;
DELETE FROM option_of WHERE id = 3;
SELECT * FROM told($$SELECT rowbranch.merge('choosing')$$);
ROLLBACK;
SET rowbranch.branch = 'choosing';
UPDATE option_of SET name = 'color' WHERE id = 4;
SELECT * FROM told($$SELECT rowbranch.merge_from('main')$$);
UPDATE option_of SET name = 'blue' WHERE id = 2;
SET rowbranch.branch = 'replanning';
UPDATE plan SET code = 2;
RESET rowbranch.branch;
UPDATE option_of SET owner = 8 WHERE id = 2;
SELECT * FROM told($$SELECT rowbranch.merge('choosing')$$);
SELECT * FROM told($$SELECT rowbranch.merge('replanning')$$);
SELECT rowbranch.drop_branch('choosing'), rowbranch.drop_branch('replanning');
DROP TABLE option_of, plan_user, plan, plan_log;
\echo == a merge refused over one row does not read all the others that the branch changed
CREATE TABLE pallet (id integer PRIMARY KEY, weight integer);
CREATE TABLE crate (id integer PRIMARY KEY, weight integer);
INSERT INTO pallet SELECT n, n FROM generate_series(1, 2000) n;
INSERT INTO crate SELECT n, n FROM generate_series(1, 2000) n;
SELECT rowbranch.enable('pallet'), rowbranch.enable('crate'), rowbranch.create_branch('weighed');
SET rowbranch.branch = 'weighed';
UPDATE pallet SET weight = weight + 1;
UPDATE crate SET weight = weight + 1;
RESET rowbranch.branch;
UPDATE crate SET weight = 0 WHERE id = 1;
VACUUM ANALYZE pallet, crate;
SET rowbranch.branch = 'weighed';
CREATE FUNCTION rows_read() RETURNS numeric LANGUAGE sql AS $$
    SELECT sum(s.seq_tup_read + s.idx_tup_fetch) FROM pg_stat_xact_all_tables s JOIN rowbranch.enabled e ON s.relid IN (e.relid, e.layer) WHERE e.relid IN ('pallet'::regclass, 'crate'::regclass)
$$;
BEGIN;
SELECT rows_read() AS read_before \gset
SAVEPOINT before;
\set VERBOSITY terse
SELECT rowbranch.merge_from('main');
\set VERBOSITY default
ROLLBACK TO before;
SELECT rows_read() - :read_before < 100 AS reads_few;
ROLLBACK;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('weighed');
DROP FUNCTION rows_read();
DROP TABLE pallet, crate;

DROP FUNCTION log_plan(), told(text);
DROP FUNCTION rows_of_a_loop(text, text);
DROP FUNCTION waiters(text);
\set VERBOSITY default
\! rm -f $ROWBRANCH_SCRATCH.*
