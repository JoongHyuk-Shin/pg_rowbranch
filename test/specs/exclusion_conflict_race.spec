setup
{
  SET client_min_messages = warning;
  CREATE TABLE shop (id int PRIMARY KEY, code int NOT NULL, during int4range NOT NULL, note text, CONSTRAINT shop_code_key UNIQUE (code), CONSTRAINT shop_apart EXCLUDE USING gist (during WITH &&));
  INSERT INTO shop SELECT k, k, int4range(k * 10, k * 10 + 5), 'n' || k FROM generate_series(1, 6) k;
  CREATE EXTENSION pg_rowbranch;
  SELECT rowbranch.enable('shop');
  SELECT rowbranch.create_branch('f');
}

teardown
{
  SET client_min_messages = warning;
  DROP TABLE shop;
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
}

session hold_main
setup { SET client_min_messages = warning; SET rowbranch.branch = 'main'; }
step hm_begin { BEGIN; }
step hm_p1 { INSERT INTO shop VALUES (711, 7011, '[7100,7110)', 'first'); }
step hm_p4 { INSERT INTO shop VALUES (741, 7041, '[7400,7405)', 'first'); }
step hm_commit { COMMIT; }

session late_main
setup { SET client_min_messages = warning; SET rowbranch.branch = 'main'; }
step lm_p1 { INSERT INTO shop VALUES (712, 7012, '[7105,7106)', 'second') ON CONFLICT ON CONSTRAINT shop_apart DO NOTHING RETURNING id; }
step lm_p4 { INSERT INTO shop VALUES (742, 7042, '[7402,7403)', 'second') ON CONFLICT DO NOTHING RETURNING id; }
step lm_read { SELECT id, code, note FROM shop WHERE id BETWEEN 700 AND 799 ORDER BY id; }

session hold_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step hf_begin { BEGIN; }
step hf_p1 { INSERT INTO shop VALUES (811, 8011, '[8100,8110)', 'first'); }
step hf_p4 { INSERT INTO shop VALUES (841, 8041, '[8400,8405)', 'first'); }
step hf_commit { COMMIT; }

session late_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step lf_p1 { INSERT INTO shop VALUES (812, 8012, '[8105,8106)', 'second') ON CONFLICT ON CONSTRAINT shop_apart DO NOTHING RETURNING id; }
step lf_p4 { INSERT INTO shop VALUES (842, 8042, '[8402,8403)', 'second') ON CONFLICT DO NOTHING RETURNING id; }
step lf_read { SELECT id, code, note FROM shop WHERE id BETWEEN 800 AND 899 ORDER BY id; }

permutation
  hm_begin hm_p1 lm_p1 hm_commit lm_read
  hm_begin hm_p4 lm_p4 hm_commit lm_read
  hf_begin hf_p1 lf_p1 hf_commit lf_read
  hf_begin hf_p4 lf_p4 hf_commit lf_read
