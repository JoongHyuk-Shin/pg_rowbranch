setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE TABLE teams (id int PRIMARY KEY, name text NOT NULL);
  CREATE TABLE members (id int PRIMARY KEY, team_id int REFERENCES teams (id), val text NOT NULL);
  CREATE TABLE sized (id int PRIMARY KEY, val text NOT NULL, len int GENERATED ALWAYS AS (length(val)) STORED);
  CREATE TABLE counted (id int PRIMARY KEY, val text NOT NULL);
  CREATE TABLE counted_log (what text);
  CREATE FUNCTION counted_note() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO counted_log VALUES (TG_OP); RETURN NULL; END $$;
  CREATE TRIGGER noted AFTER UPDATE OR DELETE ON counted FOR EACH STATEMENT EXECUTE FUNCTION counted_note();
  INSERT INTO teams VALUES (1, 't1'), (2, 't2'), (3, 't3');
  INSERT INTO members SELECT k, 1, 'v' || k FROM generate_series(1, 6) k;
  INSERT INTO sized SELECT k, 'v' || k FROM generate_series(1, 6) k;
  INSERT INTO counted SELECT k, 'v' || k FROM generate_series(1, 6) k;
  SELECT rowbranch.enable('teams');
  SELECT rowbranch.enable('members');
  SELECT rowbranch.enable('sized');
  SELECT rowbranch.enable('counted');
  SELECT rowbranch.create_branch('f');
  SET rowbranch.branch = 'f';
  UPDATE members SET val = 'own3' WHERE id = 3;
  UPDATE sized SET val = 'own3' WHERE id = 3;
  UPDATE counted SET val = 'own3' WHERE id = 3;
  RESET rowbranch.branch;
}

teardown
{
  SET client_min_messages = warning;
  DROP TABLE members, teams, sized, counted;
  DROP TABLE counted_log;
  DROP FUNCTION counted_note();
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
}

session hold_main
setup { SET client_min_messages = warning; SET rowbranch.branch = 'main'; }
step hm_begin { BEGIN; }
step hm_members_a5 { UPDATE members SET val = val || '+A' WHERE id = 5; }
step hm_members_del5 { DELETE FROM members WHERE id = 5; }
step hm_sized_a5 { UPDATE sized SET val = val || '+A' WHERE id = 5; }
step hm_sized_del5 { DELETE FROM sized WHERE id = 5; }
step hm_counted_a5 { UPDATE counted SET val = val || '+A' WHERE id = 5; }
step hm_counted_del5 { DELETE FROM counted WHERE id = 5; }
step hm_teams_a3 { UPDATE teams SET name = name || '+A' WHERE id = 3; }
step hm_commit { COMMIT; }

session hold_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step hf_begin { BEGIN; }
step hf_members_a1 { UPDATE members SET val = val || '+A' WHERE id = 1; }
step hf_members_a3 { UPDATE members SET val = val || '+A' WHERE id = 3; }
step hf_members_del1 { DELETE FROM members WHERE id = 1; }
step hf_sized_a1 { UPDATE sized SET val = val || '+A' WHERE id = 1; }
step hf_sized_a3 { UPDATE sized SET val = val || '+A' WHERE id = 3; }
step hf_sized_del1 { DELETE FROM sized WHERE id = 1; }
step hf_counted_a1 { UPDATE counted SET val = val || '+A' WHERE id = 1; }
step hf_counted_a3 { UPDATE counted SET val = val || '+A' WHERE id = 3; }
step hf_counted_del1 { DELETE FROM counted WHERE id = 1; }
step hf_teams_a2 { UPDATE teams SET name = name || '+A' WHERE id = 2; }
step hf_commit { COMMIT; }

