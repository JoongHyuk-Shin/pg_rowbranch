\set VERBOSITY terse
\setenv PGDATABASE :DBNAME
CREATE TABLE decided (id integer PRIMARY KEY, qty numeric, note text);
CREATE TABLE decided_too (z text, a integer, code text UNIQUE, made integer GENERATED ALWAYS AS IDENTITY, PRIMARY KEY (z, a));
INSERT INTO decided SELECT n, nullif(n * 10, 20), 'made' FROM generate_series(1, 12) AS n;
INSERT INTO decided_too SELECT 'k', n, 'code ' || n FROM generate_series(1, 5) AS n;
SELECT rowbranch.enable('decided'), rowbranch.enable('decided_too');
SELECT rowbranch.create_branch('b');

UPDATE decided SET note = 'main' WHERE id IN (1, 2, 3, 5);
DELETE FROM decided WHERE id = 4;
UPDATE decided_too SET code = 'main' WHERE a = 1;
DELETE FROM decided_too WHERE a = 2;
SET rowbranch.branch = 'b';
UPDATE decided SET note = 'b' WHERE id IN (1, 2, 3, 4);
DELETE FROM decided WHERE id = 5;
UPDATE decided_too SET code = 'b' WHERE a = 1;
UPDATE decided_too SET code = 'main' WHERE a = 2;
SELECT tbl, pk, session_row ->> 'note' AS mine, branch_row ->> 'note' AS theirs FROM rowbranch.conflicts_from('main') ORDER BY tbl, pk;
SELECT rowbranch.resolve('main', 'decided', '{"id": 1}', 'mine');
SELECT rowbranch.resolve('main', 'decided', '{"id": 2}', 'theirs');
SELECT rowbranch.resolve('main', 'decided', '{"id": 4}', 'theirs');
SELECT rowbranch.resolve('main', 'decided', '{"id": 5}', 'theirs');
SELECT rowbranch.resolve('main', 'decided_too', '{"a": 1, "z": "k"}', 'theirs');
SELECT rowbranch.resolve('main', 'decided_too', '{"a": 2, "z": "k"}', 'theirs');
SELECT rowbranch.resolve('main', 'decided_too', '{"a": 1, "z": "k"}', 'theirs');
SELECT tbl, pk FROM rowbranch.conflicts_from('main') ORDER BY tbl, pk;
SELECT id, note FROM decided WHERE id <= 5 ORDER BY id;
SELECT a, code FROM decided_too ORDER BY a;
RESET rowbranch.branch;
SELECT id, note FROM decided WHERE id <= 5 ORDER BY id;
SET rowbranch.branch = 'b';
SELECT rowbranch.merge_from('main');
SELECT rowbranch.resolve('main', 'decided', '{"id": 3}', 'mine');
SELECT rowbranch.resolve('main', 'decided', '{"id": 3}', 'undecided');
SELECT rowbranch.merge_from('main');
SELECT rowbranch.resolve('main', 'decided', '{"id": 3}', 'mine');
RESET rowbranch.branch;
UPDATE decided SET note = 'main again' WHERE id = 3;
SET rowbranch.branch = 'b';
SELECT pk, session_row ->> 'note' AS mine, branch_row ->> 'note' AS theirs FROM rowbranch.conflicts_from('main') ORDER BY pk;
SELECT rowbranch.merge_from('main');
SELECT rowbranch.resolve('main', 'decided', '{"id": 3}', 'mine');
UPDATE decided SET note = 'b again' WHERE id = 3;
SELECT rowbranch.merge_from('main') AS rows_b_took;
SELECT id, note FROM decided WHERE id <= 5 ORDER BY id;
SELECT count(*) AS decisions_left FROM rowbranch.decisions;
RESET rowbranch.branch;
SELECT pk, op FROM rowbranch.diff('b') ORDER BY pk;
SELECT rowbranch.merge_from('b') AS rows_main_took;
SELECT id, note FROM decided WHERE id <= 5 ORDER BY id;

