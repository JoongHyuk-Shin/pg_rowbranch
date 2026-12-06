setup
{
  SET client_min_messages = warning;
  CREATE TABLE shop (id int PRIMARY KEY, note text);
  INSERT INTO shop SELECT k * 100 + n * 10 + d, 'p' FROM generate_series(7, 8) k, generate_series(0, 5) n, (VALUES (0), (5)) v(d);
  CREATE TABLE shop_kids (id int PRIMARY KEY, pid int REFERENCES shop, note text);
  INSERT INTO shop_kids SELECT k * 100 + n * 10 + 1, k * 100 + n * 10 + 5, 'pre' FROM generate_series(7, 8) k, generate_series(2, 3) n;
  CREATE EXTENSION pg_rowbranch;
  SELECT rowbranch.enable('shop');
  SELECT rowbranch.enable('shop_kids');
  SELECT rowbranch.create_branch('f');
}

teardown
{
  SET client_min_messages = warning;
  DROP TABLE shop_kids;
  DROP TABLE shop;
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
}

session hold_main
setup { SET client_min_messages = warning; SET rowbranch.branch = 'main'; }
step hm_begin { BEGIN; }
step hm_p0 { INSERT INTO shop_kids VALUES (701, 700, 'first'); }
step hm_p1 { DELETE FROM shop WHERE id = 710; }
step hm_p2 { UPDATE shop_kids SET pid = 720 WHERE id = 721; }
step hm_p3 { DELETE FROM shop WHERE id = 730; }
step hm_p4 { INSERT INTO shop_kids VALUES (741, 740, 'first'); }
step hm_p5 { UPDATE shop SET id = 759 WHERE id = 750; }
step hm_commit { COMMIT; }

session hold_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step hf_begin { BEGIN; }
step hf_p0 { INSERT INTO shop_kids VALUES (801, 800, 'first'); }
step hf_p1 { DELETE FROM shop WHERE id = 810; }
step hf_p2 { UPDATE shop_kids SET pid = 820 WHERE id = 821; }
step hf_p3 { DELETE FROM shop WHERE id = 830; }
step hf_p4 { INSERT INTO shop_kids VALUES (841, 840, 'first'); }
step hf_p5 { UPDATE shop SET id = 859 WHERE id = 850; }
step hf_commit { COMMIT; }

session late_main
setup { SET client_min_messages = warning; SET rowbranch.branch = 'main'; }
step lm_p0 { DELETE FROM shop WHERE id = 700 RETURNING id; }
step lm_p1 { INSERT INTO shop_kids VALUES (711, 710, 'second') RETURNING id; }
step lm_p2 { DELETE FROM shop WHERE id = 720 RETURNING id; }
step lm_p3 { UPDATE shop_kids SET pid = 730 WHERE id = 731 RETURNING id; }
step lm_p4 { UPDATE shop SET id = 749 WHERE id = 740 RETURNING id; }
step lm_p5 { INSERT INTO shop_kids VALUES (751, 750, 'second') RETURNING id; }
step lm_read0 { SELECT 'row', id, NULL FROM shop WHERE id BETWEEN 700 AND 709 UNION ALL SELECT 'referencing row', id, pid FROM shop_kids WHERE id = 701 ORDER BY 1, 2; }
step lm_read1 { SELECT 'row', id, NULL FROM shop WHERE id BETWEEN 710 AND 719 UNION ALL SELECT 'referencing row', id, pid FROM shop_kids WHERE id = 711 ORDER BY 1, 2; }
step lm_read2 { SELECT 'row', id, NULL FROM shop WHERE id BETWEEN 720 AND 729 UNION ALL SELECT 'referencing row', id, pid FROM shop_kids WHERE id = 721 ORDER BY 1, 2; }
step lm_read3 { SELECT 'row', id, NULL FROM shop WHERE id BETWEEN 730 AND 739 UNION ALL SELECT 'referencing row', id, pid FROM shop_kids WHERE id = 731 ORDER BY 1, 2; }
step lm_read4 { SELECT 'row', id, NULL FROM shop WHERE id BETWEEN 740 AND 749 UNION ALL SELECT 'referencing row', id, pid FROM shop_kids WHERE id = 741 ORDER BY 1, 2; }
step lm_read5 { SELECT 'row', id, NULL FROM shop WHERE id BETWEEN 750 AND 759 UNION ALL SELECT 'referencing row', id, pid FROM shop_kids WHERE id = 751 ORDER BY 1, 2; }

session late_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step lf_p0 { DELETE FROM shop WHERE id = 800 RETURNING id; }
step lf_p1 { INSERT INTO shop_kids VALUES (811, 810, 'second') RETURNING id; }
step lf_p2 { DELETE FROM shop WHERE id = 820 RETURNING id; }
step lf_p3 { UPDATE shop_kids SET pid = 830 WHERE id = 831 RETURNING id; }
step lf_p4 { UPDATE shop SET id = 849 WHERE id = 840 RETURNING id; }
step lf_p5 { INSERT INTO shop_kids VALUES (851, 850, 'second') RETURNING id; }
step lf_read0 { SELECT 'row', id, NULL FROM shop WHERE id BETWEEN 800 AND 809 UNION ALL SELECT 'referencing row', id, pid FROM shop_kids WHERE id = 801 ORDER BY 1, 2; }
step lf_read1 { SELECT 'row', id, NULL FROM shop WHERE id BETWEEN 810 AND 819 UNION ALL SELECT 'referencing row', id, pid FROM shop_kids WHERE id = 811 ORDER BY 1, 2; }
step lf_read2 { SELECT 'row', id, NULL FROM shop WHERE id BETWEEN 820 AND 829 UNION ALL SELECT 'referencing row', id, pid FROM shop_kids WHERE id = 821 ORDER BY 1, 2; }
step lf_read3 { SELECT 'row', id, NULL FROM shop WHERE id BETWEEN 830 AND 839 UNION ALL SELECT 'referencing row', id, pid FROM shop_kids WHERE id = 831 ORDER BY 1, 2; }
step lf_read4 { SELECT 'row', id, NULL FROM shop WHERE id BETWEEN 840 AND 849 UNION ALL SELECT 'referencing row', id, pid FROM shop_kids WHERE id = 841 ORDER BY 1, 2; }
step lf_read5 { SELECT 'row', id, NULL FROM shop WHERE id BETWEEN 850 AND 859 UNION ALL SELECT 'referencing row', id, pid FROM shop_kids WHERE id = 851 ORDER BY 1, 2; }

permutation hm_begin hm_p0 lm_p0 hm_commit lm_read0
permutation hm_begin hm_p1 lm_p1 hm_commit lm_read1
permutation hm_begin hm_p2 lm_p2 hm_commit lm_read2
permutation hm_begin hm_p3 lm_p3 hm_commit lm_read3
permutation hm_begin hm_p4 lm_p4 hm_commit lm_read4
permutation hm_begin hm_p5 lm_p5 hm_commit lm_read5
permutation hf_begin hf_p0 lf_p0 hf_commit lf_read0
permutation hf_begin hf_p1 lf_p1 hf_commit lf_read1
permutation hf_begin hf_p2 lf_p2 hf_commit lf_read2
permutation hf_begin hf_p3 lf_p3 hf_commit lf_read3
permutation hf_begin hf_p4 lf_p4 hf_commit lf_read4
permutation hf_begin hf_p5 lf_p5 hf_commit lf_read5
