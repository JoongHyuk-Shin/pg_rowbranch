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

\echo == the first drop deletes the versions of rows that came and went without a tag
INSERT INTO job SELECT g, 'work' FROM generate_series(11, 1010) g;
UPDATE job SET body = 'done' WHERE id > 510;
DELETE FROM job WHERE id > 10;
SELECT * FROM kept('job');
SELECT rowbranch.create_tag('first');
SELECT rowbranch.drop_tag('first');
SELECT * FROM kept('job');

\echo == a tag and a branch from before the table was enabled
SELECT rowbranch.create_tag('before the table');
CREATE TABLE late (id integer PRIMARY KEY, n integer);
INSERT INTO late SELECT g, 0 FROM generate_series(1, 3) g;
SELECT rowbranch.enable('late');
SELECT rowbranch.create_tag('after it');
UPDATE late SET n = 1;
SELECT * FROM kept('late');
SELECT rowbranch.drop_tag('after it');
SELECT * FROM kept('late');
SELECT rowbranch.create_tag('next');
SELECT rowbranch.drop_tag('next');
SELECT * FROM kept('late');
SELECT rowbranch.drop_tag('before the table');
SELECT rowbranch.disable('late');
SELECT rowbranch.create_branch('before it');
SELECT rowbranch.enable('late');
SELECT rowbranch.create_tag('after it');
UPDATE late SET n = 2;
SELECT rowbranch.drop_tag('after it');
SELECT rowbranch.prune('late');
SELECT * FROM kept('late');
SET rowbranch.branch = 'before it';
SELECT * FROM late ORDER BY id;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('before it');
SELECT * FROM kept('late');
DROP TABLE late;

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

\echo == what drop_tag, drop_branch, merge and merge_from delete: what was let go of before them
CREATE TABLE part (id integer PRIMARY KEY, n integer);
INSERT INTO part SELECT g, 0 FROM generate_series(1, 4) g;
SELECT rowbranch.enable('part');
SELECT rowbranch.create_tag('monday');
UPDATE part SET n = 1;
SELECT rowbranch.create_tag('tuesday');
UPDATE part SET n = 2;
SELECT * FROM kept('part');
SELECT rowbranch.drop_tag('tuesday');
SELECT * FROM kept('part');
SELECT rowbranch.create_branch('trunk');
UPDATE part SET n = 3 WHERE id > 1;
SELECT rowbranch.create_tag('wednesday');
SELECT rowbranch.create_branch('twig', 'trunk'), rowbranch.create_branch('leaf', 'trunk');
UPDATE part SET n = 4 WHERE id > 1;
SELECT * FROM kept('part');
SELECT rowbranch.drop_tag('wednesday');
SELECT * FROM kept('part');
SET rowbranch.branch = 'twig';
UPDATE part SET n = 10 WHERE id = 1;
SELECT rowbranch.merge('twig');
SET rowbranch.branch = 'trunk';
UPDATE part SET n = 11 WHERE id = 1;
SET rowbranch.branch = 'leaf';
SELECT rowbranch.merge_from('trunk');
SET rowbranch.branch = 'trunk';
UPDATE part SET n = 12 WHERE id = 1;
SELECT * FROM kept('part');
SELECT rowbranch.drop_branch('twig');
SELECT * FROM kept('part');
SELECT rowbranch.drop_branch('leaf');
SELECT * FROM kept('part');
SELECT rowbranch.merge_from('main');
SELECT * FROM kept('part');
RESET rowbranch.branch;
UPDATE part SET n = 5 WHERE id = 4;
UPDATE part SET n = 6 WHERE id = 4;
SELECT * FROM kept('part');
SELECT rowbranch.merge_from('trunk');
SELECT * FROM kept('part');
SET rowbranch.branch = 'trunk';
UPDATE part SET n = 13 WHERE id = 1;
RESET rowbranch.branch;
SELECT rowbranch.merge_from('trunk');
SELECT * FROM kept('part');
DO $$
BEGIN
    FOR round IN 1..5 LOOP
        SET rowbranch.branch = 'trunk';
        UPDATE part SET n = n + 1 WHERE id = 1;
        RESET rowbranch.branch;
        PERFORM rowbranch.merge('trunk');
        COMMIT;
    END LOOP;
