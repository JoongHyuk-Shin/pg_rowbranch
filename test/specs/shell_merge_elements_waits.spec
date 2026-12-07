setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE TYPE pair AS (a int, b text);
  CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL, n int, grp int, tags text[] DEFAULT E'\173a,b\175', pr pair);
  INSERT INTO items (id, val, n, grp, pr) SELECT k, 'v' || k, k, 1, ROW(k, 'p' || k)::pair FROM generate_series(1, 60) k;
  CREATE TABLE items_f (id int PRIMARY KEY, val text NOT NULL, n int, grp int, tags text[] DEFAULT E'\173a,b\175', pr pair);
  INSERT INTO items_f (id, val, n, grp, pr) SELECT k, 'v' || k, k, 1, ROW(k, 'p' || k)::pair FROM generate_series(1, 60) k;
  CREATE TABLE items_m (id int PRIMARY KEY, val text NOT NULL, n int, grp int, tags text[] DEFAULT E'\173a,b\175', pr pair);
  INSERT INTO items_m (id, val, n, grp, pr) SELECT k, 'v' || k, k, 1, ROW(k, 'p' || k)::pair FROM generate_series(1, 60) k;
  CREATE TABLE picks (id int PRIMARY KEY);
  INSERT INTO picks SELECT generate_series(1, 60);
  CREATE TABLE pairs (id int, tag text);
  INSERT INTO pairs SELECT k, t FROM generate_series(1, 60) k, unnest(ARRAY['a', 'b']) t;
  CREATE TABLE groups (grp int PRIMARY KEY, label text);
  INSERT INTO groups VALUES (3, 'three'), (1, 'one'), (2, 'two');
  SELECT rowbranch.enable('items');
  SELECT rowbranch.create_branch('f');
  SET rowbranch.branch = 'f';
  UPDATE items SET val = 'own' || id WHERE id BETWEEN 11 AND 20 OR id BETWEEN 41 AND 50;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'main';
  UPDATE items_f SET val = 'own' || id WHERE id BETWEEN 11 AND 20 OR id BETWEEN 41 AND 50;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'main';
  UPDATE items_f SET tags[1] = tags[1] || '+e', tags[3] = val WHERE id IN (2, 12) RETURNING val, tags;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'f';
  UPDATE items SET tags[1] = tags[1] || '+e', tags[3] = val WHERE id IN (2, 12) RETURNING val, tags;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'main';
  UPDATE items_m SET tags[1] = tags[1] || '+e', tags[3] = val WHERE id IN (2, 12) RETURNING val, tags;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'main';
  UPDATE items SET tags[1] = tags[1] || '+e', tags[3] = val WHERE id IN (2, 12) RETURNING val, tags;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'main';
  UPDATE items_f SET tags[1:2] = E'\173p,q\175', n = n + 1 WHERE id IN (3, 13) RETURNING *;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'f';
  UPDATE items SET tags[1:2] = E'\173p,q\175', n = n + 1 WHERE id IN (3, 13) RETURNING *;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'main';
  UPDATE items_m SET tags[1:2] = E'\173p,q\175', n = n + 1 WHERE id IN (3, 13) RETURNING *;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'main';
  UPDATE items SET tags[1:2] = E'\173p,q\175', n = n + 1 WHERE id IN (3, 13) RETURNING *;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'main';
  UPDATE items_f SET (tags[2], val) = ('z', val || '+m') WHERE id IN (4, 14) RETURNING val, tags;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'f';
  UPDATE items SET (tags[2], val) = ('z', val || '+m') WHERE id IN (4, 14) RETURNING val, tags;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'main';
  UPDATE items_m SET (tags[2], val) = ('z', val || '+m') WHERE id IN (4, 14) RETURNING val, tags;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'main';
  UPDATE items SET (tags[2], val) = ('z', val || '+m') WHERE id IN (4, 14) RETURNING val, tags;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'main';
  UPDATE items_f SET pr.b = val, pr.a = id * 2 WHERE id IN (5, 15) RETURNING pr;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'f';
  UPDATE items SET pr.b = val, pr.a = id * 2 WHERE id IN (5, 15) RETURNING pr;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'main';
  UPDATE items_m SET pr.b = val, pr.a = id * 2 WHERE id IN (5, 15) RETURNING pr;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'main';
  UPDATE items SET pr.b = val, pr.a = id * 2 WHERE id IN (5, 15) RETURNING pr;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'main';
  UPDATE items_f t SET tags[2] = g.label FROM groups g WHERE t.grp = g.grp AND t.id IN (7, 17) RETURNING t.tags, g.label;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'f';
  UPDATE items t SET tags[2] = g.label FROM groups g WHERE t.grp = g.grp AND t.id IN (7, 17) RETURNING t.tags, g.label;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'main';
  UPDATE items_m t SET tags[2] = g.label FROM groups g WHERE t.grp = g.grp AND t.id IN (7, 17) RETURNING t.tags, g.label;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'main';
  UPDATE items t SET tags[2] = g.label FROM groups g WHERE t.grp = g.grp AND t.id IN (7, 17) RETURNING t.tags, g.label;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'main';
  MERGE INTO items_f t USING picks p ON t.id = p.id AND p.id IN (9, 19, 21, 41) WHEN MATCHED AND t.n > 15 THEN UPDATE SET val = t.val || '+m' RETURNING t.id, t.val, p.id;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'f';
  MERGE INTO items t USING picks p ON t.id = p.id AND p.id IN (9, 19, 21, 41) WHEN MATCHED AND t.n > 15 THEN UPDATE SET val = t.val || '+m' RETURNING t.id, t.val, p.id;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'main';
  MERGE INTO items_m t USING picks p ON t.id = p.id AND p.id IN (9, 19, 21, 41) WHEN MATCHED AND t.n > 15 THEN UPDATE SET val = t.val || '+m' RETURNING t.id, t.val, p.id;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'main';
  MERGE INTO items t USING picks p ON t.id = p.id AND p.id IN (9, 19, 21, 41) WHEN MATCHED AND t.n > 15 THEN UPDATE SET val = t.val || '+m' RETURNING t.id, t.val, p.id;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'main';
  MERGE INTO items_f t USING (VALUES (10), (20), (99)) s(id) ON t.id = s.id WHEN MATCHED THEN DELETE RETURNING t.*, s.id;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'f';
  MERGE INTO items t USING (VALUES (10), (20), (99)) s(id) ON t.id = s.id WHEN MATCHED THEN DELETE RETURNING t.*, s.id;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'main';
  MERGE INTO items_m t USING (VALUES (10), (20), (99)) s(id) ON t.id = s.id WHEN MATCHED THEN DELETE RETURNING t.*, s.id;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'main';
  MERGE INTO items t USING (VALUES (10), (20), (99)) s(id) ON t.id = s.id WHEN MATCHED THEN DELETE RETURNING t.*, s.id;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'main';
  MERGE INTO items_f t USING (VALUES (23), (43)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = 'x' RETURNING merge_action(), t.val;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'f';
  MERGE INTO items t USING (VALUES (23), (43)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = 'x' RETURNING merge_action(), t.val;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'main';
  MERGE INTO items_m t USING (VALUES (23), (43)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = 'x' RETURNING merge_action(), t.val;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'main';
  MERGE INTO items t USING (VALUES (23), (43)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = 'x' RETURNING merge_action(), t.val;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'main';
  MERGE INTO items_f t USING (VALUES (24), (44), (99)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = 'y' WHEN NOT MATCHED THEN INSERT (id, val) VALUES (s.id + 100, 'new') RETURNING t.id, t.val;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'f';
  MERGE INTO items t USING (VALUES (24), (44), (99)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = 'y' WHEN NOT MATCHED THEN INSERT (id, val) VALUES (s.id + 100, 'new') RETURNING t.id, t.val;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'main';
  MERGE INTO items_m t USING (VALUES (24), (44), (99)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = 'y' WHEN NOT MATCHED THEN INSERT (id, val) VALUES (s.id + 100, 'new') RETURNING t.id, t.val;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'main';
  MERGE INTO items t USING (VALUES (24), (44), (99)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = 'y' WHEN NOT MATCHED THEN INSERT (id, val) VALUES (s.id + 100, 'new') RETURNING t.id, t.val;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'main';
  MERGE INTO items_f t USING groups g ON t.grp = g.grp AND t.id IN (25, 45) WHEN MATCHED THEN UPDATE SET val = g.label, tags[2] = t.val RETURNING t.val, t.tags, g.label, g.*;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'f';
  MERGE INTO items t USING groups g ON t.grp = g.grp AND t.id IN (25, 45) WHEN MATCHED THEN UPDATE SET val = g.label, tags[2] = t.val RETURNING t.val, t.tags, g.label, g.*;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'main';
  MERGE INTO items_m t USING groups g ON t.grp = g.grp AND t.id IN (25, 45) WHEN MATCHED THEN UPDATE SET val = g.label, tags[2] = t.val RETURNING t.val, t.tags, g.label, g.*;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'main';
  MERGE INTO items t USING groups g ON t.grp = g.grp AND t.id IN (25, 45) WHEN MATCHED THEN UPDATE SET val = g.label, tags[2] = t.val RETURNING t.val, t.tags, g.label, g.*;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'main';
  MERGE INTO items_f t USING (VALUES (30), (50)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = val || '+t';
  RESET rowbranch.branch;
  SET rowbranch.branch = 'f';
  MERGE INTO items t USING (VALUES (30), (50)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = val || '+t';
  RESET rowbranch.branch;
  SET rowbranch.branch = 'main';
  MERGE INTO items_m t USING (VALUES (30), (50)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = val || '+t';
  RESET rowbranch.branch;
  SET rowbranch.branch = 'main';
  MERGE INTO items t USING (VALUES (30), (50)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = val || '+t';
  RESET rowbranch.branch;
  SET rowbranch.branch = 'main';
  MERGE INTO items_f t USING (VALUES (30), (99)) s(id) ON t.id = s.id WHEN MATCHED THEN DELETE;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'f';
  MERGE INTO items t USING (VALUES (30), (99)) s(id) ON t.id = s.id WHEN MATCHED THEN DELETE;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'main';
  MERGE INTO items_m t USING (VALUES (30), (99)) s(id) ON t.id = s.id WHEN MATCHED THEN DELETE;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'main';
  MERGE INTO items t USING (VALUES (30), (99)) s(id) ON t.id = s.id WHEN MATCHED THEN DELETE;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'main';
  UPDATE items_f SET tags[1] = 't' WHERE id IN (1, 51);
  RESET rowbranch.branch;
  SET rowbranch.branch = 'f';
  UPDATE items SET tags[1] = 't' WHERE id IN (1, 51);
  RESET rowbranch.branch;
  SET rowbranch.branch = 'main';
  UPDATE items_m SET tags[1] = 't' WHERE id IN (1, 51);
  RESET rowbranch.branch;
  SET rowbranch.branch = 'main';
  UPDATE items SET tags[1] = 't' WHERE id IN (1, 51);
  RESET rowbranch.branch;
}

teardown
{
  SET client_min_messages = warning;
  DROP TABLE items, items_f, items_m, picks, pairs, groups;
  DROP TYPE pair;
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
}

session holder
setup { SET client_min_messages = warning; }
step h1 { SET rowbranch.branch = 'main'; BEGIN; UPDATE items_f SET val = val || '+A' WHERE id = 31; }
step c1 { COMMIT; }
step h2 { SET rowbranch.branch = 'f'; BEGIN; UPDATE items SET val = val || '+A' WHERE id = 31; }
step c2 { COMMIT; }
step h3 { SET rowbranch.branch = 'main'; BEGIN; UPDATE items_f SET val = val || '+A' WHERE id = 41; }
step c3 { COMMIT; }
step h4 { SET rowbranch.branch = 'f'; BEGIN; UPDATE items SET val = val || '+A' WHERE id = 41; }
step c4 { COMMIT; }
step h5 { SET rowbranch.branch = 'main'; BEGIN; UPDATE items_m SET val = val || '+A' WHERE id = 51; }
step c5 { COMMIT; }
step h6 { SET rowbranch.branch = 'main'; BEGIN; UPDATE items SET val = val || '+A' WHERE id = 51; }
step c6 { COMMIT; }
step h7 { SET rowbranch.branch = 'main'; BEGIN; UPDATE items_f SET val = val || '+A' WHERE id = 32; }
step c7 { COMMIT; }
step h8 { SET rowbranch.branch = 'f'; BEGIN; UPDATE items SET val = val || '+A' WHERE id = 32; }
step c8 { COMMIT; }
step h9 { SET rowbranch.branch = 'main'; BEGIN; UPDATE items_f SET val = val || '+A' WHERE id = 42; }
step c9 { COMMIT; }
step h10 { SET rowbranch.branch = 'f'; BEGIN; UPDATE items SET val = val || '+A' WHERE id = 42; }
step c10 { COMMIT; }
step h11 { SET rowbranch.branch = 'main'; BEGIN; UPDATE items_m SET val = val || '+A' WHERE id = 52; }
step c11 { COMMIT; }
step h12 { SET rowbranch.branch = 'main'; BEGIN; UPDATE items SET val = val || '+A' WHERE id = 52; }
step c12 { COMMIT; }
step h13 { SET rowbranch.branch = 'main'; BEGIN; UPDATE items_f SET val = val || '+A' WHERE id = 33; }
step c13 { COMMIT; }
step h14 { SET rowbranch.branch = 'f'; BEGIN; UPDATE items SET val = val || '+A' WHERE id = 33; }
step c14 { COMMIT; }
step h15 { SET rowbranch.branch = 'main'; BEGIN; UPDATE items_f SET val = val || '+A' WHERE id = 43; }
step c15 { COMMIT; }
step h16 { SET rowbranch.branch = 'f'; BEGIN; UPDATE items SET val = val || '+A' WHERE id = 43; }
step c16 { COMMIT; }
step h17 { SET rowbranch.branch = 'main'; BEGIN; UPDATE items_m SET val = val || '+A' WHERE id = 53; }
step c17 { COMMIT; }
step h18 { SET rowbranch.branch = 'main'; BEGIN; UPDATE items SET val = val || '+A' WHERE id = 53; }
step c18 { COMMIT; }
step h19 { SET rowbranch.branch = 'main'; BEGIN; UPDATE items_f SET n = n + 1000 WHERE id = 34; }
step c19 { COMMIT; }
step h20 { SET rowbranch.branch = 'f'; BEGIN; UPDATE items SET n = n + 1000 WHERE id = 34; }
step c20 { COMMIT; }
step h21 { SET rowbranch.branch = 'main'; BEGIN; UPDATE items_f SET n = n + 1000 WHERE id = 44; }
step c21 { COMMIT; }
step h22 { SET rowbranch.branch = 'f'; BEGIN; UPDATE items SET n = n + 1000 WHERE id = 44; }
step c22 { COMMIT; }
step h23 { SET rowbranch.branch = 'main'; BEGIN; UPDATE items_m SET n = n + 1000 WHERE id = 54; }
step c23 { COMMIT; }
step h24 { SET rowbranch.branch = 'main'; BEGIN; UPDATE items SET n = n + 1000 WHERE id = 54; }
step c24 { COMMIT; }
step h25 { SET rowbranch.branch = 'main'; BEGIN; UPDATE items_f SET grp = 2 WHERE id = 35; }
step c25 { COMMIT; }
step h26 { SET rowbranch.branch = 'f'; BEGIN; UPDATE items SET grp = 2 WHERE id = 35; }
step c26 { COMMIT; }
step h27 { SET rowbranch.branch = 'main'; BEGIN; UPDATE items_f SET grp = 2 WHERE id = 45; }
step c27 { COMMIT; }
step h28 { SET rowbranch.branch = 'f'; BEGIN; UPDATE items SET grp = 2 WHERE id = 45; }
step c28 { COMMIT; }
step h29 { SET rowbranch.branch = 'main'; BEGIN; UPDATE items_m SET grp = 2 WHERE id = 55; }
step c29 { COMMIT; }
step h30 { SET rowbranch.branch = 'main'; BEGIN; UPDATE items SET grp = 2 WHERE id = 55; }
step c30 { COMMIT; }
step h31 { SET rowbranch.branch = 'main'; BEGIN; DELETE FROM items_f WHERE id = 36; }
step c31 { COMMIT; }
step h32 { SET rowbranch.branch = 'f'; BEGIN; DELETE FROM items WHERE id = 36; }
step c32 { COMMIT; }
step h33 { SET rowbranch.branch = 'main'; BEGIN; DELETE FROM items_f WHERE id = 46; }
step c33 { COMMIT; }
step h34 { SET rowbranch.branch = 'f'; BEGIN; DELETE FROM items WHERE id = 46; }
step c34 { COMMIT; }
step h35 { SET rowbranch.branch = 'main'; BEGIN; DELETE FROM items_m WHERE id = 56; }
step c35 { COMMIT; }
step h36 { SET rowbranch.branch = 'main'; BEGIN; DELETE FROM items WHERE id = 56; }
step c36 { COMMIT; }

session racer
setup { SET client_min_messages = warning; }
step r1 { SET rowbranch.branch = 'main'; UPDATE items_f SET tags[2] = val, pr.b = val WHERE id = 31 RETURNING val, tags, pr; }
step a1 { SET rowbranch.branch = 'main'; SELECT * FROM items_f WHERE id = 31; }
step r2 { SET rowbranch.branch = 'f'; UPDATE items SET tags[2] = val, pr.b = val WHERE id = 31 RETURNING val, tags, pr; }
step a2 { SET rowbranch.branch = 'f'; SELECT * FROM items WHERE id = 31; }
step r3 { SET rowbranch.branch = 'main'; UPDATE items_f SET tags[2] = val, pr.b = val WHERE id = 41 RETURNING val, tags, pr; }
step a3 { SET rowbranch.branch = 'main'; SELECT * FROM items_f WHERE id = 41; }
step r4 { SET rowbranch.branch = 'f'; UPDATE items SET tags[2] = val, pr.b = val WHERE id = 41 RETURNING val, tags, pr; }
step a4 { SET rowbranch.branch = 'f'; SELECT * FROM items WHERE id = 41; }
step r5 { SET rowbranch.branch = 'main'; UPDATE items_m SET tags[2] = val, pr.b = val WHERE id = 51 RETURNING val, tags, pr; }
step a5 { SET rowbranch.branch = 'main'; SELECT * FROM items_m WHERE id = 51; }
step r6 { SET rowbranch.branch = 'main'; UPDATE items SET tags[2] = val, pr.b = val WHERE id = 51 RETURNING val, tags, pr; }
step a6 { SET rowbranch.branch = 'main'; SELECT * FROM items WHERE id = 51; }
step r7 { SET rowbranch.branch = 'main'; MERGE INTO items_f t USING (VALUES (32)) s(id) ON t.id = s.id WHEN MATCHED AND t.val NOT LIKE '%+A' THEN UPDATE SET val = t.val || '+B' RETURNING t.val; }
step a7 { SET rowbranch.branch = 'main'; SELECT * FROM items_f WHERE id = 32; }
step r8 { SET rowbranch.branch = 'f'; MERGE INTO items t USING (VALUES (32)) s(id) ON t.id = s.id WHEN MATCHED AND t.val NOT LIKE '%+A' THEN UPDATE SET val = t.val || '+B' RETURNING t.val; }
step a8 { SET rowbranch.branch = 'f'; SELECT * FROM items WHERE id = 32; }
step r9 { SET rowbranch.branch = 'main'; MERGE INTO items_f t USING (VALUES (42)) s(id) ON t.id = s.id WHEN MATCHED AND t.val NOT LIKE '%+A' THEN UPDATE SET val = t.val || '+B' RETURNING t.val; }
step a9 { SET rowbranch.branch = 'main'; SELECT * FROM items_f WHERE id = 42; }
step r10 { SET rowbranch.branch = 'f'; MERGE INTO items t USING (VALUES (42)) s(id) ON t.id = s.id WHEN MATCHED AND t.val NOT LIKE '%+A' THEN UPDATE SET val = t.val || '+B' RETURNING t.val; }
step a10 { SET rowbranch.branch = 'f'; SELECT * FROM items WHERE id = 42; }
step r11 { SET rowbranch.branch = 'main'; MERGE INTO items_m t USING (VALUES (52)) s(id) ON t.id = s.id WHEN MATCHED AND t.val NOT LIKE '%+A' THEN UPDATE SET val = t.val || '+B' RETURNING t.val; }
step a11 { SET rowbranch.branch = 'main'; SELECT * FROM items_m WHERE id = 52; }
step r12 { SET rowbranch.branch = 'main'; MERGE INTO items t USING (VALUES (52)) s(id) ON t.id = s.id WHEN MATCHED AND t.val NOT LIKE '%+A' THEN UPDATE SET val = t.val || '+B' RETURNING t.val; }
step a12 { SET rowbranch.branch = 'main'; SELECT * FROM items WHERE id = 52; }
step r13 { SET rowbranch.branch = 'main'; MERGE INTO items_f t USING (VALUES (33)) s(id) ON t.id = s.id WHEN MATCHED AND t.n = 33 THEN DELETE RETURNING t.val, t.n; }
step a13 { SET rowbranch.branch = 'main'; SELECT * FROM items_f WHERE id = 33; }
step r14 { SET rowbranch.branch = 'f'; MERGE INTO items t USING (VALUES (33)) s(id) ON t.id = s.id WHEN MATCHED AND t.n = 33 THEN DELETE RETURNING t.val, t.n; }
step a14 { SET rowbranch.branch = 'f'; SELECT * FROM items WHERE id = 33; }
step r15 { SET rowbranch.branch = 'main'; MERGE INTO items_f t USING (VALUES (43)) s(id) ON t.id = s.id WHEN MATCHED AND t.n = 43 THEN DELETE RETURNING t.val, t.n; }
step a15 { SET rowbranch.branch = 'main'; SELECT * FROM items_f WHERE id = 43; }
step r16 { SET rowbranch.branch = 'f'; MERGE INTO items t USING (VALUES (43)) s(id) ON t.id = s.id WHEN MATCHED AND t.n = 43 THEN DELETE RETURNING t.val, t.n; }
step a16 { SET rowbranch.branch = 'f'; SELECT * FROM items WHERE id = 43; }
step r17 { SET rowbranch.branch = 'main'; MERGE INTO items_m t USING (VALUES (53)) s(id) ON t.id = s.id WHEN MATCHED AND t.n = 53 THEN DELETE RETURNING t.val, t.n; }
step a17 { SET rowbranch.branch = 'main'; SELECT * FROM items_m WHERE id = 53; }
step r18 { SET rowbranch.branch = 'main'; MERGE INTO items t USING (VALUES (53)) s(id) ON t.id = s.id WHEN MATCHED AND t.n = 53 THEN DELETE RETURNING t.val, t.n; }
step a18 { SET rowbranch.branch = 'main'; SELECT * FROM items WHERE id = 53; }
step r19 { SET rowbranch.branch = 'main'; MERGE INTO items_f t USING picks p ON t.n = p.id AND t.id = 34 WHEN MATCHED THEN UPDATE SET val = t.val || '+B' RETURNING t.val, p.id; }
step a19 { SET rowbranch.branch = 'main'; SELECT * FROM items_f WHERE id = 34; }
step r20 { SET rowbranch.branch = 'f'; MERGE INTO items t USING picks p ON t.n = p.id AND t.id = 34 WHEN MATCHED THEN UPDATE SET val = t.val || '+B' RETURNING t.val, p.id; }
step a20 { SET rowbranch.branch = 'f'; SELECT * FROM items WHERE id = 34; }
step r21 { SET rowbranch.branch = 'main'; MERGE INTO items_f t USING picks p ON t.n = p.id AND t.id = 44 WHEN MATCHED THEN UPDATE SET val = t.val || '+B' RETURNING t.val, p.id; }
step a21 { SET rowbranch.branch = 'main'; SELECT * FROM items_f WHERE id = 44; }
step r22 { SET rowbranch.branch = 'f'; MERGE INTO items t USING picks p ON t.n = p.id AND t.id = 44 WHEN MATCHED THEN UPDATE SET val = t.val || '+B' RETURNING t.val, p.id; }
step a22 { SET rowbranch.branch = 'f'; SELECT * FROM items WHERE id = 44; }
step r23 { SET rowbranch.branch = 'main'; MERGE INTO items_m t USING picks p ON t.n = p.id AND t.id = 54 WHEN MATCHED THEN UPDATE SET val = t.val || '+B' RETURNING t.val, p.id; }
step a23 { SET rowbranch.branch = 'main'; SELECT * FROM items_m WHERE id = 54; }
step r24 { SET rowbranch.branch = 'main'; MERGE INTO items t USING picks p ON t.n = p.id AND t.id = 54 WHEN MATCHED THEN UPDATE SET val = t.val || '+B' RETURNING t.val, p.id; }
step a24 { SET rowbranch.branch = 'main'; SELECT * FROM items WHERE id = 54; }
step r25 { SET rowbranch.branch = 'main'; MERGE INTO items_f t USING groups g ON t.grp = g.grp AND t.id = 35 WHEN MATCHED THEN UPDATE SET val = t.val || g.label RETURNING t.val, g.label; }
step a25 { SET rowbranch.branch = 'main'; SELECT * FROM items_f WHERE id = 35; }
step r26 { SET rowbranch.branch = 'f'; MERGE INTO items t USING groups g ON t.grp = g.grp AND t.id = 35 WHEN MATCHED THEN UPDATE SET val = t.val || g.label RETURNING t.val, g.label; }
step a26 { SET rowbranch.branch = 'f'; SELECT * FROM items WHERE id = 35; }
step r27 { SET rowbranch.branch = 'main'; MERGE INTO items_f t USING groups g ON t.grp = g.grp AND t.id = 45 WHEN MATCHED THEN UPDATE SET val = t.val || g.label RETURNING t.val, g.label; }
step a27 { SET rowbranch.branch = 'main'; SELECT * FROM items_f WHERE id = 45; }
step r28 { SET rowbranch.branch = 'f'; MERGE INTO items t USING groups g ON t.grp = g.grp AND t.id = 45 WHEN MATCHED THEN UPDATE SET val = t.val || g.label RETURNING t.val, g.label; }
step a28 { SET rowbranch.branch = 'f'; SELECT * FROM items WHERE id = 45; }
step r29 { SET rowbranch.branch = 'main'; MERGE INTO items_m t USING groups g ON t.grp = g.grp AND t.id = 55 WHEN MATCHED THEN UPDATE SET val = t.val || g.label RETURNING t.val, g.label; }
step a29 { SET rowbranch.branch = 'main'; SELECT * FROM items_m WHERE id = 55; }
step r30 { SET rowbranch.branch = 'main'; MERGE INTO items t USING groups g ON t.grp = g.grp AND t.id = 55 WHEN MATCHED THEN UPDATE SET val = t.val || g.label RETURNING t.val, g.label; }
step a30 { SET rowbranch.branch = 'main'; SELECT * FROM items WHERE id = 55; }
step r31 { SET rowbranch.branch = 'main'; MERGE INTO items_f t USING (VALUES (36)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = t.val || '+B' RETURNING t.val; }
step a31 { SET rowbranch.branch = 'main'; SELECT * FROM items_f WHERE id = 36; }
step r32 { SET rowbranch.branch = 'f'; MERGE INTO items t USING (VALUES (36)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = t.val || '+B' RETURNING t.val; }
step a32 { SET rowbranch.branch = 'f'; SELECT * FROM items WHERE id = 36; }
step r33 { SET rowbranch.branch = 'main'; MERGE INTO items_f t USING (VALUES (46)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = t.val || '+B' RETURNING t.val; }
step a33 { SET rowbranch.branch = 'main'; SELECT * FROM items_f WHERE id = 46; }
step r34 { SET rowbranch.branch = 'f'; MERGE INTO items t USING (VALUES (46)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = t.val || '+B' RETURNING t.val; }
step a34 { SET rowbranch.branch = 'f'; SELECT * FROM items WHERE id = 46; }
step r35 { SET rowbranch.branch = 'main'; MERGE INTO items_m t USING (VALUES (56)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = t.val || '+B' RETURNING t.val; }
step a35 { SET rowbranch.branch = 'main'; SELECT * FROM items_m WHERE id = 56; }
step r36 { SET rowbranch.branch = 'main'; MERGE INTO items t USING (VALUES (56)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = t.val || '+B' RETURNING t.val; }
step a36 { SET rowbranch.branch = 'main'; SELECT * FROM items WHERE id = 56; }

permutation h1 r1 c1 a1 h2 r2 c2 a2 h3 r3 c3 a3 h4 r4 c4 a4 h5 r5 c5 a5 h6 r6 c6 a6 h7 r7 c7 a7 h8 r8 c8 a8 h9 r9 c9 a9 h10 r10 c10 a10 h11 r11 c11 a11 h12 r12 c12 a12 h13 r13 c13 a13 h14 r14 c14 a14 h15 r15 c15 a15 h16 r16 c16 a16 h17 r17 c17 a17 h18 r18 c18 a18 h19 r19 c19 a19 h20 r20 c20 a20 h21 r21 c21 a21 h22 r22 c22 a22 h23 r23 c23 a23 h24 r24 c24 a24 h25 r25 c25 a25 h26 r26 c26 a26 h27 r27 c27 a27 h28 r28 c28 a28 h29 r29 c29 a29 h30 r30 c30 a30 h31 r31 c31 a31 h32 r32 c32 a32 h33 r33 c33 a33 h34 r34 c34 a34 h35 r35 c35 a35 h36 r36 c36 a36
