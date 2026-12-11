setup
{
  SET client_min_messages = warning;
  CREATE ROLE bob;
  CREATE TABLE shop (id int PRIMARY KEY, pid int, note text, twice int GENERATED ALWAYS AS (pid * 2) VIRTUAL);
  INSERT INTO shop (id, pid, note) SELECT k * 100 + n, 5, 'item' FROM generate_series(7, 8) k, generate_series(0, 9) n;
  CREATE TABLE twin (id int PRIMARY KEY, pid int, note text, twice int GENERATED ALWAYS AS (pid * 2) VIRTUAL);
  INSERT INTO twin (id, pid, note) SELECT k * 100 + n, 5, 'item' FROM generate_series(7, 9) k, generate_series(0, 9) n;
  CREATE TABLE shop_s (id int PRIMARY KEY, pid int, note text, twice int GENERATED ALWAYS AS (pid * 2) STORED);
  INSERT INTO shop_s (id, pid, note) SELECT 700 + n, 5, 'item' FROM generate_series(0, 9) n;
  CREATE TABLE twin_s (id int PRIMARY KEY, pid int, note text, twice int GENERATED ALWAYS AS (pid * 2) STORED);
  INSERT INTO twin_s (id, pid, note) SELECT 700 + n, 5, 'item' FROM generate_series(0, 9) n;
  CREATE TABLE shop_p (id int PRIMARY KEY, pid int, note text, twice int GENERATED ALWAYS AS (pid * 2) VIRTUAL);
  INSERT INTO shop_p (id, pid, note) SELECT 700 + n, 5, 'item' FROM generate_series(0, 9) n;
  ALTER TABLE shop_p ENABLE ROW LEVEL SECURITY;
  CREATE POLICY shop_p_p ON shop_p USING (twice < 40) WITH CHECK (pid < 10);
  GRANT SELECT, INSERT, UPDATE, DELETE ON shop_p TO bob;
  CREATE TABLE twin_p (id int PRIMARY KEY, pid int, note text, twice int GENERATED ALWAYS AS (pid * 2) VIRTUAL);
  INSERT INTO twin_p (id, pid, note) SELECT 700 + n, 5, 'item' FROM generate_series(0, 9) n;
  ALTER TABLE twin_p ENABLE ROW LEVEL SECURITY;
  CREATE POLICY twin_p_p ON twin_p USING (twice < 40) WITH CHECK (pid < 10);
  GRANT SELECT, INSERT, UPDATE, DELETE ON twin_p TO bob;
  CREATE EXTENSION pg_rowbranch;
  SELECT rowbranch.enable('shop');
  SELECT rowbranch.enable('shop_s');
  SELECT rowbranch.enable('shop_p');
  SELECT rowbranch.create_branch('f');
  SET rowbranch.branch = 'f';
  INSERT INTO shop (id, pid, note) SELECT 900 + n, 5, 'item' FROM generate_series(0, 9) n;
  RESET rowbranch.branch;
}

teardown
{
  SET client_min_messages = warning;
  DROP TABLE shop;
  DROP TABLE twin;
  DROP TABLE shop_s;
  DROP TABLE twin_s;
  DROP TABLE shop_p;
  DROP TABLE twin_p;
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
  DROP ROLE bob;
}

