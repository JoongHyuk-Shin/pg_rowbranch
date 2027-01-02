\set VERBOSITY terse
\setenv PGDATABASE :DBNAME
\setenv PGOPTIONS '-c lock_timeout=20s'
SELECT '/tmp/rowbranch_beside_ddl_' || pg_backend_pid() AS scratch \gset
\setenv ROWBRANCH_SCRATCH :scratch
\setenv ASIDE 'answer=$ROWBRANCH_SCRATCH.$1; shift; psql -X -q -At -v VERBOSITY=terse "$@" > $answer.part 2>&1; mv $answer.part $answer'
\setenv ANSWERS 'for call in "$@"; do for i in $(seq 200); do test -e $ROWBRANCH_SCRATCH.$call && break; sleep 0.1; done; echo "$call:"; cat $ROWBRANCH_SCRATCH.$call; rm -f $ROWBRANCH_SCRATCH.$call; done'
SET client_min_messages = warning;
CREATE EXTENSION IF NOT EXISTS pg_rowbranch;
RESET client_min_messages;
CREATE FUNCTION waiters(waited text, expected integer) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE
    waiting bigint;
BEGIN
    FOR attempt IN 1..200 LOOP
        SELECT count(DISTINCT pid) INTO waiting FROM pg_locks WHERE locktype = waited AND NOT granted;
        EXIT WHEN waiting >= expected;
        PERFORM pg_sleep(0.05);
    END LOOP;
    RETURN waiting;
END
$$;
CREATE TABLE harbour (id integer PRIMARY KEY, depth integer, width integer CONSTRAINT width_is_small CHECK (width < 1000), area integer GENERATED ALWAYS AS (width * 2) STORED);
CREATE TABLE boat (id integer PRIMARY KEY, harbour_id integer REFERENCES harbour);
CREATE TABLE rope (id integer PRIMARY KEY, strands integer);
CREATE TABLE crew (id integer PRIMARY KEY, rope_id integer REFERENCES rope DEFERRABLE INITIALLY DEFERRED);
CREATE TABLE sign (id integer PRIMARY KEY, words text CHECK (words <> ''));
CREATE TABLE buoy (id integer PRIMARY KEY, colour text, tall integer GENERATED ALWAYS AS (id * 2) STORED);
INSERT INTO harbour SELECT i, i, i FROM generate_series(1, 9) i;
INSERT INTO rope SELECT i, i FROM generate_series(1, 9) i;
INSERT INTO buoy SELECT i, 'red' FROM generate_series(1, 3) i;
SELECT count(rowbranch.enable(enabled)) FROM unnest(ARRAY['harbour', 'boat', 'rope', 'crew', 'sign', 'buoy']::regclass[]) AS enabled;
SELECT rowbranch.create_tag('before');
SELECT rowbranch.create_branch('b');
SELECT rowbranch.create_branch('n', 'b');
SET rowbranch.branch = 'b';
UPDATE harbour SET depth = 50 WHERE id = 5;
RESET rowbranch.branch;
UPDATE harbour SET depth = 51 WHERE id = 5;

BEGIN;
LOCK TABLE harbour;
UPDATE harbour SET depth = 0 WHERE id = 5;
UPDATE rope SET strands = 0 WHERE id = 5;
\! sh -c "$ASIDE" - conflicts -c "SELECT (SELECT strands FROM rope WHERE id = 5), (SELECT parent_row->'depth' FROM rowbranch.conflicts('b'))" &
SELECT waiters('relation', 1) AS reads_waiting;
COMMIT;
\! sh -c "$ANSWERS" - conflicts
UPDATE harbour SET depth = 51 WHERE id = 5;
UPDATE rope SET strands = 5 WHERE id = 5;

CREATE ROLE regress_harbour_master;
GRANT SELECT, INSERT, UPDATE, DELETE ON harbour TO regress_harbour_master;
GRANT USAGE ON SCHEMA rowbranch TO regress_harbour_master;
GRANT EXECUTE ON FUNCTION rowbranch.resolve(text, regclass, jsonb, text) TO regress_harbour_master;
BEGIN;
ALTER TABLE harbour ENABLE ROW LEVEL SECURITY;
\! sh -c "$ASIDE" - resolve -c "SET ROLE regress_harbour_master" -c "SELECT rowbranch.resolve('b', 'harbour', '{\"id\": 5}', 'mine')" &
SELECT waiters('relation', 1) AS resolves_waiting;
COMMIT;
\! sh -c "$ANSWERS" - resolve
ALTER TABLE harbour DISABLE ROW LEVEL SECURITY;
SELECT * FROM rowbranch.decisions;
DROP OWNED BY regress_harbour_master;
DROP ROLE regress_harbour_master;

