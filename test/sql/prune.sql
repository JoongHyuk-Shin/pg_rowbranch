\set VERBOSITY terse
\set SHOW_CONTEXT never
SELECT current_user AS boot, current_database() AS home \gset
CREATE DATABASE regress_rb_prune;
\c regress_rb_prune :boot
CREATE EXTENSION pg_rowbranch;
CREATE ROLE regress_rb_keeper;
CREATE ROLE regress_rb_stranger;
CREATE FUNCTION kept(tbl regclass) RETURNS TABLE (of_main bigint, of_branches bigint) LANGUAGE plpgsql AS $$
BEGIN
    RETURN QUERY EXECUTE (SELECT format('SELECT (SELECT count(*) FROM %s), (SELECT count(*) FROM %s)', history, layer_history) FROM rowbranch.enabled WHERE relid = tbl);
END
$$;

\echo == rows that passed through a table without branches
CREATE TABLE job (id integer PRIMARY KEY, body text);
SELECT rowbranch.enable('job');
INSERT INTO job SELECT g, 'work' FROM generate_series(1, 1000) g;
DELETE FROM job WHERE id > 3;
SELECT * FROM kept('job');
SELECT rowbranch.prune('job');
SELECT * FROM kept('job');
SELECT rowbranch.prune('job');
SELECT count(*) FROM job;
UPDATE job SET body = body;
SELECT rowbranch.prune('job') AS once, rowbranch.prune('job') AS once_more;

\echo == a transaction that writes, prunes and makes a tag
BEGIN;
UPDATE job SET body = 'open' WHERE id = 3;
INSERT INTO job VALUES (4, 'added');
SELECT rowbranch.prune('job');
SELECT rowbranch.create_tag('inside');
UPDATE job SET body = 'open no more' WHERE id = 3;
DELETE FROM job WHERE id = 4;
COMMIT;
SET rowbranch.branch = 'inside';
SELECT * FROM job ORDER BY id;
RESET rowbranch.branch;
SELECT rowbranch.drop_tag('inside');

\echo == what a tag and a branch read stays, and what history() shows
SELECT rowbranch.create_tag('monday');
UPDATE job SET body = 'done on tuesday' WHERE id = 1;
SELECT rowbranch.create_tag('tuesday');
UPDATE job SET body = 'done on wednesday' WHERE id = 1;
SELECT rowbranch.create_branch('fix');
UPDATE job SET body = 'done on thursday' WHERE id = 1;
SET rowbranch.branch = 'fix';
UPDATE job SET body = 'fixed' WHERE id = 2;
UPDATE job SET body = 'fixed again' WHERE id = 2;
SELECT tag, row_seen FROM rowbranch.history('job', '{"id": 1}');
SELECT rowbranch.drop_tag('tuesday');
SELECT * FROM kept('job');
SELECT rowbranch.prune('job');
SELECT * FROM kept('job');
SELECT tag, row_seen FROM rowbranch.history('job', '{"id": 1}');
SELECT * FROM job ORDER BY id;
RESET rowbranch.branch;
SELECT pk, op, old_row, new_row FROM rowbranch.diff('fix');

\echo == a plan made while the history is empty, and kept while it grows
SELECT rowbranch.drop_branch('fix'), rowbranch.drop_tag('monday');
CREATE TABLE stock (id integer PRIMARY KEY, amount integer);
INSERT INTO stock SELECT g, 0 FROM generate_series(1, 5000) g;
SELECT rowbranch.enable('stock');
UPDATE stock SET amount = 1;
SELECT rowbranch.prune('stock');
VACUUM ANALYZE;
SELECT rowbranch.create_branch('counting');
SET rowbranch.branch = 'counting';
PREPARE amounts AS SELECT count(*), sum(amount) FROM stock;
DO $$
DECLARE
    line text;
    compares_every_pair boolean := false;
BEGIN
    FOR line IN EXECUTE 'EXPLAIN (COSTS OFF) EXECUTE amounts' LOOP
        compares_every_pair := compares_every_pair OR line LIKE '%Join Filter:%';
    END LOOP;
    RAISE NOTICE 'compares every row of the table with every version: %', compares_every_pair;
END
$$;
RESET rowbranch.branch;
UPDATE stock SET amount = 2;
SET rowbranch.branch = 'counting';
EXECUTE amounts;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('counting');
DROP TABLE stock;

\echo == who may prune, and whose rows
CREATE TABLE note (id integer PRIMARY KEY, body text);
INSERT INTO note VALUES (1, 'one'), (2, 'two');
ALTER TABLE note OWNER TO regress_rb_keeper;
GRANT ALL ON note TO regress_rb_stranger;
SELECT rowbranch.enable('note');
UPDATE note SET body = 'changed';
DELETE FROM job WHERE id = 2;
UPDATE job SET body = 'passing' WHERE id = 1;
UPDATE job SET body = 'passed' WHERE id = 1;
ALTER TABLE note ENABLE ROW LEVEL SECURITY, FORCE ROW LEVEL SECURITY;
GRANT USAGE ON SCHEMA rowbranch TO regress_rb_keeper, regress_rb_stranger;
SET ROLE regress_rb_stranger;
SELECT rowbranch.prune('note');
SELECT rowbranch.prune();
SET ROLE regress_rb_keeper;
SELECT count(*) FROM note;
SELECT rowbranch.prune();
RESET ROLE;
SELECT * FROM kept('note'), kept('job') AS job(job_of_main, job_of_branches);
SELECT rowbranch.prune();

\echo == where it is refused
CREATE TABLE plain (id integer PRIMARY KEY);
SELECT rowbranch.prune('plain');
SELECT rowbranch.prune(NULL);
BEGIN READ ONLY;
SELECT rowbranch.prune('note');
ROLLBACK;

\c :home :boot
DROP DATABASE regress_rb_prune;
DROP ROLE regress_rb_keeper, regress_rb_stranger;
