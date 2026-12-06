setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE TABLE shop (id int PRIMARY KEY, code int, slot int4range, span int4range, gone bool, pcode int, qty int, note text,
    EXCLUDE USING btree (code WITH =),
    EXCLUDE USING gist (slot WITH &&, span WITH &&),
    EXCLUDE USING btree (pcode WITH =) WHERE (NOT gone));
  INSERT INTO shop SELECT k, k + 1000, int4range(10 * k, 10 * k + 5), int4range(0, 100), k % 2 = 0, k + 2000, 5, 'n' FROM generate_series(1, 60) k;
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
step lm_code { UPDATE shop SET code = code + 500, note = note || 'B' WHERE id = 1 RETURNING id, code, qty, note; }
step lm_slot { UPDATE shop SET slot = int4range(lower(slot) + 1, upper(slot)), qty = qty * 3 WHERE id = 1 RETURNING id, slot, qty; }
step lm_gone { UPDATE shop SET gone = NOT gone, qty = qty * 3 WHERE id = 1 RETURNING id, gone, qty; }
step lm_read { SELECT id, code, slot, gone, qty, note FROM shop WHERE id = 1; }

session late_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step lfi_code { UPDATE shop SET code = code + 500, note = note || 'B' WHERE id = 21 RETURNING id, code, qty, note; }
step lfi_slot { UPDATE shop SET slot = int4range(lower(slot) + 1, upper(slot)), qty = qty * 3 WHERE id = 21 RETURNING id, slot, qty; }
step lfi_gone { UPDATE shop SET gone = NOT gone, qty = qty * 3 WHERE id = 21 RETURNING id, gone, qty; }
step lfi_read { SELECT id, code, slot, gone, qty, note FROM shop WHERE id = 21; }
step lfo_code { UPDATE shop SET code = code + 500, note = note || 'B' WHERE id = 41 RETURNING id, code, qty, note; }
step lfo_slot { UPDATE shop SET slot = int4range(lower(slot) + 1, upper(slot)), qty = qty * 3 WHERE id = 41 RETURNING id, slot, qty; }
step lfo_gone { UPDATE shop SET gone = NOT gone, qty = qty * 3 WHERE id = 41 RETURNING id, gone, qty; }
step lfo_read { SELECT id, code, slot, gone, qty, note FROM shop WHERE id = 41; }

permutation hm_begin hm_update lm_code hm_commit lm_read
permutation hm_begin hm_update lm_slot hm_commit lm_read
permutation hm_begin hm_update lm_gone hm_commit lm_read
permutation hf_begin hfi_update lfi_code hf_commit lfi_read
permutation hf_begin hfi_update lfi_slot hf_commit lfi_read
permutation hf_begin hfi_update lfi_gone hf_commit lfi_read
permutation hf_begin hfo_update lfo_code hf_commit lfo_read
permutation hf_begin hfo_update lfo_slot hf_commit lfo_read
permutation hf_begin hfo_update lfo_gone hf_commit lfo_read
