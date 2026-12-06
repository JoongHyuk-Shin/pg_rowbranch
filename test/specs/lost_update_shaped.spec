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
step lm_r6 { UPDATE items SET val = val || '+B' WHERE id IN (SELECT s.id FROM items s WHERE s.id = 41) RETURNING val; }
step lm_r7 { MERGE INTO items t USING (VALUES (41)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = t.val || '+B' RETURNING t.val; }
step lm_r9 { UPDATE items SET tags[1] = tags[1] || '+B' WHERE id = 41 RETURNING val, tags; }
step lm_read { SELECT * FROM items WHERE id IN (41, 141) ORDER BY id; }

session late_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step lfi_r6 { UPDATE items SET val = val || '+B' WHERE id IN (SELECT s.id FROM items s WHERE s.id = 1) RETURNING val; }
step lfi_r7 { MERGE INTO items t USING (VALUES (1)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = t.val || '+B' RETURNING t.val; }
step lfi_r9 { UPDATE items SET tags[1] = tags[1] || '+B' WHERE id = 1 RETURNING val, tags; }
step lfi_read { SELECT * FROM items WHERE id IN (1, 101) ORDER BY id; }
step lfo_r6 { UPDATE items SET val = val || '+B' WHERE id IN (SELECT s.id FROM items s WHERE s.id = 21) RETURNING val; }
step lfo_r7 { MERGE INTO items t USING (VALUES (21)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = t.val || '+B' RETURNING t.val; }
step lfo_r9 { UPDATE items SET tags[1] = tags[1] || '+B' WHERE id = 21 RETURNING val, tags; }
step lfo_read { SELECT * FROM items WHERE id IN (21, 121) ORDER BY id; }

permutation hf_begin hfi_first lfi_r6 hf_commit lfi_read
permutation hf_begin hfo_first lfo_r6 hf_commit lfo_read
permutation hm_begin hm_first lm_r6 hm_commit lm_read
permutation hf_begin hfi_first lfi_r7 hf_commit lfi_read
permutation hf_begin hfo_first lfo_r7 hf_commit lfo_read
permutation hm_begin hm_first lm_r7 hm_commit lm_read
permutation hf_begin hfi_first lfi_r9 hf_commit lfi_read
permutation hf_begin hfo_first lfo_r9 hf_commit lfo_read
permutation hm_begin hm_first lm_r9 hm_commit lm_read
