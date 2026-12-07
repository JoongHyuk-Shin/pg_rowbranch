setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL, n int, grp int);
  INSERT INTO items SELECT k, 'v' || k, k, 1 FROM generate_series(1, 60) k;
  CREATE TABLE items_f (id int PRIMARY KEY, val text NOT NULL, n int, grp int);
  INSERT INTO items_f SELECT k, 'v' || k, k, 1 FROM generate_series(1, 60) k;
  CREATE TABLE items_m (id int PRIMARY KEY, val text NOT NULL, n int, grp int);
  INSERT INTO items_m SELECT k, 'v' || k, k, 1 FROM generate_series(1, 60) k;
  CREATE TABLE picks (id int PRIMARY KEY);
  INSERT INTO picks SELECT generate_series(1, 60);
  CREATE TABLE pairs (id int, tag text);
  INSERT INTO pairs SELECT k, t FROM generate_series(1, 60) k, unnest(ARRAY['a', 'b']) t;
  CREATE TABLE groups (grp int PRIMARY KEY, label text);
  INSERT INTO groups VALUES (3, 'three'), (1, 'one'), (2, 'two');
  CREATE TABLE seen_keys (k int);
  CREATE TABLE marks (id int PRIMARY KEY, hits int);
  CREATE VIEW items_before AS SELECT * FROM items;
  SELECT rowbranch.enable('items');
  SELECT rowbranch.enable('marks');
  SELECT rowbranch.create_branch('f');
  SET rowbranch.branch = 'f';
  UPDATE items SET val = 'own' || id WHERE id BETWEEN 11 AND 20 OR id BETWEEN 41 AND 50;
  RESET rowbranch.branch;
  SET rowbranch.branch = 'main';
  UPDATE items_f SET val = 'own' || id WHERE id BETWEEN 11 AND 20 OR id BETWEEN 41 AND 50;
  RESET rowbranch.branch;
}