UPDATE decided SET note = 'main' WHERE id IN (6, 7, 8);
INSERT INTO decided VALUES (20, 1, 'main'), (21, 1, NULL);
SET rowbranch.branch = 'b';
UPDATE decided SET note = 'b' WHERE id IN (6, 7);
DELETE FROM decided WHERE id = 8;
INSERT INTO decided VALUES (20, 2, 'b'), (21, 2, 'b');
RESET rowbranch.branch;
SELECT rowbranch.resolve('b', 'decided', '{"id": 6}', 'mine');
SELECT rowbranch.resolve('b', 'decided', '{"id": 7}', 'theirs');
SELECT rowbranch.resolve('b', 'decided', '{"id": 8}', 'theirs');
SELECT rowbranch.resolve('b', 'decided', '{"id": 20}', 'mine');
SELECT rowbranch.merge_from('b');
SELECT rowbranch.resolve('b', 'decided', '{"id": 21}', 'theirs');
SELECT rowbranch.merge_from('b') AS rows_main_took;
SELECT id, qty, note FROM decided WHERE id IN (6, 7, 8, 20, 21) ORDER BY id;
SELECT pk, op FROM rowbranch.diff('b') ORDER BY pk;
SET rowbranch.branch = 'b';
SELECT rowbranch.merge_from('main') AS rows_b_took;
SELECT id, qty, note FROM decided WHERE id IN (6, 7, 8, 20, 21) ORDER BY id;

UPDATE decided SET note = 'b' WHERE id = 9;
SELECT rowbranch.create_branch('c', 'b');
SELECT rowbranch.create_branch('d', 'b');
UPDATE decided SET note = 'b before the others' WHERE id = 10;
SET rowbranch.branch = 'c';
UPDATE decided SET note = 'c' WHERE id = 10;
SELECT rowbranch.resolve('b', 'decided', '{"id": 10}', 'mine');
SET rowbranch.branch = 'd';
UPDATE decided SET note = 'd' WHERE id = 10;
SELECT rowbranch.resolve('b', 'decided', '{"id": 10}', 'mine');
RESET rowbranch.branch;
UPDATE decided SET note = 'main' WHERE id = 9;
SELECT rowbranch.merge('b');
SELECT rowbranch.resolve('b', 'decided', '{"id": 9}', 'mine');
SELECT taker, giver, pk FROM rowbranch.decisions ORDER BY taker, giver;
SELECT rowbranch.merge('b') AS rows_listed;
SELECT id, note FROM decided WHERE id IN (9, 10) ORDER BY id;
SELECT taker, giver, pk FROM rowbranch.decisions ORDER BY taker, giver;
SET rowbranch.branch = 'c';
SELECT rowbranch.merge_from('b') AS rows_c_took;
SELECT id, note FROM decided WHERE id IN (9, 10) ORDER BY id;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('d');
SELECT rowbranch.drop_branch('c');
SELECT count(*) AS decisions_left FROM rowbranch.decisions;

UPDATE decided SET qty = 2.0 WHERE id = 11;
UPDATE decided SET note = 'main' WHERE id = 12;
INSERT INTO decided_too VALUES ('k', 9, 'nine of main');
SET rowbranch.branch = 'b';
UPDATE decided SET qty = 3 WHERE id = 11;
UPDATE decided SET note = 'b' WHERE id = 12;
INSERT INTO decided_too VALUES ('k', 9, 'nine of b');
SELECT rowbranch.resolve('main', 'decided_too', '{"a": 9, "z": "k"}', 'theirs');
SELECT rowbranch.resolve('main', 'decided_too', '{"a": 9, "z": "k"}', 'mine');
SELECT rowbranch.resolve('main', 'decided', '{"id": 11}', 'mine');
RESET rowbranch.branch;
UPDATE decided SET qty = 2.00 WHERE id = 11;
SET rowbranch.branch = 'b';
SELECT pk FROM rowbranch.conflicts_from('main') ORDER BY pk;
SELECT rowbranch.resolve('main', 'decided', '{"id": 11}', 'mine');

