setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL, n int DEFAULT 7, tags text[] DEFAULT E'\x7Ba,b\x7D');
  INSERT INTO items (id, val, n) SELECT k, 'v' || k, k FROM generate_series(1, 60) k;
  CREATE TABLE picks (id int PRIMARY KEY);
  INSERT INTO picks SELECT generate_series(1, 60);
  CREATE TABLE seen_keys (k int);
  SELECT rowbranch.enable('items');
  SELECT rowbranch.create_branch('f');
  SET rowbranch.branch = 'f';
  UPDATE items SET val = 'own' || id WHERE id BETWEEN 21 AND 30;
  RESET rowbranch.branch;
}

teardown
{
  SET client_min_messages = warning;
  DROP TABLE items;
  DROP TABLE picks, seen_keys;
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
}

session hold_main
setup { SET client_min_messages = warning; SET rowbranch.branch = 'main'; }
step hm_begin { BEGIN; }
step hm_first { UPDATE items SET val = val || '+A' WHERE id = 41; }
step hm_commit { COMMIT; }

session hold_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step hf_begin { BEGIN; }
step hfi_first { UPDATE items SET val = val || '+A' WHERE id = 1; }
step hfo_first { UPDATE items SET val = val || '+A' WHERE id = 21; }
step hf_commit { COMMIT; }

session late_main
setup { SET client_min_messages = warning; SET rowbranch.branch = 'main'; }
step lm_r8 { UPDATE items SET id = id + 100 WHERE id = 41 RETURNING id, val; }
step lm_r10 { WITH l AS (SELECT id FROM items WHERE id = 41 + 1000 FOR UPDATE) UPDATE items SET val = val || '+B' WHERE id = 41 RETURNING val; }
step lm_read { SELECT * FROM items WHERE id IN (41, 141) ORDER BY id; }

session late_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step lfi_r8 { UPDATE items SET id = id + 100 WHERE id = 1 RETURNING id, val; }
step lfi_r10 { WITH l AS (SELECT id FROM items WHERE id = 1 + 1000 FOR UPDATE) UPDATE items SET val = val || '+B' WHERE id = 1 RETURNING val; }
step lfi_read { SELECT * FROM items WHERE id IN (1, 101) ORDER BY id; }
step lfo_r8 { UPDATE items SET id = id + 100 WHERE id = 21 RETURNING id, val; }
step lfo_r10 { WITH l AS (SELECT id FROM items WHERE id = 21 + 1000 FOR UPDATE) UPDATE items SET val = val || '+B' WHERE id = 21 RETURNING val; }
step lfo_read { SELECT * FROM items WHERE id IN (21, 121) ORDER BY id; }

permutation hf_begin hfi_first lfi_r8 hf_commit lfi_read
permutation hf_begin hfo_first lfo_r8 hf_commit lfo_read
permutation hm_begin hm_first lm_r8 hm_commit lm_read
permutation hf_begin hfi_first lfi_r10 hf_commit lfi_read
permutation hf_begin hfo_first lfo_r10 hf_commit lfo_read
permutation hm_begin hm_first lm_r10 hm_commit lm_read
