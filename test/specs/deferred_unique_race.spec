setup
{
  SET client_min_messages = warning;
  CREATE TABLE seats (id int PRIMARY KEY, pos int NOT NULL, who text NOT NULL);
  INSERT INTO seats SELECT k, k, 'w' || k FROM generate_series(1, 8) k;
  CREATE EXTENSION pg_rowbranch;
  SELECT rowbranch.enable('seats');
  SELECT rowbranch.create_branch('f');
  ALTER TABLE seats ADD CONSTRAINT seats_pos_key UNIQUE (pos) DEFERRABLE INITIALLY DEFERRED;
  ALTER TABLE seats ADD CONSTRAINT seats_who_key UNIQUE (who) DEFERRABLE;
}

teardown
{
  SET client_min_messages = warning;
  DROP TABLE seats;
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
}

session hold_main
setup { SET client_min_messages = warning; SET rowbranch.branch = 'main'; }
step hm_begin { BEGIN; }
step hm_p0 { INSERT INTO seats VALUES (20, 1000 + 20, 'same20'); }
step hm_p1 { UPDATE seats SET who = 'taken21' WHERE id = 3; }
step hm_p2 { INSERT INTO seats VALUES (22, 4000 + 22, 'c22'); }
step hm_p3 { INSERT INTO seats VALUES (23, 1000 + 23, 'a23'); }
step hm_p4 { UPDATE seats SET pos = 3000 + 24 WHERE id = 1; }
step hm_commit { COMMIT; }

session late_main
setup { SET client_min_messages = warning; SET rowbranch.branch = 'main'; }
step lm_p0 { INSERT INTO seats VALUES (20 + 100, 2000 + 20, 'same20') RETURNING id; }
step lm_p1 { INSERT INTO seats VALUES (21 + 100, 6000 + 21, 'taken21') RETURNING id; }
step lm_p2 { BEGIN; INSERT INTO seats VALUES (22 + 100, 4000 + 22, 'd22'); UPDATE seats SET pos = 5000 + 22 WHERE id = 22 + 100; COMMIT; SELECT 'done'; }
step lm_p3 { INSERT INTO seats VALUES (23 + 100, 1000 + 23, 'b23') RETURNING id; }
step lm_p4 { UPDATE seats SET pos = 3000 + 24 WHERE id = 2 RETURNING id; }
step lm_read { SELECT id, pos, who FROM seats WHERE id IN (1, 2, 3) OR id BETWEEN 20 AND 27 OR id BETWEEN 120 AND 127 ORDER BY id; }

session hold_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step hf_begin { BEGIN; }
step hf_p0 { INSERT INTO seats VALUES (60, 1000 + 60, 'same60'); }
step hf_p1 { UPDATE seats SET who = 'taken61' WHERE id = 7; }
step hf_p2 { INSERT INTO seats VALUES (62, 4000 + 62, 'c62'); }
step hf_p3 { INSERT INTO seats VALUES (63, 1000 + 63, 'a63'); }
step hf_p4 { UPDATE seats SET pos = 3000 + 64 WHERE id = 5; }
step hf_commit { COMMIT; }

session late_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step lf_p0 { INSERT INTO seats VALUES (60 + 100, 2000 + 60, 'same60') RETURNING id; }
step lf_p1 { INSERT INTO seats VALUES (61 + 100, 6000 + 61, 'taken61') RETURNING id; }
step lf_p2 { BEGIN; INSERT INTO seats VALUES (62 + 100, 4000 + 62, 'd62'); UPDATE seats SET pos = 5000 + 62 WHERE id = 62 + 100; COMMIT; SELECT 'done'; }
step lf_p3 { INSERT INTO seats VALUES (63 + 100, 1000 + 63, 'b63') RETURNING id; }
step lf_p4 { UPDATE seats SET pos = 3000 + 64 WHERE id = 6 RETURNING id; }
step lf_read { SELECT id, pos, who FROM seats WHERE id IN (5, 6, 7) OR id BETWEEN 60 AND 67 OR id BETWEEN 160 AND 167 ORDER BY id; }

permutation
  hm_begin hm_p0 lm_p0 hm_commit lm_read
  hm_begin hm_p1 lm_p1 hm_commit lm_read
  hm_begin hm_p2 lm_p2 hm_commit lm_read
  hm_begin hm_p3 lm_p3 hm_commit lm_read
  hm_begin hm_p4 lm_p4 hm_commit lm_read
  hf_begin hf_p0 lf_p0 hf_commit lf_read
  hf_begin hf_p1 lf_p1 hf_commit lf_read
  hf_begin hf_p2 lf_p2 hf_commit lf_read
  hf_begin hf_p3 lf_p3 hf_commit lf_read
  hf_begin hf_p4 lf_p4 hf_commit lf_read
