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
step hm_update { UPDATE shop SET note = note || 'A' WHERE id = 36; }
step hm_commit { COMMIT; }

session hold_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step hf_begin { BEGIN; }
step hfi_update { UPDATE shop SET note = note || 'A' WHERE id = 40; }
step hfo_update { UPDATE shop SET note = note || 'A' WHERE id = 48; }
step hf_commit { COMMIT; }

session on_main
setup { SET client_min_messages = warning; }
step m_add { ALTER TABLE shop ADD COLUMN per int GENERATED ALWAYS AS (100 / qty) VIRTUAL; }
step m_note28 { UPDATE shop SET note = 'u' WHERE id = 28 RETURNING id, qty; }
step m_note44 { UPDATE shop SET note = 'w' WHERE id = 44; }
step m_zero9 { UPDATE shop SET qty = 0 WHERE id = 9 RETURNING id; }
step m_five60 { UPDATE shop SET qty = 5 WHERE id = 60 RETURNING id, per; }
step m_delete32 { DELETE FROM shop WHERE id = 32 RETURNING id; }
step m_insert104 { INSERT INTO shop (id, qty, note) VALUES (104, 0, 'i') RETURNING id; }
step m_upsert56 { INSERT INTO shop (id, qty, note) VALUES (56, 0, 'dup') ON CONFLICT (id) DO UPDATE SET note = excluded.note RETURNING id, note; }
step m_per24 { UPDATE shop SET note = 'x' WHERE id = 24 RETURNING per; }
step m_zeros { SELECT id, qty, note FROM shop WHERE qty = 0 ORDER BY id; }
step m_pers { SELECT id, per FROM shop WHERE qty <> 0 AND id > 50 ORDER BY id; }
step lm_update { UPDATE shop SET note = note || 'B' WHERE id = 36 RETURNING id, note; }
step lm_read { SELECT id, qty, note FROM shop WHERE id = 36; }

session on_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step f_note28 { UPDATE shop SET note = 'u' WHERE id = 28 RETURNING id, qty; }
step f_note44 { UPDATE shop SET note = 'w' WHERE id = 44; }
step f_zero9 { UPDATE shop SET qty = 0 WHERE id = 9 RETURNING id; }
step f_five60 { UPDATE shop SET qty = 5 WHERE id = 60 RETURNING id, per; }
step f_delete32 { DELETE FROM shop WHERE id = 32 RETURNING id; }
step f_insert104 { INSERT INTO shop (id, qty, note) VALUES (104, 0, 'i') RETURNING id; }
step f_upsert56 { INSERT INTO shop (id, qty, note) VALUES (56, 0, 'dup') ON CONFLICT (id) DO UPDATE SET note = excluded.note RETURNING id, note; }
step f_per24 { UPDATE shop SET note = 'x' WHERE id = 24 RETURNING per; }
step f_zeros { SELECT id, qty, note FROM shop WHERE qty = 0 ORDER BY id; }
step f_pers { SELECT id, per FROM shop WHERE qty <> 0 AND id > 50 ORDER BY id; }
step lfi_update { UPDATE shop SET note = note || 'B' WHERE id = 40 RETURNING id, note; }
step lfi_read { SELECT id, qty, note FROM shop WHERE id = 40; }
step lfo_update { UPDATE shop SET note = note || 'B' WHERE id = 48 RETURNING id, note; }
step lfo_read { SELECT id, qty, note FROM shop WHERE id = 48; }

permutation
  m_add
  m_note28 m_note44 m_zero9 m_five60 m_delete32 m_insert104 m_upsert56 m_per24 m_zeros m_pers
  f_note28 f_note44 f_zero9 f_five60 f_delete32 f_insert104 f_upsert56 f_per24 f_zeros f_pers
  hm_begin hm_update lm_update hm_commit lm_read
  hf_begin hfi_update lfi_update hf_commit lfi_read
  hf_begin hfo_update lfo_update hf_commit lfo_read
