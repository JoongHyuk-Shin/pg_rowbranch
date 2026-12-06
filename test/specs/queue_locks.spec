setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE TABLE owners (id int PRIMARY KEY, name text);
  INSERT INTO owners VALUES (1, 'o');
  CREATE TABLE jobs (id int PRIMARY KEY, state text NOT NULL, owner_id int NOT NULL);
  INSERT INTO jobs SELECT k, 'new', 1 FROM generate_series(1, 12) k;
  CREATE FUNCTION sqlstate_of(statement text) RETURNS text LANGUAGE plpgsql AS $$
  BEGIN EXECUTE statement; RETURN 'ok'; EXCEPTION WHEN OTHERS THEN RETURN SQLSTATE; END $$;
  SELECT rowbranch.enable('jobs');
  SELECT rowbranch.create_branch('f');
}

teardown
{
  SET client_min_messages = warning;
  DROP TABLE jobs;
  DROP TABLE owners;
  DROP FUNCTION sqlstate_of(text);
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
}

session hold_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step hf_begin { BEGIN; }
step hf_pop { WITH next AS (SELECT id FROM jobs WHERE state = 'new' ORDER BY id FOR UPDATE SKIP LOCKED LIMIT 1) UPDATE jobs j SET state = 'run-A' FROM next WHERE j.id = next.id RETURNING j.id; }
step hf_pop_sub { UPDATE jobs SET state = 'run-A' WHERE id = (SELECT id FROM jobs WHERE state = 'new' ORDER BY id FOR UPDATE SKIP LOCKED LIMIT 1) RETURNING id; }
step hf_pop_delete { DELETE FROM jobs WHERE id IN (SELECT id FROM jobs WHERE state = 'new' ORDER BY id FOR UPDATE SKIP LOCKED LIMIT 2) RETURNING id; }
step hf_join9 { SELECT j.id FROM jobs j JOIN owners o ON o.id = j.owner_id WHERE j.id = 9 FOR UPDATE OF j; }
step hf_with10 { WITH l AS (SELECT id FROM jobs WHERE id = 10 FOR UPDATE) SELECT id FROM l; }
step hf_sub12 { SELECT s.id FROM (SELECT id FROM jobs WHERE id = 12 FOR UPDATE) s; }
step hf_commit { COMMIT; }

session late_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step lf_pop { WITH next AS (SELECT id FROM jobs WHERE state = 'new' ORDER BY id FOR UPDATE SKIP LOCKED LIMIT 1) UPDATE jobs j SET state = 'run-B' FROM next WHERE j.id = next.id RETURNING j.id; }
step lf_pop_sub { UPDATE jobs SET state = 'run-B' WHERE id = (SELECT id FROM jobs WHERE state = 'new' ORDER BY id FOR UPDATE SKIP LOCKED LIMIT 1) RETURNING id; }
step lf_pop_delete { DELETE FROM jobs WHERE id IN (SELECT id FROM jobs WHERE state = 'new' ORDER BY id FOR UPDATE SKIP LOCKED LIMIT 2) RETURNING id; }
step lf_nowait9 { SELECT sqlstate_of('SELECT id FROM jobs WHERE id = 9 FOR UPDATE NOWAIT'); }
step lf_skip10 { SELECT id FROM jobs WHERE id IN (10, 11) ORDER BY id FOR UPDATE SKIP LOCKED; }
step lf_late12 { UPDATE jobs SET state = 'late' WHERE id = 12 RETURNING state; }
step lf_read { SELECT id, state FROM jobs ORDER BY id; }

session hold_main
setup { SET client_min_messages = warning; }
step hm_begin { BEGIN; }
step hm_pop { WITH next AS (SELECT id FROM jobs WHERE state = 'new' ORDER BY id FOR UPDATE SKIP LOCKED LIMIT 1) UPDATE jobs j SET state = 'run-A' FROM next WHERE j.id = next.id RETURNING j.id; }
step hm_pop_sub { UPDATE jobs SET state = 'run-A' WHERE id = (SELECT id FROM jobs WHERE state = 'new' ORDER BY id FOR UPDATE SKIP LOCKED LIMIT 1) RETURNING id; }
step hm_pop_delete { DELETE FROM jobs WHERE id IN (SELECT id FROM jobs WHERE state = 'new' ORDER BY id FOR UPDATE SKIP LOCKED LIMIT 2) RETURNING id; }
step hm_join9 { SELECT j.id FROM jobs j JOIN owners o ON o.id = j.owner_id WHERE j.id = 9 FOR UPDATE OF j; }
step hm_with10 { WITH l AS (SELECT id FROM jobs WHERE id = 10 FOR UPDATE) SELECT id FROM l; }
step hm_sub12 { SELECT s.id FROM (SELECT id FROM jobs WHERE id = 12 FOR UPDATE) s; }
step hm_commit { COMMIT; }

session late_main
setup { SET client_min_messages = warning; }
step lm_pop { WITH next AS (SELECT id FROM jobs WHERE state = 'new' ORDER BY id FOR UPDATE SKIP LOCKED LIMIT 1) UPDATE jobs j SET state = 'run-B' FROM next WHERE j.id = next.id RETURNING j.id; }
step lm_pop_sub { UPDATE jobs SET state = 'run-B' WHERE id = (SELECT id FROM jobs WHERE state = 'new' ORDER BY id FOR UPDATE SKIP LOCKED LIMIT 1) RETURNING id; }
step lm_pop_delete { DELETE FROM jobs WHERE id IN (SELECT id FROM jobs WHERE state = 'new' ORDER BY id FOR UPDATE SKIP LOCKED LIMIT 2) RETURNING id; }
step lm_nowait9 { SELECT sqlstate_of('SELECT id FROM jobs WHERE id = 9 FOR UPDATE NOWAIT'); }
step lm_skip10 { SELECT id FROM jobs WHERE id IN (10, 11) ORDER BY id FOR UPDATE SKIP LOCKED; }
step lm_late12 { UPDATE jobs SET state = 'late' WHERE id = 12 RETURNING state; }
step lm_read { SELECT id, state FROM jobs ORDER BY id; }

permutation
  hf_begin hf_pop lf_pop hf_commit lf_read
  hf_begin hf_pop_sub lf_pop_sub hf_commit lf_read
  hf_begin hf_pop_delete lf_pop_delete hf_commit lf_read
  hf_begin hf_join9 lf_nowait9 hf_commit lf_read
  hf_begin hf_with10 lf_skip10 hf_commit lf_read
  hf_begin hf_sub12 lf_late12 hf_commit lf_read
  hm_begin hm_pop lm_pop hm_commit lm_read
  hm_begin hm_pop_sub lm_pop_sub hm_commit lm_read
  hm_begin hm_pop_delete lm_pop_delete hm_commit lm_read
  hm_begin hm_join9 lm_nowait9 hm_commit lm_read
  hm_begin hm_with10 lm_skip10 hm_commit lm_read
  hm_begin hm_sub12 lm_late12 hm_commit lm_read
