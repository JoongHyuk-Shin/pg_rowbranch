\set VERBOSITY terse
\setenv PGDATABASE :DBNAME
SELECT '/tmp/rowbranch_both_ways_' || pg_backend_pid() AS scratch \gset
\setenv ROWBRANCH_SCRATCH :scratch
SET client_min_messages = warning;
CREATE EXTENSION IF NOT EXISTS pg_rowbranch;
RESET client_min_messages;
CREATE TABLE goods (id integer PRIMARY KEY, qty integer, note text, doubled integer GENERATED ALWAYS AS (qty * 2) STORED);
INSERT INTO goods SELECT n, n * 10, 'made' FROM generate_series(1, 12) AS n;
SELECT rowbranch.enable('goods');
SELECT layer AS goods_layer, layer_history AS goods_layer_history FROM rowbranch.enabled WHERE relid = 'goods'::regclass \gset
CREATE VIEW listed AS SELECT name, source, common_pin IS NOT NULL AS shares_a_point_of_its_own, cardinality(layers_under) AS layers_under FROM rowbranch.branch_list WHERE name IN ('b', 'c') ORDER BY name;

SELECT count(*) AS pins_before FROM rowbranch.pins \gset
SELECT rowbranch.create_branch('b');
UPDATE goods SET qty = 11 WHERE id = 1;
DELETE FROM goods WHERE id = 2;
INSERT INTO goods VALUES (13, 130, 'made on main');
SET rowbranch.branch = 'b';
UPDATE goods SET qty = 33 WHERE id = 3;
INSERT INTO goods VALUES (14, 140, 'made on b');
DELETE FROM goods WHERE id = 4;
UPDATE goods SET note = 'changed' WHERE id = 5;
UPDATE goods SET note = 'made' WHERE id = 5;
SELECT rowbranch.merge_from('main') AS rows_b_took;
SELECT * FROM goods WHERE id IN (1, 2, 3, 4, 13, 14) ORDER BY id;
SELECT id, rb_dead, qty FROM :goods_layer ORDER BY id;
SELECT count(*) AS layer_history_records FROM :goods_layer_history;
RESET rowbranch.branch;
SELECT pk, op FROM rowbranch.diff('b') ORDER BY pk;
SELECT rowbranch.merge_from('b') AS rows_main_took;
SELECT * FROM goods WHERE id IN (1, 2, 3, 4, 13, 14) ORDER BY id;
SELECT pk, op FROM rowbranch.diff('b') ORDER BY pk;
SELECT rowbranch.merge_from('b') AS rows_main_took_again;
SELECT * FROM listed;

SET rowbranch.branch = 'b';
UPDATE goods SET qty = 77 WHERE id = 7;
RESET rowbranch.branch;
SELECT rowbranch.merge_from('b') AS rows_main_took;
UPDATE goods SET qty = 78 WHERE id = 7;
UPDATE goods SET qty = 88 WHERE id = 8;
SET rowbranch.branch = 'b';
UPDATE goods SET qty = 99 WHERE id = 9;
SELECT * FROM rowbranch.conflicts_from('main');
SELECT rowbranch.merge_from('main') AS rows_b_took;
SELECT id, qty FROM goods WHERE id IN (7, 8, 9) ORDER BY id;
SELECT * FROM listed;
RESET rowbranch.branch;
SELECT count(*) - :pins_before AS pins_of_these_branches FROM rowbranch.pins;

UPDATE goods SET qty = 1000 WHERE id = 10;
UPDATE goods SET note = 'same on both' WHERE id = 11;
DELETE FROM goods WHERE id = 12;
SET rowbranch.branch = 'b';
UPDATE goods SET qty = 1001 WHERE id = 10;
UPDATE goods SET note = 'same on both' WHERE id = 11;
UPDATE goods SET qty = 1201 WHERE id = 12;
SELECT * FROM rowbranch.conflicts_from('main') ORDER BY pk;
SELECT rowbranch.merge_from('main');
SELECT id, qty FROM goods WHERE id IN (10, 12) ORDER BY id;
RESET rowbranch.branch;
SELECT * FROM rowbranch.conflicts_from('b') ORDER BY pk;
SELECT rowbranch.merge_from('b');
SELECT id, qty FROM goods WHERE id IN (9, 10, 12) ORDER BY id;
SET rowbranch.branch = 'b';
UPDATE goods SET qty = 1000 WHERE id = 10;
DELETE FROM goods WHERE id = 12;
SELECT rowbranch.merge_from('main') AS rows_b_took;
SELECT id, rb_dead, qty FROM :goods_layer ORDER BY id;
UPDATE goods SET note = 'last of b' WHERE id = 5;
RESET rowbranch.branch;
SELECT rowbranch.merge_from('b') AS rows_main_took;
SELECT rowbranch.merge('b') AS rows_listed;
SELECT * FROM listed;
SELECT count(*) - :pins_before AS pins_of_these_branches FROM rowbranch.pins;

