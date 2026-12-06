setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE TABLE shop (id int PRIMARY KEY, code int UNIQUE, qty int, note text, EXCLUDE USING btree (code WITH =));
  INSERT INTO shop SELECT k, k + 1000, 5, 'n' FROM generate_series(1, 60) k;
  CREATE TABLE shop_kids (id int PRIMARY KEY, pcode int REFERENCES shop (code));
  INSERT INTO shop_kids VALUES (1, 1059);
  SELECT rowbranch.enable('shop');
  SELECT rowbranch.enable('shop_kids');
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
step hm_update { UPDATE shop SET qty = qty + 2, note = note || 'A' WHERE id = 1; }
step hm_commit { COMMIT; }

session hold_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step hf_begin { BEGIN; }
step hfi_update { UPDATE shop SET qty = qty + 2, note = note || 'A' WHERE id = 21; }
step hfo_update { UPDATE shop SET qty = qty + 2, note = note || 'A' WHERE id = 41; }
step hf_commit { COMMIT; }

session late_main
setup { SET client_min_messages = warning; }
step lm_qty { UPDATE shop SET code = code, qty = qty * 3 WHERE id = 1 RETURNING qty; }
step lm_triple { UPDATE shop SET code = code, qty = qty * 3, note = note || 'B' WHERE id = 1 RETURNING id, qty, note; }
step lm_if_five { UPDATE shop SET code = code, note = note || 'B' WHERE id = 1 AND qty = 5 RETURNING id; }
step lm_row_set { UPDATE shop SET (code, note) = (code, note || 'B') WHERE id = 1 RETURNING note; }
step lm_if_na { UPDATE shop SET code = 1 + 1000, qty = qty * 3 WHERE id = 1 AND note = 'nA' RETURNING qty; }
step lm_read { SELECT id, qty, note FROM shop WHERE id = 1; }

session late_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step lfi_qty { UPDATE shop SET code = code, qty = qty * 3 WHERE id = 21 RETURNING qty; }
step lfi_triple { UPDATE shop SET code = code, qty = qty * 3, note = note || 'B' WHERE id = 21 RETURNING id, qty, note; }
step lfi_if_five { UPDATE shop SET code = code, note = note || 'B' WHERE id = 21 AND qty = 5 RETURNING id; }
step lfi_row_set { UPDATE shop SET (code, note) = (code, note || 'B') WHERE id = 21 RETURNING note; }
step lfi_if_na { UPDATE shop SET code = 21 + 1000, qty = qty * 3 WHERE id = 21 AND note = 'nA' RETURNING qty; }
step lfi_read { SELECT id, qty, note FROM shop WHERE id = 21; }
step lfo_qty { UPDATE shop SET code = code, qty = qty * 3 WHERE id = 41 RETURNING qty; }
step lfo_triple { UPDATE shop SET code = code, qty = qty * 3, note = note || 'B' WHERE id = 41 RETURNING id, qty, note; }
step lfo_if_five { UPDATE shop SET code = code, note = note || 'B' WHERE id = 41 AND qty = 5 RETURNING id; }
step lfo_row_set { UPDATE shop SET (code, note) = (code, note || 'B') WHERE id = 41 RETURNING note; }
step lfo_if_na { UPDATE shop SET code = 41 + 1000, qty = qty * 3 WHERE id = 41 AND note = 'nA' RETURNING qty; }
step lfo_read { SELECT id, qty, note FROM shop WHERE id = 41; }

permutation hm_begin hm_update lm_qty hm_commit lm_read
permutation hm_begin hm_update lm_triple hm_commit lm_read
permutation hm_begin hm_update lm_if_five hm_commit lm_read
permutation hm_begin hm_update lm_row_set hm_commit lm_read
permutation hm_begin hm_update lm_if_na hm_commit lm_read
permutation hf_begin hfi_update lfi_qty hf_commit lfi_read
permutation hf_begin hfi_update lfi_triple hf_commit lfi_read
permutation hf_begin hfi_update lfi_if_five hf_commit lfi_read
permutation hf_begin hfi_update lfi_row_set hf_commit lfi_read
permutation hf_begin hfi_update lfi_if_na hf_commit lfi_read
permutation hf_begin hfo_update lfo_qty hf_commit lfo_read
permutation hf_begin hfo_update lfo_triple hf_commit lfo_read
permutation hf_begin hfo_update lfo_if_five hf_commit lfo_read
permutation hf_begin hfo_update lfo_row_set hf_commit lfo_read
permutation hf_begin hfo_update lfo_if_na hf_commit lfo_read
