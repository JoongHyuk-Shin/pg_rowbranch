\set VERBOSITY terse
\setenv PGDATABASE :DBNAME
CREATE TABLE gear (gone integer, id integer, note text, kind text, qty integer, price integer, worth integer GENERATED ALWAYS AS (qty * price) STORED, PRIMARY KEY (kind, id));
CREATE TABLE rack (id integer PRIMARY KEY, a integer, b integer, made integer GENERATED ALWAYS AS IDENTITY);
ALTER TABLE gear DROP COLUMN gone;
INSERT INTO gear (kind, id, qty, price, note) SELECT 'k', n, n * 10, 2, CASE WHEN n = 9 THEN repeat(md5('wide'), 2000) ELSE 'made' END FROM generate_series(1, 30) AS n;
INSERT INTO rack (id, a, b) SELECT n, n, n FROM generate_series(1, 5) AS n;
SELECT rowbranch.enable('gear'), rowbranch.enable('rack');
SELECT layer AS layer_of_gear FROM rowbranch.enabled WHERE relid = 'gear'::regclass \gset
SELECT rowbranch.create_branch('b');

UPDATE gear SET note = 'main' WHERE id IN (1, 2);
UPDATE gear SET qty = 91 WHERE id = 9;
UPDATE rack SET a = 100 WHERE id = 1;
SET rowbranch.branch = 'b';
UPDATE gear SET qty = 111 WHERE id = 1;
UPDATE gear SET price = 9 WHERE id = 9;
UPDATE rack SET b = 200 WHERE id = 1;
SELECT tbl, pk, columns FROM rowbranch.conflicts_from('main');
SELECT rowbranch.merge_from('main') AS rows_b_took;
SELECT id, qty, price, left(note, 9) AS note, worth, length(note) AS long FROM gear WHERE id IN (1, 2, 9) ORDER BY id;
SELECT id, a, b FROM rack WHERE id = 1;
UPDATE gear SET price = 3 WHERE id = 2;
RESET rowbranch.branch;
SELECT tbl, pk, columns FROM rowbranch.conflicts('b');
UPDATE gear SET qty = 22 WHERE id = 2;
SELECT rowbranch.merge_from('b') AS rows_main_took;
SELECT id, qty, price, left(note, 9) AS note, worth, length(note) AS long FROM gear WHERE id IN (1, 2, 9) ORDER BY id;
SELECT id, a, b FROM rack WHERE id = 1;
SELECT rowbranch.merge_from('b') AS again;

UPDATE gear SET qty = 1000 + id, note = 'main' WHERE id IN (3, 4, 5, 6);
SET rowbranch.branch = 'b';
UPDATE gear SET qty = 2000 + id, price = 9 WHERE id IN (3, 4, 5, 6);
SELECT pk, columns, session_row, branch_row FROM rowbranch.conflicts_from('main') ORDER BY pk;
SELECT rowbranch.merge_from('main');
SELECT rowbranch.resolve('main', 'gear', '{"id": 3, "kind": "k"}', 'mine');
SELECT rowbranch.resolve('main', 'gear', '{"id": 4, "kind": "k"}', 'theirs');
SELECT id, qty, price, note FROM gear WHERE id IN (3, 4) ORDER BY id;
SELECT rowbranch.merge_from('main');
RESET rowbranch.branch;
SELECT rowbranch.resolve('b', 'gear', '{"id": 5, "kind": "k"}', 'mine');
SELECT rowbranch.resolve('b', 'gear', '{"id": 6, "kind": "k"}', 'theirs');
SELECT id, qty, price, note FROM gear WHERE id IN (5, 6) ORDER BY id;
SELECT pk, columns FROM rowbranch.conflicts('b') ORDER BY pk;
SELECT rowbranch.merge_from('b');
SELECT rowbranch.resolve('b', 'gear', '{"id": 3, "kind": "k"}', 'theirs');
SELECT rowbranch.merge_from('b') AS rows_main_took;
SELECT id, qty, price, note, worth FROM gear WHERE id BETWEEN 3 AND 6 ORDER BY id;
SET rowbranch.branch = 'b';
SELECT rowbranch.merge_from('main') AS rows_b_took;
SELECT id, qty, price, note, worth FROM gear WHERE id BETWEEN 3 AND 6 ORDER BY id;
RESET rowbranch.branch;
SELECT count(*) AS decisions_left FROM rowbranch.decisions;

