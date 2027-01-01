\set VERBOSITY terse
\setenv PGDATABASE :DBNAME
SET client_min_messages = warning;
CREATE EXTENSION IF NOT EXISTS pg_rowbranch;
RESET client_min_messages;
CREATE FUNCTION touch() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    NEW.touched := OLD.touched + 1;
    RETURN NEW;
END $$;
CREATE TABLE stock (id integer PRIMARY KEY, on_hand integer, note text, touched integer DEFAULT 0, doubled integer GENERATED ALWAYS AS (on_hand * 2) STORED);
CREATE TRIGGER touch BEFORE UPDATE ON stock FOR EACH ROW EXECUTE FUNCTION touch();
INSERT INTO stock SELECT n, 10, 'made' FROM generate_series(1, 9) n;
UPDATE stock SET on_hand = NULL WHERE id = 5;
SELECT rowbranch.enable('stock');
SELECT rowbranch.set_merge_rule('stock', 'on_hand', 'sum'), rowbranch.set_merge_rule('stock', 'touched', 'mine');
SELECT * FROM rowbranch.merge_rules() ORDER BY column_name;

\echo == each side sells
SELECT rowbranch.create_branch('w');
UPDATE stock SET on_hand = on_hand - 1 WHERE id IN (1, 2, 3, 4, 7);
UPDATE stock SET note = 'main' WHERE id IN (3, 4);
UPDATE stock SET on_hand = 8 WHERE id = 5;
UPDATE stock SET on_hand = NULL WHERE id = 6;
DELETE FROM stock WHERE id = 8;
INSERT INTO stock VALUES (20, 5, 'new'), (21, 5, 'new');
SET rowbranch.branch = 'w';
UPDATE stock SET on_hand = on_hand - 1 WHERE id IN (1, 6, 8);
UPDATE stock SET on_hand = on_hand - 2 WHERE id IN (2, 3, 4);
UPDATE stock SET note = 'w' WHERE id IN (3, 4);
UPDATE stock SET on_hand = 7 WHERE id = 5;
DELETE FROM stock WHERE id = 7;
INSERT INTO stock VALUES (20, 5, 'new'), (21, 4, 'new');
RESET rowbranch.branch;
SELECT pk, columns FROM rowbranch.conflicts_from('w') ORDER BY pk;
SELECT rowbranch.resolve('w', 'stock', '{"id": 1}', 'theirs');
SELECT count(rowbranch.resolve('w', 'stock', pk, CASE WHEN pk IN ('{"id": 3}', '{"id": 7}') THEN 'mine' ELSE 'theirs' END)) FROM rowbranch.conflicts_from('w');
SELECT * FROM stock ORDER BY id;
UPDATE stock SET on_hand = on_hand - 3 WHERE id = 8;
BEGIN;
SELECT rowbranch.merge('w') AS rows_listed;
SELECT * FROM stock ORDER BY id;
ROLLBACK;
SELECT rowbranch.merge_from('w') AS rows_main_took;
SELECT * FROM stock ORDER BY id;
SELECT rowbranch.merge_from('w') AS again;

\echo == both go on, and the changes go both ways
UPDATE stock SET on_hand = on_hand - 1 WHERE id IN (1, 2, 9);
SET rowbranch.branch = 'w';
UPDATE stock SET on_hand = on_hand - 1 WHERE id IN (1, 3, 9);
SELECT rowbranch.create_branch('over_w', 'w');
UPDATE stock SET on_hand = on_hand - 1 WHERE id = 1;
SET rowbranch.branch = 'over_w';
UPDATE stock SET on_hand = on_hand - 1 WHERE id = 1;
SET rowbranch.branch = 'w';
SELECT rowbranch.merge_from('main') AS rows_w_took;
SELECT id, on_hand, note FROM stock WHERE id IN (1, 2, 3, 9) ORDER BY id;
SELECT pk, old_row ->> 'on_hand' AS was, new_row ->> 'on_hand' AS is_now FROM rowbranch.diff('w') WHERE new_row ->> 'on_hand' <> old_row ->> 'on_hand' ORDER BY pk;
SELECT rowbranch.merge_from('main') AS again;
SELECT rowbranch.merge('over_w') AS rows_listed;
SELECT on_hand FROM stock WHERE id = 1;
RESET rowbranch.branch;
SELECT rowbranch.create_branch('beside_w');
SET rowbranch.branch = 'beside_w';
UPDATE stock SET on_hand = on_hand + 5 WHERE id = 1;
RESET rowbranch.branch;
SELECT rowbranch.merge('w') AS rows_listed;
SELECT rowbranch.merge('beside_w') AS rows_listed;
SELECT id, on_hand, note FROM stock WHERE id < 4 ORDER BY id;
SELECT rowbranch.drop_branch('over_w'), rowbranch.drop_branch('beside_w');