END
$$;
SELECT * FROM kept('part');

\echo == a drop and a merge that are undone, and a drop beside writes of its own transaction
SET rowbranch.branch = 'trunk';
UPDATE part SET n = 99 WHERE id = 1;
RESET rowbranch.branch;
BEGIN;
SELECT rowbranch.merge('trunk'), rowbranch.drop_tag('monday');
SELECT * FROM kept('part');
ROLLBACK;
SELECT * FROM kept('part');
SET rowbranch.branch = 'monday';
SELECT * FROM part ORDER BY id;
RESET rowbranch.branch;
SELECT pk, op, old_row, new_row FROM rowbranch.diff('trunk');
SELECT rowbranch.drop_branch('trunk'), rowbranch.drop_tag('monday');
SELECT * FROM kept('part');
BEGIN;
SELECT rowbranch.create_tag('dropped at once');
UPDATE part SET n = 20;
SELECT rowbranch.drop_tag('dropped at once');
SELECT rowbranch.create_tag('kept');
UPDATE part SET n = 21;
COMMIT;
SET rowbranch.branch = 'kept';
SELECT * FROM part ORDER BY id;
RESET rowbranch.branch;
SELECT rowbranch.drop_tag('kept');
SELECT * FROM kept('part');
BEGIN;
SELECT rowbranch.create_tag('dropped at once');
UPDATE part SET n = 22;
SELECT rowbranch.drop_tag('dropped at once');
COMMIT;
SELECT * FROM kept('part');
SELECT rowbranch.create_tag('next');
SELECT rowbranch.drop_tag('next');
SELECT * FROM kept('part');
SELECT rowbranch.create_branch('topic');
SET rowbranch.branch = 'topic';
UPDATE part SET n = 23;
RESET rowbranch.branch;
SELECT rowbranch.merge('topic');
SELECT * FROM kept('part');
SELECT rowbranch.create_tag('next');
SELECT rowbranch.drop_tag('next');
SELECT * FROM kept('part');
SELECT rowbranch.drop_branch('topic');

\echo == a drop deletes every version that no tag left reads, from before its tag and from after the next one as well, and leaves those of its own tag to the next drop
CREATE TABLE page (id integer PRIMARY KEY, n integer);
INSERT INTO page SELECT g, 0 FROM generate_series(1, 3) g;
SELECT rowbranch.enable('page');
SELECT history FROM rowbranch.enabled WHERE relid = 'page'::regclass \gset
UPDATE page SET n = 1;
SELECT rowbranch.create_tag('first');
UPDATE page SET n = 2;
SELECT rowbranch.create_tag('second');
UPDATE page SET n = 3;
SELECT rowbranch.create_tag('third');
UPDATE page SET n = 4;
UPDATE page SET n = 5;
SELECT n, count(*) FROM :history GROUP BY n ORDER BY n;
SELECT rowbranch.drop_tag('second');
SELECT n, count(*) FROM :history GROUP BY n ORDER BY n;
SELECT rowbranch.drop_tag('first');
SELECT n, count(*) FROM :history GROUP BY n ORDER BY n;
SELECT rowbranch.drop_tag('third');
SELECT n, count(*) FROM :history GROUP BY n ORDER BY n;
SELECT rowbranch.create_tag('next');
SELECT rowbranch.drop_tag('next');
SELECT n, count(*) FROM :history GROUP BY n ORDER BY n;

DROP TABLE page;

\echo == merges that hand values of foreign keys over, and what they and a trigger under them delete
CREATE TABLE berth (id integer PRIMARY KEY, number integer UNIQUE, boat text);
CREATE TABLE rope (id integer PRIMARY KEY, berth integer REFERENCES berth (number) ON UPDATE CASCADE);
INSERT INTO berth VALUES (1, 10, 'ann'), (2, 20, 'bob'), (3, 30, 'cy');
CREATE FUNCTION prune_under_the_merge() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    RAISE NOTICE 'rope % from % to %, versions pruned: %', NEW.id, OLD.berth, NEW.berth, rowbranch.prune();
    RETURN NULL;
