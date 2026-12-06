setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE TABLE counted (id int PRIMARY KEY, val text NOT NULL, code text, seq int GENERATED ALWAYS AS IDENTITY);
  CREATE TABLE noted (id int PRIMARY KEY, val text NOT NULL, code text);
  CREATE FUNCTION noted_seen() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RETURN NULL; END $$;
  CREATE TRIGGER seen AFTER INSERT OR UPDATE ON noted FOR EACH STATEMENT EXECUTE FUNCTION noted_seen();
  CREATE TABLE coded (id int PRIMARY KEY, val text NOT NULL, code text UNIQUE);
  INSERT INTO counted (id, val, code) SELECT k, 'v' || k, 'code' || k FROM generate_series(1, 9) k;
  INSERT INTO noted (id, val, code) SELECT k, 'v' || k, 'code' || k FROM generate_series(1, 9) k;
  INSERT INTO coded (id, val, code) SELECT k, 'v' || k, 'code' || k FROM generate_series(1, 9) k;
  SELECT rowbranch.enable('counted');
  SELECT rowbranch.enable('noted');
  SELECT rowbranch.enable('coded');
  SELECT rowbranch.create_branch('f');
}

teardown
{
  SET client_min_messages = warning;
  DROP TABLE counted, noted, coded;
  DROP FUNCTION noted_seen();
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
}

session hold_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step hf_begin { BEGIN; }
step hf_counted50 { INSERT INTO counted (id, val, code) VALUES (50, 'A', 'code50') ON CONFLICT (id) DO UPDATE SET val = counted.val || '+A'; }
step hf_counted1 { INSERT INTO counted (id, val, code) VALUES (1, 'A', 'code1') ON CONFLICT (id) DO UPDATE SET val = counted.val || '+A'; }
step hf_noted50 { INSERT INTO noted (id, val, code) VALUES (50, 'A', 'code50') ON CONFLICT (id) DO UPDATE SET val = noted.val || '+A'; }
step hf_noted1 { INSERT INTO noted (id, val, code) VALUES (1, 'A', 'code1') ON CONFLICT (id) DO UPDATE SET val = noted.val || '+A'; }
step hf_coded50 { INSERT INTO coded (id, val, code) VALUES (50, 'A', 'code50') ON CONFLICT DO NOTHING; }
step hf_coded1 { INSERT INTO coded (id, val, code) VALUES (1, 'A', 'code1') ON CONFLICT DO NOTHING; }
step hf_commit { COMMIT; }

session late_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step lf_counted50 { INSERT INTO counted (id, val, code) VALUES (50, 'B', 'other50') ON CONFLICT (id) DO UPDATE SET val = counted.val || '+B' RETURNING id, val; }
step lf_counted1 { INSERT INTO counted (id, val, code) VALUES (1, 'B', 'other1') ON CONFLICT (id) DO UPDATE SET val = counted.val || '+B' RETURNING id, val; }
step lf_noted50 { INSERT INTO noted (id, val, code) VALUES (50, 'B', 'other50') ON CONFLICT (id) DO UPDATE SET val = noted.val || '+B' RETURNING id, val; }
step lf_noted1 { INSERT INTO noted (id, val, code) VALUES (1, 'B', 'other1') ON CONFLICT (id) DO UPDATE SET val = noted.val || '+B' RETURNING id, val; }
step lf_coded50 { INSERT INTO coded (id, val, code) VALUES (50, 'B', 'other50') ON CONFLICT DO NOTHING RETURNING id, val; }
step lf_coded1 { INSERT INTO coded (id, val, code) VALUES (1, 'B', 'other1') ON CONFLICT DO NOTHING RETURNING id, val; }
step lf_coded550 { INSERT INTO coded (id, val, code) VALUES (50 + 500, 'B', 'code50') ON CONFLICT DO NOTHING RETURNING id, val; }
step lf_coded501 { INSERT INTO coded (id, val, code) VALUES (1 + 500, 'B', 'code1') ON CONFLICT DO NOTHING RETURNING id, val; }
step lf_read_counted50 { SELECT id, val, code FROM counted WHERE id IN (50, 550) ORDER BY id; }
step lf_read_counted1 { SELECT id, val, code FROM counted WHERE id IN (1, 501) ORDER BY id; }
step lf_read_noted50 { SELECT id, val, code FROM noted WHERE id IN (50, 550) ORDER BY id; }
step lf_read_noted1 { SELECT id, val, code FROM noted WHERE id IN (1, 501) ORDER BY id; }
step lf_read_coded50 { SELECT id, val, code FROM coded WHERE id IN (50, 550) ORDER BY id; }
step lf_read_coded1 { SELECT id, val, code FROM coded WHERE id IN (1, 501) ORDER BY id; }

session hold_main
setup { SET client_min_messages = warning; }
step hm_begin { BEGIN; }
step hm_counted51 { INSERT INTO counted (id, val, code) VALUES (51, 'A', 'code51') ON CONFLICT (id) DO UPDATE SET val = counted.val || '+A'; }
step hm_noted51 { INSERT INTO noted (id, val, code) VALUES (51, 'A', 'code51') ON CONFLICT (id) DO UPDATE SET val = noted.val || '+A'; }
step hm_coded51 { INSERT INTO coded (id, val, code) VALUES (51, 'A', 'code51') ON CONFLICT DO NOTHING; }
step hm_commit { COMMIT; }

session late_main
setup { SET client_min_messages = warning; }
step lm_counted51 { INSERT INTO counted (id, val, code) VALUES (51, 'B', 'other51') ON CONFLICT (id) DO UPDATE SET val = counted.val || '+B' RETURNING id, val; }
step lm_noted51 { INSERT INTO noted (id, val, code) VALUES (51, 'B', 'other51') ON CONFLICT (id) DO UPDATE SET val = noted.val || '+B' RETURNING id, val; }
step lm_coded51 { INSERT INTO coded (id, val, code) VALUES (51, 'B', 'other51') ON CONFLICT DO NOTHING RETURNING id, val; }
step lm_coded551 { INSERT INTO coded (id, val, code) VALUES (51 + 500, 'B', 'code51') ON CONFLICT DO NOTHING RETURNING id, val; }
step lm_read_counted51 { SELECT id, val, code FROM counted WHERE id IN (51, 551) ORDER BY id; }
step lm_read_noted51 { SELECT id, val, code FROM noted WHERE id IN (51, 551) ORDER BY id; }
step lm_read_coded51 { SELECT id, val, code FROM coded WHERE id IN (51, 551) ORDER BY id; }

permutation hf_begin hf_counted50 lf_counted50 hf_commit lf_read_counted50
permutation hm_begin hm_counted51 lm_counted51 hm_commit lm_read_counted51
permutation hf_begin hf_counted1 lf_counted1 hf_commit lf_read_counted1
permutation hf_begin hf_noted50 lf_noted50 hf_commit lf_read_noted50
permutation hm_begin hm_noted51 lm_noted51 hm_commit lm_read_noted51
permutation hf_begin hf_noted1 lf_noted1 hf_commit lf_read_noted1
permutation hf_begin hf_coded50 lf_coded50 hf_commit lf_read_coded50
permutation hm_begin hm_coded51 lm_coded51 hm_commit lm_read_coded51
permutation hf_begin hf_coded1 lf_coded1 hf_commit lf_read_coded1
permutation hf_begin hf_coded50 lf_coded550 hf_commit lf_read_coded50
permutation hm_begin hm_coded51 lm_coded551 hm_commit lm_read_coded51
permutation hf_begin hf_coded1 lf_coded501 hf_commit lf_read_coded1
