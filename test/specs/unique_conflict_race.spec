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
step hm_p0 { INSERT INTO shop VALUES (701, 7001, '[7000,7005)', 'first'); }
step hm_p2 { INSERT INTO shop VALUES (721, 7021, '[7200,7205)', 'first'); }
step hm_p3 { INSERT INTO shop VALUES (731, 7031, '[7300,7305)', 'first'); }
step hm_commit { COMMIT; }

session late_main
setup { SET client_min_messages = warning; SET rowbranch.branch = 'main'; }
step lm_p0 { INSERT INTO shop VALUES (702, 7001, '[7010,7015)', 'second') ON CONFLICT ON CONSTRAINT shop_code_key DO NOTHING RETURNING id; }
step lm_p2 { INSERT INTO shop VALUES (722, 7021, '[7210,7215)', 'second') ON CONFLICT ON CONSTRAINT shop_code_key DO UPDATE SET note = 'hit' RETURNING id, note; }
step lm_p3 { INSERT INTO shop VALUES (732, 7031, '[7310,7315)', 'second') ON CONFLICT (code) DO NOTHING RETURNING id; }
step lm_read { SELECT id, code, note FROM shop WHERE id BETWEEN 700 AND 799 ORDER BY id; }

session hold_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step hf_begin { BEGIN; }
step hf_p0 { INSERT INTO shop VALUES (801, 8001, '[8000,8005)', 'first'); }
step hf_p2 { INSERT INTO shop VALUES (821, 8021, '[8200,8205)', 'first'); }
step hf_p3 { INSERT INTO shop VALUES (831, 8031, '[8300,8305)', 'first'); }
step hf_commit { COMMIT; }

session late_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step lf_p0 { INSERT INTO shop VALUES (802, 8001, '[8010,8015)', 'second') ON CONFLICT ON CONSTRAINT shop_code_key DO NOTHING RETURNING id; }
step lf_p2 { INSERT INTO shop VALUES (822, 8021, '[8210,8215)', 'second') ON CONFLICT ON CONSTRAINT shop_code_key DO UPDATE SET note = 'hit' RETURNING id, note; }
step lf_p3 { INSERT INTO shop VALUES (832, 8031, '[8310,8315)', 'second') ON CONFLICT (code) DO NOTHING RETURNING id; }
step lf_read { SELECT id, code, note FROM shop WHERE id BETWEEN 800 AND 899 ORDER BY id; }

permutation
  hm_begin hm_p0 lm_p0 hm_commit lm_read
  hm_begin hm_p2 lm_p2 hm_commit lm_read
  hm_begin hm_p3 lm_p3 hm_commit lm_read
  hf_begin hf_p0 lf_p0 hf_commit lf_read
  hf_begin hf_p2 lf_p2 hf_commit lf_read
  hf_begin hf_p3 lf_p3 hf_commit lf_read
