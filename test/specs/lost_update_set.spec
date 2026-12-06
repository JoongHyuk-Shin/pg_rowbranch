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
step lm_s1 { UPDATE items SET val = val || '+B' WHERE id = 21 RETURNING *; }
step lm_s2 { UPDATE items SET (val, n) = (val || '+B', n + 1) WHERE id = 21 RETURNING val, n; }
step lm_s3 { UPDATE items SET val = val || '+B', n = DEFAULT WHERE id = 21 RETURNING val, n; }
step lm_s4 { UPDATE items SET val = val || '+B' WHERE id = 21 RETURNING old.val, new.val; }
step lm_s5 { DELETE FROM items WHERE id = 21 RETURNING *; }
step lm_read { SELECT * FROM items WHERE id = 21; }

session late_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step lfi_s1 { UPDATE items SET val = val || '+B' WHERE id = 1 RETURNING *; }
step lfi_s2 { UPDATE items SET (val, n) = (val || '+B', n + 1) WHERE id = 1 RETURNING val, n; }
step lfi_s3 { UPDATE items SET val = val || '+B', n = DEFAULT WHERE id = 1 RETURNING val, n; }
step lfi_s4 { UPDATE items SET val = val || '+B' WHERE id = 1 RETURNING old.val, new.val; }
step lfi_s5 { DELETE FROM items WHERE id = 1 RETURNING *; }
step lfi_read { SELECT * FROM items WHERE id = 1; }
step lfo_s1 { UPDATE items SET val = val || '+B' WHERE id = 11 RETURNING *; }
step lfo_s2 { UPDATE items SET (val, n) = (val || '+B', n + 1) WHERE id = 11 RETURNING val, n; }
step lfo_s3 { UPDATE items SET val = val || '+B', n = DEFAULT WHERE id = 11 RETURNING val, n; }
step lfo_s4 { UPDATE items SET val = val || '+B' WHERE id = 11 RETURNING old.val, new.val; }
step lfo_s5 { DELETE FROM items WHERE id = 11 RETURNING *; }
step lfo_read { SELECT * FROM items WHERE id = 11; }

permutation hf_begin hfi_first lfi_s1 hf_commit lfi_read
permutation hf_begin hfo_first lfo_s1 hf_commit lfo_read
permutation hm_begin hm_first lm_s1 hm_commit lm_read
permutation hf_begin hfi_first lfi_s2 hf_commit lfi_read
permutation hf_begin hfo_first lfo_s2 hf_commit lfo_read
permutation hm_begin hm_first lm_s2 hm_commit lm_read
permutation hf_begin hfi_first lfi_s3 hf_commit lfi_read
permutation hf_begin hfo_first lfo_s3 hf_commit lfo_read
permutation hm_begin hm_first lm_s3 hm_commit lm_read
permutation hf_begin hfi_first lfi_s4 hf_commit lfi_read
permutation hf_begin hfo_first lfo_s4 hf_commit lfo_read
permutation hm_begin hm_first lm_s4 hm_commit lm_read
permutation hf_begin hfi_first lfi_s5 hf_commit lfi_read
permutation hf_begin hfo_first lfo_s5 hf_commit lfo_read
permutation hm_begin hm_first lm_s5 hm_commit lm_read