BEGIN;
LOCK TABLE harbour;
\! sh -c "$ASIDE" - diff -c "SELECT * FROM rowbranch.diff('b')" &
\! sh -c "$ASIDE" - conflicts -c "SELECT * FROM rowbranch.conflicts('b')" &
\! sh -c "$ASIDE" - conflicts_from -c "SELECT * FROM rowbranch.conflicts_from('b')" &
\! sh -c "$ASIDE" - history -c "SELECT tag, row_seen FROM rowbranch.history('harbour', '{\"id\": 5}')" &
SELECT waiters('relation', 4) AS reads_waiting;
ALTER TABLE harbour RENAME COLUMN depth TO draft;
ALTER TABLE harbour ADD CONSTRAINT draft_is_small CHECK (draft < 1000);
COMMIT;
\! sh -c "$ANSWERS" - diff conflicts conflicts_from history

BEGIN;
ALTER TABLE harbour RENAME TO port;
UPDATE port SET draft = 52 WHERE id = 5;
\! sh -c "$ASIDE" - conflicts -c "SELECT * FROM rowbranch.conflicts('b')" &
\! sh -c "$ASIDE" - insert -c "SET rowbranch.branch = 'b'" -c "INSERT INTO boat VALUES (1, 4)" -c "INSERT INTO boat VALUES (2, 400)" &
SELECT waiters('relation', 2) AS calls_waiting;
COMMIT;
\! sh -c "$ANSWERS" - conflicts insert
ALTER TABLE port RENAME TO harbour;

SELECT pg_advisory_lock(20260731);
\! sh -c "$ASIDE" - diff -c "SELECT d.* FROM (SELECT pg_advisory_lock_shared(20260731)::text AS got OFFSET 0) l, LATERAL rowbranch.diff('b' || l.got) d" &
SELECT waiters('advisory', 1) AS reads_with_a_snapshot;
ALTER TABLE harbour RENAME COLUMN draft TO depth;
SELECT pg_advisory_unlock(20260731);
\! sh -c "$ANSWERS" - diff

BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT count(*) FROM crew;
\! psql -X -q -c "ALTER TABLE harbour RENAME COLUMN depth TO draft"
SELECT * FROM rowbranch.diff('b');
ROLLBACK;

BEGIN;
LOCK TABLE harbour;
\! sh -c "$ASIDE" - resolve -c "SELECT rowbranch.resolve('b', 'harbour', '{\"id\": 5}', 'theirs')" &
SELECT waiters('relation', 1) AS resolves_waiting;
ALTER TABLE harbour RENAME COLUMN draft TO depth;
COMMIT;
\! sh -c "$ANSWERS" - resolve
SELECT id, depth FROM harbour WHERE id = 5;

BEGIN;
LOCK TABLE harbour;
\! sh -c "$ASIDE" - merge_from -c "SELECT rowbranch.merge_from('b')" &
SELECT waiters('relation', 1) AS merges_waiting;
ALTER TABLE harbour ADD COLUMN mooring integer DEFAULT 7;
ALTER TABLE harbour ADD CONSTRAINT mooring_is_small CHECK (mooring < 1000);
COMMIT;
\! sh -c "$ANSWERS" - merge_from

UPDATE rope SET strands = 60 WHERE id = 6;
BEGIN;
LOCK TABLE rope;
\! sh -c "$ASIDE" - merge_from -c "SET rowbranch.branch = 'b'" -c "SELECT rowbranch.merge_from('main')" -c "SELECT * FROM rope WHERE id = 6" &
SELECT waiters('relation', 1) AS merges_waiting;
ALTER TABLE rope RENAME COLUMN strands TO threads;
ALTER TABLE rope ADD CONSTRAINT threads_are_few CHECK (threads < 1000);
COMMIT;
\! sh -c "$ANSWERS" - merge_from

BEGIN;
LOCK TABLE harbour;
\! sh -c "$ASIDE" - create_branch -c "SELECT rowbranch.create_branch('m', 'b')" &
\! sh -c "$ANSWERS" - create_branch
ALTER TABLE harbour DROP CONSTRAINT width_is_small;
ALTER TABLE harbour ADD CONSTRAINT width_is_large CHECK (width > 0);
COMMIT;

CREATE ROLE regress_rb_stranger;
GRANT USAGE ON SCHEMA rowbranch TO regress_rb_stranger;
GRANT EXECUTE ON FUNCTION rowbranch.drop_branch(text) TO regress_rb_stranger;
SET rowbranch.branch = 'm';
UPDATE harbour SET depth = 60 WHERE id = 6;
RESET rowbranch.branch;
BEGIN;
LOCK TABLE harbour;
\! sh -c "$ASIDE" - drop_branch -c "SET ROLE regress_rb_stranger" -c "SELECT rowbranch.drop_branch('m')" &
SELECT waiters('relation', 1) AS drops_waiting;
ALTER TABLE harbour ADD CONSTRAINT width_is_known CHECK (width < 2000);
COMMIT;
\! sh -c "$ANSWERS" - drop_branch
DROP OWNED BY regress_rb_stranger;
DROP ROLE regress_rb_stranger;