SET rowbranch.branch = 'b';
UPDATE goods SET note = 'b before c' WHERE id = 1;
UPDATE goods SET note = 'b until c' WHERE id = 10;
SELECT rowbranch.create_branch('c', 'b');
UPDATE goods SET note = 'b after c' WHERE id = 3;
DELETE FROM goods WHERE id = 5;
SET rowbranch.branch = 'c';
UPDATE goods SET note = 'c' WHERE id = 6;
SELECT rowbranch.merge_from('b') AS rows_c_took;
SELECT id, note FROM goods WHERE id IN (1, 3, 5, 6) ORDER BY id;
SET rowbranch.branch = 'b';
SELECT rowbranch.merge_from('c') AS rows_b_took;
SELECT id, note FROM goods WHERE id IN (1, 3, 5, 6) ORDER BY id;
RESET rowbranch.branch;
SELECT count(*) AS rows_main_took_unasked FROM goods WHERE note LIKE '%c';
UPDATE goods SET note = 'main' WHERE id = 7;
SET rowbranch.branch = 'c';
UPDATE goods SET note = 'c again' WHERE id = 8;
PREPARE read_of_c AS SELECT id, note FROM goods WHERE id IN (3, 6, 7, 8, 9, 10) ORDER BY id;
EXECUTE read_of_c;
SET rowbranch.branch = 'b';
UPDATE goods SET note = 'b again' WHERE id = 9;
UPDATE goods SET note = 'made' WHERE id = 10;
SELECT rowbranch.merge_from('main') AS rows_b_took;
EXECUTE read_of_c;
SET rowbranch.branch = 'c';
EXECUTE read_of_c;
SELECT rowbranch.merge_from('b') AS rows_c_took;
EXECUTE read_of_c;
DEALLOCATE read_of_c;
RESET rowbranch.branch;
SELECT pk, op FROM rowbranch.diff('b') ORDER BY pk;
SELECT pk, op FROM rowbranch.diff('c') ORDER BY pk;
SELECT rowbranch.create_branch('sibling');
SELECT rowbranch.create_tag('named');
SELECT rowbranch.merge_from('main');
SELECT rowbranch.merge_from('nobody');
SELECT rowbranch.merge_from('named');
SELECT rowbranch.merge_from('c');
SET rowbranch.branch = 'sibling';
SELECT * FROM rowbranch.conflicts_from('b');
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT rowbranch.merge_from('main');
ROLLBACK;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('c');
SELECT rowbranch.drop_branch('b');
SELECT rowbranch.drop_tag('named');
SELECT count(*) - :pins_before AS pins_of_these_branches FROM rowbranch.pins;
SELECT count(*) AS layer_rows FROM :goods_layer;

CREATE TABLE tagged (id integer PRIMARY KEY, code text UNIQUE, other text);
CREATE TABLE untouched (id integer PRIMARY KEY);
INSERT INTO tagged VALUES (1, 'x'), (2, 'y'), (3, 'z');
SELECT rowbranch.enable('tagged');
SELECT rowbranch.enable('untouched');
SELECT rowbranch.create_branch('u');
UPDATE tagged SET code = 'x2' WHERE id = 1;
INSERT INTO tagged VALUES (4, 'w');
SET rowbranch.branch = 'u';
UPDATE tagged SET code = 'w' WHERE id = 2;
SELECT rowbranch.merge_from('main');
UPDATE tagged SET code = 'y2' WHERE id = 2;
SELECT rowbranch.merge_from('main') AS rows_u_took;
SELECT * FROM tagged ORDER BY id;