session late_main
setup { SET client_min_messages = warning; SET rowbranch.branch = 'main'; }
step lm_members_b5 { UPDATE members SET val = val || '+B' WHERE id = 5 RETURNING val; }
step lm_members_read5 { SELECT * FROM members WHERE id = 5; }
step lm_sized_b5 { UPDATE sized SET val = val || '+B' WHERE id = 5 RETURNING val; }
step lm_sized_read5 { SELECT * FROM sized WHERE id = 5; }
step lm_counted_b5 { UPDATE counted SET val = val || '+B' WHERE id = 5 RETURNING val; }
step lm_counted_read5 { SELECT * FROM counted WHERE id = 5; }
step lm_teams_b3 { UPDATE teams SET name = name || '+B' WHERE id = 3 RETURNING name; }
step lm_teams_read3 { SELECT * FROM teams WHERE id = 3; }
step lm_log { SELECT what, count(*) FROM counted_log GROUP BY 1 ORDER BY 1; }

session late_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step lf_members_b1 { UPDATE members SET val = val || '+B' WHERE id = 1 RETURNING val; }
step lf_members_b3 { UPDATE members SET val = val || '+B' WHERE id = 3 RETURNING val; }
step lf_members_read1 { SELECT * FROM members WHERE id = 1; }
step lf_members_read3 { SELECT * FROM members WHERE id = 3; }
step lf_sized_b1 { UPDATE sized SET val = val || '+B' WHERE id = 1 RETURNING val; }
step lf_sized_b3 { UPDATE sized SET val = val || '+B' WHERE id = 3 RETURNING val; }
step lf_sized_read1 { SELECT * FROM sized WHERE id = 1; }
step lf_sized_read3 { SELECT * FROM sized WHERE id = 3; }
step lf_counted_b1 { UPDATE counted SET val = val || '+B' WHERE id = 1 RETURNING val; }
step lf_counted_b3 { UPDATE counted SET val = val || '+B' WHERE id = 3 RETURNING val; }
step lf_counted_read1 { SELECT * FROM counted WHERE id = 1; }
step lf_counted_read3 { SELECT * FROM counted WHERE id = 3; }
step lf_teams_b2 { UPDATE teams SET name = name || '+B' WHERE id = 2 RETURNING name; }
step lf_teams_read2 { SELECT * FROM teams WHERE id = 2; }

permutation hf_begin hf_members_a1 lf_members_b1 hf_commit lf_members_read1
permutation hf_begin hf_members_a3 lf_members_b3 hf_commit lf_members_read3
permutation hm_begin hm_members_a5 lm_members_b5 hm_commit lm_members_read5
permutation hf_begin hf_members_del1 lf_members_b1 hf_commit lf_members_read1
permutation hm_begin hm_members_del5 lm_members_b5 hm_commit lm_members_read5
permutation hf_begin hf_sized_a1 lf_sized_b1 hf_commit lf_sized_read1
permutation hf_begin hf_sized_a3 lf_sized_b3 hf_commit lf_sized_read3
permutation hm_begin hm_sized_a5 lm_sized_b5 hm_commit lm_sized_read5
permutation hf_begin hf_sized_del1 lf_sized_b1 hf_commit lf_sized_read1
permutation hm_begin hm_sized_del5 lm_sized_b5 hm_commit lm_sized_read5
permutation hf_begin hf_counted_a1 lf_counted_b1 hf_commit lf_counted_read1 lm_log
permutation hf_begin hf_counted_a3 lf_counted_b3 hf_commit lf_counted_read3 lm_log
permutation hm_begin hm_counted_a5 lm_counted_b5 hm_commit lm_counted_read5 lm_log
permutation hf_begin hf_counted_del1 lf_counted_b1 hf_commit lf_counted_read1 lm_log
permutation hm_begin hm_counted_del5 lm_counted_b5 hm_commit lm_counted_read5 lm_log
permutation hf_begin hf_teams_a2 lf_teams_b2 hf_commit lf_teams_read2
permutation hm_begin hm_teams_a3 lm_teams_b3 hm_commit lm_teams_read3
