setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE TABLE shop (id int PRIMARY KEY, qty int, note text, twice int GENERATED ALWAYS AS (qty * 2) VIRTUAL);
  INSERT INTO shop SELECT k, k + 2, 'n' FROM generate_series(1, 60) k;
  SELECT rowbranch.enable('shop');
  SELECT rowbranch.create_branch('f');
  SET rowbranch.branch = 'f';
  UPDATE shop SET note = note WHERE id > 40;
  RESET rowbranch.branch;
}

teardown
{
  SET client_min_messages = warning;
  DROP TABLE shop;
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
}

session hold_main
setup { SET client_min_messages = warning; }
step hm_begin { BEGIN; }
step hm_update { UPDATE shop SET qty = qty + 5 WHERE id = 11; }
step hm_commit { COMMIT; }

session hold_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step hf_begin { BEGIN; }
step hfi_update { UPDATE shop SET qty = qty + 5 WHERE id = 31; }
step hfo_update { UPDATE shop SET qty = qty + 5 WHERE id = 51; }
step hf_commit { COMMIT; }

session on_main
setup { SET client_min_messages = warning; }
step m_update { SELECT id, qty, twice FROM shop WHERE id = 3 FOR UPDATE; }
step m_share { SELECT twice FROM shop WHERE id IN (4, 5) ORDER BY id FOR SHARE; }
step m_no_key { SELECT id, twice + 1 FROM shop WHERE twice = 16 FOR NO KEY UPDATE; }
step m_key_share { SELECT t.twice, t.note FROM shop t WHERE t.id = 7 FOR KEY SHARE OF t; }
step m_skip { SELECT id, qty, twice FROM shop WHERE id = 8 FOR UPDATE SKIP LOCKED; }
step m_nowait { SELECT id, qty, twice FROM shop WHERE id = 9 FOR UPDATE NOWAIT; }
step m_written { SELECT id, qty, twice FROM shop WHERE id = 45 FOR UPDATE; }
step m_plain { SELECT id, qty, twice FROM shop WHERE id = 10; }
step lm_lock { SELECT id, qty, twice FROM shop WHERE id = 11 FOR UPDATE; }
step lm_read { SELECT id, qty, twice FROM shop WHERE id = 11; }

session on_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step f_update { SELECT id, qty, twice FROM shop WHERE id = 3 FOR UPDATE; }
step f_share { SELECT twice FROM shop WHERE id IN (4, 5) ORDER BY id FOR SHARE; }
step f_no_key { SELECT id, twice + 1 FROM shop WHERE twice = 16 FOR NO KEY UPDATE; }
step f_key_share { SELECT t.twice, t.note FROM shop t WHERE t.id = 7 FOR KEY SHARE OF t; }
step f_skip { SELECT id, qty, twice FROM shop WHERE id = 8 FOR UPDATE SKIP LOCKED; }
step f_nowait { SELECT id, qty, twice FROM shop WHERE id = 9 FOR UPDATE NOWAIT; }
step f_written { SELECT id, qty, twice FROM shop WHERE id = 45 FOR UPDATE; }
step f_plain { SELECT id, qty, twice FROM shop WHERE id = 10; }
step lfi_lock { SELECT id, qty, twice FROM shop WHERE id = 31 FOR UPDATE; }
step lfi_read { SELECT id, qty, twice FROM shop WHERE id = 31; }
step lfo_lock { SELECT id, qty, twice FROM shop WHERE id = 51 FOR UPDATE; }
step lfo_read { SELECT id, qty, twice FROM shop WHERE id = 51; }

permutation
  m_update m_share m_no_key m_key_share m_skip m_nowait m_written m_plain
  f_update f_share f_no_key f_key_share f_skip f_nowait f_written f_plain
permutation hm_begin hm_update lm_lock hm_commit lm_read
permutation hf_begin hfi_update lfi_lock hf_commit lfi_read
permutation hf_begin hfo_update lfo_lock hf_commit lfo_read