\echo == a rule taken back, one that cannot be followed for a while, and one set between two merges
SELECT rowbranch.merge('w') AS rows_listed;
UPDATE stock SET on_hand = on_hand - 1 WHERE id < 3;
SET rowbranch.branch = 'w';
UPDATE stock SET on_hand = on_hand - id WHERE id < 3;
RESET rowbranch.branch;
SELECT rowbranch.set_merge_rule('stock', 'on_hand', NULL);
SELECT pk, columns FROM rowbranch.conflicts_from('w');
SELECT rowbranch.set_merge_rule('stock', 'on_hand', 'sum');
CREATE UNIQUE INDEX stock_with_on_hand ON stock (id) INCLUDE (on_hand);
SELECT count(*) FROM rowbranch.conflicts_from('w');
CREATE UNIQUE INDEX stock_by_on_hand ON stock (on_hand, id);
SELECT column_name FROM rowbranch.merge_rules() WHERE rule = 'sum';
\set VERBOSITY default
\set SHOW_CONTEXT never
SELECT rowbranch.merge('w');
\set VERBOSITY terse
SELECT rowbranch.merge_from('w');
SELECT count(*) FROM rowbranch.conflicts('w');
SELECT count(*) FROM rowbranch.conflicts_from('w');
SELECT rowbranch.resolve('w', 'stock', '{"id": 1}', 'undecided');
SET rowbranch.branch = 'w';
SELECT rowbranch.merge_from('main');
RESET rowbranch.branch;
SELECT count(*) FROM rowbranch.diff('w');
DROP INDEX stock_with_on_hand, stock_by_on_hand;
SELECT id, on_hand FROM stock WHERE id < 3 ORDER BY id;
SELECT rowbranch.merge('w') AS rows_listed;
SELECT id, on_hand FROM stock WHERE id < 3 ORDER BY id;

\echo == a decision about another column, through an ALTER TABLE
ALTER TABLE stock DROP doubled;
UPDATE stock SET on_hand = on_hand - 1, note = 'main again' WHERE id < 3;
SET rowbranch.branch = 'w';
UPDATE stock SET on_hand = on_hand - 2, note = 'w again' WHERE id < 3;
RESET rowbranch.branch;
SELECT count(rowbranch.resolve('w', 'stock', pk, 'mine')) FROM rowbranch.conflicts_from('w');
SET rowbranch.branch = 'w';
UPDATE stock SET note = note WHERE id < 3;
RESET rowbranch.branch;
BEGIN;
ALTER TABLE stock ALTER on_hand TYPE bigint;
SELECT pk, columns FROM rowbranch.conflicts_from('w');
SELECT rowbranch.merge('w') AS rows_listed;
SELECT id, on_hand, note FROM stock WHERE id < 3 ORDER BY id;
ROLLBACK;
BEGIN;
ALTER TABLE stock ALTER on_hand TYPE text;
SAVEPOINT altered;
\set VERBOSITY default
SELECT count(*) FROM rowbranch.conflicts_from('w');
\set VERBOSITY terse
ROLLBACK TO altered;
SELECT rowbranch.set_merge_rule('stock', 'on_hand', NULL);
SELECT pk, columns FROM rowbranch.conflicts_from('w') ORDER BY pk;
ROLLBACK;
SET rowbranch.branch = 'w';
UPDATE stock SET on_hand = on_hand - 1 WHERE id = 2;
RESET rowbranch.branch;
SELECT pk, columns FROM rowbranch.conflicts_from('w');
SELECT rowbranch.drop_branch('w');

\echo == a merge that waited for another session adds to what that session left
SELECT '/tmp/rowbranch_merge_sums_' || pg_backend_pid() AS scratch \gset
\setenv ROWBRANCH_SCRATCH :scratch
CREATE FUNCTION waits_for_a_row() RETURNS boolean LANGUAGE plpgsql AS $$
BEGIN
    FOR attempt IN 1..200 LOOP
        IF EXISTS (SELECT 1 FROM pg_locks WHERE locktype = 'transactionid' AND NOT granted) THEN
            RETURN true;
        END IF;
        PERFORM pg_sleep(0.05);
    END LOOP;
    RETURN false;
