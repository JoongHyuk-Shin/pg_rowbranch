setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE TABLE shop (id int PRIMARY KEY, qty int, note text);
  INSERT INTO shop SELECT k, 5, 'n' FROM generate_series(1, 60) k;
  CREATE FUNCTION sqlstate_of(statement text) RETURNS text LANGUAGE plpgsql AS $$
  BEGIN EXECUTE statement; RETURN 'ok'; EXCEPTION WHEN OTHERS THEN RETURN SQLSTATE; END $$;
  SELECT rowbranch.enable('shop');
  SELECT rowbranch.create_branch('f');
  SET rowbranch.branch = 'f';
  UPDATE shop SET qty = qty WHERE id > 40;
  RESET rowbranch.branch;
}

teardown
{
  SET client_min_messages = warning;
  DROP TABLE shop;
  DROP FUNCTION sqlstate_of(text);
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
}

session hold_main
setup { SET client_min_messages = warning; }
step hm_begin { BEGIN; }
step hm_update { UPDATE shop SET qty = qty + 2 WHERE id = 1; }
step hm_no_key { SELECT id FROM shop WHERE id = 1 FOR NO KEY UPDATE; }
step hm_delete { DELETE FROM shop WHERE id = 1; }
step hm_commit { COMMIT; }

session hold_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step hf_begin { BEGIN; }
step hfi_update { UPDATE shop SET qty = qty + 2 WHERE id = 21; }
step hfi_no_key { SELECT id FROM shop WHERE id = 21 FOR NO KEY UPDATE; }
step hfi_delete { DELETE FROM shop WHERE id = 21; }
step hfo_update { UPDATE shop SET qty = qty + 2 WHERE id = 41; }
step hfo_no_key { SELECT id FROM shop WHERE id = 41 FOR NO KEY UPDATE; }
step hfo_delete { DELETE FROM shop WHERE id = 41; }
step hf_commit { COMMIT; }

session late_main
setup { SET client_min_messages = warning; }
step lm_key_share { SELECT id, qty FROM shop WHERE id = 1 FOR KEY SHARE; }
step lm_skip { SELECT id, qty FROM shop WHERE id = 1 FOR KEY SHARE SKIP LOCKED; }
step lm_nowait { SELECT id, qty FROM shop WHERE id = 1 FOR KEY SHARE NOWAIT; }
step lm_share_nowait { SELECT sqlstate_of('SELECT id, qty FROM shop WHERE id = 1 FOR SHARE NOWAIT'); }
step lm_read { SELECT id, qty FROM shop WHERE id = 1; }

session late_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step lfi_key_share { SELECT id, qty FROM shop WHERE id = 21 FOR KEY SHARE; }
step lfi_skip { SELECT id, qty FROM shop WHERE id = 21 FOR KEY SHARE SKIP LOCKED; }
step lfi_nowait { SELECT id, qty FROM shop WHERE id = 21 FOR KEY SHARE NOWAIT; }
step lfi_share_nowait { SELECT sqlstate_of('SELECT id, qty FROM shop WHERE id = 21 FOR SHARE NOWAIT'); }
step lfi_read { SELECT id, qty FROM shop WHERE id = 21; }
step lfo_key_share { SELECT id, qty FROM shop WHERE id = 41 FOR KEY SHARE; }
step lfo_skip { SELECT id, qty FROM shop WHERE id = 41 FOR KEY SHARE SKIP LOCKED; }
step lfo_nowait { SELECT id, qty FROM shop WHERE id = 41 FOR KEY SHARE NOWAIT; }
step lfo_share_nowait { SELECT sqlstate_of('SELECT id, qty FROM shop WHERE id = 41 FOR SHARE NOWAIT'); }
step lfo_read { SELECT id, qty FROM shop WHERE id = 41; }

permutation hm_begin hm_update lm_key_share hm_commit lm_read
permutation hm_begin hm_update lm_skip hm_commit lm_read
permutation hm_begin hm_update lm_nowait hm_commit lm_read
permutation hm_begin hm_no_key lm_nowait hm_commit lm_read
permutation hm_begin hm_update lm_share_nowait hm_commit lm_read
permutation hm_begin hm_delete lm_key_share hm_commit lm_read
permutation hf_begin hfi_update lfi_key_share hf_commit lfi_read
permutation hf_begin hfi_update lfi_skip hf_commit lfi_read
permutation hf_begin hfi_update lfi_nowait hf_commit lfi_read
permutation hf_begin hfi_no_key lfi_nowait hf_commit lfi_read
permutation hf_begin hfi_update lfi_share_nowait hf_commit lfi_read
permutation hf_begin hfi_delete lfi_key_share hf_commit lfi_read
permutation hf_begin hfo_update lfo_key_share hf_commit lfo_read
permutation hf_begin hfo_update lfo_skip hf_commit lfo_read
permutation hf_begin hfo_update lfo_nowait hf_commit lfo_read
permutation hf_begin hfo_no_key lfo_nowait hf_commit lfo_read
permutation hf_begin hfo_update lfo_share_nowait hf_commit lfo_read
permutation hf_begin hfo_delete lfo_key_share hf_commit lfo_read
