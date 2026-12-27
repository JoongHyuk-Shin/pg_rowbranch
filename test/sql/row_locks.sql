\set VERBOSITY terse
\setenv PGDATABASE :DBNAME
CREATE TABLE job (gone integer, id integer PRIMARY KEY, n integer, note text);
CREATE TABLE plain_job (id integer PRIMARY KEY, n integer, note text);
CREATE TABLE pick (k integer);
ALTER TABLE job DROP COLUMN gone;
INSERT INTO job (id, n) SELECT g, g * 10 FROM generate_series(1, 5) g;
INSERT INTO pick VALUES (1), (2), (3);
SELECT rowbranch.enable('job');
SELECT layer AS layer_of_job FROM rowbranch.enabled WHERE relid = 'job'::regclass \gset
SELECT rowbranch.create_branch('b'), rowbranch.create_branch('c');
CREATE VIEW small_job AS SELECT id, n FROM job WHERE n < 40;
CREATE VIEW small_plain_job AS SELECT id, n FROM plain_job WHERE n < 40;
CREATE VIEW job_groups AS SELECT n, count(*) FROM job GROUP BY n;
CREATE VIEW plain_job_groups AS SELECT n, count(*) FROM plain_job GROUP BY n;
SET rowbranch.branch = 'b';
UPDATE job SET n = 21 WHERE id = 2;
DELETE FROM job WHERE id = 3;
INSERT INTO job VALUES (6, 60);
INSERT INTO plain_job TABLE job;
CREATE FUNCTION keys_in_the_layer() RETURNS integer[] LANGUAGE plpgsql AS $$
DECLARE keys integer[];
BEGIN
  EXECUTE format('SELECT array_agg(id ORDER BY id) FROM %s WHERE rb_layer = (SELECT layer FROM rowbranch.branch_list WHERE name = ''b'')', (SELECT layer FROM rowbranch.enabled WHERE relid = 'job'::regclass)) INTO keys;
  RETURN keys;
END $$;
CREATE FUNCTION rows_of(statement text, OUT rows_given text, OUT keys_moved text) LANGUAGE plpgsql AS $$
DECLARE given record; keys_before integer[] := keys_in_the_layer();
BEGIN
  rows_given := '';
  FOR given IN EXECUTE statement LOOP rows_given := rows_given || given::text; END LOOP;
  SELECT string_agg(k::text, ',' ORDER BY k) INTO keys_moved FROM unnest(keys_in_the_layer()) k WHERE k <> ALL (keys_before);
  RAISE EXCEPTION USING ERRCODE = 'RB000';
EXCEPTION
  WHEN SQLSTATE 'RB000' THEN NULL;
  WHEN OTHERS THEN rows_given := sqlerrm;
END $$;
CREATE FUNCTION on_both(statement text) RETURNS TABLE (as_on_a_table boolean, rows_given text, keys_moved text) LANGUAGE sql AS $$
  SELECT b.rows_given = p.rows_given, b.rows_given, b.keys_moved
  FROM rows_of(statement) b, rows_of(regexp_replace(statement, '\m(small_|)job', '\1plain_job', 'g')) p $$;
