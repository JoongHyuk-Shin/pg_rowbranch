setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE TABLE codes (id int PRIMARY KEY, code text UNIQUE, n int NOT NULL DEFAULT 0);
  INSERT INTO codes SELECT k, 'c' || k, 0 FROM generate_series(1, 16) k;
  SELECT rowbranch.enable('codes');
  SELECT rowbranch.create_branch('f');
}

teardown
{
  SET client_min_messages = warning;
  DROP TABLE codes;
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
}

session hold_main
setup { SET client_min_messages = warning; SET rowbranch.branch = 'main'; }
step hm_begin { BEGIN; }
step hm_count1 { UPDATE codes SET n = n + 1 WHERE id = 1; }
step hm_first2 { UPDATE codes SET code = 'first2' WHERE id = 2; }
step hm_moved3 { UPDATE codes SET code = 'moved3' WHERE id = 3; }
step hm_delete4 { DELETE FROM codes WHERE id = 4; }
step hm_count5 { UPDATE codes SET n = n + 1 WHERE id = 5; }
step hm_count6 { UPDATE codes SET n = n + 1 WHERE id = 6; }
step hm_commit { COMMIT; }

session hold_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step hf_begin { BEGIN; }
step hf_count9 { UPDATE codes SET n = n + 1 WHERE id = 9; }
step hf_first10 { UPDATE codes SET code = 'first10' WHERE id = 10; }
step hf_moved11 { UPDATE codes SET code = 'moved11' WHERE id = 11; }
step hf_delete12 { DELETE FROM codes WHERE id = 12; }
step hf_count13 { UPDATE codes SET n = n + 1 WHERE id = 13; }
step hf_count14 { UPDATE codes SET n = n + 1 WHERE id = 14; }
step hf_commit { COMMIT; }

session late_main
setup { SET client_min_messages = warning; SET rowbranch.branch = 'main'; }
step lm_suffix1 { UPDATE codes SET code = code || '-b' WHERE id = 1 RETURNING code, n; }
step lm_suffix2 { UPDATE codes SET code = code || '-b' WHERE id = 2 RETURNING code; }
step lm_late3 { UPDATE codes SET code = 'late3', n = n + 5 WHERE code = 'c3' RETURNING id; }
step lm_gone4 { UPDATE codes SET code = 'gone4' WHERE id = 4 RETURNING id; }
step lm_upper5 { UPDATE codes SET code = upper(code), n = n + 10 WHERE id = 5 RETURNING code, n; }
step lm_rekey6 { UPDATE codes t SET id = t.id + 100 FROM (VALUES (6)) v(k) WHERE t.id = v.k RETURNING t.id, t.n; }
step lm_read { SELECT id, code, n FROM codes WHERE id BETWEEN 1 AND 8 OR id BETWEEN 101 AND 108 ORDER BY id; }

session late_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step lf_suffix9 { UPDATE codes SET code = code || '-b' WHERE id = 9 RETURNING code, n; }
step lf_suffix10 { UPDATE codes SET code = code || '-b' WHERE id = 10 RETURNING code; }
step lf_late11 { UPDATE codes SET code = 'late11', n = n + 5 WHERE code = 'c11' RETURNING id; }
step lf_gone12 { UPDATE codes SET code = 'gone12' WHERE id = 12 RETURNING id; }
step lf_upper13 { UPDATE codes SET code = upper(code), n = n + 10 WHERE id = 13 RETURNING code, n; }
step lf_rekey14 { UPDATE codes t SET id = t.id + 100 FROM (VALUES (14)) v(k) WHERE t.id = v.k RETURNING t.id, t.n; }
step lf_read { SELECT id, code, n FROM codes WHERE id BETWEEN 9 AND 16 OR id BETWEEN 109 AND 116 ORDER BY id; }

permutation hm_begin hm_count1 lm_suffix1 hm_commit lm_read
permutation hm_begin hm_first2 lm_suffix2 hm_commit lm_read
permutation hm_begin hm_moved3 lm_late3 hm_commit lm_read
permutation hm_begin hm_delete4 lm_gone4 hm_commit lm_read
permutation hm_begin hm_count5 lm_upper5 hm_commit lm_read
permutation hm_begin hm_count6 lm_rekey6 hm_commit lm_read
permutation hf_begin hf_count9 lf_suffix9 hf_commit lf_read
permutation hf_begin hf_first10 lf_suffix10 hf_commit lf_read
permutation hf_begin hf_moved11 lf_late11 hf_commit lf_read
permutation hf_begin hf_delete12 lf_gone12 hf_commit lf_read
permutation hf_begin hf_count13 lf_upper13 hf_commit lf_read
permutation hf_begin hf_count14 lf_rekey14 hf_commit lf_read
