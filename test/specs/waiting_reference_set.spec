setup
{
  SET client_min_messages = warning;
  CREATE TABLE shop (id int PRIMARY KEY, note text);
  INSERT INTO shop SELECT k * 100 + n * 10 + d, 'p' FROM generate_series(7, 8) k, generate_series(0, 5) n, (VALUES (0), (5), (6)) v(d);
  CREATE TABLE shop_kids (id int PRIMARY KEY, pid int REFERENCES shop, note text);
  INSERT INTO shop_kids SELECT k * 100 + n * 10 + 1, k * 100 + n * 10, 'pre' FROM generate_series(7, 8) k, generate_series(0, 5) n;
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
step hm_p0 { UPDATE shop_kids SET note = 'first' WHERE id = 701; }
step hm_p1 { UPDATE shop_kids SET pid = 715 WHERE id = 711; }
step hm_p2 { UPDATE shop_kids SET pid = 725 WHERE id = 721; }
step hm_p3 { DELETE FROM shop_kids WHERE id = 731; }
step hm_p4 { UPDATE shop_kids SET pid = 745 WHERE pid = 740; }
step hm_p5 { UPDATE shop_kids SET pid = 755, note = 'first' WHERE id = 751; }
step hm_commit { COMMIT; }

session late_main
setup { SET client_min_messages = warning; SET rowbranch.branch = 'main'; }
step lm_p0 { UPDATE shop_kids SET pid = 705 WHERE id = 701 RETURNING id, pid, note; }
step lm_p1 { UPDATE shop_kids SET note = note || ' second' WHERE id = 711 RETURNING id, pid, note; }
step lm_p2 { UPDATE shop_kids SET pid = pid + 1, note = 'second' WHERE id = 721 RETURNING id, pid, note; }
step lm_p3 { UPDATE shop_kids SET pid = 735 WHERE id = 731 RETURNING id; }
step lm_p4 { UPDATE shop_kids SET pid = 746 WHERE pid = 740 RETURNING id; }
step lm_p5 { UPDATE shop_kids SET pid = 756 WHERE id = 751 AND note = 'pre' RETURNING id; }
step lm_read0 { SELECT id, pid, note FROM shop_kids WHERE id BETWEEN 700 AND 709 ORDER BY id; }
step lm_read1 { SELECT id, pid, note FROM shop_kids WHERE id BETWEEN 710 AND 719 ORDER BY id; }
step lm_read2 { SELECT id, pid, note FROM shop_kids WHERE id BETWEEN 720 AND 729 ORDER BY id; }
step lm_read3 { SELECT id, pid, note FROM shop_kids WHERE id BETWEEN 730 AND 739 ORDER BY id; }
step lm_read4 { SELECT id, pid, note FROM shop_kids WHERE id BETWEEN 740 AND 749 ORDER BY id; }
step lm_read5 { SELECT id, pid, note FROM shop_kids WHERE id BETWEEN 750 AND 759 ORDER BY id; }

session hold_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step hf_begin { BEGIN; }
step hf_p0 { UPDATE shop_kids SET note = 'first' WHERE id = 801; }
step hf_p1 { UPDATE shop_kids SET pid = 815 WHERE id = 811; }
step hf_p2 { UPDATE shop_kids SET pid = 825 WHERE id = 821; }
step hf_p3 { DELETE FROM shop_kids WHERE id = 831; }
step hf_p4 { UPDATE shop_kids SET pid = 845 WHERE pid = 840; }
step hf_p5 { UPDATE shop_kids SET pid = 855, note = 'first' WHERE id = 851; }
step hf_commit { COMMIT; }

session late_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step lf_p0 { UPDATE shop_kids SET pid = 805 WHERE id = 801 RETURNING id, pid, note; }
step lf_p1 { UPDATE shop_kids SET note = note || ' second' WHERE id = 811 RETURNING id, pid, note; }
step lf_p2 { UPDATE shop_kids SET pid = pid + 1, note = 'second' WHERE id = 821 RETURNING id, pid, note; }
step lf_p3 { UPDATE shop_kids SET pid = 835 WHERE id = 831 RETURNING id; }
step lf_p4 { UPDATE shop_kids SET pid = 846 WHERE pid = 840 RETURNING id; }
step lf_p5 { UPDATE shop_kids SET pid = 856 WHERE id = 851 AND note = 'pre' RETURNING id; }
step lf_read0 { SELECT id, pid, note FROM shop_kids WHERE id BETWEEN 800 AND 809 ORDER BY id; }
step lf_read1 { SELECT id, pid, note FROM shop_kids WHERE id BETWEEN 810 AND 819 ORDER BY id; }
step lf_read2 { SELECT id, pid, note FROM shop_kids WHERE id BETWEEN 820 AND 829 ORDER BY id; }
step lf_read3 { SELECT id, pid, note FROM shop_kids WHERE id BETWEEN 830 AND 839 ORDER BY id; }
step lf_read4 { SELECT id, pid, note FROM shop_kids WHERE id BETWEEN 840 AND 849 ORDER BY id; }
step lf_read5 { SELECT id, pid, note FROM shop_kids WHERE id BETWEEN 850 AND 859 ORDER BY id; }

permutation
  hm_begin hm_p0 lm_p0 hm_commit lm_read0
  hm_begin hm_p1 lm_p1 hm_commit lm_read1
  hm_begin hm_p2 lm_p2 hm_commit lm_read2
  hm_begin hm_p3 lm_p3 hm_commit lm_read3
  hm_begin hm_p4 lm_p4 hm_commit lm_read4
  hm_begin hm_p5 lm_p5 hm_commit lm_read5
  hf_begin hf_p0 lf_p0 hf_commit lf_read0
  hf_begin hf_p1 lf_p1 hf_commit lf_read1
  hf_begin hf_p2 lf_p2 hf_commit lf_read2
  hf_begin hf_p3 lf_p3 hf_commit lf_read3
  hf_begin hf_p4 lf_p4 hf_commit lf_read4
  hf_begin hf_p5 lf_p5 hf_commit lf_read5
