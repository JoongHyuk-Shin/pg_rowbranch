setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE TABLE shop (id int PRIMARY KEY, qty int, note text);
  INSERT INTO shop SELECT k, 5, 'n' FROM generate_series(1, 60) k;
  CREATE VIEW shop_view AS SELECT id, qty, note FROM shop;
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
  DROP VIEW shop_view;
  DROP TABLE shop;
  DROP FUNCTION sqlstate_of(text);
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
}

session hold_main
setup { SET client_min_messages = warning; }
step hm_begin { BEGIN; }
step hm_update { UPDATE shop SET qty = qty + 2, note = note || 'A' WHERE id = 1; }
step hm_commit { COMMIT; }

session hold_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step hf_begin { BEGIN; }
step hf_update_inherited { UPDATE shop SET qty = qty + 2, note = note || 'A' WHERE id = 21; }
step hf_update_own { UPDATE shop SET qty = qty + 2, note = note || 'A' WHERE id = 41; }
step hf_commit { COMMIT; }

session late_main
setup { SET client_min_messages = warning; }
step lm_lock { SELECT id, qty FROM shop_view WHERE id = 1 FOR UPDATE; }
step lm_nowait { SELECT sqlstate_of('SELECT id, qty FROM shop_view WHERE id = 1 FOR UPDATE NOWAIT'); }
step lm_read { SELECT id, qty, note FROM shop WHERE id = 1; }

session late_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step lfi_lock { SELECT id, qty FROM shop_view WHERE id = 21 FOR UPDATE; }
step lfi_nowait { SELECT sqlstate_of('SELECT id, qty FROM shop_view WHERE id = 21 FOR UPDATE NOWAIT'); }
step lfi_read { SELECT id, qty, note FROM shop WHERE id = 21; }
step lfo_lock { SELECT id, qty FROM shop_view WHERE id = 41 FOR UPDATE; }
step lfo_nowait { SELECT sqlstate_of('SELECT id, qty FROM shop_view WHERE id = 41 FOR UPDATE NOWAIT'); }
step lfo_read { SELECT id, qty, note FROM shop WHERE id = 41; }

permutation hm_begin hm_update lm_lock hm_commit lm_read
permutation hm_begin hm_update lm_nowait hm_commit lm_read
permutation hf_begin hf_update_inherited lfi_lock hf_commit lfi_read
permutation hf_begin hf_update_inherited lfi_nowait hf_commit lfi_read
permutation hf_begin hf_update_own lfo_lock hf_commit lfo_read
permutation hf_begin hf_update_own lfo_nowait hf_commit lfo_read