BEGIN;
ALTER TABLE harbour DROP COLUMN mooring;
\! sh -c "$ASIDE" - drop_branch -c "SELECT rowbranch.drop_branch('m')" &
SELECT waiters('relation', 1) AS drops_waiting;
ALTER TABLE harbour ADD CONSTRAINT depth_is_known CHECK (depth < 1000);
COMMIT;
\! sh -c "$ANSWERS" - drop_branch

SET rowbranch.branch = 'b';
UPDATE harbour SET depth = 70 WHERE id = 7;
RESET rowbranch.branch;
BEGIN;
LOCK TABLE harbour;
\! sh -c "$ASIDE" - merge -c "SELECT rowbranch.merge('b')" &
SELECT waiters('relation', 1) AS merges_waiting;
ALTER TABLE harbour RENAME COLUMN width TO breadth;
ALTER TABLE harbour ADD CONSTRAINT depth_is_real CHECK (depth > 0);
COMMIT;
\! sh -c "$ANSWERS" - merge
SELECT id, depth FROM harbour WHERE id = 7;

CREATE TABLE lamp (id integer PRIMARY KEY);
CREATE TABLE sail (id integer PRIMARY KEY);
CREATE TABLE flag (id integer PRIMARY KEY);
SELECT count(rowbranch.enable(enabled)) FROM unnest(ARRAY['lamp', 'sail', 'flag']::regclass[]) AS enabled;
SELECT pg_advisory_lock(20260731);
BEGIN;
SELECT rowbranch.lock_branches_of_one_branch_of_main('b');
\! sh -c "$ASIDE" - merge -c "SELECT rowbranch.merge('b')" &
SELECT waiters('transactionid', 1) AS merges_waiting;
\! psql -X -q -c "SET rowbranch.branch = 'b'" -c "UPDATE buoy SET colour = 'green' WHERE id = 1"
\! sh -c "$ASIDE" - ddl -c "BEGIN; ALTER TABLE buoy RENAME TO marker; ALTER TABLE marker RENAME COLUMN colour TO paint; DROP TABLE lamp; SELECT pg_advisory_xact_lock_shared(20260731); COMMIT" &
SELECT waiters('advisory', 1) AS sessions_with_ddl;
COMMIT;
SELECT waiters('relation', 1) AS merges_waiting;
SELECT pg_advisory_unlock(20260731);
\! sh -c "$ANSWERS" - ddl merge
SELECT * FROM marker ORDER BY id;

SELECT pg_advisory_lock(20260731);
BEGIN;
SELECT rowbranch.lock_branches_of_one_branch_of_main('b');
\! sh -c "$ASIDE" - merge_from -c "SET rowbranch.branch = 'b'" -c "SELECT rowbranch.merge_from('main')" &
SELECT waiters('transactionid', 1) AS merges_waiting;
\! psql -X -q -c "UPDATE marker SET paint = 'black' WHERE id = 2"
\! sh -c "$ASIDE" - ddl -c "BEGIN; ALTER TABLE marker RENAME TO buoy; DROP TABLE sail; SELECT pg_advisory_xact_lock_shared(20260731); COMMIT" &
SELECT waiters('advisory', 1) AS sessions_with_ddl;
COMMIT;
SELECT waiters('relation', 1) AS merges_waiting;
SELECT pg_advisory_unlock(20260731);
\! sh -c "$ANSWERS" - ddl merge_from

SELECT pg_advisory_lock(20260731);
BEGIN;
SELECT rowbranch.lock_branches_of_one_branch_of_main('b');
\! sh -c "$ASIDE" - drop_branch -c "SELECT rowbranch.drop_branch('n')" &
SELECT waiters('transactionid', 1) AS drops_waiting;
\! sh -c "$ASIDE" - ddl -c "BEGIN; DROP TABLE flag; SELECT pg_advisory_xact_lock_shared(20260731); COMMIT" &
SELECT waiters('advisory', 1) AS sessions_with_ddl;
COMMIT;
SELECT waiters('relation', 1) AS drops_waiting;
SELECT pg_advisory_unlock(20260731);
\! sh -c "$ANSWERS" - ddl drop_branch

BEGIN;
ALTER TABLE harbour RENAME TO port;
\! sh -c "$ASIDE" - truncate -c "SET rowbranch.branch = 'b'" -c "TRUNCATE harbour CASCADE" &
SELECT waiters('relation', 1) AS truncates_waiting;
COMMIT;
\! sh -c "$ANSWERS" - truncate
ALTER TABLE port RENAME TO harbour;

