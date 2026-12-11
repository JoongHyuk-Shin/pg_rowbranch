setup
{
  SET client_min_messages = warning;
  CREATE ROLE bob;
  CREATE TABLE shop (id int PRIMARY KEY, pid int, note text, secret int DEFAULT 5);
  INSERT INTO shop (id, pid, note) SELECT k * 100 + n, 5, 'item' FROM generate_series(7, 8) k, generate_series(0, 9) n;
  ALTER TABLE shop ENABLE ROW LEVEL SECURITY;
  CREATE POLICY shop_p ON shop USING (secret < 20);
  GRANT SELECT (id, pid, note), UPDATE (pid, note) ON shop TO bob;
  CREATE TABLE twin (id int PRIMARY KEY, pid int, note text, secret int DEFAULT 5);
  INSERT INTO twin (id, pid, note) SELECT k * 100 + n, 5, 'item' FROM generate_series(7, 9) k, generate_series(0, 9) n;
  ALTER TABLE twin ENABLE ROW LEVEL SECURITY;
  CREATE POLICY twin_p ON twin USING (secret < 20);
  GRANT SELECT (id, pid, note), UPDATE (pid, note) ON twin TO bob;
  CREATE EXTENSION pg_rowbranch;
  SELECT rowbranch.enable('shop');
  SELECT rowbranch.create_branch('f');
  SET rowbranch.branch = 'f';
  INSERT INTO shop (id, pid, note) SELECT 900 + n, 5, 'item' FROM generate_series(0, 9) n;
  RESET rowbranch.branch;
}

teardown
{
  SET client_min_messages = warning;
  DROP TABLE shop;
  DROP TABLE twin;
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
  DROP ROLE bob;
}

session hold_main
setup { SET client_min_messages = warning; SET rowbranch.branch = 'main'; }
step hm_begin { BEGIN; }
step hm_hide_twin { UPDATE twin SET secret = 25 WHERE id = 700; }
step hm_hide { UPDATE shop SET secret = 25 WHERE id = 700; }
step hm_hide_twin_share { UPDATE twin SET secret = 25 WHERE id = 701; }
step hm_hide_share { UPDATE shop SET secret = 25 WHERE id = 701; }
step hm_keep_twin { UPDATE twin SET pid = 7 WHERE id = 702; }
step hm_keep { UPDATE shop SET pid = 7 WHERE id = 702; }
step hm_hide_twin_inherited { UPDATE twin SET secret = 25 WHERE id = 800; }
step hm_hide_twin_own { UPDATE twin SET secret = 25 WHERE id = 900; }
step hm_commit { COMMIT; }

session hold_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step hf_begin { BEGIN; }
step hf_hide_inherited { UPDATE shop SET secret = 25 WHERE id = 800; }
step hf_hide_own { UPDATE shop SET secret = 25 WHERE id = 900; }
step hf_commit { COMMIT; }

session bob_main
setup { SET client_min_messages = warning; RESET ROLE; SET rowbranch.branch = 'main'; }
step bm_lock_twin { SET ROLE bob; SELECT id, pid, note FROM twin WHERE id = 700 FOR UPDATE; }
step bm_lock { SET ROLE bob; SELECT id, pid, note FROM shop WHERE id = 700 FOR UPDATE; }
step bm_share_twin { SET ROLE bob; SELECT id, pid, note FROM twin WHERE id = 701 FOR SHARE; }
step bm_share { SET ROLE bob; SELECT id, pid, note FROM shop WHERE id = 701 FOR SHARE; }
step bm_kept_twin { SET ROLE bob; SELECT id, pid, note FROM twin WHERE id = 702 FOR UPDATE; }
step bm_kept { SET ROLE bob; SELECT id, pid, note FROM shop WHERE id = 702 FOR UPDATE; }
step bm_lock_twin_inherited { SET ROLE bob; SELECT id, pid, note FROM twin WHERE id = 800 FOR UPDATE; }
step bm_lock_twin_own { SET ROLE bob; SELECT id, pid, note FROM twin WHERE id = 900 FOR UPDATE; }

session bob_f
setup { SET client_min_messages = warning; RESET ROLE; SET rowbranch.branch = 'f'; }
step bf_lock_inherited { SET ROLE bob; SELECT id, pid, note FROM shop WHERE id = 800 FOR UPDATE; }
step bf_lock_own { SET ROLE bob; SELECT id, pid, note FROM shop WHERE id = 900 FOR UPDATE; }

permutation hm_begin hm_hide_twin bm_lock_twin hm_commit
permutation hm_begin hm_hide bm_lock hm_commit
permutation hm_begin hm_hide_twin_share bm_share_twin hm_commit
permutation hm_begin hm_hide_share bm_share hm_commit
permutation hm_begin hm_keep_twin bm_kept_twin hm_commit
permutation hm_begin hm_keep bm_kept hm_commit
permutation hm_begin hm_hide_twin_inherited bm_lock_twin_inherited hm_commit
permutation hf_begin hf_hide_inherited bf_lock_inherited hf_commit
permutation hm_begin hm_hide_twin_own bm_lock_twin_own hm_commit
permutation hf_begin hf_hide_own bf_lock_own hf_commit
