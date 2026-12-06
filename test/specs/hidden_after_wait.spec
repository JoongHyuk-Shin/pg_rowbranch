setup
{
  SET client_min_messages = warning;
  CREATE ROLE bob;
  CREATE TABLE shop (id int PRIMARY KEY, pid int, note text);
  INSERT INTO shop SELECT k * 100 + n, 5, 'n' FROM generate_series(7, 8) k, generate_series(0, 9) n;
  ALTER TABLE shop ENABLE ROW LEVEL SECURITY;
  CREATE POLICY shop_p ON shop USING (pid < 20) WITH CHECK (pid < 10);
  GRANT SELECT, UPDATE, DELETE ON shop TO bob;
  CREATE EXTENSION pg_rowbranch;
  SELECT rowbranch.enable('shop');
  SELECT rowbranch.create_branch('f');
  SET rowbranch.branch = 'f';
  INSERT INTO shop SELECT 900 + n, 5, 'n' FROM generate_series(0, 9) n;
  RESET rowbranch.branch;
}

teardown
{
  SET client_min_messages = warning;
  DROP TABLE shop;
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
  DROP ROLE bob;
}

session hold_main
setup { SET client_min_messages = warning; SET rowbranch.branch = 'main'; }
step hm_begin { BEGIN; }
step hm_hide { UPDATE shop SET pid = 25 WHERE id = 700; }
step hm_keep { UPDATE shop SET pid = 15 WHERE id = 700; }
step hm_delete { DELETE FROM shop WHERE id = 700; }
step hm_commit { COMMIT; }
step hm_read { SELECT id, pid, note FROM shop WHERE id = 700; }

session hold_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step hf_begin { BEGIN; }
step hfi_hide { UPDATE shop SET pid = 25 WHERE id = 800; }
step hfi_keep { UPDATE shop SET pid = 15 WHERE id = 800; }
step hfi_delete { DELETE FROM shop WHERE id = 800; }
step hfo_hide { UPDATE shop SET pid = 25 WHERE id = 900; }
step hfo_keep { UPDATE shop SET pid = 15 WHERE id = 900; }
step hfo_delete { DELETE FROM shop WHERE id = 900; }
step hf_commit { COMMIT; }
step hfi_read { SELECT id, pid, note FROM shop WHERE id = 800; }
step hfo_read { SELECT id, pid, note FROM shop WHERE id = 900; }

session bob_main
setup { SET client_min_messages = warning; RESET ROLE; SET rowbranch.branch = 'main'; }
step bm_delete { SET ROLE bob; DELETE FROM shop WHERE id = 700 RETURNING id, pid, note; }
step bm_note { SET ROLE bob; UPDATE shop SET note = 'bob' WHERE id = 700 RETURNING id, pid, note; }
step bm_back { SET ROLE bob; UPDATE shop SET pid = 5 WHERE id = 700 RETURNING id, pid, note; }
step bm_lock { SET ROLE bob; SELECT id, pid, note FROM shop WHERE id = 700 FOR UPDATE; }

session bob_f
setup { SET client_min_messages = warning; RESET ROLE; SET rowbranch.branch = 'f'; }
step bfi_delete { SET ROLE bob; DELETE FROM shop WHERE id = 800 RETURNING id, pid, note; }
step bfi_note { SET ROLE bob; UPDATE shop SET note = 'bob' WHERE id = 800 RETURNING id, pid, note; }
step bfi_back { SET ROLE bob; UPDATE shop SET pid = 5 WHERE id = 800 RETURNING id, pid, note; }
step bfi_lock { SET ROLE bob; SELECT id, pid, note FROM shop WHERE id = 800 FOR UPDATE; }
step bfo_delete { SET ROLE bob; DELETE FROM shop WHERE id = 900 RETURNING id, pid, note; }
step bfo_note { SET ROLE bob; UPDATE shop SET note = 'bob' WHERE id = 900 RETURNING id, pid, note; }
step bfo_back { SET ROLE bob; UPDATE shop SET pid = 5 WHERE id = 900 RETURNING id, pid, note; }
step bfo_lock { SET ROLE bob; SELECT id, pid, note FROM shop WHERE id = 900 FOR UPDATE; }

permutation hm_begin hm_hide bm_delete hm_commit hm_read
permutation hm_begin hm_hide bm_note hm_commit hm_read
permutation hm_begin hm_hide bm_back hm_commit hm_read
permutation hm_begin hm_keep bm_note hm_commit hm_read
permutation hm_begin hm_delete bm_note hm_commit hm_read
permutation hm_begin hm_hide bm_lock hm_commit hm_read
permutation hf_begin hfi_hide bfi_delete hf_commit hfi_read
permutation hf_begin hfi_hide bfi_note hf_commit hfi_read
permutation hf_begin hfi_hide bfi_back hf_commit hfi_read
permutation hf_begin hfi_keep bfi_note hf_commit hfi_read
permutation hf_begin hfi_delete bfi_note hf_commit hfi_read
permutation hf_begin hfi_hide bfi_lock hf_commit hfi_read
permutation hf_begin hfo_hide bfo_delete hf_commit hfo_read
permutation hf_begin hfo_hide bfo_note hf_commit hfo_read
permutation hf_begin hfo_hide bfo_back hf_commit hfo_read
permutation hf_begin hfo_keep bfo_note hf_commit hfo_read
permutation hf_begin hfo_delete bfo_note hf_commit hfo_read
permutation hf_begin hfo_hide bfo_lock hf_commit hfo_read