ALTER TABLE rope DROP CONSTRAINT threads_are_few;
BEGIN;
ALTER TABLE rope RENAME COLUMN threads TO strands;
\! sh -c "$ASIDE" - deferred -c "SET rowbranch.branch = 'b'" -c "BEGIN" -c "INSERT INTO crew VALUES (1, 4)" -c "SELECT rowbranch.create_branch('c', 'b')" -c "COMMIT" &
SELECT waiters('relation', 1) AS calls_waiting;
COMMIT;
\! sh -c "$ANSWERS" - deferred

BEGIN;
DROP TABLE sign;
\! sh -c "$ASIDE" - create_tag -c "SELECT rowbranch.create_tag('after')" &
\! sh -c "$ANSWERS" - create_tag
COMMIT;

BEGIN;
DROP TABLE buoy;
\! sh -c "$ASIDE" - create_branch -c "SELECT rowbranch.create_branch('d', 'b')" &
\! sh -c "$ANSWERS" - create_branch
COMMIT;

BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT count(*) FROM crew;
\! psql -X -q -c "DROP TABLE boat"
SELECT rowbranch.drop_tag('before');
SELECT rowbranch.drop_branch('d');
COMMIT;

SET rowbranch.branch = 'b';
UPDATE harbour SET depth = 90 WHERE id = 9;
RESET rowbranch.branch;
UPDATE harbour SET depth = 91 WHERE id = 9;
BEGIN;
ALTER TABLE harbour ADD CONSTRAINT area_is_real CHECK (area > 0);
UPDATE harbour SET depth = 92 WHERE id = 9;
\! sh -c "$ASIDE" - conflicts -c "SELECT * FROM rowbranch.conflicts('b')" &
SELECT waiters('relation', 1) AS reads_waiting;
COMMIT;
\! sh -c "$ANSWERS" - conflicts

SELECT rowbranch.create_branch('other');
SET rowbranch.branch = 'other';
UPDATE rope SET strands = 10 WHERE id = 1;
RESET rowbranch.branch;
BEGIN;
UPDATE rope SET strands = 20 WHERE id = 2;
SELECT rowbranch.create_branch('own');
COMMIT;
BEGIN;
LOCK TABLE rope;
\! psql -X -q -At -v VERBOSITY=terse -c "SET lock_timeout = '2s'" -c "SELECT count(*) FROM rowbranch.diff('own')" -c "SET rowbranch.branch = 'own'" -c "SELECT rowbranch.merge_from('main')"
COMMIT;

BEGIN;
UPDATE rope SET strands = 30 WHERE id = 3;
\! psql -X -q -c "SELECT rowbranch.create_branch('late')"
COMMIT;
\! psql -X -q -At -c "SET rowbranch.branch = 'late'" -c "SELECT rowbranch.merge_from('main')" -c "SELECT * FROM rope WHERE id = 3"

BEGIN;
SELECT rowbranch.create_branch('next');
UPDATE rope SET strands = 40 WHERE id = 4;
COMMIT;
\! psql -X -q -At -c "SET rowbranch.branch = 'next'" -c "SELECT rowbranch.merge_from('main')" -c "SELECT * FROM rope WHERE id = 4"

BEGIN;
SET LOCAL rowbranch.branch = 'late';
DELETE FROM rowbranch.pins WHERE seq = (SELECT pin FROM rowbranch.branch_list WHERE name = 'late');
DO $$
BEGIN
    PERFORM rowbranch.merge_from('main');
EXCEPTION WHEN undefined_object THEN
    RAISE NOTICE 'the pin of the branch is missing';
END
$$;
ROLLBACK;

SELECT pg_advisory_lock(20260731);
BEGIN;
SET LOCAL rowbranch.branch = 'late';
UPDATE rope SET strands = 50 WHERE id = 5;
SET LOCAL rowbranch.branch = 'main';
ALTER TABLE rope ADD CONSTRAINT strands_are_few CHECK (strands < 1000);
\! sh -c "$ASIDE" - merge -c "SELECT rowbranch.merge('late')" &
\! sh -c "$ASIDE" - ddl -c "BEGIN; LOCK TABLE rope; SELECT pg_advisory_xact_lock_shared(20260731); ALTER TABLE rope ADD CONSTRAINT strands_are_real CHECK (strands > 0); COMMIT" &
SELECT waiters('relation', 2) AS calls_waiting;
COMMIT;
SELECT waiters('advisory', 1) AS sessions_with_ddl;
SELECT waiters('relation', 1) AS merges_waiting;
SELECT pg_advisory_unlock(20260731);
\! sh -c "$ANSWERS" - ddl merge

