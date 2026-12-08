\set VERBOSITY sqlstate
\c
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TYPE pair AS (a int, b text);
CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL, n int, grp int, tags text[] DEFAULT '{a,b}', pr pair) \;
INSERT INTO items (id, val, n, grp, pr) SELECT k, 'v' || k, k, 1, ROW(k, 'p' || k)::pair FROM generate_series(1, 60) k;
CREATE TABLE items_f (id int PRIMARY KEY, val text NOT NULL, n int, grp int, tags text[] DEFAULT '{a,b}', pr pair) \;
INSERT INTO items_f (id, val, n, grp, pr) SELECT k, 'v' || k, k, 1, ROW(k, 'p' || k)::pair FROM generate_series(1, 60) k;
CREATE TABLE items_m (id int PRIMARY KEY, val text NOT NULL, n int, grp int, tags text[] DEFAULT '{a,b}', pr pair) \;
INSERT INTO items_m (id, val, n, grp, pr) SELECT k, 'v' || k, k, 1, ROW(k, 'p' || k)::pair FROM generate_series(1, 60) k;
CREATE TABLE picks (id int PRIMARY KEY);
INSERT INTO picks SELECT generate_series(1, 60);
CREATE TABLE pairs (id int, tag text);
INSERT INTO pairs SELECT k, t FROM generate_series(1, 60) k, unnest(ARRAY['a', 'b']) t;
CREATE TABLE groups (grp int PRIMARY KEY, label text);
INSERT INTO groups VALUES (3, 'three'), (1, 'one'), (2, 'two');
SELECT rowbranch.enable('items');
SELECT rowbranch.create_branch('f');
CREATE ROLE rb_cols;
GRANT SELECT (id, val, tags), UPDATE (val, tags) ON items, items_f, items_m TO rb_cols;
\o
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE items SET val = 'own' || id WHERE id BETWEEN 11 AND 20 OR id BETWEEN 41 AND 50;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_f SET val = 'own' || id WHERE id BETWEEN 11 AND 20 OR id BETWEEN 41 AND 50;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_f SET tags[1] = tags[1] || '+e', tags[3] = val WHERE id IN (2, 12) RETURNING val, tags \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE items SET tags[1] = tags[1] || '+e', tags[3] = val WHERE id IN (2, 12) RETURNING val, tags \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_m SET tags[1] = tags[1] || '+e', tags[3] = val WHERE id IN (2, 12) RETURNING val, tags \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items SET tags[1] = tags[1] || '+e', tags[3] = val WHERE id IN (2, 12) RETURNING val, tags \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_f SET tags[1:2] = '{p,q}', n = n + 1 WHERE id IN (3, 13) RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE items SET tags[1:2] = '{p,q}', n = n + 1 WHERE id IN (3, 13) RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_m SET tags[1:2] = '{p,q}', n = n + 1 WHERE id IN (3, 13) RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items SET tags[1:2] = '{p,q}', n = n + 1 WHERE id IN (3, 13) RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_f SET (tags[2], val) = ('z', val || '+m') WHERE id IN (4, 14) RETURNING val, tags \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE items SET (tags[2], val) = ('z', val || '+m') WHERE id IN (4, 14) RETURNING val, tags \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_m SET (tags[2], val) = ('z', val || '+m') WHERE id IN (4, 14) RETURNING val, tags \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items SET (tags[2], val) = ('z', val || '+m') WHERE id IN (4, 14) RETURNING val, tags \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_f SET pr.b = val, pr.a = id * 2 WHERE id IN (5, 15) RETURNING pr \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE items SET pr.b = val, pr.a = id * 2 WHERE id IN (5, 15) RETURNING pr \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_m SET pr.b = val, pr.a = id * 2 WHERE id IN (5, 15) RETURNING pr \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items SET pr.b = val, pr.a = id * 2 WHERE id IN (5, 15) RETURNING pr \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_f SET tags[1] = DEFAULT WHERE id IN (6, 16) RETURNING tags;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE items SET tags[1] = DEFAULT WHERE id IN (6, 16) RETURNING tags;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_m SET tags[1] = DEFAULT WHERE id IN (6, 16) RETURNING tags;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items SET tags[1] = DEFAULT WHERE id IN (6, 16) RETURNING tags;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_f t SET tags[2] = g.label FROM groups g WHERE t.grp = g.grp AND t.id IN (7, 17) RETURNING t.tags, g.label \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE items t SET tags[2] = g.label FROM groups g WHERE t.grp = g.grp AND t.id IN (7, 17) RETURNING t.tags, g.label \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_m t SET tags[2] = g.label FROM groups g WHERE t.grp = g.grp AND t.id IN (7, 17) RETURNING t.tags, g.label \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items t SET tags[2] = g.label FROM groups g WHERE t.grp = g.grp AND t.id IN (7, 17) RETURNING t.tags, g.label \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_f SET tags[1] = 'x', tags = '{y}' WHERE id IN (8, 18);
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE items SET tags[1] = 'x', tags = '{y}' WHERE id IN (8, 18);
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_m SET tags[1] = 'x', tags = '{y}' WHERE id IN (8, 18);
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items SET tags[1] = 'x', tags = '{y}' WHERE id IN (8, 18);
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO items_f t USING picks p ON t.id = p.id AND p.id IN (9, 19, 21, 41) WHEN MATCHED AND t.n > 15 THEN UPDATE SET val = t.val || '+m' RETURNING t.id, t.val, p.id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
MERGE INTO items t USING picks p ON t.id = p.id AND p.id IN (9, 19, 21, 41) WHEN MATCHED AND t.n > 15 THEN UPDATE SET val = t.val || '+m' RETURNING t.id, t.val, p.id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO items_m t USING picks p ON t.id = p.id AND p.id IN (9, 19, 21, 41) WHEN MATCHED AND t.n > 15 THEN UPDATE SET val = t.val || '+m' RETURNING t.id, t.val, p.id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO items t USING picks p ON t.id = p.id AND p.id IN (9, 19, 21, 41) WHEN MATCHED AND t.n > 15 THEN UPDATE SET val = t.val || '+m' RETURNING t.id, t.val, p.id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO items_f t USING (VALUES (10), (20), (99)) s(id) ON t.id = s.id WHEN MATCHED THEN DELETE RETURNING t.*, s.id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
MERGE INTO items t USING (VALUES (10), (20), (99)) s(id) ON t.id = s.id WHEN MATCHED THEN DELETE RETURNING t.*, s.id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO items_m t USING (VALUES (10), (20), (99)) s(id) ON t.id = s.id WHEN MATCHED THEN DELETE RETURNING t.*, s.id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO items t USING (VALUES (10), (20), (99)) s(id) ON t.id = s.id WHEN MATCHED THEN DELETE RETURNING t.*, s.id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO items_f t USING pairs p ON t.id = p.id AND p.id IN (22, 42) WHEN MATCHED THEN UPDATE SET val = p.tag;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
MERGE INTO items t USING pairs p ON t.id = p.id AND p.id IN (22, 42) WHEN MATCHED THEN UPDATE SET val = p.tag;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO items_m t USING pairs p ON t.id = p.id AND p.id IN (22, 42) WHEN MATCHED THEN UPDATE SET val = p.tag;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO items t USING pairs p ON t.id = p.id AND p.id IN (22, 42) WHEN MATCHED THEN UPDATE SET val = p.tag;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO items_f t USING pairs p ON t.id = p.id AND p.id IN (22, 42) WHEN MATCHED THEN DELETE;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
MERGE INTO items t USING pairs p ON t.id = p.id AND p.id IN (22, 42) WHEN MATCHED THEN DELETE;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO items_m t USING pairs p ON t.id = p.id AND p.id IN (22, 42) WHEN MATCHED THEN DELETE;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO items t USING pairs p ON t.id = p.id AND p.id IN (22, 42) WHEN MATCHED THEN DELETE;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO items_f t USING (VALUES (23), (43)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = 'x' RETURNING merge_action(), t.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
MERGE INTO items t USING (VALUES (23), (43)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = 'x' RETURNING merge_action(), t.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO items_m t USING (VALUES (23), (43)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = 'x' RETURNING merge_action(), t.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO items t USING (VALUES (23), (43)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = 'x' RETURNING merge_action(), t.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO items_f t USING (VALUES (24), (44), (99)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = 'y' WHEN NOT MATCHED THEN INSERT (id, val) VALUES (s.id + 100, 'new') RETURNING t.id, t.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
MERGE INTO items t USING (VALUES (24), (44), (99)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = 'y' WHEN NOT MATCHED THEN INSERT (id, val) VALUES (s.id + 100, 'new') RETURNING t.id, t.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO items_m t USING (VALUES (24), (44), (99)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = 'y' WHEN NOT MATCHED THEN INSERT (id, val) VALUES (s.id + 100, 'new') RETURNING t.id, t.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO items t USING (VALUES (24), (44), (99)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = 'y' WHEN NOT MATCHED THEN INSERT (id, val) VALUES (s.id + 100, 'new') RETURNING t.id, t.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO items_f t USING groups g ON t.grp = g.grp AND t.id IN (25, 45) WHEN MATCHED THEN UPDATE SET val = g.label, tags[2] = t.val RETURNING t.val, t.tags, g.label, g.* \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
MERGE INTO items t USING groups g ON t.grp = g.grp AND t.id IN (25, 45) WHEN MATCHED THEN UPDATE SET val = g.label, tags[2] = t.val RETURNING t.val, t.tags, g.label, g.* \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO items_m t USING groups g ON t.grp = g.grp AND t.id IN (25, 45) WHEN MATCHED THEN UPDATE SET val = g.label, tags[2] = t.val RETURNING t.val, t.tags, g.label, g.* \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO items t USING groups g ON t.grp = g.grp AND t.id IN (25, 45) WHEN MATCHED THEN UPDATE SET val = g.label, tags[2] = t.val RETURNING t.val, t.tags, g.label, g.* \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
PREPARE m(int) AS MERGE INTO items_f t USING (VALUES ($1)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = t.val || '+p' RETURNING t.val \; EXECUTE m(26) \; EXECUTE m(46);
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
PREPARE m(int) AS MERGE INTO items t USING (VALUES ($1)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = t.val || '+p' RETURNING t.val \; EXECUTE m(26) \; EXECUTE m(46);
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
PREPARE m(int) AS MERGE INTO items_m t USING (VALUES ($1)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = t.val || '+p' RETURNING t.val \; EXECUTE m(26) \; EXECUTE m(46);
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
PREPARE m(int) AS MERGE INTO items t USING (VALUES ($1)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = t.val || '+p' RETURNING t.val \; EXECUTE m(26) \; EXECUTE m(46);
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SET ROLE rb_cols \; MERGE INTO items_f t USING (VALUES (27), (47)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = t.val || '+r', tags[1] = 'r' RETURNING t.val, t.tags \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
SET ROLE rb_cols \; MERGE INTO items t USING (VALUES (27), (47)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = t.val || '+r', tags[1] = 'r' RETURNING t.val, t.tags \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SET ROLE rb_cols \; MERGE INTO items_m t USING (VALUES (27), (47)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = t.val || '+r', tags[1] = 'r' RETURNING t.val, t.tags \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SET ROLE rb_cols \; MERGE INTO items t USING (VALUES (27), (47)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = t.val || '+r', tags[1] = 'r' RETURNING t.val, t.tags \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SET ROLE rb_cols \; MERGE INTO items_f t USING (VALUES (28), (48)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET n = 0;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
SET ROLE rb_cols \; MERGE INTO items t USING (VALUES (28), (48)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET n = 0;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SET ROLE rb_cols \; MERGE INTO items_m t USING (VALUES (28), (48)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET n = 0;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SET ROLE rb_cols \; MERGE INTO items t USING (VALUES (28), (48)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET n = 0;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SET ROLE rb_cols \; UPDATE items_f SET tags[2] = val WHERE id IN (28, 48) RETURNING tags \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
SET ROLE rb_cols \; UPDATE items SET tags[2] = val WHERE id IN (28, 48) RETURNING tags \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SET ROLE rb_cols \; UPDATE items_m SET tags[2] = val WHERE id IN (28, 48) RETURNING tags \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SET ROLE rb_cols \; UPDATE items SET tags[2] = val WHERE id IN (28, 48) RETURNING tags \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
WITH s AS (SELECT 29 AS id UNION ALL SELECT 49) MERGE INTO items_f t USING s ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = DEFAULT RETURNING t.val;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
WITH s AS (SELECT 29 AS id UNION ALL SELECT 49) MERGE INTO items t USING s ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = DEFAULT RETURNING t.val;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
WITH s AS (SELECT 29 AS id UNION ALL SELECT 49) MERGE INTO items_m t USING s ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = DEFAULT RETURNING t.val;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
WITH s AS (SELECT 29 AS id UNION ALL SELECT 49) MERGE INTO items t USING s ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = DEFAULT RETURNING t.val;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
DO $$ DECLARE k int; BEGIN FOREACH k IN ARRAY ARRAY[37, 49] LOOP MERGE INTO items_f t USING (VALUES (k)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = t.val || k, tags[1] = k::text; UPDATE items_f SET tags[2] = val || k WHERE id = k; END LOOP; END $$ \; SELECT val, tags FROM items_f WHERE id IN (37, 49) \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
DO $$ DECLARE k int; BEGIN FOREACH k IN ARRAY ARRAY[37, 49] LOOP MERGE INTO items t USING (VALUES (k)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = t.val || k, tags[1] = k::text; UPDATE items SET tags[2] = val || k WHERE id = k; END LOOP; END $$ \; SELECT val, tags FROM items WHERE id IN (37, 49) \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
DO $$ DECLARE k int; BEGIN FOREACH k IN ARRAY ARRAY[37, 49] LOOP MERGE INTO items_m t USING (VALUES (k)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = t.val || k, tags[1] = k::text; UPDATE items_m SET tags[2] = val || k WHERE id = k; END LOOP; END $$ \; SELECT val, tags FROM items_m WHERE id IN (37, 49) \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
DO $$ DECLARE k int; BEGIN FOREACH k IN ARRAY ARRAY[37, 49] LOOP MERGE INTO items t USING (VALUES (k)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = t.val || k, tags[1] = k::text; UPDATE items SET tags[2] = val || k WHERE id = k; END LOOP; END $$ \; SELECT val, tags FROM items WHERE id IN (37, 49) \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SELECT * FROM items_f ORDER BY id;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
SELECT * FROM items ORDER BY id;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SELECT * FROM items_m ORDER BY id;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SELECT * FROM items ORDER BY id;
\c
\set QUIET off
SET rowbranch.branch = 'main';
MERGE INTO items_f t USING (VALUES (30), (50)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = val || '+t';
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
MERGE INTO items t USING (VALUES (30), (50)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = val || '+t';
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
MERGE INTO items_m t USING (VALUES (30), (50)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = val || '+t';
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
MERGE INTO items t USING (VALUES (30), (50)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = val || '+t';
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
MERGE INTO items_f t USING (VALUES (30), (99)) s(id) ON t.id = s.id WHEN MATCHED THEN DELETE;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
MERGE INTO items t USING (VALUES (30), (99)) s(id) ON t.id = s.id WHEN MATCHED THEN DELETE;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
MERGE INTO items_m t USING (VALUES (30), (99)) s(id) ON t.id = s.id WHEN MATCHED THEN DELETE;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
MERGE INTO items t USING (VALUES (30), (99)) s(id) ON t.id = s.id WHEN MATCHED THEN DELETE;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
UPDATE items_f SET tags[1] = 't' WHERE id IN (1, 51);
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
UPDATE items SET tags[1] = 't' WHERE id IN (1, 51);
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
UPDATE items_m SET tags[1] = 't' WHERE id IN (1, 51);
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
UPDATE items SET tags[1] = 't' WHERE id IN (1, 51);
\set QUIET on
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
BEGIN;
UPDATE items_f SET val = val || '+A' WHERE id = 31;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_f SET tags[2] = val, pr.b = val WHERE id = 31 RETURNING val, tags, pr;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SELECT * FROM items_f WHERE id = 31;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
BEGIN;
UPDATE items SET val = val || '+A' WHERE id = 31;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE items SET tags[2] = val, pr.b = val WHERE id = 31 RETURNING val, tags, pr;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
SELECT * FROM items WHERE id = 31;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
BEGIN;
UPDATE items_f SET val = val || '+A' WHERE id = 41;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_f SET tags[2] = val, pr.b = val WHERE id = 41 RETURNING val, tags, pr;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SELECT * FROM items_f WHERE id = 41;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
BEGIN;
UPDATE items SET val = val || '+A' WHERE id = 41;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE items SET tags[2] = val, pr.b = val WHERE id = 41 RETURNING val, tags, pr;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
SELECT * FROM items WHERE id = 41;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
BEGIN;
UPDATE items_m SET val = val || '+A' WHERE id = 51;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_m SET tags[2] = val, pr.b = val WHERE id = 51 RETURNING val, tags, pr;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SELECT * FROM items_m WHERE id = 51;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
BEGIN;
UPDATE items SET val = val || '+A' WHERE id = 51;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items SET tags[2] = val, pr.b = val WHERE id = 51 RETURNING val, tags, pr;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SELECT * FROM items WHERE id = 51;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
BEGIN;
UPDATE items_f SET val = val || '+A' WHERE id = 32;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO items_f t USING (VALUES (32)) s(id) ON t.id = s.id WHEN MATCHED AND t.val NOT LIKE '%+A' THEN UPDATE SET val = t.val || '+B' RETURNING t.val;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SELECT * FROM items_f WHERE id = 32;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
BEGIN;
UPDATE items SET val = val || '+A' WHERE id = 32;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
MERGE INTO items t USING (VALUES (32)) s(id) ON t.id = s.id WHEN MATCHED AND t.val NOT LIKE '%+A' THEN UPDATE SET val = t.val || '+B' RETURNING t.val;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
SELECT * FROM items WHERE id = 32;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
BEGIN;
UPDATE items_f SET val = val || '+A' WHERE id = 42;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO items_f t USING (VALUES (42)) s(id) ON t.id = s.id WHEN MATCHED AND t.val NOT LIKE '%+A' THEN UPDATE SET val = t.val || '+B' RETURNING t.val;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SELECT * FROM items_f WHERE id = 42;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
BEGIN;
UPDATE items SET val = val || '+A' WHERE id = 42;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
MERGE INTO items t USING (VALUES (42)) s(id) ON t.id = s.id WHEN MATCHED AND t.val NOT LIKE '%+A' THEN UPDATE SET val = t.val || '+B' RETURNING t.val;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
SELECT * FROM items WHERE id = 42;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
BEGIN;
UPDATE items_m SET val = val || '+A' WHERE id = 52;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO items_m t USING (VALUES (52)) s(id) ON t.id = s.id WHEN MATCHED AND t.val NOT LIKE '%+A' THEN UPDATE SET val = t.val || '+B' RETURNING t.val;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SELECT * FROM items_m WHERE id = 52;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
BEGIN;
UPDATE items SET val = val || '+A' WHERE id = 52;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO items t USING (VALUES (52)) s(id) ON t.id = s.id WHEN MATCHED AND t.val NOT LIKE '%+A' THEN UPDATE SET val = t.val || '+B' RETURNING t.val;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SELECT * FROM items WHERE id = 52;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
BEGIN;
UPDATE items_f SET val = val || '+A' WHERE id = 33;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO items_f t USING (VALUES (33)) s(id) ON t.id = s.id WHEN MATCHED AND t.n = 33 THEN DELETE RETURNING t.val, t.n;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SELECT * FROM items_f WHERE id = 33;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
BEGIN;
UPDATE items SET val = val || '+A' WHERE id = 33;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
MERGE INTO items t USING (VALUES (33)) s(id) ON t.id = s.id WHEN MATCHED AND t.n = 33 THEN DELETE RETURNING t.val, t.n;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
SELECT * FROM items WHERE id = 33;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
BEGIN;
UPDATE items_f SET val = val || '+A' WHERE id = 43;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO items_f t USING (VALUES (43)) s(id) ON t.id = s.id WHEN MATCHED AND t.n = 43 THEN DELETE RETURNING t.val, t.n;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SELECT * FROM items_f WHERE id = 43;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
BEGIN;
UPDATE items SET val = val || '+A' WHERE id = 43;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
MERGE INTO items t USING (VALUES (43)) s(id) ON t.id = s.id WHEN MATCHED AND t.n = 43 THEN DELETE RETURNING t.val, t.n;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
SELECT * FROM items WHERE id = 43;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
BEGIN;
UPDATE items_m SET val = val || '+A' WHERE id = 53;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO items_m t USING (VALUES (53)) s(id) ON t.id = s.id WHEN MATCHED AND t.n = 53 THEN DELETE RETURNING t.val, t.n;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SELECT * FROM items_m WHERE id = 53;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
BEGIN;
UPDATE items SET val = val || '+A' WHERE id = 53;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO items t USING (VALUES (53)) s(id) ON t.id = s.id WHEN MATCHED AND t.n = 53 THEN DELETE RETURNING t.val, t.n;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SELECT * FROM items WHERE id = 53;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
BEGIN;
UPDATE items_f SET n = n + 1000 WHERE id = 34;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO items_f t USING picks p ON t.n = p.id AND t.id = 34 WHEN MATCHED THEN UPDATE SET val = t.val || '+B' RETURNING t.val, p.id;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SELECT * FROM items_f WHERE id = 34;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
BEGIN;
UPDATE items SET n = n + 1000 WHERE id = 34;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
MERGE INTO items t USING picks p ON t.n = p.id AND t.id = 34 WHEN MATCHED THEN UPDATE SET val = t.val || '+B' RETURNING t.val, p.id;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
SELECT * FROM items WHERE id = 34;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
BEGIN;
UPDATE items_f SET n = n + 1000 WHERE id = 44;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO items_f t USING picks p ON t.n = p.id AND t.id = 44 WHEN MATCHED THEN UPDATE SET val = t.val || '+B' RETURNING t.val, p.id;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SELECT * FROM items_f WHERE id = 44;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
BEGIN;
UPDATE items SET n = n + 1000 WHERE id = 44;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
MERGE INTO items t USING picks p ON t.n = p.id AND t.id = 44 WHEN MATCHED THEN UPDATE SET val = t.val || '+B' RETURNING t.val, p.id;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
SELECT * FROM items WHERE id = 44;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
BEGIN;
UPDATE items_m SET n = n + 1000 WHERE id = 54;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO items_m t USING picks p ON t.n = p.id AND t.id = 54 WHEN MATCHED THEN UPDATE SET val = t.val || '+B' RETURNING t.val, p.id;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SELECT * FROM items_m WHERE id = 54;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
BEGIN;
UPDATE items SET n = n + 1000 WHERE id = 54;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO items t USING picks p ON t.n = p.id AND t.id = 54 WHEN MATCHED THEN UPDATE SET val = t.val || '+B' RETURNING t.val, p.id;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SELECT * FROM items WHERE id = 54;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
BEGIN;
UPDATE items_f SET grp = 2 WHERE id = 35;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO items_f t USING groups g ON t.grp = g.grp AND t.id = 35 WHEN MATCHED THEN UPDATE SET val = t.val || g.label RETURNING t.val, g.label;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SELECT * FROM items_f WHERE id = 35;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
BEGIN;
UPDATE items SET grp = 2 WHERE id = 35;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
MERGE INTO items t USING groups g ON t.grp = g.grp AND t.id = 35 WHEN MATCHED THEN UPDATE SET val = t.val || g.label RETURNING t.val, g.label;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
SELECT * FROM items WHERE id = 35;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
BEGIN;
UPDATE items_f SET grp = 2 WHERE id = 45;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO items_f t USING groups g ON t.grp = g.grp AND t.id = 45 WHEN MATCHED THEN UPDATE SET val = t.val || g.label RETURNING t.val, g.label;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SELECT * FROM items_f WHERE id = 45;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
BEGIN;
UPDATE items SET grp = 2 WHERE id = 45;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
MERGE INTO items t USING groups g ON t.grp = g.grp AND t.id = 45 WHEN MATCHED THEN UPDATE SET val = t.val || g.label RETURNING t.val, g.label;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
SELECT * FROM items WHERE id = 45;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
BEGIN;
UPDATE items_m SET grp = 2 WHERE id = 55;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO items_m t USING groups g ON t.grp = g.grp AND t.id = 55 WHEN MATCHED THEN UPDATE SET val = t.val || g.label RETURNING t.val, g.label;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SELECT * FROM items_m WHERE id = 55;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
BEGIN;
UPDATE items SET grp = 2 WHERE id = 55;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO items t USING groups g ON t.grp = g.grp AND t.id = 55 WHEN MATCHED THEN UPDATE SET val = t.val || g.label RETURNING t.val, g.label;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SELECT * FROM items WHERE id = 55;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
BEGIN;
DELETE FROM items_f WHERE id = 36;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO items_f t USING (VALUES (36)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = t.val || '+B' RETURNING t.val;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SELECT * FROM items_f WHERE id = 36;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
BEGIN;
DELETE FROM items WHERE id = 36;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
MERGE INTO items t USING (VALUES (36)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = t.val || '+B' RETURNING t.val;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
SELECT * FROM items WHERE id = 36;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
BEGIN;
DELETE FROM items_f WHERE id = 46;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO items_f t USING (VALUES (46)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = t.val || '+B' RETURNING t.val;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SELECT * FROM items_f WHERE id = 46;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
BEGIN;
DELETE FROM items WHERE id = 46;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
MERGE INTO items t USING (VALUES (46)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = t.val || '+B' RETURNING t.val;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
SELECT * FROM items WHERE id = 46;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
BEGIN;
DELETE FROM items_m WHERE id = 56;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO items_m t USING (VALUES (56)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = t.val || '+B' RETURNING t.val;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SELECT * FROM items_m WHERE id = 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
BEGIN;
DELETE FROM items WHERE id = 56;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO items t USING (VALUES (56)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = t.val || '+B' RETURNING t.val;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SELECT * FROM items WHERE id = 56;
\o
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
CREATE FUNCTION pg_temp.plan_shape(statement text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  line text;
BEGIN
  FOR line IN EXECUTE 'EXPLAIN (COSTS OFF) ' || statement LOOP
    IF line ~ '^(Insert on|Update on|Delete on|Merge on) [a-z_]+' THEN
      RETURN regexp_replace(substring(line FROM '^(?:Insert on|Update on|Delete on|Merge on) [a-z_]+'), '_[0-9]*$', '');
    END IF;
  END LOOP;
  RETURN '';
END
$f$;
SELECT pg_temp.plan_shape($rb$MERGE INTO items t USING (VALUES (1)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = 'a'$rb$) AS shape;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
CREATE FUNCTION pg_temp.plan_shape(statement text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  line text;
BEGIN
  FOR line IN EXECUTE 'EXPLAIN (COSTS OFF) ' || statement LOOP
    IF line ~ '^(Insert on|Update on|Delete on|Merge on) [a-z_]+' THEN
      RETURN regexp_replace(substring(line FROM '^(?:Insert on|Update on|Delete on|Merge on) [a-z_]+'), '_[0-9]*$', '');
    END IF;
  END LOOP;
  RETURN '';
END
$f$;
SELECT pg_temp.plan_shape($rb$MERGE INTO items t USING picks p ON t.id = p.id WHEN MATCHED AND p.id > 3 THEN DELETE$rb$) AS shape;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
CREATE FUNCTION pg_temp.plan_shape(statement text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  line text;
BEGIN
  FOR line IN EXECUTE 'EXPLAIN (COSTS OFF) ' || statement LOOP
    IF line ~ '^(Insert on|Update on|Delete on|Merge on) [a-z_]+' THEN
      RETURN regexp_replace(substring(line FROM '^(?:Insert on|Update on|Delete on|Merge on) [a-z_]+'), '_[0-9]*$', '');
    END IF;
  END LOOP;
  RETURN '';
END
$f$;
SELECT pg_temp.plan_shape($rb$UPDATE items SET tags[1] = 'a', pr.a = 1 WHERE id = 1$rb$) AS shape;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
CREATE FUNCTION pg_temp.plan_shape(statement text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  line text;
BEGIN
  FOR line IN EXECUTE 'EXPLAIN (COSTS OFF) ' || statement LOOP
    IF line ~ '^(Insert on|Update on|Delete on|Merge on) [a-z_]+' THEN
      RETURN regexp_replace(substring(line FROM '^(?:Insert on|Update on|Delete on|Merge on) [a-z_]+'), '_[0-9]*$', '');
    END IF;
  END LOOP;
  RETURN '';
END
$f$;
SELECT pg_temp.plan_shape($rb$MERGE INTO items t USING picks p ON t.id = p.id WHEN MATCHED AND p.id > 3 THEN DELETE WHEN MATCHED THEN UPDATE SET val = 'a'$rb$) AS shape;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
CREATE FUNCTION pg_temp.plan_shape(statement text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  line text;
BEGIN
  FOR line IN EXECUTE 'EXPLAIN (COSTS OFF) ' || statement LOOP
    IF line ~ '^(Insert on|Update on|Delete on|Merge on) [a-z_]+' THEN
      RETURN regexp_replace(substring(line FROM '^(?:Insert on|Update on|Delete on|Merge on) [a-z_]+'), '_[0-9]*$', '');
    END IF;
  END LOOP;
  RETURN '';
END
$f$;
SELECT pg_temp.plan_shape($rb$MERGE INTO items t USING picks p ON t.id = p.id WHEN MATCHED THEN UPDATE SET val = 'a' RETURNING merge_action()$rb$) AS shape;
\c
SET client_min_messages = warning;
DROP TABLE items_f, items_m, picks, pairs, groups, items;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP TYPE pair;
DROP OWNED BY rb_cols;
DROP ROLE rb_cols;
