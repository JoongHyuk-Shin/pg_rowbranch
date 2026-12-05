setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE TABLE shop (id int PRIMARY KEY, qty int, note text);
  INSERT INTO shop SELECT k, k % 4, 'n' FROM generate_series(1, 60) k;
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
step hm_lock { SELECT id FROM shop WHERE id = 36 FOR UPDATE; }
step hm_commit { COMMIT; }

session hold_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step hf_begin { BEGIN; }
step hfi_lock { SELECT id FROM shop WHERE id = 40 FOR UPDATE; }
step hfo_lock { SELECT id FROM shop WHERE id = 48 FOR UPDATE; }
step hf_commit { COMMIT; }

session on_main
setup { SET client_min_messages = warning; }
step m_add { ALTER TABLE shop ADD COLUMN per int GENERATED ALWAYS AS (100 / qty) VIRTUAL; }
step m_update4 { SELECT id, qty FROM shop WHERE id = 4 FOR UPDATE; }
step m_share78 { SELECT id FROM shop WHERE id IN (7, 8) ORDER BY id FOR SHARE; }
step m_no_key12 { SELECT note FROM shop WHERE id = 12 FOR NO KEY UPDATE; }
step m_key_share16 { SELECT id, qty FROM shop WHERE id = 16 FOR KEY SHARE; }
step m_skip20 { SELECT id FROM shop WHERE id = 20 FOR UPDATE SKIP LOCKED; }
step m_nowait44 { SELECT id, qty FROM shop WHERE id = 44 FOR UPDATE NOWAIT; }
step m_per5 { SELECT id, per FROM shop WHERE id = 5 FOR UPDATE; }
step m_per24 { SELECT id, per FROM shop WHERE id = 24 FOR UPDATE; }
step m_read52 { SELECT id, qty FROM shop WHERE id = 52; }
step lm_lock { SELECT id, qty, note FROM shop WHERE id = 36 FOR UPDATE; }
step lm_read { SELECT id, qty, note FROM shop WHERE id = 36; }

session on_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step f_update4 { SELECT id, qty FROM shop WHERE id = 4 FOR UPDATE; }
step f_share78 { SELECT id FROM shop WHERE id IN (7, 8) ORDER BY id FOR SHARE; }
step f_no_key12 { SELECT note FROM shop WHERE id = 12 FOR NO KEY UPDATE; }
step f_key_share16 { SELECT id, qty FROM shop WHERE id = 16 FOR KEY SHARE; }
step f_skip20 { SELECT id FROM shop WHERE id = 20 FOR UPDATE SKIP LOCKED; }
step f_nowait44 { SELECT id, qty FROM shop WHERE id = 44 FOR UPDATE NOWAIT; }
step f_per5 { SELECT id, per FROM shop WHERE id = 5 FOR UPDATE; }
step f_per24 { SELECT id, per FROM shop WHERE id = 24 FOR UPDATE; }
step f_read52 { SELECT id, qty FROM shop WHERE id = 52; }
step lfi_lock { SELECT id, qty, note FROM shop WHERE id = 40 FOR UPDATE; }
step lfi_read { SELECT id, qty, note FROM shop WHERE id = 40; }
step lfo_lock { SELECT id, qty, note FROM shop WHERE id = 48 FOR UPDATE; }
step lfo_read { SELECT id, qty, note FROM shop WHERE id = 48; }

permutation
  m_add
  m_update4 m_share78 m_no_key12 m_key_share16 m_skip20 m_nowait44 m_per5 m_per24 m_read52
  f_update4 f_share78 f_no_key12 f_key_share16 f_skip20 f_nowait44 f_per5 f_per24 f_read52
  hm_begin hm_lock lm_lock hm_commit lm_read
  hf_begin hfi_lock lfi_lock hf_commit lfi_read
  hf_begin hfo_lock lfo_lock hf_commit lfo_read