END
$$;
CREATE TRIGGER prunes AFTER UPDATE ON rope FOR EACH ROW EXECUTE FUNCTION prune_under_the_merge();
SELECT rowbranch.enable('berth');
SELECT rowbranch.create_tag('monday');
UPDATE berth SET boat = boat || ' of tuesday';
SELECT rowbranch.create_branch('port'), rowbranch.create_branch('quay');
UPDATE berth SET boat = boat || ' at noon' WHERE id < 3;
UPDATE berth SET boat = boat || ' at night' WHERE id < 3;
SET rowbranch.branch = 'port';
UPDATE berth SET number = -1 WHERE id = 1;
UPDATE berth SET number = 10 WHERE id = 2;
UPDATE berth SET number = 20 WHERE id = 1;
RESET rowbranch.branch;
INSERT INTO rope VALUES (1, 10), (2, 20);
SELECT * FROM kept('berth');
SELECT rowbranch.merge('port');
SELECT * FROM kept('berth');
SELECT rope.id, rope.berth, boat FROM rope JOIN berth ON number = berth ORDER BY rope.id;
SET rowbranch.branch = 'monday';
SELECT * FROM berth ORDER BY id;
SET rowbranch.branch = 'quay';
SELECT * FROM berth ORDER BY id;
UPDATE berth SET boat = 'cy of quay' WHERE id = 3;
SELECT rowbranch.merge_from('main');
SELECT * FROM berth ORDER BY id;
RESET rowbranch.branch;
SELECT rowbranch.drop_tag('monday'), rowbranch.drop_branch('quay');
SELECT rowbranch.create_tag('next');
SELECT rowbranch.drop_tag('next');
SELECT * FROM kept('berth');
DROP TABLE rope;

CREATE TABLE sailor (id integer PRIMARY KEY, berth integer REFERENCES berth (number), note text);
SELECT rowbranch.enable('sailor');
SELECT rowbranch.merge_from('port');
INSERT INTO sailor VALUES (1, 20, 'of ann');
SET rowbranch.branch = 'port';
SELECT rowbranch.merge_from('main');
UPDATE berth SET boat = 'ann of port' WHERE id = 1;
RESET rowbranch.branch;
SELECT rowbranch.merge_from('port');
DELETE FROM sailor;
UPDATE berth SET boat = 'ann of main' WHERE id = 1;
UPDATE berth SET number = 33 WHERE id = 3;
SET rowbranch.branch = 'port';
UPDATE sailor SET berth = 10;
DELETE FROM berth WHERE id = 1;
UPDATE berth SET number = 20 WHERE id = 3;
UPDATE sailor SET berth = 20, note = 'of cy';
RESET rowbranch.branch;
SELECT tbl, pk, columns FROM rowbranch.conflicts_from('port') ORDER BY tbl::text, pk;
SELECT rowbranch.resolve('port', 'berth', '{"id": 1}', 'mine'), rowbranch.resolve('port', 'berth', '{"id": 3}', 'mine'), rowbranch.resolve('port', 'sailor', '{"id": 1}', 'theirs');
UPDATE berth SET boat = boat || ' again';
UPDATE berth SET boat = boat || ' and again';
SELECT * FROM kept('berth');
SELECT rowbranch.prune() > 0 AS some_were_pruned;
SELECT * FROM kept('berth');
SELECT rowbranch.merge('port');
SELECT rowbranch.merge_from('port');
UPDATE sailor SET berth = 10;
SELECT rowbranch.merge('port');
SELECT * FROM kept('berth');
SELECT rowbranch.create_tag('next');
SELECT rowbranch.drop_tag('next');
SELECT * FROM kept('berth');
SELECT * FROM berth ORDER BY id;
SELECT * FROM sailor ORDER BY id;
SELECT rowbranch.drop_branch('port');
DROP TABLE sailor, berth;
DROP FUNCTION prune_under_the_merge();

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