CREATE ROLE regress_rb_decider;
GRANT USAGE ON SCHEMA rowbranch TO regress_rb_decider;
GRANT EXECUTE ON FUNCTION rowbranch.resolve(text, regclass, jsonb, text) TO regress_rb_decider;
GRANT SELECT ON decided TO regress_rb_decider;
SET ROLE regress_rb_decider;
SELECT rowbranch.resolve('main', 'decided', '{"id": 12}', 'mine');
SELECT rowbranch.resolve('main', 'decided', '{"id": 12}', 'theirs');
SELECT count(*) FROM rowbranch.decisions;
RESET ROLE;
GRANT UPDATE (note) ON decided TO regress_rb_decider;
SET ROLE regress_rb_decider;
SELECT rowbranch.resolve('main', 'decided', '{"id": 12}', 'mine');
SELECT rowbranch.resolve('main', 'decided', '{"id": 12}', 'undecided');
SELECT rowbranch.resolve('main', 'decided', '{"id": 12}', 'theirs');
RESET ROLE;
ALTER TABLE decided ENABLE ROW LEVEL SECURITY;
SET ROLE regress_rb_decider;
SELECT rowbranch.resolve('main', 'decided', '{"id": 11}', 'mine');
RESET ROLE;
ALTER TABLE decided DISABLE ROW LEVEL SECURITY;
SELECT rowbranch.merge_from('main') AS rows_b_took;

SELECT rowbranch.resolve('main', 'decided', '{"id": 1}', 'mine');
SELECT rowbranch.resolve('main', 'decided', NULL, 'mine');
SELECT rowbranch.resolve('main', 'decided', '{"id": 1}', 'both');
SELECT rowbranch.resolve('main', 'decided', '{"id": 1}', NULL);
SELECT rowbranch.resolve('main', 'pg_class', '{"id": 1}', 'mine');
SELECT rowbranch.resolve('b', 'decided', '{"id": 1}', 'mine');
SELECT rowbranch.resolve(NULL, 'decided', '{"id": 1}', 'mine');

RESET rowbranch.branch;
UPDATE decided SET note = 'main' WHERE id = 1;
SET rowbranch.branch = 'b';
UPDATE decided SET note = 'changed on b' WHERE id = 1;
SELECT '/tmp/rowbranch_resolve_' || pg_backend_pid() AS scratch \gset
\setenv ROWBRANCH_SCRATCH :scratch
CREATE FUNCTION waits_for_a_transaction() RETURNS boolean LANGUAGE plpgsql AS $$
BEGIN
    FOR attempt IN 1..100 LOOP
        IF EXISTS (SELECT 1 FROM pg_locks WHERE NOT granted AND locktype = 'transactionid') THEN
            RETURN true;
        END IF;
        PERFORM pg_sleep(0.05);
    END LOOP;
    RETURN false;
END
$$;
BEGIN;
UPDATE decided SET note = 'b, written beside' WHERE id = 1;
\! psql -X -q -At -v VERBOSITY=terse -c "SET rowbranch.branch = 'b'" -c "SELECT rowbranch.resolve('main', 'decided', '{\"id\": 1}', 'theirs')" > $ROWBRANCH_SCRATCH.decided 2>&1 &
SELECT waits_for_a_transaction();
COMMIT;
\! for i in $(seq 100); do test -s $ROWBRANCH_SCRATCH.decided && break; sleep 0.1; done; cat $ROWBRANCH_SCRATCH.decided; rm -f $ROWBRANCH_SCRATCH.*
SELECT id, note FROM decided WHERE id = 1;
UPDATE decided SET note = 'main' WHERE id = 1;
SELECT rowbranch.merge_from('main') AS rows_b_took;