CREATE ROLE regress_rb_taker;
GRANT USAGE ON SCHEMA rowbranch TO regress_rb_taker;
GRANT EXECUTE ON FUNCTION rowbranch.merge_from(text), rowbranch.conflicts_from(text) TO regress_rb_taker;
GRANT SELECT, INSERT, DELETE, UPDATE (id, code) ON tagged TO regress_rb_taker;
RESET rowbranch.branch;
UPDATE tagged SET other = 'main' WHERE id = 3;
SET rowbranch.branch = 'u';
SET ROLE regress_rb_taker;
SELECT rowbranch.merge_from('main');
RESET ROLE;
GRANT UPDATE (other) ON tagged TO regress_rb_taker;
SET ROLE regress_rb_taker;
SELECT rowbranch.merge_from('main') AS rows_u_took;
RESET ROLE;
REVOKE INSERT, DELETE ON tagged FROM regress_rb_taker;
RESET rowbranch.branch;
INSERT INTO tagged VALUES (5, 'v');
SET rowbranch.branch = 'u';
SET ROLE regress_rb_taker;
SELECT rowbranch.merge_from('main');
RESET ROLE;
SELECT rowbranch.merge_from('main') AS rows_u_took;
RESET rowbranch.branch;
DELETE FROM tagged WHERE id = 5;
SET rowbranch.branch = 'u';
SET ROLE regress_rb_taker;
SELECT rowbranch.merge_from('main');
RESET ROLE;
SELECT rowbranch.merge_from('main') AS rows_u_took;
ALTER TABLE tagged ENABLE ROW LEVEL SECURITY;
SET ROLE regress_rb_taker;
SELECT rowbranch.merge_from('main');
RESET ROLE;
ALTER TABLE tagged DISABLE ROW LEVEL SECURITY;

BEGIN;
UPDATE tagged SET other = 'written on the branch' WHERE id = 1;
\! psql -X -q -At -v VERBOSITY=terse -c "SET rowbranch.branch = 'u'" -c "SET lock_timeout = '300ms'" -c "SELECT rowbranch.merge_from('main')"
COMMIT;
RESET rowbranch.branch;
BEGIN;
UPDATE tagged SET other = 'committed after the pin' WHERE id = 4;
\! psql -X -q -At -v VERBOSITY=terse -c "SET rowbranch.branch = 'u'" -c "SET lock_timeout = '5s'" -c "SELECT 'rows taken beside a writer of main: ' || rowbranch.merge_from('main')"
COMMIT;
SET rowbranch.branch = 'u';
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT * FROM tagged ORDER BY id;
\! psql -X -q -At -v VERBOSITY=terse -c "SET rowbranch.branch = 'u'" -c "SET lock_timeout = '5s'" -c "SELECT 'rows taken once it committed: ' || rowbranch.merge_from('main')"
SELECT * FROM tagged ORDER BY id;
UPDATE tagged SET other = 'on the older snapshot' WHERE id = 3;
ROLLBACK;
SELECT * FROM tagged ORDER BY id;
RESET rowbranch.branch;

SELECT rowbranch.create_branch('over_u', 'u');
BEGIN;
UPDATE tagged SET other = 'committed while the branch takes' WHERE id = 2;
ALTER SEQUENCE rowbranch.layer_seq OWNED BY NONE;
\! psql -X -q -At -v VERBOSITY=terse -c "SET rowbranch.branch = 'u'" -c "SELECT 'rows taken as of the point of the call: ' || rowbranch.merge_from('main')" > $ROWBRANCH_SCRATCH.taken 2>&1 &
DO $$ BEGIN
    FOR attempt IN 1..200 LOOP
        EXIT WHEN EXISTS (SELECT 1 FROM pg_locks WHERE relation = 'rowbranch.layer_seq'::regclass AND NOT granted);
        PERFORM pg_sleep(0.05);
    END LOOP;
END $$;
SELECT count(*) AS calls_waiting FROM pg_locks WHERE relation = 'rowbranch.layer_seq'::regclass AND NOT granted;
COMMIT;
\! for i in $(seq 100); do test -s $ROWBRANCH_SCRATCH.taken && break; sleep 0.1; done; cat $ROWBRANCH_SCRATCH.taken; rm -f $ROWBRANCH_SCRATCH.*
SET rowbranch.branch = 'u';
SELECT pk, session_row ->> 'other' AS on_the_branch, branch_row ->> 'other' AS on_main FROM rowbranch.conflicts_from('main');
RESET rowbranch.branch;

