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
step lm_r1 { UPDATE items t SET val = t.val || '+B' FROM picks p WHERE t.id = p.id AND p.id = 41 RETURNING t.val, p.id; }
step lm_r2 { UPDATE items t SET val = t.val || '+B' FROM picks p WHERE t.id = p.id AND p.id = 41 RETURNING *; }
step lm_r3 { DELETE FROM items t USING picks p WHERE t.id = p.id AND p.id = 41 RETURNING t.val, p.id; }
step lm_r4 { WITH noted AS (INSERT INTO seen_keys VALUES (41) RETURNING k) UPDATE items SET val = val || '+B' WHERE id = 41 RETURNING val; }
step lm_r5 { UPDATE items SET (val, n) = (SELECT val || '+B', n + 1) WHERE id = 41 RETURNING val, n; }
step lm_read { SELECT * FROM items WHERE id IN (41, 141) ORDER BY id; }

session late_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step lfi_r1 { UPDATE items t SET val = t.val || '+B' FROM picks p WHERE t.id = p.id AND p.id = 1 RETURNING t.val, p.id; }
step lfi_r2 { UPDATE items t SET val = t.val || '+B' FROM picks p WHERE t.id = p.id AND p.id = 1 RETURNING *; }
step lfi_r3 { DELETE FROM items t USING picks p WHERE t.id = p.id AND p.id = 1 RETURNING t.val, p.id; }
step lfi_r4 { WITH noted AS (INSERT INTO seen_keys VALUES (1) RETURNING k) UPDATE items SET val = val || '+B' WHERE id = 1 RETURNING val; }
step lfi_r5 { UPDATE items SET (val, n) = (SELECT val || '+B', n + 1) WHERE id = 1 RETURNING val, n; }
step lfi_read { SELECT * FROM items WHERE id IN (1, 101) ORDER BY id; }
step lfo_r1 { UPDATE items t SET val = t.val || '+B' FROM picks p WHERE t.id = p.id AND p.id = 21 RETURNING t.val, p.id; }
step lfo_r2 { UPDATE items t SET val = t.val || '+B' FROM picks p WHERE t.id = p.id AND p.id = 21 RETURNING *; }
step lfo_r3 { DELETE FROM items t USING picks p WHERE t.id = p.id AND p.id = 21 RETURNING t.val, p.id; }
step lfo_r4 { WITH noted AS (INSERT INTO seen_keys VALUES (21) RETURNING k) UPDATE items SET val = val || '+B' WHERE id = 21 RETURNING val; }
step lfo_r5 { UPDATE items SET (val, n) = (SELECT val || '+B', n + 1) WHERE id = 21 RETURNING val, n; }
step lfo_read { SELECT * FROM items WHERE id IN (21, 121) ORDER BY id; }

permutation hf_begin hfi_first lfi_r1 hf_commit lfi_read
permutation hf_begin hfo_first lfo_r1 hf_commit lfo_read
permutation hm_begin hm_first lm_r1 hm_commit lm_read
permutation hf_begin hfi_first lfi_r2 hf_commit lfi_read
permutation hf_begin hfo_first lfo_r2 hf_commit lfo_read
permutation hm_begin hm_first lm_r2 hm_commit lm_read
permutation hf_begin hfi_first lfi_r3 hf_commit lfi_read
permutation hf_begin hfo_first lfo_r3 hf_commit lfo_read
permutation hm_begin hm_first lm_r3 hm_commit lm_read
permutation hf_begin hfi_first lfi_r4 hf_commit lfi_read
permutation hf_begin hfo_first lfo_r4 hf_commit lfo_read
permutation hm_begin hm_first lm_r4 hm_commit lm_read
permutation hf_begin hfi_first lfi_r5 hf_commit lfi_read
permutation hf_begin hfo_first lfo_r5 hf_commit lfo_read
permutation hm_begin hm_first lm_r5 hm_commit lm_read
