setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE TABLE shop (id int PRIMARY KEY, qty int, note text);
  INSERT INTO shop SELECT k, 5, 'n' FROM generate_series(1, 60) k;
  CREATE VIEW shop_view AS SELECT id, qty, note FROM shop;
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
step lm_cte_update { WITH u AS (UPDATE shop SET qty = qty * 3, note = note || 'B' WHERE id = 1 RETURNING id, qty, note) SELECT * FROM u; }
step lm_cte_delete { WITH d AS (DELETE FROM shop WHERE id = 1 AND qty = 5 RETURNING id) SELECT count(*) FROM d; }
step lm_merge { MERGE INTO shop t USING (VALUES (1, 3)) v(id, m) ON t.id = v.id WHEN MATCHED THEN UPDATE SET qty = t.qty * v.m, note = t.note || 'B' WHEN NOT MATCHED THEN INSERT VALUES (v.id, v.m, 'new'); }
step lm_old_new { UPDATE shop SET qty = qty * 3, note = note || 'B' WHERE id = 1 RETURNING WITH (OLD AS o, NEW AS n) o.qty, n.qty; }
step lm_view_update { UPDATE shop_view SET qty = qty * 3, note = note || 'B' WHERE id = 1 RETURNING id, qty; }
step lm_view_delete { DELETE FROM shop_view WHERE id = 1 AND qty = 5 RETURNING id; }
step lm_read { SELECT id, qty, note FROM shop WHERE id = 1; }

session late_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step lfi_cte_update { WITH u AS (UPDATE shop SET qty = qty * 3, note = note || 'B' WHERE id = 21 RETURNING id, qty, note) SELECT * FROM u; }
step lfi_cte_delete { WITH d AS (DELETE FROM shop WHERE id = 21 AND qty = 5 RETURNING id) SELECT count(*) FROM d; }
step lfi_merge { MERGE INTO shop t USING (VALUES (21, 3)) v(id, m) ON t.id = v.id WHEN MATCHED THEN UPDATE SET qty = t.qty * v.m, note = t.note || 'B' WHEN NOT MATCHED THEN INSERT VALUES (v.id, v.m, 'new'); }
step lfi_old_new { UPDATE shop SET qty = qty * 3, note = note || 'B' WHERE id = 21 RETURNING WITH (OLD AS o, NEW AS n) o.qty, n.qty; }
step lfi_view_update { UPDATE shop_view SET qty = qty * 3, note = note || 'B' WHERE id = 21 RETURNING id, qty; }
step lfi_view_delete { DELETE FROM shop_view WHERE id = 21 AND qty = 5 RETURNING id; }
step lfi_read { SELECT id, qty, note FROM shop WHERE id = 21; }
step lfo_cte_update { WITH u AS (UPDATE shop SET qty = qty * 3, note = note || 'B' WHERE id = 41 RETURNING id, qty, note) SELECT * FROM u; }
step lfo_cte_delete { WITH d AS (DELETE FROM shop WHERE id = 41 AND qty = 5 RETURNING id) SELECT count(*) FROM d; }
step lfo_merge { MERGE INTO shop t USING (VALUES (41, 3)) v(id, m) ON t.id = v.id WHEN MATCHED THEN UPDATE SET qty = t.qty * v.m, note = t.note || 'B' WHEN NOT MATCHED THEN INSERT VALUES (v.id, v.m, 'new'); }
step lfo_old_new { UPDATE shop SET qty = qty * 3, note = note || 'B' WHERE id = 41 RETURNING WITH (OLD AS o, NEW AS n) o.qty, n.qty; }
step lfo_view_update { UPDATE shop_view SET qty = qty * 3, note = note || 'B' WHERE id = 41 RETURNING id, qty; }
step lfo_view_delete { DELETE FROM shop_view WHERE id = 41 AND qty = 5 RETURNING id; }
step lfo_read { SELECT id, qty, note FROM shop WHERE id = 41; }

permutation hm_begin hm_update lm_cte_update hm_commit lm_read
permutation hm_begin hm_update lm_cte_delete hm_commit lm_read
permutation hm_begin hm_update lm_merge hm_commit lm_read
permutation hm_begin hm_update lm_old_new hm_commit lm_read
permutation hm_begin hm_update lm_view_update hm_commit lm_read
permutation hm_begin hm_update lm_view_delete hm_commit lm_read
permutation hf_begin hf_update_inherited lfi_cte_update hf_commit lfi_read
permutation hf_begin hf_update_inherited lfi_cte_delete hf_commit lfi_read
permutation hf_begin hf_update_inherited lfi_merge hf_commit lfi_read
permutation hf_begin hf_update_inherited lfi_old_new hf_commit lfi_read
permutation hf_begin hf_update_inherited lfi_view_update hf_commit lfi_read
permutation hf_begin hf_update_inherited lfi_view_delete hf_commit lfi_read
permutation hf_begin hf_update_own lfo_cte_update hf_commit lfo_read
permutation hf_begin hf_update_own lfo_cte_delete hf_commit lfo_read
permutation hf_begin hf_update_own lfo_merge hf_commit lfo_read
permutation hf_begin hf_update_own lfo_old_new hf_commit lfo_read
permutation hf_begin hf_update_own lfo_view_update hf_commit lfo_read
permutation hf_begin hf_update_own lfo_view_delete hf_commit lfo_read