CREATE TABLE in_one (id integer PRIMARY KEY, v text);
INSERT INTO in_one VALUES (1, 'made'), (2, 'made'), (3, 'made');
SELECT rowbranch.enable('in_one');
SELECT rowbranch.create_branch('whole');
UPDATE in_one SET v = 'main' WHERE id = 3;
BEGIN;
SET LOCAL rowbranch.branch = 'whole';
UPDATE in_one SET v = 'first' WHERE id < 3;
SELECT rowbranch.merge_from('main') AS rows_the_branch_took;
SELECT rowbranch.create_branch('over_whole', 'whole');
SET LOCAL rowbranch.branch = 'main';
SELECT rowbranch.merge_from('whole') AS rows_main_took;
SET LOCAL rowbranch.branch = 'whole';
UPDATE in_one SET v = 'second' WHERE id = 1;
DELETE FROM in_one WHERE id = 2;
COMMIT;
SELECT pk, op, old_row ->> 'v' AS v_was, new_row ->> 'v' AS v FROM rowbranch.diff('whole');
SET rowbranch.branch = 'over_whole';
SELECT * FROM in_one ORDER BY id;
RESET rowbranch.branch;
SELECT rowbranch.merge_from('whole') AS rows_main_took;
SELECT * FROM in_one ORDER BY id;

SELECT rowbranch.create_branch('lower');
SELECT rowbranch.create_branch('upper', 'lower');
SET rowbranch.branch = 'lower';
SELECT rowbranch.merge_from('main') AS nothing_yet;
SET rowbranch.branch = 'upper';
UPDATE in_one SET v = 'upper' WHERE id = 3;
SET rowbranch.branch = 'lower';
SELECT rowbranch.merge_from('upper') AS rows_lower_took;
UPDATE in_one SET v = 'main' WHERE id = 3;
SELECT rowbranch.merge_from('main') AS nothing_again;
SET rowbranch.branch = 'upper';
SELECT rowbranch.merge_from('lower') AS rows_upper_took;
SELECT * FROM in_one ORDER BY id;
RESET rowbranch.branch;

CREATE TABLE large (id integer PRIMARY KEY, v integer);
INSERT INTO large SELECT n, n FROM generate_series(1, 20000) AS n;
SELECT rowbranch.enable('large');
VACUUM ANALYZE large;
SELECT rowbranch.create_branch('of_large');
UPDATE large SET v = 0 WHERE id = 5;
SET rowbranch.branch = 'of_large';
BEGIN;
SELECT seq_scan AS scans_before FROM pg_stat_xact_user_tables WHERE relname = 'large' \gset
SELECT rowbranch.merge_from('main') AS rows_taken;
SELECT seq_scan - :scans_before AS whole_reads_of_large FROM pg_stat_xact_user_tables WHERE relname = 'large';
COMMIT;
RESET rowbranch.branch;

CREATE TABLE kept_rows (id integer PRIMARY KEY, v text);
INSERT INTO kept_rows VALUES (1, 'main'), (2, 'main');
SELECT rowbranch.enable('kept_rows');
SELECT rowbranch.create_branch('keeper'), rowbranch.create_branch('made_before', 'keeper');
SET rowbranch.branch = 'keeper';
UPDATE kept_rows SET v = 'keeper' WHERE id = 1;
BEGIN;
SELECT rowbranch.merge_from('main') AS rows_taken;
SELECT rowbranch.create_branch('made_after', 'keeper');
UPDATE kept_rows SET v = 'later' WHERE id = 1;
COMMIT;
SELECT * FROM kept_rows ORDER BY id;
SET rowbranch.branch = 'made_after';
SELECT * FROM kept_rows ORDER BY id;
SET rowbranch.branch = 'made_before';
SELECT * FROM kept_rows ORDER BY id;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch(name) FROM unnest(ARRAY['of_large', 'upper', 'lower', 'over_whole', 'whole', 'sibling', 'over_u', 'u']) AS name;
DO $$
DECLARE
    left_over text;
BEGIN
    FOR left_over IN SELECT b.name FROM rowbranch.branch_list b ORDER BY cardinality(b.layers_under) DESC LOOP
        PERFORM rowbranch.drop_branch(left_over);
    END LOOP;
END
$$;
DROP TABLE goods, tagged, untouched, in_one, large, kept_rows CASCADE;
DROP OWNED BY regress_rb_taker;
DROP ROLE regress_rb_taker;
\set VERBOSITY default