CREATE TABLE lamp (id integer PRIMARY KEY);
CREATE TABLE sail (id integer PRIMARY KEY);
CREATE TABLE flag (id integer PRIMARY KEY);
SELECT count(rowbranch.enable(enabled)) FROM unnest(ARRAY['lamp', 'sail', 'flag']::regclass[]) AS enabled;
SET rowbranch.branch = 'late';
UPDATE rope SET strands = 66 WHERE id = 6;
INSERT INTO lamp VALUES (1);
RESET rowbranch.branch;
BEGIN;
LOCK TABLE lamp;
\! sh -c "$ASIDE" - diff -c "BEGIN ISOLATION LEVEL REPEATABLE READ" -c "SELECT * FROM rowbranch.diff('late')" -c "COMMIT" &
SELECT waiters('relation', 1) AS reads_waiting;
DROP TABLE lamp;
COMMIT;
\! sh -c "$ANSWERS" - diff

SELECT pg_advisory_lock(20260731);
BEGIN;
SELECT rowbranch.lock_branches_of_one_branch_of_main('late');
\! sh -c "$ASIDE" - merge_from -c "SET rowbranch.branch = 'late'" -c "SELECT rowbranch.merge_from('main')" &
SELECT waiters('transactionid', 1) AS merges_waiting;
\! psql -X -q -c "INSERT INTO sail VALUES (1)" -c "DELETE FROM sail"
\! sh -c "$ASIDE" - ddl -c "BEGIN; LOCK TABLE sail; SELECT pg_advisory_xact_lock_shared(20260731); DROP TABLE sail; COMMIT" &
SELECT waiters('advisory', 1) AS sessions_with_ddl;
COMMIT;
SELECT waiters('relation', 1) AS merges_waiting;
SELECT pg_advisory_unlock(20260731);
\! sh -c "$ANSWERS" - ddl merge_from

SELECT pg_advisory_lock(20260731);
BEGIN;
SELECT rowbranch.lock_branches_of_one_branch_of_main('late');
\! sh -c "$ASIDE" - merge -c "SELECT rowbranch.merge('late')" &
SELECT waiters('transactionid', 1) AS merges_waiting;
\! psql -X -q -c "SET rowbranch.branch = 'late'" -c "INSERT INTO flag VALUES (1)"
\! sh -c "$ASIDE" - ddl -c "BEGIN; LOCK TABLE flag; SELECT pg_advisory_xact_lock_shared(20260731); DROP TABLE flag; COMMIT" &
SELECT waiters('advisory', 1) AS sessions_with_ddl;
COMMIT;
SELECT waiters('relation', 1) AS merges_waiting;
SELECT pg_advisory_unlock(20260731);
\! sh -c "$ANSWERS" - ddl merge

\echo == a unique index that is not valid is held on a branch until it is gone, and no write there passes over a row
CREATE TABLE mooring (id integer PRIMARY KEY, ring integer, note integer);
INSERT INTO mooring VALUES (1, 10), (2, 20), (3, 30);
CREATE UNIQUE INDEX mooring_ring ON mooring (ring);
SELECT rowbranch.enable('mooring'), rowbranch.create_branch('moored'), rowbranch.create_branch('moored_below', 'moored');
SELECT layer AS moored_rows FROM rowbranch.enabled WHERE relid = 'mooring'::regclass \gset
CREATE FUNCTION writes_of_the_second_row() RETURNS text[] LANGUAGE plpgsql AS $$
DECLARE
    statement text;
    rows_reached bigint;
    answers text[];
BEGIN
    FOREACH statement IN ARRAY ARRAY[
        'UPDATE mooring SET note = 1 WHERE id = 2',
        'DELETE FROM mooring WHERE id = 2',
        'SELECT FROM mooring WHERE id = 2 FOR UPDATE',
        'INSERT INTO mooring VALUES (2, 90) ON CONFLICT (id) DO UPDATE SET note = 1',
        'MERGE INTO mooring USING (VALUES (2)) AS given(id) ON mooring.id = given.id WHEN MATCHED THEN UPDATE SET note = 1'] LOOP
        BEGIN
            EXECUTE statement;
            GET DIAGNOSTICS rows_reached = ROW_COUNT;
            RAISE SQLSTATE 'TAKEN';
        EXCEPTION
            WHEN SQLSTATE 'TAKEN' THEN answers := answers || rows_reached::text;
            WHEN unique_violation THEN answers := answers || CASE WHEN SQLERRM LIKE '%another row of the branch%' THEN 'another row' ELSE SQLERRM END;
        END;
    END LOOP;
    RETURN answers;
