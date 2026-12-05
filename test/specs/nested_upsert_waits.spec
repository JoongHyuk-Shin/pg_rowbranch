setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE TABLE shop (id int PRIMARY KEY, note text);
  INSERT INTO shop SELECT k, 'n' || k FROM generate_series(1, 9) k;
  CREATE FUNCTION shop_seen() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RETURN NULL; END $$;
  CREATE TRIGGER shop_r AFTER UPDATE ON shop REFERENCING OLD TABLE AS was NEW TABLE AS now FOR EACH ROW EXECUTE FUNCTION shop_seen();
  SELECT rowbranch.enable('shop');
  SELECT rowbranch.create_branch('f');
  SET rowbranch.branch = 'f';
  UPDATE shop SET note = note WHERE id = 3;
  RESET rowbranch.branch;
}

teardown
{
  SET client_min_messages = warning;
  DROP TABLE shop;
  DROP FUNCTION shop_seen();
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
}

session hold_main
setup { SET client_min_messages = warning; }
step hm_begin { BEGIN; }
step hm_up1 { WITH up AS (INSERT INTO shop AS u VALUES (1, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id) SELECT count(*) FROM up; }
step hm_up101 { WITH up AS (INSERT INTO shop AS u VALUES (101, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id) SELECT count(*) FROM up; }
step hm_commit { COMMIT; }

session hold_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step hf_begin { BEGIN; }
step hf_up2 { WITH up AS (INSERT INTO shop AS u VALUES (2, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id) SELECT count(*) FROM up; }
step hf_up3 { WITH up AS (INSERT INTO shop AS u VALUES (3, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id) SELECT count(*) FROM up; }
step hf_up102 { WITH up AS (INSERT INTO shop AS u VALUES (102, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id) SELECT count(*) FROM up; }
step hf_commit { COMMIT; }

session late_main
setup { SET client_min_messages = warning; }
step lm_up1 { WITH up AS (INSERT INTO shop AS u VALUES (1, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id) SELECT count(*) FROM up; }
step lm_up101 { WITH up AS (INSERT INTO shop AS u VALUES (101, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id) SELECT count(*) FROM up; }
step lm_read1 { SELECT id, note FROM shop WHERE id = 1; }
step lm_read101 { SELECT id, note FROM shop WHERE id = 101; }

session late_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step lf_up2 { WITH up AS (INSERT INTO shop AS u VALUES (2, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id) SELECT count(*) FROM up; }
step lf_up3 { WITH up AS (INSERT INTO shop AS u VALUES (3, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id) SELECT count(*) FROM up; }
step lf_up102 { WITH up AS (INSERT INTO shop AS u VALUES (102, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id) SELECT count(*) FROM up; }
step lf_read2 { SELECT id, note FROM shop WHERE id = 2; }
step lf_read3 { SELECT id, note FROM shop WHERE id = 3; }
step lf_read102 { SELECT id, note FROM shop WHERE id = 102; }

permutation hm_begin hm_up1 lm_up1 hm_commit lm_read1
permutation hm_begin hm_up101 lm_up101 hm_commit lm_read101
permutation hf_begin hf_up2 lf_up2 hf_commit lf_read2
permutation hf_begin hf_up3 lf_up3 hf_commit lf_read3
permutation hf_begin hf_up102 lf_up102 hf_commit lf_read102
