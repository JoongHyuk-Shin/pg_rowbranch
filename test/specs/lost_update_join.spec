setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL, n int DEFAULT 7);
  INSERT INTO items SELECT k, 'v' || k, k FROM generate_series(1, 30) k;
  CREATE TABLE picks (id int PRIMARY KEY);
  INSERT INTO picks SELECT generate_series(1, 30);
  SELECT rowbranch.enable('items');
  SELECT rowbranch.create_branch('f');
  SET rowbranch.branch = 'f';
  UPDATE items SET val = 'own' || id WHERE id BETWEEN 11 AND 19;
  RESET rowbranch.branch;
}

teardown
{
  SET client_min_messages = warning;
  DROP TABLE items;
  DROP TABLE picks;
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
}

session hold_main
setup { SET client_min_messages = warning; SET rowbranch.branch = 'main'; }
step hm_begin { BEGIN; }
step hm_first { UPDATE items SET val = val || '+A' WHERE id = 21; }
step hm_commit { COMMIT; }

session hold_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step hf_begin { BEGIN; }
step hfi_first { UPDATE items SET val = val || '+A' WHERE id = 1; }
step hfo_first { UPDATE items SET val = val || '+A' WHERE id = 11; }
step hf_commit { COMMIT; }

session late_main
setup { SET client_min_messages = warning; SET rowbranch.branch = 'main'; }
step lm_j1 { UPDATE items SET val = val || '+B' WHERE id = (SELECT id FROM picks WHERE id = 21) RETURNING val; }
step lm_j2 { UPDATE items SET val = val || (SELECT '+B') WHERE id = 21 RETURNING val; }
step lm_j3 { UPDATE items t SET val = t.val || '+B' FROM picks p WHERE t.id = p.id AND p.id = 21 RETURNING t.val; }
step lm_j4 { WITH w AS (SELECT 21 AS id) UPDATE items t SET val = t.val || '+B' FROM w WHERE t.id = w.id RETURNING t.val; }
step lm_j5 { DELETE FROM items t USING picks p WHERE t.id = p.id AND p.id = 21 RETURNING t.val; }
step lm_read { SELECT * FROM items WHERE id = 21; }

session late_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step lfi_j1 { UPDATE items SET val = val || '+B' WHERE id = (SELECT id FROM picks WHERE id = 1) RETURNING val; }
step lfi_j2 { UPDATE items SET val = val || (SELECT '+B') WHERE id = 1 RETURNING val; }
step lfi_j3 { UPDATE items t SET val = t.val || '+B' FROM picks p WHERE t.id = p.id AND p.id = 1 RETURNING t.val; }
step lfi_j4 { WITH w AS (SELECT 1 AS id) UPDATE items t SET val = t.val || '+B' FROM w WHERE t.id = w.id RETURNING t.val; }
step lfi_j5 { DELETE FROM items t USING picks p WHERE t.id = p.id AND p.id = 1 RETURNING t.val; }
step lfi_read { SELECT * FROM items WHERE id = 1; }
step lfo_j1 { UPDATE items SET val = val || '+B' WHERE id = (SELECT id FROM picks WHERE id = 11) RETURNING val; }
step lfo_j2 { UPDATE items SET val = val || (SELECT '+B') WHERE id = 11 RETURNING val; }
step lfo_j3 { UPDATE items t SET val = t.val || '+B' FROM picks p WHERE t.id = p.id AND p.id = 11 RETURNING t.val; }
step lfo_j4 { WITH w AS (SELECT 11 AS id) UPDATE items t SET val = t.val || '+B' FROM w WHERE t.id = w.id RETURNING t.val; }
step lfo_j5 { DELETE FROM items t USING picks p WHERE t.id = p.id AND p.id = 11 RETURNING t.val; }
step lfo_read { SELECT * FROM items WHERE id = 11; }

permutation hf_begin hfi_first lfi_j1 hf_commit lfi_read
permutation hf_begin hfo_first lfo_j1 hf_commit lfo_read
permutation hm_begin hm_first lm_j1 hm_commit lm_read
permutation hf_begin hfi_first lfi_j2 hf_commit lfi_read
permutation hf_begin hfo_first lfo_j2 hf_commit lfo_read
permutation hm_begin hm_first lm_j2 hm_commit lm_read
permutation hf_begin hfi_first lfi_j3 hf_commit lfi_read
permutation hf_begin hfo_first lfo_j3 hf_commit lfo_read
permutation hm_begin hm_first lm_j3 hm_commit lm_read
permutation hf_begin hfi_first lfi_j4 hf_commit lfi_read
permutation hf_begin hfo_first lfo_j4 hf_commit lfo_read
permutation hm_begin hm_first lm_j4 hm_commit lm_read
permutation hf_begin hfi_first lfi_j5 hf_commit lfi_read
permutation hf_begin hfo_first lfo_j5 hf_commit lfo_read
permutation hm_begin hm_first lm_j5 hm_commit lm_read