END $$;
CREATE TABLE trolley (id integer PRIMARY KEY, place text, note text);
INSERT INTO trolley VALUES (1, 'left', 'made');
SELECT rowbranch.enable('trolley'), rowbranch.create_branch('w');
SET rowbranch.branch = 'w';
UPDATE stock SET on_hand = on_hand - 7 WHERE id < 3;
UPDATE trolley SET place = 'right';
INSERT INTO stock VALUES (30, 5, 'new');
RESET rowbranch.branch;
SELECT id, on_hand FROM stock WHERE id < 3 ORDER BY id;
\! psql -X -q -At -c "BEGIN" -c "UPDATE stock SET on_hand = on_hand - 40 WHERE id = 1" -c "UPDATE trolley SET note = 'main'" -c "\! touch $ROWBRANCH_SCRATCH.written" -c "SELECT waits_for_a_row()" -c "COMMIT" > $ROWBRANCH_SCRATCH.answer 2>&1 &
\! for i in $(seq 200); do test -e $ROWBRANCH_SCRATCH.written && break; sleep 0.05; done; rm $ROWBRANCH_SCRATCH.written
SELECT rowbranch.merge('w') AS rows_listed;
\! cat $ROWBRANCH_SCRATCH.answer; rm $ROWBRANCH_SCRATCH.answer
SELECT id, on_hand FROM stock WHERE id < 3 ORDER BY id;
SELECT * FROM trolley;
SET rowbranch.branch = 'w';
UPDATE stock SET on_hand = on_hand - 1 WHERE id = 2;
UPDATE trolley SET place = 'middle';
RESET rowbranch.branch;
\! psql -X -q -At -c "BEGIN" -c "UPDATE trolley SET note = 'main again'" -c "\! touch $ROWBRANCH_SCRATCH.written" -c "SELECT waits_for_a_row()" -c "COMMIT" > $ROWBRANCH_SCRATCH.answer 2>&1 &
\! for i in $(seq 200); do test -e $ROWBRANCH_SCRATCH.written && break; sleep 0.05; done; rm $ROWBRANCH_SCRATCH.written
SELECT rowbranch.merge('w') AS rows_listed;
\! cat $ROWBRANCH_SCRATCH.answer; rm $ROWBRANCH_SCRATCH.answer
SELECT * FROM trolley;
DROP TABLE trolley;
CREATE RULE keeps_out AS ON INSERT TO stock DO INSTEAD NOTHING;
ALTER TABLE stock DISABLE RULE keeps_out;
SET rowbranch.branch = 'w';
UPDATE stock SET on_hand = on_hand - 1 WHERE id = 2;
INSERT INTO stock VALUES (31, 5, 'new');
RESET rowbranch.branch;
\! psql -X -q -At -c "BEGIN" -c "INSERT INTO stock VALUES (31, 5, 'new')" -c "\! touch $ROWBRANCH_SCRATCH.written" -c "SELECT waits_for_a_row()" -c "COMMIT" > $ROWBRANCH_SCRATCH.answer 2>&1 &
\! for i in $(seq 200); do test -e $ROWBRANCH_SCRATCH.written && break; sleep 0.05; done; rm $ROWBRANCH_SCRATCH.written
\set VERBOSITY sqlstate
SELECT rowbranch.merge('w');
\set VERBOSITY terse
\! cat $ROWBRANCH_SCRATCH.answer; rm $ROWBRANCH_SCRATCH.answer
SELECT on_hand FROM stock WHERE id = 2;
SELECT rowbranch.merge('w') AS rows_listed;
SELECT on_hand FROM stock WHERE id = 2;
SELECT rowbranch.drop_branch('w');
DROP TABLE stock;

