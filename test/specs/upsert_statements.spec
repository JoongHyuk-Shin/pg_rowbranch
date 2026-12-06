setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE TABLE simple (id int PRIMARY KEY, val text NOT NULL, code text);
  INSERT INTO simple (id, val, code) SELECT k, 'v' || k, 'code' || k FROM generate_series(1, 9) k;
  SELECT rowbranch.enable('simple');
  SELECT rowbranch.create_branch('f');
}

teardown
{
  SET client_min_messages = warning;
  DROP TABLE simple;
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
}

session hold_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step hf_begin { BEGIN; }
step hf_a50 { INSERT INTO simple (id, val, code) VALUES (50, 'A', 'code50') ON CONFLICT (id) DO UPDATE SET val = simple.val || '+A'; }
step hf_a1 { INSERT INTO simple (id, val, code) VALUES (1, 'A', 'code1') ON CONFLICT (id) DO UPDATE SET val = simple.val || '+A'; }
step hf_commit { COMMIT; }

session late_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step lf_sub50 { INSERT INTO simple (id, val, code) VALUES (50, 'B', 'other50') ON CONFLICT (id) DO UPDATE SET val = (SELECT simple.val || '+B') RETURNING id, val; }
step lf_old50 { INSERT INTO simple (id, val, code) VALUES (50, 'B', 'other50') ON CONFLICT (id) DO UPDATE SET val = simple.val || '+B' RETURNING old.val, new.val; }
step lf_row50 { INSERT INTO simple (id, val, code) VALUES (50, 'B', 'other50') ON CONFLICT (id) DO UPDATE SET (val, code) = (simple.val || '+B', 'set') WHERE simple.val <> 'never' RETURNING *; }
step lf_sub1 { INSERT INTO simple (id, val, code) VALUES (1, 'B', 'other1') ON CONFLICT (id) DO UPDATE SET val = (SELECT simple.val || '+B') RETURNING id, val; }
step lf_old1 { INSERT INTO simple (id, val, code) VALUES (1, 'B', 'other1') ON CONFLICT (id) DO UPDATE SET val = simple.val || '+B' RETURNING old.val, new.val; }
step lf_row1 { INSERT INTO simple (id, val, code) VALUES (1, 'B', 'other1') ON CONFLICT (id) DO UPDATE SET (val, code) = (simple.val || '+B', 'set') WHERE simple.val <> 'never' RETURNING *; }
step lf_read50 { SELECT id, val, code FROM simple WHERE id IN (50, 550) ORDER BY id; }
step lf_read1 { SELECT id, val, code FROM simple WHERE id IN (1, 501) ORDER BY id; }

session hold_main
setup { SET client_min_messages = warning; }
step hm_begin { BEGIN; }
step hm_a51 { INSERT INTO simple (id, val, code) VALUES (51, 'A', 'code51') ON CONFLICT (id) DO UPDATE SET val = simple.val || '+A'; }
step hm_commit { COMMIT; }

session late_main
setup { SET client_min_messages = warning; }
step lm_sub51 { INSERT INTO simple (id, val, code) VALUES (51, 'B', 'other51') ON CONFLICT (id) DO UPDATE SET val = (SELECT simple.val || '+B') RETURNING id, val; }
step lm_old51 { INSERT INTO simple (id, val, code) VALUES (51, 'B', 'other51') ON CONFLICT (id) DO UPDATE SET val = simple.val || '+B' RETURNING old.val, new.val; }
step lm_row51 { INSERT INTO simple (id, val, code) VALUES (51, 'B', 'other51') ON CONFLICT (id) DO UPDATE SET (val, code) = (simple.val || '+B', 'set') WHERE simple.val <> 'never' RETURNING *; }
step lm_read51 { SELECT id, val, code FROM simple WHERE id IN (51, 551) ORDER BY id; }

permutation hf_begin hf_a50 lf_sub50 hf_commit lf_read50
permutation hm_begin hm_a51 lm_sub51 hm_commit lm_read51
permutation hf_begin hf_a1 lf_sub1 hf_commit lf_read1
permutation hf_begin hf_a50 lf_old50 hf_commit lf_read50
permutation hm_begin hm_a51 lm_old51 hm_commit lm_read51
permutation hf_begin hf_a1 lf_old1 hf_commit lf_read1
permutation hf_begin hf_a50 lf_row50 hf_commit lf_read50
permutation hm_begin hm_a51 lm_row51 hm_commit lm_read51
permutation hf_begin hf_a1 lf_row1 hf_commit lf_read1