END
$$;
\setenv WRITES 'psql -X -q -At -v VERBOSITY=terse -c "SET rowbranch.branch = $1" -c "UPDATE mooring SET ring = 20 WHERE id = 1" -c "BEGIN ISOLATION LEVEL $2" -c "SELECT writes_of_the_second_row()" -c "COMMIT" 2>&1'
SELECT pg_advisory_lock(20260731);
BEGIN;
SELECT count(*) FROM mooring;
\! sh -c "$ASIDE" - drop -c "DROP INDEX CONCURRENTLY mooring_ring" &
SELECT waiters('virtualxid', 1) AS drops_waiting;
\! sh -c "$WRITES" - moored "READ COMMITTED"
\! sh -c "$WRITES" - moored "REPEATABLE READ"
\! sh -c "$WRITES" - moored_below "READ COMMITTED"
\! sh -c "$WRITES" - moored_below "REPEATABLE READ"
\! sh -c "$ASIDE" - read -c "BEGIN; SELECT count(*) FROM mooring; SELECT pg_advisory_xact_lock_shared(20260731); COMMIT" &
SELECT waiters('advisory', 1) AS reads_held;
COMMIT;
SELECT waiters('virtualxid', 1) AS drops_waiting;
SELECT indisvalid, indislive FROM pg_index WHERE indexrelid = 'mooring_ring'::regclass;
\! sh -c "$WRITES" - moored "READ COMMITTED"
\! sh -c "$WRITES" - moored "REPEATABLE READ"
SELECT pg_advisory_unlock(20260731);
\! sh -c "$ANSWERS" - read drop
\! psql -X -q -c "SET rowbranch.branch = 'moored'" -c "UPDATE mooring SET ring = 10 WHERE id = 1"

CREATE UNIQUE INDEX mooring_ring ON mooring ((ring * 2));
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT count(*) FROM rope;
LOCK TABLE :moored_rows IN SHARE UPDATE EXCLUSIVE MODE;
\! sh -c "$ASIDE" - drop -c "DROP INDEX CONCURRENTLY mooring_ring" &
SELECT waiters('relation', 1) AS drops_waiting;
SET LOCAL rowbranch.branch = 'moored';
UPDATE rope SET strands = strands WHERE id = 1;
UPDATE mooring SET ring = 20 WHERE id = 1;
SELECT writes_of_the_second_row();
SELECT pg_cancel_backend(pid) FROM pg_locks WHERE locktype = 'relation' AND NOT granted;
\! sh -c "$ANSWERS" - drop
ROLLBACK;
\! psql -X -q -c "SET rowbranch.branch = 'moored'" -c "BEGIN" -c "UPDATE mooring SET ring = 20 WHERE id = 1" -c "UPDATE mooring SET note = 1 WHERE id = 2" 2>&1
BEGIN;
UPDATE mooring SET ring = 20 WHERE id = 1;
SELECT rowbranch.create_branch('moored_since');
SET LOCAL rowbranch.branch = 'moored_since';
SAVEPOINT both_rows;
UPDATE mooring SET note = 1;
ROLLBACK TO both_rows;
DELETE FROM mooring WHERE ring = 20;
ROLLBACK TO both_rows;
SELECT id FROM mooring WHERE ring = 20 FOR UPDATE;
ROLLBACK TO both_rows;
UPDATE mooring SET note = 1 WHERE id = (SELECT id FROM rope);
ROLLBACK;

SELECT pg_advisory_lock(20260731), pg_advisory_lock(20260732);
BEGIN;
LOCK TABLE mooring IN ROW EXCLUSIVE MODE;
\! sh -c "$ASIDE" - create -c "CREATE UNIQUE INDEX CONCURRENTLY mooring_ring ON mooring ((ring * 2))" &
SELECT waiters('virtualxid', 1) AS builds_waiting;
\! sh -c "$ASIDE" - row -c "BEGIN; INSERT INTO mooring VALUES (4, 40); SELECT pg_advisory_xact_lock_shared(20260731); COMMIT" &
\! sh -c "$ASIDE" - lock -c "BEGIN; LOCK TABLE mooring IN ROW EXCLUSIVE MODE; SELECT pg_advisory_xact_lock_shared(20260732); COMMIT" &
SELECT waiters('advisory', 2) AS writes_held;
COMMIT;
SELECT waiters('virtualxid', 1) AS builds_waiting;
SELECT pg_advisory_unlock(20260731);
\! sh -c "$ANSWERS" - row
SELECT indisvalid, indisready FROM pg_index WHERE indexrelid = 'mooring_ring'::regclass;
SELECT rowbranch.create_branch('moored_late');
\! sh -c "$WRITES" - moored "READ COMMITTED"
\! psql -X -q -v VERBOSITY=terse -c "SET rowbranch.branch = 'moored_late'" -c "UPDATE mooring SET ring = 40 WHERE id = 1" 2>&1
SELECT pg_advisory_unlock(20260732);
\! sh -c "$ANSWERS" - lock create
SELECT rowbranch.drop_branch('moored_late');
DELETE FROM mooring WHERE id = 4;