SELECT * FROM on_both('SELECT id, n FROM job WHERE id IN (1, 3, 9) FOR UPDATE');
SELECT * FROM on_both('SELECT job, n FROM job WHERE n > 20 ORDER BY id FOR NO KEY UPDATE');
SELECT * FROM on_both('SELECT id FROM job ORDER BY id LIMIT 1 FOR UPDATE SKIP LOCKED');
SELECT * FROM on_both('SELECT a.id, b.id FROM job a JOIN job b ON b.id = a.id + 1 WHERE a.id < 5 ORDER BY 1 FOR UPDATE OF a');
SELECT * FROM on_both('SELECT a.id, b.id FROM job a JOIN job b ON b.id = a.id + 3 ORDER BY 1 FOR UPDATE');
SELECT * FROM on_both('SELECT k, id FROM pick LEFT JOIN job ON k = id ORDER BY k FOR UPDATE OF job');
SELECT * FROM on_both('SELECT id, k FROM job LEFT JOIN pick ON k = id WHERE id < 5 ORDER BY id FOR SHARE OF job');
SELECT * FROM on_both('SELECT * FROM small_job ORDER BY id FOR UPDATE');
SELECT * FROM on_both('SELECT * FROM job_groups FOR UPDATE');
SELECT * FROM on_both('SELECT k, (SELECT n FROM job WHERE id = k FOR UPDATE) FROM pick ORDER BY k');
SELECT * FROM on_both('WITH picked AS (SELECT k FROM pick) SELECT id FROM job JOIN picked ON k = id ORDER BY id FOR UPDATE OF job');
SELECT * FROM on_both('WITH picked AS (SELECT k FROM pick) SELECT * FROM (SELECT id FROM job WHERE id IN (SELECT k FROM picked) ORDER BY id FOR UPDATE) locked');
SELECT * FROM on_both('WITH next AS (SELECT id FROM job WHERE id < 5 AND note IS NULL ORDER BY id LIMIT 1 FOR UPDATE SKIP LOCKED) UPDATE job SET note = ''taken'' FROM next WHERE job.id = next.id RETURNING job.id, note');
SELECT * FROM on_both('WITH locked AS (SELECT id FROM job WHERE id < 3 FOR UPDATE) SELECT job.id FROM job JOIN locked ON job.id = locked.id + 3 ORDER BY 1 FOR UPDATE OF job');
SELECT * FROM on_both('WITH done AS (UPDATE job SET note = ''done'' WHERE id = 1 RETURNING id) SELECT job.id, done.id FROM job JOIN done ON job.id = done.id + 3 FOR UPDATE OF job');
SELECT * FROM on_both('UPDATE job SET note = ''all'' FROM (SELECT id FROM job WHERE id > 3 FOR UPDATE) locked WHERE job.id = locked.id AND job.id < 5 RETURNING job.id, note');
SELECT * FROM on_both('INSERT INTO pick SELECT id FROM job WHERE id = 4 FOR SHARE RETURNING k');

BEGIN;
DECLARE jobs CURSOR FOR SELECT id, n FROM job ORDER BY id FOR UPDATE;
FETCH 2 FROM jobs;
FETCH 1 FROM jobs;
ROLLBACK;
BEGIN;
DECLARE jobs CURSOR FOR SELECT id, n FROM job ORDER BY id FOR UPDATE;
UPDATE job SET n = 0 WHERE id = 4;
INSERT INTO job VALUES (7, 70);
SAVEPOINT first_fetch;
FETCH 1 FROM jobs;
ROLLBACK TO first_fetch;
FETCH ALL FROM jobs;
DECLARE unread CURSOR FOR SELECT id FROM job FOR UPDATE;
CLOSE unread;
ROLLBACK;
SELECT * FROM on_both('MERGE INTO pick USING (VALUES (1)) given(i) ON i = k WHEN MATCHED THEN UPDATE SET k = 1 RETURNING (SELECT id FROM job WHERE id = length(merge_action()) - 2 FOR UPDATE)');
SELECT * FROM on_both('UPDATE job SET id = 41, note = (SELECT max(k) FROM (SELECT k FROM pick FOR UPDATE) locked) WHERE id = 4 RETURNING id, note');
UPDATE job SET id = 41, note = (SELECT max(n) FROM (SELECT n FROM job FOR UPDATE) locked) WHERE id = 4;
WITH locked AS (SELECT n FROM job FOR UPDATE) UPDATE job SET id = 41, note = (SELECT max(n) FROM locked) WHERE id = 4;
BEGIN READ ONLY;
SELECT id FROM job WHERE id = 1 FOR UPDATE;
ROLLBACK;
CREATE ROLE regress_job_reader;
GRANT SELECT ON job, plain_job TO regress_job_reader;
SET plan_cache_mode = force_generic_plan;
PREPARE plain_locked(integer) AS SELECT id, n FROM plain_job WHERE id = $1 FOR UPDATE;
EXECUTE plain_locked(2);
PREPARE locked(integer) AS SELECT id, n FROM job WHERE id = $1 FOR UPDATE;
EXECUTE locked(2);
SET rowbranch.branch = 'c';
EXECUTE locked(2);
SET rowbranch.branch = 'b';
EXECUTE locked(2);
BEGIN;
EXECUTE locked(2);
SELECT mode FROM pg_locks WHERE pid = pg_backend_pid() AND relation = (SELECT format('rowbranch.branch_%s', layer)::regclass FROM rowbranch.branch_list WHERE name = 'b');
ROLLBACK;
SET ROLE regress_job_reader;
EXECUTE locked(2);
EXECUTE plain_locked(2);
RESET ROLE;
REVOKE SELECT ON job, plain_job FROM regress_job_reader;
DROP ROLE regress_job_reader;
RESET plan_cache_mode;