UPDATE gear SET qty = 77, note = 'main' WHERE id = 7;
UPDATE gear SET qty = 88, note = 'main' WHERE id = 8;
UPDATE gear SET note = NULL WHERE id = 10;
UPDATE gear SET qty = NULL WHERE id = 11;
UPDATE gear SET qty = 1, note = NULL WHERE id = 14;
DELETE FROM gear WHERE id = 12;
UPDATE gear SET note = 'main' WHERE id = 13;
INSERT INTO gear (kind, id, qty, price, note) VALUES ('new', 1, 1, 1, 'main'), ('new', 2, 1, 1, 'same');
SET rowbranch.branch = 'b';
UPDATE gear SET qty = 77, price = 5 WHERE id = 7;
UPDATE gear SET qty = 88 WHERE id = 8;
UPDATE gear SET qty = NULL WHERE id = 10;
UPDATE gear SET qty = 5, note = NULL WHERE id = 11;
UPDATE gear SET price = 1, note = NULL WHERE id = 14;
UPDATE gear SET qty = 99 WHERE id = 12;
DELETE FROM gear WHERE id = 13;
INSERT INTO gear (kind, id, qty, price, note) VALUES ('new', 1, 1, 1, 'b'), ('new', 2, 1, 1, 'same');
SELECT pk, columns, session_row IS NULL AS mine_gone, branch_row IS NULL AS theirs_gone FROM rowbranch.conflicts_from('main') ORDER BY pk;
SELECT rowbranch.resolve('main', 'gear', pk, 'theirs') FROM rowbranch.conflicts_from('main');
SELECT rowbranch.merge_from('main') AS rows_b_took;
SELECT kind, id, qty, price, note FROM gear WHERE id IN (7, 8, 10, 11, 12, 13, 14) OR kind = 'new' ORDER BY kind, id;
RESET rowbranch.branch;
SELECT id, rb_dead FROM :layer_of_gear ORDER BY id;
SELECT rowbranch.merge_from('b') AS rows_main_took;
SELECT kind, id, qty, price, note FROM gear WHERE id IN (7, 8, 10, 11, 12, 13, 14) OR kind = 'new' ORDER BY kind, id;

SELECT rowbranch.create_branch('c', 'b');
SET rowbranch.branch = 'b';
UPDATE gear SET note = 'b' WHERE id IN (15, 16);
SET rowbranch.branch = 'c';
UPDATE gear SET qty = 1500 + id WHERE id IN (15, 16);
SET rowbranch.branch = 'b';
SELECT rowbranch.merge('c') AS rows_listed;
SELECT id, qty, price, note, worth FROM gear WHERE id IN (15, 16) ORDER BY id;
SET rowbranch.branch = 'c';
SELECT id, qty, price, note, worth FROM gear WHERE id IN (15, 16) ORDER BY id;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('c');
SELECT rowbranch.merge_from('b') AS rows_main_took;

UPDATE rack SET made = DEFAULT WHERE id = 2;
SET rowbranch.branch = 'b';
UPDATE rack SET b = 20 WHERE id = 2;
SELECT rowbranch.merge_from('main');
RESET rowbranch.branch;
SELECT rowbranch.merge_from('b') AS rows_main_took;

CREATE ROLE regress_rb_combiner;
GRANT USAGE ON SCHEMA rowbranch TO regress_rb_combiner;
GRANT EXECUTE ON FUNCTION rowbranch.merge_from(text) TO regress_rb_combiner;
GRANT SELECT, UPDATE (note) ON gear TO regress_rb_combiner;
GRANT SELECT ON rack TO regress_rb_combiner;
SELECT rowbranch.merge('b') AS rows_listed;
UPDATE gear SET note = 'main' WHERE id = 17;
SET rowbranch.branch = 'b';
UPDATE gear SET qty = 1700 WHERE id = 17;
SET ROLE regress_rb_combiner;
SELECT rowbranch.merge_from('main') AS rows_b_took;
RESET ROLE;
SELECT id, qty, price, note, worth FROM gear WHERE id = 17;
RESET rowbranch.branch;
SET ROLE regress_rb_combiner;
SELECT rowbranch.merge_from('b');
RESET ROLE;
UPDATE gear SET price = 17 WHERE id = 17;
SET rowbranch.branch = 'b';
SET ROLE regress_rb_combiner;
SELECT rowbranch.merge_from('main');
RESET ROLE;
SELECT rowbranch.merge_from('main') AS rows_b_took;
UPDATE gear SET note = 'both' WHERE id = 24;
RESET rowbranch.branch;
UPDATE gear SET note = 'both', price = 24 WHERE id = 24;
SET rowbranch.branch = 'b';
SET ROLE regress_rb_combiner;
SELECT rowbranch.merge_from('main');
RESET ROLE;
SELECT rowbranch.merge_from('main') AS rows_b_took;
RESET rowbranch.branch;