INSERT INTO decided VALUES (13, 1, 'b');
DELETE FROM decided_too;
RESET rowbranch.branch;
DELETE FROM decided_too;
SELECT rowbranch.merge_from('b') AS rows_main_took;
RESET rowbranch.branch;
UPDATE decided SET note = 'main merged' WHERE id = 13;
SET rowbranch.branch = 'b';
UPDATE decided SET note = 'b merged' WHERE id = 13;
SELECT rowbranch.resolve('main', 'decided', '{"id": 13}', 'mine');
RESET rowbranch.branch;
SELECT rowbranch.resolve('b', 'decided', '{"id": 13}', 'theirs');
SELECT rowbranch.merge('b');
SELECT taker, giver, pk FROM rowbranch.decisions;
RESET rowbranch.branch;
UPDATE decided SET note = 'main takes' WHERE id = 13;
SET rowbranch.branch = 'b';
UPDATE decided SET note = 'b takes' WHERE id = 13;
SELECT rowbranch.resolve('main', 'decided', '{"id": 13}', 'mine');
RESET rowbranch.branch;
SELECT rowbranch.resolve('b', 'decided', '{"id": 13}', 'theirs');
SELECT rowbranch.merge_from('b');
SELECT taker, giver, pk FROM rowbranch.decisions;
RESET rowbranch.branch;
UPDATE decided SET note = 'main is taken' WHERE id = 13;
SET rowbranch.branch = 'b';
UPDATE decided SET note = 'b is taken' WHERE id = 13;
RESET rowbranch.branch;
SELECT rowbranch.resolve('b', 'decided', '{"id": 13}', 'mine');
SET rowbranch.branch = 'b';
SELECT rowbranch.resolve('main', 'decided', '{"id": 13}', 'theirs');
SELECT rowbranch.merge_from('main');
SELECT taker, giver, pk FROM rowbranch.decisions;
RESET rowbranch.branch;
UPDATE decided SET note = 'main set back' WHERE id = 13;
SET rowbranch.branch = 'b';
UPDATE decided SET note = 'b set back' WHERE id = 13;
SELECT rowbranch.resolve('main', 'decided', '{"id": 13}', 'mine');
UPDATE decided SET note = 'main set back' WHERE id = 13;
GRANT EXECUTE ON FUNCTION rowbranch.resolve(text, regclass, jsonb, text) TO regress_rb_decider;
REVOKE UPDATE (note) ON decided FROM regress_rb_decider;
SET ROLE regress_rb_decider;
SELECT rowbranch.resolve('main', 'decided', '{"id": 13}', 'undecided');
RESET ROLE;
SELECT rowbranch.resolve('main', 'decided', '{"id": 13}', 'undecided');
SELECT rowbranch.resolve('main', 'decided', '{"id": 13}', 'undecided');
SELECT taker, giver, pk FROM rowbranch.decisions;
RESET rowbranch.branch;
UPDATE decided SET note = 'main and another session' WHERE id = 13;
SET rowbranch.branch = 'b';
UPDATE decided SET note = 'b and another session' WHERE id = 13;
BEGIN;
SELECT rowbranch.resolve('main', 'decided', '{"id": 13}', 'mine');
\! psql -X -q -At -v VERBOSITY=terse -c "SET rowbranch.branch = 'b'" -c "SELECT 'decided beside', rowbranch.resolve('main', 'decided', '{\"id\": 13}', 'mine')" > $ROWBRANCH_SCRATCH.decided 2>&1 &
SELECT waits_for_a_transaction();
COMMIT;
\! for i in $(seq 100); do test -s $ROWBRANCH_SCRATCH.decided && break; sleep 0.1; done; cat $ROWBRANCH_SCRATCH.decided; rm -f $ROWBRANCH_SCRATCH.*
SELECT taker, giver, pk FROM rowbranch.decisions;

RESET rowbranch.branch;
BEGIN;
SELECT rowbranch.drop_branch('b');
\! psql -X -q -At -v VERBOSITY=terse -c "SET rowbranch.branch = 'b'" -c "SELECT rowbranch.resolve('main', 'decided', '{\"id\": 13}', 'mine')" > $ROWBRANCH_SCRATCH.decided 2>&1 &
SELECT waits_for_a_transaction();
COMMIT;
\! for i in $(seq 100); do test -s $ROWBRANCH_SCRATCH.decided && break; sleep 0.1; done; cat $ROWBRANCH_SCRATCH.decided; rm -f $ROWBRANCH_SCRATCH.*
SELECT count(*) AS decisions_left FROM rowbranch.decisions;
DROP FUNCTION waits_for_a_transaction();
DROP TABLE decided, decided_too;
DROP OWNED BY regress_rb_decider;
DROP ROLE regress_rb_decider;
\set VERBOSITY default