\echo == rows whose sum is refused, and all the others decided at once
CREATE TABLE till (id integer PRIMARY KEY, amount integer, note text);
INSERT INTO till SELECT n, 100, 'made' FROM generate_series(1, 6) n;
CREATE FUNCTION tills() RETURNS text LANGUAGE sql AS $$ SELECT string_agg(concat_ws(' ', id, amount, note), ', ' ORDER BY id) FROM till $$;
SELECT rowbranch.enable('till'), rowbranch.set_merge_rule('till', 'amount', 'sum'), rowbranch.create_branch('w');
SET rowbranch.branch = 'w';
UPDATE till SET amount = amount - 10;
RESET rowbranch.branch;
UPDATE till SET amount = amount - 10 WHERE id = 2;
UPDATE till SET amount = amount - 3 WHERE id = 3;
SELECT count(rowbranch.resolve('w', 'till', jsonb_build_object('id', n), 'refused')) AS refused FROM generate_series(1, 4) n;
SELECT pk, base_row ->> 'amount' AS was, session_row ->> 'amount' AS here, branch_row ->> 'amount' AS there, columns FROM rowbranch.decided_from('w') ORDER BY pk;
SELECT rowbranch.merge_from('w') AS rows_main_took, tills();
SET rowbranch.branch = 'w';
UPDATE till SET amount = amount - 1 WHERE id IN (1, 3, 4);
UPDATE till SET amount = amount - 5, note = 'w' WHERE id > 4;
RESET rowbranch.branch;
UPDATE till SET amount = amount - 2, note = 'main' WHERE id = 5;
DELETE FROM till WHERE id = 6;
SELECT pk, base_row ->> 'amount' AS was, session_row ->> 'amount' AS here, branch_row ->> 'amount' AS there, columns FROM rowbranch.conflicts_from('w') ORDER BY pk;
SELECT rowbranch.merge_from('w');
SELECT rowbranch.resolve('w', 'till', '{"id": 1}', 'refused');
SELECT rowbranch.resolve('w', 'theirs') AS decided;
SELECT tills();
SELECT rowbranch.merge_from('w') AS rows_main_took, tills();
SELECT rowbranch.merge('w') AS rows_listed, tills();
UPDATE till SET amount = amount - 20 WHERE id < 3;
SET rowbranch.branch = 'w';
UPDATE till SET amount = amount - 1 WHERE id = 2;
SELECT count(rowbranch.resolve('main', 'till', jsonb_build_object('id', n), 'refused')) AS refused FROM generate_series(1, 2) n;
RESET rowbranch.branch;
SELECT rowbranch.create_branch('untouched');
UPDATE till SET amount = amount - 1 WHERE id = 6;
SET rowbranch.branch = 'untouched';
SELECT rowbranch.resolve('main', 'till', '{"id": 6}', 'refused');
RESET rowbranch.branch;
BEGIN;
CREATE UNIQUE INDEX till_by_amount ON till (amount, id);
SET LOCAL rowbranch.branch = 'untouched';
SELECT count(*) FROM rowbranch.decided_from('main');
ROLLBACK;
SELECT rowbranch.drop_branch('untouched');
SET rowbranch.branch = 'w';
SELECT rowbranch.merge_from('main') AS rows_w_took, tills();
RESET rowbranch.branch;
UPDATE till SET amount = amount - 3 WHERE id < 3;
SELECT rowbranch.merge('w') AS rows_listed;
SELECT tills();
SET rowbranch.branch = 'w';
UPDATE till SET amount = amount - 1 WHERE id = 1;
RESET rowbranch.branch;
CREATE TABLE beside_till (LIKE till);
CREATE RULE keeps_out AS ON UPDATE TO till DO INSTEAD UPDATE beside_till SET amount = NEW.amount WHERE id = OLD.id RETURNING beside_till.*;
\set VERBOSITY sqlstate
SELECT rowbranch.merge('w');
\set VERBOSITY terse
SELECT rowbranch.drop_branch('w');
DROP TABLE till, beside_till;
DROP FUNCTION tills();

\echo == every type that adds up, and what ends a sum
CREATE DOMAIN regress_rb_pieces AS integer CHECK (VALUE >= 0);
CREATE TABLE tally (
    id integer PRIMARY KEY,
    a_small smallint,
    a_big bigint,
    a_numeric numeric(10, 2),
    a_real real,
    a_double double precision,
    a_price money,
    a_time interval,
    pieces regress_rb_pieces,
    checked integer CHECK (checked >= 0),
    said text,
    is_unique integer UNIQUE,
    of_another integer REFERENCES tally,
    is_excluded integer,
    EXCLUDE (is_excluded WITH =)
);
INSERT INTO tally SELECT n, 100, 100, 100, 100, 100, 100::money, '1 mon 2 days 03:00', 1, 1, 'made', n FROM generate_series(1, 6) n;
SELECT rowbranch.enable('tally');
SELECT count(rowbranch.set_merge_rule('tally', c.name, 'sum')) FROM unnest('{a_small,a_big,a_numeric,a_real,a_double,a_price,a_time,pieces,checked}'::name[]) AS c(name);
\set VERBOSITY default
SELECT rowbranch.set_merge_rule('tally', 'is_unique', 'sum');
SELECT rowbranch.set_merge_rule('tally', 'is_excluded', 'sum');
SELECT rowbranch.set_merge_rule('tally', 'of_another', 'sum');
SELECT rowbranch.set_merge_rule('tally', 'said', 'sum');
\set VERBOSITY terse
SELECT rowbranch.create_branch('w');
UPDATE tally SET a_small = a_small - 2, a_big = a_big - 2, a_numeric = a_numeric - 0.15, a_real = a_real - 0.25, a_double = a_double - 0.2, a_price = a_price - '0.15',
                 a_time = a_time - '1 mon -1 hour', pieces = pieces + 1, checked = checked + 1 WHERE id = 1;
