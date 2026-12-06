setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE TABLE shop (id int PRIMARY KEY, note text);
  INSERT INTO shop SELECT k, 'n' || k FROM generate_series(1, 60) k;
  CREATE FUNCTION shop_seen() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RETURN NULL; END $$;
  CREATE TRIGGER shop_r AFTER UPDATE ON shop REFERENCING OLD TABLE AS was NEW TABLE AS now FOR EACH ROW EXECUTE FUNCTION shop_seen();
  SELECT rowbranch.enable('shop');
  SELECT rowbranch.create_branch('f');
  SET rowbranch.branch = 'f';
  UPDATE shop SET note = note WHERE id BETWEEN 21 AND 29;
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
step hm_first_1 { INSERT INTO shop AS u VALUES (1, 'A') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note; }
step hm_first_101 { INSERT INTO shop AS u VALUES (101, 'A') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note; }
step hm_s0_1 { WITH empty AS (UPDATE shop SET note = note WHERE id = -1 RETURNING id), up AS (INSERT INTO shop AS u VALUES (1, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id, note) SELECT up.id, up.note FROM up; }
step hm_s1_1 { WITH gone AS (DELETE FROM shop WHERE id = -1 RETURNING id) INSERT INTO shop AS u VALUES (1, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING u.id, u.note; }
step hm_s2_1 { WITH side AS (INSERT INTO shop AS s VALUES (1 + 200, 'side') ON CONFLICT (id) DO UPDATE SET note = s.note || 's' RETURNING id), up AS (INSERT INTO shop AS u VALUES (1, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id, note) SELECT up.id, up.note FROM up; }
step hm_s0_101 { WITH empty AS (UPDATE shop SET note = note WHERE id = -1 RETURNING id), up AS (INSERT INTO shop AS u VALUES (101, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id, note) SELECT up.id, up.note FROM up; }
step hm_s1_101 { WITH gone AS (DELETE FROM shop WHERE id = -1 RETURNING id) INSERT INTO shop AS u VALUES (101, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING u.id, u.note; }
step hm_s2_101 { WITH side AS (INSERT INTO shop AS s VALUES (101 + 200, 'side') ON CONFLICT (id) DO UPDATE SET note = s.note || 's' RETURNING id), up AS (INSERT INTO shop AS u VALUES (101, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id, note) SELECT up.id, up.note FROM up; }
step hm_commit { COMMIT; }

session late_main
setup { SET client_min_messages = warning; }
step lm_s0_1 { WITH empty AS (UPDATE shop SET note = note WHERE id = -1 RETURNING id), up AS (INSERT INTO shop AS u VALUES (1, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id, note) SELECT up.id, up.note FROM up; }
step lm_s1_1 { WITH gone AS (DELETE FROM shop WHERE id = -1 RETURNING id) INSERT INTO shop AS u VALUES (1, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING u.id, u.note; }
step lm_s2_1 { WITH side AS (INSERT INTO shop AS s VALUES (1 + 200, 'side') ON CONFLICT (id) DO UPDATE SET note = s.note || 's' RETURNING id), up AS (INSERT INTO shop AS u VALUES (1, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id, note) SELECT up.id, up.note FROM up; }
step lm_s0_101 { WITH empty AS (UPDATE shop SET note = note WHERE id = -1 RETURNING id), up AS (INSERT INTO shop AS u VALUES (101, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id, note) SELECT up.id, up.note FROM up; }
step lm_s1_101 { WITH gone AS (DELETE FROM shop WHERE id = -1 RETURNING id) INSERT INTO shop AS u VALUES (101, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING u.id, u.note; }
step lm_s2_101 { WITH side AS (INSERT INTO shop AS s VALUES (101 + 200, 'side') ON CONFLICT (id) DO UPDATE SET note = s.note || 's' RETURNING id), up AS (INSERT INTO shop AS u VALUES (101, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id, note) SELECT up.id, up.note FROM up; }
step lm_read_1 { SELECT id, note FROM shop WHERE id IN (1, 1 + 200) ORDER BY id; }
step lm_read_101 { SELECT id, note FROM shop WHERE id IN (101, 101 + 200) ORDER BY id; }

session hold_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step hf_begin { BEGIN; }
step hf_first_11 { INSERT INTO shop AS u VALUES (11, 'A') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note; }
step hf_first_21 { INSERT INTO shop AS u VALUES (21, 'A') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note; }
step hf_first_111 { INSERT INTO shop AS u VALUES (111, 'A') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note; }
step hf_s0_11 { WITH empty AS (UPDATE shop SET note = note WHERE id = -1 RETURNING id), up AS (INSERT INTO shop AS u VALUES (11, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id, note) SELECT up.id, up.note FROM up; }
step hf_s1_11 { WITH gone AS (DELETE FROM shop WHERE id = -1 RETURNING id) INSERT INTO shop AS u VALUES (11, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING u.id, u.note; }
step hf_s2_11 { WITH side AS (INSERT INTO shop AS s VALUES (11 + 200, 'side') ON CONFLICT (id) DO UPDATE SET note = s.note || 's' RETURNING id), up AS (INSERT INTO shop AS u VALUES (11, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id, note) SELECT up.id, up.note FROM up; }
step hf_s0_21 { WITH empty AS (UPDATE shop SET note = note WHERE id = -1 RETURNING id), up AS (INSERT INTO shop AS u VALUES (21, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id, note) SELECT up.id, up.note FROM up; }
step hf_s1_21 { WITH gone AS (DELETE FROM shop WHERE id = -1 RETURNING id) INSERT INTO shop AS u VALUES (21, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING u.id, u.note; }
step hf_s2_21 { WITH side AS (INSERT INTO shop AS s VALUES (21 + 200, 'side') ON CONFLICT (id) DO UPDATE SET note = s.note || 's' RETURNING id), up AS (INSERT INTO shop AS u VALUES (21, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id, note) SELECT up.id, up.note FROM up; }
step hf_s0_111 { WITH empty AS (UPDATE shop SET note = note WHERE id = -1 RETURNING id), up AS (INSERT INTO shop AS u VALUES (111, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id, note) SELECT up.id, up.note FROM up; }
step hf_s1_111 { WITH gone AS (DELETE FROM shop WHERE id = -1 RETURNING id) INSERT INTO shop AS u VALUES (111, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING u.id, u.note; }
step hf_s2_111 { WITH side AS (INSERT INTO shop AS s VALUES (111 + 200, 'side') ON CONFLICT (id) DO UPDATE SET note = s.note || 's' RETURNING id), up AS (INSERT INTO shop AS u VALUES (111, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id, note) SELECT up.id, up.note FROM up; }
step hf_commit { COMMIT; }

session late_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step lf_s0_11 { WITH empty AS (UPDATE shop SET note = note WHERE id = -1 RETURNING id), up AS (INSERT INTO shop AS u VALUES (11, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id, note) SELECT up.id, up.note FROM up; }
step lf_s1_11 { WITH gone AS (DELETE FROM shop WHERE id = -1 RETURNING id) INSERT INTO shop AS u VALUES (11, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING u.id, u.note; }
step lf_s2_11 { WITH side AS (INSERT INTO shop AS s VALUES (11 + 200, 'side') ON CONFLICT (id) DO UPDATE SET note = s.note || 's' RETURNING id), up AS (INSERT INTO shop AS u VALUES (11, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id, note) SELECT up.id, up.note FROM up; }
step lf_s0_21 { WITH empty AS (UPDATE shop SET note = note WHERE id = -1 RETURNING id), up AS (INSERT INTO shop AS u VALUES (21, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id, note) SELECT up.id, up.note FROM up; }
step lf_s1_21 { WITH gone AS (DELETE FROM shop WHERE id = -1 RETURNING id) INSERT INTO shop AS u VALUES (21, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING u.id, u.note; }
step lf_s2_21 { WITH side AS (INSERT INTO shop AS s VALUES (21 + 200, 'side') ON CONFLICT (id) DO UPDATE SET note = s.note || 's' RETURNING id), up AS (INSERT INTO shop AS u VALUES (21, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id, note) SELECT up.id, up.note FROM up; }
step lf_s0_111 { WITH empty AS (UPDATE shop SET note = note WHERE id = -1 RETURNING id), up AS (INSERT INTO shop AS u VALUES (111, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id, note) SELECT up.id, up.note FROM up; }
step lf_s1_111 { WITH gone AS (DELETE FROM shop WHERE id = -1 RETURNING id) INSERT INTO shop AS u VALUES (111, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING u.id, u.note; }
step lf_s2_111 { WITH side AS (INSERT INTO shop AS s VALUES (111 + 200, 'side') ON CONFLICT (id) DO UPDATE SET note = s.note || 's' RETURNING id), up AS (INSERT INTO shop AS u VALUES (111, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id, note) SELECT up.id, up.note FROM up; }
step lf_read_11 { SELECT id, note FROM shop WHERE id IN (11, 11 + 200) ORDER BY id; }
step lf_read_21 { SELECT id, note FROM shop WHERE id IN (21, 21 + 200) ORDER BY id; }
step lf_read_111 { SELECT id, note FROM shop WHERE id IN (111, 111 + 200) ORDER BY id; }

permutation lm_s0_1 lm_read_1
permutation hm_begin hm_first_1 lm_s0_1 hm_commit lm_read_1
permutation hm_begin hm_s0_1 lm_s0_1 hm_commit lm_read_1
permutation lm_s1_1 lm_read_1
permutation hm_begin hm_first_1 lm_s1_1 hm_commit lm_read_1
permutation hm_begin hm_s1_1 lm_s1_1 hm_commit lm_read_1
permutation lm_s2_1 lm_read_1
permutation hm_begin hm_first_1 lm_s2_1 hm_commit lm_read_1
permutation hm_begin hm_s2_1 lm_s2_1 hm_commit lm_read_1
permutation lm_s0_101 lm_read_101
permutation hm_begin hm_first_101 lm_s0_101 hm_commit lm_read_101
permutation hm_begin hm_s0_101 lm_s0_101 hm_commit lm_read_101
permutation lm_s1_101 lm_read_101
permutation hm_begin hm_first_101 lm_s1_101 hm_commit lm_read_101
permutation hm_begin hm_s1_101 lm_s1_101 hm_commit lm_read_101
permutation lm_s2_101 lm_read_101
permutation hm_begin hm_first_101 lm_s2_101 hm_commit lm_read_101
permutation hm_begin hm_s2_101 lm_s2_101 hm_commit lm_read_101
permutation lf_s0_11 lf_read_11
permutation hf_begin hf_first_11 lf_s0_11 hf_commit lf_read_11
permutation hf_begin hf_s0_11 lf_s0_11 hf_commit lf_read_11
permutation lf_s1_11 lf_read_11
permutation hf_begin hf_first_11 lf_s1_11 hf_commit lf_read_11
permutation hf_begin hf_s1_11 lf_s1_11 hf_commit lf_read_11
permutation lf_s2_11 lf_read_11
permutation hf_begin hf_first_11 lf_s2_11 hf_commit lf_read_11
permutation hf_begin hf_s2_11 lf_s2_11 hf_commit lf_read_11
permutation lf_s0_21 lf_read_21
permutation hf_begin hf_first_21 lf_s0_21 hf_commit lf_read_21
permutation hf_begin hf_s0_21 lf_s0_21 hf_commit lf_read_21
permutation lf_s1_21 lf_read_21
permutation hf_begin hf_first_21 lf_s1_21 hf_commit lf_read_21
permutation hf_begin hf_s1_21 lf_s1_21 hf_commit lf_read_21
permutation lf_s2_21 lf_read_21
permutation hf_begin hf_first_21 lf_s2_21 hf_commit lf_read_21
permutation hf_begin hf_s2_21 lf_s2_21 hf_commit lf_read_21
permutation lf_s0_111 lf_read_111
permutation hf_begin hf_first_111 lf_s0_111 hf_commit lf_read_111
permutation hf_begin hf_s0_111 lf_s0_111 hf_commit lf_read_111
permutation lf_s1_111 lf_read_111
permutation hf_begin hf_first_111 lf_s1_111 hf_commit lf_read_111
permutation hf_begin hf_s1_111 lf_s1_111 hf_commit lf_read_111
permutation lf_s2_111 lf_read_111
permutation hf_begin hf_first_111 lf_s2_111 hf_commit lf_read_111
permutation hf_begin hf_s2_111 lf_s2_111 hf_commit lf_read_111