\echo == a lock another transaction holds
BEGIN;
SELECT id FROM job WHERE id IN (1, 2) ORDER BY id FOR UPDATE;
PREPARE TRANSACTION 'rb_lock';
SET lock_timeout = '100ms';
SELECT id FROM job WHERE id = 2 FOR UPDATE NOWAIT;
SELECT id FROM job WHERE id IN (2, 6) FOR UPDATE SKIP LOCKED;
UPDATE job SET n = 0 WHERE id = 2;
UPDATE job SET n = 0 WHERE id = 1;
SET rowbranch.branch = 'c';
SELECT id FROM job WHERE id IN (1, 2) ORDER BY id FOR UPDATE NOWAIT;
RESET rowbranch.branch;
SELECT id FROM job WHERE id IN (1, 2) ORDER BY id FOR UPDATE NOWAIT;
COMMIT PREPARED 'rb_lock';
SET rowbranch.branch = 'b';
BEGIN;
SELECT id FROM job WHERE id = 6 FOR KEY SHARE;
PREPARE TRANSACTION 'rb_lock';
SELECT id FROM job WHERE id = 6 FOR SHARE NOWAIT;
DELETE FROM job WHERE id = 6;
COMMIT PREPARED 'rb_lock';
RESET lock_timeout;

\echo == a lock that was committed changes nothing of the branch
SELECT pk, op FROM rowbranch.diff('b') ORDER BY pk;
RESET rowbranch.branch;
UPDATE job SET n = 11 WHERE id = 1;
SELECT count(*) AS conflicts FROM rowbranch.conflicts('b');