teardown
{
  SET client_min_messages = warning;
  DROP VIEW items_before;
  DROP TABLE items, items_f, items_m, picks, pairs, groups, seen_keys, marks;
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
step h13 { SET rowbranch.branch = 'main'; BEGIN; UPDATE items_f SET grp = 2 WHERE id = 33; }
step c13 { COMMIT; }
step h14 { SET rowbranch.branch = 'f'; BEGIN; UPDATE items SET grp = 2 WHERE id = 33; }
step c14 { COMMIT; }
step h15 { SET rowbranch.branch = 'main'; BEGIN; UPDATE items_f SET grp = 2 WHERE id = 43; }
step c15 { COMMIT; }
step h16 { SET rowbranch.branch = 'f'; BEGIN; UPDATE items SET grp = 2 WHERE id = 43; }
step c16 { COMMIT; }
step h17 { SET rowbranch.branch = 'main'; BEGIN; UPDATE items_m SET grp = 2 WHERE id = 53; }
step c17 { COMMIT; }
step h18 { SET rowbranch.branch = 'main'; BEGIN; UPDATE items SET grp = 2 WHERE id = 53; }
step c18 { COMMIT; }
step h19 { SET rowbranch.branch = 'main'; BEGIN; UPDATE items_f SET val = val || '+A', n = n + 1000 WHERE id = 34; }
step c19 { COMMIT; }
step h20 { SET rowbranch.branch = 'f'; BEGIN; UPDATE items SET val = val || '+A', n = n + 1000 WHERE id = 34; }
step c20 { COMMIT; }
step h21 { SET rowbranch.branch = 'main'; BEGIN; UPDATE items_f SET val = val || '+A', n = n + 1000 WHERE id = 44; }
step c21 { COMMIT; }
step h22 { SET rowbranch.branch = 'f'; BEGIN; UPDATE items SET val = val || '+A', n = n + 1000 WHERE id = 44; }
step c22 { COMMIT; }
step h23 { SET rowbranch.branch = 'main'; BEGIN; UPDATE items_m SET val = val || '+A', n = n + 1000 WHERE id = 54; }
step c23 { COMMIT; }
step h24 { SET rowbranch.branch = 'main'; BEGIN; UPDATE items SET val = val || '+A', n = n + 1000 WHERE id = 54; }
step c24 { COMMIT; }
step h25 { SET rowbranch.branch = 'main'; BEGIN; UPDATE items_f SET val = val || '+A' WHERE id = 35; }
step c25 { COMMIT; }
step h26 { SET rowbranch.branch = 'f'; BEGIN; UPDATE items SET val = val || '+A' WHERE id = 35; }
step c26 { COMMIT; }
step h27 { SET rowbranch.branch = 'main'; BEGIN; UPDATE items_f SET val = val || '+A' WHERE id = 45; }
step c27 { COMMIT; }
step h28 { SET rowbranch.branch = 'f'; BEGIN; UPDATE items SET val = val || '+A' WHERE id = 45; }
step c28 { COMMIT; }
step h29 { SET rowbranch.branch = 'main'; BEGIN; UPDATE items_m SET val = val || '+A' WHERE id = 55; }
step c29 { COMMIT; }
step h30 { SET rowbranch.branch = 'main'; BEGIN; UPDATE items SET val = val || '+A' WHERE id = 55; }
step c30 { COMMIT; }

session racer
setup { SET client_min_messages = warning; }
step r1 { SET rowbranch.branch = 'main'; UPDATE items_f t SET grp = 3 FROM groups g WHERE t.grp = g.grp AND t.id = 31 RETURNING t.val, t.grp, g.label; }
step a1 { SET rowbranch.branch = 'main'; SELECT * FROM items_f WHERE id = 31; }
step r2 { SET rowbranch.branch = 'f'; UPDATE items t SET grp = 3 FROM groups g WHERE t.grp = g.grp AND t.id = 31 RETURNING t.val, t.grp, g.label; }
step a2 { SET rowbranch.branch = 'f'; SELECT * FROM items WHERE id = 31; }
step r3 { SET rowbranch.branch = 'main'; UPDATE items_f t SET grp = 3 FROM groups g WHERE t.grp = g.grp AND t.id = 41 RETURNING t.val, t.grp, g.label; }
step a3 { SET rowbranch.branch = 'main'; SELECT * FROM items_f WHERE id = 41; }
step r4 { SET rowbranch.branch = 'f'; UPDATE items t SET grp = 3 FROM groups g WHERE t.grp = g.grp AND t.id = 41 RETURNING t.val, t.grp, g.label; }
step a4 { SET rowbranch.branch = 'f'; SELECT * FROM items WHERE id = 41; }
step r5 { SET rowbranch.branch = 'main'; UPDATE items_m t SET grp = 3 FROM groups g WHERE t.grp = g.grp AND t.id = 51 RETURNING t.val, t.grp, g.label; }
step a5 { SET rowbranch.branch = 'main'; SELECT * FROM items_m WHERE id = 51; }
step r6 { SET rowbranch.branch = 'main'; UPDATE items t SET grp = 3 FROM groups g WHERE t.grp = g.grp AND t.id = 51 RETURNING t.val, t.grp, g.label; }
step a6 { SET rowbranch.branch = 'main'; SELECT * FROM items WHERE id = 51; }
step r7 { SET rowbranch.branch = 'main'; DELETE FROM items_f t USING groups g WHERE t.grp = g.grp AND t.id = 32 RETURNING *; }
step a7 { SET rowbranch.branch = 'main'; SELECT * FROM items_f WHERE id = 32; }
step r8 { SET rowbranch.branch = 'f'; DELETE FROM items t USING groups g WHERE t.grp = g.grp AND t.id = 32 RETURNING *; }
step a8 { SET rowbranch.branch = 'f'; SELECT * FROM items WHERE id = 32; }
step r9 { SET rowbranch.branch = 'main'; DELETE FROM items_f t USING groups g WHERE t.grp = g.grp AND t.id = 42 RETURNING *; }
step a9 { SET rowbranch.branch = 'main'; SELECT * FROM items_f WHERE id = 42; }
step r10 { SET rowbranch.branch = 'f'; DELETE FROM items t USING groups g WHERE t.grp = g.grp AND t.id = 42 RETURNING *; }
step a10 { SET rowbranch.branch = 'f'; SELECT * FROM items WHERE id = 42; }
step r11 { SET rowbranch.branch = 'main'; DELETE FROM items_m t USING groups g WHERE t.grp = g.grp AND t.id = 52 RETURNING *; }
step a11 { SET rowbranch.branch = 'main'; SELECT * FROM items_m WHERE id = 52; }
step r12 { SET rowbranch.branch = 'main'; DELETE FROM items t USING groups g WHERE t.grp = g.grp AND t.id = 52 RETURNING *; }
step a12 { SET rowbranch.branch = 'main'; SELECT * FROM items WHERE id = 52; }
step r13 { SET rowbranch.branch = 'main'; UPDATE items_f t SET val = t.val || '+B' FROM groups g WHERE t.grp = g.grp AND t.id = 33 RETURNING t.val, g.label; }
step a13 { SET rowbranch.branch = 'main'; SELECT * FROM items_f WHERE id = 33; }
step r14 { SET rowbranch.branch = 'f'; UPDATE items t SET val = t.val || '+B' FROM groups g WHERE t.grp = g.grp AND t.id = 33 RETURNING t.val, g.label; }
step a14 { SET rowbranch.branch = 'f'; SELECT * FROM items WHERE id = 33; }
step r15 { SET rowbranch.branch = 'main'; UPDATE items_f t SET val = t.val || '+B' FROM groups g WHERE t.grp = g.grp AND t.id = 43 RETURNING t.val, g.label; }
step a15 { SET rowbranch.branch = 'main'; SELECT * FROM items_f WHERE id = 43; }
step r16 { SET rowbranch.branch = 'f'; UPDATE items t SET val = t.val || '+B' FROM groups g WHERE t.grp = g.grp AND t.id = 43 RETURNING t.val, g.label; }
step a16 { SET rowbranch.branch = 'f'; SELECT * FROM items WHERE id = 43; }
step r17 { SET rowbranch.branch = 'main'; UPDATE items_m t SET val = t.val || '+B' FROM groups g WHERE t.grp = g.grp AND t.id = 53 RETURNING t.val, g.label; }
step a17 { SET rowbranch.branch = 'main'; SELECT * FROM items_m WHERE id = 53; }
step r18 { SET rowbranch.branch = 'main'; UPDATE items t SET val = t.val || '+B' FROM groups g WHERE t.grp = g.grp AND t.id = 53 RETURNING t.val, g.label; }
step a18 { SET rowbranch.branch = 'main'; SELECT * FROM items WHERE id = 53; }
step r19 { SET rowbranch.branch = 'main'; UPDATE items_f t SET (val, n) = (SELECT t.val || p.tag, t.n + 1) FROM pairs p WHERE t.id = p.id AND p.tag = 'a' AND t.id = 34 RETURNING t.val, t.n, p.tag; }
step a19 { SET rowbranch.branch = 'main'; SELECT * FROM items_f WHERE id = 34; }
step r20 { SET rowbranch.branch = 'f'; UPDATE items t SET (val, n) = (SELECT t.val || p.tag, t.n + 1) FROM pairs p WHERE t.id = p.id AND p.tag = 'a' AND t.id = 34 RETURNING t.val, t.n, p.tag; }
step a20 { SET rowbranch.branch = 'f'; SELECT * FROM items WHERE id = 34; }
step r21 { SET rowbranch.branch = 'main'; UPDATE items_f t SET (val, n) = (SELECT t.val || p.tag, t.n + 1) FROM pairs p WHERE t.id = p.id AND p.tag = 'a' AND t.id = 44 RETURNING t.val, t.n, p.tag; }
step a21 { SET rowbranch.branch = 'main'; SELECT * FROM items_f WHERE id = 44; }
step r22 { SET rowbranch.branch = 'f'; UPDATE items t SET (val, n) = (SELECT t.val || p.tag, t.n + 1) FROM pairs p WHERE t.id = p.id AND p.tag = 'a' AND t.id = 44 RETURNING t.val, t.n, p.tag; }
step a22 { SET rowbranch.branch = 'f'; SELECT * FROM items WHERE id = 44; }
step r23 { SET rowbranch.branch = 'main'; UPDATE items_m t SET (val, n) = (SELECT t.val || p.tag, t.n + 1) FROM pairs p WHERE t.id = p.id AND p.tag = 'a' AND t.id = 54 RETURNING t.val, t.n, p.tag; }
step a23 { SET rowbranch.branch = 'main'; SELECT * FROM items_m WHERE id = 54; }
step r24 { SET rowbranch.branch = 'main'; UPDATE items t SET (val, n) = (SELECT t.val || p.tag, t.n + 1) FROM pairs p WHERE t.id = p.id AND p.tag = 'a' AND t.id = 54 RETURNING t.val, t.n, p.tag; }
step a24 { SET rowbranch.branch = 'main'; SELECT * FROM items WHERE id = 54; }
step r25 { SET rowbranch.branch = 'main'; WITH noted AS (INSERT INTO seen_keys VALUES (35) RETURNING k) UPDATE items_f t SET val = t.val || '+B' FROM picks p WHERE t.id = p.id AND t.id = 35 RETURNING t.val, p.id, (SELECT max(k) FROM noted); }
step a25 { SET rowbranch.branch = 'main'; SELECT * FROM items_f WHERE id = 35; }
step r26 { SET rowbranch.branch = 'f'; WITH noted AS (INSERT INTO seen_keys VALUES (35) RETURNING k) UPDATE items t SET val = t.val || '+B' FROM picks p WHERE t.id = p.id AND t.id = 35 RETURNING t.val, p.id, (SELECT max(k) FROM noted); }
step a26 { SET rowbranch.branch = 'f'; SELECT * FROM items WHERE id = 35; }
step r27 { SET rowbranch.branch = 'main'; WITH noted AS (INSERT INTO seen_keys VALUES (45) RETURNING k) UPDATE items_f t SET val = t.val || '+B' FROM picks p WHERE t.id = p.id AND t.id = 45 RETURNING t.val, p.id, (SELECT max(k) FROM noted); }
step a27 { SET rowbranch.branch = 'main'; SELECT * FROM items_f WHERE id = 45; }
step r28 { SET rowbranch.branch = 'f'; WITH noted AS (INSERT INTO seen_keys VALUES (45) RETURNING k) UPDATE items t SET val = t.val || '+B' FROM picks p WHERE t.id = p.id AND t.id = 45 RETURNING t.val, p.id, (SELECT max(k) FROM noted); }
step a28 { SET rowbranch.branch = 'f'; SELECT * FROM items WHERE id = 45; }
step r29 { SET rowbranch.branch = 'main'; WITH noted AS (INSERT INTO seen_keys VALUES (55) RETURNING k) UPDATE items_m t SET val = t.val || '+B' FROM picks p WHERE t.id = p.id AND t.id = 55 RETURNING t.val, p.id, (SELECT max(k) FROM noted); }
step a29 { SET rowbranch.branch = 'main'; SELECT * FROM items_m WHERE id = 55; }
step r30 { SET rowbranch.branch = 'main'; WITH noted AS (INSERT INTO seen_keys VALUES (55) RETURNING k) UPDATE items t SET val = t.val || '+B' FROM picks p WHERE t.id = p.id AND t.id = 55 RETURNING t.val, p.id, (SELECT max(k) FROM noted); }
step a30 { SET rowbranch.branch = 'main'; SELECT * FROM items WHERE id = 55; }

permutation h1 r1 c1 a1 h2 r2 c2 a2 h3 r3 c3 a3 h4 r4 c4 a4 h5 r5 c5 a5 h6 r6 c6 a6 h7 r7 c7 a7 h8 r8 c8 a8 h9 r9 c9 a9 h10 r10 c10 a10 h11 r11 c11 a11 h12 r12 c12 a12 h13 r13 c13 a13 h14 r14 c14 a14 h15 r15 c15 a15 h16 r16 c16 a16 h17 r17 c17 a17 h18 r18 c18 a18 h19 r19 c19 a19 h20 r20 c20 a20 h21 r21 c21 a21 h22 r22 c22 a22 h23 r23 c23 a23 h24 r24 c24 a24 h25 r25 c25 a25 h26 r26 c26 a26 h27 r27 c27 a27 h28 r28 c28 a28 h29 r29 c29 a29 h30 r30 c30 a30