session hold_main
setup { SET client_min_messages = warning; SET rowbranch.branch = 'main'; }
step hm_begin { BEGIN; }
step hm_write_twin { UPDATE twin SET pid = 7, note = 'next' WHERE id = 700; }
step hm_write { UPDATE shop SET pid = 7, note = 'next' WHERE id = 700; }
step hm_write_twin_stored { UPDATE twin_s SET pid = 7, note = 'next' WHERE id = 700; }
step hm_write_stored { UPDATE shop_s SET pid = 7, note = 'next' WHERE id = 700; }
step hm_write_twin_policy { UPDATE twin_p SET pid = 7, note = 'next' WHERE id = 700; }
step hm_write_policy { UPDATE shop_p SET pid = 7, note = 'next' WHERE id = 700; }
step hm_write_twin_inherited { UPDATE twin SET pid = 7, note = 'next' WHERE id = 800; }
step hm_write_twin_own { UPDATE twin SET pid = 7, note = 'next' WHERE id = 900; }
step hm_commit { COMMIT; }
step hm_read_twin { SELECT id, pid, note, twice FROM twin WHERE id IN (700, 1700) ORDER BY id; }
step hm_read { SELECT id, pid, note, twice FROM shop WHERE id IN (700, 1700) ORDER BY id; }
step hm_read_twin_stored { SELECT id, pid, note, twice FROM twin_s WHERE id IN (700, 1700) ORDER BY id; }
step hm_read_stored { SELECT id, pid, note, twice FROM shop_s WHERE id IN (700, 1700) ORDER BY id; }
step hm_read_twin_policy { SELECT id, pid, note, twice FROM twin_p WHERE id IN (700, 1700) ORDER BY id; }
step hm_read_policy { SELECT id, pid, note, twice FROM shop_p WHERE id IN (700, 1700) ORDER BY id; }
step hm_read_twin_branch { SELECT id, pid, note, twice FROM twin WHERE id IN (800, 900, 1800, 1900) ORDER BY id; }

session hold_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step hf_begin { BEGIN; }
step hf_write_inherited { UPDATE shop SET pid = 7, note = 'next' WHERE id = 800; }
step hf_write_own { UPDATE shop SET pid = 7, note = 'next' WHERE id = 900; }
step hf_commit { COMMIT; }
step hf_read { SELECT id, pid, note, twice FROM shop WHERE id IN (800, 900, 1800, 1900) ORDER BY id; }

session key_main
setup { SET client_min_messages = warning; RESET ROLE; SET rowbranch.branch = 'main'; }
step km_key_twin { UPDATE twin SET id = id + 1000 WHERE id = 700; }
step km_key { UPDATE shop SET id = id + 1000 WHERE id = 700; }
step km_key_twin_stored { UPDATE twin_s SET id = id + 1000 WHERE id = 700; }
step km_key_stored { UPDATE shop_s SET id = id + 1000 WHERE id = 700; }
step km_key_twin_policy { SET ROLE bob; UPDATE twin_p SET id = id + 1000 WHERE id = 700; }
step km_key_policy { SET ROLE bob; UPDATE shop_p SET id = id + 1000 WHERE id = 700; }
step km_key_twin_inherited { UPDATE twin SET id = id + 1000 WHERE id = 800; }
step km_key_twin_own { UPDATE twin SET id = id + 1000 WHERE id = 900; }

session key_f
setup { SET client_min_messages = warning; RESET ROLE; SET rowbranch.branch = 'f'; }
step kf_key_inherited { UPDATE shop SET id = id + 1000 WHERE id = 800; }
step kf_key_own { UPDATE shop SET id = id + 1000 WHERE id = 900; }

permutation hm_begin hm_write_twin km_key_twin hm_commit hm_read_twin
permutation hm_begin hm_write km_key hm_commit hm_read
permutation hm_begin hm_write_twin_stored km_key_twin_stored hm_commit hm_read_twin_stored
permutation hm_begin hm_write_stored km_key_stored hm_commit hm_read_stored
permutation hm_begin hm_write_twin_policy km_key_twin_policy hm_commit hm_read_twin_policy
permutation hm_begin hm_write_policy km_key_policy hm_commit hm_read_policy
permutation hm_begin hm_write_twin_inherited km_key_twin_inherited hm_commit hm_read_twin_branch
permutation hf_begin hf_write_inherited kf_key_inherited hf_commit hf_read
permutation hm_begin hm_write_twin_own km_key_twin_own hm_commit hm_read_twin_branch
permutation hf_begin hf_write_own kf_key_own hf_commit hf_read
