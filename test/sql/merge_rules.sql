\set VERBOSITY terse
SELECT current_database() AS home \gset
CREATE DATABASE regress_rb_ruled;
CREATE DATABASE regress_rb_restored;
\c regress_rb_ruled
\setenv PGDATABASE regress_rb_ruled
CREATE EXTENSION pg_rowbranch;
CREATE FUNCTION touch() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    NEW.updated_at := current_setting('regress.clock');
    RETURN NEW;
END $$;
CREATE TABLE doc (gone integer, id integer PRIMARY KEY, title text, body text, updated_at integer DEFAULT 0, long integer GENERATED ALWAYS AS (length(title)) STORED);
ALTER TABLE doc DROP COLUMN gone;
CREATE TRIGGER touch BEFORE UPDATE ON doc FOR EACH ROW EXECUTE FUNCTION touch();
CREATE TABLE left_out (id integer PRIMARY KEY, seen integer);
INSERT INTO doc (id, title, body) SELECT n, 't' || n, 'b' || n FROM generate_series(1, 9) n;

SELECT rowbranch.set_merge_rule('doc', 'updated_at', 'mine');
SELECT rowbranch.enable('doc'), rowbranch.enable('left_out');
SELECT rowbranch.set_merge_rule('doc', 'id', 'mine');
SELECT rowbranch.set_merge_rule('doc', 'long', 'mine');
SELECT rowbranch.set_merge_rule('doc', 'gone', 'mine');
\set VERBOSITY default
SELECT rowbranch.set_merge_rule('doc', 'body', 'greatest');
\set VERBOSITY terse
CREATE ROLE regress_rb_ruler;
GRANT USAGE ON SCHEMA rowbranch TO regress_rb_ruler;
GRANT ALL ON doc TO regress_rb_ruler;
SET ROLE regress_rb_ruler;
SELECT rowbranch.set_merge_rule('doc', 'updated_at', 'mine');
RESET ROLE;
ALTER TABLE left_out OWNER TO regress_rb_ruler;
SET ROLE regress_rb_ruler;
SELECT rowbranch.set_merge_rule('left_out', 'seen', 'mine');
RESET ROLE;
SELECT rowbranch.set_merge_rule('doc', 'updated_at', 'mine'), rowbranch.set_merge_rule('doc', 'body', 'mine');
SELECT rowbranch.set_merge_rule('doc', 'updated_at', 'mine'), rowbranch.set_merge_rule('doc', 'body', NULL);
SELECT * FROM rowbranch.merge_rules() ORDER BY tbl, column_name;

SELECT rowbranch.create_branch('b');
SET regress.clock = 1;
UPDATE doc SET body = 'main' WHERE id = 1;
UPDATE doc SET title = 'main' WHERE id = 2;
UPDATE doc SET title = title WHERE id IN (3, 4, 8);
UPDATE doc SET title = 'main' WHERE id = 5;
DELETE FROM doc WHERE id IN (6, 7);
INSERT INTO doc VALUES (10, 'new', 'new', 1), (11, 'main', 'new', 1);
SET rowbranch.branch = 'b';
SET regress.clock = 2;
UPDATE doc SET title = 'b' WHERE id IN (1, 2, 7);
UPDATE doc SET title = title WHERE id IN (3, 5, 6);
DELETE FROM doc WHERE id = 4;
INSERT INTO doc VALUES (10, 'new', 'new', 2), (11, 'b', 'new', 2);

SELECT pk, columns FROM rowbranch.conflicts_from('main') ORDER BY pk;
SELECT rowbranch.merge_from('main');
SET regress.clock = 3;
SELECT rowbranch.resolve('main', 'doc', pk, 'theirs') FROM rowbranch.conflicts_from('main') WHERE pk <> '{"id": 7}';
SELECT rowbranch.resolve('main', 'doc', '{"id": 7}', 'mine');
SELECT pk, columns FROM rowbranch.conflicts_from('main') ORDER BY pk;
RESET rowbranch.branch;
SET regress.clock = 4;
SELECT pk, columns FROM rowbranch.conflicts('b') ORDER BY pk;
SELECT rowbranch.resolve('b', 'doc', '{"id": 7}', 'theirs');
BEGIN;
SELECT rowbranch.merge('b') AS rows_listed;
SELECT id, title, body, updated_at FROM doc ORDER BY id;
ROLLBACK;
BEGIN;
SELECT rowbranch.merge_from('b') AS rows_main_took;
SELECT id, title, body, updated_at FROM doc ORDER BY id;
ROLLBACK;
SET rowbranch.branch = 'b';
SELECT rowbranch.merge_from('main') AS rows_b_took;
SELECT id, title, body, updated_at FROM doc ORDER BY id;
SELECT pk, op, old_row ->> 'updated_at' AS was_updated_at, new_row ->> 'updated_at' AS updated_at FROM rowbranch.diff('b') ORDER BY pk;
SELECT rowbranch.merge_from('main') AS again;
RESET rowbranch.branch;
SELECT rowbranch.merge('b') AS rows_listed;
SELECT id, title, body, updated_at FROM doc ORDER BY id;

GRANT EXECUTE ON FUNCTION rowbranch.merge_from(text) TO regress_rb_ruler;
REVOKE ALL ON doc FROM regress_rb_ruler;
GRANT SELECT, UPDATE (body) ON doc TO regress_rb_ruler;
SET regress.clock = 5;
UPDATE doc SET title = title WHERE id = 8;
SET rowbranch.branch = 'b';
SET regress.clock = 6;
UPDATE doc SET title = title WHERE id IN (8, 9);
SET ROLE regress_rb_ruler;
SELECT rowbranch.merge_from('main') AS rows_b_took;
RESET ROLE;
RESET rowbranch.branch;
DELETE FROM doc WHERE id = 9;
SET rowbranch.branch = 'b';
SET ROLE regress_rb_ruler;
SELECT rowbranch.merge_from('main');
RESET ROLE;