\echo == a row that changed while its lock was waited for
SELECT '/tmp/rowbranch_row_locks.' || pg_backend_pid() AS scratch \gset
\setenv ROWBRANCH_SCRATCH :scratch
SET rowbranch.branch = 'b';
BEGIN;
UPDATE job SET n = n + 1 WHERE id IN (2, 6);
CREATE PROCEDURE wait_for_waiting(sessions integer) LANGUAGE plpgsql AS $$
BEGIN
  FOR nth IN 1..200 LOOP
    PERFORM pg_stat_clear_snapshot();
    EXIT WHEN (SELECT count(*) FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock') >= sessions;
    PERFORM pg_sleep(0.05);
  END LOOP;
END $$;
\! (psql -X -q -At -c "SET rowbranch.branch = 'b'" -c "SELECT id, n FROM job WHERE id = 2 OR (id = 6 AND n = 60) ORDER BY id FOR UPDATE" > $ROWBRANCH_SCRATCH.waited 2>&1; echo done >> $ROWBRANCH_SCRATCH.waited) &
CALL wait_for_waiting(1);
COMMIT;
\! for i in $(seq 100); do grep -q done $ROWBRANCH_SCRATCH.waited && break; sleep 0.1; done; cat $ROWBRANCH_SCRATCH.waited; rm -f $ROWBRANCH_SCRATCH.*
\echo == a row that left its key while its lock was waited for
BEGIN;
UPDATE job SET id = 44 WHERE id = 4;
\! (psql -X -q -At -c "SET rowbranch.branch = 'b'" -c "COPY (SELECT 'copy', id FROM job WHERE id IN (4, 44) FOR UPDATE) TO STDOUT" > $ROWBRANCH_SCRATCH.copy 2>&1; echo done >> $ROWBRANCH_SCRATCH.copy) &
\! (psql -X -q -At -c "SET rowbranch.branch = 'b'" -c "BEGIN" -c "DECLARE jobs CURSOR FOR SELECT 'cursor', id FROM job WHERE id IN (4, 44) FOR UPDATE" -c "FETCH ALL FROM jobs" -c "COMMIT" > $ROWBRANCH_SCRATCH.cursor 2>&1; echo done >> $ROWBRANCH_SCRATCH.cursor) &
\! (psql -X -q -At -c "SET rowbranch.branch = 'b'" -c "PREPARE locked AS SELECT id FROM job WHERE id IN (4, 44) FOR UPDATE" -c "CREATE TEMP TABLE got AS EXECUTE locked" -c "SELECT 'created', id FROM got" > $ROWBRANCH_SCRATCH.created 2>&1; echo done >> $ROWBRANCH_SCRATCH.created) &
\! (psql -X -q -At -c "SET rowbranch.branch = 'b'" -c "PREPARE locked AS SELECT 'executed', id FROM job WHERE id IN (4, 44) FOR UPDATE" -c "EXECUTE locked" > $ROWBRANCH_SCRATCH.executed 2>&1; echo done >> $ROWBRANCH_SCRATCH.executed) &
CALL wait_for_waiting(4);
COMMIT;
\! for i in $(seq 100); do [ "$(cat $ROWBRANCH_SCRATCH.* | grep -c done)" = 4 ] && break; sleep 0.1; done; cat $ROWBRANCH_SCRATCH.copy $ROWBRANCH_SCRATCH.cursor $ROWBRANCH_SCRATCH.created $ROWBRANCH_SCRATCH.executed; rm -f $ROWBRANCH_SCRATCH.*
UPDATE job SET id = 4 WHERE id = 44;
DROP PROCEDURE wait_for_waiting;

\echo == privileges and policies are the ones of the table
CREATE ROLE regress_rb_reader;
CREATE ROLE regress_rb_locker;
GRANT SELECT ON job TO regress_rb_reader;
GRANT SELECT, UPDATE ON job TO regress_rb_locker;
SET ROLE regress_rb_reader;
SELECT id FROM job WHERE id = 4 FOR SHARE;
RESET ROLE;
RESET rowbranch.branch;
ALTER TABLE job ENABLE ROW LEVEL SECURITY;
CREATE POLICY reads ON job FOR SELECT USING (n < 60);
CREATE POLICY writes ON job FOR UPDATE USING (n < 45);
SET rowbranch.branch = 'c';
UPDATE job SET note = 'own' WHERE id = 5;
SET ROLE regress_rb_locker;
SELECT id, n FROM job ORDER BY id;
SELECT id, n FROM job ORDER BY id FOR UPDATE;
RESET ROLE;
SELECT id FROM :layer_of_job WHERE rb_layer = (SELECT layer FROM rowbranch.branch_list WHERE name = 'c') ORDER BY id;
RESET rowbranch.branch;
CREATE FUNCTION is_accepted(integer) RETURNS boolean LANGUAGE sql STABLE AS $$ SELECT coalesce(current_setting('regress.accepts', true), '') <> 'nothing' $$;
ALTER TABLE job ADD CONSTRAINT accepted CHECK (is_accepted(n));
SELECT rowbranch.create_branch('d');
SET regress.accepts = 'nothing';
SET rowbranch.branch = 'd';
\set VERBOSITY default
SELECT id FROM job WHERE id = 4 FOR UPDATE;
SET ROLE regress_rb_locker;
SELECT id FROM job WHERE id = 4 FOR UPDATE;
\set VERBOSITY terse
RESET ROLE;
RESET regress.accepts;
RESET rowbranch.branch;
SET rowbranch.branch = 'd';
SELECT count(set_config(name, 'on', false)) <= 1 AS plans_are_written_and_read_where_the_server_can FROM pg_settings WHERE name = 'debug_write_read_parse_plan_trees';
SELECT p.k, j.n FROM pick p JOIN job j ON j.id = p.k ORDER BY p.k FOR UPDATE OF p;
SELECT count(set_config(name, 'off', false)) <= 1 AS no_more FROM pg_settings WHERE name = 'debug_write_read_parse_plan_trees';
CREATE FUNCTION others_shown_as_disabled(statement text) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE plan jsonb;
BEGIN
  EXECUTE 'EXPLAIN (FORMAT json) ' || statement INTO plan;
  RETURN (SELECT count(*) FROM jsonb_path_query(plan, '$.**{0 to last} ? (@."Disabled" == true && !(@."Node Type" like_regex "Scan"))'));
END $$;
SET enable_seqscan = off;
SET enable_indexscan = off;
SET enable_indexonlyscan = off;
SET enable_bitmapscan = off;
SELECT others_shown_as_disabled('SELECT p.k FROM pick p JOIN job j ON j.id = p.k FOR UPDATE OF p');
RESET enable_seqscan;
RESET enable_indexscan;
RESET enable_indexonlyscan;
RESET enable_bitmapscan;
RESET rowbranch.branch;
DROP FUNCTION others_shown_as_disabled;
DROP FUNCTION on_both, rows_of, keys_in_the_layer;
DROP VIEW small_job, small_plain_job, job_groups, plain_job_groups;
SELECT rowbranch.drop_branch('b'), rowbranch.drop_branch('c'), rowbranch.drop_branch('d');
SELECT rowbranch.disable('job');
DROP TABLE job, plain_job, pick;
DROP FUNCTION is_accepted;
DROP ROLE regress_rb_reader, regress_rb_locker;
\set VERBOSITY default