UPDATE tally SET a_double = 1 WHERE id = 2;
SET rowbranch.branch = 'w';
UPDATE tally SET a_small = a_small - 1, a_big = a_big - 1, a_numeric = a_numeric - 0.1, a_real = a_real - 0.5, a_double = a_double - 0.1, a_price = a_price - '0.10',
                 a_time = a_time + '1 day 5 min', pieces = pieces + 1, checked = checked + 1 WHERE id = 1;
UPDATE tally SET a_double = 'NaN' WHERE id = 2;
UPDATE tally SET pieces = 0 WHERE id = 3;
UPDATE tally SET checked = 0 WHERE id = 4;
UPDATE tally SET a_small = 32000 WHERE id = 5;
RESET rowbranch.branch;
SELECT pk, columns FROM rowbranch.conflicts_from('w');
SELECT rowbranch.resolve('w', 'tally', '{"id": 2}', 'mine');
BEGIN;
UPDATE tally SET pieces = 0 WHERE id = 3;
SELECT rowbranch.merge('w');
ROLLBACK;
BEGIN;
UPDATE tally SET checked = 0 WHERE id = 4;
SELECT rowbranch.merge('w');
ROLLBACK;
\set VERBOSITY sqlstate
BEGIN;
UPDATE tally SET a_small = 32000 WHERE id = 5;
SELECT rowbranch.merge('w');
ROLLBACK;
\set VERBOSITY terse
CREATE ROLE regress_rb_teller;
GRANT USAGE ON SCHEMA rowbranch TO regress_rb_teller;
GRANT EXECUTE ON FUNCTION rowbranch.merge(text), rowbranch.merge_from(text) TO regress_rb_teller;
GRANT SELECT, UPDATE ON tally TO regress_rb_teller;
ALTER TABLE tally ENABLE ROW LEVEL SECURITY;
CREATE POLICY not_below ON tally USING (true) WITH CHECK (a_small >= 98);
SET ROLE regress_rb_teller;
SELECT rowbranch.merge('w');
RESET ROLE;
ALTER POLICY not_below ON tally WITH CHECK ((to_jsonb(tally) ->> 'a_small')::integer >= 97);
SET ROLE regress_rb_teller;
SELECT rowbranch.merge('w') AS rows_listed;
RESET ROLE;
UPDATE tally SET a_small = a_small - 2 WHERE id = 6;
SET rowbranch.branch = 'w';
UPDATE tally SET a_small = a_small - 2 WHERE id = 6;
SET ROLE regress_rb_teller;
SELECT rowbranch.merge_from('main');
RESET ROLE;
RESET rowbranch.branch;
\x on
SELECT * FROM tally WHERE id = 1;
\x off
SELECT a_double FROM tally WHERE id = 2;
CREATE UNIQUE INDEX tally_by_a_big ON tally (a_big, id);
GRANT DELETE ON tally TO regress_rb_teller;
GRANT EXECUTE ON FUNCTION rowbranch.drop_branch(text) TO regress_rb_teller;
SET ROLE regress_rb_teller;
SELECT rowbranch.merge('w');
SELECT rowbranch.drop_branch('w');
RESET ROLE;
DROP TABLE tally;
DROP DOMAIN regress_rb_pieces;
DROP OWNED BY regress_rb_teller;
DROP ROLE regress_rb_teller;

\echo == a row deleted here whose sum alone the other side changed, and its children
CREATE TABLE parcel (id integer PRIMARY KEY, items integer);
CREATE TABLE label (id integer PRIMARY KEY, parcel integer REFERENCES parcel ON DELETE CASCADE);
INSERT INTO parcel VALUES (1, 10);
INSERT INTO label VALUES (1, 1);
SELECT rowbranch.enable('parcel'), rowbranch.enable('label'), rowbranch.set_merge_rule('parcel', 'items', 'sum'), rowbranch.create_branch('w');
DELETE FROM parcel;
SET rowbranch.branch = 'w';
UPDATE parcel SET items = items - 1;
RESET rowbranch.branch;
SELECT rowbranch.resolve('w', 'parcel', '{"id": 1}', 'theirs');
SELECT tbl, pk FROM rowbranch.conflicts_from('w');
SELECT rowbranch.resolve('w', 'label', '{"id": 1}', 'theirs');
SELECT rowbranch.merge('w') AS rows_listed;
SELECT items FROM parcel;
SELECT rowbranch.drop_branch('w');
DROP TABLE label, parcel;
DROP FUNCTION touch(), waits_for_a_row();
\set VERBOSITY default