BEGIN ISOLATION LEVEL REPEATABLE READ;
LOCK TABLE :moored_rows IN ACCESS SHARE MODE;
\! sh -c "$ASIDE" - drop -c "DROP INDEX CONCURRENTLY mooring_ring" &
SELECT waiters('virtualxid', 1) AS drops_waiting;
SELECT count(*) FROM rope;
\! sh -c "$ASIDE" - create -c "CREATE UNIQUE INDEX CONCURRENTLY mooring_ring ON mooring ((ring * 2))" &
SELECT waiters('virtualxid', 2) AS drops_and_builds_waiting;
\! sh -c "$WRITES" - moored "READ COMMITTED"
\! psql -X -q -c "SET rowbranch.branch = 'moored'" -c "UPDATE mooring SET ring = 10 WHERE id = 1"
COMMIT;
\! sh -c "$ANSWERS" - drop create

CREATE ROLE regress_boatman;
GRANT SELECT, UPDATE ON mooring TO regress_boatman;
ALTER TABLE mooring ENABLE ROW LEVEL SECURITY;
CREATE POLICY his_own ON mooring USING (id < 3);
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT count(*) FROM rope;
\! sh -c "$ASIDE" - reindex -c "REINDEX INDEX CONCURRENTLY mooring_ring" &
SELECT waiters('virtualxid', 1) AS builds_waiting;
\! psql -X -q -At -v VERBOSITY=terse -c "SET ROLE regress_boatman" -c "SET rowbranch.branch = 'moored'" -c "UPDATE mooring SET ring = 21 WHERE id = 1 RETURNING ring"
COMMIT;
\! sh -c "$ANSWERS" - reindex

BEGIN;
UPDATE mooring SET note = 6 WHERE id = 3;
\! psql -X -q -v VERBOSITY=terse -c "SET lock_timeout = '200ms'" -c "REINDEX INDEX CONCURRENTLY mooring_ring" 2>&1
COMMIT;
DROP INDEX mooring_ring;
SELECT indexrelid::regclass, indisvalid, indisready, indislive FROM pg_index WHERE indrelid = 'mooring'::regclass AND NOT indisprimary;
\! psql -X -q -At -v VERBOSITY=terse -c "SET rowbranch.branch = 'moored'" -c "UPDATE mooring SET ring = 30 WHERE id < 3 RETURNING id, ring" 2>&1

\! psql -X -q -c "SET rowbranch.branch = 'moored'" -c "UPDATE mooring SET ring = id * 10"
DROP INDEX mooring_ring_ccnew;
CREATE UNIQUE INDEX mooring_ring ON mooring (ring);
BEGIN;
LOCK TABLE :moored_rows IN SHARE UPDATE EXCLUSIVE MODE;
\! psql -X -q -v VERBOSITY=terse -c "SET lock_timeout = '200ms'" -c "DROP INDEX CONCURRENTLY mooring_ring" 2>&1
COMMIT;
\! psql -X -q -At -c "SET rowbranch.branch = 'moored_below'" -c "UPDATE mooring SET ring = 20 WHERE id = 1 RETURNING id, ring"
CREATE UNIQUE INDEX mooring_ring ON mooring (ring);
ALTER TABLE mooring ADD CONSTRAINT mooring_once UNIQUE (ring);
CREATE UNIQUE INDEX CONCURRENTLY mooring_berth ON mooring (ring);
REINDEX INDEX mooring_berth;
REINDEX INDEX CONCURRENTLY mooring_berth;
\! psql -X -q -At -c "SET rowbranch.branch = 'moored_below'" -c "UPDATE mooring SET ring = 10 WHERE id = 1 RETURNING id, ring"
REINDEX INDEX CONCURRENTLY mooring_berth;
BEGIN ISOLATION LEVEL REPEATABLE READ;
ALTER TABLE mooring CLUSTER ON mooring_berth;
COMMIT;
SELECT indexrelid::regclass, indisvalid, indisclustered FROM pg_index WHERE indrelid = 'mooring'::regclass AND NOT indisprimary;
SELECT rowbranch.drop_branch('moored_below'), rowbranch.drop_branch('moored');
DROP TABLE mooring;
DROP FUNCTION writes_of_the_second_row();
DROP ROLE regress_boatman;

