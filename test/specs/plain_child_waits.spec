setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE TABLE shop (id int PRIMARY KEY, qty int, note text);
  INSERT INTO shop SELECT k, 5, 'n' FROM generate_series(1, 60) k;
  CREATE TABLE shop_kids (id int PRIMARY KEY, pid int REFERENCES shop);
  INSERT INTO shop_kids SELECT k, k FROM generate_series(1, 60) k;
  SELECT rowbranch.enable('shop');
  SELECT rowbranch.create_branch('f');
  SET rowbranch.branch = 'f';
  UPDATE shop SET qty = qty WHERE id > 40;
  RESET rowbranch.branch;
}

teardown
{
  SET client_min_messages = warning;
  DROP TABLE shop_kids;
  DROP TABLE shop;
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
}

session hold_main
setup { SET client_min_messages = warning; }
step hm_begin { BEGIN; }
step hm_delete_kid { DELETE FROM shop_kids WHERE id = 2; }
step hm_move_kid { UPDATE shop_kids SET pid = pid + 1 WHERE id = 2; }
step hm_rekey_kid { UPDATE shop_kids SET id = id + 500 WHERE id = 2; }
step hm_commit { COMMIT; }

session hold_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step hf_begin { BEGIN; }
step hfi_delete_kid { DELETE FROM shop_kids WHERE id = 22; }
step hfi_move_kid { UPDATE shop_kids SET pid = pid + 1 WHERE id = 22; }
step hfi_rekey_kid { UPDATE shop_kids SET id = id + 500 WHERE id = 22; }
step hfo_delete_kid { DELETE FROM shop_kids WHERE id = 42; }
step hfo_move_kid { UPDATE shop_kids SET pid = pid + 1 WHERE id = 42; }
step hfo_rekey_kid { UPDATE shop_kids SET id = id + 500 WHERE id = 42; }
step hf_commit { COMMIT; }

session late_main
setup { SET client_min_messages = warning; }
step lm_delete { DELETE FROM shop WHERE id = 2 RETURNING id; }
step lm_rekey { UPDATE shop SET id = id + 1000 WHERE id = 2 RETURNING id; }
step lm_read { SELECT (SELECT count(*) FROM shop WHERE id IN (2, 2 + 1000)), (SELECT count(*) FROM shop_kids WHERE pid = 2); }

session late_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step lfi_delete { DELETE FROM shop WHERE id = 22 RETURNING id; }
step lfi_rekey { UPDATE shop SET id = id + 1000 WHERE id = 22 RETURNING id; }
step lfi_read { SELECT (SELECT count(*) FROM shop WHERE id IN (22, 22 + 1000)), (SELECT count(*) FROM shop_kids WHERE pid = 22); }
step lfo_delete { DELETE FROM shop WHERE id = 42 RETURNING id; }
step lfo_rekey { UPDATE shop SET id = id + 1000 WHERE id = 42 RETURNING id; }
step lfo_read { SELECT (SELECT count(*) FROM shop WHERE id IN (42, 42 + 1000)), (SELECT count(*) FROM shop_kids WHERE pid = 42); }

permutation hm_begin hm_delete_kid lm_delete hm_commit lm_read
permutation hm_begin hm_move_kid lm_delete hm_commit lm_read
permutation hm_begin hm_delete_kid lm_rekey hm_commit lm_read
permutation hm_begin hm_rekey_kid lm_delete hm_commit lm_read
permutation hf_begin hfi_delete_kid lfi_delete hf_commit lfi_read
permutation hf_begin hfi_move_kid lfi_delete hf_commit lfi_read
permutation hf_begin hfi_delete_kid lfi_rekey hf_commit lfi_read
permutation hf_begin hfi_rekey_kid lfi_delete hf_commit lfi_read
permutation hf_begin hfo_delete_kid lfo_delete hf_commit lfo_read
permutation hf_begin hfo_move_kid lfo_delete hf_commit lfo_read
permutation hf_begin hfo_delete_kid lfo_rekey hf_commit lfo_read
permutation hf_begin hfo_rekey_kid lfo_delete hf_commit lfo_read