CREATE TABLE axle (id integer PRIMARY KEY, note text, qty integer);
CREATE TABLE beside_axle (LIKE axle);
INSERT INTO axle SELECT n FROM generate_series(1, 3) n;
INSERT INTO beside_axle SELECT * FROM axle WHERE id = 1;
SELECT rowbranch.enable('axle');
SELECT rowbranch.create_branch('b_axle');
UPDATE axle SET note = 'main';
SET rowbranch.branch = 'b_axle';
UPDATE axle SET qty = 1800;
RESET rowbranch.branch;
CREATE RULE keep_out AS ON UPDATE TO axle DO INSTEAD UPDATE beside_axle SET qty = NEW.qty WHERE id = OLD.id RETURNING beside_axle.*;
SET statement_timeout = '20s';
SELECT rowbranch.merge_from('b_axle');
RESET statement_timeout;
DROP RULE keep_out ON axle;
SELECT rowbranch.merge_from('b_axle');
SELECT * FROM axle ORDER BY id;
SELECT rowbranch.drop_branch('b_axle');
SELECT rowbranch.merge_from('b') AS rows_main_took;

CREATE PROCEDURE commit_once_waited_for() LANGUAGE plpgsql AS $$
BEGIN
    FOR attempt IN 1..200 LOOP
        EXIT WHEN EXISTS (SELECT 1 FROM pg_locks WHERE locktype = 'transactionid' AND NOT granted AND transactionid = pg_current_xact_id()::xid);
        PERFORM pg_sleep(0.05);
    END LOOP;
END $$;
CREATE PROCEDURE wait_for_the_writer() LANGUAGE plpgsql AS $$
BEGIN
    FOR attempt IN 1..200 LOOP
        EXIT WHEN EXISTS (SELECT 1 FROM pg_locks l WHERE l.relation = 'gear'::regclass AND l.mode = 'RowExclusiveLock' AND l.granted AND l.pid <> pg_backend_pid());
        PERFORM pg_sleep(0.05);
    END LOOP;
END $$;
SET rowbranch.branch = 'b';
UPDATE gear SET qty = 5000 + id WHERE id BETWEEN 20 AND 23;
RESET rowbranch.branch;
UPDATE gear SET note = 'main' WHERE id = 22;
\! psql -X -q -At -c "BEGIN" -c "UPDATE gear SET note = 'meanwhile' WHERE id = 21" -c "CALL commit_once_waited_for()" -c "COMMIT" &
CALL wait_for_the_writer();
SELECT rowbranch.merge_from('b') AS rows_main_took;
SELECT id, qty, price, note, worth FROM gear WHERE id BETWEEN 20 AND 23 ORDER BY id;
SET rowbranch.branch = 'b';
UPDATE gear SET qty = 6000 + id, price = 3 WHERE id BETWEEN 20 AND 23;
RESET rowbranch.branch;
UPDATE gear SET note = 'main again' WHERE id = 22;
\! psql -X -q -At -c "BEGIN" -c "UPDATE gear SET qty = 0 WHERE id = 22" -c "CALL commit_once_waited_for()" -c "COMMIT" &
CALL wait_for_the_writer();
SELECT rowbranch.merge_from('b');
SELECT id, qty, price, note FROM gear WHERE id BETWEEN 20 AND 23 ORDER BY id;
SELECT pk, columns FROM rowbranch.conflicts_from('b');
SELECT rowbranch.drop_branch('b');
DROP PROCEDURE commit_once_waited_for(), wait_for_the_writer();
SELECT rowbranch.disable('axle');
DROP TABLE gear, rack, axle, beside_axle;
DROP OWNED BY regress_rb_combiner;
DROP ROLE regress_rb_combiner;
\set VERBOSITY default