SELECT rowbranch.create_branch('c', 'b');
SET regress.clock = 7;
UPDATE doc SET body = 'b' WHERE id IN (1, 2);
SET rowbranch.branch = 'c';
SET regress.clock = 8;
UPDATE doc SET title = 'c' WHERE id = 1;
UPDATE doc SET title = title WHERE id = 3;
SET rowbranch.branch = 'b';
DELETE FROM doc WHERE id = 3;
SELECT rowbranch.merge('c') AS rows_listed;
SELECT id, title, body, updated_at FROM doc WHERE id <= 3 ORDER BY id;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('c');
SELECT rowbranch.merge('b') AS rows_listed;

\echo == a rule changes between the calls that go by it, not while one runs
SELECT '/tmp/rowbranch_merge_rules_' || pg_backend_pid() AS scratch \gset
\setenv ROWBRANCH_SCRATCH :scratch
\setenv ASIDE 'answer=$ROWBRANCH_SCRATCH.$1; shift; psql -X -q -At -v VERBOSITY=terse "$@" > $answer.part 2>&1; mv $answer.part $answer'
\setenv ANSWERS 'for call in "$@"; do for i in $(seq 200); do test -e $ROWBRANCH_SCRATCH.$call && break; sleep 0.1; done; echo "$call:"; cat $ROWBRANCH_SCRATCH.$call; rm -f $ROWBRANCH_SCRATCH.$call; done'
CREATE FUNCTION waiters(expected integer) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE
    waiting bigint;
BEGIN
    FOR attempt IN 1..200 LOOP
        SELECT count(DISTINCT pid) INTO waiting FROM pg_locks WHERE locktype = 'relation' AND NOT granted;
        EXIT WHEN waiting >= expected;
        PERFORM pg_sleep(0.05);
    END LOOP;
    RETURN waiting;
END $$;
DELETE FROM doc WHERE id = 1;
SET rowbranch.branch = 'b';
SET regress.clock = 9;
UPDATE doc SET title = title WHERE id = 1;
BEGIN;
SELECT rowbranch.merge_from('main') AS rows_b_took;
\! sh -c "$ASIDE" - taken_back -c "SELECT rowbranch.set_merge_rule('doc', 'updated_at', NULL)" &
SELECT waiters(1);
ROLLBACK;
\! sh -c "$ANSWERS" - taken_back
SELECT columns, branch_row FROM rowbranch.conflicts_from('main');
BEGIN;
SELECT rowbranch.set_merge_rule('doc', 'updated_at', 'mine');
\! sh -c "$ASIDE" - merge_from -c "BEGIN" -c "SELECT rowbranch.merge_from('b')" -c "ROLLBACK" &
\! sh -c "$ASIDE" - merge -c "BEGIN" -c "SELECT rowbranch.merge('b')" -c "ROLLBACK" &
\! sh -c "$ASIDE" - resolve -c "SET rowbranch.branch = 'b'" -c "SELECT rowbranch.resolve('main', 'doc', '{\"id\": 1}', 'theirs')" &
SELECT waiters(3);
COMMIT;
\! sh -c "$ANSWERS" - merge_from merge resolve
RESET rowbranch.branch;
DROP FUNCTION waiters(integer);
SELECT rowbranch.drop_branch('b');

CREATE TABLE seen_page (id integer PRIMARY KEY, title text, seen integer);
INSERT INTO seen_page VALUES (1, 'one', 0), (2, 'two', 0);
SELECT rowbranch.enable('seen_page'), rowbranch.set_merge_rule('seen_page', 'seen', 'mine'), rowbranch.create_branch('b'), rowbranch.create_branch('over_b', 'b');
SET rowbranch.branch = 'over_b';
DELETE FROM seen_page WHERE id = 1;
UPDATE seen_page SET title = 'over b' WHERE id = 2;
SET rowbranch.branch = 'b';
UPDATE seen_page SET seen = 1;
SELECT rowbranch.merge_from('over_b');
SELECT * FROM seen_page;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('over_b'), rowbranch.drop_branch('b');
DROP TABLE seen_page;

ALTER TABLE doc RENAME updated_at TO changed_at;
ALTER TABLE doc RENAME TO page;
CREATE SCHEMA elsewhere;
ALTER TABLE page SET SCHEMA elsewhere;
ALTER TABLE elsewhere.page ALTER changed_at TYPE bigint;
SELECT * FROM rowbranch.merge_rules() ORDER BY tbl, column_name;
SELECT rowbranch.disable('elsewhere.page');
\! pg_dump -N rowbranch_storage -T left_out | psql -X -q -v ON_ERROR_STOP=1 -d regress_rb_restored > /dev/null
SELECT rowbranch.enable('elsewhere.page');
SELECT * FROM rowbranch.merge_rules() ORDER BY tbl, column_name;
ALTER TABLE elsewhere.page DROP changed_at;
DROP TABLE left_out;
SELECT * FROM rowbranch.merge_rule_list;
DROP TABLE elsewhere.page;

\c regress_rb_restored
SELECT * FROM rowbranch.merge_rules();
SELECT r.attnum = a.attnum AS is_the_number_of_the_column FROM rowbranch.merge_rule_list r JOIN pg_attribute a ON a.attrelid = 'elsewhere.page'::regclass AND a.attname = 'changed_at';
\c :home
DROP DATABASE regress_rb_ruled;
DROP DATABASE regress_rb_restored;
DROP ROLE regress_rb_ruler;
\set VERBOSITY default