\echo == the tables above and below a row in conflict are held before their columns are read
CREATE TABLE quay (id integer PRIMARY KEY, note text);
CREATE TABLE crate (id integer PRIMARY KEY, quay integer REFERENCES quay ON DELETE CASCADE, weight integer);
INSERT INTO quay VALUES (1);
INSERT INTO crate VALUES (1, 1);
SELECT rowbranch.enable('quay'), rowbranch.enable('crate'), rowbranch.create_branch('afar');
\! psql -X -q -c "SET rowbranch.branch = 'afar'" -c "UPDATE quay SET note = 'afar'"
DELETE FROM quay;
BEGIN;
LOCK TABLE crate;
\! sh -c "$ASIDE" - conflicts -c "SELECT tbl, pk FROM rowbranch.conflicts('afar')" &
\! sh -c "$ASIDE" - resolve -c "BEGIN" -c "SELECT rowbranch.resolve('afar', 'mine')" -c "ROLLBACK" &
SELECT waiters('relation', 2) AS calls_waiting;
ALTER TABLE crate DROP COLUMN weight;
COMMIT;
\! sh -c "$ANSWERS" - conflicts resolve
BEGIN;
LOCK TABLE quay;
\! sh -c "$ASIDE" - resolve -c "SELECT 'decided' FROM rowbranch.resolve('afar', 'crate', '{\"id\": 1}', 'mine')" &
SELECT waiters('relation', 1) AS resolves_waiting;
ALTER TABLE quay ADD COLUMN depth integer;
COMMIT;
\! sh -c "$ANSWERS" - resolve
\echo and those that only the other side changed, where its changes are refused
SELECT rowbranch.drop_branch('afar');
INSERT INTO quay VALUES (2);
SELECT rowbranch.create_branch('afar');
\! psql -X -q -c "SET rowbranch.branch = 'afar'" -c "INSERT INTO crate VALUES (2)"
UPDATE quay SET note = 'here';
BEGIN;
LOCK TABLE quay;
\! sh -c "$ASIDE" - refuse -c "SET rowbranch.branch = 'afar'" -c "SELECT 'refused ' || rowbranch.resolve('main', 'refused')" &
SELECT waiters('relation', 1) AS refusals_waiting;
ALTER TABLE crate ADD COLUMN height integer;
COMMIT;
\! sh -c "$ANSWERS" - refuse
SELECT rowbranch.drop_branch('afar');
DROP TABLE crate, quay;
\echo and those with a row that was refused, where neither side changed them since
CREATE TABLE lamp (id integer PRIMARY KEY, colour text);
SELECT rowbranch.enable('lamp');
SELECT rowbranch.create_branch('afar');
\! psql -X -q -c "SET rowbranch.branch = 'afar'" -c "INSERT INTO lamp VALUES (1, 'red')"
SELECT rowbranch.resolve('afar', 'refused'), rowbranch.merge_from('afar');
INSERT INTO lamp VALUES (1, 'red');
\! psql -X -q -At -c "SET rowbranch.branch = 'afar'" -c "SELECT 'taken ' || rowbranch.merge_from('main')"
BEGIN;
LOCK TABLE lamp;
\! sh -c "$ASIDE" - merge_from -c "SET rowbranch.branch = 'afar'" -c "SELECT 'taken ' || rowbranch.merge_from('main')" &
SELECT waiters('relation', 1) AS merges_waiting;
ALTER TABLE lamp RENAME COLUMN colour TO shade;
COMMIT;
\! sh -c "$ANSWERS" - merge_from
SELECT taker, giver, seen FROM rowbranch.decisions WHERE is_refused;
\echo and wait for it before they hold the branch, where the other side refused a row and where the session did
BEGIN;
LOCK TABLE lamp;
\! sh -c "$ASIDE" - merge_from -c "SET rowbranch.branch = 'afar'" -c "SELECT 'taken ' || rowbranch.merge_from('main')" &
SELECT waiters('relation', 1) AS merges_waiting;
SET LOCAL rowbranch.branch = 'afar';
SELECT rowbranch.merge_from('main');
COMMIT;
\! sh -c "$ANSWERS" - merge_from
BEGIN;
LOCK TABLE lamp;
\! sh -c "$ASIDE" - merge_from -c "SELECT 'taken ' || rowbranch.merge_from('afar')" &
SELECT waiters('relation', 1) AS merges_waiting;
SET LOCAL rowbranch.branch = 'afar';
SELECT rowbranch.merge_from('main');
COMMIT;
\! sh -c "$ANSWERS" - merge_from
SELECT rowbranch.drop_branch('afar');
DROP TABLE lamp;

SELECT rowbranch.drop_branch(name) FROM unnest(ARRAY['c', 'b', 'other', 'own', 'next', 'late']) AS name;
SELECT rowbranch.drop_tag('after');
DROP TABLE crew, rope, harbour;
DROP FUNCTION waiters(text, integer);
